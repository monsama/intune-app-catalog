# ---------------------------------------------------------------- Intune App Catalog: ImageGlass as default for HEIC
# "ImageGlass as default for HEIC" in the starter set (2.80.8): iPhone photos (.heic, .heif) open in ImageGlass for
# everyone on the PC - Windows' own viewer needs the HEVC codec for them, which isn't free to deploy.
#   Each user  - ImageGlass registers itself for the formats (ImageGlass.exe --ig-set-default-viewer, its own command;
#                as an MSIX package it can only do that per user) - a scheduled task at every sign-in, a minute late,
#                so the package is set up for the user first.
#   The PC     - Windows' default associations policy (a small XML file under Program Files) makes ImageGlass the default
#                for the formats at each sign-in. Users can open a file with something else; the default comes back.
# Needs ImageGlass (its dependency - Intune installs it first). The policy holds one file per PC: when another one is
# set already (an organisation's own defaults), this stops and says so in its log - the two would have to be one file.
# Install.ps1, Uninstall.ps1 and the detection script are the same text: $Action says which part runs.
# Log: C:\ProgramData\Microsoft\IntuneManagementExtension\Logs\IntuneAppCatalog-ImageGlassDefault.log

$SettingsVersion = '1'
# 2.80.47: set once per PC - a newer version of this script doesn't set it again; one more round does ("Apply again on
# all PCs..." on its page).
$RolloutRound = 1
$Extensions = @('.heic', '.heif')
$MarkerKey = 'HKLM:\SOFTWARE\IntuneAppCatalog\Setup\ImageGlassDefault'
$PolicyKey = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System'
$PolicyName = 'DefaultAssociationsConfiguration'
# 2.80.87 (security): under Program Files, where only administrators write - it was in ProgramData, where any user can make
# the folder first and then change what opens which file for everyone on the PC. $OldXmlFile: that one, replaced and removed.
$XmlFile = Join-Path $(if ($env:ProgramFiles) { $env:ProgramFiles } else { 'C:\Program Files' }) 'IntuneAppCatalog\ImageGlassDefaultAssociations.xml'
$OldXmlFile = Join-Path $(if ($env:ProgramData) { $env:ProgramData } else { 'C:\ProgramData' }) 'IntuneAppCatalog\ImageGlassDefaultAssociations.xml'
$TaskName = 'IntuneAppCatalog-ImageGlassDefault'
$LogFile = Join-Path $(if ($env:ProgramData) { $env:ProgramData } else { [System.IO.Path]::GetTempPath() }) 'Microsoft\IntuneManagementExtension\Logs\IntuneAppCatalog-ImageGlassDefault.log'

