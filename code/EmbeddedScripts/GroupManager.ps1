<#
.SYNOPSIS
    Ensures a security group exists (creating it if needed) and adds a set
    of members (users or groups, by Object ID) to it.
.DESCRIPTION
    Reads a JSON config (GroupName, MemberIds array, TenantId, ClientId,
    CertificateThumbprint). Idempotent: reuses the group if a group with
    that exact name already exists rather than creating a duplicate, and
    silently treats "already a member" as success rather than an error for
    each member. Writes a result JSON (success/error/groupId) to
    -OutputResultPath.

    Config.Mode selects an alternate one-off action instead of the default
    create-or-update-and-add-members flow above: "Delete" removes the group
    (looked up by GroupName), "DeleteMany" removes each of
    Config.GroupNames and keeps going when one of them fails, so a name
    that no longer exists doesn't abandon the rest of a confirmed list,
    "RemoveMember" removes Config.MemberId from
    Config.GroupId, and "Rename" PATCHes Config.GroupId's displayName to
    Config.NewGroupName - by ID, not by re-resolving GroupName, since the
    caller already has the ID from a prior Load/Search against the OLD
    name.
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
    param([bool]$Success, [string]$ErrorMessage, [string]$GroupId)
    $result = [pscustomobject]@{ success = $Success; error = $ErrorMessage; groupId = $GroupId }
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

