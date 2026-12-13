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
        # McAfee's business products (sweep 2.65.5) - an ePO-managed agent and Endpoint Security are never removed, and with
        # one of them on the PC McAfee's removal tool isn't run either. This app is for the consumer McAfee PCs come with.
        Keep         = @('McAfee Agent*', 'McAfee Endpoint*', 'McAfee VirusScan Enterprise*', 'McAfee Host Intrusion*', 'McAfee Data*', 'McAfee DLP*',
            'McAfee Drive Encryption*', 'McAfee Management of Native Encryption*', 'McAfee File and Removable Media*', 'McAfee Policy Auditor*',
            'McAfee Application Control*', 'McAfee Solidifier*', 'McAfee Active Response*', 'McAfee Threat Intelligence*', 'McAfee Network Security*',
            'McAfee Client Proxy*', 'McAfee SiteAdvisor Enterprise*', 'McAfee MOVE*', 'McAfee Security for Microsoft*', 'McAfee ePolicy*')
        KeepPackages = @()
        # McAfee's suite needs McAfee's removal tool (mccleanup.exe) - fetched, or from the packages folder (see the log).
        McAfeeTool = $true
        # Uninstallers that only ask (McAfee's suite: "tell us why you uninstall McAfee") - never started.
        # The suite's mc-update.exe /uninstall waits for an answer too (2.54.2: 10 minutes, then stopped) - McAfee's tool removes it.
        NoUninstaller = @('*mcuihost.exe*', '*\McAfee\MSC\*', '*\McAfee\wps\*mc-update.exe*')
    }
}
