# ---------------------------------------------------------------- Intune App Catalog: removing preinstalled apps
# The shared part of the "Remove preinstalled vendor apps" scripts (2.38.58). Install.ps1 and the detection script
# are the same text: Install.ps1 removes ($DetectOnly = $false), the detection script only looks ($DetectOnly = $true).
# What is removed is the list in Get-CleanupTargets above - edit it in both (Install.ps1 and the detection rule).
#
# Programs: Windows' list of installed programs (64- and 32-bit), matched by name and publisher, removed unattended:
# an MSI with msiexec /x /qn, else the vendor's quiet uninstall command, an Inno Setup uninstaller with /VERYSILENT,
# any other with /S. Each gets 10 minutes (an MSI 30), then it is stopped.
# Store apps (Appx): removed for every user, and from the image so new users don't get them.
# Log: C:\ProgramData\Microsoft\IntuneManagementExtension\Logs\IntuneAppCatalog-Cleanup-<name>.log (Intune's
# "Collect diagnostics" picks it up).

$Targets = Get-CleanupTargets
$LogFile = Join-Path $(if ($env:ProgramData) { $env:ProgramData } else { [System.IO.Path]::GetTempPath() }) ('Microsoft\IntuneManagementExtension\Logs\IntuneAppCatalog-Cleanup-' + $Targets.Name + '.log')

