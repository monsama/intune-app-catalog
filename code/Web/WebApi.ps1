# Intune App Catalog & Deployment
# Copyright (C) 2026 Viktor Ljuca <https://monsama.ch>
# SPDX-License-Identifier: GPL-2.0-or-later

<#
  What the web interface's /api/ routes do. Each takes the request's JSON
  body (already token-checked) and returns a hashtable that is sent back
  as JSON: always "ok", and "error" when it isn't.

  This file has the route table (Invoke-WebApi) and what every page
  shares: reading the catalog, the catalog lock, step jobs and their
  completion, the Activity log. The pages: WebEditor.ps1, WebDeploy.ps1,
  WebSettings.ps1, WebChecks.ps1, WebBatch.ps1, WebBulk.ps1, WebLibrary.ps1, WebTenant.ps1, WebReleases.ps1, WebDelivery.ps1, WebAutomation.ps1, WebSafety.ps1, WebAdd.ps1, WebConvenience.ps1, WebGroups.ps1,
  WebScripts.ps1, WebSetup.ps1; Graph reads go through WebGraph.ps1.
#>

function Global:Get-WebState {
    $cert = Get-CertificateStatusText -Thumbprint $Global:App.GraphCertificateThumbprint
    return @{
        ok          = $true
        version     = $Global:App.AppVersion
        catalogPath = (Get-AppFolder -Kind Catalog)
        settings    = @{
            tenantId   = [string]$Global:App.GraphTenantId
            clientId   = [string]$Global:App.GraphClientId
            thumbprint = [string]$Global:App.GraphCertificateThumbprint
        }
        cert        = @{ text = [string]$cert.Text; level = ([string]$cert.Level) }
        configured  = [bool](Test-GraphCredentialsConfigured -Quiet)
        # Graph answers come from a file (INTUNE_CATALOG_TEST_GRAPH) - the page says so.
        testMode    = [bool]$Global:App.TestGraph
        moduleOk    = [bool](Test-GraphModuleHere)
        # Settings > Automatic checks: what the page runs when it opens.
        startup     = @{ drift = [bool]$Global:App.CheckDriftOnStartup; fullAudit = [bool]$Global:App.RunFullAuditOnStartup }
    }
}

function Global:Get-WebCatalog {
    <#
      The catalog as list rows, read from disk on every call - someone
      else (or git) may change the folder, and a copy kept here would go
      stale.
    #>
    Sync-WebWingetLatest
    $catalog = Read-WebCatalogRecords
    $path = $catalog.Path
    $apps = $catalog.Apps
    $failed = $catalog.Failed
    $rows = New-Object System.Collections.Generic.List[object]
    if (Test-Path -LiteralPath $path) {
        try { Load-LastAuditCache } catch { }
        $index = Get-PackageFolderIndex -Root (Get-AppFolder -Kind Packages)
        $busyApps = Get-WebBusyApps
        # Settings' pattern for the standard groups (2.55.0): which of its own each app has (Remove standard groups).
        # Checked once here, and the names made in a plain loop below (as Get-StandardGroupNames makes them): a function call
        # and a pipeline per app made the list a second slower with 500 apps on Windows PowerShell 5.1.
        $stdPattern = [string]$(if ($Global:App.ReleasePolicy) { $Global:App.ReleasePolicy.StandardGroupName })
        if (-not $stdPattern -or -not (Test-StandardGroupNamePattern $stdPattern)) { $stdPattern = '{app}-{role}' }
        $stdRoles = @(@('requiredFor', 'install', 'device'), @('availableFor', 'available', 'user'), @('uninstallFor', 'uninstall', 'device'))
        # An app's test group (2.59.1: as Get-WebAppTestGroup finds it, the pattern made once here): its name now, or one
        # of its Required groups with the test group's shape (any app name - renamed since, or the pattern changed).
        $testRx = '^' + (([regex]::Escape($stdPattern)).Replace('\{app}', '[a-z0-9-]+').Replace('\{role}', 'test').Replace('\{target}', 'device')) + '$'
        $sentStamps = Read-WebSentStamps
        $pkgSources = Read-WebPackageSources
        # Each app's update group (2.38.113) - Who gets it marks it.
        $olderLinks = @{}; try { $olderLinks = Get-WebOlderGroupLinks } catch { }
        # Which apps each one is a dependency of (2.38.132): such an app needs no groups of its own - Intune installs it with them.
        $depOf = @{}
        foreach ($x in $apps) { if ($x.metadata) { foreach ($dn in @($x.metadata.dependencies)) { if ($dn) { $k = ([string]$dn).ToLowerInvariant(); if (-not $depOf.ContainsKey($k)) { $depOf[$k] = New-Object System.Collections.Generic.List[string] }; $depOf[$k].Add([string]$x.appName) } } } }
        for ($i = 0; $i -lt $apps.Count; $i++) {
            $row = Get-CatalogRow -App $apps[$i] -Index $i -PackageIndex $index
            # winget's newest version: of its own ID, or (an own package, 2.36.0) of the one it watches.
            $wk = [string]$(if ($apps[$i].wingetId) { $apps[$i].wingetId } else { $apps[$i].watchWinget })
            # Newer than what it has: its App version - or, watching winget, the installer already in its folder (2.38.0:
            # one fetched but not yet released was listed again and again).
            $ahead = [string]$(if ($apps[$i].metadata) { $apps[$i].metadata.appVersion })
            if (-not $apps[$i].wingetId -and $apps[$i].watchWinget -and $Global:App.WingetLatest -and $Global:App.WingetLatest[$wk.ToLowerInvariant()]) {
                try { $fi = Get-WebInstallerInfo $apps[$i].appName -SetupFile ([string]$apps[$i].setupFile); if ($fi.version -and (Compare-AppVersionText $ahead $fi.version) -eq 1) { $ahead = [string]$fi.version } } catch { }
            }
            # The pilot release, found once (a plain loop - a pipeline per field is slow for 500 apps on Windows PowerShell).
            $pr = $null; foreach ($r in @($apps[$i].releases)) { if ($r -and $r.state -eq 'pilot') { $pr = $r; break } }
            # Its own standard groups it has (2.55.0) - by Settings' pattern, exactly: { field; name } for each.
            $stdHas = New-Object System.Collections.Generic.List[object]; $stdSlug = $null; $testName = ''
            foreach ($sr in $stdRoles) {
                $sgs = $apps[$i].($sr[0]); if (-not $sgs) { continue }
                if ($null -eq $stdSlug) { $stdSlug = ConvertTo-GroupNameSlug ([string]$apps[$i].appName) }
                $sn = $stdPattern.Replace('{app}', $stdSlug).Replace('{role}', $sr[1]).Replace('{target}', $sr[2])
                foreach ($sg in @($sgs)) { if ([string]$sg -ieq $sn) { $stdHas.Add([ordered]@{ field = $sr[0]; name = $sn }); break } }
            }
            # 2.59.1: what the row lists (its releases, groups, test group) made in plain loops - a pipeline per field and app
            # took seconds for 500 apps on Windows PowerShell 5.1.
            $rolledBack = New-Object System.Collections.Generic.List[string]; $relIds = New-Object System.Collections.Generic.List[string]
            foreach ($r in @($apps[$i].releases)) { if (-not $r) { continue }; if ($r.state -eq 'rolledback') { $rolledBack.Add([string]$r.version) }; if ($r.appId) { $relIds.Add(([string]$r.appId).ToLowerInvariant()) } }
            $prevVersions = if ($relIds.Count) { @(foreach ($r in @(Get-WebPreviousReleases $apps[$i])) { [string]$r.version }) } else { @() }
            $allGroups = New-Object System.Collections.Generic.List[string]; $seenG = @{}
            foreach ($f in 'requiredFor', 'availableFor', 'uninstallFor', 'excludeFor') { foreach ($g in @($apps[$i].$f)) { if ($g) { $gs = [string]$g; if (-not $seenG.ContainsKey($gs)) { $seenG[$gs] = $true; $allGroups.Add($gs) } } } }
            $reqList = @($apps[$i].requiredFor)
            if ($reqList.Count) {
                if ($null -eq $stdSlug) { $stdSlug = ConvertTo-GroupNameSlug ([string]$apps[$i].appName) }
                $tgNow = $stdPattern.Replace('{app}', $stdSlug).Replace('{role}', 'test').Replace('{target}', 'device')
                foreach ($g in $reqList) { $gt = ([string]$g).Trim(); if ($gt -ieq $tgNow) { $testName = $tgNow; break } }
                if (-not $testName) { foreach ($g in $reqList) { $gt = ([string]$g).Trim(); if ($gt -and $gt -match $testRx) { $testName = $gt; break } } }
            }
            $rows.Add([ordered]@{
                name         = [string]$row.AppName
                wingetId     = [string]$row.WingetId
                appId        = [string]$apps[$i].appId
                type         = [string]$row.Type
                # Someone else (another window, another admin) is changing it right now.
                busy         = [string]$busyApps[(Get-SafeFileNameForApp -Name $apps[$i].appName)]
                # What changed in the catalog since it was last sent (settings / groups) - only known once it was sent with 2.26.4 or later.
                unsent       = $(if ($apps[$i].appId) { Get-WebUnsent -App $apps[$i] -Sent $sentStamps } else { '' })
                # What the device shows for a Required install (2.38.109) - '' for an app that isn't Win32 - and whether it is the app's own.
                notif        = (Get-WebAppNotifications $apps[$i]); notifOwn = [bool]([string]$apps[$i].notifications)
                # When its settings, groups and package were last sent from here (2.38.106) - the list's "Sent to Intune".
                sentAt       = $(if ($apps[$i].appId) { $st = $sentStamps[(Get-SafeFileNameForApp -Name $apps[$i].appName)]; if ($st) { [ordered]@{ s = [string]$st.st; g = [string]$st.gt; p = [string]$st.pt } } })
                # A package built since the last upload, from other files than that one (2.38.54) - the next send uploads it.
                # Only once a package was uploaded with its stamp (else every older app would say so); not managed updates
                # (a new package goes through Release new version there).
                # Managed updates (2.38.64): the same, for Replace package - a send doesn't upload it there.
                packageReplace = [bool]($apps[$i].appId -and $apps[$i].managedUpdates -and $apps[$i].packageStamp -and -not (Get-WebAppRelease $apps[$i]) -and $row.PackagePath -and (Test-WebPackageIsNew -Stamp (Get-WebPackageStamp $row.PackagePath) -Sent ([string]$apps[$i].packageStamp) -Record $pkgSources[(Get-SafeFileNameForApp -Name $apps[$i].appName)]))
                packageToSend = [bool]($apps[$i].appId -and -not $apps[$i].managedUpdates -and $apps[$i].packageStamp -and $row.PackagePath -and (Test-WebPackageIsNew -Stamp (Get-WebPackageStamp $row.PackagePath) -Sent ([string]$apps[$i].packageStamp) -Record $pkgSources[(Get-SafeFileNameForApp -Name $apps[$i].appName)]))
                # The App version (what deploys and releases use) - Intune's own reported version apart.
                version      = [string]$(if ($apps[$i].metadata) { $apps[$i].metadata.appVersion })
                intuneVersion = [string]$row.Version
                # Own package without what Deploy needs (it refuses those): the stage says Draft, not Ready.
                hasDetection = [bool]($apps[$i].wingetId -or ($apps[$i].metadata -and $apps[$i].metadata.detectionRule))
                hasInstall   = [bool]($apps[$i].wingetId -or ($apps[$i].metadata -and ([string]$apps[$i].metadata.installCommand).Trim()))
                required     = [int]$row.Required
                available    = [int]$row.Available
                uninstall    = [int]$row.Uninstall
                wingetVersion = [string]$(if ($Global:App.WingetLatest -and $wk) { $Global:App.WingetLatest[$wk.ToLowerInvariant()] })
                # 2.63.0: not for an app with no version that watches winget only to know the newest (TeamViewer fetched from
                # TeamViewer) - nothing to fetch or release; its detection asks for that version instead.
                newerOnWinget = [bool]($Global:App.WingetLatest -and $wk -and ($apps[$i].wingetId -or $ahead) -and (Compare-AppVersionText $ahead ([string]$Global:App.WingetLatest[$wk.ToLowerInvariant()])) -eq 1)
                watchWinget  = [string]$apps[$i].watchWinget
                # A starter set script app whose scripts aren't the ones this version ships (2.38.79): Update scripts.
                starterUpdate = [bool]$(if (-not $apps[$i].wingetId) { $ss = Get-WebStarterScriptState $apps[$i]; $ss -and -not $ss.current })
                starterEdited = $(if (-not $apps[$i].wingetId -and $ss -and -not $ss.current) { $ss.edited } else { $null })
                # 2.80.47: a set-up app's rollout round (0: none) - its page offers Apply again on all PCs.
                rolloutRound = [int]$(if (-not $apps[$i].wingetId -and $apps[$i].metadata -and $apps[$i].metadata.detectionRule -and [string]$apps[$i].metadata.detectionRule.Type -eq 'Script') { Get-RolloutRound ([string]$apps[$i].metadata.detectionRule.Script_Content) } else { 0 })
                # 2.80.50: installs for the signed-in user (not the device) - adding a user to its group says so.
                perUser      = [bool]($apps[$i].metadata -and $apps[$i].metadata.PSObject.Properties.Name -contains 'installContext' -and [string]$apps[$i].metadata.installContext -eq 'User')
                # Windows language and region (2.51.0): its choice - the app's page changes it.
                languagePreset = [string]$(if (-not $apps[$i].wingetId) { Get-WebAppLanguagePreset $apps[$i] })
                languageApp  = [bool]$(if (-not $apps[$i].wingetId) { $ld = Get-WebStarterDefinition $apps[$i]; $ld -and [string]$ld.options -eq 'language' })
                stdAssigned  = @($stdHas.ToArray())
                managed      = [bool]$apps[$i].managedUpdates
                # 2.58.0: winget on the device, or its installer in its package - and how Intune has it now.
                delivery     = $(if ([string]$apps[$i].delivery -eq 'package') { 'package' } else { 'winget' })
                deliverySent = $(if ([string]$apps[$i].deliverySent -eq 'package') { 'package' } else { 'winget' })
                updatesItself = [bool]$(if ($apps[$i].wingetId) { Test-AppUpdatesItself $apps[$i] })
                # Company Portal, Microsoft 365 Apps, Store/other Intune types: nothing to package.
                # 2.38.20: also once it is in Intune (linked) - Company Portal linked without its Store ID showed as "own installer".
                msHint       = [string]$(if (-not $apps[$i].wingetId) { Get-NonPackageAppHint $apps[$i] })
                # Microsoft 365 Apps (2.38.21): its settings, and them in one line.
                office       = $apps[$i].office
                officeText   = [string]$(if ($apps[$i].office) { Get-OfficeSettingsSummary $apps[$i].office })
                previousVersions = @($prevVersions)
                rolledBackVersions = @($rolledBack.ToArray())
                releaseIds   = @($relIds.ToArray())
                retiringSince = [string]$apps[$i].retiringSince
                lobToRetire  = [string]$apps[$i].lobToRetire
                setupFile    = [string]$apps[$i].setupFile
                pilotVersion = [string]$(if ($pr) { $pr.version })
                # Which release ring the pilot release is in (0 = pilot), and how many there are - the next step is the next ring, not everyone.
                pilotRing    = [int]$(if ($pr) { $pr.ring })
                pilotFast    = [bool]$(if ($pr) { $pr.fastTrack })
                hasIcon      = [bool]($apps[$i].icon -and $apps[$i].icon.value)
                iconTag      = $(if ($apps[$i].icon -and $apps[$i].icon.value) { "$($apps[$i].icon.value.Length):$($apps[$i].icon.value.Substring([Math]::Max(0, $apps[$i].icon.value.Length - 12)))" } else { '' })
                groups       = @($allGroups.ToArray())
                # Per role too (2.38.3): Remove groups offers what the selected apps have in each - it found nothing without them.
                # As read (already clean strings): no pipeline per row - the list of 500 apps is timed on Windows PowerShell 5.1.
                requiredFor  = @($apps[$i].requiredFor)
                availableFor = @($apps[$i].availableFor)
                uninstallFor = @($apps[$i].uninstallFor)
                excludeFor   = @($apps[$i].excludeFor)
                # The filter and its update group (2.38.113), for Who gets it's card.
                assignmentFilter = [string]$apps[$i].assignmentFilter; assignmentFilterMode = [string]$apps[$i].assignmentFilterMode
                updGroup     = [string]$(if ($olderLinks -and $olderLinks.ContainsKey([string]$apps[$i].appName)) { $olderLinks[[string]$apps[$i].appName].group })
                status       = [string]$row.Status
                audit        = [string]$row.IntuneAudit
                hasAppId     = [bool]$row.HasAppId
                # Its test group while a test runs (2.40.1) - not one of "its groups" for Make ready, the stage and releases.
                testGroup    = $testName
                neededBy     = @($(if ($depOf.ContainsKey(([string]$apps[$i].appName).ToLowerInvariant())) { $depOf[([string]$apps[$i].appName).ToLowerInvariant()].ToArray() }))
                packageMissing = [bool]$row.PackageMissing
                packageBuilt = [string]$row.PackageBuilt
                packageStale = [bool]$row.PackageStale
                packageChanges = @($row.PackageChanges)
            })
        }
    }
    return @{ ok = $true; path = $path; exists = (Test-Path -LiteralPath $path); apps = $rows.ToArray(); failed = @($failed) }
}

