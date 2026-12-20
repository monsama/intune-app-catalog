# ---------------------------------------------------------------- Intune App Catalog: Windows desktop defaults
# "Windows desktop defaults" in the starter set (2.38.77): how a new PC looks the first time someone signs in.
#   Taskbar    - only File Explorer and Edge pinned (new profiles); search as an icon; no Widgets, Task view, Chat or
#                Copilot button; aligned left.
#   Desktop    - no shortcuts on the shared desktop; This PC and the Recycle Bin shown; Edge doesn't put its shortcut back.
#   Look       - dark mode for Windows and apps.
#   Explorer   - file name extensions shown (2.80.23).
#   Lock screen- no Windows spotlight, no "fun facts, tips, tricks".
#   Suggestions- no tips, suggestions, "finish setting up" pages or apps installed by Windows on its own.
# The wallpaper and the lock screen picture are their own app since 2.60.0: Windows desktop wallpaper.
# Defaults, not rules: they go into the default profile (everyone who signs in for the first time) and into the
# profiles already on the PC (after they sign in again) - each user can change them afterwards. Only Edge's desktop
# shortcut is held back by a policy. A new $SettingsVersion applies them on new PCs - on PCs set up before only with
# one more $RolloutRound (2.80.47: "Apply again on all PCs..." on its page).
# Log: C:\ProgramData\Microsoft\IntuneManagementExtension\Logs\IntuneAppCatalog-WindowsDesktopDefaults.log

$SettingsVersion = '1'
$SetupName = 'Windows desktop defaults'
$MarkerKey = 'HKLM:\SOFTWARE\IntuneAppCatalog\Setup\WindowsDesktopDefaults'
$LogName = 'WindowsDesktopDefaults'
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

function Set-SetupUserDefaults([string]$Root, $Context) {
    # Everything that is per user, under one profile's registry root (Registry::HKEY_USERS\<the profile>).
    $cv = "$Root\Software\Microsoft\Windows\CurrentVersion"
    # Dark mode.
    [void](Set-SetupValue "$cv\Themes\Personalize" 'AppsUseLightTheme' 0)
    [void](Set-SetupValue "$cv\Themes\Personalize" 'SystemUsesLightTheme' 0)
    # Taskbar: aligned left, search as an icon, no Task view / Widgets / Chat / Copilot buttons.
    $adv = "$cv\Explorer\Advanced"
    [void](Set-SetupValue $adv 'TaskbarAl' 0)
    [void](Set-SetupValue $adv 'ShowTaskViewButton' 0)
    [void](Set-SetupValue $adv 'TaskbarMn' 0)
    [void](Set-SetupValue $adv 'ShowCopilotButton' 0)
    [void](Set-SetupValue $adv 'TaskbarDa' 0 -Protected 'Widgets button: Windows protects it in profiles already used - left as it is there (new profiles get it off; each user can turn it off in the taskbar settings).')
    [void](Set-SetupValue "$cv\Search" 'SearchboxTaskbarMode' 1)
    # File Explorer shows file name extensions (2.80.23) - "Rechnung.pdf.exe" isn't taken for a PDF. Not a new
    # $SettingsVersion: PCs set up already keep what they have (the other defaults would come back there too).
    [void](Set-SetupValue $adv 'HideFileExt' 0)
    # Desktop: This PC and the Recycle Bin shown.
    foreach ($view in 'NewStartPanel', 'ClassicStartMenu') {
        $k = "$cv\Explorer\HideDesktopIcons\$view"
        [void](Set-SetupValue $k '{20D04FE0-3AEA-1069-A2D8-08002B30309D}' 0)
        [void](Set-SetupValue $k '{645FF040-5081-101B-9F08-00AA002F954E}' 0)
    }
    # Lock screen without Windows spotlight and its "fun facts, tips, tricks"; no tips, suggestions, welcome pages or
    # apps Windows installs on its own.
    $cdm = "$cv\ContentDeliveryManager"
    foreach ($n in 'RotatingLockScreenEnabled', 'RotatingLockScreenOverlayEnabled', 'SubscribedContent-338387Enabled', 'SubscribedContent-338388Enabled',
        'SubscribedContent-338389Enabled', 'SubscribedContent-310093Enabled', 'SubscribedContent-353694Enabled', 'SubscribedContent-353696Enabled',
        'SubscribedContent-353698Enabled', 'SystemPaneSuggestionsEnabled', 'SoftLandingEnabled', 'SilentInstalledAppsEnabled', 'OemPreInstalledAppsEnabled',
        'PreInstalledAppsEnabled', 'PreInstalledAppsEverEnabled', 'FeatureManagementEnabled') { [void](Set-SetupValue $cdm $n 0) }
    [void](Set-SetupValue "$cv\UserProfileEngagement" 'ScoobeSystemSettingEnabled' 0)
}

