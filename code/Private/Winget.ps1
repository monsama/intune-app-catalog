# Intune App Catalog & Deployment
# Copyright (C) 2026 Viktor Ljuca <https://monsama.ch>
# SPDX-License-Identifier: GPL-2.0-or-later

# winget, asked directly and waited for: search for a package, and check
# that a Winget ID still exists. No window code - the web interface calls
# these from a request, and the parsing is covered by CatalogLogic.Tests.ps1.

function Global:ConvertFrom-WingetSearchOutput {
    <#
      Pure: winget search's table as rows @{ Name; Id; Version; Source }.
      The columns are found from the header line's positions, since names
      contain spaces. No header (e.g. "No package found") means no rows.
    #>
    param([string]$Text)
    # A progress spinner overwrites itself with carriage returns: what counts of a line is after its last one.
    $lines = @(([string]$Text) -split "`r?`n" | ForEach-Object { ($_ -split "`r")[-1] } | Where-Object { $_.TrimEnd() -ne '' })
    $headerIdx = -1
    for ($i = 0; $i -lt $lines.Count; $i++) {
        # winget draws a progress spinner before the table; the header is
        # the line that names the columns.
        if ($lines[$i] -cmatch '(^|\s)Name\s+Id\s+Version') { $headerIdx = $i; break }
    }
    if ($headerIdx -ge 0) {
        $header = $lines[$headerIdx]
        $namePos = [Math]::Max(0, $header.IndexOf('Name'))
        $idPos = $header.IndexOf('Id', [Math]::Min($header.Length, $namePos + 4))
        $versionPos = $header.IndexOf('Version', [Math]::Max(0, $idPos))
        $matchPos = $header.IndexOf('Match', $versionPos)
        $sourcePos = $header.IndexOf('Source', $versionPos)
    }
    else {
        # Not English (Windows in another display language names the columns
        # "Name ID Version Quelle", ...): the header is the line over the
        # ----- rule, and its words are, in order, name, ID, version, then
        # match (only with five columns) and source.
        for ($i = 1; $i -lt $lines.Count; $i++) { if ($lines[$i] -match '^-{10,}\s*$') { $headerIdx = $i - 1; break } }
        if ($headerIdx -lt 0) { return @() }
        $header = ($lines[$headerIdx] -split "`r")[-1]
        $cols = @([regex]::Matches($header, '\S+') | ForEach-Object { $_.Index })
        if ($cols.Count -lt 3 -or $cols.Count -gt 5) { return @() }
        $namePos = $cols[0]; $idPos = $cols[1]; $versionPos = $cols[2]
        $matchPos = if ($cols.Count -eq 5) { $cols[3] } else { -1 }
        $sourcePos = if ($cols.Count -ge 4) { $cols[$cols.Count - 1] } else { -1 }
    }
    $rows = New-Object System.Collections.Generic.List[object]
    for ($i = $headerIdx + 1; $i -lt $lines.Count; $i++) {
        $line = $lines[$i]
        if ($line -match '^[\s-]+$') { continue }   # the ----- rule under the header
        if ($line.Length -le $idPos) { continue }
        $name = $line.Substring($namePos, $idPos - $namePos).Trim()
        $idEnd = if ($versionPos -gt $idPos -and $versionPos -le $line.Length) { $versionPos } else { $line.Length }
        $id = $line.Substring($idPos, $idEnd - $idPos).Trim()
        $versionEnd = if ($matchPos -gt $versionPos -and $matchPos -le $line.Length) { $matchPos }
            elseif ($sourcePos -gt $versionPos -and $sourcePos -le $line.Length) { $sourcePos }
            else { $line.Length }
        $version = if ($versionPos -ge 0 -and $versionPos -lt $line.Length) { $line.Substring($versionPos, [Math]::Max(0, $versionEnd - $versionPos)).Trim() } else { '' }
        $source = if ($sourcePos -ge 0 -and $sourcePos -lt $line.Length) { $line.Substring($sourcePos).Trim() } else { '' }
        # An ID never has spaces; a row that would give one is a wrapped or
        # truncated line, not a package.
        if ($name -and $id -and $id -notmatch '\s') { $rows.Add([pscustomobject]@{ Name = $name; Id = $id; Version = $version; Source = $source }) }
    }
    return $rows.ToArray()
}

