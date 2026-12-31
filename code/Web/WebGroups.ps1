# Intune App Catalog & Deployment
# Copyright (C) 2026 Viktor Ljuca <https://monsama.ch>
# SPDX-License-Identifier: GPL-2.0-or-later

<#
.SYNOPSIS
    The web interface's Groups page: the Entra ID security groups the
    catalog assigns apps to.

    Reads go to Graph from the request (Invoke-WebGraph, WebGraph.ps1);
    changes run the GroupManager step (code\EmbeddedScripts\GroupManager.ps1)
    as a job.
#>

# A function, not a variable: request runspaces get this app's functions, not its script variables.
function Global:Get-WebGroupRoles { [ordered]@{ requiredFor = 'Required'; availableFor = 'Available'; uninstallFor = 'Uninstall'; excludeFor = 'Excluded' } }

function Global:Get-WebGroupUsage {
    # Pure: every group the catalog's apps use, with which apps use it and how.
    param($Apps)
    $roles = Get-WebGroupRoles
    $byName = @{}
    foreach ($a in @($Apps)) {
        foreach ($field in $roles.Keys) {
            # All users / All devices are Intune's own targets, not Entra groups - not listed here.
            foreach ($g in @($a.$field | Where-Object { $_ -and -not (Get-AllTargetInfo ([string]$_)) })) {
                $key = ([string]$g).ToLowerInvariant()
                if (-not $byName.ContainsKey($key)) { $byName[$key] = [ordered]@{ name = [string]$g; uses = New-Object System.Collections.Generic.List[object] } }
                $byName[$key].uses.Add([ordered]@{ app = [string]$a.appName; role = $roles[$field] })
            }
        }
    }
    return @($byName.Values | Sort-Object { $_.name } | ForEach-Object { [ordered]@{ name = $_.name; uses = $_.uses.ToArray(); apps = @($_.uses | ForEach-Object { $_.app } | Select-Object -Unique).Count } })
}

function Global:Rename-WebGroupInApps {
    # Pure: changes -Old to -New in every app's group lists (compared without case); returns the names of the apps changed.
    param($Apps, [string]$Old, [string]$New)
    $changed = New-Object System.Collections.Generic.List[string]
    foreach ($a in @($Apps)) {
        $hit = $false
        foreach ($field in (Get-WebGroupRoles).Keys) {
            if ($null -eq $a.$field) { continue }
            $list = @($a.$field)
            if (@($list | Where-Object { [string]$_ -ieq $Old }).Count -eq 0) { continue }
            # Without case, like Entra ID: an app that had both names keeps one.
            $seen = @{}
            $a.$field = @($list | ForEach-Object { if ([string]$_ -ieq $Old) { $New } else { $_ } } | Where-Object { $k = ([string]$_).ToLowerInvariant(); if ($seen.ContainsKey($k)) { $false } else { $seen[$k] = $true; $true } })
            $hit = $true
        }
        if ($hit) { $changed.Add([string]$a.appName) }
    }
    return $changed.ToArray()
}

function Global:Test-WebGroupName {
    # Pure: what's wrong with a group name, or ''.
    # -Role: the list it goes in - Excluded (excludeFor / exclude) can't take All users / All devices.
    param([string]$Name, [string]$Role = '')
    $n = ([string]$Name).Trim()
    if (-not $n) { return 'Enter a group name.' }
    if ($n.Length -gt 256) { return 'A group name can be at most 256 characters.' }
    if ($n -match '[\x00-\x1f]') { return 'A group name cannot contain control characters.' }
    if ($Role -in 'excludeFor', 'exclude', 'Excluded' -and (Get-AllTargetInfo $n)) { return "Intune can't exclude $((Get-AllTargetInfo $n).Name) - only a group can be excluded." }
    # Available is offered to users (Company Portal) - Intune has no "available for every device" (2.38.12).
    if ($Role -in 'availableFor', 'available', 'Available' -and (Get-AllTargetInfo $n) -and (Get-AllTargetInfo $n).Name -eq '[All devices]') { return "Available is offered to users in the Company Portal - use [All users] (Intune has no Available for all devices)." }
    return ''
}

function Global:Get-WebGroups {
    $catalog = Read-WebCatalogRecords
    return @{ ok = $true; groups = @(Get-WebGroupUsage $catalog.Apps); favorites = @($Global:App.FavoriteGroups | Where-Object { $_ }) }
}

function Global:Get-WebGroupsStatus {
    <#
      Which of the catalog's groups exist in Entra ID: looked up by exact
      name, 15 per request (Get-GroupLookupUris). state none (no connection),
      ok (with found: the names Entra ID has, as the catalog spells them, and
      their ids) or error.
    #>
    $names = @(Get-WebCatalogGroupNames -Apps (Read-WebCatalogRecords).Apps)
    if (-not (Test-GraphCredentialsConfigured -Quiet)) { return @{ ok = $true; state = 'none'; found = @() } }
    if ($names.Count -eq 0) { return @{ ok = $true; state = 'ok'; found = @() } }
    $read = Invoke-WebGraph -Permission 'Group.Read.All' -Action {
        param($Graph)
        $hits = New-Object System.Collections.Generic.List[object]
        foreach ($uri in @(Get-GroupLookupUris -Names $names)) {
            while ($uri) {
                $page = & $Graph $uri
                foreach ($g in @($page.value)) { $hits.Add([ordered]@{ name = [string]$g.displayName; id = [string]$g.id }) }
                $uri = [string]$page.'@odata.nextLink'
            }
        }
        $hits.ToArray()
    }
    if (-not $read.ok) { return @{ ok = $true; state = 'error'; error = [string]$read.error; found = @() } }
    $found = foreach ($n in $names) {
        $hit = @($read.value | Where-Object { $_.name -ieq $n }) | Select-Object -First 1
        if ($hit) { [ordered]@{ name = $n; id = $hit.id } }
        elseif (Get-WebRecentGroupId $n) { [ordered]@{ name = $n; id = (Get-WebRecentGroupId $n) } }
    }
    return @{ ok = $true; state = 'ok'; found = @($found) }
}

function Global:Get-WebGroupDetail {
    # One group from Entra ID by its exact name: id, description, members.
    param($Data)
    $name = ([string]$Data.name).Trim()
    $problem = Test-WebGroupName $name
    if ($problem) { return @{ ok = $false; error = $problem } }
    $read = Invoke-WebGraph -Permission 'Group.ReadWrite.All' -Action {
        param($Graph)
        $filter = [Uri]::EscapeDataString("displayName eq '$($name.Replace("'", "''"))'")
        $found = @((& $Graph "https://graph.microsoft.com/v1.0/groups?`$filter=$filter&`$select=id,displayName,description,groupTypes,onPremisesSyncEnabled").value)
        if ($found.Count -eq 0) {
            # Just created here: the name search lags behind for a while; by its ID it's there sooner.
            $recent = Get-WebRecentGroupId $name
            if (-not $recent) { return @{ Found = $false; Count = 0 } }
            try { $byId = & $Graph "https://graph.microsoft.com/v1.0/groups/$recent`?`$select=id,displayName,description,groupTypes,onPremisesSyncEnabled" } catch { $byId = $null }
            if (-not $byId -or ([string]$byId.displayName).Trim() -ine $name) { return @{ Found = $false; Count = 0; Pending = $true } }
            $found = @($byId)
        }
        $g = $found[0]
        $members = New-Object System.Collections.Generic.List[object]
        $uri = "https://graph.microsoft.com/v1.0/groups/$($g.id)/members?`$select=id,displayName,userPrincipalName&`$top=999"
        while ($uri) {
            # Just created: found by its name (or ID) while its members can't be read yet - Graph answers 404 for a
            # few seconds (2.38.131). The page looks again as for a group not copied yet, instead of "Not read".
            try { $page = & $Graph $uri }
            catch {
                if ((Get-WebRecentGroupId $name) -and (Get-InnermostErrorMessage $_.Exception) -match 'NotFound|404|does not exist') { return @{ Found = $false; Count = 0; Pending = $true } }
                throw
            }
            foreach ($m in @($page.value)) {
                $type = switch ([string]$m.'@odata.type') { '#microsoft.graph.group' { 'Group' } '#microsoft.graph.device' { 'Device' } '#microsoft.graph.user' { 'User' } default { ([string]$m.'@odata.type' -replace '^#microsoft\.graph\.', '') } }
                $members.Add([ordered]@{ id = [string]$m.id; name = [string]$m.displayName; upn = [string]$m.userPrincipalName; type = $type })
            }
            $uri = [string]$page.'@odata.nextLink'
        }
        # 2.80.50: members by a rule (dynamic) or from on-premises AD (synced) can't be added here - the card says so.
        @{ Found = $true; Count = $found.Count; Id = [string]$g.id; Description = [string]$g.description; Members = $members.ToArray()
            Dynamic = [bool](@($g.groupTypes) -contains 'DynamicMembership'); Synced = [bool]$g.onPremisesSyncEnabled }
    }
    if (-not $read.ok) { return $read }
    $v = $read.value
    $catalog = Read-WebCatalogRecords
    $usage = @(Get-WebGroupUsage $catalog.Apps) | Where-Object { $_.name -ieq $name } | Select-Object -First 1
    return @{ ok = $true; name = $name; found = [bool]$v.Found; pending = [bool]$v.Pending; duplicates = [int]$v.Count; id = [string]$v.Id; description = [string]$v.Description; dynamic = [bool]$v.Dynamic; synced = [bool]$v.Synced
        members = @($v.Members | Sort-Object { $_.type }, { $_.name }); uses = @($(if ($usage) { $usage.uses })) }
}

function Global:Find-WebEntraGroups {
    <#
      Groups in Entra ID whose name contains the text (or matches it with * as a wildcard), for the Groups page's
      "Search Entra ID". Graph can't search names for "contains", so every group's name is read once (paged) and
      kept for two minutes; the matching is done here. Empty text: all of them (the first 500).
    #>
    param($Data)
    $q = ([string]$Data.q).Trim()
    if ($q.Length -gt 100) { return @{ ok = $false; error = 'That is too long to search for.' } }
    $cache = $Global:App.EntraGroupsCache
    if ($Data.fresh -or -not $cache -or ([DateTime]::UtcNow - $cache.At).TotalMinutes -gt 2) {
        $read = Invoke-WebGraph -Permission 'Group.Read.All' -Action {
            param($Graph)
            $rows = New-Object System.Collections.Generic.List[object]
            $uri = "https://graph.microsoft.com/v1.0/groups?`$select=id,displayName,description,securityEnabled,mailEnabled,groupTypes&`$top=999"
            while ($uri -and $rows.Count -lt 20000) {
                $page = & $Graph $uri
                foreach ($g in @($page.value)) {
                    $types = @($g.groupTypes)
                    $kind = if ($types -contains 'Unified') { 'Microsoft 365' } elseif ($g.securityEnabled) { 'Security' } elseif ($g.mailEnabled) { 'Distribution' } else { 'Other' }
                    if ($types -contains 'DynamicMembership') { $kind += ', dynamic' }
                    $rows.Add([ordered]@{ id = [string]$g.id; name = [string]$g.displayName; description = [string]$g.description; kind = $kind })
                }
                $uri = [string]$page.'@odata.nextLink'
            }
            $rows.ToArray()
        }
        if (-not $read.ok) { return $read }
        $cache = @{ At = [DateTime]::UtcNow; Rows = @($read.value | Sort-Object { $_.name }) }
        $Global:App.EntraGroupsCache = $cache
    }
    $hits = if (-not $q -or $q -eq '*') { @($cache.Rows) }
            elseif ($q.Contains('*')) { $pattern = [System.Management.Automation.WildcardPattern]::Escape($q).Replace('`*', '*'); @($cache.Rows | Where-Object { $_.name -like $pattern }) }
            else { @($cache.Rows | Where-Object { $_.name.IndexOf($q, [StringComparison]::OrdinalIgnoreCase) -ge 0 }) }
    $usage = @{}
    foreach ($u in @(Get-WebGroupUsage (Read-WebCatalogRecords).Apps)) { $usage[([string]$u.name).ToLowerInvariant()] = @($u.uses | ForEach-Object { $_.app } | Select-Object -Unique).Count }
    $shown = @($hits | Select-Object -First 500 | ForEach-Object { $k = $_.name.ToLowerInvariant(); [ordered]@{ id = $_.id; name = $_.name; description = $_.description; kind = $_.kind; apps = $(if ($usage.ContainsKey($k)) { $usage[$k] } else { 0 }) } })
    return @{ ok = $true; total = @($cache.Rows).Count; matches = @($hits).Count; groups = @($shown); at = $cache.At.ToLocalTime().ToString('HH:mm') }
}

function Global:Get-WebStandardGroups {
    # An app's standard groups (2.38.131) by Settings' pattern, and which of them Entra ID has already (when connected).
    param($Data)
    $names = @(@($Data.apps) | ForEach-Object { ([string]$_).Trim() } | Where-Object { $_ } | Select-Object -Unique -First 50)
    if (-not $names.Count) { return @{ ok = $false; error = 'No app chosen.' } }
    $pattern = [string]$(if ($Global:App.ReleasePolicy) { $Global:App.ReleasePolicy.StandardGroupName })
    $rows = foreach ($n in $names) { $g = Get-StandardGroupNames -AppName $n -Pattern $pattern; $rec = @((Read-WebCatalogRecords).Apps | Where-Object { $_.appName -eq $n }) | Select-Object -First 1; [ordered]@{ app = $n; requiredFor = $g.requiredFor; uninstallFor = $g.uninstallFor; availableFor = $g.availableFor; testFor = $(if ($rec) { (Get-WebAppTestGroup $rec).Name } else { $g.testFor }) } }
    $all = @($rows | ForEach-Object { $_.requiredFor; $_.uninstallFor; $_.availableFor; $_.testFor })
    $check = Test-WebGroupNames @{ names = $all }
    $missing = @($check.missing | ForEach-Object { ([string]$_).ToLowerInvariant() })
    $exists = @($all | Where-Object { $check.checked -and $missing -notcontains $_.ToLowerInvariant() })
    return @{ ok = $true; pattern = $(if ($pattern -and (Test-StandardGroupNamePattern $pattern)) { $pattern } else { '{app}-{role}' }); apps = @($rows); checked = [bool]$check.checked; exists = $exists; note = [string]$check.note }
}

function Global:Get-WebStandardGroupsToDelete {
    <#
      2.80.8: the standard groups of apps being deleted (Settings' pattern) that can go with them: in Entra ID, and named
      by no other catalog app (any role) and no release ring. @{ ok; groups; checked; note } - checked false: Entra ID
      couldn't be asked, so nothing is offered.
    #>
    param($Data)
    $names = @(@($Data.apps) | ForEach-Object { ([string]$_).Trim() } | Where-Object { $_ } | Select-Object -Unique -First 50)
    if (-not $names.Count) { return @{ ok = $false; error = 'No app chosen.' } }
    $pattern = [string]$(if ($Global:App.ReleasePolicy) { $Global:App.ReleasePolicy.StandardGroupName })
    $cand = @($names | ForEach-Object { $g = Get-StandardGroupNames -AppName $_ -Pattern $pattern; @($g.Values) } | Where-Object { $_ } | Select-Object -Unique)
    $lc = @($names | ForEach-Object { $_.ToLowerInvariant() })
    $used = New-Object System.Collections.Generic.HashSet[string]
    foreach ($a in @((Read-WebCatalogRecords).Apps | Where-Object { $lc -notcontains ([string]$_.appName).ToLowerInvariant() })) {
        foreach ($f in 'requiredFor', 'availableFor', 'uninstallFor', 'excludeFor', 'testFor') { foreach ($x in @($a.$f)) { if ($x) { [void]$used.Add(([string]$x).Trim().ToLowerInvariant()) } } }
    }
    foreach ($r in @(Get-WebReleaseRings)) { foreach ($x in @($r.Groups)) { if ($x) { [void]$used.Add(([string]$x).Trim().ToLowerInvariant()) } } }
    $free = @($cand | Where-Object { -not $used.Contains(([string]$_).ToLowerInvariant()) })
    if (-not $free.Count) { return @{ ok = $true; groups = @(); checked = $true; note = '' } }
    $check = Test-WebGroupNames @{ names = $free }
    if (-not $check.checked) { return @{ ok = $true; groups = @(); checked = $false; note = [string]$check.note } }
    $missing = @($check.missing | ForEach-Object { ([string]$_).ToLowerInvariant() })
    return @{ ok = $true; groups = @($free | Where-Object { $missing -notcontains $_.ToLowerInvariant() }); checked = $true; note = '' }
}

function Global:Get-WebDeviceAppStates {
    <#
      The Devices page (2.40.0): Intune's own install state of catalog apps on one device - installed, failed (with its
      error explained), pending, not applicable - from the install status report, asked for this device only. A tenant
      whose report can't be filtered by device is read whole for the app and the device's row picked out.
    #>
    param($Data)
    $id = [string]$Data.id
    if ($id -notmatch '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$') { return @{ ok = $false; error = 'Choose a device.' } }
    $names = @(@($Data.apps) | ForEach-Object { [string]$_ } | Where-Object { $_ } | Select-Object -Unique -First 25)
    $catalog = Read-WebCatalogRecords
    $want = @($catalog.Apps | Where-Object { $names -contains $_.appName -and $_.appId })
    if (-not $want.Count) { return @{ ok = $true; states = @{} } }
    $read = Invoke-WebGraph -Permission 'DeviceManagementApps.ReadWrite.All and DeviceManagementManagedDevices.Read.All' -Action {
        param($Graph)
        # Its name only for a report without device IDs: not read, the report still answers by ID.
        $d = $null; try { $d = & $Graph "https://graph.microsoft.com/beta/deviceManagement/managedDevices/$id`?`$select=id,deviceName" } catch { $d = $null }
        $out = @{}
        # This device's row only (2.40.0 sweep): by its Intune ID - by name only when the report has no ID (names repeat).
        # Folded as the app's Devices tab does (sweep 2.79.0): the device's row and its user's are one PC - the newer report's
        # state wins; it took either one before, and the two pages disagreed.
        $mine0b = { param($rows) @($rows | Where-Object { [string]$_.DeviceId -eq $id }) + @($rows | Where-Object { $d -and -not [string]$_.DeviceId -and [string]$_.DeviceName -and [string]$_.DeviceName -eq [string]$d.deviceName }) }
        $mine = { param($rows) @(Merge-InstallStatusDeviceRows -Rows @(& $mine0b $rows) | Sort-Object { [string]$_.LastSeen } -Descending) | Select-Object -First 1 }
        foreach ($a in $want) {
            $appId = [string]$a.appId
            if ($appId -notmatch '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$') { continue }
            $row = $null
            try {
                $body = @{ filter = "(ApplicationId eq '$appId') and (DeviceId eq '$id')"; orderBy = @(); skip = 0; top = 5 }
                $page = & $Graph 'https://graph.microsoft.com/beta/deviceManagement/reports/retrieveDeviceAppInstallationStatusReport' 'POST' $body
                $row = & $mine @(ConvertFrom-GraphReportTable $page | ForEach-Object { ConvertTo-InstallStatusRow $_ })
            }
            catch {
                # Not filterable by device here (a 400): the app's whole report, this device's row. Throttled or down:
                # left unknown - reading every whole report then would only make it worse.
                if ("$($_.Exception.Message)" -match '^400|BadRequest|Bad Request') {
                    try { $row = & $mine @((Get-AppInstallStatusRows -AppId $appId -Invoke $Graph).Rows) } catch { $row = $null }
                }
            }
            $out[[string]$a.appName] = $row
        }
        $out
    }.GetNewClosure()
    if (-not $read.ok) { return $read }
    $states = [ordered]@{}
    foreach ($a in $want) {
        $r = $read.value[[string]$a.appName]
        $mw = [bool]($a.managedUpdates -and $a.wingetId -and -not (Test-StoreProductId ([string]$a.wingetId)))
        $why = if ($r -and [string]$r.ErrorCode) { Get-InstallErrorInfo $r.ErrorCode -ManagedWinget:$mw } else { $null }
        $states[[string]$a.appName] = $(if ($r) { [ordered]@{ state = [string]$r.State; detail = [string]$r.Detail; error = [string]$r.ErrorCode; version = [string]$r.Version; lastSeen = [string]$r.LastSeen
                meaning = $(if ($why) { [string]$why.meaning } else { '' }); fix = $(if ($why) { [string]$why.fix } else { '' }) } } else { [ordered]@{ state = 'Not reported'; detail = 'Intune has no state for it on this device yet - it reports after the device checks in.' } })
    }
    return @{ ok = $true; states = $states }
}

function Global:Get-WebAppTestGroup {
    <#
      An app's test group (2.40.1): the one of its Required groups that has the test group's shape in Settings' pattern
      (any app name in it - the app may have been renamed since the test began, or the pattern changed), else the name
      the pattern gives it now. @{ Name; Running }.
    #>
    param($App)
    $pattern = [string]$(if ($Global:App.ReleasePolicy) { $Global:App.ReleasePolicy.StandardGroupName })
    $now = (Get-StandardGroupNames -AppName $App.appName -Pattern $pattern).testFor
    $req = @(@($App.requiredFor) | ForEach-Object { ([string]$_).Trim() } | Where-Object { $_ })
    if ($req | Where-Object { $_ -ieq $now }) { return @{ Name = $now; Running = $true } }
    $p = if ($pattern -and (Test-StandardGroupNamePattern $pattern)) { $pattern } else { '{app}-{role}' }
    $rx = '^' + (([regex]::Escape($p)).Replace('\{app}', '[a-z0-9-]+').Replace('\{role}', 'test').Replace('\{target}', 'device')) + '$'
    $old = @($req | Where-Object { $_ -match $rx }) | Select-Object -First 1
    if ($old) { return @{ Name = $old; Running = $true } }
    return @{ Name = $now; Running = $false }
}

function Global:Get-WebTestDevice {
    <#
      Test on a device (2.40.0): the app's test group (Settings' standard group name with "test", e.g. 7-zip-test) and
      the device's Entra ID object - the page puts it in the group, makes the group Required for the app and sends.
    #>
    param($Data)
    $id = [string]$Data.deviceId
    if ($id -notmatch '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$') { return @{ ok = $false; error = 'Choose a device.' } }
    $a = @((Read-WebCatalogRecords).Apps | Where-Object { $_.appName -eq [string]$Data.name }) | Select-Object -First 1
    if (-not $a) { return @{ ok = $false; error = "No app called '$($Data.name)' in the catalog." } }
    if ((Get-NonPackageAppHint $a) -and -not $a.wingetId) { return @{ ok = $false; error = "$($a.appName) is Microsoft's own app in Intune - test it through its groups there." } }
    $group = (Get-WebAppTestGroup $a).Name
    $read = Invoke-WebGraph -Permission 'DeviceManagementManagedDevices.Read.All and Device.Read.All' -Action {
        param($Graph)
        $d = & $Graph "https://graph.microsoft.com/beta/deviceManagement/managedDevices/$id`?`$select=id,deviceName,azureADDeviceId"
        $entra = ''
        $dev = ([string]$d.azureADDeviceId).Trim()
        if ($dev -match '^[0-9a-fA-F-]{36}$' -and $dev -ne '00000000-0000-0000-0000-000000000000') {
            $hit = @((& $Graph ("https://graph.microsoft.com/v1.0/devices?`$filter=" + [Uri]::EscapeDataString("deviceId eq '$dev'") + '&$select=id')).value) | Select-Object -First 1
            if ($hit) { $entra = [string]$hit.id }
        }
        @{ Name = [string]$d.deviceName; Entra = $entra }
    }.GetNewClosure()
    if (-not $read.ok) { return $read }
    if (-not $read.value.Entra) { return @{ ok = $false; error = "$($read.value.Name) has no Entra ID object - it can't be put in a group." } }
    return @{ ok = $true; app = [string]$a.appName; group = $group; device = $read.value.Name; entraId = $read.value.Entra; inIntune = [bool]$a.appId; already = (@($a.requiredFor) | Where-Object { ([string]$_).Trim() -ieq $group }).Count -gt 0 }
}

