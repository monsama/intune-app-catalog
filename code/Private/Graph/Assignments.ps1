# What an app's Intune assignments should look like, and what they look like
# right now - in one place, because three things need exactly the same answer:
# the single-app push (TargetedAssign.ps1), the multi-app push
# (BatchAssign.ps1) and the audit's drift check.
#
# An assignment here is one (intent, mode, group):
#   intent - required / available / uninstall
#   mode   - include (the group gets the app) or exclude (it doesn't, even if
#            another included group would have covered it)
# Excluded groups are stored once per app (excludeFor) and applied to every
# intent the app actually uses, which is what "everyone in X except Y" means
# in practice. Intune allows only ONE inclusion intent per group per app.
#
# Pure logic, no Graph calls - covered by CatalogLogic.Tests.ps1, and handed
# to the embedded scripts as text by Get-AssignmentScriptHelpers.

function Global:Get-AssignmentKey {
    # "required|include|SG-Sales" - the identity of one assignment; with an
    # assignment filter "required|include|SG-Sales|include:Corporate laptops",
    # so a changed filter is a change.
    param([string]$Intent, [string]$Mode, [string]$Group, [string]$Filter = '')
    if ($Filter) { return "$Intent|$Mode|$Group|$Filter" }
    return "$Intent|$Mode|$Group"
}

function Global:Get-AllTargetInfo {
    <#
      Intune's two built-in targets, which are not groups: "[All users]"
      (every licensed user) and "[All devices]". The catalog holds them in
      requiredFor/availableFor/uninstallFor as these bracketed names - a real
      Entra group called "All Users" never collides. Given a catalog name or a
      Graph target type, returns @{ Name = '[All users]'; Type = '#microsoft.graph.allLicensedUsersAssignmentTarget' },
      or $null when it is neither (an ordinary group). Case-insensitive.
      2.38.12: a catalog name matches only the bracketed name, a Graph type only with -Type - so a group that is
      named like a Graph type is never taken for one (and one named "[All users]" is caught where names are read).
    #>
    param([string]$Value, [switch]$Type)
    $v = ([string]$Value).Trim()
    if (-not $v) { return $null }
    foreach ($t in @(
        @{ Name = '[All users]'; Type = '#microsoft.graph.allLicensedUsersAssignmentTarget' },
        @{ Name = '[All devices]'; Type = '#microsoft.graph.allDevicesAssignmentTarget' }
    )) {
        if ($Type) { if ($v -eq $t.Type -or $v -eq $t.Type.TrimStart('#')) { return $t } }
        elseif ($v -eq $t.Name) { return $t }
    }
    return $null
}

