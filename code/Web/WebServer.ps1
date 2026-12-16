# Intune App Catalog & Deployment
# Copyright (C) 2026 Viktor Ljuca <https://monsama.ch>
# SPDX-License-Identifier: GPL-2.0-or-later

<#
  The local web server behind the web interface - the same design as the
  NOBS SQL Editor's PowerShell edition:

    - listens on 127.0.0.1 only, on a fixed port (so the browser's per-site
      storage survives a restart), falling back to a random one
    - a token that is new for every start; the page gets it in the URL's
      #fragment (never sent over the wire by the browser) and every /api/
      call must carry it
    - only requests addressed to 127.0.0.1/localhost are answered (a web
      page elsewhere can point its own name at 127.0.0.1 - DNS rebinding -
      and the Host header is what gives that away), API calls only as a
      JSON POST from this origin
    - every response: no framing, no sniffing, no caching, a CSP that lets
      the page talk to nothing but this server
    - each request runs in a pooled runspace, so a slow Graph call doesn't
      block the page's other requests
    - stops when the app window closes, on Quit, or after 6 hours without
      the page's ping
#>

function Global:Read-WebRequest {
    param($Client)
    $ns = $Client.GetStream(); $ns.ReadTimeout = 8000
    $ms = New-Object System.IO.MemoryStream; $buf = New-Object byte[] 16384; $headerEnd = -1
    # The whole request has a deadline, not only each read: a client sending a byte every few seconds would
    # otherwise hold one of the few request slots for as long as it likes (and with a few, the whole server).
    # 6 seconds for the headers (2.52.0: 10) - a client trickling them held a request slot that long.
    $clock = [System.Diagnostics.Stopwatch]::StartNew(); $deadlineMs = 6000
    $peer = try { [string]$Client.Client.RemoteEndPoint.Address } catch { '' }
    try {
        while ($true) {
            $left = $deadlineMs - $clock.ElapsedMilliseconds; if ($left -le 0) { return $null }
            $ns.ReadTimeout = [int][Math]::Max(1, [Math]::Min(8000, $left))
            $read = $ns.Read($buf, 0, $buf.Length); if ($read -le 0) { break }
            $ms.Write($buf, 0, $read); $arr = $ms.ToArray()
            # Headers end within 64 KB or the request isn't answered - a client
            # that never ends them would otherwise grow this buffer forever.
            if ($headerEnd -lt 0 -and $arr.Length -gt 64KB -and -not (Test-WebHeaderEnd $arr)) { return $null }
            for ($i = [Math]::Max(0, $arr.Length - $read - 3); $i -le $arr.Length - 4; $i++) {
                if ($arr[$i] -eq 13 -and $arr[$i + 1] -eq 10 -and $arr[$i + 2] -eq 13 -and $arr[$i + 3] -eq 10) { $headerEnd = $i; break }
            }
            if ($headerEnd -ge 0) {
                $headerText = [Text.Encoding]::ASCII.GetString($arr, 0, $headerEnd); $contentLength = 0
                if ($headerText -match '(?im)^Content-Length:\s*(\d+)') { $contentLength = [int]$Matches[1] }
                if ($contentLength -gt 10MB) { return $null }
                # A request that will be refused anyway (another host or origin, or not an API call) isn't read past
                # its headers - a web page sending many large bodies would otherwise make this hold them all.
                $firstLine = (($headerText -split "`r`n")[0])
                $hdrHost = if ($headerText -match '(?im)^Host:[ \t]*([^\r\n]*)') { $Matches[1].Trim() } else { '' }
                $hdrOrigin = if ($headerText -match '(?im)^Origin:[ \t]*([^\r\n]*)') { $Matches[1].Trim() } else { $null }
                if (-not (Test-WebHostAllowed $hdrHost -Peer $peer) -or -not (Test-WebOriginAllowed $hdrOrigin -Peer $peer) -or $firstLine -notmatch '^POST /api/') { $contentLength = 0 }
                # The server version: a body larger than a sign-in is read only for the open session (its token in
                # X-ICA-Session) - someone who isn't signed in can't make the server take in megabytes.
                # Before signing in only a sign-in fits (4 KB), and it has 3 seconds: someone sending bodies a byte
                # at a time can't hold the request slots for long.
                $signedIn = $true
                if ($contentLength -gt 0 -and $Global:App.Server) {
                    $hdrSession = if ($headerText -match '(?im)^X-ICA-Session:[ \t]*([0-9a-f]{64})\s*$') { $Matches[1] } else { '' }
                    $signedIn = (Test-WebSession $hdrSession) -eq ''
                    if (-not $signedIn -and $contentLength -gt 4KB) { $contentLength = 0 }
                }
                # The body: 10 seconds, plus a second for every 64 KB (a 10 MB upload on a slow line); 3 before signing in.
                $deadlineMs = if ($signedIn) { 10000 + [int]($contentLength / 64KB) * 1000 } else { [int]$clock.ElapsedMilliseconds + 3000 }
                $bodyStart = $headerEnd + 4; $have = $arr.Length - $bodyStart
                while ($have -lt $contentLength) {
                    $left = $deadlineMs - $clock.ElapsedMilliseconds; if ($left -le 0) { return $null }
                    $ns.ReadTimeout = [int][Math]::Max(1, [Math]::Min(8000, $left))
                    $read = $ns.Read($buf, 0, $buf.Length); if ($read -le 0) { break }; $ms.Write($buf, 0, $read); $have += $read
                }
                $arr = $ms.ToArray(); $body = ''
                if ($contentLength -gt 0) { $body = [Text.Encoding]::UTF8.GetString($arr, $bodyStart, [Math]::Min($contentLength, $arr.Length - $bodyStart)) }
                $parts = (($headerText -split "`r`n")[0]) -split ' '
                if ($parts.Count -lt 3 -or [string]$parts[1] -notmatch '^/') { return $null }
                $hostHeader = if ($headerText -match '(?im)^Host:[ \t]*([^\r\n]*)') { $Matches[1].Trim() } else { '' }
                $originHeader = if ($headerText -match '(?im)^Origin:[ \t]*([^\r\n]*)') { $Matches[1].Trim() } else { $null }
                $typeHeader = if ($headerText -match '(?im)^Content-Type:[ \t]*([^\r\n]*)') { $Matches[1].Trim() } else { '' }
                $agentHeader = if ($headerText -match '(?im)^User-Agent:[ \t]*([^\r\n]*)') { $Matches[1].Trim() } else { '' }
                # The sign-in's browser cookie (2.52.0) - only the one this app sets, only its hex value.
                $ssoCookie = if ($headerText -match '(?im)^Cookie:[^\r\n]*\bica_sso=([0-9a-f]{32})\b') { $Matches[1] } else { '' }
                # The client's address: as the proxy in front saw it (the last X-Forwarded-For entry) - but only when
                # the connection comes from that proxy; from anywhere else the header is the sender's own claim.
                $fwd = if ($headerText -match '(?im)^X-Forwarded-For:[ \t]*([^\r\n]*)') { (($Matches[1] -split ',')[-1]).Trim() } else { '' }
                $clientAddr = if ($fwd -match '^[0-9A-Fa-f:.]{2,45}$' -and (Test-WebTrustedProxy $peer)) { $fwd } else { $peer }
                $path = [string]$parts[1]; $query = ''
                $q = $path.IndexOf('?'); if ($q -ge 0) { $query = $path.Substring($q + 1); $path = $path.Substring(0, $q) }
                return @{ Method = $parts[0]; Path = $path; Body = $body; Host = $hostHeader; Origin = $originHeader; ContentType = $typeHeader; Agent = $agentHeader; Peer = $peer; ClientAddr = $clientAddr; Query = $query; SsoCookie = $ssoCookie }
            }
        }
    }
    catch { }
    return $null
}

