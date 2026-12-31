# Intune App Catalog & Deployment
# Copyright (C) 2026 Viktor Ljuca <https://monsama.ch>
# SPDX-License-Identifier: GPL-2.0-or-later

<#
.SYNOPSIS
    Views of the whole connected tenant: what setting up a tenant from the
    catalog still needs, every app's install status at once, app icons
    (from the catalog and from Intune), and the history of one app's file.
#>

# ---------------------------------------------------------------- set up a tenant

function Global:Get-WebTenantSetup {
    <#
      What the connected tenant still lacks for the catalog, in the order to
      do it: App IDs the tenant doesn't know (copied from another tenant),
      groups Entra ID doesn't have, apps not deployed, and deployed apps
      whose groups to push. Reads only.
    #>
    if (-not (Test-GraphCredentialsConfigured -Quiet)) { return @{ ok = $false; error = 'Set up the connection in Settings first.' } }
    $apps = @((Read-WebCatalogRecords).Apps)
    $tenant = Get-WebIntuneApps @{ force = $true }
    if (-not $tenant.ok) { return @{ ok = $false; error = "Couldn't read the apps in Intune: $($tenant.error)" } }
    $ids = @{}; foreach ($i in @($tenant.ids)) { $ids[[string]$i] = $true }
    $groups = Get-WebGroupsStatus
    $missingGroups = @()
    $groupsNote = ''
    if ($groups.state -eq 'ok') {
        $found = @{}; foreach ($f in @($groups.found)) { $found[([string]$f.name).ToLowerInvariant()] = $true }
        $missingGroups = @(Get-WebCatalogGroupNames -Apps $apps | Where-Object { -not $found.ContainsKey(([string]$_).ToLowerInvariant()) })
    }
    else { $groupsNote = "Entra ID couldn't be asked: $($groups.error)" }
    $stale = @($apps | Where-Object { $_.appId -and -not $ids.ContainsKey(([string]$_.appId).ToLowerInvariant()) } | ForEach-Object { $_.appName })
    $notDeployed = @($apps | Where-Object { -not $_.appId } | ForEach-Object { $_.appName })
    $deployed = @($apps | Where-Object { $_.appId -and $ids.ContainsKey(([string]$_.appId).ToLowerInvariant()) })
    $withGroups = @($deployed | Where-Object { @(@($_.requiredFor) + @($_.availableFor) + @($_.uninstallFor) + @($_.excludeFor) | Where-Object { $_ }).Count } | ForEach-Object { $_.appName })
    # What Deploy would say about the apps not in Intune: ready, or why not (no package, no detection rule, the shared Winget package missing).
    $notReady = @()
    $sharedMissing = $false
    if ($notDeployed.Count) {
        $plan = Get-WebDeployPlan @{ names = $notDeployed }
        if ($plan.ok) {
            $notReady = @($plan.apps | Where-Object { -not $_.ready } | ForEach-Object { [ordered]@{ name = [string]$_.name; reason = [string]$_.reason } })
            $sharedMissing = [bool](@($notReady | Where-Object { $_.reason -like '*init.intunewin*' }).Count)
        }
    }
    return @{ ok = $true; apps = $apps.Count; stale = $stale; missingGroups = $missingGroups; groupsNote = $groupsNote
        notDeployed = $notDeployed; notReady = $notReady; sharedMissing = $sharedMissing; deployed = @($deployed | ForEach-Object { $_.appName }); pushGroups = $withGroups }
}

# ---------------------------------------------------------------- install status of every app

function Global:Get-WebInstallCounts {
    <#
      Install counts (devices) for Intune apps by App ID: the apps install
      summary report once, then each app the report doesn't list from its
      own installSummary. Runs inside Invoke-WebGraph (-Graph is its call).
      @{ Counts = @{ id -> @{ installed; failed; pending; notInstalled; notApplicable } or $null }; Note }.
    #>
    param([scriptblock]$Graph, [string[]]$Ids)
    $byId = @{}
    $note = ''
    try {
        $skip = 0
        while ($true) {
            $body = @{ select = @('ApplicationId', 'DisplayName', 'InstalledDeviceCount', 'FailedDeviceCount', 'PendingInstallDeviceCount', 'NotInstalledDeviceCount', 'NotApplicableDeviceCount'); skip = $skip; top = 500 }
            $page = & $Graph 'https://graph.microsoft.com/beta/deviceManagement/reports/getAppsInstallSummaryReport' 'POST' $body
            $rows = @(ConvertFrom-GraphReportTable $page)
            foreach ($r in $rows) { if ($r.ApplicationId) { $byId[([string]$r.ApplicationId).ToLowerInvariant()] = $r } }
            if ($rows.Count -lt 500 -or $skip -ge 5000) { break }
            $skip += 500
        }
    }
    catch { $note = "The summary report wasn't available ($(Get-InnermostErrorMessage $_.Exception)) - read app by app." }
    $counts = @{}
    $missing = New-Object System.Collections.Generic.List[string]
    foreach ($raw in @($Ids | Where-Object { $_ } | Select-Object -Unique)) {
        $id = ([string]$raw).ToLowerInvariant()
        $r = $byId[$id]
        if ($r) { $counts[$id] = @{ installed = [int]$r.InstalledDeviceCount; failed = [int]$r.FailedDeviceCount; pending = [int]$r.PendingInstallDeviceCount; notInstalled = [int]$r.NotInstalledDeviceCount; notApplicable = [int]$r.NotApplicableDeviceCount } }
        else { $missing.Add($id) }
    }
    # The ones the report doesn't list: their installSummary, 20 to a $batch call.
    if ($missing.Count) {
        $batch = @{}
        try { $batch = Invoke-WebGraphBatch -Graph $Graph -Requests @($missing | ForEach-Object { @{ id = $_; url = "/deviceAppManagement/mobileApps/$_/installSummary" } }) } catch { $batch = @{} }
        foreach ($id in $missing) {
            $one = $batch[$id]
            if ($one -and $one.status -eq 200 -and $one.body) {
                $sum = $one.body
                $counts[$id] = @{ installed = [int]$sum.installedDeviceCount; failed = [int]$sum.failedDeviceCount; pending = [int]$sum.pendingInstallDeviceCount; notInstalled = [int]$sum.notInstalledDeviceCount; notApplicable = [int]$sum.notApplicableDeviceCount }
            }
            else { $counts[$id] = $null }
        }
    }
    return @{ Counts = $counts; Note = $note }
}

function Global:Get-WebInstallOverview {
    <#
      Install counts for every deployed catalog app at once: installed,
      failed, pending, not installed, not applicable (devices).
    #>
    param($Data)
    if (-not (Test-GraphCredentialsConfigured -Quiet)) { return @{ ok = $false; error = 'Set up the connection in Settings first.' } }
    # The Apps list's Installed column (2.39.0) asks with cached: what was read in the last 10 minutes - one read of
    # every app's counts, not one per page load. The overview dialog reads afresh.
    $last = $Global:App.LastInstallOverview
    # Same tenant only (2.39.0 sweep): another connection set up meanwhile reads afresh.
    if ($Data -and $Data.cached -and $last -and $last.Tenant -eq [string]$Global:App.GraphTenantId -and ((Get-Date) - $last.At).TotalMinutes -lt 10) { return $last.Result }
    $apps = @((Read-WebCatalogRecords).Apps | Where-Object { $_.appId })
    if (-not $apps.Count) { return @{ ok = $true; rows = @(); note = 'No app in the catalog is in Intune yet.' } }
    $read = Invoke-WebGraph -Permission 'DeviceManagementApps.ReadWrite.All' -Action { param($Graph) Get-WebInstallCounts -Graph $Graph -Ids @($apps | ForEach-Object { [string]$_.appId }) }
    if (-not $read.ok) { return $read }
    $rows = foreach ($a in $apps) {
        $id = ([string]$a.appId).ToLowerInvariant()
        $c = $read.value.Counts[$id]
        [ordered]@{ name = [string]$a.appName; appId = $id; known = ($null -ne $c)
            installed = $(if ($c) { $c.installed } else { 0 }); failed = $(if ($c) { $c.failed } else { 0 }); pending = $(if ($c) { $c.pending } else { 0 })
            notInstalled = $(if ($c) { $c.notInstalled } else { 0 }); notApplicable = $(if ($c) { $c.notApplicable } else { 0 }) }
    }
    # 2.64.2: Intune's summary counts a PC once for the device and once per signed-in user - "2 of 4 · 2 failed" for two PCs
    # whose device said installed and whose user said failed. For the apps with failures (at most 15), what matters, the
    # counts come from their install report, one row per PC as the app's page shows it (newest state of the two).
    $rows = @($rows)
    # 2.79.4: an app that comes only as another app's dependency (no group of its own): Intune's summary counts it by its
    # assignments, so it showed nothing - its device report lists the PCs it went to with the app that needs it.
    $needed = @{}; foreach ($x in $apps) { if ($x.metadata) { foreach ($dn in @($x.metadata.dependencies)) { if ($dn) { $needed[([string]$dn).Trim().ToLowerInvariant()] = $true } } } }
    # Also with groups of its own (both ways): the device report holds the PCs of both, each once - the summary maybe not.
    $depOnly = @($apps | Where-Object { $needed.ContainsKey(([string]$_.appName).ToLowerInvariant()) } | ForEach-Object { ([string]$_.appId).ToLowerInvariant() })
    foreach ($r in $rows) { if ($depOnly -contains [string]$r.appId) { $r['viaDependency'] = $true } }
    # Each its own share (2.80.1): with many failing apps the dependencies were never reached.
    # 2.80.32: also the apps the summary says aren't on every device yet (pending or not installed) - there a signed-in
    # user's own count read as a device more: "4 of 5" for four PCs that all had it (the app's Devices tab said 4 of 4).
    $notAll = @($rows | Where-Object { -not $_.failed -and -not $_.viaDependency -and ([int]$_.pending + [int]$_.notInstalled) -gt 0 } | Select-Object -First 15)
    $withFail = @(@($rows | Where-Object { $_.failed -gt 0 } | Select-Object -First 15) + @($rows | Where-Object { $_.viaDependency -and -not $_.failed } | Select-Object -First 15) + $notAll)
    $depIds = @($rows | Where-Object { $_.viaDependency } | ForEach-Object { [string]$_.appId })
    if ($withFail.Count) {
        $ids = @($withFail | ForEach-Object { $_.appId })
        $per = Invoke-WebGraph -Permission 'DeviceManagementApps.ReadWrite.All' -Action {
            param($Graph)
            $out = @{}
            foreach ($id in $ids) {
                try {
                    $rep = Get-AppInstallStatusRows -AppId $id -Invoke $Graph
                    # A dependency's count from a cut-off report is still better than Intune's 0 (2.80.1) - at least that many.
                    if ($rep.Truncated -and $depIds -notcontains $id) { continue }
                    $c = @{ installed = 0; failed = 0; pending = 0; notInstalled = 0; notApplicable = 0 }
                    foreach ($x in @(Merge-InstallStatusDeviceRows @($rep.Rows))) {
                        $st = [string]$x.State
                        if ($st -match 'fail|error') { $c.failed++ } elseif ($st -match 'pend|wait|progress') { $c.pending++ } elseif ($st -match '^installed') { $c.installed++ } elseif ($st -match 'not applicable') { $c.notApplicable++ } else { $c.notInstalled++ }
                    }
                    $out[$id] = $c
                }
                catch { }
            }
            $out
        }.GetNewClosure()
        if ($per.ok -and $per.value) {
            foreach ($r in $rows) { $c = $per.value[[string]$r.appId]; if ($c) { $r.installed = $c.installed; $r.failed = $c.failed; $r.pending = $c.pending; $r.notInstalled = $c.notInstalled; $r.notApplicable = $c.notApplicable; $r.perPc = $true; $r.known = $true } }
        }
    }
    $result = @{ ok = $true; rows = @($rows); note = [string]$read.value.Note; at = (Get-Date).ToString('HH:mm') }
    $Global:App.LastInstallOverview = @{ At = (Get-Date); Result = $result; Tenant = [string]$Global:App.GraphTenantId }
    return $result
}