function Global:Get-DesiredAssignmentEntries {
    <#
      The assignments an app should have, from its catalog groups.
      A group excluded and included at the same time is only excluded -
      Intune would reject the pair, and "except" is the safer reading.
    #>
    param(
        [string[]]$RequiredGroups = @(),
        [string[]]$AvailableGroups = @(),
        [string[]]$UninstallGroups = @(),
        [string[]]$ExcludeGroups = @(),
        # An Intune assignment filter (by name) on every inclusion - Intune
        # doesn't take filters on exclusions. -FilterMode: include | exclude.
        [string]$FilterName = '',
        [string]$FilterMode = 'include'
    )
    $filter = if (([string]$FilterName).Trim()) { "$(if ($FilterMode -eq 'exclude') { 'exclude' } else { 'include' }):$(([string]$FilterName).Trim())" } else { '' }
    $clean = {
        param($Names)
        @(@($Names) | Where-Object { $null -ne $_ -and "$_".Trim() } | ForEach-Object { $t = Get-AllTargetInfo "$_"; if ($t) { $t.Name } else { "$_".Trim() } } | Select-Object -Unique)
    }
    # Intune can't exclude All users / All devices - such an entry is dropped (the editor refuses it).
    $excluded = @(& $clean $ExcludeGroups | Where-Object { -not (Get-AllTargetInfo $_) })
    $entries = New-Object System.Collections.Generic.List[object]
    $usedIntents = New-Object System.Collections.Generic.List[string]
    foreach ($pair in @(
        @{ Intent = 'required';  Groups = (& $clean $RequiredGroups) },
        @{ Intent = 'available'; Groups = (& $clean $AvailableGroups) },
        @{ Intent = 'uninstall'; Groups = (& $clean $UninstallGroups) }
    )) {
        $included = @($pair.Groups | Where-Object { $excluded -notcontains $_ })
        if ($included.Count -eq 0) { continue }
        $usedIntents.Add($pair.Intent)
        foreach ($group in $included) {
            $entries.Add([pscustomobject]@{ Intent = $pair.Intent; Mode = 'include'; Group = $group; Filter = $filter; Key = (Get-AssignmentKey $pair.Intent 'include' $group $filter) })
        }
    }
    # An exclusion only means something next to an inclusion of the same
    # intent, so nothing is excluded for an intent this app doesn't use.
    foreach ($intent in $usedIntents) {
        foreach ($group in $excluded) {
            $entries.Add([pscustomobject]@{ Intent = $intent; Mode = 'exclude'; Group = $group; Filter = ''; Key = (Get-AssignmentKey $intent 'exclude' $group) })
        }
    }
    # Returned unwrapped, and an EMPTY result therefore reaches the caller
    # as $null - PowerShell unrolls a returned array into the pipeline and
    # an empty one unrolls to nothing at all. Deliberately left that way:
    # every caller already wraps this in @(), and ",$entries.ToArray()"
    # would hand those callers an array nested one level deeper. The
    # hazard it creates - "@($null)" being an array holding one $null
    # rather than an empty array - is handled where it actually bites, in
    # Get-AssignmentDiff and New-AppAssignmentBody below.
    return $entries.ToArray()
}

function Global:ConvertTo-CurrentAssignmentEntries {
    <#
      The same shape, from what Graph returned for an app's assignments.
      -GroupNameById turns the target's group id into the name the catalog
      uses; an id with no name known keeps the id, so it still shows up as
      something rather than vanishing. Non-group targets (All devices, All
      users) are reported separately by -OtherTargets, since this app's
      catalog has no way to express them and must not silently drop them.
    #>
    param($Assignments, $GroupNameById, [ref]$OtherTargets, $FilterNameById = $null)
    $entries = New-Object System.Collections.Generic.List[object]
    $others = New-Object System.Collections.Generic.List[string]
    foreach ($assignment in @($Assignments)) {
        $intent = if ($assignment -is [System.Collections.IDictionary]) { [string]$assignment['intent'] } else { [string]$assignment.intent }
        $target = if ($assignment -is [System.Collections.IDictionary]) { $assignment['target'] } else { $assignment.target }
        if (-not $target) { continue }
        $targetType = if ($target -is [System.Collections.IDictionary]) { [string]$target['@odata.type'] } else { [string]$target.'@odata.type' }
        $groupId = if ($target -is [System.Collections.IDictionary]) { [string]$target['groupId'] } else { [string]$target.groupId }
        $all = Get-AllTargetInfo $targetType -Type
        if ($all) { $mode = 'include'; $groupId = $all.Name }
        else {
        $mode = switch -Wildcard ($targetType) {
            '*exclusionGroupAssignmentTarget' { 'exclude'; break }
            '*groupAssignmentTarget'          { 'include'; break }
            default                           { $null }
        }
        }
        if (-not $mode -or -not $groupId) {
            $others.Add("[$intent] $(($targetType -replace '^#?microsoft\.graph\.', '') -replace 'AssignmentTarget$', '')")
            continue
        }
        $name = $groupId
        if ($all) { $name = $all.Name }
        # A real group named like a built-in target ("[All users]") keeps its ID - read as the name, it would compare as
        # Intune's All users target, and a send would assign the app to every user.
        if (-not $all -and $GroupNameById -and $GroupNameById.Contains($groupId) -and $GroupNameById[$groupId] -and -not (Get-AllTargetInfo ([string]$GroupNameById[$groupId]))) { $name = [string]$GroupNameById[$groupId] }
        # The assignment filter, by name where it's known (its id otherwise).
        $filterId = if ($target -is [System.Collections.IDictionary]) { [string]$target['deviceAndAppManagementAssignmentFilterId'] } else { [string]$target.deviceAndAppManagementAssignmentFilterId }
        $filterType = if ($target -is [System.Collections.IDictionary]) { [string]$target['deviceAndAppManagementAssignmentFilterType'] } else { [string]$target.deviceAndAppManagementAssignmentFilterType }
        $filter = ''
        if ($mode -eq 'include' -and $filterId -and $filterId -ne '00000000-0000-0000-0000-000000000000' -and $filterType -in 'include', 'exclude') {
            $filterName = $filterId
            if ($FilterNameById -and $FilterNameById.Contains($filterId) -and $FilterNameById[$filterId]) { $filterName = [string]$FilterNameById[$filterId] }
            $filter = "$($filterType):$filterName"
        }
        $entries.Add([pscustomobject]@{ Intent = $intent; Mode = $mode; Group = $name; GroupId = $groupId; Filter = $filter; Key = (Get-AssignmentKey $intent $mode $name $filter) })
    }
    if ($OtherTargets) { $OtherTargets.Value = $others.ToArray() }
    # $null for an app with no assignments in Intune - see
    # Get-DesiredAssignmentEntries' own note on why that is left alone.
    return $entries.ToArray()
}

