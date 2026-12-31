<#
.SYNOPSIS
    Universal Intune packager - handles both installers and PowerShell scripts
.DESCRIPTION
    Automatically scans folders and packages:
    - Traditional installers (.exe, .msi) - packaged as AppName.intunewin
    - PowerShell scripts (install.ps1) - packaged as AppName.intunewin
    Downloads IntuneWinAppUtil.exe automatically if not present.
    By default, saves .intunewin files in their source app folders.
.PARAMETER InputFolder
    Root folder to scan for apps
.PARAMETER OutputFolder
    Where to save all .intunewin packages (optional - if not specified, saves in each app's folder)
.PARAMETER ToolPath
    Path to IntuneWinAppUtil.exe
.PARAMETER Recursive
    Scan subfolders recursively
.PARAMETER SkipExisting
    Skip apps that are already packaged
.PARAMETER Force
    Overwrite existing packages
.EXAMPLE
    .\2_PackageApps.ps1
    (Saves .intunewin files in each app's source folder)
.EXAMPLE
    .\2_PackageApps.ps1 -OutputFolder "packages"
    (Saves all .intunewin files to central packages folder)
.EXAMPLE
    .\2_PackageApps.ps1 -Recursive -Force
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory=$false)]
    [string]$InputFolder = "apps_common",
    
    [Parameter(Mandatory=$false)]
    [string]$OutputFolder = "",
    
    [Parameter(Mandatory=$false)]
    [string]$ToolPath = ".\tools\IntuneWinAppUtil.exe",
    
    [Parameter(Mandatory=$false)]
    [switch]$Recursive,
    
    [Parameter(Mandatory=$false)]
    [switch]$SkipExisting,
    
    [Parameter(Mandatory=$false)]
    [switch]$Force,

    [Parameter(Mandatory=$false)]
    [string]$SingleFolderName = "",

    [Parameter(Mandatory=$false)]
    [string]$FolderNames = "",

    # Build the packages with the app's own packager (New-IntuneWinPackage,
    # dot-sourced with the step helpers) instead of IntuneWinAppUtil.exe.
    [Parameter(Mandatory=$false)]
    [switch]$BuiltIn,

    # The setup file chosen for an app (JSON: { "<folder name>": "<path in its folder>" }) - e.g. one in a subfolder.
    # Without one, the best installer at the top of the folder is taken (Find-BestInstaller).
    [Parameter(Mandatory=$false)]
    [string]$SetupFiles = ""
)

$ErrorActionPreference = "Stop"

