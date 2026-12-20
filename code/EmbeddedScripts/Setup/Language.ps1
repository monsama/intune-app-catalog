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
# 2.80.17: several of these apps, one per language, each for its own device group ($LanguageKey says which app this
# is - the first has none). A PC in two of their groups would have them take turns for ever (each makes the other's
# detection fail): the second time one would overwrite the other, it stops and says so - the language there stays.
# Log: C:\ProgramData\Microsoft\IntuneManagementExtension\Logs\IntuneAppCatalog-WindowsLanguage.log

$SettingsVersion = '2'
# 2.80.31: a higher $SettingsVersion sets the PC and new users again; the users already on the PC get their settings
# again only when the choice itself changes (another language, region or keyboard). $true: with a higher version too.
$OverwriteUsers = $false
# 2.80.47: a newer version of this script alone doesn't set it again on a PC that has this choice already - another
# language, region or keyboard always does; so does one more round ("Apply again on all PCs..." on its page).
$RolloutRound = 1
$MarkerKey = 'HKLM:\SOFTWARE\IntuneAppCatalog\Setup\WindowsLanguage'
$LogFile = Join-Path $(if ($env:ProgramData) { $env:ProgramData } else { [System.IO.Path]::GetTempPath() }) 'Microsoft\IntuneManagementExtension\Logs\IntuneAppCatalog-WindowsLanguage.log'
$Wanted = "$SettingsVersion|$DisplayLanguage|$UserLanguage|$Locale|$GeoId|$Keyboard"
$Key = if ($LanguageKey) { [string]$LanguageKey } else { 'main' }

