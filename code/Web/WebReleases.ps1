# Intune App Catalog & Deployment
# Copyright (C) 2026 Viktor Ljuca <https://monsama.ch>
# SPDX-License-Identifier: GPL-2.0-or-later

<#
.SYNOPSIS
    Managed updates: releasing a new version of an app through a pilot
    group before everyone gets it.

    A managed app's current release is the Intune app its catalog entry
    points at (appId), installing exactly its App version. A new version:

    1. Release (Start-WebRelease): a new Intune app "<name> <version> (pilot)"
       that installs the new version and supersedes the current one
       (update), assigned Required to the pilot groups only
       (Start-WebReleaseAssign 'pilot'). Recorded in the app's releases as
       state "pilot".
    2. Promote: the pilot app gets the catalog's groups
       (Start-WebReleaseAssign 'promote'), the current app loses its own
       ('retire'), and Complete-WebPromotion renames both in Intune and
       makes the pilot app the catalog's current one. The old one stays in
       Intune (state "previous") - devices keep what they have.
    Or withdraw (Start-WebReleaseAssign 'withdraw' + Complete-WebWithdrawal):
    the pilot app loses its assignments and is deleted from Intune; pilot
    devices keep the newer version (the current release's detection counts
    newer as installed).

    The steps that change Intune run as jobs (CreateApp, TargetedAssign);
    the page runs them one after another, like Deploy and Push groups.
#>

function Global:Get-WebAppRelease {
    # Pure: an app's pilot release, or $null.
    param($App)
    return (@($App.releases) | Where-Object { $_ -and $_.state -eq 'pilot' } | Select-Object -First 1)
}

function Global:Get-WebReleaseRings {
    # The release rings: the pilot groups first, then Settings' further rings - @(@{ Name; Groups }).
    return @(@([ordered]@{ Name = 'Pilot'; Groups = @($Global:App.PilotGroups) }) + @($Global:App.ReleaseRings))
}

