# Intune App Catalog & Deployment
# Copyright (C) 2026 Viktor Ljuca <https://monsama.ch>
# SPDX-License-Identifier: GPL-2.0-or-later

<#
.SYNOPSIS
    Runs the app: IntuneDeployment.ps1 dot-sources this after loading
    code\Private.
#>
param(
    [Parameter(Mandatory = $true)][string]$RootPath,
    [switch]$RunUpdates,
    [switch]$PlanOnly,
    [switch]$FastTrackOnly
)

. (Join-Path $PSScriptRoot 'WebServer.ps1')
. (Join-Path $PSScriptRoot 'WebApi.ps1')
. (Join-Path $PSScriptRoot 'WebEditor.ps1')
. (Join-Path $PSScriptRoot 'WebDeploy.ps1')
. (Join-Path $PSScriptRoot 'WebSettings.ps1')
. (Join-Path $PSScriptRoot 'WebGraph.ps1')
. (Join-Path $PSScriptRoot 'WebScripts.ps1')
. (Join-Path $PSScriptRoot 'WebGroups.ps1')
. (Join-Path $PSScriptRoot 'WebChecks.ps1')
. (Join-Path $PSScriptRoot 'WebBatch.ps1')
. (Join-Path $PSScriptRoot 'WebBulk.ps1')
. (Join-Path $PSScriptRoot 'WebLibrary.ps1')
. (Join-Path $PSScriptRoot 'WebTenant.ps1')
. (Join-Path $PSScriptRoot 'WebReleases.ps1')
. (Join-Path $PSScriptRoot 'WebDelivery.ps1')
. (Join-Path $PSScriptRoot 'WebAutomation.ps1')
. (Join-Path $PSScriptRoot 'WebSafety.ps1')
. (Join-Path $PSScriptRoot 'WebAdd.ps1')
. (Join-Path $PSScriptRoot 'WebConvenience.ps1')
. (Join-Path $PSScriptRoot 'WebSetup.ps1')
. (Join-Path $PSScriptRoot 'WebBlocks.ps1')
. (Join-Path $PSScriptRoot 'WebServerMode.ps1')
. (Join-Path $PSScriptRoot 'WebPcHelpers.ps1')
. (Join-Path $PSScriptRoot 'WebEntraSignIn.ps1')

Initialize-AppState -RootPath $RootPath
$Global:App.WebLog = [System.Collections.ArrayList]::Synchronized((New-Object System.Collections.ArrayList))
# When this process began logging (sweep 2.80.13): the history read later is what came before - not its own start lines again.
$Global:App.WebLogStart = Get-Date
$Global:App.WebJobs = [hashtable]::Synchronized(@{})
$Global:App.WebPending = [hashtable]::Synchronized(@{})
# Held while a request changes an app's file (Invoke-WithCatalogLock).
$Global:App.CatalogLock = New-Object System.Object
try {
    $logFolder = Get-AppFolder -Kind Logs -Create
    $Global:App.WebLogFile = Join-Path $logFolder ("intune-deployment-" + (Get-Date).ToString('yyyy-MM-dd') + ".log")
}
catch { $Global:App.WebLogFile = $null }

# What earlier runs left behind, and what has grown old enough to go (Invoke-WebHousekeeping).
try { Invoke-WebHousekeeping } catch { }
# Apps not in Intune yet still on Winget-AutoUpdate's commands (before 2.19) switch by themselves - nothing to send.
try { [void](Invoke-WithCatalogLock { Invoke-WebWauSwitch @{ auto = $true } }) } catch { }

if (Enable-WebTestGraph) {
    Write-Host "  TEST MODE: Graph answers come from $env:INTUNE_CATALOG_TEST_GRAPH - nothing reaches a tenant." -ForegroundColor Red
    Write-Log "[WARN] Test mode: Graph answers come from $env:INTUNE_CATALOG_TEST_GRAPH."
}

# The unattended run: no server, no window - the same functions the page's buttons use, then the process ends.
if ($RunUpdates) {
    $exitCode = Invoke-ManagedUpdateRun -PlanOnly:$PlanOnly -FastTrackOnly:$FastTrackOnly
    # Steps still running (a release that took longer than the run waits): finished or stopped, not left behind.
    try { Complete-WebJobsAtExit -TimeoutMinutes 30 -StopUnfinished } catch { }
    exit $exitCode
}

$uiRoot = Join-Path $PSScriptRoot 'ui'
# The server version (2.80.76: the only one - the Windows desktop app is gone): every address, the port from ICA_PORT,
# a sign-in.
try { Initialize-WebServerMode }
catch { Write-Host "  Can't start: $($_.Exception.Message)" -ForegroundColor Red; Write-Log "[FAILED] Server mode: $($_.Exception.Message)"; exit 1 }
# The shared Winget package: built now when it isn't there (it has nothing to choose, so it needs no button).
try { [void](Initialize-SharedWingetPackage) } catch { Write-Log "[WARN] The shared Winget package couldn't be built: $($_.Exception.Message)" }
# Steps the last run of the app left running or unfinished (2.38.42): finished now, not lost.
try { Resume-WebSavedJobs } catch { Write-Log "[WARN] Couldn't pick up the steps the last run left: $($_.Exception.Message)" }