function Global:Format-AssignmentLabel {
    # "[required] SG-Sales" / "[required] EXCLUDE SG-Contractors"
    param($Entry)
    if ($Entry.Mode -eq 'exclude') { return "[$($Entry.Intent)] EXCLUDE $($Entry.Group)" }
    if ($Entry.Filter) {
        $f = ([string]$Entry.Filter) -split ':', 2
        return "[$($Entry.Intent)] $($Entry.Group) (filter: $(if ($f[0] -eq 'exclude') { 'not ' } else { '' })$($f[1]))"
    }
    return "[$($Entry.Intent)] $($Entry.Group)"
}

function Global:Get-AssignmentDiff {
    <#
      What has to change to get from $Current to $Desired, as the labels
      the preview and the log show. Same intent+mode+group on both sides
      means no change.
    #>
    param($Current, $Desired)
    # Dropped before anything indexes by .Key. A $null entry's .Key is
    # itself $null, and a hashtable assignment with a null key throws
    # "Index operation failed; the array index evaluated to null" - which
    # is how one app with no assignments used to take down the whole
    # multi-app preview, since a single worker's error aborts the run.
    # Both producers above now keep empty sets empty, but this is the
    # place the failure actually surfaced, and it is handed to the
    # embedded scripts as text where a null can arrive from a config file
    # rather than from these functions. Producers above deliberately still
    # return $null for an empty set - see their own notes.
    $currentEntries = @(@($Current) | Where-Object { $_ -and $_.Key })
    $desiredEntries = @(@($Desired) | Where-Object { $_ -and $_.Key })

    $currentByKey = @{}
    foreach ($entry in $currentEntries) { $currentByKey[$entry.Key] = $entry }
    $desiredByKey = @{}
    foreach ($entry in $desiredEntries) { $desiredByKey[$entry.Key] = $entry }

    $toAdd = @($desiredEntries | Where-Object { -not $currentByKey.ContainsKey($_.Key) } | ForEach-Object { Format-AssignmentLabel $_ })
    $toRemove = @($currentEntries | Where-Object { -not $desiredByKey.ContainsKey($_.Key) } | ForEach-Object { Format-AssignmentLabel $_ })
    return [pscustomobject]@{ ToAdd = @($toAdd | Sort-Object); ToRemove = @($toRemove | Sort-Object) }
}

