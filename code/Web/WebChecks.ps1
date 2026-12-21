# Intune App Catalog & Deployment
# Copyright (C) 2026 Viktor Ljuca <https://monsama.ch>
# SPDX-License-Identifier: GPL-2.0-or-later

<#
.SYNOPSIS
    The web interface's Checks page: every check, and the fixes for what
    they find. The findings come from the same
    functions (code\Private\Catalog\CheckFindings.ps1).

    Stages:
      checks-run      the catalog's dependencies, the Intune link (apps
                      only in Intune, renamed, App ID gone or missing),
                      Entra groups, and what the last audit found
      checks-details  each deployed app's metadata, groups and dependencies
                      against Intune (SyncMetadata step, a job)
      checks-assign   assignments in Intune the catalog doesn't have
                      (BatchAssign Preview, a job)
      checks-winget   Winget IDs winget no longer knows
#>

function Global:ConvertTo-WebFindingRow {
    # A finding (New-CheckFinding) as the page's row.
    param($Finding)
    $f = $Finding
    return [ordered]@{
        key = [string]$f.Key; area = [string]$f.Area; app = [string]$f.App; catalogName = [string]$f.CatalogName; appId = [string]$f.AppId
        problem = [string]$f.Problem; catalog = (Get-CheckValueText $f.Catalog); intune = (Get-CheckValueText $f.Intune)
        actions = @($f.Actions); failed = [bool]$f.Failed; cached = [bool]$f.Cached
        checkedAt = $(if ($f.CheckedAt) { ([datetime]$f.CheckedAt).ToString('yyyy-MM-dd HH:mm', [Globalization.CultureInfo]::InvariantCulture) } else { '' })
        data = $f.Data
    }
}

function Global:Get-WebCheckApps {
    # The catalog's apps, narrowed to -Names when given.
    param([string[]]$Names)
    $apps = @((Read-WebCatalogRecords).Apps)
    $wanted = @($Names | Where-Object { $_ })
    if ($wanted.Count) { $apps = @($apps | Where-Object { $wanted -contains [string]$_.appName }) }
    return $apps
}

function Global:Get-WebIntuneApps {
    <#
      The ids of every app in the connected tenant, for the Apps list to
      tell "Deployed" from an App ID this tenant doesn't know (a catalog
      copied from another tenant, an app deleted in Intune). Kept for five
      minutes per connection; -force reads again.
    #>
    param($Data)
    if (-not (Test-GraphCredentialsConfigured -Quiet)) { return @{ ok = $false; state = 'none'; error = 'Not connected.' } }
    $key = "$($Global:App.GraphTenantId)|$($Global:App.GraphClientId)"
    $cache = $Global:App.IntuneAppsCache
    if (-not $Data.force -and $cache -and $cache.Key -eq $key -and ((Get-Date) - $cache.At).TotalMinutes -lt 5) {
        return @{ ok = $true; ids = $cache.Ids; apps = $cache.Apps; at = $cache.At.ToString('HH:mm'); cached = $true }
    }
    $read = Invoke-WebGraph -Permission 'DeviceManagementApps.ReadWrite.All' -Action {
        param($Graph)
        $list = New-Object System.Collections.Generic.List[object]
        $uri = 'https://graph.microsoft.com/beta/deviceAppManagement/mobileApps?$select=id,displayName&$top=999'
        while ($uri) {
            $page = & $Graph $uri
            foreach ($v in @($page.value)) {
                # Built first, then added: [ordered] straight inside a method call doesn't parse in Windows PowerShell.
                $odataType = [string]$v.'@odata.type'
                $one = [ordered]@{ id = ([string]$v.id).ToLowerInvariant(); name = [string]$v.displayName; type = ($odataType -replace '^#microsoft\.graph\.', '') }
                $list.Add($one)
            }
            $uri = [string]$page.'@odata.nextLink'
        }
        , $list.ToArray()
    }
    if (-not $read.ok) { return @{ ok = $false; state = 'error'; error = $read.error } }
    # Every app in the tenant: its id for "is this App ID here", its name and type for "only in Intune" on the Apps page.
    $appsNow = @($read.value)
    $Global:App.IntuneAppsCache = @{ Key = $key; At = (Get-Date); Ids = @($appsNow | ForEach-Object { $_.id }); Apps = $appsNow }
    return @{ ok = $true; ids = @($appsNow | ForEach-Object { $_.id }); apps = $appsNow; at = (Get-Date).ToString('HH:mm'); cached = $false }
}

function Global:Get-WebCatalogGroupNames {
    # Pure: every group name the apps use, in any role, once (case-insensitively), sorted.
    param($Apps)
    $seen = @{}
    foreach ($a in @($Apps)) {
        foreach ($g in @(@($a.requiredFor) + @($a.availableFor) + @($a.uninstallFor) + @($a.excludeFor))) {
            $n = ([string]$g).Trim() -replace '\s+', ' '
            # All users / All devices: Intune's own targets, never looked up in Entra ID.
            if (Get-AllTargetInfo $n) { continue }
            if ($n -and -not $seen.ContainsKey($n.ToLowerInvariant())) { $seen[$n.ToLowerInvariant()] = $n }
        }
    }
    return @($seen.Values | Sort-Object)
}

