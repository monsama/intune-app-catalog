<#
.SYNOPSIS
    Targeted, single-app version of the bulk group-assignment step: ensures
    the Entra ID groups an app's requiredFor/
    availableFor/uninstallFor reference actually exist, then sets that ONE
    app's Intune assignments to match exactly - Required, Available, and
    Uninstall. Does not touch group membership or any other app.
.DESCRIPTION
    Reads a JSON config (written by the GUI) with the app's Intune App ID and
    its three group-name lists. For each distinct group name across all three
    lists, creates a Microsoft 365 security group with that display name if
    one doesn't already exist (idempotent - existing groups are left alone).
    Then replaces the app's assignment list in Intune with exactly the groups
    named, one assignment per group per intent.
    Writes a result JSON (success/groupsCreated/error) to -OutputResultPath.
#>
param(
    [Parameter(Mandatory=$true)]
    [string]$ConfigPath
)

$ErrorActionPreference = "Stop"
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
[System.Net.ServicePointManager]::Expect100Continue = $false

function Write-Step {
    param([string]$Text)
    Write-Host ""
    Write-Host "=== $Text ===" -ForegroundColor Cyan
}

function Write-Result {
    param([bool]$Success, [int]$GroupsCreated, [string]$ErrorMessage)
    $result = [pscustomobject]@{
        success       = $Success
        groupsCreated = $GroupsCreated
        error         = $ErrorMessage
    }
    $result | ConvertTo-Json | Set-Content -LiteralPath $Config.OutputResultPath -Encoding UTF8
}

function Get-HttpErrorDetail {
    param($ErrorRecord)
    $detail = $ErrorRecord.ErrorDetails.Message
    if ($detail) { return $detail }
    try {
        if ($ErrorRecord.Exception.Response) {
            $stream = $ErrorRecord.Exception.Response.GetResponseStream()
            $reader = New-Object System.IO.StreamReader($stream)
            $body = $reader.ReadToEnd()
            $reader.Close()
            if ($body) { return $body }
        }
    } catch { }
    return $null
}