function Global:Start-WebStepJob {
    <#
      Runs one of the app's step scripts (code\EmbeddedScripts) through the
      step runner, with the Graph and
      assignment helpers dot-sourced first - and registers it as a job the
      page polls (/api/job-poll). -ShowWindow for the steps that sign a
      person in (WAM needs a window). -After: what to do with the result
      once it has succeeded (see Complete-WebJob).
    #>
    param([string]$ScriptContent, [string]$Name, [string]$ConfigJson, [string]$ResultPath, [string]$Kind, [switch]$ShowWindow, [hashtable]$After = @{},
        # A step that takes its own parameters (Package.ps1) instead of -ConfigPath; @{} for none.
        [hashtable]$Parameters = $null,
        # Another PowerShell than the default one the steps use (installing the Graph module into each).
        [string]$Exe = '',
        # The apps a step changes in Intune - its success goes into their change history (-After's AppName when not given).
        [string[]]$Apps = @(),
        # The app this step holds (Enter-WebAppBusy) - let go when the step ends, whatever its result.
        [string]$BusyApp = '')
    $tag = [guid]::NewGuid().ToString('N')
    $configPath = Join-Path $env:TEMP ".intunepkg_$($Name)_config_$tag.json"
    # The server version (the container): the app's own folder is read-only - the step files go on the data volume.
    # On a PC (2.38.16): this user's own TEMP, not the app folder - a folder others can write to (one made right under
    # C:\ is) would let them swap the script between writing and running it, and it runs with the Intune certificate.
    $stepDir = Join-Path $env:TEMP 'IntuneAppCatalog-steps'
    if (-not (Test-WebServerMode) -and -not (Test-Path -LiteralPath $stepDir)) { [void](New-Item -ItemType Directory -Path $stepDir -Force) }
    if (Test-WebServerMode) { $stepDir = Join-Path $Global:App.RootPath 'data\run'; if (-not (Test-Path -LiteralPath $stepDir)) { [void](New-Item -ItemType Directory -Path $stepDir -Force) } }
    $scriptPath = Join-Path $stepDir ".intunepkg_embedded_$($Name)_$tag.ps1"
    $helperPath = Join-Path $stepDir ".intunepkg_graphlog_$tag.ps1"
    $logPath = Join-Path $env:TEMP "intunepkg_$tag.log"
    $utf8 = New-Object System.Text.UTF8Encoding($false)
    try {
        if ($ConfigJson) { [System.IO.File]::WriteAllText($configPath, $ConfigJson, $utf8) }
        [System.IO.File]::WriteAllText($scriptPath, $ScriptContent, $utf8)
        [System.IO.File]::WriteAllText($helperPath, ((Get-GraphLogScriptHelpers) + "`n`n" + (Get-AssignmentScriptHelpers) + "`n`n" + (Get-PackagingScriptHelpers)), $utf8)
        [System.IO.File]::WriteAllText($logPath, '')
        $stepParams = if ($null -ne $Parameters) { $Parameters } else { @{ ConfigPath = $configPath } }
        $spec = @{ Script = $scriptPath; Parameters = $stepParams; GraphHelper = $helperPath; LogFile = $logPath }
        $psi = if ($Exe) { New-AppStepStartInfo -Exe $Exe -Spec $spec } else { New-AppStepStartInfo -Spec $spec }
        Set-WindowsPowerShellEnvironment -StartInfo $psi
        $psi.EnvironmentVariables['INTUNEPACKAGER_GRAPH_LOG'] = $(if ($Global:App.DetailedGraphLog) { 'detailed' } else { 'summary' })
        $psi.CreateNoWindow = -not $ShowWindow
        if ($ShowWindow) { $psi.WindowStyle = [System.Diagnostics.ProcessWindowStyle]::Minimized }
        $psi.WorkingDirectory = $Global:App.RootPath
        $proc = [System.Diagnostics.Process]::Start($psi)
    }
    catch {
        Remove-Item -LiteralPath $scriptPath, $helperPath, $logPath, $configPath -Force -ErrorAction SilentlyContinue
        if ($BusyApp) { Exit-WebAppBusy $BusyApp }
        return @{ ok = $false; error = "Couldn't start the step: $($_.Exception.Message)" }
    }
    $Global:App.WebJobs[$tag] = @{
        Process = $proc; Log = $logPath; Result = $ResultPath
        Cleanup = @($scriptPath, $helperPath, $configPath); Mode = $Kind; Step = $Name; Done = $false; After = $After; LastPoll = Get-Date; Started = Get-Date
        HistoryApps = @($(if ($Apps.Count) { $Apps } elseif ($After.AppName -and $After.Kind -in 'deploy', 'deleted', 'release') { [string]$After.AppName }) | Where-Object { $_ })
        HistorySource = [string]$Global:WebChangeSource
        BusyApp = $BusyApp
    }
    # What a send sends, taken now (2.38.42): the "sent" record is made from it when it ends - from the file then, an
    # edit saved while it ran counted as sent and dropped out of Changes to send.
    if ($Name -in 'createapp', 'createstoreapp', 'createofficeapp', 'targetedassign', 'batchassign' -and $Kind -notmatch '^(Release|Promote|Advance|Withdraw|Retire|Finish|Delete|Roll|Assign .+ to pilot$|Give )') {
        try {
            $names = @($Global:App.WebJobs[$tag].HistoryApps)
            $snap = @{}
            foreach ($x in @((Read-WebCatalogRecords).Apps | Where-Object { $names -contains $_.appName })) { $snap[[string]$x.appName] = Get-WebAppSentValues $x }
            $Global:App.WebJobs[$tag].SentSnap = $snap
        }
        catch { }
    }
    Save-WebJobRecord -Id $tag
    return @{ ok = $true; job = $tag }
}

function Global:Invoke-WithCatalogLock {
    <#
      Runs -Action holding the catalog lock. Requests run in parallel
      runspaces, and every change to an app's file is read - change - write:
      without the lock, a deploy saving its App ID while the editor saves
      the same app would lose one of the two changes.
    #>
    param([scriptblock]$Action)
    # A change to the catalog (a name on devices, groups) can change what an app's devices and inventory show.
    $Global:App.AppReadCache = $null
    $lock = $Global:App.CatalogLock
    if ($null -eq $lock) { return (& $Action) }
    $taken = $false; $file = $null
    try {
        $taken = [System.Threading.Monitor]::TryEnter($lock, 30000)
        if (-not $taken) { return @{ ok = $false; error = 'The catalog is busy with another change - try again in a moment.' } }
        # Across processes too: the nightly run, or another PC using the same catalog folder (a share).
        $file = Enter-CatalogFileLock
        if ($file -is [string]) { return @{ ok = $false; error = $file } }
        return (& $Action)
    }
    finally {
        # Again after the change (2.51.2): a read in another request while it ran kept what was before for a minute.
        $Global:App.AppReadCache = $null
        if ($file -and $file -isnot [string]) { Exit-CatalogFileLock $file }
        if ($taken) { [System.Threading.Monitor]::Exit($lock) }
    }
}

function Global:Enter-CatalogFileLock {
    <#
      The catalog folder's lock file (.catalog-write.lock), open with no
      sharing while a change is written - so the nightly run and other PCs
      using the same folder wait their turn. Re-entrant on one thread (a
      change inside a change). Returns the held lock, $null when there's
      nothing to hold (no folder yet, or it can't be written - then the
      in-process lock alone guards), or a string: why it couldn't be had.
    #>
    $tid = [System.Threading.Thread]::CurrentThread.ManagedThreadId
    $held = $Global:App.CatalogFileLock
    if ($held -and $held.Thread -eq $tid) { $held.Depth++; return $held }
    $folder = Get-AppFolder -Kind Catalog
    if (-not (Test-Path -LiteralPath $folder -PathType Container)) { return $null }
    $path = Join-Path $folder '.catalog-write.lock'
    $deadline = (Get-Date).AddSeconds(20)
    while ($true) {
        try {
            $fs = [System.IO.File]::Open($path, [System.IO.FileMode]::OpenOrCreate, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None)
            $note = [Text.Encoding]::UTF8.GetBytes("$env:COMPUTERNAME $env:USERNAME $((Get-Date).ToString('yyyy-MM-dd HH:mm:ss', [Globalization.CultureInfo]::InvariantCulture))")
            $fs.SetLength(0); $fs.Write($note, 0, $note.Length); $fs.Flush()
            $one = @{ Stream = $fs; Thread = $tid; Depth = 1 }
            $Global:App.CatalogFileLock = $one
            return $one
        }
        catch [System.IO.IOException] {
            if ((Get-Date) -gt $deadline) {
                $who = try { [System.IO.File]::ReadAllText($path) } catch { 'another process' }
                return "The catalog is being changed elsewhere ($(if ($who) { $who.Trim() } else { 'another process' })) - try again in a moment."
            }
            Start-Sleep -Milliseconds 250
        }
        catch { return $null }
    }
}

function Global:Exit-CatalogFileLock {
    param($Held)
    if (-not $Held) { return }
    $Held.Depth--
    if ($Held.Depth -gt 0) { return }
    try { $Held.Stream.Dispose() } catch { }
    if ($Global:App.CatalogFileLock -eq $Held) { $Global:App.CatalogFileLock = $null }
}

function Global:Update-WebMsixFamilies {
    <#
      2.80.14: each winget app (not a Store one) looked up in winget's index - its pinned version, else the newest: an
      MSIX/APPX installer's package family kept as msixFamily (its detection asks Windows for the package), cleared when
      it isn't one any more. The names of the apps that changed. -Names: only these.
    #>
    param([string[]]$Names)
    $changed = New-Object System.Collections.Generic.List[string]
    # Only where winget's index can be read (sweep 2.80.14: on Windows, or in test mode, the lookup wrote an error for
    # every app - and the nightly run under Windows PowerShell failed on it).
    if (-not (Test-WingetIndexUsable)) { return @() }
    foreach ($a in @((Read-WebCatalogRecords).Apps | Where-Object { $_.wingetId -and -not (Test-StoreProductId ([string]$_.wingetId)) -and (-not $Names -or $Names -contains $_.appName) })) {
        # Its pinned version is metadata.appVersion (sweep 2.80.14: a record has no appVersion of its own).
        $pin = [string]$(if ($a.metadata -and $a.metadata.PSObject.Properties['appVersion']) { $a.metadata.appVersion })
        $m = try { Get-WingetIndexManifest -Id ([string]$a.wingetId) -Version $pin } catch { $null }
        if (-not $m -and $pin) { $m = try { Get-WingetIndexManifest -Id ([string]$a.wingetId) } catch { $null } }
        if (-not $m) { continue }
        $fam = Get-WingetMsixFamily $m
        if ($fam -ne [string]$a.msixFamily) {
            $f = $fam
            [void](Update-WebCatalogApp -Name ([string]$a.appName) -Change { param($x) $x | Add-Member -NotePropertyName msixFamily -NotePropertyValue $f -Force }.GetNewClosure())
            $changed.Add([string]$a.appName)
        }
    }
    return $changed.ToArray()
}

function Global:Update-WebCatalogApp {
    <#
      Changes one app's saved file: reads it, lets -Change edit the record, writes it back (with a backup) - holding
      the catalog lock (2.38.0; it can be taken again, so a caller holding it already is fine). A long step (an upload
      copied into the packages folder, a call to Intune) then needn't hold it the whole time - only this write does.
    #>
    param([string]$Name, [scriptblock]$Change, $Undo = $null)
    # Tried three times when the catalog is busy (2.38.34): a deploy's or release's new App ID that wasn't saved meant a
    # second app in Intune on the next send.
    for ($try = 1; ; $try++) {
        $r = Invoke-WithCatalogLock { Update-WebCatalogAppHeld -Name $Name -Change $Change -Undo $Undo }.GetNewClosure()
        $busy = $r -is [hashtable] -and $r.ContainsKey('ok') -and -not $r.ok
        if (-not $busy -or $try -ge 3 -or [string]$r.error -notmatch 'busy|lock') { break }
        Start-Sleep -Seconds 2
    }
    if ($r -is [hashtable] -and $r.ContainsKey('ok') -and -not $r.ok) { throw [string]$r.error }
    return $r
}

function Global:Update-WebCatalogAppHeld {
    # Update-WebCatalogApp with the catalog lock held.
    param([string]$Name, [scriptblock]$Change, $Undo = $null)
    $catalog = Read-WebCatalogRecords
    $app = $catalog.Apps | Where-Object { $_.appName -eq $Name } | Select-Object -First 1
    if (-not $app) { throw "'$Name' is no longer in the catalog." }
    & $Change $app
    Write-WebAppFile -App $app -Undo $Undo
    return $app
}

function Global:Get-WebJobRecordFolder { return (Join-Path $env:TEMP 'IntuneAppCatalog-jobs') }