function Global:Test-WebHeaderEnd {
    # Whether the bytes hold the blank line that ends HTTP headers.
    param([byte[]]$Bytes)
    for ($i = 0; $i -le $Bytes.Length - 4; $i++) {
        if ($Bytes[$i] -eq 13 -and $Bytes[$i + 1] -eq 10 -and $Bytes[$i + 2] -eq 13 -and $Bytes[$i + 3] -eq 10) { return $true }
    }
    return $false
}

function Global:Send-WebResponse {
    param($Client, [string]$Status, [string]$ContentType, [byte[]]$Body)
    $security = "X-Frame-Options: DENY`r`nX-Content-Type-Options: nosniff`r`nReferrer-Policy: no-referrer`r`n" +
        "Content-Security-Policy: default-src 'self'; script-src 'self'; style-src 'self'; img-src 'self' data:; connect-src 'self'; font-src 'self' data:; object-src 'none'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'`r`n"
    $head = "HTTP/1.1 $Status`r`nContent-Type: $ContentType`r`nContent-Length: $($Body.Length)`r`nCache-Control: no-store`r`n$security" + "Connection: close`r`n`r`n"
    $headBytes = [Text.Encoding]::ASCII.GetBytes($head)
    $ns = $Client.GetStream(); $ns.Write($headBytes, 0, $headBytes.Length)
    if ($Body.Length) { $ns.Write($Body, 0, $Body.Length) }
    $ns.Flush()
}