function Global:Invoke-WebChecks {
    <#
      The checks that need no step script. -names narrows them to some apps
      (Re-check); the Intune and Entra ID reads still cover the whole tenant,
      since "not in the catalog" can only be said about all of it.
    #>
    param($Data)
    $names = @($Data.names | ForEach-Object { [string]$_ } | Where-Object { $_ })
    $all = @((Read-WebCatalogRecords).Apps)
    $apps = @(if ($names.Count) { $all | Where-Object { $names -contains [string]$_.appName } } else { $all })
    $findings = New-Object System.Collections.Generic.List[object]
    $notes = New-Object System.Collections.Generic.List[string]
    foreach ($f in @(Get-DependencyFindings -Apps $all)) { if (-not $names.Count -or $names -contains [string]$f.CatalogName) { $findings.Add($f) } }
    # Own packages: what doesn't fit together in the package (2.36.0) - local, no Intune needed.
    foreach ($a in @($apps | Where-Object { -not $_.wingetId -and $_.metadata })) {
        $ws = @(Get-WebPackageWarnings $a)
        if ($ws.Count) { $findings.Add((New-CheckFinding -Area 'Package' -App $a.appName -CatalogName $a.appName -AppId ([string]$a.appId) -Problem ($ws -join ' ') -Actions @('EditApp'))) }
    }
    try { Load-LastAuditCache } catch { }
    foreach ($f in @(Get-CachedAuditFindings -Apps $apps -LastAuditResults $Global:App.LastAuditResults)) { $findings.Add($f) }

    $read = $null
    $summary = ''
    if (-not (Test-GraphCredentialsConfigured -Quiet)) { $notes.Add('Intune and Entra ID were not checked: no connection set up (Settings).') }
    elseif (-not (Test-GraphModuleHere)) { $notes.Add("Intune and Entra ID were not checked: the Microsoft.Graph.Authentication module isn't installed.") }
    else {
        $read = Invoke-WebGraph -Permission 'DeviceManagementApps.ReadWrite.All and Group.Read.All' -Action {
            param($Graph)
            $pages = {
                param([string]$Uri)
                $items = New-Object System.Collections.Generic.List[object]
                while ($Uri) { $page = & $Graph $Uri; foreach ($v in @($page.value)) { $items.Add($v) }; $Uri = [string]$page.'@odata.nextLink' }
                # One item at a time: the callers pipe this into ForEach-Object,
                # which would otherwise get the whole list as a single item.
                $items.ToArray()
            }
            # Windows apps only (2.38.32): the tenant's iOS, Android and macOS apps were "in Intune, not in the catalog" -
            # with Add to catalog - while the Apps page leaves them out, as this catalog is for Windows.
            $winTypes = '^(win32LobApp|winGetApp|windowsMicrosoftEdgeApp|officeSuiteApp|windowsMobileMSI|windowsUniversalAppX|windowsStoreApp|microsoftStoreForBusinessApp|windowsWebApp|webApp|windowsAppX|win32CatalogApp)$'
            # publishingState (2.38.106): a package whose upload didn't finish - devices get nothing to download (0x87D30065).
            $intuneApps = @(& $pages 'https://graph.microsoft.com/beta/deviceAppManagement/mobileApps?$select=id,displayName,publishingState&$top=999' |
                Where-Object { -not [string]$_.'@odata.type' -or (([string]$_.'@odata.type') -replace '^#?microsoft\.graph\.', '') -match $winTypes } |
                ForEach-Object { [pscustomobject]@{ id = [string]$_.id; displayName = [string]$_.displayName; type = [string]$_.'@odata.type'; publishingState = [string]$_.publishingState; committedContentVersion = $null } })
            # The Win32 apps' committed package - read on its own: a tenant that refuses it only loses this check.
            # Graph's cast to the Win32 type first (2.38.115: a select of a Win32 property on all apps may be refused),
            # then the filter by type. A tenant that refuses both only loses this check.
            $cv = $null
            foreach ($u in @('https://graph.microsoft.com/beta/deviceAppManagement/mobileApps/microsoft.graph.win32LobApp?$select=id,committedContentVersion&$top=999',
                    ("https://graph.microsoft.com/beta/deviceAppManagement/mobileApps?`$filter=" + [Uri]::EscapeDataString("isof('microsoft.graph.win32LobApp')") + '&$select=id,committedContentVersion&$top=999'))) {
                try {
                    $got = @{}
                    foreach ($w in @(& $pages $u)) { if ($w -and $w.id) { $got[([string]$w.id).ToLowerInvariant()] = [string]$w.committedContentVersion } }
                    $cv = $got; break
                }
                catch { }
            }
            if ($cv) { foreach ($i in $intuneApps) { $k = $i.id.ToLowerInvariant(); if ($cv.ContainsKey($k)) { $i.committedContentVersion = $cv[$k] } } }
            # Only the groups the catalog names, 15 to a request - not every group
            # and user in the tenant, which in a big one is hundreds of pages.
            # A tenant that refuses the "in" filter gets the full list instead.
            $directory = New-Object System.Collections.Generic.List[object]
            $wanted = @(Get-WebCatalogGroupNames -Apps $apps)
            $byName = $true
            try {
                foreach ($uri in @(Get-GroupLookupUris -Names $wanted)) {
                    foreach ($g in @(& $pages $uri)) { $directory.Add([pscustomobject]@{ displayName = [string]$g.displayName; type = 'Group'; id = [string]$g.id; upn = '' }) }
                }
            }
            catch {
                $byName = $false
                $directory.Clear()
                foreach ($g in @(& $pages 'https://graph.microsoft.com/v1.0/groups?$select=id,displayName&$top=999')) { $directory.Add([pscustomobject]@{ displayName = [string]$g.displayName; type = 'Group'; id = [string]$g.id; upn = '' }) }
            }
            @{ IntuneApps = $intuneApps; Directory = $directory.ToArray(); Wanted = $wanted.Count; ByName = $byName }
        }
        if ($read.ok) {
            foreach ($f in @(Get-IntuneLinkFindings -Apps $all -IntuneApps $read.value.IntuneApps)) {
                if (-not $names.Count -or -not $f.CatalogName -or $names -contains [string]$f.CatalogName) { $findings.Add($f) }
            }
            foreach ($f in @(Get-EntraGroupFindings -Apps $apps -Directory $read.value.Directory)) { $findings.Add($f) }
            foreach ($f in @(Get-IntuneContentFindings -Apps $apps -IntuneApps $read.value.IntuneApps)) { $findings.Add($f) }
            # What was compared - not a warning (notes are what was NOT compared). Only the catalog's groups count, also when the tenant was read in full.
            # Each catalog group once (two Entra groups of one name count once), spacing as Get-EntraGroupFindings compares it.
            $norm = { param($t) (([string]$t).Trim() -replace '\s+', ' ').ToLowerInvariant() }
            $wantedSet = @{}; foreach ($n in @(Get-WebCatalogGroupNames -Apps $apps)) { $wantedSet[(& $norm $n)] = $true }
            $foundCount = @($read.value.Directory | ForEach-Object { & $norm $_.displayName } | Where-Object { $wantedSet.ContainsKey($_) } | Select-Object -Unique).Count
            $summary = "Compared with $(Format-Count (@($read.value.IntuneApps).Count) 'app') in Intune; $foundCount of the $(Format-Count ($read.value.Wanted) 'group') the catalog uses found in Entra ID$(if (-not $read.value.ByName) { ' (read in full - this tenant refused a lookup by name)' })."

        }
        else { $notes.Add("Intune and Entra ID could not be checked: $($read.error)") }
    }
    $rows = @($findings | ForEach-Object { ConvertTo-WebFindingRow $_ })
    Write-Log "[INFO] Checks: $(Format-Count ($rows.Count) 'finding'). $summary $($notes -join ' ')"
    return @{ ok = $true; findings = $rows; notes = $notes.ToArray(); summary = $summary; deployed = @($apps | Where-Object { $_.appId } | ForEach-Object { $_.appName }).Count
        winget = @($apps | Where-Object { $_.wingetId -and -not (Test-StoreProductId ([string]$_.wingetId)) } | ForEach-Object { $_.appName }).Count; connected = [bool]($read -and $read.ok) }
}

