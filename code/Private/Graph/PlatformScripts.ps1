# Intune "Platform scripts" - the PowerShell scripts Intune runs on enrolled
# Windows devices (Graph: /beta/deviceManagement/deviceManagementScripts).
#
# Pure logic only - building the request body, validating what the editor
# sent, turning a listed script into a list row - so it's covered by
# CatalogLogic.Tests.ps1. The page is code\Web\WebScripts.ps1; reads go to
# Graph from there, changes run EmbeddedScripts\PlatformScripts.ps1.

function Global:ConvertTo-PlatformScriptBase64 {
    # Graph takes the script as base64 of its UTF-8 bytes, no BOM - a BOM
    # ends up as visible characters at the top of the script on the device.
    param([string]$ScriptContent)
    $text = ConvertTo-CanonicalLineEndings ([string]$ScriptContent)
    return [Convert]::ToBase64String((New-Object System.Text.UTF8Encoding($false)).GetBytes($text))
}

function Global:ConvertFrom-PlatformScriptBase64 {
    # The other direction, for showing a script that already exists in Intune
    param([string]$Base64)
    if (-not $Base64) { return "" }
    try {
        $text = [System.Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($Base64))
        return ($text -replace "^\uFEFF", "")
    }
    catch { return "" }
}

function Global:Get-PlatformScriptFileName {
    <#
      The file name Intune shows for the script. Uses what was typed, or
      derives one from the display name ("Set TimeZone" -> "Set-TimeZone.ps1")
      - Intune rejects a script with no file name.
    #>
    param([string]$DisplayName, [string]$FileName)
    $name = ([string]$FileName).Trim()
    if (-not $name) {
        $name = (([string]$DisplayName).Trim() -replace '[^A-Za-z0-9._-]+', '-').Trim('-')
        if (-not $name) { $name = "script" }
    }
    if ($name -notmatch '\.ps1$') { $name = "$name.ps1" }
    return $name
}

function Global:Test-PlatformScriptInput {
    <#
      What's wrong with this script, in one sentence - or $null when it's
      fine. Checked before anything is sent, so a missing name doesn't
      become a Graph error the user has to decode.
    #>
    param([string]$DisplayName, [string]$ScriptContent)
    if (-not ([string]$DisplayName).Trim()) { return "Enter a name for the script." }
    if (-not ([string]$ScriptContent).Trim()) { return "The script is empty - paste it in, or load a .ps1 file." }
    if (([string]$DisplayName).Trim().Length -gt 256) { return "The name is longer than the 256 characters Intune allows." }
    # Intune's own limit for a platform script
    if (((New-Object System.Text.UTF8Encoding($false)).GetBytes([string]$ScriptContent)).Length -gt 200000) {
        return "The script is larger than 200 KB, which is more than Intune accepts."
    }
    return $null
}

function Global:New-PlatformScriptBody {
    <#
      The deviceManagementScript object Graph expects, as a hashtable.
      Same shape for create (POST) and update (PATCH).
    #>
    param(
        [string]$DisplayName,
        [string]$Description,
        [string]$FileName,
        [string]$ScriptContent,
        [ValidateSet('system', 'user')][string]$RunAsAccount = 'system',
        [bool]$RunAs32Bit = $false,
        [bool]$EnforceSignatureCheck = $false
    )
    return @{
        "@odata.type"         = "#microsoft.graph.deviceManagementScript"
        displayName           = ([string]$DisplayName).Trim()
        description           = ([string]$Description).Trim()
        fileName              = Get-PlatformScriptFileName -DisplayName $DisplayName -FileName $FileName
        scriptContent         = ConvertTo-PlatformScriptBase64 $ScriptContent
        runAsAccount          = $RunAsAccount
        runAs32Bit            = $RunAs32Bit
        enforceSignatureCheck = $EnforceSignatureCheck
    }
}

function Global:New-PlatformScriptAssignBody {
    <#
      The body of the assign action: one entry per group, as the
      assignments collection (the older groupAssignments collection is
      what the deprecated per-group endpoint used). An empty list is a
      real value - it removes every assignment.
    #>
    param([string[]]$GroupIds)
    $assignments = @(@($GroupIds) | Where-Object { $_ } | Select-Object -Unique | ForEach-Object {
        @{
            "@odata.type" = "#microsoft.graph.deviceManagementScriptAssignment"
            target        = @{
                "@odata.type" = "#microsoft.graph.groupAssignmentTarget"
                groupId       = "$_"
            }
        }
    })
    return @{ deviceManagementScriptAssignments = $assignments }
}