function Global:Get-WingetShowVerdict {
    <#
      Pure: what winget show --exact said about one ID, as
      @{ Ok; Result } - the same wording the Checks window has always used
      ("NOT FOUND ..." is what Get-WingetFindings looks for).
    #>
    param([int]$ExitCode, [string]$StdOut, [string]$StdErr)
    # winget's words follow Windows' display language, so what decides is
    # its exit code and the "Name [Id]" line; the labels only add details
    # (ConvertFrom-WingetShowOutput knows them in several languages).
    $d = ConvertFrom-WingetShowOutput $StdOut
    if ($ExitCode -eq 0 -and ($d.Id -or $d.Version)) {
        $publisher = [string]$d.Publisher
        return @{ Ok = $true; Result = $(if ($publisher) { "Found ($publisher)" } else { 'Found' }); Version = [string]$d.Version }
    }
    # 0x8A150014 (APPINSTALLER_CLI_ERROR_NO_APPLICATIONS_FOUND) in any language.
    if ($ExitCode -eq -1978335212 -or $StdOut -match 'No package found' -or $StdErr -match 'No package found') {
        return @{ Ok = $false; Result = "NOT FOUND - winget doesn't know this ID any more" }
    }
    $first = @((([string]$StdOut) + "`n" + ([string]$StdErr)) -split "`r?`n" | Where-Object { $_.Trim() -and $_ -notmatch '^[\s\\|/-]+$' }) | Select-Object -First 1
    return @{ Ok = $false; Result = "Could not check (exit code $ExitCode): $first" }
}