function Global:Start-WebCheckDetails {
    # Each deployed app (or -names) against Intune: SyncMetadata, read-only. Complete-WebCheckDetails turns it into findings.
    param($Data)
    $apps = @(Get-WebCheckApps -Names @($Data.names) | Where-Object { $_.appId })
    if ($apps.Count -eq 0) { return @{ ok = $false; error = 'No deployed app to check.' } }
    if (-not (Test-GraphCredentialsConfigured -Quiet)) { return @{ ok = $false; error = 'Set up the connection in Settings first.' } }
    $resultPath = Join-Path $env:TEMP (".intunepkg_checks_result_" + [guid]::NewGuid().ToString('N') + ".json")
    $config = @{ TenantId = $Global:App.GraphTenantId; ClientId = $Global:App.GraphClientId; CertificateThumbprint = $Global:App.GraphCertificateThumbprint
        Apps = @($apps | ForEach-Object { @{ AppName = $_.appName; AppId = $_.appId } }); OutputResultPath = $resultPath }
    return (Start-WebStepJob -ScriptContent $Global:App.EmbeddedSyncMetadataScript -Name 'checksdetails' -ConfigJson ($config | ConvertTo-Json -Depth 6) -ResultPath $resultPath `
        -Kind "Check $(Format-Count ($apps.Count) 'deployed app') in detail" -After @{ Kind = 'checkdetails'; Names = @($apps | ForEach-Object { [string]$_.appName }) })
}

function Global:Complete-WebCheckDetails {
    # SyncMetadata's results as Metadata / Groups / Dependencies findings, and into the last-audit cache (the Apps list's Last audit).
    param([hashtable]$After, $Result)
    $catalog = @((Read-WebCatalogRecords).Apps)
    try { Load-LastAuditCache } catch { }
    $new = New-Object System.Collections.Generic.List[object]
    $changed = New-Object System.Collections.Generic.List[string]
    foreach ($one in @($Result.results)) {
        $app = @($catalog | Where-Object { [string]$_.appName -eq [string]$one.AppName }) | Select-Object -First 1
        if (-not $app) { continue }
        # Linked to a Microsoft Store app (new) but without its Store ID in the catalog (2.38.30): Intune says what it is -
        # taken over (Company Portal and the like showed as an own installer).
        $sid = Get-StoreIdFromSync $one
        if ($sid -and -not $app.wingetId -and -not $app.office) {
            # One app's catalog file busy (another admin saving) mustn't fail the whole check (2.38.31) - said, and left for the next run.
            try {
                [void](Update-WebCatalogApp -Name ([string]$app.appName) -Change { param($x) $x.wingetId = $sid; $x.intuneAppType = 'Microsoft Store app (new)'; $x.managedUpdates = $false }.GetNewClosure())
                Add-WebHistoryEntry -App ([string]$app.appName) -Kind 'catalog' -Text "Store product ID $sid taken from Intune (it is a Microsoft Store app there)"
                Write-Log "[OK] $($app.appName): Store product ID $sid taken from Intune - it is a Microsoft Store app there."
                $changed.Add([string]$app.appName)
                $fresh = @((Read-WebCatalogRecords).Apps | Where-Object { [string]$_.appName -eq [string]$one.AppName }) | Select-Object -First 1
                if ($fresh) { $app = $fresh }
            }
            catch { Write-Log "[WARN] $($app.appName) is a Microsoft Store app in Intune ($sid), but its Store ID couldn't be saved now: $($_.Exception.Message) - the next check tries again." }
        }
        # Its own earlier releases (2.38.33): a promotion leaves the new app superseding the old one in Intune, and apps that
        # depend on it still pointing at "<name> <version> (superseded)". Neither is a difference the catalog has to know.
        # A managed app is compared as it would be sent (2.38.38): pinned to its version in today's form - a file written
        # by an earlier version kept the old detection script and return codes, which were never what Intune gets.
        if ($app.managedUpdates -and $app.wingetId -and $app.metadata) {
            $app = $app.PSObject.Copy(); $app.metadata = $app.metadata.PSObject.Copy(); [void](Set-ManagedAppPin $app)
            # Intune's script in an earlier form of this tool's own, for the same version (sweep 2.78.0: a promotion or
            # rollback rewrote the catalog's in today's form, Intune kept the one sent then) - what a save keeps too, so
            # no difference: Set-ManagedAppPin keeps an own older form at its version, and rewrites anything else.
            $rd = if ($one.Metadata) { $one.Metadata.detectionRule } else { $null }
            if ($rd -and [string]$rd.Type -eq 'Script') {
                $try = $app.PSObject.Copy(); $try.metadata = $app.metadata.PSObject.Copy(); $try.metadata.detectionRule = $rd
                [void](Set-ManagedAppPin $try)
                if ([string]$try.metadata.detectionRule.Script_Content -ceq [string]$rd.Script_Content) { $app.metadata.detectionRule = $rd }
            }
        }
        # Sent as a package (2.76.2): Intune runs its package's script, not the winget command - that is no difference.
        # 2.77.1: for every app sent so, not only one with managed updates.
        if ([string]$app.deliverySent -eq 'package' -and $app.metadata) {
            $app = $app.PSObject.Copy(); $app.metadata = $app.metadata.PSObject.Copy()
            $app.metadata.installCommand = Get-WebSentInstallCommand -App $app -CatalogCommand ([string]$app.metadata.installCommand)
        }
        # 2.38.34: on the catalog's side too - an earlier Pull may have stored the old release's ID or name there.
        if ($one.Metadata) {
            $catNames = @($catalog | ForEach-Object { [string]$_.appName })
            $one.Metadata = Get-MetadataWithoutOwnReleases -Metadata $one.Metadata -App $app -CatalogNames $catNames
            if ($app.metadata) { $app = $app.PSObject.Copy(); $app.metadata = Get-MetadataWithoutOwnReleases -Metadata $app.metadata -App $app -CatalogNames $catNames }
        }
        # A Microsoft Store app has no install commands or detection in Intune to compare - its settings aren't checked.
        # Nor Intune's other own types (2.38.42) - only a Win32 app's settings are sent from here.
        $isStore = (Test-StoreProductId ([string]$app.wingetId)) -or [bool]$app.office -or (-not ([string]$app.wingetId).Trim() -and [bool](Get-NonPackageAppHint $app))
        # Nor their dependencies (2.38.32): Intune's Store and Microsoft 365 app types take none from here - a permanent "differ".
        foreach ($f in @(Get-AppDetailFindings -CatalogApp $app -Result $one)) { if ($isStore -and [string]$f.Area -in 'Metadata', 'Dependencies') { continue }; $new.Add($f) }
        $texts = Get-AuditSummaryTexts -CatalogApp $app -Result $one
        # Store apps and Microsoft 365 Apps: their settings aren't compared (above) - the audit says OK for them too (2.38.31:
        # Home kept "differs" for fields Intune doesn't have on those types).
        if ($isStore) { $texts.Metadata = 'OK'; $texts.Dependencies = 'OK' }
        # Microsoft 365 Apps' own settings (2.38.42): compared with what Intune has - a channel or app changed in the
        # portal was neither seen nor pulled, and the next send put the catalog's back without a word.
        if ($app.office -and -not ([string]$app.wingetId).Trim() -and $app.appId) {
            $od = Get-WebOfficeDiff -App $app
            if ($od) {
                $new.Add((New-CheckFinding -Area 'Metadata' -App ([string]$app.appName) -CatalogName ([string]$app.appName) -AppId ([string]$app.appId) -Problem 'Microsoft 365 settings differ' -Catalog $od.Local -Intune $od.Remote -Actions @('PushMetadata', 'Pull')))
                $texts.Metadata = 'Microsoft 365 settings differ'
            }
        }
        Set-LastAuditCacheEntry -AppName ([string]$one.AppName) -Metadata $texts.Metadata -Groups $texts.Groups -Dependencies $texts.Dependencies
    }
    Save-LastAuditCache
    return @{ ok = $true; areas = @('Metadata', 'Groups', 'Dependencies'); names = @($After.Names); findings = @($new | ForEach-Object { ConvertTo-WebFindingRow $_ }); changed = $changed.ToArray() }
}

function Global:Start-WebCheckAssign {
    # Assignments Intune has that the catalog doesn't: BatchAssign in Preview, which changes nothing.
    param($Data)
    $apps = @(Get-WebCheckApps -Names @($Data.names) | Where-Object { $_.appId })
    if ($apps.Count -eq 0) { return @{ ok = $false; error = 'No deployed app to check.' } }
    if (-not (Test-GraphCredentialsConfigured -Quiet)) { return @{ ok = $false; error = 'Set up the connection in Settings first.' } }
    $resultPath = Join-Path $env:TEMP (".intunepkg_checks_result_" + [guid]::NewGuid().ToString('N') + ".json")
    $config = @{ TenantId = $Global:App.GraphTenantId; ClientId = $Global:App.GraphClientId; CertificateThumbprint = $Global:App.GraphCertificateThumbprint
        Mode = 'Preview'; OutputResultPath = $resultPath
        Apps = @($apps | ForEach-Object { @{ AppName = $_.appName; AppId = $_.appId; RequiredGroups = @($_.requiredFor); AvailableGroups = @($_.availableFor); UninstallGroups = @($_.uninstallFor); ExcludeGroups = @($_.excludeFor); FilterName = [string]$_.assignmentFilter; FilterMode = [string]$_.assignmentFilterMode; Notifications = (Get-WebAppNotifications $_) } }) }
    return (Start-WebStepJob -ScriptContent $Global:App.EmbeddedBatchAssignScript -Name 'checksassign' -ConfigJson ($config | ConvertTo-Json -Depth 8) -ResultPath $resultPath `
        -Kind "Check $(Format-Count ($apps.Count) 'app')' assignments" -After @{ Kind = 'checkassign'; Names = @($apps | ForEach-Object { [string]$_.appName })
            # 2.80.52: each app's groups as they were checked - one found the same as Intune is noted as sent only if
            # it wasn't changed while the check ran.
            Snap = $($sn = @{}; foreach ($x in $apps) { $sn[[string]$x.appName] = (ConvertTo-Json -InputObject (Get-WebAppSentValues $x).g -Compress -Depth 4) }; $sn) })
}

