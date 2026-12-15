<#
.SYNOPSIS
    Deletes a Win32 app from Intune entirely. Irreversible.
.DESCRIPTION
    Reads a JSON config (AppId, AppName, TenantId, ClientId,
    CertificateThumbprint) and deletes that one app from Intune via Graph.
    Writes a result JSON (success/error) to -OutputResultPath.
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
    param([bool]$Success, [string]$ErrorMessage, [string]$BlockingAppId = "", [string]$BlockingAppName = "")
    $result = [pscustomobject]@{ success = $Success; error = $ErrorMessage; blockingAppId = $BlockingAppId; blockingAppName = $BlockingAppName }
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
# The App ID goes into the DELETE address as is. Anything but a GUID could
# point it somewhere else ("../../v1.0/groups/<id>" deletes a group), so
# nothing else is accepted.
$parsedAppId = [guid]::Empty
if (-not [guid]::TryParse([string]$Config.AppId, [ref]$parsedAppId)) {
    Write-Host "[FAILED] '$($Config.AppId)' isn't an Intune App ID (a GUID) - nothing was deleted." -ForegroundColor Red
    exit 1
}
$Config.AppId = $parsedAppId.ToString()
Write-Host "  App: $($Config.AppName)" -ForegroundColor Gray
Write-Host "  App ID: $($Config.AppId)" -ForegroundColor Gray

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

    # 2.77.2: a function - run first when asked, and on its own when Intune refuses the delete because this app still
    # depends on another (Intune deletes no app with a dependency of its own: it says "the parent of another app").
    function Remove-OwnDependency {
        Write-Step "Removing the blocking dependency first"
        # CORRECTED after being backwards the first time - a real, deeper
        # bug than just the earlier targetType direction fix. The
        # dependency relationship is OWNED by the app being deleted (this
        # one), not by the blocking app - Intune's own portal (test23's own
        # Properties > Dependencies tab) confirmed this app is the one that
        # DECLARES "I depend on X", and the blocking app's own relationships
        # list is just a read-only, reflected VIEW of that declaration, not
        # an independently editable record. Modifying the blocking app's
        # side (as this used to) never actually touched the real
        # relationship at all - which is exactly why the removal kept
        # reporting success but the dependency kept showing up again on
        # every retry. Now correctly reads and updates THIS app's own
        # relationships instead, removing the entry that points at the
        # blocking app.
        # updateRelationships is REPLACE semantics, not additive - sending
        # only a partial list would silently wipe out every OTHER
        # dependency this app has, so the full current list is read first
        # and only the one entry pointing at the blocking app is left out
        # of what gets resubmitted.
        # Every page (2.38.34): a list Graph splits would otherwise be read in part - and sending it back replaces the whole list.
        $existingRels = Invoke-GraphRequestDetailed -Uri "https://graph.microsoft.com/beta/deviceAppManagement/mobileApps/$($Config.AppId)/relationships" -Method GET -StepDescription "Read existing dependencies"
        $pagedAll = @($existingRels.value); $pagedNext = [string]$existingRels.'@odata.nextLink'
        while ($pagedNext) { $pagedPage = Invoke-GraphRequestDetailed -Uri $pagedNext -Method GET -StepDescription "Read existing dependencies (next page)"; $pagedAll += @($pagedPage.value); $pagedNext = [string]$pagedPage.'@odata.nextLink' }
        $existingRels = [pscustomobject]@{ value = $pagedAll }
        $matchingRel = $existingRels.value | Where-Object { $_.targetId -eq $Config.RemoveDependencyFromAppId } | Select-Object -First 1
        if ($matchingRel) {
            # Only this app's own ("child") relationships go back, each as
            # its own type - every one used to be resent as a dependency,
            # supersedence and other apps' "parent" entries included.
            $keepRels = @($existingRels.value | Where-Object {
                $_.targetId -ne $Config.RemoveDependencyFromAppId -and (-not [string]$_.targetType -or [string]$_.targetType -eq 'child')
            } | ForEach-Object {
                if ([string]$_.'@odata.type' -like '*mobileAppSupersedence') {
                    @{ "@odata.type" = "#microsoft.graph.mobileAppSupersedence"; targetId = $_.targetId; supersedenceType = $_.supersedenceType }
                }
                else {
                    @{ "@odata.type" = "#microsoft.graph.mobileAppDependency"; targetId = $_.targetId; dependencyType = $_.dependencyType }
                }
            })
            $relBody = @{ relationships = $keepRels } | ConvertTo-Json -Depth 8
            Invoke-GraphRequestDetailed -Uri "https://graph.microsoft.com/beta/deviceAppManagement/mobileApps/$($Config.AppId)/updateRelationships" -Method POST -Body $relBody -ContentType "application/json" -StepDescription "Remove dependency relationship" | Out-Null
            Write-Host "  [OK] Dependency relationship removed - $($keepRels.Count) other relationship(s) kept." -ForegroundColor Green

            # Graph's delete-time dependency check can briefly lag behind an
            # updateRelationships change actually taking effect - the same
            # kind of propagation delay already handled elsewhere in this
            # tool after group creation. Without waiting here, the very
            # next delete attempt below can still see the OLD, pre-removal
            # dependency state and fail with the exact same error - which
            # is exactly what looping on this same error over and over
            # looked like.
            Write-Host "  Waiting for the removal to take effect..." -ForegroundColor Gray
            $removalConfirmed = $false
            for ($attempt = 1; $attempt -le 10; $attempt++) {
                Start-Sleep -Seconds 2
                # Every page (2.38.34): a list Graph splits would otherwise be read in part - and sending it back replaces the whole list.
                $recheckRels = Invoke-GraphRequestDetailed -Uri "https://graph.microsoft.com/beta/deviceAppManagement/mobileApps/$($Config.AppId)/relationships" -Method GET -StepDescription "Re-check dependencies"
                $pagedAll = @($recheckRels.value); $pagedNext = [string]$recheckRels.'@odata.nextLink'
                while ($pagedNext) { $pagedPage = Invoke-GraphRequestDetailed -Uri $pagedNext -Method GET -StepDescription "Re-check dependencies (next page)"; $pagedAll += @($pagedPage.value); $pagedNext = [string]$pagedPage.'@odata.nextLink' }
                $recheckRels = [pscustomobject]@{ value = $pagedAll }
                $stillThere = $recheckRels.value | Where-Object { $_.targetId -eq $Config.RemoveDependencyFromAppId }
                if (-not $stillThere) { $removalConfirmed = $true; break }
                Write-Host "  ... still showing as a dependency (attempt $attempt/10)" -ForegroundColor Gray
            }
            if ($removalConfirmed) {
                Write-Host "  [OK] Confirmed removed." -ForegroundColor Green
            }
            else {
                Write-Host "  [!] Still showing as a dependency after waiting - proceeding to delete anyway, but it may fail again." -ForegroundColor Yellow
            }
        }
        else {
            Write-Host "  (no matching dependency found - it may have already been removed by someone else)" -ForegroundColor Yellow
        }
    }

    if ($Config.RemoveDependencyFromAppId) { Remove-OwnDependency }

    Write-Step "Deleting app from Intune"
    $retried = $false
    while ($true) {
    try {
        Invoke-GraphRequestDetailed -Uri "https://graph.microsoft.com/beta/deviceAppManagement/mobileApps/$($Config.AppId)" -Method DELETE -StepDescription "Delete app" | Out-Null
        Write-Host "  [OK] Deleted from Intune." -ForegroundColor Green
        break
    }
    catch {
        # 2.77.2: blocked by a dependency of its own (IrfanView PlugIns on IrfanView) - that one removed, then deleted
        # again, once. The app goes anyway; another app depending on this one is not touched (that stays a failure).
        if (-not $retried -and $_.Exception.Message -match 'is the parent of another app:\s*([0-9a-fA-F-]{36})') {
            $ownTarget = $Matches[1]
            $ownRels = @()
            try { $ownRels = @((Invoke-GraphRequestDetailed -Uri "https://graph.microsoft.com/beta/deviceAppManagement/mobileApps/$($Config.AppId)/relationships" -Method GET -StepDescription "Read its dependencies").value) } catch { }
            if (@($ownRels | Where-Object { [string]$_.targetId -eq $ownTarget -and (-not [string]$_.targetType -or [string]$_.targetType -eq 'child') }).Count) {
                Write-Host "  It depends on $ownTarget itself - Intune deletes no app with a dependency: removing it first." -ForegroundColor Yellow
                $retried = $true
                $Config | Add-Member -NotePropertyName RemoveDependencyFromAppId -NotePropertyValue $ownTarget -Force
                Remove-OwnDependency
                Write-Step "Deleting app from Intune (again)"
                continue
            }
        }
        # This specific Graph business rule is common enough to deserve a
        # clear, actionable message instead of just the raw JSON - an app
        # can't be deleted while it's set as a dependency for another app.
        if ($_.Exception.Message -match 'is the parent of another app:\s*([0-9a-fA-F-]{36})') {
            $blockingId = $Matches[1]
            $blockingName = $blockingId
            try {
                $blockingApp = Invoke-GraphRequestDetailed -Uri "https://graph.microsoft.com/beta/deviceAppManagement/mobileApps/$blockingId`?`$select=displayName" -Method GET -StepDescription "Look up blocking app name"
                if ($blockingApp.displayName) { $blockingName = $blockingApp.displayName }
            } catch { }
            Write-Host "[FAILED] Blocked by a dependency: `"$blockingName`" ($blockingId) still requires this app." -ForegroundColor Red
            Write-Result -Success $false -ErrorMessage "This app can't be deleted because Intune has it set as a dependency for `"$blockingName`"." -BlockingAppId $blockingId -BlockingAppName $blockingName
            exit 1
        }
        # Not actually a failure - the one thing this step is trying to
        # achieve (this App ID no longer existing in Intune) is already
        # true. Happens whenever the catalog's own record is stale: someone
        # else deleted it directly in the Intune portal, "Intune sync
        # check" already flagged it as gone but this app wasn't re-saved
        # yet, or this exact delete was already run once and simply never
        # got the chance to clear the App ID locally afterward (a prior
        # crash, a closed dialog, etc.). Treated as success and continues
        # into the same after-delete steps below, rather than surfacing a
        # 404 as a scary [FAILED] for an outcome that was already achieved
        # before this run even started.
        if ($_.Exception.Message -match 'NotFound|\b404\b') {
            Write-Host "  [OK] Already not in Intune (App ID not found) - nothing to delete, treating as success." -ForegroundColor Yellow
        }
        else {
            throw
        }
        break
    }
    }

    Write-Step "Done"
    Write-Result -Success $true -ErrorMessage ""
    exit 0
}
catch {
    Write-Host ""
    Write-Host "[FAILED] $($_.Exception.Message)" -ForegroundColor Red
    Write-Result -Success $false -ErrorMessage $_.Exception.Message
    exit 1
}

