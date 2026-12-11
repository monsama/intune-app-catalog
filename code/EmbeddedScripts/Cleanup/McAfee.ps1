function Get-CleanupTargets {
    # What "Remove McAfee" removes (2.65.0): McAfee's suite (with McAfee's removal tool MCPR - fetched from McAfee, or the
    # files put in this app's packages folder), its Store app and WebAdvisor - on any PC, whatever its vendor. Name and
    # Publisher take * as a wildcard; Publisher may list several. Programs are removed in this order. Edit it here and in
    # the detection rule alike.
    return @{
        Name     = 'McAfee'
        Programs = @(
            # Older versions are "McAfee WebAdvisor", newer ones "WebAdvisor by McAfee" (2.38.80: that one was missed).
            # Its uninstaller takes /s - with /S it shows a survey and waits for ever as SYSTEM (2.38.91).
            @{ Name = '*WebAdvisor*'; Publisher = '*McAfee*'; Switches = '/s'; Minutes = 5 }
            @{ Name = 'McAfee*'; Publisher = '*McAfee*' }
        )
        # McAfee's Store app (5A894077.McAfeeSecurity) and its WPS part.
        Packages = @('*McAfee*')
        Keep         = @()
        KeepPackages = @()
        # McAfee's suite needs McAfee's removal tool (mccleanup.exe) - fetched, or from the packages folder (see the log).
        McAfeeTool = $true
        # Uninstallers that only ask (McAfee's suite: "tell us why you uninstall McAfee") - never started.
        # The suite's mc-update.exe /uninstall waits for an answer too (2.54.2: 10 minutes, then stopped) - McAfee's tool removes it.
        NoUninstaller = @('*mcuihost.exe*', '*\McAfee\MSC\*', '*\McAfee\wps\*mc-update.exe*')
    }
}