function Global:Complete-WebCheckAssign {
    param([hashtable]$After, $Result)
    $catalog = @((Read-WebCatalogRecords).Apps)
    try { Load-LastAuditCache } catch { }
    $new = New-Object System.Collections.Generic.List[object]
    $healed = New-Object System.Collections.Generic.List[string]
    foreach ($one in @($Result.data)) {
        $app = @($catalog | Where-Object { [string]$_.appName -eq [string]$one.AppName }) | Select-Object -First 1
        if (-not $app) { continue }
        $chg = Get-AssignmentChangeFindings -CatalogApp $app -ToAdd @($one.ToAdd) -ToRemove @($one.ToRemove)
        foreach ($f in @($chg.Findings)) { $new.Add($f) }
        # What the device shows (2.38.109): Intune's Required assignments show something else than the catalog says -
        # changed in the Intune portal, or sent before the setting existed.
        if (@($one.Settings).Count) { $new.Add((Get-NotificationFinding -CatalogApp $app -Labels @($one.Settings) -Want ([string]$one.Notifications) -Intune ([string]$one.IntuneNotifications))) }
        Set-LastAuditCacheEntry -AppName ([string]$one.AppName) -Unknown ([string]$chg.Text)
        # 2.80.52: Intune has exactly the catalog's groups - so that is what was sent. A "Changes to send" left standing
        # (a group taken off in the Intune portal, a note lost) goes; nothing is sent. Checks and the nightly run both.
        $snapNow = if ($After.Snap) { [string]$After.Snap.([string]$one.AppName) } else { '' }
        $clean = -not @($one.ToAdd).Count -and -not @($one.ToRemove).Count -and -not @($one.Settings).Count -and -not @($one.Unresolved).Count
        if ($clean -and $snapNow -and (ConvertTo-Json -InputObject (Get-WebAppSentValues $app).g -Compress -Depth 4) -eq $snapNow -and ([string](Get-WebUnsent -App $app -Sent (Read-WebSentStamps))) -match 'groups') {
            try { Set-WebSentStamp -Names @([string]$app.appName) -Part 'g'; $healed.Add([string]$app.appName) } catch { Write-Log "[WARN] $($app.appName): couldn't note what Intune has: $($_.Exception.Message)" }
        }
    }
    if ($healed.Count) { Write-Log "[OK] Intune has the catalog's groups - noted as sent (nothing was sent): $($healed -join ', ')." }
    Save-LastAuditCache
    return @{ ok = $true; areas = @('Unknown assignments', 'Assignment filter', 'Notifications'); names = @($After.Names); findings = @($new | ForEach-Object { ConvertTo-WebFindingRow $_ }); healed = $healed.ToArray() }
}