function Global:ConvertTo-WindowsArgument {
    <#
      Pure: one argument quoted for a Windows command line, the way
      CommandLineToArgvW reads it back - always as one argument, whatever
      it holds. Backslashes before a quote (or the closing quote) are
      doubled, quotes are escaped; without that a search text ending in
      "\" would swallow the closing quote and run into the next argument.
    #>
    param([string]$Value)
    if ($null -eq $Value) { $Value = '' }
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append('"')
    $slashes = 0
    foreach ($c in $Value.ToCharArray()) {
        if ($c -eq '\') { $slashes++; continue }
        if ($c -eq '"') { [void]$sb.Append('\' * (2 * $slashes + 1)); [void]$sb.Append('"') }
        else { if ($slashes) { [void]$sb.Append('\' * $slashes) }; [void]$sb.Append($c) }
        $slashes = 0
    }
    if ($slashes) { [void]$sb.Append('\' * (2 * $slashes)) }
    [void]$sb.Append('"')
    return $sb.ToString()
}

function Global:Invoke-Winget {
    # Runs winget with -Arguments and waits (at most -TimeoutSeconds): @{ ExitCode; StdOut; StdErr }.
    param([string[]]$Arguments, [int]$TimeoutSeconds = 30)
    $cmd = Get-Command winget.exe -ErrorAction SilentlyContinue
    # Linux (the container): winget's source read without winget (WingetIndex.ps1).
    if (-not $cmd -and (Test-WingetIndexUsable)) { return (Invoke-WingetIndex -Arguments $Arguments) }
    if (-not $cmd) { throw "winget.exe isn't on this machine. It comes with the 'App Installer' package on Windows 10 and 11 - install that from the Microsoft Store." }
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $cmd.Source
    # Every argument quoted on its own (ConvertTo-WindowsArgument): a search
    # text is the user's, and must stay exactly one argument - never an option.
    $psi.Arguments = (@($Arguments | ForEach-Object { ConvertTo-WindowsArgument ([string]$_) }) -join ' ')
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8
    $proc = [System.Diagnostics.Process]::Start($psi)
    $out = $proc.StandardOutput.ReadToEndAsync()
    $err = $proc.StandardError.ReadToEndAsync()
    if (-not $proc.WaitForExit($TimeoutSeconds * 1000)) {
        try { $proc.Kill() } catch { }
        throw "winget didn't answer within $TimeoutSeconds seconds."
    }
    return @{ ExitCode = $proc.ExitCode; StdOut = $out.GetAwaiter().GetResult(); StdErr = $err.GetAwaiter().GetResult() }
}

function Global:Test-WingetClientModule {
    <#
      Is Microsoft's WinGet PowerShell module (Microsoft.WinGet.Client) here?
      It answers with objects, so nothing depends on Windows' display
      language. Looked for once per run; without it, winget.exe's text is
      read (in several languages). Never in test mode.
    #>
    if ($Global:App.TestGraph) { return $false }
    # Linux (the container): the index answers as the module would.
    if (Test-WingetIndexUsable) { return $true }
    if ($null -ne $Global:App.WingetClientModule) { return [bool]$Global:App.WingetClientModule }
    $ok = $false
    try {
        if (Get-Module -ListAvailable -Name Microsoft.WinGet.Client -ErrorAction SilentlyContinue) {
            Import-Module Microsoft.WinGet.Client -ErrorAction Stop -WarningAction SilentlyContinue
            $ok = [bool](Get-Command Find-WinGetPackage -ErrorAction SilentlyContinue)
        }
    }
    catch { $ok = $false }
    $Global:App.WingetClientModule = $ok
    return $ok
}

function Global:Find-WingetClientPackage {
    # Find-WinGetPackage as plain rows @{ Name; Id; Version; Source; Versions } ($null when the module can't answer - the caller then asks winget.exe).
    param([string]$Query, [string]$Id)
    if (-not (Test-WingetClientModule)) { return $null }
    # Found nothing is an empty list, not $null (2.38.123: that sent the search on to winget.exe, which the server hasn't).
    if (Test-WingetIndexUsable) { try { $r = @(Find-WingetIndexPackage -Query $Query -Id $Id); return , $r } catch { return $null } }
    try {
        $found = if ($Id) { @(Find-WinGetPackage -Id $Id -MatchOption EqualsCaseInsensitive -ErrorAction Stop) } else { @(Find-WinGetPackage -Query $Query -ErrorAction Stop) }
        $rows = New-Object System.Collections.Generic.List[object]
        foreach ($p in $found) {
            if (-not $p -or -not $p.Id) { continue }
            if ($Id -and [string]$p.Id -ne $Id) { continue }
            $rows.Add([pscustomobject]@{ Name = [string]$p.Name; Id = [string]$p.Id; Version = [string]$p.Version; Source = [string]$p.Source; Versions = @($p.AvailableVersions | ForEach-Object { [string]$_ } | Where-Object { $_ }) })
        }
        return , $rows.ToArray()
    }
    catch { return $null }
}

function Global:Find-WingetPackage {
    # winget search, as rows (ConvertFrom-WingetSearchOutput).
    param([string]$Query)
    $viaModule = Find-WingetClientPackage -Query $Query
    if ($null -ne $viaModule) { return @($viaModule | ForEach-Object { [pscustomobject]@{ Name = $_.Name; Id = $_.Id; Version = $_.Version; Source = $_.Source } }) }
    $r = Invoke-Winget -Arguments @('search', '--query', $Query, '--accept-source-agreements', '--disable-interactivity')
    $rows = @(ConvertFrom-WingetSearchOutput $r.StdOut)
    if ($r.ExitCode -ne 0 -and $rows.Count -eq 0 -and $r.ExitCode -ne -1978335212 -and $r.StdOut -notmatch 'No package found') {
        throw "winget search failed (exit code $($r.ExitCode)): $(([string]$r.StdErr).Trim())"
    }
    return $rows
}

function Global:Test-WingetPackageId {
    # Is this Winget ID still known to winget? @{ AppName; WingetId; Ok; Result } - a row Get-WingetFindings reads.
    param([string]$AppName, [string]$WingetId)
    $viaModule = Find-WingetClientPackage -Id $WingetId
    if ($null -ne $viaModule) {
        $hit = @($viaModule) | Select-Object -First 1
        if ($hit) { return [pscustomobject]@{ AppName = $AppName; WingetId = $WingetId; Ok = $true; Result = 'Found'; Version = [string]$hit.Version } }
        return [pscustomobject]@{ AppName = $AppName; WingetId = $WingetId; Ok = $false; Result = "NOT FOUND - winget doesn't know this ID any more"; Version = '' }
    }
    try {
        $r = Invoke-Winget -Arguments @('show', '--id', $WingetId, '--exact', '--accept-source-agreements', '--disable-interactivity')
        $v = Get-WingetShowVerdict -ExitCode $r.ExitCode -StdOut $r.StdOut -StdErr $r.StdErr
    }
    catch { $v = @{ Ok = $false; Result = "Could not check: $($_.Exception.Message)" } }
    return [pscustomobject]@{ AppName = $AppName; WingetId = $WingetId; Ok = [bool]$v.Ok; Result = [string]$v.Result; Version = [string]$v.Version }
}

function Global:Compare-AppVersionText {
    <#
      Pure: is version -Other newer (1), the same (0) or older (-1) than
      -Mine? Numbers are compared as numbers part by part (24.10 is newer
      than 24.9, at any length), other parts as text; a leading "v" is
      ignored, and a pre-release ("1.0-beta") is older than its release
      ("1.0"). No version of our own counts as older than any; $null when
      winget's is empty or either is "Unknown".
    #>
    param([string]$Mine, [string]$Other)
    # "+build" and a trailing "(x64)" aren't part of the version (2.73.0).
    # The build ("+5", "(31030)") apart - it decides only when the rest is the same (sweep 2.74.0).
    $ba = [regex]::Match(([string]$Mine).Trim(), '(?:\+([^\s(]+))?\s*(?:\(([^)]*)\))?\s*$'); $bb = [regex]::Match(([string]$Other).Trim(), '(?:\+([^\s(]+))?\s*(?:\(([^)]*)\))?\s*$')
    $buildA = ($ba.Groups[1].Value + ' ' + $ba.Groups[2].Value).Trim(); $buildB = ($bb.Groups[1].Value + ' ' + $bb.Groups[2].Value).Trim()
    # "4, 75, 0, 0" is 4.75.0.0 (sweep 2.79.0).
    $Mine = ([string]$Mine) -replace ',\s*', '.'; $Other = ([string]$Other) -replace ',\s*', '.'
    $a = ([string]$Mine).Trim() -replace '\s*\([^)]*\)\s*$', '' -replace '\+.*$', '' -replace '^[vV](?=\d)', ''; $b = ([string]$Other).Trim() -replace '\s*\([^)]*\)\s*$', '' -replace '\+.*$', '' -replace '^[vV](?=\d)', ''
    if (-not $b -or $a -eq 'Unknown' -or $b -eq 'Unknown') { return $null }
    if (-not $a) { return 1 }
    $pa = @($a -split '[.\-+_ ]' | Where-Object { $_ -ne '' }); $pb = @($b -split '[.\-+_ ]' | Where-Object { $_ -ne '' })
    for ($i = 0; $i -lt [Math]::Max($pa.Count, $pb.Count); $i++) {
        $x = if ($i -lt $pa.Count) { $pa[$i] } else { $null }
        $y = if ($i -lt $pb.Count) { $pb[$i] } else { $null }
        # One side has run out: a further number (1.0 vs 1.0.1) is newer, a further word (1.0 vs 1.0-beta) is a pre-release - older.
        if ($null -eq $x) { if ($y -match '^\d+$') { if ($y.TrimStart('0')) { return 1 } else { continue } } else { return -1 } }
        if ($null -eq $y) { if ($x -match '^\d+$') { if ($x.TrimStart('0')) { return -1 } else { continue } } else { return 1 } }
        if ($x -match '^\d+$' -and $y -match '^\d+$') {
            # As digit strings (leading zeros dropped, then length, then
            # digits): any length, where [decimal] would overflow.
            $xs = $x.TrimStart('0'); $ys = $y.TrimStart('0')
            if ($xs.Length -ne $ys.Length) { return [Math]::Sign($ys.Length - $xs.Length) }
            $c = [string]::CompareOrdinal($ys, $xs)
            if ($c) { return [Math]::Sign($c) }
        }
        # Both start with a number ("1w", "02a", sweep 2.74.0): by the number, then a letter after it is later ("1.1.1w"
        # after "1.1.1"). A number is newer than a word (2.73.0: "2.0.rc1" counted as newer than "2.0.5").
        elseif ($x -match '^\d' -and $y -match '^\d') {
            $xn = [regex]::Match($x, '^\d+').Value.TrimStart('0'); $yn = [regex]::Match($y, '^\d+').Value.TrimStart('0')
            if ($xn.Length -ne $yn.Length) { return [Math]::Sign($yn.Length - $xn.Length) }
            $c = [string]::CompareOrdinal($yn, $xn); if ($c) { return [Math]::Sign($c) }
            # A pre-release written onto the number ("0b5", "0rc1", sweep 2.79.0) is older than the number alone.
            $sx = $x.Substring([regex]::Match($x, '^\d+').Length).ToLowerInvariant(); $sy = $y.Substring([regex]::Match($y, '^\d+').Length).ToLowerInvariant()
            $isPre = { param($t) $t -match '^(alpha|beta|rc|pre|preview|dev)\d*$|^[ab]\d+$' }
            if (-not $sx -and (& $isPre $sy)) { return -1 }
            if (-not $sy -and (& $isPre $sx)) { return 1 }
            $c = [string]::CompareOrdinal($sy, $sx); if ($c) { return [Math]::Sign($c) }
        }
        elseif ($x -match '^\d') { return -1 }
        elseif ($y -match '^\d') { return 1 }
        elseif ($x -ne $y) { return [Math]::Sign([string]::CompareOrdinal($y.ToLowerInvariant(), $x.ToLowerInvariant())) }
    }
    if ($buildA -ne $buildB -and $buildA -match '\d' -and $buildB -match '\d') { return (Compare-AppVersionText $buildA $buildB) }
    return 0
}
