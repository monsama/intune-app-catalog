<#
.SYNOPSIS
    Creates (or updates the metadata of) a Win32 app in Intune from a catalog entry.
.DESCRIPTION
    Reads a JSON config file (written by the GUI) describing the app, connects to Microsoft
    Graph app-only via certificate, and either:
      - Mode "UpdateMetadata": PATCHes an existing app's name/description/install/uninstall/
        detection/dependencies. No content re-upload.
      - Mode "Create": creates a new Win32LobApp, uploads and commits the .intunewin package
        content (decrypting nothing - the package is already encrypted by IntuneWinAppUtil;
        this script reads that encryption metadata from the package and passes it through to
        Graph/Azure Storage as-is), sets detection rules, and sets dependencies.
    Writes a result JSON (success/appId/error) to -OutputResultPath so the GUI can read back
    what happened.
#>
param(
    [Parameter(Mandatory=$true)]
    [string]$ConfigPath
)

$ErrorActionPreference = "Stop"

# Force TLS 1.2 explicitly. Windows PowerShell 5.1 / .NET Framework doesn't
# always default to TLS 1.2 for outbound HTTPS, and Azure Blob Storage
# requires TLS 1.2+. The Microsoft.Graph SDK forces this internally for its
# own requests (which is why Invoke-MgGraphRequest calls work regardless),
# but our own raw Invoke-WebRequest calls to Azure Storage inherit whatever
# this session's default protocol is - which, left unset, can cause the
# HTTPS handshake to hang or fail silently against a server that only
# accepts TLS 1.2+, even though basic TCP connectivity succeeds fine.
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

# By default .NET adds "Expect: 100-continue" to PUT/POST requests with a
# body - the client then WAITS for the server to say "100 Continue" before
# actually sending the body. If a corporate proxy/firewall interferes with
# that specific handshake (a common occurrence), the client can hang
# indefinitely even though the underlying TCP/TLS connection is completely
# healthy. This is a well-known cause of exactly "PUT/POST just hangs"
# symptoms for .NET scripts talking to Azure from behind corporate networks -
# disabling it means the body is sent immediately, no handshake to hang on.
[System.Net.ServicePointManager]::Expect100Continue = $false

function Write-Step {
    param([string]$Text)
    Write-Host ""
    Write-Host "=== $Text ===" -ForegroundColor Cyan
}

function Remove-LeftoverApp {
    # 2.80.10: an app whose first upload never finished, deleted - tried again after 15, 30 and 60 seconds when Intune
    # is busy (509 HttpSysQueueTimeout, 5xx: it was, the day this was written). $true when it is gone.
    param([string]$AppId, [string]$Why)
    foreach ($wait in @(0, 15, 30, 60)) {
        if ($wait) { Write-Host "  ... Intune didn't take it - trying again in $wait s" -ForegroundColor DarkGray; Start-Sleep -Seconds $wait }
        try {
            Invoke-GraphRequestDetailed -Uri "https://graph.microsoft.com/beta/deviceAppManagement/mobileApps/$AppId" -Method DELETE -StepDescription $Why | Out-Null
            Write-Host "  Deleted." -ForegroundColor Green
            return $true
        }
        catch {
            $m = "$($_.Exception.Message)"
            if ($m -match '\b404\b|NotFound|ResourceNotFound') { Write-Host "  It is gone already." -ForegroundColor Green; return $true }
            if ($m -notmatch '\b(5\d\d|429)\b|HttpSysQueueTimeout|ServiceUnavailable|TooManyRequests|timed? ?out') { Write-Host "  It couldn't be deleted ($m)." -ForegroundColor Yellow; return $false }
            $last = $m
        }
    }
    Write-Host "  It couldn't be deleted - Intune stayed busy ($last)." -ForegroundColor Yellow
    return $false
}

function Write-Result {
    param([bool]$Success, [string]$AppId, [string]$ErrorMessage)
    $result = [pscustomobject]@{
        success = $Success
        appId   = $AppId
        error   = $ErrorMessage
        # Sweep 2.79.0: the app went, its dependencies/supersedence didn't - not noted as sent, so Changes to send stays.
        relationsFailed = [bool]$script:RelationsFailed
    }
    $result | ConvertTo-Json | Set-Content -LiteralPath $Config.OutputResultPath -Encoding UTF8
}

# Pulls the actual error detail out of a failed web/Graph call. The default
# exception message for a failed HTTP call is just "Response status code does
# not indicate success: 400 (Bad Request)" - completely useless on its own.
# The real reason is almost always in the response BODY, which PowerShell
# normally puts in $_.ErrorDetails.Message for REST-style cmdlets; this falls
# back to reading the raw response stream if that's empty.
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

# Adds a key to a request body hashtable ONLY if the value is non-blank. Used
# for the optional descriptive fields (owner/developer/notes/URLs) - in
# Update mode this dialog never fetches the app's current values first, so a
# blank field means "leave it as whatever it already is", not "clear it".
# Sending an empty string would actually WIPE an existing value, which this
# avoids by simply never including the key at all when there's nothing typed.
# The supersedence an existing app already has, shaped to be sent back.
# updateRelationships REPLACES the app's whole relationship list, and
# dependencies and supersedence share that list - so setting dependencies
# alone used to delete any supersedence set in the Intune portal, every
# time the app was updated from here. Only "child" relationships (this app
# superseding another) are the app's own; "parent" ones are other apps
# pointing at this one and are not part of what this call sets. Throws if
# the read fails, so the caller stops before sending anything rather than
# guessing the list is empty.
function Get-ExistingSupersedence {
    param([string]$AppId)
    $kept = New-Object System.Collections.Generic.List[object]
    $uri = "https://graph.microsoft.com/beta/deviceAppManagement/mobileApps/$AppId/relationships"
    do {
        $page = Invoke-GraphRequestDetailed -Uri $uri -Method GET -StepDescription "Read existing relationships"
        foreach ($rel in @($page.value)) {
            if (-not $rel) { continue }
            $relType = [string]$rel.'@odata.type'
            if ($relType -notlike '*mobileAppSupersedence') { continue }
            if ([string]$rel.targetType -and [string]$rel.targetType -ne 'child') { continue }
            $kept.Add(@{
                "@odata.type"    = "#microsoft.graph.mobileAppSupersedence"
                targetId         = [string]$rel.targetId
                supersedenceType = [string]$rel.supersedenceType
            })
        }
        $uri = $page.'@odata.nextLink'
    } while ($uri)
    # No leading comma: callers wrap this in @() themselves, and a comma
    # here would hand them an empty list INSIDE a list when there is none
    # - sent to Intune as a bogus extra relationship.
    return $kept.ToArray()
}