function Global:New-AppAssignmentBody {
    <#
      The body of an app's /assign call, from the desired entries and a
      group-name -> id lookup. A group with no id known is skipped (the
      caller creates or resolves them first). Sending this replaces the
      app's whole assignment list, which is why the entries have to be
      complete, exclusions included. -RequiredSettings: assignment settings
      (install deadline, restart grace period, notifications) for every
      Required inclusion - $null sends none, Intune's defaults.
    #>
    param($Entries, $GroupIdByName, $RequiredSettings = $null,
        # Settings for every Available inclusion (a release: auto-update the superseded version) - $null sends none.
        $AvailableSettings = $null,
        # The app's assignments in Intune now: an inclusion kept as it is (same intent and group) keeps its settings -
        # a release's install deadline, restart grace period or Company Portal auto-update - instead of losing them.
        $CurrentAssignments = $null,
        # Assignment filter name -> id, for entries with a filter (one whose id isn't known is sent without it - the caller checks first).
        $FilterIdByName = $null,
        # What the device shows for a Required install (2.38.109): showAll, showReboot or hideAll - set on every Required
        # inclusion, also one kept as it is. Empty: as it is (a new one gets Intune's default, show all).
        [string]$Notifications = '')
    $notif = if ($Notifications -cin 'showAll', 'showReboot', 'hideAll') { $Notifications } else { '' }
    # A copy of settings as an ordered table, with -Notifications in it (the rest - a deadline, a grace period - as it was).
    $withNotif = {
        param($s)
        $o = [ordered]@{}
        if ($s -is [System.Collections.IDictionary]) { foreach ($k in @($s.Keys)) { $o[[string]$k] = $s[$k] } }
        elseif ($s) { foreach ($p in @($s.PSObject.Properties)) { $o[$p.Name] = $p.Value } }
        if (-not $o.Contains('@odata.type')) { $o['@odata.type'] = '#microsoft.graph.win32LobAppAssignmentSettings' }
        $o['notifications'] = $notif
        $o
    }
    $keep = @{}
    foreach ($c in @($CurrentAssignments)) {
        if (-not $c -or -not $c.target -or -not $c.settings) { continue }
        if ([string]$c.target.'@odata.type' -like '*exclusion*') { continue }
        $cAll = Get-AllTargetInfo ([string]$c.target.'@odata.type') -Type
        $cKey = if ($cAll) { $cAll.Name } else { [string]$c.target.groupId }
        $keep["$([string]$c.intent)|$cKey".ToLowerInvariant()] = $c.settings
    }
    $assignments = @(@($Entries) | ForEach-Object {
        # Same null-entry guard as Get-AssignmentDiff, and it matters more
        # here: this is the body of the call that REPLACES an app's whole
        # assignment list, and Hashtable.Contains($null) throws outright.
        if (-not $_ -or -not $_.Group) { return }
        $groupId = $null
        $all = Get-AllTargetInfo ([string]$_.Group)
        if ($all) {
            # All users / All devices: no group id, and never an exclusion.
            if ($_.Mode -eq 'exclude') { return }
            $groupId = $all.Name
            $target = @{ "@odata.type" = $all.Type }
        }
        else {
            if ($GroupIdByName -and $GroupIdByName.Contains($_.Group)) { $groupId = [string]$GroupIdByName[$_.Group] }
            if (-not $groupId) { return }
            $targetType = if ($_.Mode -eq 'exclude') { "#microsoft.graph.exclusionGroupAssignmentTarget" } else { "#microsoft.graph.groupAssignmentTarget" }
            $target = @{ "@odata.type" = $targetType; groupId = $groupId }
        }
        if ($_.Mode -ne 'exclude' -and $_.Filter) {
            $f = ([string]$_.Filter) -split ':', 2
            if ($FilterIdByName -and $FilterIdByName.Contains($f[1]) -and $FilterIdByName[$f[1]]) {
                $target.deviceAndAppManagementAssignmentFilterId = [string]$FilterIdByName[$f[1]]
                $target.deviceAndAppManagementAssignmentFilterType = $f[0]
            }
        }
        $one = @{
            "@odata.type" = "#microsoft.graph.mobileAppAssignment"
            intent        = $_.Intent
            target        = $target
        }
        if ($RequiredSettings -and $_.Intent -eq 'required' -and $_.Mode -ne 'exclude') { $one.settings = $RequiredSettings }
        if ($AvailableSettings -and $_.Intent -eq 'available' -and $_.Mode -ne 'exclude') { $one.settings = $AvailableSettings }
        if (-not $one.Contains('settings') -and $_.Mode -ne 'exclude') { $k = "$($_.Intent)|$groupId".ToLowerInvariant(); if ($keep.ContainsKey($k)) { $one.settings = $keep[$k] } }
        if ($notif -and $_.Intent -eq 'required' -and $_.Mode -ne 'exclude') {
            if ($one.Contains('settings')) { $one.settings = & $withNotif $one.settings }
            # None kept and the default wanted: none sent - as before.
            elseif ($notif -ne 'showAll') { $one.settings = [ordered]@{ '@odata.type' = '#microsoft.graph.win32LobAppAssignmentSettings'; notifications = $notif; deliveryOptimizationPriority = 'notConfigured'; installTimeSettings = $null; restartSettings = $null } }
        }
        $one
    })
    return @{ mobileAppAssignments = @($assignments) }
}