function Set-SetupTaskbarLayout {
    # Only File Explorer and Edge pinned - for every profile made from now on (Windows reads it at the first sign-in).
    $dir = Join-Path $env:SystemDrive 'Users\Default\AppData\Local\Microsoft\Windows\Shell'
    [void](New-Item -ItemType Directory -Path $dir -Force)
    $xml = @'
<?xml version="1.0" encoding="utf-8"?>
<LayoutModificationTemplate xmlns="http://schemas.microsoft.com/Start/2014/LayoutModification" xmlns:defaultlayout="http://schemas.microsoft.com/Start/2014/FullDefaultLayout" xmlns:start="http://schemas.microsoft.com/Start/2014/StartLayout" xmlns:taskbar="http://schemas.microsoft.com/Start/2014/TaskbarLayout" Version="1">
  <CustomTaskbarLayoutCollection PinListPlacement="Replace">
    <defaultlayout:TaskbarLayout>
      <taskbar:TaskbarPinList>
        <taskbar:DesktopApp DesktopApplicationID="Microsoft.Windows.Explorer" />
        <taskbar:DesktopApp DesktopApplicationID="MSEdge" />
      </taskbar:TaskbarPinList>
    </defaultlayout:TaskbarLayout>
  </CustomTaskbarLayoutCollection>
</LayoutModificationTemplate>
'@
    Set-Content -LiteralPath (Join-Path $dir 'LayoutModification.xml') -Value $xml -Encoding UTF8
}

function Invoke-SetupMachine {
    # What is for the whole PC: Edge's desktop shortcut, the taskbar's pins for new profiles, the shared desktop's shortcuts.
    # Edge doesn't put its desktop shortcut back when it updates.
    [void](Set-SetupValue 'HKLM:\SOFTWARE\Policies\Microsoft\EdgeUpdate' 'CreateDesktopShortcutDefault' 0)

    # The taskbar's pins for new profiles.
    try { Set-SetupTaskbarLayout; Write-SetupLog '  taskbar: File Explorer and Edge for new profiles' } catch { Write-SetupLog "  taskbar layout not written: $($_.Exception.Message)" }

    # No shortcuts on the shared desktop (installers put theirs there) and in the default profile's - except the ones kept
    # on purpose (2.38.86): TeamViewer and QuickSupport, which support asks users to start. Names; * is a wildcard.
    $keepOnDesktop = @('TeamViewer*')
    foreach ($desk in @((Join-Path $env:PUBLIC 'Desktop'), (Join-Path $env:SystemDrive 'Users\Default\Desktop'))) {
        foreach ($lnk in @(Get-ChildItem -LiteralPath $desk -File -Force -ErrorAction SilentlyContinue | Where-Object { $_.Extension -in '.lnk', '.url' })) {
            if (@($keepOnDesktop | Where-Object { $lnk.BaseName -like $_ }).Count) { Write-SetupLog "  kept on the desktop: $($lnk.Name)"; continue }
            try { Remove-Item -LiteralPath $lnk.FullName -Force -ErrorAction Stop; Write-SetupLog "  removed from the desktop: $($lnk.Name)" } catch { Write-SetupLog "  not removed: $($lnk.FullName) ($($_.Exception.Message))" }
        }
    }
    return $null
}

function Remove-SetupMachine {
    Remove-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Policies\Microsoft\EdgeUpdate' -Name 'CreateDesktopShortcutDefault' -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath (Join-Path $env:SystemDrive 'Users\Default\AppData\Local\Microsoft\Windows\Shell\LayoutModification.xml') -Force -ErrorAction SilentlyContinue
}