function Global:Get-WebReleaseDecision {
    # What the release rule says about an app's pilot release, given its install counts: @{ Action; Reason; Rule; Ring; RingCount; RingName }.
    param($App, $Pilot, $Counts)
    $rings = @(Get-WebReleaseRings)
    $rule = Get-EffectiveReleaseRule -Policy $Global:App.ReleasePolicy -App $App -Release $Pilot
    $ring = [Math]::Min([int]$Pilot.ring, $rings.Count - 1)
    $since = if ($Pilot.ringAt) { [string]$Pilot.ringAt } else { [string]$Pilot.at }
    $at = [datetime]::MinValue
    if (-not [datetime]::TryParseExact($since, 'yyyy-MM-dd HH:mm', [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::None, [ref]$at)) { $at = Get-Date }
    # Never assigned to the pilot groups, or no pilot groups and no device has it (2.38.87): it would wait for ever - it says
    # so, and that Promote gives it to everyone (as a release does by itself when there are no pilot groups).
    $none = -not ([int]$Counts.installed + [int]$Counts.failed + [int]$Counts.pending + [int]$Counts.notInstalled)
    if (-not $rule.FastTrack -and ($Pilot.unassigned -or ($none -and -not @(Get-ReleaseRingGroups -Rings $rings -Ring $ring).Count))) {
        $why = if ($Pilot.unassigned) { "It was never assigned to the pilot groups" } else { "There are no pilot groups (Settings > Releases)" }
        return @{ Action = 'promote'; Reason = "$why - no device gets it while it is in pilot. Promote gives it to everyone (the app's groups); or set pilot groups first."; Rule = $rule; Ring = $ring; RingCount = $rings.Count; RingName = [string]$rings[$ring].Name }
    }
    # A fast-track release skips the rings: one stage, then everyone.
    $count = if ($rule.FastTrack) { 1 } else { $rings.Count }
    $rArg = $(if ($rule.FastTrack) { 0 } else { $ring })
    $d = Get-ReleaseDecision -ReleasedAt $at -Now (Get-Date) -Counts $Counts -Policy $rule -Ring $rArg -RingCount $count
    # A later ring by what it added (2.73.0): the installs since it started - its minimum isn't made up by the earlier
    # rings. Failures are judged on both (sweep 2.74.0): earlier failures that recovered mustn't hide this ring's, so a
    # hold on the totals stands; a ring that added no device (its groups overlap the earlier ones) is judged on the totals.
    if (-not $rule.FastTrack -and $ring -gt 0 -and [string]$Pilot.ringBase -match '^(\d+)/(\d+)$' -and $d.Action -ne 'hold') {
        $delta = @{ installed = [Math]::Max(0, [int]$Counts.installed - [int]$Matches[1]); failed = [Math]::Max(0, [int]$Counts.failed - [int]$Matches[2]); pending = [int]$Counts.pending; notInstalled = [int]$Counts.notInstalled }
        if ($delta.installed + $delta.failed) {
            $dd = Get-ReleaseDecision -ReleasedAt $at -Now (Get-Date) -Counts $delta -Policy $rule -Ring $rArg -RingCount $count
            $d = @{ Action = $dd.Action; Reason = "This ring so far: $($dd.Reason)" }
        }
    }
    $prefix = @($(if ($rule.FastTrack) { 'Fast track.' }), $(if ($rule.Own) { "This app's own rule." })) -join ' '
    return @{ Action = $d.Action; Reason = ($(if ($prefix.Trim()) { $prefix.Trim() + ' ' }) + $d.Reason); Rule = $rule; Ring = $ring; RingCount = $rings.Count; RingName = [string]$rings[$ring].Name }
}

function Global:Get-ReleasePreflight {
    <#
      Pure (2.73.0): what to check before an own package's release goes to the pilot devices - the name its detection
      looks for against the installer's own, the product code and the uninstall command. Warnings, not refusals: an
      installer can name itself differently from what Windows lists. @() when nothing stands out.
    #>
    param($App, $Installer)
    $out = New-Object System.Collections.Generic.List[string]
    if ($App.wingetId -or -not $App.metadata -or -not $Installer -or -not $Installer.found) { return @() }
    $m = $App.metadata; $rule = $m.detectionRule
    $instName = [string]$Installer.name; $instCode = ([string]$Installer.productCode).ToUpperInvariant()
    if ($rule -and [string]$rule.Type -eq 'Script' -and [string]$rule.Script_Content -match "(?m)^\`$pattern = '((?:[^']|'')*)'; \`$want = ") {
        $pat = $Matches[1] -replace "''", "'"
        $base = Get-ListedBaseName $instName
        $hit = $false; foreach ($n in @($instName, $base) | Where-Object { $_ }) { try { if ($n -match $pat) { $hit = $true } } catch { } }
        if ($instName -and -not $hit) { $out.Add("Its detection looks for '$(ConvertFrom-InstalledNamePattern $pat)', but the new installer calls itself '$instName' - if Windows lists it under that name, the pilot devices won't detect it (0x87D1041C). Check the name after a test install, or change it in the editor (Detection).") }
    }
    if ($rule -and [string]$rule.Type -eq 'Msi' -and $instCode -and [string]$rule.Msi_ProductCode -and $instCode -ne ([string]$rule.Msi_ProductCode).ToUpperInvariant()) {
        $out.Add("The new MSI has another product code ($instCode, now $(([string]$rule.Msi_ProductCode).ToUpperInvariant())) - the release moves detection and uninstall to it. A rollback or withdraw later leaves the devices with this version undetected; detecting by name and version (editor > Detection) avoids that.")
    }
    $un = [string]$m.uninstallCommand
    if ($instCode -and $un -match '(?i)msiexec(\.exe)?\s+/x\s*"?(\{[0-9A-Fa-f-]{36}\})' -and $Matches[2].ToUpperInvariant() -ne $instCode -and -not ($rule -and [string]$rule.Type -in 'Msi', 'Script')) {
        $out.Add("Its uninstall command removes $($Matches[2].ToUpperInvariant()), the new MSI is $instCode - update the uninstall command, or it removes nothing.")
    }
    return $out.ToArray()
}

function Global:Get-WebReleaseInfo {
    # What the Release dialog shows for one app.
    param($Data)
    $catalog = Read-WebCatalogRecords
    $a = $catalog.Apps | Where-Object { $_.appName -eq [string]$Data.name } | Select-Object -First 1
    if (-not $a) { return @{ ok = $false; error = "No app called '$($Data.name)' in the catalog." } }
    $pilot = Get-WebAppRelease $a
    $latest = if ($Global:App.WingetLatest -and $a.wingetId) { [string]$Global:App.WingetLatest[([string]$a.wingetId).ToLowerInvariant()] } else { '' }
    $own = -not $a.wingetId
    $installer = if ($own) { Get-WebInstallerInfo $a.appName -SetupFile ([string]$a.setupFile) } else { $null }
    $status = if ($pilot) { Get-WebPilotStatus $pilot -App $a } else { $null }
    return @{ ok = $true; name = $a.appName; managed = [bool]$a.managedUpdates; wingetId = [string]$a.wingetId; appId = [string]$a.appId
        kind = $(if ($own) { 'package' } else { 'winget' }); installer = $installer; pilotStatus = $status
        detectionProblem = $(if ($own) { Test-VersionDetectionRule $(if ($a.metadata) { $a.metadata.detectionRule }) } else { '' })
        # Only with a newer installer in the folder (sweep 2.74.0) - the one released already was checked by the devices.
        preflight = @(@($(if ($installer -and $installer.version -and (Compare-AppVersionText ([string]$(if ($a.metadata) { $a.metadata.appVersion })) ([string]$installer.version)) -eq 1) { Get-ReleasePreflight -App $a -Installer $installer })
            # A Winget app's next version (2.75.0): winget on the device can't install it for the whole device - say so.
            $(if (-not $own -and $latest) { try { $ns = Get-WebNoMachineScope -App $a -Version $latest; if ($ns) { "$ns Its side panel: Delivery > Send as package." } } catch { } })
            # 2.80.28: what went wrong with this package here before - held, withdrawn, rolled back, not detected.
            $(Get-WebPackageIssueText $a)) | Where-Object { $_ })
        current = [string]$(if ($a.metadata) { $a.metadata.appVersion }); latest = $latest
        pilot = $(if ($pilot) { @{ version = $pilot.version; appId = $pilot.appId; at = $pilot.at; ring = [int]$pilot.ring; fastTrack = [bool]$pilot.fastTrack } } else { $null })
        previous = @(Get-WebPreviousReleases $a | ForEach-Object { @{ version = $_.version; appId = $_.appId; at = $_.at } })
        pilotGroups = @($Global:App.PilotGroups); rings = @(Get-WebReleaseRings | ForEach-Object { [ordered]@{ name = $_.Name; groups = @($_.Groups) } })
        fastTrackHours = [int]$Global:App.ReleasePolicy.FastTrackHours
        # Nowhere to go (2.38.125): no pilot groups, and the app has no groups of its own.
        inPlace = [bool](Test-WebReleaseInPlace -App $a); noGroups = [bool](Test-WebReleaseHasNoGroups $a); noGroupsWhy = $(if (Test-WebReleaseHasNoGroups $a) { Get-WebReleaseNoGroupsText -App $a -Catalog $catalog } else { '' }) }
}

function Global:Test-WebReleaseInPlace {
    # 2.41.1: a winget app with managed updates that truly nobody gets - in Intune, no group at all (not even a running
    # test group), no pilot running, and no pilot groups - takes a new version in place: the same app in Intune.
    param($App)
    if (-not ($App.managedUpdates -and $App.appId -and $App.wingetId) -or $App.retiringSince) { return $false }
    if (Test-StoreProductId ([string]$App.wingetId)) { return $false }
    if (Get-WebAppRelease $App) { return $false }
    if (@(@($App.requiredFor) + @($App.availableFor) | ForEach-Object { ([string]$_).Trim() } | Where-Object { $_ }).Count) { return $false }
    # With pilot groups a new version goes to them first - a release (also for a dependency of apps others get).
    return -not @($Global:App.PilotGroups).Count
}

function Global:Test-WebReleaseHasNoGroups {
    # No pilot groups and no Required or Available group of the app's own (2.38.125): a release would go to everyone
    # at once - to nobody here. It was made in Intune all the same, and then "giving it the app's groups" failed.
    param($App, $Catalog)
    # Its own groups - not its test group (2.40.1: a running test made an app with no groups look like it had one).
    $test = [string]$(if ((Get-WebAppTestGroup $App).Running) { (Get-WebAppTestGroup $App).Name })
    $own = @(@($App.requiredFor) + @($App.availableFor) | ForEach-Object { ([string]$_).Trim() } | Where-Object { $_ -and $_ -ine $test })
    # A dependency without groups of its own (2.40.1): never released - also with pilot groups (the apps that depend on it
    # would still name the old Intune app). It was refused only without pilot groups.
    if (-not $own.Count) {
        if (-not $Catalog) { $Catalog = Read-WebCatalogRecords }
        $name = [string]$App.appName
        if (@(@($Catalog.Apps) | Where-Object { $_.metadata -and (@($_.metadata.dependencies) | Where-Object { ([string]$_) -ieq $name }) }).Count) { return $true }
    }
    if (@($Global:App.PilotGroups | Where-Object { ([string]$_).Trim() }).Count) { return $false }
    return -not $own.Count
}

function Global:Get-WebReleaseNoGroupsText {
    # Why a release can't go anywhere (2.38.133). A dependency of other apps needs no groups - but a release is a new
    # Intune app, and the apps that depend on it would still name the old one: it is updated in place instead.
    param($App, $Catalog)
    if (-not $Catalog) { $Catalog = Read-WebCatalogRecords }
    $name = [string]$App.appName
    $dependents = @(@($Catalog.Apps) | Where-Object { $_.metadata -and (@($_.metadata.dependencies) | Where-Object { ([string]$_) -ieq $name }) } | ForEach-Object { [string]$_.appName })
    if ($dependents.Count) { return "$name is a dependency of $($dependents -join ', ') and has no groups of its own - a release would be a new app in Intune, and they would still depend on the old one. Turn off managed updates for it, then update it in place: Replace package (More menu) after changing its version." }
    return "$name has no Required or Available groups, and there are no pilot groups - the new version would go to nobody. Add its groups (the editor's Assignments) or pilot groups (Settings > Releases) first."
}

function Global:Start-WebRelease {
    # Step 1: the new version as a new Intune app superseding the current one (CreateApp, Create mode).
    param($Data)
    if (-not (Test-GraphCredentialsConfigured -Quiet)) { return @{ ok = $false; error = 'Set up the connection in Settings first.' } }
    $catalog = Read-WebCatalogRecords
    $name = [string]$Data.name
    $version = ([string]$Data.version).Trim()
    $a = $catalog.Apps | Where-Object { $_.appName -eq $name } | Select-Object -First 1
    if (-not $a) { return @{ ok = $false; error = "'$name' is no longer in the catalog." } }
    if (-not $a.managedUpdates) { return @{ ok = $false; error = "$name doesn't have managed updates - turn them on first (More > Managed updates)." } }
    $own = -not $a.wingetId
    if (-not $a.appId) { return @{ ok = $false; error = "$name isn't in Intune yet - Deploy it first; that is its first release." } }
    if (Get-WebAppRelease $a) { return @{ ok = $false; error = "$name already has a version in pilot - promote or withdraw it first." } }
    # Being retired (2.38.42): a new version would supersede what is being uninstalled.
    if ($a.retiringSince) { return @{ ok = $false; error = "$name is being retired - finish or undo the retirement (More > Retire) before releasing a new version." } }
    if (-not (Test-ReleaseVersionText $version)) { return @{ ok = $false; error = "'$version' isn't a version a release can pin (letters, digits and . - + _)." } }
    if (Test-WebReleaseHasNoGroups $a) { return @{ ok = $false; error = (Get-WebReleaseNoGroupsText -App $a -Catalog $catalog) } }
    $current = [string]$(if ($a.metadata) { $a.metadata.appVersion })
    if ($version -eq $current) { return @{ ok = $false; error = "$name is at $version already." } }
    # The version in Intune now becomes the rollback target (sweep 2.79.0): one the catalog can't keep as a release (empty,
    # or with a space) was dropped on the next read - no rollback, and cleanup and retire no longer knew that Intune app.
    # None at all (2.79.3): an app that installed winget's newest until now - its first release goes on (nothing to roll back to).
    if ($current -and -not (Test-ReleaseVersionText $current)) { return @{ ok = $false; error = "$name's App version ('$current') isn't one a release can keep - set it to the version in Intune now (the editor, Updates), then release." } }
    # A Winget version whose installer is gone would fail on every pilot device - not released.
    if (-not $own -and -not $Global:App.TestGraph) {
        $dl = Test-WebPinnedDownload -WingetId $a.wingetId -Version $version
        if ($dl.status -in 'gone', 'notinwinget') { return @{ ok = $false; error = "Not released: $($dl.text)" } }
    }
    # No pilot groups: the release goes to everyone at once (2.38.41) - the page and the nightly run promote it right after.
    # Delivered as a package (2.58.0): this version's package - built first (the release follows on once it is), or used.
    $asPackage = $null
    if (-not $own -and [string]$a.delivery -eq 'package') {
        $dp = Get-WebDeliveryPackage -App $a -Version $version
        if (-not $dp.ok) { return @{ ok = $false; error = "Not released: $($dp.error) Its delivery can go back to winget (its page, Settings)." } }
        if (-not $dp.built) { return (Start-WebDeliveryBuild -App $a -Version $version -Then @{ kind = 'release'; data = $Data }) }
        $asPackage = $dp
    }
    if (-not $own -and -not $asPackage) { [void](Initialize-SharedWingetPackage) }
    $pkg = if ($asPackage) { @{ Found = $true; Path = [string]$asPackage.path } } else { Resolve-AppPackagePath -AppName $a.appName -Uncommon $own -PackagePath $a.packagePath }
    if (-not $pkg.Found) { return @{ ok = $false; error = $(if ($own) { "$name has no package to upload - upload the new installer in its editor (App) - this release then builds and sends it." } else { "The shared Winget package (init.intunewin) isn't built yet - Settings > Storage builds it." }) } }
    $defaults = $null
    $m = $a.metadata
    if (-not $m) { $defaults = Get-DefaultAppMetadata -AppName $a.appName -WingetId $a.wingetId -Uncommon $own; $m = $defaults }
    if ($own) { $why = Test-VersionDetectionRule $m.detectionRule; if ($why) { return @{ ok = $false; error = "${name}: $why" } } }
    # Its MSIX package family too (2.80.19) - the release's detection kept the MSIX check only with it.
    $next = [pscustomobject]@{ managedUpdates = $true; wingetId = $a.wingetId; appName = $a.appName; detectedName = $a.detectedName; msixFamily = [string]$a.msixFamily; metadata = $m.PSObject.Copy() }
    $next.metadata.appVersion = $version
    [void](Set-ManagedAppPin $next -ProductCode ([string]$Data.productCode))
    # Commands edited by hand aren't re-pinned - such a release would install the old version and still count as installed.
    $notPinned = Test-ReleasePinned -Metadata $next.metadata -Version $version -Winget (-not $own)
    if ($notPinned) { return @{ ok = $false; error = "Not released: $notPinned" } }
    $resultPath = Join-Path $env:TEMP (".intunepkg_createapp_result_" + [guid]::NewGuid().ToString('N') + ".json")
    $config = New-WebCreateAppConfig -Catalog $catalog -App $a -Metadata $next.metadata -Defaults $null -PackagePath $pkg.Path -ResultPath $resultPath
    $config.Mode = 'Create'; $config.ExistingAppId = ''
    $config.AppName = "$($a.appName) $version (pilot)"
    # As a package: its script installs the installer packed with it - the catalog keeps its winget commands.
    if ($asPackage) { $config.InstallCommand = Get-WingetPackageInstallCommand }
    # Supersedes the current release (update: devices that have it get this one) - and, since 2.38.42, what the catalog's
    # app supersedes and its own earlier releases, with its Featured flag: once promoted, this is the app, and before
    # the promotion dropped both (Checks showed them, Changes to send didn't).
    $sup = @([pscustomobject]@{ appId = [string]$a.appId; type = 'update' })
    $catSup = if ($a.metadata) { Get-WebSupersedenceWithReleases -App $a -Supersedes $a.metadata.supersedes }
    foreach ($x in @($catSup)) { if ($x -and $x.appId -and @($sup | Where-Object { ([string]$_.appId).ToLowerInvariant() -eq ([string]$x.appId).ToLowerInvariant() }).Count -eq 0) { $sup += [pscustomobject]@{ appId = [string]$x.appId; type = $(if ([string]$x.type) { [string]$x.type } else { 'update' }) } } }
    $config.Supersedence = $sup
    $config.IsFeatured = $(if ($a.metadata -and $null -ne $a.metadata.isFeatured) { [bool]$a.metadata.isFeatured } else { $null })
    $busy = Enter-WebAppBusy -Name $a.appName -What "releasing $version"
    if ($busy) { return @{ ok = $false; error = $busy } }
    # Asked again now that it is ours (2.38.42): the winget check above can take a while, and a release started
    # meanwhile (the nightly run, another admin) would otherwise get a second pilot app in Intune.
    $again = (Read-WebCatalogRecords).Apps | Where-Object { $_.appName -eq $name } | Select-Object -First 1
    if (-not $again -or (Get-WebAppRelease $again) -or [string]$again.appId -ne [string]$a.appId) { Exit-WebAppBusy $a.appName; return @{ ok = $false; error = "$name changed while this release was prepared (a version is in pilot now, or it was sent again) - open Release again." } }
    $started = Start-WebStepJob -ScriptContent $Global:App.EmbeddedCreateAppScript -Name 'createapp' -ConfigJson (ConvertTo-CreateAppConfigJson -Config $config) -ResultPath $resultPath -Kind "Release $name $version" -BusyApp $a.appName `
        -After @{ Kind = 'release'; AppName = $a.appName; Version = $version; FastTrack = [bool]$Data.fastTrack
            # The package this release uploads (2.38.66) - once promoted it is the app's; Replace package compares with it.
            PackageStamp = $(if ($own) { Get-WebPackageStamp $pkg.Path } else { '' })
            # ...and what it was built from (sweep 2.78.0): noted as uploaded, as a send does - else a rebuild of the same
            # files later counted as a new package (Replace package offered, a withdrawn pilot's files under the app).
            PackageSource = $(if ($own) { $st = Get-WebPackageStamp $pkg.Path; $sr = (Read-WebPackageSources)[(Get-SafeFileNameForApp -Name $a.appName)]; if ($st -and $sr -and $sr.built -eq $st) { [string]$sr.source } else { '' } } else { '' })
            # What the server does next (2.38.42): the pilot groups - or, with none, everyone (promote and retire).
            Flow = $(if (@(Get-ReleaseRingGroups -Rings @(Get-WebReleaseRings) -Ring 0).Count) { 'pilot' } else { 'promote' })
            # The installer's own code when the rule has none (sweep 2.72.0: detected by name and version) - kept with the release.
            ProductCode = $(if ($own) { $pc = [string]$next.metadata.detectionRule.Msi_ProductCode; if (-not $pc) { try { $pc = [string](Get-WebInstallerInfo $a.appName -SetupFile ([string]$a.setupFile)).productCode } catch { $pc = '' } }; $pc } else { '' })
            Delivery = $(if ($asPackage) { 'package' } else { '' }) }
    if ($started.ok) { Write-Log "[INFO] Releasing $name $version to pilot$(if ($Data.fastTrack) { ' on the fast track' }) (a new app superseding $current)..." }
    return $started
}

function Global:Complete-WebRelease {
    # After step 1: the new app is the pilot release.
    param([hashtable]$After, $Result)
    $newId = [string]$Result.appId
    if ($newId -notmatch '^[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}$') { return @{ ok = $false; error = 'The release step did not report the new app''s ID.' } }
    $version = [string]$After.Version
    $code = [string]$After.ProductCode
    $fast = [bool]$After.FastTrack
    $stampNow = [string]$After.PackageStamp
    $have = (Read-WebCatalogRecords).Apps | Where-Object { $_.appName -eq $After.AppName } | Select-Object -First 1
    $other = if ($have) { Get-WebAppRelease $have }
    if ($other -and [string]$other.appId -ne $newId) { return @{ ok = $false; error = "$($After.AppName) has another version in pilot ($($other.version)) - the new app $newId is in Intune but not recorded; delete it there." } }
    [void](Update-WebCatalogApp -Name $After.AppName -Change {
            param($app)
            $now = (Get-Date).ToString('yyyy-MM-dd HH:mm', [Globalization.CultureInfo]::InvariantCulture)
            $app.releases = @(@($app.releases) | Where-Object { $_.state -ne 'pilot' }) + @([pscustomobject]@{ version = $version; appId = $newId; state = 'pilot'; at = $now; productCode = $code; ring = 0; delivery = [string]$After.Delivery; ringAt = $now; fastTrack = $fast; unassigned = $true })
            $app.blockedVersions = @(@($app.blockedVersions) | Where-Object { $_ -and [string]$_ -ne $version })
            # The built package is now the pilot version's: not "newer than the one in Intune" - in pilot Replace package
            # is refused, once promoted it is the one in Intune (2.38.66: the flag stayed on for good).
            if ($stampNow) { $app.packageStamp = $stampNow }
        }.GetNewClosure())
    try { Set-WebSentTime -Name ([string]$After.AppName) -Part p } catch { }
    if ($After.PackageSource) { try { $ps = Read-WebPackageSources; $pk = Get-SafeFileNameForApp -Name ([string]$After.AppName); if ($ps.ContainsKey($pk)) { $ps[$pk].sent = [string]$After.PackageSource; Save-WebPackageSources $ps } } catch { Write-Log "[WARN] Couldn't note what $($After.AppName)'s package was built from: $($_.Exception.Message)" } }
    Write-Log "[OK] $($After.AppName) $version is in Intune as a pilot release (App ID $newId)."
    return @{ ok = $true; assignPilot = $true; appId = $newId }
}

function Global:Start-WebReleaseAssign {
    <#
      Assignments for a release step (TargetedAssign - exactly these groups):
        pilot     the pilot app: Required to the groups of its ring (the pilot groups, and the rings before)
        advance   the pilot app: Required to the next ring's groups too (Complete-WebAdvance records it)
        promote   the pilot app: the catalog's groups
        retire    the current app: none (its devices are now the pilot app's)
        withdraw  the pilot app: none
    #>
    param($Data)
    if (-not (Test-GraphCredentialsConfigured -Quiet)) { return @{ ok = $false; error = 'Set up the connection in Settings first.' } }
    $a = (Read-WebCatalogRecords).Apps | Where-Object { $_.appName -eq [string]$Data.name } | Select-Object -First 1
    if (-not $a) { return @{ ok = $false; error = "'$($Data.name)' is no longer in the catalog." } }
    $pilot = Get-WebAppRelease $a
    $step = [string]$Data.step
    $rings = @(Get-WebReleaseRings)
    $none = @{ Required = @(); Available = @(); Uninstall = @(); Exclude = @() }
    switch ($step) {
        'pilot' { if (-not $pilot) { return @{ ok = $false; error = "$($a.appName) has no pilot release." } }; $id = $pilot.appId; $g = @{ Required = @(Get-ReleaseRingGroups -Rings $rings -Ring ([int]$pilot.ring)); Available = @(); Uninstall = @(); Exclude = @($a.excludeFor) }; $label = "Assign $($a.appName) $($pilot.version) to pilot" }
        'advance' {
            if (-not $pilot) { return @{ ok = $false; error = "$($a.appName) has no pilot release." } }
            $nextRing = [int]$pilot.ring + 1
            if ($nextRing -ge $rings.Count) { return @{ ok = $false; error = "$($a.appName) $($pilot.version) is in the last ring - promote it to everyone." } }
            $id = $pilot.appId; $g = @{ Required = @(Get-ReleaseRingGroups -Rings $rings -Ring $nextRing); Available = @(); Uninstall = @(); Exclude = @($a.excludeFor) }; $label = "Give $($a.appName) $($pilot.version) to $($rings[$nextRing].Name)"
        }
        'promote' { if (-not $pilot) { return @{ ok = $false; error = "$($a.appName) has no pilot release." } }; $id = $pilot.appId; $g = @{ Required = @($a.requiredFor); Available = @($a.availableFor); Uninstall = @($a.uninstallFor); Exclude = @($a.excludeFor) }; $label = "Promote $($a.appName) $($pilot.version)" }
        'retire' {
            if (-not $a.appId) { return @{ ok = $false; error = "$($a.appName) has no current release." } }
            # In a flow (2.38.42): only the release that was current when it started - another admin or the nightly run
            # may have promoted meanwhile, and taking the groups off the new current one would leave it assigned to nobody.
            if ($Data.expectAppId -and [string]$a.appId -ne [string]$Data.expectAppId) { return @{ ok = $false; error = "$($a.appName)'s current release changed while this ran - its groups were left as they are." } }
            $id = $a.appId; $g = $none; $label = "Retire $($a.appName) $(if ($a.metadata) { $a.metadata.appVersion })" }
        'rollback' {
            if ($pilot) { return @{ ok = $false; error = "$($a.appName) has a version in pilot - promote or withdraw it first." } }
            $back = @(Get-WebPreviousReleases $a) | Select-Object -Last 1
            if (-not $back) { return @{ ok = $false; error = "$($a.appName) has no earlier release to go back to." } }
            $id = $back.appId; $g = @{ Required = @($a.requiredFor); Available = @($a.availableFor); Uninstall = @($a.uninstallFor); Exclude = @($a.excludeFor) }; $label = "Roll $($a.appName) back to $($back.version)"
        }
        'withdraw' { if (-not $pilot) { return @{ ok = $false; error = "$($a.appName) has no pilot release." } }; $id = $pilot.appId; $g = $none; $label = "Withdraw $($a.appName) $($pilot.version)" }
        default { return @{ ok = $false; error = 'Unknown release step.' } }
    }
    $resultPath = Join-Path $env:TEMP (".intunepkg_assign_result_" + [guid]::NewGuid().ToString('N') + ".json")
    $config = @{
        TenantId = $Global:App.GraphTenantId; ClientId = $Global:App.GraphClientId; CertificateThumbprint = $Global:App.GraphCertificateThumbprint
        AppId = $id; AppName = $a.appName
        RequiredGroups = @($g.Required); AvailableGroups = @($g.Available); UninstallGroups = @($g.Uninstall); ExcludeGroups = @($g.Exclude)
        FilterName = [string]$a.assignmentFilter; FilterMode = [string]$a.assignmentFilterMode
        CreateMissingGroups = ($step -in 'pilot', 'advance'); OutputResultPath = $resultPath
        # What the device shows (2.38.109): the app's own choice over Settings' - on every Required assignment.
        Notifications = (Get-WebAppNotifications $a)
        # Install deadline, restart grace period, notifications (Settings > Managed updates) on the Required assignments.
        # Promoted (it supersedes the version before): Company Portal installs are updated as well.
        AvailableSettings = $(if ($step -eq 'promote') { Get-ReleaseAvailableSettings } else { $null })
        RequiredSettings = $(if ($step -in 'pilot', 'advance', 'promote', 'rollback') { Get-ReleaseAssignmentSettings -Policy $Global:App.ReleasePolicy -FastTrack ([bool]($pilot -and $pilot.fastTrack -and $step -ne 'rollback')) -NowUtc ([datetime]::UtcNow) } else { $null })
    }
    # Assigned to nobody (2.38.42): a pilot with no groups would wait for ever, a promote without the app's groups
    # (they live only in the portal, or weren't read) would leave every version assigned to nobody once 'retire' runs.
    if ($step -in 'pilot', 'advance' -and -not @($g.Required).Count) { return @{ ok = $false; error = "There are no pilot groups for $($a.appName) $($pilot.version) - promote it instead: it goes to everyone (Settings > Releases sets pilot groups)." } }
    if ($step -in 'promote', 'rollback' -and -not (@($g.Required).Count + @($g.Available).Count)) { return @{ ok = $false; error = "$($a.appName) has no Required or Available groups in the catalog - $(if ($step -eq 'promote') { 'promoting' } else { 'rolling back' }) would leave it assigned to nobody. Add its groups (the editor's Assignments) first." } }
    $gid = Add-WebGroupIdsToConfig $config; if ($gid) { return @{ ok = $false; error = $gid } }
    # The pilot assignment done: the release is no longer waiting for it.
    $after = if ($step -eq 'pilot') { @{ Kind = 'pilotassigned'; AppName = [string]$a.appName; AppId = [string]$id } } else { @{} }
    # Part of a flow (2.38.42): the server starts the next step and the completion itself - see Complete-WebReleaseFlow.
    if ($Data.flow) { $after = @{ Kind = 'flow'; Flow = [string]$Data.flow; AppName = [string]$a.appName; Step = $step; AppId = [string]$id; Then = @(@($Data.then) | Where-Object { $_ }); ExpectAppId = [string]$Data.expectAppId } }
    # A flow's later steps share the hold its first step took - the app stays reserved for the whole flow.
    $busy = Enter-WebAppBusy -Name $a.appName -What $label -Shared:([bool]$Data.shared)
    if ($busy) { return @{ ok = $false; error = $busy } }
    return (Start-WebStepJob -BusyApp $a.appName -ScriptContent $Global:App.EmbeddedTargetedAssignScript -Name 'targetedassign' -ConfigJson ($config | ConvertTo-Json -Depth 6) -ResultPath $resultPath -Kind $label -Apps @([string]$a.appName) -After $after)
}

function Global:Get-WebReleaseFlowSteps {
    # Pure: the assignment steps of a release flow, in order. Its completion (Complete-WebReleaseFlow) follows the last.
    param([string]$Flow)
    switch ($Flow) {
        'promote' { return @('promote', 'retire') }
        'rollback' { return @('rollback', 'retire') }
        'withdraw' { return @('withdraw') }
        'advance' { return @('advance') }
        'pilot' { return @('pilot') }
    }
    return @()
}

function Global:Get-WebMsiFlowRisk {
    <#
      2.73.0: withdrawing or rolling back an own MSI package detected by its product code, when the two versions have
      different codes: the devices with the newer one aren't detected by the older one's rule - still in its groups, Intune
      installs the older MSI over it and that fails (a downgrade). '' when there is no such risk.
    #>
    param($App, [string]$Flow)
    if ($App.wingetId -or -not $App.metadata -or -not $App.metadata.detectionRule -or [string]$App.metadata.detectionRule.Type -ne 'Msi') { return '' }
    $rule = ([string]$App.metadata.detectionRule.Msi_ProductCode).ToUpperInvariant()
    $other = ''
    if ($Flow -eq 'withdraw') { $p = Get-WebAppRelease $App; if ($p) { $other = ([string]$p.productCode).ToUpperInvariant() } }
    elseif ($Flow -eq 'rollback') { $prev = @(Get-WebPreviousReleases $App) | Select-Object -Last 1; if ($prev) { $other = ([string]$prev.productCode).ToUpperInvariant() } }
    if (-not $rule -or -not $other -or $rule -eq $other) { return '' }
    # Said the right way round (sweep 2.74.0): the newer version's code is the one devices have.
    $msg = if ($Flow -eq 'withdraw') { "the pilot version has another one ($other, not $rule)" } else { "the version it goes back to has another one ($other, not $rule) than the version devices have now" }
    return "$($App.appName) is detected by its MSI product code, and $($msg): devices with the newer version aren't detected afterwards - in its groups, Intune installs the older MSI over it, and that fails. Switch its detection to name and version first (editor > Detection > Detect by name and version instead) - then the newer one counts as installed."
}

function Global:Start-WebReleaseFlow {
    <#
      A release flow as one thing the server runs to the end (2.38.42): its assignment steps one after the other, then
      the catalog change (Complete-WebPromotion, -Withdrawal, -Advance, -Rollback). Before, the page started each step
      and the completion - a reload or a closed tab in between left Intune changed and the catalog behind. The page
      follows the steps (a poll's after.nextJob); with no page, the orphan completion carries it on.
    #>
    param($Data)
    $flow = [string]$Data.flow
    $steps = @(Get-WebReleaseFlowSteps $flow)
    if (-not $steps.Count) { return @{ ok = $false; error = 'Unknown release flow.' } }
    $a = (Read-WebCatalogRecords).Apps | Where-Object { $_.appName -eq [string]$Data.name } | Select-Object -First 1
    if (-not $a) { return @{ ok = $false; error = "'$($Data.name)' is no longer in the catalog." } }
    if ($flow -in 'withdraw', 'rollback') { $risk = Get-WebMsiFlowRisk -App $a -Flow $flow; if ($risk) { Write-Log "[WARN] $risk" } }
    return (Start-WebReleaseAssign @{ name = $a.appName; step = $steps[0]; flow = $flow; then = @($steps | Select-Object -Skip 1); expectAppId = [string]$a.appId })
}

function Global:Complete-WebReleaseFlow {
    <#
      After one step of a flow: the next one started (sharing the app's hold), or - after the last - the catalog
      change. -Failed: the step failed; only a failed 'retire' still completes (the old release keeps its groups,
      said in the result), any other failure ends the flow with nothing else changed.
    #>
    param([hashtable]$After, [switch]$Failed, [string]$FailedError)
    $name = [string]$After.AppName
    $retireError = ''
    if ($Failed) {
        if ([string]$After.Step -ne 'retire') { return @{ ok = $false; error = $FailedError } }
        $retireError = $(if ($FailedError) { $FailedError } else { 'the step failed' })
    }
    elseif ([string]$After.Step -eq 'pilot') {
        $id = [string]$After.AppId
        [void](Update-WebCatalogApp -Name $name -Change { param($app) foreach ($r in @($app.releases)) { if ($r -and [string]$r.appId -eq $id) { $r.unassigned = $false } } }.GetNewClosure())
    }
    $then = @(@($After.Then) | Where-Object { $_ })
    if (-not $Failed -and $then.Count) {
        $next = Start-WebReleaseAssign @{ name = $name; step = $then[0]; flow = [string]$After.Flow; then = @($then | Select-Object -Skip 1); expectAppId = [string]$After.ExpectAppId; shared = $true }
        if ($next.ok) { return @{ ok = $true; nextJob = [string]$next.job; nextStep = [string]$then[0] } }
        # Taking the groups off the old release is the one step a flow finishes without.
        if ([string]$then[0] -ne 'retire') { Write-Log "[WARN] $($name): the next step ($($then[0])) couldn't start: $($next.error)"; return @{ ok = $false; error = [string]$next.error } }
        $retireError = [string]$next.error
    }
    $done = switch ([string]$After.Flow) {
        'promote' { Complete-WebPromotion @{ name = $name } }
        'rollback' { Complete-WebRollback @{ name = $name } }
        'withdraw' { Complete-WebWithdrawal @{ name = $name } }
        'advance' { Complete-WebAdvance @{ name = $name } }
        default { @{ ok = $true } }
    }
    if ($retireError) { Write-Log "[WARN] $($name): the old release kept its groups - $retireError" }
    $out = @{ flowDone = $true; flow = [string]$After.Flow; retireFailed = [bool]$retireError; retireError = $retireError }
    foreach ($k in @($done.Keys)) { $out[$k] = $done[$k] }
    # 2.58.0: a release just given to a ring (the pilot groups, or the next ring) - its devices asked to check in now.
    if ($done.ok -ne $false -and [string]$After.Flow -in 'pilot', 'advance' -and $Global:App.ReleasePolicy.SyncPilot) {
        # Done once the catalog lock is let go (Complete-WebSyncAfterFlow) - up to a few hundred Graph calls.
        $out.syncApp = $name
    }
    return $out
}

function Global:Complete-WebSyncAfterFlow {
    # After a flow's completion, outside the catalog lock: its ring's devices asked to check in (-Out: the flow's answer).
    param($Out)
    if (-not ($Out -is [System.Collections.IDictionary]) -or -not $Out.syncApp) { return }
    $name = [string]$Out.syncApp; $Out.Remove('syncApp')
    try { $sync = Invoke-WebSyncReleaseDevices -Name $name; $Out.synced = [int]$sync.synced; if (-not $sync.ok) { $Out.syncError = [string]$sync.error; Write-Log "[WARN] $($name): $($sync.error)" } }
    catch { Write-Log "[WARN] $($name): the ring's devices couldn't be synced: $($_.Exception.Message)" }
}

function Global:Complete-WebAdvance {
    # After 'advance': the pilot release is in the next ring from now (the rule's days count again from here).
    param($Data)
    $a = (Read-WebCatalogRecords).Apps | Where-Object { $_.appName -eq [string]$Data.name } | Select-Object -First 1
    if (-not $a) { return @{ ok = $false; error = "'$($Data.name)' is no longer in the catalog." } }
    $pilot = Get-WebAppRelease $a
    if (-not $pilot) { return @{ ok = $false; error = "$($a.appName) has no pilot release." } }
    $rings = @(Get-WebReleaseRings)
    $next = [Math]::Min([int]$pilot.ring + 1, $rings.Count - 1)
    $pilot.ring = $next; $pilot.ringAt = (Get-Date).ToString('yyyy-MM-dd HH:mm', [Globalization.CultureInfo]::InvariantCulture)
    # The counts it enters the ring with (2.73.0): the new ring is judged by what is added from here - the earlier rings'
    # installs no longer make up its minimum, nor water its failures down. Not read: judged on the totals, as before.
    $id = [string]$pilot.appId; $base = ''
    try { $sum = Get-WebReleaseCounts $id; if ($sum.ok) { $base = "$([int]$sum.counts.installed)/$([int]$sum.counts.failed)" } } catch { $base = '' }
    $pilot | Add-Member -NotePropertyName ringBase -NotePropertyValue $base -Force
    Write-WebAppFile -App $a
    Write-Log "[OK] $($a.appName) $($pilot.version) is in ring $($next + 1) of $($rings.Count) ($($rings[$next].Name)) now."
    return @{ ok = $true; ring = $next; ringName = [string]$rings[$next].Name; version = [string]$pilot.version }
}

function Global:Rename-WebIntuneApp {
    # Renames one Win32 app in Intune; '' when it worked, else the reason.
    param([string]$AppId, [string]$Name)
    $read = Invoke-WebGraph -Permission 'DeviceManagementApps.ReadWrite.All' -Action {
        param($Graph)
        [void](& $Graph "https://graph.microsoft.com/beta/deviceAppManagement/mobileApps/$AppId" 'PATCH' @{ '@odata.type' = '#microsoft.graph.win32LobApp'; displayName = $Name })
        $true
    }
    return $(if ($read.ok) { '' } else { [string]$read.error })
}

function Global:Complete-WebPromotion {
    <#
      After 'promote' and 'retire': the pilot app is the current release -
      named as the catalog names the app, its App ID and version in the
      catalog (commands and detection pinned to it) - and the old one is
      kept as "previous", renamed "<name> <version> (superseded)".
    #>
    param($Data)
    $catalog = Read-WebCatalogRecords
    $a = $catalog.Apps | Where-Object { $_.appName -eq [string]$Data.name } | Select-Object -First 1
    if (-not $a) { return @{ ok = $false; error = "'$($Data.name)' is no longer in the catalog." } }
    $pilot = Get-WebAppRelease $a
    if (-not $pilot) { return @{ ok = $false; error = "$($a.appName) has no pilot release." } }
    $oldId = [string]$a.appId
    $oldVersion = [string]$(if ($a.metadata) { $a.metadata.appVersion })
    $notes = New-Object System.Collections.Generic.List[string]
    $why = Rename-WebIntuneApp -AppId $pilot.appId -Name $a.appName
    if ($why) { $notes.Add("The new release keeps its pilot name in Intune ($why) - rename it to '$($a.appName)' there.") }
    if ($oldId) {
        $why = Rename-WebIntuneApp -AppId $oldId -Name "$($a.appName) $oldVersion (superseded)"
        if ($why) { $notes.Add("The old release keeps its name in Intune ($why).") }
    }
    $undo = New-WebUndo "Promote $($a.appName) $($pilot.version)"
    if (-not $a.metadata) { $a.metadata = Get-DefaultAppMetadata -AppName $a.appName -WingetId $a.wingetId -Uncommon $false }
    $oldCode = [string]$(if ($a.metadata.detectionRule) { $a.metadata.detectionRule.Msi_ProductCode })
    # Detected by name and version (no product code in the rule - sweep 2.79.0): the code from its uninstall command, or a
    # rollback had none to put back and kept the newer MSI's /x {code} for the old version.
    if (-not $oldCode -and [string]$a.metadata.uninstallCommand -match '(?i)msiexec(?:\.exe)?"?\s+/x\s*"?(\{[0-9A-F-]{36}\})') { $oldCode = $Matches[1] }
    $a.metadata.appVersion = [string]$pilot.version
    [void](Set-ManagedAppPin $a -ProductCode ([string]$pilot.productCode))
    $kept = @(@($a.releases) | Where-Object { $_.state -ne 'pilot' })
    if ($oldId) { $kept += [pscustomobject]@{ version = $oldVersion; appId = $oldId; state = 'previous'; at = (Get-Date).ToString('yyyy-MM-dd HH:mm', [Globalization.CultureInfo]::InvariantCulture); productCode = $oldCode; delivery = [string]$a.deliverySent } }
    $a.releases = $kept
    $a.appId = [string]$pilot.appId
    # How Intune delivers it now (2.58.0): as the promoted release was sent - a rollback goes back to the old one's.
    Set-WebAppField -App $a -Name 'deliverySent' -Value ([string]$pilot.delivery)
    Set-WebAppField -App $a -Name 'deliveryVersion' -Value $(if ([string]$pilot.delivery -eq 'package') { [string]$pilot.version } else { '' })
    Write-WebAppFile -App $a -Undo $undo
    # No Undo here: Intune has already moved the assignments and renamed the apps - an Undo of the catalog alone would point it at the wrong app. Roll back (or promote again) instead.
    Clear-WebIntuneCaches
    # The promotion gave the new release the catalog's groups (2.38.93): that is what Intune has now - and what was sent
    # before (the settings) follows the app to its new App ID.
    # Settings sent while it was in pilot (sweep 2.79.1) went to the old app only - the new release has the catalog's from
    # when it was made: not noted as sent on it, they stay under Changes to send.
    $sentInPilot = $false
    try {
        $st = (Read-WebSentStamps)[(Get-SafeFileNameForApp -Name $a.appName)]
        $relAt = [datetime]::MinValue; $sentAt = [datetime]::MinValue
        if ($st -and [string]$st.st -and [datetime]::TryParseExact([string]$pilot.at, 'yyyy-MM-dd HH:mm', [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::AssumeLocal, [ref]$relAt) -and
            [datetime]::TryParse([string]$st.st, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind, [ref]$sentAt)) { $sentInPilot = $sentAt.ToUniversalTime() -ge $relAt.ToUniversalTime() }
    } catch { }
    try { Move-WebSentStamp -Name $a.appName -AppId $a.appId -ForgetSettings:$sentInPilot } catch { Write-Log "[WARN] Couldn't note what $($a.appName) has in Intune now: $($_.Exception.Message)" }
    if ($sentInPilot) { $notes.Add("Settings sent while it was in pilot went to the old release only - send its settings again (Changes to send).") }
    Write-Log "[OK] $($a.appName) $($pilot.version) promoted: it is the current release now (App ID $($pilot.appId)); $oldVersion is kept as superseded."
    return @{ ok = $true; version = $pilot.version; notes = $notes.ToArray() }
}

function Global:Complete-WebWithdrawal {
    # After 'withdraw': the pilot app is deleted from Intune and dropped from the catalog.
    param($Data)
    $catalog = Read-WebCatalogRecords
    $a = $catalog.Apps | Where-Object { $_.appName -eq [string]$Data.name } | Select-Object -First 1
    if (-not $a) { return @{ ok = $false; error = "'$($Data.name)' is no longer in the catalog." } }
    $pilot = Get-WebAppRelease $a
    if (-not $pilot) { return @{ ok = $false; error = "$($a.appName) has no pilot release." } }
    $id = [string]$pilot.appId
    # Its own relationships first (2.38.129): the pilot supersedes the current version, and Intune refuses to delete an
    # app with a supersedence of its own (400 Bad Request) - it stayed, without groups, and "withdrawn" showed an error.
    $del = Invoke-WebGraph -Permission 'DeviceManagementApps.ReadWrite.All' -Action {
        param($Graph)
        try { [void](& $Graph "https://graph.microsoft.com/beta/deviceAppManagement/mobileApps/$id/updateRelationships" 'POST' @{ relationships = @() }) } catch { }
        [void](& $Graph "https://graph.microsoft.com/beta/deviceAppManagement/mobileApps/$id" 'DELETE'); $true }
    # Deleted from Intune: forgotten. Not deleted (2.38.33): kept as a withdrawn ('rolledback') release without groups - forgetting it made
    # it "In Intune, not in the catalog", and Add to catalog a second entry; Delete old versions removes it later.
    if ($del.ok) { $a.releases = @(@($a.releases) | Where-Object { $_.state -ne 'pilot' }); Remove-WebSupersedesIds -App $a -Ids @($id) }
    else { foreach ($r in @($a.releases | Where-Object { $_.state -eq 'pilot' })) { $r.state = 'rolledback'; $r | Add-Member -NotePropertyName unassigned -NotePropertyValue $true -Force } }
    # Not released again by itself (the nightly run) - Release new version by hand still can.
    $a.blockedVersions = @(@($a.blockedVersions) + [string]$pilot.version | Where-Object { $_ } | Select-Object -Unique)
    Write-WebAppFile -App $a
    Clear-WebIntuneCaches
    # 2.80.28: kept as a known problem of its package - said before the next release and on its page.
    Add-WebPackageIssue -App $a -Kind 'withdrawn' -Version ([string]$pilot.version) -Text $(if ([string]$Data.why) { "$($pilot.version) withdrawn: $($Data.why)" } else { "$($pilot.version) withdrawn from pilot." })
    Write-Log "[OK] $($a.appName) $($pilot.version) withdrawn$(if (-not $del.ok) { " - but it couldn't be deleted from Intune ($($del.error)); it has no assignments any more" })."
    return @{ ok = $true; deleted = [bool]$del.ok; error = $(if ($del.ok) { '' } else { [string]$del.error }) }
}

function Global:Set-WebManagedUpdates {
    # Managed updates on or off for the chosen Winget apps (with Undo); on pins their commands to their App version.
    param($Data)
    $names = @($Data.names | Where-Object { $_ } | ForEach-Object { [string]$_ })
    $on = [bool]$Data.on
    $undo = New-WebUndo "Managed updates $(if ($on) { 'on' } else { 'off' })"
    $changed = New-Object System.Collections.Generic.List[string]
    $skipped = New-Object System.Collections.Generic.List[string]
    $pinnedIds = New-Object System.Collections.Generic.List[string]
    foreach ($a in @((Read-WebCatalogRecords).Apps | Where-Object { $names -contains $_.appName })) {
        if ($on -and (Test-StoreProductId ([string]$a.wingetId))) { $skipped.Add("$($a.appName) (a Microsoft Store app - the Store updates it)"); continue }
        if ($on -and $a.office -and -not $a.wingetId) { $skipped.Add("$($a.appName) (Microsoft 365 Apps - Microsoft updates it on its update channel)"); continue }
        if ($on -and -not $a.wingetId) {
            $why = Test-VersionDetectionRule $(if ($a.metadata) { $a.metadata.detectionRule })
            if ($why) { $skipped.Add("$($a.appName) (its detection rule doesn't compare a version)"); continue }
        }
        if (-not $on -and (Get-WebAppRelease $a)) { $skipped.Add("$($a.appName) (a version is in pilot)"); continue }
        if ([bool]$a.managedUpdates -eq $on) { continue }
        $a.managedUpdates = $on
        if ($on) {
            if (-not $a.metadata) { $a.metadata = Get-DefaultAppMetadata -AppName $a.appName -WingetId $a.wingetId -Uncommon $false }
            # 2.80.19: pinned commands and detection of an app in Intune are new there - they leave "Changes to send" once
            # managed (releases own them), so they are kept as commands to send (Home) until its settings are sent.
            if ((Set-ManagedAppPin $a) -and $a.appId) { $pinnedIds.Add(([string]$a.appId).ToLowerInvariant()) }
        }
        # Off (2.64.1): the pinned commands and detection go too - they kept installing the pinned version, which winget
        # dropped later (0x8A150017), while the catalog said "winget's newest".
        else { [void](Clear-ManagedAppPin $a) }
        Write-WebAppFile -App $a -Undo $undo
        $changed.Add($a.appName)
    }
    Save-WebUndo $undo
    if ($pinnedIds.Count) { Save-WebCommandsToSend (@(Read-WebCommandsToSend) + @($pinnedIds)) }
    Write-Log "[OK] Managed updates $(if ($on) { 'on' } else { 'off' }) for $(Format-Count ($changed.Count) 'app')$(if ($skipped.Count) { "; skipped: $($skipped -join ', ')" })."
    return @{ ok = $true; changed = $changed.ToArray(); skipped = $skipped.ToArray() }
}

function Global:Repair-WebLeftoverPins {
    # 2.64.1: every winget app without managed updates that still installs a pinned version (Test-LeftoverManagedPin) gets
    # the plain winget commands and detection back (Clear-ManagedAppPin). Send settings then gives them to Intune.
    $fixed = New-Object System.Collections.Generic.List[string]
    foreach ($a in @((Read-WebCatalogRecords).Apps | Where-Object { Test-LeftoverManagedPin $_ })) {
        [void](Update-WebCatalogApp -Name $a.appName -Change { param($x) [void](Clear-ManagedAppPin $x) })
        $fixed.Add([string]$a.appName)
    }
    if ($fixed.Count) { Write-Log "[OK] Pinned commands left from managed updates taken off: $($fixed -join ', ') - Send settings gives Intune the plain winget ones." }
    $deployed = @((Read-WebCatalogRecords).Apps | Where-Object { $fixed -contains $_.appName -and $_.appId } | ForEach-Object { [string]$_.appName })
    return @{ ok = $true; fixed = $fixed.ToArray(); deployed = $deployed }
}

function Global:Get-WebInstallerInfo {
    <#
      The installer in an own-package app's folder (Packages\<app>): the
      newest .msi - its ProductVersion and ProductCode, read with Windows
      Installer - or else the newest .exe's product/file version.
      @{ folder; found; file; version; productCode }.
    #>
    param([string]$AppName, [string]$SetupFile)
    $folder = Join-Path (Get-AppFolder -Kind Packages) (Get-SafeFileNameForApp -Name $AppName)
    $info = [ordered]@{ folder = $folder; found = $false; file = ''; version = ''; productCode = ''; name = '' }
    if (-not (Test-Path -LiteralPath $folder -PathType Container)) { return $info }
    # 2.63.3: a starter set script app (the clean-up, TeamViewer fetched from TeamViewer) has no installer of its own - a
    # tool's .exe beside its scripts (McAfee's mccertupd.exe in an MCPR folder) isn't one, and isn't a new version to send.
    $inst = Join-Path $folder 'Install.ps1'
    if ((Test-Path -LiteralPath $inst -PathType Leaf) -and ([System.IO.File]::ReadAllText($inst)).Contains("from Intune App Catalog's starter set")) { return $info }
    # A PSADT app: the installer is in the toolkit's Files folder - the toolkit's own exe isn't the app.
    $look = $folder
    if (Test-Path -LiteralPath (Join-Path $folder 'Invoke-AppDeployToolkit.ps1')) {
        $look = Join-Path $folder 'Files'
        if (-not (Test-Path -LiteralPath $look -PathType Container)) { return $info }
    }
    # By extension, any case: on Linux (the server) -Filter '*.msi' would miss Setup.MSI.
    $msi = Get-ChildItem -LiteralPath $look -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -eq '.msi' } | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    $exe = Get-ChildItem -LiteralPath $look -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -eq '.exe' } | Where-Object { $_.Name -notin 'Invoke-AppDeployToolkit.exe', 'Deploy-Application.exe' } | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    # Reading an installer (Windows Installer, file versions) is slow and Home, Updates and the Apps list ask
    # often: kept while the same file (name, time, size) is the newest.
    # The setup file chosen for it (uploaded with its folder - in a subfolder too) is the installer, when it is one.
    $chosenRel = ''
    if ($SetupFile -and (Test-PackageRelativePath $SetupFile)) {
        $chosen = Join-Path $folder ($SetupFile -replace '[\\/]+', [System.IO.Path]::DirectorySeparatorChar)
        if (Test-Path -LiteralPath $chosen -PathType Leaf) {
            $c = Get-Item -LiteralPath $chosen
            if ($c.Extension -eq '.msi') { $msi = $c; $exe = $null; $chosenRel = $SetupFile } elseif ($c.Extension -eq '.exe') { $msi = $null; $exe = $c; $chosenRel = $SetupFile }
        }
    }
    # No setup file chosen: the one Package picks (Find-BestInstaller, 2.38.0) - a setup-named installer (x64 first), then an
    # .msi (x64 first), then an .exe (x64 first), the newest; never an uninstaller. The editor called the newest .msi the setup file
    # while Package built with setup.exe beside it.
    if (-not $chosenRel) {
        $all = @(Get-ChildItem -LiteralPath $look -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -in '.msi', '.exe' -and $_.Name -notin 'Invoke-AppDeployToolkit.exe', 'Deploy-Application.exe' -and $_.Name -notmatch '(?i)^unins|uninstall' })
        $x64 = '(?i)x64|64bit|amd64|win64'
        $best = @($all | Where-Object { $_.Name -match '(?i)setup|install' -and $_.Name -match $x64 })[0]
        if (-not $best) { $best = @($all | Where-Object { $_.Name -match '(?i)setup|install' } | Sort-Object LastWriteTime -Descending)[0] }
        if (-not $best) { $best = @($all | Where-Object { $_.Extension -eq '.msi' -and $_.Name -match $x64 })[0] }
        if (-not $best) { $best = @($all | Where-Object { $_.Extension -eq '.msi' } | Sort-Object LastWriteTime -Descending)[0] }
        if (-not $best) { $best = @($all | Where-Object { $_.Extension -eq '.exe' -and $_.Name -match $x64 } | Sort-Object LastWriteTime -Descending)[0] }
        if (-not $best) { $best = @($all | Sort-Object LastWriteTime -Descending)[0] }
        if ($best) { if ($best.Extension -eq '.msi') { $msi = $best; $exe = $null } else { $msi = $null; $exe = $best } } else { $msi = $null; $exe = $null }
    }
    $pick = if ($msi) { $msi } else { $exe }
    $cacheKey = if ($pick) { "$($pick.FullName)|$($pick.LastWriteTimeUtc.Ticks)|$($pick.Length)".ToLowerInvariant() } else { '' }
    if (-not $Global:App.InstallerInfoCache) { $Global:App.InstallerInfoCache = [hashtable]::Synchronized(@{}) }
    if ($cacheKey -and $Global:App.InstallerInfoCache.ContainsKey($cacheKey)) { $hit = $Global:App.InstallerInfoCache[$cacheKey]; foreach ($k in @($hit.Keys)) { $info[$k] = $hit[$k] }; return $info }
    if ($msi) {
        $info.found = $true; $info.file = $(if ($chosenRel) { $chosenRel } elseif ($look -ne $folder) { "Files\$($msi.Name)" } else { $msi.Name })
        $props = Get-MsiPropertyValues -Path $msi.FullName -Names @('ProductVersion', 'ProductCode', 'ProductName')
        $info.version = [string]$props['ProductVersion']; $info.productCode = [string]$props['ProductCode']; $info.name = [string]$props['ProductName']
    }
    elseif ($exe) {
        $info.found = $true; $info.file = $(if ($chosenRel) { $chosenRel } elseif ($look -ne $folder) { "Files\$($exe.Name)" } else { $exe.Name })
        $v = Get-ExeVersionText -Path $exe.FullName
        $info.version = ($v -replace '[^0-9A-Za-z.\-+_].*$', '')
        # The name it states (2.36.0): what a detection rule by name is checked against before sending.
        try { $info.name = [string](Get-ExeVersionStrings -Path $exe.FullName).ProductName } catch { }
    }
    if ($info.version -and -not (Test-ReleaseVersionText $info.version)) { $info.version = '' }
    # Its name too (2.38.0): a cached read came back without it, and the check of a detection rule by name never ran.
    if ($cacheKey) { $Global:App.InstallerInfoCache[$cacheKey] = @{ found = $info.found; file = $info.file; version = $info.version; productCode = $info.productCode; name = $info.name } }
    return $info
}

function Global:Get-WebReleaseCounts {
    <#
      A release's install counts (2.80.61): Intune's installSummary - and when Intune refuses that (Bad Request for some
      apps), counted from its install status report's device rows, the report the Devices tab reads. @{ ok; counts; error }.
    #>
    param([string]$Id)
    $read = Invoke-WebGraph -Permission 'DeviceManagementApps.ReadWrite.All' -Action { param($Graph) & $Graph "https://graph.microsoft.com/beta/deviceAppManagement/mobileApps/$Id/installSummary" }.GetNewClosure()
    if ($read.ok -and $read.value) {
        $s = $read.value
        return @{ ok = $true; counts = @{ installed = [int]$s.installedDeviceCount; failed = [int]$s.failedDeviceCount; pending = [int]$s.pendingInstallDeviceCount; notInstalled = [int]$s.notInstalledDeviceCount } }
    }
    $rows = Invoke-WebGraph -Permission 'DeviceManagementApps.ReadWrite.All' -Action { param($Graph) Get-AppInstallStatusRows -AppId $Id -Invoke $Graph }.GetNewClosure()
    if ($rows.ok) { return @{ ok = $true; counts = (Get-InstallCountsFromRows @(Merge-InstallStatusDeviceRows @($rows.value.Rows))); source = 'report' } }
    return @{ ok = $false; error = $(if ($read.error) { [string]$read.error } else { [string]$rows.error }) }
}

function Global:Get-WebPilotStatus {
    # A pilot release's install counts in Intune and what the release policy says to do now (Get-ReleaseDecision).
    param($Pilot, $App)
    $c = Get-WebReleaseCounts ([string]$Pilot.appId)
    if (-not $c.ok) { return @{ ok = $false; error = [string]$c.error } }
    $counts = $c.counts
    $decision = Get-WebReleaseDecision -App $App -Pilot $Pilot -Counts $counts
    return @{ ok = $true; counts = $counts; action = $decision.Action; reason = $decision.Reason; ring = $decision.Ring; ringCount = $decision.RingCount; ringName = $decision.RingName; fastTrack = [bool]$decision.Rule.FastTrack }
}

# ---------------------------------------------------------------- rollback and clean-up

function Global:Get-WebPreviousReleases {
    # Pure: an app's superseded releases (rollback targets), oldest VERSION first - not by date: a rollback records the
    # version it left at "now", and that must never become the newest one to go back to.
    param($App)
    $list = New-Object System.Collections.Generic.List[object]
    foreach ($r in @(@($App.releases) | Where-Object { $_ -and $_.state -eq 'previous' })) {
        $i = 0
        while ($i -lt $list.Count -and (Compare-AppVersionText ([string]$list[$i].version) ([string]$r.version)) -eq 1) { $i++ }
        $list.Insert($i, $r)
    }
    return $list.ToArray()
}

function Global:Complete-WebRollback {
    <#
      After 'rollback' (the newest superseded release gets the catalog's
      groups) and 'retire' (the current one loses its own): that release is
      the current one again - named as the catalog names the app, its App ID
      and version in the catalog - and the one rolled back from is kept as
      superseded, renamed "<name> <version> (rolled back)". Devices that
      have the newer version keep it (nothing is uninstalled); new devices
      get the older one.
    #>
    param($Data)
    $catalog = Read-WebCatalogRecords
    $a = $catalog.Apps | Where-Object { $_.appName -eq [string]$Data.name } | Select-Object -First 1
    if (-not $a) { return @{ ok = $false; error = "'$($Data.name)' is no longer in the catalog." } }
    $prev = @(Get-WebPreviousReleases $a) | Select-Object -Last 1
    if (-not $prev) { return @{ ok = $false; error = "$($a.appName) has no earlier release to go back to." } }
    $oldId = [string]$a.appId
    $oldVersion = [string]$(if ($a.metadata) { $a.metadata.appVersion })
    $notes = New-Object System.Collections.Generic.List[string]
    $why = Rename-WebIntuneApp -AppId $prev.appId -Name $a.appName
    if ($why) { $notes.Add("The restored release keeps its old name in Intune ($why).") }
    $why = Rename-WebIntuneApp -AppId $oldId -Name "$($a.appName) $oldVersion (rolled back)"
    if ($why) { $notes.Add("The release rolled back from keeps its name in Intune ($why).") }
    $undo = New-WebUndo "Roll $($a.appName) back to $($prev.version)"
    if (-not $a.metadata) { $a.metadata = Get-DefaultAppMetadata -AppName $a.appName -WingetId $a.wingetId -Uncommon (-not $a.wingetId) }
    $leftCodeBefore = [string]$(if ($a.metadata.detectionRule) { $a.metadata.detectionRule.Msi_ProductCode })
    if (-not $leftCodeBefore -and [string]$a.metadata.uninstallCommand -match '(?i)msiexec(?:\.exe)?"?\s+/x\s*"?(\{[0-9A-F-]{36}\})') { $leftCodeBefore = $Matches[1] }   # as at promotion (sweep 2.79.0)
    $a.metadata.appVersion = [string]$prev.version
    [void](Set-ManagedAppPin $a -ProductCode ([string]$prev.productCode))
    $leftCode = $leftCodeBefore
    $a.releases = @(@($a.releases) | Where-Object { [string]$_.appId -ne [string]$prev.appId }) + @([pscustomobject]@{ version = $oldVersion; appId = $oldId; state = 'rolledback'; delivery = [string]$a.deliverySent; at = (Get-Date).ToString('yyyy-MM-dd HH:mm', [Globalization.CultureInfo]::InvariantCulture); productCode = $leftCode })
    # The version rolled back from isn't released again by itself (the nightly run).
    $a.blockedVersions = @(@($a.blockedVersions) + $oldVersion | Where-Object { $_ } | Select-Object -Unique)
    $a.appId = [string]$prev.appId
    # Delivered as that release was (2.58.0) - kept on it when it was superseded.
    Set-WebAppField -App $a -Name 'deliverySent' -Value ([string]$prev.delivery)
    Set-WebAppField -App $a -Name 'deliveryVersion' -Value $(if ([string]$prev.delivery -eq 'package') { [string]$prev.version } else { '' })
    Write-WebAppFile -App $a -Undo $undo
    # 2.80.28: kept as a known problem of its package.
    Add-WebPackageIssue -App $a -Kind 'rolledback' -Version $oldVersion -Text "$oldVersion rolled back to $($prev.version)."
    # No Undo here: Intune has already moved the assignments and renamed the apps - an Undo of the catalog alone would point it at the wrong app. Roll back (or promote again) instead.
    Clear-WebIntuneCaches
    # The release rolled back to has the settings it had then - not what was sent to the newer one since: those are forgotten.
    try { Move-WebSentStamp -Name $a.appName -AppId $a.appId -ForgetSettings } catch { Write-Log "[WARN] Couldn't note what $($a.appName) has in Intune now: $($_.Exception.Message)" }
    Write-Log "[OK] $($a.appName) rolled back to $($prev.version) (App ID $($prev.appId)); $oldVersion is kept as superseded."
    return @{ ok = $true; version = $prev.version; notes = $notes.ToArray() }
}

function Global:Remove-WebOldReleases {
    # Held while it deletes (sweep 2.79.0): a release, promotion, rollback or delete of the app running meanwhile - its
    # rollback target could be deleted under it. -planOnly only reads.
    param($Data)
    if ($Data.planOnly) { return (Remove-WebOldReleasesNow $Data) }
    $name = [string]$Data.name
    $busy = Enter-WebAppBusy -Name $name -What 'cleaning up its old releases'; if ($busy) { return @{ ok = $false; error = $busy } }
    try { return (Remove-WebOldReleasesNow $Data) } finally { Exit-WebAppBusy $name }
}

function Global:Remove-WebOldReleasesNow {
    <#
      Deletes an app's superseded releases from Intune except the newest one
      (kept for rollback), oldest first. Intune won't delete an app another
      app supersedes, so each one is first taken out of the relationships of
      the release that superseded it (the next newer one). -planOnly: only
      says which. @{ ok; removed; failed; kept }.
    #>
    param($Data)
    $catalog = Read-WebCatalogRecords
    $a = $catalog.Apps | Where-Object { $_.appName -eq [string]$Data.name } | Select-Object -First 1
    if (-not $a) { return @{ ok = $false; error = "'$($Data.name)' is no longer in the catalog." } }
    $prev = @(Get-WebPreviousReleases $a)
    # Rolled-back releases go too (never a rollback target); of the superseded ones the newest VERSION is kept for rollback.
    $rolled = @(@($a.releases) | Where-Object { $_ -and $_.state -eq 'rolledback' })
    # -all (2.48.2): every one of them, none kept - before the app itself is deleted from Intune (Delete from Intune and catalog).
    # Always a list (Windows PowerShell 5.1 unrolls what an if returns - one release would be counted by its keys).
    # -all only where nothing is in pilot, and only when asked for as such (sweep 2.49.0): not "false" as text.
    $all = $Data.all -eq $true
    if ($all -and @(@($a.releases) | Where-Object { $_ -and $_.state -eq 'pilot' }).Count) { return @{ ok = $false; error = "$($a.appName) has a version in pilot - withdraw or promote it first." } }
    $old = @($(if ($all) { @($prev) + $rolled } else { @($(if ($prev.Count -gt 1) { $prev | Select-Object -First ($prev.Count - 1) })) + $rolled }) | Where-Object { $_ })
    $keptVersions = @($(if (-not $all -and $prev.Count) { $prev[-1].version }))
    if (-not $old.Count) { return @{ ok = $true; removed = @(); failed = @(); kept = $keptVersions } }
    if ($Data.planOnly) { return @{ ok = $true; plan = @($old | ForEach-Object { $_.version }); removed = @(); failed = @(); kept = $keptVersions } }
    $removed = New-Object System.Collections.Generic.List[string]
    $removedIds = New-Object System.Collections.Generic.List[string]
    $failed = New-Object System.Collections.Generic.List[string]
    # Whichever of the app's own Intune apps supersedes (or depends on) the one deleted is found by its relationships -
    # after a rollback that isn't the next newer version.
    $known = @(@([string]$a.appId) + @(@($a.releases) | ForEach-Object { [string]$_.appId }) | Where-Object { $_ } | Select-Object -Unique)
    # Never the app's current release or its pilot (2.38.96): an App ID set by hand to one of its old releases would
    # otherwise be deleted from Intune by the nightly run.
    $live = @(@([string]$a.appId) + @(@($a.releases) | Where-Object { $_ -and $_.state -eq 'pilot' } | ForEach-Object { [string]$_.appId }) | Where-Object { $_ } | ForEach-Object { $_.ToLowerInvariant() })
    foreach ($o in $old) {
        $target = [string]$o.appId
        if (-not $target -or $live -contains $target.ToLowerInvariant()) { $failed.Add("$($o.version): not deleted - it is the app's current or pilot release in Intune"); continue }
        $parents = @($known | Where-Object { $_ -ne $target })
        $res = Invoke-WebGraph -Permission 'DeviceManagementApps.ReadWrite.All' -Action {
            param($Graph)
            foreach ($parent in $parents) {
                # Every page (2.38.34): updateRelationships below replaces the whole list - one it never read would be dropped.
                $rels = @(try { $u = "https://graph.microsoft.com/beta/deviceAppManagement/mobileApps/$parent/relationships"; while ($u) { $pg = & $Graph $u; @($pg.value); $u = [string]$pg.'@odata.nextLink' } } catch { @('__unread__') })
                # A list that couldn't be read fully is left alone.
                if ($rels -contains '__unread__') { continue }
                if (-not @($rels | Where-Object { $_ -and [string]$_.targetId -eq $target -and ([string]$_.targetType -eq 'child' -or -not $_.targetType) }).Count) { continue }
                $keep = @($rels | Where-Object { $_ -and ([string]$_.targetType -eq 'child' -or -not $_.targetType) -and [string]$_.targetId -ne $target } | ForEach-Object {
                        $r = @{ '@odata.type' = [string]$_.'@odata.type'; targetId = [string]$_.targetId }
                        if ([string]$_.'@odata.type' -like '*Supersedence') { $r.supersedenceType = [string]$_.supersedenceType } else { $r.dependencyType = [string]$_.dependencyType }
                        $r
                    })
                [void](& $Graph "https://graph.microsoft.com/beta/deviceAppManagement/mobileApps/$parent/updateRelationships" 'POST' @{ relationships = @($keep) })
            }
            # Its own supersedence too (2.38.129): a withdrawn pilot left behind supersedes the current version, and
            # Intune refuses to delete an app that has one (400 Bad Request).
            try { [void](& $Graph "https://graph.microsoft.com/beta/deviceAppManagement/mobileApps/$target/updateRelationships" 'POST' @{ relationships = @() }) } catch { }
            [void](& $Graph "https://graph.microsoft.com/beta/deviceAppManagement/mobileApps/$target" 'DELETE')
            $true
        }.GetNewClosure()
        # By App ID too (sweep 2.79.0): two releases of one version (one left over from a withdrawal) - one deleted took both out.
        if ($res.ok) { $removed.Add([string]$o.version); $removedIds.Add(([string]$o.appId).ToLowerInvariant()) } else { $failed.Add("$($o.version): $($res.error)") }
    }
    if ($removed.Count) {
        $lockRes = @(Invoke-WithCatalogLock {
            $fresh = (Read-WebCatalogRecords).Apps | Where-Object { $_.appName -eq $a.appName } | Select-Object -First 1
            if ($fresh) {
                $gone = @($old | Where-Object { $removedIds -contains ([string]$_.appId).ToLowerInvariant() } | ForEach-Object { [string]$_.appId })

                $fresh.releases = @(@($fresh.releases) | Where-Object { $gone -notcontains [string]$_.appId })
                # Out of the catalog's supersedence too (2.38.42): an earlier Pull may have stored them there - a deleted app
                # stayed a difference for good, and every send asked Intune to supersede it.
                Remove-WebSupersedesIds -App $fresh -Ids $gone
                Write-WebAppFile -App $fresh
            }
            $true
        }.GetNewClosure()) | Select-Object -Last 1
        # Deleted in Intune, but the catalog couldn't be written (sweep 2.64.4: busy - said, not logged as done; every later
        # night tried the deleted ones again and failed with 404).
        if ($lockRes -ne $true) { $failed.Add("the catalog couldn't be updated ($(if ($lockRes -and $lockRes.error) { $lockRes.error } else { 'busy' })) - $($removed -join ', ') are gone from Intune but still listed; the next clean-up takes them off") }
        Clear-WebIntuneCaches
    }
    Write-Log "[$(if ($failed.Count) { 'WARN' } else { 'OK' })] $($a.appName): deleted superseded release(s) $($removed -join ', ') from Intune$(if ($failed.Count) { "; not deleted: $($failed -join '; ')" })$(if ($keptVersions.Count) { "; kept $($keptVersions -join ', ') for rollback" })."
    return @{ ok = ($failed.Count -eq 0); removed = $removed.ToArray(); failed = $failed.ToArray(); kept = $keptVersions; error = $(if ($failed.Count) { "Not deleted: $($failed -join '; ')" } else { '' }) }
}

# ---------------------------------------------------------------- can a pinned winget version still be installed?
# winget only knows where the vendor's installer is; a vendor that keeps only
# its latest download online breaks a pinned version weeks later, first on new
# devices. Checked before a release and by the nightly run; the results are
# kept (Logs\download-checks.json) for the Updates page and Home.

function Global:Get-WebUrlStatus {
    # The HTTP status a download link answers (HEAD, then a one-byte GET if HEAD isn't taken); 0 when it couldn't be asked.
    param([string]$Url, [int]$Hops = 0)
    # https only, and redirects followed here (at most 5), each to https too - the link comes from a manifest.
    if ($Url -notmatch '^https://' -or $Hops -gt 5) { return 0 }
    foreach ($method in 'HEAD', 'GET') {
        try {
            $req = [System.Net.HttpWebRequest]::Create($Url)
            $req.Method = $method; $req.AllowAutoRedirect = $false; $req.Timeout = 20000; $req.UserAgent = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) IntuneAppCatalog'
            if ($method -eq 'GET') { $req.AddRange(0, 0) }
            $resp = $req.GetResponse(); $code = [int]$resp.StatusCode; $location = [string]$resp.Headers['Location']; $resp.Close()
            if ($code -ge 300 -and $code -lt 400 -and $location) { return (Get-WebUrlStatus -Url ([string](New-Object System.Uri((New-Object System.Uri($Url)), $location))) -Hops ($Hops + 1)) }
            return $code
        }
        catch [System.Net.WebException] {
            $resp = $_.Exception.Response
            if ($resp) {
                $code = [int]$resp.StatusCode; $location = [string]$resp.Headers['Location']; $resp.Close()
                if ($code -ge 300 -and $code -lt 400 -and $location) { return (Get-WebUrlStatus -Url ([string](New-Object System.Uri((New-Object System.Uri($Url)), $location))) -Hops ($Hops + 1)) }
                # HEAD isn't trusted alone, not even for "not found" (2.38.96): some servers answer 404 to HEAD and serve the
                # file to GET - "gone" can make the nightly run withdraw a pilot by itself.
                if ($method -eq 'HEAD') { continue }
                return $code
            }
            if ($method -eq 'GET') { return 0 }
        }
        catch { return 0 }
    }
    return 0
}

function Global:Get-WebDownloadChecks {
    # The kept results: "<winget id>|<version>" -> @{ status; text; url; at; latestOnly }.
    if ($Global:App.DownloadChecks) { return $Global:App.DownloadChecks }
    $h = [hashtable]::Synchronized(@{})
    $file = Join-Path (Get-AppFolder -Kind Logs -Create) 'download-checks.json'
    if (Test-Path -LiteralPath $file) {
        try { $j = Get-Content -LiteralPath $file -Raw -Encoding UTF8 | ConvertFrom-Json; foreach ($p in $j.PSObject.Properties) { $h[$p.Name] = $p.Value } } catch { }
    }
    $Global:App.DownloadChecks = $h
    return $h
}

function Global:Test-WebPinnedDownload {
    <#
      Whether winget can still install -Version of -WingetId: winget knows the
      version, and its installer link answers. When it can't, the newest
      version is checked too - downloadable means the vendor keeps only its
      latest version online (latestOnly). Kept for the Updates page and Home.
    #>
    param([string]$WingetId, [string]$Version)
    # Test mode: no winget and no internet - nothing is known.
    if ($Global:App.TestGraph) { return @{ status = 'unknown'; text = 'Not checked in test mode.'; url = ''; latestOnly = $false; at = '' } }
    $check = {
        param([string]$V)
        $show = Invoke-Winget -Arguments @(@('show', '--id', $WingetId, '--exact') + $(if ($V) { @('--version', $V) } else { @() }) + @('--accept-source-agreements', '--disable-interactivity')) -TimeoutSeconds 60
        $url = ConvertFrom-WingetInstallerUrl $show.StdOut
        $label = if ($V) { $V } else { 'the newest version' }
        # Only winget's own "no package found" (0x8A150014) means it's gone from winget; any other failure (no network, a source problem, an answer that can't be read) isn't known.
        $verdict = if ($show.ExitCode -eq 0 -and $url) { Get-DownloadCheckVerdict -InWinget $true -StatusCode (Get-WebUrlStatus $url) -Version $label }
            elseif ($show.ExitCode -eq -1978335212) { Get-DownloadCheckVerdict -InWinget $false -StatusCode 0 -Version $label }
            else { Get-DownloadCheckVerdict -InWinget $true -StatusCode 0 -Version $label -NoLink }
        $verdict.url = $url
        $verdict
    }
    try { $r = & $check $Version }
    catch { $r = @{ status = 'unknown'; text = "winget couldn't be asked: $($_.Exception.Message)"; url = '' } }
    $r.latestOnly = $false
    if ($r.url -and $r.url -notmatch '^https://' -and $r.status -eq 'unknown') { $r.text = "The $Version download isn't on https - not asked from here." }
    if ($r.status -in 'gone', 'notinwinget') {
        try { if ((& $check '').status -eq 'ok') { $r.latestOnly = $true; $r.text += ' The newest version can be downloaded - this vendor keeps only its latest version online: release new versions soon after they come out (fast track), or turn managed updates off for this app.' } } catch { }
    }
    $r.at = (Get-Date).ToString('yyyy-MM-dd HH:mm', [Globalization.CultureInfo]::InvariantCulture)
    $h = Get-WebDownloadChecks
    # Requests run side by side: one at a time changes and writes the results.
    [System.Threading.Monitor]::Enter($h.SyncRoot)
    try {
        $h["$WingetId|$Version"] = $r
        try { [System.IO.File]::WriteAllText((Join-Path (Get-AppFolder -Kind Logs -Create) 'download-checks.json'), (ConvertTo-Json -InputObject ([hashtable]$h.Clone()) -Depth 4), (New-Object System.Text.UTF8Encoding($false))) } catch { }
    }
    finally { [System.Threading.Monitor]::Exit($h.SyncRoot) }
    return $r
}

function Global:Invoke-WebDownloadChecks {
    # Updates > Check downloads: every deployed Winget app with managed updates, its pinned version (and the one in pilot).
    $apps = @((Read-WebCatalogRecords).Apps | Where-Object { $_.managedUpdates -and $_.wingetId -and -not (Test-StoreProductId $_.wingetId) -and $_.metadata -and [string]$_.metadata.appVersion })
    $rows = foreach ($a in $apps) {
        $r = Test-WebPinnedDownload -WingetId $a.wingetId -Version ([string]$a.metadata.appVersion)
        [ordered]@{ name = $a.appName; version = [string]$a.metadata.appVersion; status = $r.status; text = $r.text; latestOnly = [bool]$r.latestOnly }
    }
    $bad = @($rows | Where-Object { $_.status -in 'gone', 'notinwinget' })
    Write-Log "$(if ($bad.Count) { '[WARN]' } else { '[OK]' }) Checked $(Format-Count (@($rows).Count) 'pinned download')$(if ($bad.Count) { " - can't be installed any more: $(($bad | ForEach-Object { "$($_.name) $($_.version)" }) -join ', ')" })."
    return @{ ok = $true; rows = @($rows); bad = $bad.Count }
}

# ---------------------------------------------------------------- one release step per app at a time
# The page and the nightly run are separate processes: a file per app being
# changed (.integrity\busy next to the catalog) keeps them from releasing, assigning or withdrawing the
# same app at the same time. A file whose process is gone (or older than 3
# hours) doesn't count.

# Who is changing an app right now - next to the catalog (every admin's app sees it, also on another PC), with the
# person and the PC. On this PC a holder whose process ended doesn't count; one on another PC counts for 3 hours.
function Global:Get-WebBusyFile { param([string]$Name) Join-Path (Join-Path (Get-WebIntegrityFolder -Create) 'busy') ((Get-SafeFileNameForApp -Name $Name) + '.json') }

function Global:ConvertTo-WebUtcTicks {
    # A time from a busy marker as UTC ticks, however it was read: ticks (2.26.2), an ISO text, or the [datetime] PowerShell 7's ConvertFrom-Json makes of an ISO text.
    param($Value)
    if ($null -eq $Value -or '' -eq $Value) { return [int64]0 }
    if ($Value -is [datetime]) { return $Value.ToUniversalTime().Ticks }
    if ($Value -is [int64] -or $Value -is [int] -or $Value -is [double] -or $Value -is [decimal]) { return [int64]$Value }
    $t = [datetime]::MinValue
    if ([datetime]::TryParse([string]$Value, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::AdjustToUniversal -bor [Globalization.DateTimeStyles]::AssumeUniversal, [ref]$t)) { return $t.Ticks }
    return [int64]0
}

function Global:Get-WebBusyHolder {
    # The record of whoever holds the app now (not this process), or $null.
    param([string]$File)
    if (-not (Test-Path -LiteralPath $File)) { return $null }
    $b = $null
    try { $b = Get-Content -LiteralPath $File -Raw -Encoding UTF8 | ConvertFrom-Json }
    catch {
        # Being written right now (another PC's marker, half there): held - for a minute, then it doesn't count.
        try { if (((Get-Date).ToUniversalTime() - (Get-Item -LiteralPath $File).LastWriteTimeUtc).TotalSeconds -lt 60) { return [pscustomobject]@{ what = 'starting a change'; user = ''; machine = ''; started = (Get-Date).ToUniversalTime().Ticks } } } catch { }
        return $null
    }
    if (-not $b) { return $null }
    $started = ConvertTo-WebUtcTicks $b.started
    if (-not $started -or ((Get-Date).ToUniversalTime().Ticks - $started) -ge [TimeSpan]::FromHours(3).Ticks) { return $null }
    $here = -not $b.machine -or [string]$b.machine -eq [string]$env:COMPUTERNAME
    if ($here) {
        if ([int]$b.pid -eq $PID) { return $null }
        $p = Get-Process -Id ([int]$b.pid) -ErrorAction SilentlyContinue
        if (-not $p) { return $null }
        # Another user's process can't always be asked its start time: it's there, so it counts.
        $procStart = $null
        try { $procStart = $p.StartTime.ToUniversalTime().Ticks } catch { return $b }
        # The process with that number is another one now (the holder ended, its number was reused): not held.
        if ([math]::Abs($procStart - (ConvertTo-WebUtcTicks $b.procStart)) -gt [TimeSpan]::FromSeconds(1).Ticks) { return $null }
    }
    return $b
}

function Global:Format-WebBusyHolder {
    param($Holder)
    $who = if ($Holder.user) { "$($Holder.user)$(if ($Holder.machine -and $Holder.machine -ne $env:COMPUTERNAME) { " on $($Holder.machine)" })" } else { 'another window' }
    $ticks = ConvertTo-WebUtcTicks $Holder.started
    $since = if ($ticks) { ([datetime]::new($ticks, [DateTimeKind]::Utc)).ToLocalTime().ToString('HH:mm', [Globalization.CultureInfo]::InvariantCulture) } else { '' }
    return "$who - $($Holder.what)$(if ($since) { ", since $since" })"
}

function Global:Enter-WebAppBusy {
    <#
      '' when this process may work on the app (and now holds it), else who
      has it. Held per window with a count: a second click on the same app
      in this window is refused, while a step that continues one (-Shared:
      a release's assign) adds to it; the marker goes when the last lets go.
      The file is created at once (CreateNew), so two PCs can't both take it.
    #>
    param([string]$Name, [string]$What, [switch]$Shared)
    if (-not $Global:App.BusyHeld) { $Global:App.BusyHeld = [hashtable]::Synchronized(@{}) }
    $key = Get-SafeFileNameForApp -Name $Name
    $held = $Global:App.BusyHeld
    [System.Threading.Monitor]::Enter($held.SyncRoot)
    try {
        if ($held[$key] -gt 0) {
            if (-not $Shared) { return "$Name is being changed in this window already - wait until that step is done." }
            $held[$key] = [int]$held[$key] + 1
            return ''
        }
        $file = Get-WebBusyFile $Name
        $dir = Split-Path -Parent $file
        if (-not (Test-Path -LiteralPath $dir)) { [void](New-Item -ItemType Directory -Path $dir -Force) }
        $seen = if (Test-Path -LiteralPath $file) { [string](Get-Content -LiteralPath $file -Raw -ErrorAction SilentlyContinue) } else { $null }
        $holder = Get-WebBusyHolder $file
        if ($holder) { return "$Name is being changed right now by $(Format-WebBusyHolder $holder) - try again once that's done." }
        # Free (no marker, or one left behind): taken in one step - whoever creates the file first has it. Only the marker
        # just found stale goes (sweep 2.64.4: another process's new one, made meanwhile, was deleted too).
        if ($null -ne $seen -and [string](Get-Content -LiteralPath $file -Raw -ErrorAction SilentlyContinue) -eq $seen) { Remove-Item -LiteralPath $file -Force -ErrorAction SilentlyContinue }
        $me = Get-Process -Id $PID
        $rec = [ordered]@{ pid = $PID; procStart = $me.StartTime.ToUniversalTime().Ticks; started = (Get-Date).ToUniversalTime().Ticks; what = $What; user = [string]$env:USERNAME; machine = [string]$env:COMPUTERNAME }
        $bytes = (New-Object System.Text.UTF8Encoding($false)).GetBytes((ConvertTo-Json -InputObject $rec -Compress))
        try {
            $fs = [System.IO.File]::Open($file, [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None)
            try { $fs.Write($bytes, 0, $bytes.Length) } finally { $fs.Dispose() }
        }
        catch [System.IO.IOException] {
            $holder = Get-WebBusyHolder $file
            return "$Name is being changed right now by $(if ($holder) { Format-WebBusyHolder $holder } else { 'someone else' }) - try again once that's done."
        }
        $held[$key] = 1
        return ''
    }
    finally { [System.Threading.Monitor]::Exit($held.SyncRoot) }
}

function Global:Remove-WebSupersedesIds {
    # The catalog's supersedence without -Ids (apps deleted from Intune). $null (not recorded) stays $null.
    param($App, [string[]]$Ids)
    if (-not $App.metadata -or $null -eq $App.metadata.supersedes -or -not @($Ids).Count) { return }
    $low = @($Ids | ForEach-Object { ([string]$_).ToLowerInvariant() })
    $App.metadata.supersedes = @(@($App.metadata.supersedes) | Where-Object { $_ -and $low -notcontains ([string]$_.appId).ToLowerInvariant() })
}

function Global:Exit-WebAppBusy {
    # Lets go of the app once - the marker goes when the last step of this window holding it is done.
    param([string]$Name)
    $key = Get-SafeFileNameForApp -Name $Name
    $held = $Global:App.BusyHeld
    $file = Get-WebBusyFile $Name
    $drop = {
        try {
            if (Test-Path -LiteralPath $file) {
                $b = Get-Content -LiteralPath $file -Raw -Encoding UTF8 | ConvertFrom-Json
                if ([int]$b.pid -eq $PID -and (-not $b.machine -or [string]$b.machine -eq [string]$env:COMPUTERNAME)) { Remove-Item -LiteralPath $file -Force -ErrorAction SilentlyContinue }
            }
        }
        catch { }
    }
    if (-not $held) { & $drop; return }
    # The marker goes inside the same lock (sweep 2.64.4): released first, another request of this window could take the
    # app and write its marker - which this then deleted, leaving that step without one.
    [System.Threading.Monitor]::Enter($held.SyncRoot)
    try {
        $n = [int]$held[$key] - 1
        if ($n -gt 0) { $held[$key] = $n; return }
        $held.Remove($key)
        & $drop
    }
    finally { [System.Threading.Monitor]::Exit($held.SyncRoot) }
}

function Global:Get-WebBusyApps {
    # Every app someone else is changing right now: safe file name -> who and what.
    $out = @{}
    $dir = Join-Path (Get-WebIntegrityFolder) 'busy'
    if (-not (Test-Path -LiteralPath $dir)) { return $out }
    foreach ($f in @(Get-ChildItem -LiteralPath $dir -File -Filter '*.json' -ErrorAction SilentlyContinue)) {
        $h = Get-WebBusyHolder $f.FullName
        if ($h) { $out[$f.BaseName] = Format-WebBusyHolder $h }
    }
    return $out
}

function Global:Get-WebWingetOlderCommands {
    # The winget apps whose commands are a generated form of an earlier version (2.51.0: before winget had to answer
    # -v) - each with today's form. Commands edited by hand and apps in a release are left out.
    param([object[]]$Apps)
    foreach ($a in @($Apps)) {
        if (-not $a.wingetId -or (Test-StoreProductId ([string]$a.wingetId)) -or -not $a.metadata -or (Get-WebAppRelease $a)) { continue }
        $m = $a.metadata; $ic = [string]$m.installCommand; $uc = [string]$m.uninstallCommand
        $method = Get-AppWingetInstallMethod -WingetId $a.wingetId -InstallCommand $ic -UninstallCommand $uc
        if ($method -notin 'Managed', 'Winget') { continue }
        $pinned = ''; if ($method -eq 'Managed' -and $ic -match " --version '((?:[^']|'')+)'") { $pinned = $Matches[1] -replace "''", "'" }
        $ctx = if ($ic -match ' --scope machine') { 'System' } else { 'User' }
        $today = Get-WingetCommandLines -WingetId $a.wingetId -Method $method -InstallContext $ctx -Version $pinned -Options (Get-WingetCommandOptions $ic)
        if ($today.Install.Length -le 1024 -and ($today.Install -cne $ic -or $today.Uninstall -cne $uc)) { [pscustomobject]@{ App = $a; Install = $today.Install; Uninstall = $today.Uninstall } }
    }
}

function Global:Read-WebCommandsToSend {
    # The Intune App IDs (2.52.0: not names - a rename lost it) of the apps whose new winget command (2.51.2) isn't in
    # Intune yet - a managed app's commands aren't part of "Changes to send", so they are kept here until its settings
    # are sent (Set-WebSentStamp -Part s). Get-WebCommandsToSend says which apps that is now.
    $file = Join-Path (Get-WebIntegrityFolder) 'commands-to-send.json'
    if (-not (Test-Path -LiteralPath $file)) { return @() }
    try { return @((Get-Content -LiteralPath $file -Raw -Encoding UTF8 | ConvertFrom-Json) | ForEach-Object { [string]$_ } | Where-Object { $_ }) } catch { return @() }
}
function Global:Save-WebCommandsToSend {
    param([string[]]$Names)
    $file = Join-Path (Get-WebIntegrityFolder) 'commands-to-send.json'
    $list = @($Names | Where-Object { $_ } | Sort-Object -Unique)
    if (-not $list.Count) { Remove-Item -LiteralPath $file -Force -ErrorAction SilentlyContinue; return }
    Set-Content -LiteralPath $file -Value (ConvertTo-Json -InputObject $list -Compress) -Encoding UTF8
}

function Global:Get-WebCommandsToSend {
    # The apps (names now) whose new winget command isn't in Intune yet - by App ID, and only while the catalog still
    # has today's command (an Undo put the old one back: nothing new to send).
    param([object[]]$Apps)
    $ids = @(Read-WebCommandsToSend)
    if (-not $ids.Count) { return @() }
    $older = @(Get-WebWingetOlderCommands $Apps | ForEach-Object { [string]$_.App.appName })
    return @($Apps | Where-Object { $_.appId -and $ids -contains ([string]$_.appId).ToLowerInvariant() -and $older -notcontains [string]$_.appName } | ForEach-Object { [string]$_.appName })
}

function Global:Update-WebWingetCommands {
    <#
      Winget apps' commands brought to today's form (2.51.0) - the form that waits until winget answers, so an app
      sent right after Autopilot is tried again instead of failing (0x8007007B). -preview lists them. With Undo; the
      ones in Intune show Changes to send (settings) - Send settings sends the new commands, no package upload.
    #>
    param($Data)
    $rows = @(Get-WebWingetOlderCommands @((Read-WebCatalogRecords).Apps))
    if ($Data.preview) {
        return @{ ok = $true; apps = @($rows | ForEach-Object { [ordered]@{ app = [string]$_.App.appName; deployed = [bool]$_.App.appId } }); toSend = @(Get-WebCommandsToSend @((Read-WebCatalogRecords).Apps)) }
    }
    if (-not $rows.Count) { return @{ ok = $true; changed = @(); deployed = @() } }
    $undo = New-WebUndo 'Winget commands brought up to date'
    $changed = New-Object System.Collections.Generic.List[string]
    foreach ($r in $rows) {
        $r.App.metadata.installCommand = $r.Install; $r.App.metadata.uninstallCommand = $r.Uninstall
        $r.App.metadata.returnCodes = @(Add-WingetRetryReturnCode $r.App.metadata.returnCodes)
        Write-WebAppFile -App $r.App -Undo $undo
        $changed.Add([string]$r.App.appName)
    }
    Save-WebUndo $undo
    Save-WebCommandsToSend (@(Read-WebCommandsToSend) + @($rows | Where-Object { $_.App.appId } | ForEach-Object { ([string]$_.App.appId).ToLowerInvariant() }))
    Write-Log "[OK] Winget commands brought up to date (winget must answer before it is used): $($changed -join ', ')."
    return @{ ok = $true; changed = $changed.ToArray(); deployed = @($rows | Where-Object { $_.App.appId } | ForEach-Object { [string]$_.App.appName }) }
}

function Global:Invoke-WebWauSwitch {
    <#
      Winget-AutoUpdate is gone (2.19): every app still installing through
      its Winget-Install.ps1, or depending on the WAU app, is switched to
      the default install method - managed updates (pinned to its App
      version, or the plain winget command until it has one) or the winget
      command - and its WAU dependency removed. -preview lists them without
      changing anything; -auto (at start) switches only the apps not in
      Intune yet, which need nothing sent. With Undo.
    #>
    param($Data)
    $all = @((Read-WebCatalogRecords).Apps)
    $rows = New-Object System.Collections.Generic.List[object]
    foreach ($a in $all) { $use = @(Get-WauUse $a); if ($use.Count) { $rows.Add([ordered]@{ app = [string]$a.appName; use = $use; deployed = [bool]$a.appId; hasVersion = [bool](Test-ReleaseVersionText ([string]$(if ($a.metadata) { $a.metadata.appVersion }))) }) } }
    $wauApp = @($all | Where-Object { (Test-WauAppName $_.appName) -or (Test-WauAppName $_.wingetId) } | ForEach-Object { [string]$_.appName })
    if ($Data.preview) { return @{ ok = $true; apps = $rows.ToArray(); wauApp = $wauApp } }
    $undo = New-WebUndo 'Switch from Winget-AutoUpdate to managed updates'
    $changed = New-Object System.Collections.Generic.List[string]
    $noVersion = New-Object System.Collections.Generic.List[string]
    $managed = ([string]$Global:App.DefaultAppSettings.WingetInstallMethod) -ne 'Winget'
    $byHand = New-Object System.Collections.Generic.List[string]
    $dropped = New-Object System.Collections.Generic.List[string]
    $carried = New-Object System.Collections.Generic.List[string]
    $tookId = New-Object System.Collections.Generic.List[string]
    $mismatch = New-Object System.Collections.Generic.List[string]
    foreach ($a in @($all | Where-Object { @(Get-WauUse $_).Count })) {
        if (Get-WebAppRelease $a) { continue }
        if ($Data.auto -and $a.appId) { continue }
        $m = $a.metadata
        $before = (ConvertTo-Json @($m.installCommand, $m.uninstallCommand, @($m.dependencies), [bool]$a.managedUpdates) -Compress -Depth 4)
        if ($m.PSObject.Properties['dependencies']) { $m.dependencies = @(@($m.dependencies) | Where-Object { $_ -and -not (Test-WauAppName ([string]$_)) }) }
        $isWau = $a.wingetId -and -not (Test-StoreProductId ([string]$a.wingetId)) -and (Get-AppWingetInstallMethod -WingetId $a.wingetId -InstallCommand ([string]$m.installCommand) -UninstallCommand ([string]$m.uninstallCommand)) -eq 'WAU'
        # Commands in another wording (other path, quotes, switches) that still run Winget-Install.ps1 for this app's own ID are WAU's too.
        if (-not $isWau -and $a.wingetId -and -not (Test-StoreProductId ([string]$a.wingetId)) -and (Test-WauCommandForId -WingetId ([string]$a.wingetId) -Command ([string]$m.installCommand))) { $isWau = $true }
        # No Winget ID in the catalog yet: the one the WAU command installs is the app's (that's what devices got).
        # Another one than the catalog's: not guessed - the message names both.
        if (-not $isWau) {
            $cmdId = Get-WauCommandId ([string]$m.installCommand)
            if ($cmdId -and -not ([string]$a.wingetId).Trim()) { $a.wingetId = $cmdId; $tookId.Add("$($a.appName) ($cmdId)"); $isWau = $true }
            elseif ($cmdId -and [string]$a.wingetId -ine $cmdId) { $mismatch.Add("$($a.appName): the command installs $cmdId, the Winget ID says $($a.wingetId)"); continue }
        }
        if ($isWau) {
            # The winget options WAU passed after the ID (--override /S ...) carry over to winget's own command - when they're
            # options it may take (ConvertTo-WingetOptionText); others are left out and listed.
            $carry = ''
            $extras = Get-WauCommandExtras ([string]$m.installCommand)
            if ($extras) {
                $o = ConvertTo-WingetOptionText $extras
                if ($o.Ok) { $carry = $o.Options; $carried.Add("$($a.appName) ($carry)") } else { $dropped.Add("$($a.appName) ($extras - $($o.Error))") }
            }
            $hasVersion = Test-ReleaseVersionText ([string]$m.appVersion)
            # Managed updates only with a version to pin. Without one an app in Intune would be refused by Send (it needs
            # the version first) and keep WAU there - so it gets the plain winget command now, managed updates once it has one.
            if ($managed -and ($hasVersion -or -not $a.appId)) { $a.managedUpdates = $true }
            # The plain winget form first (with the carried options): Set-ManagedAppPin then pins exactly that, options included.
            $c = Get-WingetCommandLines -WingetId $a.wingetId -Method 'Winget' -InstallContext ([string]$m.installContext) -Options $carry
            # Pinned, the command gets a little longer still: options that would take it past Intune's 1024 characters are left out.
            if ($carry -and $c.Install.Length -gt 960) {
                $carried.Remove("$($a.appName) ($carry)") | Out-Null; $dropped.Add("$($a.appName) ($extras - too long for Intune's install command)"); $carry = ''
                $c = Get-WingetCommandLines -WingetId $a.wingetId -Method 'Winget' -InstallContext ([string]$m.installContext)
            }
            $m.installCommand = $c.Install; $m.uninstallCommand = $c.Uninstall
            $m.returnCodes = @(Add-WingetRetryReturnCode $m.returnCodes)
            if (-not ($a.managedUpdates -and (Set-ManagedAppPin $a)) -and $a.managedUpdates) { $noVersion.Add([string]$a.appName) }
            # Pinned, the command is longer: past Intune's 1024 characters the options stay out after all.
            if ($carry -and ([string]$m.installCommand).Length -gt 1024) {
                [void]$carried.Remove("$($a.appName) ($carry)"); $dropped.Add("$($a.appName) ($extras - too long for Intune's install command)")
                $c = Get-WingetCommandLines -WingetId $a.wingetId -Method 'Winget' -InstallContext ([string]$m.installContext)
                $m.installCommand = $c.Install; $m.uninstallCommand = $c.Uninstall
                if ($a.managedUpdates) { [void](Set-ManagedAppPin $a) }
            }
        }
        elseif (@(Get-WauUse $a) -contains 'commands') { $byHand.Add([string]$a.appName) }
        # Only what really changed counts (and is written): an app whose WAU commands were edited by hand stays as it is.
        if ((ConvertTo-Json @($m.installCommand, $m.uninstallCommand, @($m.dependencies), [bool]$a.managedUpdates) -Compress -Depth 4) -eq $before) { continue }
        Write-WebAppFile -App $a -Undo $undo
        $changed.Add([string]$a.appName)
    }
    if ($byHand.Count -and -not $Data.auto) { Write-Log "[WARN] Not switched - their Winget-AutoUpdate commands were edited by hand, change them in the editor (Install with): $($byHand -join ', ')." }
    if (-not $changed.Count) { return @{ ok = $true; changed = @(); noVersion = @(); deployed = @(); byHand = $byHand.ToArray(); mismatch = $mismatch.ToArray(); dropped = @(); carried = @(); wauApp = $wauApp } }
    if ($tookId.Count) { Write-Log "[OK] Took the Winget ID from the WAU command (none was set): $($tookId -join '; ')." }
    if ($mismatch.Count -and -not $Data.auto) { Write-Log "[WARN] Not switched - the WAU command installs another Winget ID than the app has: $($mismatch -join '; ')." }
    if ($carried.Count) { Write-Log "[OK] Carried WAU's extra winget options over: $($carried -join '; ')." }
    if ($dropped.Count) { Write-Log "[WARN] Left out WAU options winget's own command can't take: $($dropped -join '; ')." }
    Save-WebUndo $undo
    Write-Log "[OK] Switched $(Format-Count ($changed.Count) 'app') from Winget-AutoUpdate to $(if ($managed) { 'managed updates' } else { 'the winget command' })$(if ($noVersion.Count) { " ($($noVersion.Count) still need an App version: $($noVersion -join ', '))" })."
    return @{ ok = $true; changed = $changed.ToArray(); noVersion = $noVersion.ToArray(); deployed = @($all | Where-Object { $changed -contains $_.appName -and $_.appId } | ForEach-Object { [string]$_.appName }); byHand = $byHand.ToArray(); mismatch = $mismatch.ToArray(); tookId = $tookId.ToArray(); dropped = $dropped.ToArray(); carried = $carried.ToArray(); wauApp = $wauApp }
}
