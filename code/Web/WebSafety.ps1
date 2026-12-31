# Intune App Catalog - web interface: safer releases (2.80.28) - known problems per package, the check before sending,
# known vulnerabilities (NVD) and the app registration's credentials.

<#
  2.80.28: what makes a release safer before it reaches devices - each package's known problems here (kept when a
  release is held, withdrawn or rolled back, or devices don't detect it), one check of an app before it is sent or
  released, the deployed versions' known vulnerabilities (NVD), a copy of the catalog's backup in a second place and
  the app registration's own certificates and secrets in Entra ID.
#>

# ---------------------------------------------------------------- known problems per package

function Global:Invoke-WithStoreLock {
    # -Action with the small stores to itself (2.80.86): read, changed and written as one - two requests at once each read
    # the same file, and the second one's save dropped the first one's change. One lock for the process, held briefly.
    param([scriptblock]$Action)
    $lock = [string]::Intern('intune-app-catalog-synced-store')
    [System.Threading.Monitor]::Enter($lock)
    try { return (& $Action) } finally { [System.Threading.Monitor]::Exit($lock) }
}

function Global:Get-WebSyncedStore {
    <#
      Sweep 2.80.32: a small JSON store in the Logs folder (<Name>.json: key -> value), kept in memory and read again when
      the file changed since - the nightly run is another process, and the server kept its first read for good (it never
      saw the night's vulnerabilities, and wrote its old copy over the night's known problems). -Fresh: from disk now
      (before a change, so it goes onto what is there). -Arrays: each value as a list.
    #>
    param([string]$Name, [switch]$Arrays, [switch]$Fresh)
    $file = Join-Path (Get-AppFolder -Kind Logs -Create) "$Name.json"
    $t = if (Test-Path -LiteralPath $file) { (Get-Item -LiteralPath $file).LastWriteTimeUtc } else { [datetime]::MinValue }
    if (-not $Global:App.SyncedStores) { $Global:App.SyncedStores = [hashtable]::Synchronized(@{}) }
    $slot = $Global:App.SyncedStores[$Name]
    if ($slot -and -not $Fresh -and $slot.At -eq $t) { return $slot.Data }
    $h = [hashtable]::Synchronized(@{})
    if ($t -ne [datetime]::MinValue) {
        try { $j = Get-Content -LiteralPath $file -Raw -Encoding UTF8 | ConvertFrom-Json; foreach ($p in @($j.PSObject.Properties)) { $h[$p.Name] = $(if ($Arrays) { @($p.Value) } else { $p.Value }) } }
        catch { Write-Log "[WARN] $Name.json couldn't be read: $($_.Exception.Message)" }
    }
    $Global:App.SyncedStores[$Name] = @{ At = $t; Data = $h }
    return $h
}

function Global:Save-WebSyncedStore {
    # The store written (a temp file of this process, then moved over) - keys taken under its lock; -SkipEmpty leaves out empty lists.
    param([string]$Name, [hashtable]$Data, [int]$Depth = 6, [switch]$Compress, [switch]$SkipEmpty)
    $file = Join-Path (Get-AppFolder -Kind Logs -Create) "$Name.json"
    [System.Threading.Monitor]::Enter($Data.SyncRoot)
    try { $keys = @($Data.Keys) } finally { [System.Threading.Monitor]::Exit($Data.SyncRoot) }
    $plain = [ordered]@{}
    foreach ($k in @($keys | Sort-Object)) { $v = $Data[$k]; if ($SkipEmpty -and -not @($v | Where-Object { $_ }).Count) { continue }; $plain[$k] = $v }
    $tmp = "$file.$PID.$([guid]::NewGuid().ToString('N')).tmp"
    [System.IO.File]::WriteAllText($tmp, (ConvertTo-Json -InputObject $plain -Depth $Depth -Compress:$Compress), (New-Object System.Text.UTF8Encoding($false)))
    Move-Item -LiteralPath $tmp -Destination $file -Force
    $Global:App.SyncedStores[$Name] = @{ At = (Get-Item -LiteralPath $file).LastWriteTimeUtc; Data = $Data }
}

