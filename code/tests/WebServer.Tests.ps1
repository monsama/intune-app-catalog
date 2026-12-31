<#
.SYNOPSIS
    Starts the real web interface server (IntuneDeployment.ps1 -Web
    -NoBrowser) in a child PowerShell and talks to it over HTTP: the page
    and its files, the token, the refusals (wrong Host, foreign Origin, not
    JSON, no token), and the API answers that need no tenant.

    Runs anywhere PowerShell does - the server is plain TcpListener and the
    catalog/settings code, no WinForms.

    pwsh -NoProfile -File code/tests/WebServer.Tests.ps1
#>
$ErrorActionPreference = 'Stop'
$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
$failures = New-Object System.Collections.Generic.List[string]
$passed = 0
function Check([bool]$Condition, [string]$Name, [string]$Detail = '') {
    if ($Condition) { $script:passed++ } else { $script:failures.Add("$Name $Detail") ; Write-Host "FAIL: $Name $Detail" -ForegroundColor Red }
}

$hostExe = (Get-Process -Id $PID).Path
$entry = Join-Path $repoRoot 'IntuneDeployment.ps1'
$outFile = Join-Path ([System.IO.Path]::GetTempPath()) ("websrv-" + [guid]::NewGuid().ToString('N') + ".out")
# A settings file with a folder chosen earlier - saving other settings from
# the web must keep it (a save once wrote back only what it knew about).
$settingsPath = Join-Path $repoRoot "data\intune-deployment-settings.json"
$settingsBackup = if (Test-Path -LiteralPath $settingsPath) { Get-Content -LiteralPath $settingsPath -Raw } else { $null }
[void](New-Item -ItemType Directory -Path (Split-Path $settingsPath -Parent) -Force)
$seedLogs = Join-Path ([IO.Path]::GetTempPath()) ("webtest-logs-" + [guid]::NewGuid().ToString('N').Substring(0, 6))
[void](New-Item -ItemType Directory -Path $seedLogs -Force)
Set-Content -LiteralPath $settingsPath -Value (@{ Folders = @{ Logs = $seedLogs } } | ConvertTo-Json -Compress) -Encoding UTF8

# 2.45.0: a temp folder of its own (inherited by the server it starts) - with the other suites running at the same time,
# another test server took the step record below from the shared temp folder first, and this check failed now and then.
$ownTemp = Join-Path ([System.IO.Path]::GetTempPath()) ("ica-wstest-" + [guid]::NewGuid().ToString('N').Substring(0, 8))
[void](New-Item -ItemType Directory -Path $ownTemp -Force)
$env:TMPDIR = $ownTemp; $env:TEMP = $ownTemp; $env:TMP = $ownTemp
# 2.58.0: winget manifests for the delivery checks, from this folder - the server never asks the network for them here.
$testManifests = Join-Path $ownTemp 'manifests'
$mfOk = Join-Path $testManifests 'manifests/v/Vendor/ZzDelivery/1.0'; [void](New-Item -ItemType Directory -Path $mfOk -Force)
Set-Content -LiteralPath (Join-Path $mfOk 'Vendor.ZzDelivery.installer.yaml') -Encoding UTF8 -Value @"
PackageIdentifier: Vendor.ZzDelivery
PackageVersion: '1.0'
InstallerType: inno
Scope: machine
Installers:
- Architecture: x64
  InstallerUrl: https://example.com/zz-delivery-1.0-x64.exe
  InstallerSha256: $('C' * 64)
ManifestType: installer
ManifestVersion: 1.6.0
"@
$mfZip = Join-Path $testManifests 'manifests/v/Vendor/ZzZipped/2.0'; [void](New-Item -ItemType Directory -Path $mfZip -Force)
Set-Content -LiteralPath (Join-Path $mfZip 'Vendor.ZzZipped.installer.yaml') -Encoding UTF8 -Value @"
PackageIdentifier: Vendor.ZzZipped
PackageVersion: '2.0'
InstallerType: zip
NestedInstallerType: msi
Installers:
- Architecture: x64
  InstallerUrl: https://example.com/zz.zip
  InstallerSha256: $('D' * 64)
