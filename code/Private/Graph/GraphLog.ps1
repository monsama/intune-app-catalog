# What this app sends to Microsoft Graph, shown in the Activity log:
#   - every write (POST/PATCH/PUT/DELETE) as its own line, always
#   - reads (GET) summarized ("[GRAPH] 12 read request(s) (1.4 s)"), or one
#     line each when "Detailed Graph log" is on (Settings > Automatic checks)
#   - every failed request with its status text and Graph's request-id -
#     what Microsoft support asks for
# Only method, address and outcome are logged - never tokens, headers or
# request bodies.
#
# The step scripts (separate powershell.exe processes, see Start-WebStepJob)
# make the Graph requests: their Invoke-GraphRequestDetailed calls
# Write-GraphRequestLog, which the step runner dot-sources from
# Get-GraphLogScriptHelpers before running the script. Their output reaches
# the dialog's log box and the Activity log like everything else they print.

function Global:Get-GraphRequestPath {
    # "https://graph.microsoft.com/beta/deviceAppManagement/mobileApps/x" -> "/beta/deviceAppManagement/mobileApps/x"
    param([string]$Uri)
    $path = [string]$Uri -replace '^https?://graph\.microsoft\.com', ''
    if ($path.Length -gt 180) { $path = $path.Substring(0, 177) + '...' }
    return $path
}

function Global:Get-GraphRequestId {
    # Graph's request-id (or client-request-id) from an error message or response body, if there is one.
    param([string]$Text)
    if ([string]$Text -match '"(?:request-id|client-request-id)"\s*:\s*"([0-9a-fA-F-]{36})"') { return $Matches[1] }
    if ([string]$Text -match '(?:request-id|client-request-id)\W{1,3}([0-9a-fA-F-]{36})') { return $Matches[1] }
    return $null
}

function Global:Get-InnermostErrorMessage {
    <#
      The message of the exception that actually went wrong, not the
      plumbing that carried it. A failure inside a runspace surfaces as
      Exception calling "EndInvoke" with "1" argument(s): "<the real one>"
      which tells the reader nothing about their tenant.
    #>
    param($Exception)
    if ($null -eq $Exception) { return '' }
    try {
        $inner = $Exception.GetBaseException()
        if ($inner -and $inner.Message) { return [string]$inner.Message }
    }
    catch { }
    return [string]$Exception.Message
}

function Global:Get-GraphErrorRecordMessage {
    <#
      An error record from a runspace fetch, as a message worth showing:
      the innermost exception (not the EndInvoke plumbing around it) plus
      Graph's response body, which is where a refusal names the scopes it
      wanted. Without the body a Forbidden reads only as "Forbidden
      (Forbidden)" and Get-GraphPermissionHint has nothing to work from.
    #>
    param($ErrorRecord)
    if (-not $ErrorRecord) { return '' }
    $message = Get-InnermostErrorMessage $ErrorRecord.Exception
    $body = ''
    try { $body = [string]$ErrorRecord.ErrorDetails.Message } catch { }
    # Every exception from here down, not just the outer one: a failure that
    # crossed out of a runspace arrives wrapped in EndInvoke's
    # MethodInvocationException, and the body was stashed on the exception
    # underneath it (Invoke-LoggedGraphRequest) because ErrorDetails doesn't
    # survive that crossing.
    if (-not $body) {
        $exception = $ErrorRecord.Exception
        $guard = 0
        while ($exception -and $guard -lt 10) {
            try {
                if ($exception.Data -and $exception.Data['GraphBody']) {
                    $body = [string]$exception.Data['GraphBody']
                    break
                }
            }
            catch { }
            $exception = $exception.InnerException
            $guard++
        }
    }
    if ($body) { $message = "$message`n$($body.Trim())" }
    return $message
}

