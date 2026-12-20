# ---------------------------------------------------------------- Intune App Catalog: Windows desktop wallpaper
# "Windows desktop wallpaper" in the starter set (2.60.0 - before, part of Windows desktop defaults): the desktop
# background of a new PC, and its lock screen picture.
#   Desktop    - the picture in this app's packages folder (wallpaper.jpg / .png / .bmp), filling the screen - else
#                solid black.
#   Lock screen- the same picture (Windows Enterprise and Education - on Pro it is Windows' own picture).
# A default, not a rule: it goes into the default profile (everyone who signs in for the first time) and into the
# profiles already on the PC (after they sign in again) - each user can change it afterwards. Another picture: put it
# in the packages folder, then "Apply again on all PCs..." on its page (one more $RolloutRound, built and sent) - new
# users get it then; for the profiles already on the PC too (overwriting a picture their users chose), set $OverwriteUsers = $true.
# Log: C:\ProgramData\Microsoft\IntuneManagementExtension\Logs\IntuneAppCatalog-WindowsWallpaper.log

$SettingsVersion = '1'
$SetupName = 'Windows desktop wallpaper'
$MarkerKey = 'HKLM:\SOFTWARE\IntuneAppCatalog\Setup\WindowsWallpaper'
$LogName = 'WindowsWallpaper'
# 2.80.31: a higher $SettingsVersion sets the PC and the default profile (new users) again - the profiles already on the
# PC only the first time, so what their users changed since stays. $true: those profiles get it again too.
$OverwriteUsers = $false
# 2.80.47: it runs once per PC - a newer version of this script (Update scripts) doesn't run it again where it ran.
# One more round runs it once more on every PC (the PC and new users; the users already there with $OverwriteUsers):
# raised by "Apply again on all PCs..." on its page (here and in the detection script alike).
$RolloutRound = 1
# Only a whole number from 1 up counts - anything else typed here is round 1.
if ($RolloutRound -isnot [int] -or $RolloutRound -lt 1) { $RolloutRound = 1 }
# Only $true overwrites - anything else typed here counts as off.
if ($OverwriteUsers -isnot [bool]) { $OverwriteUsers = $false }
# Common.ps1 below reads these four - all of them must be set.
if (-not ($SettingsVersion -and $SetupName -and $MarkerKey -and $LogName)) { exit 1 }
$LockScreenKey = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\PersonalizationCSP'

function Get-SetupWallpaper {
    # The picture put in this app's packages folder (any name starting with "wallpaper"), copied where every user can
    # read it. $null: none - the desktop is then solid black.
    $pic = @(Get-ChildItem -LiteralPath $PSScriptRoot -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^wallpaper.*\.(jpe?g|png|bmp)$' } | Sort-Object Name) | Select-Object -First 1
    if (-not $pic) { return $null }
    $dir = Join-Path $env:SystemRoot 'Web\Wallpaper\IntuneAppCatalog'
    [void](New-Item -ItemType Directory -Path $dir -Force)
    $dest = Join-Path $dir ('wallpaper' + $pic.Extension.ToLowerInvariant())
    Copy-Item -LiteralPath $pic.FullName -Destination $dest -Force
    return $dest
}

function Set-SetupUserDefaults([string]$Root, $Context) {
    # The background of one profile (Registry::HKEY_USERS\<the profile>): the picture, filling the screen - or solid black.
    $cv = "$Root\Software\Microsoft\Windows\CurrentVersion"
    if ($Context) {
        [void](Set-SetupValue "$Root\Control Panel\Desktop" 'Wallpaper' $Context 'String')
        [void](Set-SetupValue "$Root\Control Panel\Desktop" 'WallpaperStyle' '10' 'String')
        [void](Set-SetupValue "$Root\Control Panel\Desktop" 'TileWallpaper' '0' 'String')
        [void](Set-SetupValue "$cv\Explorer\Wallpapers" 'BackgroundType' 0)
    }
    else {
        [void](Set-SetupValue "$Root\Control Panel\Desktop" 'Wallpaper' '' 'String')
        [void](Set-SetupValue "$Root\Control Panel\Colors" 'Background' '0 0 0' 'String')
        [void](Set-SetupValue "$cv\Explorer\Wallpapers" 'BackgroundType' 1)
    }
}

function Invoke-SetupMachine {
    # The picture copied for every user, and the lock screen's (Windows Enterprise and Education read it; Pro shows
    # Windows' own picture). Gives back the picture's path for each profile - $null: solid black.
    $wallpaper = $null
    try { $wallpaper = Get-SetupWallpaper } catch { Write-SetupLog "  the picture couldn't be copied: $($_.Exception.Message) - solid black instead" }
    Write-SetupLog $(if ($wallpaper) { "  background: $wallpaper" } else { '  background: solid black (no wallpaper.* in the packages folder)' })
    if ($wallpaper) {
        # Said in the log (2.67.0): on Pro or Home the lock screen keeps Windows' own picture - not a failure.
        $edition = ''; try { $edition = [string](Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -Name EditionID -ErrorAction Stop).EditionID } catch { $edition = '' }
        if ($edition -and $edition -notmatch '(?i)^(Enterprise|Education|ServerRdsh|IoTEnterprise)') { Write-SetupLog "  lock screen: not set by Windows on $edition - only Enterprise and Education read the picture; the desktop has it." }
        [void](Set-SetupValue $LockScreenKey 'LockScreenImagePath' $wallpaper 'String')
        [void](Set-SetupValue $LockScreenKey 'LockScreenImageUrl' $wallpaper 'String')
        [void](Set-SetupValue $LockScreenKey 'LockScreenImageStatus' 1)
    }
    return $wallpaper
}

function Remove-SetupMachine {
    # The lock screen picture goes; each user's background stays as it is now.
    foreach ($n in 'LockScreenImagePath', 'LockScreenImageUrl', 'LockScreenImageStatus') { Remove-ItemProperty -LiteralPath $LockScreenKey -Name $n -ErrorAction SilentlyContinue }
}
