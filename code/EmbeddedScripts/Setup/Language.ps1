# ---------------------------------------------------------------- Intune App Catalog: Windows language and region
# "Windows language and region" in the starter set (2.51.0): the display language, formats, region and keyboard of a
# PC - for the welcome screen and everyone who signs in for the first time. For Autopilot: assign it to device groups
# and put it on the Enrollment Status Page's list, so it runs in the device part before anyone signs in.
#   Display language - installed from Windows Update when it isn't there (Install-Language), made the PC's language.
#   Formats, region  - the system locale (programs without Unicode), the home location and the formats (dates, numbers).
#   Keyboard         - the one of the formats' language.
# They are set for the account this runs as (SYSTEM) and copied from it to the welcome screen and the template for new
# users - copying alone would hand on SYSTEM's old ones. Users already signed in keep their own settings.
# Needs Windows 11 22H2 or later and the PC reaching Windows Update; it asks for a restart (3010 - Intune's soft reboot).
# Install.ps1, Uninstall.ps1 and the detection script are the same text: $Action says which part runs; the choice is
# at the top ($DisplayLanguage, $UserLanguage, $Locale, $GeoId, $Keyboard - the app's page > Language and region...
# changes it).
# Log: C:\ProgramData\Microsoft\IntuneManagementExtension\Logs\IntuneAppCatalog-WindowsLanguage.log

$SettingsVersion = '1'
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

if ($Action -eq 'Uninstall') {
    # Nothing is taken away: a PC without a language would be worse. Its marker goes, so it can be set again.
    Remove-Item -LiteralPath $MarkerKey -Force -ErrorAction SilentlyContinue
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
[void](New-Item -Path $MarkerKey -Force)
[void](New-ItemProperty -LiteralPath $MarkerKey -Name 'Applied' -Value $Wanted -PropertyType String -Force)
Write-LanguageLog 'Done - Windows shows it after a restart (exit code 3010).'
exit 3010