function Global:Get-GraphErrorBodyMessage {
    <#
      The sentence out of a Graph error body that says what was actually
      wrong - {"error":{"code":"BadRequest","message":"Invalid select
      column: Foo"}} -> "Invalid select column: Foo".

      Parsed as JSON where possible and matched as text where not, since a
      gateway or proxy can answer with something that isn't Graph's shape.
      Returns $null when there's nothing worth adding.
    #>
    param([string]$Detail)
    if ([string]::IsNullOrWhiteSpace($Detail)) { return $null }
    $message = $null
    try {
        $body = $Detail | ConvertFrom-Json -ErrorAction Stop
        $message = if ($body.error -and $body.error.message) { [string]$body.error.message }
                   elseif ($body.message) { [string]$body.message }
    }
    catch {
        if ($Detail -match '"message"\s*:\s*"((?:[^"\\]|\\.)*)"') {
            $message = $Matches[1] -replace '\\"', '"' -replace '\\r?\\n', ' ' -replace '\\\\', '\'
        }
    }
    if ([string]::IsNullOrWhiteSpace($message)) { return $null }
    # one line, and short enough to sit on the end of the status line
    $message = (($message -split "`r?`n") | Where-Object { $_.Trim() } | Select-Object -First 1).Trim()
    if ($message.Length -gt 300) { $message = $message.Substring(0, 297) + '...' }
    return $message
}

function Global:ConvertTo-GraphLogLine {
    <#
      [GRAPH] PATCH /beta/deviceAppManagement/mobileApps/<id> -> OK (310 ms)
      [GRAPH] GET /v1.0/groups/<id> -> FAILED (95 ms): <first line of the error> (request-id <id>)
    #>
    param([string]$Method, [string]$Uri, [long]$Milliseconds, [string]$ErrorText, [string]$Detail)
    $verb = if ($Method) { $Method.ToUpperInvariant() } else { 'GET' }
    $line = "[GRAPH] $verb $(Get-GraphRequestPath $Uri)"
    if (-not $ErrorText) { return "$line -> OK ($Milliseconds ms)" }
    $reason = (([string]$ErrorText -split "`r?`n") | Where-Object { $_.Trim() } | Select-Object -First 1)
    if ($reason.Length -gt 200) { $reason = $reason.Substring(0, 197) + '...' }
    $line += " -> FAILED ($Milliseconds ms): $reason"
    # "BadRequest (Bad Request)" on its own is undiagnosable. Graph's response
    # body says which property it disliked, so that sentence is worth more
    # than the whole status line - see Get-GraphErrorBodyMessage.
    $why = Get-GraphErrorBodyMessage $Detail
    if ($why -and $reason -notlike "*$why*") { $line += " - $why" }
    $requestId = Get-GraphRequestId "$Detail`n$ErrorText"
    if ($requestId -and $reason -notmatch [regex]::Escape($requestId)) { $line += " (request-id $requestId)" }
    return $line
}

function Global:ConvertTo-GraphReadSummary {
    # "[GRAPH] Intune app lookup: 4 read request(s) (1.2 s)" - $null when there were none
    param([int]$Count, [long]$Milliseconds, [string]$Operation)
    if ($Count -le 0) { return $null }
    $prefix = if ($Operation) { "[GRAPH] ${Operation}: " } else { "[GRAPH] " }
    return "$prefix$Count read request(s) ($(Format-LogDuration $Milliseconds))"
}

function Global:Format-LogDuration {
    # 450 -> "450 ms", 1430 -> "1.4 s"
    param([long]$Milliseconds)
    if ($Milliseconds -lt 1000) { return "$Milliseconds ms" }
    return "$([Math]::Round($Milliseconds / 1000.0, 1).ToString([System.Globalization.CultureInfo]::InvariantCulture)) s"
}

function Global:ConvertTo-RunLogLine {
    <#
      Other programs this app runs, in the same shape as the [GRAPH] lines:
      [RUN] winget search "7zip" -> 12 result(s) (2.3 s)
      [RUN] winget search "7zip" -> FAILED (30.0 s): winget search timed out after 30 seconds.
    #>
    param([string]$Command, [long]$Milliseconds, [string]$Result = 'OK', [string]$ErrorText)
    if ($Command.Length -gt 300) { $Command = $Command.Substring(0, 297) + '...' }
    if (-not $ErrorText) { return "[RUN] $Command -> $Result ($(Format-LogDuration $Milliseconds))" }
    $reason = (([string]$ErrorText -split "`r?`n") | Where-Object { $_.Trim() } | Select-Object -First 1)
    if ($reason.Length -gt 200) { $reason = $reason.Substring(0, 197) + '...' }
    return "[RUN] $Command -> FAILED ($(Format-LogDuration $Milliseconds)): $reason"
}

# ---------------------------------------------------------------------------
# Embedded deployment scripts
# ---------------------------------------------------------------------------
function Global:Get-GraphLogScriptHelpers {
    <#
      Script text the step runner dot-sources in the child process
      before the embedded script runs: the formatting functions above plus
      Write-GraphRequestLog / Write-GraphReadSummary, which the scripts'
      Invoke-GraphRequestDetailed calls. Scripts still run fine on their
      own without it (they check for the function first).
    #>
    $parts = New-Object System.Collections.Generic.List[string]
    $parts.Add('$global:IntunePackagerGraphLog = @{ Detailed = ($env:INTUNEPACKAGER_GRAPH_LOG -eq ''detailed''); Reads = 0; ReadMs = [long]0 }')
    foreach ($name in 'Get-GraphRequestPath', 'Get-GraphRequestId', 'Get-GraphErrorBodyMessage', 'ConvertTo-GraphLogLine', 'ConvertTo-GraphReadSummary', 'Format-LogDuration') {
        $parts.Add("function global:$name {`n$((Get-Command $name).ScriptBlock.ToString())`n}")
    }
    $parts.Add(@'
function global:Write-GraphReadSummary {
    $state = $global:IntunePackagerGraphLog
    if ($state.Reads -gt 0 -and -not $state.Detailed) {
        Write-Host (ConvertTo-GraphReadSummary -Count $state.Reads -Milliseconds $state.ReadMs)
    }
    $state.Reads = 0
    $state.ReadMs = [long]0
}
function global:Write-GraphRequestLog {
    param([string]$Method = 'GET', [string]$Uri, [long]$Milliseconds, [string]$ErrorText, [string]$Detail)
    $state = $global:IntunePackagerGraphLog
    $isRead = ([string]$Method).ToUpperInvariant() -eq 'GET'
    if ($isRead -and -not $ErrorText -and -not $state.Detailed) {
        $state.Reads++
        $state.ReadMs += $Milliseconds
        return
    }
    # a write (or anything shown on its own line) comes after the reads that led up to it
    Write-GraphReadSummary
    Write-Host (ConvertTo-GraphLogLine -Method $Method -Uri $Uri -Milliseconds $Milliseconds -ErrorText $ErrorText -Detail $Detail)
}
# Entries a script's parallel workers recorded (they can't call the functions above)
function global:Write-GraphLogFromInformation {
    param($InformationRecords)
    foreach ($record in @($InformationRecords)) {
        $entry = $record.MessageData
        if ($entry -is [hashtable] -and $entry.ContainsKey('IntunePackagerGraphLog')) {
            Write-GraphRequestLog -Method $entry.Method -Uri $entry.Uri -Milliseconds $entry.Milliseconds -ErrorText $entry.ErrorText -Detail $entry.Detail
        }
    }
}
'@)
    # Graph test mode (INTUNE_CATALOG_TEST_GRAPH, WebGraph.ps1): the step talks
    # to stand-ins instead of Microsoft Graph - functions win over cmdlets of
    # the same name. They answer from the test file and write every request
    # to <file>.calls, so a test can check what the step would have sent.
    # Only ever added when the app itself runs in test mode.
    if ($Global:App.TestGraph -and (Get-Command Get-WebTestGraphAnswer -ErrorAction SilentlyContinue)) {
        $parts.Add("function global:Get-WebTestGraphAnswer {`n$((Get-Command Get-WebTestGraphAnswer).ScriptBlock.ToString())`n}")
        $parts.Add("function global:Get-WebTestGraphMemoryAnswer {`n$((Get-Command Get-WebTestGraphMemoryAnswer).ScriptBlock.ToString())`n}")
        $parts.Add(@'
$global:TestGraphState = @{
    Answers  = (Get-Content -LiteralPath $env:INTUNE_CATALOG_TEST_GRAPH -Raw -Encoding UTF8 | ConvertFrom-Json)
    Counters = @{}
    Calls    = $env:INTUNE_CATALOG_TEST_GRAPH + '.calls'
}
function global:ConvertTo-TestGraphHashtable {
    # Invoke-MgGraphRequest hands back hashtables, not objects.
    param($Value)
    if ($null -eq $Value) { return $null }
    if ($Value -is [System.Management.Automation.PSCustomObject]) {
        $h = @{}
        foreach ($p in $Value.PSObject.Properties) { $h[$p.Name] = ConvertTo-TestGraphHashtable $p.Value }
        return $h
    }
    if ($Value -is [System.Array]) { return , @($Value | ForEach-Object { ConvertTo-TestGraphHashtable $_ }) }
    return $Value
}
function global:Import-Module {
    [CmdletBinding()]
    param([Parameter(Position = 0)][string[]]$Name, [Parameter(ValueFromRemainingArguments = $true)]$Rest)
    if (@($Name | Where-Object { $_ -like 'Microsoft.Graph*' }).Count) { return }
    $p = @{} + $PSBoundParameters; [void]$p.Remove('Rest')
    Microsoft.PowerShell.Core\Import-Module @p
}
function global:Get-MgContext { [CmdletBinding()] param() return $null }
function global:Connect-MgGraph { [CmdletBinding()] param([Parameter(ValueFromRemainingArguments = $true)]$Rest) }
function global:Disconnect-MgGraph { [CmdletBinding()] param() }
function global:Invoke-MgGraphRequest {
    [CmdletBinding()]
    param([string]$Uri, [string]$Method = 'GET', $Body, [string]$ContentType, [string]$OutputType, $Headers)
    $state = $global:TestGraphState
    $bodyText = if ($null -eq $Body) { '' } elseif ($Body -is [string]) { $Body } else { $Body | ConvertTo-Json -Depth 20 -Compress }
    $call = @{ method = $Method.ToUpperInvariant(); uri = $Uri; body = $bodyText } | ConvertTo-Json -Compress
    # The test server and a run it starts (the nightly run) write this file at once: Windows refuses the second writer for an
    # instant (Windows PowerShell 5.1 in CI). A short retry - each call is still recorded, a collision never fails the call.
    if ($state.Calls) {
        for ($try = 0; $try -lt 20; $try++) {
            try { Add-Content -LiteralPath $state.Calls -Value $call -Encoding UTF8 -ErrorAction Stop; break }
            catch [System.IO.IOException] { Start-Sleep -Milliseconds 50 }
            catch { break }
        }
    }
    $answer = Get-WebTestGraphMemoryAnswer -Answers $state.Answers -Path $env:INTUNE_CATALOG_TEST_GRAPH -Method $Method -Uri $Uri -BodyText $bodyText
    if (-not $answer) { $answer = Get-WebTestGraphAnswer -Answers $state.Answers -Method $Method.ToUpperInvariant() -Uri $Uri -Counters $state.Counters }
    if ($answer.Status -ge 300) { throw "Response status code does not indicate success: $($answer.Status) ($($answer.Reason)). $($answer.Text)" }
    if (-not $answer.Text) { return $null }
    return (ConvertTo-TestGraphHashtable ($answer.Text | ConvertFrom-Json))
}
'@)
    }
    return ($parts -join "`n`n")
}

