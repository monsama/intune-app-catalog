# The one PowerShell module this app depends on - Microsoft.Graph.Authentication (Connect-MgGraph /
# Invoke-MgGraphRequest) - installed in the container's image (2.80.76: the desktop app's in-app install is gone).

function Global:Get-GraphModuleName { "Microsoft.Graph.Authentication" }

function Global:Test-GraphModuleHere {
    # Installed in the PowerShell running the app? A yes is remembered for
    # the session (nothing here uninstalls); a no is re-checked every time, in
    # case the user installed it some other way meanwhile.
    if ($Global:App.GraphModuleHereConfirmed) { return $true }
    if (Get-Module -ListAvailable -Name (Get-GraphModuleName)) {
        $Global:App.GraphModuleHereConfirmed = $true
        return $true
    }
    return $false
}
