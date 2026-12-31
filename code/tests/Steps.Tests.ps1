<#
.SYNOPSIS
    2.80.86: the step scripts (code/EmbeddedScripts) run for real against a made-up Graph, the server's shell scripts
    (scripts/backup.sh, update.sh, deploy.sh's name check) against a made-up docker, and what is written to disk by the
    server's own functions (settings, the small stores, local copies of scripts, winget manifests).

    Each part in a child PowerShell of its own, in a temp folder; no network, no tenant, no docker. Linux only.

    pwsh -NoProfile -File code/tests/Steps.Tests.ps1
#>
$ErrorActionPreference = 'Stop'
$code = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$repo = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
$failures = New-Object System.Collections.Generic.List[string]
$passed = 0
function Check([bool]$Condition, [string]$Name, [string]$Detail = '') {
    if ($Condition) { $script:passed++ } else { $script:failures.Add("$Name $Detail"); Write-Host "FAIL: $Name $Detail" -ForegroundColor Red }
}
$hostExe = (Get-Process -Id $PID).Path
$work = Join-Path ([System.IO.Path]::GetTempPath()) ('ica-steps-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
[void](New-Item -ItemType Directory -Path $work)

function Invoke-Child {
    # -Text run in a new PowerShell in a new folder ($here, $code): @{ Exit; Out; Dir }.
    param([string]$Text, [hashtable]$Env = @{})
    $dir = Join-Path $work ([guid]::NewGuid().ToString('N').Substring(0, 8)); [void](New-Item -ItemType Directory -Path (Join-Path $dir 'tmp'))
    $file = Join-Path $dir 'run.ps1'
    $head = "`$ErrorActionPreference = 'Stop'; `$here = '$dir'; `$code = '$code'; `$env:TEMP = '$dir/tmp'; `$env:TMPDIR = '$dir/tmp'`n"
    [System.IO.File]::WriteAllText($file, $head + $Text)
    $was = @{}; foreach ($k in $Env.Keys) { $was[$k] = [Environment]::GetEnvironmentVariable($k); [Environment]::SetEnvironmentVariable($k, $Env[$k]) }
    try { $out = & $hostExe -NoProfile -File $file 2>&1 | Out-String } finally { foreach ($k in $was.Keys) { [Environment]::SetEnvironmentVariable($k, $was[$k]) } }
    return @{ Exit = $LASTEXITCODE; Out = $out; Dir = $dir }
}

# The Graph module's commands, made up: each request written to calls.jsonl, answered by Get-Answer (the test's own).
$graph = @'
function Global:Import-Module { }; function Global:Connect-MgGraph { }; function Global:Disconnect-MgGraph { }; function Global:Start-Sleep { }
function Global:Get-MgContext { @{ Account = 'a'; Scopes = @('Application.ReadWrite.All') } }
$Global:callsFile = "$here/calls.jsonl"; [System.IO.File]::WriteAllText($Global:callsFile, '')
function Global:Invoke-MgGraphRequest {
    param($Uri, $Method, $Body, $ContentType, $OutputType, $ErrorAction)
    [System.IO.File]::AppendAllText($Global:callsFile, ((@{ m = "$Method"; u = "$Uri"; b = "$Body" } | ConvertTo-Json -Compress) + "`n"))
    Get-Answer "$Method" "$Uri" "$Body"
}
'@
function Read-Calls($Run) { @(Get-Content -LiteralPath (Join-Path $Run.Dir 'calls.jsonl') | Where-Object { $_ } | ForEach-Object { $_ | ConvertFrom-Json }) }

try {
    # ---------------------------------------------------------------- PlatformScripts.ps1
    $ps = {
        param([string]$Answer, [string[]]$Groups)
        Invoke-Child ($graph + "`nfunction Global:Get-Answer(`$m, `$u, `$b) { $Answer }`n" + @"
@{ TenantId = 't'; ClientId = 'c'; CertificateThumbprint = 'x'; OutputResultPath = "`$here/out.json"; Mode = 'Save'; ScriptId = ''; DisplayName = 'S'; Description = ''; FileName = 's.ps1'; ScriptContentBase64 = 'eA=='; RunAsAccount = 'system'; RunAs32Bit = `$false; EnforceSignatureCheck = `$false; AssignGroups = `$true; GroupNames = @('$($Groups -join "','")') } | ConvertTo-Json | Set-Content "`$here/cfg.json"
& "`$code/EmbeddedScripts/PlatformScripts.ps1" -ConfigPath "`$here/cfg.json"
exit `$LASTEXITCODE
"@)
    }
    $made = { param($r) @(Read-Calls $r | Where-Object { $_.m -eq 'POST' -and $_.u -match 'deviceManagementScripts$' }).Count }
    $r = & $ps 'if ($u -match "/groups") { return @{ value = @() } }; if ($m -eq "POST") { return @{ id = "new-1" } }' @('No such group')
    Check ($r.Exit -ne 0 -and (& $made $r) -eq 0) 'script step: a group that does not exist stops it before the script is made' $r.Out
    $r = & $ps 'if ($u -match "/groups") { return @{ value = @(@{ id = "g1"; displayName = "Pilot" }, @{ id = "g2"; displayName = "Pilot" }) } }; if ($m -eq "POST") { return @{ id = "new-1" } }' @('Pilot')
    Check ($r.Exit -ne 0 -and (& $made $r) -eq 0 -and $r.Out -match '2 groups are named') 'script step: two groups of one name - refused, not the first one taken' $r.Out
    $r = & $ps 'if ($u -match "/groups") { return @{ value = @(@{ id = "g1"; displayName = "Pilot" }) } }; if ($m -eq "POST" -and $u -match "Scripts$") { throw "Response status code does not indicate success: GatewayTimeout (Gateway Timeout)." }' @('Pilot')
    Check ($r.Exit -ne 0 -and (& $made $r) -eq 1) 'script step: creating is not sent again after a gateway timeout (it could be there already)' "made $(& $made $r)"
    $r = & $ps 'if ($u -match "/groups") { return @{ value = @(@{ id = "g1"; displayName = "Pilot" }) } }; if ($u -match "/assign$") { throw "Forbidden" }; if ($m -eq "POST") { return @{ id = "new-1" } }' @('Pilot')
    $res = Get-Content -LiteralPath (Join-Path $r.Dir 'out.json') -Raw
    Check ($r.Exit -ne 0 -and $res -match 'new-1') 'script step: assigning failed after it was made - its ID comes back, so saving again updates it' $res
    $r = & $ps 'if ($u -match "/groups") { return @{ value = @(@{ id = "g1"; displayName = "Pilot" }) } }; if ($m -eq "POST" -and $u -match "Scripts$") { return @{ id = "new-1" } }' @('Pilot')
    Check ($r.Exit -eq 0 -and (& $made $r) -eq 1 -and @(Read-Calls $r | Where-Object { $_.u -match '/new-1/assign$' -and $_.b -match 'g1' }).Count -eq 1) 'script step: made once and assigned' $r.Out

    # ---------------------------------------------------------------- CertUpload.ps1
    $cert = {
        param([string]$Key)
        Invoke-Child ($graph + @"

function Global:Get-Answer(`$m, `$u, `$b) {
    if (`$m -ne 'GET') { return }
    `$k = @{ keyId = '11111111-1111-1111-1111-111111111111'; customKeyIdentifier = 'zzz='; type = 'AsymmetricX509Cert'; usage = 'Verify'; key = `$null; displayName = 'CN=old'; startDateTime = '2025-01-01T00:00:00Z'; endDateTime = '2027-01-01T00:00:00Z' }
    if (`$u -match '/applications/obj') { `$k.key = $Key; return @{ keyCredentials = @(`$k) } }
    return @{ value = @(@{ id = 'obj'; displayName = 'App'; keyCredentials = @(`$k) }) }
}
@{ Mode = 'Upload'; TenantId = 't'; ClientId = [guid]::NewGuid().Guid; CertThumbprint = 'AB'; CertSubject = 'CN=new'; CertBase64 = 'TkVX'; CertNotBefore = '2026-01-01T00:00:00Z'; CertNotAfter = '2028-01-01T00:00:00Z'; OutputResultPath = "`$here/out.json" } | ConvertTo-Json | Set-Content "`$here/cfg.json"
& "`$code/EmbeddedScripts/CertUpload.ps1" -ConfigPath "`$here/cfg.json"
exit `$LASTEXITCODE
"@)
    }
    $r = & $cert "'T0xE'"
    $patch = @(Read-Calls $r | Where-Object { $_.m -eq 'PATCH' -and $_.b -match 'keyCredentials' }) | Select-Object -First 1
    Check ($patch -and $patch.b -match 'T0xE' -and $patch.b -match 'TkVX' -and $patch.b -match '11111111-1111-1111-1111-111111111111') 'certificate step: one added - the one there is sent back with its content and ID' "$($patch.b) $($r.Out)"
    $r = & $cert '$null'
    Check ($r.Exit -ne 0 -and -not @(Read-Calls $r | Where-Object { $_.m -eq 'PATCH' }).Count) 'certificate step: a content Graph did not return - nothing is changed' $r.Out

    # ---------------------------------------------------------------- Package.ps1
    $r = Invoke-Child @'
$Global:App = @{ RootPath = $here }
. $code/Private/Helpers.ps1; . $code/Private/Catalog/CatalogLogic.ps1; . $code/Private/Packaging.ps1
foreach ($x in 'Notes, Client', 'Other Tool') { [void](New-Item -ItemType Directory "$here/apps/$x" -Force); Set-Content -LiteralPath "$here/apps/$x/setup-1.0.exe" 'MZ' }
& $code/EmbeddedScripts/Package.ps1 -InputFolder "$here/apps" -Force -BuiltIn -FolderNames 'Notes, Client|Other Tool'
"first=$LASTEXITCODE"
& $code/EmbeddedScripts/Package.ps1 -InputFolder "$here/apps" -Force -BuiltIn -FolderNames 'Other Tool|Gone'
"second=$LASTEXITCODE"
'@
    $built = @(Get-ChildItem -LiteralPath (Join-Path $r.Dir 'apps') -Recurse -Filter '*.intunewin' | ForEach-Object { $_.Name } | Sort-Object)
    Check ($r.Out -match 'first=0' -and ($built -join ' + ') -eq 'Notes,-Client.intunewin + Other-Tool.intunewin') 'package step: a folder with a comma in its name is built, each package named after its folder' "$($built -join ' + ') $($r.Out)"
    Check ($r.Out -match '\[FAILED\] Gone: no such folder' -and $r.Out -match 'second=[1-9]') 'package step: a folder that is not there is a failure, not left out' $r.Out

    # ---------------------------------------------------------------- WingetPackage.ps1 (2.80.87): its download is checked
    $r = Invoke-Child @'
. $code/Web/WebAutomation.ps1; . $code/Web/WebDelivery.ps1
$text = Get-WebDownloadHelpers
@{ AppName = 'A'; WingetId = 'V.A'; Version = '1'; Url = 'https://127.0.0.1:9/a.exe'; Sha256 = 'x'; FileName = 'a.exe'; Script = ''; Stage = "$here/stage"; Package = "$here/p.intunewin"; Record = "$here/r.json"; OutputResultPath = "$here/out.json"; Download = $text } | ConvertTo-Json | Set-Content "$here/cfg.json"
& (Get-Process -Id $PID).Path -NoProfile -File "$code/EmbeddedScripts/WingetPackage.ps1" -ConfigPath "$here/cfg.json"
"exit=$LASTEXITCODE"
"said=$((Get-Content "$here/out.json" -Raw | ConvertFrom-Json).error)"
'@
    Check ($r.Out -match 'exit=1' -and $r.Out -match "said=127\.0\.0\.1 isn't a public address") 'winget package step: a link into the server''s own network is refused before anything is asked there' $r.Out

    # ---------------------------------------------------------------- Cleanup/Common.ps1 (2.80.87): old folders
    $r = Invoke-Child @'
. ([scriptblock]::Create(([regex]::Matches([System.IO.File]::ReadAllText("$code/EmbeddedScripts/Cleanup/Common.ps1"), '(?ms)^function (Remove-CleanupTree|New-CleanupPrivateFolder)\b.*?^\}') | ForEach-Object { $_.Value }) -join "`n"))
[void](New-Item -ItemType Directory "$here/pd/X-user/sub", "$here/pd/X-system", "$here/keep" -Force); Set-Content "$here/keep/file" 'x'
[void](New-Item -ItemType SymbolicLink -Path "$here/pd/X-system/link" -Target "$here/keep")
foreach ($d in 'X-user', 'X-system') { (Get-Item "$here/pd/$d").LastWriteTime = (Get-Date).AddDays(-3) }
function Get-Acl { param($LiteralPath, $ErrorAction) $o = [pscustomobject]@{ Sid = $(if ($LiteralPath -match 'system') { 'S-1-5-18' } else { 'S-1-5-21-1-2-3-1001' }) }; $o | Add-Member ScriptMethod GetOwner { param($t) [pscustomobject]@{ Value = $this.Sid } } -PassThru }
function New-Object { [pscustomobject]@{} | Add-Member ScriptMethod SetAccessRuleProtection { } -PassThru | Add-Member ScriptMethod AddAccessRule { } -PassThru }
function Set-Acl { }
try { [void](New-CleanupPrivateFolder "$here/pd" 'X-') } catch { "made: $_" }
"user=$(Test-Path "$here/pd/X-user/sub") system=$(Test-Path "$here/pd/X-system") keep=$(Test-Path "$here/keep/file")"
'@
    Check ($r.Out -match 'user=True system=False keep=True') 'clean-up scripts: only old folders SYSTEM made go, never what a link in them points to' $r.Out

    # ---------------------------------------------------------------- who may change the sign-in (2.80.87)
    $r = Invoke-Child @'
$g1 = '11111111-0000-4000-8000-000000000001'; $g2 = '22222222-0000-4000-8000-000000000002'
$Global:App = @{ Server = @{ Session = @{ Method = 'password'; Name = 'A' }; Hosts = @('a') }; GraphTenantId = 'T1'; GraphClientId = 'C1'; SignIn = @{ Entra = $true; GroupId = $g1; GroupName = 'G1'; AllowPassword = $true } }
. $code/Private/EntraSignIn.ps1; . $code/Web/WebEntraSignIn.ps1
function Global:Write-Log { }; function Global:Write-SettingsFile { $true }; function Global:Test-GraphCredentialsConfigured { $true }
function Global:Invoke-WebGraph { param($Permission, $Action) @{ ok = $true; value = @(@{ id = $groupText; displayName = $groupText }) } }
function As($m) { $Global:App.Server.Session = @{ Method = $m; Name = 'x' } }
function Try-Save($label, $entra, $group, $pw) { $x = Save-WebSignInSettings @{ entra = $entra; group = $group; allowPassword = $pw }; "$label=$([bool]$x.ok),$($Global:App.SignIn.GroupId.Substring(0,1)),$($Global:App.SignIn.AllowPassword);" }
Try-Save 'notproven' $true $g1 $false
As 'entra'; Set-WebSignInProven
Try-Save 'member-group' $true $g2 $true
Try-Save 'member-pwoff' $true $g1 $false
Try-Save 'member-same' $true $g1 $true
As 'password'
Try-Save 'admin-othergroup' $true $g2 $false
Try-Save 'admin-pwoff' $true $g1 $false
As 'entra'
Try-Save 'member-keepsoff' $true $g1 $false
Try-Save 'member-group-off' $true $g2 $false
Try-Save 'member-pwon' $true $g1 $true
As 'password'; $Global:App.GraphTenantId = 'T2'
Try-Save 'othertenant' $true $g1 $false
Try-Save 'admin-group' $true $g2 $true
'@
    $want = 'notproven=False,1,True', 'member-group=False,1,True', 'member-pwoff=False,1,True', 'member-same=True,1,True', 'admin-othergroup=False,1,True', 'admin-pwoff=True,1,False', 'member-keepsoff=True,1,False', 'member-group-off=False,1,False', 'member-pwon=True,1,True', 'othertenant=False,1,True', 'admin-group=True,2,True'
    Check (-not @($want | Where-Object { $r.Out -notlike "*$_;*" }).Count) 'sign-in: the group and turning the password off only with the admin password, off only once Microsoft is proven' $r.Out

    # ---------------------------------------------------------------- the settings file
    $r = Invoke-Child @'
$Global:App = @{ SettingsFilePath = "$here/data/settings.json" }; [void](New-Item -ItemType Directory "$here/data")
function Global:Write-Log($t) { Write-Host "LOG $t" }
Get-ChildItem $code/Private -Recurse -Filter *.ps1 | ForEach-Object { . $_.FullName }
[void](New-Item -ItemType SymbolicLink -Path "$here/code" -Target $code)
Initialize-AppState -RootPath $here
function Global:Write-Log($t) { Write-Host "LOG $t" }
$Global:App.SettingsFilePath = "$here/data/settings.json"
$Global:App.GraphTenantId = 'tenant-one'
"saved=$(Write-SettingsFile)"
"left=$(@(Get-ChildItem $here/data).Name -join ',')"
$before = [System.IO.File]::ReadAllText($Global:App.SettingsFilePath)
# A write that can't finish (a full disk): the folder takes no new file, the file itself could still be cut off.
function Global:Move-Item { throw 'No space left on device' }
$Global:App.GraphTenantId = 'tenant-two'
"failed=$(Write-SettingsFile)"
"kept=$([System.IO.File]::ReadAllText($Global:App.SettingsFilePath) -ceq $before)"
"left2=$(@(Get-ChildItem $here/data).Name -join ',')"
Remove-Item function:Move-Item
Set-Content -LiteralPath $Global:App.SettingsFilePath -Value $before.Substring(0, 40) -NoNewline
Import-GraphSettings
"copy=$(Test-Path "$here/data/settings.json.unreadable")"
'@
    Check ($r.Out -match 'saved=True' -and $r.Out -match 'left=settings\.json\s') 'settings: written, nothing left beside the file' $r.Out
    Check ($r.Out -match 'failed=False' -and $r.Out -match 'kept=True' -and $r.Out -match 'left2=settings\.json\s') 'settings: a write that fails leaves the file as it was' $r.Out
    Check ($r.Out -match "couldn't be read" -and $r.Out -match 'copy=True') 'settings: a file that cannot be read is said, and a copy of it kept' $r.Out

    # ---------------------------------------------------------------- the small stores: two requests at once
    $r = Invoke-Child @'
$init = {
    param($code, $here, $app)
    $Global:App = $app; $Global:here = $here
    function Global:Write-Log($t) { }
    function Global:Get-AppFolder { param($Kind, [switch]$Create) $Global:here }
    . $code/Private/Catalog/CatalogLogic.ps1; . $code/Web/WebSafety.ps1
    function Global:Clear-WebSoftwareCache { }
}
$app = [hashtable]::Synchronized(@{ SyncedStores = [hashtable]::Synchronized(@{}); Gate = [System.Threading.Barrier]::new(2) })
$jobs = foreach ($n in 1, 2) {
    $p = [powershell]::Create()
    [void]$p.AddScript("param(`$code, `$here, `$app, `$n) . {$init} `$code `$here `$app; [void]`$app.Gate.SignalAndWait(20000); foreach (`$i in 1..40) { try { [void](Set-WebSoftwareProduct @{ name = `"zz tool `$n-`$i`"; value = 'v:p' }) } catch { 'ERR ' + `$_ } }").AddArgument($code).AddArgument($here).AddArgument($app).AddArgument($n)
    @{ P = $p; H = $p.BeginInvoke() }
}
foreach ($j in $jobs) { $j.P.EndInvoke($j.H) | Select-Object -First 3 | Out-Host; $j.P.Streams.Error | Select-Object -First 3 | Out-Host }
"kept=$(@((Get-Content "$here/software-cpe.json" -Raw | ConvertFrom-Json).PSObject.Properties).Count)"
'@
    Check ($r.Out -match 'kept=80\b' -and $r.Out -notmatch 'ERR') 'stores: 80 changes from two requests at once are all kept' $r.Out

    # ---------------------------------------------------------------- winget manifests, times, script text
    $r = Invoke-Child @'
$Global:App = @{}; function Global:Write-Log($t) { }
Get-ChildItem $code/Private -Recurse -Filter *.ps1 | ForEach-Object { . $_.FullName }
. $code/Web/WebBlocks.ps1; . $code/Web/WebAdd.ps1
function Global:Write-Log($t) { }
$Global:sha = 'AAAA'
function Global:Get-WingetIndexFolder { "$here/wi" }; function Global:Get-WingetCdn { 'https://cdn.example' }
function Global:Invoke-WingetIndexQuery($q) { if ($q -match 'RECURSIVE') { 'manifests', 'v', 'Vendor.App', '1.0', "$($Global:sha)-Vendor.App.yaml" | ForEach-Object { [pscustomobject]@{ part = $_ } } } else { [pscustomobject]@{ id = 'Vendor.App'; version = '1.0'; pp = 1 } } }
function Global:Invoke-WebRequest { param($Uri, [switch]$UseBasicParsing, $TimeoutSec) @{ Content = "PackageIdentifier: Vendor.App`nPackageVersion: 1.0`nInstallers:`n- Architecture: x64`n  InstallerUrl: https://e/x.exe`n  InstallerSha256: $($Global:sha)`n" } }
"m1=$((Get-WingetIndexManifest -Id Vendor.App -Version 1.0).Installers[0].InstallerSha256)"
$Global:sha = 'BBBB'
"m2=$((Get-WingetIndexManifest -Id Vendor.App -Version 1.0).Installers[0].InstallerSha256)"
$j = '{"id":"1","displayName":"x","lastModifiedDateTime":"2026-07-17T08:14:00Z"}' | ConvertFrom-Json
"t1=$((ConvertTo-PlatformScriptRow $j).Modified)"
$t = '{"Schema":[{"Column":"DeviceName"},{"Column":"LastModifiedDateTime"}],"Values":[["PC1","2026-07-17T08:14:00Z"]]}' | ConvertFrom-Json
"t2=$((ConvertTo-InstallStatusRow @(ConvertFrom-GraphReportTable $t)[0]).LastSeen)"
"t3=$(Format-InstallStatusTime '2026-07-17T08:14:00Z')"
$u = [char]0xFC
[System.IO.File]::WriteAllBytes("$here/d.ps1", [System.Text.Encoding]::GetEncoding(1252).GetBytes("M${u}ller"))
"ansi=$((Read-WebScriptText "$here/d.ps1") -ceq "M${u}ller")"
[System.IO.File]::WriteAllText("$here/u.ps1", "M${u}ller", (New-Object System.Text.UTF8Encoding($false)))
"utf8=$((Read-WebScriptText "$here/u.ps1") -ceq "M${u}ller")"
[System.IO.File]::WriteAllText("$here/w.ps1", "M${u}ller", [System.Text.Encoding]::Unicode)
"utf16=$((Read-WebScriptText "$here/w.ps1") -ceq "M${u}ller")"
'@ @{ TZ = 'Europe/Zurich' }
    Check ($r.Out -match 'm1=AAAA' -and $r.Out -match 'm2=BBBB') 'winget: a version whose manifest was published again is read again, not from the kept one' $r.Out
    Check ($r.Out -match 't1=.*10:14' -and $r.Out -match 't2=.*10:14' -and $r.Out -match 't3=.*10:14') 'times: a script''s and a device''s, in the server''s time zone' $r.Out
    Check ($r.Out -match 'ansi=True' -and $r.Out -match 'utf8=True' -and $r.Out -match 'utf16=True') 'script text: read right as Windows-1252, UTF-8 and UTF-16' $r.Out

    # ---------------------------------------------------------------- backup.sh, update.sh, deploy.sh with a made-up docker
    $sh = {
        # A server folder with -Docker as its docker; returns its path.
        param([string]$Docker)
        $d = Join-Path $work ('sh-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
        foreach ($x in 'bin', 'scripts', 'backup', 'code/Private') { [void](New-Item -ItemType Directory -Path (Join-Path $d $x) -Force) }
        foreach ($x in 'scripts/backup.sh', 'scripts/update.sh', 'code/Private/AppState.ps1') { Copy-Item -LiteralPath (Join-Path $repo $x) -Destination (Join-Path $d $x) }
        [System.IO.File]::WriteAllText((Join-Path $d 'bin/docker'), "#!/bin/bash`necho `"docker `$*`" >> '$d/docker.log'`n$Docker`n")
        [System.IO.File]::WriteAllText((Join-Path $d 'bin/sleep'), "#!/bin/bash`nexit 0`n")
        & chmod +x "$d/bin/docker" "$d/bin/sleep" "$d/scripts/backup.sh" "$d/scripts/update.sh"
        return $d
    }
    $runSh = { param($d, $cmd) $was = $env:PATH; $env:PATH = "$d/bin:$was"; try { $o = & bash -c "cd '$d' && $cmd" 2>&1 | Out-String } finally { $env:PATH = $was }; return @{ Exit = $LASTEXITCODE; Out = $o } }
    $oldBackup = 'backup/intune-app-catalog-20260101-000000.tar.gz'
    $d = & $sh 'case "$*" in *"du -sk"*) echo 1;; *"tar -czf"*) echo "tar failed" >&2; exit 1;; esac'
    Set-Content -LiteralPath (Join-Path $d $oldBackup) 'x'; (Get-Item -LiteralPath (Join-Path $d $oldBackup)).LastWriteTime = (Get-Date).AddDays(-21)
    $r = & $runSh $d './scripts/backup.sh'
    Check ($r.Exit -ne 0 -and (Test-Path -LiteralPath (Join-Path $d $oldBackup))) 'backup.sh: a backup that fails leaves the only one there, however old' $r.Out
    $d = & $sh ('case "$*" in *"du -sk"*) echo 1;; *"tar -czf"*) f="$(echo "$*" | grep -oE "/b/[^ ]+")"; echo data > "./backup/${f#/b/}";; esac')
    Set-Content -LiteralPath (Join-Path $d $oldBackup) 'x'; (Get-Item -LiteralPath (Join-Path $d $oldBackup)).LastWriteTime = (Get-Date).AddDays(-21)
    $r = & $runSh $d './scripts/backup.sh'
    Check ($r.Exit -eq 0 -and -not (Test-Path -LiteralPath (Join-Path $d $oldBackup)) -and @(Get-ChildItem -LiteralPath (Join-Path $d 'backup') -Filter '*.tar.gz').Count -eq 1) 'backup.sh: once the new one is written, one older than 14 days goes' $r.Out
    $img = 'ghcr.io/monsama/intune-app-catalog'
    $upDocker = 'case "$*" in "compose up"*) grep -q ":9.9.9$" .env && exit 1; exit 0;; inspect*) echo healthy;; esac'
    $d = & $sh $upDocker
    [System.IO.File]::WriteAllText((Join-Path $d 'scripts/backup.sh'), "#!/bin/bash`nexit 0`n"); [System.IO.File]::WriteAllText((Join-Path $d '.env'), "ICA_IMAGE=${img}:9.9.8`n")
    Set-Content -LiteralPath (Join-Path $d $oldBackup) 'x'
    $r = & $runSh $d './scripts/update.sh 9.9.9'
    Check ($r.Exit -ne 0 -and [System.IO.File]::ReadAllText((Join-Path $d '.env')).Trim() -eq "ICA_IMAGE=${img}:9.9.8" -and $r.Out -match '9\.9\.8 is running again') 'update.sh: the new version cannot be started - back to the one before' $r.Out
    [System.IO.File]::WriteAllText((Join-Path $d 'bin/docker'), "#!/bin/bash`ncase `"`$*`" in inspect*) echo healthy;; esac`n")
    $r = & $runSh $d './scripts/update.sh 9.9.9'
    Check ($r.Exit -eq 0 -and [System.IO.File]::ReadAllText((Join-Path $d '.env')).Trim() -eq "ICA_IMAGE=${img}:9.9.9") 'update.sh: a healthy new version stays' $r.Out
    # deploy.sh's own line that checks the name.
    $line = @([System.IO.File]::ReadAllLines((Join-Path $repo 'deploy.sh')) | Where-Object { $_ -match '^\[\[ "\$host" =~' })[0]
    $try = { param($h) (& bash -c "fail() { echo no; exit 1; }; host='$h'; $line; echo yes" | Out-String).Trim() }
    Check ((& $try 'a.example.ch') -eq 'yes' -and (& $try 'a.example.ch,b.example.ch') -eq 'yes' -and (& $try 'a b') -eq 'no' -and (& $try 'a,') -eq 'no' -and (& $try 'a;b') -eq 'no') 'deploy.sh: one name or several with commas, nothing else'
    $envKeys = @([regex]::Matches((Get-ChildItem -Path (Join-Path $code 'Web') -Filter '*.ps1' | Get-Content -Raw | Out-String), '\$env:(ICA_[A-Z_]+)') | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique)
    $compose = [System.IO.File]::ReadAllText((Join-Path $repo 'docker-compose.yml'))
    Check ($envKeys -contains 'ICA_ALLOW_PFX_EXPORT' -and $compose -match 'ICA_ALLOW_PFX_EXPORT:') 'docker-compose.yml: ICA_ALLOW_PFX_EXPORT reaches the app'
}
finally { Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue }

Write-Host ''
if ($failures.Count -eq 0) { Write-Host "PASSED: $passed check(s)." -ForegroundColor Green; exit 0 }
Write-Host "FAILED: $($failures.Count) of $($passed + $failures.Count)." -ForegroundColor Red
exit 1
