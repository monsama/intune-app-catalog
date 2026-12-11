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
            @{ Name = 'Lenovo Smart Meeting*'; Publisher = '*Lenovo*' }
            @{ Name = 'Smart Connect*'; Publisher = @('*Motorola*', '*Lenovo*') }
            @{ Name = 'Motorola Smart Connect*'; Publisher = '' }
        )
        # Store apps by package name (Lenovo's start with E046963F.; McAfee's is "Remove McAfee"'s).
        Packages = @('*LenovoNow*', '*AINow*', '*SmartMeeting*', '*SmartConnect*')
        # Never removed, even when a pattern above matches.
        Keep         = @('Lenovo Vantage*', 'Lenovo System Update*', 'Lenovo Commercial Vantage*')
        KeepPackages = @('*LenovoCompanion*', '*LenovoSettings*', '*LenovoCommercialVantage*')
        # McAfee's suite: "Remove McAfee" (2.65.0).
        McAfeeTool = $false
        NoUninstaller = @()
    }
}