function Global:ConvertTo-WebIsoTime {
    <#
      A time the server keeps as its local "yyyy-MM-dd HH:mm[:ss]" (run reports, backup names) as ISO 8601 with
      the server's offset - so the page shows it in the viewer's own time, the same way as the times that were
      ISO already (a browser elsewhere read "18:01" as its own 18:01). Anything else comes back as it was.
    #>
    param([string]$Local)
    $d = [datetime]::MinValue
    if ([datetime]::TryParseExact(([string]$Local).Trim(), [string[]]@('yyyy-MM-dd HH:mm', 'yyyy-MM-dd HH:mm:ss'), [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::AssumeLocal, [ref]$d)) {
        return ([DateTimeOffset]$d).ToString('o')
    }
    return [string]$Local
}

function Global:Send-WebRedirect {
    # 302 to a path of this server (or the Entra ID sign-in). No referrer: the callback's address holds a code.
    param($Client, [string]$Location,
        # A cookie set with the redirect (2.52.0: the sign-in's browser binding) - name=value; attributes - checked, never data.
        [string]$SetCookie)
    if ($Location -match '[\r\n]') { $Location = '/login.html' }
    $cookie = if ($SetCookie -and $SetCookie -match '^[a-z_]+=[0-9a-f]*;[ -~]*$') { "Set-Cookie: $SetCookie`r`n" } else { '' }
    $head = "HTTP/1.1 302 Found`r`nLocation: $Location`r`n$($cookie)Content-Length: 0`r`nCache-Control: no-store`r`nReferrer-Policy: no-referrer`r`nX-Content-Type-Options: nosniff`r`nConnection: close`r`n`r`n"
    $bytes = [Text.Encoding]::ASCII.GetBytes($head)
    $ns = $Client.GetStream(); $ns.Write($bytes, 0, $bytes.Length); $ns.Flush()
}

function Global:Send-WebJson {
    param($Client, $Object)
    $json = ConvertTo-WebJsonText -Object $Object -Desktop:($PSVersionTable.PSEdition -eq 'Desktop')
    Send-WebResponse $Client '200 OK' 'application/json; charset=utf-8' ([Text.Encoding]::UTF8.GetBytes($json))
}

function Global:Test-WebToken {
    # Constant-time compare, so the time a wrong guess takes says nothing
    # about how much of it was right.
    param($Data, [string]$Expected)
    if (-not $Data -or -not $Expected) { return $false }
    $t = $Data.token
    if ($t -isnot [string] -or $t.Length -ne $Expected.Length) { return $false }
    $d = 0
    for ($i = 0; $i -lt $t.Length; $i++) { $d = $d -bor ([int][char]$t[$i] -bxor [int][char]$Expected[$i]) }
    return ($d -eq 0)
}

function Global:Test-WebRequestAllowed {
    <#
      Pure: whether a request may be answered at all, and if not, why.
      Host must name this machine (DNS rebinding); API calls must be JSON
      POSTs from this origin or none (a cross-site form can't send JSON).
    #>
    param([hashtable]$Request)
    if (-not $Request) { return 'unreadable' }
    if (-not (Test-WebHostAllowed ([string]$Request.Host) -Peer ([string]$Request.Peer))) { return 'host' }
    if ([string]$Request.Path -like '/api/*') {
        if (-not (Test-WebOriginAllowed ([string]$Request.Origin) -Peer ([string]$Request.Peer))) { return 'origin' }
        # The container's health check: a plain GET, answered without signing in (it says nothing but "up").
        if ($Request.Method -eq 'GET' -and $Request.Path -eq '/api/health') { return '' }
        if ($Request.Method -ne 'POST' -or [string]$Request.ContentType -notmatch '^application/json') { return 'method' }
    }
    return ''
}

function Global:Get-WebStaticFile {
    <#
      The interface's own files, by name - a fixed list, so no path from
      the request is ever joined to a folder.
    #>
    param([string]$Path, [string]$UiRoot)
    $files = @{
        '/'            = @('index.html', 'text/html; charset=utf-8')
        '/index.html'  = @('index.html', 'text/html; charset=utf-8')
        '/core.js'     = @('core.js', 'text/javascript; charset=utf-8')
        '/apps.js'     = @('apps.js', 'text/javascript; charset=utf-8')
        '/tools.js'    = @('tools.js', 'text/javascript; charset=utf-8')
        '/checks.js'   = @('checks.js', 'text/javascript; charset=utf-8')
        '/groups.js'   = @('groups.js', 'text/javascript; charset=utf-8')
        '/updates.js'  = @('updates.js', 'text/javascript; charset=utf-8')
        '/add.js'      = @('add.js', 'text/javascript; charset=utf-8')
        '/convenience.js' = @('convenience.js', 'text/javascript; charset=utf-8')
        '/guide.js'    = @('guide.js', 'text/javascript; charset=utf-8')
        '/windows.js'  = @('windows.js', 'text/javascript; charset=utf-8')
        '/blocks.js'   = @('blocks.js', 'text/javascript; charset=utf-8')
        '/chips.js'    = @('chips.js', 'text/javascript; charset=utf-8')
        '/scripts.js'  = @('scripts.js', 'text/javascript; charset=utf-8')
        '/settings.js' = @('settings.js', 'text/javascript; charset=utf-8')
        '/app.js'      = @('app.js', 'text/javascript; charset=utf-8')
        '/app.css'     = @('app.css', 'text/css; charset=utf-8')
        '/login.html'  = @('login.html', 'text/html; charset=utf-8')
        '/login.js'    = @('login.js', 'text/javascript; charset=utf-8')
        '/icon.svg'    = @('icon.svg', 'image/svg+xml')
    }
    if (-not $files.ContainsKey($Path)) { return $null }
    $file = Join-Path $UiRoot $files[$Path][0]
    if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { return $null }
    return @{ Bytes = [System.IO.File]::ReadAllBytes($file); ContentType = $files[$Path][1] }
}

function Global:Start-WebAppWindow {
    <#
      Opens the interface in Edge (or Chrome) as an app window - a normal
      Windows window (move, snap, minimize, maximize, close), maximized,
      with no tabs or address bar - with a profile of its own, so the process handed
      back is really this window's (that's how the server notices it was
      closed), and nothing installed in the user's own browser (password
      managers, extensions pushed by policy) gets into it. Returns the
      process, or $null when neither browser is there.
    #>
    param([string]$Url)
    $candidates = @(
        "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe",
        "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe",
        "$env:ProgramFiles\Google\Chrome\Application\chrome.exe",
        "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe",
        "$env:LOCALAPPDATA\Google\Chrome\Application\chrome.exe"
    )
    $exe = $candidates | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -First 1
    if (-not $exe) { return $null }
    $browserProfile = Join-Path $env:LOCALAPPDATA 'IntuneAppCatalog\browser'
    # The window's own profile: no translation offer, password manager,
    # autofill or sync prompt (Get-AppWindowPreferencesJson). Written before
    # every start, keeping whatever else the browser stored there.
    $prefsFile = Join-Path $browserProfile 'Default\Preferences'
    try {
        [void](New-Item -ItemType Directory -Path (Split-Path $prefsFile -Parent) -Force)
        $existing = if (Test-Path -LiteralPath $prefsFile) { [System.IO.File]::ReadAllText($prefsFile) } else { '' }
        [System.IO.File]::WriteAllText($prefsFile, (Get-AppWindowPreferencesJson -Existing $existing), (New-Object System.Text.UTF8Encoding($false)))
    }
    catch { Write-Log "[WARN] Couldn't set the app window's browser preferences: $($_.Exception.Message)" }
    $arguments = @(
        "--app=$Url", "--user-data-dir=`"$browserProfile`"", '--no-first-run', '--no-default-browser-check',
        '--disable-extensions', '--disable-save-password-bubble', '--disable-session-crashed-bubble', '--disable-sync',
        # Unknown feature names are ignored, so Edge's and Chrome's own names can both be listed:
        # translation, password and form autofill, Edge's automatic sign-in with the Windows account,
        # text predictions, the menu on selected text, the sidebar/Copilot, shopping and hub suggestions.
        ('--disable-features=' + (@('AutofillServerCommunication', 'Translate', 'msEdgeTranslate', 'PasswordManagerOnboarding',
            'msImplicitSignin', 'msEdgeImplicitSignin', 'msEdgeTextPrediction', 'msTextPrediction', 'msEdgeMiniMenu', 'msMiniMenu',
            'msEdgeSidebar', 'msEdgeSidebarV2', 'msUndersideButton', 'msEdgeShopping', 'msShoppingTrigger', 'msHubAppsSuggestions') -join ',')),
        '--disable-spell-checking', '--disable-background-networking', '--disable-component-update',
        '--start-maximized'
    )
    return (Start-Process -FilePath $exe -ArgumentList $arguments -PassThru)
}

function Global:Write-Log {
    <#
      The app's log: the lines go to the page's Activity box (/api/log)
      and the daily log file. -Color is accepted and ignored, so older
      callers that pass one keep working.
    #>
    param([string]$Text, $Color = $null)
    $line = (Protect-LogText ($Text -replace "`r`n", "`n")).TrimEnd("`n")
    if (-not $line) { return }
    # 2.52.0: one entry stays one entry - a later line of it is indented (it can't pass for an entry of its own, with a
    # time of its own), other control characters go, and an entry is at most 8000 characters.
    $line = ($line -replace "`r", ' ' -replace '[\x00-\x08\x0B-\x1F\x7F]', ' ') -replace "`n(?!    )", "`n    "
    if ($line.Length -gt 8000) { $line = $line.Substring(0, 8000) + ' ...' }
    $level = if ($line -match '^\s*\[(FAILED|ERROR)\]') { 'error' } elseif ($line -match '^\s*\[(WARN)\]') { 'warn' } elseif ($line -match '^\s*\[OK\]') { 'ok' } else { 'info' }
    # $null check, not truthiness: an empty list is $false in PowerShell, so the
    # first line would never get in.
    if ($null -ne $Global:App.WebLog) {
        # Each line numbered: the page asks for the lines after the last one it has - also once the list is full and old lines drop off.
        [System.Threading.Monitor]::Enter($Global:App.WebLog.SyncRoot)
        try {
            $Global:App.WebLogSeq = [int64]$Global:App.WebLogSeq + 1
            [void]$Global:App.WebLog.Add([pscustomobject]@{ Seq = $Global:App.WebLogSeq; Time = (Get-Date).ToString('HH:mm:ss'); Level = $level; Text = $line })
            while ($Global:App.WebLog.Count -gt 2000) { $Global:App.WebLog.RemoveAt(0) }
        }
        finally { [System.Threading.Monitor]::Exit($Global:App.WebLog.SyncRoot) }
    }
    if ($Global:App.WebLogFile) {
        # A new file each day, also while the app keeps running past midnight.
        $today = 'intune-deployment-' + (Get-Date).ToString('yyyy-MM-dd') + '.log'
        if ((Split-Path -Leaf $Global:App.WebLogFile) -like 'intune-deployment-*.log' -and (Split-Path -Leaf $Global:App.WebLogFile) -ne $today) { $Global:App.WebLogFile = Join-Path (Split-Path -Parent $Global:App.WebLogFile) $today }
        try { Add-Content -LiteralPath $Global:App.WebLogFile -Value "$((Get-Date).ToString('yyyy-MM-dd HH:mm:ss', [Globalization.CultureInfo]::InvariantCulture)) $line" -Encoding UTF8 } catch { }
        # 2.80.13: another process (the nightly run) - its lines also for the server, which shows them (Activity, the bell).
        if (-not $Global:App.ServerLoop) {
            try { Add-Content -LiteralPath (Join-Path (Split-Path -Parent $Global:App.WebLogFile) ('relay-' + (Get-Date).ToString('yyyy-MM-dd') + '.log')) -Value "$((Get-Date).ToString('yyyy-MM-dd HH:mm:ss', [Globalization.CultureInfo]::InvariantCulture)) $line" -Encoding UTF8 } catch { }
        }
    }
}

function Global:Add-WebLogEntries {
    # 2.80.13: log entries read from a file ("yyyy-MM-dd HH:mm:ss text", a later line of one indented) into the page's
    # log - not written to the daily file again. -Since: only those from then on.
    param([string[]]$Lines, [datetime]$Since = [datetime]::MinValue, [datetime]$Before = [datetime]::MaxValue)
    if ($null -eq $Global:App.WebLog) { return }
    $entries = New-Object System.Collections.Generic.List[object]
    foreach ($l in $Lines) {
        if ($l -match '^(\d{4}-\d\d-\d\d) (\d\d:\d\d:\d\d) (.*)$') {
            $t = [datetime]::MinValue; [void][datetime]::TryParseExact("$($Matches[1]) $($Matches[2])", 'yyyy-MM-dd HH:mm:ss', [Globalization.CultureInfo]::InvariantCulture, 'None', [ref]$t)
            $entries.Add([pscustomobject]@{ At = $t; Time = $Matches[2]; Text = $Matches[3] })
        }
        elseif ($entries.Count -and $l -match '^    ') { $entries[$entries.Count - 1].Text += "`n" + $l }
    }
    [System.Threading.Monitor]::Enter($Global:App.WebLog.SyncRoot)
    try {
        foreach ($e in $entries) {
            if ($e.At -lt $Since -or $e.At -ge $Before) { continue }
            $level = if ($e.Text -match '^\s*\[(FAILED|ERROR)\]') { 'error' } elseif ($e.Text -match '^\s*\[(WARN)\]') { 'warn' } elseif ($e.Text -match '^\s*\[OK\]') { 'ok' } else { 'info' }
            $Global:App.WebLogSeq = [int64]$Global:App.WebLogSeq + 1
            [void]$Global:App.WebLog.Add([pscustomobject]@{ Seq = $Global:App.WebLogSeq; Time = $e.Time; Level = $level; Text = $e.Text })
        }
        while ($Global:App.WebLog.Count -gt 2000) { $Global:App.WebLog.RemoveAt(0) }
    }
    finally { [System.Threading.Monitor]::Exit($Global:App.WebLog.SyncRoot) }
}

function Global:Import-WebLogHistory {
    # 2.80.13: at the start, the last 24 hours of the daily log files - the bell and Activity aren't empty after a restart
    # (an update); what was read or cleared stays so (the browser keeps that by time and text).
    if (-not $Global:App.WebLogFile) { return }
    $dir = Split-Path -Parent $Global:App.WebLogFile
    $since = (Get-Date).AddHours(-24)
    $lines = foreach ($d in @((Get-Date).AddDays(-1), (Get-Date))) {
        $f = Join-Path $dir ('intune-deployment-' + $d.ToString('yyyy-MM-dd') + '.log')
        if (Test-Path -LiteralPath $f) { try { @(Get-Content -LiteralPath $f -Tail 4000 -Encoding UTF8 -ErrorAction Stop) } catch { } }
    }
    Add-WebLogEntries -Lines @($lines) -Since $since -Before $(if ($Global:App.WebLogStart) { $Global:App.WebLogStart.AddSeconds(-1) } else { Get-Date })
}

function Global:Import-WebLogRelay {
    # 2.80.13: what another process (the nightly run) logged since the last look - relay-<day>.log, read from where the
    # last look stopped; at the start from its end (the history above has what came before). Old relay files go.
    if (-not $Global:App.WebLogFile) { return }
    $dir = Split-Path -Parent $Global:App.WebLogFile
    $f = Join-Path $dir ('relay-' + (Get-Date).ToString('yyyy-MM-dd') + '.log')
    if (-not $Global:App.RelayState) { $Global:App.RelayState = @{} }
    $st = $Global:App.RelayState
    if ($st.File -ne $f) {
        # A new day (sweep 2.80.13): what the old file got since the last look is read first - not lost at midnight.
        if ($st.Started -and $st.File -and (Test-Path -LiteralPath $st.File)) { $st.Pos = Read-WebLogRelayFile $st.File ([int64]$st.Pos) -Final }
        $st.File = $f; $st.Pos = $(if ($st.Started) { [int64]0 } elseif (Test-Path -LiteralPath $f) { (Get-Item -LiteralPath $f).Length } else { [int64]0 })
        foreach ($o in @(Get-ChildItem -LiteralPath $dir -Filter 'relay-*.log' -File -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-2) })) { Remove-Item -LiteralPath $o.FullName -Force -ErrorAction SilentlyContinue }
    }
    $st.Started = $true
    if (-not (Test-Path -LiteralPath $f)) { return }
    $st.Pos = Read-WebLogRelayFile $f ([int64]$st.Pos)
}

function Global:Read-WebLogRelayFile {
    # The whole lines of a relay file from -Pos on, into the page's log; the new position. -Final: the last part too (the
    # day's file is done).
    param([string]$File, [int64]$Pos, [switch]$Final)
    try {
        $fs = [System.IO.File]::Open($File, 'Open', 'Read', 'ReadWrite')
        try {
            if ($fs.Length -lt $Pos) { $Pos = 0 }
            if ($fs.Length -eq $Pos) { return $Pos }
            [void]$fs.Seek($Pos, 'Begin')
            $sr = New-Object System.IO.StreamReader($fs, [System.Text.Encoding]::UTF8)
            $text = $sr.ReadToEnd()
            # Only whole lines: a line still being written waits for the next look.
            $cut = if ($Final) { $text.Length - 1 } else { $text.LastIndexOf("`n") }
            if ($cut -lt 0) { return $Pos }
            $chunk = $text.Substring(0, $cut + 1)
            Add-WebLogEntries -Lines @($chunk -split "`r?`n" | Where-Object { $_ -ne '' })
            return ($Pos + [System.Text.Encoding]::UTF8.GetByteCount($chunk))
        }
        finally { $fs.Dispose() }
    }
    catch { return $Pos }
}
