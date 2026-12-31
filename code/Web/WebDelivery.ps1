# Intune App Catalog - web interface: how a Winget app reaches the devices (2.58.0), and syncing the devices of a release.
#
# Delivery: "winget" (as before - the device runs winget, which downloads the installer from the vendor) or "package"
# (the installer winget's manifest names, downloaded here, checked against the manifest's SHA256 and put into the app's
# own Intune package; the device installs from there). Only apps with managed updates: a package holds one version.
# The catalog keeps the app's winget commands either way - only what is sent differs - so it goes back and forth with
# one setting. What Intune has now is the app's deliverySent ('package' or empty); a pilot release keeps its own.

function Global:Get-WebWingetManifest {
    <#
      The installer manifest of -WingetId at -Version from winget's community repository (the file winget itself reads),
      parsed (ConvertFrom-SimpleYaml). Kept in memory for an hour. Tests: from the folder in
      INTUNE_CATALOG_TEST_MANIFESTS (test mode without one: not found). @{ ok; manifest; error }.
    #>
    param([string]$WingetId, [string]$Version)
    $paths = Get-WingetManifestUrlPath -WingetId $WingetId -Version $Version
    if (-not $paths) { return @{ ok = $false; error = "'$WingetId' $Version isn't an ID and version a manifest can be looked up for." } }
    if (-not $Global:App.WingetManifestCache) { $Global:App.WingetManifestCache = [hashtable]::Synchronized(@{}) }
    $key = "$WingetId|$Version".ToLowerInvariant()
    $hit = $Global:App.WingetManifestCache[$key]
    if ($hit -and ((Get-Date) - $hit.At).TotalMinutes -lt 60) { return $hit.Value }
    $text = ''; $err = ''
    foreach ($p in @($paths.installer, $paths.singleton)) {
        try {
            # Tests: manifests from a folder (INTUNE_CATALOG_TEST_MANIFESTS) - never the network; test mode without one finds none.
            $dir = [string]$env:INTUNE_CATALOG_TEST_MANIFESTS
            if ($dir -or $Global:App.TestGraph) {
                $f = if ($dir) { Join-Path $dir ($p -replace '/', [System.IO.Path]::DirectorySeparatorChar) } else { '' }
                if ($f -and (Test-Path -LiteralPath $f)) { $text = Get-Content -LiteralPath $f -Raw -Encoding UTF8; break }
                $err = 'not in the test manifests'; continue
            }
            $bytes = Invoke-WebHttpsGet -Uri "https://raw.githubusercontent.com/microsoft/winget-pkgs/master/$p" -MaxBytes 2MB -TimeoutSec 30
            $text = [System.Text.Encoding]::UTF8.GetString($bytes); break
        }
        catch { $err = "$($_.Exception.Message)" }
    }
    $value = if ($text) {
        try { @{ ok = $true; manifest = (ConvertFrom-SimpleYaml $text) } } catch { @{ ok = $false; error = "winget's manifest for $WingetId $Version couldn't be read: $($_.Exception.Message)" } }
    }
    else { @{ ok = $false; error = "winget's manifest for $WingetId $Version wasn't found in its repository$(if ($err -and $err -notmatch '^404') { " ($err)" })." } }
    # A failure is asked again next time (the network); a manifest for an hour.
    if ($value.ok) { $Global:App.WingetManifestCache[$key] = @{ At = (Get-Date); Value = $value } }
    return $value
}

