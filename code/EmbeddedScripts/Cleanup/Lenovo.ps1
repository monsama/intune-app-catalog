function Get-CleanupTargets {
    # What "Remove preinstalled vendor apps - Lenovo" removes (2.38.58). Name and Publisher take * as a wildcard;
    # Publisher may list several. Programs are removed in this order. Edit it here and in the detection rule alike.
    return @{
        Name     = 'Lenovo'
        Programs = @(
            # Older versions are "McAfee WebAdvisor", newer ones "WebAdvisor by McAfee" (2.38.80: that one was missed).
            # Its uninstaller takes /s - with /S it shows a survey and waits for ever as SYSTEM (2.38.91).
            @{ Name = '*WebAdvisor*'; Publisher = '*McAfee*'; Switches = '/s'; Minutes = 5 }
            @{ Name = 'McAfee*'; Publisher = '*McAfee*' }
            @{ Name = 'Lenovo Now*'; Publisher = '*Lenovo*' }
            # Its uninstaller (Electron) hung as SYSTEM (2.38.78): 5 minutes, then removed by hand.
            @{ Name = 'Lenovo AI Now*'; Publisher = '*Lenovo*'; Minutes = 5; Force = $true }
            @{ Name = 'AI Now*'; Publisher = '*Lenovo*'; Minutes = 5; Force = $true }
            @{ Name = 'Lenovo Smart Meeting*'; Publisher = '*Lenovo*' }
            @{ Name = 'Smart Connect*'; Publisher = @('*Motorola*', '*Lenovo*') }
            @{ Name = 'Motorola Smart Connect*'; Publisher = '' }
        )
        # Store apps by package name (McAfee's is 5A894077.McAfeeSecurity, Lenovo's start with E046963F.).
        Packages = @('*McAfee*', '*LenovoNow*', '*AINow*', '*SmartMeeting*', '*SmartConnect*')
        # Never removed, even when a pattern above matches.
        Keep         = @('Lenovo Vantage*', 'Lenovo System Update*', 'Lenovo Commercial Vantage*')
        KeepPackages = @('*LenovoCompanion*', '*LenovoSettings*', '*LenovoCommercialVantage*')
        # McAfee's suite needs McAfee's removal tool (mccleanup.exe) in the packages folder - see the log.
        McAfeeTool = $true
        # Uninstallers that only ask (McAfee's suite: "tell us why you uninstall McAfee") - never started.
        # The suite's mc-update.exe /uninstall waits for an answer too (2.54.2: 10 minutes, then stopped) - McAfee's tool removes it.
        NoUninstaller = @('*mcuihost.exe*', '*\McAfee\MSC\*', '*\McAfee\wps\*mc-update.exe*')
    }
}
