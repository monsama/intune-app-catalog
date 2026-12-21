function Get-CleanupTargets {
    # What "Remove preinstalled vendor apps - HP" removes (2.38.58): HP Wolf Security, HP's add-ons and McAfee WebAdvisor; HP Support
    # Assistant and what drivers, keys, audio, docks and the BIOS need stay. Name and Publisher take * as a wildcard.
    # Programs are removed in this order - HP Wolf Security's parts first, the console before what it needs.
    # Edit it here and in the detection rule alike.
    return @{
        Name     = 'HP'
        Programs = @(
            # McAfee WebAdvisor, which some HP PCs come with too (2.38.80) - its own uninstaller, quietly. Not McAfee's
            # suite: that one needs McAfee's removal tool - "Remove McAfee" (2.65.0).
            # Older versions are "McAfee WebAdvisor", newer ones "WebAdvisor by McAfee" (2.38.80: that one was missed).
            # Its uninstaller takes /s - with /S it shows a survey and waits for ever as SYSTEM (2.38.91).
            @{ Name = '*WebAdvisor*'; Publisher = '*McAfee*'; Switches = '/s'; Minutes = 5 }
            @{ Name = 'HP Wolf Security'; Publisher = '*HP*' }
            @{ Name = 'HP Wolf Security - Console'; Publisher = '*HP*' }
            @{ Name = 'HP Sure Click*'; Publisher = '*HP*' }
            @{ Name = 'HP Sure Sense*'; Publisher = '*HP*' }
            @{ Name = 'HP Sure Run*'; Publisher = '*HP*' }
            @{ Name = 'HP Sure Recover*'; Publisher = '*HP*' }
            @{ Name = 'HP Wolf Security*'; Publisher = '*HP*' }
            @{ Name = 'HP Client Security Manager*'; Publisher = '*HP*' }
            @{ Name = 'HP Security Update Service*'; Publisher = '*HP*' }
            # An InstallShield uninstaller (2.67.0): quiet only with a response file - "Yes, remove" and "don't restart".
            @{ Name = 'HP Connection Optimizer*'; Publisher = '*HP*'; Minutes = 10; Iss = @'
[InstallShield Silent]
Version=v7.00
File=Response File
[File Transfer]
OverwrittenReadOnly=NoToAll
[{6468C4A5-E47E-405F-B675-A70A70983EA6}-DlgOrder]
Dlg0={6468C4A5-E47E-405F-B675-A70A70983EA6}-MessageBox-0
Count=2
Dlg1={6468C4A5-E47E-405F-B675-A70A70983EA6}-SdFinishReboot-0
[{6468C4A5-E47E-405F-B675-A70A70983EA6}-MessageBox-0]
Result=6
[{6468C4A5-E47E-405F-B675-A70A70983EA6}-SdFinishReboot-0]
Result=1
BootOption=0
'@ }
            @{ Name = 'HP Documentation*'; Publisher = '*HP*' }
            @{ Name = 'HP Notifications*'; Publisher = '*HP*' }
            @{ Name = 'HP Insights*'; Publisher = '*HP*' }
            @{ Name = 'HP Presence Video*'; Publisher = '*HP*' }
            @{ Name = 'HP PC Hardware Diagnostics Windows*'; Publisher = '*HP*' }
        )
        # HP's Store apps (their package names start with AD2F1837.).
        Packages = @('AD2F1837.myHP*', 'AD2F1837.HPPrivacySettings*', 'AD2F1837.HPQuickDrop*', 'AD2F1837.HPWorkWell*', 'AD2F1837.HPJumpStarts*',
            'AD2F1837.HPEasyClean*', 'AD2F1837.HPSureShieldAI*', 'AD2F1837.HPQuickTouch*', 'AD2F1837.HPDesktopSupportUtilities*',
            'AD2F1837.HPPCHardwareDiagnosticsWindows*', 'AD2F1837.HPSystemInformation*', 'AD2F1837.HPInsights*')
        # Never removed: HP Support Assistant, and what keys, audio, power, docks and the BIOS need.
        Keep         = @('HP Support Assistant*', 'HP Hotkey*', 'HP System Event*', 'HP Audio*', 'HP Power Manager*', 'HP MAC Address*', 'HP Dock*', 'HP BIOS*', 'HP Sure Start*', 'HP Image Assistant*')
        KeepPackages = @('AD2F1837.HPSupportAssistant*', 'AD2F1837.HPSystemEventUtilityHost*', 'AD2F1837.HPAudioControl*', 'AD2F1837.HPPowerManager*', 'AD2F1837.HPHotkey*')
        McAfeeTool = $false
        NoUninstaller = @()
    }
}

# 2.80.53: before HP Wolf Security itself - an earlier version of it that an HP update left half removed: its settings
# under HKLM\SOFTWARE\Bromium\vSentry\<version> are still there, but Windows Installer has no such version any more. HP's
# own uninstaller reads those keys, finds "another version installed" and refuses to remove the active one (1603 on every
# run). Such a key is saved as a .reg file beside the log, then removed; a version still installed is left alone.
# -Root, -Installed: for the tests (a registry path; the DisplayVersions of the HP Wolf Security entries).
function Invoke-CleanupBeforeProgram($Entry, [string]$Root = 'HKLM:\SOFTWARE\Bromium\vSentry', $Installed) {
    if ([string]$Entry.Name -ne 'HP Wolf Security') { return }
    if (-not (Test-Path -LiteralPath $Root)) { return }
    $have = if ($null -ne $Installed) { @($Installed) } else { @(Get-CleanupUninstallEntries | Where-Object { $_.Name -eq 'HP Wolf Security' } | ForEach-Object { [string]$_.Version }) }
    if (-not @($have | Where-Object { $_ }).Count) { return }
    foreach ($k in @(Get-ChildItem -LiteralPath $Root -ErrorAction SilentlyContinue | Where-Object { $_.PSChildName -match '^\d+(\.\d+){3}$' })) {
        $v = [string]$k.PSChildName
        if ($have -contains $v) { continue }
        # Only what HP's uninstaller counts as a version: a key with its Version below it.
        if (-not @(Get-ChildItem -LiteralPath $k.PSPath -ErrorAction SilentlyContinue | Where-Object { $_.PSChildName -eq 'Version' }).Count) { continue }
        $save = [System.IO.Path]::ChangeExtension($LogFile, $null).TrimEnd('.') + "-vSentry-$v.reg"
        try {
            $native = ($k.Name -replace '^HKEY_LOCAL_MACHINE', 'HKLM')
            $p = Start-Process -FilePath 'reg.exe' -ArgumentList "export `"$native`" `"$save`" /y" -Wait -PassThru -WindowStyle Hidden
            if ($p.ExitCode -ne 0) { Write-CleanupLog "  an earlier version of it ($v) is half removed - its settings couldn't be saved first (reg export: $($p.ExitCode)), so they are left"; continue }
            Remove-Item -LiteralPath $k.PSPath -Recurse -Force -ErrorAction Stop
            Write-CleanupLog "  an earlier version of it ($v) was left half removed by an HP update - its settings removed so the installed one can go (saved: $save)"
        }
        catch { Write-CleanupLog "  an earlier version of it ($v) is half removed and its settings couldn't be removed: $($_.Exception.Message)" }
    }
}