function Global:Get-WebDeliveryCheck {
    <#
      Whether -App can be sent as a package at -Version (its pinned one when none given) - and if not, why.
      @{ ok; can; reason; delivery (Get-WingetPackageDelivery's, without the script) }.
    #>
    param($App, [string]$Version)
    if (-not $App.wingetId -or (Test-StoreProductId ([string]$App.wingetId))) { return @{ ok = $true; can = $false; reason = 'Only for Winget apps - an own package or a Store app is sent as it is.' } }
    if (-not $App.managedUpdates) { return @{ ok = $true; can = $false; reason = 'Only with managed updates: a package holds one version, a pinned one.' } }
    $v = if ($Version) { $Version } else { [string]$(if ($App.metadata) { $App.metadata.appVersion }) }
    if (-not (Test-ReleaseVersionText $v)) { return @{ ok = $true; can = $false; reason = 'It has no pinned version yet (Pin newest in its side panel).' } }
    $mf = Get-WebWingetManifest -WingetId ([string]$App.wingetId) -Version $v
    if (-not $mf.ok) { return @{ ok = $true; can = $false; reason = [string]$mf.error } }
    $inst = Select-WingetManifestInstaller -Manifest $mf.manifest -Architecture (Get-WebAppDeliveryArchitecture $App)
    # Its dependencies in Intune install first (2.75.1): what they bring isn't needed from winget.
    $deps = @(@($(if ($App.metadata) { $App.metadata.dependencies })) | ForEach-Object { if ($_ -is [string]) { $_ } elseif ($_.name) { [string]$_.name } elseif ($_.appName) { [string]$_.appName } } | Where-Object { $_ })
    $covered = @(if ($deps.Count) { @((Read-WebCatalogRecords).Apps | Where-Object { $deps -contains $_.appName -and $_.wingetId } | ForEach-Object { [string]$_.wingetId }) })
    $d = Get-WingetPackageDelivery -Installer $inst -WingetId ([string]$App.wingetId) -Version $v -Covered $covered
    return @{ ok = $true; can = [bool]$d.ok; reason = [string]$d.reason; version = $v; delivery = $d }
}

function Global:Get-WebDeliveryPackagePath {
    # Where -App's package for -Version is built: <Shared package folder>\winget-packages\<app>-<version>.intunewin (and its .json).
    param($App, [string]$Version)
    $dir = Join-Path (Get-AppFolder -Kind Shared -Create) 'winget-packages'
    $base = (Get-SafeFileNameForApp -Name ([string]$App.appName)) + '-' + ($Version -replace '[^A-Za-z0-9._+-]', '_')
    return @{ Dir = $dir; Package = (Join-Path $dir "$base.intunewin"); Record = (Join-Path $dir "$base.json"); Stage = (Join-Path $dir "$base.stage") }
}

function Global:Get-WebDeliveryPackage {
    <#
      -App's package for -Version: built (and still the installer winget's manifest names today - a vendor that
      replaced it gets a new build), or what keeps it from being one. @{ ok; built; path; delivery; error }.
    #>
    param($App, [string]$Version)
    $chk = Get-WebDeliveryCheck -App $App -Version $Version
    if (-not $chk.can) { return @{ ok = $false; error = "It can't be sent as a package: $($chk.reason)" } }
    $p = Get-WebDeliveryPackagePath -App $App -Version $Version
    $built = $false
    # The script it would get today: switches or success codes changed for the same version (or a fixed script) build it again.
    $scriptHash = Get-WebTextSha256 (Get-WingetPackageScript $chk.delivery)
    if ((Test-Path -LiteralPath $p.Package) -and (Test-Path -LiteralPath $p.Record)) {
        try { $rec = Get-Content -LiteralPath $p.Record -Raw -Encoding UTF8 | ConvertFrom-Json; $built = [string]$rec.sha256 -eq [string]$chk.delivery.sha256 -and [string]$rec.url -eq [string]$chk.delivery.url -and [string]$rec.scriptHash -eq $scriptHash } catch { $built = $false }
    }
    return @{ ok = $true; built = $built; path = $p.Package; paths = $p; delivery = $chk.delivery }
}

function Global:Get-WebTextSha256 {
    # The SHA256 of a text (UTF-8), as hex.
    param([string]$Text)
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try { return (($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($Text)) | ForEach-Object { $_.ToString('x2') }) -join '') } finally { $sha.Dispose() }
}

function Global:Get-WebDownloadHelpers {
    # 2.80.87: the functions of the server's checked download (Invoke-WebHttpsGet -PublicOnly), as text for a step.
    return (@('Test-WebPublicIPv4Inside', 'Test-WebPublicHost', 'Get-WebPublicHttpHandler', 'Invoke-WebHttpsGet' | ForEach-Object { "function Global:$_ {$((Get-Item -LiteralPath "function:$_").Definition)}" }) -join "`n")
}