function Invoke-GraphRequestDetailed {
    param(
        [Parameter(Mandatory=$true)][string]$Uri,
        [string]$Method = "GET",
        [string]$Body = $null,
        [string]$ContentType = "application/json",
        [Parameter(Mandatory=$true)][string]$StepDescription,
        # A 404 the caller expects (waiting for a new group to replicate):
        # no FAILED log line, the caller says "not visible yet" instead.
        [switch]$NotFoundExpected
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
            if ($NotFoundExpected -and $_.Exception.Message -match 'NotFound|\b404\b') { throw "$StepDescription : not found yet" }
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
if ($Config.Mode -eq "DeleteMany") {
    Write-Host "  Groups: $(@($Config.GroupNames).Count)" -ForegroundColor Gray
}
else {
    Write-Host "  Group: $($Config.GroupName)" -ForegroundColor Gray
    Write-Host "  Members to add: $(@($Config.MemberIds).Count)" -ForegroundColor Gray
}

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

    if ($Config.Mode -eq "Delete") {
        Write-Step "Finding group"
        $escapedName = $Config.GroupName.Replace("'", "''")
        $encodedFilter = [Uri]::EscapeDataString("displayName eq '$escapedName'")
        $existing = Invoke-GraphRequestDetailed -Uri "https://graph.microsoft.com/v1.0/groups?`$filter=$encodedFilter&`$select=id,displayName" -Method GET -StepDescription "Look up group"
        if (-not $existing.value -or $existing.value.Count -eq 0) {
            throw "No group named '$($Config.GroupName)' was found - nothing to delete."
        }
        if (@($existing.value).Count -gt 1) { throw "There are $(@($existing.value).Count) groups named '$($Config.GroupName)' in Entra ID - not deleted, as which one is meant can't be told. Delete the right one in the Entra admin center." }
        $groupId = @($existing.value)[0].id
        Write-Host "  Found: $($Config.GroupName) ($groupId)" -ForegroundColor Gray

        Write-Step "Deleting group"
        Invoke-GraphRequestDetailed -Uri "https://graph.microsoft.com/v1.0/groups/$groupId" -Method DELETE -StepDescription "Delete group" | Out-Null
        Write-Host "  [OK] Deleted from Entra ID." -ForegroundColor Green

        Write-Step "Done"
        Write-Result -Success $true -ErrorMessage "" -GroupId $groupId
        exit 0
    }

    if ($Config.Mode -eq "DeleteMany") {
        # One group failing doesn't stop the others: a name that no longer
        # exists, or one the app isn't allowed to touch, shouldn't silently
        # abandon the rest of a list the user already confirmed.
        $names = @($Config.GroupNames | Where-Object { $_ })
        Write-Host "  $($names.Count) group(s) to delete." -ForegroundColor Gray
        $deleted = 0
        $failed = New-Object System.Collections.Generic.List[string]
        foreach ($name in $names) {
            Write-Step "Deleting $name"
            try {
                $escapedName = ([string]$name).Replace("'", "''")
                $encodedFilter = [Uri]::EscapeDataString("displayName eq '$escapedName'")
                $existing = Invoke-GraphRequestDetailed -Uri "https://graph.microsoft.com/v1.0/groups?`$filter=$encodedFilter&`$select=id,displayName" -Method GET -StepDescription "Look up $name"
                if (-not $existing.value -or $existing.value.Count -eq 0) {
                    Write-Host "  [SKIPPED] No group named '$name' - nothing to delete." -ForegroundColor DarkGray
                    $failed.Add("$name (not found)")
                    continue
                }
                if (@($existing.value).Count -gt 1) { Write-Host "  [SKIPPED] $(@($existing.value).Count) groups are named '$name' - not deleted." -ForegroundColor Yellow; $failed.Add("$name (several groups of that name)"); continue }
                $gid = @($existing.value)[0].id
                Invoke-GraphRequestDetailed -Uri "https://graph.microsoft.com/v1.0/groups/$gid" -Method DELETE -StepDescription "Delete $name" | Out-Null
                Write-Host "  [OK] Deleted '$name'." -ForegroundColor Green
                $deleted++
            }
            catch {
                Write-Host "  [FAILED] '$name': $($_.Exception.Message)" -ForegroundColor Red
                $failed.Add("$name ($($_.Exception.Message))")
            }
        }
        Write-Step "Done"
        Write-Host "  Deleted $deleted of $($names.Count)." -ForegroundColor $(if ($failed.Count) { "Yellow" } else { "Green" })
        if ($failed.Count) {
            Write-Result -Success $false -ErrorMessage "Deleted $deleted of $($names.Count). Not deleted: $($failed -join '; ')" -GroupId ""
            exit 1
        }
        Write-Result -Success $true -ErrorMessage "" -GroupId ""
        exit 0
    }

    if ($Config.Mode -eq "RemoveMember") {
        Write-Step "Removing member from group"
        Invoke-GraphRequestDetailed -Uri "https://graph.microsoft.com/v1.0/groups/$($Config.GroupId)/members/$($Config.MemberId)/`$ref" -Method DELETE -StepDescription "Remove member" | Out-Null
        Write-Host "  [OK] Removed from group." -ForegroundColor Green
        Write-Step "Done"
        Write-Result -Success $true -ErrorMessage "" -GroupId $Config.GroupId
        exit 0
    }

    if ($Config.Mode -eq "Rename") {
        # By GroupId, not by looking the group up by its (old) name first -
        # the caller already resolved GroupId via a prior Load/Search
        # against the OLD name, so this stays correct even if that old name
        # is no longer unique or has already drifted.
        Write-Step "Renaming group"
        $renameBody = @{ displayName = $Config.NewGroupName } | ConvertTo-Json
        Invoke-GraphRequestDetailed -Uri "https://graph.microsoft.com/v1.0/groups/$($Config.GroupId)" -Method PATCH -Body $renameBody -ContentType "application/json" -StepDescription "Rename group" | Out-Null
        Write-Host "  [OK] Renamed to `"$($Config.NewGroupName)`" in Entra ID." -ForegroundColor Green
        Write-Step "Done"
        Write-Result -Success $true -ErrorMessage "" -GroupId $Config.GroupId
        exit 0
    }

    Write-Step "Ensuring group exists"
    $escapedName = $Config.GroupName.Replace("'", "''")
    $encodedFilter = [Uri]::EscapeDataString("displayName eq '$escapedName'")
    $existing = Invoke-GraphRequestDetailed -Uri "https://graph.microsoft.com/v1.0/groups?`$filter=$encodedFilter&`$select=id,displayName,description" -Method GET -StepDescription "Look up group"
    # Created from the app a moment ago and not yet found by name: Entra ID still copies it - look it up by its ID
    # rather than make a second group with the same name.
    if (@($existing.value).Count -eq 0 -and $Config.PSObject.Properties['GroupId'] -and $Config.GroupId) {
        for ($attempt = 1; $attempt -le 10 -and @($existing.value).Count -eq 0; $attempt++) {
            try {
                $byId = Invoke-GraphRequestDetailed -Uri "https://graph.microsoft.com/v1.0/groups/$($Config.GroupId)?`$select=id,displayName,description" -Method GET -StepDescription "Look up the new group" -NotFoundExpected
                if (([string]$byId.displayName).Trim() -ieq $Config.GroupName) { $existing = [pscustomobject]@{ value = @([pscustomobject]@{ id = $byId.id; displayName = $byId.displayName; description = $byId.description }) } }
                break
            }
            catch {
                if ($_.Exception.Message -notmatch 'not found yet') { throw }
                Write-Host "  ... the group created a moment ago isn't visible yet - Entra ID is still copying it (attempt $attempt/10)" -ForegroundColor DarkGray
                Start-Sleep -Seconds 2
            }
        }
        if (@($existing.value).Count -eq 0) { throw "The group '$($Config.GroupName)' was created a moment ago but Entra ID doesn't show it yet - try again in a minute (a second group with the same name was not made)." }
    }
    # Names aren't unique in Entra ID: with two of the same name, which one is meant can't be told - nothing is changed.
    if (@($existing.value).Count -gt 1) { throw "There are $(@($existing.value).Count) groups named '$($Config.GroupName)' in Entra ID - rename one of them first (Entra admin center), so the right one is changed." }

    $script:boundAtCreate = @()
    if ($existing.value -and @($existing.value).Count -gt 0) {
        $groupId = @($existing.value)[0].id
        Write-Host "  [=] Using existing group: $($Config.GroupName)" -ForegroundColor Gray

        # The description as given - also emptied (it couldn't be cleared before).
        $wantDesc = [string]$Config.Description
        if ($Config.PSObject.Properties['Description'] -and $wantDesc -cne [string](@($existing.value)[0].description)) {
            Write-Step "Updating description"
            $descBody = @{ description = $(if ($wantDesc) { $wantDesc } else { $null }) } | ConvertTo-Json
            Invoke-GraphRequestDetailed -Uri "https://graph.microsoft.com/v1.0/groups/$groupId" -Method PATCH -Body $descBody -ContentType "application/json" -StepDescription "Update group description" | Out-Null
            Write-Host "  [OK] Description updated." -ForegroundColor Green
        }
    }
    else {
        $mailNickname = ($Config.GroupName -replace '[^a-zA-Z0-9]', '')
        if ($mailNickname.Length -gt 60) { $mailNickname = $mailNickname.Substring(0, 60) }
        if ([string]::IsNullOrWhiteSpace($mailNickname)) { $mailNickname = "grp" + (Get-Random -Minimum 1000 -Maximum 9999) }
        $groupBody = @{
            displayName     = $Config.GroupName
            mailEnabled     = $false
            mailNickname    = $mailNickname
            securityEnabled = $true
            "@odata.type"   = "#microsoft.graph.group"
        }
        if ($Config.Description) { $groupBody.description = $Config.Description }
        # Its members in the same call (2.38.130, at most 20): a group just made took members only after Entra ID had copied
        # it - each one failed first ("does not exist") and was tried again. Refused (a member Graph won't take), the group
        # is made without them and they are added one by one below, as before.
        $bindIds = @(@($Config.MemberIds) | Where-Object { [string]$_ -match '^[0-9a-fA-F]{8}-([0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}$' } | Select-Object -Unique -First 20)
        $newGroup = $null
        if ($bindIds.Count) {
            $withMembers = $groupBody.Clone()
            $withMembers['members@odata.bind'] = @($bindIds | ForEach-Object { "https://graph.microsoft.com/v1.0/directoryObjects/$_" })
            try { $newGroup = Invoke-GraphRequestDetailed -Uri "https://graph.microsoft.com/v1.0/groups" -Method POST -Body ($withMembers | ConvertTo-Json -Depth 5) -StepDescription "Create group with its members" }
            catch { Write-Host "  ... the group couldn't be made with its members ($($_.Exception.Message)) - made first, then they are added." -ForegroundColor DarkGray; $bindIds = @() }
        }
        # The first try may have made it before failing (a timeout, a 503 - sweep 2.79.0): none had this name before it,
        # so one found by it now is that one - not a second group of the same name. Its members are added below.
        if (-not $newGroup -and @($Config.MemberIds).Count) {
            Start-Sleep -Seconds 5
            try {
                $again = Invoke-GraphRequestDetailed -Uri "https://graph.microsoft.com/v1.0/groups?`$filter=$encodedFilter&`$select=id,displayName,description" -Method GET -StepDescription "Look for the group just tried"
                if (@($again.value).Count -eq 1) { $newGroup = @($again.value)[0]; Write-Host "  ... it was made all the same - its members are added below." -ForegroundColor DarkGray }
            } catch { }
        }
        if (-not $newGroup) { $newGroup = Invoke-GraphRequestDetailed -Uri "https://graph.microsoft.com/v1.0/groups" -Method POST -Body ($groupBody | ConvertTo-Json -Depth 5) -StepDescription "Create group" }
        $groupId = $newGroup.id
        Write-Host "  [+] Created new group: $($Config.GroupName)$(if ($bindIds.Count) { " with $($bindIds.Count) member(s)" })" -ForegroundColor Green
        foreach ($b in $bindIds) { Write-Host "  [+] Added: $b" -ForegroundColor Green }
        $script:boundAtCreate = @($bindIds)

        # Newly created Entra ID objects aren't always immediately queryable
        # across every Graph replica - the group demonstrably exists (the
        # create call above succeeded and returned this ID), but a request
        # routed to a different backend can still 404 on it for a few
        # seconds. Poll the same kind of GET the member-add calls below will
        # need, rather than guessing at a fixed delay.
        Write-Host "  Waiting for the new group to become available..." -ForegroundColor Gray
        $propagated = $false
        for ($attempt = 1; $attempt -le 10; $attempt++) {
            Start-Sleep -Seconds 2
            try {
                Invoke-GraphRequestDetailed -Uri "https://graph.microsoft.com/v1.0/groups/$groupId`?`$select=id" -Method GET -StepDescription "Check group availability" -NotFoundExpected | Out-Null
                $propagated = $true
                break
            }
            catch {
                # Normal for a few seconds after creating a group: Entra ID copies it to all its servers first.
                if ($_.Exception.Message -match 'not found yet') { Write-Host "  ... not visible yet - Entra ID is still copying the new group (normal, attempt $attempt/10)" -ForegroundColor DarkGray }
                else { Write-Host "  ... not visible yet (attempt $attempt/10): $($_.Exception.Message)" -ForegroundColor DarkGray }
            }
        }
        if ($propagated) {
            Write-Host "  [OK] Group is available." -ForegroundColor Green
        }
        else {
            Write-Host "  [WARN] Group still not confirmed visible after 20s - continuing anyway; member adds below will retry individually too." -ForegroundColor Yellow
        }
    }

    # The ones the group was made with (2.38.130) are in it already.
    $memberIds = @(@($Config.MemberIds) | Where-Object { @($script:boundAtCreate) -notcontains $_ })
    $addFailed = 0
    if ($memberIds.Count -gt 0) {
        Write-Step "Adding members"
        # Waits that grow (2.38.121): a group just made can be readable already but not yet writable - three tries 3 seconds
        # apart weren't enough, and the device was left out (while the step said the group was ready). About 1.5 minutes in all.
        $waits = @(5, 10, 15, 20, 30)
        foreach ($memberId in $memberIds) {
            # Per-member retry as a second line of defense against the same
            # propagation-delay issue, in case the wait above wasn't enough
            # or this specific call gets routed to a different replica.
            for ($attempt = 1; $attempt -le ($waits.Count + 1); $attempt++) {
                try {
                    $refBody = @{ "@odata.id" = "https://graph.microsoft.com/v1.0/directoryObjects/$memberId" } | ConvertTo-Json
                    Invoke-GraphRequestDetailed -Uri "https://graph.microsoft.com/v1.0/groups/$groupId/members/`$ref" -Method POST -Body $refBody -StepDescription "Add member $memberId" | Out-Null
                    Write-Host "  [+] Added: $memberId" -ForegroundColor Green
                    break
                }
                catch {
                    if ($_.Exception.Message -match 'already exist') {
                        Write-Host "  [=] Already a member: $memberId" -ForegroundColor Gray
                        break
                    }
                    elseif ($_.Exception.Message -match 'does not exist' -and $attempt -le $waits.Count) {
                        $w = $waits[$attempt - 1]
                        Write-Host "  ... Entra ID is still copying the group - trying again in $w s ($attempt/$($waits.Count))..." -ForegroundColor DarkGray
                        Start-Sleep -Seconds $w
                    }
                    else {
                        Write-Host "  [WARN] Could not add $memberId : $($_.Exception.Message)" -ForegroundColor Yellow
                        $addFailed++
                        break
                    }
                }
            }
        }
    }

    # Members to take out (2.38.84): devices of an app's older-version group that are up to date now.
    $removeIds = @($Config.RemoveMemberIds | Where-Object { $_ })
    $removeFailed = 0
    if ($removeIds.Count -gt 0) {
        Write-Step "Removing members"
        foreach ($memberId in $removeIds) {
            try {
                Invoke-GraphRequestDetailed -Uri "https://graph.microsoft.com/v1.0/groups/$groupId/members/$memberId/`$ref" -Method DELETE -StepDescription "Remove member $memberId" | Out-Null
                Write-Host "  [-] Removed: $memberId" -ForegroundColor Green
            }
            catch {
                if ($_.Exception.Message -match 'does not exist|not found|\b404\b') { Write-Host "  [=] Not a member any more: $memberId" -ForegroundColor Gray }
                else { Write-Host "  [WARN] Could not remove $memberId : $($_.Exception.Message)" -ForegroundColor Yellow; $removeFailed++ }
            }
        }
        # Said as a failure (2.38.85): before, the step - and the nightly report - said they were taken out.
        if ($removeFailed) { throw "The members were added, but $removeFailed of $($removeIds.Count) couldn't be taken out of $($Config.GroupName) - see above." }
    }

    # Said as a failure (2.38.121): the step said the group was ready, and the device was never in it.
    if ($addFailed) { throw "$addFailed of $($memberIds.Count) couldn't be put in $($Config.GroupName) - see above. The group is there now: try again in a minute." }

    Write-Step "Done"
    Write-Host "[OK] Group ready: $($Config.GroupName) ($groupId)" -ForegroundColor Green
    Write-Result -Success $true -ErrorMessage "" -GroupId $groupId
    exit 0
}
catch {
    Write-Host ""
    Write-Host "[FAILED] $($_.Exception.Message)" -ForegroundColor Red
    Write-Result -Success $false -ErrorMessage $_.Exception.Message -GroupId ""
    exit 1
}