function Global:Get-WebPackageIssues {
    # The kept problems: key (Get-PackageIssueKey) -> entries.
    param([switch]$Fresh)
    return (Get-WebSyncedStore -Name 'package-issues' -Arrays -Fresh:$Fresh)
}

function Global:Add-WebPackageIssue {
    # One problem with -App's package, kept for every app with the same package (Add-PackageIssue). Never throws.
    param($App, [string]$Kind, [string]$Version, [string]$Text)
    try {
        $key = Get-PackageIssueKey $App
        if (-not $key) { return }
        Invoke-WithStoreLock {
        # What is on disk now (the nightly run may have added to it), this one added to that.
        $store = Get-WebPackageIssues -Fresh
        [System.Threading.Monitor]::Enter($store.SyncRoot)
        try {
            # Said again within a day (Home asks every minute): kept as it is, the file not written again.
            $same = @(@($store[$key]) | Where-Object { $_ -and [string]$_.kind -eq $Kind -and [string]$_.version -eq $Version -and $(try { ([DateTime]::UtcNow - ([datetime]::Parse([string]$_.at, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind)).ToUniversalTime()).TotalHours -lt 24 } catch { $false }) })
            if ($same.Count -and ($Kind -eq 'detection' -or [string]$same[0].text -eq $Text)) { return }
            [void](Add-PackageIssue -Store $store -Key $key -Kind $Kind -Version $Version -Text $Text -Now (Get-Date))
        }
        finally { [System.Threading.Monitor]::Exit($store.SyncRoot) }
        Save-WebSyncedStore -Name 'package-issues' -Data $store -Depth 6
        }
    }
    catch { Write-Log "[WARN] A known problem of $($App.appName) wasn't kept: $($_.Exception.Message)" }
}

function Global:Remove-WebPackageIssue {
    # A kept problem taken back - a withdrawal that wasn't the package's fault (its download was gone from winget). Never throws.
    param($App, [string]$Kind, [string]$Version)
    try {
        Invoke-WithStoreLock {
        $key = Get-PackageIssueKey $App; $store = Get-WebPackageIssues -Fresh
        if (-not $key -or -not $store.ContainsKey($key)) { return }
        [System.Threading.Monitor]::Enter($store.SyncRoot)
        try { $store[$key] = @(@($store[$key]) | Where-Object { $_ -and -not ([string]$_.kind -eq $Kind -and [string]$_.version -eq $Version) }) }
        finally { [System.Threading.Monitor]::Exit($store.SyncRoot) }
        Save-WebSyncedStore -Name 'package-issues' -Data $store -Depth 6 -SkipEmpty
        }
    }
    catch { Write-Log "[WARN] A known problem of $($App.appName) wasn't taken back: $($_.Exception.Message)" }
}

function Global:Get-WebPackageIssueText {
    # What went wrong with -App's package here before ('' when nothing in the last year).
    param($App)
    try { return [string](Get-PackageIssueSummary -Entries @((Get-WebPackageIssues)[(Get-PackageIssueKey $App)]) -Now (Get-Date)).Text } catch { return '' }
}

# ---------------------------------------------------------------- known vulnerabilities (NVD)

function Global:Get-WebCveCache {
    # NVD's answers kept per product ("vendor:product" -> @{ at; total; error; items }) - read again when the nightly run wrote it.
    param([switch]$Fresh)
    return (Get-WebSyncedStore -Name 'cve-cache' -Fresh:$Fresh)
}

function Global:Save-WebCveCache {
    # -Products' answers from -From put into what is on disk now (another process may have written others meanwhile).
    param([string[]]$Products, [hashtable]$From)
    Invoke-WithStoreLock {
        $disk = Get-WebCveCache -Fresh
        foreach ($p in @($Products | Where-Object { $_ })) { if ($From.ContainsKey($p)) { $disk[$p] = $From[$p] } }
        Save-WebSyncedStore -Name 'cve-cache' -Data $disk -Depth 8 -Compress
    }
}