function Global:Start-WebDeliveryBuild {
    <#
      The package of -App at -Version, built in a step (WingetPackage.ps1): the installer downloaded, checked against
      the manifest's SHA256 and its file type, Install-WingetPackage.ps1 beside it, packed. -Then: what to start once it
      is built (@{ kind = 'release'|'deploy'; data }) - the page follows on to it (after.nextJob).
    #>
    param($App, [string]$Version, [hashtable]$Then)
    # One build of an app at a time: a second would clear the first one's folder while it downloads.
    foreach ($j in @($Global:App.WebJobs.Values)) {
        if ($j.After -and [string]$j.After.Kind -eq 'wingetpkg' -and [string]$j.After.AppName -eq [string]$App.appName) { return @{ ok = $false; error = "$($App.appName) is being packed already - wait for it to finish." } }
    }
    $pk = Get-WebDeliveryPackage -App $App -Version $Version
    if (-not $pk.ok) { return @{ ok = $false; error = $pk.error } }
    $d = $pk.delivery
    $resultPath = Join-Path $env:TEMP (".intunepkg_wingetpkg_result_" + [guid]::NewGuid().ToString('N') + ".json")
    $config = [ordered]@{ AppName = [string]$App.appName; WingetId = [string]$App.wingetId; Version = $Version; Url = [string]$d.url; Sha256 = [string]$d.sha256; FileName = [string]$d.file
        Script = (Get-WingetPackageScript $d); ScriptHash = (Get-WebTextSha256 (Get-WingetPackageScript $d)); Stage = $pk.paths.Stage; Package = $pk.paths.Package; Record = $pk.paths.Record; OutputResultPath = $resultPath
        Download = (Get-WebDownloadHelpers) }
    $started = Start-WebStepJob -ScriptContent $Global:App.EmbeddedWingetPackageScript -Name 'wingetpackage' -ConfigJson ($config | ConvertTo-Json -Depth 4) -ResultPath $resultPath -Kind "Package $($App.appName) $Version" `
        -After @{ Kind = 'wingetpkg'; AppName = [string]$App.appName; Version = $Version; Then = $Then }
    if ($started.ok) { Write-Log "[INFO] Packing $($App.appName) ${Version}: the installer from winget's manifest ($($d.file)), checked against its SHA256..." }
    return $started
}

function Global:Complete-WebDeliveryBuild {
    # After the package was built: what was asked for next (the release, the send) is started - its job is followed on.
    param([hashtable]$After)
    Write-Log "[OK] $($After.AppName) $($After.Version) is packed (the installer winget's manifest names, SHA256 checked)."
    $then = $After.Then
    if (-not $then -or -not $then.kind) { return @{ ok = $true } }
    $next = switch ([string]$then.kind) { 'release' { Start-WebRelease $then.data } 'deploy' { Start-WebDeploy $then.data } default { @{ ok = $false; error = "Nothing known to do after packing ($($then.kind))." } } }
    if ($next.ok -and $next.job) { return @{ ok = $true; nextJob = [string]$next.job } }
    Write-Log "[WARN] $($After.AppName) is packed, but the next step couldn't start: $($next.error)"
    return @{ ok = $false; error = [string]$next.error }
}

function Global:Set-WebAppDelivery {
    <#
      /api/app-delivery: an app's delivery - 'winget' or 'package' (checked first: refused with the reason when its
      installer can't go into a package). Nothing is sent here: the next Send to Intune puts it in Intune (the same
      version's package, under the app as it is), or the next release. @{ ok; delivery; note }.
    #>
    param($Data)
    $name = [string]$Data.name
    $want = if ([string]$Data.delivery -eq 'package') { 'package' } else { 'winget' }
    $a = (Read-WebCatalogRecords).Apps | Where-Object { $_.appName -eq $name } | Select-Object -First 1
    if (-not $a) { return @{ ok = $false; error = "No app called '$name' in the catalog." } }
    if ($want -eq 'package') {
        $chk = Get-WebDeliveryCheck -App $a
        if (-not $chk.can) { return @{ ok = $false; error = "$name stays with winget: $($chk.reason)" } }
    }
    [void](Update-WebCatalogApp -Name $name -Change { param($app) Set-WebAppField -App $app -Name 'delivery' -Value $(if ($want -eq 'package') { 'package' } else { '' }) }.GetNewClosure())
    Add-WebHistoryEntry -App $name -Kind 'catalog' -Text $(if ($want -eq 'package') { 'Delivery: as a package (the installer from winget''s manifest, in its Intune package)' } else { 'Delivery: winget on the device' })
    $sent = if ([string]$a.deliverySent -eq 'package') { 'package' } else { 'winget' }
    $note = if (-not $a.appId) { 'It goes to Intune that way when it is sent.' }
        elseif ($sent -eq $want) { 'Intune has it that way already.' }
        elseif (Get-WebAppRelease $a) { 'A version is in pilot: the next release (or Send to Intune once it is promoted) puts it in Intune that way.' }
        else { 'Send to Intune puts it in Intune that way - the same version, under the app as it is (devices that have it keep it) - or the next release does.' }
    Write-Log "[OK] $name's delivery: $want. $note"
    # The file's new version (2.79.8): an editor open on the app takes it - its Save was refused as "changed since you opened it".
    return @{ ok = $true; delivery = $want; note = $note; version = (Get-WebAppFileVersion $name) }
}

function Global:Set-WebAppField {
    # A field of an app's record set - added when the record doesn't have it yet (read from an older file).
    param($App, [string]$Name, $Value)
    if ($App.PSObject.Properties[$Name]) { $App.$Name = $Value } else { $App | Add-Member -NotePropertyName $Name -NotePropertyValue $Value }
}

function Global:Get-WebSentInstallCommand {
    # Pure-ish: the install command Intune has for -App - its package script's when it was sent as a package, else the catalog's.
    param($App, [string]$CatalogCommand)
    if ([string]$App.deliverySent -eq 'package') { return (Get-WingetPackageInstallCommand) }
    return $CatalogCommand
}

function Global:Invoke-WebSyncReleaseDevices {
    <#
      Asks the devices of -Name's release ring (its pilot groups, or the ring it is in) to check in with Intune now -
      so a release shows how it goes in minutes, not hours. Devices in the groups, and the Windows devices of users in
      them; at most 200. Needs DeviceManagementManagedDevices.PrivilegedOperations.All. @{ ok; synced; failed; error }.
    #>
    param([string]$Name, [int]$Ring = -1)
    $a = (Read-WebCatalogRecords).Apps | Where-Object { $_.appName -eq $Name } | Select-Object -First 1
    if (-not $a) { return @{ ok = $false; error = "No app called '$Name' in the catalog." } }
    $rel = Get-WebAppRelease $a
    $r = if ($Ring -ge 0) { $Ring } elseif ($rel) { [int]$rel.ring } else { 0 }
    # Only the ring's own groups: the rings before it have the version already, and would take the 200 places first.
    $rings = @(Get-WebReleaseRings)
    $groups = @($(if ($r -ge 0 -and $r -lt $rings.Count) { @($rings[$r].Groups) }) | Where-Object { $_ })
    if (-not $groups.Count) { return @{ ok = $false; error = 'No pilot groups are set (Settings > Releases) - there are no pilot devices to sync.' } }
    $ids = Resolve-WebGroupIds -Names $groups
    if (-not $ids.ok) { return @{ ok = $false; error = [string]$ids.error } }
    # Kept by each name as it is written.
    $gids = @($groups | ForEach-Object { $ids.ids[([string]$_).Trim()] } | Where-Object { $_ })
    if (-not $gids.Count) { return @{ ok = $false; error = "The pilot groups ($($groups -join ', ')) weren't found in Entra ID." } }
    # The ring's devices read first, under the permissions reading needs (sweep 2.73.0: a read refused for lack of
    # Device or ManagedDevices read was said to be the sync permission missing) - then the sync alone needs the privileged one.
    $read = Invoke-WebGraph -Permission 'Group.Read.All and DeviceManagementManagedDevices.Read.All' -Action {
        param($Graph)
        $managed = New-Object System.Collections.Generic.HashSet[string]
        foreach ($g in $gids) {
            $uri = "https://graph.microsoft.com/v1.0/groups/$g/transitiveMembers?`$select=id,deviceId&`$top=999"
            while ($uri -and $managed.Count -lt 200) {
                $page = & $Graph $uri
                foreach ($m in @($page.value)) {
                    if ($managed.Count -ge 200) { break }
                    $type = [string]$m.'@odata.type'
                    if ($type -eq '#microsoft.graph.device' -and $m.deviceId) {
                        $f = [Uri]::EscapeDataString("azureADDeviceId eq '$($m.deviceId)'")
                        foreach ($d in @((& $Graph "https://graph.microsoft.com/v1.0/deviceManagement/managedDevices?`$filter=$f&`$select=id").value)) { [void]$managed.Add([string]$d.id) }
                    }
                    elseif ($type -eq '#microsoft.graph.user') {
                        foreach ($d in @((& $Graph "https://graph.microsoft.com/v1.0/users/$($m.id)/managedDevices?`$select=id,operatingSystem").value)) { if ([string]$d.operatingSystem -eq 'Windows') { [void]$managed.Add([string]$d.id) } }
                    }
                }
                $uri = [string]$page.'@odata.nextLink'
            }
        }
        @($managed)
    }.GetNewClosure()
    if (-not $read.ok) { return @{ ok = $false; error = "The ring's devices couldn't be read: $($read.error)" } }
    $list = @($read.value)
    $read = Invoke-WebGraph -Permission 'DeviceManagementManagedDevices.PrivilegedOperations.All' -Action {
        param($Graph)
        $ok = 0; $bad = 0
        # 20 at a time in one $batch request - the sync action has no body and answers 204.
        for ($i = 0; $i -lt $list.Count; $i += 20) {
            $chunk = @($list[$i..([Math]::Min($i + 20, $list.Count) - 1)])
            $k = 0
            $body = @{ requests = @($chunk | ForEach-Object { $k++; @{ id = "$k"; method = 'POST'; url = "/deviceManagement/managedDevices/$_/syncDevice" } }) }
            $res = & $Graph 'https://graph.microsoft.com/v1.0/$batch' 'POST' $body
            foreach ($x in @($res.responses)) { if ([int]$x.status -lt 300) { $ok++ } elseif ([int]$x.status -in 401, 403) { throw "403 Forbidden: the sync needs DeviceManagementManagedDevices.PrivilegedOperations.All" } else { $bad++ } }
        }
        @{ synced = $ok; failed = $bad }
    }.GetNewClosure()
    if (-not $read.ok) { return @{ ok = $false; error = "The devices couldn't be synced: $($read.error)" } }
    $watch = @{}; foreach ($d in $list) { $watch[[string]$d] = '' }
    if ($read.value.synced) { Add-WebDeviceWatch -Kind sync -Devices $watch -Label "$Name, ring $r" }
    Write-Log "[OK] ${Name}: asked $(Format-Count $read.value.synced 'device') of ring $r to check in with Intune now$(if ($read.value.failed) { " ($($read.value.failed) couldn't be asked)" })."
    return @{ ok = $true; synced = [int]$read.value.synced; failed = [int]$read.value.failed; groups = $groups }
}

