# ---------------------------------------------------------------- Google Chrome, fetched from Google
# "Google Chrome" in the starter set (2.65.0): Google's enterprise MSI (64-bit) from Google's download address, used
# only when signed by Google, installed silently for all users. Not through winget: Google replaces the MSI at the same
# address with each new Chrome, and winget's manifest follows hours to a day later - meanwhile every install failed with
# "installer hash mismatch" (0x8A150011). Found = Windows lists "Google Chrome". Chrome updates itself afterwards (its
# policies say how).
# Log: C:\ProgramData\Microsoft\IntuneManagementExtension\Logs\IntuneAppCatalog-GoogleChrome.log

function Get-DownloadTarget {
    return @{
        Name   = 'Google Chrome'
        Log    = 'GoogleChrome'
        Url    = 'https://dl.google.com/dl/chrome/install/googlechromestandaloneenterprise64.msi'
        File   = 'googlechromestandaloneenterprise64.msi'
        # The publisher's certificate: Google LLC.
        Signer = @('Google LLC')
    }
}

function Get-ChromeEntry {
    # Chrome for all users as Windows lists it - "Google Chrome" (not Beta, Dev or Canary, which have their own names).
    # Chrome's own entry first (sweep 2.65.3): the MSI's {GUID} entry has the same name but Google's encoded MSI version.
    return @(@(Get-DownloadArpEntries '^Google Chrome$') | Sort-Object { if ([string]$_.Uninstall -match '(?i)msiexec') { 1 } else { 0 } }) | Select-Object -First 1
}
function Test-AppInstalled { return [bool](Get-ChromeEntry) }
# 2.80.68: the higher of Windows' list and Google Update's version (pv) - Chrome updates itself and waits for a restart;
# the update it has staged counts, so the minimum version (winget's newest) doesn't make it "not installed" meanwhile.
function Get-AppVersion {
    $e = Get-ChromeEntry; $v = if ($e) { [string]$e.Version } else { '' }
    $pv = ''
    foreach ($k in 'HKLM:\SOFTWARE\WOW6432Node\Google\Update\Clients\{8A69D345-D564-463C-AFF1-A69D9E530F96}', 'HKLM:\SOFTWARE\Google\Update\Clients\{8A69D345-D564-463C-AFF1-A69D9E530F96}') {
        try { $x = [string](Get-ItemProperty -LiteralPath $k -Name pv -ErrorAction Stop).pv; if ($x) { $pv = $x; break } } catch { }
    }
    if (-not $pv) { return $v }
    if (-not $v) { return $(if ($e) { $pv } else { '' }) }
    try { if ([version]$pv -gt [version]$v) { return $pv } } catch { }
    return $v
}

function Install-App([string]$File) {
    # The MSI installed for the machine, quietly; an installed Chrome is upgraded in place.
    $code = Invoke-DownloadProcess (Join-Path $env:SystemRoot 'System32\msiexec.exe') "/i `"$File`" /qn /norestart" 30
    return $code
}

function Uninstall-App {
    $e = Get-ChromeEntry
    if (-not $e) { return 0 }
    # The MSI's own entry when there is one - uninstalled as the MSI it was installed as.
    $msi = @(Get-DownloadArpEntries '^Google Chrome$' | Where-Object { [string]$_.Uninstall -match '(?i)msiexec' }) | Select-Object -First 1
    if ($msi) { $e = $msi }
    Get-Process -Name 'chrome' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    $u = ([string]$e.Uninstall).Trim()
    # The MSI's own entry: MsiExec.exe /X{product code}.
    $m = [regex]::Match($u, '\{[0-9A-Fa-f\-]{36}\}')
    if ($u -match '(?i)msiexec' -and $m.Success) { return (Invoke-DownloadProcess (Join-Path $env:SystemRoot 'System32\msiexec.exe') "/x $($m.Value) /qn /norestart" 30) }
    # Chrome installed by its own setup: setup.exe --uninstall, for the machine, without asking.
    $file = if ($u.StartsWith('"')) { $u.Substring(1, $u.IndexOf('"', 1) - 1) } else { ($u -split ' --')[0].Trim() }
    if (-not $file -or -not (Test-Path -LiteralPath $file)) { Write-DownloadLog "  its uninstaller isn't there: $u"; return 1 }
    return (Invoke-DownloadProcess $file '--uninstall --system-level --force-uninstall' 30)
}