function Global:Save-WebJobRecord {
    <#
      A running step written down (2.38.42) - what to do with its result, where the result goes, which process runs
      it - so a restart of the app or the server (an update of the container) still finishes it: Resume-WebSavedJobs.
      Before, its App ID or release was lost with the server, and a retry created a second app in Intune.
    #>
    param([string]$Id)
    $j = $Global:App.WebJobs[$Id]
    if (-not $j) { return }
    try {
        $dir = Get-WebJobRecordFolder
        if (-not (Test-Path -LiteralPath $dir)) { [void](New-Item -ItemType Directory -Path $dir -Force) }
        $procStart = try { $j.Process.StartTime.ToUniversalTime().Ticks } catch { 0 }
        $rec = [ordered]@{ id = $Id; mode = [string]$j.Mode; step = [string]$j.Step; result = [string]$j.Result; log = [string]$j.Log; cleanup = @($j.Cleanup)
            after = $j.After; historyApps = @($j.HistoryApps); historySource = [string]$j.HistorySource; busyApp = [string]$j.BusyApp
            pid = $(try { $j.Process.Id } catch { 0 }); procStart = $procStart
            # Whose it is: the app that started it finishes it itself while it runs (the nightly run beside the app).
            owner = $PID; ownerStart = $(try { (Get-Process -Id $PID).StartTime.ToUniversalTime().Ticks } catch { 0 }); started = ([datetime]$j.Started).ToString('o') }
        [System.IO.File]::WriteAllText((Join-Path $dir "$Id.json"), (ConvertTo-Json -InputObject $rec -Depth 12 -Compress), (New-Object System.Text.UTF8Encoding($false)))
    }
    catch { Write-Log "[WARN] Couldn't write down the running step $($j.Mode): $($_.Exception.Message)" }
}

function Global:Remove-WebJobRecord {
    param([string]$Id)
    Remove-Item -LiteralPath (Join-Path (Get-WebJobRecordFolder) "$Id.json") -Force -ErrorAction SilentlyContinue
}

function Global:ConvertTo-WebHashtable {
    # The top level of a JSON object as a hashtable (a job's -After read back) - what lies below stays as read.
    param($Object)
    $h = @{}
    if ($Object) { foreach ($p in $Object.PSObject.Properties) { $h[$p.Name] = $p.Value } }
    return $h
}