function Global:Get-WebTargetDevices {
    <#
      2.80.34: an app for chosen devices only - -Data.name, -Data.deviceIds (Intune's managed device ids), -Data.role:
      uninstallFor (a catalog app taken off these devices: its standard uninstall group, its own uninstall command) or
      requiredFor (a "Remove <program>" app: its standard install group). The devices' Entra ID objects (for the group),
      and for uninstall where Intune would install it again: Required wins over Uninstall in Intune, so a device in a
      Required group of the app keeps it - its standard install group (taken out of it), any other (said).
      @{ ok; app; group; already; inIntune; devices = @(@{ id; name; entraId }); noEntra; removeFrom; removeIds; conflicts; everyone }.
    #>
    param($Data)
    $guid = '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'
    $role = [string]$Data.role
    if ($role -notin 'uninstallFor', 'requiredFor') { return @{ ok = $false; error = 'Unknown role.' } }
    $ids = @(@($Data.deviceIds) | ForEach-Object { ([string]$_).Trim() } | Where-Object { $_ -match $guid } | Select-Object -Unique)
    if (-not $ids.Count) { return @{ ok = $false; error = 'Choose at least one device.' } }
    if ($ids.Count -gt 500) { return @{ ok = $false; error = 'At most 500 devices at once.' } }
    $a = @((Read-WebCatalogRecords).Apps | Where-Object { $_.appName -eq [string]$Data.name }) | Select-Object -First 1
    if (-not $a) { return @{ ok = $false; error = "No app called '$($Data.name)' in the catalog." } }
    if ((Get-NonPackageAppHint $a) -and -not $a.wingetId) { return @{ ok = $false; error = "$($a.appName) is Microsoft's own app in Intune - its groups are set there." } }
    if ($role -eq 'uninstallFor' -and $a.metadata -and -not ([string]$a.metadata.uninstallCommand).Trim() -and -not $a.wingetId -and -not $a.office) { return @{ ok = $false; error = "$($a.appName) has no uninstall command - set one in its editor first." } }
    $std = Get-StandardGroupNames -AppName ([string]$a.appName) -Pattern ([string]$Global:App.ReleasePolicy.StandardGroupName)
    # The app's own group of that role when it has one by the pattern, else the name the pattern gives.
    $group = [string]$std[$role]
    $own = @(@($a.$role) | Where-Object { ([string]$_).Trim() -ieq $group })
    $install = [string]$std['requiredFor']
    $required = @(@($a.requiredFor) | ForEach-Object { ([string]$_).Trim() } | Where-Object { $_ })
    $read = Invoke-WebGraph -Permission 'DeviceManagementManagedDevices.Read.All and Device.Read.All' -Action {
        param($Graph)
        $batch = {
            param([string[]]$Urls)
            $out = @{}
            for ($i = 0; $i -lt $Urls.Count; $i += 20) {
                $chunk = @($Urls[$i..([Math]::Min($i + 20, $Urls.Count) - 1)])
                $k = $i
                $body = @{ requests = @($chunk | ForEach-Object { @{ id = "$k"; method = 'GET'; url = $_ }; $k++ }) }
                $res = & $Graph 'https://graph.microsoft.com/v1.0/$batch' 'POST' $body
                foreach ($x in @($res.responses)) {
                    if ([int]$x.status -in 401, 403) { throw "403 Forbidden: $([string]$x.body.error.message)" }
                    if ([int]$x.status -lt 300) { $out[[int]$x.id] = $x.body }
                    # 2.80.86: gone (404) is an answer; any other failure isn't - read as "nothing there", a device was left
                    # out, or its Required group (which wins over the Uninstall) wasn't said.
                    elseif ([int]$x.status -ne 404) { throw "Intune couldn't answer for every device ($([int]$x.status)$(if ($x.body.error.message) { " - $([string]$x.body.error.message)" })) - try again in a minute." }
                }
            }
            $out
        }
        $md = & $batch @($ids | ForEach-Object { "/deviceManagement/managedDevices/$_`?`$select=id,deviceName,azureADDeviceId" })
        $devs = @(for ($i = 0; $i -lt $ids.Count; $i++) { $d = $md[$i]; if ($d) { [ordered]@{ id = [string]$d.id; name = [string]$d.deviceName; aad = ([string]$d.azureADDeviceId).Trim(); entraId = '' } } })
        $withAad = @($devs | Where-Object { $_.aad -match $guid -and $_.aad -ne '00000000-0000-0000-0000-000000000000' })
        $en = & $batch @($withAad | ForEach-Object { "/devices?`$filter=" + [Uri]::EscapeDataString("deviceId eq '$($_.aad)'") + '&$select=id' })
        for ($i = 0; $i -lt $withAad.Count; $i++) { $hit = @($en[$i].value) | Select-Object -First 1; if ($hit) { $withAad[$i].entraId = [string]$hit.id } }
        # For an uninstall: the groups each device is in (directly or through another group), to find a Required one.
        $groupsOf = @{}
        if ($role -eq 'uninstallFor' -and $required.Count) {
            $withEntra = @($devs | Where-Object { $_.entraId })
            $mo = & $batch @($withEntra | ForEach-Object { "/devices/$($_.entraId)/transitiveMemberOf?`$select=displayName&`$top=999" })
            for ($i = 0; $i -lt $withEntra.Count; $i++) { $groupsOf[$withEntra[$i].entraId] = @(@($mo[$i].value) | ForEach-Object { [string]$_.displayName } | Where-Object { $_ }) }
        }
        @{ Devices = $devs; GroupsOf = $groupsOf }
    }.GetNewClosure()
    if (-not $read.ok) { return $read }
    $devices = @($read.value.Devices)
    $ok = @($devices | Where-Object { $_.entraId })
    $conflicts = New-Object System.Collections.Generic.List[object]
    $removeIds = New-Object System.Collections.Generic.List[string]
    if ($role -eq 'uninstallFor') {
        foreach ($d in $ok) {
            $in = @($read.value.GroupsOf[$d.entraId])
            $req = @($required | Where-Object { $r = $_; @($in | Where-Object { $_ -ieq $r }).Count })
            if (@($req | Where-Object { $_ -ieq $install }).Count) { $removeIds.Add([string]$d.entraId) }
            $other = @($req | Where-Object { $_ -ine $install })
            if ($other.Count) { $conflicts.Add([ordered]@{ device = [string]$d.name; groups = $other }) }
        }
    }
    return @{ ok = $true; app = [string]$a.appName; role = $role; group = $group; already = [bool]$own.Count; inIntune = [bool]$a.appId
        devices = @($ok | ForEach-Object { [ordered]@{ id = $_.id; name = $_.name; entraId = $_.entraId } }); noEntra = @($devices | Where-Object { -not $_.entraId } | ForEach-Object { [string]$_.name })
        removeFrom = $(if ($removeIds.Count) { $install } else { '' }); removeIds = $removeIds.ToArray(); conflicts = $conflicts.ToArray()
        # [All devices] / [All users] as Required: no device can be taken out of it - an exclusion would be needed.
        everyone = @($required | Where-Object { $_ -match '^\[All (devices|users)\]$' }) }
}

function Global:Find-WebDirectory {
    # Users, groups and devices whose name (or a user's sign-in name) starts with the text, to add as members.
    param($Data)
    $q = ([string]$Data.q).Trim()
    if ($q.Length -lt 2) { return @{ ok = $false; error = 'Type at least 2 characters.' } }
    if ($q.Length -gt 100) { return @{ ok = $false; error = 'That is too long to search for.' } }
    $e = $q.Replace("'", "''")
    $read = Invoke-WebGraph -Permission 'Group.Read.All, User.Read.All and Device.Read.All' -Action {
        param($Graph)
        $hits = New-Object System.Collections.Generic.List[object]
        $notes = New-Object System.Collections.Generic.List[string]
        try {
            $f = [Uri]::EscapeDataString("startswith(displayName,'$e')")
            foreach ($g in @((& $Graph "https://graph.microsoft.com/v1.0/groups?`$filter=$f&`$select=id,displayName&`$top=25").value)) { $hits.Add([ordered]@{ id = [string]$g.id; name = [string]$g.displayName; upn = ''; type = 'Group' }) }
        }
        catch { $notes.Add("Groups couldn't be searched: $(Get-InnermostErrorMessage $_.Exception)") }
        try {
            # 2.38.131: also by mail, first name and last name - "achermann", "andreas", "a.achermann@..." all find the person.
            $f = [Uri]::EscapeDataString("startswith(displayName,'$e') or startswith(userPrincipalName,'$e') or startswith(mail,'$e') or startswith(givenName,'$e') or startswith(surname,'$e')")
            foreach ($u in @((& $Graph "https://graph.microsoft.com/v1.0/users?`$filter=$f&`$select=id,displayName,userPrincipalName&`$top=25").value)) { $hits.Add([ordered]@{ id = [string]$u.id; name = [string]$u.displayName; upn = [string]$u.userPrincipalName; type = 'User' }) }
        }
        catch { $notes.Add("Users couldn't be searched (needs User.Read.All or Directory.Read.All): $(Get-InnermostErrorMessage $_.Exception)") }
        # Two words ("viktor ljuca", "ljuca viktor"): first and last name, either way round - a name the line above misses.
        $w = @($q -split '\s+' | Where-Object { $_ })
        if ($w.Count -eq 2) {
            $a = $w[0].Replace("'", "''"); $b = $w[1].Replace("'", "''")
            foreach ($pair in @(@($a, $b), @($b, $a))) {
                try {
                    $f = [Uri]::EscapeDataString("startswith(givenName,'$($pair[0])') and startswith(surname,'$($pair[1])')")
                    foreach ($u in @((& $Graph "https://graph.microsoft.com/v1.0/users?`$filter=$f&`$select=id,displayName,userPrincipalName&`$top=25").value)) { $hits.Add([ordered]@{ id = [string]$u.id; name = [string]$u.displayName; upn = [string]$u.userPrincipalName; type = 'User' }) }
                }
                catch { }
            }
        }
        # Devices too (2.38.131): a device group's members are devices - Entra ID's device objects, by their name.
        try {
            $f = [Uri]::EscapeDataString("startswith(displayName,'$e')")
            $devs = @((& $Graph "https://graph.microsoft.com/v1.0/devices?`$filter=$f&`$select=id,displayName,operatingSystem,deviceId,approximateLastSignInDateTime&`$top=25").value)
            # Its primary user in Intune (2.38.132), to tell PCs apart - read together ($batch), and left out when it can't be.
            $users = @{}; $unknown = @{}
            $ask = @(for ($i = 0; $i -lt $devs.Count; $i++) {
                $did = [string]$devs[$i].deviceId
                if ($did -match '^[0-9a-fA-F-]{36}$') { @{ id = "u$i"; url = '/deviceManagement/managedDevices?$filter=' + [Uri]::EscapeDataString("azureADDeviceId eq '$did'") + '&$select=userPrincipalName,userDisplayName,lastSyncDateTime' } }
            })
            if ($ask.Count) {
                # Not read (2.38.133: no permission, throttled, Intune down): not known - not "Not in Intune" for every PC.
                try {
                    $res = Invoke-WebGraphBatch -Graph $Graph -Requests $ask
                    foreach ($rq in $ask) {
                        $k = [string]$rq.id
                        if ($res.ContainsKey($k) -and $res[$k].status -eq 200) { $m = @($res[$k].body.value) | Select-Object -First 1; if ($m) { $users[$k] = $m } }
                        else { $unknown[$k] = $true }
                    }
                }
                catch { foreach ($rq in $ask) { $unknown[[string]$rq.id] = $true } }
                if ($unknown.Count) { $notes.Add("The devices' primary users couldn't be read from Intune (needs DeviceManagementManagedDevices.Read.All) - shown without them.") }
            }
            for ($i = 0; $i -lt $devs.Count; $i++) {
                $d = $devs[$i]; $m = $users["u$i"]
                # A time as ISO 8601 (the JSON reader makes it a date, and a date as text is in the server's culture).
                $t = if ($m -and $m.lastSyncDateTime) { $m.lastSyncDateTime } else { $d.approximateLastSignInDateTime }
                $seen = if ($t -is [datetime]) { $t.ToUniversalTime().ToString('o') } else { [string]$t }
                $hits.Add([ordered]@{ id = [string]$d.id; name = [string]$d.displayName; upn = ''; type = 'Device'; os = [string]$d.operatingSystem
                    user = [string]$(if ($m) { $m.userDisplayName }); userUpn = [string]$(if ($m) { $m.userPrincipalName }); seen = $seen; intune = $(if ($unknown["u$i"]) { $null } else { [bool]$m }) })
            }
        }
        catch { $notes.Add("Devices couldn't be searched (needs Device.Read.All or Directory.Read.All): $(Get-InnermostErrorMessage $_.Exception)") }
        # A user's devices too (2.79.3): the PCs Intune has them as primary user of, under the user - a device group is
        # filled by searching for the person. At most 5 users (a short name finds many), their Entra ID device objects.
        $byUser = @{}
        $us = @($hits | Where-Object { $_.type -eq 'User' -and [string]$_.upn } | Group-Object { $_.id } | ForEach-Object { $_.Group[0] } | Select-Object -First 5)
        if ($us.Count) {
            try {
                $ask = @(for ($i = 0; $i -lt $us.Count; $i++) { @{ id = "m$i"; url = '/deviceManagement/managedDevices?$filter=' + [Uri]::EscapeDataString("userPrincipalName eq '$(([string]$us[$i].upn).Replace("'", "''"))'") + '&$select=deviceName,azureADDeviceId,operatingSystem,lastSyncDateTime,userPrincipalName,userDisplayName&$top=10' } })
                $res = Invoke-WebGraphBatch -Graph $Graph -Requests $ask
                $mds = New-Object System.Collections.Generic.List[object]
                for ($i = 0; $i -lt $us.Count; $i++) { $k = "m$i"; if ($res.ContainsKey($k) -and $res[$k].status -eq 200) { foreach ($m in @($res[$k].body.value)) { if ([string]$m.azureADDeviceId -match '^[0-9a-fA-F-]{36}$' -and [string]$m.azureADDeviceId -ne '00000000-0000-0000-0000-000000000000') { $mds.Add(@{ User = $us[$i].id; M = $m }) } } } }
                # Their Entra ID objects - a group's member is the device object, not Intune's record.
                $ask2 = @(for ($i = 0; $i -lt $mds.Count; $i++) { @{ id = "d$i"; url = '/devices?$filter=' + [Uri]::EscapeDataString("deviceId eq '$([string]$mds[$i].M.azureADDeviceId)'") + '&$select=id,displayName,operatingSystem' } })
                $res2 = if ($ask2.Count) { Invoke-WebGraphBatch -Graph $Graph -Requests $ask2 -Version 'v1.0' } else { @{} }
                for ($i = 0; $i -lt $mds.Count; $i++) {
                    $k = "d$i"; if (-not ($res2.ContainsKey($k) -and $res2[$k].status -eq 200)) { continue }
                    $d = @($res2[$k].body.value) | Select-Object -First 1; if (-not $d) { continue }
                    $m = $mds[$i].M; $t = $m.lastSyncDateTime
                    $seenAt = if ($t -is [datetime]) { $t.ToUniversalTime().ToString('o') } else { [string]$t }
                    $h = [ordered]@{ id = [string]$d.id; name = [string]$d.displayName; upn = ''; type = 'Device'; os = [string]$d.operatingSystem
                        user = [string]$m.userDisplayName; userUpn = [string]$m.userPrincipalName; seen = $seenAt; intune = $true; ofUser = $true }
                    if (-not $byUser.ContainsKey($mds[$i].User)) { $byUser[$mds[$i].User] = New-Object System.Collections.Generic.List[object] }
                    $byUser[$mds[$i].User].Add($h)
                }
            }
            catch { $notes.Add("The users' devices couldn't be read from Intune (needs DeviceManagementManagedDevices.Read.All) - shown without them.") }
        }
        # Each once (the name searches overlap): users first - each with its devices under it - then devices and groups.
        $seen = @{}
        $ordered = foreach ($u in @($hits | Where-Object { $_.type -eq 'User' })) { $u; if ($byUser.ContainsKey($u.id)) { $byUser[$u.id] } }
        $all = @(@($ordered) + @($hits | Where-Object { $_.type -eq 'Device' }) + @($hits | Where-Object { $_.type -eq 'Group' }))
        $uniq = @($all | Where-Object { if ($seen.ContainsKey($_.id)) { $false } else { $seen[$_.id] = $true; $true } })
        @{ Hits = $uniq; Notes = $notes.ToArray() }
    }
    if (-not $read.ok) { return $read }
    return @{ ok = $true; hits = @($read.value.Hits); notes = @($read.value.Notes) }
}

function Global:Start-WebGroupJob {
    <#
      mode Save: create the group (or reuse the one with this exact name),
      set its description, add members (by id). Delete / DeleteMany: by name.
      RemoveMember: one member, by ids. Rename: by id; the catalog follows
      once Entra ID has it (Complete-WebJob 'grouprename').
    #>
    param($Data)
    if (-not (Test-GraphCredentialsConfigured -Quiet)) { return @{ ok = $false; error = 'Set up the connection in Settings first.' } }
    $guid = '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'
    $mode = [string]$Data.mode
    $name = ([string]$Data.name).Trim()
    $resultPath = Join-Path $env:TEMP ".intunepkg_groupmanager_result_$([guid]::NewGuid().ToString('N')).json"
    $config = [ordered]@{ TenantId = $Global:App.GraphTenantId; ClientId = $Global:App.GraphClientId; CertificateThumbprint = $Global:App.GraphCertificateThumbprint
        OutputResultPath = $resultPath; Mode = $mode; GroupName = $name; MemberIds = @() }
    $after = @{}
    $Global:App.EntraGroupsCache = $null
    # A group being deleted is no longer "just created".
    if ($mode -in 'Delete', 'DeleteMany' -and $Global:App.RecentGroups) { foreach ($n in @(@($name) + @($Data.names))) { if ($n) { $Global:App.RecentGroups.Remove(([string]$n).Trim().ToLowerInvariant()) } } }
    switch ($mode) {
        'Save' {
            $problem = Test-WebGroupName $name; if ($problem) { return @{ ok = $false; error = $problem } }
            $ids = @(@($Data.memberIds) | ForEach-Object { ([string]$_).Trim() } | Where-Object { $_ } | Select-Object -Unique)
            if (@($ids | Where-Object { $_ -notmatch $guid }).Count) { return @{ ok = $false; error = 'A member id is not a GUID.' } }
            $config.Mode = ''; $config.MemberIds = $ids
            # keepDescription (2.38.131): members added to a group that may have one - it stays as it is.
            if (-not $Data.keepDescription) { $config.Description = ([string]$Data.description).Trim() }
            # Members to take out after (2.38.84: devices of an app's older-version group that are up to date now).
            $rem = @(@($Data.removeIds) | ForEach-Object { ([string]$_).Trim() } | Where-Object { $_ } | Select-Object -Unique)
            if (@($rem | Where-Object { $_ -notmatch $guid }).Count) { return @{ ok = $false; error = 'A member id to remove is not a GUID.' } }
            if ($rem.Count) { $config.RemoveMemberIds = $rem }
            # Created here a moment ago: Entra ID's name search may not find it yet - the step then uses this ID, and doesn't make a second one.
            $recent = Get-WebRecentGroupId $name
            if ($recent) { $config.GroupId = $recent }
            $after = @{ Kind = 'groupsaved'; Name = $name }
            $kind = "Create/update group $name"
        }
        'Delete' {
            $problem = Test-WebGroupName $name; if ($problem) { return @{ ok = $false; error = $problem } }
            $kind = "Delete group $name"
        }
        'DeleteMany' {
            $names = @(@($Data.names) | ForEach-Object { ([string]$_).Trim() } | Where-Object { $_ } | Select-Object -Unique)
            if (-not $names.Count) { return @{ ok = $false; error = 'No groups chosen.' } }
            $config.GroupNames = $names; $config.GroupName = ''
            $kind = "Delete $(Format-Count ($names.Count) 'group')"
        }
        'RemoveMember' {
            if ([string]$Data.groupId -notmatch $guid -or [string]$Data.memberId -notmatch $guid) { return @{ ok = $false; error = 'Group and member ids must be GUIDs.' } }
            $config.GroupId = [string]$Data.groupId; $config.MemberId = [string]$Data.memberId
            $kind = "Remove a member from $name"
        }
        'Rename' {
            $new = ([string]$Data.newName).Trim()
            $problem = Test-WebGroupName $new; if ($problem) { return @{ ok = $false; error = $problem } }
            if ([string]$Data.groupId -notmatch $guid) { return @{ ok = $false; error = 'Load the group first.' } }
            if ($new -ceq $name) { return @{ ok = $false; error = 'That is the name it already has.' } }
            # The old name must be this group's (sweep 2.49.0): a stale page or two groups of one name would rename one in
            # Entra ID and another in the catalog - and what was sent would follow the wrong one.
            $known = (Read-WebGroupIdStore)[$name.Trim().ToLowerInvariant()]
            if ($known -and [string]$known -ne [string]$Data.groupId) { return @{ ok = $false; error = "$name is another group in Entra ID than the one opened - reload Groups and open it again." } }
            $config.GroupId = [string]$Data.groupId; $config.NewGroupName = $new
            $after = @{ Kind = 'grouprename'; OldName = $name; NewName = $new }
            $kind = "Rename group $name to $new"
        }
        default { return @{ ok = $false; error = 'Unknown group action.' } }
    }
    return (Start-WebStepJob -ScriptContent $Global:App.EmbeddedGroupManagerScript -Name 'groupmanager' -ConfigJson ($config | ConvertTo-Json -Depth 5) -ResultPath $resultPath -Kind $kind -After $after)
}

function Global:Update-WebSentStampsGroupRename {
    # The groups recorded as sent (sent.json) with -Old replaced by -New, and their fingerprint taken again the way
    # Get-WebAppSentHashes takes it - an app that was in step with Intune stays in step.
    param([string]$Old, [string]$New)
    $o = $Old.Trim().ToLowerInvariant(); $n = $New.Trim().ToLowerInvariant()
    if (-not $o -or -not $n -or $o -eq $n) { return }
    $map = Read-WebSentStamps; $changed = $false
    foreach ($k in @($map.Keys)) {
        $gv = [string]$map[$k].gv
        if (-not $gv) { continue }
        $was = $gv | ConvertFrom-Json
        $g = [ordered]@{}; $hit = $false
        foreach ($p in @($was.PSObject.Properties)) {
            if ($p.Name -in 'r', 'a', 'u', 'x') {
                if (@(@($p.Value) | Where-Object { ([string]$_).Trim().ToLowerInvariant() -eq $o }).Count) { $hit = $true }
                $list = @(@($p.Value) | ForEach-Object { $v = ([string]$_).Trim().ToLowerInvariant(); if ($v -eq $o) { $n } else { $v } } | Where-Object { $_ } | Sort-Object -Unique)
                # As Get-WebAppSentValues' pipeline gives it: none -> null, one -> the name itself, more -> a list.
                $g[$p.Name] = if (-not $list.Count) { $null } elseif ($list.Count -eq 1) { $list[0] } else { $list }
            }
            else { $g[$p.Name] = $p.Value }
        }
        if (-not $hit) { continue }
        $map[$k].gv = ConvertTo-Json -InputObject $g -Compress -Depth 10
        $map[$k].g = Get-WebTextSha256 (ConvertTo-Json -InputObject $g -Compress -Depth 4)
        $changed = $true
    }
    if ($changed) { [System.IO.File]::WriteAllText((Join-Path (Get-WebIntegrityFolder -Create) 'sent.json'), (ConvertTo-Json -InputObject (ConvertTo-WebSentStampFile $map) -Depth 4), (New-Object System.Text.UTF8Encoding($false))) }
}

function Global:Complete-WebGroupRename {
    # After Entra ID renamed the group (by its id): every app that named it follows, and the favourites.
    param([hashtable]$After)
    $catalog = Read-WebCatalogRecords
    $changed = @(Rename-WebGroupInApps -Apps $catalog.Apps -Old $After.OldName -New $After.NewName)
    $folder = Get-AppFolder -Kind Catalog -Create
    foreach ($n in $changed) {
        $a = $catalog.Apps | Where-Object { $_.appName -eq $n } | Select-Object -First 1
        $file = Join-Path $folder ((Get-SafeFileNameForApp -Name $a.appName) + '.json')
        Backup-WebAppFile $file
        Save-WebAppJson -File $file -App $a -Text "Group renamed: $($After.OldName) -> $($After.NewName)"
    }
    # What was last sent follows too (2.48.5): Intune assigns by the group's ID, so it has the renamed group already -
    # without this every app that names it showed "Changes to send: groups", as if the catalog no longer matched Intune.
    try { Update-WebSentStampsGroupRename -Old ([string]$After.OldName) -New ([string]$After.NewName) } catch { Write-Log "[WARN] What was last sent still names $($After.OldName): $($_.Exception.Message)" }
    # The settings that name groups follow too - favourites, the pilot groups, the release rings and the profiles.
    # (A pilot step would otherwise create the old name again, as an empty group.)
    $old = [string]$After.OldName; $new = [string]$After.NewName
    # The kept object ID follows the new name (the old name may be taken by another group later).
    $ids = Read-WebGroupIdStore; $oldKey = $old.Trim().ToLowerInvariant()
    # Renamed by case only (sweep 2.79.0): the same key - removing the old one took the new one's ID with it.
    if ($ids.ContainsKey($oldKey) -and $new.Trim().ToLowerInvariant() -ne $oldKey) { Save-WebGroupIdStore -Map @{ ($new.Trim().ToLowerInvariant()) = $ids[$oldKey] } -Remove @($old) }
    # An app's group for its older-version devices follows too (2.38.85).
    try { Rename-WebOlderGroupLinks -OldGroup $old -NewGroup $new } catch { Write-Log "[WARN] The older-version group link still names $($old): $($_.Exception.Message)" }
    $swap = { param($List) @(@($List) | ForEach-Object { if ([string]$_ -ieq $old) { $new } else { [string]$_ } } | Where-Object { $_ } | Select-Object -Unique) }
    $settingsChanged = $false
    if (@(@($Global:App.FavoriteGroups) | Where-Object { [string]$_ -ieq $old }).Count) {
        $list = New-Object System.Collections.Generic.List[string]
        foreach ($g in @(& $swap $Global:App.FavoriteGroups)) { $list.Add($g) }
        $Global:App.FavoriteGroups = $list; $settingsChanged = $true
    }
    if (@(@($Global:App.PilotGroups) | Where-Object { [string]$_ -ieq $old }).Count) { $Global:App.PilotGroups = @(& $swap $Global:App.PilotGroups); $settingsChanged = $true }
    foreach ($ring in @($Global:App.ReleaseRings)) { if ($ring -and @(@($ring.Groups) | Where-Object { [string]$_ -ieq $old }).Count) { $ring.Groups = @(& $swap $ring.Groups); $settingsChanged = $true } }
    foreach ($p in @($Global:App.AssignmentProfiles)) {
        if (-not $p) { continue }
        foreach ($k in 'Required', 'Available', 'Exclude') { if (@(@($p.$k) | Where-Object { [string]$_ -ieq $old }).Count) { $p.$k = @(& $swap $p.$k); $settingsChanged = $true } }
    }
    if ($settingsChanged) { try { Write-SettingsFile | Out-Null } catch { } }
    Write-Log "[OK] Renamed '$($After.OldName)' to '$($After.NewName)'; $(Format-Count ($changed.Count) 'app') in the catalog updated$(if ($changed.Count) { ": $($changed -join ', ')" })."
    return @{ ok = $true; updated = $changed }
}

# ---------------------------------------------------------------- groups by their Entra ID
# The catalog names groups; Entra ID knows them by object ID. Once a group's name was found (once, unambiguously),
# its ID is kept next to the catalog (.integrity\groups.json). Every send after that goes to that ID - and checks
# that the ID still has that name: a group renamed in Entra ID, or a look-alike made later under the same name,
# never gets an assignment that was meant for the original.

# Groups created from this app in the last 15 minutes (name -> ID): Entra ID's search by name can take a while
# to find a new group, so until then the app goes by the ID the create call returned.
function Global:Set-WebRecentGroupId {
    param([string]$Name, [string]$Id)
    if (-not $Name -or $Id -notmatch '^[0-9a-fA-F-]{36}$') { return }
    if (-not $Global:App.RecentGroups) { $Global:App.RecentGroups = @{} }
    $Global:App.RecentGroups[$Name.Trim().ToLowerInvariant()] = @{ Id = $Id; At = [DateTime]::UtcNow }
}
function Global:Get-WebRecentGroupId {
    param([string]$Name)
    if (-not $Global:App.RecentGroups -or -not $Name) { return '' }
    $e = $Global:App.RecentGroups[$Name.Trim().ToLowerInvariant()]
    if (-not $e -or ([DateTime]::UtcNow - $e.At).TotalMinutes -gt 15) { return '' }
    return [string]$e.Id
}
function Global:Complete-WebGroupSaved {
    # The group's ID from the step: remembered for the lag above, and kept for sends (groups.json).
    param([hashtable]$After, $Result)
    $Global:App.EntraGroupsCache = $null
    $id = [string]$(if ($Result) { $Result.groupId })
    if ($id -match '^[0-9a-fA-F-]{36}$') {
        Set-WebRecentGroupId -Name $After.Name -Id $id
        try { Save-WebGroupIdStore -Map @{ (([string]$After.Name).Trim().ToLowerInvariant()) = $id } } catch { Write-Log "[WARN] Couldn't keep the group's ID: $($_.Exception.Message)" }
    }
    return @{ ok = $true; groupId = $id }
}

function Global:Read-WebGroupIdStore {
    $file = Join-Path (Get-WebIntegrityFolder) 'groups.json'
    $map = @{}
    if (Test-Path -LiteralPath $file) {
        try { foreach ($p in (Get-Content -LiteralPath $file -Raw -Encoding UTF8 | ConvertFrom-Json).PSObject.Properties) { $map[$p.Name] = [string]$p.Value } } catch { }
    }
    return $map
}

function Global:Save-WebGroupIdStore {
    # Merged into what the file has now, under a lock: two sends at once (parallel requests) both keep what they learned. -Remove: names to forget.
    param([hashtable]$Map, [string[]]$Remove = @())
    if (-not $Global:App.GroupIdLock) { $Global:App.GroupIdLock = New-Object System.Object }
    [System.Threading.Monitor]::Enter($Global:App.GroupIdLock)
    try {
        $now = Read-WebGroupIdStore
        foreach ($k in @($Map.Keys)) { $now[$k] = $Map[$k] }
        foreach ($k in @($Remove)) { if ($k) { $now.Remove($k.Trim().ToLowerInvariant()) } }
        $o = [ordered]@{}; foreach ($k in @($now.Keys | Sort-Object)) { $o[$k] = $now[$k] }
        [System.IO.File]::WriteAllText((Join-Path (Get-WebIntegrityFolder -Create) 'groups.json'), (ConvertTo-Json -InputObject $o -Depth 3), (New-Object System.Text.UTF8Encoding($false)))
    }
    finally { [System.Threading.Monitor]::Exit($Global:App.GroupIdLock) }
}

function Global:Resolve-WebGroupIds {
    <#
      Group names -> Entra object IDs for a send. @{ ok; ids; error }. A kept ID is checked (it must still carry
      the name); a name without one is looked up (exactly one group may have it) and kept. A name no group has yet
      stays out (the step creates it, where it may). When Entra ID can't be asked, ids is empty and the step looks
      the names up itself (and refuses a name two groups share).
    #>
    param([string[]]$Names)
    # All users / All devices have no Entra ID - the step sends them as Intune's own targets.
    $names = @($Names | Where-Object { $_ } | ForEach-Object { ([string]$_).Trim() } | Where-Object { $_ -and -not (Get-AllTargetInfo $_) } | Select-Object -Unique)
    if (-not $names.Count -or -not (Test-GraphCredentialsConfigured -Quiet)) { return @{ ok = $true; ids = @{} } }
    $store = Read-WebGroupIdStore
    $key = { param($n) ([string]$n).Trim().ToLowerInvariant() }
    $known = @($names | Where-Object { $store.ContainsKey((& $key $_)) })
    $unknown = @($names | Where-Object { -not $store.ContainsKey((& $key $_)) })
    $read = Invoke-WebGraph -Permission 'Group.Read.All' -Action {
        param($Graph)
        $byId = @{}; $byName = @{}
        $ids = @($known | ForEach-Object { $store[(& $key $_)] } | Where-Object { $_ -match '^[0-9a-fA-F-]{36}$' })
        for ($i = 0; $i -lt $ids.Count; $i += 15) {
            $chunk = @($ids[$i..([Math]::Min($i + 15, $ids.Count) - 1)])
            $f = [Uri]::EscapeDataString("id in ($(($chunk | ForEach-Object { "'$_'" }) -join ','))")
            foreach ($g in @((& $Graph "https://graph.microsoft.com/v1.0/groups?`$filter=$f&`$select=id,displayName").value)) { $byId[([string]$g.id).ToLowerInvariant()] = [string]$g.displayName }
        }
        foreach ($uri in @(Get-GroupLookupUris -Names @($unknown + @($known)))) {
            foreach ($g in @((& $Graph $uri).value)) { $k = ([string]$g.displayName).Trim().ToLowerInvariant(); if (-not $byName.ContainsKey($k)) { $byName[$k] = New-Object System.Collections.Generic.List[string] }; $byName[$k].Add([string]$g.id) }
        }
        @{ byId = $byId; byName = $byName }
    }
    if (-not $read.ok) { return @{ ok = $true; ids = @{}; note = [string]$read.error } }
    $out = @{}; $changed = $false
    foreach ($n in $names) {
        $k = & $key $n
        $sameName = @($(if ($read.value.byName.ContainsKey($k)) { $read.value.byName[$k] }))
        if ($store.ContainsKey($k)) {
            $id = ([string]$store[$k]).ToLowerInvariant()
            if ($read.value.byId.ContainsKey($id)) {
                $now = $read.value.byId[$id]
                if ($now.Trim().ToLowerInvariant() -ne $k) { return @{ ok = $false; error = "The group '$n' was renamed in Entra ID to '$now' - put the new name in the catalog: Groups > the group's menu > Replace in all apps..., '$n' with '$now'. Nothing was sent." } }
                if (@($sameName | Where-Object { $_.ToLowerInvariant() -ne $id }).Count) { Write-Log "[WARN] Another group is also named '$n' in Entra ID - assignments keep going to the one the catalog knows ($id)." }
                $out[$n] = $id; continue
            }
            # The kept group is gone (deleted): found again by name below, if exactly one has it.
            $store.Remove($k); $changed = $true
        }
        if ($sameName.Count -gt 1) { return @{ ok = $false; error = "There are $($sameName.Count) groups named '$n' in Entra ID - rename one of them (Entra admin center), so the right one gets the assignment." } }
        if ($sameName.Count -eq 1) { $out[$n] = $sameName[0]; $store[$k] = $sameName[0]; $changed = $true }
    }
    if ($changed) { try { Save-WebGroupIdStore $store } catch { Write-Log "[WARN] Couldn't keep the groups' IDs: $($_.Exception.Message)" } }
    return @{ ok = $true; ids = $out }
}

function Global:Add-WebGroupIdsToConfig {
    # Puts the checked group IDs into a step's config (GroupIds); '' when it may start, else why not.
    param([hashtable]$Config)
    $names = New-Object System.Collections.Generic.List[string]
    $collect = { param($o) foreach ($f in 'RequiredGroups', 'AvailableGroups', 'UninstallGroups', 'ExcludeGroups') { foreach ($g in @($o[$f])) { if ($g) { $names.Add([string]$g) } } } }
    & $collect $Config
    foreach ($a in @($Config.Apps)) { if ($a) { & $collect $a } }
    $r = Resolve-WebGroupIds -Names $names.ToArray()
    if (-not $r.ok) { return $r.error }
    $Config.GroupIds = $r.ids
    return ''
}

# ---------------------------------------------------------------- devices with an older version (2.38.84)
# The Updates page counts the devices Intune's inventory finds with an older version of an app - installed through
# Intune or by hand. Here they are listed, and put in a group (made, or one already there) that the app can be
# assigned to as Required: Intune then updates them. The group is kept current - devices with an old version added,
# the ones this added that are up to date now taken out - from its page and by the nightly run (Update-WebOlderGroups).
# 2.38.85: only what this added is ever taken out (a group of other devices, picked by its name, lost them all), and
# nothing is taken out when the inventory couldn't be read completely.

function Global:Get-WebOlderGroupLinks {
    # Each app's group: @{ appName = @{ group; ids = the devices this put in it } }. Before 2.38.85 just the name.
    $file = Join-Path (Get-WebIntegrityFolder) 'older-groups.json'
    $map = @{}
    if (Test-Path -LiteralPath $file) {
        try {
            foreach ($p in (Get-Content -LiteralPath $file -Raw -Encoding UTF8 | ConvertFrom-Json).PSObject.Properties) {
                $v = $p.Value
                if ($v -is [string]) { if ($v) { $map[$p.Name] = @{ group = $v; ids = @(); only = $false } } }
                # -only (2.38.99): just the devices chosen were put in it - the nightly run adds no others.
                elseif ($v -and [string]$v.group) {
                    # -fresh (2.38.120): devices By device put in before the app's inventory list had them - id -> the day.
                    $fresh = @{}
                    if ($v.fresh) { foreach ($q in @($v.fresh.PSObject.Properties)) { $day = [string]$q.Value; if ($q.Value -is [datetime]) { $day = $q.Value.ToString('yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture) }; if ($day -match '^\d{4}-\d{2}-\d{2}') { $fresh[[string]$q.Name] = $day.Substring(0, 10) } } }
                    $map[$p.Name] = @{ group = [string]$v.group; ids = @(@($v.ids) | ForEach-Object { [string]$_ } | Where-Object { $_ }); only = [bool]$v.only; stay = [bool]$v.stay; fresh = $fresh; leaving = @(@($v.leaving) | ForEach-Object { [string]$_ } | Where-Object { $_ }) }
                }
            }
        }
        catch { }
    }
    return $map
}

function Global:Save-WebOlderGroupLinks {
    param([hashtable]$Map)
    $o = [ordered]@{}; foreach ($k in @($Map.Keys | Sort-Object)) { $o[$k] = [ordered]@{ group = [string]$Map[$k].group; ids = @($Map[$k].ids); only = [bool]$Map[$k].only; stay = [bool]$Map[$k].stay }
        if ($Map[$k].fresh -and $Map[$k].fresh.Count) { $f = [ordered]@{}; foreach ($i in @($Map[$k].fresh.Keys | Sort-Object)) { $f[[string]$i] = [string]$Map[$k].fresh[$i] }; $o[$k].fresh = $f }
        if (@($Map[$k].leaving | Where-Object { $_ }).Count) { $o[$k].leaving = @($Map[$k].leaving | Where-Object { $_ }) } }
    [System.IO.File]::WriteAllText((Join-Path (Get-WebIntegrityFolder -Create) 'older-groups.json'), (ConvertTo-Json -InputObject $o -Depth 4), (New-Object System.Text.UTF8Encoding($false)))
}

function Global:Set-WebOlderGroupLink {
    # -Group '' forgets the app's group (the group itself stays in Entra ID). -Ids: the devices this put in it.
    # -Leaving (2.80.86): the ones a job is taking out now - it may fail; still in the group the next time, they are taken out then.
    param([string]$App, [string]$Group, [string[]]$Ids, [switch]$Only, [switch]$Stay, [hashtable]$Fresh = @{}, [string[]]$Leaving)
    $map = Get-WebOlderGroupLinks
    if ($Group) { $map[$App] = @{ group = $Group; ids = @($Ids | Where-Object { $_ } | Select-Object -Unique); only = [bool]$Only; stay = [bool]$Stay; fresh = $Fresh; leaving = @($Leaving | Where-Object { $_ } | Select-Object -Unique) } } else { [void]$map.Remove($App) }
    Save-WebOlderGroupLinks $map
}

function Global:Rename-WebOlderGroupLinks {
    # A group or an app renamed here (2.38.85): its link follows - it kept the old name and the nightly run made a new group under it.
    param([string]$OldGroup, [string]$NewGroup, [string]$OldApp, [string]$NewApp)
    $map = Get-WebOlderGroupLinks
    $changed = $false
    if ($OldApp -and $NewApp -and $map.ContainsKey($OldApp) -and $OldApp -cne $NewApp) { $map[$NewApp] = $map[$OldApp]; [void]$map.Remove($OldApp); $changed = $true }
    if ($OldGroup -and $NewGroup) { foreach ($k in @($map.Keys)) { if ([string]$map[$k].group -ieq $OldGroup) { $map[$k].group = $NewGroup; $changed = $true } } }
    if ($changed) { Save-WebOlderGroupLinks $map }
}

function Global:Get-WebOlderGroupSuggestion {
    # A group name for an app's older-version devices: Settings > Releases "Name of new update groups" with {app} as the
    # app's name in lower case (2.38.102 - before, one tenant's own naming was built in), "7-zip-update" by default.
    param([string]$AppName, [string]$Pattern)
    $slug = ConvertTo-GroupNameSlug $AppName
    if (-not $Pattern) { $Pattern = [string]$(if ($Global:App.ReleasePolicy) { $Global:App.ReleasePolicy.OlderGroupName }) }
    if (-not $Pattern -or -not (Test-OlderGroupNamePattern $Pattern)) { $Pattern = '{app}-update' }
    return $Pattern.Replace('{app}', $slug)
}

function Global:Read-WebOlderDevices {
    <#
      Inside Invoke-WebGraph: the devices Intune's inventory finds with an older version of -App than its current one,
      each once (its oldest version). Entra ID's device object (what a group holds) is looked up from the device's Entra
      device ID. @{ Devices; Note; Complete = every page and every lookup was read }.
    #>
    param([scriptblock]$Graph, $App)
    $name = if ($App.detectedName) { [string]$App.detectedName } else { [string]$App.appName }
    $current = [string]$App.metadata.appVersion
    $same = Get-InstalledNamePattern $name
    $complete = $true
    $uri = 'https://graph.microsoft.com/beta/deviceManagement/detectedApps?$filter=' + [Uri]::EscapeDataString("startswith(displayName,'" + $name.Replace("'", "''") + "')") + '&$select=id,displayName,version,deviceCount&$top=999'
    $old = New-Object System.Collections.Generic.List[object]
    # 2.80.79: the current (or a newer) version's rows too - a device in both still has the old one beside it (an update
    # installed next to it, or a copy one user installed): left behind, not older.
    $cur = New-Object System.Collections.Generic.List[object]
    for ($pages = 0; $uri -and $pages -lt 10; $pages++) {
        $page = & $Graph $uri
        foreach ($d in @($page.value)) {
            if (-not $d -or [string]$d.displayName -notmatch $same) { continue }
            if (Test-InventoryVersionOlder ([string]$d.version) $current) { $old.Add($d) } elseif ([string]$d.version -and $current -and [string]$d.id) { $cur.Add($d) }
        }
        $uri = [string]$page.'@odata.nextLink'
    }
    if ($uri) { $complete = $false }
    $byDevice = [ordered]@{}
    $byAge = [System.Collections.Generic.List[object]]::new($old)
    $byAge.Sort([Comparison[object]] { param($x, $y) [int](Compare-AppVersionText ([string]$y.version).Trim() ([string]$x.version).Trim()) })
    foreach ($d in $byAge) {
        $u = "https://graph.microsoft.com/beta/deviceManagement/detectedApps/$([string]$d.id)/managedDevices?`$select=id,deviceName,azureADDeviceId,userPrincipalName,lastSyncDateTime,operatingSystem"
        for ($pages = 0; $u -and $pages -lt 20; $pages++) {
            $page = & $Graph $u
            foreach ($m in @($page.value)) {
                if (-not $m -or -not [string]$m.id) { continue }
                $key = ([string]$m.id).ToLowerInvariant()
                # Oldest first (sorted above): a device with two old versions shows its oldest.
                if ($byDevice.Contains($key)) { continue }
                $byDevice[$key] = [ordered]@{ id = [string]$m.id; name = [string]$m.deviceName; user = [string]$m.userPrincipalName; version = ([string]$d.version).Trim()
                    lastSync = ''; os = [string]$m.operatingSystem; entraDeviceId = ([string]$m.azureADDeviceId).Trim(); entraId = '' }
            }
            $u = [string]$page.'@odata.nextLink'
        }
        if ($u) { $complete = $false }
    }
    if ($byDevice.Count) {
        foreach ($d in $cur) {
            $u = "https://graph.microsoft.com/beta/deviceManagement/detectedApps/$([string]$d.id)/managedDevices?`$select=id"
            for ($pages = 0; $u -and $pages -lt 20; $pages++) {
                $page = & $Graph $u
                foreach ($m in @($page.value)) { $key = ([string]$m.id).ToLowerInvariant(); if ($key -and $byDevice.Contains($key) -and -not $byDevice[$key].leftover) { $byDevice[$key].leftover = $true; $byDevice[$key].newVersion = ([string]$d.version).Trim() } }
                $u = [string]$page.'@odata.nextLink'
            }
        }
    }
    $devices = @($byDevice.Values)
    foreach ($d in $devices) { if (-not $d.Contains('leftover')) { $d.leftover = $false; $d.newVersion = '' } }
    $guid = '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'
    # The inventory's device list has only each device's name and ID (2.38.88: the rest came back empty - no user, a
    # last sync of 0001-01-01, no Entra device ID, so no device could go in a group): each device read on its own.
    $detail = @(for ($i = 0; $i -lt $devices.Count; $i++) { if ([string]$devices[$i].id -match $guid) { @{ id = "d$i"; url = "/deviceManagement/managedDevices/$([string]$devices[$i].id)?`$select=id,deviceName,azureADDeviceId,userPrincipalName,lastSyncDateTime,operatingSystem" } } })
    $unread = 0
    if ($detail.Count) {
        $got = Invoke-WebGraphBatch -Graph $Graph -Requests $detail
        foreach ($r in $detail) {
            $one = $got[$r.id]; $d = $devices[[int]$r.id.Substring(1)]
            # Only a device gone from Intune (404) is left out as known (2.38.96): 401/403 (a token that ran out, a permission
            # missing) left still-outdated devices without their Entra ID, and the nightly run took them out of the group.
            if ($one.status -ne 200 -or -not $one.body) { if ($one.status -ne 404) { $complete = $false; $unread++ }; continue }
            $b = $one.body
            if ([string]$b.azureADDeviceId) { $d.entraDeviceId = ([string]$b.azureADDeviceId).Trim() }
            if ([string]$b.userPrincipalName) { $d.user = [string]$b.userPrincipalName }
            if ([string]$b.operatingSystem) { $d.os = [string]$b.operatingSystem }
            if ([string]$b.deviceName) { $d.name = [string]$b.deviceName }
            # Graph's module may turn it into a date: written back as ISO, the page shows it in its own time zone.
            $ls = $b.lastSyncDateTime
            $d.lastSync = if ($ls -is [datetime]) { $ls.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ', [Globalization.CultureInfo]::InvariantCulture) } else { [string]$ls }
        }
    }
    # No date rather than the year 1 or 2001: Intune's "never".
    foreach ($d in $devices) { $t = [datetime]::MinValue; if ([datetime]::TryParse([string]$d.lastSync, [ref]$t) -and $t.Year -le 2001) { $d.lastSync = '' } }
    $ask = @(for ($i = 0; $i -lt $devices.Count; $i++) { $e = $devices[$i].entraDeviceId; if ($e -match $guid -and $e -ne '00000000-0000-0000-0000-000000000000') { @{ id = "$i"; url = "/devices?`$filter=" + [Uri]::EscapeDataString("deviceId eq '$e'") + '&$select=id' } } })
    $note = ''
    if ($unread) { $note = "$unread device(s) couldn't be read from Intune just now - nothing is taken out of the group this time." }
    if ($ask.Count) {
        $got = Invoke-WebGraphBatch -Graph $Graph -Requests $ask -Version 'v1.0'
        $denied = 0; $failed = 0
        foreach ($r in $ask) {
            $one = $got[$r.id]
            if ($one.status -in 401, 403) { $denied++; continue }
            if ($one.status -ne 200) { $failed++; continue }
            if ($one.body) { $hit = @($one.body.value) | Select-Object -First 1; if ($hit) { $devices[[int]$r.id].entraId = [string]$hit.id } }
        }
        if ($denied) { $note = "Entra ID's devices couldn't be read (Device.Read.All is missing) - without them no group can be made."; $complete = $false }
        elseif ($failed) { $note = "$failed device(s) couldn't be looked up in Entra ID just now - they are left as they are this time."; $complete = $false }
    }
    # Never "nothing taken out: ." (2.38.96) - a read cut short says so.
    if (-not $complete -and -not $note) { $note = "Intune's inventory couldn't be read completely just now - nothing is taken out of the group this time." }
    return @{ Devices = $devices; Note = $note; Complete = $complete }
}

function Global:Copy-WebOlderRead {
    # A copy of an inventory read - the devices are changed by whoever uses them (inGroup, installed).
    param($Value)
    return @{ Devices = @(@($Value.Devices) | ForEach-Object { $c = [ordered]@{}; foreach ($k in @($_.Keys)) { $c[$k] = $_[$k] }; $c }); Note = [string]$Value.Note; Complete = [bool]$Value.Complete }
}

function Global:Get-WebInstalledDeviceIds {
    # The Intune device IDs (lower case, as keys) whose install status for the app's current version is Installed -
    # $null when it isn't a managed-updates app in Intune, or the report couldn't be read (then the inventory alone counts).
    param($App)
    $st = Get-WebInstallStatesByDevice -App $App
    if ($null -eq $st) { return $null }
    $set = @{}; foreach ($k in @($st.Keys)) { if ($st[$k] -eq 'installed') { $set[$k] = $true } }
    return $set
}

function Global:Get-WebInstallStatesByDevice {
    # 2.80.79: each device's install status for the app's current version - installed, failed or pending - by Intune device
    # ID (lower case); $null as Get-WebInstalledDeviceIds. Read at most every 10 minutes per app (2.38.116).
    param($App)
    if (-not $App -or -not $App.managedUpdates -or -not $App.appId) { return $null }
    $id = [string]$App.appId
    # Read at most every 10 minutes per app (2.38.116) - see Get-WebOlderDevices.
    if (-not $Global:App.InstalledCache) { $Global:App.InstalledCache = [hashtable]::Synchronized(@{}) }
    $hit = $Global:App.InstalledCache[$id.ToLowerInvariant()]
    if ($hit -and ((Get-Date) - $hit.At).TotalMinutes -lt 10) { return $hit.Set.Clone() }
    $r = Invoke-WebGraph -Permission 'DeviceManagementApps.ReadWrite.All' -Action { param($Graph) Get-AppInstallStatusRows -AppId $id -Invoke $Graph }.GetNewClosure()
    if (-not $r.ok) { return $null }
    $set = @{}
    # A device listed twice (with and without a user) by its newest row, as everywhere (2.80.86: the last one decided).
    foreach ($row in @(Merge-InstallStatusDeviceRows @(@($r.value.Rows) | Where-Object { $_ }))) {
        if (-not $row -or -not [string]$row.DeviceId) { continue }
        $state = [string]$row.State
        $set[([string]$row.DeviceId).ToLowerInvariant()] = $(if ($state -eq 'Installed') { 'installed' } elseif ($state -match '(?i)fail|error') { 'failed' } elseif ($state -match '(?i)pending|progress|download|waiting') { 'pending' } else { '' })
    }
    $Global:App.InstalledCache[$id.ToLowerInvariant()] = @{ At = (Get-Date); Set = $set.Clone() }
    return $set
}

function Global:Test-WebOlderCanUpdate {
    # Sweep 2.48.1: whether putting devices in a Required group updates them - only when its detection compares the version:
    # managed updates, or an own package whose detection rule checks it. A winget app without managed updates (the winget
    # command, "installed" whatever the version) or a package detected by presence alone stays "installed" on old devices.
    param($App)
    if ($App.managedUpdates) { return $true }
    if ($App.wingetId -or ($App.office -and -not $App.wingetId)) { return $false }
    # 2.80.68: a starter app fetched from its vendor that watches a winget package (TeamViewer) - its detection wants the
    # minimum version its scripts carry: it updates an older device once that is winget's newest (its scripts current).
    if ([string]$App.watchWinget) { $ss = $null; try { $ss = Get-WebStarterScriptState $App } catch { }; return [bool]($ss -and $ss.current) }
    return -not [string](Test-VersionDetectionRule $(if ($App.metadata) { $App.metadata.detectionRule }))
}

function Global:Get-WebOlderDevices {
    # The Updates page's "devices with an older version", one app: the devices, the group they're kept in, a suggestion.
    param($Data)
    $a = @((Read-WebCatalogRecords).Apps | Where-Object { $_.appName -eq [string]$Data.name }) | Select-Object -First 1
    if (-not $a) { return @{ ok = $false; error = 'Not in the catalog.' } }
    # 2.47.0: the version its devices should have, as everywhere (Get-WebAppReference) - for a winget app without managed
    # updates winget's newest, not the catalog's version of the day it was added.
    $rf = Get-WebAppReference $a
    if (-not $rf.Version) { return @{ ok = $false; error = "$($a.appName) has no version to compare with$(switch ($rf.Kind) { 'office' { ' - Microsoft updates it on its channel' } 'store' { ' - the Store updates it' } 'winget' { " - winget's newest isn't known yet (Check winget for new versions)" } default { '' } })." } }
    $orig = $a; $a = Get-WebAppWithReference $orig $rf.Version $rf.Name
    # Read at most every 10 minutes per app and version (2.38.116): the dialog, putting devices in its group and the
    # nightly run read the same inventory - each read is several Graph calls, and Intune throttles its inventory (429).
    $ck = "$($a.appName)|$($a.metadata.appVersion)|$($a.appId)|$($rf.Name)".ToLowerInvariant()
    if (-not $Global:App.OlderReadCache) { $Global:App.OlderReadCache = [hashtable]::Synchronized(@{}) }
    $hit = $Global:App.OlderReadCache[$ck]
    if ($hit -and ((Get-Date) - $hit.At).TotalMinutes -lt 10 -and -not $Data.fresh) { $read = @{ ok = $true; value = (Copy-WebOlderRead $hit.Value) } }
    else {
        $read = Invoke-WebGraph -Patient:([bool]$Data.patient) -Permission 'DeviceManagementManagedDevices.Read.All' -Action { param($Graph) Read-WebOlderDevices -Graph $Graph -App $a }.GetNewClosure()
        if (-not $read.ok) { return $read }
        if ($read.value.Complete) { $Global:App.OlderReadCache[$ck] = @{ At = (Get-Date); Value = (Copy-WebOlderRead $read.value) } }
    }
    $ref = [string]$a.metadata.appVersion; $a = $orig
    $link = (Get-WebOlderGroupLinks)[[string]$a.appName]
    $group = if ($link) { $link.group } else { Get-WebOlderGroupSuggestion $a.appName }
    $assigned = @(@($a.requiredFor) | Where-Object { ([string]$_).Trim() -ieq $group }).Count -gt 0
    # Which of them this put in the group already (2.38.99) - the page shows them, and adds the others it is asked to.
    $tracked = if ($link) { @($link.ids) } else { @() }
    # Installed already (2.38.110): Intune's install status says the current version is on the device, while its inventory
    # (refreshed about once a day) still lists the old one. Only for managed updates: their detection checks the version,
    # and each version is an Intune app of its own - "Installed" for the current app means the current version. Other
    # apps' detection may only check that it is there, so their "Installed" proves nothing - the inventory decides.
    $states = Get-WebInstallStatesByDevice -App $a
    $installed = $null; if ($null -ne $states) { $installed = @{}; foreach ($k in @($states.Keys)) { if ($states[$k] -eq 'installed') { $installed[$k] = $true } } }
    $devices = @(@($read.value.Devices) | ForEach-Object { $_.state = $(if ($null -ne $states) { [string]$states[([string]$_.id).ToLowerInvariant()] } else { '' }); $_.inGroup = [bool]($_.entraId -and $tracked -contains [string]$_.entraId); $_.installed = [bool]($installed -and $installed.ContainsKey(([string]$_.id).ToLowerInvariant())); $_ })
    # 2.80.79: how far the devices put in the group got - gone from the list (the inventory shows the current version now),
    # installed by Intune's install status (the inventory not caught up yet), failed, waiting. Left behind ones aren't older.
    $listedIn = @($devices | Where-Object { $_.inGroup })
    $progress = [ordered]@{ tracked = @($tracked).Count; updated = [Math]::Max(0, @($tracked).Count - $listedIn.Count)
        installed = @($listedIn | Where-Object { $_.state -eq 'installed' }).Count; failed = @($listedIn | Where-Object { $_.state -eq 'failed' }).Count
        pending = @($listedIn | Where-Object { $_.state -notin 'installed', 'failed' }).Count; statusKnown = ($null -ne $states) }
    return @{ ok = $true; app = [string]$a.appName; current = $ref; devices = $devices; note = [string]$read.value.Note; progress = $progress
        leftover = @($devices | Where-Object { $_.leftover }).Count; publisher = [string]$(if ($a.metadata) { $a.metadata.publisher }); detectedName = $(if ($a.detectedName) { [string]$a.detectedName } else { [string]$a.appName })
        complete = [bool]$read.value.Complete; group = $group; linked = [bool]$link; only = [bool]($link -and $link.only); assigned = $assigned; deployed = [bool]$a.appId
        # The groups it is Required for (2.38.100) - devices can go in one of those instead of a group of their own.
        stay = [bool]($link -and $link.stay); requiredFor = @(@($a.requiredFor) | ForEach-Object { ([string]$_).Trim() } | Where-Object { $_ }); suggestion = (Get-WebOlderGroupSuggestion $a.appName)
        # Intune updates a device only when the app's detection sees the old version as not installed: managed updates
        # check the version; other apps may only check that it is there.
        versionDetection = [bool](Test-WebOlderCanUpdate $a) }
}

function Global:Start-WebOlderGroup {
    <#
      Puts an app's older-version devices in -group (made when it isn't there) and takes out the devices this put there
      before that are up to date now - nothing else in the group is touched. A group already in Entra ID that isn't this
      app's yet needs -confirmExisting. Nothing is taken out when the inventory wasn't read completely. -assign: the
      group becomes Required for the app in the catalog (the page then sends the groups). A step (Start-WebGroupJob Save).
    #>
    param($Data)
    $a = @((Read-WebCatalogRecords).Apps | Where-Object { $_.appName -eq [string]$Data.name }) | Select-Object -First 1
    if (-not $a) { return @{ ok = $false; error = 'Not in the catalog.' } }
    # 2.80.86: its groups are its Uninstall now - a device put in one would lose the app instead of getting the new version.
    if ($a.retiringSince) { return @{ ok = $false; error = "$($a.appName) is being retired - its groups uninstall it now." } }
    # Sweep 2.80.68: a starter app watching winget - its scripts are behind (or changed here), not its kind of detection.
    if ([string]$a.watchWinget -and -not (Test-WebOlderCanUpdate $a)) { return @{ ok = $false; noVersionDetection = $true; error = "$($a.appName)'s scripts don't want winget's newest version yet - a group wouldn't update the devices in between. Update scripts (its page) and send it first, or turn on Settings > Releases > Keep starter apps' scripts current." } }
    if (-not (Test-WebOlderCanUpdate $a)) { return @{ ok = $false; noVersionDetection = $true; error = "$($a.appName)'s detection doesn't compare the version, so Intune counts an older version as installed and a group can't update those devices - turn on managed updates, or give it a detection rule that checks the version." } }
    $link = (Get-WebOlderGroupLinks)[[string]$a.appName]
    $group = ([string]$Data.group).Trim()
    if (-not $group -and $link) { $group = $link.group }
    $problem = Test-WebGroupName $group; if ($problem) { return @{ ok = $false; error = $problem } }
    if (Get-AllTargetInfo $group) { return @{ ok = $false; error = "$group is Intune's own target, not a group - choose a group name." } }
    $mine = $link -and [string]$link.group -ieq $group
    $tracked = if ($mine) { @($link.ids) } else { @() }
    $leaving = if ($mine) { @($link.leaving | Where-Object { $_ }) } else { @() }
    # One device put in a group that isn't the one kept for the app (2.38.103, By device: a group it is Required for): only
    # added - the app's own group and the devices it keeps stay as they are (before, they were forgotten).
    $justAdd = ($null -ne $Data.addIds) -and $link -and -not $mine
    # Someone waits for this (2.38.121): a read Intune throttles is tried again for a while, not given up after seconds.
    $list = Get-WebOlderDevices @{ name = $a.appName; patient = $true }
    if (-not $list.ok) { return $list }
    # Every device with an older version - none of these is ever taken out. Not one Intune says has the current
    # version installed already (2.38.110) - its inventory just hasn't caught up: taken out, not put in.
    # 2.80.79: nor one with the current version beside an old copy left behind - the group can't help it (Remove the old ones).
    $old = @(@($list.devices) | Where-Object { -not $_.installed -and -not $_.leftover } | ForEach-Object { [string]$_.entraId } | Where-Object { $_ } | Select-Object -Unique)
    $missing = @(@($list.devices) | Where-Object { -not $_.entraId }).Count
    # Only some of them (2.38.99), for a test: -ids, the devices ticked. Those already put in it stay; the group is then
    # "only these" - the nightly run takes out the ones up to date but adds no others - until every device is ticked.
    # Without -ids (the nightly run, Update the group): such a group keeps to its own devices.
    $guid = '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'
    # Devices By device put in before the app's list had them (2.38.120): not taken out as "no longer older" for a few days -
    # the list catches up meanwhile (then they are in it), else the next run took them out before Intune updated them.
    $today = (Get-Date).ToString('yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture)
    $since = (Get-Date).AddDays(-3).ToString('yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture)
    $fresh = @{}
    if ($mine -and $link.fresh) { foreach ($k in @($link.fresh.Keys)) { if ([string]$link.fresh[$k] -ge $since -and $old -notcontains $k) { $fresh[$k] = [string]$link.fresh[$k] } } }
    if ($null -ne $Data.addIds) {
        # One device more (2.38.101, Updates > By device): added to what the group holds, its mode as it is - a group
        # made for it holds only the devices chosen (the nightly run doesn't fill it with all the others).
        $picked = @(@($Data.addIds) | ForEach-Object { [string]$_ } | Where-Object { $_ -match $guid })
        # Intune says it has the current version already (2.38.115): said, not reported as put in the group.
        $done = @(@($list.devices) | Where-Object { ($_.installed -or $_.leftover) -and $_.entraId } | ForEach-Object { [string]$_.entraId })
        # By device names its Intune device too (2.38.120): one the app's list doesn't have yet is looked up in the install
        # status as well - the list lagging is why it is missing.
        if ([string]$Data.deviceId -match $guid -and $picked.Count -eq 1 -and $done -notcontains $picked[0]) {
            $inst = $null; try { $inst = Get-WebInstalledDeviceIds -App $a } catch { }
            if ($inst -and $inst.ContainsKey(([string]$Data.deviceId).ToLowerInvariant())) { $done = @($done) + $picked[0] }
        }
        if ($picked.Count -and -not @($picked | Where-Object { $done -notcontains $_ }).Count) { return @{ ok = $false; upToDate = $true; error = "Intune says this device has $($list.current) installed already - its inventory just hasn't caught up. Nothing to do." } }
        $base = if ($mine -and -not $link.only) { $old } else { @($old | Where-Object { $tracked -contains $_ }) }
        # The device chosen in By device was found older in its own inventory - the app's list of devices with an older
        # version is refreshed apart and can lag behind (2.38.117: the device was refused, "none among the ones chosen").
        # Not one Intune says has the current version installed.
        $own = @($picked | Where-Object { $done -notcontains $_ })
        foreach ($i in $own) { if ($old -notcontains $i) { $fresh[$i] = $today } }
        $want = @(@($base) + @($old | Where-Object { $picked -contains $_ }) + $own | Select-Object -Unique)
        $only = if ($mine) { [bool]$link.only } else { $true }
    }
    elseif ($null -ne $Data.ids) {
        $picked = @(@($Data.ids) | ForEach-Object { [string]$_ } | Where-Object { $_ -match $guid })
        $want = @(@($old) | Where-Object { $picked -contains $_ -or $tracked -contains $_ })
        $only = $want.Count -lt $old.Count
    }
    elseif ($mine -and $link.only) { $want = @(@($old) | Where-Object { $tracked -contains $_ }); $only = $true }
    else { $want = $old; $only = $false }
    # The group as Entra ID has it: is it there (once), and which devices are in it.
    $now = Invoke-WebGraph -Permission 'Group.Read.All' -Action {
        param($Graph)
        $f = [Uri]::EscapeDataString("displayName eq '$($group.Replace("'", "''"))'")
        $gs = @((& $Graph "https://graph.microsoft.com/v1.0/groups?`$filter=$f&`$select=id").value)
        if ($gs.Count -ne 1) { return @{ Count = $gs.Count; Devices = @() } }
        $ids = New-Object System.Collections.Generic.List[string]
        $u = "https://graph.microsoft.com/v1.0/groups/$([string]$gs[0].id)/members/microsoft.graph.device?`$select=id&`$top=999"
        for ($pages = 0; $u -and $pages -lt 20; $pages++) { $page = & $Graph $u; foreach ($m in @($page.value)) { if ($m) { $ids.Add([string]$m.id) } }; $u = [string]$page.'@odata.nextLink' }
        @{ Count = 1; Devices = $ids.ToArray() }
    }.GetNewClosure()
    if (-not $now.ok) { return @{ ok = $false; error = "The group couldn't be looked up in Entra ID: $($now.error)" } }
    if ($now.value.Count -gt 1) { return @{ ok = $false; error = "There are $($now.value.Count) groups named $group in Entra ID - choose another name (which one is meant can't be told)." } }
    if ($now.value.Count -eq 1 -and -not $mine -and -not $Data.confirmExisting) {
        return @{ ok = $false; confirm = $true; error = "$group is a group in Entra ID already ($(@($now.value.Devices).Count) device(s) in it). Use it anyway? The devices with an older version are added; what is in it now stays - only devices added here are ever taken out again." }
    }
    # -stay (2.38.100): devices put in it stay there once up to date - for a group the app is Required for anyway (its
    # standard group): taken out, they would lose every other app of it. Kept from the link when not given.
    # One device added to the app's own group keeps the group's mode (2.38.103) - a page that took it for a shared group made
    # it stay, and nothing came out of it again.
    $stay = if ($mine -and $null -ne $Data.addIds) { [bool]$link.stay } elseif ($null -ne $Data.stay) { [bool]$Data.stay } elseif ($mine) { [bool]$link.stay } else { $false }
    $remove = @()
    if ($list.complete -and -not $stay) { $remove = @(@($now.value.Devices) | Where-Object { $_ -and ($tracked -contains $_ -or $leaving -contains $_) -and $old -notcontains $_ -and -not $fresh.ContainsKey($_) }) }
    # The ones taken out last time are out: forgotten - one put in by hand later is that person's.
    if ($leaving.Count -and $list.complete -and -not $want.Count -and -not $remove.Count) { Set-WebOlderGroupLink -App $a.appName -Group $group -Ids $tracked -Only:([bool]$link.only) -Stay:([bool]$link.stay) -Fresh $fresh }
    if (-not $want.Count -and -not $remove.Count) { return @{ ok = $false; error = $(if ($null -ne $Data.ids -and $old.Count) { "None of the devices chosen can go in $group - tick at least one that is in Entra ID." } elseif ($old.Count) { "No device has an older version of $($a.appName) among the ones chosen for $group - the others aren't added by themselves (tick them on the Updates page)." } else { "No device has an older version of $($a.appName) - nothing to put in $group." }) } }
    if ($Data.assign) {
        $req = @(@($a.requiredFor) | ForEach-Object { [string]$_ })
        if (-not @($req | Where-Object { $_.Trim() -ieq $group }).Count) {
            try { [void](Update-WebCatalogApp -Name $a.appName -Change { param($x) $x.requiredFor = @(@($x.requiredFor) + $group) }.GetNewClosure()) }
            catch { return @{ ok = $false; error = "The group couldn't be added to $($a.appName)'s Required: $($_.Exception.Message)" } }
        }
    }
    # What this put in it: before and now, without what comes out - not the devices that were in it already (2.38.100:
    # those were counted as added here, and taken out once up to date - out of a group they belonged to).
    $members = @($now.value.Devices)
    $keep = @(@($tracked) + @($want | Where-Object { $members -notcontains $_ }) | Where-Object { $_ -and $remove -notcontains $_ } | Select-Object -Unique)
    if (-not $justAdd) { Set-WebOlderGroupLink -App $a.appName -Group $group -Ids $keep -Only:$only -Stay:$stay -Fresh $fresh -Leaving $(if ($list.complete) { $remove } else { @($leaving | Where-Object { $members -contains $_ }) }) }
    # Only the devices not in it yet (2.38.104): one already a member was sent again, and Graph's refusal showed red in the log.
    $r = Start-WebGroupJob @{ mode = 'Save'; name = $group; memberIds = @($want | Where-Object { $members -notcontains $_ }); removeIds = $remove
        description = "Devices with an older version of $($a.appName) than $($list.current) - kept current by Intune App Catalog." }
    if ($r.ok) { $r.added = $want.Count; $r.removed = @($remove).Count; $r.notInEntra = $missing; $r.group = $group; $r.complete = [bool]$list.complete; $r.note = [string]$list.note; $r.only = [bool]$only; $r.left = $old.Count - $want.Count }
    return $r
}

function Global:Find-WebDevices {
    # Updates > By device (2.38.101): Intune's devices, with their user and last sync - every Windows device for the list to
    # choose from (2.38.102, at most 5000), or those whose name starts with -query (at most 20).
    param($Data)
    $q = ([string]$Data.query).Trim()
    # 2.45.5: a user's name or sign-in name finds their devices too (the primary user) - so @ is allowed; quotes still aren't.
    if ($q -and ($q.Length -gt 80 -or $q -notmatch '^[\w.\-@ ]+$')) { return @{ ok = $false; error = 'Search with letters, digits, dots, dashes, @ and spaces only.' } }
    $read = Invoke-WebGraph -Permission 'DeviceManagementManagedDevices.Read.All' -Action {
        param($Graph)
        # 2.80.26: its health too - free space, Windows build, compliance (the list's views and marks).
        $sel = '&$select=id,deviceName,userPrincipalName,userDisplayName,lastSyncDateTime,operatingSystem,osVersion,freeStorageSpaceInBytes,totalStorageSpaceInBytes,complianceState'
        if ($q) {
            $lit = $q.Replace("'", "''")
            $byName = New-Object System.Collections.Generic.List[object]
            if ($q -notmatch '@') {
                $f = [Uri]::EscapeDataString("startswith(deviceName,'$lit')")
                try { foreach ($x in @((& $Graph "https://graph.microsoft.com/beta/deviceManagement/managedDevices?`$filter=$f$sel&`$top=20").value)) { if ($x) { $byName.Add($x) } } }
                catch { if ("$($_.Exception.Message)" -match '^(401|403)\b' -or $q.Length -lt 3) { throw } }
            }
            # The primary user (2.45.5): by sign-in name or display name - each asked on its own, and one Intune doesn't
            # take (not every filter is supported on every tenant) is left out rather than failing the search.
            $byUser = New-Object System.Collections.Generic.List[object]
            if ($q.Length -ge 3 -or $q -match '@') {
                $filters = @("startswith(userPrincipalName,'$lit')", "startswith(userDisplayName,'$lit')")
                if ($q -match '@') { $filters = @("userPrincipalName eq '$lit'") + $filters }
                foreach ($uf in $filters) {
                    try { foreach ($x in @((& $Graph ("https://graph.microsoft.com/beta/deviceManagement/managedDevices?`$filter=" + [Uri]::EscapeDataString($uf) + "$sel&`$top=20")).value)) { if ($x) { $byUser.Add($x) } } }
                    catch { if ("$($_.Exception.Message)" -match '^(401|403)\b') { throw } }
                }
            }
            $seen = @{}; $both = New-Object System.Collections.Generic.List[object]
            foreach ($x in $byName) { if ($x -and [string]$x.id -and -not $seen.ContainsKey([string]$x.id)) { $seen[[string]$x.id] = 1; $both.Add($x) } }
            foreach ($x in $byUser) { if ($x -and [string]$x.id -and -not $seen.ContainsKey([string]$x.id) -and $both.Count -lt 40) { $seen[[string]$x.id] = 1; $both.Add($x) } }
            return $both.ToArray()
        }
        $all = New-Object System.Collections.Generic.List[object]
        $u = "https://graph.microsoft.com/beta/deviceManagement/managedDevices?`$filter=" + [Uri]::EscapeDataString("operatingSystem eq 'Windows'") + "$sel&`$top=999"
        for ($pages = 0; $u -and $pages -lt 6; $pages++) { $page = & $Graph $u; foreach ($x in @($page.value)) { if ($x) { $all.Add($x) } }; $u = [string]$page.'@odata.nextLink' }
        # More than 6 pages (2.38.103): the list says it holds the first ones only.
        @{ Devices = $all.ToArray(); More = [bool]$u }
    }.GetNewClosure()
    if (-not $read.ok) { return $read }
    $more = $false; $found = $read.value
    if ($found -is [hashtable] -and $found.ContainsKey('Devices')) { $more = [bool]$found.More; $found = $found.Devices }
    $list = @(@($found) | Where-Object { $_ -and [string]$_.id } | ForEach-Object {
            $ls = $_.lastSyncDateTime
            $ls = if ($ls -is [datetime]) { $ls.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ', [Globalization.CultureInfo]::InvariantCulture) } else { [string]$ls }
            $t = [datetime]::MinValue; if ([datetime]::TryParse($ls, [ref]$t) -and $t.Year -le 2001) { $ls = '' }
            $free = [double]$(if ($null -ne $_.freeStorageSpaceInBytes) { $_.freeStorageSpaceInBytes } else { 0 }); $total = [double]$(if ($null -ne $_.totalStorageSpaceInBytes) { $_.totalStorageSpaceInBytes } else { 0 })
            [ordered]@{ id = [string]$_.id; name = [string]$_.deviceName; user = [string]$_.userPrincipalName; userName = [string]$_.userDisplayName; lastSync = $ls; os = [string]$_.operatingSystem
                osVersion = [string]$_.osVersion; freeGB = $(if ($total -gt 0) { [Math]::Round($free / 1GB, 1) } else { $null }); totalGB = $(if ($total -gt 0) { [Math]::Round($total / 1GB, 1) } else { $null }); compliance = [string]$_.complianceState } } | Sort-Object { $_.name })
    return @{ ok = $true; devices = $list; truncated = $more }
}

function Global:Read-WebDeviceDetectedApps {
    <#
      2.80.16: one device's apps in Intune's inventory (detectedApps: displayName, version) - the one reader for the
      device page (always anew) and Home's detection hints, kept per device in DeviceInvCache for -MaxAgeMinutes. Called
      inside Invoke-WebGraph with its $Graph; a refusal (no permission) goes on to it, so it is recorded and said.
    #>
    param($Graph, [string]$Id, [switch]$Fresh, [int]$MaxAgeMinutes = 30)
    if (-not $Global:App.DeviceInvCache) { $Global:App.DeviceInvCache = [hashtable]::Synchronized(@{}) }
    $hit = $Global:App.DeviceInvCache[$Id]
    if (-not $Fresh -and $hit -and ((Get-Date) - $hit.At).TotalMinutes -lt $MaxAgeMinutes) { return @($hit.Apps) }
    $list = New-Object System.Collections.Generic.List[object]
    $u = "https://graph.microsoft.com/beta/deviceManagement/managedDevices/$Id/detectedApps?`$select=displayName,version,publisher&`$top=999"
    for ($p = 0; $u -and $p -lt 10; $p++) { $page = & $Graph $u; foreach ($x in @($page.value)) { if ($x) { $list.Add([pscustomobject]@{ displayName = [string]$x.displayName; version = [string]$x.version; publisher = [string]$x.publisher }) } }; $u = [string]$page.'@odata.nextLink' }
    $Global:App.DeviceInvCache[$Id] = @{ At = (Get-Date); Apps = $list.ToArray() }
    return $list.ToArray()
}

function Global:Get-WebDeviceApps {
    <#
      Updates > By device (2.38.101): one device's catalog apps from Intune's inventory of apps on it - those with an
      older version than the catalog's (each with the group its devices go in, and the groups it is Required for), and
      those up to date. Matched by the name on devices, as the devices with an older version (Test-InventoryVersionOlder).
    #>
    param($Data)
    $id = [string]$Data.id
    if ($id -notmatch '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$') { return @{ ok = $false; error = 'Choose a device.' } }
    $read = Invoke-WebGraph -Permission 'DeviceManagementManagedDevices.Read.All' -Action {
        param($Graph)
        $d = & $Graph "https://graph.microsoft.com/beta/deviceManagement/managedDevices/$id`?`$select=id,deviceName,userPrincipalName,lastSyncDateTime,azureADDeviceId,operatingSystem,osVersion,freeStorageSpaceInBytes,totalStorageSpaceInBytes"
        # Read anew - and kept for Home's hints (2.80.16: one reader, Read-WebDeviceDetectedApps).
        $apps = @(Read-WebDeviceDetectedApps -Graph $Graph -Id $id -Fresh)
        $entra = ''
        $dev = ([string]$d.azureADDeviceId).Trim()
        if ($dev -match '^[0-9a-fA-F-]{36}$' -and $dev -ne '00000000-0000-0000-0000-000000000000') {
            try { $hit = @((& $Graph ("https://graph.microsoft.com/v1.0/devices?`$filter=" + [Uri]::EscapeDataString("deviceId eq '$dev'") + '&$select=id')).value) | Select-Object -First 1; if ($hit) { $entra = [string]$hit.id } } catch { }
        }
        # Its groups (2.39.0, the Devices page): which catalog apps it should get through them. Not read: left out, said.
        $groups = $null
        if ($entra) {
            try {
                $gl = New-Object System.Collections.Generic.List[string]
                $gu = "https://graph.microsoft.com/v1.0/devices/$entra/transitiveMemberOf?`$select=id,displayName&`$top=999"
                for ($pages = 0; $gu -and $pages -lt 5; $pages++) { $gp = & $Graph $gu; foreach ($g in @($gp.value)) { if ($g -and [string]$g.displayName -and ([string]$g.'@odata.type' -in '', '#microsoft.graph.group')) { $gl.Add([string]$g.displayName) } }; $gu = [string]$gp.'@odata.nextLink' }
                $groups = $gl.ToArray()
            }
            catch { $groups = $null }
        }
        @{ Device = $d; Apps = $apps; Entra = $entra; Groups = $groups }
    }.GetNewClosure()
    if (-not $read.ok) { return $read }
    $d = $read.value.Device
    $ls = $d.lastSyncDateTime
    $ls = if ($ls -is [datetime]) { $ls.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ', [Globalization.CultureInfo]::InvariantCulture) } else { [string]$ls }
    $t = [datetime]::MinValue; if ([datetime]::TryParse($ls, [ref]$t) -and $t.Year -le 2001) { $ls = '' }
    $links = Get-WebOlderGroupLinks
    $older = New-Object System.Collections.Generic.List[object]; $current = New-Object System.Collections.Generic.List[object]
    foreach ($a in @((Read-WebCatalogRecords).Apps | Where-Object { -not $_.office } | Sort-Object { [string]$_.appName })) {
        # The version it should have as on Updates and the app's page (sweep 2.48.1): Get-WebAppReference.
        $cur = [string](Get-WebAppReference $a).Version
        if (-not $cur) { continue }
        $same = Get-InstalledNamePattern $(if ($a.detectedName) { [string]$a.detectedName } else { [string]$a.appName })
        $found = @(@($read.value.Apps) | Where-Object { [string]$_.displayName -match $same -and ([string]$_.version).Trim() })
        if (-not $found.Count) { continue }
        $vers = @($found | ForEach-Object { ([string]$_.version).Trim() } | Select-Object -Unique)
        $old = @($vers | Where-Object { Test-InventoryVersionOlder $_ $cur })
        $link = $links[[string]$a.appName]
        # Only what a group can update (sweep 2.48.1) goes in Bring up to date; the others are shown as older, without it.
        if ($old.Count -and -not (Test-WebOlderCanUpdate $a)) { $current.Add([ordered]@{ app = [string]$a.appName; version = ($old -join ', '); current = $cur; old = $true; why = "its detection doesn't compare the version - a group wouldn't update it" }) }
        elseif ($old.Count) {
            $older.Add([ordered]@{ app = [string]$a.appName; version = ($old -join ', '); current = $cur; deployed = [bool]$a.appId
                group = $(if ($link) { [string]$link.group } else { Get-WebOlderGroupSuggestion $a.appName }); suggestion = (Get-WebOlderGroupSuggestion $a.appName)
                linked = [bool]$link; only = [bool]($link -and $link.only); stay = [bool]($link -and $link.stay)
                requiredFor = @(@($a.requiredFor) | ForEach-Object { ([string]$_).Trim() } | Where-Object { $_ }) })
        }
        else { $current.Add([ordered]@{ app = [string]$a.appName; version = ($vers -join ', '); current = $cur }) }
    }
    # What its groups give it (2.39.0): each catalog app assigned to one of them - by role, and what the inventory finds.
    $groups = $read.value.Groups
    $assigned = New-Object System.Collections.Generic.List[object]
    if ($null -ne $groups) {
        $mine = @{}; foreach ($g in @($groups)) { $mine[$g.ToLowerInvariant()] = $g }
        foreach ($a in @((Read-WebCatalogRecords).Apps | Sort-Object { [string]$_.appName })) {
            foreach ($role in @(@('requiredFor', 'Required'), @('availableFor', 'Available'), @('uninstallFor', 'Uninstall'), @('excludeFor', 'Excluded'))) {
                # [All devices] / [All users] reach every device (a user's: every device someone signs in to).
                $via = @(@($a.($role[0])) | Where-Object { $_ -and ($mine.ContainsKey(([string]$_).Trim().ToLowerInvariant()) -or ([string]$_).Trim() -match '^\[All (devices|users)\]$') } | ForEach-Object { ([string]$_).Trim() })
                if (-not $via.Count) { continue }
                $same = Get-InstalledNamePattern $(if ($a.detectedName) { [string]$a.detectedName } else { [string]$a.appName })
                $seen = @(@($read.value.Apps) | Where-Object { [string]$_.displayName -match $same -and ([string]$_.version).Trim() } | ForEach-Object { ([string]$_.version).Trim() } | Select-Object -Unique)
                $assigned.Add([ordered]@{ app = [string]$a.appName; role = $role[1]; via = $via; found = ($seen -join ', '); current = [string](Get-WebAppReference $a).Version; inIntune = [bool]$a.appId })   # the reference as Updates has it (sweep 2.79.0)
            }
        }
    }
    # Everything Intune's inventory lists on it (2.80.26) - the catalog app it is, when one matches by its name on devices.
    $pats = @((Read-WebCatalogRecords).Apps | Where-Object { -not $_.office } | ForEach-Object { @{ Name = [string]$_.appName; Pat = (Get-InstalledNamePattern $(if ($_.detectedName) { [string]$_.detectedName } else { [string]$_.appName })) } })
    $seenSw = @{}
    $software = @(@($read.value.Apps) | Where-Object { ([string]$_.displayName).Trim() } | Sort-Object { [string]$_.displayName }, { [string]$_.version } | ForEach-Object {
            $k = ([string]$_.displayName).Trim().ToLowerInvariant() + '|' + ([string]$_.version).Trim()
            if ($seenSw.ContainsKey($k)) { return }; $seenSw[$k] = $true
            $dn = ([string]$_.displayName).Trim()
            $cat = @($pats | Where-Object { $dn -match $_.Pat } | Select-Object -First 1)
            [ordered]@{ name = $dn; version = ([string]$_.version).Trim(); publisher = ([string]$_.publisher).Trim(); app = $(if ($cat.Count) { [string]$cat[0].Name } else { '' })
                # 2.80.35: Windows' own packages (frameworks, AI workloads, language packs) - left out on the page until shown.
                windows = [bool]$(if ($cat.Count) { $false } else { Test-WindowsOwnPackage -Name $dn -Publisher ([string]$_.publisher) }) } })
    return @{ ok = $true; device = [ordered]@{ id = [string]$d.id; name = [string]$d.deviceName; user = [string]$d.userPrincipalName; lastSync = $ls; os = [string]$d.operatingSystem; osVersion = [string]$d.osVersion; entraId = [string]$read.value.Entra
            freeGB = $(if ([double]$d.totalStorageSpaceInBytes -gt 0) { [Math]::Round([double]$d.freeStorageSpaceInBytes / 1GB, 1) } else { $null }); totalGB = $(if ([double]$d.totalStorageSpaceInBytes -gt 0) { [Math]::Round([double]$d.totalStorageSpaceInBytes / 1GB, 1) } else { $null }) }
        software = $software
        older = $older.ToArray(); current = $current.ToArray(); groups = $(if ($null -ne $groups) { @($groups | Sort-Object) } else { $null }); groupsRead = ($null -ne $groups); assigned = $assigned.ToArray() }
}

function Global:Remove-WebOlderGroup {
    <#
      When every device is up to date (2.38.100): the app's group for devices with an older version is taken off the app
      (its Required groups in the catalog) and forgotten here - the page then sends the app's groups and deletes the
      group in Entra ID. Only when no device has an older version (the inventory read completely) and the group is empty:
      a member left in it (one added by hand) is never deleted with it.
    #>
    param($Data)
    $a = @((Read-WebCatalogRecords).Apps | Where-Object { $_.appName -eq [string]$Data.name }) | Select-Object -First 1
    if (-not $a) { return @{ ok = $false; error = 'Not in the catalog.' } }
    $link = (Get-WebOlderGroupLinks)[[string]$a.appName]
    if (-not $link) { return @{ ok = $false; error = "$($a.appName) has no group for devices with an older version." } }
    $group = [string]$link.group
    # A group the devices belong in (stay - one the app was Required for before), or one another app uses (2.38.103): only
    # no longer kept current here - it stays on the app and in Entra ID, deleting it would break the other assignments.
    $others = @((Read-WebCatalogRecords).Apps | Where-Object { $_.appName -ne $a.appName -and @(@($_.requiredFor) + @($_.availableFor) + @($_.uninstallFor) | Where-Object { ([string]$_).Trim() -ieq $group }).Count } | ForEach-Object { [string]$_.appName })
    if ($link.stay -or $others.Count) {
        Set-WebOlderGroupLink -App $a.appName -Group ''
        $why = if ($others.Count) { "$($others.Count) other app(s) use it ($(($others | Select-Object -First 3) -join ', '))" } else { 'the devices belong in it' }
        Write-Log "[OK] $($a.appName): $group is no longer kept current for it - it stays, $why."
        return @{ ok = $true; app = [string]$a.appName; group = $group; inEntra = $false; deployed = $false; kept = $why }
    }
    $list = Get-WebOlderDevices @{ name = $a.appName }
    if (-not $list.ok) { return $list }
    if (-not $list.complete) { return @{ ok = $false; error = "Intune's inventory couldn't be read completely just now - try again later." } }
    if (@($list.devices).Count) { return @{ ok = $false; error = "$(@($list.devices).Count) device(s) still report an older version - the group is still needed." } }
    $now = Invoke-WebGraph -Permission 'Group.Read.All' -Action {
        param($Graph)
        $f = [Uri]::EscapeDataString("displayName eq '$($group.Replace("'", "''"))'")
        $gs = @((& $Graph "https://graph.microsoft.com/v1.0/groups?`$filter=$f&`$select=id").value)
        if ($gs.Count -ne 1) { return @{ Count = $gs.Count; Members = 0 } }
        $m = & $Graph "https://graph.microsoft.com/v1.0/groups/$([string]$gs[0].id)/members?`$select=id&`$top=1"
        @{ Count = 1; Members = @($m.value).Count }
    }.GetNewClosure()
    if (-not $now.ok) { return @{ ok = $false; error = "The group couldn't be looked up in Entra ID: $($now.error)" } }
    if ($now.value.Count -gt 1) { return @{ ok = $false; error = "There are $($now.value.Count) groups named $group in Entra ID - delete the right one by hand (Groups)." } }
    if ($now.value.Members) { return @{ ok = $false; error = "$group isn't empty - a member added by hand is in it. Take it out first (Groups), or keep the group." } }
    $req = @(@($a.requiredFor) | ForEach-Object { [string]$_ })
    if (@($req | Where-Object { $_.Trim() -ieq $group }).Count) {
        try { [void](Update-WebCatalogApp -Name $a.appName -Change { param($x) $x.requiredFor = @(@($x.requiredFor) | Where-Object { ([string]$_).Trim() -ine $group }) }.GetNewClosure()) }
        catch { return @{ ok = $false; error = "The group couldn't be taken off $($a.appName): $($_.Exception.Message)" } }
    }
    Set-WebOlderGroupLink -App $a.appName -Group ''
    Write-Log "[OK] $($a.appName): every device is up to date - $group taken off it and no longer kept current."
    return @{ ok = $true; app = [string]$a.appName; group = $group; inEntra = ($now.value.Count -eq 1); deployed = [bool]$a.appId }
}

function Global:Update-WebOlderGroups {
    # The nightly run: every app's group brought up to date. @(@{ app; outcome; text }). -Auto: apps without one get one.
    param([switch]$Auto)
    $out = New-Object System.Collections.Generic.List[object]
    $links = Get-WebOlderGroupLinks
    foreach ($app in @($links.Keys | Sort-Object)) {
        $g = [string]$links[$app].group
        $a = @((Read-WebCatalogRecords).Apps | Where-Object { $_.appName -eq $app }) | Select-Object -First 1
        if (-not $a) { Set-WebOlderGroupLink -App $app -Group ''; $out.Add(@{ app = $app; outcome = 'failed'; text = "Not in the catalog any more - $g is no longer kept current (the group itself stays in Entra ID)." }); continue }
        if ($a.retiringSince) { continue }   # 2.80.86: its groups uninstall it now - nothing is put in them
        # A few seconds between apps, and Intune's throttling (429) waited out once (2.38.116): the inventory reads of
        # one app after the other ran into it, and the group stayed as it was.
        Start-Sleep -Seconds 3
        # Intune's own passing errors too (2.79.2: "InternalServerError" for VLC's group one night): waited out once, then
        # left for the next run - not a failure of the nightly run.
        $throttled = { param($t) [string]$t -match '429|TooManyRequests|Too many re(tries|quests)|InternalServerError|Internal Server Error|ServiceUnavailable|Service Unavailable|BadGateway|Bad Gateway|GatewayTimeout|Gateway Timeout' }
        $started = Start-WebOlderGroup @{ name = $app; group = $g }
        if (-not $started.ok -and (& $throttled $started.error)) { Start-Sleep -Seconds 45; $started = Start-WebOlderGroup @{ name = $app; group = $g } }
        if (-not $started.ok -and (& $throttled $started.error)) { $out.Add(@{ app = $app; outcome = 'throttled'; text = "$($g): Intune asked to slow down (too many requests) - left as it is; the next run tries again." }); continue }
        if (-not $started.ok) {
            if ([string]$started.error -like '*among the ones chosen*') { $out.Add(@{ app = $app; outcome = 'current'; text = "$($g): the devices chosen for it are up to date - others with an older version are added only when ticked on the Updates page." }) }
            elseif ($started.noVersionDetection) { $out.Add(@{ app = $app; outcome = 'failed'; text = "$($g): not kept current - $($started.error)" }) }
            elseif ([string]$started.error -like 'No device has an older version*') { $out.Add(@{ app = $app; outcome = 'current'; text = "$($g): no device has an older version." }) }
            else { $out.Add(@{ app = $app; outcome = 'failed'; text = "$g couldn't be updated: $($started.error)" }) }
            continue
        }
        $done = Wait-WebStepJob $started
        if (-not $done.ok -and (& $throttled $done.error)) {
            Start-Sleep -Seconds 45
            $again = Start-WebOlderGroup @{ name = $app; group = $g }
            if ($again.ok) { $started = $again; $done = Wait-WebStepJob $again }
            if (-not $done.ok -and (& $throttled $done.error)) { $out.Add(@{ app = $app; outcome = 'throttled'; text = "$($g): Intune had a passing problem ($($done.error)) - left as it is; the next run tries again." }); continue }
        }
        if (-not $done.ok) { $out.Add(@{ app = $app; outcome = 'failed'; text = "$g couldn't be updated: $($done.error)" }); continue }
        $text = "$($g): $($started.added) device(s) with an older version in it$(if ($started.removed) { ", $($started.removed) up to date taken out" })$(if ($started.only -and $started.left) { "; $($started.left) other(s) with an older version not added - only the devices chosen go in it" })$(if (-not $started.complete) { " - nothing taken out this time: $($started.note)" })."
        $out.Add(@{ app = $app; outcome = 'groups'; text = $text })
    }
    # Every app its update group (2.38.123, Settings > Releases): the managed apps that have none yet get one - made,
    # Required for the app, every device with an older version in it. Their groups are sent together at the end (one
    # send per app made Intune notify the devices again and again - 2.38.107).
    if ($Auto) {
        $toSend = New-Object System.Collections.Generic.List[string]
        $linked = Get-WebOlderGroupLinks
        # Not a dependency (2.40.1): it is updated in place, never through a group of its own.
        $allApps = @((Read-WebCatalogRecords).Apps)
        $isDep = @{}; foreach ($x in $allApps) { if ($x.metadata) { foreach ($dn in @($x.metadata.dependencies)) { if ($dn) { $isDep[([string]$dn).ToLowerInvariant()] = $true } } } }
        $cands = @($allApps | Where-Object { $_.managedUpdates -and $_.appId -and $_.metadata -and [string]$_.metadata.appVersion -and -not $_.retiringSince -and -not $linked.ContainsKey([string]$_.appName) -and -not $isDep.ContainsKey(([string]$_.appName).ToLowerInvariant()) } | Sort-Object appName)
        foreach ($a in $cands) {
            $app = [string]$a.appName; $g = Get-WebOlderGroupSuggestion $app
            Start-Sleep -Seconds 3
            $had = @(@($a.requiredFor) | Where-Object { ([string]$_).Trim() -ieq $g }).Count -gt 0
            $started = Start-WebOlderGroup @{ name = $app; group = $g; assign = $true }
            if (-not $started.ok -and [string]$started.error -match '429|TooManyRequests|Too many retries|too many requests') { Start-Sleep -Seconds 45; $started = Start-WebOlderGroup @{ name = $app; group = $g; assign = $true } }
            if (-not $started.ok) {
                if ([string]$started.error -like 'No device has an older version*') { continue }
                if ($started.confirm) { $out.Add(@{ app = $app; outcome = 'skipped'; text = "$g is a group in Entra ID already, not made for this app - not used by itself. Put in group on the Updates page uses it once you say so." }); continue }
                if ($started.throttled -or [string]$started.error -match 'too many requests') { $out.Add(@{ app = $app; outcome = 'throttled'; text = "$($g): Intune asked to slow down (too many requests) - the next run tries again." }); continue }
                $out.Add(@{ app = $app; outcome = 'failed'; text = "$g couldn't be made: $($started.error)" }); continue
            }
            $done = Wait-WebStepJob $started
            if (-not $done.ok) { $out.Add(@{ app = $app; outcome = 'failed'; text = "$g couldn't be made: $($done.error)" }); continue }
            if (-not $had) { $toSend.Add($app) }
            $out.Add(@{ app = $app; outcome = 'groups'; text = "$($g): made, $($started.added) device(s) with an older version in it$(if (-not $had) { ' - Required for the app' })." })
        }
        if ($toSend.Count) {
            # Never creates the apps' other groups unattended (2.80.86, as the drift fix since 2.38.32): a mistyped name made an
            # empty group. One missing stops the send there - then each app on its own, so it holds up only its own app.
            $send = { param($names) $push = Start-WebPushGroups @{ names = @($names); mode = 'Apply'; createMissing = $false }; if ($push.ok) { Wait-WebStepJob $push } else { $push } }
            $pd = & $send $toSend.ToArray()
            if (-not $pd.ok) { foreach ($app in $toSend) { if ($toSend.Count -gt 1) { $pd = & $send @($app); if ($pd.ok) { continue } }; $out.Add(@{ app = $app; outcome = 'failed'; text = "Its update group is in its Required groups, but sending the groups failed: $($pd.error) - Send groups from the app." }) } }
        }
    }
    return $out.ToArray()
}

function Global:Get-WebGroupReach {
    <#
      2.67.0: the catalog's groups (Required, Available, Uninstall) - which aren't in Entra ID and which have no members,
      so the Apps list can say an app reaches nobody. Read with $batch (20 groups a request), kept 10 minutes unless
      -Data.fresh. @{ ok; checked; missing; empty; at }.
    #>
    param($Data)
    if (-not (Test-GraphCredentialsConfigured -Quiet)) { return @{ ok = $true; checked = $false; missing = @(); empty = @() } }
    $apps = @((Read-WebCatalogRecords).Apps)
    $names = @($apps | ForEach-Object { @($_.requiredFor) + @($_.availableFor) + @($_.uninstallFor) } | ForEach-Object { ([string]$_).Trim() } | Where-Object { $_ -and -not (Get-AllTargetInfo $_) } | Sort-Object -Unique)
    $key = (($names | ForEach-Object { $_.ToLowerInvariant() }) -join "`n")
    $c = $Global:App.GroupReachCache
    if ($c -and -not ($Data -and $Data.fresh) -and $c.Key -eq $key -and $c.Tenant -eq [string]$Global:App.GraphTenantId -and ((Get-Date) - $c.At).TotalMinutes -lt 10) { return $c.Value }
    if (-not $names.Count) { return @{ ok = $true; checked = $true; missing = @(); empty = @(); at = (Get-Date).ToString('o') } }
    $read = Invoke-WebGraph -Permission 'Group.Read.All' -Action {
        param($Graph)
        $ids = @{}
        # Two groups by one name (sweep 2.72.0): not judged - Entra ID allows it, and which one an assignment means isn't known.
        $dup = @{}
        foreach ($uri in @(Get-GroupLookupUris -Names $names)) { foreach ($g in @((& $Graph $uri).value)) { $k = ([string]$g.displayName).ToLowerInvariant(); if ($ids.ContainsKey($k)) { $dup[$k] = $true }; $ids[$k] = [string]$g.id } }
        foreach ($k in @($dup.Keys)) { $ids.Remove($k); $ids[$k + '#dup'] = '' }
        $empty = New-Object System.Collections.Generic.List[string]
        $found = @($names | Where-Object { $ids.ContainsKey($_.ToLowerInvariant()) })
        for ($i = 0; $i -lt $found.Count; $i += 20) {
            $chunk = @($found[$i..([Math]::Min($i + 20, $found.Count) - 1)]); $k = 0
            $body = @{ requests = @($chunk | ForEach-Object { $k++; @{ id = "$k"; method = 'GET'; url = "/groups/$($ids[$_.ToLowerInvariant()])/members?`$select=id&`$top=1" } }) }
            $res = & $Graph 'https://graph.microsoft.com/v1.0/$batch' 'POST' $body
            foreach ($x in @($res.responses)) {
                $n = $chunk[[int]$x.id - 1]
                # Only an answer that says so counts as empty - one that failed isn't a finding.
                if ([int]$x.status -eq 200 -and -not @($x.body.value).Count) { $empty.Add($n) }
            }
        }
        @{ Missing = @($names | Where-Object { -not $ids.ContainsKey($_.ToLowerInvariant()) -and -not $ids.ContainsKey($_.ToLowerInvariant() + '#dup') }); Empty = $empty.ToArray()
            Duplicates = @($names | Where-Object { $ids.ContainsKey($_.ToLowerInvariant() + '#dup') }) }
    }.GetNewClosure()
    if (-not $read.ok) { return @{ ok = $true; checked = $false; missing = @(); empty = @(); note = [string]$read.error } }
    $v = @{ ok = $true; checked = $true; missing = @($read.value.Missing); empty = @($read.value.Empty); duplicates = @($read.value.Duplicates); at = (Get-Date).ToString('o') }
    $Global:App.GroupReachCache = @{ Key = $key; Tenant = [string]$Global:App.GraphTenantId; At = (Get-Date); Value = $v }
    return $v
}

function Global:Get-WebUserApps {
    <#
      2.67.0: what one user gets - the catalog apps assigned to their groups (direct or nested) or to [All users], by
      role, and their devices in Intune (each opens on the Devices page). -Data.q: a sign-in name, or the start of a
      display name (several matches: the list to choose from). @{ ok; users | user, groups, assigned, devices }.
    #>
    param($Data)
    $q = ([string]$Data.q).Trim()
    if ($q.Length -lt 2 -or $q.Length -gt 120) { return @{ ok = $false; error = 'Type a sign-in name, or at least two letters of a name.' } }
    if (-not (Test-GraphCredentialsConfigured -Quiet)) { return @{ ok = $false; error = 'Set up the connection to Intune first.' } }
    $read = Invoke-WebGraph -Permission 'User.Read.All' -Action {
        param($Graph)
        $e = $q.Replace("'", "''")
        $sel = '&$select=id,displayName,userPrincipalName,mail&$top=10'
        $hits = @((& $Graph ("https://graph.microsoft.com/v1.0/users?`$filter=" + [Uri]::EscapeDataString("userPrincipalName eq '$e' or mail eq '$e'") + $sel)).value)
        if (-not $hits.Count) { $hits = @((& $Graph ("https://graph.microsoft.com/v1.0/users?`$filter=" + [Uri]::EscapeDataString("startswith(displayName,'$e') or startswith(userPrincipalName,'$e')") + $sel)).value) }
        if ($hits.Count -ne 1) { return @{ Users = @($hits | ForEach-Object { [ordered]@{ name = [string]$_.displayName; upn = [string]$_.userPrincipalName } }) } }
        $u = $hits[0]
        $gl = New-Object System.Collections.Generic.List[string]
        $gu = "https://graph.microsoft.com/v1.0/users/$($u.id)/transitiveMemberOf?`$select=id,displayName&`$top=999"
        for ($p = 0; $gu -and $p -lt 5; $p++) { $gp = & $Graph $gu; foreach ($g in @($gp.value)) { if ($g -and [string]$g.displayName -and ([string]$g.'@odata.type' -in '', '#microsoft.graph.group')) { $gl.Add([string]$g.displayName) } }; $gu = [string]$gp.'@odata.nextLink' }
        $devs = @()
        try { $devs = @((& $Graph "https://graph.microsoft.com/v1.0/users/$($u.id)/managedDevices?`$select=id,deviceName,operatingSystem,lastSyncDateTime").value) } catch { $devs = $null }
        @{ User = $u; Groups = $gl.ToArray(); Devices = $devs }
    }.GetNewClosure()
    if (-not $read.ok) { return $read }
    $v = $read.value
    # An empty list is an answer too (sweep 2.72.0: it was read as "one user", a nameless one).
    if ($v.ContainsKey('Users')) { if (-not @($v.Users).Count) { return @{ ok = $false; error = "No user found for '$q'." } }; return @{ ok = $true; users = @($v.Users) } }
    $mine = @{}; foreach ($g in @($v.Groups)) { $mine[$g.ToLowerInvariant()] = $g }
    $assigned = New-Object System.Collections.Generic.List[object]
    foreach ($a in @((Read-WebCatalogRecords).Apps | Sort-Object { [string]$_.appName })) {
        $out = @(@($a.excludeFor) | Where-Object { $_ -and $mine.ContainsKey(([string]$_).Trim().ToLowerInvariant()) } | ForEach-Object { ([string]$_).Trim() })
        foreach ($role in @(@('requiredFor', 'Required'), @('availableFor', 'Available'), @('uninstallFor', 'Uninstall'))) {
            # [All users] reaches every user; [All devices] the devices, not a user - said on the device's page.
            $via = @(@($a.($role[0])) | Where-Object { $_ -and ($mine.ContainsKey(([string]$_).Trim().ToLowerInvariant()) -or ([string]$_).Trim() -ieq '[All users]') } | ForEach-Object { ([string]$_).Trim() })
            if (-not $via.Count) { continue }
            $assigned.Add([ordered]@{ app = [string]$a.appName; role = $role[1]; via = $via; excludedBy = $out; inIntune = [bool]$a.appId })
        }
    }
    $devices = if ($null -eq $v.Devices) { $null } else { @(@($v.Devices) | Sort-Object { [string]$_.deviceName } | ForEach-Object {
                $ls = $_.lastSyncDateTime; $ls = if ($ls -is [datetime]) { $ls.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ', [Globalization.CultureInfo]::InvariantCulture) } else { [string]$ls }
                [ordered]@{ id = [string]$_.id; name = [string]$_.deviceName; os = [string]$_.operatingSystem; lastSync = $ls } }) }
    return @{ ok = $true; user = [ordered]@{ name = [string]$v.User.displayName; upn = [string]$v.User.userPrincipalName }; groups = @($v.Groups | Sort-Object); assigned = $assigned.ToArray(); devices = $devices; devicesRead = ($null -ne $devices) }
}

function Global:Add-WebDeviceWatch {
    <#
      2.80.4: what the Sync buttons (and 2.80.5 Get error summary) asked for, watched until it happens - a notification once
      the devices checked in (or the summary is there), also when nobody has the page open (Watch-WebDevices, every 2 minutes
      from the server's loop). -Devices: Intune device ID -> name ('' when not known yet). 2.80.13: kept in
      data\device-watches.json too, so a restart (an update) takes them up again; one the nightly run asks for (a ring's
      sync, another process) goes to data\watch-in\ and the server takes it over.
    #>
    param([ValidateSet('sync', 'summary', 'retry')][string]$Kind, [hashtable]$Devices, [string]$Label)
    if (-not $Devices -or -not $Devices.Count) { return }
    if (-not $Global:App.DeviceWatches) { $Global:App.DeviceWatches = [hashtable]::Synchronized(@{}) }
    $now = [DateTime]::UtcNow
    $key = "$Kind|$Label|$((@($Devices.Keys) | Sort-Object) -join ',')"
    $x = [pscustomobject]@{ Kind = $Kind; Devices = $Devices; Label = $Label; Since = $now
        Until = $now.AddHours($(if ($Kind -in 'summary', 'retry') { 24 } else { 2 })); Done = @{} }
    # What was watched before a restart first (sweep 2.80.13) - saved alone, this one would have overwritten them.
    if ($Global:App.ServerLoop) { if (-not $Global:App.DeviceWatchesLoaded) { Import-WebDeviceWatches }; $Global:App.DeviceWatches[$key] = $x; Save-WebDeviceWatches }
    else {
        # Another process (the nightly run): handed to the server, which watches.
        try {
            $dir = Join-Path $Global:App.RootPath 'data\watch-in'
            [void](New-Item -ItemType Directory -Path $dir -Force)
            # Written whole, then named .json (sweep 2.80.13): the server never reads half a file.
            $n = [guid]::NewGuid().ToString('N'); $tmp = Join-Path $dir "$n.tmp"
            [System.IO.File]::WriteAllText($tmp, (ConvertTo-Json -InputObject @(ConvertTo-WebWatchRecord $key $x) -Depth 6))
            Move-Item -LiteralPath $tmp -Destination (Join-Path $dir "$n.json") -Force
        }
        catch { $null = $_ }
    }
}

function Global:ConvertTo-WebWatchRecord {
    param([string]$Key, $X)
    $dev = [ordered]@{}; foreach ($k in @($X.Devices.Keys)) { $dev[[string]$k] = [string]$X.Devices[$k] }
    $done = [ordered]@{}; foreach ($k in @($X.Done.Keys)) { $done[[string]$k] = $true }
    return [ordered]@{ key = $Key; kind = [string]$X.Kind; label = [string]$X.Label; since = $X.Since.ToString('o'); until = $X.Until.ToString('o'); devices = $dev; done = $done }
}

function Global:ConvertFrom-WebWatchRecord {
    param($R)
    $dev = @{}; if ($R.devices) { foreach ($p in $R.devices.PSObject.Properties) { $dev[$p.Name] = [string]$p.Value } }
    $done = @{}; if ($R.done) { foreach ($p in $R.done.PSObject.Properties) { $done[$p.Name] = $true } }
    return [pscustomobject]@{ Kind = [string]$R.kind; Devices = $dev; Label = [string]$R.label; Since = (ConvertTo-WebUtcTime $R.since); Until = (ConvertTo-WebUtcTime $R.until); Done = $done }
}

function Global:Save-WebDeviceWatches {
    # 2.80.13: what is watched, kept for a restart - data\device-watches.json (the server alone writes it).
    $w = $Global:App.DeviceWatches
    $keys = @(); if ($w) { [System.Threading.Monitor]::Enter($w.SyncRoot); try { $keys = @($w.Keys) } finally { [System.Threading.Monitor]::Exit($w.SyncRoot) } }
    $recs = @(foreach ($k in $keys) { if ($w[$k]) { ConvertTo-WebWatchRecord $k $w[$k] } })
    try { [System.IO.File]::WriteAllText((Join-Path $Global:App.RootPath 'data\device-watches.json'), (ConvertTo-Json -InputObject $recs -Depth 6)) } catch { $null = $_ }
}

function Global:Import-WebDeviceWatches {
    <#
      2.80.13: the server's loop, before each look: once after a start what was watched before (device-watches.json)
      and the error summaries still waited for (log-summaries.json); each time what another process handed over
      (data\watch-in\*.json, taken and deleted). Cheap - files only, no Graph.
    #>
    if (-not $Global:App.DeviceWatches) { $Global:App.DeviceWatches = [hashtable]::Synchronized(@{}) }
    $w = $Global:App.DeviceWatches; $changed = $false
    if (-not $Global:App.DeviceWatchesLoaded) {
        $Global:App.DeviceWatchesLoaded = $true
        try {
            $f = Join-Path $Global:App.RootPath 'data\device-watches.json'
            if (Test-Path -LiteralPath $f) { foreach ($r in @(Get-Content -LiteralPath $f -Raw -Encoding UTF8 | ConvertFrom-Json)) { if ($r -and $r.key -and -not $w.ContainsKey([string]$r.key)) { $w[[string]$r.key] = ConvertFrom-WebWatchRecord $r } } }
        }
        catch { $null = $_ }
        try {
            $all = Read-WebLogSummaries
            foreach ($id in @($all.Keys)) {
                $s = $all[$id]
                if ([string]$s.state -eq 'pending' -and -not @($w.Keys | Where-Object { $_ -like "summary|*$id*" }).Count) {
                    $at = ConvertTo-WebUtcTime $s.at
                    $w["summary||$id"] = [pscustomobject]@{ Kind = 'summary'; Devices = @{ $id = [string]$s.name }; Label = ''; Since = $(if ($at) { $at } else { [DateTime]::UtcNow }); Until = $(if ($at) { $at.AddHours(24) } else { [DateTime]::UtcNow.AddHours(24) }); Done = @{} }
                    $changed = $true
                }
            }
        }
        catch { $null = $_ }
        # Retry now still waited for (2.80.74) - watched again, so its script and group are removed.
        try {
            $rs = Read-WebRetries
            foreach ($rk in @($rs.Keys)) {
                $r = $rs[$rk]; $dev, $aid = $rk -split '\|', 2
                if ([string]$r.state -eq 'pending' -and -not $w.ContainsKey("retry|$aid|$dev")) {
                    $at = ConvertTo-WebUtcTime $r.at
                    $w["retry|$aid|$dev"] = [pscustomobject]@{ Kind = 'retry'; Devices = @{ $dev = [string]$r.name }; Label = $aid; Since = $(if ($at) { $at } else { [DateTime]::UtcNow }); Until = $(if ($at) { $at.AddHours(24) } else { [DateTime]::UtcNow.AddHours(24) }); Done = @{} }
                    $changed = $true
                }
            }
        }
        catch { $null = $_ }
    }
    $dir = Join-Path $Global:App.RootPath 'data\watch-in'
    foreach ($f in @(Get-ChildItem -LiteralPath $dir -Filter '*.json' -File -ErrorAction SilentlyContinue)) {
        # Deleted once read - or when it can't be read after 5 minutes (a broken file would come back for ever).
        $read = $false
        try { foreach ($r in @(Get-Content -LiteralPath $f.FullName -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop)) { if ($r -and $r.key) { $w[[string]$r.key] = ConvertFrom-WebWatchRecord $r; $changed = $true } }; $read = $true } catch { $null = $_ }
        if ($read -or $f.LastWriteTime -lt (Get-Date).AddMinutes(-5)) { Remove-Item -LiteralPath $f.FullName -Force -ErrorAction SilentlyContinue }
    }
    if ($changed) { Save-WebDeviceWatches }
}

function Global:ConvertTo-WebUtcTime {
    # A Graph time (ISO text or [datetime]) as UTC, or $null.
    param($Value)
    if ($Value -is [datetime]) { return $Value.ToUniversalTime() }
    $t = [DateTimeOffset]::MinValue
    if ([DateTimeOffset]::TryParse([string]$Value, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::AssumeUniversal, [ref]$t)) { return $t.UtcDateTime }
    return $null
}

function Global:Watch-WebDevices {
    <#
      2.80.4: one look at what Add-WebDeviceWatch keeps: a log collection asked for since - collected (a notification to
      download it), failed, or not come in 3 hours; devices asked to sync - checked in since (their last sync with Intune
      after the ask), or not all within 2 hours. Each said once, as a log line the bell shows.
    #>
    $w = $Global:App.DeviceWatches
    if (-not $w -or -not $w.Count) { return }
    $now = [DateTime]::UtcNow
    # The keys copied under the table's lock (sweep 2.80.13): a watch added meanwhile threw "collection was modified".
    $keys = @(); [System.Threading.Monitor]::Enter($w.SyncRoot); try { $keys = @($w.Keys) } finally { [System.Threading.Monitor]::Exit($w.SyncRoot) }
    foreach ($key in $keys) {
        $x = $w[$key]; if (-not $x) { continue }
        if ($x.Kind -eq 'retry') {
            # 2.80.74: Retry now's script - run on the device (the agent restarts and tries the app again), failed, or 24 hours.
            $id = [string]@($x.Devices.Keys)[0]; $rk = "$id|$([string]$x.Label)"; $all = Read-WebRetries; $s = $all[$rk]
            if (-not $s -or [string]$s.state -ne 'pending') { $w.Remove($key); Save-WebDeviceWatches; continue }
            $name = $(if ($s.name) { [string]$s.name } else { 'The device' }); $sid = [string]$s.script
            $st = Invoke-WebGraph -Permission 'DeviceManagementScripts.ReadWrite.All' -Action {
                param($Graph) @((& $Graph "https://graph.microsoft.com/beta/deviceManagement/deviceManagementScripts/$sid/deviceRunStates").value)
            }.GetNewClosure()
            $run = if ($st.ok) { @($st.value | Where-Object { [string]$_.runState -match '^(success|fail)' }) | Select-Object -First 1 }
            $started = ConvertTo-WebUtcTime $s.at
            if ($run) {
                $ok = [string]$run.runState -eq 'success'
                $s.text = $(if ($ok) { ([string]$run.resultMessage).Trim() } else { "$([string]$run.errorDescription) $([string]$run.resultMessage)".Trim() })
                $s.state = $(if ($ok) { 'done' } else { 'failed' }); $s.at = [DateTime]::UtcNow.ToString('o')
                Save-WebRetries; Remove-WebLogSummaryParts -ScriptId $sid -GroupId ([string]$s.group); $w.Remove($key); Save-WebDeviceWatches
                Write-Log $(if ($ok) { "[OK] Retry now: $name cleared $($s.app)'s state - the agent tries it again within minutes (its Devices list shows the result once the device reports)." } else { "[FAILED] Retry now: the script failed on $($name): $($s.text)" })
            }
            elseif ($started -and ($now - $started).TotalHours -ge 24) {
                $s.state = 'timeout'; $s.at = [DateTime]::UtcNow.ToString('o')
                Save-WebRetries; Remove-WebLogSummaryParts -ScriptId $sid -GroupId ([string]$s.group); $w.Remove($key); Save-WebDeviceWatches
                Write-Log "[WARN] Retry now: $name hasn't run the script for $($s.app) in 24 hours - it may be off; the temporary script and group are removed. Ask again when it is on."
            }
            continue
        }
        if ($x.Kind -eq 'summary') {
            # 2.80.5: the error summary's script - its run on the device, with its output.
            $id = [string]@($x.Devices.Keys)[0]; $all = Read-WebLogSummaries; $s = $all[$id]
            if (-not $s -or [string]$s.state -ne 'pending') { $w.Remove($key); continue }
            $name = $(if ($s.name) { [string]$s.name } else { 'The device' }); $sid = [string]$s.script
            $st = Invoke-WebGraph -Permission 'DeviceManagementScripts.ReadWrite.All' -Action {
                param($Graph) @((& $Graph "https://graph.microsoft.com/beta/deviceManagement/deviceManagementScripts/$sid/deviceRunStates").value)
            }.GetNewClosure()
            $run = if ($st.ok) { @($st.value | Where-Object { [string]$_.runState -match '^(success|fail)' }) | Select-Object -First 1 }
            $started = ConvertTo-WebUtcTime $s.at
            if ($run) {
                $ok = [string]$run.runState -eq 'success' -and [string]$run.resultMessage
                $s.text = $(if ($ok) { Format-WebLogSummaryText ([string]$run.resultMessage) } else { "The script failed on the device: $([string]$run.errorDescription) $([string]$run.resultMessage)".Trim() })
                $s.state = $(if ($ok) { 'ready' } else { 'failed' }); $s.at = [DateTime]::UtcNow.ToString('o')
                Save-WebLogSummaries; Remove-WebLogSummaryParts -ScriptId $sid -GroupId ([string]$s.group); $w.Remove($key)
                Write-Log $(if ($ok) { "[OK] Error summary of $name is ready - its device page (Devices) shows it." } else { "[FAILED] The error summary of $name couldn't be read: $($s.text)" })
            }
            elseif ($started -and ($now - $started).TotalHours -ge 24) {
                # 24 hours (2.80.7; 8 before): a laptop asleep over night isn't asked again for nothing.
                $s.state = 'timeout'; $s.at = [DateTime]::UtcNow.ToString('o')
                Save-WebLogSummaries; Remove-WebLogSummaryParts -ScriptId $sid -GroupId ([string]$s.group); $w.Remove($key)
                Write-Log "[WARN] $name hasn't run the error summary in 24 hours - it may be off; the temporary script and group are removed. Ask again when it is on - a restart (or restarting the Intune Management Extension service) has it run at once."
            }
            continue
        }
        # Sync: each device's last check-in, read again for those that haven't yet.
        $pending = @(@($x.Devices.Keys) | Where-Object { -not $x.Done.ContainsKey($_) } | Select-Object -First 200)
        if ($pending.Count) {
            $read = Invoke-WebGraph -Permission 'DeviceManagementManagedDevices.Read.All' -Action {
                param($Graph)
                $out = @{}
                for ($i = 0; $i -lt $pending.Count; $i += 20) {
                    $chunk = @($pending[$i..([Math]::Min($i + 20, $pending.Count) - 1)]); $k = 0
                    $body = @{ requests = @($chunk | ForEach-Object { $k++; @{ id = [string]$_; method = 'GET'; url = "/deviceManagement/managedDevices/$($_)?`$select=id,deviceName,lastSyncDateTime" } }) }
                    $res = & $Graph 'https://graph.microsoft.com/v1.0/$batch' 'POST' $body
                    foreach ($y in @($res.responses)) { if ([int]$y.status -lt 300 -and $y.body) { $out[[string]$y.id] = $y.body } }
                }
                $out
            }.GetNewClosure()
            if ($read.ok) {
                foreach ($id in @($read.value.Keys)) {
                    $d = $read.value[$id]
                    if ($d.deviceName -and -not $x.Devices[$id]) { $x.Devices[$id] = [string]$d.deviceName }
                    $t = ConvertTo-WebUtcTime $d.lastSyncDateTime
                    if ($t -and $t -ge $x.Since.AddMinutes(-1)) { $x.Done[$id] = $true }
                }
            }
        }
        $n = $x.Devices.Count; $done = $x.Done.Count
        $one = if ($n -eq 1) { $id1 = [string]@($x.Devices.Keys)[0]; $(if ($x.Devices[$id1]) { [string]$x.Devices[$id1] } else { 'The device' }) }
        if ($done -ge $n) {
            Write-Log $(if ($n -eq 1) { "[OK] $one checked in with Intune after the sync$(if ($x.Label) { " ($($x.Label))" })." } else { "[OK] $($x.Label): all $n devices checked in with Intune after the sync." })
            $w.Remove($key)
        }
        elseif ($now -gt $x.Until) {
            if ($n -eq 1) { Write-Log "[WARN] $one hasn't checked in with Intune within 2 hours of the sync - it may be off; Intune tries again when it is on." }
            else {
                $not = @(@($x.Devices.Keys) | Where-Object { -not $x.Done.ContainsKey($_) } | ForEach-Object { $(if ($x.Devices[$_]) { [string]$x.Devices[$_] } else { [string]$_ }) } | Sort-Object)
                Write-Log "[WARN] $($x.Label): $done of $n devices checked in with Intune within 2 hours of the sync - not yet: $(@($not | Select-Object -First 8) -join ', ')$(if ($not.Count -gt 8) { " and $($not.Count - 8) more" })."
            }
            $w.Remove($key)
        }
    }
    # What was done or ended, kept (2.80.13).
    Save-WebDeviceWatches
}

function Global:Get-WebLogSummaryScript {
    # 2.80.5: the device side of Get error summary - reads, changes nothing (see Start-WebDeviceLogSummary).
    return @'
# Intune App Catalog - error summary of this PC. Reads only: it changes nothing here.
# What Intune's own diagnostics would show first, in a few lines: restart pending, apps Intune failed to install,
# the last errors of the Intune Management Extension, this catalog's install logs and Office.
$ErrorActionPreference = 'SilentlyContinue'
$out = New-Object System.Collections.Generic.List[string]
$cut = { param($t, $n) $t = ([string]$t -replace '\s+', ' ').Trim(); if ($t.Length -gt $n) { $t.Substring(0, $n) + '...' } else { $t } }
$os = Get-CimInstance Win32_OperatingSystem
$disk = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='C:'"
$pend = @()
if (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') { $pend += 'servicing' }
if (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired') { $pend += 'Windows Update' }
if ((Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager' -Name PendingFileRenameOperations).PendingFileRenameOperations) { $pend += 'file renames' }
$out.Add("PC: $env:COMPUTERNAME - Windows $($os.Version) - up since $(if ($os.LastBootUpTime) { $os.LastBootUpTime.ToString('yyyy-MM-dd HH:mm') }) - C: $(if ($disk) { [math]::Round($disk.FreeSpace / 1GB, 1) }) GB free - restart pending: $(if ($pend.Count) { $pend -join ', ' } else { 'no' })")
# Apps Intune tried and failed (its own record of each app on this PC) - one line per app, its newest failure, with
# when Intune last tried it (2.80.12: its GRS time; an app could show twice - one per revision or user).
$root = 'HKLM:\SOFTWARE\Microsoft\IntuneManagementExtension\Win32Apps'
$tried = @{}
foreach ($g in @(Get-ChildItem -LiteralPath $root -Recurse -ErrorAction SilentlyContinue | Where-Object { $_.PSPath -match '\\GRS\\' })) {
    foreach ($pn in @($g.Property)) {
        $nm = if ($pn -match '([0-9a-fA-F]{8}-[0-9a-fA-F-]{27})') { $Matches[1].ToLowerInvariant() } elseif ($g.PSChildName -match '^([0-9a-fA-F]{8}-[0-9a-fA-F-]{27})') { $Matches[1].ToLowerInvariant() } else { '' }
        if (-not $nm) { continue }
        $t = [datetime]::MinValue
        if ([datetime]::TryParse([string](Get-ItemPropertyValue -LiteralPath $g.PSPath -Name $pn), [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::AssumeUniversal, [ref]$t)) { if (-not $tried[$nm] -or $t -gt $tried[$nm]) { $tried[$nm] = $t.ToLocalTime() } }
    }
}
$byApp = @{}
foreach ($u in @(Get-ChildItem -LiteralPath $root)) {
    foreach ($a in @(Get-ChildItem -LiteralPath $u.PSPath)) {
        if ($a.PSChildName -notmatch '^([0-9a-fA-F-]{36})_(\d+)$') { continue }
        $app = $Matches[1].ToLowerInvariant(); $rev = [int]$Matches[2]
        $msg = (Get-ItemProperty -LiteralPath $a.PSPath).EnforcementStateMessage
        if (-not $msg) { $msg = (Get-ItemProperty -LiteralPath (Join-Path $a.PSPath 'EnforcementStateMessage')).EnforcementStateMessage }
        if (-not $msg) { continue }
        try { $j = $msg | ConvertFrom-Json } catch { continue }
        $code = [long]$j.ErrorCode
        if (-not ($code -ne 0 -or [int]$j.EnforcementState -ge 5000)) { continue }
        if ($byApp[$app] -and $byApp[$app].Rev -ge $rev) { continue }
        $byApp[$app] = @{ Rev = $rev; Line = "APP $app error $('0x{0:X8}' -f ([long]$code -band 4294967295)) ($code)$(if ($tried[$app]) { ' tried ' + $tried[$app].ToString('dd.MM HH:mm') })" }
    }
}
$fails = @($byApp.Values | ForEach-Object { $_.Line })
$out.Add("Failed installs Intune knows of: $($fails.Count)")
foreach ($f in @($fails | Select-Object -First 10)) { $out.Add("  $f") }
# When the Intune Management Extension last did something (its logs) - days ago explains a lot.
$imeLast = @(Get-ChildItem -LiteralPath (Join-Path $env:ProgramData 'Microsoft\IntuneManagementExtension\Logs') -Filter '*.log' -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^(AppWorkload|IntuneManagementExtension|AgentExecutor)\.log$' } | Sort-Object LastWriteTime -Descending | Select-Object -First 1)
$svc = Get-Service -Name IntuneManagementExtension -ErrorAction SilentlyContinue
$out.Add("Intune Management Extension: $(if ($svc) { [string]$svc.Status } else { 'not installed' })$(if ($imeLast) { ', last active ' + $imeLast[0].LastWriteTime.ToString('dd.MM HH:mm') })")
# Windows Installer's failures in the last 7 days (Application log, MsiInstaller): the product and its result code.
$msi = @(Get-WinEvent -FilterHashtable @{ LogName = 'Application'; ProviderName = 'MsiInstaller'; Id = 1033, 1034, 11708, 11725; StartTime = (Get-Date).AddDays(-7) } -MaxEvents 200 -ErrorAction SilentlyContinue |
    Where-Object { $_.Id -in 11708, 11725 -or ($_.Message -match '(?i)(status|Fehlerstatus|error status)[^:]*:\s*(\d+)' -and $Matches[2] -ne '0') } | Select-Object -First 4)
if ($msi.Count) {
    $out.Add('Windows Installer failures (7 days):')
    foreach ($e in $msi) { $out.Add("  $($e.TimeCreated.ToString('dd.MM HH:mm')) $(& $cut (($e.Message -split "`n")[0]) 160)") }
}
# The last errors of the Intune Management Extension (its app log), newest last.
$ime = Join-Path $env:ProgramData 'Microsoft\IntuneManagementExtension\Logs'
$errs = @()
foreach ($f in @('AppWorkload.log', 'IntuneManagementExtension.log')) {
    $p = Join-Path $ime $f
    if (-not (Test-Path -LiteralPath $p)) { continue }
    foreach ($l in @(Get-Content -LiteralPath $p -Tail 3000)) {
        # Logged as errors, and saying one (2.80.12): the extension logs notes as type 3 too ("Found native machine", its flights).
        if ($l -match '^<!\[LOG\[(.*?)\]LOG\]!><time="(\d\d:\d\d):\d\d[^"]*" date="(\d+)-(\d+)-\d+".*type="3"') {
            $m1 = $Matches[1]; $m2 = $Matches[2]; $m3 = $Matches[3]; $m4 = $Matches[4]
            if ([regex]::IsMatch($m1, '(?i)error|fail|exception|denied|timed? ?out|0x[0-9a-f]{8}|exit code -?[1-9]')) { $errs += "$m3.$m4 $m2 $(& $cut $m1 170)" }
        }
    }
}
$errs = @($errs | Select-Object -Unique | Select-Object -Last 6)
if ($errs.Count) { $out.Add('Last errors of the Intune Management Extension:'); foreach ($e in $errs) { $out.Add("  $e") } }
# This catalog's install logs touched in the last 7 days: the last line of each.
$own = @(Get-ChildItem (Join-Path $ime 'IntuneAppCatalog-*.log') | Where-Object { $_.LastWriteTime -gt (Get-Date).AddDays(-7) } | Sort-Object LastWriteTime -Descending | Select-Object -First 6)
if ($own.Count) {
    $out.Add('Catalog install logs (last line):')
    foreach ($f in $own) { $last = @(Get-Content -LiteralPath $f.FullName -Tail 40 | Where-Object { $_.Trim() }) | Select-Object -Last 1; $out.Add("  $($f.BaseName -replace '^IntuneAppCatalog-', '') $($f.LastWriteTime.ToString('dd.MM HH:mm')): $(& $cut $last 150)") }
}
# Office: its version and channel, and the Office programs running now (they hold an Office install or update back).
$c2r = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Office\ClickToRun\Configuration'
if ($c2r) { $out.Add("Office: $($c2r.ProductReleaseIds) $($c2r.VersionToReport)") }
$run = @(Get-Process -Name WINWORD, EXCEL, OUTLOOK, POWERPNT, ONENOTE, MSACCESS, MSPUB, VISIO, WINPROJ, lync, Teams | ForEach-Object { $_.ProcessName } | Select-Object -Unique)
$out.Add("Office programs running: $(if ($run.Count) { $run -join ', ' } else { 'none' })")
$text = $out -join "`n"
if ($text.Length -gt 3500) { $text = $text.Substring(0, 3500) + '...' }
Write-Output $text
'@
}

function Global:Read-WebLogSummaries {
    # 2.80.5: the error summaries asked for and got, by Intune device ID - data\log-summaries.json (kept 14 days).
    if ($Global:App.LogSummaries) { return $Global:App.LogSummaries }
    $all = [hashtable]::Synchronized(@{})
    $file = Join-Path $Global:App.RootPath 'data\log-summaries.json'
    try {
        $j = Get-Content -LiteralPath $file -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json
        foreach ($p in $j.PSObject.Properties) {
            # PowerShell 7 reads the ISO time as a [datetime] (sweep 2.80.13): kept as ISO UTC text - as a [datetime] it was
            # compared as text with the 14-day cut (every summary went at the next save) and shown with the wrong time.
            if ($p.Value.at -is [datetime]) { $p.Value.at = $p.Value.at.ToUniversalTime().ToString('o') }
            $all[$p.Name] = $p.Value
        }
    }
    catch { }
    $Global:App.LogSummaries = $all
    return $all
}

function Global:Save-WebLogSummaries {
    $all = Read-WebLogSummaries
    $cut = (Get-Date).ToUniversalTime().AddDays(-14).ToString('o')
    foreach ($k in @($all.Keys)) { if ([string]$all[$k].at -lt $cut -and [string]$all[$k].state -ne 'pending') { $all.Remove($k) } }
    $file = Join-Path $Global:App.RootPath 'data\log-summaries.json'
    try { [System.IO.File]::WriteAllText($file, (ConvertTo-Json -InputObject $all -Depth 5)) } catch { Write-Log "[WARN] The error summaries couldn't be saved: $($_.Exception.Message)" }
}

function Global:Format-WebLogSummaryText {
    # 2.80.5: an app's Intune ID in the summary named by the catalog ("APP <id>" -> "Notepad++"), the error in words.
    param([string]$Text)
    $names = @{}
    foreach ($a in @((Read-WebCatalogRecords).Apps)) { if ($a.appId) { $names[([string]$a.appId).ToLowerInvariant()] = [string]$a.appName } }
    # 2.80.12: one the catalog doesn't know by its name in Intune (an older version, an app made in Intune) - asked once.
    $unknown = @([regex]::Matches($Text, '(?m)^\s*APP ([0-9a-fA-F-]{36}) error') | ForEach-Object { $_.Groups[1].Value.ToLowerInvariant() } | Where-Object { -not $names.ContainsKey($_) } | Select-Object -Unique -First 20)
    $intuneNames = @{}
    if ($unknown.Count) {
        $rd = Invoke-WebGraph -Permission 'DeviceManagementApps.ReadWrite.All' -Action {
            param($Graph)
            $res = & $Graph 'https://graph.microsoft.com/beta/$batch' 'POST' @{ requests = @($unknown | ForEach-Object { @{ id = $_; method = 'GET'; url = "/deviceAppManagement/mobileApps/$($_)?`$select=id,displayName" } }) }
            $o = @{}; foreach ($y in @($res.responses)) { if ([int]$y.status -lt 300 -and $y.body.displayName) { $o[[string]$y.id] = [string]$y.body.displayName } elseif ([int]$y.status -eq 404) { $o[[string]$y.id] = '' } }; $o
        }.GetNewClosure()
        if ($rd.ok) { $intuneNames = $rd.value }
    }
    $lines = foreach ($l in ($Text -split "`r?`n")) {
        if ($l -match '^\s*APP ([0-9a-fA-F-]{36}) error (0x[0-9A-Fa-f]{8}) \((-?\d+)\)( tried (.+))?') {
            $n = $names[$Matches[1].ToLowerInvariant()]; $hex = $Matches[2]; $rawId = $Matches[1]; $tried = [string]$Matches[5]
            $why = try { $i = Get-InstallErrorInfo $hex; if ($i -and $i.meaning) { " - $($i.meaning)" } else { '' } } catch { '' }
            $idl = $rawId.ToLowerInvariant()
            $label = if ($n) { $n } elseif ($intuneNames.ContainsKey($idl) -and $intuneNames[$idl]) { "$($intuneNames[$idl]) (in Intune, not in the catalog)" } elseif ($intuneNames.ContainsKey($idl)) { "App $rawId (no longer in Intune)" } else { "App $rawId (not in the catalog)" }
            $when = if ($tried) { " (tried $tried)" } else { '' }
            "  $($label)$($when): $hex$why"
        }
        else { $l }
    }
    return ($lines -join "`n")
}

function Global:Remove-WebLogSummaryParts {
    # The temporary platform script and its group, removed (the summary is read, or it took too long).
    param([string]$ScriptId, [string]$GroupId)
    [void](Invoke-WebGraph -Permission 'DeviceManagementScripts.ReadWrite.All and Group.ReadWrite.All' -Action {
            param($Graph)
            if ($ScriptId) { try { [void](& $Graph "https://graph.microsoft.com/beta/deviceManagement/deviceManagementScripts/$ScriptId" 'DELETE') } catch { } }
            if ($GroupId) { try { [void](& $Graph "https://graph.microsoft.com/v1.0/groups/$GroupId" 'DELETE') } catch { } }
        }.GetNewClosure())
}

function Global:New-WebOneDeviceScript {
    <#
      A platform script for one device (2.80.5 error summary; 2.80.74 Retry now): a temporary group with only that device
      (its Entra device object) and a script assigned to it - both removed again by Remove-WebLogSummaryParts when the
      device ran it. -Script is base64. Invoke-WebGraph's answer: value @{ name; script; group }, or an error (NOENTRA:
      the device has no Entra device object - a group can't hold it).
    #>
    param([string]$DeviceId, [string]$Title, [string]$Stamp, [string]$Script, [string]$FileName, [string]$GroupDescription, [string]$ScriptDescription)
    $id = $DeviceId
    return Invoke-WebGraph -Permission 'DeviceManagementScripts.ReadWrite.All and Group.ReadWrite.All' -Action {
        param($Graph)
        $d = & $Graph "https://graph.microsoft.com/beta/deviceManagement/managedDevices/$($id)?`$select=id,deviceName,azureADDeviceId"
        $aad = [string]$d.azureADDeviceId
        if ($aad -notmatch '^[0-9a-fA-F-]{36}$' -or $aad -eq '00000000-0000-0000-0000-000000000000') { throw "NOENTRA" }
        $f = [Uri]::EscapeDataString("deviceId eq '$aad'")
        $obj = @((& $Graph "https://graph.microsoft.com/v1.0/devices?`$filter=$f&`$select=id").value) | Select-Object -First 1
        if (-not $obj) { throw "NOENTRA" }
        $name = [string]$d.deviceName
        $g = & $Graph 'https://graph.microsoft.com/v1.0/groups' 'POST' @{
            displayName = "$Title - $name - $Stamp"; mailEnabled = $false; securityEnabled = $true
            mailNickname = "ica-tmp-$([guid]::NewGuid().ToString('N').Substring(0, 10))"
            description = $GroupDescription
            'members@odata.bind' = @("https://graph.microsoft.com/v1.0/directoryObjects/$([string]$obj.id)")
        }
        $gid = [string]$g.id; $sid = ''
        try {
            $s = & $Graph 'https://graph.microsoft.com/beta/deviceManagement/deviceManagementScripts' 'POST' @{
                displayName = "$Title - $name - $Stamp"; description = $ScriptDescription
                scriptContent = $Script; runAsAccount = 'system'; enforceSignatureCheck = $false; fileName = $FileName; runAs32Bit = $false
            }
            $sid = [string]$s.id
            [void](& $Graph "https://graph.microsoft.com/beta/deviceManagement/deviceManagementScripts/$sid/assign" 'POST' @{
                    deviceManagementScriptAssignments = @(@{ target = @{ '@odata.type' = '#microsoft.graph.groupAssignmentTarget'; groupId = $gid } }) })
        }
        catch {
            if ($sid) { try { [void](& $Graph "https://graph.microsoft.com/beta/deviceManagement/deviceManagementScripts/$sid" 'DELETE') } catch { } }
            try { [void](& $Graph "https://graph.microsoft.com/v1.0/groups/$gid" 'DELETE') } catch { }
            throw
        }
        @{ name = $name; script = $sid; group = $gid }
    }.GetNewClosure()
}

function Global:Start-WebDeviceLogSummary {
    <#
      2.80.5: Get error summary - Intune's device diagnostics refuse this app's sign-in, so a platform script reads the
      device instead: a temporary group with only this device, a script that reads (restart pending, the apps Intune
      failed to install with their errors, the Intune Management Extension's last errors, this catalog's install logs,
      Office and the Office programs running) and writes it as its output, which Intune reports back. Watch-WebDevices
      takes it (the bell says so) and removes the script and the group. Runs at the device's next check-in of the
      Intune Management Extension (usually within an hour).
    #>
    param($Data)
    $id = [string]$Data.id
    if ($id -notmatch '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$') { return @{ ok = $false; error = 'Which device?' } }
    $all = Read-WebLogSummaries
    if ($all[$id] -and [string]$all[$id].state -eq 'pending') { return @{ ok = $false; error = 'Asked already - the summary comes when the device runs the script (usually within an hour).' } }
    $stamp = (Get-Date).ToString('yyyyMMdd-HHmm')
    $script = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes((Get-WebLogSummaryScript)))
    $r = New-WebOneDeviceScript -DeviceId $id -Title "ICA error summary" -Stamp $stamp -Script $script -FileName 'ica-error-summary.ps1' `
        -GroupDescription 'Temporary - Intune App Catalog reads one device''s error summary with it, and removes it when done.' `
        -ScriptDescription 'Temporary - reads this device''s error summary for Intune App Catalog (changes nothing). Removed when done.'
    if (-not $r.ok) {
        if ("$($r.error)" -match 'NOENTRA') { return @{ ok = $false; error = 'This device has no device object in Entra ID - a group can''t hold it, so the script can''t reach it.' } }
        return @{ ok = $false; error = "The summary couldn't be asked for: $($r.error)" }
    }
    $v = $r.value
    $all[$id] = [pscustomobject]@{ state = 'pending'; name = [string]$v.name; at = (Get-Date).ToUniversalTime().ToString('o'); script = [string]$v.script; group = [string]$v.group; text = '' }
    Save-WebLogSummaries
    Add-WebDeviceWatch -Kind summary -Devices @{ $id = [string]$v.name }
    Write-Log "[OK] Asked $($v.name) for an error summary (a temporary platform script - it runs at the device's next check-in)."
    # 2.80.7: the device asked to check in now as well, so it finds the script sooner - not needed for it (without the
    # sync permission it waits for its own check-in).
    $sync = try { Invoke-WebSyncDevice @{ id = $id; name = [string]$v.name } } catch { @{ ok = $false } }
    return @{ ok = $true; synced = [bool]$sync.ok }
}

function Global:Get-WebRetryScript {
    <#
      2.80.74: Retry now as a platform script - one app's saved state cleared on the device (its result and Intune's 24-hour
      wait, for the device and each user), then the Intune Management Extension restarted a minute later by a one-time
      scheduled task that removes itself (and expires, and is removed by the next run if it couldn't) - restarted by the
      script itself, the agent running it would stop it before it reports. Prints ICA-RETRY with what it cleared.
    #>
    param([string]$AppId)
    if ($AppId -notmatch '^[0-9a-fA-F-]{36}$') { throw "Not an app ID: $AppId" }
    return @"
# Intune App Catalog - Retry now: app $AppId tried again on this PC, not in 24 hours. Removed by the catalog when done.
`$AppId = '$AppId'
`$root = 'HKLM:\SOFTWARE\Microsoft\IntuneManagementExtension\Win32Apps'
`$n = 0
foreach (`$who in @(Get-ChildItem -LiteralPath `$root -ErrorAction SilentlyContinue)) {
    foreach (`$k in @(Get-ChildItem -LiteralPath `$who.PSPath -ErrorAction SilentlyContinue | Where-Object { `$_.PSChildName -like "`$AppId*" })) { Remove-Item -LiteralPath `$k.PSPath -Recurse -Force -ErrorAction SilentlyContinue; `$n++ }
    foreach (`$g in @(Get-ChildItem -LiteralPath (Join-Path `$who.PSPath 'GRS') -ErrorAction SilentlyContinue)) {
        `$p = Get-ItemProperty -LiteralPath `$g.PSPath -ErrorAction SilentlyContinue
        if (`$p -and @(`$p.PSObject.Properties | Where-Object { `$_.Name -like "*`$AppId*" -or [string]`$_.Value -like "*`$AppId*" }).Count) { Remove-Item -LiteralPath `$g.PSPath -Recurse -Force -ErrorAction SilentlyContinue; `$n++ }
    }
}
# Left over from an earlier run that couldn't remove itself - gone first.
foreach (`$t in @(Get-ScheduledTask -TaskName 'ICA retry*' -ErrorAction SilentlyContinue)) { Unregister-ScheduledTask -TaskName `$t.TaskName -Confirm:`$false -ErrorAction SilentlyContinue }
`$name = "ICA retry - `$AppId"
`$cmd = "Restart-Service -Name IntuneManagementExtension -Force; Unregister-ScheduledTask -TaskName '`$name' -Confirm:```$false"
`$enc = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes(`$cmd))
`$action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -ExecutionPolicy Bypass -NonInteractive -EncodedCommand `$enc"
`$trigger = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(1)
`$trigger.EndBoundary = (Get-Date).AddHours(2).ToString('s')
`$settings = New-ScheduledTaskSettingsSet -DeleteExpiredTaskAfter (New-TimeSpan -Minutes 1) -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable
`$principal = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
Register-ScheduledTask -TaskName `$name -Action `$action -Trigger `$trigger -Settings `$settings -Principal `$principal -Force | Out-Null
"ICA-RETRY cleared `$n - the agent restarts in a minute and tries the app again"
"@
}

function Global:Read-WebRetries {
    # 2.80.74: Retry now on a device, by "<device id>|<app id>" - data\device-retries.json (kept 14 days).
    if ($Global:App.DeviceRetries) { return $Global:App.DeviceRetries }
    $all = [hashtable]::Synchronized(@{})
    try {
        $j = Get-Content -LiteralPath (Join-Path $Global:App.RootPath 'data\device-retries.json') -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json
        foreach ($p in $j.PSObject.Properties) { if ($p.Value.at -is [datetime]) { $p.Value.at = $p.Value.at.ToUniversalTime().ToString('o') }; $all[$p.Name] = $p.Value }
    }
    catch { }
    $Global:App.DeviceRetries = $all
    return $all
}

function Global:Save-WebRetries {
    $all = Read-WebRetries
    $cut = (Get-Date).ToUniversalTime().AddDays(-14).ToString('o')
    foreach ($k in @($all.Keys)) { if ([string]$all[$k].at -lt $cut -and [string]$all[$k].state -ne 'pending') { $all.Remove($k) } }
    try { [System.IO.File]::WriteAllText((Join-Path $Global:App.RootPath 'data\device-retries.json'), (ConvertTo-Json -InputObject $all -Depth 5)) } catch { Write-Log "[WARN] Retry now couldn't be saved: $($_.Exception.Message)" }
}

function Global:Start-WebDeviceRetry {
    <#
      2.80.74: Retry now for a failed install on one device - a temporary platform script (Get-WebRetryScript) on a group
      with only that device; it runs at the device's next check-in, Watch-WebDevices says so in the bell and removes the
      script and the group (after 24 hours without a run too). The device is asked to check in now as well.
    #>
    param($Data)
    $id = [string]$Data.id; $appId = [string]$Data.appId; $app = [string]$Data.app
    if ($id -notmatch '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$') { return @{ ok = $false; error = 'Which device?' } }
    if ($appId -notmatch '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$') { return @{ ok = $false; error = 'It has no App ID - it isn''t in Intune.' } }
    $key = "$id|$($appId.ToLowerInvariant())"
    $all = Read-WebRetries
    if ($all[$key] -and [string]$all[$key].state -eq 'pending') { return @{ ok = $false; error = 'Asked already - the device runs it at its next check-in (usually within an hour).' } }
    $stamp = (Get-Date).ToString('yyyyMMdd-HHmm')
    $script = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes((Get-WebRetryScript -AppId $appId)))
    $label = $(if ($app) { $app } else { "app $appId" })
    $r = New-WebOneDeviceScript -DeviceId $id -Title "ICA retry $label" -Stamp $stamp -Script $script -FileName 'ica-retry.ps1' `
        -GroupDescription "Temporary - Intune App Catalog tries $label again on one device with it, and removes it when done." `
        -ScriptDescription "Temporary - clears $label's saved state on this device so Intune tries it again now (Intune App Catalog). Removed when done."
    if (-not $r.ok) {
        if ("$($r.error)" -match 'NOENTRA') { return @{ ok = $false; error = 'This device has no device object in Entra ID - a group can''t hold it, so the script can''t reach it. Copy the script and run it on the PC.' } }
        return @{ ok = $false; error = "Retry now couldn't be set up: $($r.error)" }
    }
    $v = $r.value
    $all[$key] = [pscustomobject]@{ state = 'pending'; name = [string]$v.name; app = $label; at = (Get-Date).ToUniversalTime().ToString('o'); script = [string]$v.script; group = [string]$v.group; text = '' }
    Save-WebRetries
    Add-WebDeviceWatch -Kind retry -Devices @{ $id = [string]$v.name } -Label $appId.ToLowerInvariant()
    Write-Log "[OK] Retry now: $label on $($v.name) - a temporary platform script clears its state at the device's next check-in."
    $sync = try { Invoke-WebSyncDevice @{ id = $id; name = [string]$v.name } } catch { @{ ok = $false } }
    return @{ ok = $true; synced = [bool]$sync.ok; device = [string]$v.name }
}

function Global:Get-WebDeviceLogSummary {
    # 2.80.5: the device's last error summary - @{ state = none | pending | ready | failed | timeout; at; text }.
    param($Data)
    $id = [string]$Data.id
    if ($id -notmatch '^[0-9a-fA-F-]{36}$') { return @{ ok = $false; error = 'Which device?' } }
    $s = (Read-WebLogSummaries)[$id]
    if (-not $s) { return @{ ok = $true; state = 'none' } }
    # Still being waited for, but nobody watches it (the server restarted): watched again.
    if ([string]$s.state -eq 'pending' -and -not ($Global:App.DeviceWatches -and @($Global:App.DeviceWatches.Keys | Where-Object { $_ -like "summary|*$id*" }).Count)) {
        Add-WebDeviceWatch -Kind summary -Devices @{ $id = [string]$s.name }
    }
    return @{ ok = $true; state = [string]$s.state; at = [string]$s.at; text = [string]$s.text }
}

function Global:Invoke-WebSyncDevice {
    # 2.67.0: one device (Intune's managed device ID) asked to check in now - from an app's Devices tab, beside a failed
    # install: Intune tries it again at the check-in. Needs DeviceManagementManagedDevices.PrivilegedOperations.All.
    param($Data)
    $id = [string]$Data.id
    if ($id -notmatch '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$') { return @{ ok = $false; error = 'Which device?' } }
    $r = Invoke-WebGraph -Permission 'DeviceManagementManagedDevices.PrivilegedOperations.All' -Action {
        param($Graph)
        $res = & $Graph 'https://graph.microsoft.com/v1.0/$batch' 'POST' @{ requests = @(@{ id = '1'; method = 'POST'; url = "/deviceManagement/managedDevices/$id/syncDevice" }) }
        $x = @($res.responses)[0]
        if ([int]$x.status -in 401, 403) { throw '403 Forbidden: the sync needs DeviceManagementManagedDevices.PrivilegedOperations.All' }
        if ([int]$x.status -ge 300) { throw "Intune answered $([int]$x.status)." }
        $true
    }.GetNewClosure()
    if (-not $r.ok) { return @{ ok = $false; error = "The device couldn't be synced: $($r.error)" } }
    $dn = ([string]$Data.name).Trim(); if ($dn.Length -gt 80) { $dn = $dn.Substring(0, 80) }
    Write-Log "[OK] Asked $(if ($dn) { $dn } else { "device $id" }) to check in with Intune now."
    Add-WebDeviceWatch -Kind sync -Devices @{ $id = $dn }
    return @{ ok = $true }
}

function Global:Invoke-WebGroupsVerify {
    <#
      2.80.52: what Intune has of these apps' assignments, against the catalog - read here, nothing is sent. Where Intune
      has what the catalog says (groups, filter, the notifications on Required), that is what was sent: a group taken off
      in the Intune portal, or a send whose note was lost, left "Changes to send" standing against a note of an earlier
      send. Where Intune has something else than both the catalog and what was last sent from here, someone changed it
      in Intune - said as such (outside), for the person to take Intune's (Read from Intune) or send the catalog's.
      -names: the apps (none: every app with an App ID whose groups wait to be sent). Returns per app: same, outside,
      toAdd/toRemove (what a send would change), and healed - the apps whose note was put right.
    #>
    param($Data)
    $want = @(@($Data.names) | Where-Object { $_ } | ForEach-Object { [string]$_ })
    $catalog = @((Read-WebCatalogRecords).Apps)
    $sent = Read-WebSentStamps
    $apps = @($catalog | Where-Object { ([string]$_.appId).Trim() -and $(if ($want.Count) { $want -contains [string]$_.appName } else { ([string](Get-WebUnsent -App $_ -Sent $sent)) -match 'groups' }) })
    if (-not $apps.Count) { return @{ ok = $true; apps = @(); healed = @() } }
    if (-not (Test-GraphCredentialsConfigured -Quiet)) { return @{ ok = $false; error = 'Set up the connection in Settings first.' } }
    $read = Invoke-WebGraph -Permission 'DeviceManagementApps.ReadWrite.All' -Action {
        param($Graph)
        $filters = @{}
        try { foreach ($f in @((& $Graph "https://graph.microsoft.com/beta/deviceManagement/assignmentFilters?`$select=id,displayName").value)) { $filters[[string]$f.id] = [string]$f.displayName } } catch { }
        $names = @{}; $byApp = @{}
        foreach ($a in $apps) {
            $page = & $Graph "https://graph.microsoft.com/beta/deviceAppManagement/mobileApps/$(([string]$a.appId).Trim())/assignments"
            $all = @($page.value); $next = [string]$page.'@odata.nextLink'
            while ($next) { $p = & $Graph $next; $all += @($p.value); $next = [string]$p.'@odata.nextLink' }
            $unknown = $false
            foreach ($x in $all) {
                $gid = [string]$x.target.groupId
                if (-not $gid -or $names.Contains($gid)) { continue }
                try { $names[$gid] = [string](& $Graph "https://graph.microsoft.com/v1.0/groups/$gid`?`$select=displayName").displayName } catch { $names[$gid] = ''; $unknown = $true }
            }
            $byApp[[string]$a.appName] = @{ all = $all; unknown = $unknown }
        }
        @{ filters = $filters; names = $names; byApp = $byApp }
    }
    if (-not $read.ok) { return $read }
    $v = $read.value
    $rows = New-Object System.Collections.Generic.List[object]
    $healed = New-Object System.Collections.Generic.List[string]
    foreach ($a in $apps) {
        $got = $v.byApp[[string]$a.appName]
        $st = Get-WebSentStampFor $a $sent
        $was = if ($st -and $st.gv) { try { $st.gv | ConvertFrom-Json } catch { $null } } else { $null }
        $res = Get-AssignmentVerifyResult -App $a -Assignments @($got.all) -GroupNameById $v.names -FilterNameById $v.filters -Notifications ([string](Get-WebAppNotifications $a)) -LastSent $was
        $same = $res.Same -and -not $got.unknown; $outside = $res.Outside
        if ($same -and ([string](Get-WebUnsent -App $a -Sent $sent)) -match 'groups') {
            try { Set-WebSentStamp -Names @([string]$a.appName) -Part 'g'; $healed.Add([string]$a.appName); Write-Log "[OK] $($a.appName): Intune has the catalog's groups - noted as sent (nothing was sent)." }
            catch { Write-Log "[WARN] $($a.appName): couldn't note what Intune has: $($_.Exception.Message)" }
        }
        $rows.Add([ordered]@{ name = [string]$a.appName; same = [bool]$same; outside = [bool]$outside; toAdd = @($res.ToAdd); toRemove = @($res.ToRemove); notifications = @($res.Notifications); other = @($res.Other) })
    }
    return @{ ok = $true; apps = $rows.ToArray(); healed = $healed.ToArray() }
}