#region Tool Download
function Get-CertificateOrganization([string]$Subject) {
    # The O= values of a certificate subject, read field by field (2.38.71): a comma or "O=" inside another field's
    # quoted value stays part of that value - a subject like CN="x, O=Vendor", O=Someone gives only "Someone".
    $fields = New-Object System.Collections.Generic.List[string]; $cur = New-Object System.Text.StringBuilder; $quoted = $false
    for ($i = 0; $i -lt $Subject.Length; $i++) {
        $c = $Subject[$i]
        if ($c -eq '"') { $quoted = -not $quoted; [void]$cur.Append($c) }
        elseif ($c -eq '\' -and $i + 1 -lt $Subject.Length) { $i++; [void]$cur.Append($c).Append($Subject[$i]) }
        elseif (($c -eq ',' -or $c -eq '+') -and -not $quoted) { $fields.Add($cur.ToString()); [void]$cur.Clear() }
        else { [void]$cur.Append($c) }
    }
    $fields.Add($cur.ToString())
    foreach ($f in $fields) {
        $t = $f.Trim()
        if ($t -cmatch '^O=(.*)$') { $v = $Matches[1].Trim(); if ($v.Length -ge 2 -and $v.StartsWith('"') -and $v.EndsWith('"')) { $v = $v.Substring(1, $v.Length - 2).Replace('""', '"') }; $v }
    }
}

function Test-SignedByMicrosoft($Signature) {
    # A valid signature whose signer has exactly one organisation, "Microsoft Corporation".
    if (-not $Signature -or [string]$Signature.Status -ne 'Valid' -or -not $Signature.SignerCertificate) { return $false }
    $orgs = @(Get-CertificateOrganization ([string]$Signature.SignerCertificate.Subject))
    return ($orgs.Count -eq 1 -and $orgs[0] -ceq 'Microsoft Corporation')
}

function Download-IntuneWinAppUtil {
    param([string]$DestinationPath)
    
    Write-Host "IntuneWinAppUtil.exe not found. Downloading..." -ForegroundColor Yellow
    
    $ToolFolder = Split-Path $DestinationPath -Parent
    if (-not (Test-Path -LiteralPath $ToolFolder)) {
        New-Item -ItemType Directory -Path $ToolFolder -Force | Out-Null
    }
    
    $DownloadUrl = "https://github.com/microsoft/Microsoft-Win32-Content-Prep-Tool/archive/refs/heads/master.zip"
    # Unique names: fixed ones in %TEMP% could be prepared in advance by
    # anything else running as this user.
    $tempTag = [guid]::NewGuid().ToString("N")
    $ZipPath = Join-Path $env:TEMP "IntuneWinAppUtil_$tempTag.zip"
    $ExtractPath = Join-Path $env:TEMP "IntuneWinAppUtil_Extract_$tempTag"
    
    try {
        Write-Host "  Downloading from GitHub..." -ForegroundColor Gray
        
        $ProgressPreference = 'SilentlyContinue'
        Invoke-WebRequest -Uri $DownloadUrl -OutFile $ZipPath -UseBasicParsing
        $ProgressPreference = 'Continue'
        
        if (-not (Test-Path -LiteralPath $ZipPath)) {
            throw "Download failed - zip file not found"
        }
        
        Write-Host "  Extracting..." -ForegroundColor Gray
        
        if (Test-Path -LiteralPath $ExtractPath) {
            Remove-Item -LiteralPath $ExtractPath -Recurse -Force
        }
        
        Expand-Archive -Path $ZipPath -DestinationPath $ExtractPath -Force
        
        $ExeFile = Get-ChildItem -LiteralPath $ExtractPath -Filter "IntuneWinAppUtil.exe" -Recurse | Select-Object -First 1
        
        if (-not $ExeFile) {
            throw "IntuneWinAppUtil.exe not found in downloaded package"
        }
        # Downloaded from a branch, not a pinned release, and run on every
        # package - only a file Microsoft signed is kept.
        $Signature = Get-AuthenticodeSignature -LiteralPath $ExeFile.FullName
        if (-not (Test-SignedByMicrosoft $Signature)) {
            throw "The downloaded IntuneWinAppUtil.exe isn't validly signed by Microsoft (signature: $($Signature.Status)). Download it yourself from github.com/microsoft/Microsoft-Win32-Content-Prep-Tool and put it at $DestinationPath."
        }
        
        Write-Host "  Installing to: $DestinationPath" -ForegroundColor Gray
        Copy-Item -LiteralPath $ExeFile.FullName -Destination $DestinationPath -Force
        
        Remove-Item -LiteralPath $ZipPath -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $ExtractPath -Recurse -Force -ErrorAction SilentlyContinue
        
        if (Test-Path -LiteralPath $DestinationPath) {
            Write-Host "  Successfully installed!" -ForegroundColor Green
            return $true
        } else {
            throw "Installation failed"
        }
    }
    catch {
        Write-Host "  [FAILED] $($_.Exception.Message)" -ForegroundColor Red
        if (Test-Path -LiteralPath $ZipPath) { Remove-Item -LiteralPath $ZipPath -Force -ErrorAction SilentlyContinue }
        if (Test-Path -LiteralPath $ExtractPath) { Remove-Item -LiteralPath $ExtractPath -Recurse -Force -ErrorAction SilentlyContinue }
        return $false
    }
}
#endregion

#region Installer Functions
# The package's content: every file of the app's folder, subfolders too (the installer's transforms, config files,
# the Uninstall.ps1 an EXE app gets) - but no .intunewin built before, which would otherwise end up inside the next.
function Copy-PackageSource {
    param([string]$From, [string]$To)
    $sep = [System.IO.Path]::DirectorySeparatorChar
    $root = [System.IO.Path]::GetFullPath($From).TrimEnd($sep) + $sep
    # Without the tool's own files (2.38.99): a package built before, and the list of the files it was built from.
    foreach ($f in @(Get-ChildItem -LiteralPath $From -Recurse -File -Force -ErrorAction Stop | Where-Object { $_.Name -notmatch '(?i)\.intunewin(\.files\.json)?$' })) {
        $rel = $f.FullName.Substring($root.Length)
        $dest = Join-Path $To $rel
        $dir = Split-Path -Parent $dest
        if (-not (Test-Path -LiteralPath $dir)) { [void](New-Item -ItemType Directory -Path $dir -Force) }
        Copy-Item -LiteralPath $f.FullName -Destination $dest -Force
    }
}

# The setup file chosen for a folder, if it is a file inside that folder: @{ File; Rel }, else $null.
function Get-ChosenSetupFile {
    param($Folder, [hashtable]$Map)
    if (-not $Map -or -not $Map.ContainsKey($Folder.Name)) { return $null }
    $sep = [System.IO.Path]::DirectorySeparatorChar
    $rel = ([string]$Map[$Folder.Name]) -replace '[\\/]+', $sep
    # No root and no '..' at all (even one that leads back in) - only a plain path inside the folder.
    if (-not $rel -or [System.IO.Path]::IsPathRooted($rel) -or $rel -match '(^|[\\/])\.\.?([\\/]|$)') { return $null }
    $root = [System.IO.Path]::GetFullPath($Folder.FullName).TrimEnd($sep) + $sep
    $full = [System.IO.Path]::GetFullPath((Join-Path $Folder.FullName $rel))
    if (-not $full.StartsWith($root, [System.StringComparison]::OrdinalIgnoreCase) -or -not (Test-Path -LiteralPath $full -PathType Leaf)) { return $null }
    return @{ File = (Get-Item -LiteralPath $full); Rel = $full.Substring($root.Length) }
}

function Find-BestInstaller {
    param([string]$FolderPath)
    
    # Not an uninstaller ("Uninstall.exe" matched "install" below).
    $Installers = @(Get-ChildItem -LiteralPath $FolderPath -File | Where-Object {
        $_.Extension -match '\.(exe|msi)$' -and $_.Name -notmatch '(?i)^unins|uninstall'
    })
    
    if ($Installers.Count -eq 0) { return $null }
    if ($Installers.Count -eq 1) { return $Installers[0] }

    # Prefer setup files with x64 in name
    $SetupX64 = $Installers | Where-Object { $_.Name -match '(setup|install)' -and $_.Name -match '(x64|64bit|amd64|win64)' } | Select-Object -First 1
    if ($SetupX64) { return $SetupX64 }

    # Then any setup file
    $Setup = $Installers | Where-Object { $_.Name -match '(setup|install)' } | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if ($Setup) { return $Setup }

    # Then MSI x64
    $MsiX64 = $Installers | Where-Object { $_.Extension -eq '.msi' -and $_.Name -match '(x64|64bit|amd64|win64)' } | Select-Object -First 1
    if ($MsiX64) { return $MsiX64 }

    # Then any MSI
    $Msi = $Installers | Where-Object { $_.Extension -eq '.msi' } | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if ($Msi) { return $Msi }

    # Then EXE x64
    $ExeX64 = $Installers | Where-Object { $_.Extension -eq '.exe' -and $_.Name -match '(x64|64bit|amd64|win64)' } | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if ($ExeX64) { return $ExeX64 }

    # Then newest file
    $Newest = $Installers | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if ($Newest) { return $Newest }

    # Finally largest file
    return $Installers | Sort-Object Length -Descending | Select-Object -First 1
}

function Get-AppNameFromFile {
    param([string]$FileName)
    
    $Name = $FileName -replace '\.(exe|msi|ps1)$', ''
    $Name = $Name -replace '^(install|uninstall|detect)-', ''
    $Name = $Name -replace '[-_](x64|x86|64bit|32bit|amd64|win64|win32)', ''
    $Name = $Name -replace '[-_](setup|install|installer)', ''
    $Name = $Name -replace '[-_]v?\d+(\.\d+)*', ''
    $Name = $Name -replace 'Standalone|Enterprise', ''
    $Name = $Name -replace '[-_]+', ' '
    $Name = $Name.Trim()
    
    if ([string]::IsNullOrWhiteSpace($Name)) {
        return $FileName
    }
    
    return (Get-Culture).TextInfo.ToTitleCase($Name.ToLower())
}
#endregion

#region PowerShell Script Functions
function Get-AppNameFromScript {
    param([string]$ScriptPath)
    
    try {
        $Content = Get-Content -LiteralPath $ScriptPath -Raw -ErrorAction SilentlyContinue
        
        # Try to extract AppName from $AppConfig
        if ($Content -match '\$AppConfig\s*=\s*@\{[^}]*AppName\s*=\s*[''"]([^''"]+)[''"]') {
            return $Matches[1]
        }
        
        # Try to extract from WingetId
        if ($Content -match '\$AppConfig\s*=\s*@\{[^}]*WingetId\s*=\s*[''"]([^''"]+)[''"]') {
            $WingetId = $Matches[1]
            $Parts = $WingetId -split '\.'
            $AppPart = $Parts[-1]
            $Name = $AppPart -replace '[^a-zA-Z0-9\s]', ' '
            $Name = $Name.Trim()
            if ($Name) {
                return (Get-Culture).TextInfo.ToTitleCase($Name.ToLower())
            }
        }
        
        return $null
    }
    catch {
        return $null
    }
}

function Get-AppScope {
    param([string]$InstallScriptPath)
    
    try {
        $Content = Get-Content -LiteralPath $InstallScriptPath -Raw -ErrorAction SilentlyContinue
        
        if ($Content -match '\$AppConfig\s*=\s*@\{[^}]*Scope\s*=\s*[''"]([^''"]*)[''"]') {
            $Scope = $Matches[1]
            
            if ([string]::IsNullOrWhiteSpace($Scope)) {
                return ""
            }
            
            return $Scope
        }
        
        return ""
    }
    catch {
        return ""
    }
}

function Test-ScriptValidity {
    param([string]$ScriptPath)
    
    if (-not (Test-Path -LiteralPath $ScriptPath)) {
        return $false
    }
    
    try {
        $Errors = $null
        $Content = Get-Content -LiteralPath $ScriptPath -Raw
        $null = [System.Management.Automation.PSParser]::Tokenize($Content, [ref]$Errors)
        return ($Errors.Count -eq 0)
    }
    catch {
        return $false
    }
}
#endregion

#region Helper Functions
function Get-SafeFileName {
    param([string]$Name)
    
    # Remove only characters that are invalid in Windows filenames: < > : " / \ | ? *
    $safeName = $Name -replace '[<>:"/\\|?*]', ''
    
    # Replace multiple spaces with single space, then spaces with hyphens
    $safeName = $safeName -replace '\s+', ' '
    $safeName = $safeName -replace '\s', '-'
    
    # Replace multiple hyphens/dots with single hyphen
    $safeName = $safeName -replace '[.-]+', '-'
    
    # Trim hyphens
    $safeName = $safeName.Trim('-')
    
    if ([string]::IsNullOrWhiteSpace($safeName)) {
        $safeName = "App-" + (Get-Random -Minimum 1000 -Maximum 9999)
    }
    
    return $safeName
}
#endregion

#region Main Script
# Only in a real console: on the server (Linux, no terminal) clear fails ("TERM environment variable not set") and its exit
# code stayed until the end - the job said "failed" although every package was built (2.38.17).
if ($Host.Name -eq 'ConsoleHost' -and ($env:TERM -or $IsWindows -or $PSVersionTable.PSEdition -eq 'Desktop')) { try { Clear-Host } catch { } }
$global:LASTEXITCODE = 0
# 2.38.70: what the web page shows as the log - a heading per part, no console banner.
Write-Host "=== Packaging ===" -ForegroundColor Cyan

if ($BuiltIn -and -not (Get-Command New-IntuneWinPackage -ErrorAction SilentlyContinue)) {
    Write-Host "The built-in packager isn't loaded - packaging with IntuneWinAppUtil.exe instead." -ForegroundColor Yellow
    $BuiltIn = $false
}
# Otherwise IntuneWinAppUtil.exe has to be there.
# Built in: nothing to say or fetch. Otherwise IntuneWinAppUtil.exe, downloaded when it isn't there yet.
if ($BuiltIn) { }
elseif (-not (Test-Path -LiteralPath $ToolPath)) {
    if (-not (Download-IntuneWinAppUtil -DestinationPath $ToolPath)) {
        Write-Host ""
        Write-Host "Failed to download IntuneWinAppUtil.exe automatically." -ForegroundColor Red
        Write-Host "Please download manually from:" -ForegroundColor Yellow
        Write-Host "https://github.com/Microsoft/Microsoft-Win32-Content-Prep-Tool/releases" -ForegroundColor Yellow
        exit 1
    }
    Write-Host ""
}

# Validate input folder
if (-not (Test-Path -LiteralPath $InputFolder)) {
    Write-Host "Error: Input folder not found: $InputFolder" -ForegroundColor Red
    exit 1
}

# Determine if using central output folder or per-app folders
$UseCentralOutput = -not [string]::IsNullOrWhiteSpace($OutputFolder)

if ($UseCentralOutput) {
    # Create central output folder if needed
    if (-not (Test-Path -LiteralPath $OutputFolder)) {
        New-Item -ItemType Directory -Path $OutputFolder -Force | Out-Null
    }
}

Write-Host "Packages folder: $InputFolder" -ForegroundColor Gray
if ($UseCentralOutput) { Write-Host "Packages go to: $OutputFolder" -ForegroundColor Gray }


# Find all apps (installers or scripts)
$AppsToProcess = @()

if ($Recursive) {
    $AllFolders = Get-ChildItem -LiteralPath $InputFolder -Recurse -Directory
} else {
    $AllFolders = Get-ChildItem -LiteralPath $InputFolder -Directory
}

if ($SingleFolderName) {
    $AllFolders = @($AllFolders | Where-Object { $_.Name -eq $SingleFolderName })
    if ($AllFolders.Count -eq 0) {
        Write-Host "Error: Folder '$SingleFolderName' not found under $InputFolder" -ForegroundColor Red
        exit 1
    }
}
elseif ($FolderNames) {
    $wantedNames = @($FolderNames -split '\|' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    $AllFolders = @($AllFolders | Where-Object { $wantedNames -contains $_.Name })
    if ($AllFolders.Count -eq 0) {
        Write-Host "Error: None of the requested folders were found under $InputFolder" -ForegroundColor Red
        exit 1
    }
    # One that isn't there is said and counted as failed (2.80.86) - it was left out, and the build called done.
    $MissingFolders = @($wantedNames | Where-Object { @($AllFolders | ForEach-Object { $_.Name }) -notcontains $_ })
}

$SetupFileMap = @{}
if ($SetupFiles) {
    try { foreach ($p in @(($SetupFiles | ConvertFrom-Json).PSObject.Properties)) { if ($p.Value) { $SetupFileMap[[string]$p.Name] = [string]$p.Value } } }
    catch { Write-Host "  The chosen setup files couldn't be read - each folder's best installer is taken." -ForegroundColor Yellow }
}

foreach ($Folder in $AllFolders) {
    # Check for PowerShell script (install.ps1)
    # Its name as it is on disk (2.38.49): Install.ps1 and install.ps1 are two names on Linux (the server version) -
    # a fixed "install.ps1" left the build looking for a file that wasn't there.
    $InstallScript = @(Get-ChildItem -LiteralPath $Folder.FullName -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -ieq 'install.ps1' }) | Select-Object -First 1
    # A setup file chosen for this app (the catalog's setupFile - one in a subfolder too) comes first.
    $Chosen = Get-ChosenSetupFile -Folder $Folder -Map $SetupFileMap

    if ($Chosen) {
        $AppsToProcess += [PSCustomObject]@{
            Type             = "Installer"
            FolderName       = $Folder.Name
            FolderPath       = $Folder.FullName
            AppName          = $Folder.Name
            Scope            = "machine"
            SourceFile       = $Chosen.File
            SourceFileName   = $Chosen.Rel
            UninstallScript  = $null
            DetectScript     = $null
            HasUninstall     = $false
            HasDetect        = $false
        }
    }
    elseif ($InstallScript) {
        # PowerShell-based WinGet app
        $AppName = Get-AppNameFromScript -ScriptPath $InstallScript.FullName
        
        if (-not $AppName) {
            $AppName = $Folder.Name
        }
        
        $Scope = Get-AppScope -InstallScriptPath $InstallScript.FullName
        
        $UninstallScript = @(Get-ChildItem -LiteralPath $Folder.FullName -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -ieq 'uninstall.ps1' }) | Select-Object -First 1
        $DetectScript = @(Get-ChildItem -LiteralPath $Folder.FullName -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -ieq 'detect.ps1' }) | Select-Object -First 1
        
        $AppsToProcess += [PSCustomObject]@{
            Type             = "Script"
            FolderName       = $Folder.Name
            FolderPath       = $Folder.FullName
            AppName          = $AppName
            Scope            = $Scope
            SourceFile       = $InstallScript
            SourceFileName   = $InstallScript.Name
            UninstallScript  = $UninstallScript
            DetectScript     = $DetectScript
            HasUninstall     = ($null -ne $UninstallScript)
            HasDetect        = ($null -ne $DetectScript)
        }
    }
    else {
        # Check for traditional installer
        $Installer = Find-BestInstaller -FolderPath $Folder.FullName
        
        if ($Installer) {
            $AppName = Get-AppNameFromFile -FileName $Installer.Name
            
            # Use folder name as fallback
            if ($AppName -eq $Installer.Name) {
                $AppName = $Folder.Name
            }
            
            $AppsToProcess += [PSCustomObject]@{
                Type             = "Installer"
                FolderName       = $Folder.Name
                FolderPath       = $Folder.FullName
                AppName          = $AppName
                Scope            = "machine"
                SourceFile       = $Installer
                SourceFileName   = $Installer.Name
                UninstallScript  = $null
                DetectScript     = $null
                HasUninstall     = $false
                HasDetect        = $false
            }
        }
    }
}

