<#
.SYNOPSIS
    Packs a Winget app's installer (2.58.0): downloads the installer winget's manifest names, checks it against the
    manifest's SHA256 and its file type, puts Install-WingetPackage.ps1 beside it and builds the .intunewin. Writes a
    result JSON (success/error) to OutputResultPath, and next to the package a record of what it holds.
.DESCRIPTION
    Config: AppName, WingetId, Version, Url, Sha256, FileName, Script (Install-WingetPackage.ps1's text), Stage (the
    folder it is put together in), Package (the .intunewin), Record (its .json), OutputResultPath, Download (2.80.87: the
    server's own download functions as text - Invoke-WebHttpsGet and what it needs).
#>
param(
    [Parameter(Mandatory = $true)]
    [string]$ConfigPath
)

$ErrorActionPreference = "Stop"
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

function Write-Step { param([string]$Text) Write-Host ""; Write-Host "=== $Text ===" -ForegroundColor Cyan }
function Write-Result {
    param([bool]$Success, [string]$ErrorMessage)
    [pscustomobject]@{ success = $Success; error = $ErrorMessage } | ConvertTo-Json | Set-Content -LiteralPath $Config.OutputResultPath -Encoding UTF8
}

$Config = Get-Content -LiteralPath $ConfigPath -Raw -Encoding UTF8 | ConvertFrom-Json
try {
    if ([string]$Config.Url -notmatch '^https://') { throw "The installer's link isn't https - not downloaded." }
    if ([string]$Config.FileName -notmatch '^[A-Za-z0-9._-]{1,100}$' -or [string]$Config.FileName -notmatch '\.(msi|exe)$') { throw "'$($Config.FileName)' isn't a file name an installer can have here." }
    Write-Step "$($Config.AppName) $($Config.Version): the installer from winget's manifest"
    if (Test-Path -LiteralPath $Config.Stage) { Remove-Item -LiteralPath $Config.Stage -Recurse -Force }
    [void](New-Item -ItemType Directory -Path $Config.Stage -Force)
    $file = Join-Path $Config.Stage $Config.FileName
    Write-Host "  Downloading $($Config.Url)" -ForegroundColor Gray
    # 2.80.87 (security): only from public addresses, each redirect checked too, always https, 4 GB at most - anyone can
    # propose a manifest to winget, and its link could name an address in this server's own network.
    if (-not $Global:App) { $Global:App = @{} }
    if (-not (Get-Command Write-Log -ErrorAction SilentlyContinue)) { function Global:Write-Log([string]$Text) { Write-Host "  $Text" -ForegroundColor Gray } }
    . ([scriptblock]::Create([string]$Config.Download))
    [void](Invoke-WebHttpsGet -Uri $Config.Url -MaxBytes 4GB -OutFile $file -TimeoutSec 1800 -PublicOnly)
    $size = (Get-Item -LiteralPath $file).Length
    Write-Host "  $([Math]::Round($size / 1MB, 1)) MB" -ForegroundColor Gray
    $hash = (Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash.ToUpperInvariant()
    if ($hash -ne ([string]$Config.Sha256).ToUpperInvariant()) { throw "The download's SHA256 ($hash) isn't the one winget's manifest gives ($($Config.Sha256)) - the vendor may have replaced the file. Not packed." }
    Write-Host "  [OK] SHA256 as winget's manifest gives it" -ForegroundColor Green
    # Its first bytes must be an installer of its kind: an .msi a compound file, an .exe a program.
    $head = New-Object byte[] 8
    $fs = [System.IO.File]::OpenRead($file); try { [void]$fs.Read($head, 0, 8) } finally { $fs.Dispose() }
    $isMsi = $head[0] -eq 0xD0 -and $head[1] -eq 0xCF -and $head[2] -eq 0x11 -and $head[3] -eq 0xE0
    $isExe = $head[0] -eq 0x4D -and $head[1] -eq 0x5A
    if (($Config.FileName -match '\.msi$' -and -not $isMsi) -or ($Config.FileName -match '\.exe$' -and -not $isExe)) { throw "The download isn't the kind of installer its name says ($($Config.FileName)) - not packed." }
    [System.IO.File]::WriteAllText((Join-Path $Config.Stage 'Install-WingetPackage.ps1'), [string]$Config.Script, (New-Object System.Text.UTF8Encoding($true)))
    Write-Step "Building the package"
    if (Test-Path -LiteralPath $Config.Package) { Remove-Item -LiteralPath $Config.Package -Force }
    $built = New-IntuneWinPackage -SourceFolder $Config.Stage -SetupFile 'Install-WingetPackage.ps1' -OutputPath $Config.Package
    if (-not (Test-Path -LiteralPath $Config.Package)) { throw "The package wasn't built$(if ($built) { ": $built" })." }
    [ordered]@{ wingetId = [string]$Config.WingetId; version = [string]$Config.Version; url = [string]$Config.Url; sha256 = $hash; file = [string]$Config.FileName; scriptHash = [string]$Config.ScriptHash; built = (Get-Date).ToString('o') } | ConvertTo-Json | Set-Content -LiteralPath $Config.Record -Encoding UTF8
    Remove-Item -LiteralPath $Config.Stage -Recurse -Force -ErrorAction SilentlyContinue
    Write-Host "[OK] Packed: $([System.IO.Path]::GetFileName($Config.Package))" -ForegroundColor Green
    Write-Result -Success $true
}
catch {
    Remove-Item -LiteralPath $Config.Stage -Recurse -Force -ErrorAction SilentlyContinue
    Write-Host "[FAILED] $($_.Exception.Message)" -ForegroundColor Red
    Write-Result -Success $false -ErrorMessage $_.Exception.Message
    exit 1
}