function Global:ConvertTo-PlatformScriptRow {
    <#
      A listed script as the Platform scripts list shows it. Takes what Graph
      returns (a hashtable from Invoke-MgGraphRequest, or an object).
    #>
    param($Script)
    $get = {
        param($Name)
        if ($null -eq $Script) { return "" }
        $v = if ($Script -is [System.Collections.IDictionary]) { $Script[$Name] } else { $Script.$Name }
        if ($v -is [datetime]) { return $v.ToString('o') }   # its zone kept (2.80.86) - shown in local time
        return [string]$v
    }
    $runAs = & $get 'runAsAccount'
    return [pscustomobject]@{
        Id          = & $get 'id'
        DisplayName = & $get 'displayName'
        Description = & $get 'description'
        FileName    = & $get 'fileName'
        RunAs       = if ($runAs -eq 'user') { "Signed-in user" } elseif ($runAs) { "System" } else { "" }
        RunAs32Bit  = if ("$(& $get 'runAs32Bit')" -eq 'True') { "Yes" } else { "No" }
        Signature   = if ("$(& $get 'enforceSignatureCheck')" -eq 'True') { "Required" } else { "Not required" }
        Modified    = Format-InstallStatusTime (& $get 'lastModifiedDateTime')
    }
}

function Global:ConvertTo-ScriptRunStateRow {
    <#
      One device's run of a platform script, as Run status shows it.
      Graph's deviceRunStates carry the device under managedDevice when
      the call asked for it ($expand); without it there's only the id.
    #>
    param($RunState)
    $get = {
        param($Object, $Name)
        if ($null -eq $Object) { return "" }
        $v = if ($Object -is [System.Collections.IDictionary]) { $Object[$Name] } else { $Object.$Name }
        if ($v -is [datetime]) { return $v.ToString('o') }
        return [string]$v
    }
    $device = if ($RunState -is [System.Collections.IDictionary]) { $RunState['managedDevice'] } else { $RunState.managedDevice }
    $state = & $get $RunState 'runState'
    $friendlyState = switch -Regex ("$state") {
        '^success$' { "Success"; break }
        '^fail'     { "Failed"; break }
        '^pending$' { "Pending"; break }
        '^notApplicable$' { "Not applicable"; break }
        '^unknown$' { "Unknown"; break }
        default     { if ("$state") { "$state" } else { "" } }
    }
    $errorText = & $get $RunState 'errorDescription'
    if (-not $errorText) { $errorText = Format-InstallStatusError (& $get $RunState 'errorCode') }
    return [pscustomobject]@{
        DeviceName = $(if ($device) { & $get $device 'deviceName' } else { & $get $RunState 'managedDeviceId' })
        UserName   = $(if ($device) { & $get $device 'userPrincipalName' } else { "" })
        State      = $friendlyState
        Result     = (& $get $RunState 'resultMessage')
        ErrorText  = $errorText
        LastRun    = Format-InstallStatusTime (& $get $RunState 'lastStateUpdateDateTime')
    }
}

function Global:Format-ScriptRunSummary {
    # "12 devices: 9 Success, 2 Failed, 1 Pending"
    param($Rows)
    $all = @($Rows)
    if ($all.Count -eq 0) { return "Intune hasn't reported a run of this script yet." }
    $byState = $all | Group-Object { if ($_.State) { $_.State } else { "Unknown" } } | Sort-Object @{ Expression = 'Count'; Descending = $true }, @{ Expression = 'Name'; Descending = $false }
    $deviceWord = if ($all.Count -eq 1) { "device" } else { "devices" }
    return "$($all.Count) $($deviceWord): $((@($byState | ForEach-Object { "$($_.Count) $($_.Name)" })) -join ', ')"
}

function Global:Get-PlatformScriptGroupNames {
    <#
      The group names of a script's assignments, given the assignments
      Graph returned and a lookup of group id -> name. An id with no name
      known stays as the id, so nothing silently disappears.
    #>
    param($Assignments, $GroupNamesById)
    $names = New-Object System.Collections.Generic.List[string]
    foreach ($assignment in @($Assignments)) {
        $target = if ($assignment -is [System.Collections.IDictionary]) { $assignment['target'] } else { $assignment.target }
        if (-not $target) { continue }
        $groupId = if ($target -is [System.Collections.IDictionary]) { [string]$target['groupId'] } else { [string]$target.groupId }
        if (-not $groupId) { continue }
        $name = $null
        if ($GroupNamesById -and $GroupNamesById.Contains($groupId)) { $name = [string]$GroupNamesById[$groupId] }
        $names.Add($(if ($name) { $name } else { $groupId }))
    }
    return $names.ToArray()
}