if ($AppsToProcess.Count -eq 0) {
    Write-Host "No apps found!" -ForegroundColor Red
    Write-Host ""
    Write-Host "Expected structures:" -ForegroundColor Yellow
    Write-Host ""
    Write-Host "  PowerShell Scripts:" -ForegroundColor Cyan
    Write-Host "    $InputFolder\" -ForegroundColor Gray
    Write-Host "      AppName1\        <-- Folder with scripts" -ForegroundColor Gray
    Write-Host "        install.ps1    <-- Required" -ForegroundColor Gray
    Write-Host "        uninstall.ps1  <-- Optional" -ForegroundColor Gray
    Write-Host "        detect.ps1     <-- Optional" -ForegroundColor Gray
    Write-Host ""
    Write-Host "  Traditional Installers:" -ForegroundColor Cyan
    Write-Host "    $InputFolder\" -ForegroundColor Gray
    Write-Host "      Chrome\          <-- Folder with installer" -ForegroundColor Gray
    Write-Host "        setup.exe      <-- .exe or .msi file" -ForegroundColor Gray
    exit 1
}

$InstallerCount = ($AppsToProcess | Where-Object { $_.Type -eq "Installer" }).Count
$ScriptCount = ($AppsToProcess | Where-Object { $_.Type -eq "Script" }).Count