function Global:Save-WebWingetLatest {
    <#
      winget's newest versions (2.38.119), kept in the catalog's .integrity
      folder: the nightly run is a process of its own, and a restarted
      server had none - the Updates page then said nothing was newer.
      -Ids: the packages just asked - only those are written over the file
      (2.38.120: every version this process had once read went back over
      newer ones the nightly run had written meanwhile). -Full: winget was
      asked about every app, which is the time the Updates page shows.
    #>
    param([string[]]$Ids, [switch]$Full)
    if (-not $Global:App.WingetLatest) { return }
    try {
        $file = Join-Path (Get-WebIntegrityFolder -Create) 'winget-latest.json'
        $map = [ordered]@{}; $at = ''
        # A file that can't be read (half-written, edited by hand) is started again - not kept as it is for ever.
        try {
            if (Test-Path -LiteralPath $file) {
                $old = Get-Content -LiteralPath $file -Raw -Encoding UTF8 | ConvertFrom-Json
                if ($old -and $old.versions) { foreach ($p in @($old.versions.PSObject.Properties)) { $map[[string]$p.Name] = [string]$p.Value } }
                $at = $old.at; if ($at -is [datetime]) { $at = $at.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ', [Globalization.CultureInfo]::InvariantCulture) }
            }
        }
        catch { $map = [ordered]@{}; $at = '' }
        foreach ($k in @($Ids | Where-Object { $_ } | ForEach-Object { ([string]$_).ToLowerInvariant() } | Select-Object -Unique)) {
            $v = [string]$Global:App.WingetLatest[$k]
            if ($v) { $map[$k] = $v }
        }
        if ($Full) { $at = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ', [Globalization.CultureInfo]::InvariantCulture) }
        # Written aside, then swapped in: the server and the nightly run may write it at the same moment.
        $tmp = "$file.$PID.tmp"
        [System.IO.File]::WriteAllText($tmp, (ConvertTo-Json -InputObject ([ordered]@{ at = [string]$at; versions = $map }) -Depth 3), (New-Object System.Text.UTF8Encoding($false)))
        Move-Item -LiteralPath $tmp -Destination $file -Force
        # This process has the file's versions as well now - the ones another wrote meanwhile included.
        $Global:App.WingetFileStamp = $null
        Sync-WebWingetLatest
    }
    catch { Write-Log "[WARN] winget's versions couldn't be kept: $($_.Exception.Message)" }
}

function Global:Sync-WebWingetLatest {
    # What another process (the nightly run, Run now) or this server before a restart asked of winget (2.38.119) - read
    # again only when the file changed. Its versions are the newer ones: every ask here writes the file as well.
    try {
        $file = Join-Path (Get-WebIntegrityFolder) 'winget-latest.json'
        if (-not (Test-Path -LiteralPath $file)) { return }
        $stamp = (Get-Item -LiteralPath $file).LastWriteTimeUtc.Ticks
        if ($Global:App.WingetFileStamp -eq $stamp) { return }
        # Noted before it is read: a file that can't be read is said once, not at every page load.
        $Global:App.WingetFileStamp = $stamp
        $o = Get-Content -LiteralPath $file -Raw -Encoding UTF8 | ConvertFrom-Json
        if (-not $Global:App.WingetLatest) { $Global:App.WingetLatest = [hashtable]::Synchronized(@{}) }
        if ($o -and $o.versions) {
            foreach ($p in @($o.versions.PSObject.Properties)) {
                $id = ([string]$p.Name).Trim().ToLowerInvariant(); $v = ([string]$p.Value).Trim()
                # Only what a winget ID and a version can look like - the file is data, not trusted to be well-formed.
                if ($id -match '^[a-z0-9][a-z0-9._+-]{0,127}$' -and $v -match '^[0-9A-Za-z][0-9A-Za-z._+-]{0,63}$') { $Global:App.WingetLatest[$id] = $v }
            }
        }
        # ConvertFrom-Json on PowerShell 7 turns an ISO time into a DateTime - back to the same text.
        $at = $o.at
        if ($at -is [datetime]) { $at = $at.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ', [Globalization.CultureInfo]::InvariantCulture) }
        $Global:App.WingetCheckedAt = [string]$at
        $Global:App.WingetFileStamp = $stamp
    }
    catch { Write-Log "[WARN] winget's kept versions couldn't be read: $($_.Exception.Message)" }
}

function Global:Invoke-WebCheckWinget {
    # Asks winget about each Winget ID (or -names'). One at a time: winget is a process each time, and they share one source cache.
    param($Data)
    # Store product IDs aren't winget packages (2.38.32): winget's index doesn't have them, so every Store app showed
    # "Winget no longer has this package" - they are asked of the Store's own catalog (the Store tab) instead.
    $apps = @(Get-WebCheckApps -Names @($Data.names) | Where-Object { $_.wingetId -and -not (Test-StoreProductId ([string]$_.wingetId)) })
    if ($apps.Count -eq 0 -and -not @(Get-WebCheckApps -Names @($Data.names) | Where-Object { -not $_.wingetId -and $_.watchWinget }).Count) { return @{ ok = $true; areas = @('Winget ID'); names = @(); findings = @() } }
    if (-not (Get-Command winget.exe -ErrorAction SilentlyContinue) -and -not (Test-WingetIndexUsable)) { return @{ ok = $false; error = "winget.exe isn't on this machine, so Winget IDs can't be checked. It comes with the 'App Installer' package on Windows 10 and 11." } }
    $results = @($apps | ForEach-Object { Test-WingetPackageId -AppName $_.appName -WingetId $_.wingetId })
    # Own packages that watch a winget package for new versions (2.36.0): only its newest version is wanted.
    $watched = @(Get-WebCheckApps -Names @($Data.names) | Where-Object { -not $_.wingetId -and $_.watchWinget } | ForEach-Object { Test-WingetPackageId -AppName $_.appName -WingetId $_.watchWinget })
    # The newest version winget offers, kept for the Apps list ("Newer on winget") until the app restarts.
    if (-not $Global:App.WingetLatest) { $Global:App.WingetLatest = [hashtable]::Synchronized(@{}) }
    foreach ($r in @($results) + @($watched)) { if ($r.Ok -and $r.Version) { $Global:App.WingetLatest[([string]$r.WingetId).ToLowerInvariant()] = [string]$r.Version } }
    Save-WebWingetLatest -Ids @(@($results) + @($watched) | ForEach-Object { [string]$_.WingetId }) -Full:(-not @($Data.names | Where-Object { $_ }).Count)
    $new = @(Get-WingetFindings -Results $results -Apps @((Read-WebCatalogRecords).Apps))
    Write-Log "[INFO] winget: asked about $(Format-Count ($apps.Count) 'Winget ID'), $(Format-Count ($new.Count) 'problem')."
    return @{ ok = $true; areas = @('Winget ID'); names = @($apps | ForEach-Object { [string]$_.appName }); findings = @($new | ForEach-Object { ConvertTo-WebFindingRow $_ })
        versions = @($results | Where-Object { $_.Version } | ForEach-Object { [ordered]@{ app = [string]$_.AppName; version = [string]$_.Version } }) }
}

function Global:Set-WebWingetVersions {
    <#
      Takes winget's newest version (from the last ask, Invoke-WebCheckWinget)
      as the catalog's App version of the named apps - with Undo. The
      install command doesn't change: Winget apps always install winget's
      latest; the version is what Intune and the Company Portal show.
    #>
    param($Data)
    $names = @($Data.names | Where-Object { $_ } | ForEach-Object { [string]$_ })
    if (-not $names.Count) { return @{ ok = $false; error = 'Choose one or more apps first.' } }
    Sync-WebWingetLatest
    $latest = $Global:App.WingetLatest
    $undo = New-WebUndo "Take winget's version"
    $changed = New-Object System.Collections.Generic.List[string]
    $skipped = New-Object System.Collections.Generic.List[string]
    foreach ($a in @((Read-WebCatalogRecords).Apps | Where-Object { $names -contains $_.appName })) {
        $v = if ($latest -and $a.wingetId) { [string]$latest[([string]$a.wingetId).ToLowerInvariant()] } else { '' }
        if (-not $v) { $skipped.Add("$($a.appName) (winget not asked yet)"); continue }
        # A deployed managed app gets a new version only through a release (pilot first) - except its first one:
        # an app just switched to managed updates has none yet, and winget's is where it starts.
        if ($a.managedUpdates -and $a.appId -and $a.metadata -and [string]$a.metadata.appVersion) { $skipped.Add("$($a.appName) (managed - use Release new version)"); continue }
        if (-not $a.metadata) { $a.metadata = Get-DefaultAppMetadata -AppName $a.appName -WingetId $a.wingetId -Uncommon (Test-AppIsUncommon -App $a) }
        if ([string]$a.metadata.appVersion -eq $v) { continue }
        if ($a.metadata.PSObject.Properties.Name -contains 'appVersion') { $a.metadata.appVersion = $v } else { $a.metadata | Add-Member -NotePropertyName appVersion -NotePropertyValue $v }
        [void](Set-ManagedAppPin $a)
        Write-WebAppFile -App $a -Undo $undo
        $changed.Add($a.appName)
    }
    Save-WebUndo $undo
    Write-Log "[OK] Took winget's version for $(Format-Count ($changed.Count) 'app') in the catalog$(if ($changed.Count) { ': ' + ($changed -join ', ') })."
    return @{ ok = $true; changed = $changed.ToArray(); skipped = $skipped.ToArray(); deployed = @((Read-WebCatalogRecords).Apps | Where-Object { $_.appId -and $changed -contains $_.appName } | ForEach-Object { $_.appName }) }
}

function Global:Find-WebWinget {
    # winget search, for Add app and Find Winget ID.
    param($Data)
    $q = ([string]$Data.q).Trim()
    if ($q.Length -lt 2) { return @{ ok = $false; error = 'Type at least 2 characters.' } }
    if ($q.Length -gt 100) { return @{ ok = $false; error = 'That is too long to search for.' } }
    try { $rows = @(Find-WingetPackage -Query $q) }
    catch { return @{ ok = $false; error = $_.Exception.Message } }
    return @{ ok = $true; rows = @($rows | Select-Object -First 100 | ForEach-Object { [ordered]@{ name = $_.Name; id = $_.Id; version = $_.Version; source = $_.Source } }) }
}

function Global:Find-WebStoreApps {
    <#
      Add apps > Microsoft Store (2.38.13): the Store's own catalog, as winget's msstore source asks it - on the server
      too, where there is no winget. On Windows, if the service doesn't answer, winget's own search (its Store results).
    #>
    param($Data)
    $q = ([string]$Data.q).Trim()
    if ($q.Length -lt 2) { return @{ ok = $false; error = 'Type at least 2 characters.' } }
    if ($q.Length -gt 100) { return @{ ok = $false; error = 'That is too long to search for.' } }
    $why = ''
    try {
        # 2.63.0: a Store ID (9N4WGH0Z6VHQ) asked as one - some Store apps (HEVC Video Extensions from Device Manufacturer) are
        # hidden from the Store's search by name, but found by their ID, as winget finds them.
        $body = if ($q -match '^[0-9A-Za-z]{12}$') { @{ Filters = @(@{ PackageMatchField = 'PackageIdentifier'; RequestMatch = @{ KeyWord = $q.ToUpperInvariant(); MatchType = 'Exact' } }) } | ConvertTo-Json -Depth 5 -Compress }
            else { @{ Query = @{ KeyWord = $q; MatchType = 'Substring' } } | ConvertTo-Json -Depth 4 -Compress }
        # TLS 1.2 and UTF-8 bytes: Windows PowerShell 5.1 would otherwise send a non-Latin query as '?'.
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        $resp = Invoke-WebRequest -Method Post -Uri 'https://storeedgefd.dsx.mp.microsoft.com/v9.0/manifestSearch' -Body ([System.Text.Encoding]::UTF8.GetBytes($body)) -ContentType 'application/json; charset=utf-8' -TimeoutSec 20 -UseBasicParsing
        # The answer is a few KB; anything far larger is not the Store (a proxy page, a broken answer) - don't parse it.
        if (([string]$resp.Content).Length -gt 2MB) { throw 'the answer was too large' }
        $answer = ([string]$resp.Content) | ConvertFrom-Json
        $rows = @(ConvertFrom-StoreSearchResult $answer)
        return @{ ok = $true; source = 'store'; rows = @($rows | Select-Object -First 60 | ForEach-Object { [ordered]@{ name = $_.Name; id = $_.Id; publisher = $_.Publisher; version = '' } }) }
    }
    catch { $why = $_.Exception.Message }
    if (-not ($IsLinux -or $IsMacOS)) {
        try {
            $rows = @(Find-WingetPackage -Query $q | Where-Object { Test-StoreProductId ([string]$_.Id) })
            return @{ ok = $true; source = 'winget'; rows = @($rows | Select-Object -First 60 | ForEach-Object { [ordered]@{ name = $_.Name; id = $_.Id; publisher = ''; version = '' } }) }
        }
        catch { $why = "$why / winget: $($_.Exception.Message)" }
    }
    return @{ ok = $false; error = "The Microsoft Store couldn't be searched ($why). Its catalog is at storeedgefd.dsx.mp.microsoft.com - a proxy or firewall may block it." }
}

function Global:Start-WebAddFromIntune {
    # Add to catalog: reads the Intune-only apps (SyncMetadata) and adds them with their settings and groups.
    param($Data)
    $guid = '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'
    $items = @(@($Data.apps) | Where-Object { [string]$_.id -match $guid -and ([string]$_.name).Trim() })
    if ($items.Count -eq 0) { return @{ ok = $false; error = 'Nothing to add.' } }
    if (-not (Test-GraphCredentialsConfigured -Quiet)) { return @{ ok = $false; error = 'Set up the connection in Settings first.' } }
    $resultPath = Join-Path $env:TEMP (".intunepkg_sync_result_" + [guid]::NewGuid().ToString('N') + ".json")
    $config = @{ TenantId = $Global:App.GraphTenantId; ClientId = $Global:App.GraphClientId; CertificateThumbprint = $Global:App.GraphCertificateThumbprint
        Apps = @($items | ForEach-Object { @{ AppName = ([string]$_.name).Trim(); AppId = [string]$_.id } }); OutputResultPath = $resultPath }
    return (Start-WebStepJob -ScriptContent $Global:App.EmbeddedSyncMetadataScript -Name 'syncmeta' -ConfigJson ($config | ConvertTo-Json -Depth 6) -ResultPath $resultPath `
        -Kind "Add $(Format-Count ($items.Count) 'app') from Intune" -After @{ Kind = 'addtocatalog'; Ids = @($items | ForEach-Object { @{ Name = ([string]$_.name).Trim(); Id = [string]$_.id } }) })
}

function Global:ConvertTo-WebCatalogEntryFromSync {
    # Pure: a catalog entry from one SyncMetadata result (which carries no App ID - it's passed in) - what Add to catalog writes.
    param($Result, [string]$AppId)
    $r = $Result
    $groupsKnown = [bool]$r.GroupFetchOk
    return [pscustomobject]@{
        appId = $AppId; appName = ([string]$r.AppName).Trim()
        wingetId = $(if (Get-StoreIdFromSync $r) { Get-StoreIdFromSync $r } elseif ($r.Metadata) { Get-WingetIdFromInstallCommand -InstallCommand ([string]$r.Metadata.installCommand) } else { '' })
        intuneAppType = Get-FriendlyIntuneAppType -ODataType ([string]$r.OdataType); intuneAppVersion = [string]$r.DisplayVersion
        requiredFor = $(if ($groupsKnown) { @(@($r.RequiredGroupNames) | Where-Object { $_ }) } else { @() })
        availableFor = $(if ($groupsKnown) { @(@($r.AvailableGroupNames) | Where-Object { $_ }) } else { @() })
        uninstallFor = $(if ($groupsKnown) { @(@($r.UninstallGroupNames) | Where-Object { $_ }) } else { @() })
        # Its exclusions and filter too (2.79.3) - the first Send assignments stripped them from Intune.
        excludeFor = $(if ($groupsKnown -and $r.PSObject.Properties['ExcludeGroupNames']) { @(@($r.ExcludeGroupNames) | Where-Object { $_ }) } else { @() })
        assignmentFilter = $(if ($r.PSObject.Properties['FilterFetchOk'] -and $r.FilterFetchOk) { [string]$r.FilterName } else { '' })
        assignmentFilterMode = $(if ($r.PSObject.Properties['FilterFetchOk'] -and $r.FilterFetchOk -and [string]$r.FilterName -and [string]$r.FilterMode -eq 'exclude') { 'exclude' } else { 'include' })
        metadata = $r.Metadata
    }
}

function Global:Complete-WebAddFromIntune {
    param([hashtable]$After, $Result)
    $folder = Get-AppFolder -Kind Catalog -Create
    $existing = @((Read-WebCatalogRecords).Apps | ForEach-Object { ([string]$_.appName).ToLowerInvariant() })
    $added = New-Object System.Collections.Generic.List[string]
    $skipped = New-Object System.Collections.Generic.List[string]
    $noGroups = New-Object System.Collections.Generic.List[string]
    foreach ($r in @($Result.results)) {
        $name = ([string]$r.AppName).Trim()
        if (-not $r.Success) { $skipped.Add("$name ($($r.Error))"); continue }
        if ($existing -contains $name.ToLowerInvariant()) { $skipped.Add("$name (already in the catalog)"); continue }
        $id = [string](@($After.Ids | Where-Object { $_.Name -eq $name }) | Select-Object -First 1).Id
        $entry = ConvertTo-AppRecord (ConvertTo-WebCatalogEntryFromSync -Result $r -AppId $id)
        if (-not $r.GroupFetchOk) { $noGroups.Add($name) }
        $file = Join-Path $folder ((Get-SafeFileNameForApp -Name $entry.appName) + '.json')
        if (Test-Path -LiteralPath $file) { $skipped.Add("$name (a file with its name exists)"); continue }
        # The checks every other save makes (sweep 2.64.4): name, App ID, Winget ID - this path skipped them.
        $bad = Test-WebAppEdit -Record $entry -OriginalName '' -Others @((Read-WebCatalogRecords).Apps)
        if ($bad) { $skipped.Add("$name ($bad)"); continue }
        Save-WebAppJson -File $file -App $entry -Text 'Added from Intune'
        $added.Add($name); $existing += $name.ToLowerInvariant()
    }
    Write-Log "[OK] Added from Intune: $($added.Count)$(if ($skipped.Count) { "; skipped: $($skipped -join ', ')" })$(if ($noGroups.Count) { "; groups couldn't be read for: $($noGroups -join ', ')" })."
    return @{ ok = $true; added = $added.ToArray(); skipped = $skipped.ToArray(); noGroups = $noGroups.ToArray() }
}

function Global:Invoke-WebCheckFix {
    # The fixes that change only the catalog: take Intune's name, set or clear the App ID, set the Winget ID.
    param($Data)
    $name = [string]$Data.catalogName
    $action = [string]$Data.action
    switch ($action) {
        'RenameFromIntune' {
            $newName = ([string]$Data.value).Trim()
            if (-not $newName) { return @{ ok = $false; error = 'No name to take.' } }
            $catalog = Read-WebCatalogRecords
            $existing = $catalog.Apps | Where-Object { $_.appName -eq $name } | Select-Object -First 1
            if (-not $existing) { return @{ ok = $false; error = "'$name' is no longer in the catalog." } }
            $edit = Get-WebAppEditable $existing
            $edit.appName = $newName
            return (Save-WebApp ([pscustomobject]@{ originalName = $name; app = [pscustomobject]$edit }))
        }
        'SetAppId' {
            $id = [guid]::Empty
            if (-not [guid]::TryParse([string]$Data.value, [ref]$id)) { return @{ ok = $false; error = 'Not an App ID.' } }
            $idText = $id.ToString()
            [void](Update-WebCatalogApp -Name $name -Change { param($app) $app.appId = $idText }.GetNewClosure())
            Write-Log "[OK] $name now points at the Intune app $idText."
            return @{ ok = $true }
        }
        'DeleteDuplicate' {
            # 2.80.14: the second Intune app of a catalog app's name deleted - never an app the catalog is linked to (any
            # catalog app's, its releases, an MSI app waiting to be retired), only one still named like it, and only while
            # the catalog's own app is in Intune (else it is the one to link to). Sweep: one another app depends on isn't.
            $dupId = [string]$Data.value
            if ($dupId -notmatch '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$') { return @{ ok = $false; error = 'Not an App ID.' } }
            $all = @((Read-WebCatalogRecords).Apps)
            $cat = @($all | Where-Object { $_.appName -eq $name }) | Select-Object -First 1
            if (-not $cat -or -not [string]$cat.appId) { return @{ ok = $false; error = "$name isn't in the catalog with an App ID any more - Checks again." } }
            $own = @($all | ForEach-Object { $_.appId; $_.lobToRetire; @($_.releases) | ForEach-Object { if ($_) { $_.appId } } } | Where-Object { $_ } | ForEach-Object { ([string]$_).ToLowerInvariant() })
            if ($own -contains $dupId.ToLowerInvariant()) { return @{ ok = $false; error = 'That is a catalog app''s own app (or one of its releases) - not deleted.' } }
            $catId = [string]$cat.appId; $want = ($name.Trim() -replace '\s+', ' ')
            $r = Invoke-WebGraph -Permission 'DeviceManagementApps.ReadWrite.All' -Action { param($Graph)
                $mine = $null; try { $mine = & $Graph "https://graph.microsoft.com/beta/deviceAppManagement/mobileApps/$catId`?`$select=id" 'GET' } catch { }
                if (-not $mine) { throw "$want's own app ($catId) isn't in Intune - link the catalog to the other one instead (Checks)." }
                $dup = & $Graph "https://graph.microsoft.com/beta/deviceAppManagement/mobileApps/$dupId`?`$select=id,displayName" 'GET'
                if ((([string]$dup.displayName).Trim() -replace '\s+', ' ') -ne $want) { throw "It is named '$($dup.displayName)' now, not '$want' - not deleted." }
                $rels = @((& $Graph "https://graph.microsoft.com/beta/deviceAppManagement/mobileApps/$dupId/relationships" 'GET').value)
                $parents = @($rels | Where-Object { $_ -and [string]$_.targetType -eq 'parent' } | ForEach-Object { [string]$_.targetDisplayName } | Where-Object { $_ } | Sort-Object -Unique)
                if ($parents.Count) { throw "$($parents -join ', ') still depend$(if ($parents.Count -eq 1) { 's' }) on it or supersede$(if ($parents.Count -eq 1) { 's' }) it - point $(if ($parents.Count -eq 1) { 'that app' } else { 'those apps' }) at $want's own app first." }
                # Its own dependencies and supersedence first - Intune refuses to delete an app that has one (400).
                if (@($rels | Where-Object { $_ -and [string]$_.targetType -ne 'parent' }).Count) { [void](& $Graph "https://graph.microsoft.com/beta/deviceAppManagement/mobileApps/$dupId/updateRelationships" 'POST' @{ relationships = @() }) }
                [void](& $Graph "https://graph.microsoft.com/beta/deviceAppManagement/mobileApps/$dupId" 'DELETE')
                $true
            }.GetNewClosure()
            if (-not $r.ok) { return @{ ok = $false; error = "Not deleted: $($r.error)" } }
            Clear-WebIntuneCaches
            [void](Update-WebCatalogApp -Name $name -Change { param($app) Remove-WebSupersedesIds -App $app -Ids @($dupId) }.GetNewClosure())
            Write-Log "[OK] Deleted the second Intune app named '$name' ($dupId) - the catalog's stays."
            return @{ ok = $true }
        }
        'ClearAppId' {
            [void](Update-WebCatalogApp -Name $name -Change { param($app) $app.appId = '' })
            Write-Log "[OK] Cleared $name's App ID (it no longer exists in Intune)."
            return @{ ok = $true }
        }
        'SetNotifications' {
            # Intune's value taken into the catalog as the app's own (2.38.109) - or '' to follow Settings again.
            $v = [string]$Data.value
            if ($v -cnotin 'showAll', 'showReboot', 'hideAll', '') { return @{ ok = $false; error = 'Not a notifications value.' } }
            # Intune has it already: what was sent stays sent (2.38.115) - unless other group changes were waiting to be sent.
            $before = @((Read-WebCatalogRecords).Apps | Where-Object { $_.appName -eq $name }) | Select-Object -First 1
            $groupsWaited = $before -and ([string](Get-WebUnsent -App $before -Sent (Read-WebSentStamps)) -match 'groups')
            [void](Update-WebCatalogApp -Name $name -Change { param($app) if ($app.PSObject.Properties['notifications']) { $app.notifications = $v } else { $app | Add-Member -NotePropertyName notifications -NotePropertyValue $v } }.GetNewClosure())
            if ($before -and $before.appId -and -not $groupsWaited) { try { Set-WebSentStamp -Names @($name) -Part 'g' } catch { } }
            Write-Log "[OK] $name's notifications on the device: $(if ($v) { $v } else { 'as in Settings' })."
            return @{ ok = $true }
        }
        'SetWingetId' {
            $new = ([string]$Data.value).Trim()
            if ($new -notmatch '^[A-Za-z0-9][A-Za-z0-9._+-]{0,127}$') { return @{ ok = $false; error = "That isn't a Winget ID winget would accept." } }
            $app = Update-WebCatalogApp -Name $name -Change {
                param($a)
                $old = [string]$a.wingetId
                $a.wingetId = $new
                # The install commands and the detection name the package too - left as they were, they would go on with the old ID.
                if ($old -and $a.metadata -and -not (Set-AppWingetIdCommands -App $a -OldId $old)) {
                    foreach ($field in 'installCommand', 'uninstallCommand') {
                        $cmd = [string]$a.metadata.$field
                        if ($cmd -and $cmd.Contains($old)) { $a.metadata.$field = $cmd.Replace($old, $new) }
                    }
                }
            }.GetNewClosure()
            Write-Log "[OK] $name's Winget ID is now $new$(if ($app.metadata) { ' (install commands updated too)' })."
            return @{ ok = $true }
        }
        default { return @{ ok = $false; error = "Unknown fix '$action'." } }
    }
}
