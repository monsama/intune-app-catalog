function Get-CleanupTargets {
    # What "Remove preinstalled vendor apps - Lenovo" removes (2.38.58). McAfee's suite is "Remove McAfee"'s now (2.65.0) -
    # an app of its own for every vendor, with McAfee's removal tool; WebAdvisor still goes here. Name and Publisher take * as a wildcard;
    # Publisher may list several. Programs are removed in this order. Edit it here and in the detection rule alike.
    return @{
        Name     = 'Lenovo'
        Programs = @(
            # Older versions are "McAfee WebAdvisor", newer ones "WebAdvisor by McAfee" (2.38.80: that one was missed).
            # Its uninstaller takes /s - with /S it shows a survey and waits for ever as SYSTEM (2.38.91).
            @{ Name = '*WebAdvisor*'; Publisher = '*McAfee*'; Switches = '/s'; Minutes = 5 }
            @{ Name = 'Lenovo Now*'; Publisher = '*Lenovo*' }
            # Its uninstaller (Electron) hung as SYSTEM (2.38.78): 5 minutes, then removed by hand.
            @{ Name = 'Lenovo AI Now*'; Publisher = '*Lenovo*'; Minutes = 5; Force = $true }
            @{ Name = 'AI Now*'; Publisher = '*Lenovo*'; Minutes = 5; Force = $true }
            # 2.65.1: Lenovo Qira, Lenovo's AI assistant ("Lenovo Qira 1.4", its uninstaller "Lenovo Qira Uninstall.exe" - an
            # Electron app like AI Now): 5 minutes, then removed by hand.
            @{ Name = 'Lenovo Qira*'; Publisher = '*Lenovo*'; Minutes = 5; Force = $true }
            @{ Name = 'Qira*'; Publisher = '*Lenovo*'; Minutes = 5; Force = $true }
            @{ Name = 'Lenovo Smart Meeting*'; Publisher = '*Lenovo*' }
            @{ Name = 'Smart Connect*'; Publisher = @('*Motorola*', '*Lenovo*') }
            @{ Name = 'Motorola Smart Connect*'; Publisher = '' }
        )
        # Store apps by package name (Lenovo's start with E046963F.; McAfee's is "Remove McAfee"'s).
        # 2.65.1: and Smart Meeting's Store app (E0469640.LenovoSmartCommunication), which stayed when its components went.
        # Adobe Express / Photoshop Express (2.65.1), which Lenovo PCs come with as Store apps (AdobeSystemsIncorporated.*).
        Packages = @('*AdobeExpress*', '*AdobePhotoshopExpress*', '*LenovoSmartCommunication*', '*Qira*', '*LenovoNow*', '*AINow*', '*SmartMeeting*', '*SmartConnect*')
        # Never removed, even when a pattern above matches.
        Keep         = @('Lenovo Vantage*', 'Lenovo System Update*', 'Lenovo Commercial Vantage*')
        KeepPackages = @('*LenovoCompanion*', '*LenovoSettings*', '*LenovoCommercialVantage*')
        # 2.65.1: no new software offered - Lenovo's app promotion and messaging plug-ins blocked by policy (Lenovo's own
        # switch for its ImController), and the tasks that show Lenovo Now and Vantage's messages turned off.
        # Vantage, System Update and the drivers' plug-ins keep working.
        # Applied once per version of these settings - raise it when they change (2.65.3).
        # 2 (2.74.0): version 1 removed the two blocks instead of setting them - applied again, right this time.
        SettingsVersion = '2'
        Policies = @(
            @{ Path = 'HKLM:\SOFTWARE\Policies\Lenovo\ImController\Plugins\LenovoAppPromotionPlugin'; Name = 'Imc-Block'; Value = 1 }
            @{ Path = 'HKLM:\SOFTWARE\Policies\Lenovo\ImController\Plugins\GenericMessagingPlugin'; Name = 'Imc-Block'; Value = 1 }
            # Driver and BIOS updates must work: System Update's plug-in is never left blocked (a block set elsewhere is taken off).
            @{ Path = 'HKLM:\SOFTWARE\Policies\Lenovo\ImController\Plugins\LenovoSystemUpdatePlugin'; Name = 'Imc-Block'; Remove = $true }
        )
        DisableTasks = @('\Lenovo\Vantage\Schedule\GenericMessagingAddin', '\Lenovo\Vantage\Schedule\GenericMessagingAddin_Pulsation',
            '\Lenovo\LenovoNowLauncher', '\Lenovo\LenovoNowQuarterlyLaunch', '\Lenovo\LenovoNowTask',
            # Lenovo's "fix your PC" notification after setup - a pop-up, nothing it needs.
            '\Lenovo\LenovoMachineFixUser_OOBE_AUTO_Notification')
        # McAfee's suite: "Remove McAfee" (2.65.0).
        McAfeeTool = $false
        NoUninstaller = @()
    }
}