Write-Host "$($AppsToProcess.Count) app(s) to package: $InstallerCount with an installer, $ScriptCount script app(s)." -ForegroundColor Gray

$SuccessCount = 0
$FailCount = 0
foreach ($m in @($MissingFolders | Where-Object { $_ })) { Write-Host "  [FAILED] $($m): no such folder in $InputFolder" -ForegroundColor Red; $FailCount++ }
$SkipCount = 0
$Results = @()
$Counter = 0

foreach ($App in $AppsToProcess) {
    $Counter++
    
    Write-Host ""
    Write-Host "=== $($App.AppName) ($Counter of $($AppsToProcess.Count)) ===" -ForegroundColor Yellow
    if ($App.Type -eq "Script") {
        $have = @('install') + @(if ($App.UninstallScript) { 'uninstall' }) + @(if ($App.DetectScript) { 'detection' })
        Write-Host "  Script app: $($have -join ', ') script$(if ($have.Count -ne 1) { 's' })" -ForegroundColor Gray

        # Validate script syntax
        $scriptsToCheck = @($App.SourceFile.FullName)
        if ($App.UninstallScript) { $scriptsToCheck += $App.UninstallScript.FullName }
        if ($App.DetectScript) { $scriptsToCheck += $App.DetectScript.FullName }
        
        $AllValid = $true
        foreach ($ScriptPath in $scriptsToCheck) {
            if (-not (Test-ScriptValidity -ScriptPath $ScriptPath)) {
                Write-Host "  ERROR: Invalid syntax in $([System.IO.Path]::GetFileName($ScriptPath))" -ForegroundColor Red
                $AllValid = $false
            }
        }
        
        if (-not $AllValid) {
            $FailCount++
            Write-Host ""
            continue
        }
    }
    
    # Generate output filename
    # By its folder, however it is built (2.80.86): named after the installer, an older package named after the folder stayed
    # beside it - and that one was sent.
    $SafeAppName = Get-SafeFileName -Name $App.FolderName
    $OutputFileName = "$SafeAppName.intunewin"
    
    # Determine final output path - either central folder or app's source folder
    if ($UseCentralOutput) {
        $FinalOutputPath = Join-Path $OutputFolder $OutputFileName
    } else {
        $FinalOutputPath = Join-Path $App.FolderPath $OutputFileName
    }
    
    # Check if package already exists
    if ((Test-Path -LiteralPath $FinalOutputPath) -and $SkipExisting -and -not $Force) {
        $ExistingFile = Get-Item -LiteralPath $FinalOutputPath
        $SourceModified = $App.SourceFile.LastWriteTime
        
        if ($SourceModified -le $ExistingFile.LastWriteTime) {
            Write-Host "  Package exists and is up-to-date - Skipping" -ForegroundColor DarkGray
            $SkipCount++
            Write-Host ""
            continue
        }
        Write-Host "  Repackaging (source newer than package)" -ForegroundColor Yellow
    }
    
    if ((Test-Path -LiteralPath $FinalOutputPath) -and -not $Force -and -not $SkipExisting) {
        Write-Host "  WARNING: Package exists, use -Force to overwrite" -ForegroundColor Yellow
        $SkipCount++
        Write-Host ""
        continue
    }
    
    $TempSourceFolder = $null; $TempOutputFolder = $null
    
    try {
        # Create a unique temporary output folder for this app
        $TempOutputFolder = Join-Path $env:TEMP ("IntunePackaging_Output_" + (Get-Random))
        New-Item -ItemType Directory -Path $TempOutputFolder -Force | Out-Null
        
        # The app's whole folder, copied without any .intunewin built before (installers and scripts alike).
        $TempSourceFolder = Join-Path $env:TEMP ("IntunePackaging_Source_" + (Get-Random))
        New-Item -ItemType Directory -Path $TempSourceFolder -Force | Out-Null
        # What goes in, listed as it is now (2.38.99) - kept next to the package, so a later change to the folder (a file
        # added, removed, or replaced by an older copy) shows it needs building again.
        $SourceList = if (Get-Command Get-PackageSourceManifest -ErrorAction SilentlyContinue) { try { @(Get-PackageSourceManifest $App.FolderPath) } catch { $null } } else { $null }
        Copy-PackageSource -From $App.FolderPath -To $TempSourceFolder
        $PackageSourceFolder = $TempSourceFolder
        $SetupFile = $App.SourceFileName
        
        if ($BuiltIn) {
            # The app's own packager - same output as the tool: <setupfile>.intunewin in the temp output folder.
            $ToolTimer = [System.Diagnostics.Stopwatch]::StartNew()
            try {
                [void](New-IntuneWinPackage -SourceFolder $PackageSourceFolder -SetupFile $SetupFile -OutputPath (Join-Path $TempOutputFolder ([System.IO.Path]::GetFileNameWithoutExtension($SetupFile) + '.intunewin')))
                $ExitCode = 0
                Write-Host "  Built from $SetupFile in $($ToolTimer.ElapsedMilliseconds) ms" -ForegroundColor DarkGray
            }
            catch {
                $ExitCode = 1
                Write-Host "  [FAILED] Building from $SetupFile`: $($_.Exception.Message)" -ForegroundColor Red
            }
        }
        else {
        # Build arguments for IntuneWinAppUtil - use temp output folder
        $ToolArgs = @(
            "-c", "`"$PackageSourceFolder`"",
            "-s", "`"$SetupFile`"",
            "-o", "`"$TempOutputFolder`"",
            "-q"
        )
        
        # Convert relative path to absolute path for ProcessStartInfo
        if (-not [System.IO.Path]::IsPathRooted($ToolPath)) {
            $ToolFullPath = Join-Path $PSScriptRoot $ToolPath
        } else {
            $ToolFullPath = $ToolPath
        }
        # Checked before every use, not only at download: the Tools folder can be a share others write to.
        $ToolSignature = Get-AuthenticodeSignature -LiteralPath $ToolFullPath
        if (-not (Test-SignedByMicrosoft $ToolSignature)) {
            throw "$ToolFullPath isn't validly signed by Microsoft (signature: $($ToolSignature.Status)) - not run. Delete it and download the packaging tool again."
        }
        
        # Run packaging tool - its own output is only shown when it fails
        $ProcessInfo = New-Object System.Diagnostics.ProcessStartInfo
        $ProcessInfo.FileName = $ToolFullPath
        $ProcessInfo.Arguments = $ToolArgs -join " "
        $ProcessInfo.RedirectStandardError = $true
        $ProcessInfo.RedirectStandardOutput = $true
        $ProcessInfo.UseShellExecute = $false
        $ProcessInfo.CreateNoWindow = $true
        
        $ToolTimer = [System.Diagnostics.Stopwatch]::StartNew()
        $Process = New-Object System.Diagnostics.Process
        $Process.StartInfo = $ProcessInfo
        $Process.Start() | Out-Null
        # Read both streams while it runs - waiting first could deadlock once
        # the tool fills an output pipe
        $ToolStdout = $Process.StandardOutput.ReadToEndAsync()
        $ToolStderr = $Process.StandardError.ReadToEndAsync()
        # 30 minutes at most - a packaging tool that hangs would otherwise hold the step forever.
        if (-not $Process.WaitForExit(1800000)) {
            try { $Process.Kill() } catch { }
            throw "IntuneWinAppUtil.exe didn't finish within 30 minutes - stopped."
        }
        $ToolTimer.Stop()
        
        $ExitCode = $Process.ExitCode
        $ToolTook = if ($ToolTimer.ElapsedMilliseconds -lt 1000) { "$($ToolTimer.ElapsedMilliseconds) ms" } else { "$([Math]::Round($ToolTimer.ElapsedMilliseconds / 1000.0, 1).ToString([System.Globalization.CultureInfo]::InvariantCulture)) s" }
        $ToolCommand = "$([System.IO.Path]::GetFileName($ToolFullPath)) $($ProcessInfo.Arguments)"
        if ($ExitCode -eq 0) {
            Write-Host "  [RUN] $ToolCommand -> OK ($ToolTook)" -ForegroundColor DarkGray
        }
        else {
            Write-Host "  [RUN] $ToolCommand -> FAILED ($ToolTook): exit code $ExitCode" -ForegroundColor Red
            $ToolOutput = @(("$($ToolStdout.GetAwaiter().GetResult())`n$($ToolStderr.GetAwaiter().GetResult())" -split "`r?`n") | Where-Object { $_.Trim() })
            foreach ($ToolLine in ($ToolOutput | Select-Object -Last 15)) { Write-Host "    $ToolLine" -ForegroundColor Gray }
        }
        }
        
        # Clean up the temp source folder
        if ($TempSourceFolder -and (Test-Path -LiteralPath $TempSourceFolder)) {
            Remove-Item -LiteralPath $TempSourceFolder -Recurse -Force -ErrorAction SilentlyContinue
        }
        
        if ($ExitCode -eq 0) {
            # IntuneWinAppUtil creates "<setupfile>.intunewin" in the temp output folder
            $CreatedFile = Get-ChildItem -LiteralPath $TempOutputFolder -Filter "*.intunewin" -File | Select-Object -First 1

            if ($CreatedFile) {
                # Remove existing file if it exists
                if (Test-Path -LiteralPath $FinalOutputPath) {
                    Remove-Item -LiteralPath $FinalOutputPath -Force
                }
                
                # Move to final location with correct name
                Move-Item -LiteralPath $CreatedFile.FullName -Destination $FinalOutputPath -Force
                $saved = $false
                if ($null -ne $SourceList -and (Get-Command Save-PackageSourceManifest -ErrorAction SilentlyContinue)) {
                    try { Save-PackageSourceManifest -PackagePath $FinalOutputPath -Files $SourceList; $saved = $true } catch { Write-Host "  (The list of its files couldn't be kept: $($_.Exception.Message))" -ForegroundColor DarkGray }
                }
                # No new list (2.38.103): the one of the build before goes - the new package isn't judged against old files.
                if (-not $saved) { Remove-Item -LiteralPath "$FinalOutputPath.files.json" -Force -ErrorAction SilentlyContinue }
                
                # Clean up temp output folder
                Remove-Item -LiteralPath $TempOutputFolder -Recurse -Force -ErrorAction SilentlyContinue
                
                $Size = [math]::Round((Get-Item -LiteralPath $FinalOutputPath).Length / 1KB, 2)
                
                # Show relative path if in app folder, otherwise full path
                if ($UseCentralOutput) {
                    $DisplayPath = $OutputFileName
                } else {
                    $DisplayPath = Join-Path $App.FolderName $OutputFileName
                }
                
                Write-Host "  [OK] $DisplayPath ($Size KB)" -ForegroundColor Green
                
                $SuccessCount++
                
                $Results += [PSCustomObject]@{
                    Type         = $App.Type
                    App          = $App.AppName
                    Folder       = $App.FolderName
                    Scope        = $App.Scope
                    HasUninstall = $App.HasUninstall
                    HasDetect    = $App.HasDetect
                    Status       = "Success"
                    Package      = $OutputFileName
                    Location     = if ($UseCentralOutput) { $OutputFolder } else { $App.FolderPath }
                    SizeKB       = $Size
                }
            }
            else {
                Write-Host "  [FAILED] No .intunewin was made" -ForegroundColor Red
                
                # Clean up temp folder
                if (Test-Path -LiteralPath $TempOutputFolder) {
                    Remove-Item -LiteralPath $TempOutputFolder -Recurse -Force -ErrorAction SilentlyContinue
                }
                
                $FailCount++
                
                $Results += [PSCustomObject]@{
                    Type         = $App.Type
                    App          = $App.AppName
                    Folder       = $App.FolderName
                    Scope        = $App.Scope
                    HasUninstall = $App.HasUninstall
                    HasDetect    = $App.HasDetect
                    Status       = "Failed"
                    Package      = ""
                    Location     = ""
                    SizeKB       = 0
                }
            }
        }
        else {
            Write-Host "  [FAILED] The packager ended with exit code $ExitCode" -ForegroundColor Red
            
            # Clean up temp folder
            if (Test-Path -LiteralPath $TempOutputFolder) {
                Remove-Item -LiteralPath $TempOutputFolder -Recurse -Force -ErrorAction SilentlyContinue
            }
            
            $FailCount++
            
            $Results += [PSCustomObject]@{
                Type         = $App.Type
                App          = $App.AppName
                Folder       = $App.FolderName
                Scope        = $App.Scope
                HasUninstall = $App.HasUninstall
                HasDetect    = $App.HasDetect
                Status       = "Failed"
                Package      = ""
                Location     = ""
                SizeKB       = 0
            }
        }
    }
    catch {
        Write-Host "  [FAILED] $($_.Exception.Message)" -ForegroundColor Red
        $FailCount++
    }
    finally {
        # The copy of the installer and the tool's output folder go on every path, not only when all went well.
        foreach ($tmp in @($TempSourceFolder, $TempOutputFolder)) { if ($tmp -and (Test-Path -LiteralPath $tmp)) { Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue } }
    }
    
    Write-Host ""
}

# Summary - one line.
Write-Host ""
Write-Host "=== Done ===" -ForegroundColor Cyan
$tag = if ($FailCount) { '[FAILED]' } elseif ($SuccessCount) { '[OK]' } else { '[INFO]' }
Write-Host "$tag $SuccessCount built, $FailCount failed, $SkipCount skipped (of $($AppsToProcess.Count))." -ForegroundColor $(if ($FailCount) { 'Red' } else { 'Green' })

#endregion
# The result is the exit code: failed only when a package failed - never a leftover code of some tool run on the way.
exit $(if ($FailCount -gt 0) { 1 } else { 0 })
