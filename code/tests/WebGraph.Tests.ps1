<#
.SYNOPSIS
    The pages that read Microsoft Graph, without a tenant: starts the real
    server in test mode (INTUNE_CATALOG_TEST_GRAPH, see code\Web\WebGraph.ps1),
    where every Graph call is answered from a file this test writes, and
    checks what each page makes of those answers - Checks, Diagnostics, the
    deploy plan, install status, platform scripts, groups, the directory
    search, paging, fallbacks and a refused request.

    Nothing signs in and nothing reaches a tenant. The apps it adds to the
    catalog and the script copy it saves are removed again.

    pwsh -NoProfile -File code/tests/WebGraph.Tests.ps1
#>
$ErrorActionPreference = 'Stop'
$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
$failures = New-Object System.Collections.Generic.List[string]
$passed = 0
function Check([bool]$Condition, [string]$Name, [string]$Detail = '') {
    if ($Condition) { $script:passed++ } else { $script:failures.Add("$Name $Detail") ; Write-Host "FAIL: $Name $Detail" -ForegroundColor Red }
}

# IDs and names nobody's tenant or catalog has.
$appLinked = 'aaaaaaaa-0000-4000-8000-000000000001'
$appOnlyIntune = 'aaaaaaaa-0000-4000-8000-000000000002'
$appSameName = 'aaaaaaaa-0000-4000-8000-000000000003'
$appBlocked = 'aaaaaaaa-0000-4000-8000-000000000004'
$appOwnDep = 'aaaaaaaa-0000-4000-8000-0000000000d1'   # 2.77.2: depends on another app itself
$blockedName = 'ZZ Graph Blocked'
$groupId = 'bbbbbbbb-0000-4000-8000-000000000001'
$scriptId = 'cccccccc-0000-4000-8000-000000000001'
$newGroupId = 'bbbbbbbb-0000-4000-8000-000000000002'
$oldGroupId = 'bbbbbbbb-0000-4000-8000-000000000003'
$linkedName = 'ZZ Graph Linked'
$sameName = 'ZZ Graph Same Name'
$scriptName = 'ZZ Graph Script'
$relName = 'ZZ Graph Managed'
$relWithdrawName = 'ZZ Graph Managed Withdraw'
$relCurrent = 'eeeeeeee-0000-4000-8000-000000000001'
$relPilot = 'dddddddd-0000-4000-8000-000000000001'
$relPilot2 = 'dddddddd-0000-4000-8000-000000000002'
$relOldName = 'ZZ Graph Managed Old'
$relCur3 = 'eeeeeeee-0000-4000-8000-000000000003'
$relPrevA = 'cccccccc-1111-4000-8000-00000000000a'
$relPrevB = 'cccccccc-1111-4000-8000-00000000000b'
$scriptText = "Write-Output 'hi'"
$oldDev1 = 'f0f0f0f0-0000-4000-8000-000000000001'; $oldDev3 = 'f0f0f0f0-0000-4000-8000-000000000003'
$oldEntra1 = 'e1e1e1e1-0000-4000-8000-000000000001'; $oldEntra3 = 'e1e1e1e1-0000-4000-8000-000000000003'; $oldEntraDone = 'e1e1e1e1-0000-4000-8000-000000000009'
$md7 = 'abab0000-0000-4000-8000-000000000007'; $appSum = 'aaaaaaaa-0000-4000-8000-0000000000aa'; $sumScript = 'ffff0000-0000-4000-8000-0000000000f1'; $sumGroup = $newGroupId
$md8 = 'abab0000-0000-4000-8000-000000000008'; $md9 = 'abab0000-0000-4000-8000-000000000009'
$md1 = 'abab0000-0000-4000-8000-000000000001'; $md2 = 'abab0000-0000-4000-8000-000000000002'; $md3 = 'abab0000-0000-4000-8000-000000000003'
$olderGroup = 'zz-graph-managed-old-update'; $olderGroupId = 'bbbbbbbb-0000-4000-8000-0000000000d1'
# 2.33.0: MSI line-of-business apps moved to Win32 - the old one retired only when Intune says it is one.
$lobOld = 'aaaaaaaa-1111-4000-8000-0000000000b1'; $lobNew = 'aaaaaaaa-1111-4000-8000-0000000000b2'; $lobWin32 = 'aaaaaaaa-1111-4000-8000-0000000000b3'