"@
$env:INTUNE_CATALOG_TEST_MANIFESTS = $testManifests
# 2.38.42: a step the last run left behind with no result (the server stopped mid-step) - said at start, then forgotten.
$jobDir = Join-Path ([System.IO.Path]::GetTempPath().TrimEnd('/', '\')) 'IntuneAppCatalog-jobs'
[void](New-Item -ItemType Directory -Path $jobDir -Force)
$staleId = [guid]::NewGuid().ToString('N')
$staleRec = Join-Path $jobDir "$staleId.json"
Set-Content -LiteralPath $staleRec -Value (@{ id = $staleId; mode = 'Create ZZ Stale Step'; step = 'createapp'; result = (Join-Path ([System.IO.Path]::GetTempPath()) ".intunepkg_createapp_result_$staleId.json"); log = ''; cleanup = @(); after = @{ Kind = 'deploy'; AppName = 'ZZ Stale Step' }; historyApps = @('ZZ Stale Step'); pid = 0; procStart = 0; owner = 0; started = (Get-Date).ToString('o') } | ConvertTo-Json -Compress) -Encoding UTF8

. (Join-Path $PSScriptRoot 'TestServer.ps1')
# 2.80.76: the server version, signed in (the only version) - the address and the session's token as before.
$started = Start-IcaTestServer -HostExe $hostExe -Entry $entry -OutFile $outFile
$proc = $started.Proc; $url = $started.Url; $token = $started.Token

try {
    Check ([bool]$url) 'the server starts and its admin signs in' "(exited: $($proc.HasExited); output: $(if (Test-Path $outFile) { Get-Content $outFile -Raw }))"
    if (-not $url) { throw 'no server' }

    function Invoke-Raw {
        # A raw request, so Host/Origin can be anything (Invoke-WebRequest won't send a foreign Host).
        param([string]$Method = 'GET', [string]$Path = '/', [string]$HostHeader, [string]$Origin, [string]$ContentType, [string]$Body = '')
        $port = [int]($url -replace '.*:(\d+)$', '$1')
        $client = New-Object System.Net.Sockets.TcpClient('127.0.0.1', $port)
        try {
            $bodyBytes = [Text.Encoding]::UTF8.GetBytes($Body)
            $head = "$Method $Path HTTP/1.1`r`nHost: $(if ($HostHeader) { $HostHeader } else { "127.0.0.1:$port" })`r`n"
            if ($Origin) { $head += "Origin: $Origin`r`n" }
            if ($ContentType) { $head += "Content-Type: $ContentType`r`n" }
            # The server version reads a body over 4 KB only for the open session (its token in X-ICA-Session).
            if ($token) { $head += "X-ICA-Session: $token`r`n" }
            $head += "Content-Length: $($bodyBytes.Length)`r`nConnection: close`r`n`r`n"
            $stream = $client.GetStream()
            $headBytes = [Text.Encoding]::ASCII.GetBytes($head)
            $stream.Write($headBytes, 0, $headBytes.Length); $stream.Write($bodyBytes, 0, $bodyBytes.Length); $stream.Flush()
            $reader = New-Object System.IO.StreamReader($stream)
            $text = $reader.ReadToEnd()
            $split = $text.IndexOf("`r`n`r`n")
            return @{ Status = [int](($text -split ' ')[1]); Headers = $text.Substring(0, [Math]::Max(0, $split)); Body = $(if ($split -ge 0) { $text.Substring($split + 4) } else { '' }) }
        }
        finally { $client.Close() }
    }
    function Invoke-Api([string]$Path, [hashtable]$Data = @{}, [string]$Token = $token) {
        $Data.token = $Token
        $r = Invoke-Raw -Method POST -Path $Path -ContentType 'application/json' -Body ($Data | ConvertTo-Json -Compress -Depth 10)
        return ($r.Body | ConvertFrom-Json)
    }

    # The page and its files
    $page = Invoke-Raw -Path '/'
    Check ($page.Status -eq 200 -and $page.Body -like '*<script src="app.js"*') 'the page is served'
    Check ($page.Headers -match 'Content-Security-Policy: default-src ''self''' -and $page.Headers -match 'X-Frame-Options: DENY' -and $page.Headers -match 'Cache-Control: no-store') 'every response carries the security headers' $page.Headers
    Check ($page.Body -notmatch '<script>[^<]') 'no inline script (the CSP allows none)'
    # 2.38.132: an id used twice - $('x') finds the first, so the second dialog's rows went into the first (Standard groups was empty).
    $dupIds = @([regex]::Matches($page.Body, '\sid="([^"]+)"') | ForEach-Object { $_.Groups[1].Value } | Group-Object -CaseSensitive | Where-Object { $_.Count -gt 1 } | ForEach-Object { $_.Name })
    Check ($dupIds.Count -eq 0) 'every id in the page is used once' ($dupIds -join ', ')
    foreach ($js in 'core.js', 'apps.js', 'tools.js', 'checks.js', 'groups.js', 'updates.js', 'add.js', 'convenience.js', 'guide.js', 'windows.js', 'blocks.js', 'chips.js', 'scripts.js', 'settings.js', 'app.js') {
        Check ((Invoke-Raw -Path "/$js").Status -eq 200 -and $page.Body -like "*<script src=`"$js`" defer>*") "$js is served and loaded by the page"
    }
    Check ((Invoke-Raw -Path '/app.css').Status -eq 200) 'app.css is served'
    # 2.39.0 sweep: the page's scripts share one scope - a function declared in two of them is the later one everywhere
    # (Devices opened the old device dialog; the command blocks wrote into the connection form).
    $uiDir = Join-Path $PSScriptRoot '..\Web\ui'
    $fnNames = @(Get-ChildItem -LiteralPath $uiDir -Filter *.js | ForEach-Object { [regex]::Matches((Get-Content -LiteralPath $_.FullName -Raw), '(?m)^(?:async )?function ([A-Za-z0-9_$]+)') | ForEach-Object { $_.Groups[1].Value } })
    $fnDup = @($fnNames | Group-Object -CaseSensitive | Where-Object { $_.Count -gt 1 } | ForEach-Object { $_.Name })
    Check ($fnNames.Count -gt 100 -and $fnDup.Count -eq 0) 'no function is declared in two of the page''s scripts' ($fnDup -join ', ')
    Check ((Invoke-Raw -Path '/../IntuneDeployment.ps1').Status -eq 404) 'nothing outside the fixed file list'
    Check ((Invoke-Raw -Path '/code/Web/WebApi.ps1').Status -eq 404) 'not even the app''s own files'

    # Refusals
    Check ((Invoke-Raw -Path '/' -HostHeader 'evil.example:80').Status -eq 403) 'a foreign Host is refused (DNS rebinding)'
    Check ((Invoke-Raw -Method POST -Path '/api/state' -ContentType 'application/json' -Origin 'https://evil.example' -Body "{`"token`":`"$token`"}").Status -eq 403) 'a foreign Origin is refused'
    Check ((Invoke-Raw -Method POST -Path '/api/state' -ContentType 'text/plain' -Body "{`"token`":`"$token`"}").Status -eq 403) 'an API call that is not JSON is refused (a cross-site form can''t send JSON)'
    Check ((Invoke-Raw -Method GET -Path '/api/state').Status -eq 403) 'an API GET is refused'
    Check ((Invoke-Api '/api/state' -Token ('0' * 32)).error -eq 'bad token') 'a wrong token gets nothing'
    # Headers that never end: refused once they pass 64 KB, and the server goes on.
    $port0 = [int]($url -replace '.*:(\d+)$', '$1')
    $flood = New-Object System.Net.Sockets.TcpClient('127.0.0.1', $port0)
    try {
        $junk = [Text.Encoding]::ASCII.GetBytes("GET / HTTP/1.1`r`nHost: 127.0.0.1:$port0`r`nX-Pad: " + ('a' * 70000))
        $fs = $flood.GetStream(); $fs.Write($junk, 0, $junk.Length); $fs.Flush(); $fs.ReadTimeout = 15000
        $floodAnswer = (New-Object System.IO.StreamReader($fs)).ReadToEnd()
    }
    catch { $floodAnswer = '' }
    finally { $flood.Close() }
    Check ($floodAnswer -notmatch '200 OK') 'headers over 64 KB are not answered' ($floodAnswer.Substring(0, [Math]::Min(80, $floodAnswer.Length)))
    Check ((Invoke-Raw -Path '/').Status -eq 200) '... and the server still answers afterwards'
    Check ((Invoke-Api '/api/state' -Token '').error -eq 'bad token') 'no token gets nothing'

    # Answers
    $state = Invoke-Api '/api/state'
    Check ($state.ok -and $state.version -match '^\d+\.\d+\.\d+$') 'state: the app version' ($state | ConvertTo-Json -Compress)
    Check ($state.PSObject.Properties.Name -contains 'settings' -and $state.PSObject.Properties.Name -contains 'configured') 'state: settings and whether a connection is set up'
    $catalog = Invoke-Api '/api/catalog'
    Check ($catalog.ok -and $catalog.PSObject.Properties.Name -contains 'apps') 'catalog: a list (empty or not)' ($catalog | ConvertTo-Json -Compress -Depth 4)
    $choice = Invoke-Api '/api/permission-choice'
    Check ($choice.ok -and @($choice.required.name) -contains 'DeviceManagementApps.ReadWrite.All') 'permission choice: the required permissions'
    Check ((Invoke-Api '/api/open' @{ target = 'calc.exe' }).ok -eq $false) 'open: only its fixed targets'
    $folderOpen = Invoke-Api '/api/open' @{ target = 'scripts-folder' }
    Check (-not $folderOpen.ok -and $folderOpen.error) 'open (2.80.76): no folder is opened on the server - said why, never silence' ($folderOpen | ConvertTo-Json -Compress)
    # 2.80.76: what only the desktop app did is gone - not a silent success.
    $goneRoutes = @('/api/job-start', '/api/prereqs', '/api/prereq-install', '/api/winget-module-install', '/api/unattended-status', '/api/unattended-script', '/api/installed-apps', '/api/detection-from-installed')
    $notGone = @($goneRoutes | Where-Object { (Invoke-Api $_).error -ne 'unknown' })
    Check (-not $notGone.Count) 'the desktop app''s routes are gone (Entra sign-in window, prerequisites, unattended task, this PC''s apps)' ($notGone -join ', ')
    Check ((Invoke-Api '/api/no-such-thing').error -eq 'unknown') 'an unknown route says so'
    $conn = Invoke-Api '/api/connection-status'
    Check ($conn.ok -and $conn.state -eq 'none' -and $conn.text -eq 'Not connected') 'connection status: nothing set up says Not connected (the badge), without trying Graph' ($conn | ConvertTo-Json -Compress)
    $jobs = Invoke-Api '/api/jobs'
    Check ($jobs.ok -and @($jobs.jobs).Count -eq 0) 'jobs: none running at start (a reloaded page asks for these)' ($jobs | ConvertTo-Json -Compress)
    # Platform scripts - the local copies (no tenant in CI)
    $scriptName = "Web test script $([guid]::NewGuid().ToString('N').Substring(0, 6))"
    $scriptForm = @{ id = ''; displayName = $scriptName; description = 'from the test'; fileName = ''; runAsAccount = 'system'; runAs32Bit = $false; enforceSignatureCheck = $false
        scriptContent = "Write-Output 'hello'`r`nexit 0"; groups = @('SG-A', 'SG-A', ' ') }
    $emptyScript = Invoke-Api '/api/script-save' @{ destination = 'Local'; originalName = ''; script = @{ displayName = $scriptName; scriptContent = '  '; runAsAccount = 'system' } }
    Check (-not $emptyScript.ok -and $emptyScript.error -like '*empty*') 'scripts: an empty script is refused' ($emptyScript | ConvertTo-Json -Compress)
    $badRunAs = Invoke-Api '/api/script-save' @{ destination = 'Local'; originalName = ''; script = @{ displayName = $scriptName; scriptContent = 'x'; runAsAccount = 'admin' } }
    Check (-not $badRunAs.ok) 'scripts: an unknown run-as account is refused'
    $savedScript = Invoke-Api '/api/script-save' @{ destination = 'Local'; originalName = ''; script = $scriptForm }
    Check ($savedScript.ok -and $savedScript.local) 'scripts: saved locally' ($savedScript | ConvertTo-Json -Compress)
    $listed = Invoke-Api '/api/scripts'
    $row = @($listed.rows) | Where-Object { $_.displayName -eq $scriptName }
    Check ($listed.ok -and -not $listed.tenantRead -and $listed.tenantError -and $row -and $row.local -eq 'Local copy' -and $row.fileName -eq (($scriptName -replace ' ', '-') + '.ps1')) 'scripts: listed as a local copy, file name made from the name, and says Intune was not read' ($listed | ConvertTo-Json -Compress -Depth 4)
    $detail = Invoke-Api '/api/script-get' @{ name = $scriptName }
    Check ($detail.ok -and $detail.script.scriptContent -eq "Write-Output 'hello'`nexit 0" -and @($detail.script.groups).Count -eq 1) 'scripts: reads back (line endings normalised, groups cleaned)' ($detail | ConvertTo-Json -Compress -Depth 4)
    $form2 = $scriptForm.Clone(); $form2.displayName = "$scriptName 2"
    $renamedScript = Invoke-Api '/api/script-save' @{ destination = 'Local'; originalName = $scriptName; script = $form2 }
    $names2 = @((Invoke-Api '/api/scripts').rows.displayName)
    Check ($renamedScript.ok -and $names2 -contains "$scriptName 2" -and $names2 -notcontains $scriptName) 'scripts: a rename replaces the old local file' ($names2 -join ', ')
    Check (-not (Invoke-Api '/api/script-save' @{ destination = 'Intune'; originalName = "$scriptName 2"; script = $scriptForm }).ok) 'scripts: Save to Intune refused without a connection'
    Check (@((Invoke-Api '/api/scripts').rows.displayName) -contains "$scriptName 2") 'scripts: ... and the refused save left the local copy as it was'
    Check (-not (Invoke-Api '/api/script-get' @{ id = '../../users' }).ok) 'scripts: an id that is not a GUID is refused'
    Check (-not (Invoke-Api '/api/script-runstatus' @{ id = '' }).ok) 'scripts: no run status for a script not in Intune'
    $delScript = Invoke-Api '/api/script-delete' @{ name = "$scriptName 2" }
    Check ($delScript.ok -and @((Invoke-Api '/api/scripts').rows.displayName) -notcontains "$scriptName 2") 'scripts: the local copy is deleted'
    Check (-not (Invoke-Api '/api/script-delete' @{ name = "$scriptName 2" }).ok) 'scripts: deleting it again says there is none'
    # 3d: setup and help
    $dg = Invoke-Api '/api/diagnostics'
    Check ($dg.ok -and @($dg.sections).Count -eq 3 -and @($dg.sections[1].lines).Count -ge 7) 'diagnostics: this machine, the catalog and Intune' ($dg | ConvertTo-Json -Compress -Depth 6)
    Check ((@($dg.sections[2].lines.text) -join ' ') -like '*Skipped*') 'diagnostics: Intune is skipped without a connection'
    Check ((Invoke-Api '/api/certs-all').ok) 'certificates: the list on this machine (empty where there is no certificate store)'
    $usable = Invoke-Api '/api/certs-local'
    Check ($usable.ok -and $usable.PSObject.Properties.Name -contains 'expired' -and $usable.PSObject.Properties.Name -contains 'noKey') 'certificates: the picker says how many it left out, and why' ($usable | ConvertTo-Json -Compress)
    Check (-not (Invoke-Api '/api/cert-delete-local' @{ thumbprint = '..\..\x'; store = 'CurrentUser' }).ok) 'certificates: a thumbprint that is not one is refused'
    Check (-not (Invoke-Api '/api/cert-delete-local' @{ thumbprint = ('A' * 40); store = 'Root' }).ok) 'certificates: only the two personal stores'
    # 2.45.0: looked for until it is there (20 s at most) - under load (the test suites in parallel) the start's check of
    # unfinished steps had not written its line yet when it was read once, and the check failed now and then.
    $staleDeadline = (Get-Date).AddSeconds(20)
    do { $log = Invoke-Api '/api/log' @{ from = 0 }; if (($log | ConvertTo-Json -Depth 4 -Compress) -like '*was running when the app last stopped*' -and -not (Test-Path -LiteralPath $staleRec)) { break }; Start-Sleep -Milliseconds 500 } while ((Get-Date) -lt $staleDeadline)
    Check (-not (Test-Path -LiteralPath $staleRec) -and (($log | ConvertTo-Json -Depth 4 -Compress) -like '*Create ZZ Stale Step was running when the app last stopped*')) 'a step left unfinished by the last run is said at start and forgotten' ($log | ConvertTo-Json -Depth 3 -Compress)
    Check ($log.ok -and (@($log.lines.Text) -join "`n") -like '*Web interface started*') 'log: the server''s own lines for the Activity box'
    # 2.80.13: a line another process (the nightly run) logged reaches the page's log - its relay file, read every few seconds.
    $relayFile = Join-Path $seedLogs ('relay-' + (Get-Date).ToString('yyyy-MM-dd') + '.log')
    Add-Content -LiteralPath $relayFile -Value ("$((Get-Date).ToString('yyyy-MM-dd HH:mm:ss')) [OK] ZZ Relay: released 9.9 to the pilot groups.") -Encoding UTF8
    $relayDeadline = (Get-Date).AddSeconds(20); $relaySeen = $false
    do { Start-Sleep -Milliseconds 500; $relaySeen = ((Invoke-Api '/api/log' @{ from = 0 }) | ConvertTo-Json -Depth 4 -Compress) -like '*ZZ Relay: released 9.9*' } while (-not $relaySeen -and (Get-Date) -lt $relayDeadline)
    Check $relaySeen 'log: a line another process (the nightly run) logged reaches the page and the bell'

    # 2.38.47: a packages folder no app uses is listed and moved to Backups; removing an own-installer app takes its folder along.
    $pkgRoot = (Invoke-Api '/api/packaging').packagesFolder
    $orphan = 'ZZ-Orphan-' + [guid]::NewGuid().ToString('N').Substring(0, 6)
    [void](New-Item -ItemType Directory -Path (Join-Path $pkgRoot $orphan) -Force); Set-Content -LiteralPath (Join-Path (Join-Path $pkgRoot $orphan) 'setup.msi') -Value 'x'
    $pk = Invoke-Api '/api/packaging'
    Check (@($pk.orphans | Where-Object { $_.name -eq $orphan }).Count -eq 1) 'packages: a folder no app uses is listed' ($pk.orphans | ConvertTo-Json -Compress)
    $cl = Invoke-Api '/api/packages-cleanup'
    Check ($cl.ok -and @($cl.moved) -contains $orphan -and -not (Test-Path -LiteralPath (Join-Path $pkgRoot $orphan))) 'packages: Clean up moves it out of the packages folder' ($cl | ConvertTo-Json -Compress)
    # 2.38.59: on a file system that tells capitals apart (Linux), a folder spelled like an app's but with other capitals
    # is not that app's - it is listed, and the app's own one isn't.
    $caseName = 'zz case ' + [guid]::NewGuid().ToString('N').Substring(0, 6)
    [void](Invoke-Api '/api/app-save' @{ originalName = ''; app = @{ appName = $caseName; wingetId = ''; appId = ''; requiredFor = @(); availableFor = @(); uninstallFor = @(); excludeFor = @() } })
    $caseOwn = Join-Path $pkgRoot ($caseName.Replace(' ', '-')); $caseOther = Join-Path $pkgRoot ($caseName.Replace(' ', '-').ToUpperInvariant())
    [void](New-Item -ItemType Directory -Path $caseOwn -Force); Set-Content -LiteralPath (Join-Path $caseOwn 'setup.msi') -Value 'x'
    [void](New-Item -ItemType Directory -Path $caseOther -Force); Set-Content -LiteralPath (Join-Path $caseOther 'old.msi') -Value 'x'
    $caseSensitive = @(Get-ChildItem -LiteralPath $pkgRoot -Directory | Where-Object { $_.Name -ieq (Split-Path $caseOwn -Leaf) }).Count -eq 2
    $pkC = Invoke-Api '/api/packaging'
    if ($caseSensitive) { Check (@($pkC.orphans | Where-Object { $_.name -ceq (Split-Path $caseOther -Leaf) }).Count -eq 1 -and -not @($pkC.orphans | Where-Object { $_.name -ceq (Split-Path $caseOwn -Leaf) }).Count) 'packages: a folder with other capitals than the app''s is listed (Linux), the app''s own is not' ($pkC.orphans | ConvertTo-Json -Compress) }
    else { Check (-not @($pkC.orphans | Where-Object { $_.name -ieq (Split-Path $caseOwn -Leaf) }).Count) 'packages: the app''s folder is not listed, whatever its capitals (Windows)' ($pkC.orphans | ConvertTo-Json -Compress) }
    # Renamed with other capitals only: on Linux its folder follows (it stayed behind, and a second one was made).
    Remove-Item -LiteralPath $caseOther -Recurse -Force -ErrorAction SilentlyContinue
    $caseNew = $caseName.ToUpperInvariant()
    $caseGet = Invoke-Api '/api/app-get' @{ name = $caseName }
    $caseApp = $caseGet.app; $caseApp.appName = $caseNew
    $caseRen = Invoke-Api '/api/app-save' @{ originalName = $caseName; version = $caseGet.version; app = $caseApp }
    $caseNewDir = Join-Path $pkgRoot ($caseNew.Replace(' ', '-'))
    if ($caseSensitive) { Check ($caseRen.ok -and @(Get-ChildItem -LiteralPath $pkgRoot -Directory | Where-Object { $_.Name -ceq (Split-Path $caseNewDir -Leaf) }).Count -eq 1 -and -not @(Get-ChildItem -LiteralPath $pkgRoot -Directory | Where-Object { $_.Name -ceq (Split-Path $caseOwn -Leaf) }).Count) 'rename with other capitals only: its packages folder follows (Linux)' ($caseRen | ConvertTo-Json -Compress) }
    [void](Invoke-Api '/api/app-remove' @{ name = $(if ($caseRen.ok) { $caseNew } else { $caseName }) })
    # 2.38.61: Clean up moves the folder it found - "zz space x" (made by hand) is not the app "zz space x"'s "zz-space-x".
    $spName = 'zz space ' + [guid]::NewGuid().ToString('N').Substring(0, 6)
    [void](Invoke-Api '/api/app-save' @{ originalName = ''; app = @{ appName = $spName; wingetId = ''; appId = ''; requiredFor = @(); availableFor = @(); uninstallFor = @(); excludeFor = @() } })
    $spOwn = Join-Path $pkgRoot ($spName.Replace(' ', '-')); $spStray = Join-Path $pkgRoot $spName
    [void](New-Item -ItemType Directory -Path $spOwn -Force); Set-Content -LiteralPath (Join-Path $spOwn 'setup.msi') -Value 'x'
    [void](New-Item -ItemType Directory -Path $spStray -Force); Set-Content -LiteralPath (Join-Path $spStray 'old.msi') -Value 'x'
    $spCl = Invoke-Api '/api/packages-cleanup'
    Check ($spCl.ok -and @($spCl.moved) -contains $spName -and (Test-Path -LiteralPath (Join-Path $spOwn 'setup.msi')) -and -not (Test-Path -LiteralPath $spStray)) 'packages: Clean up moves the unused folder it found, not the app''s folder its name resembles' ($spCl | ConvertTo-Json -Compress)
    [void](Invoke-Api '/api/app-remove' @{ name = $spName })
    $ownName = 'ZZ Own Remove ' + [guid]::NewGuid().ToString('N').Substring(0, 6)
    [void](Invoke-Api '/api/app-save' @{ originalName = ''; app = @{ appName = $ownName; wingetId = ''; appId = ''; requiredFor = @(); availableFor = @(); uninstallFor = @(); excludeFor = @() } })
    $ownDir = Join-Path $pkgRoot ($ownName.Replace(' ', '-'))
    [void](New-Item -ItemType Directory -Path $ownDir -Force); Set-Content -LiteralPath (Join-Path $ownDir 'setup.msi') -Value 'x'
    $rm = Invoke-Api '/api/app-remove' @{ name = $ownName }
    Check ($rm.ok -and $rm.packagesMoved -and -not (Test-Path -LiteralPath $ownDir)) 'remove from catalog: an own installer''s packages folder goes to Backups with it' ($rm | ConvertTo-Json -Compress)

    # The app editor: add, rename, refuse a clash, remove - in the catalog
    # folder of this checkout (data\ is git-ignored, so nothing real is touched).
    $testName = 'Web Test App ' + [guid]::NewGuid().ToString('N').Substring(0, 6)
    $added = Invoke-Api '/api/app-save' @{ originalName = ''; app = @{ appName = $testName; wingetId = 'Vendor.WebTest'; appId = ''; requiredFor = @('SG-A', 'SG-A', ' '); availableFor = @(); uninstallFor = @(); excludeFor = @(); metadata = @{ description = 'from the test' } } }
    Check ($added.ok -and $added.name -eq $testName) 'editor: a new app is saved' ($added | ConvertTo-Json -Compress)
    $got = Invoke-Api '/api/app-get' @{ name = $testName }
    Check ($got.ok -and $got.app.wingetId -eq 'Vendor.WebTest' -and @($got.app.requiredFor).Count -eq 1) 'editor: it reads back, groups cleaned (blank and duplicate dropped)' ($got | ConvertTo-Json -Compress -Depth 5)
    Check ($got.app.metadata.description -eq 'from the test' -and $got.app.hasMetadata) 'editor: metadata created from the defaults plus what was typed'
    $row = @((Invoke-Api '/api/catalog').apps | Where-Object { $_.name -eq $testName })[0]
    Check ($row -and @($row.requiredFor) -contains 'SG-A' -and $row.PSObject.Properties.Name -contains 'excludeFor') 'apps list: each app''s groups per role (Remove groups offers them)' ($row | ConvertTo-Json -Compress -Depth 3)
    Check ($got.version -match '^[0-9A-F]{64}$') 'editor: the app comes with a fingerprint of its file' ([string]$got.version)
    # Something else (a deploy saving its App ID) changes the file while the editor is open.
    $changedId = '11111111-2222-3333-4444-555555555555'
    $fix = Invoke-Api '/api/checks-fix' @{ catalogName = $testName; action = 'SetAppId'; value = $changedId }
    Check ($fix.ok) 'editor: the file changes while the editor is open' ($fix | ConvertTo-Json -Compress)
    $stale = Invoke-Api '/api/app-save' @{ originalName = $testName; version = $got.version; app = @{ appName = $testName; wingetId = 'Vendor.WebTest'; appId = ''; requiredFor = @('SG-A'); metadata = @{ description = 'from the test' } } }
    Check (-not $stale.ok -and $stale.stale -and $stale.error -like '*changed since you opened it*') 'editor: a save from before that change is refused' ($stale | ConvertTo-Json -Compress)
    $kept = Invoke-Api '/api/app-get' @{ name = $testName }
    Check ($kept.app.appId -eq $changedId -and $kept.version -ne $got.version) 'editor: ... and the App ID saved meanwhile is kept' ($kept.app | ConvertTo-Json -Compress -Depth 3)
    $fresh = Invoke-Api '/api/app-save' @{ originalName = $testName; version = $kept.version; app = @{ appName = $testName; wingetId = 'Vendor.WebTest'; appId = ''; requiredFor = @('SG-A'); metadata = @{ description = 'from the test' } } }
    Check ($fresh.ok) 'editor: a save from the current file goes through' ($fresh | ConvertTo-Json -Compress)
    # Ten saves of one app at the same time: each completes, the file stays valid JSON.
    # Runspaces rather than Start-ThreadJob, which Windows PowerShell 5.1 doesn't have.
    $port = [int]($url -replace '.*:(\d+)$', '$1')
    $send = {
        param($port, $body)
        $client = New-Object System.Net.Sockets.TcpClient('127.0.0.1', $port)
        try {
            $bytes = [Text.Encoding]::UTF8.GetBytes($body)
            $head = [Text.Encoding]::ASCII.GetBytes("POST /api/checks-fix HTTP/1.1`r`nHost: 127.0.0.1:$port`r`nContent-Type: application/json`r`nX-ICA-Session: $token`r`nContent-Length: $($bytes.Length)`r`nConnection: close`r`n`r`n")
            $stream = $client.GetStream(); $stream.Write($head, 0, $head.Length); $stream.Write($bytes, 0, $bytes.Length); $stream.Flush()
            $text = (New-Object System.IO.StreamReader($stream)).ReadToEnd()
            $text.Substring($text.IndexOf("`r`n`r`n") + 4) | ConvertFrom-Json
        }
        finally { $client.Close() }
    }
    $pool = [runspacefactory]::CreateRunspacePool(1, 10); $pool.Open()
    $running = foreach ($n in 1..10) {
        $ps = [powershell]::Create(); $ps.RunspacePool = $pool
        $body = @{ token = $token; catalogName = $testName; action = 'SetWingetId'; value = "Vendor.WebTest$n" } | ConvertTo-Json -Compress
        [void]$ps.AddScript($send).AddArgument($port).AddArgument($body)
        @{ PS = $ps; Handle = $ps.BeginInvoke() }
    }
    $answers = foreach ($r in $running) { try { $r.PS.EndInvoke($r.Handle) } finally { $r.PS.Dispose() } }
    $pool.Close()
    $after = Invoke-Api '/api/app-get' @{ name = $testName }
    Check (@($answers | Where-Object { $_.ok }).Count -eq 10 -and $after.ok -and $after.app.wingetId -match '^Vendor\.WebTest\d+$') 'editor: ten changes at once all go through, one after another' ("$(@($answers | ConvertTo-Json -Compress)) / $($after.app.wingetId)")
    [void](Invoke-Api '/api/app-save' @{ originalName = $testName; app = @{ appName = $testName; wingetId = 'Vendor.WebTest'; appId = ''; requiredFor = @('SG-A'); metadata = @{ description = 'from the test' } } })
    # Earlier versions: every save above kept a copy; one goes back.
    $hist = Invoke-Api '/api/app-backups' @{ name = $testName }
    $older = @($hist.backups | Where-Object { @($_.changed).Count -gt 0 }) | Select-Object -First 1
    Check ($hist.ok -and @($hist.backups).Count -ge 1 -and $older) 'history: earlier versions of the app are listed, with what differs' ($hist | ConvertTo-Json -Compress -Depth 4)
    if ($older) {
        $before = (Invoke-Api '/api/app-get' @{ name = $testName }).app
        $restored = Invoke-Api '/api/app-restore' @{ name = $testName; id = $older.id }
        $afterRestore = (Invoke-Api '/api/app-get' @{ name = $testName }).app
        Check ($restored.ok -and ($afterRestore | ConvertTo-Json -Compress -Depth 6) -ne ($before | ConvertTo-Json -Compress -Depth 6)) 'history: a restore puts that version back' ($restored | ConvertTo-Json -Compress)
        $hist2 = Invoke-Api '/api/app-backups' @{ name = $testName }
        Check (@($hist2.backups).Count -gt @($hist.backups).Count) 'history: ... and keeps the version before the restore as a copy too'
        # A copy changed in the Backups folder (a share others may write to) isn't taken back; one the catalog recorded is.
        Check (@($hist2.backups | Where-Object { $_.verified }).Count -ge 1) 'backups: copies this app wrote are recorded by the catalog (verified)'
        $bkf = @((Invoke-Api '/api/prefs').folders | Where-Object { $_.key -eq 'Backups' })[0]
        $bkRoot = if ($bkf.chosen) { $bkf.chosen } else { $bkf.default }
        $victim = $hist2.backups[0]
        $victimPath = Join-Path $bkRoot ($victim.id -replace '/', [IO.Path]::DirectorySeparatorChar)
        Add-Content -LiteralPath $victimPath -Value ' '
        $tampered = Invoke-Api '/api/app-restore' @{ name = $testName; id = $victim.id }
        Check (-not $tampered.ok -and $tampered.error -like '*changed in the Backups folder*') 'backups: a copy changed in the Backups folder is not restored' ($tampered | ConvertTo-Json -Compress)
        Check (Test-Path -LiteralPath (Join-Path (Invoke-Api '/api/catalog').path '.integrity')) 'history: kept next to the catalog (.integrity), not in the Backups folder'
    }
    Check (-not (Invoke-Api '/api/app-restore' @{ name = $testName; id = '../../settings.json' }).ok) 'history: an id that is not a backup is refused'
    Check (-not (Invoke-Api '/api/app-restore' @{ name = $testName; id = 'app-edit_2020-01-01/000000_Other-App.json' }).ok) 'history: a backup of another app is refused'
    [void](Invoke-Api '/api/app-save' @{ originalName = $testName; app = @{ appName = $testName; wingetId = 'Vendor.WebTest'; appId = ''; requiredFor = @('SG-A'); metadata = @{ description = 'from the test' } } })
    $bad = Invoke-Api '/api/app-save' @{ originalName = ''; app = @{ appName = $testName; wingetId = ''; appId = '' } }
    Check (-not $bad.ok -and $bad.error -like '*already called*') 'editor: a second app with the same name is refused' ($bad | ConvertTo-Json -Compress)
    $badId = Invoke-Api '/api/app-save' @{ originalName = $testName; app = @{ appName = $testName; wingetId = 'Vendor.WebTest'; appId = '../../groups/x' } }
    Check (-not $badId.ok -and $badId.error -like '*GUID*') 'editor: an App ID that is not a GUID is refused'
    $badWinget = Invoke-Api '/api/app-save' @{ originalName = $testName; app = @{ appName = $testName; wingetId = 'Foo$(calc)'; appId = '' } }
    Check (-not $badWinget.ok -and $badWinget.error -like '*Winget ID*') 'editor: a Winget ID winget would not accept is refused'
    $renamed = Invoke-Api '/api/app-save' @{ originalName = $testName; app = @{ appName = "$testName renamed"; wingetId = 'Vendor.WebTest'; appId = ''; requiredFor = @('SG-A'); metadata = @{ description = 'from the test' } } }
    $names = @((Invoke-Api '/api/catalog').apps.name)
    Check ($renamed.ok -and $names -contains "$testName renamed" -and $names -notcontains $testName) 'editor: a rename replaces the old file' ($names -join ', ')
    $rn = "$testName renamed"
    $deployBase = @{ architecture = @('x64'); installContext = 'User'; minOSKey = 'W10_22H2'; installTimeMinutes = '60'; deviceRestartBehavior = 'basedOnReturnCode'
        minDiskSpaceMB = '0'; minMemoryMB = '0'; minProcessors = '0'; minCpuSpeedMHz = '0'; allowAvailableUninstall = $true
        returnCodes = @(@{ returnCode = '0'; type = 'success' }, @{ returnCode = '3010'; type = 'softReboot' }); dependencies = @() }
    function New-DeployEdit($Deploy) { @{ originalName = $rn; app = @{ appName = $rn; wingetId = 'Vendor.WebTest'; appId = ''; requiredFor = @('SG-A'); metadata = @{ description = 'from the test' }; deploy = $Deploy } } }
    $d = $deployBase.Clone(); $d.detection = @{ type = 'Registry'; keyPath = ' '; detectionType = 'exists'; operator = 'notConfigured' }
    $noKey = Invoke-Api '/api/app-save' (New-DeployEdit $d)
    Check (-not $noKey.ok -and $noKey.error -like '*key path*') 'deploy settings: a registry rule without a key path is refused' ($noKey | ConvertTo-Json -Compress)
    $d = $deployBase.Clone(); $d.detection = @{ type = '' }; $d.dependencies = @($rn)
    $selfDep = Invoke-Api '/api/app-save' (New-DeployEdit $d)
    Check (-not $selfDep.ok -and $selfDep.error -like '*itself*') 'deploy settings: an app depending on itself is refused' ($selfDep | ConvertTo-Json -Compress)
    $d = $deployBase.Clone(); $d.detection = @{ type = '' }; $d.dependencies = @('No Such App')
    $badDep = Invoke-Api '/api/app-save' (New-DeployEdit $d)
    Check (-not $badDep.ok -and $badDep.error -like '*catalog*') 'deploy settings: a dependency that is not in the catalog is refused'
    $d = $deployBase.Clone(); $d.detection = @{ type = 'File'; path = 'C:\Program Files\Vendor'; name = 'app.exe'; detectionType = 'version'; operator = 'greaterThanOrEqual'; value = '1.2'; check32Bit = $false }
    $okDeploy = Invoke-Api '/api/app-save' (New-DeployEdit $d)
    $back = (Invoke-Api '/api/app-get' @{ name = $rn }).app.deploy
    Check ($okDeploy.ok -and $back.detection.type -eq 'File' -and $back.detection.name -eq 'app.exe' -and $back.detection.operator -eq 'greaterThanOrEqual') 'deploy settings: a file detection rule is saved and reads back' ($back | ConvertTo-Json -Compress -Depth 5)
    Check ($back.installContext -eq 'User' -and @($back.returnCodes).Count -eq 2 -and (@($back.returnCodes | Where-Object { $_.returnCode -eq 3010 }).type -eq 'softReboot')) 'deploy settings: install context and return codes saved' ($back | ConvertTo-Json -Compress -Depth 5)
    $keep = Invoke-Api '/api/app-save' @{ originalName = $rn; app = @{ appName = $rn; wingetId = 'Vendor.WebTest'; appId = ''; requiredFor = @('SG-A'); metadata = @{ description = 'changed' } } }
    Check ($keep.ok -and (Invoke-Api '/api/app-get' @{ name = $rn }).app.deploy.detection.type -eq 'File') 'deploy settings: a save without them keeps them'
    # Supersedence through the editor
    # (with the file detection rule saved above - later tests expect it kept)
    $d = $deployBase.Clone(); $d.detection = @{ type = 'File'; path = 'C:\Program Files\Vendor'; name = 'app.exe'; detectionType = 'version'; operator = 'greaterThanOrEqual'; value = '1.2'; check32Bit = $false }
    $d.supersedesSet = $true; $d.supersedes = @(@{ appId = 'not-a-guid'; type = 'update' })
    $badSup = Invoke-Api '/api/app-save' (New-DeployEdit $d)
    Check (-not $badSup.ok -and $badSup.error -like '*GUID*') 'supersedence: an App ID that is not a GUID is refused' ($badSup | ConvertTo-Json -Compress)
    $d.supersedes = @(@{ appId = '0b0b0b0b-1111-4222-8333-444455556666'; name = 'Old Tool'; type = 'replace' })
    $okSup = Invoke-Api '/api/app-save' (New-DeployEdit $d)
    $supBack = (Invoke-Api '/api/app-get' @{ name = $rn }).app.deploy
    Check ($okSup.ok -and $supBack.supersedesSet -and @($supBack.supersedes).Count -eq 1 -and @($supBack.supersedes)[0].type -eq 'replace' -and @($supBack.supersedes)[0].name -eq 'Old Tool') 'supersedence: saved and read back' ($supBack | ConvertTo-Json -Compress -Depth 5)
    $d.supersedesSet = $false
    $offSup = Invoke-Api '/api/app-save' (New-DeployEdit $d)
    Check ($offSup.ok -and -not (Invoke-Api '/api/app-get' @{ name = $rn }).app.deploy.supersedesSet) 'supersedence: unticked leaves Intune''s alone (nothing recorded)'
    # The app's icon
    $png = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=='
    $iconEdit = { param($change, $icon) @{ originalName = $rn; app = @{ appName = $rn; wingetId = 'Vendor.WebTest'; appId = ''; requiredFor = @('SG-A'); metadata = @{ description = 'from the test' }; iconChange = $change; icon = $icon } } }
    $badIcon = Invoke-Api '/api/app-save' (& $iconEdit 'set' @{ type = 'image/svg+xml'; value = $png })
    Check (-not $badIcon.ok -and $badIcon.error -like '*PNG*') 'icon: only PNG or JPEG' ($badIcon | ConvertTo-Json -Compress)
    $setIcon = Invoke-Api '/api/app-save' (& $iconEdit 'set' @{ type = 'image/png'; value = $png })
    $icons = Invoke-Api '/api/app-icons' @{ names = @($rn) }
    $row = @((Invoke-Api '/api/catalog').apps) | Where-Object { $_.name -eq $rn }
    Check ($setIcon.ok -and (Invoke-Api '/api/app-get' @{ name = $rn }).app.icon.value -eq $png -and $icons.icons.$rn -like 'data:image/png;base64,*' -and $row.hasIcon) 'icon: saved, read back, listed' ($icons | ConvertTo-Json -Compress)
    [void](Invoke-Api '/api/app-save' (& $iconEdit 'keep' $null))
    Check ((Invoke-Api '/api/app-get' @{ name = $rn }).app.icon.value -eq $png) 'icon: a save that does not touch it keeps it'
    [void](Invoke-Api '/api/app-save' (& $iconEdit 'remove' $null))
    Check ($null -eq (Invoke-Api '/api/app-get' @{ name = $rn }).app.icon) 'icon: removed'
    # History: what one save changed, and that version next to now
    $bks = Invoke-Api '/api/app-backups' @{ name = $rn }
    $cmp = Invoke-Api '/api/app-compare' @{ name = $rn; id = @($bks.backups)[0].id }
    Check ($cmp.ok -and @($cmp.thatSave | Where-Object { $_.field -eq 'icon' }).Count -eq 1) 'history: the newest copy shows the icon removal as what that save changed' ($cmp | ConvertTo-Json -Compress -Depth 4)
    Check (-not (Invoke-Api '/api/app-compare' @{ name = $rn; id = 'app-edit_2000-01-01/000000_nope.json' }).ok) 'history: a copy that is not this app''s is refused'
    # Winget versions: nothing to take before winget was asked
    $tv = Invoke-Api '/api/winget-take-version' @{ names = @($rn) }
    Check ($tv.ok -and @($tv.changed).Count -eq 0 -and @($tv.skipped).Count -eq 1) 'winget version: not taken before winget was asked' ($tv | ConvertTo-Json -Compress)
    Check (-not (Invoke-Api '/api/tenant-setup').ok) 'tenant setup: needs a connection'
    Check (-not (Invoke-Api '/api/install-overview').ok) 'install overview: needs a connection'
    Check (-not (Invoke-Api '/api/alert-test').ok) 'alerts: a test needs a webhook or an email first'
    $badRings = Invoke-Api '/api/prefs-save' @{ releaseRingsText = 'Early adopters SG-1' }
    Check (-not $badRings.ok -and $badRings.error -like 'Release rings*Line 1*') 'release rings: a line without "Name:" is refused, saying which' ($badRings | ConvertTo-Json -Compress)
    # 2.41.0: the standard groups' name - refused before anything is applied, saved on its own, kept by a release-rule save.
    $sgBad = Invoke-Api '/api/prefs-save' @{ checks = @{ pushGroupsOnCreate = $false }; standardGroupName = '{app}' }
    Check (-not $sgBad.ok -and $sgBad.error -like 'Name of standard groups*') 'standard groups name: a pattern without {role} is refused' ($sgBad | ConvertTo-Json -Compress)
    $sgOk = Invoke-Api '/api/prefs-save' @{ standardGroupName = 'win-{target}-{app}-{role}' }
    $sgAfter = Invoke-Api '/api/prefs-save' @{ releasePolicy = @{ Days = 3; StandardGroupName = '{app}-{role}' } }
    $sgNow = (Invoke-Api '/api/prefs').releasePolicy.StandardGroupName
    Check ($sgOk.ok -and $sgAfter.ok -and $sgNow -eq 'win-{target}-{app}-{role}') 'standard groups name: saved on its own and kept by a release-rule save' "now: $sgNow"
    $null = Invoke-Api '/api/prefs-save' @{ standardGroupName = 'win-{target}-{app}-{role}' }
    # 2.80.28: the vulnerability check and the backup's second place - saved, a path that isn't full refused.
    $bcBad = Invoke-Api '/api/prefs-save' @{ releasePolicy = @{ Days = 3; BackupCopyTo = 'backups\here' } }
    $bcOk = Invoke-Api '/api/prefs-save' @{ releasePolicy = @{ Days = 3; BackupCopyTo = '/mnt/ica-backup'; CveCheck = $true } }
    $bcNow = (Invoke-Api '/api/prefs').releasePolicy
    $null = Invoke-Api '/api/prefs-save' @{ releasePolicy = @{ Days = 3 } }
    Check (-not $bcBad.ok -and $bcBad.error -like 'Copy the backup to*' -and $bcOk.ok -and $bcNow.BackupCopyTo -eq '/mnt/ica-backup' -and $bcNow.CveCheck -and -not (Invoke-Api '/api/prefs').releasePolicy.CveCheck) 'nightly settings (2.80.28): vulnerability check and the backup''s second place saved; a relative path refused' ($bcBad | ConvertTo-Json -Compress)
    # 2.55.0: each catalog row says which of its own standard groups it has (Remove standard groups) - by the pattern in
    # Settings, a name in other capitals too, not another group that only looks alike.
    $sgApp = 'zz Std ' + [guid]::NewGuid().ToString('N').Substring(0, 6); $sgSlug = ($sgApp.ToLowerInvariant() -replace '[^a-z0-9]+', '-')
    [void](Invoke-Api '/api/app-save' @{ originalName = ''; app = @{ appName = $sgApp; wingetId = ''; appId = ''; requiredFor = @("win-device-$sgSlug-install", 'SG-Other'); availableFor = @("$sgSlug-available"); uninstallFor = @("WIN-DEVICE-$sgSlug-UNINSTALL"); excludeFor = @() } })
    $sgRow = @((Invoke-Api '/api/catalog').apps | Where-Object { $_.name -eq $sgApp })[0]
    $sgGot = (@($sgRow.stdAssigned) | ForEach-Object { "$($_.field)=$($_.name)" }) -join ','
    Check ($sgGot -eq "requiredFor=win-device-$sgSlug-install,uninstallFor=win-device-$sgSlug-uninstall") 'catalog: an app''s own standard groups by the pattern in Settings (other capitals count, the default pattern''s name does not)' $sgGot
    $null = Invoke-Api '/api/prefs-save' @{ standardGroupName = '{app}-{role}' }
    $sgRow = @((Invoke-Api '/api/catalog').apps | Where-Object { $_.name -eq $sgApp })[0]
    $sgGot = (@($sgRow.stdAssigned) | ForEach-Object { "$($_.field)=$($_.name)" }) -join ','
    Check ($sgGot -eq "availableFor=$sgSlug-available") 'catalog: with the default pattern only its {app}-{role} group counts' $sgGot
    [void](Invoke-Api '/api/app-remove' @{ name = $sgApp })
    # 2.58.0: a Winget app delivered as a package - checked against winget's manifest first, switched back and forth,
    # kept in its file (an editor save keeps it); refused for what can't be one (a .zip, no managed updates, a Store app).
    $dlName = 'zz Delivery ' + [guid]::NewGuid().ToString('N').Substring(0, 6)
    [void](Invoke-Api '/api/app-save' @{ originalName = ''; app = @{ appName = $dlName; wingetId = 'Vendor.ZzDelivery'; appId = ''; managedUpdates = $true; requiredFor = @(); availableFor = @(); uninstallFor = @(); excludeFor = @(); metadata = @{ appVersion = '1.0' } } })
    $dlCheck = Invoke-Api '/api/delivery-check' @{ name = $dlName }
    Check ($dlCheck.ok -and $dlCheck.can -and $dlCheck.type -eq 'inno' -and $dlCheck.file -eq 'zz-delivery-1.0-x64.exe' -and $dlCheck.arguments -like '/VERYSILENT*' -and $dlCheck.delivery -eq 'winget') 'delivery: an Inno installer in winget''s manifest can go into a package - its file and silent switches said' ($dlCheck | ConvertTo-Json -Compress)
    $dlSet = Invoke-Api '/api/app-delivery' @{ name = $dlName; delivery = 'package' }
    $dlRow = @((Invoke-Api '/api/catalog').apps | Where-Object { $_.name -eq $dlName })[0]
    $dlFile = Get-Content -LiteralPath (Join-Path (Invoke-Api '/api/catalog').path ($dlName.Replace(' ', '-') + '.json')) -Raw
    Check ($dlSet.ok -and $dlRow.delivery -eq 'package' -and $dlRow.deliverySent -eq 'winget' -and $dlFile -match '"delivery": "package"') 'delivery: as a package - kept in the app''s file, Intune still as sent' ($dlSet | ConvertTo-Json -Compress)
    $dlGet = Invoke-Api '/api/app-get' @{ name = $dlName }
    # 2.79.8: the file's new version comes back - an editor open on the app saves after the switch (it was "changed since you opened it").
    Check ($dlSet.version -and $dlSet.version -eq $dlGet.version) 'delivery (2.79.8): the switch says the file''s new version - the open editor takes it' "$($dlSet.version) / $($dlGet.version)"
    $dlEd = $dlGet.app; $dlEd.metadata.notes = 'edited'
    [void](Invoke-Api '/api/app-save' @{ originalName = $dlName; version = $dlGet.version; app = $dlEd })
    Check ((@((Invoke-Api '/api/catalog').apps | Where-Object { $_.name -eq $dlName })[0]).delivery -eq 'package') 'delivery: an editor save keeps it'
    $dlBack = Invoke-Api '/api/app-delivery' @{ name = $dlName; delivery = 'winget' }
    Check ($dlBack.ok -and (@((Invoke-Api '/api/catalog').apps | Where-Object { $_.name -eq $dlName })[0]).delivery -eq 'winget') 'delivery: back to winget with one setting'
    $zipName = 'zz Zipped ' + [guid]::NewGuid().ToString('N').Substring(0, 6)
    [void](Invoke-Api '/api/app-save' @{ originalName = ''; app = @{ appName = $zipName; wingetId = 'Vendor.ZzZipped'; appId = ''; managedUpdates = $true; requiredFor = @(); availableFor = @(); uninstallFor = @(); excludeFor = @(); metadata = @{ appVersion = '2.0' } } })
    $zipSet = Invoke-Api '/api/app-delivery' @{ name = $zipName; delivery = 'package' }
    $plainName = 'zz Unmanaged ' + [guid]::NewGuid().ToString('N').Substring(0, 6)
    [void](Invoke-Api '/api/app-save' @{ originalName = ''; app = @{ appName = $plainName; wingetId = 'Vendor.ZzDelivery'; appId = ''; managedUpdates = $false; requiredFor = @(); availableFor = @(); uninstallFor = @(); excludeFor = @() } })
    $plainSet = Invoke-Api '/api/app-delivery' @{ name = $plainName; delivery = 'package' }
    Check (-not $zipSet.ok -and $zipSet.error -like '*.zip*stays with winget*' -and -not $plainSet.ok -and $plainSet.error -like '*managed updates*' -and (@((Invoke-Api '/api/catalog').apps | Where-Object { $_.name -eq $zipName })[0]).delivery -eq 'winget') 'delivery: refused with the reason for a .zip installer and for an app without managed updates - it stays with winget' "$($zipSet.error) | $($plainSet.error)"
    foreach ($n in $dlName, $zipName, $plainName) { [void](Invoke-Api '/api/app-remove' @{ name = $n }) }
    $badAlert = Invoke-Api '/api/prefs-save' @{ alerts = @{ level = 'always'; webhookUrl = 'http://not-https.example/x' } }
    Check (-not $badAlert.ok -and $badAlert.error -like '*https*') 'alerts: a webhook that is not https is refused' ($badAlert | ConvertTo-Json -Compress)
    Check (-not (Invoke-Api '/api/inventory-suggestions').ok) 'apps worth adding: needs a connection'
    $hc0 = Invoke-Api '/api/health'
    Check ($hc0.ok -and @($hc0.checks | Where-Object { $_.level -eq 'failed' -and $_.text -like '*connection*' }).Count -eq 1) 'health: no connection is a problem, said plainly' ($hc0 | ConvertTo-Json -Compress -Depth 4)
    $tr = Invoke-Api '/api/updates-trend'
    Check ($tr.ok -and @($tr.points).Count -eq 0) 'updates trend: no nightly run yet - no points'
    $uoff = Invoke-Api '/api/updates-overview'
    Check ($uoff.ok -and -not $uoff.connected -and $null -ne $uoff.summary -and @($uoff.rows | Where-Object { $null -ne $_.installed }).Count -eq 0) 'updates page: without a connection, the catalog''s side only - no counts' ($uoff | ConvertTo-Json -Compress -Depth 4)
    # 2.38.126: renamed, what was last sent of it follows the app (it was lost, and the new name wasn't a change to send).
    $snOld = 'ZZ Sent Old'; $snNew = 'ZZ Sent New'
    [void](Invoke-Api '/api/app-save' @{ originalName = ''; app = @{ appName = $snOld; wingetId = 'Vendor.ZZSent'; appId = ''; requiredFor = @(); availableFor = @(); uninstallFor = @(); excludeFor = @(); metadata = @{ description = 'd' } } })
    $snFile = Join-Path (Join-Path (Invoke-Api '/api/catalog').path '.integrity') 'sent.json'
    $snBefore = if (Test-Path -LiteralPath $snFile) { Get-Content -LiteralPath $snFile -Raw } else { $null }
    [void](New-Item -ItemType Directory -Path (Split-Path $snFile) -Force)
    $snMap = if ($snBefore) { $snBefore | ConvertFrom-Json } else { [pscustomobject]@{} }
    $snMap | Add-Member -NotePropertyName 'ZZ-Sent-Old' -NotePropertyValue ([pscustomobject]@{ s = 'abc'; g = 'def'; sv = '{"name":"ZZ Sent Old"}'; gv = ''; si = ''; gi = ''; st = ''; gt = ''; pt = '' }) -Force
    [System.IO.File]::WriteAllText($snFile, ($snMap | ConvertTo-Json -Depth 4))
    $snApp = (Invoke-Api '/api/app-get' @{ name = $snOld }).app; $snApp.appName = $snNew
    $snRen = Invoke-Api '/api/app-save' @{ originalName = $snOld; version = (Invoke-Api '/api/app-get' @{ name = $snOld }).version; app = $snApp }
    $snAfter = Get-Content -LiteralPath $snFile -Raw | ConvertFrom-Json
    Check ($snRen.ok -and $snAfter.'ZZ-Sent-New' -and $snAfter.'ZZ-Sent-New'.s -eq 'abc' -and -not $snAfter.'ZZ-Sent-Old') 'rename (2.38.126): what was last sent of the app goes with it to its new name' (($snAfter | ConvertTo-Json -Compress -Depth 3) + ' / ' + ($snRen | ConvertTo-Json -Compress))
    [void](Invoke-Api '/api/app-remove' @{ name = $snNew })
    # 2.38.127: an app in Intune never sent from here (nothing known of what was sent) - renamed, the name is a change to send.
    $snX = 'ZZ Sent Never'; $snY = 'ZZ Sent Never Renamed'
    [void](Invoke-Api '/api/app-save' @{ originalName = ''; app = @{ appName = $snX; wingetId = 'Vendor.ZZNever'; appId = 'abcdef01-2345-4678-9abc-def012345678'; requiredFor = @(); availableFor = @(); uninstallFor = @(); excludeFor = @(); metadata = @{ description = 'd' } } })
    $snXApp = (Invoke-Api '/api/app-get' @{ name = $snX }); $snXRec = $snXApp.app; $snXRec.appName = $snY
    [void](Invoke-Api '/api/app-save' @{ originalName = $snX; version = $snXApp.version; app = $snXRec })
    $snRow = @((Invoke-Api '/api/catalog').apps | Where-Object { $_.name -eq $snY })[0]
    $snDiff = Invoke-Api '/api/unsent-diff' @{ name = $snY }
    Check ($snRow.unsent -eq 'settings' -and @($snDiff.rows).Count -eq 1 -and $snDiff.rows[0].field -eq 'Name' -and $snDiff.rows[0].sent -eq $snX -and $snDiff.rows[0].now -eq $snY) 'rename (2.38.127): an app never sent from here shows its new name as the change to send, and only it' (($snRow | ConvertTo-Json -Compress) + ' / ' + ($snDiff | ConvertTo-Json -Compress -Depth 4))
    [void](Invoke-Api '/api/app-remove' @{ name = $snY })
    # 2.38.133: renamed and changed in the same save - the other change shows too (it counted as sent).
    $smX = 'ZZ Sent Both'; $smY = 'ZZ Sent Both Renamed'
    [void](Invoke-Api '/api/app-save' @{ originalName = ''; app = @{ appName = $smX; wingetId = 'Vendor.ZZBoth'; appId = 'abcdef01-2345-4678-9abc-def012345679'; requiredFor = @(); availableFor = @(); uninstallFor = @(); excludeFor = @(); metadata = @{ description = 'old text' } } })
    $smApp = (Invoke-Api '/api/app-get' @{ name = $smX }); $smRec = $smApp.app; $smRec.appName = $smY; $smRec.metadata.description = 'new text'
    [void](Invoke-Api '/api/app-save' @{ originalName = $smX; version = $smApp.version; app = $smRec })
    $smFields = @((Invoke-Api '/api/unsent-diff' @{ name = $smY }).rows | ForEach-Object { $_.field })
    Check ($smFields -contains 'Name' -and $smFields -contains 'Description') 'rename (2.38.133): renamed and changed in one save - both show as changes to send' ($smFields -join ', ')
    [void](Invoke-Api '/api/app-remove' @{ name = $smY })
    if ($null -ne $snBefore) { [System.IO.File]::WriteAllText($snFile, $snBefore) } else { Remove-Item -LiteralPath $snFile -Force -ErrorAction SilentlyContinue }
    # winget's versions kept in a file (2.38.119): what the nightly run (a process of its own) asked shows in the lists;
    # an entry that isn't a winget ID and a version is left out.
    $wkName = 'ZZ Winget Kept'
    [void](Invoke-Api '/api/app-save' @{ originalName = ''; app = @{ appName = $wkName; wingetId = 'Vendor.ZZKept'; appId = ''; requiredFor = @(); availableFor = @(); uninstallFor = @(); excludeFor = @(); metadata = @{ description = 'd'; appVersion = '1.0' } } })
    $wkFile = Join-Path (Join-Path (Invoke-Api '/api/catalog').path '.integrity') 'winget-latest.json'
    $wkBefore = if (Test-Path -LiteralPath $wkFile) { Get-Content -LiteralPath $wkFile -Raw } else { $null }
    [void](New-Item -ItemType Directory -Path (Split-Path $wkFile) -Force)
    [System.IO.File]::WriteAllText($wkFile, '{"at":"2026-01-02T03:04:05Z","versions":{"vendor.zzkept":"2.5","bad id $(x)":"9","vendor.zzother":"1 & 2"}}')
    $wkRow = @((Invoke-Api '/api/catalog').apps | Where-Object { $_.name -eq $wkName })[0]
    Check ($wkRow -and $wkRow.wingetVersion -eq '2.5' -and $wkRow.newerOnWinget) 'winget versions kept: what the nightly run asked shows in the Apps list (2.38.119)' ($wkRow | ConvertTo-Json -Compress -Depth 3)
    $wkUo = Invoke-Api '/api/updates-overview'
    Check ($wkUo.ok -and $wkUo.wingetAt -eq '2026-01-02T03:04:05Z') 'winget versions kept: the Updates page says when winget was last asked' ([string]$wkUo.wingetAt)
    $wkAll = Invoke-Api '/api/catalog'
    Check (-not @($wkAll.apps | Where-Object { $_.wingetVersion -in '9', '1 & 2' }).Count) 'winget versions kept: entries that are not an ID and a version are left out'
    [void](Invoke-Api '/api/app-remove' @{ name = $wkName })
    if ($null -ne $wkBefore) { [System.IO.File]::WriteAllText($wkFile, $wkBefore) } else { Remove-Item -LiteralPath $wkFile -Force -ErrorAction SilentlyContinue }
    # Groups (no tenant in CI): what the catalog uses, and the refusals
    $gl = Invoke-Api '/api/groups'
    $sga = @($gl.groups) | Where-Object { $_.name -eq 'SG-A' }
    Check ($gl.ok -and $sga -and @($sga.uses | Where-Object { $_.app -eq $rn -and $_.role -eq 'Required' }).Count -eq 1) 'groups: the catalog''s groups, with which app uses them and how' ($gl | ConvertTo-Json -Compress -Depth 5)
    Check (-not (Invoke-Api '/api/group-get' @{ name = '' }).ok) 'groups: an empty name is refused'
    $gg = Invoke-Api '/api/group-get' @{ name = 'SG-A' }
    Check (-not $gg.ok -and $gg.error -like '*connection*') 'groups: reading Entra ID says the connection is missing' ($gg | ConvertTo-Json -Compress)
    Check (-not (Invoke-Api '/api/directory-search' @{ q = 'a' }).ok) 'groups: a one-letter search is refused'
    Check (-not (Invoke-Api '/api/group-job' @{ mode = 'Save'; name = 'SG-A' }).ok) 'groups: changes refused without a connection'
    $stdg = Invoke-Api '/api/standard-groups' @{ apps = @('PDF24 Creator') }
    Check ($stdg.ok -and -not $stdg.checked -and $stdg.pattern -eq '{app}-{role}' -and @($stdg.apps)[0].requiredFor -eq 'pdf24-creator-install' -and @($stdg.apps)[0].availableFor -eq 'pdf24-creator-available') 'standard groups (2.38.131): named by the default pattern, not checked without a connection' ($stdg | ConvertTo-Json -Compress -Depth 4)
    Check (-not (Invoke-Api '/api/standard-groups' @{ apps = @() }).ok) 'standard groups: no app is refused'
    Check (@($stdg.apps)[0].testFor -eq 'pdf24-creator-test') 'standard groups (2.40.0): the test group is named too' ($stdg | ConvertTo-Json -Compress -Depth 4)
    Check (-not (Invoke-Api '/api/test-device' @{ name = 'PDF24 Creator'; deviceId = '../x' }).ok -and -not (Invoke-Api '/api/device-app-states' @{ id = 'x'; apps = @('a') }).ok) 'test on a device / device states (2.40.0): an ID that isn''t a device''s is refused'
    # 3c: checks stages, fixes and batch actions (no tenant in CI)
    $cr = Invoke-Api '/api/checks-run' @{ names = @($rn) }
    Check ($cr.ok -and -not $cr.connected -and @($cr.findings | Where-Object { $_.catalogName -and $_.catalogName -ne $rn }).Count -eq 0) 'checks: narrowed to the named apps' ($cr | ConvertTo-Json -Compress -Depth 5)
    Check (-not (Invoke-Api '/api/checks-details' @{ names = @($rn) }).ok) 'checks: the detailed check needs a deployed app and a connection'
    $cw = Invoke-Api '/api/checks-winget' @{ names = @($rn) }
    Check ($cw.ok -or $cw.error -like '*winget*') 'checks: winget is asked, or says it is missing' ($cw | ConvertTo-Json -Compress -Depth 5)
    # 2.38.32: a Microsoft Store app's ID isn't asked of winget (its index doesn't have Store IDs - "no longer has this package").
    [void](Invoke-Api '/api/app-save' @{ originalName = ''; app = @{ appName = 'ZZ Store Check'; wingetId = '9WZDNCRFJ3PZ'; appId = ''; requiredFor = @(); availableFor = @(); uninstallFor = @(); excludeFor = @() } })
    $cws = Invoke-Api '/api/checks-winget' @{ names = @('ZZ Store Check') }
    Check ($cws.ok -and -not @($cws.findings).Count) 'checks: a Store app is not checked against winget' ($cws | ConvertTo-Json -Compress -Depth 5)
    [void](Invoke-Api '/api/app-remove' @{ name = 'ZZ Store Check' })
    # 2.38.34: a field emptied in the editor is remembered, so the next send empties it in Intune too
    $clrApp = @{ appName = 'ZZClear'; wingetId = 'Contoso.Clear'; appId = ''; requiredFor = @(); availableFor = @(); uninstallFor = @(); excludeFor = @(); metadata = @{ description = 'd'; owner = 'Alice'; notes = '' } }
    [void](Invoke-Api '/api/app-save' @{ originalName = ''; app = $clrApp })
    $clrApp.metadata.owner = ''
    [void](Invoke-Api '/api/app-save' @{ originalName = 'ZZClear'; app = $clrApp })
    $clrFile = Get-Content -Raw -LiteralPath (Join-Path (Invoke-Api '/api/catalog').path 'ZZClear.json') | ConvertFrom-Json
    Check ((@($clrFile.metadata.clearedFields) -join ',') -eq 'owner') 'editor: an emptied Owner is remembered for the next send - notes, never set, is not' ($clrFile.metadata | ConvertTo-Json -Compress)
    [void](Invoke-Api '/api/app-remove' @{ name = 'ZZClear' })
    $ab = Invoke-Api '/api/about' @{}
    Check ($ab.ok -and $ab.version -match '^\d+\.\d+\.\d+' -and $ab.powershell -and $ab.server -and $ab.os) 'about: version, PowerShell, the server and its system' ($ab | ConvertTo-Json -Compress -Depth 4)
    Check (-not (Invoke-Api '/api/open' @{ target = 'changelog-x' }).ok) 'about: only the fixed project pages open'
    Check (-not (Invoke-Api '/api/winget-search' @{ q = 'a' }).ok) 'winget search: a one-letter search is refused'
    Check (-not (Invoke-Api '/api/checks-fix' @{ action = 'SetWingetId'; catalogName = $rn; value = 'bad id"; calc' }).ok) 'checks fix: a Winget ID winget would not accept is refused'
    $before = (Invoke-Api '/api/app-get' @{ name = $rn }).app
    $sw = Invoke-Api '/api/checks-fix' @{ action = 'SetWingetId'; catalogName = $rn; value = 'Vendor.WebTestNew' }
    $after = (Invoke-Api '/api/app-get' @{ name = $rn }).app
    Check ($sw.ok -and $after.wingetId -eq 'Vendor.WebTestNew' -and ($before.metadata.installCommand -notlike '*Vendor.WebTest*' -or $after.metadata.installCommand -like '*Vendor.WebTestNew*')) 'checks fix: Set Winget ID, the install command follows' ($after | ConvertTo-Json -Compress -Depth 4)
    Check (-not (Invoke-Api '/api/add-from-intune' @{ apps = @(@{ id = 'nope'; name = 'X' }) }).ok) 'add to catalog: an id that is not a GUID is refused'
    Check (-not (Invoke-Api '/api/deploy-start' @{ name = $rn; metadataOnly = $true }).ok) 'push settings: refused for an app not in Intune'
    # 2.80.19: a dependency not in Intune yet - the send is refused before anything goes out (it was left out of the send
    # and noted as sent: Intune had the app without it, and nothing showed as a change to send).
    $depName = "$testName dep"
    $depAdd = Invoke-Api '/api/app-save' @{ originalName = ''; app = @{ appName = $depName; wingetId = 'Vendor.WebTestDep'; appId = ''; requiredFor = @(); availableFor = @(); uninstallFor = @(); excludeFor = @(); metadata = @{ description = 'dependency' } } }
    $d = $deployBase.Clone(); $d.detection = @{ type = 'File'; path = 'C:\Program Files\Vendor'; name = 'app.exe'; detectionType = 'version'; operator = 'greaterThanOrEqual'; value = '1.2'; check32Bit = $false }; $d.dependencies = @($depName)
    $withDep = Invoke-Api '/api/app-save' (New-DeployEdit $d)
    $depSend = Invoke-Api '/api/deploy-start' @{ name = $rn }
    Check ($depAdd.ok -and $withDep.ok -and -not $depSend.ok -and $depSend.error -like "*needs $depName first*") 'send: refused while a dependency isn''t in Intune yet - not sent without it' "$($depAdd.error) $($withDep.error) / $($depSend | ConvertTo-Json -Compress)"
    # 2.80.19: a circle of dependencies is refused - batch edit (the dependency depending back) and the editor.
    $circB = Invoke-Api '/api/batch-edit' @{ names = @($depName); changes = @{ dependencies = @($rn) } }
    $depRec = (Invoke-Api '/api/app-get' @{ name = $depName }).app
    Check ($withDep.ok -and -not $circB.ok -and $circB.error -like '*circle*' -and -not @($depRec.deploy.dependencies).Count) 'dependencies: a circle is refused (batch edit), nothing changed' "$($circB | ConvertTo-Json -Compress)"
    # Back as it was (the file detection saved above - the batch edit checks below keep it).
    $d = $deployBase.Clone(); $d.detection = @{ type = 'File'; path = 'C:\Program Files\Vendor'; name = 'app.exe'; detectionType = 'version'; operator = 'greaterThanOrEqual'; value = '1.2'; check32Bit = $false }; [void](Invoke-Api '/api/app-save' (New-DeployEdit $d))
    [void](Invoke-Api '/api/app-remove' @{ name = $depName })
    Check (-not (Invoke-Api '/api/batch-edit' @{ names = @($rn); changes = @{} }).ok) 'batch edit: nothing ticked is refused'
    Check (-not (Invoke-Api '/api/batch-edit' @{ names = @($rn); changes = @{ appId = 'x' } }).ok) 'batch edit: a field it does not offer is refused'
    Check (-not (Invoke-Api '/api/batch-edit' @{ names = @($rn); changes = @{ dependencies = @('No Such App') } }).ok) 'batch edit: an unknown dependency is refused'
    $be = Invoke-Api '/api/batch-edit' @{ names = @($rn); changes = @{ owner = ' IT Workplace '; installTimeMinutes = '62'; architecture = @('x64', 'arm64'); dependencies = @($rn) } }
    $bm = (Invoke-Api '/api/app-get' @{ name = $rn }).app
    Check ($be.ok -and $bm.metadata.owner -eq 'IT Workplace' -and $bm.deploy.installTimeMinutes -eq 60 -and (@($bm.deploy.architecture) -join ',') -eq 'x64,arm64' -and @($bm.deploy.dependencies).Count -eq 0 -and $bm.deploy.detection.type -eq 'File') 'batch edit: ticked fields changed (time snapped, self-dependency dropped), the rest kept' ($bm | ConvertTo-Json -Compress -Depth 5)
    Check (-not (Invoke-Api '/api/batch-groups' @{ mode = 'add'; names = @($rn); roles = @{} }).ok) 'batch groups: no group is refused'
    $ga = Invoke-Api '/api/batch-groups' @{ mode = 'add'; names = @($rn); roles = @{ availableFor = @('SG-B'); excludeFor = @('SG-X', 'sg-x') } }
    $gm = (Invoke-Api '/api/app-get' @{ name = $rn }).app
    Check ($ga.ok -and @($gm.availableFor) -contains 'SG-B' -and @($gm.excludeFor).Count -eq 1 -and @($gm.requiredFor) -contains 'SG-A') 'batch groups: added (no duplicates), the other lists kept' ($gm | ConvertTo-Json -Compress -Depth 4)
    # [All users] / [All devices] (2.38.4): Intune can't exclude them.
    $gx = Invoke-Api '/api/batch-groups' @{ mode = 'add'; names = @($rn); roles = @{ excludeFor = @('[All users]') } }
    Check (-not $gx.ok -and $gx.error -like "*can't exclude*") 'batch groups: [All users] refused in Excluded' ($gx | ConvertTo-Json -Compress)
    $gxs = Invoke-Api '/api/app-save' @{ originalName = $rn; app = @{ appName = $rn; appId = ''; wingetId = $gm.wingetId; requiredFor = @('SG-A'); excludeFor = @('[all devices]') } }
    Check (-not $gxs.ok -and $gxs.error -like "*can't exclude*") 'app editor: [All devices] refused in Excluded' ($gxs | ConvertTo-Json -Compress)
    # 2.38.12: Available is for users - Intune has no Available for all devices.
    $gav = Invoke-Api '/api/app-save' @{ originalName = $rn; app = @{ appName = $rn; appId = ''; wingetId = $gm.wingetId; requiredFor = @('SG-A'); availableFor = @('[All devices]') } }
    Check (-not $gav.ok -and $gav.error -like "*Available is offered to users*") 'app editor: [All devices] refused in Available' ($gav | ConvertTo-Json -Compress)
    $gr = Invoke-Api '/api/batch-groups' @{ mode = 'remove'; names = @($rn); roles = @{ availableFor = @('sg-b') } }
    Check ($gr.ok -and @((Invoke-Api '/api/app-get' @{ name = $rn }).app.availableFor).Count -eq 0) 'batch groups: removed (case does not matter)'
    # Batch edit preview: says what changes, writes nothing.
    $pv = Invoke-Api '/api/batch-edit' @{ names = @($rn); changes = @{ owner = 'Preview Owner'; publisher = (Invoke-Api '/api/app-get' @{ name = $rn }).app.metadata.publisher }; preview = $true }
    $pvOwner = @($pv.changes | Where-Object { $_.field -eq 'owner' })
    Check ($pv.ok -and $pv.preview -and $pvOwner.Count -eq 1 -and $pvOwner[0].old -eq 'IT Workplace' -and $pvOwner[0].new -eq 'Preview Owner' -and -not @($pv.changes | Where-Object { $_.field -eq 'publisher' }).Count) 'batch edit preview: only the fields that differ, old and new' ($pv | ConvertTo-Json -Compress -Depth 4)
    Check ((Invoke-Api '/api/app-get' @{ name = $rn }).app.metadata.owner -eq 'IT Workplace') 'batch edit preview: nothing written'
    Check (-not (Invoke-Api '/api/batch-edit' @{ names = @($rn); changes = @{ dependencies = @(); dependenciesMode = 'add' } }).ok) 'batch edit: adding no dependencies is refused'
    Check (-not (Invoke-Api '/api/batch-edit' @{ names = @($rn); changes = @{ dependencies = @(); dependenciesMode = 'merge' } }).ok) 'batch edit: an unknown dependencies mode is refused'
    # Replace a group in the catalog, then undo it.
    Check (-not (Invoke-Api '/api/replace-group' @{ old = 'SG-Nobody-Uses'; new = 'SG-New' }).ok) 'replace group: a group no app uses is refused'
    $rp = Invoke-Api '/api/replace-group' @{ old = 'sg-a'; new = 'SG-A2'; names = @($rn) }
    $rpApp = (Invoke-Api '/api/app-get' @{ name = $rn }).app
    Check ($rp.ok -and @($rpApp.requiredFor) -contains 'SG-A2' -and @($rpApp.requiredFor) -notcontains 'SG-A') 'replace group: the app names the new group (old name matched without case)' ($rpApp.requiredFor | ConvertTo-Json -Compress)
    $ui = Invoke-Api '/api/undo-info'
    Check ($ui.ok -and $ui.undo.label -like 'Replace*' -and $ui.undo.count -eq 1) 'undo: the last bulk change is named' ($ui | ConvertTo-Json -Compress -Depth 4)
    $un = Invoke-Api '/api/undo-last'
    Check ($un.ok -and @($un.restored) -contains $rn -and @((Invoke-Api '/api/app-get' @{ name = $rn }).app.requiredFor) -contains 'SG-A') 'undo: the group is back' ($un | ConvertTo-Json -Compress)
    Check (-not (Invoke-Api '/api/undo-last').ok) 'undo: only once'
    [void](Invoke-Api '/api/replace-group' @{ old = 'SG-A'; new = 'SG-A3'; names = @($rn) })
    [void](Invoke-Api '/api/batch-groups' @{ mode = 'add'; names = @($rn); roles = @{ uninstallFor = @('SG-Unrelated') } })
    [void](Invoke-Api '/api/replace-group' @{ old = 'SG-A3'; new = 'SG-A'; names = @($rn) })
    $edited = (Invoke-Api '/api/app-get' @{ name = $rn })
    [void](Invoke-Api '/api/app-save' @{ originalName = $rn; version = $edited.version; app = @{ appName = $rn; wingetId = $edited.app.wingetId; appId = ''; requiredFor = @($edited.app.requiredFor); uninstallFor = @(); metadata = @{ description = 'changed after the bulk change' } } })
    $un2 = Invoke-Api '/api/undo-last'
    Check ($un2.ok -and @($un2.skipped).Count -eq 1 -and @((Invoke-Api '/api/app-get' @{ name = $rn }).app.requiredFor) -contains 'SG-A') 'undo: a file changed since is left alone' ($un2 | ConvertTo-Json -Compress)
    # CSV: export, import with a preview, refused rows, apply, undo.
    $ex = Invoke-Api '/api/csv-export'
    Check ($ex.ok -and $ex.text -like '"appName";*' -and $ex.text -like "*`"$rn`"*" -and $ex.text -like '*"requiredFor"*') 'csv export: one row per app, semicolons' (([string]$ex.text).Substring(0, [Math]::Min(300, ([string]$ex.text).Length)))
    $csv = "appName;owner;requiredFor;nonsense`r`n`"$rn`";CSV Owner;SG-A | SG-C;x`r`nNo Such App;x;;`r`n"
    $ip = Invoke-Api '/api/csv-import' @{ text = $csv; preview = $true }
    Check ($ip.ok -and @($ip.changes).Count -eq 2 -and @($ip.notFound) -contains 'No Such App' -and @($ip.ignoredColumns) -contains 'nonsense' -and (Invoke-Api '/api/app-get' @{ name = $rn }).app.metadata.owner -ne 'CSV Owner') 'csv import preview: two changes, unknown app and column named, nothing written' ($ip | ConvertTo-Json -Compress -Depth 4)
    $bad = Invoke-Api '/api/csv-import' @{ text = "appName,installContext`n`"$rn`",Nobody`n"; preview = $true }
    Check ($bad.ok -and @($bad.errors).Count -eq 1) 'csv import: a value the editor would refuse is named (comma file read too)' ($bad | ConvertTo-Json -Compress -Depth 4)
    Check (-not (Invoke-Api '/api/csv-import' @{ text = "appName,installContext`n`"$rn`",Nobody`n" }).ok) 'csv import: refused while a row is wrong'
    Check (-not (Invoke-Api '/api/csv-import' @{ text = "name;owner`nx;y`n"; preview = $true }).ok) 'csv import: a file without appName is refused'
    $ia = Invoke-Api '/api/csv-import' @{ text = $csv }
    $iaApp = (Invoke-Api '/api/app-get' @{ name = $rn }).app
    Check ($ia.ok -and $iaApp.metadata.owner -eq 'CSV Owner' -and @($iaApp.requiredFor) -contains 'SG-C' -and (Invoke-Api '/api/undo-info').undo.label -eq 'CSV import') 'csv import: applied, and can be undone' ($iaApp | ConvertTo-Json -Compress -Depth 4)
    [void](Invoke-Api '/api/undo-last')
    Check (@((Invoke-Api '/api/app-get' @{ name = $rn }).app.requiredFor) -notcontains 'SG-C') 'csv import: undone'
    # A value Excel would run as a formula goes out as text, and comes back unchanged.
    [void](Invoke-Api '/api/batch-edit' @{ names = @($rn); changes = @{ notes = '=HYPERLINK("https://example.invalid","x")' } })
    $fx = Invoke-Api '/api/csv-export'
    Check ($fx.text -like "*`"'=HYPERLINK(*") 'csv export: a formula-like value is written as text (leading '')' (([string]$fx.text) -split "`n" | Where-Object { $_ -like "*$rn*" } | Select-Object -First 1)
    $fxBack = Invoke-Api '/api/csv-import' @{ text = $fx.text; preview = $true }
    Check ($fxBack.ok -and -not @($fxBack.changes | Where-Object { $_.app -eq $rn }).Count) 'csv import: the guarded value reads back as it was - nothing to change' ($fxBack | ConvertTo-Json -Compress -Depth 4)
    [void](Invoke-Api '/api/undo-last')
    $badUrl = Invoke-Api '/api/app-save' @{ originalName = $rn; app = @{ appName = $rn; wingetId = 'Vendor.WebTest'; appId = ''; metadata = @{ informationUrl = 'javascript:alert(1)' } } }
    Check (-not $badUrl.ok -and $badUrl.error -like '*http*') 'editor: a URL that is not http(s) is refused'
    # Deploy, push and checks without a connection set up (CI has none): clear answers, nothing started.
    $plan = Invoke-Api '/api/deploy-plan' @{ names = @("$testName renamed") }
    Check (-not $plan.ok -and $plan.error -like '*connection*') 'deploy plan: says the connection is missing' ($plan | ConvertTo-Json -Compress)
    $push = Invoke-Api '/api/push-start' @{ names = @("$testName renamed"); mode = 'Preview' }
    Check (-not $push.ok -and $push.error -like '*App ID*') 'push groups: nothing to push for an app not in Intune' ($push | ConvertTo-Json -Compress)
    $checks = Invoke-Api '/api/checks-run'
    Check ($checks.ok -and (@($checks.notes) -join ' ') -like '*not checked*') 'checks: run locally, and say Intune was not checked' ($checks | ConvertTo-Json -Compress -Depth 4)
    $fixBad = Invoke-Api '/api/checks-fix' @{ action = 'SetAppId'; catalogName = "$testName renamed"; value = 'not-a-guid' }
    Check (-not $fixBad.ok) 'checks fix: an App ID that is not a GUID is refused'
    $fixOk = Invoke-Api '/api/checks-fix' @{ action = 'SetAppId'; catalogName = "$testName renamed"; value = 'c0ffee00-1111-4222-8333-444455556666' }
    $linked = Invoke-Api '/api/app-get' @{ name = "$testName renamed" }
    Check ($fixOk.ok -and $linked.app.appId -eq 'c0ffee00-1111-4222-8333-444455556666') 'checks fix: Set App ID saves it to the catalog' ($fixOk | ConvertTo-Json -Compress)
    $fixClear = Invoke-Api '/api/checks-fix' @{ action = 'ClearAppId'; catalogName = "$testName renamed" }
    Check ($fixClear.ok -and -not (Invoke-Api '/api/app-get' @{ name = "$testName renamed" }).app.appId) 'checks fix: Clear App ID'

    # 3a: packaging, settings pages, clear App ID, pull/delete/status without Intune
    $pk = Invoke-Api '/api/packaging'
    Check ($pk.ok -and $pk.PSObject.Properties.Name -contains 'sharedFound' -and $pk.PSObject.Properties.Name -notcontains 'toolFound') 'packaging: says whether the shared package is there (the app builds packages itself)'
    $pkgWinget = Invoke-Api '/api/package-start' @{ names = @("$testName renamed") }
    Check (-not $pkgWinget.ok -and $pkgWinget.error -like '*Winget*') 'package: a Winget app has nothing of its own to package' ($pkgWinget | ConvertTo-Json -Compress)
    $prefs = Invoke-Api '/api/prefs'
    Check ($prefs.ok -and @($prefs.folders.key) -contains 'Catalog' -and $prefs.defaults.installContext) 'prefs: checks, folders and default values'
    $badDefaults = Invoke-Api '/api/prefs-save' @{ defaults = @{ architecture = @(); installContext = 'System'; minOSKey = 'W10_22H2'; minDiskSpaceMB = '0'; minMemoryMB = '0'; minProcessors = '0'; minCpuSpeedMHz = '0'; installTimeMinutes = '60'; deviceRestartBehavior = 'allow'; returnCodes = @(@{ returnCode = '0'; type = 'success' }) } }
    Check (-not $badDefaults.ok -and $badDefaults.error -like '*architecture*') 'prefs: default values without an architecture are refused'
    $goodDefaults = Invoke-Api '/api/prefs-save' @{ checks = @{ pushGroupsOnCreate = $false; pushGroupsOnUpdate = $true }; defaults = @{ architecture = @('x64', 'arm64'); installContext = 'User'; minOSKey = 'W11_22H2'; minDiskSpaceMB = '10'; minMemoryMB = '0'; minProcessors = '0'; minCpuSpeedMHz = '0'; installTimeMinutes = '61'; deviceRestartBehavior = 'suppress'; allowAvailableUninstall = $true; returnCodes = @(@{ returnCode = '0'; type = 'success' }, @{ returnCode = '3010'; type = 'softReboot' }); defaultDependencyAppNames = @('A', 'A'); wingetInstallMethod = 'Winget' }; favoriteGroups = @('SG-1', ' SG-1 ', 'SG-2') }
    Check ($goodDefaults.ok -and $goodDefaults.defaults.installTimeMinutes -eq 60 -and (@($goodDefaults.defaults.architecture) -join ',') -eq 'x64,arm64' -and $goodDefaults.defaults.wingetInstallMethod -eq 'Winget') 'prefs: default values saved, install time snapped to Intune''s 5-minute steps' ($goodDefaults.defaults | ConvertTo-Json -Compress)
    Check ($goodDefaults.checks.pushGroupsOnUpdate -and -not $goodDefaults.checks.pushGroupsOnCreate -and @($goodDefaults.favoriteGroups).Count -eq 2) 'prefs: switches and favourites saved (duplicates dropped)'
    $relFolder = Invoke-Api '/api/prefs-save' @{ folders = @{ Logs = 'data\elsewhere' } }
    Check (-not $relFolder.ok -and $relFolder.error -like '*full path*') 'prefs: a relative folder is refused' ($relFolder | ConvertTo-Json -Compress)
    $quoteFolder = Invoke-Api '/api/prefs-save' @{ folders = @{ Logs = 'C:\x" & calc' } }
    Check (-not $quoteFolder.ok -and $quoteFolder.error -like '*quotes*') 'prefs: a folder with a quote is refused' ($quoteFolder | ConvertTo-Json -Compress)
    $badKind = Invoke-Api '/api/prefs-save' @{ folders = @{ Windows = 'C:\Windows' } }
    Check (-not $badKind.ok -and $badKind.error -like '*Unknown folder*') 'prefs: an unknown folder kind is refused, not an error' ($badKind | ConvertTo-Json -Compress)
    $saved = Get-Content -LiteralPath $settingsPath -Raw | ConvertFrom-Json
    Check ($saved.Folders.Logs -eq $seedLogs) 'settings: saving keeps a folder chosen earlier' (Get-Content -LiteralPath $settingsPath -Raw)
    [void](Invoke-Api '/api/checks-fix' @{ action = 'SetAppId'; catalogName = "$testName renamed"; value = 'c0ffee00-1111-4222-8333-444455556666' })
    $cleared = Invoke-Api '/api/clear-appid' @{ name = "$testName renamed" }
    Check ($cleared.ok -and -not (Invoke-Api '/api/app-get' @{ name = "$testName renamed" }).app.appId) 'clear App ID: the catalog forgets the Intune link'
    Check (-not (Invoke-Api '/api/pull-start' @{ names = @("$testName renamed") }).ok) 'pull: nothing to pull for an app not in Intune'
    [void](Invoke-Api '/api/checks-fix' @{ action = 'SetAppId'; catalogName = "$testName renamed"; value = 'c0ffee00-1111-4222-8333-444455556666' })
    $bulk = Invoke-Api '/api/clear-appids' @{ names = @("$testName renamed") }
    Check ($bulk.ok -and @($bulk.cleared).Count -eq 1 -and -not (Invoke-Api '/api/app-get' @{ name = "$testName renamed" }).app.appId) 'clear App IDs: several at once (a catalog copied from another tenant)' ($bulk | ConvertTo-Json -Compress)
    Check (-not (Invoke-Api '/api/clear-appids' @{ names = @() }).ok) 'clear App IDs: nothing chosen is refused'
    $gs = Invoke-Api '/api/groups-status'
    Check ($gs.ok -and $gs.state -eq 'none') 'groups status: without a connection Entra ID is not asked' ($gs | ConvertTo-Json -Compress)
    $ids = Invoke-Api '/api/intune-apps'
    Check (-not $ids.ok -and $ids.state -eq 'none') 'intune apps: without a connection the list says so instead of guessing' ($ids | ConvertTo-Json -Compress)
    Check (-not (Invoke-Api '/api/delete-intune' @{ name = "$testName renamed" }).ok) 'delete from Intune: refused for an app not in Intune'
    Check (-not (Invoke-Api '/api/install-status' @{ name = "$testName renamed" }).ok) 'install status: refused for an app not in Intune'

    # Managed updates: on pins the commands to the App version; a release needs a connection and a deployed app.
    $mu = Invoke-Api '/api/managed-updates' @{ names = @("$testName renamed"); on = $true }
    $muApp = (Invoke-Api '/api/app-get' @{ name = "$testName renamed" }).app
    Check ($mu.ok -and $muApp.managedUpdates) 'managed updates: turned on' ($mu | ConvertTo-Json -Compress)
    $pin = Invoke-Api '/api/app-save' @{ originalName = "$testName renamed"; app = @{ appName = "$testName renamed"; wingetId = $muApp.wingetId; appId = ''; managedUpdates = $true; metadata = @{ description = 'pinned'; appVersion = '3.2.1' } } }
    $pinApp = (Invoke-Api '/api/app-get' @{ name = "$testName renamed" }).app
    Check ($pin.ok -and $pinApp.metadata.installCommand -like "*--version '3.2.1'*") 'managed updates: the install command follows the App version' $pinApp.metadata.installCommand
    $ri = Invoke-Api '/api/release-info' @{ name = "$testName renamed" }
    Check ($ri.ok -and $ri.managed -and $ri.current -eq '3.2.1' -and $null -eq $ri.pilot) 'release info: managed, at 3.2.1, nothing in pilot' ($ri | ConvertTo-Json -Compress)
    Check (-not (Invoke-Api '/api/release-start' @{ name = "$testName renamed"; version = '3.3' }).ok) 'release: refused without a connection'
    Check (-not (Invoke-Api '/api/release-assign' @{ name = "$testName renamed"; step = 'pilot' }).ok) 'release: assigning refused without a connection'
    Check (-not (Invoke-Api '/api/release-promoted' @{ name = "$testName renamed" }).ok) 'release: nothing to promote without a pilot release'
    # 2.68.0: an MSI rule's advice - the codes seen, and a detection script by name and version instead.
    $adv = Invoke-Api '/api/msi-detection-advice' @{ name = "$testName renamed"; code = '{C8D05A45-6292-4F7E-B2D6-19862E584E0D}'; make = $true; version = '26.11.16675.2' }
    Check ($adv.ok -and @($adv.codes) -contains '{C8D05A45-6292-4F7E-B2D6-19862E584E0D}' -and $adv.name -and $adv.script -match "\`$want = '26\.11\.16675\.2'") 'msi detection advice: the codes seen, and a script by name, this version or newer' ($adv | ConvertTo-Json -Compress)
    Check (-not (Invoke-Api '/api/msi-detection-advice' @{ name = "$testName renamed"; make = $true; version = 'x; rm' }).ok) 'msi detection advice: a version that is not one is refused'
    # 2.38.42: a flow is one call - an unknown one refused, a known one refused without a connection (nothing started).
    Check ((Invoke-Api '/api/release-flow' @{ name = "$testName renamed"; flow = 'bogus' }).error -eq 'Unknown release flow.') 'release flow: an unknown flow is refused'
    Check (-not (Invoke-Api '/api/release-flow' @{ name = "$testName renamed"; flow = 'promote' }).ok) 'release flow: refused without a connection'
    $ur = Invoke-Api '/api/update-runs'
    Check ($ur.ok -and $null -ne $ur.schedule) 'nightly run: its runs and schedule can be read' ($ur | ConvertTo-Json -Compress -Depth 3)
    Check (-not (Invoke-Api '/api/update-run' @{ planOnly = $true }).ok) 'nightly run: Run now refused without a connection'
    Check (-not (Invoke-Api '/api/update-schedule' @{ on = $true; runAt = '25:99' }).ok) 'nightly run: a time that is not HH:mm is refused (or no scheduled tasks here)'
    # The server's own schedule (2.80.76: the only one): turned on at a time, read back, turned off.
    $sch = Invoke-Api '/api/update-schedule' @{ on = $true; runAt = '04:17' }
    Check ($sch.ok -and $sch.schedule.exists -and $sch.schedule.runAt -eq '04:17' -and $sch.schedule.user -eq 'the server') 'nightly run: the server''s schedule is turned on at the time given' ($sch | ConvertTo-Json -Compress -Depth 3)
    $unsch = Invoke-Api '/api/update-schedule' @{ on = $false }
    Check ($unsch.ok -and -not $unsch.schedule.exists) 'nightly run: and turned off again' ($unsch | ConvertTo-Json -Compress -Depth 3)
    # Add apps: an installer uploaded in pieces, a script app - and what is refused.
    Check (-not (Invoke-Api '/api/upload-start' @{ fileName = 'notes.txt'; size = 10 }).ok) 'add apps: only an .msi, .exe or .zip can be uploaded'
    $setup = [Text.Encoding]::ASCII.GetBytes('MZ fake setup - Nullsoft Install System v3.09 ' + ('x' * 5000))
    $up = Invoke-Api '/api/upload-start' @{ fileName = 'zz-tool-setup.exe'; size = $setup.Length }
    $first = Invoke-Api '/api/upload-chunk' @{ uploadId = $up.uploadId; offset = 0; data = [Convert]::ToBase64String($setup, 0, 3000) }
    Check ($up.ok -and $first.ok -and $first.received -eq 3000 -and -not (Invoke-Api '/api/upload-chunk' @{ uploadId = $up.uploadId; offset = 4000; data = 'AAAA' }).ok) 'add apps: an upload arrives piece by piece, in order'
    [void](Invoke-Api '/api/upload-chunk' @{ uploadId = $up.uploadId; offset = 3000; data = [Convert]::ToBase64String($setup, 3000, $setup.Length - 3000) })
    $fin = Invoke-Api '/api/upload-finish' @{ uploadId = $up.uploadId }
    Check ($fin.ok -and $fin.kind -eq 'exe' -and $fin.exeKind -eq 'nsis' -and $fin.installCommand -eq '"zz-tool-setup.exe" /S' -and $fin.detection -eq 'Script') 'add apps: the installer is read - an NSIS setup, its silent switch, detection by what Windows lists' ($fin | ConvertTo-Json -Compress)
    $upName = 'ZZ Upload ' + [guid]::NewGuid().ToString('N').Substring(0, 4)
    $addI = Invoke-Api '/api/add-installer' @{ uploadId = $up.uploadId; name = $upName; publisher = 'ZZ Vendor'; version = '1.2.3'; requiredFor = @('SG-ZZ-Up'); availableFor = @() }
    $upApp = (Invoke-Api '/api/app-get' @{ name = $upName }).app
    $upDir = [string]$addI.folder
    Check ($addI.ok -and $upApp.metadata.installCommand -eq '"zz-tool-setup.exe" /S' -and $upApp.metadata.uninstallCommand -like '*Uninstall.ps1' -and $upApp.deploy.detection.type -eq 'Script' -and @($upApp.requiredFor) -contains 'SG-ZZ-Up' -and $upApp.metadata.publisher -eq 'ZZ Vendor' -and
        (Test-Path -LiteralPath (Join-Path $upDir 'zz-tool-setup.exe')) -and (Test-Path -LiteralPath (Join-Path $upDir 'Uninstall.ps1'))) 'add apps: the installer becomes an own package - commands, detection, groups, the file and Uninstall.ps1 in its folder' ($addI | ConvertTo-Json -Compress)
    Check (-not (Invoke-Api '/api/add-installer' @{ uploadId = $up.uploadId; name = 'again' }).ok) 'add apps: an upload is added once'
    # Before sending: what doesn't fit together in the package - shown by Checks (no connection needed).
    Remove-Item -LiteralPath (Join-Path $upDir 'Uninstall.ps1') -Force
    $pkgChk = Invoke-Api '/api/checks-run' @{ names = @($upName) }
    $pkgRow = @($pkgChk.findings | Where-Object { $_.area -eq 'Package' -or $_.Area -eq 'Package' }) | Select-Object -First 1
    Check ($pkgChk.ok -and $pkgRow -and (($pkgRow | ConvertTo-Json -Compress) -match 'Uninstall\.ps1')) 'checks: an own package whose uninstall command runs a file it lacks' ($pkgChk | ConvertTo-Json -Compress -Depth 4)
    # Watch winget for new versions (an own package): saved, a bad ID refused, shown in the list; not asked in test mode.
    $wApp = (Invoke-Api '/api/app-get' @{ name = $upName })
    $wBad = Invoke-Api '/api/app-save' @{ originalName = $upName; version = $wApp.version; app = @{ appName = $upName; wingetId = ''; appId = ''; requiredFor = @('SG-ZZ-Up'); watchWinget = 'not an id!' } }
    Check (-not $wBad.ok -and $wBad.error -like '*Winget ID*') 'watch winget: a bad Winget ID is refused' ($wBad | ConvertTo-Json -Compress)
    $wOk = Invoke-Api '/api/app-save' @{ originalName = $upName; version = $wApp.version; app = @{ appName = $upName; wingetId = ''; appId = ''; requiredFor = @('SG-ZZ-Up'); watchWinget = 'ZZVendor.Tool' } }
    $wRow = @((Invoke-Api '/api/catalog').apps | Where-Object { $_.name -eq $upName }) | Select-Object -First 1
    Check ($wOk.ok -and (Invoke-Api '/api/app-get' @{ name = $upName }).app.watchWinget -eq 'ZZVendor.Tool' -and $wRow.watchWinget -eq 'ZZVendor.Tool') 'watch winget: saved and in the Apps list' (@($wOk, $wRow) | ConvertTo-Json -Compress -Depth 3)
    Check (-not (Invoke-Api '/api/watch-fetch' @{ name = $upName }).ok -and -not (Invoke-Api '/api/watch-check' @{ name = 'No Such App' }).ok) 'watch winget: nothing downloaded in test mode; an unknown app is refused'
    [void](Invoke-Api '/api/app-remove' @{ name = $upName }); Remove-Item -LiteralPath $upDir -Recurse -Force -ErrorAction SilentlyContinue
    # 2.38.65: export apps to a .zip and import them on another instance - settings, groups, package files (never the
    # .intunewin); another tenant without App IDs, the same tenant with them; a damaged or foreign .zip refused.
    $lxOwn = 'ZZ Export Own ' + [guid]::NewGuid().ToString('N').Substring(0, 4)
    $lxWin = 'ZZ Export Winget ' + [guid]::NewGuid().ToString('N').Substring(0, 4)
    $lxAdd = Invoke-Api '/api/add-installer' @{ uploadId = (& { $u = Invoke-Api '/api/upload-start' @{ fileName = 'zz-export-setup.exe'; size = $setup.Length }; [void](Invoke-Api '/api/upload-chunk' @{ uploadId = $u.uploadId; offset = 0; data = [Convert]::ToBase64String($setup) }); [void](Invoke-Api '/api/upload-finish' @{ uploadId = $u.uploadId }); $u.uploadId }); name = $lxOwn; publisher = 'ZZ Vendor'; version = '2.0'; requiredFor = @('SG-ZZ-Export'); availableFor = @() }
    $lxDir = [string]$lxAdd.folder
    [System.IO.File]::WriteAllText((Join-Path $lxDir 'built.intunewin'), 'not exported')
    [void](New-Item -ItemType Directory -Path (Join-Path $lxDir 'sub') -Force); [System.IO.File]::WriteAllText((Join-Path $lxDir 'sub\cfg.xml'.Replace('\', [IO.Path]::DirectorySeparatorChar)), '<cfg/>')
    [void](Invoke-Api '/api/app-save' @{ originalName = ''; app = @{ appName = $lxWin; wingetId = 'ZZVendor.ExportTool'; appId = '3c3b9a52-1f0e-4f43-9d7c-0a2b9f1d6e11'; requiredFor = @('SG-ZZ-Export'); availableFor = @('SG-ZZ-Export-Av') } })
    $lx = Invoke-Api '/api/library-export' @{ names = @($lxOwn, $lxWin) }
    $lxSt = $null
    for ($i = 0; $i -lt 60; $i++) { $lxSt = Invoke-Api '/api/library-export-status' @{ exportId = $lx.exportId }; if (-not $lxSt.ok -or $lxSt.done) { break }; Start-Sleep -Milliseconds 250 }
    Check ($lx.ok -and $lx.apps -eq 2 -and $lx.files -eq 3 -and $lxSt.ok -and $lxSt.done -and $lxSt.size -gt 0) 'export: two apps and their package files (not the .intunewin) written to a .zip in the background' (@($lx, $lxSt) | ConvertTo-Json -Compress)
    $lxZip = Join-Path ([IO.Path]::GetTempPath()) "zz-export-$([guid]::NewGuid().ToString('N')).zip"
    $lxBytes = New-Object System.Collections.Generic.List[byte]
    while ($lxBytes.Count -lt $lxSt.size) { $c = Invoke-Api '/api/library-export-chunk' @{ exportId = $lx.exportId; offset = $lxBytes.Count }; if (-not $c.ok) { break }; $lxBytes.AddRange([Convert]::FromBase64String($c.data)) }
    [System.IO.File]::WriteAllBytes($lxZip, $lxBytes.ToArray())
    [void](Invoke-Api '/api/library-export-done' @{ exportId = $lx.exportId })
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $lxz = [System.IO.Compression.ZipFile]::OpenRead($lxZip); $lxNames = @($lxz.Entries.FullName); $lxz.Dispose()
    $lxLeaf = ($lxOwn -replace ' ', '-')
    Check ($lxNames -contains 'ica-export.json' -and $lxNames -contains "packages/$lxLeaf/zz-export-setup.exe" -and $lxNames -contains "packages/$lxLeaf/sub/cfg.xml" -and -not @($lxNames | Where-Object { $_ -like '*.intunewin' }).Count -and @($lxNames | Where-Object { $_ -like 'apps/*.json' }).Count -eq 2) 'export: the .zip holds the manifest, both app files and the package files' ($lxNames -join ', ')
    Check (-not (Invoke-Api '/api/library-export-status' @{ exportId = $lx.exportId }).ok) 'export: gone once fetched'
    [void](Invoke-Api '/api/app-remove' @{ name = $lxOwn }); [void](Invoke-Api '/api/app-remove' @{ name = $lxWin })
    $sendZip = {
        param($path)
        $b = [System.IO.File]::ReadAllBytes($path)
        $u = Invoke-Api '/api/upload-start' @{ fileName = 'zz-library.zip'; size = $b.Length; purpose = 'library' }
        [void](Invoke-Api '/api/upload-chunk' @{ uploadId = $u.uploadId; offset = 0; data = [Convert]::ToBase64String($b) })
        [void](Invoke-Api '/api/upload-finish' @{ uploadId = $u.uploadId })
        $u.uploadId
    }
    # 2.38.85: a built package slipped into the .zip isn't taken - it would have been sent as it is.
    $lxzw = [System.IO.Compression.ZipFile]::Open($lxZip, 'Update'); $sneak = $lxzw.CreateEntry("packages/$lxLeaf/$lxLeaf.intunewin")
    $sw = $sneak.Open(); $sw.Write([byte[]](1..32), 0, 32); $sw.Dispose(); $lxzw.Dispose()
    $liId = & $sendZip $lxZip
    $liPv = Invoke-Api '/api/library-import-preview' @{ uploadId = $liId }
    $pvOwn = @($liPv.apps | Where-Object { $_.name -eq $lxOwn }) | Select-Object -First 1; $pvWin = @($liPv.apps | Where-Object { $_.name -eq $lxWin }) | Select-Object -First 1
    Check ($liPv.ok -and $pvOwn.state -eq 'new' -and $pvOwn.files -eq 4 -and $pvOwn.kind -eq 'Custom package' -and $pvWin.state -eq 'new' -and $pvWin.hasAppId -and ($liPv.exportedAt -is [datetime] -or $liPv.exportedAt -match '^\d{4}-\d{2}-\d{2}T')) 'import: the preview shows both apps as new, with their package files and App ID' ($liPv | ConvertTo-Json -Compress -Depth 4)
    $li = Invoke-Api '/api/library-import' @{ uploadId = $liId; mode = 'other'; apps = @(@{ name = $lxOwn; action = 'add' }, @{ name = $lxWin; action = 'add' }) }
    $liOwnApp = (Invoke-Api '/api/app-get' @{ name = $lxOwn }).app; $liWinApp = (Invoke-Api '/api/app-get' @{ name = $lxWin }).app
    Check ($li.ok -and @($li.added).Count -eq 2 -and $liWinApp.appId -eq '' -and @($liWinApp.availableFor) -contains 'SG-ZZ-Export-Av' -and @($liOwnApp.requiredFor) -contains 'SG-ZZ-Export' -and $liOwnApp.metadata.installCommand -like '*zz-export-setup.exe*' -and
        (Test-Path -LiteralPath (Join-Path $lxDir 'zz-export-setup.exe')) -and (Test-Path -LiteralPath (Join-Path (Join-Path $lxDir 'sub') 'cfg.xml')) -and -not (Test-Path -LiteralPath (Join-Path $lxDir 'built.intunewin')) -and -not (Test-Path -LiteralPath (Join-Path $lxDir "$lxLeaf.intunewin"))) 'import (another tenant): apps added with groups and package files, without the App ID' ($li | ConvertTo-Json -Compress -Depth 4)
    $liPv2 = Invoke-Api '/api/library-import-preview' @{ uploadId = $liId }
    Check (@($liPv2.apps | Where-Object { $_.state -eq 'exists' }).Count -eq 2) 'import: apps in the catalog are shown as such'
    $liSkip = Invoke-Api '/api/library-import' @{ uploadId = $liId; mode = 'same'; apps = @(@{ name = $lxWin; action = 'add' }) }
    $liSame = Invoke-Api '/api/library-import' @{ uploadId = $liId; mode = 'same'; apps = @(@{ name = $lxWin; action = 'replace' }) }
    Check ($liSkip.ok -and @($liSkip.skipped).Count -eq 1 -and $liSame.ok -and @($liSame.replaced) -contains $lxWin -and (Invoke-Api '/api/app-get' @{ name = $lxWin }).app.appId -eq '3c3b9a52-1f0e-4f43-9d7c-0a2b9f1d6e11') 'import: an app in the catalog is only replaced when asked; the same tenant keeps the App ID' (@($liSkip, $liSame) | ConvertTo-Json -Compress -Depth 4)
    [void](Invoke-Api '/api/upload-cancel' @{ uploadId = $liId })
    # A .zip that isn't an export, and one with a package path out of its folder.
    $badZip = Join-Path ([IO.Path]::GetTempPath()) "zz-bad-$([guid]::NewGuid().ToString('N')).zip"
    $zw = [System.IO.Compression.ZipFile]::Open($badZip, 'Create')
    try {
        $w = { param($n, $t) $e = $zw.CreateEntry($n); $sw = New-Object System.IO.StreamWriter($e.Open()); $sw.Write($t); $sw.Dispose() }
        & $w 'ica-export.json' '{"format":"intune-app-catalog-export","formatVersion":1,"apps":[{"name":"ZZ Evil","file":"apps/ZZ-Evil.json"},{"name":"x","file":"../../etc/passwd.json"}]}'
        & $w 'apps/ZZ-Evil.json' '{"appName":"ZZ Evil","appId":"","requiredFor":[]}'
        & $w 'packages/ZZ-Evil/../../escape.txt' 'nope'
    }
    finally { $zw.Dispose() }
    $badId = & $sendZip $badZip
    $badPv = Invoke-Api '/api/library-import-preview' @{ uploadId = $badId }
    $badIm = Invoke-Api '/api/library-import' @{ uploadId = $badId; mode = 'other'; apps = @(@{ name = 'ZZ Evil'; action = 'add' }) }
    Check ($badPv.ok -and @($badPv.apps).Count -eq 1 -and $badPv.apps[0].state -eq 'blocked' -and $badIm.ok -and -not @($badIm.added).Count -and @((Invoke-Api '/api/catalog').apps.name) -notcontains 'ZZ Evil') 'import: a package path out of its folder blocks the app; a file outside apps/ is never read' (@($badPv, $badIm) | ConvertTo-Json -Compress -Depth 4)
    [void](Invoke-Api '/api/upload-cancel' @{ uploadId = $badId })
    $plainZip = Join-Path ([IO.Path]::GetTempPath()) "zz-plain-$([guid]::NewGuid().ToString('N')).zip"
    $zw = [System.IO.Compression.ZipFile]::Open($plainZip, 'Create'); try { $e = $zw.CreateEntry('setup.exe'); $sw = New-Object System.IO.StreamWriter($e.Open()); $sw.Write('MZ'); $sw.Dispose() } finally { $zw.Dispose() }
    $plainPv = Invoke-Api '/api/library-import-preview' @{ uploadId = (& $sendZip $plainZip) }
    Check (-not $plainPv.ok -and $plainPv.error -like '*ica-export.json*') 'import: a .zip that is no export is refused' ($plainPv | ConvertTo-Json -Compress)
    Check (-not (Invoke-Api '/api/upload-start' @{ fileName = 'library.exe'; size = 10; purpose = 'library' }).ok) 'import: only a .zip is taken'
    [void](Invoke-Api '/api/app-remove' @{ name = $lxOwn }); [void](Invoke-Api '/api/app-remove' @{ name = $lxWin })
    Remove-Item -LiteralPath $lxZip, $badZip, $plainZip -Force -ErrorAction SilentlyContinue
    # 2.33.0: an installer for an app already in the catalog (one taken over from Intune comes without it): into its
    # packages folder, what is empty filled in, what it has kept; a second installer and a Winget app are refused.
    $sendUp = { param($file) $u = Invoke-Api '/api/upload-start' @{ fileName = $file; size = $setup.Length }; [void](Invoke-Api '/api/upload-chunk' @{ uploadId = $u.uploadId; offset = 0; data = [Convert]::ToBase64String($setup) }); [void](Invoke-Api '/api/upload-finish' @{ uploadId = $u.uploadId }); $u.uploadId }
    $lobName = 'ZZ From Intune ' + [guid]::NewGuid().ToString('N').Substring(0, 4)
    [void](Invoke-Api '/api/app-save' @{ originalName = ''; app = @{ appName = $lobName; wingetId = ''; appId = 'aaea81e5-38fd-434a-a553-29fd3fb8d307'; requiredFor = @('SG-ZZ-Lob') } })
    $ai = Invoke-Api '/api/app-installer' @{ name = $lobName; uploadId = (& $sendUp 'zz-lob-setup.exe') }
    $lobApp = (Invoke-Api '/api/app-get' @{ name = $lobName }).app
    Check ($ai.ok -and @($ai.filled) -contains 'the install command' -and (@($ai.filled) -join ' ') -match 'detection rule' -and $lobApp.metadata.installCommand -eq '"zz-lob-setup.exe" /S' -and $lobApp.deploy.detection.type -eq 'Script' -and $lobApp.appId -eq 'aaea81e5-38fd-434a-a553-29fd3fb8d307' -and @($lobApp.requiredFor) -contains 'SG-ZZ-Lob' -and (Test-Path -LiteralPath (Join-Path ([string]$ai.folder) 'zz-lob-setup.exe')) -and (Test-Path -LiteralPath (Join-Path ([string]$ai.folder) 'Uninstall.ps1'))) 'installer for an app: into its folder, the commands and detection filled in, its App ID and groups kept' ($ai | ConvertTo-Json -Compress)
    Check (-not (Invoke-Api '/api/app-installer' @{ name = $lobName; uploadId = (& $sendUp 'zz-other-setup.exe') }).ok) 'installer for an app: a second, different installer is refused (a new version is a release)'
    $keepName = 'ZZ Keep ' + [guid]::NewGuid().ToString('N').Substring(0, 4)
    [void](Invoke-Api '/api/app-save' @{ originalName = ''; app = @{ appName = $keepName; wingetId = ''; appId = ''; metadata = @{ installCommand = 'my-own.cmd'; uninstallCommand = 'my-own-uninstall.cmd' } } })
    $ak = Invoke-Api '/api/app-installer' @{ name = $keepName; uploadId = (& $sendUp 'zz-keep-setup.exe') }
    $keepApp = (Invoke-Api '/api/app-get' @{ name = $keepName }).app
    Check ($ak.ok -and $keepApp.metadata.installCommand -eq 'my-own.cmd' -and $keepApp.metadata.uninstallCommand -eq 'my-own-uninstall.cmd' -and @($ak.filled) -notcontains 'the install command') 'installer for an app: commands it already has are kept' ($ak | ConvertTo-Json -Compress)
    Check (-not (Invoke-Api '/api/app-installer' @{ name = $testName; uploadId = (& $sendUp 'zz-winget-setup.exe') }).ok) 'installer for an app: refused for a Winget app'
    # 2.34.0: a whole folder (or a .zip of it) for an app: every file into its packages folder, the setup file
    # suggested and changeable, replace or add asked, the files listed and deleted one by one - nothing outside it.
    $fName = 'ZZ Folder ' + [guid]::NewGuid().ToString('N').Substring(0, 4)
    [void](Invoke-Api '/api/app-save' @{ originalName = ''; app = @{ appName = $fName; wingetId = ''; appId = '' } })
    Check (-not (Invoke-Api '/api/folder-upload-start' @{ folderName = 'x'; files = @(@{ path = '../evil.txt'; size = 3 }) }).ok -and -not (Invoke-Api '/api/folder-upload-start' @{ folderName = 'x'; files = @(@{ path = 'C:\evil.txt'; size = 3 }) }).ok) 'folder upload: a path outside the folder is refused before anything is sent'
    $folderFiles = [ordered]@{ 'Setup\zz-folder-setup.exe' = $setup; 'Setup\config.xml' = [Text.Encoding]::UTF8.GetBytes('<cfg/>'); 'readme.txt' = [Text.Encoding]::UTF8.GetBytes('hi') }
    $fs = Invoke-Api '/api/folder-upload-start' @{ folderName = 'Vendor App'; files = @($folderFiles.Keys | ForEach-Object { @{ path = $_; size = $folderFiles[$_].Length } }) }
    $idx = 0; foreach ($k in $folderFiles.Keys) { [void](Invoke-Api '/api/upload-chunk' @{ uploadId = $fs.uploadId; index = $idx; offset = 0; data = [Convert]::ToBase64String($folderFiles[$k]) }); $idx++ }
    $ff = Invoke-Api '/api/upload-finish' @{ uploadId = $fs.uploadId }
    Check ($ff.ok -and $ff.folder -and $ff.fileCount -eq 3 -and $ff.setup -eq 'Setup\zz-folder-setup.exe' -and $ff.installCommand -eq '"Setup\zz-folder-setup.exe" /S') 'folder upload: all files arrive, the setup file in a subfolder is suggested and its commands use its path' ($ff | ConvertTo-Json -Compress -Depth 4)
    $sw = Invoke-Api '/api/upload-setup' @{ uploadId = $fs.uploadId; setup = '' }
    Check ($sw.ok -and -not $sw.installCommand -and -not (Invoke-Api '/api/upload-setup' @{ uploadId = $fs.uploadId; setup = 'missing.exe' }).ok) 'folder upload: another setup file (or none) makes the proposal again; a file not in it is refused'
    [void](Invoke-Api '/api/upload-setup' @{ uploadId = $fs.uploadId; setup = 'Setup\zz-folder-setup.exe' })
    $fa = Invoke-Api '/api/app-installer' @{ name = $fName; uploadId = $fs.uploadId }
    $fApp = (Invoke-Api '/api/app-get' @{ name = $fName }).app
    $pf = Invoke-Api '/api/package-files' @{ name = $fName }
    $pfSum = [long]0; foreach ($x in @($pf.files)) { $pfSum += [long]$x.size }
    Check ($pf.ok -and $pfSum -gt 0 -and [long]$pf.total -eq $pfSum) 'packages: the folder''s total is its files'' sizes added up (2.38.64: it was 0)' "$($pf.total) / $pfSum"
    $pfPaths = @($pf.files | ForEach-Object { $_.path })
    Check ($fa.ok -and $fa.files -eq 3 -and $fa.setup -eq 'Setup\zz-folder-setup.exe' -and $fApp.metadata.installCommand -eq '"Setup\zz-folder-setup.exe" /S' -and $pf.ok -and $pf.setupFile -eq 'Setup\zz-folder-setup.exe' -and ($pfPaths -contains 'Setup\config.xml') -and ($pfPaths -contains 'readme.txt') -and ($pfPaths -contains 'Uninstall.ps1')) 'folder upload: into its packages folder with its subfolders, the setup file remembered, the commands filled in' ($pfPaths -join ', ')
    # A .zip on top: asked first (files there already); added, it keeps them - replaced, they go. A .zip with a ../ entry is refused.
    $zipBytes = { param($entries) $ms = New-Object System.IO.MemoryStream; $za = New-Object System.IO.Compression.ZipArchive($ms, [System.IO.Compression.ZipArchiveMode]::Create, $true); foreach ($k in $entries.Keys) { $e = $za.CreateEntry($k); $w = New-Object System.IO.StreamWriter($e.Open()); $w.Write([string]$entries[$k]); $w.Dispose() }; $za.Dispose(); $ms.ToArray() }
    Add-Type -AssemblyName System.IO.Compression
    $sendZip = { param($name, $bytes) $u = Invoke-Api '/api/upload-start' @{ fileName = $name; size = $bytes.Length }; [void](Invoke-Api '/api/upload-chunk' @{ uploadId = $u.uploadId; offset = 0; data = [Convert]::ToBase64String($bytes) }); @{ id = $u.uploadId; fin = (Invoke-Api '/api/upload-finish' @{ uploadId = $u.uploadId }) } }
    $evilZ = & $sendZip 'evil.zip' (& $zipBytes ([ordered]@{ 'ok.txt' = 'x'; '../../escaped.txt' = 'bad' }))
    Check ((-not $evilZ.fin.ok) -and $evilZ.fin.error -like "*isn't allowed*") 'zip upload: an entry pointing outside the folder is refused' ($evilZ.fin | ConvertTo-Json -Compress)
    $z = & $sendZip 'Vendor App.zip' (& $zipBytes ([ordered]@{ 'Vendor App/extra.cfg' = 'cfg'; 'Vendor App/Setup/zz-folder-setup.exe' = 'MZ new' }))
    Check ($z.fin.ok -and $z.fin.folder -and $z.fin.fileCount -eq 2 -and @($z.fin.files | ForEach-Object { $_.path }) -contains 'extra.cfg') 'zip upload: unpacked, its one top folder taken as the folder itself' ($z.fin | ConvertTo-Json -Compress -Depth 4)
    $ask = Invoke-Api '/api/app-installer' @{ name = $fName; uploadId = $z.id }
    Check ((-not $ask.ok) -and $ask.needsChoice -and $ask.existing -eq 4) 'zip upload: files there already - replace or add is asked, not guessed' ($ask | ConvertTo-Json -Compress)
    $add = Invoke-Api '/api/app-installer' @{ name = $fName; uploadId = $z.id; mode = 'add' }
    $after = @((Invoke-Api '/api/package-files' @{ name = $fName }).files | ForEach-Object { $_.path })
    Check ($add.ok -and ($after -contains 'readme.txt') -and ($after -contains 'extra.cfg')) 'zip upload: added - the files there stay, the new ones join them' ($after -join ', ')
    # 2.38.126: a script package - Uninstall.ps1 and Detect.ps1 beside Install.ps1 taken whatever their case, the user's
    # profile seen in Install.ps1 (installed as the user), and the folder's real size.
    $sp = & $sendZip 'ZZ Script Pkg.zip' (& $zipBytes ([ordered]@{ 'Install.ps1' = 'Copy-Item x "$env:APPDATA\Microsoft\Templates"'; 'Uninstall.ps1' = 'exit 0'; 'Detect.ps1' = "if (Test-Path x) { 'Installed' }"; 'Templates/Normal.dotm' = ('x' * 3000) }))
    $sp2n = (& $sendZip 'ZZ Machine Pkg.zip' (& $zipBytes ([ordered]@{ 'Install.ps1' = 'Copy-Item x "$env:windir\Fonts"' }))).fin
    $spAdd = Invoke-Api '/api/add-installer' @{ uploadId = $sp.id; name = 'ZZ Script Pkg'; version = '1.0'; requiredFor = @(); availableFor = @() }
    $spApp = (Invoke-Api '/api/app-get' @{ name = 'ZZ Script Pkg' }).app
    Check ($sp.fin.ok -and $sp.fin.size -ge 3000 -and $sp.fin.detectionFrom -eq 'Detect.ps1' -and $spAdd.ok -and $spApp.metadata.uninstallCommand -like '*.\Uninstall.ps1' -and $spApp.deploy.detection.type -eq 'Script' -and $spApp.deploy.installContext -eq 'User' -and (@($sp.fin.notes) -join ' ') -like '*installs as the user*' -and (@($sp2n.notes) -join ' ') -like '*installs as SYSTEM*') 'folder upload (2.38.126): Uninstall.ps1 and Detect.ps1 beside Install.ps1 are used, a script into the user''s profile installs as the user, and the size is the files'' size' "$($sp.fin | ConvertTo-Json -Compress -Depth 3) / $($spApp | ConvertTo-Json -Compress -Depth 4)"
    [void](Invoke-Api '/api/app-remove' @{ name = 'ZZ Script Pkg' })
    # Detected by in the dialog: a script and an MSI product code as well.
    $sp2 = & $sendZip 'ZZ Script Pkg2.zip' (& $zipBytes ([ordered]@{ 'install.ps1' = 'exit 0' }))
    $spAdd2 = Invoke-Api '/api/add-installer' @{ uploadId = $sp2.id; name = 'ZZ Script Pkg2'; version = '1.0'; requiredFor = @(); availableFor = @(); detection = @{ Type = 'Msi'; Msi_ProductCode = '12345678-90ab-cdef-1234-567890abcdef'; Msi_Version = '' } }
    $spApp2 = (Invoke-Api '/api/app-get' @{ name = 'ZZ Script Pkg2' }).app
    Check ($spAdd2.ok -and $spApp2.deploy.detection.type -eq 'Msi' ) 'add apps (2.38.126): Detected by can be an MSI product code (and a script) as in Intune' ($spApp2.deploy | ConvertTo-Json -Compress -Depth 4)
    [void](Invoke-Api '/api/app-remove' @{ name = 'ZZ Script Pkg2' })
    $z2 = & $sendZip 'only.zip' (& $zipBytes ([ordered]@{ 'only.cfg' = 'x' }))
    $rep = Invoke-Api '/api/app-installer' @{ name = $fName; uploadId = $z2.id; mode = 'replace' }
    $after2 = @((Invoke-Api '/api/package-files' @{ name = $fName }).files | ForEach-Object { $_.path })
    Check ($rep.ok -and $after2.Count -eq 1 -and $after2[0] -eq 'only.cfg') 'zip upload: replaced - only the new files are there' ($after2 -join ', ')
    # The file list: one file deleted (only one inside the folder), the setup file set to one of them.
    Check (-not (Invoke-Api '/api/package-file-delete' @{ name = $fName; path = '..\..\catalog.json' }).ok -and -not (Invoke-Api '/api/package-setup' @{ name = $fName; path = 'missing.exe' }).ok) 'package files: a path outside it, or not in it, is refused'
    $ps = Invoke-Api '/api/package-setup' @{ name = $fName; path = 'only.cfg' }
    $del = Invoke-Api '/api/package-file-delete' @{ name = $fName; path = 'only.cfg' }
    $pf3 = Invoke-Api '/api/package-files' @{ name = $fName }
    Check ($ps.ok -and $del.ok -and @($pf3.files).Count -eq 0 -and -not $pf3.setupFile) 'package files: the setup file chosen; deleted, it is forgotten too' ($pf3 | ConvertTo-Json -Compress)
    [void](Invoke-Api '/api/app-remove' @{ name = $fName }); if ($fa.folder) { Remove-Item -LiteralPath ([string]$fa.folder) -Recurse -Force -ErrorAction SilentlyContinue }
    # And built: Package runs on an uploaded folder whose setup file is in a subfolder (the package holds the whole folder).
    $bName = 'ZZ Build ' + [guid]::NewGuid().ToString('N').Substring(0, 4)
    [void](Invoke-Api '/api/app-save' @{ originalName = ''; app = @{ appName = $bName; wingetId = ''; appId = '' } })
    $bs = Invoke-Api '/api/folder-upload-start' @{ folderName = 'Build'; files = @(@{ path = 'Setup\zz-build-setup.exe'; size = $setup.Length }, @{ path = 'Setup\cfg.ini'; size = 3 }) }
    [void](Invoke-Api '/api/upload-chunk' @{ uploadId = $bs.uploadId; index = 0; offset = 0; data = [Convert]::ToBase64String($setup) })
    [void](Invoke-Api '/api/upload-chunk' @{ uploadId = $bs.uploadId; index = 1; offset = 0; data = [Convert]::ToBase64String([byte[]](65, 66, 67)) })
    [void](Invoke-Api '/api/upload-finish' @{ uploadId = $bs.uploadId })
    $ba = Invoke-Api '/api/app-installer' @{ name = $bName; uploadId = $bs.uploadId }
    $pkgJob = Invoke-Api '/api/package-start' @{ names = @($bName) }
    $pkgLog = ''; $pkgDone = $false; $off = 0; $until = (Get-Date).AddSeconds(120)
    while ($pkgJob.ok -and -not $pkgDone -and (Get-Date) -lt $until) {
        $pp = Invoke-Api '/api/job-poll' @{ job = $pkgJob.job; offset = $off }
        if (-not $pp.ok) { break }
        $off = $pp.offset; $pkgLog += [string]$pp.text
        if ($pp.done -and -not $pp.text) { $pkgDone = $true } else { Start-Sleep -Milliseconds 400 }
    }
    $built = @(Get-ChildItem -LiteralPath ([string]$ba.folder) -Filter '*.intunewin' -File -ErrorAction SilentlyContinue)
    Check ($ba.ok -and $pkgDone -and $built.Count -eq 1 -and $built[0].Length -gt 0) 'folder upload: Package builds it - the setup file in its subfolder' (($pkgLog -split "`n" | Select-Object -Last 8) -join ' | ')
    # 2.38.99: the package keeps the list of the files it was built from - the list row is current; a file replaced by
    # an older copy (a time check alone missed it) makes it "files changed since", and says which.
    $bRow = { @((Invoke-Api '/api/catalog').apps | Where-Object { $_.name -eq $bName }) | Select-Object -First 1 }
    $bFresh = & $bRow
    $bCfg = Join-Path (Join-Path ([string]$ba.folder) 'Setup') 'cfg.ini'
    if (Test-Path -LiteralPath $bCfg) { [System.IO.File]::WriteAllText($bCfg, 'changed'); (Get-Item -LiteralPath $bCfg).LastWriteTimeUtc = [datetime]'2020-01-01' }
    $bOld = & $bRow
    Check ($built.Count -eq 1 -and (Test-Path -LiteralPath ($built[0].FullName + '.files.json')) -and -not $bFresh.packageStale -and $bOld.packageStale -and (@($bOld.packageChanges) -join ',') -eq 'changed: Setup\cfg.ini') 'package: keeps the list of its files - a file replaced by an older copy shows as changed since the build, by name' (@($bFresh.packageStale, $bOld.packageStale, @($bOld.packageChanges)) | ConvertTo-Json -Compress)
    [void](Invoke-Api '/api/app-remove' @{ name = $bName }); if ($ba.folder) { Remove-Item -LiteralPath ([string]$ba.folder) -Recurse -Force -ErrorAction SilentlyContinue }
    foreach ($n in $lobName, $keepName) { [void](Invoke-Api '/api/app-remove' @{ name = $n }) }
    foreach ($d in $ai.folder, $ak.folder) { if ($d) { Remove-Item -LiteralPath ([string]$d) -Recurse -Force -ErrorAction SilentlyContinue } }
    $scName = 'ZZ Script ' + [guid]::NewGuid().ToString('N').Substring(0, 4)
    $tpls = Invoke-Api '/api/script-templates' @{ name = $scName; version = '2.0' }
    Check (-not (Invoke-Api '/api/add-script' @{ name = $scName; version = '2.0'; install = 'Write-Output hi'; uninstall = 'Write-Output bye' }).ok) 'add apps: a script app without the version marker or a detection script is refused'
    $addS = Invoke-Api '/api/add-script' @{ name = $scName; publisher = 'IT'; version = '2.0'; install = $tpls.templates[1].install; uninstall = $tpls.templates[1].uninstall }
    $scApp = (Invoke-Api '/api/app-get' @{ name = $scName }).app
    $scDir = [string]$addS.folder
    Check ($addS.ok -and $scApp.deploy.detection.type -eq 'Registry' -and $scApp.deploy.detection.value -eq '2.0' -and $scApp.metadata.installCommand -like '*-File .\Install.ps1' -and (Test-Path -LiteralPath (Join-Path $scDir 'Install.ps1')) -and $scApp.managedUpdates) 'add apps: a script app - Install.ps1 in its folder, detected by its version marker, managed updates on' ($addS | ConvertTo-Json -Compress)
    Check (-not (Invoke-Api '/api/add-script' @{ name = $scName; version = '2.0'; install = $tpls.templates[1].install; uninstall = 'x' }).ok) 'add apps: a name already in the catalog is refused'
    # 2.38.49: a script app builds - its Install.ps1 found by its name on disk (Linux tells Install.ps1 from install.ps1).
    $scPkg = Invoke-Api '/api/package-start' @{ names = @($scName) }
    $scLog = ''; $scDone = $false; $off = 0; $until = (Get-Date).AddSeconds(120)
    while ($scPkg.ok -and -not $scDone -and (Get-Date) -lt $until) {
        $pp = Invoke-Api '/api/job-poll' @{ job = $scPkg.job; offset = $off }
        if (-not $pp.ok) { break }
        $off = $pp.offset; $scLog += [string]$pp.text
        if ($pp.done -and -not $pp.text) { $scDone = $true } else { Start-Sleep -Milliseconds 400 }
    }
    $scBuilt = @(Get-ChildItem -LiteralPath $scDir -Filter '*.intunewin' -File -ErrorAction SilentlyContinue)
    Check ($scDone -and $scBuilt.Count -eq 1 -and $scLog -cnotmatch '-> FAILED') 'script app: Package builds it' (($scLog -split "`n" | Select-Object -Last 8) -join ' | ')
    # 2.38.53: the list says when it was built, and that nothing changed since.
    $scRow = @((Invoke-Api '/api/catalog').apps | Where-Object { $_.name -eq $scName })[0]
    Check ($scRow -and -not $scRow.packageMissing -and $scRow.packageBuilt -and -not $scRow.packageStale) 'script app: the list has its build time, not out of date' ($scRow | ConvertTo-Json -Compress)
    # Built a while ago, as far as the files can tell - the change below is then plainly after it.
    if ($scBuilt.Count) { $scBuilt[0].LastWriteTimeUtc = (Get-Date).ToUniversalTime().AddMinutes(-5) }
    # A new version: the detection rule and the script's version marker move together.
    $scQ = Invoke-Api '/api/app-quick' @{ name = $scName; field = 'appVersion'; value = '2.5' }
    $scApp2 = (Invoke-Api '/api/app-get' @{ name = $scName }).app
    Check ($scQ.ok -and @($scQ.scripts) -contains 'Install.ps1' -and $scApp2.deploy.detection.value -eq '2.5' -and (Get-Content -LiteralPath (Join-Path $scDir 'Install.ps1') -Raw) -match "-Name Version -Value '2\.5'") 'a script app''s new version: detection and the Install.ps1 marker both 2.5' ($scQ | ConvertTo-Json -Compress)
    $scRow2 = @((Invoke-Api '/api/catalog').apps | Where-Object { $_.name -eq $scName })[0]
    Check ($scRow2 -and $scRow2.packageStale) 'script app: Install.ps1 changed after the build - the list says the package is out of date' ($scRow2 | ConvertTo-Json -Compress)
    # 2.38.64: Replace package - only for an app in Intune.
    $rp = Invoke-Api '/api/package-replace' @{ name = $scName }
    Check (-not $rp.ok -and $rp.error -like '*isn''t in Intune yet*') 'Replace package: refused for an app not in Intune' ($rp | ConvertTo-Json -Compress)
    # 2.80.17: Try again now (its package uploaded again, so Intune doesn't wait 24 hours) - only for an app in Intune.
    $rt = Invoke-Api '/api/package-retry' @{ name = $scName }
    Check (-not $rt.ok -and $rt.error -like '*isn''t in Intune yet*' -and -not (Invoke-Api '/api/package-retry' @{ name = 'No such app' }).ok) 'Try again now: refused for an app not in Intune, or one not in the catalog' ($rt | ConvertTo-Json -Compress)
    # 2.38.54: a rebuild of the same files isn't a new package to send; one of changed files is.
    $buildSc = {
        $j = Invoke-Api '/api/package-start' @{ names = @($scName) }; $o = 0; $end = (Get-Date).AddSeconds(120)
        while ($j.ok -and (Get-Date) -lt $end) { $pp = Invoke-Api '/api/job-poll' @{ job = $j.job; offset = $o }; if (-not $pp.ok) { break }; $o = $pp.offset; if ($pp.done -and -not $pp.text) { break }; Start-Sleep -Milliseconds 400 }
        Start-Sleep -Seconds 1
        $f = @(Get-ChildItem -LiteralPath $scDir -Filter '*.intunewin' -File)[0]
        return ($f.LastWriteTimeUtc.ToString('yyyy-MM-ddTHH:mm:ssZ') + '|' + $f.Length)
    }
    $catDirSc = (Invoke-Api '/api/catalog').path
    $scFile = Get-ChildItem -LiteralPath $catDirSc -Filter '*.json' -File | Where-Object { (Get-Content -LiteralPath $_.FullName -Raw) -match [regex]::Escape("`"$scName`"") } | Select-Object -First 1
    $stampA = & $buildSc
    $srcFile = Join-Path (Join-Path $catDirSc '.integrity') 'package-sources.json'
    $srcMap = if (Test-Path -LiteralPath $srcFile) { Get-Content -LiteralPath $srcFile -Raw | ConvertFrom-Json } else { $null }
    $srcKey = if ($srcMap) { @($srcMap.PSObject.Properties | Where-Object { $_.Value.built -eq $stampA })[0] } else { $null }
    Check ($srcKey -and $srcKey.Value.source -match '^[0-9a-f]{64}$') 'package: what it was built from is noted (a fingerprint of its files)' ($srcMap | ConvertTo-Json -Compress)
    if ($srcKey -and $scFile) {
        # As if it had been uploaded to Intune: an App ID, this package's stamp, its fingerprint as sent.
        $srcKey.Value.sent = $srcKey.Value.source
        [System.IO.File]::WriteAllText($srcFile, ($srcMap | ConvertTo-Json -Depth 4), (New-Object System.Text.UTF8Encoding($false)))
        $scJson = Get-Content -LiteralPath $scFile.FullName -Raw | ConvertFrom-Json
        $scJson | Add-Member -NotePropertyName appId -NotePropertyValue '11111111-2222-3333-4444-555555555555' -Force
        $scJson | Add-Member -NotePropertyName packageStamp -NotePropertyValue $stampA -Force
        # Not managed updates: there a new package goes through Release new version, not under the app in Intune.
        $scJson | Add-Member -NotePropertyName managedUpdates -NotePropertyValue $false -Force
        [System.IO.File]::WriteAllText($scFile.FullName, ($scJson | ConvertTo-Json -Depth 20), (New-Object System.Text.UTF8Encoding($false)))
        $pr1 = @((Invoke-Api '/api/catalog').apps | Where-Object { $_.name -eq $scName })[0]
        Check ($pr1 -and $pr1.hasAppId -and -not $pr1.packageToSend) 'package: the one in Intune - nothing to send' ($pr1 | ConvertTo-Json -Compress)
        $stampB = & $buildSc
        $pr2 = @((Invoke-Api '/api/catalog').apps | Where-Object { $_.name -eq $scName })[0]
        Check ($stampB -ne $stampA -and $pr2 -and -not $pr2.packageToSend) 'package: built again from the same files - not a new package to send' "$stampA / $stampB $($pr2 | ConvertTo-Json -Compress)"
        Set-Content -LiteralPath (Join-Path $scDir 'readme.txt') -Value 'changed' -Encoding ASCII
        $null = & $buildSc
        $pr3 = @((Invoke-Api '/api/catalog').apps | Where-Object { $_.name -eq $scName })[0]
        Check ($pr3 -and $pr3.packageToSend) 'package: built from changed files - a new package to send' ($pr3 | ConvertTo-Json -Compress)
        # Managed updates (2.38.64): a send doesn't upload it - Replace package is offered instead, and the send plan says so.
        $scJson = Get-Content -LiteralPath $scFile.FullName -Raw | ConvertFrom-Json; $scJson.managedUpdates = $true
        [System.IO.File]::WriteAllText($scFile.FullName, ($scJson | ConvertTo-Json -Depth 20), (New-Object System.Text.UTF8Encoding($false)))
        $pr4 = @((Invoke-Api '/api/catalog').apps | Where-Object { $_.name -eq $scName })[0]
        # The same warning as the send plan's (which needs a connection): Checks' package findings, local.
        $chk4 = Invoke-Api '/api/checks-run' @{ names = @($scName) }
        $pf4 = (@($chk4.findings | Where-Object { $_.area -eq 'Package' }) | ForEach-Object { [string]$_.problem }) -join ' '
        Check ($pr4 -and $pr4.packageReplace -and -not $pr4.packageToSend -and $pf4 -like '*Replace package*') 'package: with managed updates a new package is offered as Replace package, and the package check warns' "$($pr4.packageReplace) / $pf4 / $($chk4 | ConvertTo-Json -Compress -Depth 3)"
        Remove-Item -LiteralPath (Join-Path $scDir 'readme.txt') -Force -ErrorAction SilentlyContinue
        $scJson = Get-Content -LiteralPath $scFile.FullName -Raw | ConvertFrom-Json
        $scJson.appId = ''; $scJson.packageStamp = ''; $scJson.managedUpdates = $true
        [System.IO.File]::WriteAllText($scFile.FullName, ($scJson | ConvertTo-Json -Depth 20), (New-Object System.Text.UTF8Encoding($false)))
    }
    # Package scripts in the app (2.26): read with the locked marker lines, saved only unchanged since opened, parsing and keeping the marker; the earlier one in Backups.
    $ps1 = Invoke-Api '/api/package-script' @{ name = $scName; file = 'Install.ps1' }
    Check ($ps1.ok -and $ps1.text -match 'IntuneAppCatalog' -and @($ps1.locked).Count -ge 2 -and @($ps1.files) -contains 'Uninstall.ps1') 'script editor: Install.ps1 read, its version marker locked' ($ps1 | ConvertTo-Json -Compress)
    Check (-not (Invoke-Api '/api/package-script' @{ name = $scName; file = '..\..\evil.ps1' }).ok -and -not (Invoke-Api '/api/package-script' @{ name = 'No Such App'; file = 'Install.ps1' }).ok) 'script editor: only the package scripts of an app in the catalog'
    $edited = $ps1.text.Replace('$ErrorActionPreference', "Write-Output 'edited in the app'`r`n`$ErrorActionPreference")
    $sv = Invoke-Api '/api/package-script-save' @{ name = $scName; file = 'Install.ps1'; text = $edited; hash = $ps1.hash }
    Check ($sv.ok -and (Get-Content -LiteralPath (Join-Path $scDir 'Install.ps1') -Raw) -match 'edited in the app' -and $sv.hash -ne $ps1.hash) 'script editor: saved' ($sv | ConvertTo-Json -Compress)
    $stale = Invoke-Api '/api/package-script-save' @{ name = $scName; file = 'Install.ps1'; text = $edited + "`r`n# again"; hash = $ps1.hash }
    Check ((-not $stale.ok) -and $stale.conflict) 'script editor: a save over a change made since it was opened is refused'
    $markerGone = Invoke-Api '/api/package-script-save' @{ name = $scName; file = 'Install.ps1'; text = ($edited -replace "-Value '2\.5'", "-Value '9.9'"); hash = $sv.hash }
    $broken = Invoke-Api '/api/package-script-save' @{ name = $scName; file = 'Install.ps1'; text = ($edited + "`r`nif (`$x {"); hash = $sv.hash }
    Check ((-not $markerGone.ok) -and (-not $broken.ok) -and @($broken.errors).Count -ge 1) 'script editor: a changed version marker or a script that does not parse is refused'
    $prev = Invoke-Api '/api/package-script-previous' @{ name = $scName; file = 'Install.ps1' }
    Check ($prev.ok -and $prev.text -eq $ps1.text) 'script editor: the previous version comes from the recorded copy in Backups' ($prev | ConvertTo-Json -Compress)
    # 2.38.17: the text files a setup reads open too - saved in their own encoding and line ends (an ANSI .cfg stays ANSI).
    $cfgBytes = [byte[]](@([System.Text.Encoding]::ASCII.GetBytes("[Params]`r`nName=M")) + @([byte]0xFC) + @([System.Text.Encoding]::ASCII.GetBytes("ller`r`n")))
    [System.IO.File]::WriteAllBytes((Join-Path $scDir 'SilentClient.cfg'), $cfgBytes)
    [System.IO.File]::WriteAllText((Join-Path $scDir 'login.xml'), "<a><b>1</b></a>", (New-Object System.Text.UTF8Encoding($false)))
    $cfg = Invoke-Api '/api/package-script' @{ name = $scName; file = 'SilentClient.cfg' }
    $cfgSave = Invoke-Api '/api/package-script-save' @{ name = $scName; file = 'SilentClient.cfg'; text = ($cfg.text -replace 'Name=', 'Name=Herr '); hash = $cfg.hash }
    $cfgAfter = [System.IO.File]::ReadAllBytes((Join-Path $scDir 'SilentClient.cfg'))
    Check ($cfg.ok -and $cfg.kind -eq 'text' -and $cfg.text -match ('M' + [char]0xFC + 'ller') -and @($cfg.files) -contains 'login.xml' -and $cfgSave.ok -and $cfgAfter -contains [byte]0xFC -and -not ($cfgAfter[0] -eq 0xEF) -and ([System.Text.Encoding]::ASCII.GetString($cfgAfter)) -match "Herr M.ller`r`n") 'text editor: a .cfg read and saved back in its own (ANSI) encoding and line ends' (($cfgSave | ConvertTo-Json -Compress) + ' bytes: ' + (($cfgAfter | ForEach-Object { '{0:X2}' -f $_ }) -join ' '))
    $xml = Invoke-Api '/api/package-script' @{ name = $scName; file = 'login.xml' }
    $badXml = Invoke-Api '/api/package-script-save' @{ name = $scName; file = 'login.xml'; text = '<a><b>1</a>'; hash = $xml.hash }
    $chk = Invoke-Api '/api/package-script-check' @{ file = 'login.xml'; text = '<a><b>1</a>'; old = '' }
    Check ($xml.ok -and -not $badXml.ok -and -not $chk.valid -and @($chk.errors).Count -ge 1 -and -not (Invoke-Api '/api/package-script' @{ name = $scName; file = 'setup.exe' }).ok) 'text editor: an .xml must stay well-formed; other file types are not opened'
    $blk = Invoke-Api '/api/install-blocks' @{ install = $scApp.metadata.installCommand; uninstall = $scApp.metadata.uninstallCommand }
    $mblk = Invoke-Api '/api/install-compose' @{ form = 'msi'; values = @{ file = 'a.msi'; props = @(@{ name = 'ALLUSERS'; value = '1' }); code = '{12345678-1234-1234-1234-123456789ABC}' }; install = 'msiexec /i "a.msi" /qn /norestart'; uninstall = 'msiexec /x {12345678-1234-1234-1234-123456789ABC} /qn /norestart' }
    Check ($blk.ok -and $blk.form -eq 'script' -and $mblk.ok -and $mblk.install -eq 'msiexec /i "a.msi" /qn /norestart ALLUSERS=1') 'blocks: a script app''s commands, and an MSI property written into its command' ($mblk | ConvertTo-Json -Compress)
    [void](Invoke-Api '/api/app-remove' @{ name = $scName }); Remove-Item -LiteralPath $scDir -Recurse -Force -ErrorAction SilentlyContinue
    # The change history: an editor save is recorded field by field, from the Editor; undo puts one change back; a rename keeps the history.
    $hName = 'ZZ History ' + [guid]::NewGuid().ToString('N').Substring(0, 4)
    [void](Invoke-Api '/api/app-save' @{ originalName = ''; app = @{ appName = $hName; wingetId = 'Contoso.History'; appId = ''; requiredFor = @('SG-A'); metadata = @{ description = 'first' } } })
    [void](Invoke-Api '/api/app-save' @{ originalName = $hName; app = @{ appName = $hName; wingetId = 'Contoso.History'; appId = ''; requiredFor = @('SG-A', 'SG-B'); metadata = @{ description = 'second' } } })
    $h = Invoke-Api '/api/app-history' @{ name = $hName }
    $hLast = $h.entries[0]
    Check ($h.ok -and @($h.entries).Count -eq 2 -and $hLast.source -eq 'Editor' -and $hLast.canUndo -and @($hLast.changes | Where-Object { $_.field -eq 'requiredFor' -and $_.after -eq 'SG-A, SG-B' }).Count -eq 1 -and
        @($hLast.changes | Where-Object { $_.field -eq 'metadata.description' -and $_.before -eq 'first' }).Count -eq 1 -and $h.entries[1].text -eq 'Added to the catalog') 'history: an editor save, field by field, from the Editor' ($h | ConvertTo-Json -Compress -Depth 6)
    $hu = Invoke-Api '/api/history-undo' @{ name = $hName; id = $hLast.id }
    $hApp = (Invoke-Api '/api/app-get' @{ name = $hName }).app
    Check ($hu.ok -and @($hApp.requiredFor).Count -eq 1 -and $hApp.metadata.description -eq 'first') 'history: undo puts that change''s fields back' ($hu | ConvertTo-Json -Compress)
    Check (-not (Invoke-Api '/api/history-undo' @{ name = $hName; id = $hLast.id }).ok) 'history: undoing it twice does nothing (the fields were changed since)'
    # A Winget app without settings of its own: picking a version gives it settings (the defaults) with that version.
    $qvName = 'ZZ QuickVer ' + [guid]::NewGuid().ToString('N').Substring(0, 4)
    Set-Content -LiteralPath (Join-Path (Invoke-Api '/api/catalog').path ($qvName.Replace(' ', '-') + '.json')) -Encoding UTF8 -Value (@{ appName = $qvName; wingetId = 'Contoso.QuickVer'; appId = '' } | ConvertTo-Json)
    $qv = Invoke-Api '/api/app-quick' @{ name = $qvName; field = 'appVersion'; value = '3.2.1' }
    $qvApp = (Invoke-Api '/api/app-get' @{ name = $qvName }).app
    Check ($qv.ok -and $qvApp.metadata.appVersion -eq '3.2.1' -and $qvApp.hasMetadata) 'side panel: a version picked for a Winget app without settings gives it settings with that version' ($qv | ConvertTo-Json -Compress)
    [void](Invoke-Api '/api/app-remove' @{ name = $qvName })
    # Another admin changing an app (a busy marker from another PC, next to the catalog): the list says who.
    $busyDir = Join-Path (Join-Path (Invoke-Api '/api/catalog').path '.integrity') 'busy'
    [void](New-Item -ItemType Directory -Path $busyDir -Force)
    $busyApp = @((Invoke-Api '/api/catalog').apps)[0].name
    $busySafe = (((($busyApp -replace '[<>:"/\\|?*\x00-\x1f]', '') -replace '\s+', ' ') -replace '\s', '-') -replace '[.-]+', '-').Trim('-')
    $busyFile = Join-Path $busyDir ($busySafe + '.json')
    Set-Content -LiteralPath $busyFile -Encoding UTF8 -Value (@{ pid = 1; procStart = ''; started = (Get-Date).ToUniversalTime().ToString('o'); what = 'Release'; user = 'anna'; machine = 'OTHER-PC' } | ConvertTo-Json -Compress)
    $busyRow = @((Invoke-Api '/api/catalog').apps | Where-Object { $_.name -eq $busyApp })[0]
    Check ([string]$busyRow.busy -like '*anna on OTHER-PC*Release*') 'several admins: an app another admin is changing says who and what' ([string]$busyRow.busy + ' / ' + $busySafe)
    Remove-Item -LiteralPath $busyFile -Force
    $cv = Invoke-Api '/api/catalog-values'
    Check ($cv.ok -and $null -ne $cv.owner) 'pickers: the catalog''s publishers, owners and developers are listed' ($cv | ConvertTo-Json -Compress)
    $ch = Invoke-Api '/api/catalog-history' @{ limit = 50 }
    $chMine = @($ch.groups | Where-Object { @($_.items | Where-Object { $_.app -eq $hName }).Count })
    Check ($ch.ok -and $chMine.Count -ge 2 -and @($chMine[0].items | Where-Object { $_.app -eq $hName -and $_.id }).Count -ge 1) 'recent changes: the catalog''s history across apps, newest first, each change with its id' ((($ch | ConvertTo-Json -Compress -Depth 8) + '').Substring(0, [Math]::Min(1500, (($ch | ConvertTo-Json -Compress -Depth 8) + '').Length)))
    [void](Invoke-Api '/api/app-save' @{ originalName = $hName; app = @{ appName = "$hName R"; wingetId = 'Contoso.History'; appId = ''; requiredFor = @('SG-A'); metadata = @{ description = 'first' } } })
    $hr = Invoke-Api '/api/app-history' @{ name = "$hName R" }
    Check (@($hr.entries).Count -eq 4 -and @($hr.entries[0].changes | Where-Object { $_.field -eq 'appName' }).Count -eq 1 -and $hr.entries[-1].app -eq $hName) 'history: a rename keeps what happened under the old name' ($hr | ConvertTo-Json -Compress -Depth 6)
    Check (-not (Invoke-Api '/api/history-undo' @{ name = "$hName R"; id = '../x' }).ok) 'history: an id that isn''t one is refused'
    [void](Invoke-Api '/api/app-remove' @{ name = "$hName R" })
    # 2.80.60: Apps > Uninstalls - an app with an Uninstall group is listed (not in Intune: nothing uninstalled yet, said so);
    # one without is not.
    $unName = 'ZZ Uninst ' + [guid]::NewGuid().ToString('N').Substring(0, 4)
    [void](Invoke-Api '/api/app-save' @{ originalName = ''; app = @{ appName = $unName; wingetId = 'Contoso.Uninst'; appId = ''; requiredFor = @('SG-A'); uninstallFor = @('SG-U'); metadata = @{ description = 'u' } } })
    $un = Invoke-Api '/api/uninstalls'
    $unMine = @($un.items | Where-Object { $_.name -eq $unName })[0]
    Check ($un.ok -and $unMine -and $unMine.kind -eq 'group' -and @($unMine.groups) -contains 'SG-U' -and -not $unMine.inIntune -and $unMine.note -like 'Not in Intune yet*' -and -not @($un.items | Where-Object { @($_.groups) -contains 'SG-A' -and $_.kind -eq 'group' }).Count) 'uninstalls: an app with an Uninstall group listed with its groups; one not in Intune says so' ($un | ConvertTo-Json -Compress -Depth 5)
    [void](Invoke-Api '/api/app-remove' @{ name = $unName })
    # Retiring: refused without an App ID or groups; an app not in Intune is archived and removed at once; Restore brings it back without groups.
    $rtName = 'ZZ Retire ' + [guid]::NewGuid().ToString('N').Substring(0, 4)
    [void](Invoke-Api '/api/app-save' @{ originalName = ''; app = @{ appName = $rtName; wingetId = 'Contoso.Retire'; appId = ''; requiredFor = @('SG-A'); metadata = @{ description = 'r' } } })
    Check (-not (Invoke-Api '/api/retire-start' @{ name = $rtName }).ok) 'retire: an app not in Intune has nothing to uninstall - refused'
    $rts = Invoke-Api '/api/retire-status' @{ name = $rtName }
    Check ($rts.ok -and -not $rts.inIntune -and -not $rts.retiringSince -and @($rts.groups) -contains 'SG-A') 'retire: the status says what would be uninstalled'
    $rtf = Invoke-Api '/api/retire-finish' @{ name = $rtName }
    $rtl = Invoke-Api '/api/retired-list'
    $rtEntry = @($rtl.apps | Where-Object { $_.name -eq $rtName })[0]
    Check ($rtf.ok -and -not (Invoke-Api '/api/app-get' @{ name = $rtName }).ok -and $rtEntry) 'retire: finished - archived and out of the catalog' ($rtl | ConvertTo-Json -Compress -Depth 4)
    $rtr = Invoke-Api '/api/retired-restore' @{ id = $rtEntry.id }
    $rtApp = (Invoke-Api '/api/app-get' @{ name = $rtName }).app
    Check ($rtr.ok -and $rtApp -and @($rtApp.requiredFor).Count -eq 0 -and -not $rtApp.appId -and $rtApp.metadata.description -eq 'r') 'retire: restored - its settings back, not in Intune, without groups'
    Check (-not (Invoke-Api '/api/retired-restore' @{ id = $rtEntry.id }).ok -and -not (Invoke-Api '/api/retired-restore' @{ id = '..\x.json' }).ok) 'retire: restoring it twice, or a name that is not one, is refused'
    $rth = Invoke-Api '/api/app-history' @{ name = $rtName }
    Check (@($rth.entries | Where-Object { $_.text -like 'Retired*' }).Count -eq 1 -and $rth.entries[0].text -like 'Restored*') 'retire: retiring and restoring are in its history'
    [void](Invoke-Api '/api/app-remove' @{ name = $rtName })
    $rtGuid = [guid]::NewGuid().ToString()
    [void](Invoke-Api '/api/app-save' @{ originalName = ''; app = @{ appName = "$rtName 2"; wingetId = 'Contoso.Retire'; appId = $rtGuid; metadata = @{ description = 'r' } } })
    Check (-not (Invoke-Api '/api/retire-start' @{ name = "$rtName 2" }).ok) 'retire: an app without groups has nothing to uninstall - refused (finish deletes it)'
    [void](Invoke-Api '/api/app-remove' @{ name = "$rtName 2" })
    # Quick edits from the side panel: a group added and taken off, the version - and it's in the history as from the side panel.
    $qName = 'ZZ Quick ' + [guid]::NewGuid().ToString('N').Substring(0, 4)
    [void](Invoke-Api '/api/app-save' @{ originalName = ''; app = @{ appName = $qName; wingetId = 'Contoso.Quick'; appId = ''; requiredFor = @('SG-A'); managedUpdates = $false; metadata = @{ description = 'q'; appVersion = '1.0' } } })
    $q1 = Invoke-Api '/api/app-quick' @{ name = $qName; field = 'availableFor'; add = 'SG-B' }
    $q2 = Invoke-Api '/api/app-quick' @{ name = $qName; field = 'requiredFor'; remove = 'SG-A' }
    $q3 = Invoke-Api '/api/app-quick' @{ name = $qName; field = 'appVersion'; value = '2.0' }
    $qApp = (Invoke-Api '/api/app-get' @{ name = $qName }).app
    Check ($q1.ok -and $q2.ok -and $q3.ok -and @($qApp.availableFor) -contains 'SG-B' -and @($qApp.requiredFor).Count -eq 0 -and $qApp.metadata.appVersion -eq '2.0') 'quick edit: a group added, one taken off, the version changed - without the editor'
    Check (-not (Invoke-Api '/api/app-quick' @{ name = $qName; field = 'appId'; value = 'x' }).ok -and -not (Invoke-Api '/api/app-quick' @{ name = $qName; field = 'requiredFor'; add = "bad`tname" }).ok) 'quick edit: only groups and the version, and only group names Entra ID takes'
    Check ((Invoke-Api '/api/app-history' @{ name = $qName }).entries[0].source -eq 'Side panel') 'quick edit: in the history, from the side panel'
    [void](Invoke-Api '/api/app-remove' @{ name = $qName })
    # A deployed app with managed updates: its version only through a release - the editor refuses a typed one.
    $mgName = 'ZZ Managed Guard ' + [guid]::NewGuid().ToString('N').Substring(0, 4)
    [void](Invoke-Api '/api/app-save' @{ originalName = ''; app = @{ appName = $mgName; wingetId = 'Contoso.Guard'; appId = [guid]::NewGuid().ToString(); managedUpdates = $true; metadata = @{ description = 'g'; appVersion = '1.0' } } })
    $mgSave = Invoke-Api '/api/app-save' @{ originalName = $mgName; app = @{ appName = $mgName; wingetId = 'Contoso.Guard'; appId = (Invoke-Api '/api/app-get' @{ name = $mgName }).app.appId; managedUpdates = $true; metadata = @{ description = 'g'; appVersion = '2.0' } } }
    Check (-not $mgSave.ok -and $mgSave.error -like '*Release new version*') 'editor: a deployed managed app''s version is changed by a release, not typed in' ($mgSave | ConvertTo-Json -Compress)
    # 2.41.1: nobody gets it (no groups, no pilot) - raised in place; with a group of its own, only through a release.
    $mgInfo = Invoke-Api '/api/release-info' @{ name = $mgName }
    $mgQ = Invoke-Api '/api/app-quick' @{ name = $mgName; field = 'appVersion'; value = '1.5' }
    if ($mgInfo.inPlace) { Check ($mgQ.ok -and $mgQ.inPlace -and (Invoke-Api '/api/app-get' @{ name = $mgName }).app.metadata.appVersion -eq '1.5') 'raise in place: a managed app nobody gets takes the new version directly' ($mgQ | ConvertTo-Json -Compress) }
    else { Check (-not $mgQ.ok) 'raise in place: with pilot groups the version still goes through a release' }
    [void](Invoke-Api '/api/app-quick' @{ name = $mgName; field = 'requiredFor'; add = 'SG-Guard' })
    $mgQ2 = Invoke-Api '/api/app-quick' @{ name = $mgName; field = 'appVersion'; value = '1.6' }
    Check (-not $mgQ2.ok -and $mgQ2.error -like '*Release new version*') 'raise in place: an app with groups of its own goes through a release' ($mgQ2 | ConvertTo-Json -Compress)
    [void](Invoke-Api '/api/app-quick' @{ name = $mgName; field = 'requiredFor'; remove = 'SG-Guard' })
    if ($mgInfo.inPlace) { [void](Invoke-Api '/api/app-quick' @{ name = $mgName; field = 'appVersion'; value = '1.0' }) }
    # Renaming an app: another app's dependency on it follows.
    $depName = 'ZZ Depends ' + [guid]::NewGuid().ToString('N').Substring(0, 4)
    $catDir = (Invoke-Api '/api/catalog').path
    Set-Content -LiteralPath (Join-Path $catDir ($depName.Replace(' ', '-') + '.json')) -Encoding UTF8 -Value (@{ appName = $depName; wingetId = 'Contoso.Dep'; appId = ''; metadata = @{ description = 'd'; dependencies = @($mgName) } } | ConvertTo-Json -Depth 4)
    $depBefore = (Invoke-Api '/api/app-get' @{ name = $depName }).app
    [void](Invoke-Api '/api/app-save' @{ originalName = $mgName; app = @{ appName = "$mgName R"; wingetId = 'Contoso.Guard'; appId = (Invoke-Api '/api/app-get' @{ name = $mgName }).app.appId; managedUpdates = $true; metadata = @{ description = 'g'; appVersion = '1.0' } } })
    $depAfter = (Invoke-Api '/api/app-get' @{ name = $depName }).app
    Check (@($depBefore.deploy.dependencies) -contains $mgName -and @($depAfter.deploy.dependencies) -contains "$mgName R" -and @($depAfter.deploy.dependencies) -notcontains $mgName) 'rename: another app''s dependency follows the new name' (@{ before = $depBefore.deploy.dependencies; after = $depAfter.deploy.dependencies } | ConvertTo-Json -Compress)
    [void](Invoke-Api '/api/app-remove' @{ name = $depName }); [void](Invoke-Api '/api/app-remove' @{ name = "$mgName R" })
    # Winget-AutoUpdate removed (2.19): an app still on its commands is switched to managed updates, its WAU dependency dropped.
    # 2.54.5: Install.ps1 and the detection script at different $SettingsVersion - every device would fail: not sent.
    $vmName = 'ZZ VerMis ' + [guid]::NewGuid().ToString('N').Substring(0, 4)
    Set-Content -LiteralPath (Join-Path $catDir ($vmName.Replace(' ', '-') + '.json')) -Encoding UTF8 -Value (@{ appName = $vmName; wingetId = ''; appId = ''; metadata = @{ description = 'v'; appVersion = '1'; installContext = 'System'; installCommand = 'powershell.exe -File Install.ps1'; uninstallCommand = 'powershell.exe -File Uninstall.ps1'; detectionRule = @{ Type = 'Script'; Script_Content = "`$SettingsVersion = '2'`nexit 1" } } } | ConvertTo-Json -Depth 5)
    $vmDir = Join-Path (Invoke-Api '/api/packaging').packagesFolder $vmName.Replace(' ', '-')
    [void](New-Item -ItemType Directory -Path $vmDir -Force); Set-Content -LiteralPath (Join-Path $vmDir 'Install.ps1') -Value "`$SettingsVersion = '1'`nexit 0"
    $vmSend = Invoke-Api '/api/deploy-start' @{ name = $vmName }
    $vmSet = Invoke-Api '/api/deploy-start' @{ name = $vmName; metadataOnly = $true }
    Check (-not $vmSend.ok -and $vmSend.error -like "*'1'*'2'*0x87D1041C*" -and -not $vmSet.ok) 'send (2.54.5): an app whose Install.ps1 and detection script are at different versions is not sent - it says which' ($vmSend | ConvertTo-Json -Compress)
    [void](Invoke-Api '/api/app-remove' @{ name = $vmName })
    $wauName = 'ZZ Wau ' + [guid]::NewGuid().ToString('N').Substring(0, 4)
    $wauCmd = '%SystemRoot%\sysnative\WindowsPowerShell\v1.0\powershell.exe -ExecutionPolicy Bypass -NoProfile -File "C:\Program Files\Winget-AutoUpdate\Winget-Install.ps1" -AppIDs "Contoso.Wau"'
    Set-Content -LiteralPath (Join-Path $catDir ($wauName.Replace(' ', '-') + '.json')) -Encoding UTF8 -Value (@{ appName = $wauName; wingetId = 'Contoso.Wau'; appId = ''; metadata = @{ description = 'w'; appVersion = '2.5'; installContext = 'System'; installCommand = $wauCmd; uninstallCommand = "$wauCmd -Uninstall"; dependencies = @('Winget-AutoUpdate') } } | ConvertTo-Json -Depth 4)
    [void](Invoke-Api '/api/managed-default' @{})
    $wauPre = Invoke-Api '/api/wau-switch' @{ preview = $true }
    $wauAtt = Invoke-Api '/api/attention'
    $wauRun = Invoke-Api '/api/wau-switch' @{}
    $wauNow = (Invoke-Api '/api/app-get' @{ name = $wauName }).app
    Check ($wauPre.ok -and @($wauPre.apps | Where-Object { $_.app -eq $wauName }).Count -eq 1 -and @($wauAtt.items | Where-Object { $_.title -like '*still use Winget-AutoUpdate*' }).Count -eq 1 -and
        $wauRun.ok -and $wauNow.managedUpdates -and $wauNow.metadata.installCommand -notlike '*Winget-Install.ps1*' -and $wauNow.metadata.installCommand -like "*--version '2.5'*" -and @($wauNow.deploy.dependencies) -notcontains 'Winget-AutoUpdate') `
        'Winget-AutoUpdate: Home names the app, the switch pins it to its App version and drops the WAU dependency' (@{ pre = $wauPre; run = $wauRun; now = $wauNow.metadata } | ConvertTo-Json -Compress -Depth 4)
    Check (-not (Invoke-Api '/api/winget-commands' @{ wingetId = 'Contoso.Wau'; method = 'WAU' }).ok) 'Winget-AutoUpdate: the editor can no longer ask for its commands'
    [void](Invoke-Api '/api/app-remove' @{ name = $wauName })
    # Company Portal without a Winget ID: one click makes it the Store app.
    $cpName = 'Company Portal'
    if (-not (Invoke-Api '/api/app-get' @{ name = $cpName }).ok) {
        Set-Content -LiteralPath (Join-Path $catDir 'Company-Portal.json') -Encoding UTF8 -Value (@{ appName = $cpName; wingetId = ''; appId = ''; metadata = @{ description = 'cp' } } | ConvertTo-Json -Depth 4)
        $cpAtt = Invoke-Api '/api/attention'
        $cpFix = Invoke-Api '/api/portal-store' @{}
        Check (@($cpAtt.items | Where-Object { $_.go -eq 'do:portalstore' }).Count -eq 1 -and $cpFix.ok -and (Invoke-Api '/api/app-get' @{ name = $cpName }).app.wingetId -eq '9WZDNCRFJ3PZ') 'Company Portal: Home offers the fix, which makes it the Store app' ($cpFix | ConvertTo-Json -Compress)
        [void](Invoke-Api '/api/app-remove' @{ name = $cpName })
    }
    # An assignment filter round-trips through the catalog file and the editor.
    $flName = 'ZZ Filter ' + [guid]::NewGuid().ToString('N').Substring(0, 4)
    [void](Invoke-Api '/api/app-save' @{ originalName = ''; app = @{ appName = $flName; wingetId = 'Contoso.Filter'; appId = ''; requiredFor = @('SG-A'); assignmentFilter = ' Corp laptops '; assignmentFilterMode = 'exclude'; metadata = @{ description = 'f' } } })
    $flApp = (Invoke-Api '/api/app-get' @{ name = $flName }).app
    Check ($flApp.assignmentFilter -eq 'Corp laptops' -and $flApp.assignmentFilterMode -eq 'exclude') 'filter: saved by name (trimmed) with its mode, read back in the editor'
    # 2.38.109: notifications on the device - the app's own, read back; the list says it (and Settings' when it has none).
    $ntName = "ZZ Notif $(Get-Random)"
    [void](Invoke-Api '/api/app-save' @{ originalName = ''; app = @{ appName = $ntName; wingetId = 'Contoso.Notif'; appId = ''; requiredFor = @('SG-A'); notifications = 'hideAll'; metadata = @{ description = 'n' } } })
    $ntApp = (Invoke-Api '/api/app-get' @{ name = $ntName }).app
    $ntRow = @((Invoke-Api '/api/catalog').apps | Where-Object { $_.name -eq $ntName })[0]
    [void](Invoke-Api '/api/app-save' @{ originalName = $ntName; version = (Invoke-Api '/api/app-get' @{ name = $ntName }).version; app = @{ appName = $ntName; wingetId = 'Contoso.Notif'; appId = ''; requiredFor = @('SG-A'); notifications = 'nonsense'; metadata = @{ description = 'n' } } })
    $ntRow2 = @((Invoke-Api '/api/catalog').apps | Where-Object { $_.name -eq $ntName })[0]
    Check ($ntApp.notifications -eq 'hideAll' -and $ntRow.notif -eq 'hideAll' -and $ntRow.notifOwn -and $ntRow2.notif -eq 'showAll' -and -not $ntRow2.notifOwn) 'notifications (2.38.109): the app''s own saved and listed; an unknown value means Settings'' (Show all)' (@{ app = $ntApp.notifications; row = $ntRow.notif; row2 = $ntRow2.notif } | ConvertTo-Json -Compress)
    [void](Invoke-Api '/api/app-remove' @{ name = $ntName })
    [void](Invoke-Api '/api/app-remove' @{ name = $flName })
    $fl = Invoke-Api '/api/filters'
    Check ($fl.ok -and @($fl.filters).Count -eq 0 -and $fl.note) 'filters: not connected - an empty list and a note, so the name can still be typed'
    # A Microsoft Store app: never managed updates (the Store updates it).
    $stName = 'ZZ Store ' + [guid]::NewGuid().ToString('N').Substring(0, 4)
    [void](Invoke-Api '/api/app-save' @{ originalName = ''; app = @{ appName = $stName; wingetId = '9NBLGGH4NNS1'; appId = ''; managedUpdates = $true; metadata = @{ description = 'store' } } })
    Check (-not (Invoke-Api '/api/app-get' @{ name = $stName }).app.managedUpdates) 'store app: managed updates stay off - the Store updates it'
    [void](Invoke-Api '/api/app-remove' @{ name = $stName })
    # PSADT: refused without the template (and no download); with the template in its folder, filled in and added.
    $psName = 'ZZ PSADT ' + [guid]::NewGuid().ToString('N').Substring(0, 4)
    Check (-not (Invoke-Api '/api/add-psadt' @{ name = $psName; version = '1.0'; download = $false }).ok) 'psadt: without the template in its folder (and no download) it is refused'
    $psDir = Join-Path (Split-Path $scDir -Parent) $psName.Replace(' ', '-')
    [void](New-Item -ItemType Directory -Path $psDir -Force)
    Set-Content -LiteralPath (Join-Path $psDir 'Invoke-AppDeployToolkit.ps1') -Value "`$adtSession = @{`r`n    AppVendor = ''`r`n    AppName = ''`r`n    AppVersion = ''`r`n}`r`n    ## <Perform Post-Installation tasks here>`r`n    ## <Perform Post-Uninstallation tasks here>" -Encoding UTF8
    $ps = Invoke-Api '/api/add-psadt' @{ name = $psName; publisher = 'Contoso'; version = '2.0'; download = $false }
    $psApp = (Invoke-Api '/api/app-get' @{ name = $psName }).app
    Check ($ps.ok -and @($ps.missing).Count -eq 0 -and $psApp.metadata.installCommand -like '*Invoke-AppDeployToolkit*-DeploymentType Install*' -and $psApp.deploy.detection.type -eq 'Registry' -and $psApp.managedUpdates -and
        (Get-Content -LiteralPath (Join-Path $psDir 'Invoke-AppDeployToolkit.ps1') -Raw) -match "AppVendor = 'Contoso'") 'psadt: the template filled in, the toolkit''s commands, detected by its version marker' ($ps | ConvertTo-Json -Compress)
    [void](Invoke-Api '/api/app-remove' @{ name = $psName }); Remove-Item -LiteralPath $psDir -Recurse -Force -ErrorAction SilentlyContinue
    Check (-not (Invoke-Api '/api/permission-check').ok) 'permissions: the check needs a connection'

    # Conveniences: group suggestions, profiles, the grid, Home, lists, icons.
    $gsug = Invoke-Api '/api/group-suggest' @{ q = 'SG' }
    Check ($gsug.ok -and @($gsug.groups).Count -ge 1 -and @($gsug.groups | Where-Object { $_.source -eq 'entra' }).Count -eq 0) 'group picker: suggestions from the catalog without a connection - Entra ID isn''t asked' ($gsug | ConvertTo-Json -Compress -Depth 3)
    Check (-not (Invoke-Api '/api/group-check' @{ names = @('SG-X') }).checked) 'group picker: no check against Entra ID without a connection'
    $gall = Invoke-Api '/api/group-suggest' @{ q = 'all' }
    Check ($gall.ok -and @($gall.groups | Where-Object { $_.source -eq 'built-in' } | ForEach-Object { $_.name }) -join ',' -eq '[All users],[All devices]') 'group picker: Intune''s All users and All devices offered' ($gall | ConvertTo-Json -Compress -Depth 3)
    $profBad = Invoke-Api '/api/prefs-save' @{ profiles = @(@{ name = 'Twice'; required = @('SG-1') }, @{ name = 'Twice'; available = @('SG-2') }) }
    Check (-not $profBad.ok -and $profBad.error -like '*same name*') 'profiles: two with the same name are refused' ($profBad | ConvertTo-Json -Compress)
    $profOk = Invoke-Api '/api/prefs-save' @{ profiles = @(@{ name = 'Standard'; required = @('SG-ZZ-All'); available = @('SG-ZZ-IT'); exclude = @() }) }
    Check ($profOk.ok -and @($profOk.profiles).Count -eq 1 -and $profOk.profiles[0].name -eq 'Standard') 'profiles: saved and given back to the page' ($profOk | ConvertTo-Json -Compress -Depth 4)
    [void](Invoke-Api '/api/prefs-save' @{ profiles = @() })
    $mxr = Invoke-Api '/api/assignment-matrix'
    $setA = Invoke-Api '/api/assignments-set' @{ changes = @(@{ name = "$testName renamed"; group = 'SG-ZZ-Grid'; role = 'available' }) }
    $gridApp = (Invoke-Api '/api/app-get' @{ name = "$testName renamed" }).app
    Check (@((Invoke-Api '/api/assignment-matrix').groups) -contains 'SG-ZZ-Grid') 'groups and apps grid: a group set on an app is a column'
    Check ($mxr.ok -and @($mxr.apps | Where-Object { $_.name -eq "$testName renamed" }).Count -eq 1 -and $setA.ok -and @($gridApp.availableFor) -contains 'SG-ZZ-Grid') 'groups and apps grid: lists the apps; a cell set to Available is saved' ($setA | ConvertTo-Json -Compress)
    [void](Invoke-Api '/api/assignments-set' @{ changes = @(@{ name = "$testName renamed"; group = 'SG-ZZ-Grid'; role = '' }) })
    Check (@((Invoke-Api '/api/app-get' @{ name = "$testName renamed" }).app.availableFor) -notcontains 'SG-ZZ-Grid') 'groups and apps grid: a cell set to none takes the group off'
    Check (-not (Invoke-Api '/api/assignments-set' @{ changes = @(@{ name = "$testName renamed"; group = 'SG-ZZ-Grid'; role = 'owner' }) }).ok) 'groups and apps grid: an unknown role is refused'
    # The catalog's lock file is held only while a change is written - after it, another process can take it.
    $lockPath = Join-Path (Invoke-Api '/api/state').catalogPath '.catalog-write.lock'
    $lockFree = $false
    if (Test-Path -LiteralPath $lockPath) { try { $fs = [System.IO.File]::Open($lockPath, 'Open', 'ReadWrite', 'None'); $fs.Dispose(); $lockFree = $true } catch { } }
    Check ((Test-Path -LiteralPath $lockPath) -and $lockFree) 'catalog lock: a lock file in the catalog folder, released after each change'
    $md = Invoke-Api '/api/managed-default' @{}
    Check ($md.ok -and (Invoke-Api '/api/prefs').defaults.wingetInstallMethod -eq 'Managed') 'managed updates: the default for new Winget apps' ($md | ConvertTo-Json -Compress)
    $att = Invoke-Api '/api/attention'
    Check ($att.ok -and @($att.items | Where-Object { $_.title -eq 'Not connected' }).Count -eq 1 -and $att.apps -ge 1) 'home: says it is not connected, counts the apps' ($att | ConvertTo-Json -Compress -Depth 3)
    Check (@($att.setup).Count -eq 5 -and -not $att.setup[0].done -and $att.setup[0].title -eq 'Connect to Intune' -and $att.setup[2].done -and -not @($att.setup | Where-Object { $_.title -match 'shared Winget package' }).Count) 'home: getting started - connecting not done, apps added' ($att.setup | ConvertTo-Json -Compress -Depth 3)
    # 2.54.0: Home's buttons act on the apps an item names - each such item carries them, all of them in the catalog.
    $npName = 'ZZ NoPkg ' + [guid]::NewGuid().ToString('N').Substring(0, 4)
    Set-Content -LiteralPath (Join-Path $catDir ($npName.Replace(' ', '-') + '.json')) -Encoding UTF8 -Value (@{ appName = $npName; wingetId = ''; appId = ''; metadata = @{ description = 'n'; appVersion = '1.0'; installContext = 'System' } } | ConvertTo-Json -Depth 4)
    $attN = Invoke-Api '/api/attention'
    $catNames = @((Invoke-Api '/api/catalog').apps | ForEach-Object { $_.name })
    $named = @($attN.items | Where-Object { $_.go -in 'do:makeready', 'do:buildpkgs', 'do:openapp' })
    $mr = @($attN.items | Where-Object { $_.go -eq 'do:makeready' })[0]; $bp = @($attN.items | Where-Object { $_.go -eq 'do:buildpkgs' })[0]
    Check ($named.Count -ge 2 -and -not @($named | Where-Object { -not @($_.names).Count -or @($_.names | Where-Object { $catNames -notcontains $_ }).Count }).Count -and
        $mr -and @($mr.names) -contains $npName -and $mr.title -like "$(@($mr.names).Count) app*" -and $bp -and @($bp.names) -contains $npName -and
        -not @($attN.items | Where-Object { $_.go -eq 'apps:notdeployed' }).Count) 'home: Prepare deployment and Build them carry the apps they act on (every one, in the catalog) - not a list to pick from' ($named | ConvertTo-Json -Compress -Depth 3)
    [void](Invoke-Api '/api/app-remove' @{ name = $npName })
    $attL = Invoke-Api '/api/attention' @{ part = 'local' }
    $attI = Invoke-Api '/api/attention' @{ part = 'intune' }
    Check ($attL.ok -and @($attL.items).Count -eq @($att.items).Count -and @($attL.setup).Count -eq 5 -and $attI.ok -and @($attI.items).Count -eq 0 -and $null -eq $attI.setup) 'home: the local part has every item without Intune, the Intune part only its own (none when not connected)' (@($attL, $attI) | ConvertTo-Json -Compress -Depth 3)
    $pl = Invoke-Api '/api/package-list' @{ json = '{"Sources":[{"Packages":[{"PackageIdentifier":"Vendor.ZZNew"},{"PackageIdentifier":"Mozilla.Firefox"}]}]}' }
    Check ($pl.ok -and @($pl.items).Count -eq 2 -and @($pl.items | Where-Object { $_.id -eq 'Vendor.ZZNew' -and -not $_.inCatalog }).Count -eq 1) 'from a list: a winget export file''s packages, each marked in the catalog or not' ($pl | ConvertTo-Json -Compress -Depth 3)
    # 2.38.10: a certificate exported with its private key - a long password, and the same certificate comes back.
    $px = Invoke-Api '/api/cert-export-pfx' @{ thumbprint = ('CD' * 20); password = 'a-long-enough-pw' }
    Check (-not $px.ok -and $px.error -like '*No certificate with that thumbprint*') '.pfx export: an unknown certificate is refused' ($px | ConvertTo-Json -Compress)
    # The server's store holds only certificates made or imported here (2.80.76: the PC's "only the connection's" rule is
    # gone with the desktop version) - a new one is exported with its key, with a long password.
    $nc = Invoke-Api '/api/cert-new' @{ subject = 'ZZ Export Test' }
    $pxNew = Invoke-Api '/api/cert-export-pfx' @{ thumbprint = $nc.thumbprint; password = 'a-long-enough-pw' }
    $pxShort = Invoke-Api '/api/cert-export-pfx' @{ thumbprint = $nc.thumbprint; password = 'short' }
    Check ($nc.ok -and $pxNew.ok -and $pxNew.file -and -not $pxShort.ok) '.pfx export: a certificate made here leaves with its key - with a long password only' ($pxShort | ConvertTo-Json -Compress)
    if ($nc.ok) { [void](Invoke-Api '/api/cert-delete-local' @{ thumbprint = $nc.thumbprint; store = 'CurrentUser' }) }
    # 2.38.13: Add apps > Microsoft Store - the search wants 2 characters, like winget's.
    $ss = Invoke-Api '/api/store-search' @{ q = 'x' }
    Check (-not $ss.ok -and $ss.error -like '*at least 2*') 'store search: too short a query is refused' ($ss | ConvertTo-Json -Compress)
    $st = Invoke-Api '/api/package-list' @{ starter = $true }
    Check ($st.ok -and $st.starter -and @($st.items).Count -ge 20 -and @($st.items | Where-Object { $_.recommended }).Count -eq 26 -and @($st.items | Where-Object { $_.id -eq '9P7BP5VNWKX5' -and $_.recommended }).Count -eq 1 -and @($st.items | Where-Object { $_.id -eq 'Mozilla.Firefox' -and $_.name -and $_.category -and $_.why }).Count -eq 1) 'recommended apps: the starter set, each with its name, category and why' ($st | ConvertTo-Json -Compress -Depth 3)
    # 2.38.21: Microsoft 365 Apps from the starter set - Intune's own Office app with its settings, ready to send without a package.
    $o365 = Invoke-Api '/api/add-winget' @{ items = @(@{ id = 'Microsoft.365Apps.Intune'; name = 'Microsoft 365 Apps' }); required = @('SG-ZZ-Office') }
    $o365Name = @($o365.added)[0]
    $o365App = if ($o365Name) { (Invoke-Api '/api/app-get' @{ name = $o365Name }).app }
    Check ($o365.ok -and $o365Name -and $o365App.office.channel -eq 'monthlyEnterprise' -and -not $o365App.wingetId -and @($o365App.office.excluded) -contains 'lync') 'Microsoft 365 Apps: added from the starter set with the default settings' (@($o365, $o365App) | ConvertTo-Json -Compress -Depth 4)
    # 2.64.3: IrfanView's plug-ins picked alone - IrfanView comes along first, and is the plug-ins' dependency.
    $ip = Invoke-Api '/api/add-winget' @{ items = @(@{ id = 'IrfanSkiljan.IrfanView.PlugIns'; name = 'IrfanView PlugIns' }) }
    $ipApp = (Invoke-Api '/api/app-get' @{ name = 'IrfanView PlugIns' }).app
    Check ($ip.ok -and @($ip.added).Count -eq 2 -and @($ip.added)[0] -eq 'IrfanView' -and @($ipApp.deploy.dependencies) -contains 'IrfanView') 'starter set: an app that needs another (IrfanView PlugIns) brings it along and depends on it' ($ip | ConvertTo-Json -Compress)
    foreach ($n in @($ip.added)) { [void](Invoke-Api '/api/app-remove' @{ name = $n }) }
    # 2.38.58: a clean-up app from the starter set - a script app: Install.ps1 removes, the same script detects; groups as chosen.
    $cl = Invoke-Api '/api/add-winget' @{ items = @(@{ id = 'IntuneAppCatalog.Cleanup.HP' }); requiredFor = @('SG-ZZ-Clean') }
    $clName = @($cl.added)[0]
    $clApp = if ($clName) { (Invoke-Api '/api/app-get' @{ name = $clName }).app }
    $clFiles = if ($clName) { Invoke-Api '/api/package-files' @{ name = $clName } }
    $clInstall = if ($clFiles -and $clFiles.folder) { Get-Content -LiteralPath (Join-Path $clFiles.folder 'Install.ps1') -Raw } else { '' }
    Check ($clName -eq 'Remove preinstalled vendor apps - HP' -and $clApp.deploy.detection.type -eq 'Script' -and (@($clApp.requiredFor) -contains 'SG-ZZ-Clean') -and $clInstall -match '\$DetectOnly = \$false' -and $clInstall -match 'HP Support Assistant') 'clean-up apps: added from the starter set as a script app, with its groups' (@($cl, $clApp.deploy.detection) | ConvertTo-Json -Compress -Depth 4)
    # 2.80.81: Remove Cortex XDR - its uninstall password set on its page into its packages folder, never sent back, never
    # in its scripts or the log; another app refuses one; clear takes it out.
    $cx = Invoke-Api '/api/add-winget' @{ items = @(@{ id = 'IntuneAppCatalog.Cleanup.CortexXDR' }) }
    $cxName = @($cx.added)[0]
    $cxBefore = if ($cxName) { (Invoke-Api '/api/app-get' @{ name = $cxName }).uninstallPassword }
    $cxSet = if ($cxName) { Invoke-Api '/api/app-uninstall-password' @{ name = $cxName; password = 'Zz-Secret-81!' } }
    $cxGet = if ($cxName) { Invoke-Api '/api/app-get' @{ name = $cxName } }
    $cxFiles = if ($cxName) { Invoke-Api '/api/package-files' @{ name = $cxName } }
    $cxPwFile = if ($cxFiles -and $cxFiles.folder) { Join-Path $cxFiles.folder 'uninstall-password.txt' } else { '' }
    $cxInstall = if ($cxFiles -and $cxFiles.folder) { Get-Content -LiteralPath (Join-Path $cxFiles.folder 'Install.ps1') -Raw } else { '' }
    $cxLog = (Invoke-Api '/api/log' @{}) | ConvertTo-Json -Depth 6 -Compress
    Check ($cxName -eq 'Remove Cortex XDR' -and $cxBefore.needs -and -not $cxBefore.set -and $cxSet.ok -and $cxGet.uninstallPassword.set -and ($cxGet | ConvertTo-Json -Depth 8 -Compress) -notmatch 'Zz-Secret' -and $cxPwFile -and (Get-Content -LiteralPath $cxPwFile -Raw).Trim() -eq 'Zz-Secret-81!' -and $cxInstall -match 'UNINSTALL_PASSWORD' -and $cxInstall -notmatch 'Zz-Secret' -and $cxLog -notmatch 'Zz-Secret') 'Remove Cortex XDR (2.80.81): the uninstall password goes into its packages folder - shown as set, never sent back, not in its scripts nor the log' "$cxName $($cxBefore | ConvertTo-Json -Compress) $($cxSet | ConvertTo-Json -Compress)"
    $cxRead = if ($cxName) { Invoke-Api '/api/package-script' @{ name = $cxName; file = 'uninstall-password.txt' } }
    $cxWrite = if ($cxName) { Invoke-Api '/api/package-script-save' @{ name = $cxName; file = 'uninstall-password.txt'; text = 'changed' } }
    Check (-not $cxRead.ok -and -not $cxWrite.ok -and (($cxRead | ConvertTo-Json -Compress) + ($cxWrite | ConvertTo-Json -Compress)) -notmatch 'Zz-Secret' -and (Get-Content -LiteralPath $cxPwFile -Raw).Trim() -eq 'Zz-Secret-81!') 'Remove Cortex XDR (sweep 2.80.81): the script editor neither shows nor overwrites its password file' "$($cxRead | ConvertTo-Json -Compress) $($cxWrite | ConvertTo-Json -Compress)"
    $cxOther = if ($clName) { Invoke-Api '/api/app-uninstall-password' @{ name = $clName; password = 'x' } }
    $cxEmpty = if ($cxName) { Invoke-Api '/api/app-uninstall-password' @{ name = $cxName; password = '  ' } }
    $cxClear = if ($cxName) { Invoke-Api '/api/app-uninstall-password' @{ name = $cxName; clear = $true } }
    Check (-not $cxOther.ok -and -not $cxEmpty.ok -and $cxClear.ok -and -not (Test-Path -LiteralPath $cxPwFile) -and -not (Invoke-Api '/api/app-get' @{ name = $cxName }).uninstallPassword.set -and $null -eq (Invoke-Api '/api/app-get' @{ name = $clName }).uninstallPassword) 'Remove Cortex XDR (2.80.81): other apps take no password, an empty one is refused, clear takes it out' "$($cxOther | ConvertTo-Json -Compress) $($cxEmpty | ConvertTo-Json -Compress)"
    # 2.80.83: without its password it isn't sent - every device would fail; settings alone (metadataOnly) aren't held back by it.
    $cxSend = if ($cxName) { Invoke-Api '/api/deploy-start' @{ name = $cxName } }
    Check (-not $cxSend.ok -and $cxSend.error -match 'needs its uninstall password') 'Remove Cortex XDR (2.80.83): Send to Intune is refused while its uninstall password is not set' "$($cxSend | ConvertTo-Json -Compress)"
    if ($cxName) { [void](Invoke-Api '/api/app-remove' @{ name = $cxName }) }
    $clStarter = Invoke-Api '/api/package-list' @{ starter = $true }
    Check (@($clStarter.items | Where-Object { $_.id -eq 'IntuneAppCatalog.Cleanup.HP' -and $_.inCatalog -eq $clName }).Count -eq 1) 'clean-up apps: the starter set says it is in the catalog'
    # 2.80.82: Firefox, Firefox ESR and Thunderbird offer their German and French packages in Recommended - Chrome none.
    $plFf = @($clStarter.items | Where-Object { $_.id -eq 'Mozilla.Firefox' })[0]; $plCh = @($clStarter.items | Where-Object { $_.id -eq 'Google.Chrome' })[0]
    Check ((@($plFf.packageLanguages | ForEach-Object { $_.suffix }) -join ',') -eq 'de,fr' -and -not @($plCh.packageLanguages).Count) 'Recommended (2.80.82): Firefox offers its de and fr packages, Chrome none' (($plFf.packageLanguages | ConvertTo-Json -Compress) + ' / ' + ($plCh.packageLanguages | ConvertTo-Json -Compress))
    # 2.38.79: a starter set script app knows its scripts are this version's; changed ones are seen, and Update scripts
    # puts this version's back (the old ones to Backups), keeping its groups.
    $row = { param($n) @((Invoke-Api '/api/catalog').apps | Where-Object { $_.name -eq $n }) | Select-Object -First 1 }
    $suBefore = & $row $clName
    if ($clFiles -and $clFiles.folder) { Add-Content -LiteralPath (Join-Path $clFiles.folder 'Install.ps1') -Value '# changed here' }
    $suChanged = & $row $clName
    # 2.54.3: Home says it too - the app named, its button acting on it; a warning, as it was changed here.
    $suHome = @((Invoke-Api '/api/attention' @{ part = 'local' }).items | Where-Object { $_.go -eq 'do:starterupdate' }) | Select-Object -First 1
    # 2.38.98: what Update scripts would change, before it does - the line added here shows as removed, nothing else.
    $sd = Invoke-Api '/api/starter-diff' @{ name = $clName }
    $sdInst = @($sd.files | Where-Object { $_.file -eq 'Install.ps1' }) | Select-Object -First 1
    Check ($sd.ok -and @($sd.files).Count -eq 3 -and $sdInst.removed -eq 1 -and $sdInst.added -eq 0 -and (@($sdInst.rows | Where-Object { $_.op -eq '-' }).text -eq '# changed here') -and @($sd.files | Where-Object { $_.file -ne 'Install.ps1' -and -not $_.same }).Count -eq 0) 'starter script apps: Update scripts shows what it changes first, line by line' ($sd | ConvertTo-Json -Compress -Depth 5)
    Check (-not (Invoke-Api '/api/starter-diff' @{ name = 'No such app' }).ok) 'starter script apps: the changes of an app that is not one of them are refused'
    $su = Invoke-Api '/api/starter-update' @{ name = $clName }
    $suAfter = & $row $clName
    $suInstall = if ($clFiles -and $clFiles.folder) { Get-Content -LiteralPath (Join-Path $clFiles.folder 'Install.ps1') -Raw } else { '' }
    Check ($suBefore -and -not $suBefore.starterUpdate -and $suChanged.starterUpdate -and $suChanged.starterEdited -eq $true -and $su.ok -and $su.backup -and (Test-Path -LiteralPath (Join-Path $su.backup 'Install.ps1')) -and -not $suAfter.starterUpdate -and $suInstall -notmatch 'changed here' -and $suInstall -match 'HP Support Assistant' -and (@((Invoke-Api '/api/app-get' @{ name = $clName }).app.requiredFor) -contains 'SG-ZZ-Clean')) 'starter script apps: changed scripts are seen, Update scripts puts this version''s back (old ones in Backups), groups kept' (@($suBefore.starterUpdate, $suChanged.starterUpdate, $suChanged.starterEdited, $su) | ConvertTo-Json -Compress -Depth 3)
    $suHomeAfter = @((Invoke-Api '/api/attention' @{ part = 'local' }).items | Where-Object { $_.go -eq 'do:starterupdate' -and @($_.names) -contains $clName }).Count
    Check ($suHome -and @($suHome.names) -contains $clName -and $suHome.level -eq 'warn' -and $suHome.text -like "*Changed here since added: *$clName*" -and $suHomeAfter -eq 0) 'starter script apps (2.54.3): Home names an app with newer scripts (a warning when changed here) - and no longer once updated' ($suHome | ConvertTo-Json -Compress)
    $suOther = Invoke-Api '/api/starter-update' @{ name = 'No such app' }
    Check (-not $suOther.ok) 'starter script apps: Update scripts refuses an app that is not one of them' ($suOther | ConvertTo-Json -Compress)
    # 2.60.0: a file uploaded to a starter script app (an MCPR folder for the clean-up) goes beside its scripts - never
    # replacing them, nothing of the app taken from it.
    $clBefore = (Invoke-Api '/api/app-get' @{ name = $clName }).app
    $clUp = Invoke-Api '/api/app-installer' @{ name = $clName; uploadId = (& $sendUp 'zz-mccleanup.exe'); mode = 'replace' }
    $clAfter = (Invoke-Api '/api/app-get' @{ name = $clName }).app
    $clInstall2 = if ($clFiles -and $clFiles.folder) { Get-Content -LiteralPath (Join-Path $clFiles.folder 'Install.ps1') -Raw } else { '' }
    Check ($clUp.ok -and $clUp.starter -and (Test-Path -LiteralPath (Join-Path $clFiles.folder 'zz-mccleanup.exe')) -and $clInstall2 -match '\$DetectOnly' -and [string]$clAfter.setupFile -eq [string]$clBefore.setupFile -and $clAfter.metadata.installCommand -eq $clBefore.metadata.installCommand -and [string]$clAfter.metadata.appVersion -eq [string]$clBefore.metadata.appVersion) 'starter script apps (2.60.0): an upload goes beside the scripts - Install.ps1, the commands and the version stay, even asked to replace' ($clUp | ConvertTo-Json -Compress)
    # 2.62.3: a .zip for a starter app goes into a folder of its own (the .zip's top folder) - or, asked, one named in the
    # upload's review, or straight in.
    $zDir = Join-Path ([System.IO.Path]::GetTempPath()) ('zz-zip-' + [guid]::NewGuid().ToString('N').Substring(0, 6))
    [void](New-Item -ItemType Directory -Path (Join-Path $zDir 'TOOL/Sub') -Force); Set-Content -LiteralPath (Join-Path $zDir 'TOOL/Sub/a.ini') -Value '[a]'; Set-Content -LiteralPath (Join-Path $zDir 'TOOL/b.txt') -Value 'b'
    $zPath = "$zDir.zip"; Compress-Archive -Path (Join-Path $zDir 'TOOL') -DestinationPath $zPath -Force
    $zBytes = [IO.File]::ReadAllBytes($zPath)
    $zUp = { $u = Invoke-Api '/api/upload-start' @{ fileName = 'tool.zip'; size = $zBytes.Length }; [void](Invoke-Api '/api/upload-chunk' @{ uploadId = $u.uploadId; offset = 0; data = [Convert]::ToBase64String($zBytes) }); $f = Invoke-Api '/api/upload-finish' @{ uploadId = $u.uploadId }; @{ id = $u.uploadId; finish = $f } }
    $z1 = & $zUp; $z1r = Invoke-Api '/api/app-installer' @{ name = $clName; uploadId = $z1.id; mode = 'add' }
    $z2 = & $zUp; $z2r = Invoke-Api '/api/app-installer' @{ name = $clName; uploadId = $z2.id; mode = 'add'; subfolder = 'Other Tool' }
    $z3 = & $zUp; $z3r = Invoke-Api '/api/app-installer' @{ name = $clName; uploadId = $z3.id; mode = 'add'; subfolder = '' }
    $zf = $clFiles.folder
    Check ($z1.finish.folderName -eq 'TOOL' -and $z1r.ok -and (Test-Path -LiteralPath (Join-Path $zf 'TOOL/Sub/a.ini')) -and $z2r.ok -and (Test-Path -LiteralPath (Join-Path $zf 'Other Tool/b.txt')) -and $z3r.ok -and (Test-Path -LiteralPath (Join-Path $zf 'b.txt')) -and (Test-Path -LiteralPath (Join-Path $zf 'Install.ps1'))) 'uploads (2.62.3): a .zip for a starter app keeps its top folder; asked, a folder named in the review, or straight in' (@($z1.finish.folderName, $z1r.error, $z2r.error, $z3r.error) -join ' | ')
    Remove-Item -LiteralPath $zDir, $zPath -Recurse -Force -ErrorAction SilentlyContinue
    # Not left for the next test file (WebGraph reads the same catalog, and its groups).
    if ($clName) { [void](Invoke-Api '/api/app-remove' @{ name = $clName }) }
    # 2.51.0: Windows language and region - added with a choice; the choice in all three scripts; another choice writes
    # them again; only a choice of the list is taken; its scripts count as this version's (no "Update scripts").
    $lg = Invoke-Api '/api/add-winget' @{ items = @(@{ id = 'IntuneAppCatalog.Setup.Language' }); languagePreset = 'fr-CH' }
    $lgName = @($lg.added)[0]
    $lgFiles = if ($lgName) { Invoke-Api '/api/package-files' @{ name = $lgName } }
    $lgRead = { if ($lgFiles -and $lgFiles.folder) { Get-Content -LiteralPath (Join-Path $lgFiles.folder 'Install.ps1') -Raw } else { '' } }
    $lgApp = if ($lgName) { (Invoke-Api '/api/app-get' @{ name = $lgName }).app }
    $lgRow = & $row $lgName
    Check ($lgName -eq 'Windows language and region' -and (& $lgRead) -match "\`$Locale = 'fr-CH'" -and (& $lgRead) -match "\`$Action = 'Install'" -and [string]$lgApp.deploy.detection.script -match "\`$Locale = 'fr-CH'" -and $lgRow.languagePreset -eq 'fr-CH' -and -not $lgRow.starterUpdate) 'Windows language and region: added with the choice made, in Install.ps1 and the detection script; its scripts are this version''s' (@($lg, $lgRow) | ConvertTo-Json -Compress -Depth 4)
    $lgBad = Invoke-Api '/api/starter-language' @{ name = $lgName; preset = "x'; calc" }
    $lgSet = Invoke-Api '/api/starter-language' @{ name = $lgName; preset = 'de-CH' }
    $lgRow2 = & $row $lgName
    Check (-not $lgBad.ok -and $lgSet.ok -and (& $lgRead) -match "\`$Locale = 'de-CH'" -and (& $lgRead) -match "\`$GeoId = 223" -and $lgRow2.languagePreset -eq 'de-CH' -and -not $lgRow2.starterUpdate -and -not (Invoke-Api '/api/starter-language' @{ name = 'No such app'; preset = 'de-CH' }).ok) 'Windows language and region: another choice writes its scripts again; only a choice of the list, only for that app' (@($lgBad, $lgSet) | ConvertTo-Json -Compress)
    # 2.80.17: another language app for other PCs - named after its language, its own key in the scripts (the first has
    # none), its scripts this version's; not a second one for a language one already has, nor a choice off the list.
    $la2 = Invoke-Api '/api/language-add' @{ preset = 'fr-CH' }
    $la2Files = if ($la2.ok) { Invoke-Api '/api/package-files' @{ name = $la2.name } }
    $la2Txt = if ($la2Files -and $la2Files.folder) { Get-Content -LiteralPath (Join-Path $la2Files.folder 'Install.ps1') -Raw } else { '' }
    $la2Row = if ($la2.ok) { & $row $la2.name }
    $la2Same = Invoke-Api '/api/language-add' @{ preset = 'de-CH' }
    $la2Again = Invoke-Api '/api/language-add' @{ preset = 'fr-CH' }
    $la2Bad = Invoke-Api '/api/language-add' @{ preset = "x'; calc" }
    Check ($la2.ok -and $la2.name -like 'Windows language and region - *' -and @($la2.others) -contains $lgName -and $la2Txt -match "\`$Locale = 'fr-CH'" -and $la2Txt -match "\`$LanguageKey = 'fr-CH'" -and (& $lgRead) -notmatch 'LanguageKey =' -and $la2Row.languageApp -and $la2Row.languagePreset -eq 'fr-CH' -and -not $la2Row.starterUpdate -and -not $la2Same.ok -and -not $la2Again.ok -and -not $la2Bad.ok) 'Another language app (2.80.17): named after its language, its own key, current scripts; not twice for one language' "$($la2.error) | others=$(@($la2.others) -join ',') key=$($la2Txt -match "LanguageKey = 'fr-CH'") first=$((& $lgRead) -notmatch 'LanguageKey =') app=$($la2Row.languageApp) preset=$($la2Row.languagePreset) upd=$($la2Row.starterUpdate) same=$($la2Same.ok) again=$($la2Again.ok) bad=$($la2Bad.ok)"
    # Kept in the catalog (read back from its file): its scripts written again still carry its key.
    $la2Upd = if ($la2.ok) { Invoke-Api '/api/starter-update' @{ name = $la2.name } }
    $la2Txt2 = if ($la2Files -and $la2Files.folder) { Get-Content -LiteralPath (Join-Path $la2Files.folder 'Install.ps1') -Raw } else { '' }
    Check ($la2Upd.ok -and $la2Txt2 -match "\`$LanguageKey = 'fr-CH'" -and $la2Txt2 -match "\`$Locale = 'fr-CH'") 'Another language app (2.80.17): its key is kept in the catalog - Update scripts writes them again with it' "$($la2Upd.error)"
    if ($la2.ok) { [void](Invoke-Api '/api/app-remove' @{ name = $la2.name }) }
    if ($lgName) { [void](Invoke-Api '/api/app-remove' @{ name = $lgName }) }
    # 2.80.27: Remove from devices - a script app that runs the program's uninstaller; found once Windows no longer lists it.
    $rmApp = Invoke-Api '/api/software-remove' @{ name = 'ZZ Leftover Tool' }
    $rmGet = if ($rmApp.ok) { (Invoke-Api '/api/app-get' @{ name = $rmApp.name }).app }
    Check ($rmApp.ok -and $rmApp.name -eq 'Remove ZZ Leftover Tool' -and [string]$rmGet.deploy.detection.script -match "Write-Output 'Removed'" -and -not (Invoke-Api '/api/software-remove' @{ name = '' }).ok) 'remove from devices (2.80.27): a script app named after the program, found once it is gone' "$($rmApp | ConvertTo-Json -Compress)"
    # 2.80.87 (security): a removal app with the script from before - Home says so, one request puts today's in, the old one to Backups.
    if ($rmApp.ok) {
        $rmFile = Join-Path (Invoke-Api '/api/package-files' @{ name = $rmApp.name }).folder 'Install.ps1'; $rmToday = [System.IO.File]::ReadAllText($rmFile)
        [System.IO.File]::WriteAllText($rmFile, "# Uninstalls every entry Windows lists for the program, silently. Written by Intune App Catalog.`r`n$([regex]::Match($rmToday, '(?m)^\$pattern = .*?(?=\r?$)').Value)`r`n`$keys = 'Registry::HKEY_USERS\S-1-*\Software'`r`nexit 0")
        $rmHome = { @((Invoke-Api '/api/attention' @{ part = 'local' }).items | Where-Object { $_.go -eq 'do:removalscripts' }) | Select-Object -First 1 }
        $rmSaid = & $rmHome; $rmUp = Invoke-Api '/api/removal-update' @{}; $rmAfter = & $rmHome
        Check ($rmSaid -and $rmSaid.level -eq 'err' -and @($rmSaid.names) -contains $rmApp.name -and $rmUp.ok -and @($rmUp.apps.name) -contains $rmApp.name -and -not $rmAfter -and [System.IO.File]::ReadAllText($rmFile) -ceq $rmToday -and @(Get-ChildItem -LiteralPath $rmUp.backup -Recurse -Filter 'Install.ps1').Count -eq 1) 'removal apps (2.80.87): the unsafe script from before is said on Home and replaced, the old one kept' "$($rmUp | ConvertTo-Json -Depth 4 -Compress)"
    }
    # 2.80.28: the check before sending - a script app has no NVD product and no groups yet (a note, not a problem).
    $rmCheck = if ($rmApp.ok) { Invoke-Api '/api/app-check' @{ name = $rmApp.name } }
    Check ($rmCheck.ok -and $rmCheck.level -eq 'ok' -and -not $rmCheck.cves -and @($rmCheck.checked) -contains 'detection' -and @($rmCheck.checked) -notcontains 'silent install' -and @($rmCheck.items | Where-Object { $_.level -eq 'info' -and $_.text -match 'No group' }).Count -eq 1 -and -not (Invoke-Api '/api/app-check' @{ name = 'ZZ No Such App' }).ok -and -not (Invoke-Api '/api/app-cve-now' @{ name = $rmApp.name }).ok) 'check before sending (2.80.28): a script app - detection, restart, dependencies looked at; no NVD product; no groups said as a note' ($rmCheck | ConvertTo-Json -Depth 5 -Compress)
    # 2.80.32: Devices > Software - a program linked by hand to the catalog app it is, moved to another, refused for an app
    # that isn't there, and unlinked; kept in the app's file (inventoryNames), its detection left as it was.
    if ($rmApp.ok) {
        $lkDir = (Invoke-Api '/api/catalog').path
        $lkRead = { param($n) $f = Get-ChildItem -LiteralPath $lkDir -Filter '*.json' -File | Where-Object { (Get-Content -LiteralPath $_.FullName -Raw) -match [regex]::Escape("`"appName`": `"$n`"") } | Select-Object -First 1; if ($f) { Get-Content -LiteralPath $f.FullName -Raw | ConvertFrom-Json } }
        $lkDet = [string](& $lkRead $rmApp.name).metadata.detectionRule.Script_Content
        $lk1 = Invoke-Api '/api/software-link' @{ name = 'ZZ Leftover Tool Client 2'; app = $rmApp.name }
        $lkIn = @((& $lkRead $rmApp.name).inventoryNames | Where-Object { $_ })
        $lkBad = Invoke-Api '/api/software-link' @{ name = 'ZZ Leftover Tool Client 2'; app = 'ZZ No Such App' }
        $lkOff = Invoke-Api '/api/software-link' @{ name = 'ZZ Leftover Tool Client 2'; app = '' }
        $lkOut = @((& $lkRead $rmApp.name).inventoryNames | Where-Object { $_ })
        Check ($lk1.ok -and ($lkIn -join ',') -eq 'ZZ Leftover Tool Client 2' -and -not $lkBad.ok -and $lkOff.ok -and -not $lkOut.Count -and [string](& $lkRead $rmApp.name).metadata.detectionRule.Script_Content -eq $lkDet -and -not (Invoke-Api '/api/software-link' @{ name = ''; app = $rmApp.name }).ok) 'software link (2.80.32): linked by hand, kept in the app''s file, refused for an app not there, unlinked - its detection unchanged' "$($lk1 | ConvertTo-Json -Compress) $($lkIn -join ',') $($lkOut -join ',')"
    }
    if ($rmApp.ok) { [void](Invoke-Api '/api/app-remove' @{ name = $rmApp.name }) }
    # 2.60.0: Windows desktop wallpaper - its own app; added after desktop defaults, the wallpaper in that one's folder comes along.
    $ddAdd = Invoke-Api '/api/add-winget' @{ items = @(@{ id = 'IntuneAppCatalog.Setup.DesktopDefaults' }) }
    $ddName = @($ddAdd.added)[0]
    $ddFiles = if ($ddName) { Invoke-Api '/api/package-files' @{ name = $ddName } }
    if ($ddFiles -and $ddFiles.folder) { [IO.File]::WriteAllBytes((Join-Path $ddFiles.folder 'wallpaper.jpg'), [byte[]](255, 216, 255, 224)) }
    $wpAdd = Invoke-Api '/api/add-winget' @{ items = @(@{ id = 'IntuneAppCatalog.Setup.Wallpaper' }) }
    $wpName = @($wpAdd.added)[0]
    $wpFiles = if ($wpName) { Invoke-Api '/api/package-files' @{ name = $wpName } }
    $wpInstall = if ($wpFiles -and $wpFiles.folder) { Get-Content -LiteralPath (Join-Path $wpFiles.folder 'Install.ps1') -Raw } else { '' }
    $ddInstall = if ($ddFiles -and $ddFiles.folder) { Get-Content -LiteralPath (Join-Path $ddFiles.folder 'Install.ps1') -Raw } else { '' }
    Check ($ddName -eq 'Windows desktop defaults' -and $wpName -eq 'Windows desktop wallpaper' -and (Test-Path -LiteralPath (Join-Path $wpFiles.folder 'wallpaper.jpg')) -and $wpInstall -match 'LockScreenImagePath' -and $wpInstall -match 'Invoke-SetupOnHive' -and $ddInstall -notmatch 'LockScreenImagePath' -and $ddInstall -match 'TaskbarAl') 'Windows desktop wallpaper (2.60.0): its own app with the shared part; the wallpaper in desktop defaults'' folder is copied to it' (@($ddName, $wpName, $wpAdd.error) -join ' | ')
    # 2.80.47: a set-up app runs once per PC and round - the list says its round; Apply again on all PCs is the next one,
    # in Install.ps1 and its detection script alike (the old ones to Backups); Update scripts keeps it; a clean-up app has none.
    $rr = { param($n) @((Invoke-Api '/api/catalog').apps | Where-Object { $_.name -eq $n }) | Select-Object -First 1 }
    $rrBefore = if ($wpName) { (& $rr $wpName).rolloutRound } else { $null }
    $rrGo = if ($wpName) { Invoke-Api '/api/setup-reapply' @{ name = $wpName } }
    $rrInst = if ($wpFiles -and $wpFiles.folder) { Get-Content -LiteralPath (Join-Path $wpFiles.folder 'Install.ps1') -Raw } else { '' }
    $rrDet = if ($wpName) { [string](Invoke-Api '/api/app-get' @{ name = $wpName }).app.deploy.detection.script } else { '' }
    $rrRow = if ($wpName) { & $rr $wpName }; $rrAfter = if ($rrRow) { $rrRow.rolloutRound } else { $null }
    $rrUni = if ($wpFiles -and $wpFiles.folder -and (Test-Path -LiteralPath (Join-Path $wpFiles.folder 'Uninstall.ps1'))) { Get-Content -LiteralPath (Join-Path $wpFiles.folder 'Uninstall.ps1') -Raw } else { '' }
    $rrUpd = if ($wpName) { Invoke-Api '/api/starter-update' @{ name = $wpName } }
    $rrKept = if ($wpName) { (& $rr $wpName).rolloutRound } else { $null }
    $rrClean = if ($clName) { Invoke-Api '/api/setup-reapply' @{ name = $clName } }
    Check ($rrBefore -eq 1 -and $rrGo.ok -and $rrGo.round -eq 2 -and (Test-Path -LiteralPath (Join-Path $rrGo.backup 'Install.ps1')) -and $rrInst -match '(?m)^\$RolloutRound = 2\r?$' -and $rrAfter -eq 2 -and -not $rrRow.starterUpdate -and (-not $rrUni -or $rrUni -notmatch '(?m)^\$RolloutRound = 1\r?$') -and $rrUpd.ok -and $rrKept -eq 2 -and $rrClean -and -not $rrClean.ok) 'set-up apps (2.80.47): Apply again on all PCs raises the rollout round in both scripts (backed up); Update scripts keeps it; a clean-up app has none' (@{ before = $rrBefore; go = $rrGo; after = $rrAfter; kept = $rrKept; clean = $rrClean; det = $rrDet.Length } | ConvertTo-Json -Compress -Depth 3)
    foreach ($n in @($ddName, $wpName)) { if ($n) { [void](Invoke-Api '/api/app-remove' @{ name = $n }) } }
    # 2.51.1: Update them (Home) reaches its own route - it said "No Winget ID" (the editor's winget-commands answered).
    $wcu = Invoke-Api '/api/winget-commands-update' @{ preview = $true }
    Check ($wcu.ok -and $null -ne $wcu.apps) 'winget commands brought up to date: the preview answers with the apps' ($wcu | ConvertTo-Json -Compress -Depth 3)
    $o365Again = Invoke-Api '/api/add-winget' @{ items = @(@{ id = 'Microsoft.365Apps.Intune' }) }
    Check (@($o365Again.added).Count -eq 0 -and @($o365Again.skipped) -match 'already in the catalog') 'Microsoft 365 Apps: a second one is refused' ($o365Again | ConvertTo-Json -Compress)
    if ($o365Name) {
        $o365Edit = $o365App; $o365Edit | Add-Member -NotePropertyName office -NotePropertyValue @{ channel = 'current'; architecture = 'x86'; locales = @('de-de'); excluded = @('teams'); products = @('visio'); sharedActivation = $true; removeOlder = $false } -Force
        $o365Save = Invoke-Api '/api/app-save' @{ originalName = $o365Name; version = (Invoke-Api '/api/app-get' @{ name = $o365Name }).version; app = $o365Edit }
        $o365After = (Invoke-Api '/api/app-get' @{ name = $o365Name }).app
        Check ($o365Save.ok -and $o365After.office.channel -eq 'current' -and $o365After.office.architecture -eq 'x86' -and (@($o365After.office.excluded) -join ',') -eq 'teams' -and (@($o365After.office.products) -join ',') -eq 'visio' -and $o365After.office.sharedActivation -and -not $o365After.office.removeOlder) 'Microsoft 365 Apps: its settings saved from the editor and read back' (@($o365Save, $o365After.office) | ConvertTo-Json -Compress -Depth 4)
        $o365Row = @((Invoke-Api '/api/catalog').apps | Where-Object { $_.name -eq $o365Name })[0]
        Check ($o365Row.office -and $o365Row.officeText -like 'Current Channel, 32-bit, de-de*without Teams; with Visio' -and -not $o365Row.msHint) 'Microsoft 365 Apps: the list says its settings in one line' ($o365Row | ConvertTo-Json -Compress -Depth 4)
        $o365Dup = Invoke-Api '/api/app-duplicate' @{ name = $o365Name; newName = "$o365Name copy" }
        Check (-not $o365Dup.ok -and $o365Dup.error -like '*one per catalog*') 'Microsoft 365 Apps: not duplicated (one per catalog)' ($o365Dup | ConvertTo-Json -Compress)
        $stO = Invoke-Api '/api/package-list' @{ starter = $true }
        Check (@($stO.items | Where-Object { $_.id -eq 'Microsoft.365Apps.Intune' -and $_.inCatalog -eq $o365Name }).Count -eq 1) 'recommended apps: Microsoft 365 Apps shown as already in the catalog' ''
        $o365Off = $o365After; $o365Off | Add-Member -NotePropertyName office -NotePropertyValue $false -Force
        $o365OffSave = Invoke-Api '/api/app-save' @{ originalName = $o365Name; version = (Invoke-Api '/api/app-get' @{ name = $o365Name }).version; app = $o365Off }
        Check ($o365OffSave.ok -and -not (Invoke-Api '/api/app-get' @{ name = $o365Name }).app.office) 'Microsoft 365 Apps: choosing another source takes its settings away' ($o365OffSave | ConvertTo-Json -Compress)
        [void](Invoke-Api '/api/app-remove' @{ name = $o365Name })
    }
    # 2.38.24: Add apps > Microsoft 365 - its name, settings and groups; a second one refused; every app left out refused.
    $aoAll = Invoke-Api '/api/add-office' @{ name = 'ZZ Office'; office = @{ excluded = @('access', 'bing', 'excel', 'groove', 'infoPath', 'lync', 'oneDrive', 'oneNote', 'outlook', 'powerPoint', 'publisher', 'sharePointDesigner', 'teams', 'visio', 'word') } }
    Check (-not $aoAll.ok -and $aoAll.error -like '*at least one*') 'Add apps > Microsoft 365: every app left out is refused' ($aoAll | ConvertTo-Json -Compress)
    $ao = Invoke-Api '/api/add-office' @{ name = 'ZZ Office'; office = @{ channel = 'current'; architecture = 'x64'; locales = @('de-ch'); excluded = @(); sharedActivation = $true; removeOlder = $true }; requiredFor = @('SG-ZZ-Office') }
    $aoApp = if ($ao.ok) { (Invoke-Api '/api/app-get' @{ name = $ao.name }).app }
    Check ($ao.ok -and $ao.name -eq 'ZZ Office' -and $aoApp.office.channel -eq 'current' -and @($aoApp.office.excluded).Count -eq 0 -and $aoApp.office.sharedActivation -and (@($aoApp.requiredFor) -join ',') -eq 'SG-ZZ-Office') 'Add apps > Microsoft 365: added with its name, settings (none left out) and groups' (@($ao, $aoApp.office) | ConvertTo-Json -Compress -Depth 4)
    $ao2 = Invoke-Api '/api/add-office' @{ name = 'ZZ Office 2'; office = @{ channel = 'current' } }
    Check (-not $ao2.ok -and $ao2.error -like '*one per catalog*') 'Add apps > Microsoft 365: a second one is refused' ($ao2 | ConvertTo-Json -Compress)
    if ($ao.ok) { [void](Invoke-Api '/api/app-remove' @{ name = $ao.name }) }
    # Duplicate app: a copy with the same groups and settings, under a new name.
    $dupBad = Invoke-Api '/api/app-duplicate' @{ name = "$testName renamed"; newName = "$testName renamed" }
    Check (-not $dupBad.ok) 'duplicate: the same name is refused' ($dupBad | ConvertTo-Json -Compress)
    $dupTwin = Invoke-Api '/api/app-duplicate' @{ name = "$testName renamed"; newName = ("$testName renamed" -replace ' ', '-') }
    Check (-not $dupTwin.ok -and $dupTwin.error -like '*packages folder*') 'duplicate: a name that would share the original''s file and packages folder is refused' ($dupTwin | ConvertTo-Json -Compress)
    $sbApp = (Invoke-Api '/api/app-get' @{ name = "$testName renamed" }).app
    $dup = Invoke-Api '/api/app-duplicate' @{ name = "$testName renamed"; newName = "$testName copy" }
    $dupApp = (Invoke-Api '/api/app-get' @{ name = "$testName copy" }).app
    Check ($dup.ok -and $dupApp -and -not $dupApp.appId -and $dupApp.deploy.detection.type -eq $sbApp.deploy.detection.type -and @($dupApp.requiredFor).Count -eq @($sbApp.requiredFor).Count) 'duplicate: a copy with the settings and groups, no App ID' (@($dup, $dupApp) | ConvertTo-Json -Compress -Depth 4)
    [void](Invoke-Api '/api/app-remove' @{ name = "$testName copy" })
    # Default assignment profile for new apps.
    [void](Invoke-Api '/api/prefs-save' @{ profiles = @(@{ name = 'Standard'; required = @('SG-ZZ-All'); available = @(); exclude = @('SG-ZZ-Kiosk') }) })
    $dpBad = Invoke-Api '/api/prefs-save' @{ defaultProfile = 'Nope' }
    Check (-not $dpBad.ok) 'default profile: one that does not exist is refused' ($dpBad | ConvertTo-Json -Compress)
    $dpOk = Invoke-Api '/api/prefs-save' @{ defaultProfile = 'Standard' }
    Check ($dpOk.ok -and (Invoke-Api '/api/prefs').defaultProfile -eq 'Standard') 'default profile: saved and given back to the page' ($dpOk | ConvertTo-Json -Compress)
    [void](Invoke-Api '/api/prefs-save' @{ profiles = @() })
    Check ((Invoke-Api '/api/prefs').defaultProfile -eq '') 'default profile: cleared when its profile is deleted'
    Check (-not (Invoke-Api '/api/icon-find' @{ name = 'No Such App' }).ok) 'icon: an app not in the catalog is refused'

    $muOff = Invoke-Api '/api/managed-updates' @{ names = @("$testName renamed"); on = $false }
    Check ($muOff.ok -and -not (Invoke-Api '/api/app-get' @{ name = "$testName renamed" }).app.managedUpdates) 'managed updates: turned off again'

    $removed = Invoke-Api '/api/app-remove' @{ name = "$testName renamed" }
    Check ($removed.ok -and @((Invoke-Api '/api/catalog').apps.name) -notcontains "$testName renamed") 'editor: remove takes it out of the catalog'

    # 2.80.79: Home's most urgent - programs with serious known vulnerabilities on devices, from the Software list kept on disk.
    $lgF = @((Invoke-Api '/api/prefs').folders | Where-Object { $_.key -eq 'Logs' })[0]
    $swKept = Join-Path $(if ($lgF.chosen) { $lgF.chosen } else { $lgF.default }) 'software-list.json'
    [void](New-Item -ItemType Directory -Path (Split-Path $swKept) -Force)
    [System.IO.File]::WriteAllText($swKept, (@{ ok = $true; items = @(@{ name = 'ZZ Browser'; app = ''; cve = @{ max = 10.0; devices = 29 } }, @{ name = 'ZZ Remote'; app = 'ZZ Remote'; cve = @{ max = 9.8; devices = 6 } }, @{ name = 'ZZ Low'; app = ''; cve = @{ max = 5.0; devices = 40 } }) } | ConvertTo-Json -Depth 6))
    $hu = Invoke-Api '/api/attention' @{ part = 'local' }
    $huItem = @($hu.items | Where-Object { $_.go -eq 'software:vuln' }) | Select-Object -First 1
    Check ($huItem -and $huItem.title -match '^2 programs' -and $huItem.text -match '^ZZ Browser \(CVSS 10, 29 devices, not in the catalog\), ZZ Remote \(CVSS 9\.8, 6 devices\)' -and $huItem.text -notmatch 'ZZ Low') 'Home (2.80.79): the most urgent updates - serious vulnerabilities on devices, worst first; a low one not' ($hu | ConvertTo-Json -Compress -Depth 4)
    Remove-Item -LiteralPath $swKept -Force -ErrorAction SilentlyContinue
    # The server version has no Quit (the container runs until it is stopped).
    $q = Invoke-Api '/api/quit'
    Check (-not $q.ok -and -not $proc.HasExited) 'Quit is refused - the server runs until it is stopped'
    Stop-IcaTestServer $proc
}
finally {
    if (-not $proc.HasExited) { try { $proc.Kill() } catch { } }
    if ($null -ne $settingsBackup) { Set-Content -LiteralPath $settingsPath -Value $settingsBackup -Encoding UTF8 } else { Remove-Item -LiteralPath $settingsPath -Force -ErrorAction SilentlyContinue }
    Remove-Item -LiteralPath $outFile -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $ownTemp -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host ""
if ($failures.Count -eq 0) { Write-Host "PASSED: $passed check(s)." -ForegroundColor Green; exit 0 }
Write-Host "FAILED: $($failures.Count) of $($passed + $failures.Count)." -ForegroundColor Red
exit 1