# Turns Graph's raw "An inclusion intent already exists for group id: ..."
# error (thrown when the SAME group ends up in the assignment body with more
# than one intent - required/available/uninstall are all "inclusion"
# intents, and Intune only allows one per group per app, same restriction
# the admin console itself enforces) into something the user can actually
# act on: which group, in plain catalog terms, and what to go fix. Falls
# through to the raw message unchanged for any other kind of failure -
# this only recognizes this one specific, previously-confirmed error shape.
function Get-FriendlyAssignError {
    param([string]$RawError, [string]$AppName, [hashtable]$GroupNameById)
    if ($RawError -match "inclusion intent already exists for group id: '([0-9a-fA-F-]{36})'") {
        $gid = $Matches[1]
        $gName = if ($GroupNameById.ContainsKey($gid)) { $GroupNameById[$gid] } else { $gid }
        return "Intune rejected the assignment for `"$AppName`": the group `"$gName`" is set in more than one of Required/Available/Uninstall for this app, and Intune only allows ONE assignment intent per group per app. Open `"$AppName`" in Edit app, remove `"$gName`" from all but one of those three lists, then try again.`n`n(Raw Intune error: $RawError)"
    }
    return $RawError
}

function Invoke-GraphRequestDetailed {
    param(
        [Parameter(Mandatory=$true)][string]$Uri,
        [string]$Method = "GET",
        [string]$Body = $null,
        [string]$ContentType = "application/json",
        [Parameter(Mandatory=$true)][string]$StepDescription
    )
    $maxAttempts = 4
    for ($attempt = 1; $attempt -le $maxAttempts; $attempt++) {
        try {
            $graphTimer = [System.Diagnostics.Stopwatch]::StartNew()
            if ($Body) {
                $graphResult = Invoke-MgGraphRequest -Uri $Uri -Method $Method -Body $Body -ContentType $ContentType -ErrorAction Stop
            }
            else {
                $graphResult = Invoke-MgGraphRequest -Uri $Uri -Method $Method -ErrorAction Stop
            }
            # [GRAPH] log line / read summary - see GraphLog.ps1 (absent when run on its own)
            if (Get-Command Write-GraphRequestLog -ErrorAction SilentlyContinue) { Write-GraphRequestLog -Method $Method -Uri $Uri -Milliseconds $graphTimer.ElapsedMilliseconds }
            return $graphResult
        }
        catch {
            # Graph rate-limits (429) or has brief service hiccups (503) far
            # more often during bulk operations working through many items
            # in a row than on a single one-off call - retrying with
            # backoff instead of immediately failing the whole run on the
            # first blip. Detected from the exception TEXT rather than a
            # structured status-code property, since this cmdlet's own
            # exceptions have already been confirmed elsewhere in this app
            # to carry the status as readable text (e.g. "BadRequest (Bad
            # Request)") rather than a reliably-populated .Response object.
            $isThrottled = $_.Exception.Message -match '429|TooManyRequests|Too Many Requests'
            $isTransient = $_.Exception.Message -match '502|503|504|BadGateway|Bad Gateway|ServiceUnavailable|Service Unavailable|GatewayTimeout|Gateway Timeout'
            # 429 always means the request was rejected BEFORE any
            # processing happened, so retrying it is always safe. 503 is
            # different specifically for POST - the server may have already
            # created the resource before the response was lost in transit,
            # and retrying could then create a duplicate (a second app
            # registration, a second group, etc). GET/PUT/PATCH/DELETE don't
            # have this risk, since repeating them with the same body
            # produces the same end state no matter how many times it's
            # applied.
            $safeToRetryTransient = $isTransient -and $Method -ne "POST"
            if (($isThrottled -or $safeToRetryTransient) -and $attempt -lt $maxAttempts) {
                $waitSeconds = $attempt * $attempt * 3   # 3s, 12s, 27s
                $reason = if ($isThrottled) { "Rate-limited" } else { "Service temporarily unavailable" }
                Write-Host "  [!] $reason - waiting ${waitSeconds}s before retry $($attempt+1)/$maxAttempts..." -ForegroundColor Yellow
                Start-Sleep -Seconds $waitSeconds
                continue
            }
            $detail = Get-HttpErrorDetail -ErrorRecord $_
            if (Get-Command Write-GraphRequestLog -ErrorAction SilentlyContinue) { Write-GraphRequestLog -Method $Method -Uri $Uri -Milliseconds $graphTimer.ElapsedMilliseconds -ErrorText $_.Exception.Message -Detail $detail }
            $msg = "$StepDescription failed [$Method $Uri]: $($_.Exception.Message)"
            if ($detail) { $msg += "`nResponse body: $detail" }
            throw $msg
        }
    }
}

Write-Step "Loading configuration"
if (-not (Test-Path -LiteralPath $ConfigPath)) {
    Write-Host "[FAILED] Config file not found: $ConfigPath" -ForegroundColor Red
    exit 1
}
$Config = Get-Content -LiteralPath $ConfigPath -Raw -Encoding UTF8 | ConvertFrom-Json
# The App ID goes into Graph addresses as is - only a GUID (see DeleteApp.ps1).
$parsedAppId = [guid]::Empty
if (-not [guid]::TryParse([string]$Config.AppId, [ref]$parsedAppId)) {
    Write-Host "[FAILED] '$($Config.AppId)' isn't an Intune App ID (a GUID) - nothing was assigned." -ForegroundColor Red
    exit 1
}
$Config.AppId = $parsedAppId.ToString()
Write-Host "  App ID: $($Config.AppId)" -ForegroundColor Gray
Write-Host "  Required groups : $(@($Config.RequiredGroups).Count)" -ForegroundColor Gray
Write-Host "  Available groups: $(@($Config.AvailableGroups).Count)" -ForegroundColor Gray
Write-Host "  Uninstall groups: $(@($Config.UninstallGroups).Count)" -ForegroundColor Gray
Write-Host "  Excluded groups : $(@($Config.ExcludeGroups).Count)" -ForegroundColor Gray

