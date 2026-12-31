function Get-CleanupTargets {
    # What "Remove Cortex XDR" removes (2.80.81): Palo Alto Networks' Cortex XDR agent (and its earlier name, Traps), an
    # MSI removed with its uninstall password - Cortex XDR refuses any removal without it. The password isn't in this
    # script (it is the detection rule too, readable in Intune): it is the file uninstall-password.txt in this app's
    # packages folder - set on its page (Uninstall password...), then Build package. Edit the list here and in the
    # detection rule alike.
    return @{
        Name     = 'CortexXDR'
        Programs = @(
            @{ Name = 'Cortex XDR*'; Publisher = '*Palo Alto*'; Password = 'uninstall-password.txt'; Minutes = 30 }
            @{ Name = 'Traps*'; Publisher = '*Palo Alto*'; Password = 'uninstall-password.txt'; Minutes = 30 }
        )
        Packages     = @()
        Keep         = @()
        KeepPackages = @()
    }
}

# 2.80.83: Cortex XDR 9 refuses msiexec while its tamper protection is on ("Error 29000 ... Anti-Tampering is enabled"),
# before it looks at UNINSTALL_PASSWORD. Its own tool turns it off with the same password: cytool protect disable asks
# for it - given on its input, never on its command line or in the log. Common.ps1 calls these two.
function Get-CortexCytool {
    foreach ($d in @($env:ProgramFiles, ${env:ProgramFiles(x86)})) {
        if (-not $d) { continue }
        $p = Join-Path $d 'Palo Alto Networks\Traps\cytool.exe'
        if (Test-Path -LiteralPath $p) { return $p }
    }
    return ''
}

function Invoke-CortexCytool([string]$Exe, [string]$Arguments, [string]$StdIn = '', [int]$Seconds = 120) {
    try {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = $Exe; $psi.Arguments = $Arguments; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
        $psi.RedirectStandardInput = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
        $p = [System.Diagnostics.Process]::Start($psi)
        $out = $p.StandardOutput.ReadToEndAsync(); $err = $p.StandardError.ReadToEndAsync()
        if ($StdIn) { $p.StandardInput.WriteLine($StdIn) }
        $p.StandardInput.Close()
        if (-not $p.WaitForExit($Seconds * 1000)) { try { $p.Kill() } catch { $null = $_ }; return @{ Code = 1460; Out = "stopped after $Seconds seconds" } }
        return @{ Code = [int]$p.ExitCode; Out = [string]$out.Result + [string]$err.Result }
    }
    catch { return @{ Code = 1; Out = "could not start: $($_.Exception.Message)" } }
}

# cytool's own words, into the log - without the password, without blank lines and its prompt's echo.
function Write-CortexCytoolOutput([string]$Out, [string]$Password) {
    foreach ($l in @($Out -split "`r?`n")) {
        $t = $l.Trim(); if (-not $t) { continue }
        if ($Password) { $t = $t.Replace($Password, '********') }
        Write-CleanupLog "    $t"
    }
}

function Invoke-CleanupUnlock($Entry, [string]$Password) {
    $null = $Entry
    $exe = Get-CortexCytool
    # Traps and older agents: no cytool where it would be - msiexec with the password alone, as before.
    if (-not $exe) { Write-CleanupLog '  cytool.exe not found - removing with the password alone'; return $true }
    Write-CleanupLog "  turning off its tamper protection first: $exe protect disable (the password on its input)"
    $r = Invoke-CortexCytool $exe 'protect disable' $Password
    Write-CortexCytoolOutput $r.Out $Password
    $q = Invoke-CortexCytool $exe 'protect query'
    Write-CleanupLog '  cytool protect query:'
    Write-CortexCytoolOutput $q.Out $Password
    # Its table: Protection | Mode | State - any State still Enabled, it kept it on.
    $on = @(@($q.Out -split "`r?`n") | Where-Object { $_ -match '(?i)^\s*\S+\s+\S+\s+Enabled\s*$' })
    if ($on.Count -or $q.Out -notmatch '(?i)Disabled') {
        Write-CleanupLog "  Cortex XDR kept its tamper protection on (exit code $($r.Code)) - the password is likely wrong: check it on the app's page (it is the one of the devices' Agent Settings profile in Cortex XDR), Build package and send it. Nothing else was tried."
        return $false
    }
    Write-CleanupLog '  tamper protection is off'
    return $true
}

function Invoke-CleanupRelock($Entry, [string]$Password) {
    $null = $Entry
    $exe = Get-CortexCytool
    if (-not $exe) { return }
    Write-CleanupLog '  not removed - turning its tamper protection back on: cytool protect enable'
    $r = Invoke-CortexCytool $exe 'protect enable' $Password
    Write-CortexCytoolOutput $r.Out $Password
}