function Global:Read-WebNvdProduct {
    <#
      Every vulnerability the NVD lists for -Product ("vendor:product") - its answers, page by page (2000 each, at most
      five pages), kept small (ConvertTo-CveCacheItems). Without an API key the NVD takes 5 requests in 30 seconds, so
      pages are 6.5 seconds apart. Throws with the reason. In test mode the test answers' "nvd" part answers (per product).
    #>
    param([string]$Product)
    $pages = New-Object System.Collections.Generic.List[object]
    if ($Global:App.TestGraph) {
        $t = $Global:App.TestGraph.Answers.nvd
        $one = if ($t) { $t.$Product } else { $null }
        if (-not $one) { throw "404 Not Found (the test answers have no NVD product $Product)" }
        $pages.Add($one)
    }
    else {
        $start = 0
        for ($n = 0; $n -lt 5; $n++) {
            if ($n -or $Global:App.NvdLastCall) {
                # As a double, then clamped (sweep 2.80.32: [int] of a month in milliseconds threw - Look up now failed for good).
                # 2.80.35: with an API key the NVD takes 50 in 30 seconds - 0.7 s apart instead of 6.5.
                $gap = if ($Global:App.NvdApiKey) { 700.0 } else { 6500.0 }
                $since = if ($Global:App.NvdLastCall) { ([DateTime]::UtcNow - [datetime]$Global:App.NvdLastCall).TotalMilliseconds } else { $gap }
                $wait = [int]($gap - [Math]::Min($gap, [Math]::Max(0.0, $since)))
                if ($wait -gt 0) { Start-Sleep -Milliseconds $wait }
            }
            $uri = "https://services.nvd.nist.gov/rest/json/cves/2.0?virtualMatchString=$([Uri]::EscapeDataString("cpe:2.3:a:$($Product):*:*:*:*:*:*:*:*"))&resultsPerPage=2000&startIndex=$start&noRejected"
            $Global:App.NvdLastCall = [DateTime]::UtcNow
            $hdr = if ($Global:App.NvdApiKey) { @{ apiKey = [string]$Global:App.NvdApiKey } } else { @{} }
            $bytes = Invoke-WebHttpsGet -Uri $uri -MaxBytes 96MB -TimeoutSec 120 -Headers $hdr
            $page = [System.Text.Encoding]::UTF8.GetString($bytes) | ConvertFrom-Json
            $pages.Add($page)
            $start += [int]$page.resultsPerPage
            if (-not [int]$page.resultsPerPage -or $start -ge [int]$page.totalResults) { break }
        }
    }
    $items = New-Object System.Collections.Generic.List[object]
    $total = 0
    foreach ($p in $pages) { $total = [Math]::Max($total, [int]$p.totalResults); foreach ($i in @(ConvertTo-CveCacheItems -Response $p -Product $Product)) { $items.Add($i) } }
    return @{ total = $total; items = $items.ToArray() }
}

function Global:Get-WebCveVersion {
    # The version of -App devices are given: the catalog's (pinned) version, else winget's newest.
    param($App)
    $v = [string]$(if ($App.metadata) { $App.metadata.appVersion })
    if (-not $v -and $App.wingetId -and $Global:App.WingetLatest) { $v = [string]$Global:App.WingetLatest[([string]$App.wingetId).ToLowerInvariant()] }
    return $v
}