$answers = [ordered]@{
    # Two pages, to check that every page follows @odata.nextLink.
    'GET beta/deviceAppManagement/mobileApps?$select=id,displayName,publishingState&$top=999' = @{
        value = @(@{ id = $appLinked; displayName = "$linkedName (new name)"; '@odata.type' = '#microsoft.graph.win32LobApp'; publishingState = 'published' }, @{ id = $appOnlyIntune; displayName = 'ZZ Graph Only In Intune' })
        '@odata.nextLink' = 'https://graph.microsoft.com/beta/deviceAppManagement/mobileApps?$skiptoken=page2'
    }
    # 2.38.106: the linked app's upload never finished - no committed package.
    "GET beta/deviceAppManagement/mobileApps?`$filter=isof('microsoft.graph.win32LobApp')&`$select=id,committedContentVersion&`$top=999" = @{ value = @(@{ id = $appLinked; committedContentVersion = $null }) }
    'GET beta/deviceAppManagement/mobileApps?$skiptoken=page2' = @{ value = @(@{ id = $appSameName; displayName = $sameName }) }
    # Managed updates: renaming the releases on promotion, deleting a withdrawn pilot.
    "PATCH beta/deviceAppManagement/mobileApps/$relPilot" = $null
    "GET beta/deviceAppManagement/mobileApps/$lobOld" = @{ id = $lobOld; displayName = 'ZZ Graph LOB'; '@odata.type' = '#microsoft.graph.windowsMobileMSI' }
    "DELETE beta/deviceAppManagement/mobileApps/$lobOld" = $null
    "GET beta/deviceAppManagement/mobileApps/$lobWin32" = @{ id = $lobWin32; displayName = 'ZZ Graph Not LOB'; '@odata.type' = '#microsoft.graph.win32LobApp' }
    "GET beta/deviceAppManagement/mobileApps/$relPilot/installSummary" = @{ installedDeviceCount = 4; failedDeviceCount = 1; pendingInstallDeviceCount = 2 }
    "PATCH beta/deviceAppManagement/mobileApps/$relCurrent" = $null
    "DELETE beta/deviceAppManagement/mobileApps/$relPilot2" = $null
    # A pilot no device has (2.38.87): with no pilot groups it says Promote, not "waiting" for ever.
    "GET beta/deviceAppManagement/mobileApps/$relPilot2/installSummary" = @{ installedDeviceCount = 0; failedDeviceCount = 0; pendingInstallDeviceCount = 0; notInstalledDeviceCount = 0 }
    # Clean-up: B superseded A; A's relationship is taken off B, then A is deleted. Rollback renames B and the current one.
    "GET beta/deviceAppManagement/mobileApps/$relPrevB/relationships" = @{ value = @(
            @{ '@odata.type' = '#microsoft.graph.mobileAppSupersedence'; targetId = $relPrevA; targetType = 'child'; supersedenceType = 'update' },
            @{ '@odata.type' = '#microsoft.graph.mobileAppDependency'; targetId = $appLinked; targetType = 'child'; dependencyType = 'autoInstall' }) }
    "POST beta/deviceAppManagement/mobileApps/$relPrevB/updateRelationships" = $null
    "DELETE beta/deviceAppManagement/mobileApps/$relPrevA" = $null
    "PATCH beta/deviceAppManagement/mobileApps/$relPrevB" = $null
    "PATCH beta/deviceAppManagement/mobileApps/$relCur3" = $null
    # The Updates page: Intune's inventory for the app with two superseded versions (current 2.0) -
    # older versions under its name count, a newer or same version and another product ("... Helper") don't.
    "GET beta/deviceManagement/detectedApps?`$filter=startswith(displayName,'$relOldName')&`$select=id,displayName,version,deviceCount&`$top=999" = @{ value = @(
            @{ id = 'da-15'; displayName = $relOldName; version = '1.5'; deviceCount = 3 }, @{ id = 'da-10'; displayName = "$relOldName 1.0 (x64)"; version = '1.0'; deviceCount = 2 },
            @{ displayName = "$relOldName Helper"; version = '0.1'; deviceCount = 9 }, @{ id = 'da-20'; displayName = $relOldName; version = '2.0'; deviceCount = 50 }) }
    # 2.80.79: PC-OLD-2 has the current version too - its old one was left behind (not older).
    'GET beta/deviceManagement/detectedApps/da-20/managedDevices?$select=id' = @{ value = @(@{ id = $md2 }, @{ id = 'abab0000-0000-4000-8000-0000000000ff' }) }
    # 2.38.84: the devices with those older versions - one with both (its oldest counts), one not in Entra ID - and the
    # group they go in: there already, with one device that is up to date now.
    # 2.38.88: as Intune answers it - the inventory's list has only names and IDs (the rest empty or "never"); each
    # device's own record has its user, last sync and Entra device ID.
    'GET beta/deviceManagement/detectedApps/da-15/managedDevices' = @{ value = @(
            @{ id = $md1; deviceName = 'PC-OLD-1'; azureADDeviceId = ''; userPrincipalName = ''; lastSyncDateTime = '0001-01-01T00:00:00Z' },
            @{ id = $md2; deviceName = 'PC-OLD-2' }) }
    'GET beta/deviceManagement/detectedApps/da-10/managedDevices' = @{ value = @(@{ id = $md1; deviceName = 'PC-OLD-1' }, @{ id = $md3; deviceName = 'PC-OLD-3' }) }
    # 2.80.4: watched after Sync now - a check-in since (far ahead: always "since").
    # 2.80.5: Get error summary - the device's Entra object, a temporary group and script, the script's output, both removed.
    "GET beta/deviceManagement/managedDevices/$($md7)?`$select=id,deviceName,azureADDeviceId" = @{ id = $md7; deviceName = 'PC-ZZ-SUM'; azureADDeviceId = 'cccc0000-0000-4000-8000-0000000000c1' }
    "GET v1.0/devices?`$filter=deviceId eq 'cccc0000-0000-4000-8000-0000000000c1'&`$select=id" = @{ value = @(@{ id = 'dddd0000-0000-4000-8000-0000000000d1' }) }
    'POST beta/deviceManagement/deviceManagementScripts' = @{ id = $sumScript }
    "POST beta/deviceManagement/deviceManagementScripts/$sumScript/assign" = $null
    "POST v1.0/deviceManagement/managedDevices/$md7/syncDevice" = $null
    "GET beta/deviceManagement/deviceManagementScripts/$sumScript/deviceRunStates" = @{ value = @(@{ runState = 'success'; resultMessage = "PC: PC-ZZ-SUM - restart pending: no`nFailed installs Intune knows of: 1`n  APP $appLinked error 0x87D1041C (-2016345060)`n  APP $appSum error 0x87D1041C (-2016345060)`nOffice programs running: OUTLOOK" }) }
    "DELETE beta/deviceManagement/deviceManagementScripts/$sumScript" = $null
    "DELETE v1.0/groups/$sumGroup" = $null
    "POST v1.0/deviceManagement/managedDevices/$md9/syncDevice" = $null
    "GET v1.0/deviceManagement/managedDevices/$($md9)?`$select=id,deviceName,lastSyncDateTime" = @{ id = $md9; deviceName = 'PC-ZZ-WATCH'; lastSyncDateTime = '2099-01-01T00:00:00Z' }
    "GET beta/deviceManagement/managedDevices/$md1" = @{ id = $md1; deviceName = 'PC-OLD-1'; azureADDeviceId = $oldDev1; userPrincipalName = 'one@example.test'; lastSyncDateTime = '2026-11-20T10:00:00Z' }
    "GET beta/deviceManagement/managedDevices/$md2" = @{ id = $md2; deviceName = 'PC-OLD-2'; azureADDeviceId = ''; lastSyncDateTime = '0001-01-01T00:00:00Z' }
    "GET beta/deviceManagement/managedDevices/$md3" = @{ id = $md3; deviceName = 'PC-OLD-3'; azureADDeviceId = $oldDev3 }
    "GET v1.0/devices?`$filter=deviceId eq '$oldDev1'&`$select=id" = @{ value = @(@{ id = $oldEntra1 }) }
    # 2.38.101: Updates > By device - the devices whose name starts with what is typed, and one device's apps.
    "GET beta/deviceManagement/managedDevices?`$filter=startswith(deviceName,'PC-OLD')&`$select=id,deviceName,userPrincipalName,userDisplayName,lastSyncDateTime,operatingSystem,osVersion,freeStorageSpaceInBytes,totalStorageSpaceInBytes,complianceState&`$top=20" = @{ value = @(
            @{ id = $md3; deviceName = 'PC-OLD-3'; userPrincipalName = 'three@example.test'; lastSyncDateTime = '2026-11-21T08:00:00Z' }, @{ id = $md1; deviceName = 'PC-OLD-1'; userPrincipalName = 'one@example.test'; lastSyncDateTime = '0001-01-01T00:00:00Z' }) }
    "GET beta/deviceManagement/managedDevices?`$filter=startswith(deviceName,'PC-OLD')&`$select=id,deviceName,userPrincipalName,userDisplayName,lastSyncDateTime,operatingSystem&`$top=20" = @{ value = @(
            @{ id = $md3; deviceName = 'PC-OLD-3'; userPrincipalName = 'three@example.test'; lastSyncDateTime = '2026-11-21T08:00:00Z' }, @{ id = $md1; deviceName = 'PC-OLD-1'; userPrincipalName = 'one@example.test'; lastSyncDateTime = '0001-01-01T00:00:00Z' }) }
    # 2.45.5: found by the primary user's sign-in name.
    "GET beta/deviceManagement/managedDevices?`$filter=startswith(userPrincipalName,'three')&`$select=id,deviceName,userPrincipalName,userDisplayName,lastSyncDateTime,operatingSystem,osVersion,freeStorageSpaceInBytes,totalStorageSpaceInBytes,complianceState&`$top=20" = @{ value = @(
            @{ id = $md3; deviceName = 'PC-OLD-3'; userPrincipalName = 'three@example.test'; lastSyncDateTime = '2026-11-21T08:00:00Z' }) }
    "GET beta/deviceManagement/managedDevices?`$filter=startswith(userPrincipalName,'three')&`$select=id,deviceName,userPrincipalName,userDisplayName,lastSyncDateTime,operatingSystem&`$top=20" = @{ value = @(
            @{ id = $md3; deviceName = 'PC-OLD-3'; userPrincipalName = 'three@example.test'; lastSyncDateTime = '2026-11-21T08:00:00Z' }) }
    "GET beta/deviceManagement/managedDevices?`$filter=operatingSystem eq 'Windows'&`$select=id,deviceName,userPrincipalName,userDisplayName,lastSyncDateTime,operatingSystem,osVersion,freeStorageSpaceInBytes,totalStorageSpaceInBytes,complianceState&`$top=999" = @{ value = @(
            @{ id = $md3; deviceName = 'PC-OLD-3'; userPrincipalName = 'three@example.test'; lastSyncDateTime = '2026-11-21T08:00:00Z' }, @{ id = $md1; deviceName = 'PC-OLD-1'; userPrincipalName = 'one@example.test'; lastSyncDateTime = '0001-01-01T00:00:00Z' }) }
    "GET beta/deviceManagement/managedDevices?`$filter=operatingSystem eq 'Windows'&`$select=id,deviceName,userPrincipalName,userDisplayName,lastSyncDateTime,operatingSystem&`$top=999" = @{ value = @(
            @{ id = $md3; deviceName = 'PC-OLD-3'; userPrincipalName = 'three@example.test'; lastSyncDateTime = '2026-11-21T08:00:00Z' }, @{ id = $md1; deviceName = 'PC-OLD-1'; userPrincipalName = 'one@example.test'; lastSyncDateTime = '0001-01-01T00:00:00Z' }) }
    # 2.39.0: the Devices page - the device's groups, and the catalog apps they give it.
    "GET v1.0/devices/$oldEntra1/transitiveMemberOf" = @{ value = @(@{ id = $groupId; displayName = 'SG-ZZ-Exists' }) }
    "GET beta/deviceManagement/managedDevices/$md1/detectedApps" = @{ value = @(@{ displayName = "$relOldName 1.0 (x64)"; version = '1.0' }, @{ displayName = "$relOldName Helper"; version = '0.1' }, @{ displayName = 'Something Else'; version = '9' }) }
    "GET v1.0/devices?`$filter=deviceId eq '$oldDev3'&`$select=id" = @{ value = @(@{ id = $oldEntra3 }) }
    "GET v1.0/groups?`$filter=displayName eq '$olderGroup'&`$select=id" = @{ value = @(@{ id = $olderGroupId }) }
    "GET v1.0/groups?`$filter=displayName eq 'SG-ZZ-Exists'&`$select=id" = @{ value = @(@{ id = $groupId }) }
    "GET v1.0/groups/$groupId/members/microsoft.graph.device" = @{ value = @() }
    # 2.38.121: a member Entra ID refuses - the step fails, not "Group ready".
    "POST v1.0/groups/$groupId/members/`$ref" = @{ __status = 400; __body = @{ error = @{ code = 'Request_BadRequest'; message = 'Invalid object identifier.' } } }
    "GET v1.0/groups/$olderGroupId/members/microsoft.graph.device" = @{ value = @(@{ id = $oldEntra1 }, @{ id = $oldEntraDone }) }
    "GET v1.0/groups?`$filter=displayName eq '$olderGroup'&`$select=id,displayName,description" = @{ value = @(@{ id = $olderGroupId; displayName = $olderGroup; description = '' }) }
    "PATCH v1.0/groups/$olderGroupId" = $null
    "POST v1.0/groups/$olderGroupId/members/`$ref" = $null
    "DELETE v1.0/groups/$olderGroupId/members/$oldEntraDone/`$ref" = $null
    # 2.80.26: Devices > Software - the whole inventory by name, Windows only; one version's devices.
    # winget's index on the server (2.80.73): newer versions in Software - "ZZ Tool" 1.5 (devices have 1.0 and 2.0: it lags).
    'WINGET-INDEX' = @(@{ id = 'ZZ.Tool'; name = 'ZZ Tool'; version = '1.5' }, @{ id = 'ZZ.Safe'; name = 'ZZ Safe'; version = '2.70' })
    'GET beta/deviceManagement/detectedApps?$select=id,displayName,version,publisher,deviceCount,platform&$top=999' = @{ value = @(
            @{ id = 'sw-1'; displayName = 'ZZ Tool'; version = '1.0'; publisher = 'ZZ Corp'; deviceCount = 3; platform = 'windows' },
            @{ id = 'sw-2'; displayName = 'ZZ Tool'; version = '2.0'; publisher = ''; deviceCount = 1; platform = 'windows' },
            @{ id = 'sw-3'; displayName = $linkedName; version = '1.0'; publisher = 'Vendor'; deviceCount = 8; platform = 'windows' },
            @{ id = 'sw-4'; displayName = 'ZZ Phone App'; version = '5'; publisher = 'Phone'; deviceCount = 9; platform = 'ios' },
            # 2.80.70: a version in its name - one program with both versions.
            @{ id = 'sw-5'; displayName = 'ZZ Safe 2.56'; version = '2.56'; publisher = 'ZZ'; deviceCount = 2; platform = 'windows' },
            @{ id = 'sw-6'; displayName = 'ZZ Safe 2.61'; version = '2.61'; publisher = 'ZZ'; deviceCount = 2; platform = 'windows' },
            # ...and one a catalog app knows by its name with the version (learned so before 2.80.32) - still its app.
            @{ id = 'sw-7'; displayName = 'ZZ Old Named 3.1'; version = '3.1'; publisher = 'ZZ'; deviceCount = 1; platform = 'windows' },
            # 2.80.71: a component of a catalog app that has its program already - not offered as that app.
            @{ id = 'sw-8'; displayName = "$linkedName Meeting"; version = '1.0'; publisher = 'Vendor'; deviceCount = 1; platform = 'windows' }) }
    'GET beta/deviceManagement/detectedApps/sw-1/managedDevices' = @{ value = @(@{ id = $md1; deviceName = 'PC-OLD-1'; userPrincipalName = 'a@x'; lastSyncDateTime = '2026-12-01T08:00:00Z' }) }
    # Apps worth adding: the whole inventory - one app the catalog lacks, one it has.
    'GET beta/deviceManagement/detectedApps?$select=id,displayName,version,deviceCount&$top=999' = @{ value = @(
            @{ displayName = 'ZZ Suggest Me'; version = '1.0'; deviceCount = 4 }, @{ displayName = 'ZZ Suggest Me (x64)'; version = '1.1'; deviceCount = 2 },
            @{ displayName = $linkedName; version = '1.0'; deviceCount = 8 }, @{ displayName = 'Windows PC Health Check'; version = '3.6'; deviceCount = 30 }) }
    # Permissions check: the roles the sign-in has (test mode reads them from here).
    "GET beta/deviceManagement/assignmentFilters?`$select=id,displayName,platform,rule" = @{ value = @(
        @{ id = 'f-2'; displayName = 'iPads'; platform = 'iOS'; rule = '(device.model -eq "iPad")' },
        @{ id = 'f-1'; displayName = 'Corp laptops'; platform = 'windows10AndLater'; rule = '(device.deviceOwnership -eq "Corporate")' }) }
    'TOKEN roles' = @('DeviceManagementApps.ReadWrite.All', 'Group.ReadWrite.All', 'Directory.ReadWrite.All')
    # Alerts: the email, sent with Graph.
    'POST v1.0/users/reports@contoso.com/sendMail' = $null
    # The install overview's report (one row) and one app's icon.
    'POST beta/deviceManagement/reports/getAppsInstallSummaryReport' = @{
        Schema = @(@{ Column = 'ApplicationId' }, @{ Column = 'DisplayName' }, @{ Column = 'InstalledDeviceCount' }, @{ Column = 'FailedDeviceCount' }, @{ Column = 'PendingInstallDeviceCount' }, @{ Column = 'NotInstalledDeviceCount' }, @{ Column = 'NotApplicableDeviceCount' })
        Values = @(, @($appLinked, 'ZZ Graph Linked', 5, 2, 1, 0, 0))
    }
    "GET beta/deviceAppManagement/mobileApps/$appLinked`?`$select=id,largeIcon" = @{ id = $appLinked; largeIcon = @{ '@odata.type' = '#microsoft.graph.mimeContent'; type = 'image/png'; value = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==' } }
    # The badge's connection check: one app's id.
    'GET beta/deviceAppManagement/mobileApps?$select=id&$top=1' = @{ value = @(@{ id = $appLinked }) }
    # Checks looks up only the groups the catalog uses, by name.
    "GET v1.0/groups?`$filter=displayName in ('SG-ZZ-Exists','SG-ZZ-Missing')&`$select=id,displayName&`$top=999" = @{ value = @(@{ id = $groupId; displayName = 'SG-ZZ-Exists' }) }

    # Install status: beta refuses, v1.0 answers - the fallback.
    'POST beta/deviceManagement/reports/retrieveDeviceAppInstallationStatusReport' = @{ __status = 400; __body = @{ error = @{ code = 'BadRequest'; message = 'not here' } } }
    'POST v1.0/deviceManagement/reports/retrieveDeviceAppInstallationStatusReport' = @{
        # DeviceId (2.38.110): PC-OLD-2 has the current version installed, by this report - its inventory still says 1.5.
        Schema = @(@{ Column = 'DeviceName' }, @{ Column = 'UserPrincipalName' }, @{ Column = 'AppInstallState_loc' }, @{ Column = 'DeviceId' })
        Values = @(, @('PC-ZZ-1', 'one@example.test', 'Installed', $md2)) + @(, @('PC-ZZ-2', 'two@example.test', 'Failed', $md3))
    }

    # Steps (Windows only - they run in Windows PowerShell): what they send is
    # recorded in <answers file>.calls.
    "DELETE beta/deviceAppManagement/mobileApps/$appLinked" = $null
    "DELETE beta/deviceAppManagement/mobileApps/$appBlocked" = @{ __status = 400; __body = @{ error = @{ code = 'BadRequest'; message = "Unable to delete: this app is the parent of another app: $appSameName" } } }
    "GET beta/deviceAppManagement/mobileApps/$appSameName" = @{ id = $appSameName; displayName = $sameName }
    "DELETE beta/deviceAppManagement/mobileApps/$appOwnDep" = @{ __status = 400; __body = @{ error = @{ code = 'BadRequest'; message = "Unable to delete: this app is the parent of another app: $appSameName" } } }
    "GET beta/deviceAppManagement/mobileApps/$appOwnDep/relationships" = @{ value = @(@{ '@odata.type' = '#microsoft.graph.mobileAppDependency'; targetId = $appSameName; targetType = 'child'; dependencyType = 'autoInstall' }) }
    "POST beta/deviceAppManagement/mobileApps/$appOwnDep/updateRelationships" = $null
    "PATCH v1.0/groups/$groupId" = $null
    # Push groups (Apply): one group exists, one is created, an old assignment goes.
    "GET v1.0/groups?`$filter=displayName eq 'SG-ZZ-Exists'&`$select=id,displayName" = @{ value = @(@{ id = $groupId; displayName = 'SG-ZZ-Exists' }) }
    "GET v1.0/groups?`$filter=displayName eq 'SG-ZZ-Missing'&`$select=id,displayName" = @{ value = @() }
    'POST v1.0/groups' = @{ id = $newGroupId; displayName = 'SG-ZZ-Missing' }
    "GET beta/deviceAppManagement/mobileApps/$appLinked/assignments" = @{ value = @(@{ id = 'as1'; intent = 'required'; target = @{ '@odata.type' = '#microsoft.graph.groupAssignmentTarget'; groupId = $oldGroupId } }) }
    "GET v1.0/groups/$oldGroupId" = @{ displayName = 'SG-ZZ-Old' }
    "GET v1.0/groups/$oldGroupId`?`$select=displayName" = @{ displayName = 'SG-ZZ-Old' }
    "POST beta/deviceAppManagement/mobileApps/$appLinked/assign" = $null

    # Platform scripts
    'GET beta/deviceManagement/deviceManagementScripts?$select=id,displayName,description,fileName,runAsAccount,runAs32Bit,enforceSignatureCheck,lastModifiedDateTime' = @{
        value = @(@{ id = $scriptId; displayName = $scriptName; description = 'from the test'; fileName = 'zz.ps1'; runAsAccount = 'system'; runAs32Bit = $false; enforceSignatureCheck = $false; lastModifiedDateTime = '2026-01-02T03:04:05Z' })
    }
    'GET beta/deviceManagement/deviceManagementScripts?$select=id' = @{ value = @(@{ id = $scriptId }, @{ id = 'cccccccc-0000-4000-8000-0000000000e2' }) }
    # 2.80.86: one with an excluded group beside the one it is assigned to.
    'GET beta/deviceManagement/deviceManagementScripts/cccccccc-0000-4000-8000-0000000000e2' = @{ id = 'cccccccc-0000-4000-8000-0000000000e2'; displayName = 'ZZ Script With Exclusion'; fileName = 'zx.ps1'; runAsAccount = 'system'; scriptContent = 'eA==' }
    'GET beta/deviceManagement/deviceManagementScripts/cccccccc-0000-4000-8000-0000000000e2/assignments' = @{ value = @(
            @{ target = @{ '@odata.type' = '#microsoft.graph.groupAssignmentTarget'; groupId = $groupId } }, @{ target = @{ '@odata.type' = '#microsoft.graph.exclusionGroupAssignmentTarget'; groupId = $oldGroupId } }) }
    "GET beta/deviceManagement/deviceManagementScripts/$scriptId" = @{
        id = $scriptId; displayName = $scriptName; description = 'from the test'; fileName = 'zz.ps1'; runAsAccount = 'system'; runAs32Bit = $false; enforceSignatureCheck = $false
        lastModifiedDateTime = '2026-01-02T03:04:05Z'; scriptContent = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($scriptText))
    }
    "GET beta/deviceManagement/deviceManagementScripts/$scriptId/assignments" = @{ value = @(@{ target = @{ '@odata.type' = '#microsoft.graph.groupAssignmentTarget'; groupId = $groupId } }) }
    "GET v1.0/groups/$groupId`?`$select=displayName" = @{ displayName = 'SG-ZZ-Exists' }
    # Run status: the $expand is refused, the plain list works.
    "GET beta/deviceManagement/deviceManagementScripts/$scriptId/deviceRunStates?`$expand=managedDevice" = @{ __status = 400; __body = @{ error = @{ code = 'BadRequest'; message = 'expand not supported' } } }
    "GET beta/deviceManagement/deviceManagementScripts/$scriptId/deviceRunStates" = @{ value = @(@{ id = 'run1'; runState = 'success'; resultMessage = 'hi'; errorCode = 0; lastStateUpdateDateTime = '2026-01-02T03:04:05Z' }) }

    # Groups
    "GET v1.0/groups?`$filter=displayName eq 'SG-ZZ-Exists'&`$select=id,displayName,description" = @{ value = @(@{ id = $groupId; displayName = 'SG-ZZ-Exists'; description = 'test group' }) }
    "GET v1.0/groups/$groupId/members?`$select=id,displayName,userPrincipalName&`$top=999" = @{
        value = @(@{ '@odata.type' = '#microsoft.graph.user'; id = 'u1'; displayName = 'Zed User'; userPrincipalName = 'zed@example.test' }, @{ '@odata.type' = '#microsoft.graph.device'; id = 'd1'; displayName = 'PC-ZZ-1' })
    }
    "GET v1.0/groups?`$filter=displayName eq 'SG-ZZ-Missing'&`$select=id,displayName,description" = @{ value = @() }
    # Install status (2.38.9): its groups' members (nested too) - one device already reported, one device and one user not yet.
    "GET v1.0/groups/$groupId/transitiveMembers?`$select=id,displayName,userPrincipalName&`$top=999" = @{ value = @(
            @{ '@odata.type' = '#microsoft.graph.device'; id = 'd1'; displayName = 'PC-ZZ-1' }, @{ '@odata.type' = '#microsoft.graph.device'; id = 'd9'; displayName = 'PC-ZZ-9' },
            @{ '@odata.type' = '#microsoft.graph.user'; id = 'u9'; displayName = 'Nine User'; userPrincipalName = 'nine@example.test' }, @{ '@odata.type' = '#microsoft.graph.group'; id = 'g9'; displayName = 'Nested' }) }
    "GET v1.0/groups?`$filter=displayName eq 'SG-ZZ-Busy'&`$select=id,displayName,description" = @{ __status = 429; __body = @{ error = @{ code = 'TooManyRequests'; message = '{"_version": 3, "Message": "An error has occurred"}' } } }
    "GET v1.0/groups?`$filter=displayName eq 'SG-ZZ-Forbidden'&`$select=id,displayName,description" = @{ __status = 403; __body = @{ error = @{ code = 'Authorization_RequestDenied'; message = 'Insufficient privileges to complete the operation.' } } }
    # 2.80.50: the Groups page and the assignments card read whether members come from a rule or on-premises AD.
    "GET v1.0/groups?`$filter=displayName eq 'SG-ZZ-Exists'&`$select=id,displayName,description,groupTypes,onPremisesSyncEnabled" = @{ value = @(@{ id = $groupId; displayName = 'SG-ZZ-Exists'; description = 'test group'; groupTypes = @(); onPremisesSyncEnabled = $null }) }
    "GET v1.0/groups?`$filter=displayName eq 'SG-ZZ-Missing'&`$select=id,displayName,description,groupTypes,onPremisesSyncEnabled" = @{ value = @() }
    "GET v1.0/groups?`$filter=displayName eq 'SG-ZZ-Busy'&`$select=id,displayName,description,groupTypes,onPremisesSyncEnabled" = @{ __status = 429; __body = @{ error = @{ code = 'TooManyRequests'; message = '{"_version": 3, "Message": "An error has occurred"}' } } }
    "GET v1.0/groups?`$filter=displayName eq 'SG-ZZ-Forbidden'&`$select=id,displayName,description,groupTypes,onPremisesSyncEnabled" = @{ __status = 403; __body = @{ error = @{ code = 'Authorization_RequestDenied'; message = 'Insufficient privileges to complete the operation.' } } }
    "GET v1.0/groups?`$filter=displayName eq 'SG-ZZ-Dynamic'&`$select=id,displayName,description,groupTypes,onPremisesSyncEnabled" = @{ value = @(@{ id = 'dddd0000-0000-4000-8000-0000000000aa'; displayName = 'SG-ZZ-Dynamic'; description = ''; groupTypes = @('DynamicMembership'); onPremisesSyncEnabled = $true }) }
    "GET v1.0/groups/dddd0000-0000-4000-8000-0000000000aa/members?`$select=id,displayName,userPrincipalName&`$top=999" = @{ value = @() }
    # Search all of Entra ID (Groups page): every name read once, matched in the app.
    "GET v1.0/groups?`$select=id,displayName,description,securityEnabled,mailEnabled,groupTypes&`$top=999" = @{ value = @(
        @{ id = $groupId; displayName = 'SG-ZZ-Exists'; securityEnabled = $true; mailEnabled = $false; groupTypes = @() },
        @{ id = 'bbbbbbbb-0000-4000-8000-0000000000a1'; displayName = 'Intune Pilot'; securityEnabled = $true; mailEnabled = $false; groupTypes = @('DynamicMembership') },
        @{ id = 'bbbbbbbb-0000-4000-8000-0000000000a2'; displayName = 'Team Intune'; securityEnabled = $false; mailEnabled = $true; groupTypes = @('Unified') }) }
    "GET v1.0/groups?`$filter=startswith(displayName,'ZZ')&`$select=id,displayName&`$top=25" = @{ value = @(@{ id = $groupId; displayName = 'ZZ Group' }) }
    "GET v1.0/users?`$filter=startswith(displayName,'ZZ') or startswith(userPrincipalName,'ZZ') or startswith(mail,'ZZ') or startswith(givenName,'ZZ') or startswith(surname,'ZZ')&`$select=id,displayName,userPrincipalName&`$top=25" = @{ __status = 403; __body = @{ error = @{ code = 'Authorization_RequestDenied'; message = 'Insufficient privileges' } } }
    "GET v1.0/devices?`$filter=startswith(displayName,'ZZ')&`$select=id,displayName,operatingSystem,deviceId,approximateLastSignInDateTime&`$top=25" = @{ value = @(@{ id = $oldEntra1; displayName = 'ZZ-PC1'; operatingSystem = 'Windows'; deviceId = $oldDev1; approximateLastSignInDateTime = '2026-11-30T08:00:00Z' }) }
    # 2.58.0: syncing a release ring's devices - the pilot group's members (a device, a user with a Windows PC and an
    # iPhone), each found in Intune, then asked to sync through $batch.
    "GET v1.0/groups/$groupId/transitiveMembers?`$select=id,deviceId&`$top=999" = @{ value = @(
            @{ '@odata.type' = '#microsoft.graph.device'; id = 'e-dev-1'; deviceId = 'aad-dev-1' }, @{ '@odata.type' = '#microsoft.graph.user'; id = 'u-sync' }, @{ '@odata.type' = '#microsoft.graph.group'; id = 'g-nested' }) }
    "GET v1.0/groups?`$filter=displayName in ('SG-ZZ-Exists')&`$select=id,displayName&`$top=999" = @{ value = @(@{ id = $groupId; displayName = 'SG-ZZ-Exists' }) }
    "GET v1.0/deviceManagement/managedDevices?`$filter=azureADDeviceId eq 'aad-dev-1'&`$select=id" = @{ value = @(@{ id = 'md-1' }) }
    "GET v1.0/users/u-sync/managedDevices?`$select=id,operatingSystem" = @{ value = @(@{ id = 'md-2'; operatingSystem = 'Windows' }, @{ id = 'md-3'; operatingSystem = 'iOS' }) }
    "POST v1.0/deviceManagement/managedDevices/md-1/syncDevice" = @{ __status = 204 }
    "POST v1.0/deviceManagement/managedDevices/md-2/syncDevice" = @{ __status = 204 }
    # 2.38.132: the device's primary user in Intune (read through `$batch - answered request by request).
    "GET beta/deviceManagement/managedDevices?`$filter=azureADDeviceId eq '$oldDev1'&`$select=userPrincipalName,userDisplayName,lastSyncDateTime" = @{ value = @(@{ userPrincipalName = 'anna@contoso.com'; userDisplayName = 'Anna Example'; lastSyncDateTime = '2026-12-01T09:00:00Z' }) }
    # 2.79.3: a person found - their PCs in Intune under them (the Entra ID device object is what a group takes).
    "GET v1.0/groups?`$filter=startswith(displayName,'Bea')&`$select=id,displayName&`$top=25" = @{ value = @() }
    "GET v1.0/users?`$filter=startswith(displayName,'Bea') or startswith(userPrincipalName,'Bea') or startswith(mail,'Bea') or startswith(givenName,'Bea') or startswith(surname,'Bea')&`$select=id,displayName,userPrincipalName&`$top=25" = @{ value = @(@{ id = 'u-bea'; displayName = 'Bea Example'; userPrincipalName = 'bea@contoso.com' }) }
    "GET v1.0/devices?`$filter=startswith(displayName,'Bea')&`$select=id,displayName,operatingSystem,deviceId,approximateLastSignInDateTime&`$top=25" = @{ value = @() }
    "GET beta/deviceManagement/managedDevices?`$filter=userPrincipalName eq 'bea@contoso.com'&`$select=deviceName,azureADDeviceId,operatingSystem,lastSyncDateTime,userPrincipalName,userDisplayName&`$top=10" = @{ value = @(@{ deviceName = 'PC-BEA'; azureADDeviceId = 'aaaaaaaa-bbbb-4ccc-8ddd-000000000b0a'; operatingSystem = 'Windows'; lastSyncDateTime = '2026-12-10T09:00:00Z'; userPrincipalName = 'bea@contoso.com'; userDisplayName = 'Bea Example' }) }
    "GET v1.0/devices?`$filter=deviceId eq 'aaaaaaaa-bbbb-4ccc-8ddd-000000000b0a'&`$select=id,displayName,operatingSystem" = @{ value = @(@{ id = 'e-bea-pc'; displayName = 'PC-BEA'; operatingSystem = 'Windows' }) }
}
$answersFile = Join-Path ([System.IO.Path]::GetTempPath()) ("webgraph-" + [guid]::NewGuid().ToString('N') + ".json")
# The other pages read the app list without publishingState (2.38.106: Checks asks for it) - the same answer.
$answers['GET beta/deviceAppManagement/mobileApps?$select=id,displayName&$top=999'] = $answers['GET beta/deviceAppManagement/mobileApps?$select=id,displayName,publishingState&$top=999']
# 2.80.34: an app for chosen devices only - the managed device, its Entra ID object and the groups it is in.
$answers["GET v1.0/deviceManagement/managedDevices/$md1`?`$select=id,deviceName,azureADDeviceId"] = @{ id = $md1; deviceName = 'PC-T1'; azureADDeviceId = 'aaaaaaaa-0000-4000-8000-0000000000d1' }
$answers["GET v1.0/devices?`$filter=deviceId eq 'aaaaaaaa-0000-4000-8000-0000000000d1'&`$select=id"] = @{ value = @(@{ id = 'eeee0000-0000-4000-8000-0000000000d1' }) }
$answers["GET v1.0/devices/eeee0000-0000-4000-8000-0000000000d1/transitiveMemberOf?`$select=displayName&`$top=999"] = @{ value = @(@{ displayName = 'SG-ZZ-Exists' }, @{ displayName = 'zz-graph-managed-old-install' }) }
# 2.80.28: the NVD's answer for the managed test apps' product (Vendor.ZZManaged -> vendor:zzmanaged) - one vulnerability before 2.0.
$answers['nvd'] = @{ 'vendor:zzmanaged' = @{ totalResults = 2; resultsPerPage = 2; vulnerabilities = @(
            @{ cve = @{ id = 'CVE-2026-1111'; vulnStatus = 'Analyzed'; descriptions = @(@{ lang = 'en'; value = 'A flaw in ZZ Managed before 2.0.' }); metrics = @{ cvssMetricV31 = @(@{ cvssData = @{ baseScore = 8.1; baseSeverity = 'HIGH' } }) }
                    configurations = @(@{ nodes = @(@{ operator = 'OR'; negate = $false; cpeMatch = @(@{ vulnerable = $true; criteria = 'cpe:2.3:a:vendor:zzmanaged:*:*:*:*:*:*:*:*'; versionEndExcluding = '2.0' }) }) }) } },
            @{ cve = @{ id = 'CVE-2026-2222'; vulnStatus = 'Analyzed'; descriptions = @(@{ lang = 'en'; value = 'Another product.' }); metrics = @{}
                    configurations = @(@{ nodes = @(@{ operator = 'OR'; negate = $false; cpeMatch = @(@{ vulnerable = $true; criteria = 'cpe:2.3:a:other:zzmanaged:*:*:*:*:*:*:*:*' }) }) }) } }) } }
# 2.80.36: the NVD API keys the test NVD takes (Test the key).
$answers['nvdKeys'] = @('abcdef12-3456-7890-abcd-ef1234567890')
Set-Content -LiteralPath $answersFile -Value ($answers | ConvertTo-Json -Depth 20) -Encoding UTF8

$hostExe = (Get-Process -Id $PID).Path
$entry = Join-Path $repoRoot 'IntuneDeployment.ps1'
$outFile = Join-Path ([System.IO.Path]::GetTempPath()) ("webgraph-" + [guid]::NewGuid().ToString('N') + ".out")
$settingsPath = Join-Path $repoRoot "data\intune-deployment-settings.json"
$settingsBackup = if (Test-Path -LiteralPath $settingsPath) { Get-Content -LiteralPath $settingsPath -Raw } else { $null }

. (Join-Path $PSScriptRoot 'TestServer.ps1')
# 2.80.76: the server version, signed in - Graph answered from the answers file.
$env:INTUNE_CATALOG_TEST_GRAPH = $answersFile
try { $started = Start-IcaTestServer -HostExe $hostExe -Entry $entry -OutFile $outFile }
finally { Remove-Item Env:\INTUNE_CATALOG_TEST_GRAPH -ErrorAction SilentlyContinue }
$proc = $started.Proc

$created = New-Object System.Collections.Generic.List[string]
try {
    $url = $started.Url; $token = $started.Token
    Check ([bool]$url) 'the server starts in test mode' "(exited: $($proc.HasExited); output: $(if (Test-Path $outFile) { Get-Content $outFile -Raw }))"
    if (-not $url) { throw 'no server' }
    Check ((Get-Content -LiteralPath $outFile -Raw) -match 'TEST MODE') 'the console says it is in test mode'
    $port = [int]($url -replace '.*:(\d+)$', '$1')

    function Invoke-Api([string]$Path, [hashtable]$Data = @{}) {
        $Data.token = $token
        $client = New-Object System.Net.Sockets.TcpClient('127.0.0.1', $port)
        try {
            $bytes = [Text.Encoding]::UTF8.GetBytes(($Data | ConvertTo-Json -Compress -Depth 10))
            $head = [Text.Encoding]::ASCII.GetBytes("POST $Path HTTP/1.1`r`nHost: 127.0.0.1:$port`r`nContent-Type: application/json`r`nX-ICA-Session: $token`r`nContent-Length: $($bytes.Length)`r`nConnection: close`r`n`r`n")
            $stream = $client.GetStream(); $stream.Write($head, 0, $head.Length); $stream.Write($bytes, 0, $bytes.Length); $stream.Flush()
            $text = (New-Object System.IO.StreamReader($stream)).ReadToEnd()
            return ($text.Substring($text.IndexOf("`r`n`r`n") + 4) | ConvertFrom-Json)
        }
        finally { $client.Close() }
    }
    function Add-TestApp([hashtable]$App) {
        # Unmanaged unless a test says otherwise (managed updates are the default for new Winget apps since 2.9.0; these tests aren't about them).
        $base = @{ appId = ''; wingetId = 'Vendor.ZZGraph'; managedUpdates = $false; requiredFor = @(); availableFor = @(); uninstallFor = @(); excludeFor = @(); metadata = @{ description = 'from the test' } }
        foreach ($k in $App.Keys) { $base[$k] = $App[$k] }
        $r = Invoke-Api '/api/app-save' @{ originalName = ''; app = $base }
        if ($r.ok) { $created.Add($r.name) }
        return $r
    }

    $state = Invoke-Api '/api/state'
    Check ($state.ok -and $state.configured) 'test mode counts as connected' ($state | ConvertTo-Json -Compress -Depth 3)
    Check ($state.testMode) 'the page is told it is test mode (badge and banner)'
    $tenantApps = Invoke-Api '/api/intune-apps' @{ force = $true }
    Check ($tenantApps.ok -and @($tenantApps.ids).Count -eq 3 -and (@($tenantApps.ids) -contains $appLinked.ToLowerInvariant())) 'intune apps: every app id in the tenant, both pages (the Apps list checks App IDs against them)' ($tenantApps | ConvertTo-Json -Compress)
    $conn = Invoke-Api '/api/connection-status'
    Check ($conn.ok -and $conn.state -eq 'ok' -and $conn.text -eq 'Connected' -and $conn.detail -like '*Intune answered*') 'connection status: one read from Intune works, so the badge says Connected' ($conn | ConvertTo-Json -Compress)
    $settingsBefore = if (Test-Path -LiteralPath $settingsPath) { Get-Content -LiteralPath $settingsPath -Raw } else { $null }
    $favSave = Invoke-Api '/api/prefs-save' @{ favoriteGroups = @('SG-ZZ-Test') }
    $settingsAfter = if (Test-Path -LiteralPath $settingsPath) { Get-Content -LiteralPath $settingsPath -Raw } else { $null }
    Check (-not $favSave.ok -and $settingsAfter -eq $settingsBefore) 'test mode never writes the settings file (its made-up IDs stay in memory)' ($favSave | ConvertTo-Json -Compress)
    Check ((Add-TestApp @{ appName = $linkedName; appId = $appLinked; requiredFor = @('SG-ZZ-Exists'); availableFor = @('SG-ZZ-Missing'); uninstallFor = @('[all devices]') }).ok) 'a linked app is added'
    Check ((@((Invoke-Api '/api/app-get' @{ name = $linkedName }).app.uninstallFor) -join ',') -ceq '[All devices]') '... [All devices] stored in its one spelling, however typed'
    Check ((Add-TestApp @{ appName = $sameName }).ok) 'an app not linked yet is added'

    # Set up this tenant: what it still needs
    $ts = Invoke-Api '/api/tenant-setup'
    Check ($ts.ok -and @($ts.missingGroups) -contains 'SG-ZZ-Missing' -and @($ts.missingGroups) -notcontains 'SG-ZZ-Exists' -and @($ts.notDeployed) -contains $sameName -and @($ts.stale).Count -eq 0 -and @($ts.pushGroups) -contains $linkedName) 'tenant setup: missing groups, apps to deploy, groups to push' ($ts | ConvertTo-Json -Compress -Depth 4)
    $ov = Invoke-Api '/api/install-overview'
    $ovLinked = @($ov.rows) | Where-Object { $_.name -eq $linkedName }
    # 2.64.2: an app with failures is counted per PC from its install report (the summary counts a PC per device and per user).
    Check ($ov.ok -and $ovLinked.known -and $ovLinked.perPc -and $ovLinked.installed -eq 1 -and $ovLinked.failed -eq 1 -and $ovLinked.pending -eq 0) 'install overview: the summary report, and an app with failures counted per PC from its install report' ($ov | ConvertTo-Json -Compress -Depth 4)
    $ic = Invoke-Api '/api/app-icon-intune' @{ name = $linkedName }
    Check ($ic.ok -and $ic.icon.type -eq 'image/png' -and $ic.icon.value -like 'iVBOR*') 'icon: read from Intune' ($ic | ConvertTo-Json -Compress)
    Check (-not (Invoke-Api '/api/app-icon-intune' @{ name = $sameName }).ok) 'icon: an app not in Intune has none to read'

    # Checks: Intune (two pages) and Entra ID
    $checks = Invoke-Api '/api/checks-run'
    $rows = @($checks.findings)
    $by = { param($problem) @($rows | Where-Object { $_.problem -like $problem }) }
    Check ($checks.ok -and $checks.connected) 'checks: Intune and Entra ID were read' ($checks | ConvertTo-Json -Compress -Depth 6)
    Check (([string]$checks.summary) -like '*3 apps in Intune*') 'checks: every page of Intune''s apps was read (nextLink followed)' (@($checks.notes) -join ' | ')
    $renamed = @(& $by 'Renamed in Intune')
    Check ($renamed.Count -eq 1 -and $renamed[0].catalogName -eq $linkedName -and @($renamed[0].actions) -contains 'RenameFromIntune') 'checks: an app renamed in Intune'
    $missing = @(& $by 'In Intune, not in the catalog')
    $onlyIntune = @($missing | Where-Object { $_.intune -like '*Only In Intune*' })
    Check ($onlyIntune.Count -eq 1 -and @($onlyIntune[0].actions) -contains 'AddToCatalog' -and @($missing | Where-Object { $_.intune -like "*$linkedName*" }).Count -eq 0) 'checks: an app only in Intune, to add to the catalog (and not the linked one)'
    $unlinked = @(& $by 'In Intune, App ID not set')
    Check ($unlinked.Count -eq 1 -and $unlinked[0].catalogName -eq $sameName -and $unlinked[0].data.MatchedId -eq $appSameName) 'checks: a catalog app with the same name in Intune, to link'
    $group = @(& $by '*SG-ZZ-Missing*')
    Check ($group.Count -eq 1 -and @(& $by '*SG-ZZ-Exists*').Count -eq 0) 'checks: a group missing in Entra ID (and not the one that exists)'
    $pkgRows = @($rows | Where-Object { $_.problem -eq 'Package not complete in Intune' })
    Check ($pkgRows.Count -eq 1 -and $pkgRows[0].catalogName -eq $linkedName -and @($pkgRows[0].actions) -contains 'ReplacePackage') 'checks (2.38.106): an app whose package upload didn''t finish in Intune (no committed package) - Replace package' ($pkgRows | ConvertTo-Json -Compress -Depth 4)
    Check (([string]$checks.summary) -like '*1 of the 2 groups the catalog uses found*') 'checks: only the catalog''s groups were looked up, by name (no full group or user listing)' (@($checks.notes) -join ' | ')

    # Diagnostics
    $dg = Invoke-Api '/api/diagnostics'
    $intuneLines = @($dg.sections[2].lines.text) -join ' | '
    Check ($dg.ok -and $intuneLines -like '*Connected - 3 apps in Intune*') 'diagnostics: connected, and how many apps are in Intune' $intuneLines

    # MSI line-of-business app retired (2.33.0): deleted only when Intune says it is one, and only once a Win32 app replaces it.
    $catDir = Join-Path $repoRoot 'data\app-data'
    $lobRec = { param($name, $appId, $old) [ordered]@{ appName = $name; wingetId = ''; appId = $appId; requiredFor = @(); availableFor = @(); uninstallFor = @(); excludeFor = @(); lobToRetire = $old } | ConvertTo-Json -Depth 4 }
    foreach ($x in @(@('ZZ Graph LOB A', $lobNew, $lobOld), @('ZZ Graph LOB B', $lobNew, $lobWin32), @('ZZ Graph LOB C', $lobOld, $lobOld))) {
        Set-Content -LiteralPath (Join-Path $catDir (($x[0] -replace ' ', '-') + '.json')) -Value (& $lobRec $x[0] $x[1] $x[2]) -Encoding UTF8; $created.Add($x[0])
    }
    $lr = Invoke-Api '/api/lob-retire' @{ name = 'ZZ Graph LOB A' }
    $rowA = @((Invoke-Api '/api/catalog').apps) | Where-Object { $_.name -eq 'ZZ Graph LOB A' } | Select-Object -First 1
    Check ($lr.ok -and $rowA -and -not $rowA.lobToRetire -and $rowA.appId -eq $lobNew) 'MSI app: retired (deleted in Intune) and forgotten - the Win32 app stays' ($lr | ConvertTo-Json -Compress)
    $lrB = Invoke-Api '/api/lob-retire' @{ name = 'ZZ Graph LOB B' }
    Check ((-not $lrB.ok) -and $lrB.error -like '*not an MSI line-of-business app*') 'MSI app: an app Intune says is Win32 is not deleted' ($lrB | ConvertTo-Json -Compress)
    $lrC = Invoke-Api '/api/lob-retire' @{ name = 'ZZ Graph LOB C' }
    Check ((-not $lrC.ok) -and $lrC.error -like '*send it to Intune first*') 'MSI app: not retired before a Win32 app replaces it' ($lrC | ConvertTo-Json -Compress)

    # Deploy plan: the same-name app is held back
    $plan = Invoke-Api '/api/deploy-plan' @{ names = @($sameName) }
    $row = @($plan.apps) | Where-Object { $_.name -eq $sameName } | Select-Object -First 1
    Check ($plan.ok -and $row -and -not $row.ready -and $row.reason -like '*already in Intune*') 'deploy plan: an app of the same name in Intune is not created again' ($plan | ConvertTo-Json -Compress -Depth 4)

    # 2.36.0: an own package that can be sent, but whose uninstall command runs a file it lacks - ready, with a warning.
    $pwName = 'ZZ Graph Pkgwarn ' + [guid]::NewGuid().ToString('N').Substring(0, 4)
    $pwAdd = Invoke-Api '/api/add-script' @{ name = $pwName; publisher = 'IT'; version = '2.0'; install = 'Write-Output hi'; uninstall = 'Write-Output bye'; detectScript = "Write-Output 'Installed'" }
    if ($pwAdd.ok) { $created.Add($pwAdd.name) }
    if ($pwAdd.ok -and $pwAdd.folder) { [System.IO.File]::WriteAllBytes((Join-Path $pwAdd.folder "$($pwAdd.name).intunewin"), [byte[]](1..64)); Remove-Item -LiteralPath (Join-Path $pwAdd.folder 'Uninstall.ps1') -Force -ErrorAction SilentlyContinue }
    $pwPlan = Invoke-Api '/api/deploy-plan' @{ names = @($pwName) }
    $pwRow = @($pwPlan.apps) | Where-Object { $_.name -eq $pwName } | Select-Object -First 1
    Check ($pwAdd.ok -and $pwRow -and $pwRow.ready -and @($pwRow.warnings | Where-Object { $_ -like '*Uninstall.ps1*' }).Count -eq 1) 'deploy plan: ready, with a warning for what does not fit together in its package' (@($pwAdd, $pwPlan) | ConvertTo-Json -Compress -Depth 5)

    # 2.38.76: a custom package not built yet is built as part of the send - ready, marked build; one built after its files isn't.
    $nbName = 'ZZ Graph Nobuild ' + [guid]::NewGuid().ToString('N').Substring(0, 4)
    $nbAdd = Invoke-Api '/api/add-script' @{ name = $nbName; publisher = 'IT'; version = '1.0'; install = 'Write-Output hi'; uninstall = 'Write-Output bye'; detectScript = "Write-Output 'Installed'" }
    if ($nbAdd.ok) { $created.Add($nbAdd.name) }
    $nbPlan = Invoke-Api '/api/deploy-plan' @{ names = @($nbName) }
    $nbRow = @($nbPlan.apps) | Where-Object { $_.name -eq $nbName } | Select-Object -First 1
    Check ($nbAdd.ok -and $nbRow -and $nbRow.ready -and $nbRow.build -and -not $pwRow.build) 'deploy plan: a custom package not built yet is ready - built as part of the send; one built after its files is not built again' (@($nbAdd, $nbPlan, $pwPlan) | ConvertTo-Json -Compress -Depth 5)

    # 2.38.132: a dependency not in Intune yet is sent with the app, first - it was left out, the app went without it.
    $depEdit = Invoke-Api '/api/batch-edit' @{ names = @($pwName); changes = @{ dependencies = @($nbName) } }
    $dpPlan = Invoke-Api '/api/deploy-plan' @{ names = @($pwName) }
    $dpNames = @(@($dpPlan.apps) | ForEach-Object { $_.name })
    $dpDep = @($dpPlan.apps) | Where-Object { $_.name -eq $nbName } | Select-Object -First 1
    Check ($depEdit.ok -and $dpNames.Count -eq 2 -and $dpNames[0] -eq $nbName -and $dpNames[1] -eq $pwName -and $dpDep.neededBy -eq $pwName) 'deploy plan (2.38.132): a dependency not in Intune yet comes along, sent first' (@($depEdit, $dpPlan) | ConvertTo-Json -Compress -Depth 5)
    $dpRow = @((Invoke-Api '/api/catalog').apps) | Where-Object { $_.name -eq $nbName } | Select-Object -First 1
    Check (@($dpRow.neededBy) -contains $pwName) 'catalog (2.38.132): an app says which apps depend on it' ($dpRow | ConvertTo-Json -Compress -Depth 3)
    [void](Invoke-Api '/api/batch-edit' @{ names = @($pwName); changes = @{ dependencies = @() } })

    # 2.38.21: Microsoft 365 Apps - ready to send without a package or a detection rule.
    $o365 = Invoke-Api '/api/add-winget' @{ items = @(@{ id = 'Microsoft.365Apps.Intune'; name = 'Microsoft 365 Apps' }) }
    if (@($o365.added).Count) { $created.Add(@($o365.added)[0]) }
    $o365Plan = if (@($o365.added).Count) { Invoke-Api '/api/deploy-plan' @{ names = @(@($o365.added)[0]) } }
    Check ($o365Plan.ok -and @($o365Plan.apps)[0].ready -and -not @($o365Plan.apps)[0].reason) 'deploy plan: Microsoft 365 Apps is ready - no package or detection rule needed' (@($o365, $o365Plan) | ConvertTo-Json -Compress -Depth 4)

    # Install status: beta refused, v1.0 answers
    $st = Invoke-Api '/api/install-status' @{ name = $linkedName }
    Check ($st.ok -and @($st.rows | Where-Object { -not $_.waiting }).Count -eq 2 -and $st.summary -eq '2 devices: 1 Failed, 1 Installed') 'install status: rows and summary (from v1.0 after beta refused)' ($st | ConvertTo-Json -Compress -Depth 4)
    $stWait = @($st.rows | Where-Object { $_.waiting })
    Check ($st.waiting -eq 2 -and @($stWait | Where-Object { $_.device -eq 'PC-ZZ-9' -and $_.detail -like '*SG-ZZ-Exists (Required)*' }).Count -eq 1 -and @($stWait | Where-Object { $_.user -eq 'nine@example.test' }).Count -eq 1 -and -not @($stWait | Where-Object { $_.device -eq 'PC-ZZ-1' }).Count) 'install status: its groups'' members not reported yet are listed as waiting - not the ones that reported' ($stWait | ConvertTo-Json -Compress -Depth 4)
    Check ((@($st.targetNotes) -join ' ') -like '*SG-ZZ-Missing*') 'install status: a group that isn''t in Entra ID is a note, not a failure' (@($st.targetNotes) -join ' | ')
    Check ((@($st.rows | Where-Object { $_.device -eq 'PC-ZZ-2' -and $_.state -eq 'Failed' })).Count -eq 1) 'install status: the device and its state'
    # 2.79.8: a dependency's devices - each PC that has the app needing it says so (one app: it was a string, and
    # .ToArray() on it failed the whole Devices part).
    # Written as a file (the editor's save takes dependencies from its own form).
    $pdFile = Join-Path (Invoke-Api '/api/state').catalogPath 'ZZ-Graph-Parent.json'
    [System.IO.File]::WriteAllText($pdFile, (@{ appName = 'ZZ Graph Parent'; appId = 'aaaaaaaa-0000-4000-8000-0000000000f1'; wingetId = 'Vendor.ZZParent'; requiredFor = @(); availableFor = @(); uninstallFor = @(); excludeFor = @(); metadata = @{ description = 'parent'; dependencies = @($linkedName) } } | ConvertTo-Json -Depth 6), (New-Object System.Text.UTF8Encoding($false)))
    $created.Add('ZZ Graph Parent'); $parentDep = @{ ok = (Test-Path -LiteralPath $pdFile) }
    $stDep = Invoke-Api '/api/install-status' @{ name = $linkedName; fresh = $true }
    Check ($parentDep.ok -and $stDep.ok -and @($stDep.neededBy) -contains 'ZZ Graph Parent' -and @($stDep.rows | Where-Object { @($_.withApps) -contains 'ZZ Graph Parent' }).Count -ge 1) 'install status (2.79.8): a dependency''s PCs with the app needing it are marked' ("neededBy=$(@($stDep.neededBy) -join ',') rows=$(@($stDep.rows | ForEach-Object { "$($_.device):$(@($_.withApps) -join '+')" }) -join ' ')")

    # Platform scripts
    $list = Invoke-Api '/api/scripts'
    $srow = @($list.rows) | Where-Object { $_.displayName -eq $scriptName } | Select-Object -First 1
    Check ($list.ok -and $list.tenantRead -and $srow -and $srow.id -eq $scriptId -and $srow.local -eq 'Not saved here') 'scripts: listed from Intune, not saved locally yet' ($list | ConvertTo-Json -Compress -Depth 4)
    $detail = Invoke-Api '/api/script-get' @{ id = $scriptId }
    Check ($detail.ok -and $detail.script.scriptContent -eq $scriptText -and (@($detail.script.groups) -join ',') -eq 'SG-ZZ-Exists') 'scripts: the text decoded, the assignment as a group name' ($detail | ConvertTo-Json -Compress -Depth 4)
    $runs = Invoke-Api '/api/script-runstatus' @{ id = $scriptId }
    Check ($runs.ok -and @($runs.rows).Count -eq 1) 'scripts: run status (without $expand after it was refused)' ($runs | ConvertTo-Json -Compress -Depth 4)
    $copies = Invoke-Api '/api/scripts-save-local'
    $after = @((Invoke-Api '/api/scripts').rows) | Where-Object { $_.displayName -eq $scriptName } | Select-Object -First 1
    Check ($copies.ok -and $after -and $after.local -ne 'Not saved here') 'scripts: Save local copies keeps a copy' "$($copies | ConvertTo-Json -Compress -Depth 4) / $($after.local)"
    # 2.80.86: a copy of one with an excluded group - that group isn't one it is assigned to, and the copy says its groups aren't all.
    $exFile = @(Get-ChildItem -LiteralPath (Split-Path (Invoke-Api '/api/state').catalogPath) -Recurse -Filter '*.json' | Where-Object { $_.FullName -notmatch 'integrity' -and [System.IO.File]::ReadAllText($_.FullName).Contains('"ZZ Script With Exclusion"') })
    $exCopy = if ($exFile.Count) { [System.IO.File]::ReadAllText($exFile[0].FullName) | ConvertFrom-Json } else { $null }
    Check ($exCopy -and (@($exCopy.assignedGroups) -join ',') -eq 'SG-ZZ-Exists' -and $exCopy.groupsIncomplete) 'scripts (2.80.86): a local copy has only the groups it is assigned to, and says there is more' "$($exFile.Count) $($exCopy | ConvertTo-Json -Compress -Depth 4)"
    if ($exCopy) { [void](Invoke-Api '/api/script-delete' @{ name = 'ZZ Script With Exclusion' }) }
    $gone = Invoke-Api '/api/script-delete' @{ name = $scriptName }
    Check ($gone.ok -and $gone.local) 'scripts: the local copy is removed again (nothing sent to Intune)' ($gone | ConvertTo-Json -Compress)

    # Groups
    $g = Invoke-Api '/api/group-get' @{ name = 'SG-ZZ-Exists' }
    Check ($g.ok -and $g.found -and $g.id -eq $groupId -and @($g.members).Count -eq 2) 'groups: found by name, with its members' ($g | ConvertTo-Json -Compress -Depth 4)
    Check ((@($g.members | ForEach-Object { $_.type }) | Sort-Object) -join ',' -eq 'Device,User') 'groups: members typed as user and device'
    Check (@(@($g.uses) | ForEach-Object { $_.app }) -contains $linkedName) 'groups: which catalog apps use it' ($g.uses | ConvertTo-Json -Compress -Depth 4)
    Check (-not $g.dynamic -and -not $g.synced) 'groups (2.80.50): an assigned group is neither dynamic nor synced' ($g | ConvertTo-Json -Compress -Depth 4)
    $dg = Invoke-Api '/api/group-get' @{ name = 'SG-ZZ-Dynamic' }
    Check ($dg.ok -and $dg.found -and $dg.dynamic -and $dg.synced) 'groups (2.80.50): a dynamic, synced group says so - members can''t be added from here' ($dg | ConvertTo-Json -Compress -Depth 4)
    # 2.80.52: what Intune has of an app's assignments, against the catalog - read, nothing sent.
    $gv = Invoke-Api '/api/groups-verify' @{ names = @($linkedName) }
    $gvRow = @($gv.apps) | Where-Object { $_.name -eq $linkedName } | Select-Object -First 1
    Check ($gv.ok -and $gvRow -and -not $gvRow.same -and @($gvRow.toRemove) -contains '[required] SG-ZZ-Old' -and @($gvRow.toAdd) -contains '[required] SG-ZZ-Exists' -and -not @($gv.healed).Count) 'groups verify (2.80.52): Intune''s assignments read and compared with the catalog - what a send would change, nothing noted as sent' ($gv | ConvertTo-Json -Compress -Depth 5)
    $nf = Invoke-Api '/api/group-get' @{ name = 'SG-ZZ-Missing' }
    Check ($nf.ok -and -not $nf.found) 'groups: a name with no group in Entra ID says so' ($nf | ConvertTo-Json -Compress -Depth 4)
    # 2.38.121: Intune throttling said in a sentence, not its JSON.
    $busy = Invoke-Api '/api/group-get' @{ name = 'SG-ZZ-Busy' }
    Check (-not $busy.ok -and $busy.error -eq 'Intune is busy right now (too many requests) - try again in a few minutes.') 'throttled (2.38.121): said in a sentence - Intune''s answer only in the log' ($busy | ConvertTo-Json -Compress)
    $denied = Invoke-Api '/api/group-get' @{ name = 'SG-ZZ-Forbidden' }
    Check (-not $denied.ok -and $denied.error -like '*Group.ReadWrite.All*' -and $denied.error -notlike '*DeviceManagementScripts*') 'groups: a refused request names the permission this page needs' ($denied | ConvertTo-Json -Compress)
    $gs = Invoke-Api '/api/groups-status'
    $gsNames = @(@($gs.found) | ForEach-Object { $_.name })
    Check ($gs.ok -and $gs.state -eq 'ok' -and $gsNames -contains 'SG-ZZ-Exists' -and $gsNames -notcontains 'SG-ZZ-Missing' -and (@($gs.found) | Where-Object { $_.name -eq 'SG-ZZ-Exists' }).id -eq $groupId) 'groups status: which catalog groups Entra ID has, looked up by name' ($gs | ConvertTo-Json -Compress -Depth 4)
    $eg = Invoke-Api '/api/group-search' @{ q = 'intune' }
    $egNames = @(@($eg.groups) | ForEach-Object { $_.name })
    Check ($eg.ok -and $eg.total -eq 3 -and $egNames.Count -eq 2 -and $egNames[0] -eq 'Intune Pilot' -and (@($eg.groups) | Where-Object { $_.name -eq 'Team Intune' }).kind -eq 'Microsoft 365' -and (@($eg.groups) | Where-Object { $_.name -eq 'Intune Pilot' }).kind -eq 'Security, dynamic') 'group search: names containing the text, any case, sorted, with their kind' ($eg | ConvertTo-Json -Compress -Depth 4)
    $egw = Invoke-Api '/api/group-search' @{ q = 'intune*' }
    Check ($egw.ok -and @($egw.groups).Count -eq 1 -and @($egw.groups)[0].name -eq 'Intune Pilot') 'group search: * is a wildcard (starts with)' ($egw | ConvertTo-Json -Compress -Depth 4)
    $ega = Invoke-Api '/api/group-search' @{ q = '' }
    $egz = @($ega.groups) | Where-Object { $_.name -eq 'SG-ZZ-Exists' }
    Check ($ega.ok -and @($ega.groups).Count -eq 3 -and $egz.apps -ge 1) 'group search: empty text lists every group, with how many catalog apps use each' ($ega | ConvertTo-Json -Compress -Depth 4)
    $search = Invoke-Api '/api/directory-search' @{ q = 'ZZ' }
    Check ($search.ok -and @($search.hits).Count -eq 2 -and (@($search.notes) -join ' ') -like '*Users couldn''t be searched*') 'directory search: groups found, users refused with a note' ($search | ConvertTo-Json -Compress -Depth 4)
    Check (@($search.hits)[0].type -eq 'Device' -and @($search.hits)[0].name -eq 'ZZ-PC1' -and @($search.hits)[1].type -eq 'Group') 'directory search (2.38.131): devices found too, before groups' ($search | ConvertTo-Json -Compress -Depth 4)
    $sb = Invoke-Api '/api/directory-search' @{ q = 'Bea' }
    Check ($sb.ok -and @($sb.hits).Count -eq 2 -and @($sb.hits)[0].type -eq 'User' -and @($sb.hits)[1].type -eq 'Device' -and @($sb.hits)[1].id -eq 'e-bea-pc' -and @($sb.hits)[1].ofUser -and @($sb.hits)[1].userUpn -eq 'bea@contoso.com') 'directory search (2.79.3): a user comes with their devices in Intune under them - by the Entra ID object' ($sb | ConvertTo-Json -Compress -Depth 4)
    Check (@($search.hits)[0].user -eq 'Anna Example' -and @($search.hits)[0].userUpn -eq 'anna@contoso.com' -and @($search.hits)[0].os -eq 'Windows' -and ([datetime]@($search.hits)[0].seen).ToUniversalTime().ToString('yyyy-MM-dd') -eq '2026-12-01') 'directory search (2.38.132): a device comes with its primary user in Intune and when it was last seen' ($search | ConvertTo-Json -Compress -Depth 4)

    # The steps that change Intune, against the same stored answers - they run
    # in Windows PowerShell, so only on Windows.
    # Windows PowerShell 5.1 on Windows, PowerShell 7 on Linux (the container's way).
    if ($IsWindows -or $IsLinux -or $PSVersionTable.PSEdition -eq 'Desktop') {
        function Wait-TestJob([string]$Job) {
            $offset = 0; $deadline = (Get-Date).AddSeconds(120); $log = ''
            while ((Get-Date) -lt $deadline) {
                $p = Invoke-Api '/api/job-poll' @{ job = $Job; offset = $offset }
                if (-not $p.ok) { return @{ Poll = $p; Log = $log } }
                $offset = $p.offset; $log += [string]$p.text
                if ($p.done -and -not $p.text) { return @{ Poll = $p; Log = $log } }
                Start-Sleep -Milliseconds 400
            }
            return @{ Poll = $null; Log = $log }
        }
        $callsFile = "$answersFile.calls"
        $calls = { @(if (Test-Path -LiteralPath $callsFile) { Get-Content -LiteralPath $callsFile -Encoding UTF8 | Where-Object { $_ } | ForEach-Object { $_ | ConvertFrom-Json } }) }

        $push = Invoke-Api '/api/push-start' @{ names = @($linkedName); mode = 'Apply' }
        $pushDone = Wait-TestJob $push.job
        Check ($push.ok -and $pushDone.Poll.result.success) 'step: Push groups (Apply) succeeds' "$($pushDone.Poll.result | ConvertTo-Json -Compress -Depth 5) $($pushDone.Log)"
        $madeGroups = @(& $calls | Where-Object { $_.method -eq 'POST' -and $_.uri -like '*/v1.0/groups' })
        Check ($madeGroups.Count -eq 1 -and ($madeGroups[0].body | ConvertFrom-Json).displayName -eq 'SG-ZZ-Missing') 'step: ... creating the one group that was missing' ((& $calls | ConvertTo-Json -Compress))
        $assign = @(& $calls | Where-Object { $_.method -eq 'POST' -and $_.uri -like "*/mobileApps/$appLinked/assign" }) | Select-Object -First 1
        $targets = @(if ($assign) { @(($assign.body | ConvertFrom-Json).mobileAppAssignments) | ForEach-Object { "$($_.intent):$($_.target.groupId)" } })
        # [All devices] (2.38.4): sent as Intune's own target - never looked up, created or flagged as a missing group.
        $allDev = @(if ($assign) { @(($assign.body | ConvertFrom-Json).mobileAppAssignments) | Where-Object { $_.target.'@odata.type' -eq '#microsoft.graph.allDevicesAssignmentTarget' } })
        Check ($allDev.Count -eq 1 -and $allDev[0].intent -eq 'uninstall' -and -not $allDev[0].target.groupId) 'step: ... [All devices] goes to Intune as its All devices target' (($assign.body))
        Check (-not @(& $calls | Where-Object { $_.uri -like '*All devices*' -or $_.uri -like '*All%20devices*' }).Count) 'step: ... and is never looked up in Entra ID' ((& $calls | ConvertTo-Json -Compress))
        Check ($assign -and ($targets -contains "required:$groupId") -and ($targets -contains "available:$newGroupId") -and -not ($targets -like "*$oldGroupId")) 'step: ... and Intune gets exactly the catalog''s groups (old assignment dropped)' ($targets -join ', ')

        # 2.38.8: Changes to send, field by field - what was sent (kept with the send) next to what the catalog has now.
        $sentApp = (Invoke-Api '/api/app-get' @{ name = $linkedName }).app
        $sentApp.requiredFor = @(@($sentApp.requiredFor) + 'SG-ZZ-Later')
        [void](Invoke-Api '/api/app-save' @{ originalName = $linkedName; app = $sentApp })
        $ud = Invoke-Api '/api/unsent-diff' @{ name = $linkedName }
        $udReq = @($ud.rows | Where-Object { $_.field -eq 'Required for' }) | Select-Object -First 1
        Check ($ud.ok -and -not $ud.fromHistory -and $udReq -and $udReq.now -like '*sg-zz-later*' -and $udReq.sent -notlike '*sg-zz-later*' -and @($ud.rows).Count -eq 1) 'changes to send: what changed since the send, field by field' ($ud | ConvertTo-Json -Compress -Depth 4)

        # 2.48.6: one app's Send assignments (AfterDeploy - the queue's single send) clears its Changes to send too.
        $rowOf0 = { param($n) @((Invoke-Api '/api/catalog').apps | Where-Object { $_.name -eq $n }) | Select-Object -First 1 }
        # Groups Intune's stand-in knows: SG-ZZ-Later (not there) out again, and the available group taken off - still a change.
        $adApp = (Invoke-Api '/api/app-get' @{ name = $linkedName }).app
        $adApp.requiredFor = @(@($adApp.requiredFor) | Where-Object { $_ -ne 'SG-ZZ-Later' }); $adApp.availableFor = @()
        [void](Invoke-Api '/api/app-save' @{ originalName = $linkedName; app = $adApp })
        $adBefore = [string](& $rowOf0 $linkedName).unsent
        $ad = Invoke-Api '/api/push-start' @{ names = @($linkedName); mode = 'AfterDeploy' }
        $adDone = Wait-TestJob $ad.job
        $adAfter = [string](& $rowOf0 $linkedName).unsent
        Check ($ad.ok -and $adDone.Poll.result.success -and $adBefore -eq 'groups' -and $adAfter -eq '') 'changes to send (2.48.6): one app''s Send assignments clears it' "$adBefore -> $adAfter $($adDone.Log)"
        $sentApp = (Invoke-Api '/api/app-get' @{ name = $linkedName }).app
        $sentApp.requiredFor = @(@($sentApp.requiredFor) + 'SG-ZZ-Later2')
        [void](Invoke-Api '/api/app-save' @{ originalName = $linkedName; app = $sentApp })

        # 2.38.83: what was sent belongs to the app - removed and added again under its name, it starts fresh (it showed
        # the old one's groups as "Changes to send"); linked to another Intune app, the old one's record doesn't count.
        $rowOf = { param($n) @((Invoke-Api '/api/catalog').apps | Where-Object { $_.name -eq $n }) | Select-Object -First 1 }
        $unsentBefore = [string](& $rowOf $linkedName).unsent
        [void](Invoke-Api '/api/app-remove' @{ name = $linkedName }); [void]$created.Remove($linkedName)
        [void](Add-TestApp @{ appName = $linkedName; appId = $appLinked; requiredFor = @('SG-ZZ-Exists') })
        $unsentAgain = [string](& $rowOf $linkedName).unsent
        Check ($unsentBefore -eq 'groups' -and $unsentAgain -eq '') 'changes to send: an app removed and added again doesn''t show the old one''s sends' "$unsentBefore / $unsentAgain"
        $push2 = Invoke-Api '/api/push-start' @{ names = @($linkedName); mode = 'Apply' }
        [void](Wait-TestJob $push2.job)
        # 2.38.109: the app's own notifications - a change to send, and sent on its Required assignment.
        $ntApp = (Invoke-Api '/api/app-get' @{ name = $linkedName }).app; $ntApp.notifications = 'hideAll'
        [void](Invoke-Api '/api/app-save' @{ originalName = $linkedName; app = $ntApp })
        $ntUnsent = [string](& $rowOf $linkedName).unsent
        $ntBefore = @(& $calls).Count
        $push3 = Invoke-Api '/api/push-start' @{ names = @($linkedName); mode = 'Apply' }
        [void](Wait-TestJob $push3.job)
        $ntAssign = @(@(& $calls) | Select-Object -Skip $ntBefore | Where-Object { $_.method -eq 'POST' -and $_.uri -like "*/mobileApps/$appLinked/assign" }) | Select-Object -First 1
        $ntReq = @(if ($ntAssign) { @(($ntAssign.body | ConvertFrom-Json).mobileAppAssignments) | Where-Object { $_.intent -eq 'required' -and $_.target.'@odata.type' -notlike '*exclusion*' } })
        Check ($ntUnsent -eq 'groups' -and $ntReq.Count -ge 1 -and -not @($ntReq | Where-Object { $_.settings.notifications -ne 'hideAll' }).Count -and [string](& $rowOf $linkedName).unsent -eq '') 'notifications (2.38.109): the app''s own is a change to send, and goes on its Required assignments' "$ntUnsent $($ntAssign.body)"
        $ntApp = (Invoke-Api '/api/app-get' @{ name = $linkedName }).app; $ntApp.notifications = ''
        [void](Invoke-Api '/api/app-save' @{ originalName = $linkedName; app = $ntApp })
        # Sent once more, so the tests after this start from an app with nothing to send.
        $push4 = Invoke-Api '/api/push-start' @{ names = @($linkedName); mode = 'Apply' }
        [void](Wait-TestJob $push4.job)
        $relinked = (Invoke-Api '/api/app-get' @{ name = $linkedName }).app
        $relinked.appId = '0f0f0f0f-1111-2222-3333-444444444444'; $relinked.requiredFor = @()
        [void](Invoke-Api '/api/app-save' @{ originalName = $linkedName; app = $relinked })
        $unsentOther = [string](& $rowOf $linkedName).unsent
        $relinked.appId = $appLinked; $relinked.requiredFor = @('SG-ZZ-Exists')
        [void](Invoke-Api '/api/app-save' @{ originalName = $linkedName; app = $relinked })
        Check ($unsentOther -eq '' -and [string](& $rowOf $linkedName).unsent -eq '') 'changes to send: linked to another Intune app, what was sent to the old one doesn''t count' "$unsentOther"
        # 2.38.93: promoted (or rolled back) to another Intune app, the old one is one of its releases - what was sent still
        # counts, so a group added afterwards is a change to send (Jabra Direct showed none).
        # Releases are written by the release steps, not the editor: the app's file is changed as a promotion leaves it.
        $promFile = Join-Path (Invoke-Api '/api/state').catalogPath (($linkedName -replace ' ', '-') + '.json')
        $promWas = [System.IO.File]::ReadAllText($promFile)
        $promRec = $promWas | ConvertFrom-Json
        $promRec.appId = '0f0f0f0f-1111-2222-3333-444444444444'
        $promRec | Add-Member -NotePropertyName releases -NotePropertyValue @([pscustomobject]@{ version = '1.0'; appId = $appLinked; state = 'previous'; at = '2026-01-01 00:00' }) -Force
        [System.IO.File]::WriteAllText($promFile, ($promRec | ConvertTo-Json -Depth 10), (New-Object System.Text.UTF8Encoding($false)))
        $unsentSame = [string](& $rowOf $linkedName).unsent
        $promoted = (Invoke-Api '/api/app-get' @{ name = $linkedName }).app
        $promoted.requiredFor = @('SG-ZZ-Exists', 'SG-ZZ-Added')
        [void](Invoke-Api '/api/app-save' @{ originalName = $linkedName; app = $promoted })
        $unsentAdded = [string](& $rowOf $linkedName).unsent
        [System.IO.File]::WriteAllText($promFile, $promWas, (New-Object System.Text.UTF8Encoding($false)))
        Check ($unsentSame -eq '' -and $unsentAdded -eq 'groups') 'changes to send (2.38.93): after a promotion to another Intune app, what was sent still counts - a group added then is a change' "$unsentSame / $unsentAdded"

        $del = Invoke-Api '/api/delete-intune' @{ name = $linkedName }
        $delDone = Wait-TestJob $del.job
        Check ($del.ok -and $delDone.Poll.result.success) 'step: Delete from Intune succeeds' "$($delDone.Poll | ConvertTo-Json -Compress -Depth 4) $($delDone.Log)"
        Check (@(& $calls | Where-Object { $_.method -eq 'DELETE' -and $_.uri -like "*/mobileApps/$appLinked" }).Count -eq 1) 'step: ... sending exactly one DELETE for that app' ((& $calls | ConvertTo-Json -Compress))
        Check (-not (Invoke-Api '/api/app-get' @{ name = $linkedName }).app.appId) 'step: ... and the catalog forgets its App ID afterwards'

        Check ((Add-TestApp @{ appName = $blockedName; appId = $appBlocked }).ok) 'a second linked app is added'
        $blk = Invoke-Api '/api/delete-intune' @{ name = $blockedName }
        $blkDone = Wait-TestJob $blk.job
        Check ($blk.ok -and -not $blkDone.Poll.result.success -and ([string]$blkDone.Poll.result.error) -like "*dependency*$sameName*") 'step: a delete blocked by a dependency names the app that depends on it' "$($blkDone.Poll.result | ConvertTo-Json -Compress)"
        Check ((Invoke-Api '/api/app-get' @{ name = $blockedName }).app.appId -eq $appBlocked) 'step: ... and the catalog keeps its App ID'
        # 2.77.2: the app depends on the blocking one itself (IrfanView PlugIns on IrfanView) - that dependency is removed
        # (its other relationships kept) and the delete tried once more; the fake Intune refuses again, so it fails after.
        Check ((Add-TestApp @{ appName = "$blockedName own"; appId = $appOwnDep }).ok) 'an app with a dependency of its own is added'
        $odDone = Wait-TestJob (Invoke-Api '/api/delete-intune' @{ name = "$blockedName own" }).job
        $odCalls = @(& $calls | Where-Object { $_.uri -like "*/mobileApps/$appOwnDep*" })
        $odPost = @($odCalls | Where-Object { $_.method -eq 'POST' -and $_.uri -like '*/updateRelationships' })
        Check ($odPost.Count -eq 1 -and ([string]$odPost[0].body) -notlike "*$appSameName*" -and @($odCalls | Where-Object { $_.method -eq 'DELETE' }).Count -eq 2 -and -not $odDone.Poll.result.success) 'step (2.77.2): blocked by its own dependency - removed, then deleted again once' "$($odCalls | ConvertTo-Json -Compress -Depth 5)"

        $gsv = Invoke-Api '/api/group-job' @{ mode = 'Save'; name = 'SG-ZZ-Exists'; memberIds = @('e1e1e1e1-0000-4000-8000-0000000000aa') }
        $gsvDone = if ($gsv.ok) { Wait-TestJob $gsv.job }
        Check ($gsv.ok -and -not $gsvDone.Poll.result.success -and ([string]$gsvDone.Poll.result.error) -like '*couldn''t be put in SG-ZZ-Exists*') 'step (2.38.121): a device Entra ID didn''t take into the group fails the step - not "Group ready"' "$($gsv | ConvertTo-Json -Compress) $($gsvDone.Poll.result | ConvertTo-Json -Compress)"
        $ren = Invoke-Api '/api/group-job' @{ mode = 'Rename'; name = 'SG-ZZ-Exists'; groupId = $groupId; newName = 'SG-ZZ-Renamed' }
        $renDone = Wait-TestJob $ren.job
        $patch = @(& $calls | Where-Object { $_.method -eq 'PATCH' -and $_.uri -like "*/groups/$groupId" }) | Select-Object -Last 1
        Check ($ren.ok -and $renDone.Poll.result.success -and $patch -and ($patch.body | ConvertFrom-Json).displayName -eq 'SG-ZZ-Renamed') 'step: Rename sends the new name to Entra ID' "$($ren | ConvertTo-Json -Compress) $($renDone.Poll | ConvertTo-Json -Compress -Depth 4) $($renDone.Log)"
        Check (@((Invoke-Api '/api/app-get' @{ name = $linkedName }).app.requiredFor) -contains 'SG-ZZ-Renamed') 'step: ... and the catalog apps that used the group follow'
        # 2.80.45: the test Graph's call log held by another writer for an instant (the server and a run it starts write it
        # at once - Windows refuses the second): the call still goes through and is recorded, not failed.
        if (-not ('IcaTestLock' -as [type])) { Add-Type -TypeDefinition 'public static class IcaTestLock { public static void ReleaseAfter(System.IDisposable d, int ms) { new System.Threading.Thread(() => { System.Threading.Thread.Sleep(ms); d.Dispose(); }).Start(); } }' }
        $lock = [System.IO.File]::Open($callsFile, 'OpenOrCreate', 'ReadWrite', 'None')
        [IcaTestLock]::ReleaseAfter($lock, 400)
        $ren2 = Invoke-Api '/api/group-job' @{ mode = 'Rename'; name = 'SG-ZZ-Renamed'; groupId = $groupId; newName = 'SG-ZZ-Renamed2' }
        $ren2Done = if ($ren2.ok) { Wait-TestJob $ren2.job }
        Start-Sleep -Milliseconds 500
        $patch2 = @(& $calls | Where-Object { $_.method -eq 'PATCH' -and $_.uri -like "*/groups/$groupId" -and $_.body -like '*SG-ZZ-Renamed2*' })
        Check ($ren2.ok -and $ren2Done.Poll.result.success -and $patch2.Count -eq 1) 'test Graph: a call log held by another writer for an instant - the call goes through and is recorded (2.80.45)' ($ren2Done.Poll.result | ConvertTo-Json -Compress -Depth 4)
        Remove-Item -LiteralPath $callsFile -Force -ErrorAction SilentlyContinue
    }
    else { Write-Host '(Steps that change Intune: skipped - they run in Windows PowerShell.)' -ForegroundColor DarkGray }

    # Managed updates: an app with a version in pilot (written as the release step would leave it), promoted and withdrawn.
    $catDir = (Invoke-Api '/api/state').catalogPath
    $relApp = { param($n, $pilotId) [ordered]@{ appId = $relCurrent; appName = $n; wingetId = 'Vendor.ZZManaged'; managedUpdates = $true
            releases = @(@{ version = '2.0'; appId = $pilotId; state = 'pilot'; at = '2026-11-13 10:00' }); requiredFor = @('SG-ZZ-Exists'); availableFor = @(); excludeFor = @(); uninstallFor = @()
            metadata = @{ description = 'managed'; appVersion = '1.0'; installCommand = ''; uninstallCommand = ''; installContext = 'System' } } }
    foreach ($pair in @(@($relName, $relPilot), @($relWithdrawName, $relPilot2))) {
        $file = Join-Path $catDir ($pair[0].Replace(' ', '-') + '.json')
        [System.IO.File]::WriteAllText($file, ((& $relApp $pair[0] $pair[1]) | ConvertTo-Json -Depth 6), (New-Object System.Text.UTF8Encoding($false)))
        $created.Add($pair[0])
    }
    # Two superseded versions of a third app: 1.0 (oldest) and 1.5, current 2.0.
    $oldApp = & $relApp $relOldName $relPilot
    $oldApp.appId = $relCur3; $oldApp.metadata.appVersion = '2.0'
    $oldApp.releases = @(@{ version = '1.5'; appId = $relPrevB; state = 'previous'; at = '2026-11-01 10:00' }, @{ version = '1.0'; appId = $relPrevA; state = 'previous'; at = '2026-10-01 10:00' })
    [System.IO.File]::WriteAllText((Join-Path $catDir ($relOldName.Replace(' ', '-') + '.json')), ($oldApp | ConvertTo-Json -Depth 6), (New-Object System.Text.UTF8Encoding($false)))
    $created.Add($relOldName)
    $info = Invoke-Api '/api/release-info' @{ name = $relName }
    Check ($info.ok -and $info.managed -and $info.pilot.version -eq '2.0' -and $info.current -eq '1.0') 'release: the app''s pilot and current versions' ($info | ConvertTo-Json -Compress -Depth 4)
    Check ($info.pilotStatus.ok -and $info.pilotStatus.counts.installed -eq 4 -and $info.pilotStatus.counts.failed -eq 1 -and $info.pilotStatus.action -eq 'hold') 'release: pilot status from Intune - 20 % failed is more than the 5 % allowed, so hold' ($info.pilotStatus | ConvertTo-Json -Compress -Depth 4)
    Check (-not (Invoke-Api '/api/release-start' @{ name = $relName; version = '3.0' }).ok) 'release: refused while a version is in pilot'
    # 2.58.0: the devices of its ring (the pilot group) asked to check in now - the Windows ones, a user's PC too; none
    # without pilot groups.
    $noRing = Invoke-Api '/api/sync-devices' @{ name = $relName }
    [void](Invoke-Api '/api/prefs-save' @{ pilotGroups = @('SG-ZZ-Exists') })
    $sync = Invoke-Api '/api/sync-devices' @{ name = $relName }
    [void](Invoke-Api '/api/prefs-save' @{ pilotGroups = @() })
    Check (-not $noRing.ok -and $noRing.error -like '*No pilot groups*' -and $sync.ok -and $sync.synced -eq 2 -and $sync.failed -eq 0) 'sync devices: the pilot group''s device and its user''s Windows PC asked to check in (not the iPhone); none without pilot groups' "$($noRing.error) | $($sync | ConvertTo-Json -Compress)"
    # 2.38.125: no pilot groups and no groups of its own - refused before anything is made in Intune (it was made, and
    # then "giving it the app's groups" failed).
    $ngName = 'ZZ Rel No Groups'
    $ngApp = & $relApp $ngName ''
    $ngApp.releases = @(); $ngApp.requiredFor = @(); $ngApp.availableFor = @()
    [System.IO.File]::WriteAllText((Join-Path $catDir ($ngName.Replace(' ', '-') + '.json')), ($ngApp | ConvertTo-Json -Depth 6), (New-Object System.Text.UTF8Encoding($false)))
    $created.Add($ngName)
    $ngInfo = Invoke-Api '/api/release-info' @{ name = $ngName }
    $ngStart = Invoke-Api '/api/release-start' @{ name = $ngName; version = '9.9' }
    Check ($ngInfo.ok -and $ngInfo.noGroups -and -not $ngStart.ok -and $ngStart.error -like '*would go to nobody*') 'release (2.38.125): no pilot groups and no groups of its own - refused before anything is made in Intune' "$($ngInfo | ConvertTo-Json -Compress -Depth 3) / $($ngStart | ConvertTo-Json -Compress)"
    $infoNone = Invoke-Api '/api/release-info' @{ name = $relWithdrawName }
    Check ($infoNone.pilotStatus.ok -and $infoNone.pilotStatus.action -eq 'promote' -and $infoNone.pilotStatus.reason -like '*no pilot groups*Promote gives it to everyone*') 'release (2.38.87): a pilot no device has, with no pilot groups, says Promote - not waiting for ever' ($infoNone.pilotStatus | ConvertTo-Json -Compress -Depth 4)
    $uo = Invoke-Api '/api/updates-overview'
    $uoRow = @($uo.rows) | Where-Object { $_.name -eq $relName } | Select-Object -First 1
    $uoOld = @($uo.rows) | Where-Object { $_.name -eq $relOldName } | Select-Object -First 1
    Check ($uo.ok -and $uo.connected -and $uoRow.current -eq '1.0' -and $uoRow.pilot.version -eq '2.0' -and $uoRow.pilot.installed -eq 4 -and $uoRow.pilot.action -eq 'hold' -and $uo.summary.inPilot -ge 2 -and $uo.summary.held -ge 1) 'updates page: the pilot release with its counts and the release rule''s verdict' ($uo | ConvertTo-Json -Compress -Depth 5)
    Check ($uoOld -and -not $uoOld.pilot -and (@($uoOld.previous) -join ',') -eq '1.0,1.5' -and @($uo.rows | Where-Object { $_.name -eq $linkedName }).Count -eq 0) 'updates page: superseded versions listed; apps without managed updates left out' ($uoOld | ConvertTo-Json -Compress -Depth 4)
    Check ($uoRow.pilot.reason -like '*Why: 1 device*') 'updates page: a held release says why - the failed devices from the install status report' ($uoRow.pilot | ConvertTo-Json -Compress -Depth 4)
    $sg = Invoke-Api '/api/inventory-suggestions'
    $sgMe = @($sg.suggestions) | Where-Object { $_.name -eq 'ZZ Suggest Me' } | Select-Object -First 1
    Check ($sg.ok -and $sgMe.devices -eq 6 -and @($sg.suggestions | Where-Object { $_.name -eq $linkedName -or $_.name -like 'Windows*' }).Count -eq 0) 'apps worth adding: from the inventory, without catalog apps and parts of Windows' ($sg | ConvertTo-Json -Compress -Depth 4)
    $flt = Invoke-Api '/api/filters'
    Check ($flt.ok -and @($flt.filters).Count -eq 2 -and $flt.filters[0].name -eq 'Corp laptops') 'filters: the tenant''s, Windows ones first' ($flt | ConvertTo-Json -Compress -Depth 4)
    $pc = Invoke-Api '/api/permission-check'
    $pcDir = @($pc.rows | Where-Object { $_.name -eq 'Directory.ReadWrite.All' })[0]
    Check ($pc.ok -and $pcDir.status -eq 'unused' -and @($pc.rows | Where-Object { $_.name -eq 'Group.ReadWrite.All' -and $_.status -eq 'ok' }).Count -eq 1) 'permissions: granted against used - a broad one not needed' ($pc | ConvertTo-Json -Compress -Depth 4)
    # 2.38.6: Home (and so Getting started) knows the permissions the check calls missing - not the ones Graph already refused.
    $pcMiss = @($pc.rows | Where-Object { $_.status -in 'missing', 'partly' } | ForEach-Object { [string]$_.name })
    $attP = Invoke-Api '/api/attention' @{ part = 'intune'; fresh = $true }
    $attPL = Invoke-Api '/api/attention' @{ part = 'local' }
    $expect = @($pcMiss | Where-Object { @($attPL.refused) -notcontains $_ } | Sort-Object)
    Check ($attP.ok -and ((@($attP.permMissing) | Sort-Object) -join ',') -eq ($expect -join ',') -and ($expect.Count -eq 0 -or @($attP.items | Where-Object { $_.go -eq 'settings:permissions' -and $_.title -like '*permission* missing' }).Count -eq 1)) 'home: missing Graph permissions are a Home item, the same as the permission check' "missing=$($pcMiss -join ',') refused=$(@($attPL.refused) -join ',') got=$(@($attP.permMissing) -join ',')"
    $hc = Invoke-Api '/api/health'
    Check ($hc.ok -and @($hc.checks | Where-Object { $_.level -eq 'ok' -and $_.text -like 'Signing in to Microsoft Graph works*' }).Count -eq 1) 'health: signing in to Graph is checked' ($hc | ConvertTo-Json -Compress -Depth 4)
    $mr = Invoke-Api '/api/monthly-report' @{ month = '2026-01' }
    Check ($mr.ok -and $mr.month -eq '2026-01' -and (Test-Path -LiteralPath $mr.path) -and -not $mr.error -and @($mr.sent).Count -eq 0) 'monthly report: written to the reports folder; nothing sent without alerts' ($mr | ConvertTo-Json -Compress)
    Check ($uoOld.older.devices -eq 5 -and @($uoOld.older.versions).Count -eq 2 -and $uo.summary.olderDevices -eq 5) 'updates page: devices on older versions from the inventory - not newer ones, not another product' (($uoOld.older | ConvertTo-Json -Compress -Depth 4) + ' ' + ($uo | Select-Object * -ExcludeProperty rows | ConvertTo-Json -Compress -Depth 3))
    # 2.38.84: which devices, and a group for them that the app gets assigned to - kept current.
    $od = Invoke-Api '/api/older-devices' @{ name = $relOldName }
    $od1 = @($od.devices) | Where-Object { $_.name -eq 'PC-OLD-1' }
    $od3 = @($od.devices) | Where-Object { $_.name -eq 'PC-OLD-2' }
    Check ($od3.leftover -and $od3.newVersion -eq '2.0' -and -not $od1.leftover -and $od.leftover -eq 1 -and $null -ne $od.progress -and $od.progress.PSObject.Properties.Name -contains 'failed') 'older devices (2.80.79): a device with the current version too is a left-behind copy, not older; the progress is said' (($od3 | ConvertTo-Json -Compress) + ' ' + ($od.progress | ConvertTo-Json -Compress))
    $rmOldApp = Invoke-Api '/api/software-remove' @{ name = $relOldName; publisher = 'ZZ'; olderThan = '2.0' }
    $rmOldBad = Invoke-Api '/api/software-remove' @{ name = $relOldName; olderThan = 'x; rm' }
    $rmOldRec = (Invoke-Api '/api/app-get' @{ name = [string]$rmOldApp.name }).app
    Check ($rmOldApp.ok -and $rmOldApp.name -eq "Remove old $relOldName (before 2.0)" -and -not $rmOldBad.ok -and $rmOldRec) 'remove the old ones (2.80.79): a script app for the versions before the current one; a version that is none refused' ($rmOldApp | ConvertTo-Json -Compress)
    if ($rmOldApp.ok) { [void](Invoke-Api '/api/app-remove' @{ name = [string]$rmOldApp.name }) }
    # 2.38.110: Intune's install status says PC-OLD-2 has the current version (a managed app) - marked, the others not.
    Check (((@($od.devices) | Where-Object { $_.name -eq 'PC-OLD-2' }).installed) -and -not $od1.installed -and -not ((@($od.devices) | Where-Object { $_.name -eq 'PC-OLD-3' }).installed)) 'older devices (2.38.110): a device Intune says has the current version installed is marked - its inventory hasn''t caught up' ((@($od.devices) | ForEach-Object { "$($_.name)=$($_.installed)" }) -join ' ')
    Check ($od.ok -and @($od.devices).Count -eq 3 -and $od1.version -eq '1.0' -and $od1.entraId -eq $oldEntra1 -and $od1.user -eq 'one@example.test' -and "$($od1.lastSync)" -match '2026' -and -not (@($od.devices) | Where-Object { $_.name -eq 'PC-OLD-2' }).lastSync -and -not (@($od.devices) | Where-Object { $_.name -eq 'PC-OLD-2' }).entraId -and $od.group -eq $olderGroup -and -not $od.linked -and -not $od.assigned) 'older devices: each once (its oldest version), with its Entra ID object; a group name suggested' ($od | ConvertTo-Json -Compress -Depth 4)
    # 2.38.85: a group of that name already in Entra ID is used only when confirmed; only devices added here are ever taken
    # out (the one in it before stays), and only after the inventory was read completely.
    $ogAsk = Invoke-Api '/api/older-group' @{ name = $relOldName; group = $olderGroup; assign = $true }
    Check (-not $ogAsk.ok -and $ogAsk.confirm -and -not (@((Invoke-Api '/api/app-get' @{ name = $relOldName }).app.requiredFor) -contains $olderGroup)) 'older devices: a group already in Entra ID is asked about first - nothing changed yet' ($ogAsk | ConvertTo-Json -Compress)
    $og = Invoke-Api '/api/older-group' @{ name = $relOldName; group = $olderGroup; assign = $true; confirmExisting = $true }
    Check ($og.ok -and $og.added -eq 2 -and $og.removed -eq 0 -and $og.notInEntra -eq 1 -and @((Invoke-Api '/api/app-get' @{ name = $relOldName }).app.requiredFor) -contains $olderGroup) 'older devices: put in the group - what was in it before stays; the group Required for the app' ($og | ConvertTo-Json -Compress -Depth 3)
    if ($og.ok) {
        $ogDone = Wait-TestJob $og.job
        $ogCalls = @(& $calls | Where-Object { $_.uri -like "*/groups/$olderGroupId/members/*" })
        Check ($ogDone.Poll.result.success -and @($ogCalls | Where-Object { $_.method -eq 'POST' }).Count -eq 1 -and ((@($ogCalls | Where-Object { $_.method -eq 'POST' })[0] | ConvertTo-Json -Compress -Depth 5) -like "*$oldEntra3*") -and -not @($ogCalls | Where-Object { $_.method -eq 'DELETE' }).Count) 'older devices: the step adds the devices not in it yet (2.38.104: not one already a member - Graph refused it, red in the log) and takes nothing out that it didn''t add' "$($ogDone.Log) $(($ogCalls | ConvertTo-Json -Compress))"
    }
    $odLinked = Invoke-Api '/api/older-devices' @{ name = $relOldName }
    Check ($odLinked.linked -and $odLinked.complete) 'older devices: the group is remembered (the nightly run keeps it current)' ($odLinked | ConvertTo-Json -Compress -Depth 3)
    # Kept current: a device added here that is up to date now (in the group, no longer in the inventory) comes out.
    $linksFile = Join-Path (Join-Path (Invoke-Api '/api/catalog').path '.integrity') 'older-groups.json'
    $lk = Get-Content -LiteralPath $linksFile -Raw | ConvertFrom-Json
    $lk.$relOldName.ids = @(@($lk.$relOldName.ids) + $oldEntraDone); [System.IO.File]::WriteAllText($linksFile, ($lk | ConvertTo-Json -Depth 4))
    $og2 = Invoke-Api '/api/older-group' @{ name = $relOldName }
    Check ($og2.ok -and $og2.removed -eq 1 -and -not (@((Get-Content -LiteralPath $linksFile -Raw | ConvertFrom-Json).$relOldName.ids) -contains $oldEntraDone)) 'older devices: a device added here that is up to date now is taken out - and forgotten' ($og2 | ConvertTo-Json -Compress -Depth 3)
    if ($og2.ok) { [void](Wait-TestJob $og2.job) }
    # 2.80.86: still in the group (the step failed, or Graph hadn't got to it) - tried again, not forgotten and left in it.
    $og2b = Invoke-Api '/api/older-group' @{ name = $relOldName }
    Check ($og2b.ok -and $og2b.removed -eq 1) 'older devices (2.80.86): a device that didn''t come out of the group is taken out by the next run' ($og2b | ConvertTo-Json -Compress -Depth 3)
    if ($og2b.ok) { [void](Wait-TestJob $og2b.job) }
    # 2.80.86: an app being retired - its groups uninstall it, no device is put in one.
    $rtFile = @(Get-ChildItem -LiteralPath (Invoke-Api '/api/state').catalogPath -Filter '*.json' | Where-Object { (Get-Content -LiteralPath $_.FullName -Raw | ConvertFrom-Json).appName -eq $relOldName })[0].FullName
    $rtWas = [System.IO.File]::ReadAllText($rtFile); $rtApp = $rtWas | ConvertFrom-Json
    $rtApp | Add-Member -NotePropertyName retiringSince -NotePropertyValue '2026-01-01' -Force
    [System.IO.File]::WriteAllText($rtFile, ($rtApp | ConvertTo-Json -Depth 20)); $ogRt = Invoke-Api '/api/older-group' @{ name = $relOldName }
    [System.IO.File]::WriteAllText($rtFile, $rtWas)
    Check (-not $ogRt.ok -and $ogRt.error -like '*being retired*' -and -not $ogRt.job) 'older devices (2.80.86): an app being retired gets no device put in its groups' ($ogRt | ConvertTo-Json -Compress -Depth 3)
    # 2.38.99: only the devices ticked (a test) - the group is "only these": Update the group and the nightly run keep to
    # them, ticking every device puts it back to all. ($oldEntra1 was in the group before: never counted as added here.)
    $lk = Get-Content -LiteralPath $linksFile -Raw | ConvertFrom-Json
    $lk.$relOldName.ids = @(); [System.IO.File]::WriteAllText($linksFile, ($lk | ConvertTo-Json -Depth 4))
    $og3 = Invoke-Api '/api/older-group' @{ name = $relOldName; ids = @($oldEntra3) }
    if ($og3.ok) { [void](Wait-TestJob $og3.job) }
    $lk3 = (Get-Content -LiteralPath $linksFile -Raw | ConvertFrom-Json).$relOldName
    $og4 = Invoke-Api '/api/older-group' @{ name = $relOldName }
    if ($og4.ok) { [void](Wait-TestJob $og4.job) }
    $od4 = Invoke-Api '/api/older-devices' @{ name = $relOldName }
    $og5 = Invoke-Api '/api/older-group' @{ name = $relOldName; ids = @($oldEntra1, $oldEntra3) }
    if ($og5.ok) { [void](Wait-TestJob $og5.job) }
    $lk5 = (Get-Content -LiteralPath $linksFile -Raw | ConvertFrom-Json).$relOldName
    # 2.38.100: -stay (a group the app is Required for anyway) - devices put in it stay once up to date.
    $lk = Get-Content -LiteralPath $linksFile -Raw | ConvertFrom-Json
    $lk.$relOldName.ids = @(@($lk.$relOldName.ids) + $oldEntraDone); [System.IO.File]::WriteAllText($linksFile, ($lk | ConvertTo-Json -Depth 4))
    $ogStay = Invoke-Api '/api/older-group' @{ name = $relOldName; ids = @($oldEntra1, $oldEntra3); stay = $true }
    if ($ogStay.ok) { [void](Wait-TestJob $ogStay.job) }
    $ogStay2 = Invoke-Api '/api/older-group' @{ name = $relOldName }
    if ($ogStay2.ok) { [void](Wait-TestJob $ogStay2.job) }
    $lkStay = (Get-Content -LiteralPath $linksFile -Raw | ConvertFrom-Json).$relOldName
    Check ($ogStay.ok -and $ogStay.removed -eq 0 -and $ogStay2.ok -and $ogStay2.removed -eq 0 -and $lkStay.stay) 'older devices (2.38.100): devices put in a group they stay in (the app''s own Required group) aren''t taken out once up to date - also by the nightly run' (@($ogStay, $ogStay2) | ConvertTo-Json -Compress -Depth 3)
    # 2.38.101: By device - found by the start of its name; its catalog apps with an older version (the app's helper and
    # other programs aren't it); one device added to a group made for it holds only the devices chosen.
    $dvAll = Invoke-Api '/api/device-find' @{}
    $dvFind = Invoke-Api '/api/device-find' @{ query = 'PC-OLD' }
    $dvApps = Invoke-Api '/api/device-apps' @{ id = $md1 }
    $dvOld = @($dvApps.older | Where-Object { $_.app -eq $relOldName }) | Select-Object -First 1
    Check ($dvAll.ok -and (@($dvAll.devices).name -join ',') -eq 'PC-OLD-1,PC-OLD-3' -and $dvFind.ok -and (@($dvFind.devices).name -join ',') -eq 'PC-OLD-1,PC-OLD-3' -and -not (@($dvFind.devices) | Where-Object { $_.name -eq 'PC-OLD-1' }).lastSync -and $dvApps.ok -and $dvApps.device.entraId -eq $oldEntra1 -and $dvOld.version -eq '1.0' -and $dvOld.current -eq '2.0' -and @($dvApps.older).Count -eq 1) 'by device (2.38.101): found by name; its catalog apps with an older version, its Entra ID object' (@($dvFind, $dvApps) | ConvertTo-Json -Compress -Depth 4)
    Check ($dvApps.groupsRead -and @($dvApps.groups) -contains 'SG-ZZ-Exists' -and @($dvApps.assigned | Where-Object { $_.app -eq $relOldName -and @($_.via) -contains 'SG-ZZ-Exists' -and $_.found -eq '1.0' -and $_.current -eq '2.0' }).Count -eq 1) 'devices (2.39.0): a device''s groups, and the catalog apps they give it' (@($dvApps.groups, $dvApps.assigned) | ConvertTo-Json -Compress -Depth 4)
    # 2.40.0: Test on a device - the app's test group and the device's Entra ID object; Intune's state per app on it.
    $td = Invoke-Api '/api/test-device' @{ name = $relOldName; deviceId = $md1 }
    Check ($td.ok -and $td.group -eq 'zz-graph-managed-old-test' -and $td.entraId -eq $oldEntra1 -and $td.device -eq 'PC-OLD-1' -and $td.inIntune) 'test on a device (2.40.0): the app''s test group and the device''s Entra ID object' ($td | ConvertTo-Json -Compress)
    $das = Invoke-Api '/api/device-app-states' @{ id = $md1; apps = @($relOldName, 'No Such App') }
    $dasOne = if ($das.ok) { $das.states.$relOldName } else { $null }
    Check ($das.ok -and $dasOne -and [string]$dasOne.state -and -not ($das.states.PSObject.Properties.Name -contains 'No Such App')) 'device states (2.40.0): Intune''s state of a catalog app on the device (or "Not reported")' ($das | ConvertTo-Json -Compress -Depth 4)
    # 2.46.0: an app's versions on devices (its page, Versions) - compared with its pinned version; another product with
    # the same start of the name isn't counted; a count lists its devices.
    $inv = Invoke-Api '/api/app-inventory' @{ name = $relOldName }
    $invRow = { param($v) @($inv.rows | Where-Object { $_.version -eq $v }) | Select-Object -First 1 }
    Check ($inv.ok -and (@($inv.rows).version -join ',') -eq '2.0,1.5,1.0' -and (& $invRow '2.0').state -eq 'current' -and (& $invRow '1.5').state -eq 'older' -and (& $invRow '1.0').devices -eq 2 -and $inv.devices -eq 55 -and @($inv.others | Where-Object { $_.name -eq "$relOldName Helper" }).Count -eq 1 -and $inv.reference -eq '2.0') 'inventory (2.46.0): the versions on devices, compared with its pinned version; another product left out' ($inv | ConvertTo-Json -Compress -Depth 4)
    $invDev = Invoke-Api '/api/app-inventory-devices' @{ name = $relOldName; version = '1.0' }
    Check ($invDev.ok -and (@($invDev.devices).name -join ',') -eq 'PC-OLD-1,PC-OLD-3') 'inventory (2.46.0): the devices with one version' ($invDev | ConvertTo-Json -Compress -Depth 4)
    $invName = Invoke-Api '/api/app-quick' @{ name = $relOldName; field = 'detectedName'; value = "bad`tname" }
    Check (-not $invName.ok) 'inventory (2.46.0): a name on devices with control characters is refused'
    $dvUser = Invoke-Api '/api/device-find' @{ query = 'three' }
    Check ($dvUser.ok -and (@($dvUser.devices).name -join ',') -eq 'PC-OLD-3' -and @($dvUser.devices)[0].user -eq 'three@example.test') 'devices (2.45.5): found by the primary user''s sign-in name - filters Intune doesn''t answer are left out' ($dvUser | ConvertTo-Json -Compress -Depth 4)
    [void](Add-TestApp @{ appName = 'ZZ Graph Old Named'; wingetId = ''; detectedName = 'ZZ Old Named 3.1' })
    $swList = Invoke-Api '/api/software' @{ fresh = $true }
    $swTool = @($swList.items | Where-Object { $_.name -eq 'ZZ Tool' })[0]
    $swLinked = @($swList.items | Where-Object { $_.name -eq $linkedName })[0]
    $swDev = Invoke-Api '/api/software-devices' @{ id = 'sw-1' }
    $swOld = @($swList.items | Where-Object { $_.name -like 'ZZ Old Named*' })
    Check ($swOld.Count -eq 1 -and $swOld[0].name -eq 'ZZ Old Named' -and $swOld[0].app -eq 'ZZ Graph Old Named') 'software (sweep 2.80.70): a name on devices learned with its version still finds its app' ($swOld | ConvertTo-Json -Compress -Depth 3)
    $swComp = @($swList.items | Where-Object { $_.name -eq "$linkedName Meeting" })
    Check ($swComp.Count -eq 1 -and -not $swComp[0].app -and -not $swComp[0].suggest) 'software (2.80.71): a component of an app that has its program already is not offered as that app' ($swComp | ConvertTo-Json -Compress -Depth 3)
    $swSafe = @($swList.items | Where-Object { $_.name -like 'ZZ Safe*' })
    $swTool = @($swList.items | Where-Object { $_.name -eq 'ZZ Tool' })
    Check ($swTool.Count -eq 1 -and $swTool[0].winget.id -eq 'ZZ.Tool' -and $swTool[0].winget.lags -and $swSafe.Count -eq 1 -and $swSafe[0].winget.version -eq '2.70' -and $swSafe[0].outdated -eq 4) 'software (2.80.73): newer versions from winget''s index - read (it failed with Argument types do not match), a lagging package counts nothing' (@($swTool + $swSafe) | ConvertTo-Json -Compress -Depth 4)
    Check ($swSafe.Count -eq 1 -and $swSafe[0].name -eq 'ZZ Safe' -and (@($swSafe[0].versions | ForEach-Object { $_.version }) -join ',') -match '2\.56' -and @($swSafe[0].versions).Count -eq 2 -and $swSafe[0].devices -eq 4) 'software (2.80.70): a version in its name - one program with its versions, not a row each' ($swSafe | ConvertTo-Json -Compress -Depth 4)
    Check ($swList.ok -and $swTool -and $swTool.devices -eq 4 -and $swTool.publisher -eq 'ZZ Corp' -and (@($swTool.versions | ForEach-Object { $_.version }) -join ',') -eq '1.0,2.0' -and -not $swTool.app -and $swLinked.app -eq $linkedName -and -not @($swList.items | Where-Object { $_.name -eq 'ZZ Phone App' }).Count -and $swDev.ok -and @($swDev.devices).Count -eq 1 -and $swDev.devices[0].name -eq 'PC-OLD-1' -and -not (Invoke-Api '/api/software-devices' @{ id = '../x' }).ok) 'software (2.80.26): every program by name with its versions and devices, Windows only, the catalog app it is; one version''s devices' "$($swList | ConvertTo-Json -Compress -Depth 5) / $($swDev | ConvertTo-Json -Compress -Depth 4)"
    Check (-not (Invoke-Api '/api/device-find' @{ query = "x') or (1 eq 1" }).ok -and -not (Invoke-Api '/api/device-apps' @{ id = '../x' }).ok) 'by device: a name that isn''t a device name and an ID that isn''t one are refused'
    # 2.80.4: Sync now watched by the server - the bell's line once the device checked in.
    $logFrom = [int](Invoke-Api '/api/log' @{ from = 0 }).next
    $ws = Invoke-Api '/api/device-sync' @{ id = $md9; name = 'PC-ZZ-WATCH' }
    $wDeadline = (Get-Date).AddSeconds(40); $wText = ''
    do { Start-Sleep -Milliseconds 700; $wText = (@((Invoke-Api '/api/log' @{ from = $logFrom }).lines) | ForEach-Object { $_.Text }) -join "`n" }
    while ((Get-Date) -lt $wDeadline -and $wText -notmatch 'PC-ZZ-WATCH checked in with Intune after the sync')
    Check ($ws.ok -and $wText -match 'PC-ZZ-WATCH checked in with Intune after the sync' -and -not (Invoke-Api '/api/device-logs-start' @{ id = $md8 }).ok) 'Sync now: the server says when the device checked in; Collect logs is gone' "$($ws | ConvertTo-Json -Compress) $wText"
    # 2.80.5: Get error summary - asked, a second ask refused while it waits, then read back with the app named by the catalog.
    $sumFrom = [int](Invoke-Api '/api/log' @{ from = 0 }).next
    $sa = Invoke-Api '/api/device-summary-start' @{ id = $md7; name = 'PC-ZZ-SUM' }
    $sb = Invoke-Api '/api/device-summary-start' @{ id = $md7; name = 'PC-ZZ-SUM' }
    $sDeadline = (Get-Date).AddSeconds(40); $sg = $null
    do { Start-Sleep -Milliseconds 700; $sg = Invoke-Api '/api/device-summary' @{ id = $md7 } } while ((Get-Date) -lt $sDeadline -and $sg.state -ne 'ready')
    $sLog = (@((Invoke-Api '/api/log' @{ from = $sumFrom }).lines) | ForEach-Object { $_.Text }) -join "`n"
    Check ($sa.ok -and $sa.synced -and -not $sb.ok -and $sg.state -eq 'ready' -and $sg.text -match [regex]::Escape("App $appSum (no longer in Intune): 0x87D1041C - The installer finished") -and $sg.text -match 'Office programs running: OUTLOOK' -and $sLog -match 'Error summary of PC-ZZ-SUM is ready') 'Get error summary: asked once, read back from the script''s output with the error in words, the bell told' "$($sa | ConvertTo-Json -Compress) $($sb | ConvertTo-Json -Compress) $($sg | ConvertTo-Json -Compress) $sLog"
    # 2.80.74: Retry now as a platform script - set up for one device and app, a second ask refused while it waits, the bell's
    # line once it ran (its script and group removed); a device without an Entra object refused; the script itself sound.
    $rtFrom = [int](Invoke-Api '/api/log' @{ from = 0 }).next
    $ra = Invoke-Api '/api/device-retry' @{ id = $md7; appId = $appSum; app = 'ZZ Retry App' }
    $rb = Invoke-Api '/api/device-retry' @{ id = $md7; appId = $appSum; app = 'ZZ Retry App' }
    $rNo = Invoke-Api '/api/device-retry' @{ id = $md7; appId = 'not-an-id'; app = 'ZZ Retry App' }
    $rDeadline = (Get-Date).AddSeconds(40); $rLog = ''
    do { Start-Sleep -Milliseconds 700; $rLog = (@((Invoke-Api '/api/log' @{ from = $rtFrom }).lines) | ForEach-Object { $_.Text }) -join "`n" } while ((Get-Date) -lt $rDeadline -and $rLog -notmatch 'Retry now: PC-ZZ-SUM cleared ZZ Retry App')
    $rAgain = Invoke-Api '/api/device-retry' @{ id = $md7; appId = $appSum; app = 'ZZ Retry App' }
    Check ($ra.ok -and $ra.synced -and $ra.device -eq 'PC-ZZ-SUM' -and -not $rb.ok -and $rb.error -like '*Asked already*' -and -not $rNo.ok -and $rLog -match 'Retry now: PC-ZZ-SUM cleared ZZ Retry App' -and $rAgain.ok) 'Retry now (2.80.74): a platform script for the device - asked once, said in the bell when it ran, asked again after' "$($ra | ConvertTo-Json -Compress) / $($rb | ConvertTo-Json -Compress) / $rLog"
    $rsText = & { . (Join-Path $repoRoot 'code\Web\WebGroups.ps1'); Get-WebRetryScript -AppId $appSum }
    $rsErr = $null; [void][System.Management.Automation.Language.Parser]::ParseInput($rsText, [ref]$null, [ref]$rsErr)
    $rsWants = @("`$AppId = '$appSum'", "-TaskName 'ICA retry*'", 'DeleteExpiredTaskAfter', 'EndBoundary', '-EncodedCommand', 'Unregister-ScheduledTask -TaskName ''$name''')
    Check (-not @($rsErr).Count -and -not @($rsWants | Where-Object { -not $rsText.Contains($_) }).Count) 'Retry now (2.80.74): the script parses, clears this app only, and its one-time task removes itself (expires too; old ones removed first)' ((@($rsErr) -join ' | ') + ' missing: ' + (@($rsWants | Where-Object { -not $rsText.Contains($_) }) -join ' | '))
    $lk = Get-Content -LiteralPath $linksFile -Raw | ConvertFrom-Json
    $lk.PSObject.Properties.Remove($relOldName); [System.IO.File]::WriteAllText($linksFile, ($lk | ConvertTo-Json -Depth 4))
    $dvAdd = Invoke-Api '/api/older-group' @{ name = $relOldName; group = $olderGroup; addIds = @($oldEntra3); confirmExisting = $true }
    if ($dvAdd.ok) { [void](Wait-TestJob $dvAdd.job) }
    $lkDv = (Get-Content -LiteralPath $linksFile -Raw | ConvertFrom-Json).$relOldName
    Check ($dvAdd.ok -and $dvAdd.added -eq 1 -and $dvAdd.only -and $lkDv.only -and (@($lkDv.ids) -join ',') -eq $oldEntra3) 'by device: one device put in the app''s update group - made for it, the group holds only the devices chosen' ($dvAdd | ConvertTo-Json -Compress)
    # Another group for one device (2.38.103, a group the app is Required for): only added - the app's own group stays kept.
    $dvOther = Invoke-Api '/api/older-group' @{ name = $relOldName; group = 'SG-ZZ-Exists'; addIds = @($oldEntra3); confirmExisting = $true; stay = $true }
    if ($dvOther.ok) { [void](Wait-TestJob $dvOther.job) }
    $lkOther = (Get-Content -LiteralPath $linksFile -Raw | ConvertFrom-Json).$relOldName
    Check ($dvOther.ok -and $lkOther.group -eq $olderGroup -and (@($lkOther.ids) -join ',') -eq $oldEntra3 -and -not $lkOther.stay) 'by device (2.38.103): a device put in another group of the app - its own update group and the devices kept in it stay as they are' (@{ r = $dvOther; link = $lkOther } | ConvertTo-Json -Compress -Depth 4)
    # 2.38.117: a device By device found older in its own inventory, but not (yet) in the app's list - put in, not refused.
    $dvLag = Invoke-Api '/api/older-group' @{ name = $relOldName; group = $olderGroup; addIds = @('e1e1e1e1-0000-4000-8000-000000000077'); confirmExisting = $true }
    if ($dvLag.ok) { [void](Wait-TestJob $dvLag.job) }
    $lkLag = (Get-Content -LiteralPath $linksFile -Raw | ConvertFrom-Json).$relOldName
    Check ($dvLag.ok -and @($lkLag.ids) -contains 'e1e1e1e1-0000-4000-8000-000000000077') 'by device (2.38.117): a device the app''s inventory list doesn''t have yet is put in the group, not refused' ($dvLag | ConvertTo-Json -Compress)
    # 2.38.120: such a device isn't taken out again as "no longer older" before the list catches up - kept a few days.
    $fr = $lkLag.fresh.'e1e1e1e1-0000-4000-8000-000000000077'
    if ($fr -is [datetime]) { $fr = $fr.ToString('yyyy-MM-dd') }
    $dvLag2 = Invoke-Api '/api/older-group' @{ name = $relOldName; group = $olderGroup }
    if ($dvLag2.ok) { [void](Wait-TestJob $dvLag2.job) }
    $lkLag2 = (Get-Content -LiteralPath $linksFile -Raw | ConvertFrom-Json).$relOldName
    Check ([string]$fr -eq (Get-Date).ToString('yyyy-MM-dd') -and @($lkLag2.ids) -contains 'e1e1e1e1-0000-4000-8000-000000000077' -and $lkLag2.fresh) 'by device (2.38.120): a device put in before the app''s list had it is kept when the group is updated' (($lkLag2 | ConvertTo-Json -Compress -Depth 4) + ' / ' + ($dvLag2 | ConvertTo-Json -Compress))
    $rmOld = Invoke-Api '/api/older-group-remove' @{ name = $relOldName }
    Check (-not $rmOld.ok -and $rmOld.error -like '*still report an older version*' -and (Get-Content -LiteralPath $linksFile -Raw | ConvertFrom-Json).$relOldName) 'older devices (2.38.100): Remove the group is refused while a device still has an older version - nothing forgotten' ($rmOld | ConvertTo-Json -Compress)
    # A group the devices belong in (stay, 2.38.103): Remove only stops keeping it current - not taken off the app, not deleted.
    $lk = Get-Content -LiteralPath $linksFile -Raw | ConvertFrom-Json; $keepLink = $lk.$relOldName | ConvertTo-Json -Depth 4 | ConvertFrom-Json
    $lk.$relOldName | Add-Member -NotePropertyName stay -NotePropertyValue $true -Force; [System.IO.File]::WriteAllText($linksFile, ($lk | ConvertTo-Json -Depth 4))
    $rmStay = Invoke-Api '/api/older-group-remove' @{ name = $relOldName }
    $lkStay = (Get-Content -LiteralPath $linksFile -Raw | ConvertFrom-Json).$relOldName
    Check ($rmStay.ok -and $rmStay.kept -and -not $rmStay.inEntra -and -not $rmStay.deployed -and -not ($lkStay -and $lkStay.group)) 'older devices (2.38.103): Remove on a group the devices belong in only stops keeping it current - nothing deleted, nothing sent' ($rmStay | ConvertTo-Json -Compress)
    $lk = Get-Content -LiteralPath $linksFile -Raw | ConvertFrom-Json; $lk | Add-Member -NotePropertyName $relOldName -NotePropertyValue $keepLink -Force; [System.IO.File]::WriteAllText($linksFile, ($lk | ConvertTo-Json -Depth 4))
    Check ($og3.ok -and $og3.added -eq 1 -and $og3.only -and $og3.left -eq 1 -and $lk3.only -and @($lk3.ids) -contains $oldEntra3 -and -not (@($lk3.ids) -contains $oldEntra1) -and $og4.ok -and $og4.added -eq 1 -and $og4.only -and $od4.only -and (@($od4.devices | Where-Object { $_.inGroup }).entraId -eq $oldEntra3) -and $og5.ok -and $og5.added -eq 2 -and -not $og5.only -and -not $lk5.only) 'older devices (2.38.99): only the ticked devices go in, the group keeps to them, ticking all puts it back to every device' (@($og3, $og4, $og5) | ConvertTo-Json -Compress -Depth 3)
    # Release rings (test mode keeps settings in memory only): the release is judged as ring 1 of 2.
    [void](Invoke-Api '/api/prefs-save' @{ releaseRingsText = 'Early adopters: SG-ZZ-Exists' })
    $ri2 = Invoke-Api '/api/release-info' @{ name = $relName }
    Check (@($ri2.rings).Count -eq 2 -and $ri2.rings[1].name -eq 'Early adopters' -and $ri2.pilotStatus.ringCount -eq 2 -and $ri2.pilotStatus.action -eq 'hold') 'release rings: listed, and the release is judged in ring 1 of 2 (still held: too many failed)' ($ri2 | ConvertTo-Json -Compress -Depth 5)
    Check (-not (Invoke-Api '/api/prefs-save' @{ releaseRingsText = 'no colon here' }).ok) 'release rings: a line without "Name:" is refused'
    [void](Invoke-Api '/api/prefs-save' @{ releaseRingsText = '' })
    # Alerts: a test to Teams (kept in memory in test mode) and an email through Graph.
    [void](Invoke-Api '/api/prefs-save' @{ alerts = @{ level = 'attention'; webhookUrl = 'https://example.invalid/workflows/abc'; mailFrom = 'reports@contoso.com'; mailTo = @('it@contoso.com') } })
    $prefsNow = Invoke-Api '/api/prefs'
    Check ($prefsNow.alerts.webhookSet -and -not ($prefsNow | ConvertTo-Json -Depth 6 -Compress).Contains('example.invalid')) 'alerts: the page learns a webhook is saved, never its address'
    $at = Invoke-Api '/api/alert-test'
    Check ($at.ok -and $at.message -like '*Teams*' -and $at.message -like '*email*') 'alerts: the test goes to Teams and by email' ($at | ConvertTo-Json -Compress)
    [void](Invoke-Api '/api/prefs-save' @{ alerts = @{ level = 'off'; clearWebhook = $true; mailFrom = ''; mailTo = @() } })
    # The unattended run (-RunUpdates -PlanOnly) on the same test answers: decides, reports, changes nothing.
    $env:INTUNE_CATALOG_TEST_GRAPH = $answersFile
    try { $runOut = (& $hostExe -NoLogo -NoProfile -ExecutionPolicy Bypass -File $entry -RunUpdates -PlanOnly 2>&1 | Out-String) }
    finally { Remove-Item Env:\INTUNE_CATALOG_TEST_GRAPH -ErrorAction SilentlyContinue }
    $reportHtml = [regex]::Match($runOut, 'Report: (.+?\.html)').Groups[1].Value.Trim()
    $runReport = if ($reportHtml -and (Test-Path -LiteralPath ($reportHtml -replace '\.html$', '.json'))) { Get-Content -LiteralPath ($reportHtml -replace '\.html$', '.json') -Raw | ConvertFrom-Json } else { $null }
    $runItem = if ($runReport) { @($runReport.items) | Where-Object { $_.app -eq $relName } | Select-Object -First 1 } else { $null }
    Check ($runReport -and $runReport.planOnly -and $runItem.outcome -eq 'hold' -and (Test-Path -LiteralPath $reportHtml)) 'nightly run (plan only): reports the pilot release as held, in HTML and JSON' $runOut
    Check ((Invoke-Api '/api/app-get' @{ name = $relName }).app.appId -eq $relCurrent) 'nightly run (plan only): nothing changed'
    $cleanItem = if ($runReport) { @($runReport.items) | Where-Object { $_.app -eq $relOldName -and $_.outcome -eq 'cleanup' } | Select-Object -First 1 } else { $null }
    Check ($cleanItem -and $cleanItem.text -like '*1.0*' -and $cleanItem.text -like '*1.5 is kept*') 'nightly run (plan only): reports the old superseded version for clean-up, keeping the newest' $runOut
    $runs = Invoke-Api '/api/update-runs'
    Check ($runs.ok -and @($runs.runs).Count -ge 1 -and -not $runs.running) 'nightly run: listed for Settings, not running any more' ($runs | ConvertTo-Json -Compress -Depth 3)
    $row = @((Invoke-Api '/api/catalog').apps) | Where-Object { $_.name -eq $relName }
    Check ($row.managed -and $row.pilotVersion -eq '2.0') 'release: the Apps list shows the pilot version'
    $prom = Invoke-Api '/api/release-promoted' @{ name = $relName }
    $promApp = (Invoke-Api '/api/app-get' @{ name = $relName }).app
    Check ($prom.ok -and $promApp.appId -eq $relPilot -and $promApp.metadata.appVersion -eq '2.0' -and $promApp.metadata.installCommand -like "*--version '2.0'*" -and (@($promApp.releases | Where-Object { $_.state -eq 'previous' -and $_.appId -eq $relCurrent }).Count -eq 1) -and -not @($promApp.releases | Where-Object { $_.state -eq 'pilot' }).Count) 'release: promoted - the pilot app is current, pinned to 2.0, the old one kept as previous' ($promApp | ConvertTo-Json -Compress -Depth 5)
    $cl = Invoke-Api '/api/release-cleanup' @{ name = $relOldName }
    $clApp = (Invoke-Api '/api/app-get' @{ name = $relOldName }).app
    Check ($cl.ok -and @($cl.removed) -contains '1.0' -and @($cl.kept) -contains '1.5' -and @($clApp.releases).Count -eq 1 -and $clApp.releases[0].appId -eq $relPrevB) 'clean-up: 1.0 taken out of 1.5''s supersedence and deleted; 1.5 kept for rollback' ($cl | ConvertTo-Json -Compress)
    $rb = Invoke-Api '/api/release-rolledback' @{ name = $relOldName }
    $rbApp = (Invoke-Api '/api/app-get' @{ name = $relOldName }).app
    Check ($rb.ok -and $rbApp.appId -eq $relPrevB -and $rbApp.metadata.appVersion -eq '1.5' -and $rbApp.metadata.installCommand -like "*--version '1.5'*" -and @($rbApp.releases | Where-Object { $_.appId -eq $relCur3 -and $_.state -eq 'rolledback' }).Count -eq 1 -and @($rbApp.blockedVersions) -contains '2.0') 'rollback: 1.5 is current again, pinned; 2.0 kept as rolled back (never a rollback target) and not released again by itself' ($rbApp | ConvertTo-Json -Compress -Depth 5)
    # 2.80.28: the rollback is kept as a known problem of its package (said by the check and the Release dialog); its
    # version's known vulnerabilities looked up in the NVD (the test answers) and judged for 1.5; the NVD product set by hand.
    $ckBefore = Invoke-Api '/api/app-check' @{ name = $relOldName }
    $cvNow = Invoke-Api '/api/app-cve-now' @{ name = $relOldName }
    $ckAfter = Invoke-Api '/api/app-check' @{ name = $relOldName }
    $relInfo = Invoke-Api '/api/release-info' @{ name = $relOldName }
    $cpeSet = Invoke-Api '/api/app-quick' @{ name = $relOldName; field = 'cpe'; value = 'cpe:2.3:a:Other:Name:1.0' }
    $cpeBad = Invoke-Api '/api/app-quick' @{ name = $relOldName; field = 'cpe'; value = 'no colon here' }
    $cpeCheck = Invoke-Api '/api/app-check' @{ name = $relOldName }
    $cpeReset = Invoke-Api '/api/app-quick' @{ name = $relOldName; field = 'cpe'; value = '' }
    Check ($ckBefore.ok -and @($ckBefore.items | Where-Object { $_.level -eq 'warn' -and $_.text -match 'rolled back 1x \(2\.0\)' }).Count -eq 1 -and -not $ckBefore.cves.checked -and $ckBefore.cves.product -eq 'vendor:zzmanaged' -and
        $cvNow.ok -and $cvNow.cves.count -eq 1 -and $cvNow.cves.max -eq 8.1 -and $ckAfter.level -eq 'err' -and @($ckAfter.items | Where-Object { $_.level -eq 'err' -and $_.text -match 'CVE-2026-1111' }).Count -eq 1 -and @($ckAfter.checked) -contains 'vulnerabilities' -and
        @($relInfo.preflight | Where-Object { $_ -match 'Before here: .*rolled back' }).Count -eq 1 -and
        $cpeSet.ok -and $cpeSet.cpe -eq 'other:name' -and -not $cpeBad.ok -and $cpeCheck.cves.product -eq 'other:name' -and -not $cpeCheck.cves.checked -and $cpeReset.ok -and $cpeReset.cpe -eq 'vendor:zzmanaged' -and -not (Invoke-Api '/api/app-get' @{ name = $relOldName }).app.cpe) 'check before sending (2.80.28): the rollback a known problem (check and Release dialog), the NVD asked and its version judged, the NVD product set, refused and reset' "$($ckAfter | ConvertTo-Json -Depth 6 -Compress) / $($relInfo.preflight -join ' | ')"
    # 2.80.35: every program on devices judged by the NVD's kept answers - its product set by hand, its versions judged; set to none; refused; guessed again.
    # 2.80.63: read once, the list is kept (not stale); a product set by hand throws it away, in memory and on disk - the
    # next read works it out anew, not the copy from before (stale) with the old product.
    $swKept = Invoke-Api '/api/software'
    $swCpe = Invoke-Api '/api/software-cpe' @{ name = 'ZZ Tool 2.0'; value = 'cpe:2.3:a:vendor:zzmanaged:*:*' }
    $swAfter = Invoke-Api '/api/software'
    Check ($swKept.ok -and -not $swKept.stale -and $swAfter.ok -and -not $swAfter.stale -and (@($swAfter.items | Where-Object { $_.name -eq 'ZZ Tool' })[0].cve.product -eq 'vendor:zzmanaged')) 'software: kept once read; a product set by hand reads it anew - not the copy on disk' (@{ kept = $swKept.stale; after = $swAfter.stale } | ConvertTo-Json -Compress)
    $swCve = @((Invoke-Api '/api/software' @{ fresh = $true }).items | Where-Object { $_.name -eq 'ZZ Tool' })[0].cve
    $swNone = Invoke-Api '/api/software-cpe' @{ name = 'ZZ Tool'; value = '-' }
    # Sweep 2.80.66: the copy on disk only for whoever asks (the page, kept) - the nightly run asks without and reads Intune.
    $swKeptFile = Join-Path $repoRoot 'data/logs/software-list.json'
    Set-Content -LiteralPath $swKeptFile -Value '{"ok":true,"at":"2026-01-01T00:00:00Z","items":[{"name":"ZZ Old Copy","publisher":"","devices":1,"versions":[]}]}' -Encoding UTF8
    $swPage = Invoke-Api '/api/software' @{ kept = $true }; $swNight = Invoke-Api '/api/software'
    Check ($swPage.ok -and $swPage.stale -and @($swPage.items)[0].name -eq 'ZZ Old Copy' -and $swNight.ok -and -not $swNight.stale -and -not @($swNight.items | Where-Object { $_.name -eq 'ZZ Old Copy' }).Count) 'software: the copy on disk for the page (kept, stale) - without kept (the nightly run) Intune is read' (@{ page = $swPage.stale; night = $swNight.stale } | ConvertTo-Json -Compress)
    $swCveNone = @((Invoke-Api '/api/software' @{ fresh = $true }).items | Where-Object { $_.name -eq 'ZZ Tool' })[0].cve
    $swBad = Invoke-Api '/api/software-cpe' @{ name = 'ZZ Tool'; value = 'no product here' }
    $swBack = Invoke-Api '/api/software-cpe' @{ name = 'ZZ Tool'; value = '' }
    Check ($swCpe.ok -and $swCpe.product -eq 'vendor:zzmanaged' -and $swCve.product -eq 'vendor:zzmanaged' -and $swCve.checked -and $swCve.max -eq 8.1 -and $swCve.devices -eq 3 -and
        (@($swCve.versions.PSObject.Properties.Name) -join ',') -eq '1.0' -and @($swCve.versions.'1.0'.ids) -contains 'CVE-2026-1111' -and
        $swNone.ok -and $swCveNone -and $swCveNone.product -eq '' -and -not $swCveNone.max -and -not $swBad.ok -and $swBack.ok) 'software (2.80.35): a program''s NVD product set by hand, its versions judged by the kept answers; set to none, refused, guessed again' "$($swCve | ConvertTo-Json -Compress -Depth 6) / $($swCveNone | ConvertTo-Json -Compress -Depth 4)"
    # 2.80.35: the NVD API key - kept, the page learns only that one is saved; a wrong one refused; removed.
    $nvdOk = Invoke-Api '/api/prefs-save' @{ nvdApiKey = 'abcdef12-3456-7890-abcd-ef1234567890' }
    $nvdPrefs = Invoke-Api '/api/prefs'
    $nvdBad = Invoke-Api '/api/prefs-save' @{ nvdApiKey = 'not a key' }
    # 2.80.36: Test the key - the saved one, one pasted, a refused one, none at all.
    $nvdT1 = Invoke-Api '/api/nvd-test' @{ key = '' }; $nvdT2 = Invoke-Api '/api/nvd-test' @{ key = 'ffffffff-0000-1111-2222-333333333333' }; $nvdT3 = Invoke-Api '/api/nvd-test' @{ key = 'short' }
    $nvdClear = Invoke-Api '/api/prefs-save' @{ clearNvdKey = $true }
    $nvdT4 = Invoke-Api '/api/nvd-test' @{ key = '' }
    Check ($nvdT1.ok -and $nvdT1.message -match 'takes this key' -and -not $nvdT2.ok -and $nvdT2.error -match 'refused this key' -and -not $nvdT3.ok -and $nvdT3.error -match 'looks wrong' -and -not $nvdT4.ok -and $nvdT4.error -match 'Paste a key') 'NVD API key (2.80.36): Test the key - the saved one taken, another refused, a malformed one and none said' "$($nvdT1 | ConvertTo-Json -Compress) / $($nvdT2 | ConvertTo-Json -Compress)"
    # (Test mode never writes the settings file - each save says so; what counts is what the server holds.)
    Check ($nvdPrefs.nvdKeySet -and -not ($nvdPrefs | ConvertTo-Json -Depth 8 -Compress).Contains('abcdef12-3456') -and -not $nvdBad.ok -and $nvdBad.error -match 'looks wrong' -and -not (Invoke-Api '/api/prefs').nvdKeySet) 'NVD API key (2.80.35): saved, the page learns only that it is, a wrong one refused, removed' "$($nvdOk | ConvertTo-Json -Compress) / $($nvdPrefs.nvdKeySet) / $($nvdBad | ConvertTo-Json -Compress) / $($nvdClear | ConvertTo-Json -Compress)"
    # 2.80.34: a catalog app taken off one device - its uninstall group, the device's Entra ID object, its Required
    # groups said (Required wins in Intune), out of its own install group; a removal app's install group; a bad request refused.
    $tdU = Invoke-Api '/api/target-devices' @{ name = $relOldName; role = 'uninstallFor'; deviceIds = @($md1) }
    $tdR = Invoke-Api '/api/target-devices' @{ name = $relOldName; role = 'requiredFor'; deviceIds = @($md1) }
    Check ($tdU.ok -and $tdU.group -match 'uninstall' -and @($tdU.devices).Count -eq 1 -and $tdU.devices[0].entraId -eq 'eeee0000-0000-4000-8000-0000000000d1' -and $tdU.devices[0].name -eq 'PC-T1' -and
        @($tdU.conflicts | Where-Object { $_.device -eq 'PC-T1' -and @($_.groups) -contains 'SG-ZZ-Exists' }).Count -eq 1 -and
        $tdR.ok -and $tdR.group -match 'install' -and -not @($tdR.conflicts).Count -and
        -not (Invoke-Api '/api/target-devices' @{ name = $relOldName; role = 'availableFor'; deviceIds = @($md1) }).ok -and -not (Invoke-Api '/api/target-devices' @{ name = $relOldName; role = 'uninstallFor'; deviceIds = @('not-a-guid') }).ok) 'target devices (2.80.34): uninstall group, Entra ID object, Required groups said; install group for a removal app; bad role or device refused' ($tdU | ConvertTo-Json -Depth 5 -Compress)
    $clPlan = Invoke-Api '/api/release-cleanup' @{ name = $relOldName; planOnly = $true }
    Check ($clPlan.ok -and @($clPlan.plan) -contains '2.0' -and @($clPlan.kept).Count -eq 0) 'clean-up: the rolled-back 2.0 would be deleted too; nothing superseded is left to keep' ($clPlan | ConvertTo-Json -Compress)
    # 2.38.96: never the app's own current release - an App ID set (by hand) to one of its old releases isn't deleted.
    $guardName = 'ZZ Graph Rel Guard'; $guardId = '0a0a0a0a-1111-2222-3333-555555555555'
    $guardApp = & $relApp $guardName $relPilot
    $guardApp.appId = $guardId; $guardApp.metadata.appVersion = '1.0'
    $guardApp.releases = @(@{ version = '1.5'; appId = '0b0b0b0b-1111-2222-3333-555555555555'; state = 'previous'; at = '2026-11-01 10:00' }, @{ version = '1.0'; appId = $guardId; state = 'previous'; at = '2026-10-01 10:00' })
    [System.IO.File]::WriteAllText((Join-Path $catDir ($guardName.Replace(' ', '-') + '.json')), ($guardApp | ConvertTo-Json -Depth 6), (New-Object System.Text.UTF8Encoding($false)))
    $created.Add($guardName)
    $gc = Invoke-Api '/api/release-cleanup' @{ name = $guardName }
    Check (-not @($gc.removed).Count -and (@($gc.failed) -join ' ') -like '*current or pilot release*' -and -not @(& $calls | Where-Object { $_.method -eq 'DELETE' -and $_.uri -like "*/mobileApps/$guardId" }).Count) 'clean-up (2.38.96): an old release that is the app''s current one in Intune is never deleted' ($gc | ConvertTo-Json -Compress)
    $wd = Invoke-Api '/api/release-withdrawn' @{ name = $relWithdrawName }
    $wdApp = (Invoke-Api '/api/app-get' @{ name = $relWithdrawName }).app
    Check ($wd.ok -and $wd.deleted -and $wdApp.appId -eq $relCurrent -and -not @($wdApp.releases).Count -and @($wdApp.blockedVersions).Count -eq 1) 'release: withdrawn - deleted from Intune, the current release stays, the version isn''t released again by itself' ($wd | ConvertTo-Json -Compress)

    foreach ($n in @($created)) {
        $r = Invoke-Api '/api/app-remove' @{ name = $n }
        Check ($r.ok) "the test app '$n' is removed again" ($r | ConvertTo-Json -Compress)
        if ($r.ok) { [void]$created.Remove($n) }
    }
    Stop-IcaTestServer $proc
    Check ($proc.HasExited) 'the server stops'
}
finally {
    if (-not $proc.HasExited) {
        foreach ($n in @($created)) { try { [void](Invoke-Api '/api/app-remove' @{ name = $n }) } catch { } }
        try { $proc.Kill() } catch { }
    }
    if ($null -ne $settingsBackup) { Set-Content -LiteralPath $settingsPath -Value $settingsBackup -Encoding UTF8 } else { Remove-Item -LiteralPath $settingsPath -Force -ErrorAction SilentlyContinue }
    Remove-Item -LiteralPath $outFile, $answersFile, "$answersFile.calls" -Force -ErrorAction SilentlyContinue
}

Write-Host ""
if ($failures.Count -eq 0) { Write-Host "PASSED: $passed check(s)." -ForegroundColor Green; exit 0 }
Write-Host "FAILED: $($failures.Count) of $($passed + $failures.Count)." -ForegroundColor Red
exit 1