function Write-LanguageLog([string]$Text) {
    if ($Action -eq 'Detect') { return }
    try { Add-Content -LiteralPath $LogFile -Value ('{0} {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Text) -Encoding UTF8 } catch { $null = $_ }
}

function Get-LanguageIds([switch]$WithPack) {
    # The installed languages, each on its own (2.80.17). Get-InstalledLanguage hands its list on as ONE object: piped on,
    # $_ was the whole list and its LanguageId every language in one string ("de-DE en-US fr-FR") - no language ever
    # counted as installed: installed again each time, the detection never found it (Intune installed it again and again),
    # and the removal got them all as one name. -WithPack: only with a language pack (one with only a keyboard - its
    # typing features - is listed too).
    foreach ($list in @(Get-InstalledLanguage -ErrorAction Stop)) {
        foreach ($l in $list) {
            if ($WithPack -and [string]$l.LanguagePacks -notmatch 'LpCab|Lxp') { continue }
            $id = [string]$l.LanguageId
            if ($id -match '^[A-Za-z]{2,3}(-[A-Za-z0-9]+)*$') { $id }
        }
    }
}

function Get-LanguageActiveSetupVersion([string]$WasVersion, [string]$WasWanted, [string]$Wanted, [string]$SettingsVersion, [bool]$Overwrite) {
    <#
      2.80.31: the users' sign-in step's version (Active Setup: "major,count,0,0" - a higher one runs once more for every
      user). Raised only for a new choice - the language, region or keyboard (the part after the settings version) -
      or, with $OverwriteUsers, for a higher settings version too; else what the users changed since stays. Its first
      part stays as it was (2.80.30 and before: the settings version), so raising that alone runs nothing again.
    #>
    $major = [Math]::Min(65535, [int]$SettingsVersion); $n = 0
    if ($WasVersion -match '^(\d+),(\d+),') { $major = [int]$Matches[1]; $n = [int]$Matches[2] }
    $choice = { param($w) ([string]$w -replace '^[^|]*\|', '') }
    $raise = -not $WasVersion -or $n -lt 1 -or (& $choice $WasWanted) -ne (& $choice $Wanted) -or ($Overwrite -and [string]$WasWanted -ne $Wanted)
    if ($raise) { $n = [Math]::Min(65535, $n + 1) }
    return ('{0},{1},0,0' -f $major, $n)
}

function Test-LanguageSet {
    # Found: this choice was applied here (the marker - written last, only when every step worked) and its display
    # language is installed. 2.80.12: not the PC's current display language as well - Windows shows the new one only
    # after the restart, and Intune checks right after the install: it reported "not detected" (0x87D1041C) for a
    # language that was set.
    try {
        $m = (Get-ItemProperty -LiteralPath $MarkerKey -Name 'Applied' -ErrorAction Stop).Applied
        # The choice (all but the version in front) and the round - not the script's version (2.80.47).
        $choiceOf = { param($w) ([string]$w -split '\|', 2)[-1] }
        if (-not $m -or (& $choiceOf $m) -ne (& $choiceOf $Wanted)) { return $false }
        $round = [string](Get-ItemProperty -LiteralPath $MarkerKey -Name 'Round' -ErrorAction SilentlyContinue).Round
        if ($(if ($round) { $round } else { '1' }) -ne [string]$RolloutRound) { return $false }
    }
    catch { return $false }
    try {
        return (@(Get-LanguageIds) -contains $DisplayLanguage)
    }
    catch { return $true }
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

function Get-LanguageHistory {
    # Which of these apps set the language here, and when (2.80.17): "time|key|choice" entries, the newest last.
    $raw = try { [string](Get-ItemProperty -LiteralPath $MarkerKey -Name 'History' -ErrorAction Stop).History } catch { '' }
    foreach ($e in @($raw -split ';' | Where-Object { $_ })) {
        $f = $e -split '\|', 3
        $t = [datetime]::MinValue
        if ($f.Count -eq 3 -and [datetime]::TryParseExact($f[0], 'yyyy-MM-ddTHH:mm', [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::None, [ref]$t)) { [pscustomobject]@{ Time = $t; Key = $f[1]; Choice = $f[2] } }
    }
}

function Get-LanguageTug {
    # Another of these apps set it after this one did, in the last 7 days (2.80.17): this PC is in both apps' groups -
    # setting it again would have them take turns for ever. The entry of the other app then, else $null. A PC moved
    # to another group once isn't one: the app before doesn't come back.
    $h = @(Get-LanguageHistory | Where-Object { $_.Time -gt (Get-Date).AddDays(-7) })
    if (-not $h.Count) { return $null }
    $last = $h[-1]
    if ($last.Key -ne $Key -and @($h | Where-Object { $_.Key -eq $Key -and $_.Time -le $last.Time }).Count) { return $last }
    return $null
}

# Install.
Write-LanguageLog "Start: display language $DisplayLanguage, formats $Locale, region $GeoId, keyboard $Keyboard$(if ($Key -ne 'main') { " (language app $Key)" })."
$tug = Get-LanguageTug
if ($tug) {
    Write-LanguageLog "Stopped: another language app ($($tug.Key): $((($tug.Choice -split '\|')[1..3]) -join ', ')) set this PC's language after this one did - the PC is in both apps' groups. Its language stays. Take the PC out of one of the groups (or exclude the other's group in one of the apps); then this one sets its language again."
    exit 1
}
foreach ($c in 'Install-Language', 'Get-InstalledLanguage', 'Set-SystemPreferredUILanguage', 'Copy-UserInternationalSettingsToSystem', 'Set-WinSystemLocale', 'Set-WinHomeLocation', 'Set-Culture', 'New-WinUserLanguageList', 'Set-WinUserLanguageList') {
    if (-not (Get-Command $c -ErrorAction SilentlyContinue)) { Write-LanguageLog "Failed: $c is missing - Windows 11 22H2 or later is needed."; exit 1 }
}
try {
    # Installed means with its language pack - a language with only a keyboard (its typing features) is listed too.
    $have = @(Get-LanguageIds -WithPack)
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
# on the PC keeps its own otherwise - Windows copies the settings above only to new ones. The display language a user
# already signed in sees after their second sign-in (Windows applies its own override at the next one).
try {
    # Only what a language tag, keyboard or region can be (2.55.0): the values go into a script every user runs.
    foreach ($v in @($UserLanguage, $Keyboard, $Locale, $DisplayLanguage, [string]$GeoId)) { if ([string]$v -notmatch '^[A-Za-z0-9:-]+$') { throw "'$v' isn't a language, keyboard or region" } }
    $dir = Split-Path $UserScript
    [void](New-Item -ItemType Directory -Path $dir -Force)
    # Only administrators and SYSTEM can change it (Program Files) - it runs as every user who signs in. Its own log in
    # the user's temp folder: a policy that refuses unsigned scripts leaves no trace otherwise.
    $user = @(
        '# Intune App Catalog: Windows language and region - this user''s settings, run once at sign-in (Active Setup).'
        "`$log = Join-Path `$env:TEMP 'IntuneAppCatalog-WindowsLanguage.log'"
        "function Step([string]`$what, [scriptblock]`$do) { try { & `$do; Add-Content -LiteralPath `$log -Value ('{0} {1}: done' -f (Get-Date -Format s), `$what) -Encoding UTF8 } catch { Add-Content -LiteralPath `$log -Value ('{0} {1}: {2}' -f (Get-Date -Format s), `$what, `$_.Exception.Message) -Encoding UTF8 } }"
        "Step 'language list' { `$list = New-WinUserLanguageList -Language '$UserLanguage'; `$list[0].InputMethodTips.Clear(); `$list[0].InputMethodTips.Add('$Keyboard'); Set-WinUserLanguageList -LanguageList `$list -Force -ErrorAction Stop }"
        "Step 'formats' { Set-Culture -CultureInfo '$Locale' -ErrorAction Stop }"
        "Step 'region' { Set-WinHomeLocation -GeoId $([int]$GeoId) -ErrorAction Stop }"
        "Step 'display language' { Set-WinUILanguageOverride -Language '$DisplayLanguage' -ErrorAction Stop }"
    ) -join "`r`n"
    Set-Content -LiteralPath $UserScript -Value $user -Encoding UTF8 -Force
    # What it had before, read first - and the key made only when it is missing (sweep 2.80.32: New-Item -Force emptied it,
    # so the version was worked out from nothing: a higher settings version ran again for every user, a new choice never did).
    $was = Get-ItemProperty -LiteralPath $ActiveSetupKey -ErrorAction SilentlyContinue
    if (-not (Test-Path -LiteralPath $ActiveSetupKey)) { [void](New-Item -Path $ActiveSetupKey -Force -ErrorAction SilentlyContinue) }
    Set-ItemProperty -LiteralPath $ActiveSetupKey -Name '(default)' -Value 'Intune App Catalog: Windows language and region'
    Set-ItemProperty -LiteralPath $ActiveSetupKey -Name 'StubPath' -Value ('"{0}\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File "{1}"' -f $env:SystemRoot, $UserScript)
    # A new version only for a new choice (2.55.0): run again with the same choice (a reinstall), users keep what they
    # changed since. Each part of an Active Setup version is at most 65535 - a counter, not the date.
    Set-ItemProperty -LiteralPath $ActiveSetupKey -Name 'Version' -Value (Get-LanguageActiveSetupVersion -WasVersion $(if ($was) { [string]$was.Version } else { '' }) -WasWanted $(if ($was) { [string]$was.Wanted } else { '' }) -Wanted $Wanted -SettingsVersion $SettingsVersion -Overwrite ($OverwriteUsers -eq $true))
    Set-ItemProperty -LiteralPath $ActiveSetupKey -Name 'Wanted' -Value $Wanted
    Set-ItemProperty -LiteralPath $ActiveSetupKey -Name 'IsInstalled' -Value 1 -Type DWord
    Write-LanguageLog '  every user gets it at their next sign-in (Active Setup).'
}
catch { Write-LanguageLog "  the users' sign-in step couldn't be set: $($_.Exception.Message) - new users get it all the same." }
# Which app set it, and when (2.80.17) - the last 6; read before the key is made anew (New-Item -Force empties it).
$entries = @(@(Get-LanguageHistory | ForEach-Object { '{0}|{1}|{2}' -f $_.Time.ToString('yyyy-MM-ddTHH:mm', [Globalization.CultureInfo]::InvariantCulture), $_.Key, $_.Choice }) + ('{0}|{1}|{2}' -f (Get-Date).ToString('yyyy-MM-ddTHH:mm', [Globalization.CultureInfo]::InvariantCulture), $Key, $Wanted))
if (-not (Test-Path -LiteralPath $MarkerKey)) { [void](New-Item -Path $MarkerKey -Force) }
[void](New-ItemProperty -LiteralPath $MarkerKey -Name 'Round' -Value ([string]$RolloutRound) -PropertyType String -Force)
[void](New-ItemProperty -LiteralPath $MarkerKey -Name 'Applied' -Value $Wanted -PropertyType String -Force)
try { [void](New-ItemProperty -LiteralPath $MarkerKey -Name 'History' -Value (@($entries | Select-Object -Last 6) -join ';') -PropertyType String -Force) }
catch { Write-LanguageLog "  which app set it couldn't be noted: $($_.Exception.Message)" }

# Language packs not chosen: removed after the marker (2.55.0) - a removal that takes long or fails doesn't undo the
# rest, and they stop after 20 minutes (the Enrollment Status Page waits for this app). Kept: the display language,
# the users' language (its typing features), and the one Windows was installed with (it can't be removed).
$deadline = (Get-Date).AddMinutes(20)
try {
    $base = ''
    try { $lcid = [Convert]::ToInt32([string](Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\Nls\Language' -Name InstallLanguage -ErrorAction Stop).InstallLanguage, 16); $base = [Globalization.CultureInfo]::GetCultureInfo($lcid).Name } catch { $base = '' }
    $keep = @($DisplayLanguage, $UserLanguage, $base) | Where-Object { $_ }
    foreach ($l in @(Get-LanguageIds -WithPack)) {
        if ($keep -contains $l) { continue }
        if ((Get-Date) -gt $deadline) { Write-LanguageLog "  $l not removed - time is up; it stays (it can be removed in Settings, Time and language)."; continue }
        Write-LanguageLog "  removing the language $l..."
        try { [void](Uninstall-Language -Language $l -ErrorAction Stop); Write-LanguageLog "  $l removed." }
        catch { Write-LanguageLog "  $l not removed: $($_.Exception.Message)" }
    }
    if ($base -and $base -ne $DisplayLanguage) { Write-LanguageLog "  $base stays - Windows was installed with it (not in anyone's list)." }
}
catch { Write-LanguageLog "  the other languages weren't read: $($_.Exception.Message)" }
Write-LanguageLog 'Done - Windows shows it after a restart (exit code 3010).'
exit 3010
