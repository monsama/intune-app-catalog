# ---------------------------------------------------------------- Intune App Catalog: Windows language and region
# "Windows language and region" in the starter set (2.51.0): the display language, formats, region and keyboard of a
# PC - for the welcome screen and everyone who signs in for the first time. For Autopilot: assign it to device groups
# and put it on the Enrollment Status Page's list, so it runs in the device part before anyone signs in.
#   Display language - installed from Windows Update when it isn't there (Install-Language), made the PC's language.
#   Formats, region  - the system locale (programs without Unicode), the home location and the formats (dates, numbers).
#   Keyboard         - the one of the formats' language.
# They are set for the account this runs as (SYSTEM) and copied from it to the welcome screen and the template for new
# users - copying alone would hand on SYSTEM's old ones. 2.54.5: every profile already on the PC gets them too, once,
# at its next sign-in (Active Setup) - its language list only the chosen language with the chosen keyboard (an
# Autopilot user signed in before kept English (US) and (UK)); and language packs not chosen are removed (not the one
# Windows was installed with - Windows can't remove that).
# Needs Windows 11 22H2 or later and the PC reaching Windows Update; it asks for a restart (3010 - Intune's soft reboot).
# Install.ps1, Uninstall.ps1 and the detection script are the same text: $Action says which part runs; the choice is
# at the top ($DisplayLanguage, $UserLanguage, $Locale, $GeoId, $Keyboard - the app's page > Language and region...
# changes it).
# Log: C:\ProgramData\Microsoft\IntuneManagementExtension\Logs\IntuneAppCatalog-WindowsLanguage.log

$SettingsVersion = '2'
$MarkerKey = 'HKLM:\SOFTWARE\IntuneAppCatalog\Setup\WindowsLanguage'
$LogFile = Join-Path $(if ($env:ProgramData) { $env:ProgramData } else { [System.IO.Path]::GetTempPath() }) 'Microsoft\IntuneManagementExtension\Logs\IntuneAppCatalog-WindowsLanguage.log'
$Wanted = "$SettingsVersion|$DisplayLanguage|$UserLanguage|$Locale|$GeoId|$Keyboard"