function Global:Update-WebCveData {
    <#
      The NVD asked again for the catalog's deployed apps (in Intune, not being retired) whose answer is older than 7 days
      (or -Force), oldest first, at most -Max products a run. @{ looked; failed = @(product: reason) }.
    #>
    # -Inventory (2.80.35): the products of the programs on devices too (Devices > Software - Get-WebSoftwareProducts).
    param([int]$Max = 15, [switch]$Force, [string[]]$Names = @(), [string[]]$Inventory = @())
    $cache = Get-WebCveCache
    $apps = @((Read-WebCatalogRecords).Apps | Where-Object { $_.appId -and -not $_.retiringSince -and (-not $Names.Count -or $Names -contains [string]$_.appName) })
    $products = @(@($apps | ForEach-Object { Get-CpeProduct $_ }) + @($Inventory) | Where-Object { $_ } | Sort-Object -Unique)
    $age = { param($p) $e = $cache[$p]; if (-not $e -or -not [string]$e.at) { return [double]::MaxValue }; try { return ([DateTime]::UtcNow - ([datetime]::Parse([string]$e.at, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind)).ToUniversalTime()).TotalDays } catch { return [double]::MaxValue } }
    $due = @($products | Where-Object { $Force -or (& $age $_) -ge 7 } | Sort-Object { & $age $_ } -Descending | Select-Object -First $Max)
    $failed = New-Object System.Collections.Generic.List[string]
    foreach ($p in $due) {
        try {
            $r = Read-WebNvdProduct -Product $p
            $cache[$p] = [ordered]@{ at = [DateTime]::UtcNow.ToString('o'); total = [int]$r.total; error = ''; items = @($r.items) }
        }
        catch {
            $why = Get-InnermostErrorMessage $_.Exception
            $failed.Add("${p}: $why")
            # What was read before stays - only the error is new; asked again at the next run.
            $old = $cache[$p]
            $cache[$p] = [ordered]@{ at = $(if ($old) { [string]$old.at } else { '' }); total = $(if ($old) { [int]$old.total } else { 0 }); error = $why; items = @($(if ($old) { $old.items })) }
        }
    }
    if ($due.Count) { try { Save-WebCveCache -Products $due -From $cache } catch { $failed.Add("cve-cache.json: $($_.Exception.Message)") } }
    return @{ looked = $due.Count; failed = $failed.ToArray() }
}

function Global:Get-WebProductCves {
    <#
      2.80.35: the known vulnerabilities the kept NVD answer for -Product names for -Version - judged once per product,
      version and answer (memo). @{ checked; at; error; nvdEmpty; count; max; ids; items (the first 10) }.
    #>
    # -Cache (2.80.63): the kept answers read once by the caller - not looked up on disk for each of thousands of versions.
    # -Memo (2.80.64): Get-CveFindings' memo, kept by the caller for one run (each product's list read once).
    param([string]$Product, [string]$Version, $Cache = $null, [hashtable]$Memo = $null)
    $e = $(if ($null -ne $Cache) { $Cache } else { Get-WebCveCache })[$Product]
    if (-not $e -or -not [string]$e.at) { return @{ checked = $false; error = $(if ($e) { [string]$e.error } else { '' }); count = 0; max = 0; ids = @(); items = @() } }
    if (-not $Global:App.CveFound) { $Global:App.CveFound = [hashtable]::Synchronized(@{}) }
    $memoKey = "$Product|$Version|$([string]$e.at)"
    $found = $Global:App.CveFound[$memoKey]
    if ($null -eq $found) {
        # The kept list itself (sweep 2.80.66: through $( ) it was a new array each call, and Get-CveFindings prepared the
        # product's list anew for every version - its memo knows a list by reference).
        $its = $e.items
        $found = @(Get-CveFindings -Items $its -Product $Product -Version $Version -Memo $Memo)
        if ($Global:App.CveFound.Count -gt 3000) { $Global:App.CveFound.Clear() }
        $Global:App.CveFound[$memoKey] = $found
    }
    $found = @($found)
    return @{ checked = $true; at = [string]$e.at; error = [string]$e.error; nvdEmpty = ([int]$e.total -eq 0)
        count = $found.Count; max = $(if ($found.Count) { [double]$found[0].score } else { 0 }); ids = @($found | ForEach-Object { $_.id })
        items = @($found | Select-Object -First 10 | ForEach-Object { [ordered]@{ id = $_.id; score = $_.score; severity = $_.severity; text = $_.text } }) }
}