# The supersedence the catalog asks for, shaped for updateRelationships.
# Only meaningful when $Config.SupersedenceSet is true - false means the
# catalog never recorded any, and an update keeps Intune's instead (see
# Get-ExistingSupersedence). A flag rather than null-vs-empty, because
# ConvertFrom-Json doesn't treat an empty array the same way on every
# PowerShell this runs under.
function Get-ConfigSupersedence {
    return @(@($Config.Supersedence) | Where-Object { $_ -and $_.targetId } | ForEach-Object {
        @{
            "@odata.type"    = "#microsoft.graph.mobileAppSupersedence"
            targetId         = [string]$_.targetId
            supersedenceType = if ([string]$_.supersedenceType -eq 'replace') { 'replace' } else { 'update' }
        }
    })
}

function Add-OptionalStringField {
    # An empty value is left out (Intune's own stays) - unless the catalog emptied it on purpose (-Cleared, 2.38.34).
    param([hashtable]$Body, [string]$GraphKey, [string]$Value, [switch]$Cleared)
    if (-not [string]::IsNullOrWhiteSpace($Value)) { $Body[$GraphKey] = $Value }
    elseif ($Cleared) { $Body[$GraphKey] = '' }
}

# $Config.MinOSVersionKey arrives in the IntuneWin32App module's own
# convention ("W10_1607", "W11_21H2", ...) - the GUI's $minOsRawValues list
# in the app is sourced directly from that module's
# ValidateSet, and this raw value is also what gets stored in the local
# catalog JSON. Confirmed live against the tenant, though, that Graph
# itself rejects that spelling outright on write ("Unknown
# MinimumSupportedWindowsRelease: W11_21H2") - Microsoft's own
# documentation for this property only shows the "Windows11_23H2" style
# (Windows<major>_<release>, no leading "W" abbreviation) as a valid
# value. Read paths elsewhere in this app (Get-ParsedMinOsRelease) already
# tolerate both spellings, since apps created via the portal or other
# tools can carry either - this just normalizes to the one spelling Graph
# actually accepts before writing.
# 2.38.34: only Windows 10 21H2/22H2 and Windows 11 carry the "Windows<major>_" prefix - Windows 10 up to 21H1 are the
# plain release ("1607" ... "21H1", 20H2 spelled "2H20"); "Windows10_1607" was refused with a 400. The legacy property's
# names ("v10_1607") are taken too - an app pulled from Intune before had those.
function ConvertTo-GraphMinOsRelease {
    param([string]$RawValue)
    if (-not $RawValue) { return $RawValue }
    $v = $RawValue.Trim()
    if ($v -match '^(?i)(?:W|Windows)(10|11)_(.+)$') { $major = $Matches[1]; $rel = $Matches[2].ToUpperInvariant() }
    elseif ($v -match '^(?i)v10_(.+)$') { $major = '10'; $rel = $Matches[1].ToUpperInvariant() }
    else { return $v }
    if ($rel -eq '2H20') { $rel = '20H2' }
    if ($major -eq '11' -or $rel -in '21H2', '22H2') { return "Windows$($major)_$rel" }
    if ($rel -eq '0') { return '1607' }
    if ($rel -eq '20H2') { return '2H20' }
    return $rel
}

# Wraps Invoke-MgGraphRequest so any failure throws an exception whose message
# includes the actual Graph error body (error.code / error.message), not just
# the generic "response status does not indicate success" text.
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

# Same idea for the raw Invoke-WebRequest calls used for the Azure Storage
# block blob upload.
function Invoke-WebRequestDetailed {
    param(
        [Parameter(Mandatory=$true)][string]$Uri,
        [string]$Method = "GET",
        $Body = $null,
        [hashtable]$Headers = $null,
        [string]$ContentType = $null,
        [int]$TimeoutSec = 120,
        [Parameter(Mandatory=$true)][string]$StepDescription
    )
    try {
        # -UseBasicParsing is essential here, not optional: without it,
        # Invoke-WebRequest tries to parse the response using Internet
        # Explorer's engine (COM/MSHTML). On a machine where IE has never
        # been through its first-run setup, that throws an interactive
        # "Security Warning: Script Execution Risk... Do you want to
        # continue? [Y/N]" console prompt - which then hangs forever in a
        # hidden/non-interactive process, since nothing can ever answer it.
        # This is why successful responses (which get parsed) hung while
        # fast-failing error responses (which skip parsing) didn't.
        $params = @{ Uri = $Uri; Method = $Method; ErrorAction = "Stop"; TimeoutSec = $TimeoutSec; UseBasicParsing = $true }
        if ($null -ne $Body) { $params.Body = $Body }
        if ($Headers) { $params.Headers = $Headers }
        if ($ContentType) { $params.ContentType = $ContentType }
        # Azure Storage drops or throttles the odd block on a slow or busy
        # line. Every request here is a PUT of the same bytes to the same
        # address, so repeating it is safe: up to 4 tries, waiting 5, 15
        # and 30 seconds, for timeouts, dropped connections, 408/429/5xx.
        for ($try = 1; ; $try++) {
            try { return Invoke-WebRequest @params }
            catch {
                $text = [string]$_.Exception.Message
                # 403 "SAS identifier cannot be found for specified signed identifier": the upload address Intune just
                # handed out refers to an access policy Azure Storage hasn't spread yet (it can take ~30 s) - waiting helps.
                $detailText = try { [string](Get-HttpErrorDetail -ErrorRecord $_) } catch { '' }
                $retryable = "$text $detailText" -match '\b(408|429|500|502|503|504)\b|timed out|timeout|connection was closed|forcibly closed|underlying connection|Unable to read data|ServerBusy|OperationTimedOut|InternalError|SAS identifier cannot be found|signed identifier'
                if (-not $retryable -or $try -ge 4) { throw }
                $wait = @(5, 15, 30)[$try - 1]
                Write-Host "  [!] $StepDescription didn't go through ($($text.Split([char]10)[0])) - trying again in ${wait}s ($($try + 1) of 4)..." -ForegroundColor Yellow
                Start-Sleep -Seconds $wait
            }
        }
    }
    catch {
        $detail = Get-HttpErrorDetail -ErrorRecord $_
        # (not logged as [GRAPH]: this is the Azure Storage upload, and its URL carries a SAS signature -
        # so the message names the address without its query, where the signature is)
        $shownUri = try { ([Uri]$Uri).GetLeftPart([UriPartial]::Path) } catch { '(storage upload address)' }
        $msg = "$StepDescription failed [$Method $shownUri]: $($_.Exception.Message)"
        if ($detail) { $msg += "`nResponse body: $detail" }
        throw $msg
    }
}