$port = $Global:App.Server.Port
$listener = New-Object System.Net.Sockets.TcpListener ([System.Net.IPAddress]::Any, $port)
$listener.Start()
$url = "port $port, for $(@($Global:App.Server.Hosts) -join ', ')"

Write-Host ""
Write-Host "  Intune App Catalog $($Global:App.AppVersion) - web interface" -ForegroundColor Green
Write-Host "  Open:  $url"
Write-Host '  Server mode: sign in with the admin password. Runs until the container stops.' -ForegroundColor DarkGray
Write-Host ""
Write-Log "[INFO] Web interface started on port $port (server mode)."

# Every request runs in a pooled runspace with this app's functions and
# its shared state - so a slow Graph call doesn't hold up the page.
$iss = [System.Management.Automation.Runspaces.InitialSessionState]::CreateDefault()
foreach ($fn in Get-ChildItem function: | Where-Object { $_.ScriptBlock.File -and $_.ScriptBlock.File.StartsWith($RootPath, [System.StringComparison]::OrdinalIgnoreCase) }) {
    $iss.Commands.Add((New-Object System.Management.Automation.Runspaces.SessionStateFunctionEntry($fn.Name, $fn.ScriptBlock)))
}
foreach ($entry in @(@('App', $Global:App), @('WebUiRoot', $uiRoot))) {
    $iss.Variables.Add((New-Object System.Management.Automation.Runspaces.SessionStateVariableEntry($entry[0], $entry[1], '')))
}
# 16 at a time: a few slow clients can't take every slot (each also has a deadline - Read-WebRequest).
$pool = [runspacefactory]::CreateRunspacePool(1, 16, $iss, $Host)
$pool.Open()

$handler = {
    param($Client)
    try {
        $req = Read-WebRequest $Client
        $refusal = Test-WebRequestAllowed $req
        if ($refusal) { Send-WebResponse $Client '403 Forbidden' 'text/plain; charset=utf-8' ([Text.Encoding]::UTF8.GetBytes('Forbidden')); return }
        if ($req.Path -like '/api/*') {
            # The container's health check (a GET) - the page's own Health checks are a POST to the same name.
            if ($req.Path -eq '/api/health' -and $req.Method -eq 'GET') { Send-WebJson $Client @{ ok = $true; version = $App.AppVersion }; return }
            $data = $null
            try { if ($req.Body) { $data = $req.Body | ConvertFrom-Json } } catch { }
            # Before signing in: what kind of server this is, and the sign-in itself.
            if ($req.Path -eq '/api/hello') { Send-WebJson $Client @{ ok = $true; server = $true; version = $App.AppVersion; signIn = (Get-WebSignInInfo) }; return }
            if ($req.Path -eq '/api/login') { Send-WebJson $Client (Invoke-WebLogin -Data $data -Agent $req.Agent -Client $req.ClientAddr); return }
            if ($req.Path -eq '/api/logout') { Send-WebJson $Client (Invoke-WebLogout -Token ([string]$data.token)); return }
            $why = Test-WebSession ([string]$data.token)
            if ($why) { Send-WebJson $Client @{ ok = $false; error = 'bad token'; reason = $why }; return }
            # The container runs until it is stopped: no idle stop, no Quit.
            if ($req.Path -eq '/api/ping') { Send-WebJson $Client @{ ok = $true; server = $true }; return }
            if ($req.Path -eq '/api/quit') { Send-WebJson $Client @{ ok = $false; error = 'The server runs until its container is stopped.' }; return }
            Send-WebJson $Client (Invoke-WebApi -Path $req.Path -Data $data)
            return
        }
        # Sign in with Microsoft (the server version): off to Entra ID, and back.
        if ($req.Method -eq 'GET' -and $req.Path -eq '/auth/login') {
            $start = Start-WebEntraSignIn -Client ([string]$req.ClientAddr)
            Send-WebRedirect -Client $Client -Location $(if ($start.ok) { $start.url } else { "/login.html?why=$($start.why)" }) -SetCookie $(if ($start.ok) { [string]$start.cookie } else { '' }); return
        }
        if ($req.Method -eq 'GET' -and $req.Path -eq '/auth/callback') { Send-WebRedirect -Client $Client -Location (Complete-WebEntraCallback -Query $req.Query -Agent $req.Agent -Cookie ([string]$req.SsoCookie)) -SetCookie 'ica_sso=; Path=/auth/callback; HttpOnly; Secure; SameSite=Lax; Max-Age=0'; return }
        $file = Get-WebStaticFile -Path $req.Path -UiRoot $WebUiRoot
        if ($file) { Send-WebResponse $Client '200 OK' $file.ContentType $file.Bytes }
        else { Send-WebResponse $Client '404 Not Found' 'text/plain' ([Text.Encoding]::UTF8.GetBytes('not found')) }
    }
    catch {
        try { Send-WebJson $Client @{ ok = $false; error = (Protect-LogText $_.Exception.Message) } } catch { }
    }
    finally { try { $Client.Close() } catch { } }
}