function Write-DefaultLog([string]$Text) {
    if ($Action -eq 'Detect') { return }
    try { Add-Content -LiteralPath $LogFile -Value ('{0} {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Text) -Encoding UTF8 } catch { $null = $_ }
}

function Get-PolicyFile {
    try { [string](Get-ItemProperty -LiteralPath $PolicyKey -Name $PolicyName -ErrorAction Stop).$PolicyName } catch { '' }
}

# ---------------------------------------------------------------- detection: this version set, the policy on our file
if ($Action -eq 'Detect') {
    $v = try { [string](Get-ItemProperty -LiteralPath $MarkerKey -Name Version -ErrorAction Stop).Version } catch { '' }
    $task = Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
    $round = try { [string](Get-ItemProperty -LiteralPath $MarkerKey -Name Round -ErrorAction Stop).Round } catch { '' }
    if ($v -and $(if ($round) { $round } else { '1' }) -eq [string]$RolloutRound -and (Get-PolicyFile) -eq $XmlFile -and (Test-Path -LiteralPath $XmlFile) -and $task) {
        Write-Output "ImageGlass is the default for $($Extensions -join ', ')."; exit 0
    }
    exit 1
}

# ---------------------------------------------------------------- uninstall: the policy (when ours), the file, the task
if ($Action -eq 'Uninstall') {
    Write-DefaultLog '---- ImageGlass as default for HEIC: removed'
    Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction SilentlyContinue
    if ((Get-PolicyFile) -in $XmlFile, $OldXmlFile) { Remove-ItemProperty -LiteralPath $PolicyKey -Name $PolicyName -ErrorAction SilentlyContinue }
    Remove-Item -LiteralPath $XmlFile, $OldXmlFile -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $MarkerKey -Recurse -Force -ErrorAction SilentlyContinue
    # What each user has stays: ImageGlass registered, the default as it is now - they may have changed it since.
    exit 0
}

# ---------------------------------------------------------------- install
Write-DefaultLog "---- ImageGlass as default for HEIC $SettingsVersion ($($Extensions -join ', '))"
$pkg = @(Get-AppxProvisionedPackage -Online -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName -eq 'DuongDieuPhap.ImageGlass' }) +
    @(Get-AppxPackage -AllUsers -Name 'DuongDieuPhap.ImageGlass' -ErrorAction SilentlyContinue)
if (-not $pkg.Count) {
    # Intune installs the dependency first; not there yet (still installing): 1618 - Intune tries again shortly.
    Write-DefaultLog 'ImageGlass is not installed yet - Intune tries again (exit code 1618).'
    exit 1618
}
$current = Get-PolicyFile
if ($current -and $current -notin $XmlFile, $OldXmlFile) {
    Write-DefaultLog "Failed: another default associations file is set ($current) - Windows takes one per PC. Put ImageGlass's lines in that file, or remove it, then try again."
    exit 1
}
try {
    [void](New-Item -ItemType Directory -Path (Split-Path -Parent $XmlFile) -Force -ErrorAction Stop)
    $lines = foreach ($e in $Extensions) { "  <Association Identifier=""$e"" ProgId=""ImageGlass.AssocFile.$($e.TrimStart('.').ToUpperInvariant())"" ApplicationName=""ImageGlass"" />" }
    $xml = "<?xml version=""1.0"" encoding=""UTF-8""?>`r`n<DefaultAssociations>`r`n$($lines -join "`r`n")`r`n</DefaultAssociations>`r`n"
    [System.IO.File]::WriteAllText($XmlFile, $xml, (New-Object System.Text.UTF8Encoding($false)))
    if (-not (Test-Path -LiteralPath $PolicyKey)) { [void](New-Item -Path $PolicyKey -Force -ErrorAction Stop) }
    [void](New-ItemProperty -LiteralPath $PolicyKey -Name $PolicyName -Value $XmlFile -PropertyType String -Force -ErrorAction Stop)
    Remove-Item -LiteralPath $OldXmlFile -Force -ErrorAction SilentlyContinue
    Write-DefaultLog "  default associations policy: $XmlFile"
    # Each user at each sign-in, a minute late: ImageGlass registers itself (its own command, no window). Its alias
    # under the user's WindowsApps folder - %LOCALAPPDATA% is the user's when the task runs.
    $exe = '%LOCALAPPDATA%\Microsoft\WindowsApps\ImageGlass.exe'
    $act = New-ScheduledTaskAction -Execute $exe -Argument "--ig-set-default-viewer $($Extensions -join ';')"
    $trg = New-ScheduledTaskTrigger -AtLogOn; $trg.Delay = 'PT1M'
    $prn = New-ScheduledTaskPrincipal -GroupId 'S-1-5-32-545' -RunLevel Limited
    $set = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Minutes 5) -StartWhenAvailable
    [void](Register-ScheduledTask -TaskName $TaskName -Action $act -Trigger $trg -Principal $prn -Settings $set -Description 'Intune App Catalog: ImageGlass registers itself for HEIC/HEIF at each sign-in, so the default associations policy can make it the default.' -Force -ErrorAction Stop)
    Write-DefaultLog "  sign-in task: $TaskName (each user, a minute after signing in)"
}
catch {
    Write-DefaultLog "Failed: $($_.Exception.Message)"
    exit 1
}
if (-not (Test-Path -LiteralPath $MarkerKey)) { [void](New-Item -Path $MarkerKey -Force) }
[void](New-ItemProperty -LiteralPath $MarkerKey -Name 'Version' -Value $SettingsVersion -PropertyType String -Force)
[void](New-ItemProperty -LiteralPath $MarkerKey -Name 'Round' -Value ([string]$RolloutRound) -PropertyType String -Force)
[void](New-ItemProperty -LiteralPath $MarkerKey -Name 'Applied' -Value (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') -PropertyType String -Force)
Write-DefaultLog 'Done - ImageGlass becomes the default from the next sign-in (the one after, for a user who signs in for the first time).'
exit 0