# Reads a .intunewin package's embedded encryption metadata (already baked in
# by IntuneWinAppUtil - this just parses what's there, no encryption work of
# our own) and extracts the encrypted content blob to a temp file ready for
# upload. Used by both Create mode (new app) and Update mode's optional
# content-replace path (existing app), so the two never have their own
# separate, potentially-diverging copies of this logic.
function Get-IntuneWinPackageInfo {
    param([Parameter(Mandatory=$true)][string]$PackagePath)

    Write-Step "Reading package: $PackagePath"
    if (-not (Test-Path -LiteralPath $PackagePath)) {
        throw "Package file not found: $PackagePath"
    }

    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $zip = [System.IO.Compression.ZipFile]::OpenRead($PackagePath)
    try {
        $detectionEntry = $zip.Entries | Where-Object { $_.FullName -match 'Detection\.xml$' } | Select-Object -First 1
        if (-not $detectionEntry) { throw "Detection.xml not found inside the .intunewin package - is this a valid IntuneWinAppUtil output file?" }

        $reader = New-Object System.IO.StreamReader($detectionEntry.Open())
        $xmlText = $reader.ReadToEnd()
        $reader.Close()

        # Strip the default XML namespace so plain dot-notation property access works
        $xmlText = $xmlText -replace 'xmlns="[^"]*"', ''
        [xml]$detectionXml = $xmlText
        $appInfo = $detectionXml.ApplicationInfo

        $unencryptedSize = [int64]$appInfo.UnencryptedContentSize
        $contentFileName = [string]$appInfo.FileName
        $setupFile       = [string]$appInfo.SetupFile
        Write-Host "  Setup file      : $setupFile" -ForegroundColor Gray
        Write-Host "  Unencrypted size: $unencryptedSize bytes" -ForegroundColor Gray

        $encInfo = $appInfo.EncryptionInfo
        $fileEncryptionInfo = @{
            encryptionKey         = [string]$encInfo.EncryptionKey
            macKey                = [string]$encInfo.MacKey
            initializationVector  = [string]$encInfo.InitializationVector
            mac                   = [string]$encInfo.Mac
            profileIdentifier     = [string]$encInfo.ProfileIdentifier
            fileDigest             = [string]$encInfo.FileDigest
            fileDigestAlgorithm    = [string]$encInfo.FileDigestAlgorithm
        }

        # Extract the encrypted content file to a temp location for upload
        $contentEntry = $zip.Entries | Where-Object { $_.FullName -match [regex]::Escape($contentFileName) + '$' } | Select-Object -First 1
        if (-not $contentEntry) { throw "Encrypted content file '$contentFileName' not found inside the package." }

        $tempEncryptedPath = Join-Path $env:TEMP ("intunepkg_upload_" + [guid]::NewGuid().ToString("N") + ".bin")
        [System.IO.Compression.ZipFileExtensions]::ExtractToFile($contentEntry, $tempEncryptedPath)
        $encryptedSize = (Get-Item -LiteralPath $tempEncryptedPath).Length
        Write-Host "  Encrypted size  : $encryptedSize bytes" -ForegroundColor Gray
    }
    finally {
        $zip.Dispose()
    }

    return [pscustomobject]@{
        UnencryptedSize    = $unencryptedSize
        EncryptedSize      = $encryptedSize
        ContentFileName    = $contentFileName
        SetupFile          = $setupFile
        FileEncryptionInfo = $fileEncryptionInfo
        TempEncryptedPath  = $tempEncryptedPath
        OriginalFileName   = [System.IO.Path]::GetFileName($PackagePath)
    }
}