function Global:Get-WebUpdatesOverview {
    <#
      The Updates page: every app with managed updates - its current
      version and how many devices have it, the version in pilot and what
      the release rule says, the newest version available (winget, or the
      installer in an own package's folder), the superseded versions, the
      devices Intune's inventory finds with an older version - and totals
      over all of them. -NoInventory: without the inventory (the nightly
      run's trend needs only the counts).
    #>
    param([switch]$NoInventory)
    Sync-WebWingetLatest
    $all = @((Read-WebCatalogRecords).Apps)
    $managed = @($all | Where-Object { $_.managedUpdates })
    # 2.47.0: every app in Intune, not only those with managed updates - its devices, and older versions on devices
    # (Intune's inventory, installed by Intune or not) against the version they should have (Get-WebAppReference).
    $listed = @($managed) + @($all | Where-Object { -not $_.managedUpdates -and $_.appId -and -not $_.retiringSince } | Sort-Object { [string]$_.appName })
    $connected = [bool](Test-GraphCredentialsConfigured -Quiet)
    $counts = @{}; $note = ''; $older = @{}; $newer = @{}; $atCur = @{}; $invNote = ''; $countsAt = Get-Date
    if ($connected -and $listed.Count) {
        $ids = @($listed | ForEach-Object { $_.appId; (Get-WebAppRelease $_).appId } | Where-Object { $_ })
        if ($ids.Count) {
            $read = Invoke-WebGraph -Permission 'DeviceManagementApps.ReadWrite.All' -Action { param($Graph) Get-WebInstallCounts -Graph $Graph -Ids $ids }
            if ($read.ok) { $counts = $read.value.Counts; $note = [string]$read.value.Note; $Global:App.LastCounts = @{ At = (Get-Date); Counts = $counts } }
            # Throttled (2.38.116): the counts read last, said as such - not an empty page.
            elseif ([string]$read.error -match '429|TooManyRequests|Too many re(tries|quests)' -and $Global:App.LastCounts) { $counts = $Global:App.LastCounts.Counts; $countsAt = $Global:App.LastCounts.At; $note = "Intune is throttling requests right now (too many) - these counts are from $($Global:App.LastCounts.At.ToString('HH:mm')). Reload in a few minutes." }
            else { $note = "Install counts couldn't be read: $($read.error)" }
        }
        if (-not $NoInventory) {
            $deployed = @($listed | Where-Object { $_.appId } | ForEach-Object { $rf = Get-WebAppReference $_; if ($rf.Version -and $rf.Kind -notin 'office', 'store') { Get-WebAppWithReference $_ $rf.Version $rf.Name } })
            if ($deployed.Count) {
                $inv = Invoke-WebGraph -Permission 'DeviceManagementManagedDevices.Read.All' -Action { param($Graph) Get-WebOlderOnDevices -Graph $Graph -Apps $deployed -Newer $newer -OnCurrent $atCur }
                if ($inv.ok) { if ($inv.value -is [hashtable]) { $older = $inv.value; $Global:App.LastOlder = @{ At = (Get-Date); Value = $older; Current = $atCur.Clone() } } }
                elseif ([string]$inv.error -match '429|TooManyRequests|Too many re(tries|quests)' -and $Global:App.LastOlder) { $older = $Global:App.LastOlder.Value; if ($Global:App.LastOlder.Current) { $atCur = $Global:App.LastOlder.Current.Clone() }; $invNote = "Intune is throttling its inventory right now - the older versions are from $($Global:App.LastOlder.At.ToString('HH:mm'))." }
                else { $invNote = "Older versions on devices couldn't be read: $($inv.error)" }
            }
        }
    }
    $gateApps = if ($Global:App.ReleasePolicy.GatePath) { Read-WebCatalogFolder $Global:App.ReleasePolicy.GatePath } else { $null }
    $rows = foreach ($a in $listed) {
        $current = [string]$(if ($a.metadata) { $a.metadata.appVersion })
        $rf = Get-WebAppReference $a
        $curKey = ([string]$a.appId).ToLowerInvariant()
        $cur = if ($a.appId) { $counts[$curKey] } else { $null }
        $pilot = Get-WebAppRelease $a
        $pilotKey = if ($pilot) { ([string]$pilot.appId).ToLowerInvariant() } else { '' }
        $pc = if ($pilot) { $counts[$pilotKey] } else { $null }
        $decision = if ($pilot -and $pc) { Get-WebReleaseDecision -App $a -Pilot $pilot -Counts $pc } else { $null }
        # On hold: why the devices failed, from the install status report.
        if ($decision -and $decision.Action -eq 'hold' -and -not $NoInventory) { $why = Get-WebHoldReason $pilot; if ($why) { $decision.Reason = "$($decision.Reason) Why: $why" } }
        $gateText = ''
        if ($null -ne $gateApps -and $a.wingetId) { $gateText = (Get-GateVersion -App $a -GateApps $gateApps).Reason }
        $nameKey = [string]$a.appName
        $rings = @(Get-WebReleaseRings)
        $ringNo = if ($pilot) { [Math]::Min([int]$pilot.ring, $rings.Count - 1) } else { 0 }
        $available = ''
        if ($a.wingetId -and -not $a.managedUpdates) { }   # it installs winget's newest - nothing waits to be released
        elseif ($a.wingetId) {
            $wKey = ([string]$a.wingetId).ToLowerInvariant()
            $latest = if ($Global:App.WingetLatest) { [string]$Global:App.WingetLatest[$wKey] } else { '' }
            if ($latest -and (Compare-AppVersionText $current $latest) -eq 1) { $available = $latest }
        }
        else {
            $inst = Get-WebInstallerInfo $a.appName -SetupFile ([string]$a.setupFile)
            if ($inst.version -and (Compare-AppVersionText $current $inst.version) -eq 1) { $available = $inst.version }
        }
        $tried = if ($cur) { $cur.installed + $cur.failed + $cur.pending + $cur.notInstalled } else { 0 }
        [ordered]@{ name = [string]$a.appName; kind = $(if ($a.wingetId) { 'winget' } elseif ($rf.Kind -eq 'office') { 'office' } else { 'package' }); deployed = [bool]$a.appId; current = $current
            managed = [bool]$a.managedUpdates; refKind = $rf.Kind; reference = $rf.Version; referenceWhat = $rf.What; watch = [string]$a.watchWinget
            # 2.80.68: whether Bring up to date updates its older devices (its detection compares the version).
            olderCanUpdate = $(if ($rf.Kind -eq 'watch') { [bool](Test-WebOlderCanUpdate $a) } else { $null })
            installed = $(if ($cur) { $cur.installed } else { $null }); failed = $(if ($cur) { $cur.failed } else { $null }); pending = $(if ($cur) { $cur.pending } else { $null })
            notInstalled = $(if ($cur) { $cur.notInstalled } else { $null }); onCurrentPercent = $(if ($tried) { [Math]::Round(100.0 * $cur.installed / $tried, 1) } else { $null })
            pilot = $(if ($pilot) { [ordered]@{ version = [string]$pilot.version; at = [string]$pilot.at; installed = $(if ($pc) { $pc.installed } else { $null }); failed = $(if ($pc) { $pc.failed } else { $null }); pending = $(if ($pc) { $pc.pending } else { $null })
                        action = $(if ($decision) { $decision.Action } else { '' }); reason = $(if ($decision) { $decision.Reason } else { '' })
                        fastTrack = [bool]$pilot.fastTrack; ring = $ringNo; ringCount = $rings.Count; ringName = [string]$rings[$ringNo].Name } } else { $null })
            ownRule = [bool]$a.releaseRule; autoRelease = [bool]$a.autoRelease; gate = $gateText
            # 2.43.0: nobody gets it - Update to new version raises it in place; no groups - who gets it is the next step.
            inPlace = [bool](Test-WebReleaseInPlace $a); noGroups = [bool](Test-WebReleaseHasNoGroups $a)
            noOwnGroups = -not @(@($a.requiredFor) + @($a.availableFor) | Where-Object { ([string]$_).Trim() }).Count
            # Release all (sweep 2.43.0): only a version the server releases - not one withdrawn or rolled back before.
            blocked = [bool]($available -and @($a.blockedVersions) -contains $available)
            detectionProblem = $(if (-not $a.wingetId -and $rf.Kind -in 'package', 'managed') { [string](Test-VersionDetectionRule $(if ($a.metadata) { $a.metadata.detectionRule })) } else { '' })
            # The last check of the pinned version's download (Check downloads, the nightly run).
            download = $(if ($a.managedUpdates -and $a.wingetId -and $current) { $dc = (Get-WebDownloadChecks)["$($a.wingetId)|$current"]; if ($dc) { [ordered]@{ status = [string]$dc.status; text = [string]$dc.text; at = [string]$dc.at; latestOnly = [bool]$dc.latestOnly } } else { $null } } else { $null })
            older = $(if ($older.ContainsKey($nameKey)) { $older[$nameKey] } else { $null })
            # 2.58.0: devices past its pinned version - it may update itself (marked so, the hint isn't shown).
            newerDevices = [int]$newer[$nameKey]; currentDevices = [int]$atCur[$nameKey]; updatesItself = [bool](Test-AppUpdatesItself $a)
            delivery = $(if ([string]$a.delivery -eq 'package') { 'package' } else { 'winget' })
            available = $available; previous = @(Get-WebPreviousReleases $a | ForEach-Object { [string]$_.version }) }
    }
    $rows = @($rows)
    # The share on the current version (and the trend, the monthly report) is of the apps with managed updates only
    # (sweep 2.47.0): an app without them has no pinned version - its "installed" says nothing about which version.
    $withCounts = @($rows | Where-Object { $_.managed -and $null -ne $_.installed })
    $installed = ($withCounts | ForEach-Object { [int]$_.installed } | Measure-Object -Sum).Sum
    $total = ($withCounts | ForEach-Object { [int]$_.installed + [int]$_.failed + [int]$_.pending + [int]$_.notInstalled } | Measure-Object -Sum).Sum
    $olderDevices = (@($rows | Where-Object { $_.older } | ForEach-Object { [int]$_.older.devices }) | Measure-Object -Sum).Sum
    return @{ ok = $true; connected = $connected; note = (@($note, $invNote) | Where-Object { $_ }) -join ' '; at = $countsAt.ToString('HH:mm'); rows = $rows
        wingetAt = [string]$Global:App.WingetCheckedAt
        rings = @(Get-WebReleaseRings | ForEach-Object { [ordered]@{ name = $_.Name; groups = @($_.Groups) } }); inventory = [bool]($connected -and -not $NoInventory -and -not $invNote)
        notManaged = @($all | Where-Object { -not $_.managedUpdates }).Count
        summary = [ordered]@{ managed = @($rows | Where-Object { $_.managed }).Count; listed = $rows.Count; inPilot = @($rows | Where-Object { $_.pilot }).Count
            ready = @($rows | Where-Object { $_.pilot -and $_.pilot.action -in 'promote', 'advance' }).Count; held = @($rows | Where-Object { $_.pilot -and $_.pilot.action -eq 'hold' }).Count
            available = @($rows | Where-Object { $_.available -and -not $_.pilot }).Count
            onCurrentPercent = $(if ($total) { [Math]::Round(100.0 * $installed / $total, 1) } else { $null }); devices = [int]$total; olderDevices = [int]$olderDevices } }
}

function Global:Get-WebOlderOnDevices {
    <#
      Intune's inventory of apps on devices (detectedApps) for each managed
      app - by its name on devices (detectedName, else the catalog's name),
      the entries whose version is older than the app's current one: those
      devices still have an old version, whether Intune installed it or
      someone did by hand. Runs inside Invoke-WebGraph.
      @{ appName -> @{ devices; versions = @(@{ version; devices }) } }.
    #>
    param([scriptblock]$Graph, $Apps,
        # 2.58.0: filled with appName -> devices on a version newer than the app's (it may update itself).
        [hashtable]$Newer,
        # 2.80.79: filled with appName -> devices on the app's own version (the Apps list's "on devices").
        [hashtable]$OnCurrent)
    $out = @{}
    $list = @($Apps)
    $relUrl = { param($a) $n = if ($a.detectedName) { [string]$a.detectedName } else { [string]$a.appName }
        "/deviceManagement/detectedApps?`$filter=" + [Uri]::EscapeDataString("startswith(displayName,'" + $n.Replace("'", "''") + "')") + "&`$select=id,displayName,version,deviceCount&`$top=999" }
    # Every app's first page in $batch calls of 20; further pages (rare) one by one.
    $first = Invoke-WebGraphBatch -Graph $Graph -Requests @(for ($k = 0; $k -lt $list.Count; $k++) { @{ id = "$k"; url = (& $relUrl $list[$k]) } })
    for ($k = 0; $k -lt $list.Count; $k++) {
        $a = $list[$k]
        $name = if ($a.detectedName) { [string]$a.detectedName } else { [string]$a.appName }
        $current = [string]$a.metadata.appVersion
        $found = New-Object System.Collections.Generic.List[object]
        $one = $first["$k"]
        # A missing permission is everyone's problem - said once, by the caller; anything else skips just this app.
        if ($one.status -in 401, 403) { throw "$($one.status) Forbidden: $(if ($one.body -and $one.body.error) { $one.body.error.message } else { 'no permission to read the inventory of apps on devices' })" }
        if ($one.status -ne 200 -or -not $one.body) { continue }
        foreach ($d in @($one.body.value)) { if ($d) { $found.Add($d) } }
        $uri = [string]$one.body.'@odata.nextLink'; $pages = 1
        try {
            while ($uri -and $pages -lt 10) {
                $page = & $Graph $uri
                foreach ($d in @($page.value)) { if ($d) { $found.Add($d) } }
                $uri = [string]$page.'@odata.nextLink'; $pages++
            }
        }
        catch { if ("$($_.Exception.Message)" -match '^(401|403)\b') { throw } }
        $byVersion = @{}
        # The name itself, or followed by a version or "(x64)" - not "<name> Meeting Add-in", another product.
        $same = Get-InstalledNamePattern $name
        foreach ($d in $found) {
            if ([string]$d.displayName -notmatch $same) { continue }
            $v = ([string]$d.version).Trim()
            # Newer than the app's (2.58.0): counted apart - an app that updates itself (or was updated by hand).
            if ($null -ne $Newer -and (Test-InventoryVersionOlder $current $v)) { $Newer[[string]$a.appName] = [int]$Newer[[string]$a.appName] + [int]$d.deviceCount; continue }
            # Fewer parts but the same version ("4.8.1" for 4.8.1.610) isn't older (2.38.97).
            if (-not (Test-InventoryVersionOlder $v $current)) { if ($null -ne $OnCurrent -and $v) { $OnCurrent[[string]$a.appName] = [int]$OnCurrent[[string]$a.appName] + [int]$d.deviceCount }; continue }
            $byVersion[$v] = [int]$byVersion[$v] + [int]$d.deviceCount
        }
        if ($byVersion.Count) {
            $versions = @($byVersion.Keys | Sort-Object { $byVersion[$_] } -Descending | ForEach-Object { [ordered]@{ version = $_; devices = $byVersion[$_] } })
            $appKey = [string]$a.appName
            $out[$appKey] = [ordered]@{ devices = ($byVersion.Values | Measure-Object -Sum).Sum; versions = $versions }
        }
    }
    return $out
}

function Global:Get-WebAppReference {
    <#
      2.47.0: the version an app's devices should have, and why - one rule for its page (Versions), the Updates list and
      the devices with an older version: managed updates -> its pinned version; an own package -> the catalog's version;
      a winget app without managed updates -> winget's newest (it installs the newest); Microsoft 365 Apps, a Store app
      or an app with no version -> none (nothing to compare with). @{ Version; What; Kind; Name } - Name: its name on
      devices (Microsoft 365 Apps: "Microsoft 365 Apps for enterprise", listed once per language).
    #>
    param($App)
    $office = [bool]($App.office -and -not $App.wingetId)
    $wk = [string]$App.wingetId
    $store = [bool]($wk -and (Test-StoreProductId $wk))
    $cv = [string]$(if ($App.metadata) { $App.metadata.appVersion })
    $name = if ([string]$App.detectedName) { [string]$App.detectedName } elseif ($office) { 'Microsoft 365 Apps for enterprise' } else { [string]$App.appName }
    $kind = if ($office) { 'office' } elseif ($store) { 'store' } elseif ($App.managedUpdates -and $cv) { 'managed' } elseif ($wk) { 'winget' } elseif ($cv) { 'package' } elseif ([string]$App.watchWinget) { 'watch' } else { 'noversion' }
    $v = ''; $what = ''
    switch ($kind) {
        'managed' { $v = $cv; $what = 'its pinned version (managed updates)' }
        'package' { $v = $cv; $what = "the catalog's version" }
        'winget' { if ($Global:App.WingetLatest) { $v = [string]$Global:App.WingetLatest[$wk.ToLowerInvariant()] }; if ($v) { $what = "winget's newest (it installs the newest)" } }
        # 2.63.0: an app with no version that watches a winget package (TeamViewer fetched from TeamViewer) - that package's newest.
        'watch' { if ($Global:App.WingetLatest) { $v = [string]$Global:App.WingetLatest[([string]$App.watchWinget).ToLowerInvariant()] }; if ($v) { $what = "winget's newest of $($App.watchWinget) (it installs the newest)" } }
    }
    return @{ Version = $v; What = $what; Kind = $kind; Name = $name }
}

function Global:Get-WebAppWithReference {
    # An app as the inventory readers take it (appName, detectedName, metadata.appVersion), its version being -Version.
    param($App, [string]$Version, [string]$Name)
    return [pscustomobject]@{ appName = [string]$App.appName; detectedName = $(if ($Name -and $Name -ne [string]$App.appName) { $Name } else { [string]$App.detectedName }); appId = [string]$App.appId; metadata = [pscustomobject]@{ appVersion = $Version } }
}

function Global:Get-WebInventoryEntries {
    # Intune's inventory rows (detectedApps) whose name starts with -Name: every page (at most 20 - 20,000 rows).
    # Runs inside Invoke-WebGraph. 401/403 are thrown (the permission is said by the caller).
    param([scriptblock]$Graph, [string]$Name, [int]$MaxPages = 20, [switch]$Fresh)
    # Kept for 5 minutes (2.64.1): the app page, its Versions, Names on devices and the suggestions ask for the same names
    # again and again - Intune throttles its inventory quickly (429 "Too many retries"). Reload on the page asks afresh.
    if (-not $Global:App.InventoryCache) { $Global:App.InventoryCache = [hashtable]::Synchronized(@{}) }
    # The tenant in the key, and a fresh read forgets every page count of that name (sweep 2.64.4).
    $ck = "$([string]$Global:App.GraphTenantId)|$($Name.ToLowerInvariant())|$MaxPages"
    if ($Fresh) { foreach ($k in @($Global:App.InventoryCache.Keys | Where-Object { $_ -like "$([string]$Global:App.GraphTenantId)|$($Name.ToLowerInvariant())|*" })) { $Global:App.InventoryCache.Remove($k) } }
    $hit = $Global:App.InventoryCache[$ck]
    if (-not $Fresh -and -not $Global:App.TestGraph -and $hit -and ((Get-Date) - $hit.At).TotalMinutes -lt 5) { return $hit.Value }
    $found = New-Object System.Collections.Generic.List[object]
    $uri = "https://graph.microsoft.com/beta/deviceManagement/detectedApps?`$filter=" + [Uri]::EscapeDataString("startswith(displayName,'" + $Name.Replace("'", "''") + "')") + "&`$select=id,displayName,version,deviceCount&`$top=999"
    for ($pages = 0; $uri -and $pages -lt $MaxPages; $pages++) {
        $page = & $Graph $uri
        foreach ($d in @($page.value)) { if ($d) { $found.Add($d) } }
        $uri = [string]$page.'@odata.nextLink'
    }
    $value = @{ Entries = $found.ToArray(); Truncated = [bool]$uri }
    # Expired ones go as new ones come (sweep 2.64.4: it only grew).
    foreach ($k in @($Global:App.InventoryCache.Keys)) { $e = $Global:App.InventoryCache[$k]; if ($e -and ((Get-Date) - $e.At).TotalMinutes -ge 5) { $Global:App.InventoryCache.Remove($k) } }
    $Global:App.InventoryCache[$ck] = @{ At = (Get-Date); Value = $value }
    return $value
}

function Global:Get-WebManifestInstalledNames {
    # 2.64.0: the names winget's manifest says Windows lists a winget app under (Get-WingetManifestDisplayNames) - read for
    # its pinned / catalog version, else winget's newest. Not for Store apps. @() when none is known.
    param($App)
    $wk = [string]$App.wingetId
    if (-not $wk -or (Test-StoreProductId $wk)) { return @() }
    $cv = [string]$(if ($App.metadata) { $App.metadata.appVersion })
    $mv = if ($cv) { $cv } elseif ($Global:App.WingetLatest) { [string]$Global:App.WingetLatest[$wk.ToLowerInvariant()] } else { '' }
    if (-not $mv) { return @() }
    $mf = try { Get-WebWingetManifest -WingetId $wk -Version $mv } catch { $null }
    if (-not ($mf -and $mf.ok)) { return @() }
    return @(Get-WingetManifestDisplayNames $mf.manifest | Where-Object { $_ -ne [string]$App.appName })
}

function Global:Find-WebNameOnDevices {
    <#
      2.80.16: the first of -Names (the ones winget's manifest gives) that Intune's inventory lists on devices - the one
      lookup for an app's page (Versions) and Names on devices (and so Home's hint from the nightly run). Inside
      Invoke-WebGraph with its $Graph. $null, or @{ Name; Summary (Get-InventoryVersionSummary); Read (the entries read) }.
    #>
    param($Graph, [string[]]$Names, [string]$Reference = '', [int]$MaxPages = 0)
    foreach ($n in @($Names | Where-Object { $_ })) {
        # One name failing goes on with the next (as each had its own read before) - a refusal (no permission) doesn't.
        $rd = try { if ($MaxPages -gt 0) { Get-WebInventoryEntries -Graph $Graph -Name $n -MaxPages $MaxPages } else { Get-WebInventoryEntries -Graph $Graph -Name $n } }
        catch { if ("$($_.Exception.Message)" -match '\b(401|403)\b|Forbidden|Unauthorized|Authorization') { throw }; $null }
        if (-not $rd) { continue }
        $sm = Get-InventoryVersionSummary -Entries @($rd.Entries) -Name $n -Reference $Reference
        if (@($sm.Rows).Count) { return @{ Name = $n; Summary = $sm; Read = $rd } }
    }
    return $null
}

function Global:Find-WebInventoryNames {
    <#
      2.64.0: every winget app found on no device under its name, whose manifest names another one that devices do have
      ("Adobe Acrobat Reader (64-bit)" -> "Adobe Acrobat (64-bit)") - to take with one click each (or all). Apps with a
      name on devices of their own are left as they are. @{ ok; found = @(@{ app; name; devices }); checked }.
    #>
    if (-not (Test-GraphCredentialsConfigured -Quiet)) { return @{ ok = $false; error = 'Not connected - set up the connection (Settings > Connection) to read the inventory.' } }
    $apps = @((Read-WebCatalogRecords).Apps | Where-Object { $_.wingetId -and -not (Test-StoreProductId ([string]$_.wingetId)) -and -not [string]$_.detectedName -and -not $_.retiringSince } | Sort-Object { [string]$_.appName })
    $want = @($apps | ForEach-Object { @{ App = [string]$_.appName; Names = @(Get-WebManifestInstalledNames $_) } } | Where-Object { $_.Names.Count })
    $read = Invoke-WebGraph -Patient -Permission 'DeviceManagementManagedDevices.Read.All' -Action {
        param($Graph)
        $out = New-Object System.Collections.Generic.List[object]
        foreach ($w in $want) {
            # Paced (2.64.1): one app after the other with a breath between - Intune throttles a burst of inventory reads.
            if (-not $Global:App.TestGraph) { Start-Sleep -Milliseconds 400 }
            # Found under its own name: nothing to change.
            $own = @((Get-WebInventoryEntries -Graph $Graph -Name $w.App -MaxPages 1).Entries)
            if (@((Get-InventoryVersionSummary -Entries $own -Name $w.App -Reference '').Rows).Count) { continue }
            $hit = Find-WebNameOnDevices -Graph $Graph -Names $w.Names -MaxPages 2
            # Without its version (2.80.32): "Microsoft Windows Desktop Runtime 10.0.16 (x64)" is "Microsoft Windows Desktop
            # Runtime" - as a name on devices it finds the next version too (with the version, detection lost it after an update).
            # With its major version when the app's name says one (2.80.65): ".NET 10 Desktop Runtime" learns "Microsoft Windows
            # Desktop Runtime 10" - .NET 11 beside it isn't counted as .NET 10.
            if ($hit) { $out.Add([ordered]@{ app = $w.App; name = (Get-ListedMajorName -AppName $w.App -Listed ([string]$hit.Name)); devices = [int]$hit.Summary.Devices }) }
        }
        $out.ToArray()
    }.GetNewClosure()
    if (-not $read.ok) { return $read }
    # Two apps under one name without the version (sweep 2.80.32: .NET Desktop Runtime 8 and 9 side by side - both "Microsoft
    # Windows Desktop Runtime -") - neither offered: one name would count the other's installs too.
    $found = @($read.value)
    $taken = @{}; foreach ($x in @((Read-WebCatalogRecords).Apps)) { if ([string]$x.detectedName) { $taken[([string]$x.detectedName).ToLowerInvariant()] = [string]$x.appName } }
    $dup = @($found | Group-Object { ([string]$_.name).ToLowerInvariant() } | Where-Object { $_.Count -gt 1 } | ForEach-Object { $_.Name })
    $found = @($found | Where-Object { $k = ([string]$_.name).ToLowerInvariant(); $dup -notcontains $k -and (-not $taken.ContainsKey($k) -or $taken[$k] -eq [string]$_.app) })
    return @{ ok = $true; found = $found; checked = $apps.Count; withManifestNames = $want.Count }
}

function Global:Get-WebInventoryNameHintFile { Join-Path (Join-Path $Global:App.RootPath 'data') 'inventory-names.json' }

function Global:Update-WebInventoryNameHints {
    # 2.80.15, the nightly run: Find-WebInventoryNames kept in data\inventory-names.json for Home (Get-WebInventoryNameHints).
    $r = Find-WebInventoryNames
    if (-not $r.ok) { return }
    $rec = [ordered]@{ at = [DateTime]::UtcNow.ToString('o'); found = @($r.found | ForEach-Object { [ordered]@{ app = [string]$_.app; name = [string]$_.name; devices = [int]$_.devices } }) }
    [System.IO.File]::WriteAllText((Get-WebInventoryNameHintFile), (ConvertTo-Json -InputObject $rec -Depth 5))
}

function Global:Get-WebInventoryNameHints {
    # 2.80.15: what the last nightly run found - only apps still in the catalog without a name on devices of their own.
    param([object[]]$Apps)
    $f = Get-WebInventoryNameHintFile
    if (-not (Test-Path -LiteralPath $f)) { return @() }
    $j = $null; try { $j = Get-Content -LiteralPath $f -Raw -Encoding UTF8 | ConvertFrom-Json } catch { return @() }
    $open = @{}; foreach ($a in @($Apps)) { if (-not [string]$a.detectedName) { $open[[string]$a.appName] = [string]$(if ($a.metadata) { $a.metadata.appVersion }) } }
    # Written by 2.80.31 and before with the version in it - said (and taken) without it (2.80.32); with the major the
    # app's name says (2.80.65), from the listed version or else the catalog's - a hint kept before 2.80.65 gets it too.
    return @(@($j.found) | Where-Object { $_ -and $open.ContainsKey([string]$_.app) -and [string]$_.name } | ForEach-Object { [pscustomobject]@{ app = [string]$_.app; name = (Get-ListedMajorName -AppName ([string]$_.app) -Listed ([string]$_.name) -AppVersion $open[[string]$_.app]); devices = [int]$_.devices } })
}

function Global:Get-WebAppInventory {
    <#
      An app's page, Versions (2.46.0): what Intune's inventory says is on devices - every version and how many
      devices have it - for any app (winget, own package, script, with or without managed updates), compared with
      the version devices should have where one is known:
        managed updates -> its pinned version; own package -> the catalog's version (and the installer waiting in
        its folder, when newer); winget without managed updates -> winget's newest; a script app -> none (the
        versions are shown as they are).
    #>
    param($Data)
    $a = (Read-WebCatalogRecords).Apps | Where-Object { $_.appName -eq [string]$Data.name } | Select-Object -First 1
    if (-not $a) { return @{ ok = $false; error = "No app called '$($Data.name)' in the catalog." } }
    if (-not (Test-GraphCredentialsConfigured -Quiet)) { return @{ ok = $false; error = 'Not connected - set up the connection (Settings > Connection) to read the inventory.' } }
    $rf = Get-WebAppReference $a
    $office = $rf.Kind -eq 'office'; $name = $rf.Name; $kind = $rf.Kind; $ref = $rf.Version; $refWhat = $rf.What
    $catalogVersion = [string]$(if ($a.metadata) { $a.metadata.appVersion }); $wk = [string]$a.wingetId
    # An own package's newer installer, waiting in its folder - said, so "older" isn't read as "the catalog is behind".
    $waiting = ''
    if (-not $wk -and -not $office -and $catalogVersion) { try { $inst = Get-WebInstallerInfo $a.appName -SetupFile ([string]$a.setupFile); if ($inst.version -and (Compare-AppVersionText $catalogVersion ([string]$inst.version)) -eq 1) { $waiting = [string]$inst.version } } catch { } }
    $fresh = [bool]$Data.fresh
    $read = Invoke-WebGraph -Permission 'DeviceManagementManagedDevices.Read.All' -Action { param($Graph) Get-WebInventoryEntries -Graph $Graph -Name $name -Fresh:$fresh }.GetNewClosure()
    if (-not $read.ok) { return $read }
    $sum = Get-InventoryVersionSummary -Entries @($read.value.Entries) -Name $name -Reference $ref -LanguageSuffix:$office
    # Nothing under its name (2.49.0): names that look like it, to pick with one click - looked up by the first word of
    # its name and of its winget package's (two pages each at most), as Intune lists them.
    $suggest = @()
    # 2.63.3: nothing under its name - the name winget's manifest says Windows lists it under ("Adobe Acrobat Reader
    # (64-bit)" installs as "Adobe Acrobat (64-bit)"), read straight away when devices have it; kept by "Use this name".
    $manifestName = ''
    if (-not @($sum.Rows).Count -and -not [string]$a.detectedName -and $wk -and $kind -ne 'store') {
        $dns = @(Get-WebManifestInstalledNames $a | Where-Object { $_ -ne $name })
        if ($dns.Count) {
            $r2 = Invoke-WebGraph -Permission 'DeviceManagementManagedDevices.Read.All' -Action { param($Graph) Find-WebNameOnDevices -Graph $Graph -Names $dns -Reference $ref }.GetNewClosure()
            if ($r2.ok -and $r2.value) { $manifestName = [string]$r2.value.Name; $name = $manifestName; $sum = $r2.value.Summary; $read = @{ ok = $true; value = $r2.value.Read } }
        }
    }
    if (-not @($sum.Rows).Count -and -not $office) {
        $starts = @(@(([string]$a.appName -split '[^A-Za-z0-9+#]+' | Where-Object { $_.Length -ge 3 } | Select-Object -First 1), $(if ($wk -match '\.') { ($wk -split '\.')[0] }), $(if ($wk -match '\.') { ($wk -split '\.')[1] })) | Where-Object { $_ -and $_.Length -ge 3 } | Select-Object -Unique)
        if ($starts.Count) {
            $more = Invoke-WebGraph -Permission 'DeviceManagementManagedDevices.Read.All' -Action { param($Graph) $all = New-Object System.Collections.Generic.List[object]; foreach ($w in $starts) { foreach ($e in @((Get-WebInventoryEntries -Graph $Graph -Name $w -MaxPages 2).Entries)) { $all.Add($e) } }; $all.ToArray() }.GetNewClosure()
            if ($more.ok) { $suggest = @(Get-InventoryNameSuggestions -Entries @($more.value) -AppName ([string]$a.appName) -WingetId $wk | Where-Object { $_.name -ne $name }) }
        }
    }
    return @{ ok = $true; suggestions = @($suggest); app = [string]$a.appName; name = $name; manifestName = $manifestName; kind = $kind; nameIsOwn = [bool][string]$a.detectedName; reference = $ref; referenceWhat = $refWhat; installerWaiting = $waiting
        rows = @($sum.Rows | ForEach-Object { [ordered]@{ version = $_.version; devices = $_.devices; state = $_.state; names = @($_.names) } }); devices = $sum.Devices
        others = @($sum.Others | Select-Object -First 15); truncated = [bool]$read.value.Truncated }
}

function Global:Get-WebAppInventoryDevices {
    # The devices Intune's inventory has with one version of an app (the Versions tab's count, clicked) - at most 500.
    param($Data)
    $a = (Read-WebCatalogRecords).Apps | Where-Object { $_.appName -eq [string]$Data.name } | Select-Object -First 1
    if (-not $a) { return @{ ok = $false; error = "No app called '$($Data.name)' in the catalog." } }
    $version = ([string]$Data.version).Trim()
    if (-not $version -or $version.Length -gt 100) { return @{ ok = $false; error = 'Which version?' } }
    $office = [bool]($a.office -and -not $a.wingetId)
    $name = if ([string]$a.detectedName) { [string]$a.detectedName } elseif ($office) { 'Microsoft 365 Apps for enterprise' } else { [string]$a.appName }
    $read = Invoke-WebGraph -Permission 'DeviceManagementManagedDevices.Read.All' -Action {
        param($Graph)
        $sum = Get-InventoryVersionSummary -Entries @((Get-WebInventoryEntries -Graph $Graph -Name $name).Entries) -Name $name -Reference '' -LanguageSuffix:$office
        $row = @($sum.Rows | Where-Object { $_.version -eq $version }) | Select-Object -First 1
        $devices = New-Object System.Collections.Generic.List[object]; $seen = @{}; $more = $false
        :ids foreach ($id in @(if ($row) { $row.ids })) {
            # The inventory's ID goes into the address escaped (sweep 2.46.0).
            $u = "https://graph.microsoft.com/beta/deviceManagement/detectedApps/$([Uri]::EscapeDataString([string]$id))/managedDevices?`$select=id,deviceName,userPrincipalName,lastSyncDateTime"
            for ($p = 0; $u; $p++) {
                # Cut off (5 pages of one entry, or 500 devices in all): said, and nothing more is read (sweep 2.46.0).
                if ($p -ge 5 -or $devices.Count -ge 500) { $more = $true; break ids }
                $page = & $Graph $u
                foreach ($m in @($page.value)) { if ($m -and [string]$m.id -and -not $seen.ContainsKey([string]$m.id)) { if ($devices.Count -ge 500) { $more = $true; break ids }; $seen[[string]$m.id] = 1; $devices.Add($m) } }
                $u = [string]$page.'@odata.nextLink'
            }
        }
        @{ Devices = $devices.ToArray(); More = $more }
    }.GetNewClosure()
    if (-not $read.ok) { return $read }
    $list = @(@($read.value.Devices) | ForEach-Object {
            $ls = $_.lastSyncDateTime; $ls = if ($ls -is [datetime]) { $ls.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ', [Globalization.CultureInfo]::InvariantCulture) } else { [string]$ls }
            [ordered]@{ id = [string]$_.id; name = [string]$_.deviceName; user = [string]$_.userPrincipalName; lastSync = $ls } } | Sort-Object { $_.name })
    return @{ ok = $true; version = $version; devices = $list; truncated = [bool]$read.value.More }
}

function Global:Get-WebUpdatesTrend {
    <#
      The Updates page's trend: from the nightly runs' reports (the last 60
      are kept), the share of devices on the current version - one point a
      day (that day's last run), overall and per app.
    #>
    $dir = Join-Path (Get-AppFolder -Kind Logs) 'reports'
    $byDay = [ordered]@{}
    if (Test-Path -LiteralPath $dir) {
        foreach ($f in @(Get-ChildItem -LiteralPath $dir -Filter 'managed-updates-*.json' -File | Sort-Object Name)) {
            try { $r = Get-Content -LiteralPath $f.FullName -Raw -Encoding UTF8 | ConvertFrom-Json } catch { continue }
            if (-not $r.trend -or $null -eq $r.trend.onCurrentPercent) { continue }
            $day = ([string]$r.started).Substring(0, [Math]::Min(10, ([string]$r.started).Length))
            $byDay[$day] = [ordered]@{ day = $day; percent = [double]$r.trend.onCurrentPercent; devices = [int]$r.trend.devices
                apps = @(@($r.trend.apps) | ForEach-Object { [ordered]@{ app = [string]$_.app; version = [string]$_.version; percent = [double]$_.percent } }) }
        }
    }
    return @{ ok = $true; points = @($byDay.Values | Select-Object -Last 30) }
}

# ---------------------------------------------------------------- icons

function Global:Get-WebAppIcons {
    # The icons of the named apps (or all), as data: addresses for the page - only apps that have one.
    param($Data)
    $names = @($Data.names | Where-Object { $_ } | ForEach-Object { [string]$_ })
    $out = @{}
    foreach ($a in @((Read-WebCatalogRecords).Apps)) {
        if ($names.Count -and $names -notcontains $a.appName) { continue }
        if ($a.icon -and $a.icon.value) { $out[[string]$a.appName] = "data:$($a.icon.type);base64,$($a.icon.value)" }
    }
    return @{ ok = $true; icons = $out }
}

function Global:Get-WebIntuneIcon {
    # One app's icon as Intune has it (largeIcon is only returned when asked for by name).
    param($Data)
    $a = (Read-WebCatalogRecords).Apps | Where-Object { $_.appName -eq [string]$Data.name } | Select-Object -First 1
    if (-not $a -or -not $a.appId) { return @{ ok = $false; error = "$($Data.name) isn't in Intune (no App ID)." } }
    $id = [string]$a.appId
    $read = Invoke-WebGraph -Permission 'DeviceManagementApps.ReadWrite.All' -Action { param($Graph) & $Graph "https://graph.microsoft.com/beta/deviceAppManagement/mobileApps/$id`?`$select=id,largeIcon" }
    if (-not $read.ok) { return $read }
    $icon = ConvertTo-AppIcon $read.value.largeIcon
    if (-not $icon) { return @{ ok = $false; error = "Intune has no icon for $($a.appName) (or not as PNG or JPEG)." } }
    return @{ ok = $true; icon = @{ type = $icon.type; value = $icon.value } }
}

# ---------------------------------------------------------------- history of one app

function Global:Get-WebAppFieldTexts {
    # Pure: one app record as field -> text, for comparing two versions of it.
    param($App)
    $o = [ordered]@{}
    if (-not $App) { return $o }
    foreach ($k in 'appName', 'appId', 'wingetId', 'requiredFor', 'availableFor', 'uninstallFor', 'excludeFor', 'assignmentFilter', 'assignmentFilterMode', 'notifications', 'retiringSince') { $o[$k] = Get-WebBatchValueText $App.$k }
    $o['icon'] = $(if ($App.icon -and $App.icon.value) { "$($App.icon.type), $([int]($App.icon.value.Length * 3 / 4 / 1024)) KB" } else { '' })
    if ($App.metadata) {
        foreach ($p in $App.metadata.PSObject.Properties) {
            $v = $p.Value
            $o[$p.Name] = if ($p.Name -eq 'detectionRule' -or $p.Name -eq 'supersedes') { if ($null -eq $v) { '' } else { ($v | ConvertTo-Json -Depth 6 -Compress) } } else { Get-WebBatchValueText $v }
        }
    }
    return $o
}

function Global:Compare-WebAppVersions {
    # Pure: the fields that differ between two versions of an app, as { field; old; new }.
    param($Old, $New)
    $a = Get-WebAppFieldTexts $Old; $b = Get-WebAppFieldTexts $New
    $keys = @(@($a.Keys) + @($b.Keys) | Select-Object -Unique)
    return @(foreach ($k in $keys) {
        $x = [string]$a[$k]; $y = [string]$b[$k]
        if ($x -cne $y) { [ordered]@{ field = $k; old = $x; new = $y } }
    })
}

function Global:Get-WebAppVersionCompare {
    <#
      One kept copy of an app next to the app as it is now, field by field
      (-id from Get-WebAppBackups), and what the save right after that
      copy changed (-id against the next newer copy, or now).
    #>
    param($Data)
    $list = Get-WebAppBackups $Data
    if (-not $list.ok) { return $list }
    $ids = @($list.backups | ForEach-Object { $_.id })
    $i = [array]::IndexOf($ids, [string]$Data.id)
    if ($i -lt 0) { return @{ ok = $false; error = 'That is not a backup of this app.' } }
    $root = Get-AppFolder -Kind Backups
    $read = { param($id) ConvertTo-AppRecord (Get-Content -LiteralPath (Join-Path $root ($id -replace '/', [IO.Path]::DirectorySeparatorChar)) -Raw -Encoding UTF8 | ConvertFrom-Json) }
    try { $old = & $read $ids[$i] } catch { return @{ ok = $false; error = "That copy can't be read: $($_.Exception.Message)" } }
    $now = (Read-WebCatalogRecords).Apps | Where-Object { $_.appName -eq [string]$Data.name } | Select-Object -First 1
    # Backups are newest first: the copy kept by the next save is at $i - 1.
    $after = if ($i -gt 0) { try { & $read $ids[$i - 1] } catch { $null } } else { $now }
    return @{ ok = $true; when = $list.backups[$i].when; at = $list.backups[$i].at; versusNow = @(Compare-WebAppVersions $old $now); thatSave = @(Compare-WebAppVersions $old $after) }
}

function Global:Get-WebInventorySuggestions {
    <#
      Apps worth adding to the catalog: Intune's inventory of apps on
      devices (detectedApps, up to 20 pages of 999), grouped by name, on at
      least three devices, minus the catalog's own apps and parts of
      Windows (Get-InventorySuggestions).
    #>
    if (-not (Test-GraphCredentialsConfigured -Quiet)) { return @{ ok = $false; error = 'Set up the connection in Settings first.' } }
    $read = Invoke-WebGraph -Permission 'DeviceManagementManagedDevices.Read.All' -Action {
        param($Graph)
        $all = New-Object System.Collections.Generic.List[object]
        $uri = 'https://graph.microsoft.com/beta/deviceManagement/detectedApps?$select=id,displayName,version,deviceCount&$top=999'
        $pages = 0
        while ($uri -and $pages -lt 20) { $page = & $Graph $uri; foreach ($d in @($page.value)) { if ($d) { $all.Add($d) } }; $uri = [string]$page.'@odata.nextLink'; $pages++ }
        @{ Items = $all.ToArray(); More = [bool]$uri }
    }
    if (-not $read.ok) { return $read }
    $s = @(Get-InventorySuggestions -Detected @($read.value.Items) -Apps @((Read-WebCatalogRecords).Apps))
    return @{ ok = $true; suggestions = $s; scanned = @($read.value.Items).Count; more = [bool]$read.value.More }
}


# ---------------------------------------------------------------- software on all devices (2.80.26)

function Global:Get-WebSoftwareCacheFile { Join-Path (Get-AppFolder -Kind Logs -Create) 'software-list.json' }

function Global:Clear-WebSoftwareCache {
    # 2.80.63: the Software list read again next time - in memory and its copy on disk (a changed link or product, another tenant).
    $Global:App.SoftwareCache = $null
    try { Remove-Item -LiteralPath (Get-WebSoftwareCacheFile) -Force -ErrorAction SilentlyContinue } catch { }
}

function Global:Get-WebSoftware {
    <#
      Devices > Software: everything Intune's inventory lists on the Windows devices (deviceManagement/detectedApps - one
      list with each program and version and how many devices have it), by name: its versions with their counts, and
      the catalog app it is (by its name on devices). Kept an hour (-fresh reads anew); at most 50 pages of 999.
      Intune renews a device's inventory about once a week - not live.
    #>
    param($Data)
    $c = $Global:App.SoftwareCache
    if (-not $Data.fresh -and $c -and ([DateTime]::UtcNow - $c.At).TotalMinutes -lt 60) { return $c.Value }
    # 2.80.63: the last read, kept on disk - shown at once after a restart or when the hour is over, marked stale: the
    # page reads anew behind it (a large inventory waited a minute or more, every time).
    # Only for the page, which asks for it (-Data.kept) and reads anew behind it (sweep 2.80.66: the nightly run got the
    # copy too, and looked up the vulnerabilities of an old list - weeks old when nobody opened Software).
    if (-not $Data.fresh -and $Data.kept) {
        $kept = $null; try { $f = Get-WebSoftwareCacheFile; if (Test-Path -LiteralPath $f) { $kept = Get-Content -LiteralPath $f -Raw -Encoding UTF8 | ConvertFrom-Json } } catch { $kept = $null }
        # Without -AsHashtable (sweep 2.80.66): Windows PowerShell 5.1 has none - the copy was never read there.
        if ($kept -and $kept.ok) { $kept | Add-Member -NotePropertyName stale -NotePropertyValue $true -Force; return $kept }
    }
    # 2.80.63: how long each part took, in the log - Intune's answer, the matching, winget's index, the vulnerabilities.
    $sw = [Diagnostics.Stopwatch]::StartNew(); $took = [ordered]@{}
    $r = Invoke-WebGraph -Permission 'DeviceManagementManagedDevices.Read.All' -Action {
        param($Graph)
        $all = New-Object System.Collections.Generic.List[object]
        $u = 'https://graph.microsoft.com/beta/deviceManagement/detectedApps?$select=id,displayName,version,publisher,deviceCount,platform&$top=999'
        for ($pages = 0; $u -and $pages -lt 50; $pages++) { $page = & $Graph $u; foreach ($x in @($page.value)) { if ($x) { $all.Add($x) } }; $u = [string]$page.'@odata.nextLink' }
        @{ Apps = $all.ToArray(); More = [bool]$u }
    }
    if (-not $r.ok) { return $r }
    $took.intune = $sw.Elapsed.TotalSeconds; $sw.Restart()
    # 2.80.32: which catalog app each one is - its name on devices, a name linked here by hand, its Store or MSIX package,
    # the names the nightly run found, Microsoft 365 Apps' own (Get-SoftwareMatchers) - for this list only.
    $catApps = @((Read-WebCatalogRecords).Apps | Where-Object { -not $_.retiringSince })
    $hints = @{}; try { foreach ($h in @(Get-WebInventoryNameHints -Apps $catApps)) { $hints[[string]$h.app] = [string]$h.name } } catch { }
    $matchers = @(Get-SoftwareMatchers -Apps $catApps -Hints $hints)
    $wordCache = @{}
    $by = @{}
    foreach ($x in @($r.value.Apps)) {
        $n = ([string]$x.displayName).Trim(); if (-not $n) { continue }
        # Windows only (the inventory lists phones' apps too) - an entry that says nothing about its platform counts.
        if ([string]$x.platform -and [string]$x.platform -notmatch '^(windows|unknown)$') { continue }
        # One program with its versions (2.80.70): a version written in its name ("KeePass Password Safe 2.61") taken off -
        # each version was a row of its own.
        $full = $n; $n = Get-ListedNameWithoutVersion $n
        $k = $n.ToLowerInvariant()
        if (-not $by.ContainsKey($k)) { $by[$k] = @{ name = $n; publisher = ''; versions = New-Object System.Collections.Generic.List[object]; listed = New-Object System.Collections.Generic.List[string] } }
        if ($full -ne $n -and -not $by[$k].listed.Contains($full)) { $by[$k].listed.Add($full) }
        if (-not $by[$k].publisher -and [string]$x.publisher) { $by[$k].publisher = ([string]$x.publisher).Trim() }
        $by[$k].versions.Add([ordered]@{ id = [string]$x.id; version = ([string]$x.version).Trim(); devices = [int]$x.deviceCount })
    }
    # Each program's catalog app first (2.80.71): a catalog app that has its program already isn't offered for others - its
    # components ("TeamViewer Meeting", "Arctic Wolf Agent Containment", "Lenovo Vantage Service") were.
    $catOf = @{}
    foreach ($v in $by.Values) {
        $cat = Find-SoftwareCatalogApp -Name $v.name -Matchers $matchers
        # A name on devices learned with its version (before 2.80.32) still finds it by the names as listed (sweep 2.80.70).
        if (-not $cat) { foreach ($ln in $v.listed) { $cat = Find-SoftwareCatalogApp -Name $ln -Matchers $matchers; if ($cat) { break } } }
        $catOf[$v.name] = $cat
    }
    $hasProgram = @{}; foreach ($c in $catOf.Values) { if ($c) { $hasProgram[[string]$c.App] = $true } }
    $sugApps = @($catApps | Where-Object { -not $hasProgram.ContainsKey([string]$_.appName) })
    $items = @($by.Values | ForEach-Object {
            $v = $_
            $cat = $catOf[$v.name]
            $vers = @($v.versions | Sort-Object @{ Expression = { $_.devices }; Descending = $true }, @{ Expression = { $_.version }; Descending = $true })
            [ordered]@{ name = $v.name; publisher = $v.publisher; devices = [int]$(($vers | ForEach-Object { [int]$_.devices } | Measure-Object -Sum).Sum); versions = $vers; app = $(if ($cat) { [string]$cat.App } else { '' })
                how = $(if ($cat) { [string]$cat.How } else { '' })
                # Not matched: a catalog app it looks like (offered, linked once someone says so); one of Windows' own packages.
                suggest = $(if ($cat) { '' } else { Get-SoftwareLinkSuggestion -Name $v.name -Apps $sugApps -Cache $wordCache })
                windows = [bool]$(if ($cat) { $false } else { Test-WindowsOwnPackage -Name $v.name -Publisher $v.publisher }) }
        } | Sort-Object @{ Expression = { $_.devices }; Descending = $true }, @{ Expression = { $_.name } })
    $took.matching = $sw.Elapsed.TotalSeconds; $sw.Restart()
    # 2.80.27: what winget has newer, for programs not in the catalog - by their name in winget's source (the name Windows
    # lists, without its version). Outdated: devices on a version older than winget's newest. Without the index, none.
    $wingetRead = $false
    try {
        if (Test-WingetIndexUsable) {
            $base = @{}; foreach ($it in @($items | Where-Object { -not $_.app })) { $base[[string]$it.name] = (Get-ListedBaseName ([string]$it.name)) }
            $found = Find-WingetIndexByNames -Names @($base.Values)
            # 2.80.71: every version on devices of programs with the same name ("Mozilla Firefox 70.0 (x64 de)", "Mozilla Firefox
            # (x64 de)") - a winget package older than one of them lags (an abandoned one said "96.0 in winget" for Firefox 70).
            $allVers = @{}; foreach ($it in @($items | Where-Object { -not $_.app })) { $bk = ([string]$base[[string]$it.name]).ToLowerInvariant(); if (-not $allVers.ContainsKey($bk)) { $allVers[$bk] = New-Object System.Collections.Generic.List[object] }; foreach ($vv in @($it.versions)) { $allVers[$bk].Add($vv) } }
            foreach ($it in @($items | Where-Object { -not $_.app })) {
                $bk = ([string]$base[[string]$it.name]).ToLowerInvariant()
                $w = $found[$bk]; if (-not $w) { continue }
                $od = Get-SoftwareOutdated -Versions $allVers[$bk].ToArray() -WingetVersion ([string]$w.Version)
                if (-not $od.Lags) { $od = Get-SoftwareOutdated -Versions @($it.versions) -WingetVersion ([string]$w.Version) }
                $it['winget'] = [ordered]@{ id = [string]$w.Id; version = [string]$w.Version; lags = [bool]$od.Lags }; $it['outdated'] = [int]$od.Outdated
            }
            $wingetRead = $true
        }
    }
    catch { Write-Log "[WARN] Software: winget's index couldn't be read for newer versions - $($_.Exception.Message) ($($_.InvocationInfo.ScriptLineNumber))" }
    $took.winget = $sw.Elapsed.TotalSeconds; $sw.Restart()
    # 2.80.35: each program's known vulnerabilities per version (the NVD's answers kept - no lookup here): its product, and
    # for each version how many, the highest CVSS and the first ids; the program's worst version on top.
    $cveOn = [bool]($Global:App.ReleasePolicy -and $Global:App.ReleasePolicy.CveCheck)
    $cpeStore = Get-WebSyncedStore -Name 'software-cpe'; $cveCache = Get-WebCveCache; $cveMemo = @{}; $cveWarned = $false
    $byName = @{}; foreach ($ca in $catApps) { if (-not $byName.ContainsKey([string]$ca.appName)) { $byName[[string]$ca.appName] = $ca } }
    foreach ($it in @($items)) {
        try {
            $p = Get-WebSoftwareProduct -Item $it -Apps $catApps -Store $cpeStore -ByName $byName
            # No product (none known, or set to none): still said, so the panel can offer to set one.
            if (-not $p) { $it['cve'] = [ordered]@{ product = ''; checked = $false; max = 0.0; devices = 0; versions = [ordered]@{} }; continue }
            $worst = 0.0; $n = 0; $checked = $false; $per = [ordered]@{}
            foreach ($v in @($it.versions)) {
                $c = Get-WebProductCves -Product $p -Version ([string]$v.version) -Cache $cveCache -Memo $cveMemo
                if ($c.checked) { $checked = $true }
                if ($c.count) { $per[[string]$v.version] = [ordered]@{ count = $c.count; max = $c.max; ids = @($c.ids | Select-Object -First 5); items = @($c.items | Select-Object -First 5) }; if ($c.max -gt $worst) { $worst = [double]$c.max }; $n += [int]$v.devices }
            }
            $it['cve'] = [ordered]@{ product = $p; checked = $checked; max = $worst; devices = $n; versions = $per }
        }
        # Said in the log (2.80.64) - a program's vulnerabilities left out without a word hid a mistake here.
        catch { if (-not $cveWarned) { $cveWarned = $true; Write-Log "[WARN] Software: the vulnerabilities of $($it.name) couldn't be worked out - $($_.Exception.Message)" } }
    }
    $took.vulnerabilities = $sw.Elapsed.TotalSeconds
    Write-Log "[INFO] Software: $(@($r.value.Apps).Count) entries, $(@($items).Count) programs - $(($took.Keys | ForEach-Object { '{0} {1:0.0} s' -f $_, $took[$_] }) -join ', ')."
    $value = @{ ok = $true; items = $items; truncated = [bool]$r.value.More; at = [DateTime]::UtcNow.ToString('o'); wingetRead = $wingetRead; cveOn = $cveOn }
    $Global:App.SoftwareCache = @{ At = [DateTime]::UtcNow; Value = $value }
    try { $value | ConvertTo-Json -Depth 12 -Compress | Set-Content -LiteralPath (Get-WebSoftwareCacheFile) -Encoding UTF8 } catch { Write-Log "[WARN] Software: the list couldn't be kept on disk - $($_.Exception.Message)" }
    return $value
}

function Global:Get-WebSoftwareDevices {
    # Devices > Software (2.80.26): the devices one program's version is on (one detectedApp of Intune's inventory).
    param($Data)
    $id = [string]$Data.id
    if ($id -notmatch '^[A-Za-z0-9+/=_-]{1,200}$') { return @{ ok = $false; error = 'Choose a version.' } }
    $r = Invoke-WebGraph -Permission 'DeviceManagementManagedDevices.Read.All' -Action {
        param($Graph)
        $all = New-Object System.Collections.Generic.List[object]
        $u = "https://graph.microsoft.com/beta/deviceManagement/detectedApps/$([Uri]::EscapeDataString($id))/managedDevices?`$select=id,deviceName,userPrincipalName,lastSyncDateTime&`$top=999"
        for ($pages = 0; $u -and $pages -lt 5; $pages++) { $page = & $Graph $u; foreach ($x in @($page.value)) { if ($x) { $all.Add($x) } }; $u = [string]$page.'@odata.nextLink' }
        $all.ToArray()
    }.GetNewClosure()
    if (-not $r.ok) { return $r }
    $list = @(@($r.value) | Where-Object { $_ -and [string]$_.id } | ForEach-Object {
            $ls = ConvertTo-WebUtcTime $_.lastSyncDateTime
            [ordered]@{ id = [string]$_.id; name = [string]$_.deviceName; user = [string]$_.userPrincipalName; lastSync = $(if ($ls -and $ls.Year -gt 2000) { $ls.ToString('o') } else { '' }) } } | Sort-Object { $_.name })
    return @{ ok = $true; devices = $list }
}

function Global:Set-WebSoftwareLink {
    <#
      2.80.32: Devices > Software - a program on devices linked by hand to the catalog app it is (-Data.name: its name
      there, -Data.app: the app; empty: taken off whichever app had it). Kept in the app's inventoryNames - for this list
      only: its detection in Intune doesn't change, nothing is sent.
    #>
    param($Data)
    $raw = ([string]$Data.name).Trim(); $appName = ([string]$Data.app).Trim()
    if (-not $raw -or $raw.Length -gt 200 -or $raw -match '[\x00-\x1f]') { return @{ ok = $false; error = 'Which program?' } }
    # Kept without its version (sweep 2.80.32): the next version of the program is the same app.
    $name = Get-ListedBaseName $raw
    $apps = @((Read-WebCatalogRecords).Apps)
    $target = if ($appName) { @($apps | Where-Object { [string]$_.appName -eq $appName }) | Select-Object -First 1 } else { $null }
    if ($appName -and -not $target) { return @{ ok = $false; error = "No app called '$appName' in the catalog." } }
    # Sweep 2.80.32: one being retired isn't matched in the list - linked to it, the program showed as not in the catalog.
    if ($target -and $target.retiringSince) { return @{ ok = $false; error = "$appName is being retired - link it to the app that replaces it." } }
    # The limit before anything changes (sweep 2.80.32: the link left the other app, then this one refused it).
    if ($target -and @($target.inventoryNames) -notcontains $name -and @($target.inventoryNames | Where-Object { $_ }).Count -ge 20) { return @{ ok = $false; error = "$appName has 20 linked names already - unlink one first." } }
    foreach ($a in @($apps | Where-Object { @($_.inventoryNames) -contains $name -and [string]$_.appName -ne $appName })) {
        [void](Update-WebCatalogApp -Name ([string]$a.appName) -Change { param($x) $x | Add-Member -NotePropertyName inventoryNames -NotePropertyValue @(@($x.inventoryNames) | Where-Object { $_ -and $_ -ne $name }) -Force }.GetNewClosure())
    }
    if ($target -and @($target.inventoryNames) -notcontains $name) {
        [void](Update-WebCatalogApp -Name $appName -Change { param($x) $x | Add-Member -NotePropertyName inventoryNames -NotePropertyValue @(@($x.inventoryNames | Where-Object { $_ }) + $name) -Force }.GetNewClosure())
    }
    Clear-WebSoftwareCache
    return @{ ok = $true; name = $name; app = $appName }
}

function Global:Get-WebOldRemovalApps {
    # 2.80.87 (security): "Remove <program>" apps whose Install.ps1 is from before 2.80.87 - it ran the uninstall command a
    # user's own list names as SYSTEM. @(@{ App; File; Text }) - Text: the script as it is written now.
    param($Apps)
    return @(foreach ($a in @($Apps | Where-Object { -not $_.wingetId -and [string]$_.appName -match '^Remove ' })) {
        $f = Join-Path (Join-Path (Get-AppFolder -Kind Packages) (Get-SafeFileNameForApp -Name $a.appName)) 'Install.ps1'
        if (-not (Test-Path -LiteralPath $f -PathType Leaf) -or (Test-WebPathThroughLink $f)) { continue }
        $t = try { Update-RemovalAppScript ([System.IO.File]::ReadAllText($f)) } catch { '' }
        if ($t) { @{ App = $a; File = $f; Text = $t } }
    })
}

function Global:Update-WebRemovalApps {
    # /api/removal-update (2.80.87): the new Install.ps1 into those apps' folders, the old ones to Backups. Build and send after.
    $done = New-Object System.Collections.Generic.List[object]; $bk = ''
    foreach ($o in @(Get-WebOldRemovalApps (Read-WebCatalogRecords).Apps)) {
        if (-not $bk) { $bk = Join-Path (Get-AppFolder -Kind Backups -Create) ('removal-update_' + (Get-Date -Format 'yyyy-MM-dd_HHmmss')) }
        $to = Join-Path $bk (Split-Path (Split-Path $o.File) -Leaf); [void](New-Item -ItemType Directory -Path $to -Force)
        Copy-Item -LiteralPath $o.File -Destination $to -Force
        [System.IO.File]::WriteAllText($o.File, (ConvertTo-CanonicalLineEndings $o.Text), (New-Object System.Text.UTF8Encoding($true)))
        $done.Add([ordered]@{ name = [string]$o.App.appName; hasAppId = [bool]$o.App.appId })
    }
    if ($done.Count) { Write-Log "[OK] The removal script of this version is in: $(@($done | ForEach-Object { $_.name }) -join ', ') - the old ones are in $bk. Build and send them." }
    return @{ ok = $true; apps = $done.ToArray(); backup = $bk }
}

function Global:Add-WebRemovalApp {
    <#
      Devices > Software > Remove from devices (2.80.27): a script app that takes one program off the devices it is
      assigned to - its uninstaller as Windows lists it, silently (an MSI by its product code); "installed" once Windows
      lists it no more. Named "Remove <program>", added without groups: its editor opens to choose the devices' group.
    #>
    param($Data)
    $n = ([string]$Data.name).Trim()
    if (-not $n -or $n.Length -gt 100 -or $n -match '[\x00-\x1f]') { return @{ ok = $false; error = 'Which program?' } }
    # Sweep 2.80.32: a Store / MSIX package isn't in Windows' list of programs - the script found nothing, said "Removed"
    # and the package stayed. Its name has no spaces and dots in it (SpotifyAB.SpotifyMusic), its publisher "CN=...".
    if ([string]$Data.publisher -match '^CN=' -or $n -match '^[A-Za-z0-9]+(\.[A-Za-z0-9\-]+)+$') { return @{ ok = $false; error = "$n is a Microsoft Store / MSIX package - it isn't in Windows' list of programs this removes from. Windows' own apps: Remove Windows extras (Add apps > Recommended); a Store app: add it from the Store (Add apps) and assign it to Uninstall." } }
    # By its name without the version (sweep 2.80.32): "7-Zip 24.09 (x64)" said "Removed" on a device that had updated to 25.01.
    $base = Get-ListedBaseName $n
    # 2.80.79: only the versions older than -olderThan, and only where that one is there too (left behind by an update).
    $older = ([string]$Data.olderThan).Trim()
    if ($older -and $older -notmatch '^\d[0-9A-Za-z.+\-]{0,30}$') { return @{ ok = $false; error = 'That is not a version.' } }
    $app = if ($older) { "Remove old $base (before $older)" } else { "Remove $base" }; if ($app.Length -gt 100) { $app = $app.Substring(0, 100).Trim() }
    $desc = if ($older) { "Takes the versions of $base older than $older off the devices it is assigned to - only where $older or newer is there too (an update left the old one behind), each by its own uninstaller, silently. Installed once none of them is left." } else { "Takes $base off the devices it is assigned to - its own uninstaller, silently (every version and entry Windows lists). Installed once Windows lists $base no more." }
    # 2.80.34: there already (from an earlier device) - that one is used; its devices are added to its group.
    $have = @((Read-WebCatalogRecords).Apps | Where-Object { [string]$_.appName -ieq $app }) | Select-Object -First 1
    if ($have) { return @{ ok = $true; name = [string]$have.appName; existing = $true } }
    $r = Add-WebScriptApp @{ name = $app; version = ''; description = $desc
        publisher = 'IT'; install = (New-InstalledAppUninstallScript -DisplayName $base -ExeKind '' -All -OlderThan $older); uninstall = "# Nothing to put back - what Install.ps1 removed isn't installed again.`r`nexit 0"
        detectScript = (New-RemovedAppDetectionScript -DisplayName $base -OlderThan $older) }
    if ($r.ok) { Write-Log "[OK] $($r.name) added - assign it to the group of the devices $n should go from, then send it." }
    return $r
}