function Global:Resume-WebSavedJobs {
    <#
      At start: the steps a previous run of the app (or the server) left running. One still running (the same
      process) is followed again; one that ended is finished now as its page would have - App ID saved, release
      recorded, what was sent noted. One whose result is gone is said in the log: check that app (Checks finds an
      app created without its App ID).
    #>
    $dir = Get-WebJobRecordFolder
    if (-not (Test-Path -LiteralPath $dir)) { return }
    # Only the records themselves (<id>.json) - nothing else in the folder is read or removed.
    foreach ($f in @(Get-ChildItem -LiteralPath $dir -Filter '*.json' -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^[0-9a-f]{32}\.json$' })) {
        $rec = $null
        try { $rec = Get-Content -LiteralPath $f.FullName -Raw -Encoding UTF8 | ConvertFrom-Json } catch { }
        if (-not $rec -or -not ([string]$rec.id -match '^[0-9a-f]{32}$') -or $Global:App.WebJobs.ContainsKey([string]$rec.id)) { Remove-Item -LiteralPath $f.FullName -Force -ErrorAction SilentlyContinue; continue }
        # The files it names only where steps write them (2.38.61): a record isn't trusted to point anywhere else -
        # its log is written to and its leftovers removed below.
        # 2.38.66: not the whole app folder (a record could name the catalog) - only where steps write, and only their files.
        $roots = @(@($env:TEMP, [System.IO.Path]::GetTempPath(), (Join-Path $env:TEMP 'IntuneAppCatalog-steps'), (Join-Path (Join-Path $Global:App.RootPath 'data') 'run')) | Where-Object { $_ } | ForEach-Object { [System.IO.Path]::GetFullPath([string]$_).TrimEnd('\', '/') + [System.IO.Path]::DirectorySeparatorChar })
        $named = @(@([string]$rec.log, [string]$rec.result) + @($rec.cleanup) | Where-Object { $_ } | ForEach-Object { [string]$_ })
        $outside = @($named | Where-Object { $n = $_; try { $full = [System.IO.Path]::GetFullPath($n) } catch { $full = '' }
                -not $full -or ($full -split '[\\/]')[-1] -notmatch '^\.?intunepkg_' -or -not @($roots | Where-Object { $d = [System.IO.Path]::GetDirectoryName($full) + [System.IO.Path]::DirectorySeparatorChar; $d.Equals($_, [StringComparison]::OrdinalIgnoreCase) }).Count })
        if ($outside.Count) { Write-Log "[WARN] A step record names files outside the app's folders - not used: $($f.Name)"; Remove-Item -LiteralPath $f.FullName -Force -ErrorAction SilentlyContinue; continue }
        # Still owned by a running app (the nightly run, a second window): left to it.
        $ownerAlive = $false
        if ([int]$rec.owner -gt 0 -and [int]$rec.owner -ne $PID) { try { $ownerAlive = ((Get-Process -Id ([int]$rec.owner) -ErrorAction Stop).StartTime.ToUniversalTime().Ticks -eq [int64]$rec.ownerStart) } catch { } }
        if ($ownerAlive) { continue }
        $proc = $null
        if ([int]$rec.pid -gt 0) {
            try { $p = [System.Diagnostics.Process]::GetProcessById([int]$rec.pid); if ($p.StartTime.ToUniversalTime().Ticks -eq [int64]$rec.procStart) { $proc = $p } } catch { }
        }
        $resultThere = [string]$rec.result -and (Test-Path -LiteralPath ([string]$rec.result))
        if (-not $proc -and -not $resultThere) {
            Write-Log "[WARN] $($rec.mode) was running when the app last stopped, and its result is gone - check $(if (@($rec.historyApps).Count) { @($rec.historyApps) -join ', ' } else { 'the app' }) in Intune (Checks finds an app created without its App ID)."
            $left = @(@($rec.cleanup) + @([string]$rec.log) | Where-Object { $_ })
            if ($left.Count) { Remove-Item -LiteralPath $left -Force -ErrorAction SilentlyContinue }
            Remove-Item -LiteralPath $f.FullName -Force -ErrorAction SilentlyContinue
            continue
        }
        # Ended: a stand-in that has exited (its result file says how it went). Still running: that process.
        if (-not $proc) { $proc = [pscustomobject]@{ HasExited = $true; ExitCode = 0; Id = 0 } }
        if (-not (Test-Path -LiteralPath ([string]$rec.log))) { try { [System.IO.File]::WriteAllText([string]$rec.log, '') } catch { } }
        # The app it held is held again until it is finished - the next step of a flow shares it.
        if ($rec.busyApp) { [void](Enter-WebAppBusy -Name ([string]$rec.busyApp) -What ([string]$rec.mode)) }
        $Global:App.WebJobs[[string]$rec.id] = @{
            Process = $proc; Log = [string]$rec.log; Result = [string]$rec.result; Cleanup = @($rec.cleanup); Mode = [string]$rec.mode; Step = [string]$rec.step
            Done = $false; After = (ConvertTo-WebHashtable $rec.after); LastPoll = (Get-Date).AddHours(-1); Started = $(try { [datetime]$rec.started } catch { Get-Date })
            HistoryApps = @($rec.historyApps); HistorySource = [string]$rec.historySource; BusyApp = [string]$rec.busyApp
        }
        Write-Log "[INFO] Picked up $($rec.mode), left $(if ($proc.HasExited) { 'finished' } else { 'running' }) by the last run of the app - it is finished here."
    }
}

function Global:Get-WebRunningJobs {
    # Steps the server knows about that haven't been completed yet, oldest first - for a page opened while they run.
    $list = foreach ($id in @($Global:App.WebJobs.Keys)) {
        $j = $Global:App.WebJobs[$id]
        if ($j) { [ordered]@{ job = $id; kind = [string]$j.Mode; started = $(if ($j.Started) { ([datetime]$j.Started).ToString('o') } else { '' }) } }
    }
    return @{ ok = $true; jobs = @($list | Sort-Object { $_.started }) }
}

function Global:Complete-WebOrphanJobs {
    <#
      Steps that ended while no page was polling them (the page was
      reloaded or closed): completed here after -GraceSeconds, so a
      deploy's App ID still reaches the catalog. Called from the server's
      main loop.
    #>
    param([int]$GraceSeconds = 120)
    foreach ($id in @($Global:App.WebJobs.Keys)) {
        $job = $Global:App.WebJobs[$id]
        if (-not $job -or -not $job.Process.HasExited) { continue }
        if (((Get-Date) - [datetime]$job.LastPoll).TotalSeconds -lt $GraceSeconds) { continue }
        try {
            $r = Get-WebJobPoll ([pscustomobject]@{ job = $id; offset = [int64]::MaxValue })
            if ($r.after -and $r.after.pushGroups) { Write-Log "[WARN] $($job.Mode): finished while the page wasn't watching, so its groups weren't pushed - use Send groups." }
        }
        catch { Write-Log "[WARN] Couldn't finish $($job.Mode): $($_.Exception.Message)" }
    }
}

function Global:Complete-WebJobsAtExit {
    <#
      When the app stops while steps are running: waits for each (Ctrl+C
      stops waiting) and completes it like the page's last poll does -
      App ID saved, groups renamed, results read. What the page would have
      started next (pushing groups after a deploy) is logged instead.
    #>
    param([int]$TimeoutMinutes = 60,
        # The nightly run: a step still running at the deadline is stopped (and its files removed), not left behind.
        [switch]$StopUnfinished)
    $ids = @($Global:App.WebJobs.Keys)
    if ($ids.Count -eq 0) { return }
    Write-Host "  Waiting for $(Format-Count ($ids.Count) 'running step') to finish before stopping (Ctrl+C stops without waiting)..." -ForegroundColor Yellow
    $deadline = (Get-Date).AddMinutes($TimeoutMinutes)
    foreach ($id in $ids) {
        $job = $Global:App.WebJobs[$id]
        if (-not $job) { continue }
        while (-not $job.Process.HasExited -and (Get-Date) -lt $deadline) { Start-Sleep -Milliseconds 500 }
        if (-not $job.Process.HasExited) {
            if ($StopUnfinished) {
                try { $job.Process.Kill() } catch { }
                Remove-Item -LiteralPath (@($job.Cleanup) + $job.Log + @($job.Result | Where-Object { $_ })) -Force -ErrorAction SilentlyContinue
                if ($job.BusyApp) { Exit-WebAppBusy $job.BusyApp }
                Remove-WebJobRecord -Id $id
                Write-Log "[WARN] Stopped, still running at the end of the run: $($job.Mode) - check that app in Intune."
            }
            else { Write-Log "[WARN] Stopped without waiting for: $($job.Mode)." }
            continue
        }
        # Past the end of the log: nothing left to read, so this poll completes it.
        $r = Get-WebJobPoll ([pscustomobject]@{ job = $id; offset = [int64]::MaxValue })
        if ($r.after -and $r.after.pushGroups) { Write-Log "[WARN] $($job.Mode): the app window was closed, so its groups weren't pushed - use Send groups." }
        Write-Host "  Finished: $($job.Mode)" -ForegroundColor DarkGray
    }
}

function Global:Clear-WebIntuneCaches {
    <#
      2.80.16: what was read from Intune, forgotten in one place - each step cleared its own cache (and missed the
      others). The apps in Intune, Home's Intune part and the app pages' reads; -All (another tenant or app
      registration) also the inventory, the devices' apps and failed rows, the groups and install states.
    #>
    param([switch]$All)
    $Global:App.IntuneAppsCache = $null; $Global:App.HomeIntuneCache = $null; $Global:App.AppReadCache = $null
    if ($All) {
        # Emptied, not taken away (sweep 2.80.16): a read running meanwhile writes into them afterwards.
        foreach ($k in 'InventoryCache', 'DeviceInvCache', 'HomeFailCache', 'InstalledCache', 'OlderReadCache', 'ParentRowsCache') { $c = $Global:App.$k; if ($c -is [hashtable]) { $c.Clear() } }
        $Global:App.EntraGroupsCache = $null; $Global:App.LastInstallOverview = $null; Clear-WebSoftwareCache
    }
}

function Global:Complete-WebJob {
    <#
      After a step succeeded: what follows on from it.
      Deploy - the App ID (and the defaults it was deployed with, for an app
      that had none) saved to the catalog, and whether groups should follow.
    #>
    param([hashtable]$After, $Result, [string]$LogPath)
    # A deploy or a delete changes which apps the tenant has - the Apps list reads them again.
    # Any finished step can change what Home's Intune part says (a release, a promote, a deploy) - and which apps the
    # tenant has (a deploy, a delete): read again (2.80.16: one place).
    Clear-WebIntuneCaches
    switch ($After.Kind) {
        'grouprename' { return (Complete-WebGroupRename -After $After) }
        # Looked for again: winget is asked through the module from now on.
        'wingetmodule' { $Global:App.WingetClientModule = $null; return @{ ok = $true; module = [bool](Test-WingetClientModule) } }
        'groupsaved' { return (Complete-WebGroupSaved -After $After -Result $Result) }
        'retire' { return (Complete-WebRetire -After $After) }
        'pilotassigned' {
            $id = [string]$After.AppId
            [void](Update-WebCatalogApp -Name $After.AppName -Change { param($app) foreach ($r in @($app.releases)) { if ($r -and [string]$r.appId -eq $id) { $r.unassigned = $false } } }.GetNewClosure())
            return @{ ok = $true }
        }
        'retired' { Clear-WebIntuneCaches; return (Complete-WebRetireFinish -Name ([string]$After.AppName)) }
        'checkdetails' { return (Complete-WebCheckDetails -After $After -Result $Result) }
        'checkassign' { return (Complete-WebCheckAssign -After $After -Result $Result) }
        'addtocatalog' { return (Complete-WebAddFromIntune -After $After -Result $Result) }
        'deleted' {
            $n = $After.AppName
            [void](Update-WebCatalogApp -Name $n -Change { param($a) $a.appId = ''; $a.intuneAppType = ''; $a.intuneAppVersion = '' })
            Write-Log "[OK] Deleted $n from Intune; its App ID is cleared in the catalog."
            return @{ ok = $true }
        }
        'pull' { return (Complete-WebPull -Result $Result) }
        'package' {
            # Package.ps1 ends with a summary ("Failed: N") but no exit code for
            # a single app failing - read it from the log.
            $text = ''
            try { $text = Get-Content -LiteralPath $LogPath -Raw -Encoding UTF8 } catch { }
            $failed = if ($text -match '(?m)Failed:\s*(\d+)') { [int]$Matches[1] } else { 0 }
            # What each new package was built from (2.38.54): a rebuild of the same files isn't a new package to send.
            try { Update-WebPackageSources -Names @($After.Names) } catch { Write-Log "[WARN] Couldn't note what the packages were built from: $($_.Exception.Message)" }
            Write-Log "$(if ($failed) { '[WARN]' } else { '[OK]' }) Packaging finished$(if ($failed) { " - $failed failed, see the log" })."
            return @{ ok = $true; failed = $failed }
        }
        'release' {
            $r = Complete-WebRelease -After $After -Result $Result
            # What follows (2.38.42) is started here, not by the page: the pilot assignment - or, with no pilot groups,
            # the app's groups and the old release's taken off - so a reload doesn't leave a pilot assigned to nobody.
            if ($r.ok -and $After.Flow) {
                $steps = @(Get-WebReleaseFlowSteps ([string]$After.Flow))
                $cur = (Read-WebCatalogRecords).Apps | Where-Object { $_.appName -eq [string]$After.AppName } | Select-Object -First 1
                $next = Start-WebReleaseAssign @{ name = [string]$After.AppName; step = $steps[0]; flow = [string]$After.Flow; then = @($steps | Select-Object -Skip 1); expectAppId = [string]$(if ($cur) { $cur.appId }); shared = $true }
                if ($next.ok) { $r.nextJob = [string]$next.job; $r.nextStep = [string]$steps[0]; $r.assignPilot = $false }
                else { $r.nextError = [string]$next.error; Write-Log "[WARN] $($After.AppName) $($After.Version) is in Intune, but its next step couldn't start: $($next.error)" }
            }
            return $r
        }
        'flow' { return (Complete-WebReleaseFlow -After $After) }
        'wingetpkg' { return (Complete-WebDeliveryBuild -After $After) }
        'deploy' {
            $newId = [string]$Result.appId
            $defaults = $After.Defaults
            # The app is in Intune now: if its App ID can't be saved, the log keeps it (2.38.34) - Checks then offers it
            # ("In Intune, App ID not set") instead of a second app being sent.
            try {
            [void](Update-WebCatalogApp -Name $After.AppName -Change {
                param($app)
                if ($newId) { $app.appId = $newId }
                $app.intuneAppType = $(if ($After.Office) { 'Microsoft 365 Apps (Windows 10 and later)' } elseif ($After.Store) { 'Microsoft Store app (new)' } else { 'Windows app (Win32)' })
                # It replaced an MSI line-of-business app: that one stays in Intune until it is retired (asked for, not done here).
                if ($After.ReplacesLobAppId -and $newId) { $app.lobToRetire = ([string]$After.ReplacesLobAppId).ToLowerInvariant() }
                if (-not $app.metadata -and $defaults) {
                    # An update with the defaults kept Intune's Featured flag and supersedence (sent as $null) - so they are
                    # stored as not recorded (2.38.42), not as the defaults' off / none that a later send would then set.
                    if ($After.WasUpdate) { $defaults = $defaults.PSObject.Copy(); $defaults.isFeatured = $null; $defaults.supersedes = $null }
                    $app.metadata = $defaults
                }
                if ($After.PackageStamp) { $app.packageStamp = [string]$After.PackageStamp }
                # How Intune delivers it now (2.58.0): as a package, or with winget.
                if ($After.Delivery) { Set-WebAppField -App $app -Name 'deliverySent' -Value $(if ([string]$After.Delivery -eq 'package') { 'package' } else { '' }) }
                # ...and which version its package in Intune holds (a raise in place sends the next one up).
                if ($After.DeliveryVersion) { Set-WebAppField -App $app -Name 'deliveryVersion' -Value ([string]$After.DeliveryVersion) }
                elseif ([string]$After.Delivery -eq 'winget') { Set-WebAppField -App $app -Name 'deliveryVersion' -Value '' }
                # The package went up with it (2.38.106) - when, for the Apps list.
                if ($After.Uploaded -and -not $After.Office -and -not $After.Store) { try { Set-WebSentTime -Name ([string]$After.AppName) -Part p } catch { } }
                # What the uploaded package was built from (2.38.54) - a rebuild of the same files isn't new.
                if ($After.PackageSource) { try { $ps = Read-WebPackageSources; $pk = Get-SafeFileNameForApp -Name ([string]$After.AppName); if ($ps.ContainsKey($pk)) { $ps[$pk].sent = [string]$After.PackageSource; Save-WebPackageSources $ps } } catch { Write-Log "[WARN] Couldn't note the uploaded package: $($_.Exception.Message)" } }
                # A managed app is sent pinned (its commands, detection and return codes written for its version, as they
                # are today) - the file takes that form too (2.38.38), or Checks compared the old form with Intune for good.
                if ($app.managedUpdates -and $app.wingetId -and $app.metadata) { [void](Set-ManagedAppPin $app) }
                # The emptied fields this send carried went to Intune as empty (2.38.34) - only those: one emptied while it ran
                # still waits, and a Store app's Owner or Notes (its type has none to send) stays a difference to see.
                $sentCleared = @($After.SentCleared)
                if ($app.metadata -and $app.metadata.PSObject.Properties['clearedFields']) { $app.metadata.clearedFields = @(@($app.metadata.clearedFields) | Where-Object { $sentCleared -notcontains $_ }) }
            }.GetNewClosure())
            }
            catch {
                if ($newId) { Write-Log "[FAILED] $($After.AppName) was created in Intune as $newId, but the catalog couldn't be saved: $($_.Exception.Message). Run Checks and use 'Set App ID'." }
                throw
            }
            Write-Log "[OK] Deployed $($After.AppName)$(if ($newId) { " (App ID $newId)" }) - saved to the catalog."
            if ($After.ReplacesLobAppId -and $newId) {
                Add-WebHistoryEntry -App $After.AppName -Kind 'intune' -Text "Created as a Win32 app ($newId) - it replaces the MSI line-of-business app $($After.ReplacesLobAppId), still in Intune until it is retired"
                Write-Log "[INFO] $($After.AppName): the MSI line-of-business app it replaces ($($After.ReplacesLobAppId)) is still in Intune - retire it from the app's side panel once the Win32 app has its groups."
            }
            $catalog = Read-WebCatalogRecords
            $app = $catalog.Apps | Where-Object { $_.appName -eq $After.AppName } | Select-Object -First 1
            $hasGroups = $app -and (@($app.requiredFor).Count + @($app.availableFor).Count + @($app.uninstallFor).Count) -gt 0
            # Send to Intune says whether the groups go too; otherwise Settings' automatic pushes decide.
            $wanted = if ($null -ne $After.SendGroups) { [bool]$After.SendGroups } elseif ($After.WasUpdate) { [bool]$Global:App.PushGroupsOnUpdate } else { [bool]$Global:App.PushGroupsOnCreate }
            return @{ ok = $true; pushGroups = [bool]($hasGroups -and $wanted -and $app.appId) }
        }
        default { return @{ ok = $true } }
    }
}

function Global:Get-WebJobPoll {
    # New output since -offset, and the result once the step has ended.
    param($Data)
    $id = [string]$Data.job
    if (-not $id -or -not $Global:App.WebJobs.ContainsKey($id)) {
        # Finished by another page's poll (a second tab, another admin following it - 2.38.42): its result and what
        # came after are kept for a few minutes, so the page that started it still learns how it ended.
        if ($id -and $Global:App.WebJobsDone -and $Global:App.WebJobsDone.ContainsKey($id)) { $d = $Global:App.WebJobsDone[$id]; return @{ ok = $true; text = ''; offset = [int64]$Data.offset; done = $true; result = $d.Result; after = $d.After } }
        return @{ ok = $false; error = 'No such job.' }
    }
    $job = $Global:App.WebJobs[$id]
    $job.LastPoll = Get-Date
    $offset = [int64]$Data.offset
    $exited = $job.Process.HasExited
    $text = ''
    try {
        $fs = [System.IO.File]::Open($job.Log, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
        try {
            # Whole lines only while the step runs: the secret filter
            # (Protect-LogText) must see a token or signature in one piece,
            # never split across two polls. The rest waits for the next poll.
            $from = [Math]::Min($offset, $fs.Length)
            [void]$fs.Seek($from, [System.IO.SeekOrigin]::Begin)
            $bytes = New-Object byte[] ([int]($fs.Length - $from))
            $read = 0
            while ($read -lt $bytes.Length) { $n = $fs.Read($bytes, $read, $bytes.Length - $read); if ($n -le 0) { break }; $read += $n }
            $start = if ($from -eq 0 -and $read -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) { 3 } else { 0 }
            $end = $read
            if (-not $exited) {
                $nl = if ($read -gt 0) { [Array]::LastIndexOf($bytes, [byte]10) } else { -1 }
                $end = if ($nl -ge $start) { $nl + 1 } else { $start }
            }
            $text = [System.Text.Encoding]::UTF8.GetString($bytes, $start, [Math]::Max(0, $end - $start))
            $offset = $from + $end
        }
        finally { $fs.Dispose() }
    }
    catch { }
    $response = [ordered]@{ ok = $true; text = (Protect-LogText $text); offset = $offset; done = $false }
    if ($exited) {
        $response.done = $true
        $response.exitCode = $(try { $job.Process.ExitCode } catch { $null })
        $response.result = $null
        if ($job.Result -and (Test-Path -LiteralPath $job.Result)) {
            try { $response.result = Get-Content -LiteralPath $job.Result -Raw -Encoding UTF8 | ConvertFrom-Json } catch { }
        }
        elseif (-not $job.Result) {
            # A step without a result file (Package.ps1) - its exit code says it.
            $code = $response.exitCode
            $response.result = [pscustomobject]@{ success = ($code -eq 0); error = $(if ($code -ne 0) { "Exit code $code - see the log." } else { '' }) }
        }
        # Cleaned up only once the page has read everything (an empty read
        # after the exit); until then the log stays for the next poll.
        if (-not $text) {
            # Under the catalog lock: the completion writes app files, and two
            # polls arriving together must not complete the same job twice.
            $after = Invoke-WithCatalogLock {
                if (-not $Global:App.WebJobs.ContainsKey($id)) { return @{ finished = $false } }
                [void]$Global:App.WebJobs.Remove($id)
                $done = $null
                if ($response.result -and $response.result.success -and $job.After -and $job.After.Count) {
                    try { $done = Complete-WebJob -After $job.After -Result $response.result -LogPath $job.Log }
                    catch { $done = @{ ok = $false; error = $_.Exception.Message }; Write-Log "[WARN] $($_.Exception.Message)" }
                }
                # A flow's 'retire' that failed still completes the flow (2.38.42) - the new release has the groups already.
                elseif ($job.After -and [string]$job.After.Kind -eq 'flow' -and [string]$job.After.Step -eq 'retire') {
                    try { $done = Complete-WebReleaseFlow -After $job.After -Failed -FailedError ([string]$(if ($response.result) { $response.result.error } else { 'it did not finish' })) }
                    catch { $done = @{ ok = $false; error = $_.Exception.Message }; Write-Log "[WARN] $($_.Exception.Message)" }
                }
                # What was just sent becomes the "sent" fingerprint (settings, or groups) - a later catalog change shows as Changes to send.
                if ($response.result -and $response.result.success -and [string]$job.Mode -notmatch '^(Release|Promote|Advance|Withdraw|Retire|Finish|Delete|Roll|Assign .+ to pilot$|Give )') {
                    $part = switch ([string]$job.Step) { 'createapp' { 's' } 'createstoreapp' { 's' } 'createofficeapp' { 's' } 'targetedassign' { 'g' } 'batchassign' { 'g' } default { '' } }
                    # Its dependencies or supersedence weren't set (sweep 2.79.0): the settings aren't what Intune has.
                    if ($part -eq 's' -and $response.result.PSObject.Properties['relationsFailed'] -and $response.result.relationsFailed) { $part = ''; Write-Log "[WARN] $(@($job.HistoryApps) -join ', '): sent, but its dependencies or supersedence weren't set - it stays under Changes to send." }
                    if ($part) { try { Set-WebSentStamp -Names @($job.HistoryApps) -Part $part -Snapshots $job.SentSnap } catch { Write-Log "[WARN] Couldn't note what was sent: $($_.Exception.Message)" } }
                }
                # Send assignments' comparison found nothing to change for an app (2.48.5): Intune has what the catalog says, so
                # that is what was sent - "Changes to send" left over (a group renamed before 2.48.5, a send whose note was
                # lost) goes away without sending anything.
                if ($response.result -and $response.result.success -and [string]$job.Step -eq 'batchassign' -and [string]$job.Mode -like 'Push groups (Preview*') {
                    try {
                        $same = @(@($response.result.data) | Where-Object { $_ -and [string]$_.AppName -and -not @($_.ToAdd).Count -and -not @($_.ToRemove).Count -and -not @($_.Settings).Count -and -not @($_.Unresolved).Count } | ForEach-Object { [string]$_.AppName })
                        # Only apps still as they were compared - same Intune app, same groups (sweep 2.49.0).
                        $snapP = $job.PreviewSnap; $nowApps = @((Read-WebCatalogRecords).Apps)
                        $same = @($same | Where-Object { $n = $_; $was = if ($snapP) { $snapP[$n] } else { $null }; $now = $nowApps | Where-Object { $_.appName -eq $n } | Select-Object -First 1
                            $was -and $now -and [string]$now.appId -eq $was.appId -and (ConvertTo-Json -InputObject (Get-WebAppSentValues $now).g -Compress -Depth 4) -eq $was.g })
                        if ($same.Count) { Set-WebSentStamp -Names $same -Part 'g' }
                    }
                    catch { Write-Log "[WARN] Couldn't note what Intune has: $($_.Exception.Message)" }
                }
                if ($response.result -and $response.result.success) {
                    foreach ($n in @($job.HistoryApps)) { Add-WebHistoryEntry -App $n -Kind 'intune' -Text ([string]$job.Mode) -Source $(if ($job.HistorySource) { [string]$job.HistorySource } else { 'This app' }) }
                }
                return @{ finished = $true; after = $done }
            }
            # The catalog lock couldn't be had (Invoke-WithCatalogLock gave up): not finished yet - the next poll tries again.
            if ($after -and $after.ok -eq $false -and $null -eq $after.finished) { $response.done = $false }
            if ($after.finished) {
                Remove-WebJobRecord -Id $id
                if ($job.BusyApp) { Exit-WebAppBusy $job.BusyApp }
                Complete-WebSyncAfterFlow $after.after
                if ($null -ne $after.after) { $response.after = $after.after }
                if (-not $Global:App.WebJobsDone) { $Global:App.WebJobsDone = [hashtable]::Synchronized(@{}) }
                foreach ($k in @($Global:App.WebJobsDone.Keys)) { if (((Get-Date) - $Global:App.WebJobsDone[$k].At).TotalMinutes -gt 10) { $Global:App.WebJobsDone.Remove($k) } }
                $Global:App.WebJobsDone[$id] = @{ Result = $response.result; After = $response.after; At = (Get-Date) }
                Remove-Item -LiteralPath (@($job.Cleanup) + $job.Log + @($job.Result | Where-Object { $_ })) -Force -ErrorAction SilentlyContinue
                Write-Log "$(if ($response.result -and $response.result.success) { '[OK]' } else { '[WARN]' }) Finished: $($job.Mode)."
            }
        }
    }
    return $response
}

function Global:Open-WebUrl {
    # A web page: in the browser of this PC - or, the server version, in the admin's (the page opens it).
    param([string]$Url)
    if (Test-WebServerMode) { return @{ ok = $true; url = $Url } }
    Start-Process $Url
    return @{ ok = $true }
}

function Global:Open-WebFolder {
    <#
      Shows a folder in Explorer, in front. Started by this server - a
      background process - Explorer's window would otherwise open behind the
      app window (Windows doesn't let a background process take the
      foreground), and the button looks like it did nothing. A window already
      showing the folder is reused. Returns @{ ok; error }.
    #>
    param([string]$Path)
    if (Test-WebServerMode) { return @{ ok = $false; error = "That folder is on the server (the data volume): $Path" } }
    if (-not $Path -or -not (Test-Path -LiteralPath $Path -PathType Container)) { return @{ ok = $false; error = "The folder doesn't exist: $Path" } }
    $full = (Resolve-Path -LiteralPath $Path).ProviderPath.TrimEnd('\')
    if (-not ($IsWindows -or $PSVersionTable.PSEdition -eq 'Desktop')) { return @{ ok = $false; error = "Opening folders needs Windows Explorer. The folder is $full" } }
    try {
        if (-not ('Iac.Foreground' -as [type])) {
            Add-Type -Namespace 'Iac' -Name 'Foreground' -MemberDefinition @'
[DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hWnd);
[DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
[DllImport("user32.dll")] public static extern bool IsIconic(IntPtr hWnd);
[DllImport("user32.dll")] public static extern void keybd_event(byte bVk, byte bScan, uint dwFlags, UIntPtr dwExtraInfo);
'@
        }
        $shell = New-Object -ComObject Shell.Application
        $find = {
            foreach ($w in @($shell.Windows())) {
                try { if ($w.Document -and $w.Document.Folder -and ([string]$w.Document.Folder.Self.Path).TrimEnd('\') -ieq $full) { return $w } } catch { }
            }
            return $null
        }
        $window = & $find
        if (-not $window) {
            Start-Process -FilePath 'explorer.exe' -ArgumentList "`"$full`""
            for ($i = 0; $i -lt 30 -and -not $window; $i++) { Start-Sleep -Milliseconds 100; $window = & $find }
        }
        if ($window) {
            $hwnd = [IntPtr]([int64]$window.HWND)
            if ([Iac.Foreground]::IsIconic($hwnd)) { [void][Iac.Foreground]::ShowWindow($hwnd, 9) }   # SW_RESTORE
            # A key press (Alt, down and up) is what lets a background process hand the foreground over.
            [Iac.Foreground]::keybd_event(0x12, 0, 0, [UIntPtr]::Zero); [Iac.Foreground]::keybd_event(0x12, 0, 2, [UIntPtr]::Zero)
            [void][Iac.Foreground]::SetForegroundWindow($hwnd)
        }
        return @{ ok = $true; path = $full }
    }
    catch {
        # Explorer can still open it the plain way, even if bringing it forward failed.
        try { Start-Process -FilePath 'explorer.exe' -ArgumentList "`"$full`""; return @{ ok = $true; path = $full } }
        catch { return @{ ok = $false; error = "Couldn't open $full`: $($_.Exception.Message)" } }
    }
}

function Global:Open-WebTarget {
    <#
      Opens something outside the browser window: Entra's API permissions
      page, the catalog, scripts or certificates folder, Entra. A
      fixed list - nothing from the request is started as given.
    #>
    param($Data)
    switch ([string]$Data.target) {
        'entra-permissions' {
            $url = Get-WebEntraPermissionsUrl -ClientId ([string]$Data.clientId)
            if (-not $url) { return @{ ok = $false; error = 'Fill in the Client (Application) ID first.' } }
            return (Open-WebUrl $url)
        }
        'catalog-folder' { return (Open-WebFolder (Get-AppFolder -Kind Catalog -Create)) }
        'logs-folder' { return (Open-WebFolder (Get-AppFolder -Kind Logs -Create)) }
        'reports-folder' { $rd = Join-Path (Get-AppFolder -Kind Logs -Create) 'reports'; if (-not (Test-Path -LiteralPath $rd)) { [void](New-Item -ItemType Directory -Path $rd -Force) }; return (Open-WebFolder $rd) }
        'entra-home' { return (Open-WebUrl 'https://entra.microsoft.com/#view/Microsoft_AAD_RegisteredApps/ApplicationsListBlade/quickStartType~/null/sourceType/Microsoft_AAD_IAM') }
        'coffee' { return (Open-WebUrl 'https://buymeacoffee.com/monsama') }
        'intune-app' {
            # The app's page in the Intune admin center - by its App ID from the catalog (a GUID, nothing else is opened).
            $a = (Read-WebCatalogRecords).Apps | Where-Object { $_.appName -eq [string]$Data.name } | Select-Object -First 1
            $id = [string]$(if ($a) { $a.appId })
            if ($id -notmatch '^[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}$') { return @{ ok = $false; error = 'This app has no Intune App ID yet - Send to Intune creates it.' } }
            return (Open-WebUrl "https://intune.microsoft.com/#view/Microsoft_Intune_Apps/SettingsMenu/~/0/appId/$id")
        }
        'release' { $repo = [string]$Global:App.ReleaseRepo; if ($repo -notmatch '^[A-Za-z0-9-]+/[A-Za-z0-9._-]+$') { return @{ ok = $false; error = 'No release repository set.' } }; return (Open-WebUrl "https://github.com/$repo/releases/latest") }
        # Settings > About (2.38.34): the project's pages - a fixed list, only the repository comes from the app's own settings.
        { $_ -in 'repo', 'changelog', 'license', 'issues', 'security' } {
            $repo = [string]$Global:App.ReleaseRepo; if ($repo -notmatch '^[A-Za-z0-9-]+/[A-Za-z0-9._-]+$') { return @{ ok = $false; error = 'No release repository set.' } }
            $tail = @{ repo = ''; changelog = '/blob/main/CHANGELOG.md'; license = '/blob/main/LICENSE'; issues = '/issues'; security = '/blob/main/SECURITY.md' }[[string]$Data.target]
            # 2.80.14: What's new after an update - straight to that version's section (GitHub's anchor: its digits).
            if ([string]$Data.target -eq 'changelog' -and [string]$Data.version -match '^\d+(\.\d+){1,3}$') { $tail += '#' + ([string]$Data.version -replace '\D', '') }
            return (Open-WebUrl "https://github.com/$repo$tail")
        }
        'scripts-folder' { return (Open-WebFolder (Get-AppFolder -Kind Scripts -Create)) }
        'package-folder' {
            $a = (Read-WebCatalogRecords).Apps | Where-Object { $_.appName -eq [string]$Data.name } | Select-Object -First 1
            if (-not $a) { return @{ ok = $false; error = 'No such app.' } }
            $pf = Join-Path (Get-AppFolder -Kind Packages -Create) (Get-SafeFileNameForApp -Name $a.appName)
            if (-not (Test-Path -LiteralPath $pf)) { return @{ ok = $false; error = "$pf doesn't exist." } }
            return (Open-WebFolder $pf)
        }
        'certificates-folder' {
            $folder = Join-Path $Global:App.RootPath 'data\certificates'
            if (-not (Test-Path -LiteralPath $folder)) { [void](New-Item -ItemType Directory -Path $folder -Force) }
            return (Open-WebFolder $folder)
        }
        default { return @{ ok = $false; error = 'Unknown target.' } }
    }
    return @{ ok = $true }
}

function Global:Get-WebLog {
    param($Data)
    # -from: the number of the last line the page has (0: none yet) - the lines after it, and the newest number.
    $from = [int64]$Data.from
    $all = @($Global:App.WebLog.ToArray())
    $lines = @($all | Where-Object { [int64]$_.Seq -gt $from })
    return @{ ok = $true; next = $(if ($all.Count) { [int64]$all[-1].Seq } else { $from }); lines = $lines }
}

function Global:Read-WebCatalogRecords {
    <#
      Every app in the catalog folder as an app record, and the same list
      put into $Global:App.Apps - the shared functions that look at "the
      catalog" (default dependencies, known groups) read it from there.
      Read fresh each time: the folder may have changed since.
    #>
    $path = Get-AppFolder -Kind Catalog
    $apps = New-Object System.Collections.ArrayList
    $failed = New-Object System.Collections.Generic.List[string]
    if (Test-Path -LiteralPath $path) {
        # Each file's text is kept until its time or size changes - on a network share, reading
        # every file for every request is what makes a big catalog slow. Records are made fresh
        # each time, so a caller changing one never changes what another sees.
        if (-not $Global:App.CatalogTextCache) { $Global:App.CatalogTextCache = [hashtable]::Synchronized(@{}) }
        $textCache = $Global:App.CatalogTextCache
        $seen = @{}
        foreach ($file in @(Get-ChildItem -LiteralPath $path -Filter '*.json' -File -ErrorAction SilentlyContinue | Sort-Object Name)) {
            try {
                $key = $file.FullName.ToLowerInvariant(); $stamp = "$($file.LastWriteTimeUtc.Ticks)|$($file.Length)"; $seen[$key] = $true
                $hit = $textCache[$key]
                $text = if ($hit -and $hit.Stamp -eq $stamp) { $hit.Text } else { $t = Get-Content -LiteralPath $file.FullName -Raw -Encoding UTF8; $textCache[$key] = @{ Stamp = $stamp; Text = $t }; $t }
                [void]$apps.Add((ConvertTo-AppRecord ($text | ConvertFrom-Json)))
            }
            catch { $failed.Add($file.Name) }
        }
        foreach ($k in @($textCache.Keys)) { if ($k.StartsWith($path.ToLowerInvariant()) -and -not $seen.ContainsKey($k)) { $textCache.Remove($k) } }
    }
    $Global:App.Apps = $apps
    return @{ Path = $path; Apps = $apps; Failed = $failed.ToArray() }
}

function Global:Get-WebAppReadCached {
    <#
    .SYNOPSIS
      An app's devices and inventory, read from Intune at most once a minute (2.50.0): moving around an app's page,
      or between apps and back, doesn't ask Intune again each time. Reload (fresh), a finished step and a minute
      read it again; only answers that worked are kept.
    #>
    param([string]$Kind, $Data, [scriptblock]$Read)
    if (-not $Global:App.AppReadCache) { $Global:App.AppReadCache = [hashtable]::Synchronized(@{}) }
    $cache = $Global:App.AppReadCache
    $key = $Kind + '|' + ([string]$Data.name).ToLowerInvariant()
    if (-not ($Data.fresh -eq $true)) {
        $hit = $cache[$key]
        if ($hit -and ((Get-Date) - $hit.at).TotalSeconds -lt 60) { return $hit.value }
    }
    $r = & $Read
    if ($r -is [System.Collections.IDictionary] -and $r.ok) { if ($cache.Count -gt 200) { $cache.Clear() }; $cache[$key] = @{ at = (Get-Date); value = $r } }
    return $r
}

function Global:Invoke-WebApi {
    # The route table. $Data is the token-checked request body.
    param([string]$Path, $Data)
    # Where catalog changes made by this request come from, for the change history (per runspace - each request has its own).
    Set-Variable -Name WebChangeSource -Scope Global -Value (Get-WebChangeSource $Path)
    # The release's last steps by themselves (sweep 2.65.5): only for the tests - the release flow does them, with the
    # assignments in Intune and the app's hold (Complete-WebReleaseFlow); a direct call skipped both.
    $flowOnly = @{ ok = $false; error = 'Done by the release flow (release-flow) - not on its own.' }
    switch ($Path) {
        '/api/state'            { return (Get-WebState) }
        '/api/catalog'          { return (Get-WebCatalog) }
        '/api/settings-save'    { return (Save-WebSettings $Data) }
        '/api/cert-status'      { return (Get-WebCertStatus $Data) }
        '/api/certs-local'      { return (Get-WebLocalCertificates) }
        '/api/cert-new'         { return (New-WebCertificate $Data) }
        '/api/cert-import'      { return (Import-WebPfx $Data) }
        '/api/signin-settings'  { if (-not (Test-WebServerMode)) { return @{ ok = $false; error = 'The desktop app has no sign-in.' } }; return (Get-WebSignInSettings) }
        '/api/signin-save'      { if (-not (Test-WebServerMode)) { return @{ ok = $false; error = 'The desktop app has no sign-in.' } }; return (Save-WebSignInSettings $Data) }
        '/api/cert-file'        { return (Get-WebCertificateFile $Data) }
        '/api/cert-export-pfx'  { return (Export-WebPfx $Data) }
        '/api/test-connection'  { return (Invoke-WebTestConnection $Data) }
        '/api/connection-status' { return (Get-WebConnectionStatus) }
        '/api/job-start'        { return (Start-WebCertJob $Data) }
        '/api/job-poll'         { return (Get-WebJobPoll $Data) }
        '/api/jobs'             { return (Get-WebRunningJobs) }
        '/api/permission-choice' { return (Get-WebPermissionChoice) }
        '/api/open'             { return (Open-WebTarget $Data) }
        '/api/log'              { return (Get-WebLog $Data) }
        '/api/app-get'          { return (Get-WebApp $Data) }
        '/api/app-save'         { return (Invoke-WithCatalogLock { Save-WebApp $Data }) }
        '/api/app-remove'       { return (Invoke-WithCatalogLock { Remove-WebApp $Data }) }
        '/api/app-backups'      { return (Get-WebAppBackups $Data) }
        '/api/app-history'      { return (Get-WebAppHistory $Data) }
        '/api/catalog-values'   { return (Get-WebCatalogValues) }
        '/api/winget-versions'  { return (Get-WebWingetVersions $Data) }
        '/api/catalog-history'  { return (Get-WebCatalogHistory $Data) }
        '/api/winget-commands'  { return (Get-WebWingetCommands $Data) }
        '/api/fill-details'     { return (Invoke-WebFillDetails $Data) }
        '/api/fill-preview'     { return (Get-WebFillPreview $Data) }
        '/api/install-blocks'   { return (Get-WebInstallBlocks $Data) }
        '/api/install-compose'  { return (Get-WebInstallCompose $Data) }
        '/api/detection-blocks' { return (Get-WebDetectionBlocks $Data) }
        '/api/msi-detection-advice' { return (Get-WebMsiDetectionAdvice $Data) }
        '/api/detection-compose' { return (Get-WebDetectionCompose $Data) }
        '/api/package-script'   { return (Read-WebPackageScript $Data) }
        '/api/package-script-check' { return (Test-WebPackageScript $Data) }
        '/api/package-script-save' { return (Save-WebPackageScript $Data) }
        '/api/package-script-previous' { return (Get-WebPackageScriptPrevious $Data) }
        '/api/app-quick'        { return (Invoke-WithCatalogLock { Update-WebAppQuick $Data }) }
        '/api/marker-version'   { if (-not @((Read-WebCatalogRecords).Apps | Where-Object { $_.appName -eq [string]$Data.name }).Count) { return @{ ok = $false; error = 'No such app.' } }; return (Invoke-WithCatalogLock { @{ ok = $true; changed = @(Update-WebMarkerVersion -Name ([string]$Data.name) -Version ([string]$Data.version)) } }) }
        '/api/history-undo'     { return (Invoke-WithCatalogLock { Undo-WebHistoryChange $Data }) }
        '/api/app-restore'      { return (Invoke-WithCatalogLock { Restore-WebAppBackup $Data }) }
        '/api/deploy-plan'      { return (Get-WebDeployPlan $Data) }
        '/api/deploy-start'     { return (Start-WebDeploy $Data) }
        '/api/package-replace'  { return (Start-WebDeploy @{ name = [string]$Data.name; replacePackage = $true }) }
        '/api/package-retry'    { return (Start-WebDeploy @{ name = [string]$Data.name; retryContent = $true }) }
        '/api/push-start'       { return (Start-WebPushGroups $Data) }
        '/api/checks-run'       { return (Invoke-WebChecks $Data) }
        '/api/checks-details'   { return (Start-WebCheckDetails $Data) }
        '/api/checks-assign'    { return (Start-WebCheckAssign $Data) }
        '/api/checks-winget'    { return (Invoke-WebCheckWinget $Data) }
        '/api/winget-search'    { return (Find-WebWinget $Data) }
        '/api/store-search'     { return (Find-WebStoreApps $Data) }
        '/api/add-from-intune'  { return (Start-WebAddFromIntune $Data) }
        '/api/batch-edit'       { return (Invoke-WithCatalogLock { Invoke-WebBatchEdit $Data }) }
        '/api/batch-groups'     { return (Invoke-WithCatalogLock { Invoke-WebBatchGroups $Data }) }
        '/api/replace-group'    { return (Invoke-WithCatalogLock { Invoke-WebReplaceGroup $Data }) }
        '/api/undo-info'        { return (Get-WebUndoInfo) }
        '/api/release-info'     { return (Get-WebReleaseInfo $Data) }
        '/api/release-start'    { return (Start-WebRelease $Data) }
        # Only the app and the step from the page (2.38.61): flow, then, shared and expectAppId are the server's own -
        # "shared" from a request skipped the hold that keeps two changes of one app apart.
        '/api/release-assign'   { return (Start-WebReleaseAssign @{ name = [string]$Data.name; step = [string]$Data.step }) }
        '/api/release-flow'     { return (Start-WebReleaseFlow $Data) }
        '/api/msi-flow-risk'    { $ra = @((Read-WebCatalogRecords).Apps | Where-Object { $_.appName -eq [string]$Data.name }) | Select-Object -First 1; return @{ ok = [bool]$ra; risk = $(if ($ra) { Get-WebMsiFlowRisk -App $ra -Flow ([string]$Data.flow) } else { '' }) } }
        '/api/release-promoted' { if (-not $Global:App.TestGraph) { return $flowOnly }; return (Invoke-WithCatalogLock { Complete-WebPromotion $Data }) }
        '/api/release-rolledback' { if (-not $Global:App.TestGraph) { return $flowOnly }; return (Invoke-WithCatalogLock { Complete-WebRollback $Data }) }
        '/api/release-cleanup'  { return (Remove-WebOldReleases $Data) }
        '/api/release-advanced' { if (-not $Global:App.TestGraph) { return $flowOnly }; return (Invoke-WithCatalogLock { Complete-WebAdvance $Data }) }
        '/api/alert-test'       { return (Send-WebTestAlert) }
        '/api/health'           { return (Get-WebHealth) }
        '/api/permission-check' { return (Get-WebPermissionCheck $Data) }
        '/api/filters' { return (Get-WebAssignmentFilters) }
        '/api/download-checks'  { return (Invoke-WebDownloadChecks) }
        '/api/retire-start'     { return (Start-WebRetire $Data) }
        # Not under the catalog lock as a whole (2.38.0): a call to Intune, files copied - their catalog write takes it.
        '/api/lob-retire'       { return (Remove-WebReplacedLobApp $Data) }
        '/api/app-installer'    { return (Set-WebAppInstaller $Data) }
        '/api/app-duplicate'    { return (Invoke-WithCatalogLock { Copy-WebApp $Data }) }
        '/api/folder-upload-start' { return (Start-WebFolderUpload $Data) }
        '/api/upload-setup'     { return (Set-WebUploadSetup $Data) }
        '/api/package-files'    { return (Get-WebPackageFiles $Data) }
        '/api/starter-update'   { return (Update-WebStarterScripts $Data) }
        '/api/setup-reapply'    { return (Invoke-WebSetupReapply $Data) }
        '/api/starter-diff'     { return (Get-WebStarterDiff $Data) }
        '/api/starter-language' { return (Invoke-WithCatalogLock { Set-WebLanguagePreset $Data }) }
        '/api/language-add' { return (Invoke-WithCatalogLock { Add-WebLanguageApp $Data }) }
        '/api/package-file-delete' { return (Invoke-WithCatalogLock { Remove-WebPackageFile $Data }) }
        '/api/package-setup'    { return (Invoke-WithCatalogLock { Set-WebPackageSetup $Data }) }
        '/api/retire-status'    { return (Get-WebRetireStatus $Data) }
        '/api/uninstalls'       { return (Get-WebUninstallOverview $Data) }
        '/api/retire-finish'    { return (Start-WebRetireFinish $Data) }
        '/api/retired-list'     { return (Get-WebRetiredApps) }
        '/api/retired-restore'  { return (Invoke-WithCatalogLock { Restore-WebRetiredApp $Data }) }
        '/api/group-suggest'    { return (Find-WebGroupSuggestions $Data) }
        '/api/group-check'      { return (Test-WebGroupNames $Data) }
        '/api/icon-find'        { return (Find-WebAppIcon $Data) }
        '/api/installed-apps'   { return (Get-WebInstalledApps) }
        '/api/detection-from-installed' { return (Get-WebDetectionFromInstalled $Data) }
        '/api/entra-script'     { return (Get-WebEntraScript $Data) }
        '/api/installed-script' { return (Get-WebInstalledAppsScript) }
        '/api/detection-from-paste' { return (Get-WebDetectionFromPaste $Data) }
        '/api/winget-export-script' { return (Get-WebWingetExportScript) }
        '/api/watch-check'      { $w = Get-WebWatchedUpdate $Data; if ($w.app) { $w.Remove('app') }; return $w }
        '/api/watch-fetch'      { return (Save-WebWatchedInstaller $Data) }
        '/api/attention'        { return (Get-WebAttention $Data) }
        '/api/managed-default'  { return (Set-WebManagedDefault) }
        '/api/assignment-matrix' { return (Get-WebAssignmentMatrix) }
        '/api/assignments-set'  { return (Invoke-WithCatalogLock { Set-WebAssignments $Data }) }
        '/api/package-list'     { return (Read-WebPackageList $Data) }
        '/api/winget-details'   { return (Get-WebWingetDetails $Data) }
        '/api/add-winget'       { return (Invoke-WithCatalogLock { Add-WebWingetApps $Data }) }
        '/api/upload-start'     { return (Start-WebUpload $Data) }
        '/api/upload-chunk'     { return (Add-WebUploadChunk $Data) }
        '/api/upload-finish'    { return (Complete-WebUpload $Data) }
        '/api/upload-cancel'    { return (Remove-WebUpload $Data) }
        '/api/add-installer'    { return (Add-WebInstallerApp $Data) }
        '/api/script-templates' { return (Get-WebScriptTemplates $Data) }
        '/api/add-script'       { return (Invoke-WithCatalogLock { Add-WebScriptApp $Data }) }
        '/api/add-office'       { return (Invoke-WithCatalogLock { Add-WebOfficeFromDialog $Data }) }
        '/api/add-psadt'        { return (Invoke-WithCatalogLock { Add-WebPsadtApp $Data }) }
        '/api/inventory-suggestions' { return (Get-WebInventorySuggestions) }
        '/api/unattended-status' { return (Get-WebUnattendedStatus) }
        '/api/unattended-script' { return (New-WebUnattendedScript) }
        '/api/inventory-names'  { return (Find-WebInventoryNames) }
        '/api/unpin-fix'        { return (Repair-WebLeftoverPins) }
        '/api/weekly-digest'    { return (Send-WebWeeklyDigest) }
        '/api/monthly-report'   { return (Send-WebMonthlyReport -Month $(if ([string]$Data.month -match '^\d{4}-(0[1-9]|1[0-2])$') { [string]$Data.month } else { '' })) }
        '/api/updates-trend'    { return (Get-WebUpdatesTrend) }
        '/api/release-withdrawn' { if (-not $Global:App.TestGraph) { return $flowOnly }; return (Invoke-WithCatalogLock { Complete-WebWithdrawal $Data }) }
        '/api/update-runs'      { return (Get-WebUpdateRuns) }
        '/api/update-run'       { return (Start-WebUpdateRun $Data) }
        '/api/update-schedule'  { return (Set-WebUpdateSchedule $Data) }
        '/api/office-from-intune' { return (Get-WebOfficeFromIntune $Data) }
        '/api/portal-store'     { return (Invoke-WithCatalogLock { Set-WebCompanyPortalStore $Data }) }
        '/api/winget-commands-update' { if ($Data.preview) { return (Update-WebWingetCommands $Data) }; return (Invoke-WithCatalogLock { Update-WebWingetCommands $Data }) }
        '/api/wau-switch'       { if ($Data.preview) { return (Invoke-WebWauSwitch $Data) }; return (Invoke-WithCatalogLock { Invoke-WebWauSwitch $Data }) }
        '/api/managed-updates'  { return (Invoke-WithCatalogLock { Set-WebManagedUpdates $Data }) }
        '/api/winget-take-version' { return (Invoke-WithCatalogLock { Set-WebWingetVersions $Data }) }
        '/api/tenant-setup'     { return (Get-WebTenantSetup) }
        '/api/install-overview' { return (Get-WebInstallOverview $Data) }
        '/api/updates-overview' { return (Get-WebUpdatesOverview) }
        '/api/older-devices'    { return (Get-WebOlderDevices $Data) }
        '/api/older-group'      { return (Start-WebOlderGroup $Data) }
        '/api/older-group-remove' { return (Remove-WebOlderGroup $Data) }
        '/api/device-find'      { return (Find-WebDevices $Data) }
        '/api/software'         { return (Get-WebSoftware $Data) }
        '/api/software-devices' { return (Get-WebSoftwareDevices $Data) }
        '/api/software-remove'  { return (Invoke-WithCatalogLock { Add-WebRemovalApp $Data }) }
        '/api/app-inventory'    { return (Get-WebAppReadCached 'inventory' $Data { Get-WebAppInventory $Data }) }
        '/api/app-inventory-devices' { return (Get-WebAppInventoryDevices $Data) }
        '/api/device-apps'      { return (Get-WebDeviceApps $Data) }
        '/api/device-app-states' { return (Get-WebDeviceAppStates $Data) }
        '/api/test-device'      { return (Get-WebTestDevice $Data) }
        # 2.80.34: an app for chosen devices only - taken off them (its uninstall group) or a removal app for them.
        '/api/target-devices'   { return (Get-WebTargetDevices $Data) }
        '/api/app-icons'        { return (Get-WebAppIcons $Data) }
        '/api/app-icon-intune'  { return (Get-WebIntuneIcon $Data) }
        '/api/app-compare'      { return (Get-WebAppVersionCompare $Data) }
        # 2.80.28: one app's check before it is sent; its known vulnerabilities looked up now.
        '/api/app-check'        { return (Get-WebAppCheck $Data) }
        '/api/software-link'    { return (Invoke-WithCatalogLock { Set-WebSoftwareLink $Data }) }
        '/api/software-cpe'     { return (Set-WebSoftwareProduct $Data) }
        '/api/nvd-test'         { return (Test-WebNvdKey $Data) }
        '/api/app-cve-now'      { return (Invoke-WebCveNow $Data) }
        '/api/undo-last'        { return (Invoke-WithCatalogLock { Invoke-WebUndo }) }
        '/api/csv-export'       { return (Export-WebCatalogCsv) }
        '/api/library-export'   { return (Start-WebLibraryExport $Data) }
        '/api/library-export-status' { return (Get-WebLibraryExportStatus $Data) }
        '/api/library-export-chunk' { return (Get-WebLibraryExportChunk $Data) }
        '/api/library-export-done' { return (Remove-WebLibraryExport $Data) }
        '/api/library-import-preview' { return (Get-WebLibraryImportPreview $Data) }
        # The lock per app, inside (2.38.66) - not around the unpacking of every package.
        '/api/library-import'   { return (Import-WebLibrary $Data) }
        '/api/csv-import'       { return $(if ($Data.preview) { Import-WebCatalogCsv $Data } else { Invoke-WithCatalogLock { Import-WebCatalogCsv $Data } }) }
        '/api/diagnostics'      { return (Get-WebDiagnostics) }
        '/api/about'            { return (Get-WebAbout $Data) }
        '/api/prereqs'          { return (Get-WebPrerequisites) }
        '/api/prereq-install'   { return (Start-WebPrerequisiteInstall $Data) }
        '/api/winget-module-install' { return (Start-WebWingetModuleInstall) }
        '/api/certs-all'        { return (Get-WebAllLocalCertificates) }
        '/api/cert-delete-local' { return (Remove-WebLocalCertificate $Data) }
        '/api/packaging'        { return (Get-WebPackaging) }
        '/api/packages-cleanup' { return (Invoke-WithCatalogLock { Invoke-WebOrphanPackageCleanup }) }
        '/api/packaging-setup'  { return (Invoke-WebPackagingSetup $Data) }
        '/api/package-start'    { return (Start-WebPackage $Data) }
        '/api/pull-start'       { return (Start-WebPull $Data) }
        '/api/unsent-diff'      { return (Get-WebUnsentDiff $Data) }
        '/api/pull-apply'       { return (Invoke-WithCatalogLock { Invoke-WebPullApply $Data }) }
        '/api/prefs'            { return (Get-WebPrefs) }
        '/api/prefs-save'       { return (Save-WebPrefs $Data) }
        '/api/delete-intune'    { return (Start-WebDeleteFromIntune $Data) }
        '/api/clear-appid'      { return (Invoke-WithCatalogLock { Clear-WebAppId $Data }) }
        '/api/clear-appids'     { return (Invoke-WithCatalogLock { Clear-WebAppIds $Data }) }
        '/api/intune-apps'      { return (Get-WebIntuneApps $Data) }
        '/api/install-status'   { return (Get-WebAppReadCached 'status' $Data { Get-WebInstallStatus $Data }) }
        '/api/checks-fix'       { return (Invoke-WithCatalogLock { Invoke-WebCheckFix $Data }) }
        '/api/scripts'          { return (Get-WebScripts) }
        '/api/script-get'       { return (Get-WebScriptDetail $Data) }
        '/api/script-save'      { return (Save-WebScript $Data) }
        '/api/script-delete'    { return (Remove-WebScript $Data) }
        '/api/script-runstatus' { return (Get-WebScriptRunStatus $Data) }
        '/api/scripts-save-local' { return (Save-WebScriptCopies) }
        '/api/groups'           { return (Get-WebGroups) }
        '/api/groups-status'    { return (Get-WebGroupsStatus) }
        '/api/group-get'        { return (Get-WebGroupDetail $Data) }
        '/api/groups-verify'    { return (Invoke-WebGroupsVerify $Data) }
        # 2.58.0: a Winget app's delivery (winget on the device, or its installer in the package), and syncing a release's devices.
        '/api/app-delivery'     { return (Set-WebAppDelivery $Data) }
        '/api/scope-check'      { return (Get-WebScopeCheck $Data) }
        '/api/delivery-check'   { $a = (Read-WebCatalogRecords).Apps | Where-Object { $_.appName -eq [string]$Data.name } | Select-Object -First 1; if (-not $a) { return @{ ok = $false; error = "No app called '$($Data.name)' in the catalog." } }; $c = Get-WebDeliveryCheck -App $a; return @{ ok = $true; can = [bool]$c.can; reason = [string]$c.reason; version = [string]$c.version; type = $(if ($c.delivery) { [string]$c.delivery.type } else { '' }); file = $(if ($c.delivery) { [string]$c.delivery.file } else { '' }); arguments = $(if ($c.delivery) { [string]$c.delivery.arguments } else { '' }); url = $(if ($c.delivery) { [string]$c.delivery.url } else { '' }); delivery = $(if ([string]$a.delivery -eq 'package') { 'package' } else { 'winget' }); sent = $(if ([string]$a.deliverySent -eq 'package') { 'package' } else { 'winget' }) } }
        '/api/sync-failed'      { return (Invoke-WebSyncFailedDevices $Data) }
        '/api/device-sync'      { return (Invoke-WebSyncDevice $Data) }
        '/api/device-summary-start' { return (Start-WebDeviceLogSummary $Data) }
        '/api/device-summary'   { return (Get-WebDeviceLogSummary $Data) }
        '/api/device-retry'     { return (Start-WebDeviceRetry $Data) }
        '/api/group-reach'      { return (Get-WebGroupReach $Data) }
        '/api/user-apps'        { return (Get-WebUserApps $Data) }
        '/api/sync-devices'     { return (Invoke-WebSyncReleaseDevices -Name ([string]$Data.name)) }
        '/api/standard-groups'  { return (Get-WebStandardGroups $Data) }
        '/api/standard-groups-to-delete' { return (Get-WebStandardGroupsToDelete $Data) }
        '/api/group-search'     { return (Find-WebEntraGroups $Data) }
        '/api/directory-search' { return (Find-WebDirectory $Data) }
        '/api/group-job'        { return (Start-WebGroupJob $Data) }
        default                 { return @{ ok = $false; error = 'unknown' } }
    }
}

# ---------------------------------------------------------------- what was sent (2.26.4)

function Global:Get-WebTextSha256 {
    param([string]$Text)
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try { return ([BitConverter]::ToString($sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($Text)))).Replace('-', '') } finally { $sha.Dispose() }
}

function Global:Get-WebAppSentHashes {
    <#
      Fingerprints of what Intune gets from an app: s = its settings (the
      metadata - for a managed app without the version, commands, detection and
      return codes, which releases own), g = its groups and filter.
    #>
    param($App)
    $v = Get-WebAppSentValues $App
    return @{ s = (Get-WebTextSha256 (ConvertTo-Json -InputObject $v.s -Compress -Depth 10)); g = (Get-WebTextSha256 (ConvertTo-Json -InputObject $v.g -Compress -Depth 4)) }
}

function Global:Get-WebAppNotifications {
    <#
      What the device shows for the app's Required installs (2.38.109): the app's own choice, else Settings > Releases'
      (Show all by default). '' for an app that isn't a Win32 app in Intune (Microsoft 365 Apps, a Store app, one
      Microsoft made in Intune) - its assignments are sent as they were.
    #>
    param($App)
    if (-not $App -or $App.office -or (Test-StoreProductId ([string]$App.wingetId))) { return '' }
    $t = [string]$App.intuneAppType
    if ($t -and $t -notlike '*Win32*') { return '' }
    if (-not $App.wingetId -and -not $App.metadata -and (Get-NonPackageAppHint $App)) { return '' }
    $own = [string]$App.notifications
    if ($own -cin 'showAll', 'showReboot', 'hideAll') { return $own }
    $p = [string]$(if ($Global:App.ReleasePolicy) { $Global:App.ReleasePolicy.Notifications })
    if ($p -cin 'showAll', 'showReboot', 'hideAll') { return $p }
    return 'showAll'
}

function Global:Get-WebAppSentValues {
    # What Intune gets from an app, as values: s = settings, g = groups and filter - fingerprinted above, and kept
    # beside the fingerprint after a send (2.38.8) so "Changes to send" can say what changed.
    param($App)
    $m = $App.metadata
    $skip = if ($App.managedUpdates) { @('appVersion', 'installCommand', 'uninstallCommand', 'detectionRule', 'returnCodes') } else { @() }
    $o = [ordered]@{ name = [string]$App.appName }
    # A Store app's or Microsoft 365 Apps' text and links from Microsoft (2.38.52): not sent unless changed here, so not
    # a change to send either (Test-OwnContentField). Which fields are its own is bookkeeping, not something Intune gets.
    # Where a starter set script app came from and its scripts' hash (2.38.79) - bookkeeping too: every app showed
    # "Changes to send" for them (2.38.82).
    $skip = @($skip) + @(Get-MetadataLocalOnlyFields) + @(Get-OwnContentFieldNames | Where-Object { -not (Test-OwnContentField $App $_) })
    # Microsoft 365 Apps (2.38.54): only what its send carries (Start-WebDeploy's Office branch) - its Win32 fields
    # (architecture, install context, return codes, ...) never go to Intune, and a Pull empties them.
    # A Microsoft Store app (2.80.19): likewise only what its update carries - its Win32 fields (commands, detection,
    # dependencies, Install for...) showed as Changes to send, and a send "sent" them while Intune never took them.
    $only = if ($App.office -and -not ([string]$App.wingetId).Trim()) { @('owner', 'developer', 'notes', 'isFeatured', 'clearedFields') + @(Get-OwnContentFieldNames) }
        elseif (Test-StoreProductId ([string]$App.wingetId)) { @('owner', 'developer', 'notes', 'isFeatured', 'clearedFields', 'description', 'publisher', 'informationUrl', 'privacyUrl') + @(Get-OwnContentFieldNames) }
        else { $null }
    if ($m) { foreach ($p in @($m.PSObject.Properties | Sort-Object Name)) { if ($skip -notcontains $p.Name -and (-not $only -or $only -contains $p.Name)) { $o[$p.Name] = $p.Value } } }
    # Microsoft 365 Apps (2.38.21): its settings are what Intune gets - in words, so Changes to send can show them.
    if ($App.office) { $o['office'] = [string](Get-OfficeSettingsSummary $App.office) }
    $sort = { param($l) @(@($l) | ForEach-Object { ([string]$_).Trim().ToLowerInvariant() } | Where-Object { $_ } | Sort-Object -Unique) }
    $g = [ordered]@{ r = (& $sort $App.requiredFor); a = (& $sort $App.availableFor); u = (& $sort $App.uninstallFor); x = (& $sort $App.excludeFor); f = [string]$App.assignmentFilter; fm = [string]$App.assignmentFilterMode }
    # What the device shows (2.38.109) - only when it isn't Intune's default, so what was sent before stays the same.
    $nt = Get-WebAppNotifications $App; if ($nt -and $nt -ne 'showAll') { $g['n'] = $nt }
    return @{ s = $o; g = $g; x = (Get-WebAppSentExtras $App) }
}

function Global:Get-WebAppSentExtras {
    <#
      2.80.19: what a settings send carries that part s leaves out - kept beside its fingerprint (sx) from the next send on,
      and compared key by key, only the keys both have: an app last sent before 2.80.19 (no sx) has nothing new to send,
      so nothing shows up only because of the update. A managed app's return codes, the name its detection looks for and
      its winget options (releases own the rest); the version of one raised in place (nobody gets it, no release - a send
      that failed left it in the catalog only); the icon; Microsoft 365 Apps' "remove older versions".
    #>
    param($App)
    $x = [ordered]@{}
    $m = $App.metadata
    $store = Test-StoreProductId ([string]$App.wingetId)
    $office = $App.office -and -not ([string]$App.wingetId).Trim()
    if ($office) { $os = ConvertTo-OfficeSettings $App.office; if ($os) { $x['removeOlder'] = [string][bool]$os.removeOlder }; return $x }
    if ($store) { return $x }
    # An icon set (removing one isn't sent: Intune keeps the one it has).
    if ($App.icon -and [string]$App.icon.value) { $x['icon'] = (Get-WebTextSha256 ([string]$App.icon.value)).Substring(0, 16) }
    if ($App.managedUpdates -and $m) {
        $x['returnCodes'] = (@(@($m.returnCodes) | Where-Object { $_ } | ForEach-Object { "$([int]$_.returnCode):$([string]$_.type)" } | Sort-Object) -join ',')
        if ($m.detectionRule -and [string]$m.detectionRule.Type -eq 'Script') {
            $np = Get-DetectionNamePattern ([string]$m.detectionRule.Script_Content); if ($np) { $x['detectionName'] = $np }
            # The file or MSIX package family it looks for (a package family found by the nightly run, say).
            $fm = [regex]::Match([string]$m.detectionRule.Script_Content, "(?m)^\`$FileToDetect = '((?:[^']|'')*)'"); $x['detectionFile'] = $(if ($fm.Success) { $fm.Groups[1].Value -replace "''", "'" } else { '' })
        }
        if ($App.wingetId) { $x['wingetOptions'] = [string](Get-WingetCommandOptions ([string]$m.installCommand)) }
        if ((Get-Command Test-WebReleaseInPlace -ErrorAction SilentlyContinue) -and (Test-WebReleaseInPlace $App)) { $x['version'] = [string]$m.appVersion }
    }
    return $x
}

function Global:Get-WebSentExtraDiffs {
    # 2.80.19: the keys of Get-WebAppSentExtras that differ from those sent (-Was: the JSON kept as sx) - only keys both have.
    param([string]$Was, $Now)
    if (-not $Was -or -not $Now) { return @() }
    try { $w = $Was | ConvertFrom-Json } catch { return @() }
    $rows = foreach ($k in @($Now.Keys)) { if ($w.PSObject.Properties[$k] -and [string]$w.$k -cne [string]$Now[$k]) { @{ k = $k; sent = [string]$w.$k; now = [string]$Now[$k] } } }
    return @($rows)
}

function Global:Read-WebSentStamps {
    $file = Join-Path (Get-WebIntegrityFolder) 'sent.json'
    $map = @{}
    # PowerShell 7 reads an ISO time as a date (2.38.115): written back as text it lost its zone and became 12/01/2026 ...
    $iso = { param($x) if ($x -is [datetime]) { $x.ToUniversalTime().ToString('o') } else { [string]$x } }
    if (Test-Path -LiteralPath $file) {
        try { foreach ($p in (Get-Content -LiteralPath $file -Raw -Encoding UTF8 | ConvertFrom-Json).PSObject.Properties) { $map[$p.Name] = @{ sx = [string]$p.Value.sx; s = [string]$p.Value.s; g = [string]$p.Value.g; sv = [string]$p.Value.sv; gv = [string]$p.Value.gv; si = [string]$p.Value.si; gi = [string]$p.Value.gi; st = (& $iso $p.Value.st); gt = (& $iso $p.Value.gt); pt = (& $iso $p.Value.pt) } } } catch { }
    }
    return $map
}

function Global:ConvertTo-WebSentStampFile {
    # sent.json as it is written - with when settings, groups and the package were last sent (st, gt, pt - 2.38.106).
    param([hashtable]$Map)
    $o = [ordered]@{}
    foreach ($k in @($Map.Keys | Sort-Object)) { $m = $Map[$k]; $o[$k] = [ordered]@{ s = [string]$m.s; g = [string]$m.g; sv = [string]$m.sv; gv = [string]$m.gv; si = [string]$m.si; gi = [string]$m.gi; st = [string]$m.st; gt = [string]$m.gt; pt = [string]$m.pt }; if ([string]$m.sx) { $o[$k]['sx'] = [string]$m.sx } }
    return $o
}

function Global:Set-WebSentTime {
    # When an app's package was uploaded (-Part p, 2.38.106) - the Apps list's "Sent to Intune" says it.
    param([string]$Name, [string]$Part)
    $map = Read-WebSentStamps
    $key = Get-SafeFileNameForApp -Name $Name
    if (-not $map.ContainsKey($key)) { $map[$key] = @{ s = ''; g = ''; sv = ''; gv = ''; si = ''; gi = ''; st = ''; gt = ''; pt = '' } }
    $map[$key]["$($Part)t"] = (Get-Date).ToUniversalTime().ToString('o')
    [System.IO.File]::WriteAllText((Join-Path (Get-WebIntegrityFolder -Create) 'sent.json'), (ConvertTo-Json -InputObject (ConvertTo-WebSentStampFile $map) -Depth 4), (New-Object System.Text.UTF8Encoding($false)))
}

function Global:Get-WebSentStampFor {
    <#
      What was last sent for this app (2.38.83) - only for the Intune app it is linked to now. The record is kept by
      the app's name: an app removed and added again (or linked to another Intune app) showed "Changes to send" against
      what was sent to the old one, which the new one never had. Records from before 2.38.83 don't know their App ID.
    #>
    param($App, [hashtable]$Map)
    $st = $Map[(Get-SafeFileNameForApp -Name $App.appName)]
    if (-not $st) { return $null }
    $id = ([string]$App.appId).Trim().ToLowerInvariant()
    # The app's own earlier releases count as this app (2.38.93): a promotion or rollback moves the app to another Intune
    # app with the same settings and the catalog's groups - before, what was sent was forgotten, and a group added then
    # showed no "Changes to send".
    $own = @(@($App.releases) | Where-Object { $_ -and [string]$_.appId } | ForEach-Object { ([string]$_.appId).Trim().ToLowerInvariant() })
    $use = @{}; foreach ($k in @($st.Keys)) { $use[$k] = $st[$k] }
    foreach ($part in 's', 'g') {
        $was = ([string]$st["$($part)i"]).Trim().ToLowerInvariant()
        if ($was -and $was -ne $id -and $own -notcontains $was) { $use[$part] = ''; $use["$($part)v"] = '' }
    }
    return $use
}

function Global:Remove-WebSentStamp {
    # An app gone from the catalog (2.38.83): what was sent for it goes too - an app added again under its name starts fresh.
    param([string]$Name)
    $file = Join-Path (Get-WebIntegrityFolder) 'sent.json'
    if (-not (Test-Path -LiteralPath $file)) { return }
    $map = Read-WebSentStamps
    $key = Get-SafeFileNameForApp -Name $Name
    if (-not $map.ContainsKey($key)) { return }
    $map.Remove($key)
    $o = ConvertTo-WebSentStampFile $map
    [System.IO.File]::WriteAllText($file, (ConvertTo-Json -InputObject $o -Depth 4), (New-Object System.Text.UTF8Encoding($false)))
}

function Global:Rename-WebSentStamp {
    # An app renamed (2.38.126): what was last sent of it follows - the name it had then stays in it, so the new one shows
    # as a change to send ("Name": old -> new), as every other changed field does.
    # -Before (2.38.133): the record before the save that renamed it - its values are what Intune has. Built from the
    # renamed record, every other change made in the same save counted as sent, and only the name showed.
    param([string]$Old, [string]$New, $App, $Before)
    $map = Read-WebSentStamps
    $from = Get-SafeFileNameForApp -Name $Old; $to = Get-SafeFileNameForApp -Name $New
    if ($from -ne $to -and $map.ContainsKey($from)) { $map[$to] = $map[$from]; [void]$map.Remove($from) }
    # Nothing known of what its settings in Intune are (2.38.127: never sent from here - added from Intune, or sent by an
    # older version): Intune still has the old name, so that much is known - its settings as they are now, under the old
    # name, become what was sent. Changes to send then shows the name, and only it.
    $id = if ($App) { ([string]$App.appId).Trim().ToLowerInvariant() } else { '' }
    if ($id -and -not ($map.ContainsKey($to) -and $map[$to].s)) {
        $v = (Get-WebAppSentValues $(if ($Before) { $Before } else { $App })).s; $v['name'] = $Old
        if (-not $map.ContainsKey($to)) { $map[$to] = @{ s = ''; g = ''; sv = ''; gv = ''; si = ''; gi = ''; st = ''; gt = ''; pt = '' } }
        $map[$to].s = 'renamed'; $map[$to].sv = (ConvertTo-Json -InputObject $v -Compress -Depth 10); $map[$to].si = $id
    }
    elseif ($from -eq $to -or -not $map.ContainsKey($to)) { return }
    $o = ConvertTo-WebSentStampFile $map
    [System.IO.File]::WriteAllText((Join-Path (Get-WebIntegrityFolder -Create) 'sent.json'), (ConvertTo-Json -InputObject $o -Depth 4), (New-Object System.Text.UTF8Encoding($false)))
}

function Global:Move-WebSentStamp {
    <#
      After a promotion or rollback (2.38.93): the app is another Intune app (-AppId) now. Its groups are the catalog's
      (the flow assigned them), so they are recorded as sent; what was sent of its settings is moved to the new App ID.
    #>
    param([string]$Name, [string]$AppId,
        # A rollback (2.38.96): the release gone back to has its own, older settings - what was sent since isn't on it.
        [switch]$ForgetSettings)
    $map = Read-WebSentStamps
    $key = Get-SafeFileNameForApp -Name $Name
    if ($map.ContainsKey($key) -and ($map[$key].s -or $ForgetSettings)) {
        if ($ForgetSettings) { $map[$key].s = ''; $map[$key].sv = '' }
        $map[$key].si = ([string]$AppId).Trim().ToLowerInvariant()
        $o = ConvertTo-WebSentStampFile $map
        [System.IO.File]::WriteAllText((Join-Path (Get-WebIntegrityFolder -Create) 'sent.json'), (ConvertTo-Json -InputObject $o -Depth 4), (New-Object System.Text.UTF8Encoding($false)))
    }
    Set-WebSentStamp -Names @($Name) -Part 'g'
}

function Global:Set-WebSentStamp {
    # After a send that worked: -Part s (settings) or g (groups) of these apps is what Intune has now.
    param([string[]]$Names, [string]$Part,
        # What each app's send sent, taken when it started (Start-WebStepJob) - recorded instead of the file as it is now.
        [hashtable]$Snapshots)
    $names = @($Names | Where-Object { $_ })
    if (-not $names.Count) { return }
    # The new winget commands (2.51.2) are in Intune once its settings are.
    if ($Part -eq 's') { $cts = @(Read-WebCommandsToSend); if ($cts.Count) { $sentIds = @((Read-WebCatalogRecords).Apps | Where-Object { $names -contains $_.appName -and $_.appId } | ForEach-Object { ([string]$_.appId).ToLowerInvariant() }); Save-WebCommandsToSend @($cts | Where-Object { $sentIds -notcontains $_ }) } }
    $map = Read-WebSentStamps
    $apps = @((Read-WebCatalogRecords).Apps)
    foreach ($n in $names) {
        $a = $apps | Where-Object { $_.appName -eq $n } | Select-Object -First 1
        if (-not $a) { continue }
        $key = Get-SafeFileNameForApp -Name $a.appName
        $h = Get-WebAppSentHashes $a
        $v = Get-WebAppSentValues $a
        $snap = if ($Snapshots -and $Snapshots.ContainsKey([string]$a.appName)) { $Snapshots[[string]$a.appName] } else { $null }
        if ($snap) {
            # Groups: as they were sent. Settings: likewise - unless the app had none of its own (the send's defaults are
            # stored when it ends), and with the emptied fields as the end of the send left them (the ones sent are off).
            $use = $null
            if ($Part -eq 'g') { $use = $snap.g }
            elseif (@($snap.s.Keys).Count -gt 1) { $use = [ordered]@{}; foreach ($k in @($snap.s.Keys)) { $use[$k] = $snap.s[$k] }; if ($v.s.Contains('clearedFields')) { $use['clearedFields'] = $v.s['clearedFields'] } elseif ($use.Contains('clearedFields')) { $use.Remove('clearedFields') } }
            if ($null -ne $use) {
                $v = @{ s = $v.s; g = $v.g }; $v[$Part] = $use
                $h = @{ s = $h.s; g = $h.g }; $h[$Part] = (Get-WebTextSha256 (ConvertTo-Json -InputObject $use -Compress -Depth $(if ($Part -eq 'g') { 4 } else { 10 })))
            }
        }
        if (-not $map.ContainsKey($key)) { $map[$key] = @{ s = ''; g = ''; sv = ''; gv = ''; si = ''; gi = ''; st = ''; gt = ''; pt = '' } }
        $map[$key][$Part] = $h[$Part]
        # When (2.38.106): the Apps list's "Sent to Intune".
        $map[$key]["$($Part)t"] = (Get-Date).ToUniversalTime().ToString('o')
        # Which Intune app it went to (2.38.83) - see Get-WebSentStampFor.
        $map[$key]["$($Part)i"] = ([string]$a.appId).Trim().ToLowerInvariant()
        # The values too - "Changes to send" shows them next to the catalog's.
        $map[$key]["$($Part)v"] = (ConvertTo-Json -InputObject $v[$Part] -Compress -Depth 10)
        # What part s leaves out but the send carried (2.80.19, Get-WebAppSentExtras) - as the send started, like the rest.
        if ($Part -eq 's') { $xs = if ($snap -and $snap.ContainsKey('x')) { $snap.x } else { (Get-WebAppSentValues $a).x }; $map[$key]['sx'] = $(if ($xs -and @($xs.Keys).Count) { ConvertTo-Json -InputObject $xs -Compress } else { '' }) }
    }
    $o = ConvertTo-WebSentStampFile $map
    [System.IO.File]::WriteAllText((Join-Path (Get-WebIntegrityFolder -Create) 'sent.json'), (ConvertTo-Json -InputObject $o -Depth 4), (New-Object System.Text.UTF8Encoding($false)))
}

function Global:Get-WebSentFieldDiffs {
    <#
      The fields that differ between what was last sent (-Was, the values kept then) and what Intune would get now
      (-Now), as @(@{ k; sent; now }) (2.38.54). A field the last send had but the app no longer sends at all (a Store
      app's or Microsoft 365 Apps' text from Microsoft since 2.38.52, Microsoft 365 Apps' Win32 fields) isn't a change:
      without this every such app showed "Changes to send" with those fields "(empty)". Microsoft 365 Apps' settings
      compare without the order of the apps left out.
    #>
    param($App, $Was, $Now)
    $text = { param($v) if ($null -eq $v) { '' } elseif ($v -is [string]) { $v } elseif ($v -is [System.Collections.IEnumerable] -and -not ($v -is [System.Collections.IDictionary]) -and -not ($v.PSObject.Properties['PSPath'])) { (@($v | ForEach-Object { if ($_ -is [string] -or $_ -is [ValueType]) { [string]$_ } else { ConvertTo-Json -InputObject $_ -Compress -Depth 8 } })) -join ', ' } elseif ($v -is [ValueType]) { [string]$v } else { ConvertTo-Json -InputObject $v -Compress -Depth 8 } }
    # The apps left out and the products in any order; "Visio" among the apps left out, as sends before 2.38.81 said
    # it, isn't a difference - Visio is a product of its own now, and not installed unless chosen.
    $office = {
        param($t)
        @(([string]$t -split '; ') | ForEach-Object {
                if ($_ -like 'without *') { $l = @(($_.Substring(8) -split ', ') | Where-Object { $_ -and $_ -ne 'Visio' } | Sort-Object); if ($l.Count) { 'without ' + ($l -join ', ') } }
                elseif ($_ -like 'with *') { 'with ' + ((@($_.Substring(5) -split ', ') | Sort-Object) -join ', ') }
                else { $_ } }) -join '; '
    }
    $notSent = @(Get-MetadataLocalOnlyFields) + @(Get-OwnContentFieldNames) + @('appVersion', 'installCommand', 'uninstallCommand', 'detectionRule', 'returnCodes')
    $isOffice = ([bool]$App.office -and -not ([string]$App.wingetId).Trim()) -or (Test-StoreProductId ([string]$App.wingetId))
    $rows = New-Object System.Collections.Generic.List[object]
    $keys = @(@($Was.PSObject.Properties.Name) + @($Now.PSObject.Properties.Name) | Select-Object -Unique)
    foreach ($k in $keys) {
        $inNow = [bool]$Now.PSObject.Properties[$k]
        if ($Was.PSObject.Properties[$k] -and -not $inNow -and ($isOffice -or $notSent -contains $k)) { continue }
        # A field the last send's record doesn't hold (a managed app's version, commands, detection and return
        # codes go with its releases, so they weren't kept) isn't "blank in Intune" - said as what it is (2.38.36).
        $l = if ($Was.PSObject.Properties[$k]) { & $text $Was.$k } else { '(not recorded)' }
        $r = & $text $Now.$k
        if ($k -eq 'office') { if ((& $office $l) -ceq (& $office $r)) { continue } }
        if ($l -cne $r) { $rows.Add(@{ k = $k; sent = $l; now = $r }) }
    }
    return $rows.ToArray()
}

function Global:Get-WebUnsentDiff {
    <#
      "Changes to send", field by field (2.38.8): what was last sent next to what the catalog has now. From the values
      kept at the last send; an app last sent by an earlier version has only its fingerprint, so its catalog edits
      since its last send to Intune come from the change history instead.
    #>
    param($Data)
    $a = @((Read-WebCatalogRecords).Apps | Where-Object { $_.appName -eq [string]$Data.name }) | Select-Object -First 1
    if (-not $a) { return @{ ok = $false; error = 'Not in the catalog.' } }
    $st = Get-WebSentStampFor $a (Read-WebSentStamps)
    $h = Get-WebAppSentHashes $a
    $now = Get-WebAppSentValues $a
    $labels = @{ r = 'Required for'; a = 'Available for'; u = 'Uninstall for'; x = 'Excluded'; f = 'Assignment filter'; fm = 'Filter mode'; n = 'Notifications on the device'; name = 'Name' }
    $label = { param($k) if ($labels.ContainsKey($k)) { $labels[$k] } else { $t = ($k -creplace '([a-z0-9])([A-Z])', '$1 $2').ToLowerInvariant(); $t.Substring(0, 1).ToUpperInvariant() + $t.Substring(1) } }
    $text = { param($v) if ($null -eq $v) { '' } elseif ($v -is [string]) { $v } elseif ($v -is [System.Collections.IEnumerable] -and -not ($v -is [System.Collections.IDictionary]) -and -not ($v.PSObject.Properties['PSPath'])) { (@($v | ForEach-Object { if ($_ -is [string] -or $_ -is [ValueType]) { [string]$_ } else { ConvertTo-Json -InputObject $_ -Compress -Depth 8 } })) -join ', ' } elseif ($v -is [ValueType]) { [string]$v } else { ConvertTo-Json -InputObject $v -Compress -Depth 8 } }
    $rows = New-Object System.Collections.Generic.List[object]
    $fromHistory = $false
    $histParts = New-Object System.Collections.Generic.List[string]
    foreach ($part in 's', 'g') {
        if (-not $st -or -not $st[$part] -or $st[$part] -eq $h[$part]) { continue }
        $what = if ($part -eq 's') { 'settings' } else { 'groups' }
        if ($st["$($part)v"]) {
            $was = $st["$($part)v"] | ConvertFrom-Json
            $cur = $now[$part] | ConvertTo-Json -Depth 10 | ConvertFrom-Json
            foreach ($d in @(Get-WebSentFieldDiffs -App $a -Was $was -Now $cur)) { $rows.Add([ordered]@{ part = $what; field = (& $label $d.k); sent = $d.sent; now = $d.now }) }
        }
        else { $fromHistory = $true; $histParts.Add($part) }
    }
    if ($fromHistory) {
        # Since the last change in Intune: the catalog's own edits, oldest value first, newest last.
        $dir = Join-Path (Get-WebIntegrityFolder) 'history'
        $entries = @(Get-ChildItem -LiteralPath $dir -Filter '*.jsonl' -File -ErrorAction SilentlyContinue | Sort-Object Name | ForEach-Object { Get-Content -LiteralPath $_.FullName -Encoding UTF8 } |
            ForEach-Object { try { $_ | ConvertFrom-Json } catch { } } | Where-Object { $_ -and $_.app -eq $a.appName })
        $lastSend = -1
        for ($i = 0; $i -lt $entries.Count; $i++) { if ($entries[$i].kind -eq 'intune') { $lastSend = $i } }
        $by = [ordered]@{}
        for ($i = $lastSend + 1; $i -lt $entries.Count; $i++) {
            foreach ($c in @($entries[$i].changes)) {
                if (-not $c -or -not $c.field) { continue }
                $f = [string]$c.field
                if (-not $by.Contains($f)) { $by[$f] = @{ sent = [string]$c.before; now = [string]$c.after } } else { $by[$f].now = [string]$c.after }
            }
        }
        # Only what Intune gets (settings, groups, filter); the history keeps each value as compact JSON.
        $groupFields = @{ requiredFor = 'r'; availableFor = 'a'; uninstallFor = 'u'; excludeFor = 'x'; assignmentFilter = 'f'; assignmentFilterMode = 'fm'; notifications = 'n'; appName = 'name' }
        $decode = { param($j) $t = ([string]$j).Trim(); if (-not $t -or $t -eq 'null') { '' } else { try { & $text (ConvertFrom-Json -InputObject $t) } catch { $t } } }
        # Only the part whose sent values aren't kept (the other came from them above), and not what a managed app's
        # releases own (version, commands, detection, return codes - never in its settings fingerprint).
        $skipManaged = if ($a.managedUpdates) { @('appVersion', 'installCommand', 'uninstallCommand', 'detectionRule', 'returnCodes') } else { @() }
        foreach ($f in $by.Keys) {
            $k = $null
            if ($f -like 'metadata.*' -and $histParts -contains 's' -and $skipManaged -notcontains $f.Substring(9)) { $k = $f.Substring(9) }
            elseif ($groupFields.ContainsKey($f) -and (($histParts -contains 'g' -and $f -ne 'appName') -or ($histParts -contains 's' -and $f -eq 'appName'))) { $k = $groupFields[$f] }
            if (-not $k) { continue }
            $l = & $decode $by[$f].sent; $r = & $decode $by[$f].now
            if ($l -cne $r) { $rows.Add([ordered]@{ part = 'history'; field = (& $label $k); sent = $l; now = $r }) }
        }
    }
    # 2.80.19: what part s leaves out, from a send that kept it.
    $xl = @{ returnCodes = 'Return codes'; detectionName = 'Name its detection looks for'; detectionFile = 'File or MSIX package its detection looks for'; wingetOptions = 'Winget options'; version = 'App version'; icon = 'Icon'; removeOlder = 'Remove older versions' }
    if ($st -and [string]$st['sx']) { foreach ($d in @(Get-WebSentExtraDiffs -Was ([string]$st['sx']) -Now (Get-WebAppSentExtras $a))) { $rows.Add([ordered]@{ part = 'settings'; field = $(if ($xl.ContainsKey($d.k)) { $xl[$d.k] } else { $d.k }); sent = $(if ($d.k -eq 'icon') { 'the one sent' } else { $d.sent }); now = $(if ($d.k -eq 'icon') { 'another one' } else { $d.now }) }) } }
    # Notifications in words (2.38.115) - none recorded is Intune's default, Show all.
    $nw = @{ showAll = 'Show all'; showReboot = 'Only restarts'; hideAll = 'Hide all' }
    foreach ($r in $rows) { if ($r.field -eq 'Notifications on the device') { foreach ($k in 'sent', 'now') { $v = ([string]$r[$k]).Trim('"'); $r[$k] = $(if ($nw.ContainsKey($v)) { $nw[$v] } else { 'Show all' }) } } }
    return @{ ok = $true; name = $a.appName; rows = $rows.ToArray(); fromHistory = $fromHistory }
}

function Global:Get-WebUnsent {
    # '' when Intune has what the catalog says (or it isn't known), else 'settings', 'groups' or 'settings,groups'.
    param($App, [hashtable]$Sent)
    $st = Get-WebSentStampFor $App $Sent
    if (-not $st) { return '' }
    $h = Get-WebAppSentHashes $App
    # A fingerprint that differs is checked field by field when the sent values were kept (2.38.54): a field the app
    # no longer sends, or the same Microsoft 365 apps in another order, isn't a change to send.
    $differs = {
        param($part)
        if (-not $st[$part] -or $st[$part] -eq $h[$part]) { return $false }
        if (-not $st["$($part)v"]) { return $true }
        try {
            $now = (Get-WebAppSentValues $App)[$part] | ConvertTo-Json -Depth 10 | ConvertFrom-Json
            return (@(Get-WebSentFieldDiffs -App $App -Was ($st["$($part)v"] | ConvertFrom-Json) -Now $now).Count -gt 0)
        }
        catch { return $true }
    }
    # 2.80.19: and what part s leaves out (Get-WebAppSentExtras) - from a send that kept it on, only keys both have.
    $extra = [string]$st['sx'] -and @(Get-WebSentExtraDiffs -Was ([string]$st['sx']) -Now (Get-WebAppSentExtras $App)).Count
    return (@($(if ((& $differs 's') -or $extra) { 'settings' }), $(if (& $differs 'g') { 'groups' })) | Where-Object { $_ }) -join ','
}