# Uploads a package (already read via Get-IntuneWinPackageInfo) as a new
# content version on an EXISTING app object - works identically whether that
# app was just created moments ago (Create mode) or already existed and is
# just getting new content pushed to it (Update mode's replace-content path).
function Invoke-Win32AppContentUpload {
    param(
        [Parameter(Mandatory=$true)][string]$AppId,
        [Parameter(Mandatory=$true)]$PackageInfo
    )

    Write-Step "Creating content version"
    $cv = Invoke-GraphRequestDetailed -Uri "https://graph.microsoft.com/beta/deviceAppManagement/mobileApps/$AppId/microsoft.graph.win32LobApp/contentVersions" `
        -Method POST -Body "{}" -ContentType "application/json" -StepDescription "Create content version"
    $cvId = $cv.id
    Write-Host "  [OK] Content version: $cvId" -ForegroundColor Green

    Write-Step "Registering package file with Intune"
    $fileBody = @{
        "@odata.type" = "#microsoft.graph.mobileAppContentFile"
        name          = $PackageInfo.ContentFileName
        size          = $PackageInfo.UnencryptedSize
        sizeEncrypted = $PackageInfo.EncryptedSize
        manifest      = $null
        isDependency  = $false
    } | ConvertTo-Json -Depth 8

    $fileObj = Invoke-GraphRequestDetailed -Uri "https://graph.microsoft.com/beta/deviceAppManagement/mobileApps/$AppId/microsoft.graph.win32LobApp/contentVersions/$cvId/files" `
        -Method POST -Body $fileBody -ContentType "application/json" -StepDescription "Register package file"
    $fileId = $fileObj.id
    Write-Host "  [OK] File entry: $fileId" -ForegroundColor Green

    Write-Step "Waiting for Azure Storage upload URL"
    $azureStorageUri = $null
    $attempts = 0
    while ($attempts -lt 60) {
        Start-Sleep -Seconds 2
        $attempts++
        $fileStatus = Invoke-GraphRequestDetailed -Uri "https://graph.microsoft.com/beta/deviceAppManagement/mobileApps/$AppId/microsoft.graph.win32LobApp/contentVersions/$cvId/files/$fileId" -Method GET -StepDescription "Poll for Azure Storage URI"
        if ($fileStatus.uploadState -eq "azureStorageUriRequestSuccess") {
            $azureStorageUri = $fileStatus.azureStorageUri
            break
        }
        elseif ($fileStatus.uploadState -like "*Failed*") {
            throw "Azure Storage URI request failed: $($fileStatus.uploadState)"
        }
        Write-Host "  ... waiting ($($fileStatus.uploadState))" -ForegroundColor DarkGray
    }
    if (-not $azureStorageUri) { throw "Timed out waiting for Azure Storage URI." }
    Write-Host "  [OK] Got upload URL." -ForegroundColor Green

    # Graph itself (graph.microsoft.com) working does NOT guarantee Azure Blob
    # Storage (a completely different domain, *.blob.core.windows.net) is
    # reachable too - some corporate firewalls/proxies allow one and not the
    # other. This is a fast (max ~8s) raw TCP check, so a blocked path fails
    # in seconds instead of only becoming apparent after the full upload
    # timeout expires.
    $storageHost = ([Uri]$azureStorageUri).Host
    Write-Host "  Storage host: $storageHost" -ForegroundColor Gray
    Write-Host "  Checking connectivity to $storageHost`:443..." -ForegroundColor Gray
    $reachable = $false
    try {
        $tcpClient = New-Object System.Net.Sockets.TcpClient
        $connectTask = $tcpClient.ConnectAsync($storageHost, 443)
        $reachable = $connectTask.Wait(8000) -and $tcpClient.Connected
        $tcpClient.Close()
    } catch { $reachable = $false }

    if ($reachable) {
        Write-Host "  [OK] $storageHost is reachable." -ForegroundColor Green
    }
    else {
        Write-Host "  [WARN] Could not open a TCP connection to $storageHost on port 443 within 8 seconds." -ForegroundColor Yellow
        Write-Host "  Microsoft Graph worked fine, but Azure Blob Storage is a different domain - this strongly suggests" -ForegroundColor Yellow
        Write-Host "  a firewall or proxy is blocking outbound HTTPS to it. Ask your network team to allow" -ForegroundColor Yellow
        Write-Host "  *.blob.core.windows.net (or specifically $storageHost). Attempting the upload anyway..." -ForegroundColor Yellow
    }

    Write-Step "Uploading package content"
    $blockSize = 6 * 1024 * 1024
    # Read block by block (2.38.34): the whole file in one array stopped at 2 GB; Intune takes packages up to 30 GB.
    $fileStream = [System.IO.File]::OpenRead($PackageInfo.TempEncryptedPath)
    $fileLength = $fileStream.Length
    $totalBlocks = [Math]::Ceiling($fileLength / $blockSize)
    $blockIds = New-Object System.Collections.Generic.List[string]

    # Asks Intune for a new upload address (renewUpload) and waits for it - a NEW one: after an earlier renewal the
    # state already reads "renewal succeeded" with the old address.
    $renewUploadUri = {
        param([string]$OldUri)
        Write-Host "  [!] Azure Storage refused the upload address - asking Intune for a new one..." -ForegroundColor Yellow
        $fileUri = "https://graph.microsoft.com/beta/deviceAppManagement/mobileApps/$AppId/microsoft.graph.win32LobApp/contentVersions/$cvId/files/$fileId"
        Invoke-GraphRequestDetailed -Uri "$fileUri/renewUpload" -Method POST -Body '{}' -ContentType "application/json" -StepDescription "Renew the upload address" | Out-Null
        for ($i = 0; $i -lt 60; $i++) {
            Start-Sleep -Seconds 2
            $fs = Invoke-GraphRequestDetailed -Uri $fileUri -Method GET -StepDescription "Poll for the renewed upload address"
            if ($fs.uploadState -eq 'azureStorageUriRenewalSuccess' -and [string]$fs.azureStorageUri -and [string]$fs.azureStorageUri -ne $OldUri) { Start-Sleep -Seconds 10; return [string]$fs.azureStorageUri }
            if ($fs.uploadState -like '*Failed*') { throw "Renewing the upload address failed: $($fs.uploadState)" }
        }
        throw "Timed out waiting for a renewed upload address."
    }

    # Closed on every way out (2.38.34): an open file can't be deleted, and the encrypted package stayed in %TEMP%.
    try {
        for ($b = 0; $b -lt $totalBlocks; $b++) {
            $offset = [long]$b * $blockSize
            $len = [int][Math]::Min([long]$blockSize, $fileLength - [long]$offset)
            $chunk = New-Object byte[] $len
            [void]$fileStream.Seek([long]$offset, [System.IO.SeekOrigin]::Begin)
            $read = 0; while ($read -lt $len) { $n = $fileStream.Read($chunk, $read, $len - $read); if ($n -le 0) { throw "The package file ended early." }; $read += $n }

            $blockIdRaw = [string]$b
            $blockIdPadded = $blockIdRaw.PadLeft(20, '0')
            $blockId = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($blockIdPadded))
            $blockIds.Add($blockId)

            $blockUri = "$azureStorageUri&comp=block&blockid=$([Uri]::EscapeDataString($blockId))"
            Write-Host "  ... attempting block $($b + 1) of $totalBlocks ($len bytes)..." -ForegroundColor DarkGray
            try {
                Invoke-WebRequestDetailed -Uri $blockUri -Method PUT -Body $chunk -Headers @{ "x-ms-blob-type" = "BlockBlob" } -TimeoutSec 60 -StepDescription "Upload block $($b + 1) of $totalBlocks" | Out-Null
            }
            catch {
                # Still refused (403 - the address's signature or access policy isn't valid, or it expired): ask Intune for
                # a fresh upload address once and send this block again.
                if ([string]$_ -notmatch '\b403\b|AuthenticationFailed|signed identifier') { throw }
                $azureStorageUri = & $renewUploadUri $azureStorageUri
                $blockUri = "$azureStorageUri&comp=block&blockid=$([Uri]::EscapeDataString($blockId))"
                Invoke-WebRequestDetailed -Uri $blockUri -Method PUT -Body $chunk -Headers @{ "x-ms-blob-type" = "BlockBlob" } -TimeoutSec 60 -StepDescription "Upload block $($b + 1) of $totalBlocks (new address)" | Out-Null
            }
            Write-Host "  ... block $($b + 1) of $totalBlocks uploaded" -ForegroundColor DarkGray
        }
    }
    finally { $fileStream.Dispose() }

    $blockListXml = "<?xml version=`"1.0`" encoding=`"utf-8`"?><BlockList>"
    foreach ($id in $blockIds) { $blockListXml += "<Latest>$id</Latest>" }
    $blockListXml += "</BlockList>"
    $commitBlocksUri = "$azureStorageUri&comp=blocklist"
    try { Invoke-WebRequestDetailed -Uri $commitBlocksUri -Method PUT -Body $blockListXml -ContentType "text/plain" -StepDescription "Commit block list to storage" | Out-Null }
    catch {
        # The address ran out right before the commit: the blocks are kept by Azure - a new address commits them.
        if ([string]$_ -notmatch '\b403\b|AuthenticationFailed|signed identifier') { throw }
        $azureStorageUri = & $renewUploadUri $azureStorageUri
        Invoke-WebRequestDetailed -Uri "$azureStorageUri&comp=blocklist" -Method PUT -Body $blockListXml -ContentType "text/plain" -StepDescription "Commit block list to storage (new address)" | Out-Null
    }
    Write-Host "  [OK] All $totalBlocks block(s) uploaded and committed to storage." -ForegroundColor Green

    Remove-Item -LiteralPath $PackageInfo.TempEncryptedPath -Force -ErrorAction SilentlyContinue

    Write-Step "Committing file"
    $commitBody = @{ fileEncryptionInfo = $PackageInfo.FileEncryptionInfo } | ConvertTo-Json -Depth 8
    Invoke-GraphRequestDetailed -Uri "https://graph.microsoft.com/beta/deviceAppManagement/mobileApps/$AppId/microsoft.graph.win32LobApp/contentVersions/$cvId/files/$fileId/commit" `
        -Method POST -Body $commitBody -ContentType "application/json" -StepDescription "Commit file" | Out-Null

    $attempts = 0
    $committed = $false
    # Sweep 2.79.0: up to 2 minutes and 1 more per 100 MB (at most 30) - a package of a few GB takes Intune longer to
    # commit, and a timeout here deleted a new app whose upload had gone through.
    $maxWait = [int][Math]::Min(1800, 120 + 60 * [Math]::Ceiling([double]$PackageInfo.EncryptedSize / 100MB))
    $deadline = (Get-Date).AddSeconds($maxWait)
    while ((Get-Date) -lt $deadline) {
        Start-Sleep -Seconds $(if ($attempts -lt 30) { 2 } else { 10 })
        $attempts++
        $fileStatus = Invoke-GraphRequestDetailed -Uri "https://graph.microsoft.com/beta/deviceAppManagement/mobileApps/$AppId/microsoft.graph.win32LobApp/contentVersions/$cvId/files/$fileId" -Method GET -StepDescription "Poll for file commit"
        if ($fileStatus.uploadState -eq "commitFileSuccess") { $committed = $true; break }
        elseif ($fileStatus.uploadState -like "*Failed*") { throw "File commit failed: $($fileStatus.uploadState)" }
        Write-Host "  ... waiting ($($fileStatus.uploadState))" -ForegroundColor DarkGray
    }
    if (-not $committed) { throw "Timed out waiting for file commit." }
    Write-Host "  [OK] File committed." -ForegroundColor Green

    Write-Step "Finalizing app"
    $finalizeBody = @{ "@odata.type" = "#microsoft.graph.win32LobApp"; committedContentVersion = $cvId } | ConvertTo-Json -Depth 8
    Invoke-GraphRequestDetailed -Uri "https://graph.microsoft.com/beta/deviceAppManagement/mobileApps/$AppId" `
        -Method PATCH -Body $finalizeBody -ContentType "application/json" -StepDescription "Finalize app (set committedContentVersion)" | Out-Null
    Write-Host "  [OK] App content is now active." -ForegroundColor Green
}