function Global:Get-AssignmentNotificationDiff {
    <#
      Pure (2.38.109): the Required inclusions in Intune (-CurrentAssignments, as Graph gives them) that stay and show
      something else on the device than -Notifications - as labels "[required] SG-X: notifications Show all (Intune:
      Hide all)". An assignment without settings shows all (Intune's default). Also @{ Labels; Intune } - Intune: the one
      value Intune has on all of them, or '' when they differ.
    #>
    param($CurrentAssignments, $CurrentEntries, $DesiredEntries, [string]$Notifications)
    $out = @{ Labels = @(); Intune = '' }
    if ($Notifications -cnotin 'showAll', 'showReboot', 'hideAll') { return $out }
    $words = @{ showAll = 'Show all'; showReboot = 'Only restarts'; hideAll = 'Hide all' }
    $wanted = @{}
    foreach ($d in @(@($DesiredEntries) | Where-Object { $_ -and $_.Key -and $_.Intent -eq 'required' -and $_.Mode -ne 'exclude' })) { $wanted[$d.Key] = $true }
    $labels = New-Object System.Collections.Generic.List[string]; $seen = New-Object System.Collections.Generic.List[string]
    foreach ($c in @($CurrentAssignments)) {
        if (-not $c -or -not $c.target -or [string]$c.intent -ne 'required' -or [string]$c.target.'@odata.type' -like '*exclusion*') { continue }
        $cAll = Get-AllTargetInfo ([string]$c.target.'@odata.type') -Type
        $gid = if ($cAll) { $cAll.Name } else { [string]$c.target.groupId }
        $entry = @(@($CurrentEntries) | Where-Object { $_ -and $_.Intent -eq 'required' -and $_.Mode -eq 'include' -and [string]$_.GroupId -eq $gid }) | Select-Object -First 1
        if (-not $entry -or -not $wanted.ContainsKey($entry.Key)) { continue }
        $has = [string]$(if ($c.settings) { $c.settings.notifications }); if ($has -cnotin 'showAll', 'showReboot', 'hideAll') { $has = 'showAll' }
        $seen.Add($has)
        if ($has -ne $Notifications) { $labels.Add("[required] $($entry.Group): notifications $($words[$Notifications]) (Intune: $($words[$has]))") }
    }
    $u = @($seen | Select-Object -Unique)
    $out.Labels = @($labels | Sort-Object); $out.Intune = $(if ($u.Count -eq 1) { [string]$u[0] } else { '' })
    return $out
}

