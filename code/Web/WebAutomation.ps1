# Intune App Catalog & Deployment
# Copyright (C) 2026 Viktor Ljuca <https://monsama.ch>
# SPDX-License-Identifier: GPL-2.0-or-later

<#
.SYNOPSIS
    The unattended managed-updates run: IntuneDeployment.ps1 -RunUpdates,
    started nightly by a Windows scheduled task (or "Run now").

    For every app with managed updates:
      - a version in pilot: ask Intune how the pilot devices did and apply
        the release rule (Get-ReleaseDecision) - promote it when it's ready
        and "promote automatically" is on, otherwise report wait / hold;
      - a Winget app with nothing in pilot: ask winget for the newest
        version - release it to pilot when "release automatically" is on,
        otherwise report it;
      - an own package: report a newer installer waiting in its folder
        (a person releases it - it's their installer).
    Writes a report (HTML and JSON, Logs\reports) and the Activity log.
    -PlanOnly: decides and reports, changes nothing.
    -FastTrackOnly: only the fast-track releases (urgent ones, judged in
    hours) - started every two hours by a second scheduled task; quiet when
    there is none.
    A release that passes the rule in one release ring goes on to the next
    ('advance'), and to everyone from the last one.
    After the run: the report keeps the share of devices on each app's
    current version (the Updates page's trend), and an alert goes to Teams
    and/or email when Settings > Alerts says so.

    Steps run exactly as from the page (Start-WebRelease, Start-WebReleaseFlow - the
    server chains a flow's steps and completion), waited for here (Wait-WebStepJob).
#>

function Global:Wait-WebStepJob {
    # Runs a started step to its end, the way the page's polling does (completion included): @{ ok; error; after; log }.
    param($Started, [int]$TimeoutMinutes = 90)
    if (-not $Started.ok) { return @{ ok = $false; error = [string]$Started.error; log = ''; jobs = 0 } }
    $job = [string]$Started.job; $offset = 0; $jobs = 1
    $log = New-Object System.Text.StringBuilder
    $deadline = (Get-Date).AddMinutes($TimeoutMinutes)
    while ($true) {
        $r = Get-WebJobPoll @{ job = $job; offset = $offset }
        if (-not $r.ok) { return @{ ok = $false; error = [string]$r.error; log = $log.ToString() } }
        if ($r.text) { [void]$log.Append($r.text); $offset = $r.offset }
        if ($r.done -and -not $r.text) {
            # A flow (2.38.42): the next step the completion started is followed too - -jobs says how many ran.
            if ($r.result -and $r.result.success -and $r.after -and $r.after.nextJob) { $job = [string]$r.after.nextJob; $offset = 0; $jobs++; continue }
            $ok = [bool](($r.result -and $r.result.success) -or ($r.after -and $r.after.flowDone -and $r.after.retireFailed)) -and -not ($r.after -and $r.after.ok -eq $false)
            $err = if ($ok) { '' } elseif ($r.after -and $r.after.ok -eq $false) { [string]$r.after.error } elseif ($r.result) { [string]$r.result.error } else { 'It did not finish.' }
            return @{ ok = $ok; error = $err; after = $r.after; log = $log.ToString(); jobs = $jobs }
        }
        if ((Get-Date) -gt $deadline) { return @{ ok = $false; error = "Still running after $TimeoutMinutes minutes - left to finish on its own."; log = $log.ToString() } }
        Start-Sleep -Milliseconds 700
    }
}

function Global:Invoke-ManagedUpdateRun {
    <#
      One run over the catalog's managed apps (see the file's header).
      Returns the process exit code: 0 when everything went as planned, 1
      when a step failed or the run couldn't start.
    #>
    param([switch]$PlanOnly, [switch]$FastTrackOnly)
    $started = Get-Date
    Set-Variable -Name WebChangeSource -Scope Global -Value $(if ($FastTrackOnly) { 'Fast-track run' } else { 'Nightly run' })
    $policy = $Global:App.ReleasePolicy
    $items = New-Object System.Collections.Generic.List[object]
    $say = { param($App, $Outcome, $Text) $items.Add([ordered]@{ app = [string]$App; outcome = [string]$Outcome; text = [string]$Text }); Write-Log "[$(if ($Outcome -eq 'failed') { 'WARN' } elseif ($Outcome -in 'released', 'promoted', 'withdrawn', 'advanced', 'raised') { 'OK' } else { 'INFO' })] Managed updates: $App - $Text" }
    $reportDir = Join-Path (Get-AppFolder -Kind Logs -Create) 'reports'
    if (-not (Test-Path -LiteralPath $reportDir)) { [void](New-Item -ItemType Directory -Path $reportDir -Force) }

    # One run at a time (a nightly one may still be going when someone clicks Run now).
    $lockFile = Join-Path $reportDir 'managed-updates.lock'
    if (Test-WebRunLockHeld $lockFile) { Write-Host "Another managed-updates run is going ($(Get-Content -LiteralPath $lockFile -Raw -ErrorAction SilentlyContinue))."; return 1 }
    # The stale lock as it was read (sweep 2.72.0): only that one is removed - a run that took the lock meanwhile keeps it.
    $staleLock = Get-Content -LiteralPath $lockFile -Raw -ErrorAction SilentlyContinue
    # The process and when it started: after a crash, Windows can give the number to another process - that one doesn't hold the run.
    # Taken only when no other run took it at the same moment (sweep 2.65.5: CreateNew - checked and written were two steps).
    $lockMine = "$PID|$((Get-Process -Id $PID).StartTime.ToUniversalTime().ToString('o'))"
    if ($null -ne $staleLock -and (Get-Content -LiteralPath $lockFile -Raw -ErrorAction SilentlyContinue) -eq $staleLock) { Remove-Item -LiteralPath $lockFile -Force -ErrorAction SilentlyContinue }
    try { $fs = [System.IO.File]::Open($lockFile, [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None); try { $bytes = [System.Text.Encoding]::UTF8.GetBytes($lockMine); $fs.Write($bytes, 0, $bytes.Length) } finally { $fs.Dispose() } }
    catch { Write-Host 'Another managed-updates run started at the same moment.'; return 1 }
    $failed = 0
    try {
        if (-not (Test-GraphCredentialsConfigured -Quiet)) { & $say '(all)' 'failed' 'The connection isn''t set up (Settings > Connection).'; $failed++ }
        else {
            # Health first: what every later step needs (certificate, sign-in, packages).
            if (-not $FastTrackOnly) {
                foreach ($h in @(Get-WebHealthChecks)) {
                    if ($h.level -eq 'failed') { & $say '(health)' 'failed' $h.text; $failed++ }
                    elseif ($h.level -eq 'warn') { & $say '(health)' 'health' $h.text }
                }
            }
            # 2.80.14: which winget apps install as an MSIX package (winget's manifest) - their detection asks Windows for the
            # package; one that changed is said, and its next release or Send settings carries it.
            if (-not $FastTrackOnly -and -not $PlanOnly) { try { foreach ($c in @(Update-WebMsixFamilies)) { & $say $c 'health' "installs as an MSIX package now - detected by it from its next release or Send settings" } } catch { Write-Log "[WARN] MSIX packages not looked at: $($_.Exception.Message)" } }
            # 2.80.15: winget apps devices list under another name (winget's manifest names it) - kept for Home, which offers
            # to use those names; nothing is changed by itself (the name is part of the detection sent to Intune).
            if (-not $FastTrackOnly -and -not $PlanOnly -and (Test-GraphCredentialsConfigured -Quiet)) { try { Update-WebInventoryNameHints } catch { Write-Log "[WARN] Names on devices not read: $($_.Exception.Message)" } }
            # 2.80.29: the NVD asked before the releases below (a new version that fixes a critical one goes on the fast track).
            $cveUpdate = $null; $swItems = @()
            if (-not $FastTrackOnly -and -not $PlanOnly -and $policy.CveCheck) {
                # 2.80.35: the programs on devices too (Devices > Software) - with an NVD API key many more a night.
                $inv = @()
                try { $sw = Get-WebSoftware @{}; if ($sw.ok) { $swItems = @($sw.items); $inv = @(@($sw.items) | ForEach-Object { [string]$(if ($_.cve) { $_.cve.product } else { Get-WebSoftwareProduct -Item $_ }) } | Where-Object { $_ } | Sort-Object -Unique) } } catch { Write-Log "[WARN] The programs on devices couldn't be read for the vulnerability lookup: $($_.Exception.Message)" }
                try { $cveUpdate = Update-WebCveData -Max $(if ($Global:App.NvdApiKey) { 400 } else { 40 }) -Inventory $inv }
                catch { & $say '(vulnerabilities)' 'health' "Known vulnerabilities couldn't be looked up: $(Get-InnermostErrorMessage $_.Exception)" }
            }
            # Pinned Winget versions whose download is gone: new devices can't install them. Such an app gets winget's
            # current version released to pilot below even with automatic release off or outside the release window
            # (2.38.37) - still through the pilot, never straight to everyone.
            $dlGone = @{}
            $pilotGone = @{}
            if (-not $FastTrackOnly) {
                foreach ($a in @((Read-WebCatalogRecords).Apps | Where-Object { $_.managedUpdates -and $_.appId -and -not $_.retiringSince -and $_.wingetId -and -not (Test-StoreProductId $_.wingetId) -and $_.metadata -and [string]$_.metadata.appVersion })) {
                    $dl = Test-WebPinnedDownload -WingetId $a.wingetId -Version ([string]$a.metadata.appVersion)
                    if ($dl.status -in 'gone', 'notinwinget') { & $say $a.appName 'health' $dl.text; $dlGone[[string]$a.appName] = $true }
                    # The version in pilot too (2.38.89): gone from winget, it's replaced by winget's newest version below.
                    $pv = Get-WebAppRelease $a
                    if ($pv -and [string]$pv.version -and [string]$pv.version -ne [string]$a.metadata.appVersion) {
                        # Only when it was gone at an earlier run too (2.38.96): one link that failed once (a vendor's server, a
                        # manifest being changed) doesn't make the nightly run withdraw a pilot by itself.
                        $before = (Get-WebDownloadChecks)["$($a.wingetId)|$([string]$pv.version)"]
                        $pdl = Test-WebPinnedDownload -WingetId $a.wingetId -Version ([string]$pv.version)
                        if ($pdl.status -in 'gone', 'notinwinget') {
                            $today = (Get-Date).ToString('yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture)
                            $sure = $before -and [string]$before.status -in 'gone', 'notinwinget' -and ([string]$before.at).Length -ge 10 -and ([string]$before.at).Substring(0, 10) -ne $today
                            & $say $a.appName 'health' "In pilot: $($pdl.text)$(if (-not $sure) { ' If it is still gone at the next run, that run replaces it with winget''s newest version.' })"
                            if ($sure) { $pilotGone[[string]$a.appName] = $true }
                        }
                    }
                }
            }
            $window = Test-ReleaseWindow -Now (Get-Date) -Policy $policy
            # A test tenant's catalog gates which Winget versions this one releases by itself.
            $gateApps = $null
            if ($policy.GatePath) {
                $gateApps = Read-WebCatalogFolder $policy.GatePath
                if ($null -eq $gateApps) { & $say '(test tenant)' 'failed' "The test tenant's catalog folder ($($policy.GatePath)) can't be read - nothing is released automatically."; $failed++; $gateApps = @() }
            }
            $catalog = Read-WebCatalogRecords
            $managed = @($catalog.Apps | Where-Object { $_.managedUpdates -and $_.appId -and -not $_.retiringSince })
            if ($FastTrackOnly) { $managed = @($managed | Where-Object { $p = Get-WebAppRelease $_; $p -and $p.fastTrack }) }
            if (-not $managed.Count -and -not $FastTrackOnly) { & $say '(all)' 'none' 'No deployed app has managed updates.' }
            # The newest winget versions, for the Winget apps with nothing in pilot - and (2.38.119) every other app's winget
            # package as well, so the Updates page and the Apps list show the morning's versions without Check winget.
            # Only the first ones count when winget can't be asked; the others are for the lists.
            $askWinget = @($managed | Where-Object { $_.wingetId -and -not (Test-StoreProductId ([string]$_.wingetId)) -and -not (Get-WebAppRelease $_) -and -not $FastTrackOnly })
            $askAlso = @()
            if (-not $FastTrackOnly) {
                $asked = @($askWinget | ForEach-Object { ([string]$_.wingetId).ToLowerInvariant() })
                $askAlso = @($catalog.Apps | Where-Object { -not $_.retiringSince } | ForEach-Object { [string]$(if ($_.wingetId) { $_.wingetId } else { $_.watchWinget }) } |
                    Where-Object { $_ -and -not (Test-StoreProductId $_) -and $asked -notcontains $_.ToLowerInvariant() } | Sort-Object -Unique)
            }
            # What winget said on this run (2.38.120) - a release goes by that only, not by a version kept from an earlier ask.
            $runLatest = @{}
            if ($askWinget.Count -or $askAlso.Count) {
                Sync-WebWingetLatest
                if (-not $Global:App.WingetLatest) { $Global:App.WingetLatest = [hashtable]::Synchronized(@{}) }
                # winget.exe on Windows; on the server winget's package index (Test-WingetPackageId uses either).
                if ((Get-Command winget.exe -ErrorAction SilentlyContinue) -or (Test-WingetIndexUsable)) {
                    foreach ($a in $askWinget) {
                        $w = Test-WingetPackageId -AppName $a.appName -WingetId $a.wingetId
                        if ($w.Ok -and $w.Version) { $Global:App.WingetLatest[([string]$a.wingetId).ToLowerInvariant()] = [string]$w.Version; $runLatest[([string]$a.wingetId).ToLowerInvariant()] = [string]$w.Version }
                        elseif (-not $w.Ok) { & $say $a.appName 'failed' "winget couldn't be asked: $($w.Result)"; $failed++ }
                    }
                    foreach ($id in $askAlso) {
                        $w = Test-WingetPackageId -AppName $id -WingetId $id
                        if ($w.Ok -and $w.Version) { $Global:App.WingetLatest[$id.ToLowerInvariant()] = [string]$w.Version }
                    }
                    Save-WebWingetLatest -Ids (@($askWinget | ForEach-Object { [string]$_.wingetId }) + $askAlso) -Full
                }
                elseif ($askWinget.Count) { & $say '(winget)' 'failed' 'Neither winget.exe nor winget''s package index can be asked here, so new Winget versions weren''t looked for.'; $failed++ }
            }
            # No pilot groups (2.38.40, every path since 2.38.42): a release goes straight to everyone - a pilot assigned
            # to nobody would wait for ever. Dot-sourced, so $failed counts here.
            $noPilot = -not @(Get-ReleaseRingGroups -Rings @(Get-WebReleaseRings) -Ring 0).Count
            # A pilot left unassigned, given to everyone: the promote flow (the server runs its steps and completion).
            $toEveryone = {
                param($App, [string]$Ver, [string]$Note)
                $was = [string]$(if ($App.metadata) { $App.metadata.appVersion })
                $p = Wait-WebStepJob (Start-WebReleaseFlow @{ name = $App.appName; flow = 'promote' })
                if ($p.ok) { & $say $App.appName 'promoted' "$Ver released to everyone - there are no pilot groups$Note$(if ($p.after.retireFailed) { " - but $was kept its assignments: $($p.after.retireError)" })." }
                else { & $say $App.appName 'failed' "$Ver is in Intune, but giving it to everyone failed: $($p.error)"; $failed++ }
            }
            # A release is one flow now (2.38.42): created, then assigned to pilot - or given to everyone - by the server.
            $released = {
                param($App, [string]$Ver, $Made, [string]$Note)
                $was = [string]$(if ($App.metadata) { $App.metadata.appVersion })
                if (-not $Made.ok) {
                    if ($Made.jobs -gt 1 -or ($Made.after -and $Made.after.nextError)) { & $say $App.appName 'failed' "$Ver is in Intune, but $(if ($noPilot) { 'giving it to everyone' } else { 'assigning it to pilot' }) failed: $(if ($Made.after -and $Made.after.nextError) { $Made.after.nextError } else { $Made.error })" }
                    else { & $say $App.appName 'failed' "Releasing $Ver failed: $($Made.error)" }
                    $failed++; return
                }
                if ($Made.after -and $Made.after.nextError) { & $say $App.appName 'failed' "$Ver is in Intune, but its next step couldn't start: $($Made.after.nextError)"; $failed++; return }
                if ($noPilot) { & $say $App.appName 'promoted' "$Ver released to everyone - there are no pilot groups$Note$(if ($Made.after.retireFailed) { " - but $was kept its assignments: $($Made.after.retireError)" })." }
                else { & $say $App.appName 'released' "$Ver released to the pilot groups (now $was for everyone else)$Note." }
            }
            foreach ($a in $managed) {
                # One app's surprise doesn't stop the run (sweep 2.72.0: a bad download address threw, and every app after it,
                # the clean-up, the backup and the weekly summary were skipped every night).
                try {
                $pilot = Get-WebAppRelease $a
                $current = [string]$(if ($a.metadata) { $a.metadata.appVersion })
                if ($pilot -and $pilotGone.ContainsKey([string]$a.appName)) {
                    # Its pilot version can no longer be downloaded (2.38.89): new pilot devices can't install it, so the pilot
                    # would wait for ever. Withdrawn, and winget's newest version released to pilot in its place - by itself
                    # even with automatic release off or outside the release window, as for a gone version everyone has.
                    $byHand = ' Withdraw it, or release another version by hand (its Versions: Release).'
                    # No pilot groups (2.38.96): the replacement would go straight to everyone, untested - a person decides that.
                    if ($noPilot) { & $say $a.appName 'hold' "$($pilot.version) in pilot can no longer be downloaded - not replaced by itself: there are no pilot groups, so a new version would go straight to everyone.$byHand"; continue }
                    # winget asked the way the rest of the run asks it (2.38.96): not reachable is a failure, not "nothing newer".
                    if (-not ((Get-Command winget.exe -ErrorAction SilentlyContinue) -or (Test-WingetIndexUsable))) { & $say $a.appName 'failed' "$($pilot.version) in pilot can no longer be downloaded, and neither winget.exe nor winget's package index can be asked here - not replaced."; $failed++; continue }
                    $w = Test-WingetPackageId -AppName $a.appName -WingetId $a.wingetId
                    if (-not $w.Ok) { & $say $a.appName 'failed' "$($pilot.version) in pilot can no longer be downloaded - winget couldn't be asked: $($w.Result)"; $failed++; continue }
                    $latest = [string]$w.Version
                    $gate = if ($null -ne $gateApps) { Get-GateVersion -App $a -GateApps $gateApps } else { $null }
                    $rep = Get-GonePilotReplacement -PilotVersion ([string]$pilot.version) -Latest $latest -Blocked @($a.blockedVersions) -Gate $gate
                    if (-not $rep.Version) { & $say $a.appName 'hold' "$($pilot.version) in pilot can no longer be downloaded - not replaced: $($rep.Reason).$byHand"; continue }
                    # The replacement must be downloadable before the pilot is withdrawn (2.38.96) - else nothing would replace it.
                    $nd = Test-WebPinnedDownload -WingetId $a.wingetId -Version $rep.Version
                    if ($nd.status -ne 'ok') { & $say $a.appName 'hold' "$($pilot.version) in pilot can no longer be downloaded - not replaced: $($rep.Version)'s download couldn't be confirmed either ($($nd.text)).$byHand"; continue }
                    if ($PlanOnly) { & $say $a.appName 'available' "$($pilot.version) in pilot can no longer be downloaded - this run would withdraw it and release $($rep.Version) to pilot."; continue }
                    $w1 = Wait-WebStepJob (Start-WebReleaseFlow @{ name = $a.appName; flow = 'withdraw' })
                    if (-not ($w1.after -and $w1.after.flowDone -and $w1.after.ok -ne $false)) { & $say $a.appName 'failed' "$($pilot.version) in pilot can no longer be downloaded, but withdrawing it failed - nothing else changed: $(if ($w1.after -and $w1.after.error) { $w1.after.error } else { $w1.error })"; $failed++; continue }
                    # 2.80.28: not the package's fault (winget dropped its download) - no known problem kept for it.
                    Remove-WebPackageIssue -App $a -Kind 'withdrawn' -Version ([string]$pilot.version)
                    $made = Wait-WebStepJob (Start-WebRelease @{ name = $a.appName; version = $rep.Version; fastTrack = [bool]$dlGone.ContainsKey([string]$a.appName) })
                    . $released $a $rep.Version $made " - replacing $($pilot.version) in pilot, which can no longer be downloaded$(if (-not $w1.after.deleted) { " ($($pilot.version) couldn't be deleted from Intune: $($w1.after.error))" })"
                    continue
                }
                if ($pilot) {
                    # Created, but its pilot groups never assigned (that step failed): assigned now, then judged from the next run on.
                    if ($pilot.unassigned) {
                        if ($PlanOnly) { & $say $a.appName 'available' "$($pilot.version) is in Intune but not assigned to the pilot groups yet - this run would $(if ($noPilot) { 'give it to everyone (there are no pilot groups)' } else { 'assign it' })."; continue }
                        if ($noPilot) { . $toEveryone $a ([string]$pilot.version) ' (it was never assigned)'; continue }
                        $re = Wait-WebStepJob (Start-WebReleaseFlow @{ name = $a.appName; flow = 'pilot' })
                        if ($re.ok) { & $say $a.appName 'released' "$($pilot.version) assigned to the pilot groups (the assignment had failed before)." } else { & $say $a.appName 'failed' "$($pilot.version) is still not assigned to pilot: $($re.error)"; $failed++ }
                        continue
                    }
                    $st = Get-WebPilotStatus $pilot -App $a
                    if (-not $st.ok) { & $say $a.appName 'failed' "$($pilot.version) in pilot - its install status couldn't be read: $($st.error)"; $failed++; continue }
                    # Too many failed: withdrawn by itself, when that switch is on (any day - the release window is for giving out, not taking back).
                    if (Test-AutoWithdraw -Counts $st.counts -Percent ([double]$policy.AutoWithdrawPercent)) {
                        $why = Get-WebHoldReason $pilot
                        if ($PlanOnly) { & $say $a.appName 'hold' "$($pilot.version) would be withdrawn: $($st.reason)$(if ($why) { " Why: $why" })"; continue }
                        $w1 = Wait-WebStepJob (Start-WebReleaseFlow @{ name = $a.appName; flow = 'withdraw' })
                        # Its catalog step too (sweep 2.64.4): a withdrawal whose completion failed was reported as done.
                        if (-not ($w1.after -and $w1.after.flowDone -and $w1.after.ok -ne $false)) { & $say $a.appName 'failed' "Withdrawing $($pilot.version) failed: $(if ($w1.after -and $w1.after.error) { $w1.after.error } else { $w1.error })"; $failed++; continue }
                        $w2 = $w1.after
                        & $say $a.appName 'withdrawn' "$($pilot.version) withdrawn automatically - at least $($policy.AutoWithdrawPercent) % of devices failed ($($st.reason))$(if ($why) { " Why: $why" })$(if (-not $w2.deleted) { " It couldn't be deleted from Intune: $($w2.error)" })"
                        Add-WebPackageIssue -App $a -Kind 'withdrawn' -Version ([string]$pilot.version) -Text "$($pilot.version) withdrawn by the nightly run - $($st.reason)$(if ($why) { " Why: $why" })"
                        continue
                    }
                    if ($st.action -eq 'hold') {
                        $why = Get-WebHoldReason $pilot; if ($why) { $st.reason = "$($st.reason) Why: $why" }
                        # 2.80.28: held for failed installs - kept as a known problem of its package (not a hold for too few devices).
                        if ($st.reason -match '% failed, more than' -and -not $PlanOnly) { Add-WebPackageIssue -App $a -Kind 'held' -Version ([string]$pilot.version) -Text "$($pilot.version) held in pilot - $($st.reason)" }
                    }
                    # A fast-track release was marked urgent by a person: it goes on when ready even with automatic promotion off.
                    $auto = $policy.AutoPromote -or $st.fastTrack
                    # Outside the release window, nothing is given out by itself (a fast-track release doesn't wait).
                    if ($auto -and -not $st.fastTrack -and -not $window.Open -and $st.action -in 'advance', 'promote') { & $say $a.appName 'ready' "$($pilot.version) is ready ($($st.reason)) - waiting for the release window: $($window.Reason)."; continue }
                    if ($st.action -eq 'advance') {
                        if ($PlanOnly -or -not $auto) { & $say $a.appName 'ready' "$($pilot.version) is ready for the next ring: $($st.reason)$(if (-not $auto) { ' Give it to the next ring (automatic promotion is off).' })"; continue }
                        $adv = Wait-WebStepJob (Start-WebReleaseFlow @{ name = $a.appName; flow = 'advance' })
                        if (-not $adv.ok) { & $say $a.appName 'failed' "Giving $($pilot.version) to the next ring failed - nothing else changed: $($adv.error)"; $failed++; continue }
                        $done = $adv.after
                        & $say $a.appName 'advanced' "$($pilot.version) is in ring $([int]$done.ring + 1) ($($done.ringName)) now ($($st.reason))"
                        continue
                    }
                    if ($st.action -ne 'promote') { & $say $a.appName $st.action "$($pilot.version) in $(if ($st.ringCount -gt 1 -and -not $st.fastTrack) { "ring $($st.ring + 1) ($($st.ringName))" } else { 'pilot' }): $($st.reason)"; continue }
                    if ($PlanOnly -or -not $auto) { & $say $a.appName 'ready' "$($pilot.version) is ready for everyone: $($st.reason)$(if (-not $auto) { ' Promote it (automatic promotion is off).' })"; continue }
                    $p1 = Wait-WebStepJob (Start-WebReleaseFlow @{ name = $a.appName; flow = 'promote' })
                    $done = $p1.after
                    if (-not ($done -and $done.flowDone)) { & $say $a.appName 'failed' "Promoting $($pilot.version) failed - nothing else changed: $($p1.error)"; $failed++; continue }
                    if ($done.ok -ne $false) { & $say $a.appName 'promoted' "$($pilot.version) promoted to everyone ($($st.reason))$(if ($done.retireFailed) { " - but $current kept its assignments: $($done.retireError)" })$(if (@($done.notes).Count) { ' ' + (@($done.notes) -join ' ') })" }
                    else { & $say $a.appName 'failed' "Promoting $($pilot.version): $($done.error)"; $failed++ }
                    continue
                }
                if ($a.wingetId) {
                    $latest = [string]$runLatest[([string]$a.wingetId).ToLowerInvariant()]
                    if (-not $latest) { & $say $a.appName 'current' "winget gave no version for it this time (not asked, or not found) - nothing released."; continue }
                    if ((Compare-AppVersionText $current $latest) -ne 1) { & $say $a.appName 'current' "$(if ($current) { $current } else { 'Its version' }) is the newest on winget."; continue }
                    if (@($a.blockedVersions) -contains $latest) { & $say $a.appName 'available' "winget offers $latest (now $current) - not released by itself: it was withdrawn or rolled back before. Release it by hand to try it again."; continue }
                    if ($null -ne $gateApps) {
                        $gate = Get-GateVersion -App $a -GateApps $gateApps
                        if (-not $gate.Version) { & $say $a.appName 'available' "winget offers $latest (now $current) - not released: $($gate.Reason)."; continue }
                        $latest = $gate.Version
                        # The test tenant's version may be one that was withdrawn or rolled back here.
                        if (@($a.blockedVersions) -contains $latest -or (Compare-AppVersionText $current $latest) -ne 1) { & $say $a.appName 'available' "The test tenant has $latest (now $current) - not released by itself: $(if (@($a.blockedVersions) -contains $latest) { 'it was withdrawn or rolled back here before' } else { 'not newer than the current one' })."; continue }
                    }
                    $urgent = $dlGone.ContainsKey([string]$a.appName)
                    # 2.80.29: the new version fixes a critical known vulnerability (CVSS 9+) of the current one - released on the
                    # fast track (pilot for hours, then everyone) and outside the release window; automatic release off still asks a person.
                    $cveFix = Get-WebCveUrgentFix -App $a -Version $latest
                    if ($PlanOnly) { & $say $a.appName 'available' "winget offers $latest (now $current).$(if ($urgent) { " $current can no longer be downloaded - this run would release $latest to pilot." })$(if ($cveFix.Urgent) { " $latest - $($cveFix.Text): this run would release it on the fast track." })"; continue }
                    # Nobody gets it (2.43.0): raised in place - the same app in Intune, the new version - there is no one to release it to.
                    if (Test-WebReleaseInPlace $a) {
                        if (-not $policy.AutoRaiseUnused) { & $say $a.appName 'available' "winget offers $latest (now $current) - nobody gets it: Release new version > Update to new version raises it (automatic raising is off)."; continue }
                        # The same care as a release (sweep 2.43.0): inside the release window, and only a version winget can still download.
                        if (-not $window.Open) { & $say $a.appName 'available' "winget offers $latest (now $current) - nobody gets it; raised in the release window: $($window.Reason)."; continue }
                        $rdl = Test-WebPinnedDownload -WingetId $a.wingetId -Version $latest
                        if ($rdl.status -in 'gone', 'notinwinget') { & $say $a.appName 'available' "winget offers $latest (now $current) - not raised: $($rdl.text)"; continue }
                        $q = Invoke-WithCatalogLock { Update-WebAppQuick @{ name = [string]$a.appName; field = 'appVersion'; value = $latest } }
                        if (-not $q.ok) { & $say $a.appName 'failed' "Raising it to $latest failed: $($q.error)"; $failed++; continue }
                        $sent = Wait-WebStepJob (Start-WebDeploy @{ name = [string]$a.appName; metadataOnly = $true })
                        if (-not $sent.ok) { & $say $a.appName 'failed' "Set to $latest in the catalog, but sending it to Intune failed: $($sent.error) - Send settings tries again."; $failed++; continue }
                        & $say $a.appName 'raised' "raised from $current to $latest in place - nobody gets it, so no pilot was needed"
                        continue
                    }
                    # Nowhere to go (2.38.133): held with why - it failed with the same refusal every night.
                    if (Test-WebReleaseHasNoGroups $a) { & $say $a.appName 'available' "winget offers $latest (now $current) - not released: $(Get-WebReleaseNoGroupsText -App $a)"; continue }
                    if (-not $policy.AutoRelease -and -not $urgent) {
                        if ($cveFix.Urgent) { & $say $a.appName 'ready' "winget offers $latest (now $current) - $($cveFix.Text). Release it soon, on the fast track (automatic release is off)."; continue }
                        & $say $a.appName 'available' "winget offers $latest (now $current). Release it to pilot (automatic release is off)."; continue
                    }
                    if (-not $window.Open -and -not $urgent -and -not $cveFix.Urgent) { & $say $a.appName 'available' "$latest is ready to release (now $current) - waiting for the release window: $($window.Reason)."; continue }
                    # 2.64.0: on the fast track when the version everyone has can no longer be downloaded - new devices fail with
                    # 0x8A150017 until the new one reaches everyone, so it goes on in hours (with automatic promotion off too).
                    $made = Wait-WebStepJob (Start-WebRelease @{ name = $a.appName; version = $latest; fastTrack = [bool](($urgent -or $cveFix.Urgent) -and -not $noPilot) })
                    . $released $a $latest $made $(if ($urgent) { $(if ($noPilot) { "; $current could no longer be downloaded" } else { " - by itself because $current can no longer be downloaded: new devices couldn't install it" }) } elseif ($cveFix.Urgent) { " - on the fast track: $($cveFix.Text)" } else { '' })
                    continue
                }
                # Own packages: a newer installer - downloaded from the app's address, when it has one - released by itself when the app says so.
                $dl = ''
                if ($a.autoRelease -and $a.downloadUrl -and -not $PlanOnly) {
                    $got = Save-WebInstallerDownload $a
                    if (-not $got.ok) { & $say $a.appName 'failed' $got.text; $failed++ } else { $dl = " $($got.text)" }
                }
                $inst = Get-WebInstallerInfo $a.appName -SetupFile ([string]$a.setupFile)
                # Watching a winget package (2.36.0): said when it has a newer version than the app and its folder - getting it is a click (the app's menu).
                $watchNote = ''
                if ($a.watchWinget -and -not $PlanOnly -and ((Get-Command winget.exe -ErrorAction SilentlyContinue) -or (Test-WingetIndexUsable))) {
                    $ww = Test-WingetPackageId -AppName $a.appName -WingetId $a.watchWinget
                    if ($ww.Ok -and $ww.Version) {
                        if (-not $Global:App.WingetLatest) { $Global:App.WingetLatest = [hashtable]::Synchronized(@{}) }
                        $Global:App.WingetLatest[([string]$a.watchWinget).ToLowerInvariant()] = [string]$ww.Version
                        Save-WebWingetLatest -Ids @([string]$a.watchWinget)
                        $ahead = if ($inst.version) { $inst.version } else { $current }
                        if ((Compare-AppVersionText $ahead $ww.Version) -eq 1) { $watchNote = " winget ($($a.watchWinget)) has $($ww.Version) - Get new installer (the app's menu) puts it in its folder." }
                    }
                }
                if (-not ($inst.version -and (Compare-AppVersionText $current $inst.version) -eq 1)) { & $say $a.appName $(if ($watchNote) { 'available' } else { 'current' }) "$current - no newer installer in its folder.$dl$watchNote"; continue }
                if (@($a.blockedVersions) -contains [string]$inst.version) { & $say $a.appName 'available' "The installer in its folder is $($inst.version) (now $current) - not released by itself: it was withdrawn or rolled back before. Release it by hand to try it again."; continue }
                if (-not $a.autoRelease -or $PlanOnly) { & $say $a.appName 'available' "The installer in its folder is $($inst.version) (now $current)$(if (-not $a.autoRelease) { ' - release it from the app (automatic release is off for this app).' } else { '.' })$dl"; continue }
                if (-not $window.Open) { & $say $a.appName 'available' "The installer in its folder is $($inst.version) (now $current) - waiting for the release window: $($window.Reason).$dl"; continue }
                if (Test-WebReleaseHasNoGroups $a) { & $say $a.appName 'available' "The installer in its folder is $($inst.version) (now $current) - not released: $(Get-WebReleaseNoGroupsText -App $a)"; continue }
                $built = Wait-WebStepJob (Start-WebPackage @{ names = @($a.appName) })
                if (-not $built.ok) { & $say $a.appName 'failed' "Building the package for $($inst.version) failed: $($built.error)"; $failed++; continue }
                $made = Wait-WebStepJob (Start-WebRelease @{ name = $a.appName; version = $inst.version; productCode = $inst.productCode })
                . $released $a ([string]$inst.version) $made " ($($inst.file))$dl"
                } catch { & $say $a.appName 'failed' "It stopped with an error: $(Get-InnermostErrorMessage $_.Exception)"; $failed++ }
            }
        }
        # Superseded releases beyond the newest one (kept for rollback): deleted from Intune when the switch is on.
        if (-not $FastTrackOnly -and (Test-GraphCredentialsConfigured -Quiet)) {
            foreach ($a in @((Read-WebCatalogRecords).Apps | Where-Object { $_.appId -and (@(Get-WebPreviousReleases $_).Count -gt 1 -or @(@($_.releases) | Where-Object { $_ -and $_.state -eq 'rolledback' }).Count) })) {
                if ($PlanOnly -or -not $policy.CleanupOld) {
                    $plan = Remove-WebOldReleases @{ name = $a.appName; planOnly = $true }
                    & $say $a.appName 'cleanup' "Superseded release(s) $(@($plan.plan) -join ', ') could be deleted from Intune ($(@($plan.kept) -join ', ') is kept for rollback)$(if (-not $policy.CleanupOld) { ' - automatic clean-up is off.' } else { '.' })"
                    continue
                }
                $c = Remove-WebOldReleases @{ name = $a.appName }
                if (@($c.removed).Count) { & $say $a.appName 'cleaned' "Deleted superseded release(s) $(@($c.removed) -join ', ') from Intune; kept $(@($c.kept) -join ', ') for rollback." }
                if (@($c.failed).Count) { & $say $a.appName 'failed' "Couldn't delete: $(@($c.failed) -join '; ')"; $failed++ }
                # Being changed right now (2.79.3: a release or send of it) - said, and tried again the next night.
                if (-not $c.ok -and $c.error) { & $say $a.appName 'skipped' "Old releases not cleaned up: $($c.error) - the next run tries again." }
            }
        }
        # Full nightly runs only: drift (and its fix), the catalog backup, the monthly report on the month's first run.
        if (-not $FastTrackOnly -and -not $PlanOnly -and (Test-GraphCredentialsConfigured -Quiet)) {
            if ($policy.DriftCheck) {
                foreach ($d in @(Invoke-WebNightlyDrift -Fix:([bool]$policy.DriftFix))) { & $say $d.app $d.outcome $d.text; if ($d.outcome -eq 'failed') { $failed++ } }
            }
            # The groups of devices with an older version (2.38.84): devices added, the ones up to date taken out.
            foreach ($g in @(Update-WebOlderGroups -Auto:([bool]$policy.AutoOlderGroups))) { & $say $g.app $g.outcome $g.text; if ($g.outcome -eq 'failed') { $failed++ } }
            # 2.46.2: the apps in Intune without managed updates - in the report too, so it covers every app: what updates
            # each one, a newer installer waiting in an own package's folder, and its installs on devices older than the
            # catalog's version (Intune's inventory). Nothing is released for them - that stays a person's Send to Intune.
            try {
                $unmanaged = @((Read-WebCatalogRecords).Apps | Where-Object { -not $_.managedUpdates -and $_.appId -and -not $_.retiringSince } | Sort-Object { [string]$_.appName })
                $own = @($unmanaged | Where-Object { -not $_.wingetId -and -not $_.office -and $_.metadata -and $_.metadata.appVersion })
                $olderOwn = @{}
                if ($own.Count) { $inv = Invoke-WebGraph -Permission 'DeviceManagementManagedDevices.Read.All' -Action { param($Graph) Get-WebOlderOnDevices -Graph $Graph -Apps $own }.GetNewClosure(); if ($inv.ok -and $inv.value) { $olderOwn = $inv.value } }
                foreach ($a in $unmanaged) {
                    $wk = [string]$a.wingetId; $cur = [string]$(if ($a.metadata) { $a.metadata.appVersion })
                    if ($a.office -and -not $wk) { & $say $a.appName 'unmanaged' 'Microsoft 365 Apps - Microsoft updates it on its update channel.'; continue }
                    if ($wk -and (Test-StoreProductId $wk)) { & $say $a.appName 'unmanaged' 'A Microsoft Store app - the Store updates it.'; continue }
                    if ($wk) { & $say $a.appName 'unmanaged' "Installs winget's newest version when it installs - nothing to release (managed updates are off)."; continue }
                    # 2.64.0: a starter set script app that watches a winget package (TeamViewer fetched from TeamViewer): its
                    # scripts carry winget's newest as the minimum version devices should have - brought up to date and sent
                    # when the switch is on (in the release window), else said. Scripts changed here are never replaced by itself.
                    # 2.80.67: any starter app with newer scripts - this version's fixes too, not only a newer minimum version - by
                    # the same switch (Keep starter apps' scripts current).
                    $ss0 = $null; try { $ss0 = Get-WebStarterScriptState $a } catch { }
                    if ($ss0 -and -not $ss0.current) {
                        $ss = $ss0
                        $wv = if ([string]$a.watchWinget -and $Global:App.WingetLatest) { [string]$Global:App.WingetLatest[([string]$a.watchWinget).ToLowerInvariant()] } else { '' }
                        # Sweep 2.80.68: a watching app whose winget version isn't known here - the scripts this version would write
                        # carry no minimum version at all: left alone, said.
                        if ([string]$a.watchWinget -and -not $wv) { & $say $a.appName 'available' (Get-StarterAutoUpdate -Current $false -Edited $ss0.edited -Watch ([string]$a.watchWinget) -WingetUnknown).Why; continue }
                        # A raised minimum only when the scripts it has want an older one; else this version's fix.
                        $haveMin = [regex]::Match([string]$(try { [System.IO.File]::ReadAllText((Join-Path (Join-Path (Get-AppFolder -Kind Packages) (Get-SafeFileNameForApp -Name $a.appName)) 'Install.ps1')) } catch { '' }), "(?m)^\`$MinVersion = '([^']*)'").Groups[1].Value
                        $raise = [bool]($wv -and $haveMin -ne $wv)
                        $what = if ($raise) { "$wv of $($a.watchWinget)" } else { 'its newer scripts' }
                        $act = Get-StarterAutoUpdate -Current $false -Edited $ss.edited -WingetVersion $(if ($raise) { $wv } else { '' }) -Watch ([string]$a.watchWinget) -Auto ([bool]$policy.AutoWatchScripts) -InIntune ([bool]$a.appId) -WindowOpen ([bool]$window.Open) -WindowReason ([string]$window.Reason)
                        if ($true) {
                            if ($act.Do -ne 'update') { & $say $a.appName 'available' $act.Why }
                            else {
                                $su = Update-WebStarterScripts @{ name = [string]$a.appName }
                                if (-not $su.ok) { & $say $a.appName 'failed' "Updating $what failed: $($su.error)"; $failed++ }
                                else {
                                    $bt = Wait-WebStepJob (Start-WebPackage @{ names = @([string]$a.appName) })
                                    if (-not $bt.ok) { & $say $a.appName 'failed' "Its scripts are updated ($what), but building its package failed: $($bt.error) - Send to Intune builds and sends it."; $failed++ }
                                    else {
                                        $sn = Wait-WebStepJob (Start-WebDeploy @{ name = [string]$a.appName })
                                        if ($sn.ok) { & $say $a.appName 'raised' $(if ($raise) { "Its scripts now want $wv of $($a.watchWinget) at least, and are in Intune - devices with an older one update." } else { "Its newer scripts (this version of the app's) are in, built and sent to Intune." }) }
                                        else { & $say $a.appName 'failed' "Its scripts are updated ($what) and built, but sending failed: $($sn.error) - Send to Intune tries again."; $failed++ }
                                    }
                                }
                            }
                            continue
                        }
                    }
                    if (-not $cur) { & $say $a.appName 'unmanaged' 'No version in the catalog - it installs the newest when it installs. Its page (Versions) shows the versions on devices.'; continue }
                    $inst = $null; try { $inst = Get-WebInstallerInfo $a.appName -SetupFile ([string]$a.setupFile) } catch { }
                    if ($inst -and $inst.version -and (Compare-AppVersionText $cur ([string]$inst.version)) -eq 1) { & $say $a.appName 'available' "The installer in its folder is $($inst.version) (in Intune: $cur) - managed updates are off: Send to Intune sends it." }
                    else { & $say $a.appName 'unmanaged' "$cur - no newer installer in its folder (managed updates are off)." }
                    $o = $olderOwn[[string]$a.appName]
                    if ($o -and [int]$o.devices) { & $say $a.appName 'older' "$($o.devices) install$(if ([int]$o.devices -ne 1) { 's' }) on devices older than $cur (Intune's inventory): $((@($o.versions) | Select-Object -First 4 | ForEach-Object { "$($_.version) ($($_.devices))" }) -join ', ')." }
                }
            }
            catch { & $say '(other apps)' 'failed' "The apps without managed updates couldn't be looked at: $(Get-InnermostErrorMessage $_.Exception)"; $failed++ }
            if ($policy.MonthlyReport) {
                $lastMonth = (Get-Date).AddMonths(-1).ToString('yyyy-MM')
                if (-not (Test-Path -LiteralPath (Join-Path $reportDir "monthly-$lastMonth.html"))) {
                    $m = Send-WebMonthlyReport -Month $lastMonth
                    & $say 'Monthly report' $(if ($m.error) { 'failed' } else { 'report' }) "$lastMonth report written$(if (@($m.sent).Count) { " and sent ($(@($m.sent) -join ', '))" })$(if ($m.error) { " - sending failed: $($m.error)" })."
                    if ($m.error) { $failed++ }
                }
            }
        }
        # 2.64.0: the weekly summary - on the first nightly run of a week (its file says it was written).
        if (-not $FastTrackOnly -and -not $PlanOnly -and $policy.WeeklyDigest -and -not (Test-Path -LiteralPath (Join-Path $reportDir "weekly-$(Get-IsoWeekText (Get-Date)).sent"))) {
            try {
                $wd = Send-WebWeeklyDigest
                # Its own mark (sweep 2.64.0): "Create this week's summary" by hand writes the HTML too, and mustn't stop this one.
                # Not when sending failed (sweep 2.64.4) - the next run tries again.
                if (-not $wd.error) { Set-Content -LiteralPath (Join-Path $reportDir "weekly-$($wd.week).sent") -Value (Get-Date).ToString('o') }
                & $say 'Weekly summary' $(if ($wd.error) { 'failed' } else { 'report' }) "Week $($wd.week): $(Format-Count ($wd.count) 'item') to look at$(if (@($wd.sent).Count) { " - sent ($(@($wd.sent) -join ', '))" })$(if ($wd.error) { " - sending failed: $($wd.error)" })."
                if ($wd.error) { $failed++ }
            }
            catch { & $say 'Weekly summary' 'failed' "It couldn't be made: $(Get-InnermostErrorMessage $_.Exception)"; $failed++ }
        }
        # Sweep 2.80.32: inside the run's lock, and in a plan-only run too (they were after the lock, and never in a plan).
        # 2.80.27: the devices that need a look - not synced for a week, little free space, not compliant, an older Windows
        # build than most - in the report and the alert, once a night (not with a fast-track run).
        if (-not $FastTrackOnly -and (Test-GraphCredentialsConfigured -Quiet)) {
            # Only what is new since last night raises an alert (sweep 2.80.27: some PC is always short of space - an alert
            # every night); the same as last night is still in the report and the daily summary (outcome 'devices known').
            try {
                $dv = Find-WebDevices @{ query = '' }
                if ($dv.ok) {
                    # Sweep 2.80.32: by the devices of each kind, not the line's text (its free space changed each night, so the
                    # line was new every night): known when each of its devices was there last night too.
                    $lastFile = Join-Path $reportDir 'devices-attention.json'
                    $last = @{}
                    if (Test-Path -LiteralPath $lastFile) { try { $lj = Get-Content -LiteralPath $lastFile -Raw | ConvertFrom-Json; if ($lj -isnot [array]) { foreach ($p in @($lj.PSObject.Properties)) { $last[$p.Name] = @($p.Value) } } } catch { $last = @{} } }
                    $now = @(Set-DeviceAttentionKnown -Items @(Get-DeviceAttentionItems -Devices @($dv.devices)) -Last $last)
                    foreach ($it in $now) { $items.Add($it) }
                    if (-not $PlanOnly) { $keep = [ordered]@{}; foreach ($it in $now) { $keep[[string]$it.kind] = @($it.names) }; [System.IO.File]::WriteAllText($lastFile, (ConvertTo-Json -InputObject $keep -Depth 3 -Compress), (New-Object System.Text.UTF8Encoding($false))) }
                }
            }
            catch { Write-Log "[WARN] Managed updates: the devices couldn't be read for the report: $($_.Exception.Message)" }
        }
        # 2.80.28: the deployed versions' known vulnerabilities (NVD, Settings > Security) - NVD asked again for the products
        # whose answer is a week old; an app with one of CVSS 7 or more is said - alerted only when new since last night.
        if ($policy.CveCheck) {
            try {
                $cu = $cveUpdate
                if ($cu -and @($cu.failed).Count) { & $say '(vulnerabilities)' 'health' "The NVD couldn't be asked for $(@($cu.failed).Count) product(s) - tried again at the next run: $(@($cu.failed | Select-Object -First 3) -join '; ')" }
                foreach ($c in @(Get-WebCveReport -ReportDir $reportDir -PlanOnly:$PlanOnly -Software $swItems)) { $items.Add($c) }
            }
            catch { & $say '(vulnerabilities)' 'health' "Known vulnerabilities couldn't be looked up: $(Get-InnermostErrorMessage $_.Exception)" }
        }
        if (-not $FastTrackOnly -and -not $PlanOnly -and $policy.BackupCatalog) {
            $b = Invoke-WebCatalogBackup
            & $say '(backup)' $(if ($b.ok) { 'backup' } else { 'failed' }) $b.text
            if (-not $b.ok) { $failed++ }
        }
    }
    catch { & $say '(run)' 'failed' "The run stopped: $($_.Exception.Message)"; $failed++ }
    # Only its own lock (sweep 2.65.5) - not one another run wrote meanwhile.
    finally { if ((Get-Content -LiteralPath $lockFile -Raw -ErrorAction SilentlyContinue) -eq $lockMine) { Remove-Item -LiteralPath $lockFile -Force -ErrorAction SilentlyContinue } }

    # A fast-track pass with nothing on the fast track leaves no report (it runs every two hours).
    if ($FastTrackOnly -and -not $items.Count) { Write-Host 'No fast-track release.'; return 0 }
    # The trend: how many devices have each app's current version, kept with the report (nightly runs only).
    $trend = $null
    if (-not $FastTrackOnly) {
        try {
            $ov = Get-WebUpdatesOverview -NoInventory
            if ($ov.ok -and $ov.connected) {
                $trend = [ordered]@{ onCurrentPercent = $ov.summary.onCurrentPercent; devices = $ov.summary.devices
                    apps = @(@($ov.rows) | Where-Object { $_.managed -and $null -ne $_.onCurrentPercent } | ForEach-Object { [ordered]@{ app = $_.name; version = $_.current; percent = $_.onCurrentPercent } }) }
            }
        }
        catch { Write-Log "[WARN] Managed updates: the device counts for the trend couldn't be read: $($_.Exception.Message)" }
    }
    # Failed installs rising (2.73.0): an app whose failed devices went up by 5 or more since the last nightly run, at least
    # doubling, is said - so the alert reaches Teams or mail, not only Home. Each night's counts kept in failures.json.
    if (-not $FastTrackOnly -and -not $PlanOnly) {
        try {
            $io = Get-WebInstallOverview $null
            if ($io.ok) {
                # With how each was counted (sweep 2.74.0): per PC, or Intune's summary (a PC once per device and once per
                # user) - compared only like with like, so a read that fell back to the summary isn't a doubling.
                $nowF = @{}; foreach ($x in @($io.rows)) { if ($x.known) { $nowF[[string]$x.name] = "$([int]$x.failed)/$(if ($x.perPc) { 'pc' } else { 'sum' })" } }
                $ff = Join-Path $reportDir 'failures.json'; $prevF = @{}
                if (Test-Path -LiteralPath $ff) { try { $j = Get-Content -LiteralPath $ff -Raw | ConvertFrom-Json; foreach ($pp in @($j.PSObject.Properties)) { $prevF[[string]$pp.Name] = [string]$pp.Value } } catch { $prevF = @{} } }
                foreach ($k in @($nowF.Keys | Sort-Object)) {
                    if (-not $prevF.ContainsKey($k) -or $prevF[$k] -notmatch '^(\d+)/(pc|sum)$') { continue }
                    $was = [int]$Matches[1]; $wasKind = $Matches[2]; [void]($nowF[$k] -match '^(\d+)/(pc|sum)$'); $is = [int]$Matches[1]
                    if ($wasKind -ne $Matches[2]) { continue }
                    if ($is - $was -ge 5 -and $is -ge 2 * [Math]::Max($was, 1)) { & $say $k 'failed' "Failed installs rose from $was to $is since the last nightly run - the app's page (Devices) shows which devices and why."; $failed++ }
                }
                [System.IO.File]::WriteAllText($ff, ($nowF | ConvertTo-Json -Depth 2), (New-Object System.Text.UTF8Encoding($false)))
            }
        }
        catch { Write-Log "[WARN] Managed updates: the failed installs couldn't be compared with last night: $($_.Exception.Message)" }
        # Winget apps winget can't install for the whole device (2.75.0: a manifest without a scope) - kept for Home, which
        # offers Send as package. Read each night (the manifests are the network), not each time Home opens.
        try {
            $ns = @(@((Read-WebCatalogRecords).Apps | Where-Object { $_.managedUpdates -and $_.wingetId -and $_.appId }) | ForEach-Object { $t = Get-WebNoMachineScope -App $_; if ($t) { [ordered]@{ app = [string]$_.appName; text = $t; v = 2 } } })
            [System.IO.File]::WriteAllText((Join-Path $reportDir 'noscope.json'), (ConvertTo-Json -InputObject @($ns) -Depth 3), (New-Object System.Text.UTF8Encoding($false)))
        }
        catch { Write-Log "[WARN] Managed updates: the winget manifests' scopes couldn't be checked: $($_.Exception.Message)" }
    }
    $report = [ordered]@{ started = $started.ToString('yyyy-MM-dd HH:mm', [Globalization.CultureInfo]::InvariantCulture); finished = (Get-Date).ToString('yyyy-MM-dd HH:mm', [Globalization.CultureInfo]::InvariantCulture); planOnly = [bool]$PlanOnly; fastTrackOnly = [bool]$FastTrackOnly; failed = $failed
        policy = $policy; items = $items.ToArray(); trend = $trend; fastTrack = [bool]$FastTrackOnly }
    # The alert (Teams / email) - its own failure is reported, not fatal.
    $sent = Send-ManagedUpdateAlert $report
    if ($sent.error) { $report.items = @($report.items) + @([ordered]@{ app = '(alert)'; outcome = 'failed'; text = $sent.error }); $report.failed = ++$failed }
    # Fast-track runs (every 2 hours while one is in pilot) are named apart: they must not push the nightly reports - the
    # monthly report and the trend read those - out of the folder.
    $base = Join-Path $reportDir ("managed-updates-" + $(if ($FastTrackOnly) { 'ft-' }) + $started.ToString('yyyy-MM-dd-HHmmss'))
    [System.IO.File]::WriteAllText("$base.json", ($report | ConvertTo-Json -Depth 6), (New-Object System.Text.UTF8Encoding($false)))
    [System.IO.File]::WriteAllText("$base.html", (ConvertTo-ManagedUpdateReportHtml $report), (New-Object System.Text.UTF8Encoding($false)))
    # Kept: the nightly reports of the last 400 days, the last 60 fast-track runs.
    @(@(Get-ChildItem -LiteralPath $reportDir -Filter 'managed-updates-ft-*.json' -File | Sort-Object Name -Descending | Select-Object -Skip 60) +
        @(Get-ChildItem -LiteralPath $reportDir -Filter 'managed-updates-2*.json' -File | Where-Object { ((Get-Date) - $_.LastWriteTime).TotalDays -gt 400 })) | ForEach-Object {
        Remove-Item -LiteralPath $_.FullName -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath ($_.FullName -replace '\.json$', '.html') -Force -ErrorAction SilentlyContinue
    }
    Write-Host "Report: $base.html"
    Write-Log "[$(if ($failed) { 'WARN' } else { 'OK' })] Managed updates run$(if ($PlanOnly) { ' (plan only)' }): $(Format-Count ($items.Count) 'item'), $(Format-Count $failed 'failure'). Report: $base.html"
    return $(if ($failed) { 1 } else { 0 })
}

# ---------------------------------------------------------------- the nightly run's other work

function Global:Get-WebConnectionCertificate {
    # The connection's certificate on this PC: @{ Cert; Store } or $null.
    $t = ([string]$Global:App.GraphCertificateThumbprint) -replace '\s', ''
    if (-not $t) { return $null }
    foreach ($loc in 'CurrentUser', 'LocalMachine') {
        $c = Find-AppStoreCertificate $t -Store $loc
        if ($c) { return @{ Cert = $c; Store = "Cert:\$loc\My" } }
    }
    return $null
}

function Global:Get-WebHealthChecks {
    <#
      What the nightly run needs to keep working: the connection's
      certificate (found, private key, not expiring within 30 days), a
      Graph call that works, the shared Winget package and the packaging
      tool when apps need them, and free disk space.
      @(@{ level = ok|warn|failed; text }).
    #>
    $out = New-Object System.Collections.Generic.List[object]
    $add = { param($l, $t) $out.Add([ordered]@{ level = $l; text = $t }) }
    if (-not (Test-GraphCredentialsConfigured -Quiet)) { & $add 'failed' "The connection isn't set up (Settings > Connection)."; return , $out.ToArray() }
    if ($Global:App.TestGraph) { & $add 'ok' "Test mode: the certificate isn't checked." }
    else {
        $found = Get-WebConnectionCertificate
        $h = Get-CertificateHealth -NotAfter $(if ($found) { $found.Cert.NotAfter } else { $null }) -Now (Get-Date)
        & $add $h.Level $h.Text
        if ($found -and -not $found.Cert.HasPrivateKey) { & $add 'failed' "The connection certificate in $($found.Store) has no private key - sign-in fails." }
    }
    $probe = Invoke-WebGraph -Permission 'DeviceManagementApps.ReadWrite.All' -Action { param($Graph) [void](& $Graph 'https://graph.microsoft.com/beta/deviceAppManagement/mobileApps?$select=id&$top=1'); $true }
    if ($probe.ok) { & $add 'ok' 'Signing in to Microsoft Graph works.' } else { & $add 'failed' "Signing in to Microsoft Graph failed: $($probe.error)" }
    # 2.80.28: the app registration's own certificates and secrets in Entra ID - when the last one expires (Application.Read.All, optional).
    if ($probe.ok) { try { $ch = Get-WebAppCredentialCheck; if ($ch) { & $add $ch.Level $ch.Text } } catch { } }
    $apps = @((Read-WebCatalogRecords).Apps | Where-Object { $_.managedUpdates })
    if (@($apps | Where-Object { $_.wingetId }).Count) { [void](Initialize-SharedWingetPackage) }
    if (@($apps | Where-Object { $_.wingetId }).Count -and -not (Test-Path -LiteralPath (Get-SharedPackagePath))) { & $add 'warn' "The shared Winget package (init.intunewin) is missing - Winget releases can't be created. Settings > Storage builds it." }
    if (@($apps | Where-Object { -not $_.wingetId -and $_.autoRelease }).Count) {
        $tool = Get-PackagingToolPath
        if ((Get-PackagerChoice) -eq 'tool' -and (-not $tool -or -not (Test-Path -LiteralPath $tool))) { & $add 'warn' "The packaging tool (IntuneWinAppUtil.exe) is missing - custom packages can't be built. Settings > Storage downloads it, or switch to the built-in packager." }
    }
    try {
        $root = [System.IO.Path]::GetPathRoot((Get-AppFolder -Kind Catalog))
        if ($root) { $free = (New-Object System.IO.DriveInfo($root)).AvailableFreeSpace; if ($free -lt 1GB) { & $add 'warn' "Only $([Math]::Round($free / 1MB)) MB free on $root." } }
    }
    catch { }
    return $out.ToArray()
}

function Global:Invoke-WebNightlyDrift {
    <#
      Checks in detail, unattended: every deployed app against Intune
      (settings, groups, dependencies) and the assignments Intune has that
      the catalog doesn't. @(@{ app; outcome = drift|fixed|failed; text }).
      -Fix: Push groups for the apps whose assignments drifted.
    #>
    param([switch]$Fix)
    $items = New-Object System.Collections.Generic.List[object]
    $rows = New-Object System.Collections.Generic.List[object]
    foreach ($start in @({ Start-WebCheckDetails @{} }, { Start-WebCheckAssign @{} })) {
        $s = & $start
        if (-not $s.ok) { if ($s.error -notlike 'No deployed app*') { $items.Add([ordered]@{ app = '(drift)'; outcome = 'failed'; text = "The drift check couldn't start: $($s.error)" }) }; continue }
        $r = Wait-WebStepJob $s
        if (-not $r.ok) { $items.Add([ordered]@{ app = '(drift)'; outcome = 'failed'; text = "The drift check failed: $($r.error)" }); continue }
        foreach ($f in @($r.after.findings)) { if ($f -and -not $f.failed) { $rows.Add($f) } }
    }
    $fixable = New-Object System.Collections.Generic.List[string]
    foreach ($g in @($rows | Group-Object { [string]$(if ($_.catalogName) { $_.catalogName } else { $_.app }) })) {
        $areas = @($g.Group | ForEach-Object { [string]$_.area } | Select-Object -Unique)
        $what = @($g.Group | Select-Object -First 3 | ForEach-Object { "$($_.area): $($_.problem)" }) -join '; '
        $items.Add([ordered]@{ app = $g.Name; outcome = 'drift'; text = "Intune differs from the catalog - $what$(if ($g.Count -gt 3) { "; $($g.Count - 3) more" }). Checks has the details." })
        if (@($areas | Where-Object { $_ -in 'Groups', 'Unknown assignments', 'Assignment filter', 'Notifications' }).Count -and $g.Name) { $fixable.Add($g.Name) }
    }
    if ($Fix -and $fixable.Count) {
        # Never creates groups unattended (2.38.32): a mistyped group name made an empty group at night.
        $p = Wait-WebStepJob (Start-WebPushGroups @{ names = $fixable.ToArray(); mode = 'Apply'; createMissing = $false })
        # Fixed: their drift is no longer "differs" on Home - only what wasn't about groups stays.
        if ($p.ok) { foreach ($it in @($items | Where-Object { $_.outcome -eq 'drift' -and $fixable -contains [string]$_.app -and ([string]$_.text) -notmatch '(Metadata|Dependencies|Supersedence|Package)' })) { $it.outcome = 'fixed' } }
        if ($p.ok) { $items.Add([ordered]@{ app = ($fixable -join ', '); outcome = 'fixed'; text = "Pushed the catalog's groups again - Intune's assignments match the catalog." }) }
        else { $items.Add([ordered]@{ app = ($fixable -join ', '); outcome = 'failed'; text = "Pushing the catalog's groups failed: $($p.error)" }) }
    }
    return $items.ToArray()
}

function Global:Get-WebHoldReason {
    # Why pilot devices failed a release: the install status report's error codes, most common first ('' when none could be read).
    param($Pilot)
    $id = [string]$Pilot.appId
    $read = Invoke-WebGraph -Permission 'DeviceManagementApps.ReadWrite.All' -Action { param($Graph) Get-AppInstallStatusRows -AppId $id -Invoke $Graph -MaxRows 1000 }
    if (-not $read.ok) { return '' }
    return [string](Get-InstallErrorSummary -Rows @($read.value.Rows)).Text
}

function Global:Test-WebGitRepoSafe {
    <#
      Why the catalog folder's git repository mustn't be run ('' when it may):
      its .git owned by someone other than this user, a filter (which runs a
      command on add) in its .gitattributes or config, or an fsmonitor.
    #>
    param([string]$Folder)
    $gitDir = Join-Path $Folder '.git'
    # A .git file ("gitdir: \\elsewhere") points at a repository this check can't see: refused.
    if (-not (Test-Path -LiteralPath $gitDir -PathType Container)) { return 'its .git is not a folder (it points elsewhere).' }
    if ($IsLinux -or $IsMacOS) {
        # Linux (the server version): owned by the user the app runs as.
        $owner = [string](& stat -c '%U' -- $gitDir 2>$null); $me = [Environment]::UserName
        if ($owner -and $me -and $owner.Trim() -ne $me) { return "its .git belongs to $($owner.Trim()), not $me." }
    }
    else {
        try {
            $owner = (Get-Acl -LiteralPath $gitDir).Owner
            $me = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name
            if ($owner -and $me -and $owner -ne $me -and $owner -notmatch '\\Administrators$') { return "its .git belongs to $owner, not you." }
        }
        catch { }
    }
    # Every .gitattributes in the folder (not only the top one), and the repository's own.
    $attrs = @(Get-ChildItem -LiteralPath $Folder -Filter '.gitattributes' -File -Recurse -Force -ErrorAction SilentlyContinue | Where-Object { $_.FullName -notlike "$gitDir*" } | ForEach-Object { $_.FullName }) + @(Join-Path (Join-Path $gitDir 'info') 'attributes')
    foreach ($f in $attrs) {
        if ((Test-Path -LiteralPath $f) -and ((Get-Content -LiteralPath $f -Raw) -match '(filter|diff|merge)\s*=')) { return "$f sets a filter, diff or merge driver." }
    }
    # The config: only plain sections - an include, a filter, signing (gpg.program), a driver... could run a command.
    $cfg = Join-Path $gitDir 'config'
    if (Test-Path -LiteralPath $cfg) {
        $text = [string](Get-Content -LiteralPath $cfg -Raw)
        # Git's own reading of the file (runs nothing; includes not followed): a section or key on the same line as
        # another ("[core] [include] path=...") doesn't slip past a line-by-line look.
        $keys = @(& git config --file $cfg --no-includes --list --name-only 2>$null | ForEach-Object { ([string]$_).ToLowerInvariant() })
        if ($LASTEXITCODE -ne 0) { return 'git couldn''t read its config.' }
        $sections = @($keys | ForEach-Object { ($_ -split '\.')[0] }) + @([regex]::Matches($text, '\[\s*([A-Za-z0-9.-]+)') | ForEach-Object { $_.Groups[1].Value.ToLowerInvariant() })
        $sections = @($sections | Select-Object -Unique)
        $odd2 = @($keys | Where-Object { ($_ -split '\.')[-1] -in 'fsmonitor', 'hookspath', 'attributesfile', 'sshcommand', 'askpass', 'pager', 'editor', 'gitproxy', 'path' })
        if ($odd2.Count) { return "its config sets a program or file for git to use: $($odd2 -join ', ')." }
        $odd = @($sections | Where-Object { $_ -notin 'core', 'user', 'remote', 'branch', 'init', 'gui', 'pull', 'push', 'fetch', 'gc' })
        if ($odd.Count) { return "its config has section(s) this app doesn't run git with: $($odd -join ', ')." }
        if ($text -match '(?im)^\s*(fsmonitor|hookspath|attributesfile|sshcommand|askpass|pager|editor|gitproxy)\s*=') { return 'its config sets a program for git to run (fsmonitor, hooks path, attributes file, ssh, pager or editor).' }
    }
    return ''
}

function Global:Invoke-WebCatalogBackup {
    # A zip of the catalog's app files in the Backups folder (the last 30 kept); a commit too when the catalog folder is a git repository.
    $cat = Get-AppFolder -Kind Catalog
    $files = @(Get-ChildItem -LiteralPath $cat -Filter '*.json' -File -ErrorAction SilentlyContinue)
    if (-not $files.Count) { return @{ ok = $true; text = 'No app files to back up.' } }
    $dir = Get-AppFolder -Kind Backups -Create
    $zip = Join-Path $dir ("catalog-" + (Get-Date).ToString('yyyy-MM-dd-HHmmss') + ".zip")
    try { Compress-Archive -LiteralPath @($files | ForEach-Object { $_.FullName }) -DestinationPath $zip -CompressionLevel Optimal -ErrorAction Stop }
    catch { return @{ ok = $false; text = "The catalog backup failed: $($_.Exception.Message)" } }
    @(Get-ChildItem -LiteralPath $dir -Filter 'catalog-*.zip' -File | Sort-Object Name -Descending | Select-Object -Skip 30) | ForEach-Object { Remove-Item -LiteralPath $_.FullName -Force -ErrorAction SilentlyContinue }
    $text = "Backed up $(Format-Count ($files.Count) 'app file') to $zip."
    # 2.80.28: a copy in a second place (Settings > Storage > Backup: a share or another disk) - a lost server keeps its catalog.
    $copy = Copy-WebBackupElsewhere -Zip $zip -To ([string]$Global:App.ReleasePolicy.BackupCopyTo)
    # A copy that failed is said, and the git commit still made (sweep 2.80.32: it returned first - a share offline for a
    # week, no commits that week).
    $copyOk = -not $copy -or $copy.ok
    if ($copy) { $text += " $($copy.text)" }
    $gitDir = Join-Path $cat '.git'
    if ($Global:App.ReleasePolicy.BackupGit -and (Test-Path -LiteralPath $gitDir) -and (Get-Command git -ErrorAction SilentlyContinue)) {
        # Only a repository this user owns, with no hooks, fsmonitor or filters of its own: on a share, someone
        # else could otherwise put a command in its .git that runs here, as the user who holds the certificate.
        $why = Test-WebGitRepoSafe $cat
        if ($why) { return @{ ok = $copyOk; text = "$text The changes weren't committed: $why" } }
        $hooks = Join-Path ([System.IO.Path]::GetTempPath()) ('intunecat-nohooks-' + [guid]::NewGuid().ToString('N'))
        [void](New-Item -ItemType Directory -Path $hooks -Force)
        $noAttr = Join-Path $hooks 'attributes'; [void](New-Item -ItemType File -Path $noAttr -Force)
        $safe = @('-c', 'core.fsmonitor=false', '-c', "core.hooksPath=$hooks", '-c', 'core.untrackedCache=false', '-c', "core.attributesFile=$noAttr", '-c', 'commit.gpgSign=false', '-c', 'tag.gpgSign=false')
        $changes = & git -C $cat @safe status --porcelain -- '*.json' 2>$null
        if ($changes) {
            & git -C $cat @safe add -- '*.json' 2>$null | Out-Null
            & git -C $cat @safe commit --no-verify -q -m "Catalog as of $((Get-Date).ToString('yyyy-MM-dd HH:mm', [Globalization.CultureInfo]::InvariantCulture)) (nightly run)" 2>$null | Out-Null
            $text += $(if ($LASTEXITCODE -eq 0) { ' Committed the changes to the catalog''s git repository.' } else { ' The git commit failed - see git status in the catalog folder.' })
        }
        Remove-Item -LiteralPath $hooks -Recurse -Force -ErrorAction SilentlyContinue
    }
    return @{ ok = $copyOk; text = $text }
}

function Global:Copy-WebBackupElsewhere {
    # The backup zip copied to -To (the last 30 kept there); $null without a folder, else @{ ok; text }.
    param([string]$Zip, [string]$To)
    if (-not $To) { return $null }
    try {
        if (-not (Test-Path -LiteralPath $To -PathType Container)) { throw "the folder $To isn't there (or can't be reached)" }
        $dest = Join-Path $To (Split-Path $Zip -Leaf)
        Copy-Item -LiteralPath $Zip -Destination $dest -Force -ErrorAction Stop
        if ((Get-Item -LiteralPath $dest).Length -ne (Get-Item -LiteralPath $Zip).Length) { throw 'the copy has another size than the backup' }
        @(Get-ChildItem -LiteralPath $To -Filter 'catalog-*.zip' -File | Sort-Object Name -Descending | Select-Object -Skip 30) | ForEach-Object { Remove-Item -LiteralPath $_.FullName -Force -ErrorAction SilentlyContinue }
        return @{ ok = $true; text = "Copied to $To." }
    }
    catch { return @{ ok = $false; text = "Copying it to the second place failed: $(Get-InnermostErrorMessage $_.Exception) - the backup in the Backups folder is fine." } }
}

function Global:Read-WebCatalogFolder {
    # Every app in another catalog folder (the test tenant's), as app records - read only.
    param([string]$Path)
    if (-not $Path -or -not (Test-Path -LiteralPath $Path -PathType Container)) { return $null }
    return @(Get-ChildItem -LiteralPath $Path -Filter '*.json' -File -ErrorAction SilentlyContinue | ForEach-Object {
            try { ConvertTo-AppRecord (Get-Content -LiteralPath $_.FullName -Raw -Encoding UTF8 | ConvertFrom-Json) } catch { }
        })
}

function Global:Test-WebPublicIPv4Inside([byte[]]$b) {
    # False for an IPv6 address carrying a non-public IPv4 one (6to4, NAT64, IPv4-compatible) - see Test-WebPublicHost.
    $v4 = $null
    if ($b[0] -eq 0x20 -and $b[1] -eq 0x02) { $v4 = [byte[]]@($b[2], $b[3], $b[4], $b[5]) }
    elseif (-not @($b[0..11] | Where-Object { $_ }).Count -or ($b[0] -eq 0 -and $b[1] -eq 0x64 -and $b[2] -eq 0xFF -and $b[3] -eq 0x9B -and -not @($b[4..11] | Where-Object { $_ }).Count)) { $v4 = [byte[]]@($b[12], $b[13], $b[14], $b[15]) }
    if (-not $v4) { return $true }
    $x = $v4[0]; $y = $v4[1]
    return -not ($x -eq 10 -or $x -eq 0 -or $x -eq 127 -or ($x -eq 172 -and $y -ge 16 -and $y -le 31) -or ($x -eq 192 -and $y -eq 168) -or ($x -eq 169 -and $y -eq 254) -or ($x -eq 100 -and $y -ge 64 -and $y -le 127) -or $x -ge 224 -or ($x -eq 192 -and $y -eq 0 -and $v4[2] -eq 0) -or ($x -eq 198 -and $y -in 18, 19))
}

function Global:Test-WebPublicHost {
    <#
      Whether every address -HostName resolves to is a public one (2.38.34) - not loopback, private (10/8, 172.16/12,
      192.168/16, 100.64/10, fc00::/7), link-local (169.254/16, fe80::/10) or unspecified. Used for addresses taken
      from catalog data (a homepage), so they can't be used to reach the server's own network.
    #>
    param([string]$HostName)
    try { $ips = @([System.Net.Dns]::GetHostAddresses($HostName)) } catch { return $false }
    if (-not $ips.Count) { return $false }
    foreach ($ip in $ips) {
        if ($ip.IsIPv4MappedToIPv6) { $ip = $ip.MapToIPv4() }
        if ([System.Net.IPAddress]::IsLoopback($ip) -or $ip.Equals([System.Net.IPAddress]::Any) -or $ip.Equals([System.Net.IPAddress]::IPv6Any)) { return $false }
        $b = $ip.GetAddressBytes()
        if ($ip.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork) {
            if ($b[0] -eq 10 -or $b[0] -eq 0 -or $b[0] -eq 127 -or ($b[0] -eq 172 -and $b[1] -ge 16 -and $b[1] -le 31) -or ($b[0] -eq 192 -and $b[1] -eq 168) -or ($b[0] -eq 169 -and $b[1] -eq 254) -or ($b[0] -eq 100 -and $b[1] -ge 64 -and $b[1] -le 127) -or $b[0] -ge 224) { return $false }
            if (($b[0] -eq 192 -and $b[1] -eq 0 -and $b[2] -eq 0) -or ($b[0] -eq 198 -and $b[1] -in 18, 19)) { return $false }
        }
        else {
            if ($ip.IsIPv6LinkLocal -or $ip.IsIPv6SiteLocal -or $ip.IsIPv6Multicast -or (($b[0] -band 0xFE) -eq 0xFC)) { return $false }
            # An IPv4 address inside (sweep 2.65.5): 6to4 (2002::/16), NAT64 (64:ff9b::/96), IPv4-compatible (::a.b.c.d).
            if (-not (Test-WebPublicIPv4Inside $b)) { return $false }
        }
    }
    return $true
}

function Global:Get-WebPublicHttpHandler {
    <#
      2.65.3: a handler that connects only to the addresses it checked itself - on PowerShell 7 (.NET's SocketsHttpHandler,
      its ConnectCallback). Test-WebPublicHost resolved a name, then HttpClient resolved it again: a name answering with
      a public address first and an internal one next (DNS rebinding) got past the check. $null where it can't be had
      (Windows PowerShell 5.1, or a proxy in the way - the proxy resolves the name then, not this server).
    #>
    param([Uri]$Uri)
    if ($PSVersionTable.PSEdition -ne 'Core') { return $null }
    try { $px = [System.Net.Http.HttpClient]::DefaultProxy; if ($px -and -not $px.IsBypassed($Uri) -and $px.GetProxy($Uri) -and $px.GetProxy($Uri) -ne $Uri) {
            # Said once (2.67.0): through a proxy the address is only checked before the request, not when it connects.
            if (-not $Global:App.PublicHttpProxyNoted) { $Global:App.PublicHttpProxyNoted = $true; Write-Log '[INFO] A proxy is in the way: public addresses are checked before each download, not again when it connects.' }
            return $null } } catch { return $null }
    # Not compiled again after a failure (sweep 2.65.3: PowerShell 7.0's .NET has no ConnectCallback).
    if ($Global:App.PublicHttpUnavailable) { return $null }
    if (-not ('IcaPublicHttp' -as [type])) {
        $src = @'
using System;
using System.Net;
using System.Net.Http;
using System.Net.Sockets;
using System.Threading;
using System.Threading.Tasks;
public static class IcaPublicHttp {
    public static bool IsPublic(IPAddress ip) {
        if (ip.IsIPv4MappedToIPv6) ip = ip.MapToIPv4();
        if (IPAddress.IsLoopback(ip) || ip.Equals(IPAddress.Any) || ip.Equals(IPAddress.IPv6Any)) return false;
        byte[] b = ip.GetAddressBytes();
        if (ip.AddressFamily == AddressFamily.InterNetwork) {
            if (b[0] == 10 || b[0] == 0 || b[0] == 127 || (b[0] == 172 && b[1] >= 16 && b[1] <= 31) || (b[0] == 192 && b[1] == 168) || (b[0] == 169 && b[1] == 254) || (b[0] == 100 && b[1] >= 64 && b[1] <= 127) || b[0] >= 224) return false;
            if ((b[0] == 192 && b[1] == 0 && b[2] == 0) || (b[0] == 198 && (b[1] == 18 || b[1] == 19))) return false;
            return true;
        }
        if (ip.IsIPv6LinkLocal || ip.IsIPv6SiteLocal || ip.IsIPv6Multicast || (b[0] & 0xFE) == 0xFC) return false;
        // An IPv4 address inside (sweep 2.65.5): 6to4 (2002::/16), NAT64 (64:ff9b::/96), IPv4-compatible (::a.b.c.d).
        if (b[0] == 0x20 && b[1] == 0x02) return IsPublic(new IPAddress(new byte[] { b[2], b[3], b[4], b[5] }));
        bool zero10 = true; for (int i = 0; i < 12; i++) { if (b[i] != 0) { zero10 = false; break; } }
        bool nat64 = b[0] == 0 && b[1] == 0x64 && b[2] == 0xFF && b[3] == 0x9B; for (int i = 4; i < 12 && nat64; i++) { if (b[i] != 0) nat64 = false; }
        if (zero10 || nat64) return IsPublic(new IPAddress(new byte[] { b[12], b[13], b[14], b[15] }));
        return true;
    }
    public static HttpMessageHandler Create() {
        var h = new SocketsHttpHandler { AllowAutoRedirect = false, UseProxy = false };
        h.ConnectCallback = async (ctx, ct) => {
            IPAddress[] addrs = await Dns.GetHostAddressesAsync(ctx.DnsEndPoint.Host, ct).ConfigureAwait(false);
            if (addrs.Length == 0) throw new HttpRequestException(ctx.DnsEndPoint.Host + " couldn't be resolved.");
            foreach (var a in addrs) if (!IsPublic(a)) throw new HttpRequestException(ctx.DnsEndPoint.Host + " isn't a public address - not read.");
            var s = new Socket(SocketType.Stream, ProtocolType.Tcp) { NoDelay = true };
            try { await s.ConnectAsync(addrs, ctx.DnsEndPoint.Port, ct).ConfigureAwait(false); return new NetworkStream(s, true); }
            catch { s.Dispose(); throw; }
        };
        return h;
    }
}
'@
        try { Add-Type -TypeDefinition $src -ErrorAction Stop } catch { $Global:App.PublicHttpUnavailable = $true; return $null }
    }
    return [IcaPublicHttp]::Create()
}

function Global:Invoke-WebHttpsGet {
    <#
      A GET that stays on https (a redirect elsewhere is refused) and stops at
      -MaxBytes - read into memory, or into -OutFile. Returns the bytes (no
      -OutFile) or $null; throws with the reason. -PublicOnly (2.38.34): every
      address on the way, redirects included, must be a public host
      (Test-WebPublicHost) - for addresses that come from catalog data.
    #>
    # -Headers (2.80.35): extra request headers (the NVD's apiKey).
    param([string]$Uri, [long]$MaxBytes, [string]$OutFile, [int]$TimeoutSec = 60, [switch]$PublicOnly, [hashtable]$Headers = @{})
    if ($Uri -notmatch '^https://') { throw 'Only https addresses are read.' }
    Add-Type -AssemblyName System.Net.Http
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    # -PublicOnly on PowerShell 7: connected only to the addresses checked at connect time (2.65.3, DNS rebinding).
    $handler = if ($PublicOnly) { Get-WebPublicHttpHandler ([Uri]$Uri) } else { $null }
    if (-not $handler) {
        $handler = New-Object System.Net.Http.HttpClientHandler
        # With -PublicOnly the redirects are followed here, one at a time, so each address can be checked first.
        $handler.AllowAutoRedirect = -not $PublicOnly; $handler.MaxAutomaticRedirections = 5
    }
    $client = New-Object System.Net.Http.HttpClient($handler)
    $client.Timeout = [TimeSpan]::FromSeconds($TimeoutSec)
    [void]$client.DefaultRequestHeaders.UserAgent.TryParseAdd('IntuneAppCatalog')
    foreach ($hk in @($Headers.Keys)) { [void]$client.DefaultRequestHeaders.TryAddWithoutValidation([string]$hk, [string]$Headers[$hk]) }
    try {
        $next = [Uri]$Uri; $hops = 0
        while ($true) {
            if ($next.Scheme -ne 'https') { throw "It was redirected off https ($($next.Host))." }
            if ($PublicOnly -and -not (Test-WebPublicHost $next.DnsSafeHost)) { throw "$($next.Host) isn't a public address - not read." }
            $resp = $client.GetAsync($next, [System.Net.Http.HttpCompletionOption]::ResponseHeadersRead).GetAwaiter().GetResult()
            if (-not $PublicOnly -or [int]$resp.StatusCode -lt 300 -or [int]$resp.StatusCode -ge 400 -or -not $resp.Headers.Location) { break }
            if (++$hops -gt 5) { throw 'Too many redirects.' }
            $next = New-Object Uri($next, $resp.Headers.Location); $resp.Dispose()
        }
        $final = $resp.RequestMessage.RequestUri
        if ($final.Scheme -ne 'https') { throw "It was redirected off https ($($final.Host))." }
        if (-not $resp.IsSuccessStatusCode) { throw "$([int]$resp.StatusCode) $($resp.ReasonPhrase)" }
        $len = $resp.Content.Headers.ContentLength
        if ($len -and $len -gt $MaxBytes) { throw "It is larger than $([Math]::Round($MaxBytes / 1MB)) MB." }
        $in = $resp.Content.ReadAsStreamAsync().GetAwaiter().GetResult()
        $out = if ($OutFile) { [System.IO.File]::Create($OutFile) } else { New-Object System.IO.MemoryStream }
        try {
            $buf = New-Object byte[] 81920; $total = 0
            while (($n = $in.Read($buf, 0, $buf.Length)) -gt 0) {
                $total += $n
                if ($total -gt $MaxBytes) { throw "It is larger than $([Math]::Round($MaxBytes / 1MB)) MB." }
                $out.Write($buf, 0, $n)
            }
            if (-not $OutFile) { return , $out.ToArray() }
            return $null
        }
        finally { $out.Dispose(); $in.Dispose() }
    }
    finally { $client.Dispose() }
}

function Global:Save-WebInstallerDownload {
    <#
      Own packages: the installer from the app's download address into its
      folder - only an .msi or .exe with a valid digital signature, from the
      same publisher as the installer already there (when that one is
      signed). The installer keeps the folder's file name, so the install
      command still finds it. @{ ok; changed; text }.
    #>
    param($App)
    $url = [string]$App.downloadUrl
    if ($Global:App.TestGraph) { return @{ ok = $true; changed = $false; text = 'Test mode: nothing downloaded.' } }
    if (-not (Get-Command Get-AuthenticodeSignature -ErrorAction SilentlyContinue)) { return @{ ok = $false; changed = $false; text = 'Checking an installer''s signature needs Windows.' } }
    $folder = Join-Path (Get-AppFolder -Kind Packages) (Get-SafeFileNameForApp -Name $App.appName)
    if (-not (Test-Path -LiteralPath $folder)) { [void](New-Item -ItemType Directory -Path $folder -Force) }
    # The installer Package and the release read (sweep 2.65.5: Get-WebInstallerInfo) - its setup file, PSADT's Files
    # folder, never an uninstaller or the toolkit's exe; the newest file in the folder could be a helper beside it.
    $old = $null
    $inst = Get-WebInstallerInfo $App.appName -SetupFile ([string]$App.setupFile)
    if ($inst.found -and (Test-PackageRelativePath ([string]$inst.file))) {
        $p = Join-Path $folder (([string]$inst.file) -replace '[\\/]+', [System.IO.Path]::DirectorySeparatorChar)
        if (Test-Path -LiteralPath $p -PathType Leaf) { $old = Get-Item -LiteralPath $p }
    }
    # An address that isn't one (sweep 2.72.0) is said - it threw here, before the try below.
    $parsed = $null
    if (-not [Uri]::TryCreate($url, [UriKind]::Absolute, [ref]$parsed)) { return @{ ok = $false; changed = $false; text = "The download address isn't a valid address: $url" } }
    $urlName = [System.IO.Path]::GetFileName($parsed.AbsolutePath)
    $ext = if ($old) { $old.Extension } else { [System.IO.Path]::GetExtension($urlName) }
    if ($ext -notin '.msi', '.exe') { return @{ ok = $false; changed = $false; text = "The download address doesn't name an .msi or .exe, and the folder has no installer to take the name from." } }
    $tmp = Join-Path $env:TEMP ("intunecat-dl-" + [guid]::NewGuid().ToString('N') + $ext)
    try {
        # Released by itself to devices as SYSTEM: only from a publisher already trusted for this app - the signer
        # (subject and issuer) of a validly signed installer already in its folder. No such installer: nothing is downloaded.
        if (-not $old) { return @{ ok = $false; changed = $false; text = 'Put a signed installer from this vendor in the app''s folder first - downloads must be signed by the same publisher.' } }
        $oldSig = Get-AuthenticodeSignature -LiteralPath $old.FullName
        if ($oldSig.Status -ne 'Valid') { return @{ ok = $false; changed = $false; text = "The installer in the app's folder ($($old.Name)) isn't validly signed, so a download can't be checked against it - not downloaded." } }
        # Public addresses only (sweep 2.64.4): the address can come from an import, and the nightly run fetches it unasked.
        Invoke-WebHttpsGet -Uri $url -MaxBytes 8GB -OutFile $tmp -TimeoutSec 900 -PublicOnly
        if (-not (Test-InstallerFileHeader -Bytes (Read-FileHead $tmp) -Extension $ext)) { return @{ ok = $false; changed = $false; text = "The download isn't an $ext installer (its first bytes say otherwise) - not used." } }
        $sig = Get-AuthenticodeSignature -LiteralPath $tmp
        if ($sig.Status -ne 'Valid') { return @{ ok = $false; changed = $false; text = "The downloaded installer isn't validly signed ($($sig.Status)) - not used." } }
        if ($oldSig.SignerCertificate.Subject -ne $sig.SignerCertificate.Subject -or $oldSig.SignerCertificate.Issuer -ne $sig.SignerCertificate.Issuer) { return @{ ok = $false; changed = $false; text = "The downloaded installer is signed by '$($sig.SignerCertificate.Subject)' (issuer '$($sig.SignerCertificate.Issuer)'), not like the one in the folder - not used." } }
        if ((Get-FileHash -LiteralPath $tmp).Hash -eq (Get-FileHash -LiteralPath $old.FullName).Hash) { return @{ ok = $true; changed = $false; text = 'The download is the installer already in the folder.' } }
        $target = $old.FullName
        if (Test-WebPathThroughLink $target) { return @{ ok = $false; changed = $false; text = 'The installer in the packages folder is reached through a link - not replaced.' } }
        Move-Item -LiteralPath $tmp -Destination $target -Force
        return @{ ok = $true; changed = $true; text = "Downloaded a new installer ($([System.IO.Path]::GetFileName($target)), signed by $($sig.SignerCertificate.Subject))." }
    }
    catch { return @{ ok = $false; changed = $false; text = "Downloading the installer failed: $($_.Exception.Message)" } }
    finally { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
}

function Global:Get-WebWatchedUpdate {
    <#
      An own package that watches a winget package (2.36.0): winget's newest version of it, its installer link
      and SHA256, and whether that is newer than the app's version and the installer in its folder.
      @{ ok; latest; current; folderVersion; newer; url; sha256; error }.
    #>
    param($Data)
    $a = (Read-WebCatalogRecords).Apps | Where-Object { $_.appName -eq [string]$Data.name } | Select-Object -First 1
    if (-not $a) { return @{ ok = $false; error = "No app called '$($Data.name)' in the catalog." } }
    if ($a.wingetId -or -not $a.watchWinget) { return @{ ok = $false; error = "$($a.appName) doesn't watch a winget package for new versions (the editor: Winget package to watch)." } }
    if ($Global:App.TestGraph) { return @{ ok = $false; error = 'Not asked in test mode (no winget, no internet).' } }
    if (-not (Get-Command winget.exe -ErrorAction SilentlyContinue) -and -not (Test-WingetIndexUsable)) { return @{ ok = $false; error = "Neither winget.exe nor winget's package index can be asked here." } }
    $show = Invoke-Winget -Arguments @('show', '--id', $a.watchWinget, '--exact', '--accept-source-agreements', '--disable-interactivity') -TimeoutSeconds 90
    $v = Get-WingetShowVerdict -ExitCode $show.ExitCode -StdOut $show.StdOut -StdErr $show.StdErr
    if (-not $v.Ok -or -not $v.Version) { return @{ ok = $false; error = "winget couldn't tell $($a.watchWinget)'s newest version: $($v.Result)" } }
    if (-not $Global:App.WingetLatest) { $Global:App.WingetLatest = [hashtable]::Synchronized(@{}) }
    $Global:App.WingetLatest[([string]$a.watchWinget).ToLowerInvariant()] = [string]$v.Version
    Save-WebWingetLatest -Ids @([string]$a.watchWinget)
    $current = [string]$(if ($a.metadata) { $a.metadata.appVersion })
    $inst = Get-WebInstallerInfo $a.appName -SetupFile ([string]$a.setupFile)
    $ahead = if ($inst.version) { $inst.version } else { $current }
    return @{ ok = $true; latest = [string]$v.Version; current = $current; folderVersion = [string]$inst.version; newer = ((Compare-AppVersionText $ahead $v.Version) -eq 1)
        signerCheck = [bool](Get-Command Get-AuthenticodeSignature -ErrorAction SilentlyContinue)
        url = (ConvertFrom-WingetInstallerUrl $show.StdOut); sha256 = (ConvertFrom-WingetInstallerSha256 $show.StdOut); file = [string]$inst.file; app = $a }
}

function Global:Save-WebWatchedInstaller {
    <#
      Get new installer (2.36.0): the newest installer of the winget package an own package watches, into its
      folder under the name the installer there has (so its commands still find it). Used only when its
      SHA256 is the one winget's manifest gives - and, on Windows, when an installer there that was validly
      signed is followed by one signed by the same publisher. The release itself is the next step.
    #>
    param($Data)
    $w = Get-WebWatchedUpdate $Data
    if (-not $w.ok) { return $w }
    $a = $w.app
    if (-not $w.newer -and -not $Data.force) { return @{ ok = $false; error = "winget's newest is $($w.latest) - the installer in the folder$(if ($w.folderVersion) { " ($($w.folderVersion))" }) is that or newer." } }
    if ($w.url -notmatch '^https://') { return @{ ok = $false; error = "winget gives no https link to $($a.watchWinget)'s installer." } }
    if (-not $w.sha256) { return @{ ok = $false; error = "winget gives no SHA256 for $($a.watchWinget)'s installer, so a download couldn't be checked - not downloaded." } }
    $folder = Join-Path (Get-AppFolder -Kind Packages) (Get-SafeFileNameForApp -Name $a.appName)
    if (-not (Test-Path -LiteralPath $folder)) { [void](New-Item -ItemType Directory -Path $folder -Force) }
    $urlExt = [System.IO.Path]::GetExtension(([Uri]$w.url).AbsolutePath).ToLowerInvariant()
    $old = if ($w.file) { Join-Path $folder ($w.file -replace '[\\/]+', [System.IO.Path]::DirectorySeparatorChar) } else { '' }
    if ($old -and -not (Test-Path -LiteralPath $old -PathType Leaf)) { $old = '' }
    $ext = if ($old) { [System.IO.Path]::GetExtension($old).ToLowerInvariant() } else { $urlExt }
    if ($ext -notin '.msi', '.exe') { return @{ ok = $false; error = "winget's installer for $($a.watchWinget) isn't an .msi or .exe ($(if ($urlExt) { $urlExt } else { 'no file type in its link' })) - upload it in the editor (App)." } }
    # A link to something else (.zip, .msix, ...) never replaces the folder's .exe or .msi (2.38.0).
    if ($urlExt -and $urlExt -ne $ext) { return @{ ok = $false; error = "winget's installer is an $urlExt, the one in the folder an $ext - their commands differ. Upload it in the editor (App) and check the commands." } }
    $target = if ($old) { $old } else { Join-Path $folder ([System.IO.Path]::GetFileName(([Uri]$w.url).AbsolutePath)) }
    $tmp = Join-Path ([System.IO.Path]::GetTempPath()) ("intunecat-dl-" + [guid]::NewGuid().ToString('N') + $ext)
    try {
        Invoke-WebHttpsGet -Uri $w.url -MaxBytes 8GB -OutFile $tmp -TimeoutSec 900 -PublicOnly
        $hash = (Get-FileHash -LiteralPath $tmp -Algorithm SHA256).Hash.ToUpperInvariant()
        if (-not (Test-InstallerFileHeader -Bytes (Read-FileHead $tmp) -Extension $ext)) { return @{ ok = $false; error = "The download isn't an $ext installer (its first bytes say otherwise) - not used." } }
        if ($hash -ne $w.sha256) { return @{ ok = $false; error = "The download's SHA256 isn't the one winget gives ($hash, expected $($w.sha256)) - not used." } }
        $signedBy = ''
        if ($old -and (Get-Command Get-AuthenticodeSignature -ErrorAction SilentlyContinue)) {
            $oldSig = Get-AuthenticodeSignature -LiteralPath $old
            if ($oldSig.Status -eq 'Valid') {
                $sig = Get-AuthenticodeSignature -LiteralPath $tmp
                if ($sig.Status -ne 'Valid' -or $sig.SignerCertificate.Subject -ne $oldSig.SignerCertificate.Subject) { return @{ ok = $false; error = "The download isn't signed by the publisher of the installer in the folder ($($oldSig.SignerCertificate.Subject)) - not used." } }
                $signedBy = [string]$sig.SignerCertificate.Subject
            }
        }
        if (Test-WebPathThroughLink $target) { return @{ ok = $false; error = 'The packages folder is reached through a link - the download was not put there.' } }
        Move-Item -LiteralPath $tmp -Destination $target -Force
        $rel = $target.Substring($folder.Length).TrimStart('\', '/')
        Add-WebHistoryEntry -App $a.appName -Kind 'catalog' -Text "New installer from winget ($($a.watchWinget) $($w.latest)) put in its packages folder as $rel - SHA256 as winget gives it$(if ($signedBy) { "; signed by $signedBy" })"
        Write-Log "[OK] $($a.appName): $($a.watchWinget) $($w.latest) downloaded into its folder as $rel (SHA256 checked)."
        return @{ ok = $true; version = $w.latest; file = $rel; managed = [bool]($a.managedUpdates -and $a.appId) }
    }
    catch { return @{ ok = $false; error = "Downloading the installer failed: $($_.Exception.Message)" } }
    finally { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
}

function Global:Send-WebMonthlyReport {
    <#
      The month's managed-updates report (Get-MonthlyReportData over the
      nightly reports): an HTML file in Logs\reports, and the same by email
      / a Teams card when alerts are set up. -Month: yyyy-MM (default: last
      month). @{ ok; path; sent; error }.
    #>
    param([string]$Month)
    if (-not $Month) { $Month = (Get-Date).AddMonths(-1).ToString('yyyy-MM') }
    $dir = Join-Path (Get-AppFolder -Kind Logs -Create) 'reports'
    if (-not (Test-Path -LiteralPath $dir)) { [void](New-Item -ItemType Directory -Path $dir -Force) }
    $reports = @(Get-ChildItem -LiteralPath $dir -Filter "managed-updates-$Month-*.json" -File -ErrorAction SilentlyContinue | ForEach-Object { try { Get-Content -LiteralPath $_.FullName -Raw -Encoding UTF8 | ConvertFrom-Json } catch { } })
    $d = Get-MonthlyReportData -Reports $reports -Month $Month
    $enc = { param($t) [System.Net.WebUtility]::HtmlEncode([string]$t) }
    $ov = $null; try { $ov = Get-WebUpdatesOverview -NoInventory } catch { }
    $appRows = if ($ov -and $ov.ok) { @($ov.rows | Where-Object { $_.managed } | ForEach-Object { "<tr><td>$(& $enc $_.name)</td><td>$(& $enc $_.current)</td><td>$(if ($null -ne $_.onCurrentPercent) { & $enc "$($_.onCurrentPercent) %" } else { '-' })</td><td>$(if ($_.pilot) { & $enc "$($_.pilot.version) ($($_.pilot.action))" } else { '-' })</td></tr>" }) } else { @() }
    $evRows = @($d.events | ForEach-Object { "<tr><td>$(& $enc $_.at)</td><td>$(& $enc $_.app)</td><td>$(& $enc $_.outcome)</td><td>$(& $enc $_.text)</td></tr>" })
    $html = @"
<!doctype html><html lang="en"><head><meta charset="utf-8"><title>Managed updates $(& $enc $Month)</title>
<style>body{font:14px system-ui,Segoe UI,sans-serif;margin:24px;color:#101828}table{border-collapse:collapse;width:100%;margin-bottom:20px}th,td{text-align:left;padding:6px 10px;border-bottom:1px solid #eaecf0;vertical-align:top}th{color:#475467;font-size:12px}</style></head>
<body><h1>Managed updates - $(& $enc $Month)</h1>
<p>$(Format-Count ($d.runs) 'nightly run'). Released: $($d.released), promoted: $($d.promoted), withdrawn: $($d.withdrawn), held: $($d.held), failures: $($d.failed).$(if ($null -ne $d.endPercent) { " Devices on the current version: $(& $enc $d.startPercent) % at the start of the month, $(& $enc $d.endPercent) % at the end." })</p>
<h2>Apps now</h2><table><thead><tr><th>App</th><th>Current version</th><th>Devices on it</th><th>In release</th></tr></thead><tbody>$($appRows -join '')</tbody></table>
<h2>What happened</h2><table><thead><tr><th>Run</th><th>App</th><th>Outcome</th><th>Details</th></tr></thead><tbody>$(if ($evRows.Count) { $evRows -join '' } else { '<tr><td colspan="4">Nothing was released, promoted or held this month.</td></tr>' })</tbody></table>
</body></html>
"@
    $path = Join-Path $dir "monthly-$Month.html"
    [System.IO.File]::WriteAllText($path, $html, (New-Object System.Text.UTF8Encoding($false)))
    $summary = @{ items = @([ordered]@{ app = 'Monthly report'; outcome = 'report'; text = "$Month - released $($d.released), promoted $($d.promoted), withdrawn $($d.withdrawn), held $($d.held)$(if ($null -ne $d.endPercent) { "; $($d.endPercent) % of devices on the current version" }). The full report is in Logs\reports\monthly-$Month.html." }); failed = 0; planOnly = $false; policy = $null; html = $html; subject = "Managed updates - $Month" }
    $al = $Global:App.Alerts
    $sent = if ($al.WebhookUrl -or ($al.MailFrom -and @($al.MailTo).Count)) { Send-ManagedUpdateAlert $summary -Force } else { @{ sent = @(); error = '' } }
    Write-Log "[OK] Monthly report for ${Month}: $path$(if (@($sent.sent).Count) { " - sent ($(@($sent.sent) -join ', '))" })"
    # The page also gets the report itself (2.38.20): saved by the browser - on the server the Logs folder is out of reach.
    return @{ ok = $true; path = $path; month = $Month; sent = @($sent.sent); error = [string]$sent.error; html = $html; name = "monthly-$Month.html" }
}

function Global:Send-WebWeeklyDigest {
    <#
      2.64.0: the week's summary - what Home says needs a look (new versions waiting, failed installs, changes not sent,
      pinned versions gone from winget, ...), by email / a Teams card when alerts are set up, and kept as an HTML file in
      Logs\reports. Sent by the first nightly run of a week (Settings > Reports & alerts > Weekly summary). @{ ok; sent; error }.
    #>
    $att = Get-WebAttention $null
    $items = @(@($att.items) | Where-Object { $_ -and [string]$_.title })
    $word = @{ err = 'problem'; warn = 'look'; info = 'to do'; ok = 'ready' }
    $enc = { param($t) [System.Net.WebUtility]::HtmlEncode([string]$t) }
    $week = Get-IsoWeekText (Get-Date)
    $rows = @($items | ForEach-Object { "<tr><td>$(& $enc $word[[string]$_.level])</td><td>$(& $enc $_.title)</td><td>$(& $enc $_.text)</td></tr>" })
    $html = "<!doctype html><html lang=`"en`"><head><meta charset=`"utf-8`"><title>Intune App Catalog - week $(& $enc $week)</title><style>body{font:14px system-ui,Segoe UI,sans-serif;margin:24px;color:#101828}table{border-collapse:collapse;width:100%}th,td{text-align:left;padding:6px 10px;border-bottom:1px solid #eaecf0;vertical-align:top}th{color:#475467}</style></head><body><h1>Intune App Catalog - week $(& $enc $week)</h1>" +
        "<p>$(Format-Count ($att.apps) 'app') in the catalog, $($att.deployed) in Intune, $($att.managed) with managed updates.$(if ($att.summary -and $null -ne $att.summary.onCurrentPercent) { " $($att.summary.onCurrentPercent) % of devices on the current version." })</p>" +
        $(if ($rows.Count) { "<table><thead><tr><th>Kind</th><th>What</th><th>Details</th></tr></thead><tbody>$($rows -join '')</tbody></table>" } else { '<p>Nothing needs a look.</p>' }) + '</body></html>'
    $dir = Join-Path (Get-AppFolder -Kind Logs -Create) 'reports'
    if (-not (Test-Path -LiteralPath $dir)) { [void](New-Item -ItemType Directory -Path $dir -Force) }
    $path = Join-Path $dir "weekly-$week.html"
    [System.IO.File]::WriteAllText($path, $html, (New-Object System.Text.UTF8Encoding($false)))
    $report = @{ subject = "Intune App Catalog, week ${week}: $(if ($items.Count) { "$(Format-Count ($items.Count) 'thing') to look at" } else { 'nothing to look at' })"; html = $html; failed = 0; planOnly = $false
        items = @($(if ($items.Count) { $items | ForEach-Object { [ordered]@{ app = [string]$_.title; outcome = $word[[string]$_.level]; text = [string]$_.text } } } else { [ordered]@{ app = 'Intune App Catalog'; outcome = 'ok'; text = 'Nothing needs a look this week.' } })) }
    $al = $Global:App.Alerts
    $sent = if ($al.WebhookUrl -or ($al.MailFrom -and @($al.MailTo).Count)) { Send-ManagedUpdateAlert $report -Force } else { @{ sent = @(); error = '' } }
    Write-Log "[OK] Weekly summary $week ($(Format-Count ($items.Count) 'item')): $path$(if (@($sent.sent).Count) { " - sent ($(@($sent.sent) -join ', '))" })"
    return @{ ok = $true; week = $week; path = $path; count = $items.Count; sent = @($sent.sent); error = [string]$sent.error; html = $html; name = "weekly-$week.html" }
}

function Global:Send-ManagedUpdateAlert {
    <#
      Sends a run's alert, when Settings > Alerts says the report is worth
      one (Get-ManagedRunAlert): an Adaptive Card to the Teams webhook
      and/or an email with Graph (sendMail from MailFrom - Mail.Send).
      -Force: send whatever the level (the Send a test button).
      @{ sent = @('Teams', 'email'); error = '' or what failed }.
      In test mode the webhook isn't called: the card is kept in
      $Global:App.TestAlerts, and the email goes to the test answers.
    #>
    param($Report, [switch]$Force)
    $al = $Global:App.Alerts
    $msg = Get-ManagedRunAlert -Report $Report -Level $(if ($Force) { 'always' } else { [string]$al.Level })
    $sent = New-Object System.Collections.Generic.List[string]
    $errors = New-Object System.Collections.Generic.List[string]
    if (-not $msg.Send) { return @{ sent = @(); error = '' } }
    $mail = [bool]($al.MailFrom -and @($al.MailTo).Count)
    if (-not $al.WebhookUrl -and -not $mail) { return @{ sent = @(); error = $(if ($Force) { 'Set a Teams webhook or an email first, and save.' } else { '' }) } }
    # Teams renders markdown: brackets become parentheses, so a name or an error can't make a link in the channel.
    $lines = @($msg.Lines | ForEach-Object { ([string]$_) -replace '\[', '(' -replace '\]', ')' })
    $shown = @($lines | Select-Object -First 30)
    if ($lines.Count -gt $shown.Count) { $shown += "... and $($lines.Count - $shown.Count) more - see the report." }
    if ($al.WebhookUrl) {
        $body = @(@{ type = 'TextBlock'; text = $(if ($Report.subject) { [string]$Report.subject } else { $msg.Title }); weight = 'Bolder'; size = 'Medium'; wrap = $true }) + @($shown | ForEach-Object { @{ type = 'TextBlock'; text = [string]$_; wrap = $true; spacing = 'Small' } })
        $card = @{ type = 'message'; attachments = @(@{ contentType = 'application/vnd.microsoft.card.adaptive'; contentUrl = $null
                    content = @{ '$schema' = 'http://adaptivecards.io/schemas/adaptive-card.json'; type = 'AdaptiveCard'; version = '1.4'; body = $body } }) }
        $json = $card | ConvertTo-Json -Depth 12
        try {
            if ($Global:App.TestGraph) { if (-not $Global:App.TestAlerts) { $Global:App.TestAlerts = New-Object System.Collections.Generic.List[string] }; $Global:App.TestAlerts.Add($json) }
            else {
                [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
                # A public address only, and no redirect (sweep 2.64.4) - the webhook is posted to by the server, unattended.
                if (-not (Test-WebPublicHost ([Uri]$al.WebhookUrl).DnsSafeHost)) { throw "$(([Uri]$al.WebhookUrl).Host) isn't a public address - not posted to." }
                # Through the handler that connects only to the address it checked (2.67.0, as the downloads) - the name
                # resolved again by Invoke-RestMethod could answer with an internal address (DNS rebinding).
                $wh = Get-WebPublicHttpHandler ([Uri]$al.WebhookUrl)
                if ($wh) {
                    $client = New-Object System.Net.Http.HttpClient($wh); $client.Timeout = [TimeSpan]::FromSeconds(30)
                    try {
                        $content = New-Object System.Net.Http.StringContent($json, [System.Text.Encoding]::UTF8, 'application/json')
                        $resp = $client.PostAsync([Uri]$al.WebhookUrl, $content).GetAwaiter().GetResult()
                        if (-not $resp.IsSuccessStatusCode) { throw "$([int]$resp.StatusCode) $($resp.ReasonPhrase)" }
                    }
                    finally { if ($resp) { $resp.Dispose() }; if ($content) { $content.Dispose() }; $client.Dispose() }
                }
                else { [void](Invoke-RestMethod -MaximumRedirection 0 -Uri $al.WebhookUrl -Method Post -ContentType 'application/json; charset=utf-8' -Body ([System.Text.Encoding]::UTF8.GetBytes($json)) -TimeoutSec 30 -ErrorAction Stop) }
            }
            $sent.Add('Teams')
        }
        # The address is a secret: the error names the host only.
        catch { $errors.Add("Teams ($(([Uri]$al.WebhookUrl).Host)): $($_.Exception.Message)") }
    }
    if ($mail) {
        $html = if ($Report.html) { [string]$Report.html } elseif ($Report.policy -and [string]$al.Level -ne 'summary') { ConvertTo-ManagedUpdateReportHtml $Report } else { '<p>' + (($shown | ForEach-Object { [System.Net.WebUtility]::HtmlEncode([string]$_) }) -join '<br>') + '</p>' }
        $mailBody = @{ message = @{ subject = $(if ($Report.subject) { [string]$Report.subject } else { $msg.Title }); body = @{ contentType = 'HTML'; content = $html }; toRecipients = @(@($al.MailTo) | ForEach-Object { @{ emailAddress = @{ address = [string]$_ } } }) }; saveToSentItems = $false }
        $from = [Uri]::EscapeDataString([string]$al.MailFrom)
        $r = Invoke-WebGraph -Permission 'Mail.Send' -Action { param($Graph) [void](& $Graph "https://graph.microsoft.com/v1.0/users/$from/sendMail" 'POST' $mailBody); $true }
        if ($r.ok) { $sent.Add('email') } else { $errors.Add("Email: $($r.error)") }
    }
    if ($sent.Count) { Write-Log "[OK] Managed updates alert sent ($($sent -join ', ')): $($msg.Title)" }
    if ($errors.Count) { Write-Log "[WARN] Managed updates alert: $($errors -join ' ')" }
    return @{ sent = $sent.ToArray(); error = ($errors -join ' ') }
}

function Global:Send-WebTestAlert {
    # Settings > Alerts > Send a test.
    $report = @{ items = @(@{ app = 'Intune App Catalog'; outcome = 'ready'; text = 'A test alert from Settings > Alerts - the next ones come after the nightly runs.' }); failed = 0; planOnly = $false }
    $r = Send-ManagedUpdateAlert $report -Force
    if ($r.error) { return @{ ok = $false; error = $r.error } }
    return @{ ok = $true; message = "Test alert sent ($(@($r.sent) -join ' and '))." }
}

function Global:ConvertTo-ManagedUpdateReportHtml {
    # Pure: a run's report as a self-contained HTML page (no scripts, no outside files).
    param($Report)
    $enc = { param($t) [System.Net.WebUtility]::HtmlEncode([string]$t) }
    $colors = @{ withdrawn = '#b54708'; drift = '#b54708'; health = '#b54708'; devices = '#b54708'; 'devices known' = '#475467'; cve = '#b42318'; 'cve known' = '#475467'; fixed = '#1b7f3b'; backup = '#475467'; report = '#175cd3'; advanced = '#1b7f3b'; promoted = '#1b7f3b'; released = '#1b7f3b'; cleaned = '#1b7f3b'; cleanup = '#175cd3'; failed = '#b42318'; hold = '#b54708'; ready = '#175cd3'; available = '#175cd3'; wait = '#475467'; current = '#475467'; none = '#475467' }
    $rows = foreach ($i in @($Report.items)) {
        $c = if ($colors.ContainsKey([string]$i.outcome)) { $colors[[string]$i.outcome] } else { '#475467' }
        "<tr><td>$(& $enc $i.app)</td><td style=""color:$c;font-weight:600"">$(& $enc $i.outcome)</td><td>$(& $enc $i.text)</td></tr>"
    }
    $p = $Report.policy
    return @"
<!doctype html><html lang="en"><head><meta charset="utf-8"><title>Managed updates $(& $enc $Report.started)</title>
<style>body{font:14px system-ui,Segoe UI,sans-serif;margin:24px;color:#101828}table{border-collapse:collapse;width:100%}th,td{text-align:left;padding:6px 10px;border-bottom:1px solid #eaecf0;vertical-align:top}th{color:#475467;font-size:12px}</style></head>
<body><h1>Managed updates</h1>
<p>$(& $enc $Report.started) to $(& $enc $Report.finished)$(if ($Report.planOnly) { ' - plan only, nothing was changed' }) - $(Format-Count (@($Report.items).Count) 'item'), $(Format-Count (& $enc $Report.failed) 'failure').</p>
$(if ($Report.trend -and $null -ne $Report.trend.onCurrentPercent) { "<p>Devices on the current version: $(& $enc $Report.trend.onCurrentPercent) % of $(& $enc $Report.trend.devices).</p>" })
<p>Release rule: at least $(& $enc $p.Days) days in each ring (fast track: $(& $enc $p.FastTrackHours) hours), at most $(& $enc $p.MaxFailedPercent) % failed, at least $(& $enc $p.MinInstalled) installed. Automatic release: $(if ($p.AutoRelease) { 'on' } else { 'off' }); automatic promotion: $(if ($p.AutoPromote) { 'on' } else { 'off' }); clean-up of old versions: $(if ($p.CleanupOld) { 'on' } else { 'off' }).</p>
<table><thead><tr><th>App</th><th>Outcome</th><th>What happened</th></tr></thead><tbody>
$($rows -join "`n")
</tbody></table></body></html>
"@
}

function Global:Get-WebUpdateRuns {
    # The last runs' reports, newest first, for Settings > Managed updates.
    $dir = Join-Path (Get-AppFolder -Kind Logs) 'reports'
    $runs = @()
    if (Test-Path -LiteralPath $dir) {
        # The newest 10 - and the newest nightly ones besides (sweep 2.79.0): a fast-track pilot reports every 2 hours, and
        # after a day Home had no nightly run to read (its problems, drift, "hasn't run lately" all went).
        $files = @(Get-ChildItem -LiteralPath $dir -Filter 'managed-updates-*.json' -File | Sort-Object LastWriteTime -Descending)
        $pick = @($files | Select-Object -First 10)
        $pick = @($pick) + @($files | Where-Object { $_.BaseName -notlike 'managed-updates-ft-*' -and $pick -notcontains $_ } | Select-Object -First 3)
        $runs = @($pick | Sort-Object LastWriteTime -Descending | ForEach-Object {
                try {
                    $r = Get-Content -LiteralPath $_.FullName -Raw -Encoding UTF8 | ConvertFrom-Json
                    [ordered]@{ id = $_.BaseName; started = (ConvertTo-WebIsoTime ([string]$r.started)); planOnly = [bool]$r.planOnly; fastTrack = ($_.BaseName -like 'managed-updates-ft-*'); failed = [int]$r.failed; items = @($r.items) }
                }
                catch { }
            })
    }
    $running = Test-WebRunLockHeld (Join-Path $dir 'managed-updates.lock')
    return @{ ok = $true; runs = $runs; running = [bool]$running; schedule = (Get-WebUpdateSchedule) }
}

function Global:Start-WebUpdateRun {
    # Run now (or plan only): the same run as the nightly one, in a process of its own - this page doesn't wait for it.
    param($Data)
    if (-not (Test-GraphCredentialsConfigured -Quiet)) { return @{ ok = $false; error = 'Set up the connection in Settings first.' } }
    $script = Join-Path $Global:App.RootPath 'IntuneDeployment.ps1'
    $exe = (Get-OwnPowerShellPath)
    $runArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$script`"", '-RunUpdates')
    if ($Data.planOnly) { $runArgs += '-PlanOnly' }
    try {
        $start = @{ FilePath = $exe; ArgumentList = $runArgs; PassThru = $true }
        if ($IsWindows -or $PSVersionTable.PSEdition -eq 'Desktop') { $start.WindowStyle = 'Hidden' }
        $p = Start-Process @start
        Write-Log "[INFO] Managed updates run started$(if ($Data.planOnly) { ' (plan only)' }) - process $($p.Id)."
        return @{ ok = $true; pid = $p.Id }
    }
    catch { return @{ ok = $false; error = "Couldn't start the run: $($_.Exception.Message)" } }
}

function Global:Get-WebUpdateTaskName { 'Intune App Catalog - managed updates' }
function Global:Get-WebFastTrackTaskName { 'Intune App Catalog - fast-track updates' }

function Global:Get-WebUpdateSchedule {
    # The nightly scheduled task, if there is one: @{ supported; exists; runAt; user }.
    # Asking Task Scheduler is slow (a second or more the first time), and Home asks on every load - kept for a
    # minute; Set-WebUpdateSchedule forgets it.
    $c = $Global:App.ScheduleCache
    if ($c -and ([DateTime]::UtcNow - $c.At).TotalSeconds -lt 60) { return $c.Value }
    $v = Get-WebUpdateScheduleNow
    $Global:App.ScheduleCache = @{ At = [DateTime]::UtcNow; Value = $v }
    return $v
}

function Global:Get-WebUpdateScheduleNow {
    # The server version (the container): its own schedule (Invoke-WebServerSchedule), kept in the settings.
    if (Test-WebServerMode) { return @{ supported = $true; exists = [bool]$Global:App.ReleasePolicy.ServerSchedule; runAt = [string]$Global:App.ReleasePolicy.RunAt; user = 'the server'; state = $(if ($Global:App.ReleasePolicy.ServerSchedule) { 'Ready' } else { '' }); server = $true; offsetMinutes = [int]([DateTimeOffset]::Now.Offset.TotalMinutes) } }
    if (-not ($IsWindows -or $PSVersionTable.PSEdition -eq 'Desktop') -or -not (Get-Command Get-ScheduledTask -ErrorAction SilentlyContinue)) { return @{ supported = $false; exists = $false } }
    $t = Get-ScheduledTask -TaskName (Get-WebUpdateTaskName) -ErrorAction SilentlyContinue
    if (-not $t) { return @{ supported = $true; exists = $false } }
    $at = @($t.Triggers | Where-Object { $_.StartBoundary } | Select-Object -First 1 | ForEach-Object { ([datetime]$_.StartBoundary).ToString('HH:mm') })
    return @{ supported = $true; exists = $true; runAt = [string]$(if ($at.Count) { $at[0] }); user = [string]$t.Principal.UserId; state = [string]$t.State }
}

function Global:Set-WebUpdateSchedule {
    <#
      Creates (or changes) the scheduled task that runs managed updates every
      night at -runAt, as the signed-in user (whose certificate store holds
      the connection's certificate), or removes it (-on false).
    #>
    param($Data)
    $Global:App.ScheduleCache = $null
    $now = Get-WebUpdateSchedule
    $Global:App.ScheduleCache = $null
    if (Test-WebServerMode) {
        if ($Data.on -and [string]$Data.runAt -notmatch '^([01]\d|2[0-3]):[0-5]\d$') { return @{ ok = $false; error = 'The time must be HH:mm (24 hours), e.g. 03:00.' } }
        $Global:App.ReleasePolicy.ServerSchedule = [bool]$Data.on
        if ($Data.on) {
            $Global:App.ReleasePolicy.RunAt = [string]$Data.runAt
            # Switched on (or moved) to a time already past today: today's run counts as done - the first run is
            # at that time tomorrow, not within the next half minute.
            $at = [datetime]::ParseExact("$((Get-Date).ToString('yyyy-MM-dd')) $($Data.runAt)", 'yyyy-MM-dd HH:mm', [Globalization.CultureInfo]::InvariantCulture)
            if ((Get-Date) -ge $at) { $Global:App.ServerScheduleDoneToday = Get-Date }
        }
        try { [void](Write-SettingsFile) } catch { }
        Write-Log "[OK] Nightly run $(if ($Data.on) { "every day at $($Global:App.ReleasePolicy.RunAt) (the server's own schedule)" } else { 'turned off' })."
        $Global:App.ScheduleCache = $null; return @{ ok = $true; schedule = (Get-WebUpdateSchedule) }
    }
    if (-not $now.supported) { return @{ ok = $false; error = 'Scheduled tasks are only available on Windows.' } }
    $name = Get-WebUpdateTaskName
    if (-not $Data.on) {
        if ($now.exists) { Unregister-ScheduledTask -TaskName $name -Confirm:$false -ErrorAction Stop }
        if (Get-ScheduledTask -TaskName (Get-WebFastTrackTaskName) -ErrorAction SilentlyContinue) { Unregister-ScheduledTask -TaskName (Get-WebFastTrackTaskName) -Confirm:$false -ErrorAction SilentlyContinue }
        Write-Log "[OK] Removed the scheduled task '$name'."
        $Global:App.ScheduleCache = $null; return @{ ok = $true; schedule = (Get-WebUpdateSchedule) }
    }
    $runAt = [string]$Data.runAt
    if ($runAt -notmatch '^([01]\d|2[0-3]):[0-5]\d$') { return @{ ok = $false; error = 'The time must be HH:mm (24 hours), e.g. 03:00.' } }
    $script = Join-Path $Global:App.RootPath 'IntuneDeployment.ps1'
    $exe = (Get-OwnPowerShellPath)
    try {
        $action = New-ScheduledTaskAction -Execute $exe -Argument "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$script`" -RunUpdates" -WorkingDirectory $Global:App.RootPath
        $trigger = New-ScheduledTaskTrigger -Daily -At ([datetime]::ParseExact($runAt, 'HH:mm', [Globalization.CultureInfo]::InvariantCulture))
        $settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -ExecutionTimeLimit (New-TimeSpan -Hours 3) -MultipleInstances IgnoreNew
        [void](Register-ScheduledTask -TaskName $name -Action $action -Trigger $trigger -Settings $settings -Description 'Releases and promotes managed app updates (Intune App Catalog). Report: Logs\reports.' -Force -ErrorAction Stop)
        # Fast-track releases are judged in hours: a second task looks at only those, every two hours (quiet when there is none).
        $fastAction = New-ScheduledTaskAction -Execute $exe -Argument "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$script`" -RunUpdates -FastTrackOnly" -WorkingDirectory $Global:App.RootPath
        $fastTrigger = New-ScheduledTaskTrigger -Once -At (Get-Date).Date.AddMinutes(7) -RepetitionInterval (New-TimeSpan -Hours 2)
        $fastSettings = New-ScheduledTaskSettingsSet -StartWhenAvailable -ExecutionTimeLimit (New-TimeSpan -Hours 1) -MultipleInstances IgnoreNew
        [void](Register-ScheduledTask -TaskName (Get-WebFastTrackTaskName) -Action $fastAction -Trigger $fastTrigger -Settings $fastSettings -Description 'Promotes fast-track (urgent) app releases once they are ready (Intune App Catalog).' -Force -ErrorAction Stop)
    }
    catch { return @{ ok = $false; error = "Couldn't create the scheduled task: $($_.Exception.Message)" } }
    $Global:App.ReleasePolicy.RunAt = $runAt
    try { [void](Write-SettingsFile) } catch { }
    Write-Log "[OK] Scheduled task '$name': every day at $runAt, as $env:USERNAME."
    $Global:App.ScheduleCache = $null; return @{ ok = $true; schedule = (Get-WebUpdateSchedule) }
}

# ---------------------------------------------------------------- running unattended

function Global:Get-WebUnattendedStatus {
    <#
      Can the nightly task run while nobody is signed in? It can when the
      task logs on without a password (S4U) and the certificate is in the
      computer's store (LocalMachine\My) - a task without a signed-in user
      can't use the user's own private keys. @{ supported; ready; steps }.
    #>
    $sch = Get-WebUpdateSchedule
    if (-not $sch.supported) { return @{ ok = $true; supported = $false; ready = $false; steps = @([ordered]@{ done = $false; text = 'Scheduled tasks need Windows.' }) } }   # each step as the page reads them (it said "To do undefined")
    $found = Get-WebConnectionCertificate
    $logon = ''
    if ($sch.exists) { try { $logon = [string](Get-ScheduledTask -TaskName (Get-WebUpdateTaskName)).Principal.LogonType } catch { } }
    $steps = New-Object System.Collections.Generic.List[object]
    $steps.Add([ordered]@{ done = [bool]$sch.exists; text = $(if ($sch.exists) { "The nightly task exists (every day at $($sch.runAt))." } else { 'Schedule the nightly task first (above).' }) })
    $inMachine = [bool]($found -and $found.Store -like '*LocalMachine*')
    $steps.Add([ordered]@{ done = $inMachine; text = $(if (-not $found) { 'The connection certificate is not on this PC.' } elseif ($inMachine) { 'The certificate is in the computer''s store (LocalMachine\My).' } else { 'The certificate is in your own store only (CurrentUser\My) - a task without a signed-in user can''t use it.' }) })
    $s4u = $logon -eq 'S4U'
    $steps.Add([ordered]@{ done = $s4u; text = $(if ($s4u) { 'The tasks run whether you are signed in or not (no password stored).' } else { "The tasks run only while you are signed in$(if ($logon) { " (logon: $logon)" })." }) })
    return @{ ok = $true; supported = $true; ready = [bool]($sch.exists -and $inMachine -and $s4u); steps = $steps.ToArray() }
}

function Global:New-WebUnattendedScript {
    <#
      Writes a script for an administrator (Logs\unattended-setup.ps1): it
      copies the connection certificate into the computer's store, lets
      this user read its private key, and sets both scheduled tasks to run
      whether the user is signed in or not (S4U - no password stored).
      Nothing here runs it: it needs "Run as administrator".
    #>
    $sch = Get-WebUpdateSchedule
    if (-not $sch.supported) { return @{ ok = $false; error = 'Scheduled tasks need Windows.' } }
    if (-not $sch.exists) { return @{ ok = $false; error = 'Schedule the nightly task first.' } }
    $thumb = ([string]$Global:App.GraphCertificateThumbprint) -replace '[^0-9A-Fa-f]', ''
    if (-not $thumb) { return @{ ok = $false; error = 'Set up the connection first.' } }
    $user = "$env:USERDOMAIN\$env:USERNAME"
    $tasks = @((Get-WebUpdateTaskName), (Get-WebFastTrackTaskName))
    $q = { param($s) ConvertTo-PsLiteral $s }
    $script = @"
# Intune App Catalog - run the nightly tasks while nobody is signed in.
# Written by the app on $((Get-Date).ToString('yyyy-MM-dd HH:mm', [Globalization.CultureInfo]::InvariantCulture)). Run it once, in PowerShell started with "Run as administrator".
#Requires -RunAsAdministrator
`$ErrorActionPreference = 'Stop'
`$thumb = $(& $q $thumb)
`$user = $(& $q $user)
`$tasks = @($(($tasks | ForEach-Object { & $q $_ }) -join ', '))

# 1. The certificate into the computer's store (skipped when it is there already).
if (-not (Test-Path "Cert:\LocalMachine\My\`$thumb")) {
    `$cert = Get-Item "Cert:\CurrentUser\My\`$thumb"
    `$pfx = Join-Path `$env:TEMP ("intunecat-" + [guid]::NewGuid().ToString('N') + '.pfx')
    `$pw = ConvertTo-SecureString ([guid]::NewGuid().ToString('N')) -AsPlainText -Force
    try {
        Export-PfxCertificate -Cert `$cert -FilePath `$pfx -Password `$pw | Out-Null
        Import-PfxCertificate -FilePath `$pfx -CertStoreLocation Cert:\LocalMachine\My -Password `$pw | Out-Null
    }
    catch { throw "Couldn't copy the certificate (`$(`$_.Exception.Message)). If its private key can't be exported, import the original .pfx into the computer's store (certlm.msc > Personal > Import) and run this script again." }
    finally { Remove-Item -LiteralPath `$pfx -Force -ErrorAction SilentlyContinue }
    Write-Host 'Copied the certificate to LocalMachine\My.'
}

# 2. This user may read its private key.
`$machine = Get-Item "Cert:\LocalMachine\My\`$thumb"
`$keyName = `$null
try { `$keyName = [System.Security.Cryptography.X509Certificates.RSACertificateExtensions]::GetRSAPrivateKey(`$machine).Key.UniqueName } catch { }
if (-not `$keyName) { try { `$keyName = `$machine.PrivateKey.CspKeyContainerInfo.UniqueKeyContainerName } catch { } }
`$keyFile = @("`$env:ProgramData\Microsoft\Crypto\Keys\`$keyName", "`$env:ProgramData\Microsoft\Crypto\RSA\MachineKeys\`$keyName") | Where-Object { `$keyName -and (Test-Path -LiteralPath `$_) } | Select-Object -First 1
if (`$keyFile) { icacls `$keyFile /grant "`${user}:R" | Out-Null; Write-Host "`$user may read the private key." }
else { Write-Warning "The private key file wasn't found - in certlm.msc, right-click the certificate > All Tasks > Manage Private Keys, and give `$user Read." }

# 3. The tasks run whether the user is signed in or not, without a stored password.
`$principal = New-ScheduledTaskPrincipal -UserId `$user -LogonType S4U -RunLevel Limited
foreach (`$t in `$tasks) {
    if (Get-ScheduledTask -TaskName `$t -ErrorAction SilentlyContinue) { Set-ScheduledTask -TaskName `$t -Principal `$principal | Out-Null; Write-Host "Task '`$t': runs whether `$user is signed in or not." }
}
Write-Host 'Done. Check it once: sign out, wait for the next run (or start the task from Task Scheduler), then look at Settings > Releases > Nightly run.'
"@
    # In this user's own profile - not the Logs folder, which can be a share: an administrator runs this file.
    $dir = Join-Path $(if ($env:LOCALAPPDATA) { $env:LOCALAPPDATA } else { [System.IO.Path]::GetTempPath() }) 'IntuneAppCatalog'
    if (-not (Test-Path -LiteralPath $dir)) { [void](New-Item -ItemType Directory -Path $dir -Force) }
    $path = Join-Path $dir 'unattended-setup.ps1'
    [System.IO.File]::WriteAllText($path, $script, (New-Object System.Text.UTF8Encoding($true)))
    $hash = (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash
    Write-Log "[INFO] Wrote $path (SHA256 $hash) - run it as administrator to let the nightly tasks run while nobody is signed in."
    return @{ ok = $true; path = $path; sha256 = $hash }
}

function Global:Get-WebHealth {
    # Settings > Managed updates > Check health now.
    return @{ ok = $true; checks = @(Get-WebHealthChecks) }
}

function Global:Set-WebManagedDefault {
    # Home > "Make managed updates the default": new Winget apps get a pinned version and the pilot ring.
    $Global:App.DefaultAppSettings.WingetInstallMethod = 'Managed'
    if (-not (Write-SettingsFile)) { return @{ ok = $false; error = "Couldn't write the settings file." } }
    Write-Log '[OK] Managed updates are the default for new Winget apps.'
    return @{ ok = $true }
}

# ---------------------------------------------------------------- housekeeping
function Global:Invoke-WebHousekeeping {
    <#
      At every start (and before every nightly run): what earlier runs left
      behind - step files, unfinished uploads, packaging folders - and what has
      grown old: file backups (180 days), logs
      (90 days). Removes only names this app makes.
    #>
    $now = Get-Date
    $old = { param($Item, [double]$Days) ($now - $Item.LastWriteTime).TotalDays -gt $Days }
    # Links inside are removed as links, never followed (2.38.34).
    $drop = { param($Item) try { Remove-WebTreeNoFollow $Item.FullName; 1 } catch { 0 } }
    $n = 0
    $temp = [System.IO.Path]::GetTempPath()
    foreach ($pattern in 'intunepkg_*', '.intunepkg_*', 'intunecat-upload-*', 'IntunePackaging_*', 'intunewin_*', 'iwsrc_*', 'psadt-*', 'ica-sandbox-*', 'winget-export-*') {
        foreach ($i in @(Get-ChildItem -LiteralPath $temp -Filter $pattern -Force -ErrorAction SilentlyContinue)) { if (& $old $i 1) { $n += & $drop $i } }
    }
    if ($Global:App.RootPath) {
        foreach ($i in @(Get-ChildItem -LiteralPath $Global:App.RootPath, (Join-Path $Global:App.RootPath 'data\run'), (Join-Path $env:TEMP 'IntuneAppCatalog-steps') -Filter '.intunepkg_*' -File -Force -ErrorAction SilentlyContinue)) { if (& $old $i 1) { $n += & $drop $i } }
    }
    # The Windows Sandbox test is gone (2.38.19): what earlier versions left in the user's app data goes too.
    $sb = Join-Path (Join-Path $(if ($env:LOCALAPPDATA) { $env:LOCALAPPDATA } else { $temp }) 'IntuneAppCatalog') 'sandbox'
    if (Test-Path -LiteralPath $sb) { foreach ($i in @(Get-ChildItem -LiteralPath $sb -Directory -ErrorAction SilentlyContinue)) { $n += & $drop $i }; Remove-Item -LiteralPath $sb -Force -ErrorAction SilentlyContinue }
    $bk = Get-AppFolder -Kind Backups
    if (Test-Path -LiteralPath $bk) { foreach ($i in @(Get-ChildItem -LiteralPath $bk -Directory -Filter 'app-edit_*' -ErrorAction SilentlyContinue)) { if ($i.Name -match '^app-edit_\d{4}-\d{2}-\d{2}$' -and (& $old $i 180)) { $n += & $drop $i } } }
    # Packages folders of removed apps (2.38.47): kept 30 days to get one back, then gone.
    $rp = Join-Path $bk 'removed-packages'
    # Their age by the time in the name (2.38.61): a move keeps a folder's own time, so it said nothing about the move.
    if (Test-Path -LiteralPath $rp) {
        foreach ($i in @(Get-ChildItem -LiteralPath $rp -Directory -ErrorAction SilentlyContinue)) {
            if ($i.Name -notmatch '_(\d{8}-\d{6})$') { continue }
            $at = [datetime]::MinValue
            if ([datetime]::TryParseExact($Matches[1], 'yyyyMMdd-HHmmss', [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::None, [ref]$at) -and ((Get-Date) - $at).TotalDays -gt 30) { $n += & $drop $i }
        }
    }
    $lg = Get-AppFolder -Kind Logs
    if (Test-Path -LiteralPath $lg) { foreach ($i in @(Get-ChildItem -LiteralPath $lg -File -Filter 'intune-deployment-*.log' -ErrorAction SilentlyContinue)) { if (& $old $i 90) { $n += & $drop $i } } }
    if ($n) { Write-Log "[INFO] Housekeeping: $n old item(s) removed (temporary files, backups older than 180 days, removed apps' packages folders older than 30 days, logs older than 90 days)." }
}

function Global:Test-WebRunLockHeld {
    # Whether the managed-updates lock file belongs to a run that is still going: its process, started when the file says.
    param([string]$File)
    if (-not (Test-Path -LiteralPath $File)) { return $false }
    $t = ([string](Get-Content -LiteralPath $File -Raw -ErrorAction SilentlyContinue)).Trim()
    $parts = $t -split '\|', 2
    # An empty or garbled file (sweep 2.64.4): PID 0 is Windows' Idle process, whose start time can't be read - every run
    # was refused as "another is going" until the file was deleted by hand.
    $pidNo = 0; [void][int]::TryParse(($parts[0] -replace '\D', ''), [ref]$pidNo)
    if ($pidNo -le 4) { return $false }
    $p = Get-Process -Id $pidNo -ErrorAction SilentlyContinue
    if (-not $p) { return $false }
    if ($parts.Count -lt 2) { return $true }
    try { return ($p.StartTime.ToUniversalTime().ToString('o') -eq $parts[1]) } catch { return $true }
}