Write-Step "Loading configuration"
if (-not (Test-Path -LiteralPath $ConfigPath)) {
    Write-Host "[FAILED] Config file not found: $ConfigPath" -ForegroundColor Red
    exit 1
}
$Config = Get-Content -LiteralPath $ConfigPath -Raw -Encoding UTF8 | ConvertFrom-Json
Write-Host "  App: $($Config.AppName)" -ForegroundColor Gray
Write-Host "  Mode: $($Config.Mode)" -ForegroundColor Gray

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
    $ctx = Get-MgContext -ErrorAction Stop
    Write-Host "  [OK] Connected as '$($ctx.AppName)'" -ForegroundColor Green

    # =====================================================================
    # Detection rule (used in both Create and UpdateMetadata modes) - built
    # per the actual selected type. Schema for each type confirmed against
    # Microsoft's own documentation (win32LobAppProductCodeDetection,
    # win32LobAppFileSystemDetection, win32LobAppRegistryDetection) before
    # writing this, given past mistakes guessing at Graph property names
    # elsewhere in this script.
    # =====================================================================
    $detType = $Config.DetectionRule.Type
    switch ($detType) {
        "Msi" {
            $detectionRule = @{
                "@odata.type"           = "#microsoft.graph.win32LobAppProductCodeDetection"
                productCode             = $Config.DetectionRule.Msi_ProductCode
                productVersionOperator  = $Config.DetectionRule.Msi_VersionOperator
            }
            if ($Config.DetectionRule.Msi_VersionOperator -ne "notConfigured" -and $Config.DetectionRule.Msi_Version) {
                $detectionRule.productVersion = $Config.DetectionRule.Msi_Version
            }
        }
        "File" {
            $detectionRule = @{
                "@odata.type"          = "#microsoft.graph.win32LobAppFileSystemDetection"
                path                    = $Config.DetectionRule.File_Path
                fileOrFolderName        = $Config.DetectionRule.File_Name
                check32BitOn64System    = [bool]$Config.DetectionRule.File_Check32Bit
                detectionType           = $Config.DetectionRule.File_DetectionType
            }
            if ($Config.DetectionRule.File_DetectionType -in @("modifiedDate", "createdDate", "version", "sizeInMB")) {
                $detectionRule.operator = $Config.DetectionRule.File_Operator
                $detectionRule.detectionValue = $Config.DetectionRule.File_DetectionValue
            }
        }
        "Registry" {
            $detectionRule = @{
                "@odata.type"          = "#microsoft.graph.win32LobAppRegistryDetection"
                keyPath                 = $Config.DetectionRule.Reg_KeyPath
                check32BitOn64System    = [bool]$Config.DetectionRule.Reg_Check32Bit
                detectionType           = $Config.DetectionRule.Reg_DetectionType
            }
            if ($Config.DetectionRule.Reg_ValueName) { $detectionRule.valueName = $Config.DetectionRule.Reg_ValueName }
            if ($Config.DetectionRule.Reg_DetectionType -in @("string", "integer", "version")) {
                $detectionRule.operator = $Config.DetectionRule.Reg_Operator
                $detectionRule.detectionValue = $Config.DetectionRule.Reg_DetectionValue
            }
        }
        default {
            $detectionRule = @{
                "@odata.type"          = "#microsoft.graph.win32LobAppPowerShellScriptDetection"
                # With a BOM when it holds anything outside ASCII (2.38.34): Windows PowerShell reads a .ps1 without one in
                # the ANSI code page, where some UTF-8 letters end a quoted string. ASCII-only scripts go as before.
                # One BOM only (2.38.42): a script read back with it (an earlier Pull) has it dropped before it gets its own.
                scriptContent          = $(& { $sc = ([string]$Config.DetectionRule.Script_Content).TrimStart([char]0xFEFF); [Convert]::ToBase64String($(if ($sc -match '[^\x00-\x7F]') { [byte[]](0xEF, 0xBB, 0xBF) + [System.Text.Encoding]::UTF8.GetBytes($sc) } else { [System.Text.Encoding]::UTF8.GetBytes($sc) })) })
                enforceSignatureCheck  = $false
                runAs32Bit             = $false
            }
        }
    }

    # =====================================================================
    # UPDATE METADATA MODE - existing app, no content re-upload
    # =====================================================================
    if ($Config.Mode -eq "UpdateMetadata") {
        Write-Step "Updating metadata for existing app $($Config.ExistingAppId)"

        # Only installExperience.runAsAccount (install context) is actually
        # excluded here - confirmed rejected by Graph specifically
        # ("The 'RunAsAccount' property cannot be patched for the
        # 'Win32LobApp' type."). Architecture, min OS, requirements, return
        # codes, and the rest of installExperience were PREVIOUSLY also
        # excluded here too, based on an unverified assumption that they'd
        # behave the same way runAsAccount does - but that assumption was
        # wrong. Confirmed otherwise, directly: Microsoft's own "Update
        # win32LobApp" PATCH documentation example explicitly includes
        # applicableArchitectures and the requirement fields, an official
        # Microsoft sample script (mggraph-intune-samples) successfully
        # PATCHes deviceRestartBehavior as part of installExperience, and
        # the Intune portal itself shows "Requirements" and "Detection
        # rules" as directly editable sections on an existing app. The GUI
        # only disables the Install context control now, not
        # Architecture/Min OS/Requirements/etc.
        # installExperience is a nested complex object, not a simple
        # collection - Graph likely replaces the WHOLE object on PATCH
        # rather than merging field-by-field (the same class of risk
        # already learned the hard way with relationships/updateRelationships
        # earlier this session). runAsAccount is explicitly included here,
        # even though the GUI keeps it locked/read-only, specifically so
        # this patch preserves its current value rather than risking Graph
        # silently resetting it just because it wasn't in this particular
        # request - matching how the official Microsoft sample script
        # includes it in its own installExperience patch for the same
        # reason. $Config.InstallContext still accurately reflects the
        # live value even though the control is locked, since the dialog's
        # auto-fetch populates it from Intune regardless of editability.
        $installExperiencePatch = @{
            runAsAccount          = if ($Config.InstallContext -eq "User") { "user" } else { "system" }
            deviceRestartBehavior = if ($Config.DeviceRestartBehavior) { $Config.DeviceRestartBehavior } else { "suppress" }
            maxRunTimeInMinutes   = if ($Config.InstallTimeMinutes) { [int]$Config.InstallTimeMinutes } else { 60 }
        }
        $returnCodesPatch = if (@($Config.ReturnCodes).Count -gt 0) {
            @($Config.ReturnCodes | ForEach-Object { @{ returnCode = [int]$_.returnCode; type = [string]$_.type } })
        } else {
            @(
                @{ returnCode = 0;    type = "success" }
                @{ returnCode = 1707; type = "success" }
                @{ returnCode = 3010; type = "softReboot" }
                @{ returnCode = 1641; type = "hardReboot" }
                @{ returnCode = 1618; type = "retry" }
            )
        }
        $patchBody = @{
            "@odata.type"             = "#microsoft.graph.win32LobApp"
            displayName               = $Config.AppName
            description               = $Config.Description
            publisher                 = $Config.Publisher
            installCommandLine        = $Config.InstallCommand
            uninstallCommandLine      = $Config.UninstallCommand
            detectionRules            = @($detectionRule)
            installExperience         = $installExperiencePatch
            returnCodes               = @($returnCodesPatch)   # @() (sweep 2.79.0): one code was unrolled to an object - Graph refused it
            minimumFreeDiskSpaceInMB  = if ($Config.MinDiskSpaceMB) { [int]$Config.MinDiskSpaceMB } else { 0 }
            minimumMemoryInMB         = if ($Config.MinMemoryMB) { [int]$Config.MinMemoryMB } else { 0 }
            minimumNumberOfProcessors = if ($Config.MinProcessors) { [int]$Config.MinProcessors } else { 0 }
            minimumCpuSpeedInMHz      = if ($Config.MinCpuSpeedMHz) { [int]$Config.MinCpuSpeedMHz } else { 0 }
            allowAvailableUninstall   = [bool]$Config.AllowAvailableUninstall
        }
        # minimumSupportedWindowsRelease (a plain string, e.g. "W11_21H2"),
        # not the legacy minimumSupportedOperatingSystem boolean bag -
        # Microsoft has REPLACED the old property with this one (confirmed
        # against the IntuneWin32App PowerShell module's own release
        # notes: "minimumSupportedOperatingSystem property is replaced by
        # minimumSupportedWindowsRelease"), and the old property's schema
        # has no Windows 11 values at all, so it's the only one that can
        # actually express one.
        # Left out when the catalog has none (2.38.34): $null in a PATCH cleared the minimum OS in Intune.
        if ([string]$Config.MinOSVersionKey) { $patchBody.minimumSupportedWindowsRelease = ConvertTo-GraphMinOsRelease -RawValue $Config.MinOSVersionKey }
        # applicableArchitectures is the OLD, legacy single-value property -
        # confirmed live against the tenant that Graph rejects it outright
        # inside an Update PATCH ("can only be set via ODataAction:
        # enableApplicableArchitectures"), and that action itself 404s on
        # this endpoint ("Resource not found for the segment"), so there's
        # no working way to write it directly at all anymore. It's also
        # the property responsible for Intune's June 2025 ARM64
        # backward-compatibility change: a single "x64" written there gets
        # silently expanded to "x64,arm64" live (x64 apps are treated as
        # ARM64-emulation-compatible by default) - confirmed live via a
        # brand new app created through this same code path with only x64
        # selected. allowedArchitectures is the newer flags-based property
        # Microsoft added specifically to give exact, exclusive control
        # over this (confirmed in Microsoft's own current documentation:
        # "a non-null value for allowedArchitectures forces
        # applicableArchitectures to 'none'" - it takes over entirely) -
        # and unlike applicableArchitectures it holds a single value just
        # fine, not only a comma-joined list, and isn't subject to either
        # restriction above. So this now ALWAYS goes through
        # allowedArchitectures, whether one architecture is selected or
        # several - applicableArchitectures is never written by this app
        # at all any more, on Create or Update.
        $patchBody.allowedArchitectures = $Config.Architecture
        Add-OptionalStringField -Body $patchBody -GraphKey "owner" -Value $Config.Owner -Cleared:(@($Config.ClearedFields) -contains 'owner')
        Add-OptionalStringField -Body $patchBody -GraphKey "developer" -Value $Config.Developer -Cleared:(@($Config.ClearedFields) -contains 'developer')
        Add-OptionalStringField -Body $patchBody -GraphKey "informationUrl" -Value $Config.InformationUrl -Cleared:(@($Config.ClearedFields) -contains 'informationUrl')
        Add-OptionalStringField -Body $patchBody -GraphKey "privacyInformationUrl" -Value $Config.PrivacyUrl -Cleared:(@($Config.ClearedFields) -contains 'privacyUrl')
        Add-OptionalStringField -Body $patchBody -GraphKey "notes" -Value $Config.Notes -Cleared:(@($Config.ClearedFields) -contains 'notes')
        Add-OptionalStringField -Body $patchBody -GraphKey "displayVersion" -Value $Config.AppVersion -Cleared:(@($Config.ClearedFields) -contains 'appVersion')
        # Only when the catalog actually says - $null leaves Intune's own
        # setting alone rather than switching a featured app off.
        if ($null -ne $Config.IsFeatured) { $patchBody["isFeatured"] = [bool]$Config.IsFeatured }
        # The catalog's icon, when it has one; none leaves Intune's own alone.
        if ($Config.LargeIcon -and $Config.LargeIcon.value) { $patchBody["largeIcon"] = @{ "@odata.type" = "#microsoft.graph.mimeContent"; type = [string]$Config.LargeIcon.type; value = [string]$Config.LargeIcon.value } }
        $patchBody = $patchBody | ConvertTo-Json -Depth 8

        # The new package first (2.38.34): when its upload failed after the settings were changed, Intune had the new
        # detection rule and commands against the old package - devices reported failed or not installed.
        if ($Config.ReplaceContent -and $Config.PackagePath) {
            Write-Step "Replacing package content on the existing app"
            $packageInfo = Get-IntuneWinPackageInfo -PackagePath $Config.PackagePath
            try { Invoke-Win32AppContentUpload -AppId $Config.ExistingAppId -PackageInfo $packageInfo }
            catch {
                # 2.80.10: a leftover of a create whose first upload failed (Intune was busy, its delete too) - Intune takes no
                # package for it, ever. Deleted here; the next send creates the app anew.
                if ("$($_.Exception.Message)" -match 'cannot be updated before the first content version is committed') {
                    Write-Host "  This app was never finished in Intune (its first upload wasn't committed) - it can't take a package. Deleting it..." -ForegroundColor Yellow
                    $gone = Remove-LeftoverApp -AppId $Config.ExistingAppId -Why 'Delete the unfinished app'
                    throw $(if ($gone) { "'$($Config.AppName)' in Intune was never finished (an upload that failed earlier) - deleted. Send it again: it is created anew." } else { "'$($Config.AppName)' in Intune was never finished (an upload that failed earlier) and couldn't be deleted - delete it ($($Config.ExistingAppId)) in the Intune portal, then send again." })
                }
                throw
            }
        }

        Invoke-GraphRequestDetailed -Uri "https://graph.microsoft.com/beta/deviceAppManagement/mobileApps/$($Config.ExistingAppId)" `
            -Method PATCH -Body $patchBody -ContentType "application/json" -StepDescription "Update app metadata" | Out-Null
        Write-Host "  [OK] Metadata updated (name, description, publisher, install/uninstall commands, detection, architecture, min OS, requirements, return codes, install experience, and any owner/developer/notes/URL/app version fields you filled in)." -ForegroundColor Green

        # Always runs, even with zero dependencies checked - updateRelationships
        # has REPLACE semantics (it sets the relationship list to exactly what's
        # sent, not add-only), so this is the only way to actually clear the
        # LAST remaining dependency. Gating this behind "Count -gt 0" would
        # silently leave a stale dependency in place forever whenever someone
        # unchecks the one and only dependency an app has.
        Write-Step "Setting dependencies"
        try {
            # The catalog's supersedence when it has recorded one; otherwise
            # what Intune already has, read first - see
            # Get-ExistingSupersedence. A failed read lands in the catch
            # below and sends nothing, which leaves the app's relationships
            # exactly as they were.
            if ($Config.SupersedenceSet) {
                $keptSupersedence = @(Get-ConfigSupersedence)
                Write-Host "  Setting $($keptSupersedence.Count) supersedence relationship(s) from the catalog." -ForegroundColor Gray
            }
            else {
                $keptSupersedence = @(Get-ExistingSupersedence -AppId $Config.ExistingAppId)
                if ($keptSupersedence.Count -gt 0) {
                    Write-Host "  Keeping $($keptSupersedence.Count) supersedence relationship(s) already set on this app." -ForegroundColor Gray
                }
            }
            $relationships = @($Config.DependencyAppIds | ForEach-Object {
                @{ "@odata.type" = "#microsoft.graph.mobileAppDependency"; targetId = $_; dependencyType = "autoInstall" }
            }) + $keptSupersedence
            $relBody = @{ relationships = $relationships } | ConvertTo-Json -Depth 8
            Invoke-GraphRequestDetailed -Uri "https://graph.microsoft.com/beta/deviceAppManagement/mobileApps/$($Config.ExistingAppId)/updateRelationships" `
                -Method POST -Body $relBody -ContentType "application/json" -StepDescription "Set dependencies" | Out-Null
            Write-Host "  [OK] Set $(@($Config.DependencyAppIds).Count) dependency/dependencies." -ForegroundColor Green
        }
        catch {
            $script:RelationsFailed = $true
            Write-Host "  [WARN] Could not set dependencies: $($_.Exception.Message)" -ForegroundColor Yellow
            Write-Host "  The app was still updated successfully, and its existing dependencies and supersedence were left as they were - set dependencies manually in the Intune portal if needed." -ForegroundColor Yellow
            }

        Write-Step "Done"
        Write-Host "[OK] App metadata updated successfully!" -ForegroundColor Green
        Write-Result -Success $true -AppId $Config.ExistingAppId -ErrorMessage ""
        exit 0
    }

    # =====================================================================
    # CREATE MODE
    # =====================================================================

    $packageInfo = Get-IntuneWinPackageInfo -PackagePath $Config.PackagePath

    # ---- Create the app shell ----
    Write-Step "Creating app in Intune: $($Config.AppName)"

    $installExperience = @{
        runAsAccount            = if ($Config.InstallContext -eq "User") { "user" } else { "system" }
        # Falls back to "suppress" only if this field is somehow missing -
        # older configs built before this was exposed in the UI, or a
        # config built through some other path - rather than requiring
        # every single caller to always set it.
        deviceRestartBehavior   = if ($Config.DeviceRestartBehavior) { $Config.DeviceRestartBehavior } else { "suppress" }
        maxRunTimeInMinutes     = if ($Config.InstallTimeMinutes) { [int]$Config.InstallTimeMinutes } else { 60 }
    }

    # Falls back to the original fixed 5-code set if this wasn't supplied -
    # same reasoning as deviceRestartBehavior above.
    $returnCodesPayload = if (@($Config.ReturnCodes).Count -gt 0) {
        @($Config.ReturnCodes | ForEach-Object { @{ returnCode = [int]$_.returnCode; type = [string]$_.type } })
    } else {
        @(
            @{ returnCode = 0;    type = "success" }
            @{ returnCode = 1707; type = "success" }
            @{ returnCode = 3010; type = "softReboot" }
            @{ returnCode = 1641; type = "hardReboot" }
            @{ returnCode = 1618; type = "retry" }
        )
    }

    $createBody = @{
        "@odata.type"                    = "#microsoft.graph.win32LobApp"
        displayName                       = $Config.AppName
        description                       = $Config.Description
        publisher                          = $Config.Publisher
        installCommandLine                = $Config.InstallCommand
        uninstallCommandLine              = $Config.UninstallCommand
        # minimumSupportedWindowsRelease, not the legacy
        # minimumSupportedOperatingSystem boolean bag - see the matching
        # note next to the Update path's own $patchBody assignment above
        # in this same embedded script for why.
        minimumSupportedWindowsRelease    = ConvertTo-GraphMinOsRelease -RawValue $Config.MinOSVersionKey
        installExperience                 = $installExperience
        setupFilePath                     = $packageInfo.SetupFile
        fileName                          = $packageInfo.OriginalFileName
        detectionRules                    = @($detectionRule)
        returnCodes                       = @($returnCodesPayload)   # @() (sweep 2.79.0): one code was unrolled to an object
        # Confirmed directly against Microsoft's own win32LobApp docs - all
        # four are top-level Int32 fields, 0 meaning "not required" (matches
        # the portal's own "No X required" wording for an unset value), and
        # allowAvailableUninstall is a top-level boolean defaulting to false.
        minimumFreeDiskSpaceInMB          = if ($Config.MinDiskSpaceMB) { [int]$Config.MinDiskSpaceMB } else { 0 }
        minimumMemoryInMB                 = if ($Config.MinMemoryMB) { [int]$Config.MinMemoryMB } else { 0 }
        minimumNumberOfProcessors         = if ($Config.MinProcessors) { [int]$Config.MinProcessors } else { 0 }
        minimumCpuSpeedInMHz              = if ($Config.MinCpuSpeedMHz) { [int]$Config.MinCpuSpeedMHz } else { 0 }
        allowAvailableUninstall           = [bool]$Config.AllowAvailableUninstall
    }
    # applicableArchitectures is the OLD, legacy single-value property -
    # confirmed live against the tenant that a brand new app created with
    # only "x64" selected here ends up showing "x64,arm64" live in Intune,
    # because Microsoft's June 2025 ARM64 backward-compatibility change
    # treats an x64-only app as ARM64-emulation-compatible by default when
    # this property is used. allowedArchitectures is the newer flags-based
    # property Microsoft added specifically to give exact, exclusive
    # control over this (confirmed in Microsoft's own current
    # documentation: "a non-null value for allowedArchitectures forces
    # applicableArchitectures to 'none'" - it takes over entirely), and
    # unlike applicableArchitectures it holds a single value just fine,
    # not only a comma-joined list. So this always goes through
    # allowedArchitectures now, whether one architecture is selected or
    # several - applicableArchitectures is never written by this app at
    # all any more, on Create or Update (see the matching note next to
    # the Update path's own $patchBody assignment for the Update-side
    # history of this).
    $createBody.allowedArchitectures = $Config.Architecture
    Add-OptionalStringField -Body $createBody -GraphKey "owner" -Value $Config.Owner
    Add-OptionalStringField -Body $createBody -GraphKey "developer" -Value $Config.Developer
    Add-OptionalStringField -Body $createBody -GraphKey "informationUrl" -Value $Config.InformationUrl
    Add-OptionalStringField -Body $createBody -GraphKey "privacyInformationUrl" -Value $Config.PrivacyUrl
    Add-OptionalStringField -Body $createBody -GraphKey "notes" -Value $Config.Notes
    Add-OptionalStringField -Body $createBody -GraphKey "displayVersion" -Value $Config.AppVersion
    # Only when the catalog actually says - $null leaves Intune's own
    # setting alone rather than switching a featured app off.
    if ($null -ne $Config.IsFeatured) { $createBody["isFeatured"] = [bool]$Config.IsFeatured }
    # The catalog's icon, when it has one; none leaves Intune's own alone.
    if ($Config.LargeIcon -and $Config.LargeIcon.value) { $createBody["largeIcon"] = @{ "@odata.type" = "#microsoft.graph.mimeContent"; type = [string]$Config.LargeIcon.type; value = [string]$Config.LargeIcon.value } }
    $createBody = $createBody | ConvertTo-Json -Depth 8

    $app = Invoke-GraphRequestDetailed -Uri "https://graph.microsoft.com/beta/deviceAppManagement/mobileApps" `
        -Method POST -Body $createBody -ContentType "application/json" -StepDescription "Create app"
    $appId = $app.id
    Write-Host "  [OK] App created: $appId" -ForegroundColor Green

    # The content upload failing would leave an empty app in Intune - and the
    # catalog never learns its ID, so the next try (the nightly run) would add
    # another. Deleted again instead.
    try { Invoke-Win32AppContentUpload -AppId $appId -PackageInfo $packageInfo }
    catch {
        $uploadError = $_.Exception.Message
        Write-Host "  The content upload failed - deleting the app just created ($appId), so no empty app stays in Intune..." -ForegroundColor Yellow
        if (-not (Remove-LeftoverApp -AppId $appId -Why 'Delete the app whose upload failed')) { Write-Host "  Delete '$($Config.AppName)' ($appId) in the Intune portal." -ForegroundColor Yellow }
        throw "Uploading the package failed: $uploadError"
    }

    # ---- Dependencies and supersedence (one relationship list) ----
    $newSupersedence = @(if ($Config.SupersedenceSet) { Get-ConfigSupersedence })
    if (@($Config.DependencyAppIds).Count -gt 0 -or $newSupersedence.Count -gt 0) {
        Write-Step "Setting dependencies and supersedence"
        try {
            $relationships = @($Config.DependencyAppIds | ForEach-Object {
                @{ "@odata.type" = "#microsoft.graph.mobileAppDependency"; targetId = $_; dependencyType = "autoInstall" }
            }) + $newSupersedence
            $relBody = @{ relationships = $relationships } | ConvertTo-Json -Depth 8
            Invoke-GraphRequestDetailed -Uri "https://graph.microsoft.com/beta/deviceAppManagement/mobileApps/$appId/updateRelationships" `
                -Method POST -Body $relBody -ContentType "application/json" -StepDescription "Set dependencies and supersedence" | Out-Null
            Write-Host "  [OK] Set $(@($Config.DependencyAppIds).Count) dependency/dependencies and $($newSupersedence.Count) supersedence." -ForegroundColor Green
        }
        catch {
            $script:RelationsFailed = $true
            Write-Host "  [WARN] Could not set dependencies/supersedence: $($_.Exception.Message)" -ForegroundColor Yellow
            Write-Host "  The app and its content uploaded successfully - set them manually in the Intune portal if needed." -ForegroundColor Yellow
        }
    }

    Write-Step "Done"
    Write-Host "[OK] App created and content uploaded successfully!" -ForegroundColor Green
    Write-Host "     App ID: $appId" -ForegroundColor White
    Write-Result -Success $true -AppId $appId -ErrorMessage ""
    exit 0
}
catch {
    Write-Host ""
    Write-Host "[FAILED] $($_.Exception.Message)" -ForegroundColor Red
    Write-Result -Success $false -AppId "" -ErrorMessage $_.Exception.Message
    exit 1
}
finally {
    # The encrypted copy of the package (can be GBs) - on every path, not only after a commit.
    if ($packageInfo -and $packageInfo.TempEncryptedPath) { Remove-Item -LiteralPath $packageInfo.TempEncryptedPath -Force -ErrorAction SilentlyContinue }
}