function Global:Invoke-WebSyncFailedDevices {
    <#
      2.64.0: the devices where -Name's install failed with -Error (one row of its "Why installs fail"), asked to check in
      with Intune now - Intune tries the install again at the check-in (an error that passes: a download cut off, another
      install running, a restart pending). Read from the app's install report again here, not taken from the page; at most
      200. Needs DeviceManagementManagedDevices.PrivilegedOperations.All. @{ ok; synced; failed }.
    #>
    param($Data)
    $name = [string]$Data.name; $code = ([string]$Data.error).Trim()
    $a = (Read-WebCatalogRecords).Apps | Where-Object { $_.appName -eq $name } | Select-Object -First 1
    if (-not $a -or -not $a.appId) { return @{ ok = $false; error = "$name isn't in Intune (no App ID)." } }
    if (-not $code -or $code.Length -gt 20) { return @{ ok = $false; error = 'Which error?' } }
    $id = [string]$a.appId
    $rep = Invoke-WebGraph -Permission 'DeviceManagementApps.ReadWrite.All' -Action { param($Graph) Get-AppInstallStatusRows -AppId $id -Invoke $Graph }.GetNewClosure()
    if (-not $rep.ok) { return $rep }
    $norm = { param($c) ([string]$c).Trim().ToLowerInvariant() -replace '^0x', '' }
    $ids = @(@($rep.value.Rows) | Where-Object { [string]$_.DeviceId -and [string]$_.State -match 'fail|error' -and $(try { $i = Get-InstallErrorInfo $_.ErrorCode; $i -and (& $norm $i.hex) -eq (& $norm $code) } catch { $false }) } | ForEach-Object { [string]$_.DeviceId } | Where-Object { $_ -match '^[0-9a-fA-F-]{36}$' } | Select-Object -Unique -First 200)
    if (-not $ids.Count) { return @{ ok = $false; error = "No device of $name has failed with $code now (the report changed since) - nothing to sync." } }
    $sync = Invoke-WebGraph -Permission 'DeviceManagementManagedDevices.PrivilegedOperations.All' -Action {
        param($Graph)
        $ok = 0; $bad = 0
        for ($i = 0; $i -lt $ids.Count; $i += 20) {
            $chunk = @($ids[$i..([Math]::Min($i + 20, $ids.Count) - 1)]); $k = 0
            $body = @{ requests = @($chunk | ForEach-Object { $k++; @{ id = "$k"; method = 'POST'; url = "/deviceManagement/managedDevices/$_/syncDevice" } }) }
            $res = & $Graph 'https://graph.microsoft.com/v1.0/$batch' 'POST' $body
            foreach ($x in @($res.responses)) { if ([int]$x.status -lt 300) { $ok++ } elseif ([int]$x.status -in 401, 403) { throw "403 Forbidden: the sync needs DeviceManagementManagedDevices.PrivilegedOperations.All" } else { $bad++ } }
        }
        @{ synced = $ok; failed = $bad }
    }.GetNewClosure()
    if (-not $sync.ok) { return @{ ok = $false; error = "The devices couldn't be synced: $($sync.error)" } }
    $watch = @{}; foreach ($d in $ids) { $watch[[string]$d] = '' }
    if ($sync.value.synced) { Add-WebDeviceWatch -Kind sync -Devices $watch -Label "$name, failed with $code" }
    Write-Log "[OK] ${name}: asked $(Format-Count $sync.value.synced 'device') that failed with $code to check in with Intune now$(if ($sync.value.failed) { " ($($sync.value.failed) couldn't be asked)" })."
    return @{ ok = $true; synced = [int]$sync.value.synced; failed = [int]$sync.value.failed }
}

function Global:Get-WebNoMachineScope {
    <#
      2.75.0: why winget on a device can't install -App for the whole device ('' when it can, or it doesn't matter): an
      install for the device asks winget for --scope machine, and a manifest that gives its installer no scope (or one for a
      single user) has none winget takes for that - "no applicable installer" (0x8A150010, IrfanView PlugIns). Only for
      Winget apps installed for the device and not already sent as a package. -Version: winget's version to look at
      (the pinned one, else winget's newest).
    #>
    param($App, [string]$Version)
    if (-not $App -or -not $App.wingetId -or (Test-StoreProductId ([string]$App.wingetId))) { return '' }
    if ([string]$App.delivery -eq 'package') { return '' }
    $m = $App.metadata
    if ($m -and [string]$m.installContext -eq 'User') { return '' }
    $v = if ($Version) { $Version } elseif ($m -and (Test-ReleaseVersionText ([string]$m.appVersion))) { [string]$m.appVersion } elseif ($Global:App.WingetLatest) { [string]$Global:App.WingetLatest[([string]$App.wingetId).ToLowerInvariant()] } else { '' }
    if (-not (Test-ReleaseVersionText $v)) { return '' }
    $mf = Get-WebWingetManifest -WingetId ([string]$App.wingetId) -Version $v
    if (-not $mf.ok) { return '' }
    $inst = Select-WingetManifestInstaller -Manifest $mf.manifest -Architecture (Get-WebAppDeliveryArchitecture $App)
    if (-not $inst) { return '' }
    $scope = ([string]$inst['Scope']).ToLowerInvariant()
    if ($scope -eq 'machine') { return '' }
    # 2.80.17: MSIX, portable, font: winget ignores the manifest's scope - they install for the device (ImageGlass 10).
    if (Test-WingetScopeFree $inst) { return '' }
    $what = if ($scope -eq 'user') { 'gives its installer only for one user' } else { 'gives its installer no scope' }
    # "As a package" only where it can go as one (2.80.17) - otherwise the way that is left.
    $pk = Get-WingetPackageDelivery -Installer $inst -WingetId ([string]$App.wingetId) -Version $v
    $fix = if ($pk.ok) { 'As a package it installs: the installer goes into its Intune package.' } else { "It can't go as a package either ($($pk.reason.TrimEnd('.'))) - install it for the signed-in user instead (Install for, in its side panel)." }
    return "Its winget manifest ($v) $what - winget on the device finds no installer for an install for the whole device (0x8A150010). $fix"
}

function Global:Get-WebScopeCheck {
    # /api/scope-check (2.75.0): Get-WebNoMachineScope for one app, and whether it can go as a package. @{ ok; problem; can }.
    param($Data)
    $a = @((Read-WebCatalogRecords).Apps | Where-Object { $_.appName -eq [string]$Data.name }) | Select-Object -First 1
    if (-not $a) { return @{ ok = $false; error = 'Not in the catalog.' } }
    $p = Get-WebNoMachineScope -App $a
    $can = $false; if ($p) { $chk = Get-WebDeliveryCheck -App $a; $can = [bool]$chk.can }
    return @{ ok = $true; problem = $p; can = $can }
}
