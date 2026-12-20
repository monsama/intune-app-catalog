# ---------------------------------------------------------------- Intune App Catalog: Windows set-up apps, shared part (2.60.0)
# What the set-up app above says ($SetupName, $SettingsVersion, $MarkerKey, $LogName; Invoke-SetupMachine,
# Set-SetupUserDefaults, Remove-SetupMachine) is applied here: to the PC, to the default profile (everyone who signs in
# for the first time) and to the profiles already on the PC (after they sign in again). Install.ps1, Uninstall.ps1 and
# the detection script are the same text: $Action says which part runs. Found = this version was applied.

$LogFile = Join-Path $(if ($env:ProgramData) { $env:ProgramData } else { [System.IO.Path]::GetTempPath() }) "Microsoft\IntuneManagementExtension\Logs\IntuneAppCatalog-$LogName.log"

function Write-SetupLog([string]$Text) {
    if ($Action -eq 'Detect') { return }
    try { Add-Content -LiteralPath $LogFile -Value ('{0} {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Text) -Encoding UTF8 } catch { $null = $_ }
}

$Script:SetupProtectedSaid = @{}
function Set-SetupValue([string]$Path, [string]$Name, $Value, [string]$Type = 'DWord', [string]$Protected = '') {
    # One registry value - said in the log when Windows refuses it, and the rest goes on. -Protected (2.80.17): what
    # to say instead when Windows protects it (the Widgets button in a profile already used - Windows' own guard) - once
    # per run, not a raw error for each profile.
    try {
        if (-not (Test-Path -LiteralPath $Path)) { [void](New-Item -Path $Path -Force -ErrorAction Stop) }
        [void](New-ItemProperty -LiteralPath $Path -Name $Name -Value $Value -PropertyType $Type -Force -ErrorAction Stop)
        return $true
    }
    catch {
        $denied = $_.Exception -is [System.UnauthorizedAccessException] -or $_.Exception.InnerException -is [System.UnauthorizedAccessException] -or [string]$_.FullyQualifiedErrorId -match 'Unauthorized'
        if ($Protected -and $denied) {
            if (-not $Script:SetupProtectedSaid.ContainsKey($Name)) { $Script:SetupProtectedSaid[$Name] = $true; Write-SetupLog "  $Protected" }
        }
        else { Write-SetupLog "  not set: $Path\$Name ($($_.Exception.Message))" }
        return $false
    }
}

function Test-SetupDone([string]$Was, [string]$WasRound, $Round) {
    # 2.80.47: done once it ran here in this round - whatever settings version it applied. A newer script (Update
    # scripts) doesn't run it again on a PC it set up before; only new PCs get the new version. One more $RolloutRound
    # ("Apply again on all PCs...") runs it once more everywhere. Set up before rounds existed: round 1.
    if (-not $Was) { return $false }
    return $(if ($WasRound) { $WasRound } else { '1' }) -eq $(if ($null -ne $Round -and [string]$Round) { [string]$Round } else { '1' })
}

function Test-SetupProfilesDue([string]$Was, $Overwrite) {
    # 2.80.31: the profiles already on the PC - the first time (no version applied yet), or with $OverwriteUsers on.
    # A higher $SettingsVersion alone leaves them as their users have them.
    return (-not $Was) -or ($Overwrite -eq $true)
}

function Invoke-SetupOnHive([string]$File, [string]$Label, $Context) {
    # A profile that isn't signed in: its registry file loaded for a moment, set, and unloaded again.
    # Not a link (2.38.85): the profile's own file only.
    $fi = Get-Item -LiteralPath $File -Force -ErrorAction SilentlyContinue
    if (-not $fi -or ($fi.Attributes -band [IO.FileAttributes]::ReparsePoint)) { Write-SetupLog "  $Label - its registry file isn't a plain file, left as it is"; return }
    $mount = 'IAC_' + [guid]::NewGuid().ToString('N').Substring(0, 8)
    & reg.exe load "HKU\$mount" $File 2>&1 | Out-Null
    if ($LASTEXITCODE -ne 0) { Write-SetupLog "  $Label - its profile couldn't be loaded (in use?), left as it is"; return }
    try { Set-SetupUserDefaults "Registry::HKEY_USERS\$mount" $Context; Write-SetupLog "  $Label - set" }
    finally {
        [gc]::Collect(); [gc]::WaitForPendingFinalizers()
        $unloaded = $false
        for ($i = 0; $i -lt 5; $i++) { & reg.exe unload "HKU\$mount" 2>&1 | Out-Null; if ($LASTEXITCODE -eq 0) { $unloaded = $true; break }; Start-Sleep -Seconds 1 }
        # Said (2.38.85): a profile left loaded can sign its user in with a temporary profile until the next restart.
        if (-not $unloaded) { Write-SetupLog "  $Label - its registry file couldn't be closed again (HKU\$mount) - a restart closes it" }
    }
}

# ---------------------------------------------------------------- detection: found = it ran here in this round (2.80.47)
if ($Action -eq 'Detect') {
    $v = [string](Get-ItemProperty -LiteralPath $MarkerKey -Name Version -ErrorAction SilentlyContinue).Version
    $wasRound = [string](Get-ItemProperty -LiteralPath $MarkerKey -Name Round -ErrorAction SilentlyContinue).Round
    if (Test-SetupDone $v $wasRound $(Get-Variable -Name RolloutRound -ValueOnly -ErrorAction SilentlyContinue)) { Write-Output "$SetupName $v applied."; exit 0 }
    exit 1
}

# ---------------------------------------------------------------- uninstall: what was set for the whole PC goes
if ($Action -eq 'Uninstall') {
    Write-SetupLog "---- ${SetupName}: removed"
    Remove-SetupMachine
    Remove-Item -LiteralPath $MarkerKey -Recurse -Force -ErrorAction SilentlyContinue
    # What each user has stays as it is now - they may have changed it since.
    exit 0
}

# ---------------------------------------------------------------- install
Write-SetupLog "---- $SetupName $SettingsVersion"
# The PC's part first; what it gives back goes to each profile (Windows desktop wallpaper: the picture's path).
$context = Invoke-SetupMachine

# The default profile - everyone who signs in for the first time.
$defaultHive = Join-Path $env:SystemDrive 'Users\Default\NTUSER.DAT'
if (Test-Path -LiteralPath $defaultHive) { Invoke-SetupOnHive $defaultHive 'default profile (new users)' $context }

# The profiles already on the PC - local, domain and Entra ID accounts; a signed-in one directly. Only the first time
# (2.80.31), or with $OverwriteUsers on: a higher settings version keeps what their users changed since.
$wasApplied = [string](Get-ItemProperty -LiteralPath $MarkerKey -Name Version -ErrorAction SilentlyContinue).Version
$profilesDue = Test-SetupProfilesDue $wasApplied $(Get-Variable -Name OverwriteUsers -ValueOnly -ErrorAction SilentlyContinue)
if (-not $profilesDue) { Write-SetupLog "  profiles already on the PC kept as their users have them (version $wasApplied was applied before; `$OverwriteUsers is off)" }
foreach ($p in @($(if ($profilesDue) { Get-ChildItem -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList' -ErrorAction SilentlyContinue | Where-Object { $_.PSChildName -match '^S-1-(5-21|12-1)-' } }))) {
    $sid = $p.PSChildName
    $dir = [string](Get-ItemProperty -LiteralPath $p.PSPath -Name ProfileImagePath -ErrorAction SilentlyContinue).ProfileImagePath
    if (Test-Path -LiteralPath "Registry::HKEY_USERS\$sid") { Set-SetupUserDefaults "Registry::HKEY_USERS\$sid" $context; Write-SetupLog "  $dir - set (signed in: after signing in again)" }
    elseif ($dir -and (Test-Path -LiteralPath (Join-Path $dir 'NTUSER.DAT'))) { Invoke-SetupOnHive (Join-Path $dir 'NTUSER.DAT') $dir $context }
}

[void](Set-SetupValue $MarkerKey 'Version' $SettingsVersion 'String')
[void](Set-SetupValue $MarkerKey 'Round' $(if ($null -ne (Get-Variable -Name RolloutRound -ValueOnly -ErrorAction SilentlyContinue)) { [string]$RolloutRound } else { '1' }) 'String')
[void](Set-SetupValue $MarkerKey 'Applied' (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') 'String')
Write-SetupLog 'Done.'
exit 0