$inFlight = New-Object System.Collections.Generic.List[object]
$run = $true
$lastOrphanCheck = Get-Date
$lastScheduleCheck = Get-Date; $scheduleState = @{}
$lastWatchCheck = Get-Date; $watchRun = $null
# 2.80.13: this process is the server - other processes (the nightly run) hand over their log lines and watches.
$Global:App.ServerLoop = $true
try { Import-WebLogHistory } catch { }
try { Import-WebLogRelay } catch { }
# What was watched before the restart, taken up at once (sweep 2.80.13) - not after the first two minutes.
try { Import-WebDeviceWatches } catch { }
while ($run) {
    $pending = $false
    try { $pending = $listener.Server.Poll(200000, [System.Net.Sockets.SelectMode]::SelectRead) } catch { Start-Sleep -Milliseconds 50 }
    if ($pending) {
        $client = $null
        try { $client = $listener.AcceptTcpClient() } catch { $client = $null }
        # At most 64 requests at once: a local program opening connections
        # without end would otherwise queue up runspaces without end.
        if ($client -and $inFlight.Count -ge 64) { try { $client.Close() } catch { }; $client = $null }
        if ($client) {
            $ps = [powershell]::Create()
            $ps.RunspacePool = $pool
            [void]$ps.AddScript($handler).AddArgument($client)
            $inFlight.Add([pscustomobject]@{ PS = $ps; Handle = $ps.BeginInvoke() })
        }
    }
    $still = New-Object System.Collections.Generic.List[object]
    foreach ($item in $inFlight) {
        if ($item.Handle.IsCompleted) {
            try { [void]$item.PS.EndInvoke($item.Handle) } catch { Write-Host "Request error: $($_.Exception.Message)" -ForegroundColor Yellow }
            $item.PS.Dispose()
        }
        else { $still.Add($item) }
    }
    $inFlight = $still
    # A step that ended while no page polled it (reload, closed tab) is finished here.
    if (((Get-Date) - $lastOrphanCheck).TotalSeconds -ge 5) { $lastOrphanCheck = Get-Date; try { Complete-WebOrphanJobs } catch { }; try { Import-WebLogRelay } catch { } }
    # The server version: its own schedule for the nightly and fast-track runs (no Windows scheduled tasks).
    if (((Get-Date) - $lastScheduleCheck).TotalSeconds -ge 30) { $lastScheduleCheck = Get-Date; try { Invoke-WebServerSchedule -State $scheduleState } catch { } }
    # 2.80.4: logs asked for and devices asked to sync - looked at every 2 minutes in a pooled runspace (Graph calls
    # here would hold up the requests), one look at a time.
    # Looked at every 2 minutes, watched or not (sweep 2.80.13: with nothing watched it looked 5 times a second).
    if (((Get-Date) - $lastWatchCheck).TotalSeconds -ge $(if ($Global:App.TestGraph) { 3 } else { 120 }) -and -not ($watchRun -and -not $watchRun.Handle.IsCompleted) -and $($lastWatchCheck = Get-Date; try { Import-WebDeviceWatches } catch { }; $Global:App.DeviceWatches -and $Global:App.DeviceWatches.Count)) {
        if ($watchRun) { try { [void]$watchRun.PS.EndInvoke($watchRun.Handle) } catch { }; $watchRun.PS.Dispose() }
        $wps = [powershell]::Create(); $wps.RunspacePool = $pool
        [void]$wps.AddScript('try { Watch-WebDevices } catch { Write-Log "[WARN] Watching devices: $($_.Exception.Message)" }')
        $watchRun = [pscustomobject]@{ PS = $wps; Handle = $wps.BeginInvoke() }
    }
}

foreach ($item in $inFlight) {
    try { [void]$item.Handle.AsyncWaitHandle.WaitOne(2000); [void]$item.PS.EndInvoke($item.Handle) } catch { }
    $item.PS.Dispose()
}

# Steps still running when the server stops (a deploy, a push, a pull) go on
# in their own process - wait for them and finish them as the page would have,
# or a created app's App ID would never reach the catalog and the next Deploy
# would create it a second time.
Complete-WebJobsAtExit
try { $pool.Close(); $pool.Dispose() } catch { }
try { $listener.Stop() } catch { }
Write-Host "Stopped."