function Global:Test-WebNvdKey {
    <#
      2.80.36: does the NVD take -Data.key (typed, not saved yet) - or the saved key? One small request with it
      (a single CVE). @{ ok; message } or @{ ok = $false; error }. The key never comes back.
    #>
    param($Data)
    $k = ([string]$Data.key).Trim()
    if (-not $k) { $k = [string]$Global:App.NvdApiKey }
    if (-not $k) { return @{ ok = $false; error = 'Paste a key first - or save one.' } }
    if ($k -notmatch '^[A-Za-z0-9-]{20,64}$') { return @{ ok = $false; error = 'The NVD API key looks wrong - paste it as the NVD mailed it (letters, digits and dashes).' } }
    try {
        if ($Global:App.TestGraph) {
            if (@($Global:App.TestGraph.Answers.nvdKeys) -notcontains $k) { throw '404 Not Found' }
        }
        else {
            $bytes = Invoke-WebHttpsGet -Uri 'https://services.nvd.nist.gov/rest/json/cves/2.0?cveId=CVE-2021-44228' -MaxBytes 4MB -TimeoutSec 30 -Headers @{ apiKey = $k }
            $j = [System.Text.Encoding]::UTF8.GetString($bytes) | ConvertFrom-Json
            if ([int]$j.totalResults -lt 1) { throw 'The NVD answered, but without the CVE asked for.' }
        }
        return @{ ok = $true; message = 'The NVD takes this key - 50 lookups in 30 seconds.' }
    }
    catch {
        $m = $_.Exception.Message
        $why = if ($m -match '^(401|403|404)\b') { "The NVD refused this key ($m) - check it was copied whole, and that the link in the NVD's email was opened (that activates it)." }
               elseif ($m -match '^429\b|^503\b') { "The NVD is busy ($m) - try again in a minute." }
               else { "The NVD couldn't be reached: $m" }
        return @{ ok = $false; error = $why }
    }
}

function Global:Get-WebSoftwareProduct {
    <#
      2.80.35: the NVD product of a program on devices (a Get-WebSoftware item) - set by hand for it (software-cpe.json,
      by its name without the version), else its catalog app's, else the one its winget package gives. '' when none.
    #>
    # -Store and -ByName (2.80.63): the products set by hand and the apps by name, read once by the caller (Software, for
    # thousands of programs) - each looked up on disk and searched through every app before.
    param($Item, $Apps = $null, $Store = $null, [hashtable]$ByName = $null)
    $base = (Get-ListedBaseName ([string]$Item.name)).ToLowerInvariant()
    $own = $(if ($null -ne $Store) { $Store } else { Get-WebSyncedStore -Name 'software-cpe' })[$base]
    if ($null -ne $own) { return [string]$own }
    if ([string]$Item.app) {
        $a = if ($null -ne $ByName) { $ByName[[string]$Item.app] } else { @(@($(if ($Apps) { $Apps } else { (Read-WebCatalogRecords).Apps })) | Where-Object { [string]$_.appName -eq [string]$Item.app }) | Select-Object -First 1 }
        if ($a) { $p = Get-CpeProduct $a; if ($p) { return $p } }
    }
    if ($Item.winget -and [string]$Item.winget.id) { return (Get-CpeProduct ([pscustomobject]@{ wingetId = [string]$Item.winget.id })) }
    return ''
}

function Global:Set-WebSoftwareProduct {
    # 2.80.35: the NVD product of a program on devices set by hand ("vendor:product"; empty: the guess again; "-": none).
    param($Data)
    $name = ([string]$Data.name).Trim()
    if (-not $name -or $name.Length -gt 200) { return @{ ok = $false; error = 'Which program?' } }
    $v = ([string]$Data.value).Trim().ToLowerInvariant() -replace '^cpe:2\.3:a:', '' -replace '^([^:]+:[^:]+):.*$', '$1'
    if ($v -and $v -ne '-' -and $v -notmatch '^[a-z0-9._\-~!+\\]{1,80}:[a-z0-9._\-~!+\\]{1,80}$') { return @{ ok = $false; error = 'Type it as vendor:product, the way the NVD names it (e.g. tracker-software:pdf-xchange_editor) - or - for none.' } }
    $k = (Get-ListedBaseName $name).ToLowerInvariant()
    Invoke-WithStoreLock {
        $store = Get-WebSyncedStore -Name 'software-cpe' -Fresh
        if ($v) { $store[$k] = $(if ($v -eq '-') { '' } else { $v }) } else { $store.Remove($k) }
        Save-WebSyncedStore -Name 'software-cpe' -Data $store
    }
    Clear-WebSoftwareCache
    return @{ ok = $true; product = $v }
}