function Write-LanguageLog([string]$Text) {
    if ($Action -eq 'Detect') { return }
    try { Add-Content -LiteralPath $LogFile -Value ('{0} {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Text) -Encoding UTF8 } catch { $null = $_ }
}

function Test-LanguageSet {
    # Found: this choice was applied here (the marker) and the PC's display language is the chosen one - the rest of
    # it (system locale) shows only after the restart, so the marker says it was set.
    try {
        $m = (Get-ItemProperty -LiteralPath $MarkerKey -Name 'Applied' -ErrorAction Stop).Applied
        if ([string]$m -ne $Wanted) { return $false }
        $ui = [string](Get-SystemPreferredUILanguage -ErrorAction Stop)
        return $ui -eq $DisplayLanguage
    }
    catch { return $false }
}

if ($Action -eq 'Detect') {
    if (Test-LanguageSet) { Write-Output "Windows language and region set ($DisplayLanguage, $Locale)."; exit 0 }
    exit 1
}

$ActiveSetupKey = 'HKLM:\SOFTWARE\Microsoft\Active Setup\Installed Components\IntuneAppCatalog-WindowsLanguage'
$UserScript = Join-Path $(if ($env:ProgramFiles) { $env:ProgramFiles } else { 'C:\Program Files' }) 'IntuneAppCatalog\WindowsLanguage-User.ps1'

if ($Action -eq 'Uninstall') {
    # Nothing is taken away: a PC without a language would be worse. Its marker goes, so it can be set again, and the
    # sign-in step for users goes (what it set stays).
    Remove-Item -LiteralPath $MarkerKey -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $ActiveSetupKey -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $UserScript -Force -ErrorAction SilentlyContinue
    Write-LanguageLog 'Uninstall: the language stays as it is; the marker is removed.'
    exit 0
}

# Install.
Write-LanguageLog "Start: display language $DisplayLanguage, formats $Locale, region $GeoId, keyboard $Keyboard."
foreach ($c in 'Install-Language', 'Get-InstalledLanguage', 'Set-SystemPreferredUILanguage', 'Copy-UserInternationalSettingsToSystem', 'Set-WinSystemLocale', 'Set-WinHomeLocation', 'Set-Culture', 'New-WinUserLanguageList', 'Set-WinUserLanguageList') {
    if (-not (Get-Command $c -ErrorAction SilentlyContinue)) { Write-LanguageLog "Failed: $c is missing - Windows 11 22H2 or later is needed."; exit 1 }
}
try {
    # Installed means with its language pack - a language with only a keyboard (its typing features) is listed too.
    $have = @(Get-InstalledLanguage -ErrorAction Stop | Where-Object { [string]$_.LanguagePacks -match 'LpCab|Lxp' } | ForEach-Object { [string]$_.LanguageId })
    if ($have -notcontains $DisplayLanguage) {
        Write-LanguageLog "Installing $DisplayLanguage from Windows Update (can take several minutes)..."
        [void](Install-Language -Language $DisplayLanguage -CopyToSettings -ErrorAction Stop)
        Write-LanguageLog "  $DisplayLanguage installed."
    }
    else { Write-LanguageLog "  $DisplayLanguage is installed already." }
}
catch {
    # Mostly Windows Update not reachable yet (a new PC's network, a proxy, update policies): 1618 is a Retry code in
    # Intune - it tries again in a few minutes instead of reporting a failure.
    Write-LanguageLog "Failed to install $DisplayLanguage - $($_.Exception.Message). Intune tries again (exit code 1618)."
    exit 1618
}
try {
    Set-SystemPreferredUILanguage -Language $DisplayLanguage -ErrorAction Stop
    Set-WinSystemLocale -SystemLocale $Locale -ErrorAction Stop
    Set-WinHomeLocation -GeoId ([int]$GeoId) -ErrorAction Stop
    # SYSTEM's own formats and keyboard first - they are what is copied below.
    Set-Culture -CultureInfo $Locale -ErrorAction Stop
    # One language in the list - the users' language (de-CH: German shown from de-DE's pack, Swiss formats) - with
    # the chosen keyboard only, not the language's other default ones.
    $list = New-WinUserLanguageList -Language $UserLanguage
    $list[0].InputMethodTips.Clear(); $list[0].InputMethodTips.Add($Keyboard)
    Set-WinUserLanguageList -LanguageList $list -Force -ErrorAction Stop
    Copy-UserInternationalSettingsToSystem -WelcomeScreen $true -NewUser $true -ErrorAction Stop
}
catch { Write-LanguageLog "Failed: $($_.Exception.Message)"; exit 1 }

# Every user's own settings, once at their next sign-in (Active Setup runs it as the user, before the desktop): the
# language list (only the chosen language with its keyboard), formats, region and display language. A profile already
# on the PC keeps its own otherwise - Windows copies the settings above only to new ones.
try {
    $dir = Split-Path $UserScript
    [void](New-Item -ItemType Directory -Path $dir -Force)
    # Only administrators and SYSTEM can change it (Program Files) - it runs as every user who signs in.
    $user = @(
        '# Intune App Catalog: Windows language and region - this user''s settings, run once at sign-in (Active Setup).'
        "`$ErrorActionPreference = 'SilentlyContinue'"
        "`$list = New-WinUserLanguageList -Language '$UserLanguage'"
        "`$list[0].InputMethodTips.Clear(); `$list[0].InputMethodTips.Add('$Keyboard')"
        "Set-WinUserLanguageList -LanguageList `$list -Force"
        "Set-Culture -CultureInfo '$Locale'"
        "Set-WinHomeLocation -GeoId $([int]$GeoId)"
        "Set-WinUILanguageOverride -Language '$DisplayLanguage'"
    ) -join "`r`n"
    Set-Content -LiteralPath $UserScript -Value $user -Encoding UTF8 -Force
    [void](New-Item -Path $ActiveSetupKey -Force)
    Set-ItemProperty -LiteralPath $ActiveSetupKey -Name '(default)' -Value 'Intune App Catalog: Windows language and region'
    Set-ItemProperty -LiteralPath $ActiveSetupKey -Name 'StubPath' -Value ('"{0}\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File "{1}"' -f $env:SystemRoot, $UserScript)
    # A new version each run: every user gets this choice once more at the next sign-in (also after a new choice).
    Set-ItemProperty -LiteralPath $ActiveSetupKey -Name 'Version' -Value ('{0},{1},{2},0' -f $SettingsVersion, (Get-Date -Format 'yyMMdd'), (Get-Date -Format 'HHmm'))
    Set-ItemProperty -LiteralPath $ActiveSetupKey -Name 'IsInstalled' -Value 1 -Type DWord
    Write-LanguageLog '  every user gets it at their next sign-in (Active Setup).'
}
catch { Write-LanguageLog "  the users' sign-in step couldn't be set: $($_.Exception.Message) - new users get it all the same." }

# Language packs not chosen: removed - not the one Windows was installed with (it can't be removed), nor the chosen one.
try {
    $base = ''
    try { $lcid = [Convert]::ToInt32([string](Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\Nls\Language' -Name InstallLanguage -ErrorAction Stop).InstallLanguage, 16); $base = [Globalization.CultureInfo]::GetCultureInfo($lcid).Name } catch { $base = '' }
    foreach ($l in @(Get-InstalledLanguage -ErrorAction Stop | ForEach-Object { [string]$_.LanguageId })) {
        if ($l -eq $DisplayLanguage -or ($base -and $l -eq $base)) { continue }
        Write-LanguageLog "  removing the language $l..."
        try { [void](Uninstall-Language -Language $l -ErrorAction Stop); Write-LanguageLog "  $l removed." }
        catch { Write-LanguageLog "  $l not removed: $($_.Exception.Message)" }
    }
    if ($base -and $base -ne $DisplayLanguage) { Write-LanguageLog "  $base stays - Windows was installed with it (not in anyone's list)." }
}
catch { Write-LanguageLog "  the other languages weren't read: $($_.Exception.Message)" }
[void](New-Item -Path $MarkerKey -Force)
[void](New-ItemProperty -LiteralPath $MarkerKey -Name 'Applied' -Value $Wanted -PropertyType String -Force)
Write-LanguageLog 'Done - Windows shows it after a restart (exit code 3010).'
exit 3010