function Global:Get-AssignmentVerifyResult {
    <#
      Pure (2.80.52): an app's assignments as Intune has them (-Assignments, as Graph gives them) against the catalog's
      groups, filter and notifications. Same: nothing a send would change (and no target the catalog can't hold).
      Outside: not the same, and not what was last sent from here either (-LastSent: the r/a/u/x/f/fm values noted at
      that send) - changed in Intune. Without a note of the last send, nothing is said to be changed outside.
    #>
    param($App, $Assignments, $GroupNameById, $FilterNameById, [string]$Notifications, $LastSent)
    $other = @()
    $current = @(ConvertTo-CurrentAssignmentEntries -Assignments @($Assignments) -GroupNameById $GroupNameById -OtherTargets ([ref]$other) -FilterNameById $FilterNameById)
    $desired = @(Get-DesiredAssignmentEntries -RequiredGroups @($App.requiredFor) -AvailableGroups @($App.availableFor) -UninstallGroups @($App.uninstallFor) -ExcludeGroups @($App.excludeFor) -FilterName ([string]$App.assignmentFilter) -FilterMode ([string]$App.assignmentFilterMode))
    $diff = Get-AssignmentDiff -Current $current -Desired $desired
    $notif = Get-AssignmentNotificationDiff -CurrentAssignments @($Assignments) -CurrentEntries $current -DesiredEntries $desired -Notifications $Notifications
    $same = -not @($diff.ToAdd).Count -and -not @($diff.ToRemove).Count -and -not @($notif.Labels).Count -and -not @($other).Count
    $outside = $false
    if (-not $same -and $LastSent) {
        $wasDesired = @(Get-DesiredAssignmentEntries -RequiredGroups @($LastSent.r) -AvailableGroups @($LastSent.a) -UninstallGroups @($LastSent.u) -ExcludeGroups @($LastSent.x) -FilterName ([string]$LastSent.f) -FilterMode ([string]$LastSent.fm))
        $d2 = Get-AssignmentDiff -Current $current -Desired $wasDesired
        $outside = [bool](@($d2.ToAdd).Count -or @($d2.ToRemove).Count)
    }
    return [pscustomobject]@{ Same = [bool]$same; Outside = $outside; ToAdd = @($diff.ToAdd); ToRemove = @($diff.ToRemove); Notifications = @($notif.Labels); Other = @($other) }
}

function Global:Get-UnresolvedAssignmentGroups {
    <#
      Pure (2.38.13): the groups among -Entries that have no ID in -GroupIdByName (All users / All devices need none).
      New-AppAssignmentBody leaves such an entry out - and since sending REPLACES the app's whole assignment list,
      that would quietly remove the group's assignment (or every assignment, when none was found). The steps check
      this first and change nothing instead.
    #>
    param($Entries, $GroupIdByName)
    return @(@($Entries) | Where-Object { $_ -and $_.Group -and -not (Get-AllTargetInfo ([string]$_.Group)) -and -not ($GroupIdByName -and $GroupIdByName.Contains($_.Group) -and $GroupIdByName[$_.Group]) } |
        ForEach-Object { [string]$_.Group } | Select-Object -Unique)
}

function Global:Get-AssignmentScriptHelpers {
    # The functions above as script text, for the embedded scripts' own
    # runs - same approach as Get-GraphLogScriptHelpers.
    $names = @(
        'Get-AllTargetInfo', 'Get-AssignmentKey', 'Get-DesiredAssignmentEntries', 'ConvertTo-CurrentAssignmentEntries',
        'Format-AssignmentLabel', 'Get-AssignmentDiff', 'New-AppAssignmentBody', 'Get-AssignmentNotificationDiff', 'Get-UnresolvedAssignmentGroups'
    )
    $parts = New-Object System.Collections.Generic.List[string]
    foreach ($name in $names) {
        $parts.Add("function global:$name {`n$((Get-Command $name).ScriptBlock.ToString())`n}")
    }
    return ($parts -join "`n`n")
}