try {
    Write-Step "Connecting to Microsoft Graph (app-only, certificate)"
    if (-not $Config.TenantId -or -not $Config.ClientId -or -not $Config.CertificateThumbprint) {
        throw "No Graph connection is configured. Set up the connection in the app's Settings (Tenant ID, Client ID, certificate) first."
    }
    Import-Module Microsoft.Graph.Authentication -ErrorAction Stop
    $ctx = Get-MgContext -ErrorAction SilentlyContinue
    if ($null -eq $ctx -or $ctx.AuthType -ne 'AppOnly' -or $ctx.ClientId -ne $Config.ClientId) {
        Connect-MgGraph -TenantId $Config.TenantId -ClientId $Config.ClientId `
            -CertificateThumbprint $Config.CertificateThumbprint -NoWelcome -ErrorAction Stop
    }
    Write-Host "  [OK] Connected." -ForegroundColor Green

    # ---- Ensure every referenced group exists ----
    Write-Step "Ensuring groups exist"
    # The shared assignment logic (Assignments.ps1) is dot-sourced into this
    # process by the step runner - without it, exclusions would be
    # silently dropped, which would unassign people instead of excluding them.
    if (-not (Get-Command Get-DesiredAssignmentEntries -ErrorAction SilentlyContinue)) {
        throw "This script is missing the shared assignment helpers. Run it from the app (it supplies them), not on its own."
    }
    $desiredEntries = Get-DesiredAssignmentEntries -RequiredGroups @($Config.RequiredGroups) -AvailableGroups @($Config.AvailableGroups) `
        -UninstallGroups @($Config.UninstallGroups) -ExcludeGroups @($Config.ExcludeGroups) -FilterName ([string]$Config.FilterName) -FilterMode ([string]$Config.FilterMode)
    # The assignment filter, looked up by name - only when the app has one
    # (reading filters needs DeviceManagementConfiguration.Read.All).
    $filterIdByName = @{}; $filterNameById = @{}
    if (([string]$Config.FilterName).Trim()) {
        Write-Step "Looking up the assignment filter"
        $filterUri = "https://graph.microsoft.com/beta/deviceManagement/assignmentFilters?`$select=id,displayName"
        while ($filterUri) {
            $fl = Invoke-GraphRequestDetailed -Uri $filterUri -Method GET -StepDescription "Read assignment filters"
            foreach ($f in @($fl.value)) { $filterIdByName[[string]$f.displayName] = [string]$f.id; $filterNameById[[string]$f.id] = [string]$f.displayName }
            $filterUri = [string]$fl.'@odata.nextLink'
        }
        if (-not $filterIdByName.Contains(([string]$Config.FilterName).Trim())) {
            throw "The assignment filter '$(([string]$Config.FilterName).Trim())' doesn't exist in Intune. Nothing was assigned. Pick another in the app's Assignments, or create it in Intune (Tenant administration > Filters)."
        }
    }
    $allGroupNames = @(@($desiredEntries | ForEach-Object { $_.Group }) | Select-Object -Unique)
    $groupIdByName = @{}
    $createdCount = 0
    # Creating Entra ID groups is fine when the user came here to manage
    # assignments and can see it happening. It is NOT fine as a side effect
    # of a deploy: a typo in a group name would quietly create a real
    # directory object named after the typo. The deploy path therefore sets
    # this to false and gets told what is missing instead.
    #
    # Absent means true, so a caller's config - which
    # does not set it - keeps behaving exactly as before.
    $createMissingGroups = $true
    if ($null -ne $Config.PSObject.Properties['CreateMissingGroups']) {
        $createMissingGroups = [bool]$Config.CreateMissingGroups
    }
    $missingGroupNames = New-Object System.Collections.Generic.List[string]

    foreach ($groupName in $allGroupNames) {
        if ([string]::IsNullOrWhiteSpace($groupName)) { continue }
        # All users / All devices are Intune's own targets, not Entra groups - nothing to look up or create.
        if (Get-AllTargetInfo $groupName) { Write-Host "  [=] Built in: $groupName" -ForegroundColor DarkGray; continue }
        $escapedName = $groupName.Replace("'", "''")
        # The filter VALUE must be percent-encoded, not just quote-escaped -
        # a raw & (e.g. in "Deploy I&O Workplace") gets parsed by the server
        # as a query-string separator otherwise, silently truncating the
        # filter clause mid-value and producing a confusing 400 error.
        $encodedFilter = [Uri]::EscapeDataString("displayName eq '$escapedName'")
        # A group the catalog knows by its Entra ID (checked just before this step: still that name) - no lookup by name.
        if ($Config.GroupIds -and $Config.GroupIds.PSObject.Properties[$groupName]) {
            $groupIdByName[$groupName] = [string]$Config.GroupIds.PSObject.Properties[$groupName].Value
            Write-Host "  [=] Exists: $groupName (by its ID)" -ForegroundColor DarkGray
            continue
        }
        $existing = Invoke-GraphRequestDetailed -Uri "https://graph.microsoft.com/v1.0/groups?`$filter=$encodedFilter&`$select=id,displayName" -Method GET -StepDescription "Look up group '$groupName'"
        # 2.63.0: a group made a moment ago (Standard groups, the step before) can take a minute to be found by its name -
        # Entra ID copies it to its search after it can be read by its ID. Asked again for up to a minute before it counts
        # as missing (it failed as "missing" 8 seconds after it was made).
        for ($try = 1; -not ($existing.value -and @($existing.value).Count) -and -not $createMissingGroups -and $try -le 6; $try++) {
            Write-Host "  ... $groupName not found by its name yet - Entra ID may still be copying a new group (attempt $try/6)" -ForegroundColor DarkGray
            # Not waited for in the app's Graph test mode (its answers don't change).
            Start-Sleep -Seconds $(if ($env:INTUNE_CATALOG_TEST_GRAPH) { 0 } else { 10 })
            $existing = Invoke-GraphRequestDetailed -Uri "https://graph.microsoft.com/v1.0/groups?`$filter=$encodedFilter&`$select=id,displayName" -Method GET -StepDescription "Look up group '$groupName'"
        }
        # Two groups of the same name: which one is meant can't be told - an assignment never goes to a look-alike.
        if (@($existing.value).Count -gt 1) { throw "There are $(@($existing.value).Count) groups named '$groupName' in Entra ID - rename one of them (Entra admin center), then send again." }
        if ($existing.value -and @($existing.value).Count -gt 0) {
            $groupIdByName[$groupName] = @($existing.value)[0].id
            Write-Host "  [=] Exists: $groupName" -ForegroundColor DarkGray
        }
        elseif (-not $createMissingGroups) {
            # Collected, not thrown on straight away: one round trip should
            # name every group that has to be created, not send the user
            # back and forth once per name.
            $missingGroupNames.Add($groupName)
            Write-Host "  [!] Missing in Entra ID: $groupName" -ForegroundColor Yellow
        }
        else {
            $mailNickname = ($groupName -replace '[^a-zA-Z0-9]', '')
            if ($mailNickname.Length -gt 60) { $mailNickname = $mailNickname.Substring(0, 60) }
            if ([string]::IsNullOrWhiteSpace($mailNickname)) { $mailNickname = "grp" + (Get-Random -Minimum 1000 -Maximum 9999) }
            $groupBody = @{
                displayName     = $groupName
                mailEnabled     = $false
                mailNickname    = $mailNickname
                securityEnabled = $true
                "@odata.type"   = "#microsoft.graph.group"
            } | ConvertTo-Json -Depth 5
            $newGroup = Invoke-GraphRequestDetailed -Uri "https://graph.microsoft.com/v1.0/groups" -Method POST -Body $groupBody -StepDescription "Create group '$groupName'"
            $groupIdByName[$groupName] = $newGroup.id
            $createdCount++
            Write-Host "  [+] Created: $groupName" -ForegroundColor Green
        }
    }

    # Nothing has been changed in Intune at this point, so stopping here
    # leaves the app exactly as the deploy left it - assigned to nothing
    # yet, rather than assigned to some of what was asked for.
    if ($missingGroupNames.Count -gt 0) {
        throw ("These group(s) are in the catalog but do not exist in Entra ID: $($missingGroupNames.ToArray() -join ', '). " +
               "Nothing was assigned. Create them (or fix the names in the app), then use `"Push groups to Intune...`" - " +
               "that does create missing groups, because there you can see it happen.")
    }

    # ---- Show current assignments before changing anything ----
    Write-Step "Checking current assignments (before making any change)"
    # Every page (2.38.34): a list Graph splits would otherwise be read in part - and sending it back replaces the whole list.
    $currentAssignments = Invoke-GraphRequestDetailed -Uri "https://graph.microsoft.com/beta/deviceAppManagement/mobileApps/$($Config.AppId)/assignments" -Method GET -StepDescription "Get current assignments"
    $pagedAll = @($currentAssignments.value); $pagedNext = [string]$currentAssignments.'@odata.nextLink'
    while ($pagedNext) { $pagedPage = Invoke-GraphRequestDetailed -Uri $pagedNext -Method GET -StepDescription "Get current assignments (next page)"; $pagedAll += @($pagedPage.value); $pagedNext = [string]$pagedPage.'@odata.nextLink' }
    $currentAssignments = [pscustomobject]@{ value = $pagedAll }
    $currentGroupNameById = @{}
    foreach ($a in @($currentAssignments.value)) {
        $gid = $a.target.groupId
        if (-not $gid -or $currentGroupNameById.Contains($gid)) { continue }
        try {
            $groupInfo = Invoke-GraphRequestDetailed -Uri "https://graph.microsoft.com/v1.0/groups/$gid`?`$select=displayName" -Method GET -StepDescription "Resolve current assignment's group name"
            if ($groupInfo.displayName) { $currentGroupNameById[$gid] = $groupInfo.displayName }
        } catch { }
    }
    $otherTargets = @()
    $currentEntries = ConvertTo-CurrentAssignmentEntries -Assignments @($currentAssignments.value) -GroupNameById $currentGroupNameById -OtherTargets ([ref]$otherTargets) -FilterNameById $filterNameById
    foreach ($entry in $currentEntries) { Write-Host "  currently: $(Format-AssignmentLabel $entry)" -ForegroundColor Gray }
    foreach ($other in $otherTargets) {
        # All devices / All users can't be expressed in the catalog, and this
        # call replaces the whole list - so say plainly that it goes away.
        Write-Host "  currently: $other - WILL BE REMOVED (this app's catalog has no way to express that target)" -ForegroundColor Yellow
    }
    if (@($currentAssignments.value).Count -eq 0) {
        Write-Host "  (no existing assignments on this app)" -ForegroundColor Gray
    }

    # Blank/whitespace entries skipped here, same as the group-creation loop
    # above already skips them ([string]::IsNullOrWhiteSpace($groupName)) -
    # left in, a blank would become a real key in $newGroupSet and show up
    # in $toAdd below (Preview promising "will add" for it), but never gets
    # an actual assignment built later since $groupIdByName only ever has
    # entries for groups that were actually looked up/created, silently
    # under-delivering what Preview said would happen.


    # Diffs on INTENT too, not just presence of the name - a group that's
    # currently "required" but the catalog now wants "available" (moving a
    # group between Required/Available/Uninstall is a normal, supported
    # catalog edit) is a real change: Graph doesn't offer an in-place
    # "change this assignment's intent" - it's remove-the-old-intent,
    # add-the-new-one. Missing the intent check here used to make that
    # exact case invisible: same name present in both sets meant it was
    # counted as neither toAdd nor toRemove, so the diff (and this app's
    # own $btnApply gate in the GUI, which enables only when either count
    # is nonzero) silently reported "no change" even though Intune still
    # had the group under the OLD intent.
    $diff = Get-AssignmentDiff -Current $currentEntries -Desired $desiredEntries
    $toRemove = @($diff.ToRemove)
    $toAdd = @($diff.ToAdd)
    if ($toRemove.Count -gt 0) {
        Write-Host "  WILL BE REMOVED:" -ForegroundColor Yellow
        foreach ($label in $toRemove) { Write-Host "    - $label" -ForegroundColor Yellow }
    }
    if ($toAdd.Count -gt 0) {
        Write-Host "  WILL BE ADDED:" -ForegroundColor Green
        foreach ($label in $toAdd) { Write-Host "    + $label" -ForegroundColor Green }
    }
    if ($toRemove.Count -eq 0 -and $toAdd.Count -eq 0) {
        Write-Host "  No change - current assignments already match." -ForegroundColor Gray
    }

    # ---- Build and apply the assignment list for this app only ----
    Write-Step "Setting assignments for this app"
    # Plain array, not a List<T> - matches the pattern already used successfully
    # for dependency relationships later in this script. Avoids any ambiguity
    # ConvertTo-Json or Graph's own deserialization might have with a
    # System.Collections.Generic.List[object] specifically.
    #
    # Built from exactly the entries the preview above showed
    # (Get-DesiredAssignmentEntries), which is also what guarantees one
    # entry per group per intent: a group listed in more than one of
    # Required/Available/Uninstall used to produce TWO entries for the same
    # groupId, which Graph's /assign endpoint rejects outright ("An
    # inclusion intent already exists for group id: ..."), failing the
    # ENTIRE app's assignment even though the preview had reported "no
    # change".
    # 2.38.13: every group must be in the body - a send replaces the whole list, so one left out loses its assignment.
    $unresolved = @(Get-UnresolvedAssignmentGroups -Entries $desiredEntries -GroupIdByName $groupIdByName)
    if ($unresolved.Count) { throw "These groups couldn't be found in Entra ID: $($unresolved -join ', '). Nothing was changed in Intune - sending without them would have removed their assignments. Check the names (Groups page), then send again." }
    $assignBodyObject = New-AppAssignmentBody -Entries $desiredEntries -GroupIdByName $groupIdByName -RequiredSettings $Config.RequiredSettings -AvailableSettings $Config.AvailableSettings -FilterIdByName $filterIdByName -Notifications ([string]$Config.Notifications) -CurrentAssignments @($currentAssignments.value)
    if ($Config.RequiredSettings) {
        $rs = $Config.RequiredSettings
        Write-Host ("  Required installs: " + $(if ($rs.installTimeSettings) { "deadline $($rs.installTimeSettings.deadlineDateTime) (UTC)" } else { 'as soon as possible' }) +
            $(if ($rs.restartSettings) { ", restart grace period $($rs.restartSettings.gracePeriodInMinutes) min" } else { '' }) + ", notifications: $(if ([string]$Config.Notifications) { [string]$Config.Notifications } else { $rs.notifications })" +
            $(if ($rs.deliveryOptimizationPriority -eq 'foreground') { ', downloaded in the foreground (fast track)' } else { '' })) -ForegroundColor Gray
    }
    $assignments = @($assignBodyObject.mobileAppAssignments)

    Write-Host "  Applying $($assignments.Count) assignment(s)..." -ForegroundColor Gray
    try {
        $assignBody = [string](@{ mobileAppAssignments = @($assignments) } | ConvertTo-Json -Depth 10)
    }
    catch {
        throw "Building the assignment request body failed: $($_.Exception.Message)"
    }
    try {
        Invoke-GraphRequestDetailed -Uri "https://graph.microsoft.com/beta/deviceAppManagement/mobileApps/$($Config.AppId)/assign" -Method POST -Body $assignBody -StepDescription "Assign app to groups" | Out-Null
    }
    catch {
        $groupNameById = @{}
        foreach ($name in $groupIdByName.Keys) { $groupNameById[$groupIdByName[$name]] = $name }
        throw (Get-FriendlyAssignError -RawError $_.Exception.Message -AppName $Config.AppName -GroupNameById $groupNameById)
    }
    Write-Host "  [OK] Assignments applied." -ForegroundColor Green

    Write-Step "Done"
    Write-Host "[OK] $($allGroupNames.Count) group(s) confirmed ($createdCount newly created), $($assignments.Count) assignment(s) applied to this app." -ForegroundColor Green
    Write-Result -Success $true -GroupsCreated $createdCount -ErrorMessage ""
    exit 0
}
catch {
    Write-Host ""
    Write-Host "[FAILED] $($_.Exception.Message)" -ForegroundColor Red
    Write-Result -Success $false -GroupsCreated 0 -ErrorMessage $_.Exception.Message
    exit 1
}