function Global:Get-WebAppCves {
    <#
      -App's known vulnerabilities from the kept NVD answers: @{ product; version; checked; at; error; nvdEmpty; count;
      max; ids; items (the first 10) } - $null when it has no NVD product (an own package without one, a Store app).
    #>
    param($App)
    $product = Get-CpeProduct $App
    if (-not $product) { return $null }
    $version = Get-WebCveVersion $App
    $e = (Get-WebCveCache)[$product]
    if (-not $e -or -not [string]$e.at) { return @{ product = $product; version = $version; checked = $false; error = $(if ($e) { [string]$e.error } else { '' }); count = 0; max = 0; ids = @(); items = @() } }
    # Judged once per product, version and answer (Home asks every minute; a product can have thousands of entries).
    if (-not $Global:App.CveFound) { $Global:App.CveFound = [hashtable]::Synchronized(@{}) }
    $memo = "$product|$version|$([string]$e.at)"
    $found = $Global:App.CveFound[$memo]
    if ($null -eq $found) {
        $found = @(Get-CveFindings -Items @($e.items) -Product $product -Version $version)
        if ($Global:App.CveFound.Count -gt 500) { $Global:App.CveFound.Clear() }
        $Global:App.CveFound[$memo] = $found
    }
    $found = @($found)
    return @{ product = $product; version = $version; checked = $true; at = [string]$e.at; error = [string]$e.error; nvdEmpty = ([int]$e.total -eq 0)
        count = $found.Count; max = $(if ($found.Count) { [double]$found[0].score } else { 0 }); ids = @($found | ForEach-Object { $_.id })
        items = @($found | Select-Object -First 10 | ForEach-Object { [ordered]@{ id = $_.id; score = $_.score; severity = $_.severity; text = $_.text } }) }
}

function Global:Get-WebCveReport {
    <#
      The nightly run's lines: each deployed app with a known vulnerability of CVSS 7 or more in the version devices
      get - 'cve' when it is new since the last run (kept in the reports folder), 'cve known' when it was said before.
    #>
    # -Software (2.80.35): the programs on devices (Get-WebSoftware's items) - one not in the catalog with a vulnerability
    # of CVSS 9 or more is said too.
    param([string]$ReportDir, [switch]$PlanOnly, [object[]]$Software = @())
    $out = New-Object System.Collections.Generic.List[object]
    $now = @{}
    foreach ($a in @((Read-WebCatalogRecords).Apps | Where-Object { $_.appId -and -not $_.retiringSince } | Sort-Object { [string]$_.appName })) {
        $c = Get-WebAppCves $a
        if (-not $c -or -not $c.checked -or -not $c.count -or [double]$c.max -lt 7) { continue }
        $high = @($c.items | Where-Object { [double]$_.score -ge 7 })
        $key = "$($a.appName)|$($c.version)"
        $now[$key] = @($high | ForEach-Object { $_.id })
        $out.Add([ordered]@{ app = [string]$a.appName; key = $key; ids = @($high | ForEach-Object { $_.id }); text = "$($c.version) has $(Format-Count $c.count 'known vulnerability') (NVD, $($c.product)) - highest CVSS $($c.max): $(@($high | Select-Object -First 4 | ForEach-Object { "$($_.id) ($($_.score))" }) -join ', ')$(if ($high.Count -gt 4) { ', ...' }). A newer version may fix them - its page lists them." })
    }
    foreach ($it in @($Software | Where-Object { $_ -and -not [string]$_.app -and $_.cve -and [double]$_.cve.max -ge 9 } | Sort-Object { [string]$_.name })) {
        $vs = @($it.cve.versions.Keys); $ids = @($vs | ForEach-Object { @($it.cve.versions[$_].ids) } | Select-Object -Unique)
        $key = "sw|$($it.name)"
        $now[$key] = @($ids)
        $out.Add([ordered]@{ app = [string]$it.name; key = $key; ids = $ids; text = "on $(Format-Count ([int]$it.cve.devices) 'device') in $(Format-Count $vs.Count 'version') with known vulnerabilities (NVD, $($it.cve.product)) - highest CVSS $($it.cve.max): $(@($ids | Select-Object -First 4) -join ', ')$(if ($ids.Count -gt 4) { ', ...' }). Not in the catalog - Devices > Software shows them (update it there, or remove it)." })
    }
    $file = Join-Path $ReportDir 'cve-known.json'
    $before = @{}
    if (Test-Path -LiteralPath $file) { try { $j = Get-Content -LiteralPath $file -Raw -Encoding UTF8 | ConvertFrom-Json; foreach ($p in $j.PSObject.Properties) { $before[$p.Name] = @($p.Value) } } catch { } }
    $lines = foreach ($o in $out) {
        $old = @($before[$o.key])
        $new = @($o.ids | Where-Object { $old -notcontains $_ })
        [ordered]@{ app = $o.app; outcome = $(if ($new.Count) { 'cve' } else { 'cve known' }); text = $o.text }
    }
    if (-not $PlanOnly) { try { Set-Content -LiteralPath $file -Value (ConvertTo-Json -InputObject $now -Depth 4) -Encoding UTF8 } catch { } }
    return @($lines)
}

