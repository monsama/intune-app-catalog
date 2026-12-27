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
