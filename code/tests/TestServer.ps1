<#
    Starts the app's web server for a test the way the container runs it (2.80.76: the server version is the only one):
    server mode on a free port of 127.0.0.1, a throw-away admin password, signed in - the test gets the address and the
    session's token, as the start token was before. Stop-IcaTestServer ends the process (the server version has no Quit).
    Dot-source it: . (Join-Path $PSScriptRoot 'TestServer.ps1')
#>

function Get-TestFreePort {
    $l = New-Object System.Net.Sockets.TcpListener ([System.Net.IPAddress]::Loopback, 0)
    $l.Start(); try { return ([System.Net.IPEndPoint]$l.LocalEndpoint).Port } finally { $l.Stop() }
}

function Start-IcaTestServer {
    <#
      -HostExe: the PowerShell to run it with; -Entry: IntuneDeployment.ps1; -OutFile: its console output; -ExtraArgs:
      more arguments. @{ Proc; Url (http://127.0.0.1:<port>); Token; Password; Port } - Url is $null when it didn't start
      (Proc and the output say why).
    #>
    param([string]$HostExe, [string]$Entry, [string]$OutFile, [string[]]$ExtraArgs = @(), [int]$TimeoutSeconds = 90)
    $port = Get-TestFreePort
    $pw = 'test-' + [guid]::NewGuid().ToString('N')
    $pwFile = Join-Path ([System.IO.Path]::GetTempPath()) ("ica-test-pw-" + [guid]::NewGuid().ToString('N') + '.txt')
    [System.IO.File]::WriteAllText($pwFile, $pw)
    # The child takes these from this process.
    $env:ICA_SERVER = '1'; $env:ICA_PORT = [string]$port; $env:ICA_ADMIN_PASSWORD_FILE = $pwFile; $env:ICA_HOST = 'apps.test'; $env:ICA_ALLOW_HTTP = '1'
    $startArgs = @{
        FilePath               = $HostExe
        ArgumentList           = @('-NoLogo', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$Entry`"") + @($ExtraArgs)
        RedirectStandardOutput = $OutFile
        PassThru               = $true
    }
    $proc = Start-Process @startArgs
    $url = "http://127.0.0.1:$port"; $token = $null
    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    while (-not $token -and (Get-Date) -lt $deadline -and -not $proc.HasExited) {
        Start-Sleep -Milliseconds 500
        try {
            $r = Invoke-RestMethod -Uri "$url/api/login" -Method Post -ContentType 'application/json' -Body (@{ password = $pw } | ConvertTo-Json -Compress) -TimeoutSec 10
            if ($r.ok -and $r.token) { $token = [string]$r.token }
        }
        catch { $null = $_ }
    }
    Remove-Item -LiteralPath $pwFile -Force -ErrorAction SilentlyContinue
    return @{ Proc = $proc; Url = $(if ($token) { $url } else { $null }); Token = $token; Password = $pw; Port = $port }
}

function Stop-IcaTestServer {
    param($Proc)
    if ($Proc -and -not $Proc.HasExited) { try { Stop-Process -Id $Proc.Id -Force -ErrorAction Stop } catch { $null = $_ }; try { [void]$Proc.WaitForExit(15000) } catch { $null = $_ } }
}