# ---------------------------------------------------------------- one app's check before it is sent

function Global:Get-WebAppCheck {
    <#
      2.80.28: -Data.name's check before it is sent or released (Get-AppSendCheck) - detection, silent install, restart,
      install scope, dependencies, known problems, known vulnerabilities (a package to build again is said by the page).
      @{ ok; level; items; checked; cves }.
    #>
    param($Data)
    $catalog = Read-WebCatalogRecords
    $a = $catalog.Apps | Where-Object { $_.appName -eq [string]$Data.name } | Select-Object -First 1
    if (-not $a) { return @{ ok = $false; error = "No app called '$($Data.name)' in the catalog." } }
    $m = $a.metadata
    $wid = [string]$a.wingetId
    $kind = if ($a.office -and -not $wid) { 'office' } elseif ($wid -and (Test-StoreProductId $wid)) { 'store' } elseif ($wid) { 'winget' } elseif (($m -and $m.PSObject.Properties['starterId'] -and [string]$m.starterId) -or ($m -and [string]$m.installCommand -match '(?i)\.ps1\b|powershell')) { 'script' } else { 'package' }
    $facts = @{ Kind = $kind }
    $installer = $null
    if ($kind -in 'package', 'script') {
        if ($a.managedUpdates) { $facts.Detection = Test-VersionDetectionRule $(if ($m) { $m.detectionRule }) }
        try { $installer = Get-WebInstallerInfo $a.appName -SetupFile ([string]$a.setupFile) } catch { }
        if ($installer -and $installer.found) { $facts.Preflight = @(Get-ReleasePreflight -App $a -Installer $installer) }
        if ($kind -eq 'package') { $facts.Silent = Get-SilentInstallWarning -Command ([string]$(if ($m) { $m.installCommand })) -SetupFile ([string]$a.setupFile) }
    }
    if ($m) { $facts.Restart = [string]$m.deviceRestartBehavior }
    # 2.80.29: whether winget can install it for the whole device - from the nightly run's check (noscope.json), as Home
    # reads it: asked live, the winget manifest made the app's page wait. Not checked before a nightly run looked.
    if ($kind -eq 'winget') { $facts.Scope = Get-WebNightlyNoScope $a; if ($null -eq $facts.Scope) { $facts.Remove('Scope'); $facts.NoScopeCheck = $true } }
    $facts.Cycle = Find-DependencyCycle -Apps @($catalog.Apps)
    # Only a circle this app is in (sweep 2.80.32: by name, not part of one - "Git" isn't in "GitHub Desktop -> X").
    if ($facts.Cycle -and @(([string]$facts.Cycle) -split ' -> ') -notcontains [string]$a.appName) { $facts.Cycle = '' }
    $facts.Issues = Get-WebPackageIssueText $a
    $cves = Get-WebAppCves $a
    if ($cves -and $cves.checked) { $facts.Cves = @{ Count = $cves.count; Max = $cves.max; Ids = @($cves.ids) } }
    $facts.NoGroups = -not @(@($a.requiredFor) + @($a.availableFor) | Where-Object { ([string]$_).Trim() }).Count
    $r = Get-AppSendCheck -Facts $facts
    # Sweep 2.80.32: an own package has no NVD product until one is set - its page offers to set it (cveSettable).
    return @{ ok = $true; level = $r.Level; items = @($r.Items); checked = @($r.Checked); cves = $cves; cveOn = [bool]$Global:App.ReleasePolicy.CveCheck; cveSettable = ($kind -in 'package', 'script', 'winget') }
}