function Write-CleanupLog([string]$Text) {
    if ($DetectOnly) { return }
    try { Add-Content -LiteralPath $LogFile -Value ('{0} {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Text) -Encoding UTF8 } catch { $null = $_ }
}

function Test-CleanupLike([string]$Text, $Patterns) {
    foreach ($p in @($Patterns)) { if ($p -and $Text -like $p) { return $true } }
    return $false
}

function Get-CleanupUninstallEntries {
    # Windows' list of programs (both registry views), as entries.
    $roots = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall'
    return @(foreach ($root in $roots) {
            foreach ($k in @(Get-ChildItem -LiteralPath $root -ErrorAction SilentlyContinue)) {
                $p = Get-ItemProperty -LiteralPath $k.PSPath -ErrorAction SilentlyContinue
                if ($p -and [string]$p.DisplayName) {
                    [pscustomobject]@{ Name = [string]$p.DisplayName; Publisher = [string]$p.Publisher; Key = [string]$k.PSChildName; RegPath = [string]$k.PSPath
                        Uninstall = [string]$p.UninstallString; Quiet = [string]$p.QuietUninstallString; Msi = ([string]$p.WindowsInstaller -eq '1'); Location = [string]$p.InstallLocation; Version = [string]$p.DisplayVersion }
                }
            }
        })
}

function Get-CleanupPrograms($Entries) {
    # In the order of the list (HP Wolf Security's parts need theirs), each program once. -Entries: for the tests.
    $entries = if ($null -ne $Entries) { @($Entries) } else { Get-CleanupUninstallEntries }
    $found = New-Object System.Collections.Generic.List[object]
    foreach ($t in @($Targets.Programs)) {
        foreach ($e in $entries) {
            if ($e.Name -notlike $t.Name) { continue }
            if ($t.Publisher -and -not (Test-CleanupLike $e.Publisher $t.Publisher)) { continue }
            if (Test-CleanupLike $e.Name $Targets.Keep) { continue }
            if (@($found | Where-Object { $_.Key -eq $e.Key }).Count) { continue }
            # What the list says for it (2.38.78): its own time limit, and whether it is removed by hand when its uninstaller fails.
            $e | Add-Member -NotePropertyName Minutes -NotePropertyValue $(if ($t.Minutes) { [int]$t.Minutes } else { 10 }) -Force
            $e | Add-Member -NotePropertyName Force -NotePropertyValue ([bool]$t.Force) -Force
            # Its own quiet switch, when the usual ones don't work (2.38.91: WebAdvisor's uninstaller takes /s, not /S).
            $e | Add-Member -NotePropertyName Switches -NotePropertyValue ([string]$t.Switches) -Force
            $e | Add-Member -NotePropertyName Iss -NotePropertyValue ([string]$t.Iss) -Force
            # 2.80.81: an MSI that needs its uninstall password (Cortex XDR) - the file in this app's package that holds it.
            $e | Add-Member -NotePropertyName Password -NotePropertyValue ([string]$t.Password) -Force
            # 2.80.53: only its entry left - its uninstaller and its folder are gone (HP Documentation's Doc_Uninstall.cmd).
            # Not counted as installed; the removal takes the entry out of Windows' list.
            $e | Add-Member -NotePropertyName Orphan -NotePropertyValue (Test-CleanupOrphanEntry $e) -Force
            # Its uninstaller gone but its folder still there (HP Documentation): removed by hand, as one the list marks Force.
            $e | Add-Member -NotePropertyName UninstallerMissing -NotePropertyValue (Test-CleanupUninstallerMissing $e) -Force
            $found.Add($e)
        }
    }
    return $found.ToArray()
}

# A Store app counts as installed only when a user still on this PC has it (2.80.47): -AllUsers also lists a package only
# staged for a profile, or registered to a profile that is gone (its SID no longer in Windows' list of profiles) - nothing
# removes those, and the detection never found the PC clean (Intune tried again and again). Installed or Paused (in the
# middle of an update) counts. Without the per-user list (an older Windows): installed. -Profiles: the SIDs on the PC.
function Test-CleanupPackageInstalled($Package, [string[]]$Profiles) {
    $info = @($Package.PackageUserInformation | Where-Object { $_ })
    if (-not $info.Count) { return $true }
    foreach ($u in $info) {
        if ([string]$u.InstallState -in 'Staged', 'NotInstalled') { continue }
        $sid = [string]$(if ($u.UserSecurityId) { $u.UserSecurityId.Sid })
        if ($sid -and @($Profiles).Count -and -not (@($Profiles) -contains $sid)) { continue }
        return $true
    }
    return $false
}
function Get-CleanupProfileSids {
    @(Get-ChildItem -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList' -ErrorAction SilentlyContinue | ForEach-Object { [string]$_.PSChildName })
}
function Get-CleanupPackages([switch]$All) {
    # -All (2.80.47): every match, also one only staged or left to a profile that is gone - the removal tries them all;
    # the detection and what is left count the ones a user on the PC has.
    $found = New-Object System.Collections.Generic.List[object]
    try {
        $profiles = if ($All) { @() } else { Get-CleanupProfileSids }
        foreach ($a in @(Get-AppxPackage -AllUsers -ErrorAction SilentlyContinue)) {
            if ((Test-CleanupLike $a.Name $Targets.Packages) -and -not (Test-CleanupLike $a.Name $Targets.KeepPackages) -and ($All -or (Test-CleanupPackageInstalled $a $profiles))) { $found.Add([pscustomobject]@{ Kind = 'installed'; Name = [string]$a.Name; Full = [string]$a.PackageFullName }) }
        }
        foreach ($a in @(Get-AppxProvisionedPackage -Online -ErrorAction SilentlyContinue)) {
            if ((Test-CleanupLike $a.DisplayName $Targets.Packages) -and -not (Test-CleanupLike $a.DisplayName $Targets.KeepPackages)) { $found.Add([pscustomobject]@{ Kind = 'provisioned'; Name = [string]$a.DisplayName; Full = [string]$a.PackageName }) }
        }
    }
    catch { Write-CleanupLog "Store apps not read: $($_.Exception.Message)" }
    return $found.ToArray()
}

# 2.80.53: the file an uninstall command runs - through cmd /c too ("CMD /C "C:\...\Doc_Uninstall.cmd" /S"). '' when
# it isn't a full path (msiexec, a bare name): such a command isn't judged.
function Get-CleanupUninstallTarget([string]$Line) {
    $c = ([string]$Line).Trim(); if (-not $c) { return '' }
    $m = [regex]::Match($c, '(?i)^"?(?:[^"\s]*\\)?cmd(?:\.exe)?"?\s+/[ck]\s+(?:"([^"]+)"|(\S+))')
    $file = if ($m.Success) { if ($m.Groups[1].Success) { $m.Groups[1].Value } else { $m.Groups[2].Value } } else { [string](Split-CleanupCommand $c)[0] }
    $file = [Environment]::ExpandEnvironmentVariables($file)
    if ($file -match '^[A-Za-z]:\\' -or $file -match '^\\\\') { return $file }
    return ''
}
# Whether a file or folder is there - its own function, so the tests can say.
function Test-CleanupPathExists([string]$Path) { return [bool](Test-Path -LiteralPath $Path) }
# Only its entry is left (2.80.53): not an MSI (Windows Installer knows its own), its uninstaller a full path that isn't
# there, and no install folder that is - its own or the uninstaller's. -Exists: for the tests (a path -> $true/$false).
function Test-CleanupOrphanEntry($Entry, [scriptblock]$Exists) {
    if ($Entry.Msi -or ([string]$Entry.Uninstall) -match '(?i)msiexec') { return $false }
    $line = if ([string]$Entry.Quiet) { [string]$Entry.Quiet } else { [string]$Entry.Uninstall }
    $target = Get-CleanupUninstallTarget $line
    if (-not $target) { return $false }
    $has = if ($Exists) { $Exists } else { { param($x) Test-CleanupPathExists $x } }
    if (& $has $target) { return $false }
    $loc = ([string]$Entry.Location).Trim().Trim('"')
    if ($loc -and (& $has $loc)) { return $false }
    # The uninstaller's own folder still there (an entry without its install folder): the program may be too.
    $dir = [regex]::Replace($target, '[\\/][^\\/]*$', '')
    if ($dir -match '[\\/]' -and (& $has $dir)) { return $false }
    return $true
}
# 2.80.53: its uninstall command names a file that isn't there (not an MSI, not a bare command).
function Test-CleanupUninstallerMissing($Entry, [scriptblock]$Exists) {
    if ($Entry.Msi -or ([string]$Entry.Uninstall) -match '(?i)msiexec') { return $false }
    $target = Get-CleanupUninstallTarget $(if ([string]$Entry.Quiet) { [string]$Entry.Quiet } else { [string]$Entry.Uninstall })
    if (-not $target) { return $false }
    $has = if ($Exists) { $Exists } else { { param($x) Test-CleanupPathExists $x } }
    return -not (& $has $target)
}
# 2.80.53: what a failed MSI uninstall's verbose log says went wrong - the action that failed (the line before "Return
# value 3."), a custom action's own error code, and Windows Installer's error lines. At most -Max lines.
function Get-CleanupMsiFailure([string]$Text, [int]$Max = 6) {
    $lines = @(([string]$Text) -split "`r?`n")
    $out = New-Object System.Collections.Generic.List[string]
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $l = $lines[$i]
        if ($l -match '(Return value|R.ckgabewert) 3\.') { for ($j = $i - 1; $j -ge [Math]::Max(0, $i - 40); $j--) { if ($lines[$j] -match '(?i)(Action start|Aktion gestartet|CustomAction|Error \d{4})') { $out.Add($lines[$j].Trim()); break } } }
        # A custom action's own error, the vendor's own ERR line, and what the product says ("Product: X -- why", in
        # Windows' language) - not the many "Note: 1: 2205" lines every log has.
        elseif ($l -match '(?i)returned actual error code|\sERR\s+MsiExec|^\s*MSI \(s\)[^\]]*\]:\s*Error \d{4}\b|^\s*MSI \(s\)[^\]]*\]:\s*\S+:\s.+\s--\s') { $out.Add(($l -replace '^\s*MSI \(s\)[^\]]*\]:\s*', '').Trim()) }
    }
    return @($out | Select-Object -Unique | Select-Object -First $Max | ForEach-Object { if ($_.Length -gt 300) { $_.Substring(0, 300) + '...' } else { $_ } })
}
# 2.80.53: an InstallShield uninstaller's own arguments for a run with a response file - -runfromtemp out: with it, setup.exe
# starts a copy of itself from the temp folder and returns at once (0), the removal went on unseen, its result log
# wasn't written yet, and the next MSI found Windows Installer busy (HP Notifications: 1618).
function ConvertTo-CleanupIssArguments([string]$Arguments) {
    return ((([string]$Arguments) -replace '(?i)(^|\s)[/-](s|silent|quiet|q|qn|verysilent)(?=\s|$)', ' ') -replace '(?i)(^|\s)-runfromtemp(?=\s|$)', ' ' -replace '\s{2,}', ' ').Trim()
}

# 2.80.53: Windows Installer's "packed" form of a product or upgrade code (as under Installer\UpgradeCodes): the first three
# groups reversed, the rest pair by pair swapped. Its own inverse.
function ConvertTo-CleanupPackedGuid([string]$Guid) {
    $h = ($Guid -replace '[{}-]', '').ToUpperInvariant()
    if ($h -notmatch '^[0-9A-F]{32}$') { return '' }
    $rev = { param($x) -join ($x.ToCharArray()[($x.Length - 1)..0]) }
    $out = (& $rev $h.Substring(0, 8)) + (& $rev $h.Substring(8, 4)) + (& $rev $h.Substring(12, 4))
    for ($i = 16; $i -lt 32; $i += 2) { $out += [string]$h[$i + 1] + [string]$h[$i] }
    return $out
}
function ConvertFrom-CleanupPackedGuid([string]$Packed) {
    $h = ConvertTo-CleanupPackedGuid $Packed
    if (-not $h) { return '' }
    return '{' + $h.Substring(0, 8) + '-' + $h.Substring(8, 4) + '-' + $h.Substring(12, 4) + '-' + $h.Substring(16, 4) + '-' + $h.Substring(20, 12) + '}'
}
# 2.80.53: other versions of the same MSI product installed beside it (the same upgrade code) - HP Wolf Security refuses to
# remove its active version while another one is installed ("uninstall the other versions first": 1603 on every run).
# -Groups: for the tests - @{ <packed upgrade code> = @(<packed product codes>) }.
function Get-CleanupMsiSiblings([string]$ProductCode, $Groups) {
    $me = ConvertTo-CleanupPackedGuid $ProductCode
    if (-not $me) { return @() }
    $groups = $Groups
    if ($null -eq $groups) {
        $groups = @{}
        foreach ($k in @(Get-ChildItem -LiteralPath 'HKLM:\SOFTWARE\Classes\Installer\UpgradeCodes' -ErrorAction SilentlyContinue)) {
            $names = @($k.GetValueNames() | Where-Object { $_ })
            if ($names -contains $me) { $groups[$k.PSChildName] = $names }
        }
    }
    $out = New-Object System.Collections.Generic.List[string]
    foreach ($g in @($groups.Keys)) {
        $list = @($groups[$g])
        if ($list -notcontains $me) { continue }
        foreach ($p in $list) { if ($p -and $p -ne $me) { $c = ConvertFrom-CleanupPackedGuid $p; if ($c -and -not $out.Contains($c)) { $out.Add($c) } } }
    }
    return $out.ToArray()
}

function Split-CleanupCommand([string]$Command) {
    # A command line as program and arguments: "C:\a b\x.exe" /y, or C:\a\x.exe /y.
    $c = $Command.Trim()
    if ($c.StartsWith('"')) { $end = $c.IndexOf('"', 1); if ($end -gt 0) { return @($c.Substring(1, $end - 1), $c.Substring($end + 1).Trim()) } }
    $m = [regex]::Match($c, '^(.+?\.exe)(\s+.*)?$', 'IgnoreCase')
    if ($m.Success) { return @($m.Groups[1].Value, $m.Groups[2].Value.Trim()) }
    # A bare program name and its arguments (2.80.53: HP Documentation's CMD /C "...\Doc_Uninstall.cmd" /S was started as
    # one file name - "the system cannot find the file").
    $m = [regex]::Match($c, '^([A-Za-z0-9_.-]+)(\s+.*)?$')
    if ($m.Success) { return @($m.Groups[1].Value, $m.Groups[2].Value.Trim()) }
    return @($c, '')
}

function Invoke-CleanupProcess([string]$File, [string]$Arguments, [int]$Minutes = 10, [string]$WorkingDirectory = '', [string]$Secret = '') {
    # 2.80.81: a password among the arguments (Cortex XDR's uninstall password) never reaches the log.
    # As written on the command line too (its quotes doubled) - worked out outside the string: "" inside one is a quote.
    $shown = $Arguments
    if ($Secret) { $shown = $shown.Replace($Secret.Replace([string][char]34, [string][char]34 + [char]34), '********').Replace($Secret, '********') }
    Write-CleanupLog "  run: $File $shown"
    try {
        $start = @{ FilePath = $File; PassThru = $true; WindowStyle = 'Hidden'; ErrorAction = 'Stop' }
        if ($Arguments) { $start.ArgumentList = $Arguments }
        if ($WorkingDirectory) { $start.WorkingDirectory = $WorkingDirectory }
        $proc = Start-Process @start
        if (-not $proc.WaitForExit($Minutes * 60000)) { try { $proc.Kill() } catch { $null = $_ }; Write-CleanupLog "  stopped after $Minutes minutes"; return 1460 }
        return [int]$proc.ExitCode
    }
    catch { Write-CleanupLog "  could not start: $($_.Exception.Message)"; return 1 }
}

function Remove-CleanupProgram($Entry) {
    Write-CleanupLog "Removing $($Entry.Name) ($($Entry.Publisher))"
    # A vendor's own step before one of its programs (2.80.53: HP Wolf Security's half-removed earlier version).
    if (-not $Entry.Orphan -and (Get-Command -Name Invoke-CleanupBeforeProgram -CommandType Function -ErrorAction SilentlyContinue)) { Invoke-CleanupBeforeProgram $Entry }
    # Only its entry left (2.80.53): its uninstaller and its folder are gone - the entry goes from Windows' list.
    if ($Entry.Orphan) {
        try { Remove-Item -LiteralPath ([string]$Entry.RegPath) -Recurse -Force -ErrorAction Stop; Write-CleanupLog '  its uninstaller and its folder are gone - only its entry was left in the list of programs; removed'; return 0 }
        catch { Write-CleanupLog "  only its entry is left (its uninstaller is gone) and it couldn't be removed: $($_.Exception.Message)"; return 1 }
    }
    $guid = if ($Entry.Key -match '^\{[0-9A-Fa-f-]{36}\}$') { $Entry.Key } else { [regex]::Match($Entry.Uninstall, '\{[0-9A-Fa-f-]{36}\}').Value }
    # 2.80.81: its uninstall password (Cortex XDR), from the file in this app's package - first line; without it nothing
    # is tried (a wrong attempt is refused anyway, and Cortex XDR may count it).
    $pw = ''; $pwArg = ''
    if ($Entry.Password) {
        $pwFile = Join-Path $PSScriptRoot ([System.IO.Path]::GetFileName([string]$Entry.Password))
        # -Encoding UTF8 (sweep): the server writes it without a BOM - Windows PowerShell would read an ä or € as two other letters.
        if (Test-Path -LiteralPath $pwFile) { $pw = ([string](@(Get-Content -LiteralPath $pwFile -Encoding UTF8 -ErrorAction SilentlyContinue) | Select-Object -First 1)).Trim() }
        if (-not $pw) { Write-CleanupLog "  its uninstall password isn't in the package ($([System.IO.Path]::GetFileName($pwFile))) - set it on the app's page (Uninstall password...), Build package and send it"; return 1 }
        $pwArg = ' UNINSTALL_PASSWORD="' + $pw.Replace('"', '""') + '"'
    }
    if ($guid -and ($Entry.Msi -or $Entry.Uninstall -match '(?i)msiexec')) {
        # 2.80.83: a vendor's own unlock with the password first (Cortex XDR 9: its tamper protection refuses msiexec -
        # "Error 29000 ... Anti-Tampering is enabled" - before it looks at UNINSTALL_PASSWORD). Refused: nothing more runs.
        $unlocked = $false
        if ($pw -and (Get-Command -Name Invoke-CleanupUnlock -CommandType Function -ErrorAction SilentlyContinue)) {
            if (-not (Invoke-CleanupUnlock $Entry $pw)) { return 1 }
            $unlocked = $true
        }
        # Other versions of it first (2.80.53): HP Wolf Security won't remove its active version while an older one is installed.
        foreach ($sib in @(Get-CleanupMsiSiblings $guid)) {
            Write-CleanupLog "  another version of it is installed too ($sib) - removed first"
            $sc = Invoke-CleanupProcess 'msiexec.exe' "/x $sib /qn /norestart REBOOT=ReallySuppress$pwArg" 30 -Secret $pw
            Write-CleanupLog "  exit code $sc"
        }
        $code = Invoke-CleanupProcess 'msiexec.exe' "/x $guid /qn /norestart REBOOT=ReallySuppress$pwArg" 30 -Secret $pw
        # 2.80.53: 1603 says only "failed" - once more with Windows Installer's own log, and what it says went wrong into
        # this log (HP Wolf Security failed so on every run, and nothing said why). The full log stays beside this one.
        if ($code -eq 1603) {
            $msiLog = [System.IO.Path]::ChangeExtension($LogFile, $null).TrimEnd('.') + "-msi-$($guid.Trim('{}').Substring(0, 8)).log"
            Write-CleanupLog "  failed (1603) - once more, with Windows Installer's log: $msiLog"
            $code = Invoke-CleanupProcess 'msiexec.exe' "/x $guid /qn /norestart REBOOT=ReallySuppress$pwArg /l*v `"$msiLog`"" 30 -Secret $pw
            # Nor in Windows Installer's own log (2.80.81).
            if ($pw -and (Test-Path -LiteralPath $msiLog)) { try { (Get-Content -LiteralPath $msiLog -Raw) -replace [regex]::Escape($pw.Replace('"', '""')), '********' -replace [regex]::Escape($pw), '********' | Set-Content -LiteralPath $msiLog -Encoding UTF8 } catch { $null = $_ } }
            if ($code -notin 0, 1641, 3010) {
                $why = @(); try { $why = @(Get-CleanupMsiFailure (Get-Content -LiteralPath $msiLog -Raw -ErrorAction Stop)) } catch { $why = @() }
                if ($why.Count) { Write-CleanupLog '  Windows Installer says:'; foreach ($w in $why) { Write-CleanupLog "    $w" } }
                else { Write-CleanupLog '  Windows Installer''s log says nothing more - see the file above' }
            }
        }
        # Not removed (2.80.83): what was unlocked is locked again - the device doesn't stay unprotected.
        if ($unlocked -and $code -notin 0, 1641, 3010 -and (Get-Command -Name Invoke-CleanupRelock -CommandType Function -ErrorAction SilentlyContinue)) { Invoke-CleanupRelock $Entry $pw }
        return $code
    }
    # Its quiet command when it has one - with the same handling as the other (2.38.85: the list's time limit, an NSIS
    # uninstaller run in place, Electron's /allusers); before, it got 10 minutes and returned while a copy still ran.
    $line = if ($Entry.Quiet) { [string]$Entry.Quiet } else { [string]$Entry.Uninstall }
    if (-not $line) { Write-CleanupLog '  it has no uninstall command'; return 1 }
    $cmd = Split-CleanupCommand $line
    $file = $cmd[0]; $arguments = $cmd[1]
    # Split by hand (a Windows path - the same wherever the tests run).
    $cut = $file.LastIndexOfAny([char[]]'\/'); $leaf = $file.Substring($cut + 1); $dir = if ($cut -gt 0) { $file.Substring(0, $cut) } else { '' }
    # The program and its services stopped first (2.38.63): an uninstaller that finds it running asks to close it - and
    # waits for an answer nobody can give (Lenovo AI Now's Uninstall.exe /S hung until the time limit).
    Stop-CleanupOwnProcesses $dir $Entry
    # The list gives its quiet switch (2.38.91): used as it is - no guessing. WebAdvisor's uninstaller ignores /S and shows
    # a survey ("we would miss you") that, as SYSTEM, nobody can answer; /s removes it without a window.
    # Its own command, not the quiet one, and without the quiet switches it may already have (2.38.96): WebAdvisor with
    # "/S /s" could show its survey again.
    # An InstallShield uninstaller (2.67.0: HP Connection Optimizer) is quiet only with a response file - the list gives its
    # text; written to a folder only SYSTEM and Administrators can change, and passed with -s -f1.
    if ($Entry.Iss) {
        $own = Split-CleanupCommand $(if ([string]$Entry.Uninstall) { [string]$Entry.Uninstall } else { $line })
        $issDir = New-CleanupPrivateFolder $(if ($env:ProgramData) { $env:ProgramData } else { [System.IO.Path]::GetTempPath() }) 'IntuneAppCatalog-Iss-'
        $iss = Join-Path $issDir 'uninstall.iss'
        try {
            Set-Content -LiteralPath $iss -Value ([string]$Entry.Iss) -Encoding ASCII
            $plain = ConvertTo-CleanupIssArguments ([string]$own[1])
            $logIss = Join-Path $issDir 'uninstall.log'
            $code = Invoke-CleanupProcess $own[0] "$plain -s -f1`"$iss`" -f2`"$logIss`"".Trim() $(if ($Entry.Minutes) { [int]$Entry.Minutes } else { 10 })
            # Its own result (sweep 2.72.0): setup.exe often exits 0 in silent mode whatever happened - the -f2 log's
            # ResultCode says (0 done, -3 the response file didn't fit its dialogs).
            $rc = ''; try { $m = [regex]::Match((Get-Content -LiteralPath $logIss -Raw -ErrorAction Stop), '(?im)^\s*ResultCode\s*=\s*(-?\d+)'); if ($m.Success) { $rc = $m.Groups[1].Value } } catch { $rc = '' }
            if ($rc) { Write-CleanupLog "  InstallShield result code $rc$(if ($rc -eq '-3') { ' - the response file does not fit this version''s dialogs' })" }
            elseif ($code -eq 0) { Write-CleanupLog '  InstallShield wrote no result - whether it worked shows below' }
            if ($code -eq 0 -and $rc -and $rc -ne '0') { $code = 1 }
            return $code
        }
        finally { Remove-Item -LiteralPath $issDir -Recurse -Force -ErrorAction SilentlyContinue }
    }
    if ($Entry.Switches) {
        $own = Split-CleanupCommand $(if ([string]$Entry.Uninstall) { [string]$Entry.Uninstall } else { $line })
        $plain = ([string]$own[1] -replace '(?i)(^|\s)[/-](s|silent|quiet|q|qn|verysilent)(?=\s|$)', ' ').Trim()
        return (Invoke-CleanupProcess $own[0] "$plain $($Entry.Switches)".Trim() $(if ($Entry.Minutes) { [int]$Entry.Minutes } else { 10 }))
    }
    if ($leaf -match '(?i)^unins\d{3}\.exe$') { $arguments = "$arguments /VERYSILENT /SUPPRESSMSGBOXES /NORESTART".Trim() }
    elseif ($arguments -notmatch '(?i)(^|\s)[/-](s|silent|quiet|q|qn|verysilent)(\s|$)') { $arguments = "$arguments /S".Trim() }
    # An Electron app's uninstaller (electron-builder's NSIS: "Lenovo AINow Uninstall.exe", 2.38.78): installed for all
    # users it needs /allusers - without it, it starts itself again to ask for admin rights and, as SYSTEM, waits for
    # that forever (Lenovo AI Now hung until the time limit).
    $electron = $dir -and (Test-Path -LiteralPath ([System.IO.Path]::Combine($dir, 'resources', 'app.asar')))
    if ($electron -and $arguments -match '(?i)(^|\s)/S(\s|$)' -and $arguments -notmatch '(?i)/(allusers|currentuser)') { $arguments = "$arguments /allusers" }
    # An NSIS uninstaller (Uninstall.exe / uninst.exe, or an Electron app's) copies itself to the temp folder and returns
    # at once: _?= keeps it in place, so its end is waited for (its own folder then stays, empty of the program).
    if (($electron -or $leaf -match '(?i)^(uninstall|uninst)\.exe$') -and $arguments -match '(?i)(^|\s)/S(\s|$)' -and $arguments -notmatch '_\?=') { $arguments = "$arguments _?=$dir" }
    $minutes = if ($Entry.Minutes) { [int]$Entry.Minutes } else { 10 }
    return (Invoke-CleanupProcess $file $arguments $minutes)
}

function Get-CleanupEntryFolder($Entry) {
    # The folder a program is in: its InstallLocation, else its uninstaller's folder - full and without "..", or ''.
    $folder = [string]$Entry.Location
    if (-not $folder) { $cmd = Split-CleanupCommand $(if ($Entry.Quiet) { $Entry.Quiet } else { $Entry.Uninstall }); $cut = $cmd[0].LastIndexOfAny([char[]]'\/'); if ($cut -gt 0) { $folder = $cmd[0].Substring(0, $cut) } }
    return (ConvertTo-CleanupFolder $folder)
}

function ConvertTo-CleanupFolder([string]$Path) {
    # A drive's full path with \ only, or '' - nothing with "." or ".." in it (C:\Program Files\X\..\.. is C:\).
    $f = ([string]$Path).Trim().Trim('"').Replace('/', '\').TrimEnd('\')
    while ($f.Contains('\\')) { $f = $f.Replace('\\', '\') }
    if ($f -notmatch '^[A-Za-z]:\\' -or $f -match '(^|\\)\.\.?(\\|$)') { return '' }
    return $f
}

function Test-CleanupOwnFolder([string]$Folder, $Entry, $All) {
    <#
      Why -Folder may not be removed by hand as -Entry's own (2.38.85), or ''. Only under Program Files or ProgramData,
      never a shared one: a vendor's folder right under the root (C:\Program Files\Lenovo) only when it is named like the
      program, and never one another program in Windows' list (-All) is installed in or uninstalls from - Lenovo
      Vantage or System Update in C:\Program Files\Lenovo would have gone with it.
    #>
    if (-not $Folder) { return 'its folder is not known' }
    $roots = @($env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:ProgramData) | Where-Object { $_ } | ForEach-Object { $_.TrimEnd('\') + '\' }
    $root = @($roots | Where-Object { $Folder.StartsWith($_, [StringComparison]::OrdinalIgnoreCase) }) | Select-Object -First 1
    if (-not $root) { return "$Folder isn't under Program Files or ProgramData" }
    $rel = $Folder.Substring($root.Length)
    if ($rel.Length -lt 3 -or $Folder -match '(?i)\\(common files|windowsapps|microsoft|windows nt|windows defender|internet explorer)(\\|$)') { return "$Folder isn't a program folder of its own" }
    if ($rel -notmatch '\\') {
        # Right under the root: its name must be the program's (letters and digits compared) - not just the vendor's.
        # Right under the root: named like the program, not like its vendor ("Lenovo" for Lenovo AI Now is everything Lenovo's).
        $norm = { param($t) (([string]$t) -replace '[^A-Za-z0-9]', '').ToLowerInvariant() }
        $leaf = & $norm $rel; $prog = & $norm $Entry.Name
        $vendor = & $norm ((([string]$Entry.Name).Trim() -split '\s+')[0]); $pub = & $norm $Entry.Publisher
        if (-not $leaf -or $leaf.Length -lt 4 -or -not $prog.Contains($leaf) -or $leaf -eq $vendor -or ($pub -and $pub.StartsWith($leaf))) { return "$Folder may be shared by several programs (it isn't named like $($Entry.Name))" }
    }
    foreach ($o in @($All)) {
        if (-not $o -or [string]$o.Key -eq [string]$Entry.Key) { continue }
        $of = Get-CleanupEntryFolder $o
        if ($of -and ($of -ieq $Folder -or $of.StartsWith($Folder + '\', [StringComparison]::OrdinalIgnoreCase))) { return "$($o.Name) is installed there too" }
    }
    return ''
}

function Remove-CleanupTree([string]$Path, [System.Collections.Generic.List[string]]$Left) {
    # Deletes a folder without following links: a junction or symbolic link inside goes as the link, never what it points to
    # (Windows PowerShell's Remove-Item -Recurse can empty the target first). 2.80.11: never asks - Remove-Item on a folder
    # that still held a file (Lenovo AI Now's OverlayIcon.dll, which Explorer keeps loaded) asked "the item has children"
    # and waited for an answer nobody gives, until Intune stopped the run after an hour. What can't go now is put in -Left.
    $item = Get-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
    if (-not $item) { return }
    if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { try { [IO.Directory]::Delete($item.FullName, $false) } catch { $null = $_ }; return }
    foreach ($c in @(Get-ChildItem -LiteralPath $Path -Force -ErrorAction SilentlyContinue)) {
        if ($c.PSIsContainer) { Remove-CleanupTree $c.FullName $Left }
        else {
            try { if ($c.Attributes -band [IO.FileAttributes]::ReadOnly) { $c.Attributes = 'Normal' }; [IO.File]::Delete($c.FullName) }
            catch { if ($null -ne $Left) { $Left.Add($c.FullName) } }
        }
    }
    try { [IO.Directory]::Delete($Path, $false) } catch { if ($null -ne $Left) { $Left.Add($Path) } }
}

function Remove-CleanupShellExtensions([string]$Folder) {
    # 2.80.11: Explorer extensions whose DLL is in the program's folder (an icon overlay - Lenovo AI Now's OverlayIcon.dll)
    # unregistered: Explorer keeps them loaded, so the file can't go until it no longer loads them - after a restart.
    if (-not $Folder -or $Folder.Length -lt 12) { return }
    $base = $Folder.TrimEnd('\') + '\'
    foreach ($root in 'HKLM:\SOFTWARE\Classes\CLSID', 'HKLM:\SOFTWARE\WOW6432Node\Classes\CLSID') {
        foreach ($k in @(Get-ChildItem -LiteralPath $root -ErrorAction SilentlyContinue)) {
            $dll = try { [string](Get-ItemProperty -LiteralPath (Join-Path $k.PSPath 'InprocServer32') -ErrorAction Stop).'(default)' } catch { '' }
            if (-not $dll -or -not ([Environment]::ExpandEnvironmentVariables($dll.Trim('"'))).StartsWith($base, [StringComparison]::OrdinalIgnoreCase)) { continue }
            $clsid = $k.PSChildName
            foreach ($ov in 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\ShellIconOverlayIdentifiers', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Explorer\ShellIconOverlayIdentifiers') {
                foreach ($o in @(Get-ChildItem -LiteralPath $ov -ErrorAction SilentlyContinue)) {
                    if ([string](Get-ItemProperty -LiteralPath $o.PSPath -ErrorAction SilentlyContinue).'(default)' -eq $clsid) { Remove-Item -LiteralPath $o.PSPath -Recurse -Force -ErrorAction SilentlyContinue; Write-CleanupLog "  icon overlay unregistered: $($o.PSChildName)" }
                }
            }
            foreach ($ap in 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Shell Extensions\Approved', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Shell Extensions\Approved') {
                Remove-ItemProperty -LiteralPath $ap -Name $clsid -ErrorAction SilentlyContinue
            }
            Remove-Item -LiteralPath $k.PSPath -Recurse -Force -ErrorAction SilentlyContinue
            Write-CleanupLog "  Explorer extension unregistered: $clsid ($dll)"
        }
    }
}

function Register-CleanupDeleteAtRestart([string[]]$Paths) {
    # 2.80.11: files (and folders, last) still in use, deleted by Windows at the next restart (MoveFileEx).
    if (-not @($Paths).Count) { return }
    try {
        if (-not ('IacMoveFile' -as [type])) { Add-Type -Namespace '' -Name 'IacMoveFile' -MemberDefinition '[DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)] public static extern bool MoveFileEx(string a, string b, int f);' -ErrorAction Stop }
        foreach ($p in @($Paths | Sort-Object { $_.Length } -Descending)) { [void][IacMoveFile]::MoveFileEx($p, $null, 4) }
    }
    catch { Write-CleanupLog "  couldn't mark them for the next restart: $($_.Exception.Message)" }
}

function Remove-CleanupProgramByHand($Entry, $All) {
    # When its own uninstaller fails or hangs (2.38.78) - only for what the list marks Force: its processes stopped, its
    # folder, its entry in Windows' list of programs and its shortcuts removed. Only a folder of its own (Test-CleanupOwnFolder).
    $folder = Get-CleanupEntryFolder $Entry
    $why = Test-CleanupOwnFolder $folder $Entry $(if ($null -ne $All) { $All } else { Get-CleanupUninstallEntries })
    if ($why) { Write-CleanupLog "  not removed by hand: $why"; return $false }
    Write-CleanupLog "  its uninstaller didn't remove it - removing $($Entry.Name) by hand ($folder)"
    Stop-CleanupProgramProcesses $folder
    # Shortcuts that lead into its folder (Start menu, the shared desktop).
    try {
        $shell = New-Object -ComObject WScript.Shell
        foreach ($place in @((Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs'), (Join-Path $env:PUBLIC 'Desktop'))) {
            foreach ($lnk in @(Get-ChildItem -LiteralPath $place -Filter '*.lnk' -Recurse -File -ErrorAction SilentlyContinue)) {
                $target = [string]$shell.CreateShortcut($lnk.FullName).TargetPath
                if ($target -and $target.StartsWith($folder + '\', [StringComparison]::OrdinalIgnoreCase)) { Remove-Item -LiteralPath $lnk.FullName -Force -ErrorAction SilentlyContinue; Write-CleanupLog "  removed the shortcut $($lnk.FullName)" }
            }
        }
    }
    catch { Write-CleanupLog "  its shortcuts couldn't be looked at: $($_.Exception.Message)" }
    Remove-CleanupShellExtensions $folder
    $count = @(Get-ChildItem -LiteralPath $folder -Recurse -Force -File -ErrorAction SilentlyContinue).Count
    Write-CleanupLog "  removing its folder ($count files)"
    $left = New-Object System.Collections.Generic.List[string]
    Remove-CleanupTree $folder $left
    if (Test-Path -LiteralPath $folder) {
        Register-CleanupDeleteAtRestart @($left)
        Write-CleanupLog "  $(@($left | Where-Object { -not (Test-Path -LiteralPath $_ -PathType Container) }).Count) file(s) still in use ($((@($left | Select-Object -First 3) | ForEach-Object { Split-Path -Leaf $_ }) -join ', ')) - Windows deletes them at the next restart"
    }
    if ($Entry.RegPath) { Remove-Item -LiteralPath $Entry.RegPath -Recurse -Force -ErrorAction SilentlyContinue; Write-CleanupLog '  removed from the list of programs' }
    return $true
}

function Stop-CleanupOwnProcesses([string]$Dir, $Entry) {
    # Its processes and services stopped - only in a folder of its own (2.38.85): in a vendor's shared folder they would
    # have been everything the vendor installed.
    $full = ConvertTo-CleanupFolder $Dir
    if (-not $full) { return }
    $why = Test-CleanupOwnFolder $full $Entry (Get-CleanupUninstallEntries)
    if ($why) { Write-CleanupLog "  its processes are left running: $why"; return }
    Stop-CleanupProgramProcesses $full
}

function Stop-CleanupProgramProcesses([string]$Folder) {
    # Processes running from the program's folder, and services whose program is there - stopped before it is removed.
    # Not for a folder that is too general (Windows, Program Files itself) - nor anything in Windows or Common Files
    # (2.38.66): an uninstaller there (rundll32, a shared one) would stop what Windows itself runs from it.
    if (-not $Folder -or $Folder.Length -lt 12 -or $Folder -match '(?i)^[a-z]:\\(windows|program files( \(x86\))?|programdata)\\?$') { return }
    if ($Folder -match '(?i)^[a-z]:\\windows(\\|$)' -or $Folder -match '(?i)\\common files(\\|$)' -or ($env:windir -and $Folder.StartsWith($env:windir, [StringComparison]::OrdinalIgnoreCase))) { Write-CleanupLog "  not stopping what runs from $Folder (a folder Windows or other programs share)"; return }
    $base = $Folder.TrimEnd('\') + '\'
    try {
        foreach ($svc in @(Get-CimInstance Win32_Service -ErrorAction SilentlyContinue | Where-Object { ([string]$_.PathName).Trim('"').StartsWith($base, [StringComparison]::OrdinalIgnoreCase) -or ([string]$_.PathName).StartsWith('"' + $base, [StringComparison]::OrdinalIgnoreCase) })) {
            Write-CleanupLog "  stopping the service $($svc.Name)"
            Stop-Service -Name $svc.Name -Force -ErrorAction SilentlyContinue
        }
        foreach ($p in @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object { $_.ExecutablePath -and ([string]$_.ExecutablePath).StartsWith($base, [StringComparison]::OrdinalIgnoreCase) })) {
            Write-CleanupLog "  stopping $($p.Name) ($($p.ProcessId))"
            Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue
        }
    }
    catch { Write-CleanupLog "  couldn't stop what runs from $Folder`: $($_.Exception.Message)" }
}

function Remove-CleanupPackage($Package) {
    # Provisioned for new users: Windows 11 takes that away together with the installed app (Remove-AppxPackage
    # -AllUsers) - asked again first, so it isn't logged as failed when it is simply gone already (2.54.2).
    $stillProvisioned = { @(Get-AppxProvisionedPackage -Online -ErrorAction SilentlyContinue | Where-Object { $_.PackageName -eq $Package.Full }).Count -gt 0 }
    if ($Package.Kind -eq 'provisioned' -and -not (& $stillProvisioned)) { Write-CleanupLog "Store app $($Package.Name) (provisioned): already gone with the installed one"; return }
    Write-CleanupLog "Removing the Store app $($Package.Name) ($($Package.Kind))"
    try {
        if ($Package.Kind -eq 'provisioned') { Remove-AppxProvisionedPackage -Online -PackageName $Package.Full -ErrorAction Stop | Out-Null }
        else { Remove-AppxPackage -Package $Package.Full -AllUsers -ErrorAction Stop }
    }
    catch {
        if ($Package.Kind -eq 'provisioned' -and -not (& $stillProvisioned)) { Write-CleanupLog '  gone (Windows removed it meanwhile)'; return }
        Write-CleanupLog "  failed: $($_.Exception.Message.Trim())"
    }
}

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

function Test-McAfeeSigned([string]$Path) {
    # Validly signed, by McAfee itself (2.38.66: any certificate with "McAfee" anywhere in its subject passed).
    $sig = Get-AuthenticodeSignature -LiteralPath $Path
    $subject = [string]$sig.SignerCertificate.Subject
    $orgs = @(Get-CertificateOrganization $subject)
    return ($sig.Status -eq 'Valid' -and $orgs.Count -eq 1 -and @('McAfee, LLC', 'McAfee LLC', 'McAfee, Inc.', 'McAfee Inc.', 'McAfee, Inc', 'McAfee Inc') -ccontains $orgs[0])
}

function New-CleanupPrivateFolder([string]$Parent, [string]$Prefix) {
    # A new folder only SYSTEM and Administrators can change (2.38.66): what is downloaded or unpacked there can't be
    # swapped by another user between being checked and being run. Older ones (a run that stopped) go first.
    # 2.80.87 (security): only those SYSTEM or an administrator made, and never through a link - anybody can make a folder
    # with such a name in ProgramData, with a link in it to one that must stay.
    foreach ($old in @(Get-ChildItem -LiteralPath $Parent -Directory -Filter "$Prefix*" -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-1) })) {
        $owner = try { (Get-Acl -LiteralPath $old.FullName -ErrorAction Stop).GetOwner([System.Security.Principal.SecurityIdentifier]).Value } catch { '' }
        if ($owner -in 'S-1-5-18', 'S-1-5-32-544') { Remove-CleanupTree $old.FullName $null }
    }
    $dir = Join-Path $Parent ($Prefix + [guid]::NewGuid().ToString('N'))
    $acl = New-Object System.Security.AccessControl.DirectorySecurity
    $acl.SetAccessRuleProtection($true, $false)
    foreach ($sid in 'S-1-5-18', 'S-1-5-32-544') {
        $id = New-Object System.Security.Principal.SecurityIdentifier($sid)
        $acl.AddAccessRule((New-Object System.Security.AccessControl.FileSystemAccessRule($id, 'FullControl', 'ContainerInherit, ObjectInherit', 'None', 'Allow')))
    }
    # Windows PowerShell (what Intune runs) makes it with its permissions at once; PowerShell 7 sets them right after.
    try { [void][System.IO.Directory]::CreateDirectory($dir, $acl) }
    catch { [void](New-Item -ItemType Directory -Path $dir -Force); Set-Acl -LiteralPath $dir -AclObject $acl }
    return $dir
}

function Invoke-McAfeeRemovalTool($Tool) {
    <#
      McAfee's removal tool, run unattended - and what it says (2.54.5): its version, its output and the log files it
      wrote while it ran, in this log. Before, only its exit code was there ("2", ended in the same second) and nothing
      said why. Run in its own folder; 30 minutes at most. Returns its exit code.
    #>
    # 2.60.0: WPS (the suite PCs come with now, "McAfee" 16.x) and its firewall host asked for too; not WMIRemover - no
    # MCPR has its folder, and that one failure alone made every run report "incomplete".
    $arguments = '-p StopServices,MFSY,PEF,MXD,CSP,Sustainability,MOCP,mc-fw-host,MFP,APPSTATS,Auth,EMproxy,FWdiver,HW,MAS,MAT,MBK,MCPR,McProxy,McSvcHost,VUL,MHN,MNA,MOBK,MPFP,MPFPCU,MPS,SHRED,MPSCU,MQC,MQCCU,MSAD,MSHR,MSK,MSKCU,MWL,NMC,RedirSvc,VS,REMEDIATION,WPS,MSC,YAP,TRUEKEY,LAM,PCB,Symlink,SafeConnect,MGS,RESIDUE -v -s'
    $folder = $Tool.DirectoryName
    $version = try { [string](Get-Item -LiteralPath $Tool.FullName -ErrorAction Stop).VersionInfo.FileVersion } catch { '' }
    $files = @(Get-ChildItem -LiteralPath $folder -File -ErrorAction SilentlyContinue).Count
    Write-CleanupLog "  McAfee removal tool$(if ($version) { " $version" }) - $files files in its folder"
    Write-CleanupLog "  run: $($Tool.FullName) $arguments"
    $out = Join-Path $folder 'ica-output.txt'; $err = Join-Path $folder 'ica-errors.txt'
    $start = Get-Date
    try {
        $proc = Start-Process -FilePath $Tool.FullName -ArgumentList $arguments -WorkingDirectory $folder -WindowStyle Hidden -PassThru -RedirectStandardOutput $out -RedirectStandardError $err -ErrorAction Stop
        # The handle kept from the start: without it the exit code can come back empty (read as 0 - a success that wasn't).
        $null = $proc.Handle
        if ($proc.WaitForExit(30 * 60000)) { $code = if ($null -eq $proc.ExitCode) { 1 } else { [int]$proc.ExitCode } }
        else { & taskkill.exe /PID $proc.Id /T /F 2>&1 | Out-Null; Write-CleanupLog '  stopped after 30 minutes (with what it started)'; $code = 1460 }
    }
    catch { Write-CleanupLog "  could not start: $($_.Exception.Message)"; return [pscustomobject]@{ Code = 1; Seconds = 0 } }
    $seconds = [int]((Get-Date) - $start).TotalSeconds
    Write-CleanupLog "  ended after $seconds s"
    foreach ($f in $out, $err) {
        $said = @(Get-Content -LiteralPath $f -ErrorAction SilentlyContinue | Where-Object { "$_".Trim() })
        if ($said.Count) { Write-CleanupLog "  it wrote ($([System.IO.Path]::GetFileName($f))):"; foreach ($l in @($said | Select-Object -Last 25)) { Write-CleanupLog "    $l" } }
    }
    # The log files it wrote while it ran: its own folder and McAfee's - the newest three, their end. Not the shared temp
    # folders (2.55.0): another program's log there could hold what doesn't belong in a log every user can read.
    $dirs = @($folder, $(if ($env:ProgramData) { Join-Path $env:ProgramData 'McAfee' })) | Where-Object { $_ -and (Test-Path -LiteralPath $_ -PathType Container) }
    $logs = @(foreach ($d in $dirs) { Get-ChildItem -LiteralPath $d -Recurse -Depth 3 -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -in '.log', '.txt' -and $_.LastWriteTime -ge $start.AddSeconds(-2) -and $_.FullName -ne $out -and $_.FullName -ne $err -and $_.FullName -notlike '*\IntuneManagementExtension\Logs\*' } }) | Sort-Object LastWriteTime -Descending | Select-Object -First 3
    foreach ($l in $logs) { Write-CleanupLog "  its log $($l.FullName):"; foreach ($x in @(Get-Content -LiteralPath $l.FullName -Tail 20 -ErrorAction SilentlyContinue)) { Write-CleanupLog "    $x" } }
    if (-not $logs.Count) { Write-CleanupLog '  it wrote no log file' }
    # Ended at once without removing anything: newer builds run only started from their own window (McClnUI.exe).
    if ($code -ne 0 -and $seconds -le 5) { Write-CleanupLog "  it ended at once: McAfee's tool from 10.5 on runs only started from its own window (McClnUI.exe), not unattended. An MCPR folder with an older mccleanup.exe (10.4) in this app's packages folder is used instead of the download - then Build package." }
    return [pscustomobject]@{ Code = $code; Seconds = $seconds }
}

function Get-McAfeePackagedTool {
    # mccleanup.exe in the packages folder (an MCPR folder put there): the one nearest the top - an MCPR folder may hold
    # another one further down (OldCert\mccleanup.exe, a 10.5 build that doesn't run unattended).
    return @(Get-ChildItem -LiteralPath $PSScriptRoot -Filter 'mccleanup.exe' -Recurse -File -ErrorAction SilentlyContinue | Sort-Object { ($_.FullName -split '[\\/]').Count }, FullName) | Select-Object -First 1
}

function Disable-McAfeeSelfProtection($Tool) {
    # McAfee's own unprotector from the MCPR folder (WPS\drivers\...\mc-sec-unprotector.exe), before the removal tool
    # (2.60.0): the suite's self-protection otherwise keeps its drivers and services from being removed. Only when it is
    # validly signed by McAfee; a minute at most.
    $u = @(Get-ChildItem -LiteralPath $Tool.DirectoryName -Filter 'mc-sec-unprotector.exe' -Recurse -File -ErrorAction SilentlyContinue | Sort-Object FullName -Descending) | Select-Object -First 1
    if (-not $u) { return }
    if (-not (Test-McAfeeSigned $u.FullName)) { Write-CleanupLog "  not run: $($u.Name) isn't signed by McAfee"; return }
    Write-CleanupLog "  McAfee's self-protection turned off: $($u.FullName)"
    try {
        $p = Start-Process -FilePath $u.FullName -WorkingDirectory $u.DirectoryName -WindowStyle Hidden -PassThru -ErrorAction Stop
        if (-not $p.WaitForExit(60000)) { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue; Write-CleanupLog '  stopped after a minute' }
        else { Write-CleanupLog "  exit code $($p.ExitCode)" }
    }
    catch { Write-CleanupLog "  could not start it: $($_.Exception.Message)" }
}

function Remove-McAfeeTasks {
    # McAfee's scheduled tasks first (2.60.0): the removal tool can't delete them itself (Task Scheduler holds them), and
    # one starts the suite's updater again while it is being removed.
    foreach ($t in @(Get-ScheduledTask -ErrorAction SilentlyContinue | Where-Object { $_.TaskPath -like '\McAfee*' -or $_.TaskName -like 'McAfee*' })) {
        try { Unregister-ScheduledTask -TaskName $t.TaskName -TaskPath $t.TaskPath -Confirm:$false -ErrorAction Stop; Write-CleanupLog "  scheduled task removed: $($t.TaskPath)$($t.TaskName)" }
        catch { Write-CleanupLog "  scheduled task not removed: $($t.TaskPath)$($t.TaskName) ($($_.Exception.Message))" }
    }
}

function Get-McAfeeRemovalTool {
    <#
      McAfee's removal tool from McAfee (2.38.63), for when its files aren't in the packages folder: MCPR.exe from
      McAfee's download server, used only when it is validly signed by McAfee. MCPR unpacks itself into its temp folder
      when it starts (its command-line part, mccleanup.exe, among the files) and then shows its window: it is started
      with its temp folder in a folder of its own, mccleanup.exe is taken from there once unpacked, and MCPR is stopped.
      2.38.66: everything happens in a folder only SYSTEM and Administrators can change, under the Intune Management
      Extension's folder - not the shared temp folder, where another user could put files of their own. $null when it
      doesn't work (no internet, another file, McAfee changed how MCPR unpacks) - the log says which step.
    #>
    $url = 'https://download.mcafee.com/molbin/iss-loc/SupportTools/MCPR/MCPR.exe'
    $parent = Join-Path $(if ($env:ProgramData) { $env:ProgramData } else { [System.IO.Path]::GetTempPath() }) 'Microsoft\IntuneManagementExtension'
    try {
        if (-not (Test-Path -LiteralPath $parent -PathType Container)) { Write-CleanupLog "  not used: $parent isn't there"; return $null }
        $work = New-CleanupPrivateFolder $parent 'IntuneAppCatalog-MCPR-'
        $unpack = Join-Path $work 'temp'
        [void](New-Item -ItemType Directory -Path $unpack -Force)
        $exe = Join-Path $work 'MCPR.exe'
        Write-CleanupLog "Fetching McAfee's removal tool: $url"
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        Invoke-WebRequest -Uri $url -OutFile $exe -UseBasicParsing -TimeoutSec 300 -ErrorAction Stop
        if (-not (Test-McAfeeSigned $exe)) { $s = Get-AuthenticodeSignature -LiteralPath $exe; Write-CleanupLog "  not used: its signature is $($s.Status) ($($s.SignerCertificate.Subject))"; return $null }
        # Its temp folder is ours: it unpacks there, where nobody else can add a file.
        $psi = New-Object System.Diagnostics.ProcessStartInfo($exe)
        $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.WorkingDirectory = $work
        $psi.EnvironmentVariables['TEMP'] = $unpack; $psi.EnvironmentVariables['TMP'] = $unpack
        $proc = [System.Diagnostics.Process]::Start($psi)
        $found = $null
        for ($i = 0; $i -lt 60 -and -not $found; $i++) {
            Start-Sleep -Seconds 2
            $found = @(Get-ChildItem -LiteralPath $unpack -Filter 'mccleanup.exe' -Recurse -Depth 4 -File -ErrorAction SilentlyContinue) | Select-Object -First 1
        }
        if ($found) {
            # Unpacking done when the folder stops growing.
            $last = -1
            for ($i = 0; $i -lt 15; $i++) { $n = @(Get-ChildItem -LiteralPath $found.DirectoryName -Recurse -File -ErrorAction SilentlyContinue).Count; if ($n -eq $last) { break }; $last = $n; Start-Sleep -Seconds 2 }
        }
        # MCPR and what it started are stopped - its window waits for a click nobody makes.
        foreach ($c in @(Get-CimInstance Win32_Process -Filter "ParentProcessId=$($proc.Id)" -ErrorAction SilentlyContinue)) { Stop-Process -Id $c.ProcessId -Force -ErrorAction SilentlyContinue }
        Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue
        if (-not $found) { Write-CleanupLog '  not used: MCPR didn''t unpack mccleanup.exe within 2 minutes'; return $null }
        if (-not (Test-McAfeeSigned $found.FullName)) { Write-CleanupLog "  not used: mccleanup.exe's signature is $((Get-AuthenticodeSignature -LiteralPath $found.FullName).Status)"; return $null }
        Write-CleanupLog "  got it: $($found.FullName)"
        return $found
    }
    catch { Write-CleanupLog "  couldn't fetch it: $($_.Exception.Message)"; return $null }
}

# 2.65.1: settings that keep it away - policies (registry values under HKLM) and scheduled tasks to turn off (Lenovo's
# app promotion and messaging: the "new software" offers). Part of "found" too, so a PC cleaned before gets them once.
# Remove = $true: the value must not be there (a block set elsewhere that stops what should work). Read as a key
# (2.74.0): on a hashtable without it, .Remove is the hashtable's own Remove method - true - and every policy was removed.
function Test-CleanupPolicyRemove($Policy) { if ($Policy -is [System.Collections.IDictionary]) { [bool]$Policy['Remove'] } else { [bool]$Policy.Remove } }
function Get-CleanupPoliciesMissing {
    @(@($Targets.Policies) | Where-Object { $_ -and $_.Path } | Where-Object {
            $v = (Get-ItemProperty -LiteralPath $_.Path -Name $_.Name -ErrorAction SilentlyContinue).($_.Name)
            if (Test-CleanupPolicyRemove $_) { $null -ne $v } else { $null -eq $v -or [string]$v -ne [string]$_.Value } })
}
function Set-CleanupPolicies {
    foreach ($p in @(Get-CleanupPoliciesMissing)) {
        try {
            if (Test-CleanupPolicyRemove $p) { Remove-ItemProperty -LiteralPath $p.Path -Name $p.Name -Force -ErrorAction Stop; Write-CleanupLog "Policy removed: $($p.Path)\$($p.Name)"; continue }
            if (-not (Test-Path -LiteralPath $p.Path)) { [void](New-Item -Path $p.Path -Force -ErrorAction Stop) }
            [void](New-ItemProperty -LiteralPath $p.Path -Name $p.Name -Value $p.Value -PropertyType $(if ($p.Type) { $p.Type } else { 'DWord' }) -Force -ErrorAction Stop)
            Write-CleanupLog "Policy set: $($p.Path)\$($p.Name) = $($p.Value)"
        }
        catch { Write-CleanupLog "Policy not set: $($p.Path)\$($p.Name) ($($_.Exception.Message))" }
    }
}
function Get-CleanupTasksOn {
    # The listed scheduled tasks that are there and not turned off ('\Folder\Name').
    @(@($Targets.DisableTasks) | Where-Object { $_ } | ForEach-Object {
            $full = [string]$_; $i = $full.LastIndexOf('\')
            Get-ScheduledTask -TaskPath $full.Substring(0, $i + 1) -TaskName $full.Substring($i + 1) -ErrorAction SilentlyContinue } | Where-Object { $_ -and [string]$_.State -ne 'Disabled' })
}
# Applied once per settings version (sweep 2.65.3): Vantage re-enables its tasks when its add-ins update, and an admin's
# own policy may block a plug-in on purpose - checked each time, the detection failed again and Intune reinstalled for
# ever. A marker says they were applied for $Targets.SettingsVersion; a new version applies them once more.
function Get-CleanupSettingsKey { "HKLM:\SOFTWARE\IntuneAppCatalog\Cleanup\$($Targets.Name)" }
function Test-CleanupSettingsApplied {
    if (-not (@($Targets.Policies) + @($Targets.DisableTasks) | Where-Object { $_ }).Count) { return $true }
    return [string](Get-ItemProperty -LiteralPath (Get-CleanupSettingsKey) -Name SettingsVersion -ErrorAction SilentlyContinue).SettingsVersion -eq [string]$Targets.SettingsVersion
}
function Set-CleanupSettingsApplied {
    try {
        $k = Get-CleanupSettingsKey
        if (-not (Test-Path -LiteralPath $k)) { [void](New-Item -Path $k -Force -ErrorAction Stop) }
        [void](New-ItemProperty -LiteralPath $k -Name SettingsVersion -Value ([string]$Targets.SettingsVersion) -PropertyType String -Force -ErrorAction Stop)
    }
    catch { Write-CleanupLog "Settings marker not written: $($_.Exception.Message)" }
}
function Disable-CleanupTasks {
    foreach ($t in @(Get-CleanupTasksOn)) {
        try { [void](Disable-ScheduledTask -TaskPath $t.TaskPath -TaskName $t.TaskName -ErrorAction Stop); Write-CleanupLog "Scheduled task turned off: $($t.TaskPath)$($t.TaskName)" }
        catch { Write-CleanupLog "Scheduled task not turned off: $($t.TaskPath)$($t.TaskName) ($($_.Exception.Message))" }
    }
}

# The app's tests load the functions only.
# McAfee's suite - not WebAdvisor (its own uninstaller removes it, sweep 2.64.4), nor a business product the targets keep
# (sweep 2.65.5). Before the load-only return (2.73.0): the tests check them with made-up entries.
function Test-McAfeeSuiteName([string]$Name) { $Name -like 'McAfee*' -and $Name -notlike '*WebAdvisor*' -and -not (Test-CleanupLike $Name $Targets.Keep) }
# McAfee's business products on the PC - from every Uninstall entry (sweep 2.72.0: the programs to remove leave them out). -Entries: for the tests.
function Get-McAfeeBusinessEntries($Entries) {
    if (-not $Targets.McAfeeTool) { return @() }
    $all = if ($null -ne $Entries) { @($Entries) } else { Get-CleanupUninstallEntries }
    return @($all | Where-Object { $_.Name -like 'McAfee*' -and (Test-CleanupLike $_.Name $Targets.Keep) })
}
if ($CleanupLoadOnly) { return }

# ---------------------------------------------------------------- detection: found = nothing of the list left
if ($DetectOnly) {
    # An entry whose uninstaller and folder are gone isn't installed (2.80.53).
    if (-not @(Get-CleanupPrograms | Where-Object { -not $_.Orphan }).Count -and -not @(Get-CleanupPackages).Count -and (Test-CleanupSettingsApplied)) { Write-Output 'Nothing of the list is installed.'; exit 0 }
    exit 1
}

# ---------------------------------------------------------------- removal
Write-CleanupLog "---- Remove preinstalled apps ($($Targets.Name)) started"
$restart = $false; $busyInstaller = $false
# McAfee's own suite has no quiet uninstaller - its own one only asks why (a survey nobody answers). McAfee's removal
# tool (MCPR, its command-line mccleanup.exe) does it when its files are put next to this script (the app's packages
# folder, then Build package) - first, so the suite is gone before the list below (2.38.63).
# McAfee's suite - not WebAdvisor (its own uninstaller removes it below; McAfee's tool isn't asked to, sweep 2.64.4).
# Not McAfee's business products either (sweep 2.65.5): those the targets keep.
# From every Uninstall entry (sweep 2.72.0): the list of programs to remove leaves the kept ones out, so it never saw them.
$mcafeeBusiness = @(Get-McAfeeBusinessEntries)
if ($mcafeeBusiness.Count) { Write-CleanupLog "McAfee's removal tool not run: $(($mcafeeBusiness | ForEach-Object { $_.Name }) -join ', ') - a business product it could take along. Only the rest is removed." }
if ($Targets.McAfeeTool -and -not $mcafeeBusiness.Count -and @(Get-CleanupPrograms | Where-Object { Test-McAfeeSuiteName $_.Name }).Count) {
    $tool = Get-McAfeePackagedTool
    # Its own copy only when it is McAfee's (2.62.0) - one that isn't is left, and McAfee's is fetched as below.
    if ($tool -and -not (Test-McAfeeSigned $tool.FullName)) { Write-CleanupLog "  not used: $($tool.FullName) isn't validly signed by McAfee"; $tool = $null }
    # Not in the packages folder: fetched from McAfee (2.38.63) - see Get-McAfeeRemovalTool.
    if (-not $tool) { $tool = Get-McAfeeRemovalTool }
    if ($tool) {
        Remove-McAfeeTasks
        Disable-McAfeeSelfProtection $tool
        # Up to three runs (2.60.0): files that were still open come off in the next one; it stops at the first that
        # says done (0). Its 2 after a real run is "restart to finish"; at once (a build that won't run unattended) it isn't.
        for ($pass = 1; $pass -le 3; $pass++) {
            if ($pass -gt 1) { Write-CleanupLog "  run $pass of 3"; Start-Sleep -Seconds 5 }
            $run = Invoke-McAfeeRemovalTool $tool
            $code = $run.Code
            $worked = $code -in 0, 1641, 3010 -or ($code -eq 2 -and $run.Seconds -gt 5)
            Write-CleanupLog "  McAfee removal tool: exit code $code$(if ($code -eq 2 -and $worked) { ' - a restart finishes it' } elseif (-not $worked) { ' - it didn''t remove the suite' })"
            # A restart finishes what it removed - not what it failed to remove: "a restart may finish it" only when it worked.
            if ($worked) { $restart = $true }
            if ($code -eq 0 -or ($run.Seconds -le 5 -and $code -ne 0)) { break }
            # The suite gone from the list of programs (2.64.1): no second or third run - its tool can say "incomplete" (3)
            # for leftovers while McAfee is uninstalled; each run took nearly 7 minutes more. A restart clears what is left.
            if (-not @(Get-CleanupPrograms | Where-Object { Test-McAfeeSuiteName $_.Name }).Count) {
                Write-CleanupLog "  McAfee's suite is no longer installed$(if ($code -ne 0) { " - its tool still reported leftovers (exit code $code); a restart clears them" })"
                if ($code -ne 0) { $restart = $true }
                break
            }
        }
    }
    else { Write-CleanupLog 'McAfee''s suite needs McAfee''s removal tool and it couldn''t be fetched: put MCPR''s files (mccleanup.exe and the rest) in this app''s packages folder, then Build package and send it again.' }
}
# Store apps first (2.38.78): a program's uninstaller may wait on its Store part (Lenovo AI Now's AINowContextWin11).
foreach ($p in @(Get-CleanupPackages -All)) { Remove-CleanupPackage $p }
foreach ($e in @(Get-CleanupPrograms)) {
    # An uninstaller that can only ask (no quiet mode) is never started: it would wait for an answer nobody gives.
    if (Test-CleanupLike $e.Uninstall $Targets.NoUninstaller) { Write-CleanupLog "Not starting $($e.Name)'s own uninstaller - it only asks, it can't run unattended."; continue }
    $code = Remove-CleanupProgram $e
    Write-CleanupLog "  exit code $code"
    # Another installation running (sweep 2.65.5: Microsoft 365 Apps during Autopilot) - Intune is told to try again (1618).
    # Not removed by hand then (sweep 2.72.0): its uninstaller never ran - the retry does it properly.
    if ($code -eq 1618) { $busyInstaller = $true; continue }
    if ($code -in 1641, 3010) { $restart = $true }
    # Still listed after its uninstaller (failed, or stopped at its time limit): removed by hand when the list says so.
    elseif (($e.Force -or $e.UninstallerMissing) -and @(Get-CleanupPrograms | Where-Object { $_.Key -eq $e.Key }).Count) { [void](Remove-CleanupProgramByHand $e) }
}

# What keeps it away (2.65.1): the policies and the tasks turned off - after the programs, whose uninstallers may remove tasks.
Set-CleanupPolicies
Disable-CleanupTasks
$left = @(@(Get-CleanupPrograms | Where-Object { -not $_.Orphan } | ForEach-Object { $_.Name }) + @(Get-CleanupPackages | ForEach-Object { $_.Name }) | Select-Object -Unique)
# Some uninstallers (NSIS) hand over to a copy of themselves and return at once: up to 3 minutes for them to finish.
for ($wait = 0; $left.Count -and $wait -lt 12; $wait++) {
    Start-Sleep -Seconds 15
    $left = @(@(Get-CleanupPrograms | Where-Object { -not $_.Orphan } | ForEach-Object { $_.Name }) + @(Get-CleanupPackages | ForEach-Object { $_.Name }) | Select-Object -Unique)
}
# Said, not failed (sweep 2.65.3): a policy or task that couldn't be set (security software, a policy re-applied) is
# logged - the marker is written all the same, so the app isn't installed again and again over it.
$stillOn = @(@(Get-CleanupPoliciesMissing | ForEach-Object { "policy $($_.Path)\$($_.Name)" }) + @(Get-CleanupTasksOn | ForEach-Object { "task $($_.TaskPath)$($_.TaskName)" }))
if ($stillOn.Count) { Write-CleanupLog "Not set (left as it is): $($stillOn -join ', ')" }
Set-CleanupSettingsApplied
if ($left.Count) {
    Write-CleanupLog "Still installed: $($left -join ', ')$(if ($restart) { ' - a restart may finish it' })"
    # A restart may finish it (McAfee, some MSI): Intune restarts and the detection decides; else it failed and Intune tries again later.
    if ($restart) { exit 3010 }
    if ($busyInstaller) { Write-CleanupLog 'Another installation was running - Intune tries again (1618).'; exit 1618 }
    exit 1
}
Write-CleanupLog 'Done - nothing of the list is installed.'
if ($restart) { exit 3010 }
exit 0