function Global:Get-WebCveUrgentFix {
    # 2.80.29: whether -Version of -App fixes a critical known vulnerability of the version devices have (Get-CveUrgentFix) - from the kept NVD answers; never when the check is off.
    param($App, [string]$Version)
    $none = @{ Urgent = $false; Ids = @(); Max = 0; Text = '' }
    try {
        if (-not ($Global:App.ReleasePolicy -and $Global:App.ReleasePolicy.CveCheck) -or -not $Version) { return $none }
        $cur = Get-WebAppCves $App
        if (-not $cur -or -not $cur.checked -or [double]$cur.max -lt 9) { return $none }
        $e = (Get-WebCveCache)[$cur.product]
        $all = @(Get-CveFindings -Items @($e.items) -Product $cur.product -Version ([string]$cur.version))
        $next = @(Get-CveFindings -Items @($e.items) -Product $cur.product -Version $Version)
        return (Get-CveUrgentFix -Current $all -Next $next)
    }
    catch { return $none }
}

function Global:Get-WebNightlyNoScope {
    <#
      2.80.29: the nightly run's word on whether winget can install -App for the whole device (noscope.json, version 2):
      its text when it can't, '' when it can (or it is sent as a package), $null when no nightly run has looked yet.
    #>
    param($App)
    if ([string]$App.delivery -eq 'package') { return '' }
    $f = Join-Path (Join-Path (Get-AppFolder -Kind Logs) 'reports') 'noscope.json'
    if (-not (Test-Path -LiteralPath $f)) { return $null }
    try { $raw = Get-Content -LiteralPath $f -Raw | ConvertFrom-Json } catch { return $null }
    $hit = @($raw | Where-Object { $_ -and [string]$_.app -eq [string]$App.appName -and [int]$_.v -ge 2 }) | Select-Object -First 1
    if ($hit) { return [string]$hit.text }
    return ''
}

function Global:Invoke-WebCveNow {
    # "Look up now" on an app's page: the NVD asked for this app's product at once (not waiting for the nightly run).
    param($Data)
    $a = (Read-WebCatalogRecords).Apps | Where-Object { $_.appName -eq [string]$Data.name } | Select-Object -First 1
    if (-not $a) { return @{ ok = $false; error = "No app called '$($Data.name)' in the catalog." } }
    $p = Get-CpeProduct $a
    if (-not $p) { return @{ ok = $false; error = "$($a.appName) has no NVD product to look up - set one (vendor:product) on its page." } }
    $cache = Get-WebCveCache
    try { $r = Read-WebNvdProduct -Product $p; $cache[$p] = [ordered]@{ at = [DateTime]::UtcNow.ToString('o'); total = [int]$r.total; error = ''; items = @($r.items) }; Save-WebCveCache -Products @($p) -From $cache }
    catch { return @{ ok = $false; error = "The NVD couldn't be asked: $(Get-InnermostErrorMessage $_.Exception)" } }
    return @{ ok = $true; cves = (Get-WebAppCves $a) }
}

# ---------------------------------------------------------------- the app registration's credentials

function Global:Get-WebAppCredentialCheck {
    # The app registration's certificates and secrets in Entra ID (Application.Read.All, optional): @{ Level; Text }, $null when it can't be read.
    $cid = [string]$Global:App.GraphClientId
    if (-not $cid -or $cid -notmatch '^[0-9a-fA-F-]{36}$') { return $null }
    $r = Invoke-WebGraph -Permission 'Application.Read.All' -Optional -Action { param($Graph) & $Graph "https://graph.microsoft.com/v1.0/applications(appId='$cid')?`$select=keyCredentials,passwordCredentials" }.GetNewClosure()
    if ($Global:App.MissingPermissions -and $Global:App.MissingPermissions.ContainsKey('Application.Read.All')) { $Global:App.MissingPermissions.Remove('Application.Read.All') }
    if (-not $r.ok -or -not $r.value) { return $null }
    $h = Get-AppCredentialHealth -KeyCredentials @($r.value.keyCredentials) -PasswordCredentials @($r.value.passwordCredentials) -Now (Get-Date)
    if (-not $h.Text) { return $null }
    return $h
}
