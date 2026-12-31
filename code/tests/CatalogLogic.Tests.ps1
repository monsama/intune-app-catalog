<#
.SYNOPSIS
    Plain, no-framework unit tests for this app's pure, side-effect-free
    catalog logic - the part of this app (under .\Private\Catalog\) that
    doesn't touch WinForms or Microsoft Graph and can genuinely run
    headless.

.DESCRIPTION
    No Pester dependency deliberately - PowerShell Gallery isn't reachable
    from every environment this might need to run in (including the one
    this suite was first written in), and a single self-contained script
    with a tiny assertion helper is enough for the handful of pure
    functions this app actually has. If Pester ever becomes available
    where this runs, these Assert-* calls could be swapped for
    Should/It blocks without changing what's actually being checked.

    IMPORTANT - what this suite does NOT and CANNOT cover: almost all of
    this app's real behavior lives inside WinForms button-click closures
    and embedded scripts that make live Microsoft Graph calls - neither
    is unit-testable this way (WinForms isn't even available outside
    Windows, and Graph calls need a real tenant). This suite is
    deliberately narrow: it only exercises the handful of functions that
    are pure logic with no UI or network dependency. A green run here is
    NOT proof the GUI or the Intune-facing flows work - see this file's
    own header comment in the repo root for what would actually be needed
    to test those (a real sandbox tenant for Graph-facing flows, a
    Windows UI-automation framework for the WinForms flows - both real
    projects in their own right, not something this suite attempts).

    Extracts the functions under test directly from the real script's AST
    (never a hand-copied duplicate) so this suite can't silently drift
    from what actually ships - if a targeted function's signature changes
    incompatibly, these tests fail loudly instead of quietly testing a
    stale copy.

.EXAMPLE
    pwsh -NoProfile -File tests/CatalogLogic.Tests.ps1
#>

$ErrorActionPreference = "Stop"
$script:failures = New-Object System.Collections.Generic.List[string]
$script:passCount = 0

function Assert-Equal {
    param($Expected, $Actual, [string]$Because)
    if ("$Expected" -ne "$Actual") {
        $script:failures.Add("$Because`n    Expected: $Expected`n    Actual:   $Actual")
    } else {
        $script:passCount++
    }
}

function Assert-True {
    param([bool]$Condition, [string]$Because)
    if (-not $Condition) {
        $script:failures.Add("$Because`n    Expected: truthy`n    Actual:   falsy")
    } else {
        $script:passCount++
    }
}

function Assert-Null {
    param($Value, [string]$Because)
    if ($null -ne $Value) {
        $script:failures.Add("$Because`n    Expected: `$null`n    Actual:   $Value")
    } else {
        $script:passCount++
    }
}

# ---------------------------------------------------------------
# Extract the pure functions under test straight from the real source
# files under .\Private\ (never a hand-copied duplicate)
# ---------------------------------------------------------------
# Scans every code\Private\**\*.ps1 file, so a function can move between
# files without this suite needing an update to keep finding it.
$repoRoot = Resolve-Path (Join-Path $PSScriptRoot "../..")
$privateRoot = Join-Path $repoRoot "code\Private"
$privateFiles = Get-ChildItem -Path $privateRoot -Filter "*.ps1" -Recurse

# Deliberately narrow list - only genuinely pure, side-effect-free
# functions. Adding a name here is a claim that function has NO WinForms
# and NO live Graph dependency; verify that before adding one.
$testableFunctionNames = @(
    "ConvertFrom-StoreSearchResult",
    "Get-ExpectedInstallRows",
    "Test-AppIsUncommon",
    # winget output (Winget.ps1)
    "ConvertFrom-WingetSearchOutput",
    "ConvertTo-WindowsArgument",
    # Security: secrets out of logs, folder paths (Helpers.ps1, AppFolders.ps1)
    "Protect-LogText",
    "Get-GroupLookupUris",
    "Test-AppFolderPath",
    "Get-WingetShowVerdict",
    "Compare-AppVersionText",
    # Diagnostics (Diagnostics.ps1)
    "Get-CatalogDiagnosticLines",
    "Get-SafeFileNameForApp",
    "Get-VersionStringsFromBytes",
    "Get-ExeVersionStrings",
    "ConvertTo-PlainJsonValue",
    "ConvertTo-WebJsonText",
    "Get-StarterAppSet",
    "Get-CleanupAppSet",
    "Get-CleanupStarterItem",
    "Get-DownloadAppSet",
    "Get-DownloadStarterItem",
    "Get-SetupAppSet",
    "Get-StarterWatchWinget",
    "Get-LanguagePresets",
    "Get-LanguagePreset",
    "Get-LanguageScriptHead",
    "Get-SetupStarterItem",
    "Get-ScriptStarterAppSet",
    # Who signed a file (Packaging.ps1, 2.38.71): the organisation read field by field
    "Test-InstallerFileHeader",
    "Get-ListedBaseName",
    # 2.36.0: what doesn't fit together in a package, winget's SHA256
    "Get-CommandPackageFiles",
    "Get-PackageConsistencyWarnings",
    "ConvertFrom-WingetInstallerSha256",
    "Get-DependencyOrderedApps",
    # The Checks window's one findings list (CheckFindings.ps1)
    "Get-IntuneCatalogDrift",
    "New-CheckFinding",
    "Find-IntuneNameMatches",
    "Get-IntuneLinkFindings",
    "Get-IntuneContentFindings",
    "Get-AuditSummaryTexts",
    "Get-AppDetailFindings",
    "Get-CheckValueText",
    "Get-UnknownAssignmentText",
    "Get-UnknownAssignmentFindings",
    "Get-AssignmentChangeFindings",
    "Get-MetadataWithoutOwnReleases",
    "Get-DeviceVersionCompareScript",
    "Set-ClearedFields",
    "Get-OwnContentFieldNames",
    "Test-OwnContentField",
    "Format-Count",
    "Test-KnownSelfUpdatingApp",
    "Test-AppUpdatesItself",
    "Get-ManagedWingetDetectionV1",
    "New-InstalledAppDetectionScriptV1",
    "Get-DependencyFindings",
    "Get-EntraGroupFindings",
    "Get-WingetFindings",
    "Get-CachedAuditFindings",
    "ConvertTo-CatalogEntryFromFetch",
    "Get-CatalogMetadataSimpleFields",
    "Get-CatalogMetadataFieldDiffs",
    "Get-ComparableDetectionRule",
    "ConvertTo-CatalogMetadataFromFetch",
    "Get-WingetIdFromInstallCommand",
    "Get-FirstWingetIdToken",
    "ConvertTo-DetectionRuleJson",
    "ConvertTo-JsonStringLiteral",
    "Merge-CatalogMetadata",
    # Supersedence: mapping, summary, compare, catalog and config JSON
    "ConvertTo-SupersedenceEntries",
    "Format-SupersedenceSummary",
    "Get-SupersedenceCompareKey",
    "ConvertTo-SupersedenceJson",
    "ConvertTo-CreateAppConfigJson",
    "Get-CreateAppTemplates",
    "ConvertTo-PsSingleQuotedContent",
    "ConvertTo-WingetOptionText",
    "Get-WingetCommandOptions",
    "Get-WingetCommandLines",
    "New-CommandBlock",
    "Get-ExeSilentSwitches",
    "Get-PackageScriptRunner",
    "Test-BlockValueText",
    "New-MsiCommandLines",
    "New-ExeCommandLines",
    "Get-InstallBlocks",
    "Get-ScriptCommandFile",
    "New-InstallFromBlocks",
    "ConvertFrom-InstalledNamePattern",
    "Get-DetectionBlocks",
    "New-DetectionFromBlocks",
    "Get-PackageScriptLockedLines",
    "Test-PackageScriptEdit",
    "Get-MarkerCommandPlaces",
    "Get-AppWingetInstallMethod",
    "Convert-AppWingetInstallMethod",
    "Get-DefaultAppMetadata",
    "Get-CatalogNameLookup",
    "Get-FriendlyIntuneAppType",
    "Test-IntuneLobMsiType",
    "Test-PackageRelativePath",
    "Get-SetupFileCandidates",
    "Expand-ZipSafely",
    "Get-PackageFolderFiles",
    "Test-PackagedIntuneAppType",
    "Get-ParsedMinOsRelease",
    "Get-FriendlyMinOsRelease",
    "Test-AppHasCustomConfig",
    "ConvertTo-AppRecord",
    # The other half of that round trip. Pure string building - it writes
    # JSON field by field rather than serialising, which is exactly why it
    # is worth a test.
    "ConvertTo-SingleAppJson",
    "ConvertTo-AppIcon",
    "ConvertTo-AppReleases",
    "Test-ReleaseVersionText",
    "Get-ManagedWingetDetection",
    "Get-WingetDetectFile",
    "Get-WingetMsixFamily",
    "Find-DependencyCycle",
    "Get-DeviceAttentionItems",
    "Get-PackageIssueKey",
    "Add-PackageIssue",
    "Get-PackageIssueSummary",
    "Get-SilentInstallWarning",
    "Get-AppSendCheck",
    "Get-CpeProduct",
    "Test-CpeMatchVersion",
    "ConvertTo-CveCacheItems",
    "Get-CveFindings",
    "Get-AppCredentialHealth",
    "Get-CveUrgentFix",
    "Get-StorePackageName",
    "Get-SoftwareMatchers",
    "Find-SoftwareCatalogApp",
    "Get-SoftwareLinkSuggestion",
    "Test-WindowsOwnPackage",
    "Get-SoftwareOutdated",
    "Set-DeviceAttentionKnown",
    "New-InstalledAppUninstallAllScript",
    "New-RemovedAppDetectionScript",
    "Test-WingetScopeFree",
    "Get-PeFileVersion",
    "Get-DetectionMismatchHint",
    "Set-DetectionNamePattern",
    "Get-DetectionNamePattern",
    "Set-ManagedAppPin",
    "Test-VersionDetectionRule",
    "Set-DetectionRuleVersion",
    "Get-ReleaseDecision",
    "ConvertTo-ReleasePolicy",
    "Test-OlderGroupNamePattern",
    "Test-StandardGroupNamePattern",
    "Get-StandardGroupNames",
    "ConvertTo-GroupNameSlug",
    "Format-ReleaseSpan",
    "Get-EffectiveReleaseRule",
    "Get-ReleaseRingGroups",
    "ConvertFrom-ReleaseRingText",
    "Get-ReleaseAssignmentSettings",
    "Get-ManagedRunAlert",
    "ConvertTo-AppReleaseRule",
    "ConvertTo-ReleaseRings",
    "ConvertTo-AlertSettings",
    "Test-ReleaseWindow",
    "Get-InstallErrorSummary",
    "Test-AutoWithdraw",
    "Get-CertificateHealth",
    "Get-InventorySuggestions",
    "Get-GateVersion",
    "Get-GonePilotReplacement",
    "Test-InventoryVersionOlder",
    "Get-TextLineDiff",
    "Get-MonthlyReportData",
    "ConvertFrom-WingetShowOutput",
    "Get-AppDetailsFill",
    "Get-WingetShowLabelMap",
    "Get-InstallerKind",
    "Get-InstallerProposal",
    "New-InstalledAppDetectionScript",
    "New-InstalledAppUninstallScript",
    "Get-ScriptAppTemplates",
    "Get-ScriptAppMarkerRule",
    "ConvertTo-AssignmentProfiles",
    "ConvertTo-DetectionFromInstalled",
    "ConvertFrom-WingetExportJson",
    "Get-AppUpdateOffer",
    "ConvertTo-PsLiteral",
    "Get-InstalledNamePattern",
    "Get-InventoryVersionSummary",
    "Get-InventoryNameSuggestions",
    "Get-StarterPackageLanguages",
    "Get-WingetManifestDisplayNames",
    "Get-IsoWeekText",
    "Test-LeftoverManagedPin",
    "Clear-ManagedAppPin",
    "Get-InventoryVersionState",
    "Get-InventoryVersionKey",
    "Get-OfficeAppKeys",
    "Get-OfficeProducts",
    "Get-StoreIdFromSync",
    "Get-OfficeStarterId",
    "Get-OfficeChannels",
    "Get-OfficeDefaultSettings",
    "ConvertTo-OfficeSettings",
    "ConvertTo-OfficeSuiteBody",
    "ConvertFrom-OfficeSuiteApp",
    "Get-OfficeSettingsSummary",
    "Get-OfficeSettingsDiff",
    "Test-StoreProductId",
    "Get-PermissionReport",
    "Set-PsadtTemplateValues",
    "New-IntuneWinPackage",
    "Test-PackageOwnFile",
    "Get-PackageSourceManifest",
    "Save-PackageSourceManifest",
    "Get-PackageSourceChanges",
    "Get-InstallErrorInfo",
    "Get-InstallErrorTop",
    "ConvertFrom-WingetInstallerUrl",
    "Get-DownloadCheckVerdict",
    "Add-WingetRetryReturnCode",
    "Set-AppRecordInvariants",
    "Get-MetadataLocalOnlyFields",
    "Copy-MetadataLocalOnlyFields",
    "Get-DefaultReturnCodes",
    "Get-MetadataCompareText",
    "Set-MarkerScriptVersion",
    "Get-StarterScriptsTarget",
    "Get-RolloutRound",
    "Set-RolloutRound",
    # 2.58.0: a Winget app delivered as a package
    "ConvertFrom-SimpleYaml",
    "Get-WingetManifestUrlPath",
    "Get-WebAppDeliveryArchitecture",
    "Select-WingetManifestInstaller",
    "Get-WingetPackageDelivery",
    "Get-WingetPackageInstallCommand",
    "Get-WingetPackageScript",
    "Get-ScriptVersionMismatch",
    "Test-ReleasePinned",
    "Test-ManagedAppEdit",
    "Set-AppWingetIdCommands",
    "Get-NonPackageAppHint",
    "Test-CompanyPortalName",
    "Get-ClosestGroupName",
    "ConvertFrom-WingetVersionsOutput",
    "Test-WauAppName",
    "Get-WauUse",
    "Test-WauCommandForId",
    "Get-WauCommandExtras",
    "Get-WauCommandId",
    "Get-ReleaseAvailableSettings",
    "Get-AppRecordFieldValues",
    "Get-AppRecordChanges",
    "Test-AppRecordFieldRevertable",
    "Set-AppRecordFieldJson",
    "Format-AppHistoryValue",
    "Format-DetectionRuleText",
    "ConvertTo-SignInSettings",
    "Get-EntraAuthorizeUrl",
    "Test-EntraIdTokenClaims",
    "Get-RetireGroups",
    "Get-RetireProgress",
    "Get-UninstallGroupProgress",
    "Get-InstallCountsFromRows",
    "Get-ListedMajorName",
    "Get-StarterAutoUpdate",
    "Get-ListedNameWithoutVersion",
    "Get-OlderEntriesScriptBlock",
    "Get-UserEntriesScriptBlock",
    "Update-RemovalAppScript",
    "ConvertTo-JsonStringArray",
    "ConvertTo-FriendlyGraphError",
    "Save-ScriptsToFolder",
    "ConvertTo-ScriptRecord",
    "ConvertTo-SingleScriptJson",
    "Get-SafeFileNameForScript",
    "ConvertTo-DisplayLineEndings",
    "ConvertTo-TemplateAppRecord",
    "Get-NormalizedInstallTimeMinutes",
    "Get-GroupFieldDiffs",
    "Format-GroupFieldDiffs",
    # Lives in CatalogIO.ps1 but only touches $Global:App.LastAuditResults.
    "Set-LastAuditCacheEntry",
    # Both touch the filesystem, which is not a WinForms or Graph
    # dependency - the tests below give them a real temp folder to look
    # at. Get-AppFolder comes with them because that is how they find the
    # packages folder, and it only reads $Global:App.AppFolders.
    "Get-PackageFolderIndex",
    "Resolve-AppPackagePath",
    "Get-AppFolder",
    "Get-AppFolderDefault",
    "Get-AppFolderKinds",
    # Lives in Helpers.ps1, not Private\Catalog\ - the scan below isn't
    # hardcoded to Catalog files, so adding the name here is enough. Pure
    # string normalization, no WinForms/Graph dependency despite living
    # next to code that has both. ConvertTo-DetectionRuleJson (and, via
    # it, Get-CatalogMetadataFieldDiffs) calls this directly - omitting it
    # here left this whole suite unable to even LOAD ("the term
    # 'ConvertTo-CanonicalLineEndings' is not recognized") the moment
    # either of those ran, silently as a load-time error rather than a
    # test failure, so it was never actually exercising the fix it was
    # meant to be able to cover.
    "ConvertTo-CanonicalLineEndings",
    # Plain-language Graph errors (Helpers.ps1)
    "Get-GraphPermissionHint",
    "ConvertTo-HomeFailureItems",
    "Test-GraphTokenRefreshDue",
    "ConvertTo-FriendlyGraphError",
    # Graph module vs. another module's libraries (GraphModuleConflict.ps1)
    "Test-GraphAssemblyConflictText",
    "Get-ModuleNameFromAssemblyPath",
    "Get-GraphAssemblyConflicts",
    "Test-SessionStartedWithoutProfile",
    "Format-GraphAssemblyConflictText",
    # Graph request log formatting (GraphLog.ps1) - pure string work
    "Get-GraphRequestPath",
    "Get-GraphRequestId",
    # A local catalog of platform scripts (ScriptCatalog.ps1)
    "ConvertTo-ScriptRecord",
    "ConvertTo-ScriptBool",
    "Get-SafeFileNameForScript",
    "Get-ScriptFieldDiffs",
    "ConvertTo-SingleScriptJson",
    "Save-ScriptsToFolder",
    "Import-ScriptsFromFolder",
    # Deleting several groups at once (Helpers.ps1) - pure planning work
    "Get-GroupDeletionPlan",
    "Format-GroupDeletionWarning",
    # What the token is allowed to do (GraphToken.ps1) - pure claim work
    "ConvertFrom-JwtPayload",
    "Get-GraphRoleRequirements",
    "Get-GraphRoleReport",
    "Format-GraphRoleReport",
    "Format-SetupChecklist",
    "Get-GraphErrorBodyMessage",
    "Get-GraphErrorRecordMessage",
    "Get-InnermostErrorMessage",
    "ConvertTo-GraphLogLine",
    "ConvertTo-GraphReadSummary",
    "Format-LogDuration",
    "ConvertTo-RunLogLine",
    # Install status report parsing (GraphReports.ps1) - pure table/string work
    "ConvertFrom-GraphReportTable",
    "Get-ReportColumnValue",
    "Format-InstallStatusError",
    "Format-InstallStatusTime",
    "ConvertTo-InstallStatusRow",
    "Get-InstallStateDetailText",
    "Merge-InstallStatusDeviceRows",
    "Format-InstallStatusSummary",
    "Test-InstallStatusRowMatchesFilter",
    "Get-AppInstallStatusRows",
    # Platform scripts (PlatformScripts.ps1) - body building and validation
    "ConvertTo-PlatformScriptBase64",
    "ConvertFrom-PlatformScriptBase64",
    "Get-PlatformScriptFileName",
    "Test-PlatformScriptInput",
    "New-PlatformScriptBody",
    "New-PlatformScriptAssignBody",
    "ConvertTo-PlatformScriptRow",
    "Get-PlatformScriptGroupNames",
    "ConvertTo-ScriptRunStateRow",
    "Format-ScriptRunSummary",
    # Assignments incl. exclusions (Assignments.ps1)
    "Get-AllTargetInfo",
    "Get-AssignmentKey",
    "Get-DesiredAssignmentEntries",
    "ConvertTo-CurrentAssignmentEntries",
    "Format-AssignmentLabel",
    "Get-AssignmentDiff",
    "New-AppAssignmentBody",
    "Get-AssignmentNotificationDiff",
    "Get-NotificationFinding",
    "Get-UnresolvedAssignmentGroups",
    "Get-AssignmentVerifyResult"
)

$funcAsts = New-Object System.Collections.Generic.List[object]
foreach ($file in $privateFiles) {
    $parseErrors = $null
    $tokens = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref]$tokens, [ref]$parseErrors)
    if ($parseErrors.Count -gt 0) {
        Write-Host "FAIL: $($file.FullName) has $($parseErrors.Count) syntax error(s) - fix before running tests." -ForegroundColor Red
        foreach ($e in $parseErrors) { Write-Host "  Line $($e.Extent.StartLineNumber): $($e.Message)" -ForegroundColor Red }
        exit 1
    }
    $found = $ast.FindAll({
        param($node)
        # Every top-level Private\ function is declared as "function
        # Global:Name" (see IntuneDeployment.ps1's header comment for why),
        # so the AST's own Name includes that "Global:" scope prefix - strip
        # it before comparing against the plain names below.
        $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $testableFunctionNames -contains ($node.Name -replace '^[A-Za-z]+:', '')
    }, $true)
    foreach ($m in $found) { $funcAsts.Add($m) }
}

$foundNames = @($funcAsts | ForEach-Object { $_.Name -replace '^[A-Za-z]+:', '' })
$missingNames = @($testableFunctionNames | Where-Object { $foundNames -notcontains $_ })
if ($missingNames.Count -gt 0) {
    Write-Host "FAIL: expected function(s) not found under $privateRoot`: $($missingNames -join ', ')" -ForegroundColor Red
    exit 1
}
$dupeNames = @($foundNames | Group-Object | Where-Object { $_.Count -gt 1 } | ForEach-Object { $_.Name })
if ($dupeNames.Count -gt 0) {
    Write-Host "FAIL: function(s) defined more than once under $privateRoot`: $($dupeNames -join ', ')" -ForegroundColor Red
    exit 1
}

foreach ($fn in $funcAsts) {
    . ([scriptblock]::Create($fn.Extent.Text))
}

# $Global:App.Apps is what Get-DefaultAppMetadata reads (its "default to
# depending on Winget AutoUpdate if it exists" check) - stubbed here since
# the real script's own startup (which populates this from the app-data
# folder) never runs in this harness.
$Global:App = @{}
$Global:App.Apps = New-Object System.Collections.Generic.List[object]

# $Global:App.DefaultAppSettings is what Get-DefaultAppMetadata now reads for
# every value it used to hardcode directly - stubbed with the exact same
# factory values the real script itself initializes this to, so this
# harness exercises the same defaults a real, never-customized install
# would compute. If the real script's own factory values above ever
# change, this needs updating to match, same as every other value this
# test suite mirrors from the real script.
$Global:App.DefaultAppSettings = [pscustomobject]@{
    Architecture             = "x64"
    InstallContext           = "System"
    MinOSKey                 = "W10_22H2"
    MinDiskSpaceMB           = 0
    MinMemoryMB              = 0
    MinProcessors            = 0
    MinCpuSpeedMHz           = 0
    InstallTimeMinutes       = 60
    DeviceRestartBehavior    = "basedOnReturnCode"
    AllowAvailableUninstall  = $false
    ReturnCodes              = @(
        [pscustomobject]@{ returnCode = 0; type = "success" }
        [pscustomobject]@{ returnCode = 1707; type = "success" }
        [pscustomobject]@{ returnCode = 3010; type = "softReboot" }
        [pscustomobject]@{ returnCode = 1641; type = "hardReboot" }
        [pscustomobject]@{ returnCode = 1618; type = "retry" }
    )
    DefaultDependencyAppNames = @("Base Runtime")
    WingetInstallMethod      = "Winget"
}

# =================================================================
# Test-AppIsUncommon
# =================================================================
Assert-True (Test-AppIsUncommon -App ([pscustomobject]@{ wingetId = "" })) `
    "Test-AppIsUncommon: blank Winget ID is uncommon"
Assert-True (Test-AppIsUncommon -App ([pscustomobject]@{ wingetId = $null })) `
    "Test-AppIsUncommon: null Winget ID is uncommon"
Assert-True (-not (Test-AppIsUncommon -App ([pscustomobject]@{ wingetId = "7zip.7zip" }))) `
    "Test-AppIsUncommon: real Winget ID is NOT uncommon"

# =================================================================
# Get-SafeFileNameForApp
# =================================================================
Assert-Equal "7-Zip" (Get-SafeFileNameForApp -Name "7-Zip") `
    "Get-SafeFileNameForApp: simple name passes through"
Assert-Equal "MyAppTest" (Get-SafeFileNameForApp -Name "My/App:Test") `
    "Get-SafeFileNameForApp: unsafe path characters removed outright (not dash-replaced - only whitespace becomes a dash)"
Assert-Equal "My-App" (Get-SafeFileNameForApp -Name "  My   App  ") `
    "Get-SafeFileNameForApp: whitespace collapsed and trimmed to a single dash"
Assert-Equal "App" (Get-SafeFileNameForApp -Name "") `
    "Get-SafeFileNameForApp: blank name falls back to 'App'"

# =================================================================
# Get-DependencyOrderedApps
# =================================================================
$chain = @(
    [pscustomobject]@{ appName = "C"; metadata = [pscustomobject]@{ dependencies = @("B") } }
    [pscustomobject]@{ appName = "B"; metadata = [pscustomobject]@{ dependencies = @("A") } }
    [pscustomobject]@{ appName = "A"; metadata = [pscustomobject]@{ dependencies = @() } }
)
$chainResult = Get-DependencyOrderedApps -Apps $chain
Assert-Equal "A,B,C" (($chainResult.Ordered | ForEach-Object { $_.appName }) -join ",") `
    "Get-DependencyOrderedApps: a chain (C->B->A) orders as A,B,C"
Assert-Equal 0 $chainResult.CircularNames.Count `
    "Get-DependencyOrderedApps: a chain has no circular names"
$caseDep = Get-DependencyOrderedApps -Apps @(
    [pscustomobject]@{ appName = "App"; metadata = [pscustomobject]@{ dependencies = @("dep") } }
    [pscustomobject]@{ appName = "Dep"; metadata = [pscustomobject]@{ dependencies = @() } })
Assert-True ($caseDep.CircularNames.Count -eq 0 -and (($caseDep.Ordered | ForEach-Object { $_.appName }) -join ',') -eq 'Dep,App') "Get-DependencyOrderedApps (2.38.16): a dependency named in other case isn't a circle"

$diamond = @(
    [pscustomobject]@{ appName = "D"; metadata = [pscustomobject]@{ dependencies = @("B","C") } }
    [pscustomobject]@{ appName = "B"; metadata = [pscustomobject]@{ dependencies = @("A") } }
    [pscustomobject]@{ appName = "C"; metadata = [pscustomobject]@{ dependencies = @("A") } }
    [pscustomobject]@{ appName = "A"; metadata = [pscustomobject]@{ dependencies = @() } }
)
$diamondResult = Get-DependencyOrderedApps -Apps $diamond
$diamondOrder = @($diamondResult.Ordered | ForEach-Object { $_.appName })
Assert-Equal 0 $diamondResult.CircularNames.Count "Get-DependencyOrderedApps: a diamond has no circular names"
Assert-True ($diamondOrder.IndexOf("A") -lt $diamondOrder.IndexOf("B")) "Get-DependencyOrderedApps: diamond - A before B"
Assert-True ($diamondOrder.IndexOf("A") -lt $diamondOrder.IndexOf("C")) "Get-DependencyOrderedApps: diamond - A before C"
Assert-True ($diamondOrder.IndexOf("B") -lt $diamondOrder.IndexOf("D")) "Get-DependencyOrderedApps: diamond - B before D"
Assert-True ($diamondOrder.IndexOf("C") -lt $diamondOrder.IndexOf("D")) "Get-DependencyOrderedApps: diamond - C before D"

$cycle = @(
    [pscustomobject]@{ appName = "X"; metadata = [pscustomobject]@{ dependencies = @("Y") } }
    [pscustomobject]@{ appName = "Y"; metadata = [pscustomobject]@{ dependencies = @("X") } }
)
$cycleResult = Get-DependencyOrderedApps -Apps $cycle
Assert-Equal 2 $cycleResult.CircularNames.Count "Get-DependencyOrderedApps: a genuine cycle (X<->Y) is flagged circular"
Assert-Equal 2 $cycleResult.Ordered.Count "Get-DependencyOrderedApps: a genuine cycle still returns both apps, not neither"

$independent = @(
    [pscustomobject]@{ appName = "P"; metadata = [pscustomobject]@{ dependencies = @() } }
    [pscustomobject]@{ appName = "Q"; metadata = [pscustomobject]@{ dependencies = @() } }
)
$independentResult = Get-DependencyOrderedApps -Apps $independent
Assert-Equal 0 $independentResult.CircularNames.Count "Get-DependencyOrderedApps: independent apps have no circular names"
Assert-Equal 2 $independentResult.Ordered.Count "Get-DependencyOrderedApps: independent apps both come back"

$outsideDep = @(
    [pscustomobject]@{ appName = "R"; metadata = [pscustomobject]@{ dependencies = @("NotInThisBatch") } }
)
$outsideResult = Get-DependencyOrderedApps -Apps $outsideDep
Assert-Equal 1 $outsideResult.Ordered.Count "Get-DependencyOrderedApps: a dependency outside the batch doesn't block ordering"
Assert-Equal 0 $outsideResult.CircularNames.Count "Get-DependencyOrderedApps: a dependency outside the batch isn't a false circular flag"

# =================================================================
# Get-CatalogMetadataFieldDiffs / Merge-CatalogMetadata
# =================================================================
$localMeta = [pscustomobject]@{
    description = "Local desc"; publisher = "Contoso"; owner = ""; developer = ""
    informationUrl = ""; privacyUrl = ""; notes = ""
    installCommand = "install.ps1"; uninstallCommand = "uninstall.ps1"
    architecture = "x64"
    minDiskSpaceMB = 0; minMemoryMB = 0; minProcessors = 0; minCpuSpeedMHz = 0
    installTimeMinutes = 60; deviceRestartBehavior = "basedOnReturnCode"
    allowAvailableUninstall = $false
    detectionRule = [pscustomobject]@{ Type = "Script"; Script_Content = "local script" }
    returnCodes = @([pscustomobject]@{ returnCode = 0; type = "success" })
}
$remoteMetaSame = $localMeta | Select-Object *
$diffsNone = Get-CatalogMetadataFieldDiffs -Local $localMeta -Remote $remoteMetaSame
Assert-Equal 0 $diffsNone.Count "Get-CatalogMetadataFieldDiffs: identical local/remote produce zero diffs"
# Sweep 2.78.0: letter case counts in text (an installer's /S is not /s); true/false match in any case.
$remoteCase = $localMeta | Select-Object *; $remoteCase.installCommand = "INSTALL.ps1"; $remoteCase.allowAvailableUninstall = "False"
$diffsCase = @(Get-CatalogMetadataFieldDiffs -Local $localMeta -Remote $remoteCase)
Assert-Equal "Install command" ((@($diffsCase | ForEach-Object { $_.Field })) -join ",") "Get-CatalogMetadataFieldDiffs: another letter case in a command is a difference, False and false are not"

$remoteMetaDiff = $localMeta | Select-Object *
$remoteMetaDiff.description = "Remote desc"
$remoteMetaDiff.architecture = "x64,arm64"
$diffsSome = Get-CatalogMetadataFieldDiffs -Local $localMeta -Remote $remoteMetaDiff
Assert-Equal 2 $diffsSome.Count "Get-CatalogMetadataFieldDiffs: two changed simple fields produce two diffs"
Assert-True (@($diffsSome | ForEach-Object { $_.Field }) -contains "Description") "Get-CatalogMetadataFieldDiffs: Description flagged"
Assert-True (@($diffsSome | ForEach-Object { $_.Field }) -contains "Architecture") "Get-CatalogMetadataFieldDiffs: Architecture flagged"

$remoteMetaDetDiff = $localMeta | Select-Object *
$remoteMetaDetDiff.detectionRule = [pscustomobject]@{ Type = "Script"; Script_Content = "different script" }
$diffsDet = Get-CatalogMetadataFieldDiffs -Local $localMeta -Remote $remoteMetaDetDiff
Assert-True (@($diffsDet | ForEach-Object { $_.Field }) -contains "Detection rule") "Get-CatalogMetadataFieldDiffs: Detection rule content change is flagged"

$diffsNoLocal = Get-CatalogMetadataFieldDiffs -Local $null -Remote $remoteMetaDiff
Assert-Equal 0 $diffsNoLocal.Count "Get-CatalogMetadataFieldDiffs: no local metadata at all means zero diffs (nothing to compare), not 'everything differs'"

# Win32Only fields (install time/restart behavior/allow-uninstall/detection
# rule/return codes) must never be flagged for a non-Win32 app - Intune
# always reports them blank/null for e.g. a Microsoft Store app, so
# comparing them against this tool's Win32-shaped local defaults would be a
# permanent false positive, not a real difference.
$remoteMetaStoreApp = $localMeta | Select-Object *
$remoteMetaStoreApp.installTimeMinutes = $null
$remoteMetaStoreApp.deviceRestartBehavior = ""
$remoteMetaStoreApp.allowAvailableUninstall = $false
$remoteMetaStoreApp.detectionRule = $null
$remoteMetaStoreApp.returnCodes = @()
$diffsStoreApp = Get-CatalogMetadataFieldDiffs -Local $localMeta -Remote $remoteMetaStoreApp -OdataType "#microsoft.graph.winGetApp"
Assert-Equal 0 $diffsStoreApp.Count "Get-CatalogMetadataFieldDiffs: Win32Only fields aren't flagged for a non-Win32 OdataType"

# Omitting -OdataType (every pre-existing caller) still assumes Win32 - the
# same fields flag as real diffs when the type is unknown/blank.
$diffsAssumedWin32 = Get-CatalogMetadataFieldDiffs -Local $localMeta -Remote $remoteMetaStoreApp
Assert-True ($diffsAssumedWin32.Count -gt 0) "Get-CatalogMetadataFieldDiffs: omitting -OdataType still compares Win32Only fields (backward compatible default)"

# A Win32-like OdataType other than plain win32LobApp (e.g. the legacy MSI
# wrapper type) must still compare Win32Only fields, not just an exact
# "win32LobApp" match.
$diffsWindowsMobileMsi = Get-CatalogMetadataFieldDiffs -Local $localMeta -Remote $remoteMetaStoreApp -OdataType "#microsoft.graph.windowsMobileMSI"
Assert-True ($diffsWindowsMobileMsi.Count -gt 0) "Get-CatalogMetadataFieldDiffs: windowsMobileMSI is treated as Win32-like, not skipped"

# Merge: no fields kept local -> pure Remote copy
$mergedAllRemote = Merge-CatalogMetadata -Remote $remoteMetaDiff -Local $localMeta -KeepLocalFields @()
Assert-Equal $remoteMetaDiff.description $mergedAllRemote.description "Merge-CatalogMetadata: no keep-local fields -> description is Remote's"
Assert-Equal $remoteMetaDiff.architecture $mergedAllRemote.architecture "Merge-CatalogMetadata: no keep-local fields -> architecture is Remote's"

# Merge: keep Description local, everything else Remote
$mergedKeepDesc = Merge-CatalogMetadata -Remote $remoteMetaDiff -Local $localMeta -KeepLocalFields @("Description")
Assert-Equal $localMeta.description $mergedKeepDesc.description "Merge-CatalogMetadata: kept field (Description) comes from Local"
Assert-Equal $remoteMetaDiff.architecture $mergedKeepDesc.architecture "Merge-CatalogMetadata: non-kept field (Architecture) still comes from Remote"

# Merge: keep Detection rule local
$mergedKeepDet = Merge-CatalogMetadata -Remote $remoteMetaDetDiff -Local $localMeta -KeepLocalFields @("Detection rule")
Assert-Equal $localMeta.detectionRule.Script_Content $mergedKeepDet.detectionRule.Script_Content `
    "Merge-CatalogMetadata: kept 'Detection rule' pulls the composite object from Local, not just a simple field"

# =================================================================
# Get-CreateAppTemplates / Get-DefaultAppMetadata
# =================================================================
$wingetTemplates = Get-CreateAppTemplates -WingetId "7zip.7zip" -Uncommon $false
Assert-True (-not [string]::IsNullOrWhiteSpace($wingetTemplates.Detection)) `
    "Get-CreateAppTemplates: a winget app gets a real, non-blank default detection script"
Assert-True ($wingetTemplates.Install -like "*7zip.7zip*") `
    "Get-CreateAppTemplates: the winget ID is actually embedded in the install command"

$uncommonTemplates = Get-CreateAppTemplates -WingetId "" -Uncommon $true
Assert-Equal "" $uncommonTemplates.Detection `
    "Get-CreateAppTemplates: an uncommon app has no default detection - there's nothing to derive one from"

$wingetDefaults = Get-DefaultAppMetadata -AppName "Test Winget App" -WingetId "7zip.7zip" -Uncommon $false
Assert-True ($null -ne $wingetDefaults.detectionRule) `
    "Get-DefaultAppMetadata: a winget app's defaults include a usable detection rule"
Assert-Equal "x64" $wingetDefaults.architecture "Get-DefaultAppMetadata: default architecture is x64-only"
Assert-Equal "System" $wingetDefaults.installContext "Get-DefaultAppMetadata: default install context is System"
Assert-Equal "W10_22H2" $wingetDefaults.minOSKey "Get-DefaultAppMetadata: default Min OS is the newest Windows 10 release (not Windows 11)"
Assert-Equal "basedOnReturnCode" $wingetDefaults.deviceRestartBehavior "Get-DefaultAppMetadata: default restart behavior is basedOnReturnCode"
Assert-True (@($wingetDefaults.returnCodes).Count -eq 10 -and @($wingetDefaults.returnCodes | Where-Object { [string]$_.returnCode -eq "9009" -and $_.type -eq "retry" }).Count -eq 1) "Get-DefaultAppMetadata: the standard 5 return codes, plus 9009 (retry) and winget's own four for the winget command"
Assert-Equal "" $wingetDefaults.publisher "Get-DefaultAppMetadata: default publisher is blank (no hardcoded org name)"

$uncommonDefaults = Get-DefaultAppMetadata -AppName "Test Uncommon App" -WingetId "" -Uncommon $true
Assert-Null $uncommonDefaults.detectionRule `
    "Get-DefaultAppMetadata: an uncommon app with no Winget ID has NO usable default detection rule - this is the exact case Batch Deploy must skip, not silently deploy with broken detection"

# Base Runtime dependency default - present in $Global:App.Apps, app isn't itself Base Runtime
$Global:App.Apps.Clear()
$Global:App.Apps.Add([pscustomobject]@{ appName = "Base Runtime" })
$defaultsWithWau = Get-DefaultAppMetadata -AppName "Some Other App" -WingetId "some.app" -Uncommon $false
Assert-True (@($defaultsWithWau.dependencies) -contains "Base Runtime") `
    "Get-DefaultAppMetadata: defaults to depending on Base Runtime when it exists in the catalog"

# Base Runtime itself shouldn't depend on itself
$defaultsForWauItself = Get-DefaultAppMetadata -AppName "Base Runtime" -WingetId "some.app" -Uncommon $false
Assert-True (@($defaultsForWauItself.dependencies) -notcontains "Base Runtime") `
    "Get-DefaultAppMetadata: Base Runtime itself never defaults to depending on itself"

# Base Runtime absent from the catalog entirely
$Global:App.Apps.Clear()
$defaultsNoWau = Get-DefaultAppMetadata -AppName "Some Other App" -WingetId "some.app" -Uncommon $false
Assert-Equal 0 @($defaultsNoWau.dependencies).Count `
    "Get-DefaultAppMetadata: no dependency default when Base Runtime isn't in the catalog at all"

# Install method: Winget-AutoUpdate's commands (before 2.19) are only recognised, never generated
$wauLegacy = Get-WingetCommandLines -WingetId "Vendor.App" -Method "WAU" -InstallContext "System"
$wauDefaults = [pscustomobject]@{ installCommand = $wauLegacy.Install; uninstallCommand = $wauLegacy.Uninstall }
Assert-True ($wauDefaults.installCommand -like '*Winget-Install.ps1*-AppIDs "Vendor.App"' -and $wauDefaults.uninstallCommand -like '*-AppIDs "Vendor.App" -Uninstall') `
    "Get-WingetCommandLines: the old Winget-AutoUpdate form can still be built - to recognise it"
Assert-True ((Get-CreateAppTemplates -WingetId "Vendor.App" -Uncommon $false -Method 'WAU').Install -notlike '*Winget-Install.ps1*') `
    "Get-CreateAppTemplates: asked for WAU, it gives the winget command - Winget-AutoUpdate is never generated"
$Global:App.DefaultAppSettings.WingetInstallMethod = "Winget"
$wingetDefaults = Get-DefaultAppMetadata -AppName "Some App" -WingetId "Vendor.App" -Uncommon $false
Assert-True ($wingetDefaults.installCommand -like "*& `$w install --id 'Vendor.App' -e*--scope machine*" -and $wingetDefaults.installCommand -notlike '*Winget-Install.ps1*') `
    "Get-DefaultAppMetadata: with the Winget command method, install calls winget.exe itself, machine-wide in System context"
Assert-True ($wingetDefaults.uninstallCommand -like "*& `$w uninstall --id 'Vendor.App' -e*") `
    "Get-DefaultAppMetadata: with the Winget command method, uninstall calls winget uninstall"
Assert-True ($wingetDefaults.installCommand.Length -le 1024 -and $wingetDefaults.uninstallCommand.Length -le 1024) `
    "Get-WingetCommandLines: the winget commands fit Intune's 1024-character command line"
Assert-Equal 'Vendor.App' (Get-WingetIdFromInstallCommand -InstallCommand $wingetDefaults.installCommand) `
    "Get-WingetIdFromInstallCommand: reads the Winget ID back out of the Winget command form"
$parseErrors = $null
$inner = [regex]::Match($wingetDefaults.installCommand, '-Command "(.*)"$').Groups[1].Value
[void][System.Management.Automation.Language.Parser]::ParseInput($inner, [ref]$null, [ref]$parseErrors)
Assert-Equal 0 @($parseErrors).Count `
    "Get-WingetCommandLines: the script inside -Command parses"
$userCommands = Get-WingetCommandLines -WingetId "Vendor.App" -Method "Winget" -InstallContext "User"
Assert-True ($userCommands.Install -notlike '*--scope machine*') `
    "Get-WingetCommandLines: a User-context install doesn't force machine scope"
$Global:App.DefaultAppSettings.WingetInstallMethod = "Winget"

# SYSTEM never runs a winget.exe from PATH; the 2.17-2.21 form (which did) is still recognised
$sysCmd = Get-WingetCommandLines -WingetId "Vendor.App" -Method "Winget" -InstallContext "System"
$usrCmd = Get-WingetCommandLines -WingetId "Vendor.App" -Method "Winget" -InstallContext "User"
$oldPathCmd = Get-WingetCommandLines -WingetId "Vendor.App" -Method "Winget" -InstallContext "System" -PathFallback
Assert-True ($sysCmd.Install -notlike '*Get-Command winget.exe*' -and $usrCmd.Install -like '*Get-Command winget.exe*' -and $oldPathCmd.Install -like '*Get-Command winget.exe*' -and
    (Get-AppWingetInstallMethod -WingetId "Vendor.App" -InstallCommand $oldPathCmd.Install -UninstallCommand $oldPathCmd.Uninstall) -eq 'Winget') "Get-WingetCommandLines: System context takes winget only from its protected folder; the older PATH form is still recognised"

# Managed updates: a pinned version, detection of it or newer, releases
$managedCmd = Get-WingetCommandLines -WingetId "Vendor.App" -Method "Managed" -InstallContext "System" -Version "24.09"
Assert-True ($managedCmd.Install -like "*install --id 'Vendor.App' -e --version '24.09' --source winget*" -and $managedCmd.Install.Length -le 1024) "Get-WingetCommandLines: Managed pins the version with --version"
$inner = [regex]::Match($managedCmd.Install, '-Command "(.*)"$').Groups[1].Value
$parseErrors = $null; [void][System.Management.Automation.Language.Parser]::ParseInput($inner, [ref]$null, [ref]$parseErrors)
Assert-Equal 0 @($parseErrors).Count "Get-WingetCommandLines: the pinned command's script parses"
Assert-Equal 'Managed' (Get-AppWingetInstallMethod -WingetId "Vendor.App" -InstallCommand $managedCmd.Install -UninstallCommand $managedCmd.Uninstall) "Get-AppWingetInstallMethod: recognises the pinned (managed) form"
Assert-True ((Get-WingetCommandLines -WingetId "Vendor.App" -Method "Managed" -InstallContext "System" -Version "1.0'; calc").Install -notlike '*--version*') "Get-WingetCommandLines: a version with a quote is never pinned (it would go into the command line)"
Assert-True ((Test-ReleaseVersionText '131.0.6778.86') -and (Test-ReleaseVersionText '1.0-beta+2') -and -not (Test-ReleaseVersionText '') -and -not (Test-ReleaseVersionText '1.0 && x')) "Test-ReleaseVersionText: versions, not commands"
$det = Get-ManagedWingetDetection -WingetId "Vendor.App" -Version "24.09"
$parseErrors = $null; [void][System.Management.Automation.Language.Parser]::ParseInput($det, [ref]$null, [ref]$parseErrors)
Assert-True ($det -like "*'Vendor.App'*" -and $det -like "*'24.09'*" -and $det -like '*--include-versions*' -and @($parseErrors).Count -eq 0) "Get-ManagedWingetDetection: checks this ID at this version or newer, and parses"
$pinApp = [pscustomobject]@{ managedUpdates = $true; wingetId = 'Vendor.App'; metadata = [pscustomobject]@{ appVersion = '5.1'; installCommand = $wingetDefaults.installCommand; uninstallCommand = $wingetDefaults.uninstallCommand; installContext = 'System'; detectionRule = $null } }
Assert-True ((Set-ManagedAppPin $pinApp) -and $pinApp.metadata.installCommand -like "*--version '5.1'*" -and $pinApp.metadata.detectionRule.Script_Content -like "*'5.1'*") "Set-ManagedAppPin: commands and detection follow the App version"
Assert-True (-not (Set-ManagedAppPin $pinApp)) "Set-ManagedAppPin: nothing to change the second time"
# 2.76.1: IrfanView PlugIns puts no entry in Apps & Features - its detection also looks for a file it installs, at the version or newer.
$pluginApp = [pscustomobject]@{ managedUpdates = $true; wingetId = 'IrfanSkiljan.IrfanView.PlugIns'; appName = 'IrfanView PlugIns'; metadata = [pscustomobject]@{ appVersion = '4.76'; installCommand = ''; uninstallCommand = ''; installContext = 'System'; detectionRule = $null; returnCodes = @() } }
[void](Set-ManagedAppPin $pluginApp)
$plS = [string]$pluginApp.metadata.detectionRule.Script_Content
Assert-True ($plS -match "FileToDetect = '%ProgramFiles%\\IrfanView\\Plugins\\Avif\.dll" -and (Get-DetectionBlocks $pluginApp.metadata.detectionRule).Form -eq 'managed' -and -not (Set-ManagedAppPin $pluginApp)) "Set-ManagedAppPin (2.76.1): a package without an Apps & Features entry is detected by a file it installs; the form is recognised and stays"
# 2.74.0: a script of the version compare before 2.73.0, at the same version - kept (an upgrade mustn't make every managed app differ); a new version writes today's form with its pattern.
$v2Pat = [regex]::Match([string]$pinApp.metadata.detectionRule.Script_Content, "\`$NamePattern = '((?:[^']|'')*)'").Groups[1].Value -replace "''", "'"
$pinApp.metadata.detectionRule = [pscustomobject]@{ Type = 'Script'; Script_Content = (Get-ManagedWingetDetection -WingetId 'Vendor.App' -Version '5.1' -NamePattern $v2Pat -CompareV2) }
$keptV2 = -not (Set-ManagedAppPin $pinApp)
$pinApp.metadata.appVersion = '5.2'; [void](Set-ManagedAppPin $pinApp)
Assert-True ($keptV2 -and $pinApp.metadata.detectionRule.Script_Content -ceq (Get-ManagedWingetDetection -WingetId 'Vendor.App' -Version '5.2' -NamePattern $v2Pat)) "Set-ManagedAppPin (2.74.0): an older script at its version is kept; a new version writes today's form, pattern kept"
Assert-True ((Get-ListedBaseName 'Arctic Wolf Agent 2026-04_96') -eq 'Arctic Wolf Agent' -and (Get-ListedBaseName 'Office 2019') -eq 'Office 2019' -and (Get-ListedBaseName 'Microsoft 365') -eq 'Microsoft 365') "Get-ListedBaseName (2.73.1): a dated build goes, a year or a product number stays"
# 2.73.0: versions - a number newer than a word, "+build" and "(x64)" not part of it; a release writes an older "installed"
# script anew in today's form, keeping its pattern; a narrower pattern for new scripts - "(Remove only)" isn't a build.
Assert-True ((Compare-AppVersionText '2.0.5' '2.0.rc1') -eq -1 -and (Compare-AppVersionText '1.2.3' '1.2.3+build5') -eq 0 -and (Compare-AppVersionText '3.0' '3.0 (x64)') -eq 0 -and (Compare-AppVersionText '1.0' '1.0-beta') -eq -1) "Compare-AppVersionText (2.73.0): a number beats a word, build metadata and an architecture aren't the version"
$oldPat = '^ZZ\ Old(\s+((version|ver\.?)\s*)?(v?\d[\w.\-]*|\([^)]*\)))*\s*$'
$oldRule = [pscustomobject]@{ Type = 'Script'; Script_Content = (New-InstalledAppDetectionScript -Pattern $oldPat -Version '1.0' -CompareV2) }
$newRule = (Set-DetectionRuleVersion -Rule $oldRule -Version '2.0').Rule
Assert-True ((Get-DetectionBlocks $oldRule).Form -eq 'installed' -and $newRule.Script_Content -ceq (New-InstalledAppDetectionScript -Pattern $oldPat -Version '2.0') -and $newRule.Script_Content -ne $oldRule.Script_Content.Replace("'1.0'", "'2.0'")) "Set-DetectionRuleVersion (2.73.0): an older installed-form script is written anew in today's form, its pattern kept"
$np = Get-InstalledNamePattern 'ZZ Agent'
$narrow = '^ZZ\ N(\s+((version|ver\.?)\s*)?(v?\d[\w.\-]*|\((v?\d[^)]*|[^)]*\b(x64|x86|amd64|arm64|64-bit|32-bit|64 bit|32 bit|edition|machine|machine-wide|user|msi)\b[^)]*)\)))*\s*$'
Assert-True ('ZZ Agent (x64)' -match $np -and 'ZZ Agent 2.1' -match $np -and 'ZZ Agent (German)' -match $np -and 'ZZ Agent (en-US)' -match $np -and (ConvertFrom-InstalledNamePattern $np) -eq 'ZZ Agent' -and (ConvertFrom-InstalledNamePattern $oldPat) -eq 'ZZ Old' -and (ConvertFrom-InstalledNamePattern $narrow) -eq 'ZZ N') "Get-InstalledNamePattern (2.74.0): any words in parentheses again; the 2.73 narrow pattern still reads back"
# 2.74.0: a build decides when the rest is the same, a letter after a number is later, saving with the same version keeps an older script.
Assert-True ((Compare-AppVersionText '1.2.3+4' '1.2.3+5') -eq 1 -and (Compare-AppVersionText '1.1.1' '1.1.1w') -eq 1 -and (Compare-AppVersionText '1.9' '1.10a') -eq 1 -and (Compare-AppVersionText '5.17.5 (31030)' '5.17.5 (31040)') -eq 1) "Compare-AppVersionText (2.74.0): builds, post-release letters"
Assert-True (-not (Set-DetectionRuleVersion -Rule $oldRule -Version '1.0').Changed) "Set-DetectionRuleVersion (2.74.0): the same version leaves an older script as it is"
# 2.72.0: an own MSI detected by name and version - its uninstall's msiexec /x {code} follows the new installer's code.
$byName = [pscustomobject]@{ appName = 'ZZ ByName'; wingetId = ''; managedUpdates = $true; metadata = [pscustomobject]@{ appVersion = '2.0'; uninstallCommand = 'msiexec /x {11111111-1111-1111-1111-111111111111} /qn /norestart'
    detectionRule = [pscustomobject]@{ Type = 'Script'; Script_Content = (New-InstalledAppDetectionScript -DisplayName 'ZZ ByName' -Version '1.0') } } }
$pinBy = Set-ManagedAppPin $byName -ProductCode '{22222222-2222-2222-2222-222222222222}'
Assert-True ($pinBy -and $byName.metadata.uninstallCommand -eq 'msiexec /x {22222222-2222-2222-2222-222222222222} /qn /norestart' -and $byName.metadata.detectionRule.Script_Content -match "\`$want = '2\.0'") "Set-ManagedAppPin (2.72.0): detected by name - the version follows, and the uninstall's product code too" $byName.metadata.uninstallCommand
Assert-True (@($pinApp.metadata.returnCodes | Where-Object { $_.returnCode -eq 9009 -and $_.type -eq 'retry' }).Count -eq 1 -and @($pinApp.metadata.returnCodes | Where-Object { $_.returnCode -eq 3010 }).Count -eq 1) "Set-ManagedAppPin: 9009 (winget not on the device yet) is a Retry return code, Intune's defaults kept"
Assert-True ($pinApp.metadata.installCommand -like '*exit 9009*' -and $pinApp.metadata.installCommand.Length -le 1024) "Set-ManagedAppPin: the install command waits for winget, then exits 9009 - still within 1024 characters"
# Extra winget options (2.25): checked, carried in the install command, kept through a new pinned version.
$wo = ConvertTo-WingetOptionText '--override "/S /D=C:\Apps\X" --architecture x64'
Assert-True ($wo.Ok -and $wo.Options -ceq "--override '/S /D=C:\Apps\X' --architecture 'x64'") "ConvertTo-WingetOptionText: quoted and bare values, written one way"
Assert-True ((ConvertTo-WingetOptionText $wo.Options).Options -ceq $wo.Options) "ConvertTo-WingetOptionText: its own form reads back the same"
Assert-True ((ConvertTo-WingetOptionText "--override 'it''s /S'").Options -ceq "--override 'it''s /S'") "ConvertTo-WingetOptionText: a single quote is doubled"
Assert-True ((ConvertTo-WingetOptionText '').Ok -and (ConvertTo-WingetOptionText '').Options -eq '') "ConvertTo-WingetOptionText: none"
foreach ($bad in @('--override "/S" ; calc', '--override "a`$(calc)"', '--override "a%PATH%"', '--override "a``b"', '--location C:\x', '--override "/S" --override "/Q"', '--architecture sparc', '--override', '/S', '--override "/S', ('--override "' + ('a' * 190) + '"'), '--override "a & b"', '--override "a | b"')) {
    Assert-True (-not (ConvertTo-WingetOptionText $bad).Ok) "ConvertTo-WingetOptionText: refused - $bad"
}
$woCmd = Get-WingetCommandLines -WingetId 'Vendor.App' -Method 'Winget' -InstallContext 'System' -Options $wo.Options
Assert-True ($woCmd.Install -like "*--accept-source-agreements --override '/S /D=C:\Apps\X' --architecture 'x64'; exit*" -and $woCmd.Uninstall -notlike '*--override*') "Get-WingetCommandLines: the options go into the install command only"
$inner = [regex]::Match($woCmd.Install, '-Command "(.*)"$').Groups[1].Value
$parseErrors = $null; [void][System.Management.Automation.Language.Parser]::ParseInput($inner, [ref]$null, [ref]$parseErrors)
Assert-Equal 0 @($parseErrors).Count "Get-WingetCommandLines: the command with options parses"
Assert-Equal $wo.Options (Get-WingetCommandOptions $woCmd.Install) "Get-WingetCommandOptions: read back from the command"
Assert-Equal '' (Get-WingetCommandOptions $wingetDefaults.installCommand) "Get-WingetCommandOptions: none in a plain command"
Assert-Equal 'Winget' (Get-AppWingetInstallMethod -WingetId 'Vendor.App' -InstallCommand $woCmd.Install -UninstallCommand $woCmd.Uninstall) "Get-AppWingetInstallMethod: a command with options is still the generated form"
$tampered = $woCmd.Install.Replace("--architecture 'x64'", "--architecture 'x64' --location 'C:\x'")
Assert-Equal '' (Get-AppWingetInstallMethod -WingetId 'Vendor.App' -InstallCommand $tampered -UninstallCommand $woCmd.Uninstall) "Get-AppWingetInstallMethod: an option added by hand makes it an own command"
$optApp = [pscustomobject]@{ managedUpdates = $true; wingetId = 'Vendor.App'; appName = 'Vendor App'; metadata = [pscustomobject]@{ appVersion = '5.1'; installCommand = $woCmd.Install; uninstallCommand = $woCmd.Uninstall; installContext = 'System'; detectionRule = $null; returnCodes = @() } }
Assert-True ((Set-ManagedAppPin $optApp) -and $optApp.metadata.installCommand -like "*--version '5.1'*" -and (Get-WingetCommandOptions $optApp.metadata.installCommand) -ceq $wo.Options) "Set-ManagedAppPin: pinning keeps the options"
$optApp.metadata.appVersion = '5.2'
Assert-True ((Set-ManagedAppPin $optApp) -and $optApp.metadata.installCommand -like "*--version '5.2'*" -and (Get-WingetCommandOptions $optApp.metadata.installCommand) -ceq $wo.Options) "Set-ManagedAppPin: a new version keeps them too"
$longest = Get-WingetCommandLines -WingetId ('V.' + ('a' * 126)) -Method 'Managed' -InstallContext 'System' -Version '1234567890.1234567890.12345' -Options (ConvertTo-WingetOptionText ('--override "' + ('a' * 180) + '"')).Options
Assert-True ($longest.Install.Length -le 1024) "Get-WingetCommandLines: the longest ID, version and options still fit Intune's 1024 characters ($($longest.Install.Length))"
# 2.52.0: what every record holds whichever path changed it - a command that exits 9009 has its Retry code (batch
# edit, CSV import, undo and restore wrote it without); and what only the catalog has survives a Pull.
$invRec = [pscustomobject]@{ appName = 'X'; metadata = [pscustomobject]@{ installCommand = (Get-WingetCommandLines -WingetId 'Vendor.App' -Method 'Winget' -InstallContext 'System').Install; returnCodes = @([pscustomobject]@{ returnCode = 0; type = 'success' }) } }
$inv1 = Set-AppRecordInvariants $invRec; $inv2 = Set-AppRecordInvariants $invRec
$invPlain = [pscustomobject]@{ appName = 'Y'; metadata = [pscustomobject]@{ installCommand = 'setup.exe /S'; returnCodes = @() } }
Assert-True ($inv1 -and -not $inv2 -and @($invRec.metadata.returnCodes | Where-Object { $_.returnCode -eq 9009 -and $_.type -eq 'retry' }).Count -eq 1 -and @($invRec.metadata.returnCodes | Where-Object { $_.returnCode -eq 0 }).Count -eq 1 -and -not (Set-AppRecordInvariants $invPlain) -and @($invPlain.metadata.returnCodes).Count -eq 0) "Set-AppRecordInvariants: a command exiting 9009 gets 9009 = retry once (its other codes kept); other commands are left alone"
$locLocal = [pscustomobject]@{ description = 'mine'; starterId = 'IntuneAppCatalog.Setup.Language'; starterScriptHash = ('a' * 64); languagePreset = 'fr-CH'; ownFields = @('description') }
$locRemote = [pscustomobject]@{ description = 'theirs'; publisher = 'P' }
$locCopy = Copy-MetadataLocalOnlyFields -From $locLocal -To $locRemote
$locMerged = Merge-CatalogMetadata -Remote $locRemote -Local $locLocal -KeepLocalFields @()
Assert-True (-not (@(Get-MetadataLocalOnlyFields | Where-Object { [string]$locCopy.$_ -ne [string]$locLocal.$_ -or [string]$locMerged.$_ -ne [string]$locLocal.$_ }).Count) -and $locCopy.description -eq 'theirs' -and -not $locRemote.PSObject.Properties['starterId']) "Pull from Intune keeps what only the catalog has (starter set origin and hash, language choice, own fields) - Intune's values otherwise; Intune's copy itself unchanged"
# Every metadata field a record has is either one Intune knows (compared, sent) or one only the catalog has - a new
# one has to be put in one of the two (2.52.0: languagePreset was neither, and was lost).
$recAll = ConvertTo-AppRecord -Raw ([pscustomobject]@{ appName = 'Z'; metadata = [pscustomobject]@{} })
$known = @(Get-CatalogMetadataSimpleFields | ForEach-Object { $_.Key }) + @(Get-MetadataLocalOnlyFields) + @('clearedFields', 'detectionRule', 'returnCodes', 'supersedes', 'dependencies', 'installCommand', 'uninstallCommand', 'installContext', 'architecture', 'minOSKey', 'minDiskSpaceMB', 'minMemoryMB', 'minProcessors', 'minCpuSpeedMHz', 'installTimeMinutes', 'deviceRestartBehavior', 'allowAvailableUninstall', 'detectedName', 'largeIcon', 'isFeatured', 'appVersion')
$unclassified = @($recAll.metadata.PSObject.Properties.Name | Where-Object { $known -notcontains $_ })
Assert-True (-not $unclassified.Count) "Every metadata field of a record is classified (Intune's or the catalog's only)" ($unclassified -join ', ')
# 2.51.1: every route once - a second case with the same path was never reached (Update them ran the editor's
# winget-commands and said "No Winget ID").
$apiText = Get-Content -LiteralPath (Join-Path (Split-Path -Parent $PSScriptRoot) 'Web\WebApi.ps1') -Raw
$routes = @([regex]::Matches($apiText, "(?m)^\s+'(/api/[^']+)'\s+\{") | ForEach-Object { $_.Groups[1].Value })
$dupRoutes = @($routes | Group-Object | Where-Object { $_.Count -gt 1 } | ForEach-Object { $_.Name })
Assert-True ($routes.Count -gt 100 -and -not $dupRoutes.Count) "Invoke-WebApi: every route is there once ($($routes.Count) routes)" ($dupRoutes -join ', ')
# ...and every route the page asks for is there (2.51.2) - here or in the listener (Start-WebApp: hello, ping, logout).
$uiDir = Join-Path (Split-Path -Parent $PSScriptRoot) 'Web/ui'
$startText = Get-Content -LiteralPath (Join-Path (Split-Path -Parent $PSScriptRoot) 'Web/Start-WebApp.ps1') -Raw
$asked = @(Get-ChildItem -LiteralPath $uiDir -Filter '*.js' | ForEach-Object { [regex]::Matches((Get-Content -LiteralPath $_.FullName -Raw), "api\('(/api/[a-z0-9-]+)'") | ForEach-Object { $_.Groups[1].Value } } | Sort-Object -Unique)
$noRoute = @($asked | Where-Object { $routes -notcontains $_ -and $startText -notmatch [regex]::Escape("'$_'") })
Assert-True ($asked.Count -gt 100 -and -not $noRoute.Count) "The page asks only for routes the server has ($($asked.Count))" ($noRoute -join ', ')
# 2.51.2: a language app whose choice wasn't kept (2.51.0/2.51.1) - read back from its detection script, never the
# list's first; nothing known is '' (not compared, not rewritten).
$addAst = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path (Split-Path -Parent $PSScriptRoot) 'Web/WebAdd.ps1'), [ref]$null, [ref]$null)
. ([scriptblock]::Create($addAst.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Global:Get-WebAppLanguagePreset' }, $true).Extent.Text))
$mkLang = { param($det, $kept) [pscustomobject]@{ metadata = [pscustomobject]@{ languagePreset = $kept; detectionRule = [pscustomobject]@{ Type = 'Script'; Script_Content = $det } } } }
$frDet = "# x`n`$Action = 'Detect'`n`n" + ((Get-LanguageScriptHead 'fr-FR') -replace "`r", '') + "`n# body"
Assert-True ((Get-WebAppLanguagePreset (& $mkLang $frDet '')) -eq 'fr-FR' -and (Get-WebAppLanguagePreset (& $mkLang $frDet 'it-CH')) -eq 'it-CH' -and (Get-WebAppLanguagePreset (& $mkLang 'no choice here' '')) -eq '' -and (Get-WebAppLanguagePreset (& $mkLang ($frDet -replace "fr-FR", 'xx-XX') '')) -eq '') "Get-WebAppLanguagePreset: the kept choice; else read back from the detection script; else nothing (never the first of the list)"
# ...and a change's source is one name, the first that fits (2.51.2: "Build package Packages folder").
$edAst = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path (Split-Path -Parent $PSScriptRoot) 'Web/WebEditor.ps1'), [ref]$null, [ref]$null)
$srcFn = $edAst.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Global:Get-WebChangeSource' }, $true)
. ([scriptblock]::Create($srcFn.Extent.Text))
$srcBad = @(foreach ($r in $routes) { $v = Get-WebChangeSource $r; if (@($v).Count -ne 1 -or -not ([string]$v).Trim()) { "$r => $(@($v) -join ' | ')" } })
Assert-True (-not $srcBad.Count -and (Get-WebChangeSource '/api/package-start') -eq 'Build package' -and (Get-WebChangeSource '/api/upload-start') -eq 'Upload' -and (Get-WebChangeSource '/api/starter-language') -eq 'Language and region') "Get-WebChangeSource: one name for every route, the most specific" ($srcBad -join '; ')
# 2.51.0: winget has to answer before it is used (Autopilot: winget.exe there, but not starting - 0xC000007B); the
# 2.50 form is still a generated one, and a new pin writes today's.
$nowCmd = Get-WingetCommandLines -WingetId 'Vendor.App' -Method 'Managed' -InstallContext 'System' -Version '5.1'
$v250 = Get-WingetCommandLines -WingetId 'Vendor.App' -Method 'Managed' -InstallContext 'System' -Version '5.1' -Before251
$inner = [regex]::Match($nowCmd.Install, '-Command "(.*)"$').Groups[1].Value
$pe251 = $null; [void][System.Management.Automation.Language.Parser]::ParseInput($inner, [ref]$null, [ref]$pe251)
$v250App = [pscustomobject]@{ managedUpdates = $true; wingetId = 'Vendor.App'; appName = 'Vendor App'; metadata = [pscustomobject]@{ appVersion = '5.1'; installCommand = $v250.Install; uninstallCommand = $v250.Uninstall; installContext = 'System'; detectionRule = $null } }
Assert-True ($nowCmd.Install -like '*& $w -v *> $null; if ($LASTEXITCODE) { $w = $null }*' -and $nowCmd.Install -like '*-lt 12*' -and $nowCmd.Install -like '*exit 9009*' -and $nowCmd.Uninstall -like '*& $w -v*' -and @($pe251).Count -eq 0 -and $v250.Install -notlike '*-v *>*' -and
    (Get-AppWingetInstallMethod -WingetId 'Vendor.App' -InstallCommand $v250.Install -UninstallCommand $v250.Uninstall) -eq 'Managed' -and (Set-ManagedAppPin $v250App) -and $v250App.metadata.installCommand -ceq $nowCmd.Install) "Get-WingetCommandLines (2.51.0): winget must answer -v before it is used, waited for 2 minutes (the queue goes on), then 9009; the 2.50 form is recognised and a pin brings it up to date"
# Commands generated before 2.17 (no waiting) are still recognised - and brought up to date.
$oldCmd = Get-WingetCommandLines -WingetId 'Vendor.App' -Method 'Managed' -InstallContext 'System' -Version '5.1' -Legacy
$legacyApp = [pscustomobject]@{ managedUpdates = $true; wingetId = 'Vendor.App'; appName = 'Vendor App'; metadata = [pscustomobject]@{ appVersion = '5.1'; installCommand = $oldCmd.Install; uninstallCommand = $oldCmd.Uninstall; installContext = 'System'; detectionRule = $null; returnCodes = @() } }
Assert-True ((Get-AppWingetInstallMethod -WingetId 'Vendor.App' -InstallCommand $oldCmd.Install -UninstallCommand $oldCmd.Uninstall) -eq 'Managed' -and (Set-ManagedAppPin $legacyApp) -and $legacyApp.metadata.installCommand -like '*exit 9009*') "Get-AppWingetInstallMethod: a command generated before 2.17 is still the generated form, and is brought up to date"
$detReg = $legacyApp.metadata.detectionRule.Script_Content
$pe2 = $null; [void][System.Management.Automation.Language.Parser]::ParseInput($detReg, [ref]$null, [ref]$pe2)
Assert-True ($detReg -like '*CurrentVersion\Uninstall*' -and $detReg -like "*`$NamePattern = '^Vendor\ App*" -and @($pe2).Count -eq 0) "Get-ManagedWingetDetection: the Uninstall entries are looked at first (by the app's name), and it parses"
Assert-True (($pinApp.metadata.detectionRule.Script_Content) -like "*`$NamePattern = ''*") "Set-ManagedAppPin: no name, no Uninstall-entry check (an empty pattern would match anything)"
$handApp = [pscustomobject]@{ managedUpdates = $true; wingetId = 'Vendor.App'; metadata = [pscustomobject]@{ appVersion = '5.1'; installCommand = 'setup.exe /custom'; uninstallCommand = 'x'; installContext = 'System'; detectionRule = $null } }
Assert-True (-not (Set-ManagedAppPin $handApp) -and $handApp.metadata.installCommand -eq 'setup.exe /custom') "Set-ManagedAppPin: commands edited by hand are left alone"
$rels = @(ConvertTo-AppReleases @([pscustomobject]@{ version = '2.0'; appId = 'dddddddd-0000-4000-8000-000000000001'; state = 'pilot' }, [pscustomobject]@{ version = '1.0'; appId = '../x'; state = 'previous' }, [pscustomobject]@{ version = '0.9'; appId = 'dddddddd-0000-4000-8000-000000000002'; state = 'weird' }))
Assert-True ($rels.Count -eq 1 -and $rels[0].state -eq 'pilot') "ConvertTo-AppReleases: only GUID App IDs, pinnable versions and known states"
$relRecord = ConvertTo-AppRecord -Raw ([pscustomobject]@{ appName = 'Rel App'; managedUpdates = $true; releases = @([pscustomobject]@{ version = '2.0'; appId = 'dddddddd-0000-4000-8000-000000000001'; state = 'pilot'; at = 'x' }) })
$relBack = ConvertTo-AppRecord -Raw ((ConvertTo-SingleAppJson -App $relRecord) | ConvertFrom-Json)
# 2.38.34: fields emptied on purpose are kept through a save, unknown names are dropped
$clrRec = ConvertTo-AppRecord -Raw ([pscustomobject]@{ appName = 'Clr'; metadata = [pscustomobject]@{ description = 'd'; owner = ''; clearedFields = @('owner', 'bogus', 'owner') } })
$clrBack = ConvertTo-AppRecord -Raw ((ConvertTo-SingleAppJson -App $clrRec) | ConvertFrom-Json)
Assert-Equal 'owner' (@($clrBack.metadata.clearedFields) -join ',') "ConvertTo-AppRecord: fields emptied on purpose survive a save, once, only known fields (2.38.34)"
$clrNone = ConvertTo-AppRecord -Raw ((ConvertTo-SingleAppJson -App (ConvertTo-AppRecord -Raw ([pscustomobject]@{ appName = 'N'; metadata = [pscustomobject]@{ description = 'd' } }))) | ConvertFrom-Json)
Assert-Equal 0 @($clrNone.metadata.clearedFields).Count "ConvertTo-AppRecord: an app without emptied fields has none (and its file no such key)"
$scOld = [pscustomobject]@{ owner = 'Alice'; notes = ''; developer = 'Dev'; clearedFields = @('notes') }
$scNew = [pscustomobject]@{ owner = ''; notes = ''; developer = 'Dev'; clearedFields = @('notes') }
Set-ClearedFields -Old $scOld -New $scNew
Assert-Equal 'notes,owner' (@($scNew.clearedFields | Sort-Object) -join ',') "Set-ClearedFields: a field emptied is added, one already waiting stays (2.38.34)"
$scNew.owner = 'Bob'; Set-ClearedFields -Old $scOld -New $scNew
Assert-Equal 'notes' (@($scNew.clearedFields) -join ',') "Set-ClearedFields: ...and taken off once it has a value again"
# 2.38.52: a Store app's or Microsoft 365 Apps' text and links go to Intune only once changed in the catalog.
$ocOld = [pscustomobject]@{ description = "From the Store`r`nline two"; publisher = 'Microsoft'; informationUrl = 'https://a'; privacyUrl = '' ; owner = ''; developer = ''; notes = ''; appVersion = '' }
$ocNew = [pscustomobject]@{ description = "From the Store`nline two"; publisher = 'Microsoft'; informationUrl = 'https://b'; privacyUrl = ''; owner = ''; developer = ''; notes = ''; appVersion = '' }
Set-ClearedFields -Old $ocOld -New $ocNew
Assert-Equal 'informationUrl' (@($ocNew.ownFields) -join ',') "Set-ClearedFields (2.38.52): a link changed here becomes the catalog's own; a line-ending-only difference doesn't"
$storeApp = [pscustomobject]@{ wingetId = '9WZDNCRFJ3PZ'; office = $null; metadata = $ocNew }
$officeApp = [pscustomobject]@{ wingetId = ''; office = @{ channel = 'current' }; metadata = [pscustomobject]@{ ownFields = @() } }
$win32App = [pscustomobject]@{ wingetId = 'Vendor.App'; office = $null; metadata = [pscustomobject]@{ ownFields = @() } }
Assert-True ((Test-OwnContentField $storeApp 'informationUrl') -and -not (Test-OwnContentField $storeApp 'description') -and (Test-OwnContentField $storeApp 'owner') -and -not (Test-OwnContentField $officeApp 'description') -and (Test-OwnContentField $win32App 'description')) "Test-OwnContentField (2.38.52): Store and Microsoft 365 text from Microsoft unless changed here; owner always; Win32 always"
$mgKeep = Merge-CatalogMetadata -Remote ([pscustomobject]@{ description = 'r'; owner = 'Portal' }) -Local ([pscustomobject]@{ description = 'l'; owner = ''; clearedFields = @('owner') }) -KeepLocalFields @('Owner')
Assert-True ([string]$mgKeep.owner -eq '' -and @($mgKeep.clearedFields) -contains 'owner') "Merge-CatalogMetadata: keeping the catalog's emptied field keeps it marked for the next send (2.38.34)" ($mgKeep | ConvertTo-Json -Compress)
# 2.38.41: counts without "(s)"
Assert-Equal '1 app' (Format-Count 1 'app') "Format-Count: one"
Assert-Equal '0 apps|3 Winget IDs' ((Format-Count 0 'app') + '|' + (Format-Count 3 'Winget ID')) "Format-Count: none and many"
# 2.38.40: apps that update themselves stay on winget's latest
Assert-True ((Test-KnownSelfUpdatingApp 'Google.Chrome') -and (Test-KnownSelfUpdatingApp 'Mozilla.Firefox.de') -and -not (Test-KnownSelfUpdatingApp 'VideoLAN.VLC') -and -not (Test-KnownSelfUpdatingApp 'Google.ChromeRemoteDesktop')) "Test-KnownSelfUpdatingApp: browsers yes, VLC and look-alike IDs no"
Assert-True ((Test-AppUpdatesItself ([pscustomobject]@{ wingetId = 'Google.Chrome'; selfUpdating = $null })) -and -not (Test-AppUpdatesItself ([pscustomobject]@{ wingetId = 'Google.Chrome'; selfUpdating = $false })) -and (Test-AppUpdatesItself ([pscustomobject]@{ wingetId = 'VideoLAN.VLC'; selfUpdating = $true }))) "Test-AppUpdatesItself: the app's own setting wins over the known list"
$suRec = ConvertTo-AppRecord -Raw ((ConvertTo-SingleAppJson -App (ConvertTo-AppRecord -Raw ([pscustomobject]@{ appName = 'S'; wingetId = 'VideoLAN.VLC'; selfUpdating = $true }))) | ConvertFrom-Json)
Assert-True ($suRec.selfUpdating -eq $true) "ConvertTo-AppRecord: selfUpdating survives a save"
$cfgJson = ConvertTo-CreateAppConfigJson -Config ([pscustomobject]@{ AppName = 'x'; ClearedFields = @('notes') })
# A text check: a config this small isn't a whole one (Windows PowerShell's ConvertFrom-Json refuses its empty numbers).
Assert-True ($cfgJson -match '"ClearedFields": \[\s*"notes"\s*\]') "ConvertTo-CreateAppConfigJson: the emptied fields go to the step (2.38.34)"
Assert-True ($relBack.managedUpdates -and @($relBack.releases).Count -eq 1 -and $relBack.releases[0].version -eq '2.0') "ConvertTo-SingleAppJson/ConvertTo-AppRecord: managed updates and releases round-trip"
Assert-True ((ConvertTo-SingleAppJson -App (ConvertTo-AppRecord -Raw ([pscustomobject]@{ appName = 'Plain' }))) -notlike '*managedUpdates*') "ConvertTo-SingleAppJson: no managed fields for an unmanaged app"
$tpl = ConvertTo-TemplateAppRecord -App $relBack
Assert-True ($tpl.managedUpdates -and @($tpl.releases).Count -eq 0) "ConvertTo-TemplateAppRecord: keeps managed updates, drops this tenant's releases"
$relIntune = New-Object System.Collections.Generic.List[object]
$relIntune.Add([pscustomobject]@{ id = 'dddddddd-0000-4000-8000-000000000001'; displayName = 'Rel App 2.0 (pilot)' })
$relIntune.Add([pscustomobject]@{ id = 'dddddddd-0000-4000-8000-0000000000ff'; displayName = 'Something Else' })
$relFindings = @(Get-IntuneLinkFindings -Apps @($relBack) -IntuneApps $relIntune.ToArray() | Where-Object { $_.Problem -eq 'In Intune, not in the catalog' } | ForEach-Object { [string]$_.App })
Assert-True (($relFindings -contains 'Something Else') -and ($relFindings -notcontains 'Rel App 2.0 (pilot)')) "Get-IntuneLinkFindings: a release's app in Intune isn't 'not in the catalog' (another app still is)"
# 2.80.14: a second Intune app under a catalog app's name (another App ID) - said, with Delete; the linked one and others aren't.
$dupFind = @(Get-IntuneLinkFindings -Apps @([pscustomobject]@{ appName = 'ZZ Viewer'; appId = 'aaaaaaaa-0000-4000-8000-000000000001'; releases = @() }) -IntuneApps @(
        [pscustomobject]@{ id = 'aaaaaaaa-0000-4000-8000-000000000001'; displayName = 'ZZ Viewer' }, [pscustomobject]@{ id = 'bbbbbbbb-0000-4000-8000-000000000002'; displayName = 'ZZ Viewer' }, [pscustomobject]@{ id = 'cccccccc-0000-4000-8000-000000000003'; displayName = 'ZZ Other' }))
$dupRow = @($dupFind | Where-Object { $_.Problem -eq 'A second app of this name in Intune' })
Assert-True ($dupRow.Count -eq 1 -and $dupRow[0].Data.DuplicateId -eq 'bbbbbbbb-0000-4000-8000-000000000002' -and @($dupRow[0].Actions) -contains 'DeleteDuplicate' -and @($dupFind | Where-Object { $_.Problem -eq 'In Intune, not in the catalog' -and $_.App -eq 'ZZ Other' }).Count -eq 1) "Get-IntuneLinkFindings (2.80.14): a second app of a catalog app's name is said, with Delete - not the linked one" (($dupFind | ForEach-Object { "$($_.App)=$($_.Problem)" }) -join '; ')
# Sweep 2.80.14: not while the catalog's own app is gone from Intune (that one is the app to link to), nor an MSI app waiting to be retired.
$dupGone = @(Get-IntuneLinkFindings -Apps @([pscustomobject]@{ appName = 'ZZ Viewer'; appId = 'aaaaaaaa-0000-4000-8000-000000000009'; releases = @() }) -IntuneApps @([pscustomobject]@{ id = 'bbbbbbbb-0000-4000-8000-000000000002'; displayName = 'ZZ Viewer' }))
$dupLob = @(Get-IntuneLinkFindings -Apps @([pscustomobject]@{ appName = 'ZZ Viewer'; appId = 'aaaaaaaa-0000-4000-8000-000000000001'; lobToRetire = 'bbbbbbbb-0000-4000-8000-000000000002'; releases = @() }) -IntuneApps @(
        [pscustomobject]@{ id = 'aaaaaaaa-0000-4000-8000-000000000001'; displayName = 'ZZ Viewer' }, [pscustomobject]@{ id = 'bbbbbbbb-0000-4000-8000-000000000002'; displayName = 'ZZ Viewer' }))
Assert-True (-not @($dupGone + $dupLob | Where-Object { $_.Problem -eq 'A second app of this name in Intune' }).Count) "Get-IntuneLinkFindings (sweep 2.80.14): no Delete while the catalog's own app is gone from Intune, nor for its MSI app waiting to be retired"

# Managed updates for own packages: the detection rule follows the version
$msiRule = [pscustomobject]@{ Type = 'Msi'; Msi_ProductCode = '{11111111-1111-1111-1111-111111111111}'; Msi_VersionOperator = 'notConfigured'; Msi_Version = '' }
$msiNew = Set-DetectionRuleVersion -Rule $msiRule -Version '2.5.0' -ProductCode '{22222222-2222-2222-2222-222222222222}'
Assert-True ($msiNew.Changed -and $msiNew.Rule.Msi_Version -eq '2.5.0' -and $msiNew.Rule.Msi_VersionOperator -eq 'greaterThanOrEqual' -and $msiNew.Rule.Msi_ProductCode -eq '{22222222-2222-2222-2222-222222222222}' -and $msiRule.Msi_Version -eq '') "Set-DetectionRuleVersion: MSI version, operator and product code - on a copy"
$fileRule = [pscustomobject]@{ Type = 'File'; File_Path = 'C:\x'; File_Name = 'a.exe'; File_DetectionType = 'version'; File_Operator = 'equal'; File_DetectionValue = '1.0' }
$fileNew = Set-DetectionRuleVersion -Rule $fileRule -Version '1.1'
Assert-True ($fileNew.Changed -and $fileNew.Rule.File_DetectionValue -eq '1.1' -and $fileNew.Rule.File_Operator -eq 'equal') "Set-DetectionRuleVersion: a file version rule keeps its version operator"
$scriptRule = [pscustomobject]@{ Type = 'Script'; Script_Content = 'x' }
Assert-True ((Test-VersionDetectionRule $scriptRule) -and -not (Set-DetectionRuleVersion -Rule $scriptRule -Version '1.1').Changed) "Test-VersionDetectionRule: a script rule can't follow a version"
Assert-True ((Test-VersionDetectionRule ([pscustomobject]@{ Type = 'File'; File_DetectionType = 'exists' })) -ne '') "Test-VersionDetectionRule: a file-exists rule can't either"
$ownApp = [pscustomobject]@{ managedUpdates = $true; wingetId = ''; metadata = [pscustomobject]@{ appVersion = '3.0'; detectionRule = $fileRule } }
Assert-True ((Set-ManagedAppPin $ownApp) -and $ownApp.metadata.detectionRule.File_DetectionValue -eq '3.0') "Set-ManagedAppPin: an own package's detection rule follows the App version"

# When a pilot release is ready for everyone
$pol = ConvertTo-ReleasePolicy ([pscustomobject]@{ Days = 3; MaxFailedPercent = 10; MinInstalled = 2 })
$t0 = [datetime]'2026-11-01 08:00'
Assert-Equal 'wait' (Get-ReleaseDecision -ReleasedAt $t0 -Now $t0.AddDays(1) -Counts @{ installed = 5; failed = 0 } -Policy $pol).Action "Get-ReleaseDecision: waits out the pilot days"
Assert-Equal 'promote' (Get-ReleaseDecision -ReleasedAt $t0 -Now $t0.AddDays(3.5) -Counts @{ installed = 9; failed = 1 } -Policy $pol).Action "Get-ReleaseDecision: promotes after the days with failures at the limit"
Assert-Equal 'hold' (Get-ReleaseDecision -ReleasedAt $t0 -Now $t0.AddDays(1) -Counts @{ installed = 3; failed = 2 } -Policy $pol).Action "Get-ReleaseDecision: holds as soon as too many failed"
Assert-Equal 'wait' (Get-ReleaseDecision -ReleasedAt $t0 -Now $t0.AddDays(4) -Counts @{ installed = 1; failed = 0 } -Policy $pol).Action "Get-ReleaseDecision: waits for enough installs"
Assert-Equal 'hold' (Get-ReleaseDecision -ReleasedAt $t0 -Now $t0.AddDays(7) -Counts @{ installed = 0; failed = 0 } -Policy $pol).Action "Get-ReleaseDecision: holds when nothing installed it for twice the pilot time"
Assert-True ($pol.AutoRaiseUnused -eq $true -and (ConvertTo-ReleasePolicy ([pscustomobject]@{ AutoRaiseUnused = $false })).AutoRaiseUnused -eq $false) "ConvertTo-ReleasePolicy: raising apps nobody gets is on by default, and can be turned off"
$badPol = ConvertTo-ReleasePolicy ([pscustomobject]@{ Days = 'x'; MaxFailedPercent = 400; RunAt = '25:00'; AutoPromote = $true })
Assert-True ($badPol.Days -eq 3 -and $badPol.MaxFailedPercent -eq 5 -and $badPol.RunAt -eq '03:00' -and $badPol.AutoPromote) "ConvertTo-ReleasePolicy: wrong values fall back to the defaults, good ones are kept"
Assert-True ((ConvertTo-ReleasePolicy $null).CleanupOld -and -not (ConvertTo-ReleasePolicy ([pscustomobject]@{ CleanupOld = $false })).CleanupOld -and -not (ConvertTo-ReleasePolicy $null).AutoRelease) "ConvertTo-ReleasePolicy (2.38.92): clean-up of superseded releases is on by default, a saved 'off' stays off; automatic release stays off"
Assert-True ((Test-OlderGroupNamePattern '{app}-update') -and (Test-OlderGroupNamePattern 'sg_{app}.update-asg') -and -not (Test-OlderGroupNamePattern '{app}{APP}') -and -not (Test-OlderGroupNamePattern "a{app}`n") -and -not (Test-OlderGroupNamePattern 'sg {app}') -and -not (Test-OlderGroupNamePattern '{app}-{app}') -and -not (Test-OlderGroupNamePattern 'update') -and (ConvertTo-ReleasePolicy ([pscustomobject]@{ OlderGroupName = '{APP}{app}' })).OlderGroupName -eq '{app}-update' -and (ConvertTo-ReleasePolicy ([pscustomobject]@{ OlderGroupName = 'sg-{app}' })).OlderGroupName -eq 'sg-{app}') "Test-OlderGroupNamePattern (2.38.103): {app} once and in lower case, letters, digits . - _ otherwise, no trailing line break; a bad saved one falls back to {app}-update"
Assert-True (-not (ConvertTo-ReleasePolicy $null).AutoOlderGroups -and (ConvertTo-ReleasePolicy ([pscustomobject]@{ AutoOlderGroups = $true })).AutoOlderGroups -and -not (ConvertTo-ReleasePolicy ([pscustomobject]@{ Days = 2 })).AutoOlderGroups) "ConvertTo-ReleasePolicy (2.38.123): an update group for every app is off unless switched on"
Assert-True ((Test-StandardGroupNamePattern '{app}-{role}') -and (Test-StandardGroupNamePattern 'intune-win-{target}-{app}-{role}') -and -not (Test-StandardGroupNamePattern '{app}-install') -and -not (Test-StandardGroupNamePattern '{app}-{role}-{role}') -and -not (Test-StandardGroupNamePattern '{target}-{target}-{app}-{role}') -and -not (Test-StandardGroupNamePattern 'sg {app}-{role}') -and -not (Test-StandardGroupNamePattern "{app}-{role}`n") -and (ConvertTo-ReleasePolicy $null).StandardGroupName -eq '{app}-{role}' -and (ConvertTo-ReleasePolicy ([pscustomobject]@{ StandardGroupName = '{app}' })).StandardGroupName -eq '{app}-{role}') "Test-StandardGroupNamePattern (2.38.131): {app} and {role} once, {target} at most once; a bad saved one falls back to {app}-{role}"
$sgn = Get-StandardGroupNames -AppName 'PDF24 Creator' -Pattern 'intune-win-{target}-{app}-{role}'
Assert-True ($sgn.requiredFor -eq 'intune-win-device-pdf24-creator-install' -and $sgn.uninstallFor -eq 'intune-win-device-pdf24-creator-uninstall' -and $sgn.availableFor -eq 'intune-win-user-pdf24-creator-available' -and $sgn.testFor -eq 'intune-win-device-pdf24-creator-test' -and (Get-StandardGroupNames -AppName '7-Zip' -Pattern 'bad').requiredFor -eq '7-zip-install') "Get-StandardGroupNames (2.38.131): install/uninstall for devices, available for users; a bad pattern gives {app}-{role}"
$sx64 = ConvertTo-GroupNameSlug 'Microsoft Visual C++ 2015-2022 Redistributable (x64)'; $sx86 = ConvertTo-GroupNameSlug 'Microsoft Visual C++ 2015-2022 Redistributable (x86)'
Assert-True ($sx64 -ne $sx86 -and $sx64.Length -le 40 -and $sx64 -match '^microsoft-visual-c-2015-2022-redi-[0-9a-f]{6}$' -and $sx64 -eq (ConvertTo-GroupNameSlug 'Microsoft Visual C++ 2015-2022 Redistributable (x64)') -and (ConvertTo-GroupNameSlug '7-Zip') -eq '7-zip') "ConvertTo-GroupNameSlug (2.38.133): long names that start alike get different, stable names (a hash of the whole); short ones as before"
Assert-True (-not (Test-InventoryVersionOlder '4.8.1' '4.8.1.610') -and -not (Test-InventoryVersionOlder '4.8.1.610' '4.8.1.610') -and (Test-InventoryVersionOlder '4.8.0' '4.8.1.610') -and (Test-InventoryVersionOlder '4.8.1.500' '4.8.1.610') -and (Test-InventoryVersionOlder '4.7' '4.8.1.610') -and -not (Test-InventoryVersionOlder '' '4.8.1') -and -not (Test-InventoryVersionOlder '4.9' '4.8.1.610')) "Test-InventoryVersionOlder (2.38.97): Windows' shorter version of the same release (4.8.1 for 4.8.1.610) isn't older; a lower one is"
$ldOld = (1..20 | ForEach-Object { "line $_" }) -join "`r`n"
$ldNew = ((1..20 | ForEach-Object { if ($_ -eq 10) { 'line ten' } else { "line $_" } }) + 'line 21') -join "`n"
$ld = Get-TextLineDiff $ldOld $ldNew
$ldOps = ($ld.Rows | ForEach-Object { $_.op }) -join ''
Assert-True ($ld.Added -eq 2 -and $ld.Removed -eq 1 -and -not $ld.Same -and $ldOps -eq '~   -+   ~   +' -and $ld.Rows[0].text -eq '6 unchanged lines' -and ($ld.Rows | Where-Object { $_.op -eq '-' }).text -eq 'line 10' -and ($ld.Rows | Where-Object { $_.op -eq '-' }).old -eq 10) "Get-TextLineDiff (2.38.98): a changed and an added line, with 3 lines around them; the rest said as unchanged; CRLF and LF alike" $ldOps
Assert-True ((Get-TextLineDiff "a`nb" "a`nb").Same -and @((Get-TextLineDiff '' "x`ny").Rows).Count -eq 2 -and (Get-TextLineDiff "x" '').Removed -eq 1) "Get-TextLineDiff: the same text is no change; from or to nothing, every line"
Assert-True ((Test-InventoryVersionOlder '8.6' '8.6.1') -and (Test-InventoryVersionOlder '4' '4.8.1') -and -not (Test-InventoryVersionOlder '4.8.1' '4.8.1.610')) "Test-InventoryVersionOlder (2.38.103): a version with one or two parts is older when it is lower (Notepad++ 8.6 against 8.6.1) - only three parts or more count as the same release"
Assert-True (-not (Get-TextLineDiff "a`nb`n" "a`nb`n`n").Same -and (Get-TextLineDiff "a`nb`n" "a`nb").Same) "Get-TextLineDiff (2.38.103): a blank line more at the end is a change; one line break at the end isn't"
# 2.38.99: whether a package still holds what its folder has - every change, not only a newer file.
$psDir = Join-Path ([System.IO.Path]::GetTempPath()) ('pkgsrc_' + [guid]::NewGuid().ToString('N'))
[void](New-Item -ItemType Directory -Path (Join-Path $psDir 'Driver') -Force)
Set-Content -LiteralPath (Join-Path $psDir 'Install.ps1') -Value 'x' -Encoding UTF8; Set-Content -LiteralPath (Join-Path (Join-Path $psDir 'Driver') 'a.inf') -Value 'one' -Encoding UTF8
$psPkg = Join-Path $psDir 'App.intunewin'; Set-Content -LiteralPath $psPkg -Value 'pkg'
Save-PackageSourceManifest -PackagePath $psPkg -Files @(Get-PackageSourceManifest $psDir)
$psSame = Get-PackageSourceChanges -Folder $psDir -PackagePath $psPkg
# Replaced by an OLDER copy (a time check alone missed it), one removed, one added.
Set-Content -LiteralPath (Join-Path (Join-Path $psDir 'Driver') 'a.inf') -Value 'two, longer' -Encoding UTF8; (Get-Item -LiteralPath (Join-Path (Join-Path $psDir 'Driver') 'a.inf')).LastWriteTimeUtc = [datetime]'2020-01-01'
$psOld = Get-PackageSourceChanges -Folder $psDir -PackagePath $psPkg
Remove-Item -LiteralPath (Join-Path $psDir 'Install.ps1'); Set-Content -LiteralPath (Join-Path $psDir 'Setup.ps1') -Value 'y' -Encoding UTF8
$psMore = Get-PackageSourceChanges -Folder $psDir -PackagePath $psPkg
Remove-Item -LiteralPath "$psPkg.files.json"
$psNoList = Get-PackageSourceChanges -Folder $psDir -PackagePath $psPkg
Remove-Item -LiteralPath $psDir -Recurse -Force -ErrorAction SilentlyContinue
Assert-True (-not $psSame.Stale -and $psSame.Known -and $psOld.Stale -and (@($psOld.Changes) -join ',') -eq 'changed: Driver\a.inf' -and ((@($psMore.Changes) | Sort-Object) -join ',') -eq 'added: Setup.ps1,changed: Driver\a.inf,removed: Install.ps1' -and -not $psNoList.Known) "Get-PackageSourceChanges (2.38.99): against the list of what it was built from - a file replaced by an older copy, removed or added shows; the package and its list aren't files of the app" (@($psOld.Changes, $psMore.Changes) | ConvertTo-Json -Compress)
Assert-True ((Test-PackageOwnFile 'App.intunewin') -and (Test-PackageOwnFile 'App.intunewin.files.json') -and -not (Test-PackageOwnFile 'config.json') -and -not (Test-PackageOwnFile 'Install.ps1')) "Test-PackageOwnFile: the package and its list are the tool's own files"
$pol2 = ConvertTo-ReleasePolicy ([pscustomobject]@{ FastTrackHours = 6; DeadlineDays = 2; RestartGraceMinutes = 90; Notifications = 'hideAll' })
Assert-True ($pol2.FastTrackHours -eq 6 -and $pol2.DeadlineDays -eq 2 -and $pol2.RestartGraceMinutes -eq 90 -and $pol2.Notifications -eq 'hideAll') "ConvertTo-ReleasePolicy: fast track, deadline, restart grace and notifications"
$pol3 = ConvertTo-ReleasePolicy ([pscustomobject]@{ FastTrackHours = 0; DeadlineDays = 99; Notifications = 'loud' })
Assert-True ($pol3.FastTrackHours -eq 4 -and $pol3.DeadlineDays -eq 0 -and $pol3.Notifications -eq 'showAll') "ConvertTo-ReleasePolicy: out-of-range fast track, deadline and notifications fall back"

# 2.73.0: one failure of one device within its days doesn't hold it yet; an untried release never goes on, even with a minimum of 0.
$rdNow = Get-Date
$rdA = Get-ReleaseDecision -ReleasedAt $rdNow.AddHours(-1) -Now $rdNow -Counts @{ installed = 0; failed = 1; pending = 0 } -Policy @{ Days = 3; MaxFailedPercent = 10; MinInstalled = 0 }
$rdB = Get-ReleaseDecision -ReleasedAt $rdNow.AddDays(-4) -Now $rdNow -Counts @{ installed = 0; failed = 0; pending = 2 } -Policy @{ Days = 3; MaxFailedPercent = 10; MinInstalled = 0 }
$rdC = Get-ReleaseDecision -ReleasedAt $rdNow.AddHours(-1) -Now $rdNow -Counts @{ installed = 1; failed = 3; pending = 0 } -Policy @{ Days = 3; MaxFailedPercent = 10; MinInstalled = 0 }
Assert-True ($rdA.Action -eq 'wait' -and $rdB.Action -eq 'wait' -and $rdC.Action -eq 'hold') "Get-ReleaseDecision (2.73.0): no hold on one try, no promotion untried, a hold from three tries" "$($rdA.Action) $($rdB.Action) $($rdC.Action)"

# Release rings, an app's own rule, fast track
Assert-Equal 'advance' (Get-ReleaseDecision -ReleasedAt $t0 -Now $t0.AddDays(3.5) -Counts @{ installed = 9; failed = 0 } -Policy $pol -Ring 0 -RingCount 3).Action "Get-ReleaseDecision: ready in ring 1 of 3 - on to the next ring"
Assert-Equal 'promote' (Get-ReleaseDecision -ReleasedAt $t0 -Now $t0.AddDays(3.5) -Counts @{ installed = 9; failed = 0 } -Policy $pol -Ring 2 -RingCount 3).Action "Get-ReleaseDecision: ready in the last ring - to everyone"
$fastRule = Get-EffectiveReleaseRule -Policy (ConvertTo-ReleasePolicy $null) -App $null -Release ([pscustomobject]@{ fastTrack = $true })
$fastWait = Get-ReleaseDecision -ReleasedAt $t0 -Now $t0.AddHours(2) -Counts @{ installed = 3; failed = 0 } -Policy $fastRule
$fastGo = Get-ReleaseDecision -ReleasedAt $t0 -Now $t0.AddHours(5) -Counts @{ installed = 3; failed = 0 } -Policy $fastRule
Assert-True ($fastRule.FastTrack -and $fastWait.Action -eq 'wait' -and $fastWait.Reason -like '*2 hours of 4 hours*' -and $fastGo.Action -eq 'promote') "Get-EffectiveReleaseRule: a fast-track release is judged in hours"
$ownRule = Get-EffectiveReleaseRule -Policy (ConvertTo-ReleasePolicy $null) -App ([pscustomobject]@{ releaseRule = (ConvertTo-AppReleaseRule ([pscustomobject]@{ days = '1'; minInstalled = '' })) }) -Release $null
Assert-True ($ownRule.Own -and $ownRule.Days -eq 1 -and $ownRule.MaxFailedPercent -eq 5 -and $ownRule.MinInstalled -eq 1) "Get-EffectiveReleaseRule: the app's own days over the policy, the rest from the policy"
Assert-Null (ConvertTo-AppReleaseRule ([pscustomobject]@{ days = ''; maxFailedPercent = 'x'; minInstalled = '-1' })) "ConvertTo-AppReleaseRule: nothing valid set - no own rule"
$ringText = ConvertFrom-ReleaseRingText "Early adopters: SG-A, SG-B`r`n`r`nBroad: SG-C, SG-A"
Assert-True (-not $ringText.Error -and @($ringText.Rings).Count -eq 2 -and $ringText.Rings[0].Name -eq 'Early adopters' -and @($ringText.Rings[0].Groups).Count -eq 2) "ConvertFrom-ReleaseRingText: one ring per line, blank lines skipped"
Assert-True ((ConvertFrom-ReleaseRingText 'just a group').Error -like 'Line 1*') "ConvertFrom-ReleaseRingText: a line without a name says which line"
$rings = @(@{ Name = 'Pilot'; Groups = @('SG-P') }) + @($ringText.Rings)
Assert-Equal 'SG-P,SG-A,SG-B' ((Get-ReleaseRingGroups -Rings $rings -Ring 1) -join ',') "Get-ReleaseRingGroups: a ring's groups and every ring's before it"
Assert-Equal 'SG-P,SG-A,SG-B,SG-C' ((Get-ReleaseRingGroups -Rings $rings -Ring 2) -join ',') "Get-ReleaseRingGroups: each group once"
# Wrapped in @() (as the release step does) it's still a flat list - not one array inside another, which became ONE group named "SG-P SG-A SG-B".
Assert-Equal 3 @(Get-ReleaseRingGroups -Rings $rings -Ring 1).Count "Get-ReleaseRingGroups: @() of it is the groups themselves, not a nested list"
Assert-Equal 1 @(ConvertTo-ReleaseRings @(@{ Name = 'X'; Groups = @('SG-1') }, @{ Name = ''; Groups = @('SG-2') }, @{ Name = 'Y'; Groups = @() })).Count "ConvertTo-ReleaseRings: rings without a name or a group are dropped"

# Assignment settings for a release
$now = [datetime]::new(2026, 11, 13, 10, 0, 0, [DateTimeKind]::Utc)
Assert-Null (Get-ReleaseAssignmentSettings -Policy (ConvertTo-ReleasePolicy $null) -FastTrack $false -NowUtc $now) "Get-ReleaseAssignmentSettings: Intune's defaults - no settings sent"
$set = Get-ReleaseAssignmentSettings -Policy $pol2 -FastTrack $false -NowUtc $now
Assert-True ($set.installTimeSettings.deadlineDateTime -eq '2026-11-15T10:00:00Z' -and $set.restartSettings.gracePeriodInMinutes -eq 90 -and $set.notifications -eq 'hideAll' -and $set.deliveryOptimizationPriority -eq 'notConfigured') "Get-ReleaseAssignmentSettings: deadline, restart grace and notifications"
$fastSet = Get-ReleaseAssignmentSettings -Policy $pol2 -FastTrack $true -NowUtc $now
Assert-True ($null -eq $fastSet.installTimeSettings -and $fastSet.deliveryOptimizationPriority -eq 'foreground') "Get-ReleaseAssignmentSettings: a fast-track release installs at once, in the foreground"
$withSettings = New-AppAssignmentBody -Entries @(Get-DesiredAssignmentEntries -RequiredGroups @('SG-All') -AvailableGroups @('SG-Self') -ExcludeGroups @('SG-No')) -GroupIdByName @{ 'SG-All' = 'id-1'; 'SG-Self' = 'id-2'; 'SG-No' = 'id-3' } -RequiredSettings $set
$req = @($withSettings.mobileAppAssignments | Where-Object { $_.intent -eq 'required' -and $_.target.'@odata.type' -like '*groupAssignmentTarget' -and $_.target.'@odata.type' -notlike '*exclusion*' })
$others = @($withSettings.mobileAppAssignments | Where-Object { $_.ContainsKey('settings') })
Assert-True ($req.Count -eq 1 -and $others.Count -eq 1 -and $req[0].settings.notifications -eq 'hideAll') "New-AppAssignmentBody: the settings go on the Required inclusions only"
# 2.38.109: what the device shows, on every Required inclusion - kept settings keep the rest, a new one gets its own.
$nEntries = @(Get-DesiredAssignmentEntries -RequiredGroups @('SG-All', 'SG-New') -AvailableGroups @('SG-Self') -ExcludeGroups @('SG-No'))
$nIds = @{ 'SG-All' = 'id-1'; 'SG-Self' = 'id-2'; 'SG-No' = 'id-3'; 'SG-New' = 'id-4' }
$nCurrent = @([pscustomobject]@{ intent = 'required'; target = [pscustomobject]@{ '@odata.type' = '#microsoft.graph.groupAssignmentTarget'; groupId = 'id-1' }; settings = [pscustomobject]@{ '@odata.type' = '#microsoft.graph.win32LobAppAssignmentSettings'; notifications = 'showAll'; restartSettings = [pscustomobject]@{ gracePeriodInMinutes = 60 } } })
$nBody = @((New-AppAssignmentBody -Entries $nEntries -GroupIdByName $nIds -CurrentAssignments $nCurrent -Notifications 'hideAll').mobileAppAssignments)
$nAll = $nBody | Where-Object { $_.target.groupId -eq 'id-1' }; $nNew = $nBody | Where-Object { $_.target.groupId -eq 'id-4' }; $nAv = $nBody | Where-Object { $_.target.groupId -eq 'id-2' }; $nEx = $nBody | Where-Object { $_.target.groupId -eq 'id-3' }
Assert-True ($nAll.settings.notifications -eq 'hideAll' -and $nAll.settings.restartSettings.gracePeriodInMinutes -eq 60 -and $nNew.settings.notifications -eq 'hideAll' -and -not $nAv.ContainsKey('settings') -and @($nEx).Count -eq 2 -and -not @($nEx | Where-Object { $_.ContainsKey('settings') }).Count) "New-AppAssignmentBody (2.38.109): -Notifications on every Required inclusion - a kept one keeps its other settings; not on Available or exclusions"
$nDefault = @((New-AppAssignmentBody -Entries $nEntries -GroupIdByName $nIds -Notifications 'showAll').mobileAppAssignments)
Assert-True (-not @($nDefault | Where-Object { $_.ContainsKey('settings') }).Count) "New-AppAssignmentBody (2.38.109): Show all on assignments without settings sends none - Intune's default, as before"
$nRelease = @((New-AppAssignmentBody -Entries $nEntries -GroupIdByName $nIds -RequiredSettings $set -Notifications 'showReboot').mobileAppAssignments)
Assert-True (@($nRelease | Where-Object { $_.intent -eq 'required' -and $_.settings }).Count -eq 2 -and -not @($nRelease | Where-Object { $_.settings -and $_.settings.notifications -ne 'showReboot' -and $_.intent -eq 'required' }).Count -and $set.notifications -eq 'hideAll' -and ($nRelease | Where-Object { $_.target.groupId -eq 'id-1' }).settings.restartSettings.gracePeriodInMinutes -eq 90) "New-AppAssignmentBody (2.38.109): a release's settings with the app's own notifications - the release's settings themselves unchanged"
$nCurEntries = @(ConvertTo-CurrentAssignmentEntries -Assignments $nCurrent -GroupNameById @{ 'id-1' = 'SG-All' })
$nd = Get-AssignmentNotificationDiff -CurrentAssignments $nCurrent -CurrentEntries $nCurEntries -DesiredEntries $nEntries -Notifications 'hideAll'
$nSame = Get-AssignmentNotificationDiff -CurrentAssignments $nCurrent -CurrentEntries $nCurEntries -DesiredEntries $nEntries -Notifications 'showAll'
$nNone = Get-AssignmentNotificationDiff -CurrentAssignments $nCurrent -CurrentEntries $nCurEntries -DesiredEntries $nEntries -Notifications ''
Assert-True (@($nd.Labels).Count -eq 1 -and $nd.Labels[0] -eq '[required] SG-All: notifications Hide all (Intune: Show all)' -and $nd.Intune -eq 'showAll' -and -not @($nSame.Labels).Count -and -not @($nNone.Labels).Count) "Get-AssignmentNotificationDiff (2.38.109): a Required assignment showing something else is a change; the same, or no choice (not a Win32 app), isn't" (@($nd.Labels) -join '|')
$nf = Get-NotificationFinding -CatalogApp ([pscustomobject]@{ appName = 'N App'; appId = 'x' }) -Labels @($nd.Labels) -Want 'hideAll' -Intune 'showAll'
$nfMixed = Get-NotificationFinding -CatalogApp ([pscustomobject]@{ appName = 'N App'; appId = 'x' }) -Labels @('[required] A: notifications Hide all (Intune: Show all)', '[required] B: notifications Hide all (Intune: Only restarts)') -Want 'hideAll' -Intune ''
Assert-True ($nf.Catalog -eq 'Hide all (from Settings)' -and $nf.Intune -eq 'Show all' -and (@($nf.Actions) -join ',') -eq 'PushGroups,SetNotifications' -and $nfMixed.Intune -eq 'Show all / Only restarts' -and (@($nfMixed.Actions) -join ',') -eq 'PushGroups') "Get-NotificationFinding (2.38.109): Send groups, and Use Intune's only when Intune has one value" "$($nfMixed.Intune)"

# Assignment filters: on every inclusion (Intune takes none on exclusions), part of the identity, sent by id.
$fDesired = @(Get-DesiredAssignmentEntries -RequiredGroups @('SG-All') -ExcludeGroups @('SG-No') -FilterName 'Corp laptops' -FilterMode 'include')
$fInc = @($fDesired | Where-Object { $_.Mode -eq 'include' })[0]; $fExc = @($fDesired | Where-Object { $_.Mode -eq 'exclude' })[0]
Assert-True ($fInc.Filter -eq 'include:Corp laptops' -and $fInc.Key -eq 'required|include|SG-All|include:Corp laptops' -and -not $fExc.Filter -and $fExc.Key -eq 'required|exclude|SG-No') "Get-DesiredAssignmentEntries: the filter on inclusions only, and in the key"
Assert-True ((Format-AssignmentLabel $fInc) -eq '[required] SG-All (filter: Corp laptops)' -and (Format-AssignmentLabel ([pscustomobject]@{ Intent = 'available'; Mode = 'include'; Group = 'G'; Filter = 'exclude:Kiosks' })) -eq '[available] G (filter: not Kiosks)') "Format-AssignmentLabel: says which filter, and 'not' for an excluding one"
$fCurrent = @(ConvertTo-CurrentAssignmentEntries -Assignments @(
    @{ intent = 'required'; target = @{ '@odata.type' = '#microsoft.graph.groupAssignmentTarget'; groupId = 'id-1'; deviceAndAppManagementAssignmentFilterId = 'f-1'; deviceAndAppManagementAssignmentFilterType = 'include' } },
    @{ intent = 'required'; target = @{ '@odata.type' = '#microsoft.graph.exclusionGroupAssignmentTarget'; groupId = 'id-3'; deviceAndAppManagementAssignmentFilterId = '00000000-0000-0000-0000-000000000000'; deviceAndAppManagementAssignmentFilterType = 'none' } }
) -GroupNameById @{ 'id-1' = 'SG-All'; 'id-3' = 'SG-No' } -FilterNameById @{ 'f-1' = 'Corp laptops' })
$fDiff = Get-AssignmentDiff -Current $fCurrent -Desired $fDesired
Assert-True (@($fDiff.ToAdd).Count -eq 0 -and @($fDiff.ToRemove).Count -eq 0) "ConvertTo-CurrentAssignmentEntries: Intune's filter read back by name - the same assignments, no change"
$fChanged = Get-AssignmentDiff -Current $fCurrent -Desired @(Get-DesiredAssignmentEntries -RequiredGroups @('SG-All') -ExcludeGroups @('SG-No') -FilterName 'Corp laptops' -FilterMode 'exclude')
$fGone = Get-AssignmentDiff -Current $fCurrent -Desired @(Get-DesiredAssignmentEntries -RequiredGroups @('SG-All') -ExcludeGroups @('SG-No'))
Assert-True (@($fChanged.ToAdd).Count -eq 1 -and @($fChanged.ToRemove).Count -eq 1 -and @($fGone.ToAdd) -contains '[required] SG-All' -and @($fGone.ToRemove) -contains '[required] SG-All (filter: Corp laptops)') "Get-AssignmentDiff: a changed or removed filter is a change"
# 2.80.52: Intune against the catalog and against the last send from here - the same is put right as sent, something
# else than both is "changed in Intune outside the app".
$vAs = @(@{ intent = 'required'; target = @{ '@odata.type' = '#microsoft.graph.groupAssignmentTarget'; groupId = 'id-o' } })
$vNames = @{ 'id-o' = 'SG-Old' }
$vSame = Get-AssignmentVerifyResult -App ([pscustomobject]@{ requiredFor = @('SG-Old'); availableFor = @(); uninstallFor = @(); excludeFor = @() }) -Assignments $vAs -GroupNameById $vNames -FilterNameById @{} -LastSent ([pscustomobject]@{ r = @('SG-Gone'); a = @(); u = @(); x = @() })
Assert-True ($vSame.Same -and -not $vSame.Outside) "Get-AssignmentVerifyResult: Intune has the catalog's groups - the same, though the note of the last send says otherwise"
$vEmpty = Get-AssignmentVerifyResult -App ([pscustomobject]@{ requiredFor = @(); availableFor = @(); uninstallFor = @(); excludeFor = @() }) -Assignments @() -GroupNameById @{} -FilterNameById @{} -LastSent ([pscustomobject]@{ r = @('int-d-win-standard-asg'); a = @(); u = @(); x = @() })
Assert-True ($vEmpty.Same) "Get-AssignmentVerifyResult: no groups in the catalog and none in Intune (taken off in the portal) - the same"
$vOut = Get-AssignmentVerifyResult -App ([pscustomobject]@{ requiredFor = @('SG-New'); availableFor = @(); uninstallFor = @(); excludeFor = @() }) -Assignments $vAs -GroupNameById $vNames -FilterNameById @{} -LastSent ([pscustomobject]@{ r = @('SG-Sent'); a = @(); u = @(); x = @() })
Assert-True (-not $vOut.Same -and $vOut.Outside -and @($vOut.ToAdd) -contains '[required] SG-New' -and @($vOut.ToRemove) -contains '[required] SG-Old') "Get-AssignmentVerifyResult: Intune has neither the catalog's nor the last-sent groups - changed outside, with what a send would change"
$vWait = Get-AssignmentVerifyResult -App ([pscustomobject]@{ requiredFor = @('SG-New'); availableFor = @(); uninstallFor = @(); excludeFor = @() }) -Assignments $vAs -GroupNameById $vNames -FilterNameById @{} -LastSent ([pscustomobject]@{ r = @('SG-Old'); a = @(); u = @(); x = @() })
$vNoNote = Get-AssignmentVerifyResult -App ([pscustomobject]@{ requiredFor = @('SG-New'); availableFor = @(); uninstallFor = @(); excludeFor = @() }) -Assignments $vAs -GroupNameById $vNames -FilterNameById @{}
Assert-True (-not $vWait.Same -and -not $vWait.Outside -and -not $vNoNote.Outside) "Get-AssignmentVerifyResult: Intune has what was last sent - simply waiting to be sent, not changed outside (nor without a note)"
$vAll = Get-AssignmentVerifyResult -App ([pscustomobject]@{ requiredFor = @(); availableFor = @(); uninstallFor = @(); excludeFor = @() }) -Assignments @(@{ intent = 'required'; target = @{ '@odata.type' = '#microsoft.graph.allDevicesAssignmentTarget' } }) -GroupNameById @{} -FilterNameById @{}
Assert-True (-not $vAll.Same) "Get-AssignmentVerifyResult: All devices in Intune and nothing in the catalog - not the same"
$vNt = Get-AssignmentVerifyResult -App ([pscustomobject]@{ requiredFor = @('SG-Old'); availableFor = @(); uninstallFor = @(); excludeFor = @() }) -Assignments $vAs -GroupNameById $vNames -FilterNameById @{} -Notifications 'hideAll'
Assert-True (-not $vNt.Same -and @($vNt.Notifications).Count -eq 1) "Get-AssignmentVerifyResult: other notifications on the device than the catalog's - not the same"
$fBody = New-AppAssignmentBody -Entries $fDesired -GroupIdByName @{ 'SG-All' = 'id-1'; 'SG-No' = 'id-3' } -FilterIdByName @{ 'Corp laptops' = 'f-1' }
$fbInc = @($fBody.mobileAppAssignments | Where-Object { $_.target.'@odata.type' -eq '#microsoft.graph.groupAssignmentTarget' })[0]
$fbExc = @($fBody.mobileAppAssignments | Where-Object { $_.target.'@odata.type' -like '*exclusion*' })[0]
Assert-True ($fbInc.target.deviceAndAppManagementAssignmentFilterId -eq 'f-1' -and $fbInc.target.deviceAndAppManagementAssignmentFilterType -eq 'include' -and -not $fbExc.target.ContainsKey('deviceAndAppManagementAssignmentFilterId')) "New-AppAssignmentBody: the filter's id and type on the inclusion, none on the exclusion"

# The nightly run's other work
$winPol = ConvertTo-ReleasePolicy ([pscustomobject]@{ ReleaseDays = @(1, 2, 3, 4); SkipLastWeek = $true; AutoWithdrawPercent = 30; DriftFix = $true; GatePath = '\\srv\test\app-data' })
Assert-True ((@($winPol.ReleaseDays) -join ',') -eq '1,2,3,4' -and $winPol.SkipLastWeek -and $winPol.AutoWithdrawPercent -eq 30 -and $winPol.DriftCheck -and $winPol.DriftFix -and $winPol.BackupCatalog -and $winPol.GatePath -eq '\\srv\test\app-data') "ConvertTo-ReleasePolicy: release window, withdraw, drift, backup and the test tenant's folder"
Assert-Equal '' (ConvertTo-ReleasePolicy ([pscustomobject]@{ GatePath = 'relative\folder' })).GatePath "ConvertTo-ReleasePolicy: a relative test-tenant folder is refused"
Assert-True ((Test-ReleaseWindow -Now ([datetime]'2026-11-12 03:00') -Policy $winPol).Open) "Test-ReleaseWindow: a Thursday in the middle of the month is open"
$fri = Test-ReleaseWindow -Now ([datetime]'2026-11-13 03:00') -Policy $winPol
Assert-True (-not $fri.Open -and $fri.Reason -like '*Fridays*') "Test-ReleaseWindow: a Friday is closed, and says so"
Assert-True (-not (Test-ReleaseWindow -Now ([datetime]'2026-11-26 03:00') -Policy $winPol).Open) "Test-ReleaseWindow: a Thursday in the month's last week is closed"
Assert-True ((Test-ReleaseWindow -Now ([datetime]'2026-11-29 03:00') -Policy (ConvertTo-ReleasePolicy $null)).Open) "Test-ReleaseWindow: by default every day is open"
$errRows = @([pscustomobject]@{ State = 'Failed'; ErrorCode = '0x80070643'; Detail = 'Fatal error during installation' }, [pscustomobject]@{ State = 'Failed'; ErrorCode = '0x80070643'; Detail = '' },
    [pscustomobject]@{ State = 'Failed'; ErrorCode = '0x87D1041C'; Detail = 'not detected' }, [pscustomobject]@{ State = 'Installed'; ErrorCode = '0'; Detail = '' })
$es = Get-InstallErrorSummary -Rows $errRows
Assert-True ($es.Failed -eq 3 -and $es.Top[0].code -eq '0x80070643' -and $es.Top[0].devices -eq 2 -and $es.Text -like '2 devices: 0x80070643 (Fatal error during installation)*') "Get-InstallErrorSummary: failed devices by error code, most common first"
Assert-Equal '' (Get-InstallErrorSummary -Rows @($errRows[3])).Text "Get-InstallErrorSummary: nothing failed - no text"
Assert-True ((Test-AutoWithdraw -Counts @{ installed = 2; failed = 2 } -Percent 30) -and -not (Test-AutoWithdraw -Counts @{ installed = 1; failed = 1 } -Percent 30) -and -not (Test-AutoWithdraw -Counts @{ installed = 0; failed = 9 } -Percent 0)) "Test-AutoWithdraw: at the limit with three or more devices tried; never when off"
$nowH = [datetime]'2026-11-14'
Assert-Equal 'warn' (Get-CertificateHealth -NotAfter $nowH.AddDays(12) -Now $nowH).Level "Get-CertificateHealth: 12 days left - a warning"
Assert-Equal 'failed' (Get-CertificateHealth -NotAfter $nowH.AddDays(-1) -Now $nowH).Level "Get-CertificateHealth: expired - a failure"
Assert-Equal 'ok' (Get-CertificateHealth -NotAfter $nowH.AddDays(200) -Now $nowH).Level "Get-CertificateHealth: half a year left - fine"
Assert-Equal 'failed' (Get-CertificateHealth -NotAfter $null -Now $nowH).Level "Get-CertificateHealth: not found - a failure"
$det = @(@{ displayName = 'Notepad++ (64-bit x64)'; version = '8.6'; deviceCount = 7 }, @{ displayName = 'Notepad++'; version = '8.5'; deviceCount = 2 }, @{ displayName = '7-Zip 24.08 (x64)'; version = '24.08'; deviceCount = 40 },
    @{ displayName = 'Microsoft Visual C++ 2015-2022 Redistributable (x64)'; version = '14.40'; deviceCount = 90 }, @{ displayName = 'Rare Tool'; version = '1.0'; deviceCount = 1 })
$sug = @(Get-InventorySuggestions -Detected $det -Apps @([pscustomobject]@{ appName = '7-Zip'; detectedName = '' }))
Assert-True ($sug.Count -eq 1 -and $sug[0].name -eq 'Notepad++' -and $sug[0].devices -eq 9 -and @($sug[0].versions).Count -eq 2) "Get-InventorySuggestions: grouped by name; catalog apps, Windows parts and rare apps left out"
$prodApp = [pscustomobject]@{ appName = 'Chrome'; wingetId = 'Google.Chrome'; metadata = [pscustomobject]@{ appVersion = '130.0' } }
$testApps = @([pscustomobject]@{ appName = 'Google Chrome'; wingetId = 'Google.Chrome'; appId = 'x'; metadata = [pscustomobject]@{ appVersion = '131.0' } })
Assert-Equal '131.0' (Get-GateVersion -App $prodApp -GateApps $testApps).Version "Get-GateVersion: the test tenant's promoted version, matched by Winget ID"
Assert-Equal '' (Get-GateVersion -App $prodApp -GateApps @()).Version "Get-GateVersion: not in the test catalog - nothing to release"
Assert-Equal '1.3' (Get-GonePilotReplacement -PilotVersion '1.2' -Latest '1.3').Version "Get-GonePilotReplacement (2.38.89): winget's newer version replaces a pilot version whose download is gone"
Assert-Equal '' (Get-GonePilotReplacement -PilotVersion '1.2' -Latest '1.2').Version "Get-GonePilotReplacement: nothing newer on winget - the pilot stays"
Assert-Equal '' (Get-GonePilotReplacement -PilotVersion '1.2' -Latest '').Version "Get-GonePilotReplacement: winget gave no version - the pilot stays"
Assert-Equal '' (Get-GonePilotReplacement -PilotVersion '1.2' -Latest '1.3' -Blocked @('1.3')).Version "Get-GonePilotReplacement: a version withdrawn before isn't released by itself"
Assert-Equal '1.3' (Get-GonePilotReplacement -PilotVersion '1.2' -Latest '1.4' -Gate @{ Version = '1.3'; Reason = '' }).Version "Get-GonePilotReplacement: a test tenant's gate decides the version"
Assert-Equal '' (Get-GonePilotReplacement -PilotVersion '1.2' -Latest '1.4' -Gate @{ Version = ''; Reason = 'not deployed in the test tenant yet' }).Version "Get-GonePilotReplacement: a gate with nothing approved - the pilot stays"
$prodApp.metadata.appVersion = '131.0'
Assert-True ((Get-GateVersion -App $prodApp -GateApps $testApps).Reason -like '*nothing newer*') "Get-GateVersion: same version as the test tenant - nothing newer"
$mreps = @(@{ started = '2026-10-01 03:00'; items = @(@{ app = 'A'; outcome = 'released'; text = '2.0 released' }); trend = @{ onCurrentPercent = 80 } },
    @{ started = '2026-10-05 03:00'; items = @(@{ app = 'A'; outcome = 'promoted'; text = '2.0 promoted' }, @{ app = 'B'; outcome = 'current'; text = 'fine' }); trend = @{ onCurrentPercent = 92 } },
    @{ started = '2026-11-01 03:00'; items = @(@{ app = 'C'; outcome = 'released'; text = 'other month' }) })
$md = Get-MonthlyReportData -Reports $mreps -Month '2026-10'
Assert-True ($md.runs -eq 2 -and $md.released -eq 1 -and $md.promoted -eq 1 -and $md.startPercent -eq 80 -and $md.endPercent -eq 92 -and @($md.events).Count -eq 2) "Get-MonthlyReportData: the month's runs, what happened, and the trend from start to end"

# Adding apps: winget details, installers, script apps
$show = "Found 7-Zip [7zip.7zip]`r`nVersion: 24.08`r`nPublisher: Igor Pavlov`r`nPublisher Url: https://www.7-zip.org/`r`nDescription:`r`n  Free and open source file archiver`r`n  with a high compression ratio.`r`nHomepage: https://www.7-zip.org/`r`nLicense: LGPL-2.1-or-later`r`nPrivacy Url: https://www.7-zip.org/privacy`r`nTags:`r`n  7zip`r`n  archiver`r`nInstaller:`r`n  Installer Type: exe`r`n  Installer Url: https://example.test/7z.exe"
$sd = ConvertFrom-WingetShowOutput $show
Assert-True ($sd.Id -eq '7zip.7zip' -and $sd.Name -eq '7-Zip' -and $sd.Version -eq '24.08' -and $sd.Publisher -eq 'Igor Pavlov' -and $sd.Description -eq 'Free and open source file archiver with a high compression ratio.' -and $sd.Homepage -eq 'https://www.7-zip.org/' -and $sd.PrivacyUrl -like '*privacy' -and (@($sd.Tags) -join ',') -eq '7zip,archiver') "ConvertFrom-WingetShowOutput: name, ID, publisher, a description over two lines, URLs and tags - not the installer's keys"
$fillMeta = [pscustomobject]@{ description = '7-Zip'; publisher = ''; informationUrl = 'https://mine.example'; privacyUrl = ''; developer = ''; owner = ''; appVersion = '26.05' }
$fill = Get-AppDetailsFill -Metadata $fillMeta -Details $sd -AppName '7-Zip' -DefaultOwner 'IT Workplace'
Assert-True ($fill.publisher -eq 'Igor Pavlov' -and $fill.description -like 'Free and open source*' -and -not $fill.Contains('informationUrl') -and $fill.privacyUrl -like '*privacy' -and $fill.developer -eq 'Igor Pavlov' -and $fill.owner -eq 'IT Workplace' -and -not $fill.Contains('appVersion')) "Get-AppDetailsFill: only empty fields (a description that's just the name counts as empty), never the version, the owner from the setting"
$supOnly = ConvertFrom-WingetShowOutput "Found Claude Code [Anthropic.ClaudeCode]`nVersion: 2.0.1`nPublisher: Anthropic PBC`nPublisher Support Url: https://support.anthropic.com/`nDescription: Agentic coding tool"
$supFill = Get-AppDetailsFill -Metadata ([pscustomobject]@{ publisher = ''; description = 'Claude Code'; informationUrl = '' }) -Details $supOnly -AppName 'Claude Code' -DefaultOwner ''
Assert-True ($supOnly.SupportUrl -eq 'https://support.anthropic.com/' -and $supFill.informationUrl -eq 'https://support.anthropic.com/' -and $supFill.publisher -eq 'Anthropic PBC' -and $supFill.description -eq 'Agentic coding tool') "Get-AppDetailsFill: no homepage or publisher site - the publisher's support page is the information link"
$deSup = ConvertFrom-WingetShowOutput "Gefunden X [V.X]`nHerausgeber-Support-URL: https://help.example.com/"
Assert-Equal 'https://help.example.com/' $deSup.SupportUrl "ConvertFrom-WingetShowOutput: the support link in German too"

Assert-Equal 0 (Get-AppDetailsFill -Metadata ([pscustomobject]@{ description = 'Mine'; publisher = 'P'; informationUrl = 'https://x.example'; privacyUrl = 'https://y.example'; developer = 'D'; owner = 'O' }) -Details $sd -AppName 'X' -DefaultOwner 'IT').Count "Get-AppDetailsFill: nothing typed by hand is overwritten"
Assert-True (-not (Get-AppDetailsFill -Metadata $fillMeta -Details @{ Homepage = 'javascript:alert(1)'; PrivacyUrl = 'http://ok.example/p' } -AppName '7-Zip').Contains('informationUrl')) "Get-AppDetailsFill: only http(s) links"
Assert-Equal 'inno' (Get-InstallerKind 'xx Inno Setup Setup Data (6.2.0) xx') "Get-InstallerKind: Inno Setup"
Assert-Equal 'nsis' (Get-InstallerKind 'Nullsoft Install System v3.09') "Get-InstallerKind: NSIS"
Assert-Equal '' (Get-InstallerKind 'just a program') "Get-InstallerKind: unknown"
$msiP = Get-InstallerProposal @{ Kind = 'msi'; FileName = 'Agent.msi'; ProductName = 'Contoso Agent'; Manufacturer = 'Contoso'; ProductVersion = '3.2.1'; ProductCode = '{1c2d3e4f-1111-2222-3333-444455556666}' }
Assert-True ($msiP.Name -eq 'Contoso Agent' -and $msiP.InstallCommand -eq 'msiexec /i "Agent.msi" /qn /norestart' -and $msiP.UninstallCommand -eq 'msiexec /x {1C2D3E4F-1111-2222-3333-444455556666} /qn /norestart' -and $msiP.Detection.Type -eq 'Msi' -and $msiP.Detection.Msi_VersionOperator -eq 'greaterThanOrEqual' -and $msiP.ManagedOk -and -not (Test-VersionDetectionRule ([pscustomobject]$msiP.Detection))) "Get-InstallerProposal: an MSI - msiexec, its product code, by version (managed updates possible)"
$exeP = Get-InstallerProposal @{ Kind = 'exe'; FileName = 'tool-setup.exe'; ProductName = 'Tool'; Manufacturer = 'Vendor'; ProductVersion = '2.1.0.5'; ExeKind = 'inno' }
Assert-True ($exeP.InstallCommand -eq '"tool-setup.exe" /VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP-' -and $exeP.UninstallCommand -like '*-File .\Uninstall.ps1' -and $exeP.NeedsUninstallScript -and $exeP.Detection.Type -eq 'Script' -and -not $exeP.ManagedOk) "Get-InstallerProposal: an Inno Setup EXE - its silent switch, an uninstall script, detection by what Windows lists"
$unkP = Get-InstallerProposal @{ Kind = 'exe'; FileName = 'Contoso_Viewer_v4.2_x64.exe'; ProductName = ''; ProductVersion = '' ; ExeKind = '' }
Assert-True ($unkP.Name -eq 'Contoso Viewer' -and $unkP.InstallCommand -eq '"Contoso_Viewer_v4.2_x64.exe"' -and @($unkP.Notes | Where-Object { $_ -like '*silent switch*' }).Count -eq 1) "Get-InstallerProposal: an unknown EXE - a name from the file, and a note to add the silent switch"
$parseErr = { param($t) $e = $null; [void][System.Management.Automation.Language.Parser]::ParseInput($t, [ref]$null, [ref]$e); @($e).Count }
Assert-Equal 0 (& $parseErr (New-InstalledAppDetectionScript -DisplayName "O'Brien Tool" -Version '2.1')) "New-InstalledAppDetectionScript: valid PowerShell, even with a quote in the name"
Assert-Equal 0 (& $parseErr (New-InstalledAppUninstallScript -DisplayName "O'Brien Tool" -ExeKind 'nsis')) "New-InstalledAppUninstallScript: valid PowerShell"
$tpl = @(Get-ScriptAppTemplates -Name "Contoso's printers" -Version '1.0')
Assert-True ($tpl.Count -eq 4 -and @($tpl | Where-Object { (& $parseErr $_.install) -or (& $parseErr $_.uninstall) -or $_.install -notmatch 'IntuneAppCatalog\\Apps' }).Count -eq 0) "Get-ScriptAppTemplates: four templates, each valid PowerShell and writing the version marker"
$mk = Get-ScriptAppMarkerRule -Name 'Contoso printers' -Version '1.0'
Assert-True ($mk.Type -eq 'Registry' -and $mk.Reg_DetectionValue -eq '1.0' -and -not (Test-VersionDetectionRule ([pscustomobject]$mk))) "Get-ScriptAppMarkerRule: a registry rule by version - managed updates can follow it"

# Conveniences: profiles, detection from an installed app, winget export lists
$profs = @(ConvertTo-AssignmentProfiles @(@{ Name = ' Standard '; Required = @('SG-A', ' SG-A ', ''); Available = @('SG-B') }, @{ Name = 'Empty'; Required = @() }, @{ Name = ''; Required = @('SG-C') }))
Assert-True ($profs.Count -eq 1 -and $profs[0].Name -eq 'Standard' -and @($profs[0].Required).Count -eq 1 -and (@($profs[0].Available) -join ',') -eq 'SG-B') "ConvertTo-AssignmentProfiles: named, with groups, each group once"
$dMsi = ConvertTo-DetectionFromInstalled @{ Key = '{1c2d3e4f-1111-2222-3333-444455556666}'; WindowsInstaller = 1; DisplayVersion = '3.2.1'; Hive = 'HKLM' }
Assert-True ($dMsi.Rule.Type -eq 'Msi' -and $dMsi.Rule.Msi_ProductCode -eq '{1C2D3E4F-1111-2222-3333-444455556666}' -and $dMsi.Rule.Msi_Version -eq '3.2.1') "ConvertTo-DetectionFromInstalled: an MSI by its product code and version"
$dFile = ConvertTo-DetectionFromInstalled @{ Key = '7-Zip'; DisplayVersion = '24.08'; Hive = 'HKLM'; MainExe = @{ Path = 'C:\Program Files\7-Zip\7zFM.exe'; Version = '24.08' } }
Assert-True ($dFile.Rule.Type -eq 'File' -and $dFile.Rule.File_Path -eq '%ProgramFiles%\7-Zip' -and $dFile.Rule.File_Name -eq '7zFM.exe' -and $dFile.Rule.File_DetectionType -eq 'version') "ConvertTo-DetectionFromInstalled: an EXE app by its program's file version, the folder as %ProgramFiles%"
$dReg = ConvertTo-DetectionFromInstalled @{ Key = 'Tool'; DisplayVersion = '1.0'; Hive = 'HKLM-WOW' }
Assert-True ($dReg.Rule.Type -eq 'Registry' -and $dReg.Rule.Reg_Check32Bit -and $dReg.Rule.Reg_ValueName -eq 'DisplayVersion' -and $dReg.Rule.Reg_DetectionType -eq 'version') "ConvertTo-DetectionFromInstalled: otherwise its Uninstall key's DisplayVersion (32-bit view)"
$exp = ConvertFrom-WingetExportJson '{"Sources":[{"Packages":[{"PackageIdentifier":"7zip.7zip"},{"PackageIdentifier":"Mozilla.Firefox"},{"PackageIdentifier":"7zip.7zip"},{"PackageIdentifier":"bad id;"}]}]}'
Assert-True (-not $exp.Error -and (@($exp.Ids) -join ',') -eq '7zip.7zip,Mozilla.Firefox') "ConvertFrom-WingetExportJson: each package once, bad IDs dropped"
Assert-True ([bool](ConvertFrom-WingetExportJson 'not json').Error) "ConvertFrom-WingetExportJson: not JSON is refused"

# Scripts built from an installer's name can't be broken out of (security review 2.12.0)
$evil = "Bob" + [char]0x2019 + "s Tool" + [char]13 + [char]10 + "Write-Output pwned; " + [char]0x2018
$lit = ConvertTo-PsLiteral $evil
$e1 = $null; [void][System.Management.Automation.Language.Parser]::ParseInput("`$x = $lit", [ref]$null, [ref]$e1)
Assert-True (@($e1).Count -eq 0 -and (Invoke-Expression $lit) -eq ("Bob" + [char]0x2019 + "s ToolWrite-Output pwned; " + [char]0x2018)) "ConvertTo-PsLiteral: typographic quotes stay text, line breaks go - the string can't be ended"
$e2 = $null; [void][System.Management.Automation.Language.Parser]::ParseInput((New-InstalledAppDetectionScript -DisplayName $evil -Version '1.0'), [ref]$null, [ref]$e2)
$e3 = $null; $un = New-InstalledAppUninstallScript -DisplayName $evil -ExeKind 'nsis'; [void][System.Management.Automation.Language.Parser]::ParseInput($un, [ref]$null, [ref]$e3)
Assert-True (@($e2).Count -eq 0 -and @($e3).Count -eq 0 -and $un -notmatch "(?m)^Write-Output pwned") "New-InstalledApp*Script: a hostile product name gives valid scripts with nothing of it run"
$tplEvil = @(Get-ScriptAppTemplates -Name $evil -Version "1.0'; Write-Output x; '")
Assert-Equal 0 @($tplEvil | Where-Object { $e = $null; [void][System.Management.Automation.Language.Parser]::ParseInput($_.install + "`n" + $_.uninstall, [ref]$null, [ref]$e); @($e).Count }).Count "Get-ScriptAppTemplates: a hostile name or version still gives valid scripts"
$pat = Get-InstalledNamePattern 'Microsoft Teams'
Assert-True ('Microsoft Teams' -match $pat -and 'Microsoft Teams 24.1 (x64)' -match $pat -and 'Microsoft Teams Meeting Add-in' -notmatch $pat -and 'Microsoft Teams classic' -notmatch $pat) "Get-InstalledNamePattern: the product, with a version or (x64) - not a sibling product"
# Microsoft 365 Apps (2.38.21): the settings kept, and Intune's body made from them.
$offD = ConvertTo-OfficeSettings @{ channel = 'nonsense'; architecture = 'x86'; locales = @('de-CH', 'bad locale', 'fr-fr'); excluded = @('TEAMS', 'unknown', 'groove'); sharedActivation = $true }
Assert-True ($offD.channel -eq 'monthlyEnterprise' -and $offD.architecture -eq 'x86' -and (@($offD.locales) -join ',') -eq 'de-ch,fr-fr' -and (@($offD.excluded) -join ',') -eq 'teams,groove' -and $offD.sharedActivation -and $offD.removeOlder) "ConvertTo-OfficeSettings: only known values; an unknown channel falls back to the default"
$offB = ConvertTo-OfficeSuiteBody -Name 'Microsoft 365 Apps' -Description '' -Settings @{ channel = 'current'; excluded = @('teams') }
Assert-True ($offB.'@odata.type' -eq '#microsoft.graph.officeSuiteApp' -and $offB.updateChannel -eq 'current' -and $offB.excludedApps.teams -eq $true -and $offB.excludedApps.word -eq $false -and $offB.autoAcceptEula -and (@($offB.productIds) -join '') -eq 'o365ProPlusRetail' -and $offB.officePlatformArchitecture -eq 'x64' -and $offB.officeSuiteAppDefaultFileFormat -eq 'officeOpenXMLFormat') "ConvertTo-OfficeSuiteBody: Intune's officeSuiteApp with every app in excludedApps"
# 2.38.23: an empty list of apps left out stays empty (it came back as the defaults); three-part languages; no channel.
$offE = ConvertTo-OfficeSettings ('{"channel":"current","excluded":[],"locales":["sr-latn-rs"]}' | ConvertFrom-Json)
$offH = ConvertTo-OfficeSettings @{ excluded = @() }
Assert-True (@($offE.excluded).Count -eq 0 -and @($offH.excluded).Count -eq 0 -and $offH.channel -eq 'monthlyEnterprise' -and (@($offE.locales) -join '') -eq 'sr-latn-rs' -and (ConvertTo-OfficeSuiteBody -Settings $offE).excludedApps.lync -eq $false) "ConvertTo-OfficeSettings: no apps left out is kept, a missing channel is the default, sr-latn-rs is a language"
$offG = ConvertFrom-OfficeSuiteApp ([pscustomobject]@{ updateChannel = 'deferred'; officePlatformArchitecture = 'x86'; localesToInstall = @('fr-fr'); useSharedComputerActivation = $true; shouldUninstallOlderVersionsOfOffice = $false; excludedApps = [pscustomobject]@{ teams = $true; word = $false; visio = $true } })
Assert-True ($offG.channel -eq 'deferred' -and $offG.architecture -eq 'x86' -and (@($offG.excluded) -join ',') -eq 'teams' -and @($offG.products).Count -eq 0 -and $offG.sharedActivation -and -not $offG.removeOlder) "ConvertFrom-OfficeSuiteApp: Intune's Microsoft 365 Apps read back as the catalog's settings"
# 2.38.81: Visio and Project are products of their own - sent as productIds (Visio no longer left out then), read back,
# named in the summary and the difference; an unknown product is dropped.
$opB = ConvertTo-OfficeSuiteBody -Settings @{ products = @('Project', 'visio', 'access') }
$opD = ConvertTo-OfficeSuiteBody -Settings (Get-OfficeDefaultSettings)
$opG = ConvertFrom-OfficeSuiteApp ([pscustomobject]@{ updateChannel = 'current'; productIds = @('o365ProPlusRetail', 'projectProRetail'); excludedApps = [pscustomobject]@{ visio = $true } })
Assert-True ((@($opB.productIds) -join ',') -eq 'o365ProPlusRetail,visioProRetail,projectProRetail' -and $opB.excludedApps.visio -eq $false -and
    (@($opD.productIds) -join ',') -eq 'o365ProPlusRetail' -and $opD.excludedApps.visio -eq $true -and (@($opG.products) -join ',') -eq 'project' -and
    (Get-OfficeSettingsSummary @{ products = @('visio') }) -like '*; with Visio' -and (Get-OfficeSettingsDiff @{ products = @('project') } @{ products = @() }).Local -eq 'with Project') "Microsoft 365 Apps (2.38.81): Visio and Project as products of their own - sent, read back, summed up" (@($opB.productIds) -join ',')
$odL = Get-OfficeDefaultSettings; $odR = Get-OfficeDefaultSettings; $odL.excluded = @($odL.excluded | Where-Object { $_ -ne 'bing' })
$odD = Get-OfficeSettingsDiff $odL $odR
Assert-True ($odD -and $odD.Local -eq 'installs Bing (search in the browser)' -and $odD.Remote -eq 'leaves out Bing (search in the browser)') "Get-OfficeSettingsDiff (2.38.54): only the app that differs, not both whole summaries"
$odR.channel = 'current'
Assert-True ((Get-OfficeSettingsDiff $odL $odR).Remote -eq 'Current Channel; leaves out Bing (search in the browser)' -and $null -eq (Get-OfficeSettingsDiff (Get-OfficeDefaultSettings) (Get-OfficeDefaultSettings))) "Get-OfficeSettingsDiff: the channel too; nothing when they match"
Assert-True ((Get-OfficeSettingsSummary (Get-OfficeDefaultSettings)) -like "Monthly Enterprise Channel, 64-bit, Windows' language; without *Skype for Business*") "Get-OfficeSettingsSummary: the defaults in one line"
$patV = Get-InstalledNamePattern 'apm system2'
Assert-True ('apm system2 Version 2.1' -match $patV -and 'apm system2 v2.1' -match $patV -and 'apm system2 Viewer' -notmatch $patV) "Get-InstalledNamePattern (2.38.18): 'Version 2.1' after the name counts as its version"
Assert-True ('Tool [beta]' -match (Get-InstalledNamePattern 'Tool [beta]')) "Get-InstalledNamePattern: brackets in a name are matched as text"

# Microsoft Store apps, the permissions report, PSADT
Assert-True ((Test-StoreProductId '9NBLGGH4NNS1') -and (Test-StoreProductId 'XP89DCGQ3K6VLD') -and -not (Test-StoreProductId '7zip.7zip') -and -not (Test-StoreProductId '9nblggh4nns1')) "Test-StoreProductId: 9N... and XP... product IDs, not winget IDs"
$permA = @(Get-PermissionReport -Granted @('DeviceManagementApps.ReadWrite.All', 'Group.Read.All', 'Directory.ReadWrite.All', 'Mail.Send') -Usage @{ Scripts = $false; Inventory = $true; Mail = $false; GroupsPage = $true })
$st = @{}; foreach ($r in $permA) { $st[$r.name] = $r.status }
Assert-True ($st['DeviceManagementApps.ReadWrite.All'] -eq 'ok' -and $st['Group.ReadWrite.All'] -eq 'partly' -and $st['DeviceManagementManagedDevices.Read.All'] -eq 'missing' -and $st['Mail.Send'] -eq 'unused' -and $st['Directory.ReadWrite.All'] -eq 'unused' -and $st['DeviceManagementScripts.ReadWrite.All'] -eq 'notset') "Get-PermissionReport: what's there, partly there, missing, not needed and optional - by the features in use"
$permD = @(Get-PermissionReport -Granted @('DeviceManagementApps.ReadWrite.All', 'Group.ReadWrite.All', 'DeviceManagementScripts.ReadWrite.All', 'Directory.Read.All') -Usage @{ Scripts = $false; Devices = $true })
$stD = @{}; foreach ($r in $permD) { $stD[$r.name] = $r.status }
Assert-True ($stD['DeviceManagementScripts.ReadWrite.All'] -eq 'optional' -and $stD['Device.Read.All'] -eq 'ok' -and -not $stD.ContainsKey('Directory.Read.All')) "Get-PermissionReport (2.38.13): scripts kept for the Scripts page; Directory.Read.All stands in for Device.Read.All" (($permD | ForEach-Object { "$($_.name)=$($_.status)" }) -join ', ')
$permS = @(Get-PermissionReport -Granted @('DeviceManagementApps.ReadWrite.All', 'Group.ReadWrite.All') -Usage @{ SyncDevices = $false }); $permS2 = @(Get-PermissionReport -Granted @('DeviceManagementApps.ReadWrite.All', 'Group.ReadWrite.All', 'DeviceManagementManagedDevices.PrivilegedOperations.All') -Usage @{ SyncDevices = $false })
$s1 = $permS | Where-Object { $_.name -eq 'DeviceManagementManagedDevices.PrivilegedOperations.All' }; $s2 = $permS2 | Where-Object { $_.name -eq 'DeviceManagementManagedDevices.PrivilegedOperations.All' }
Assert-True ($s1.status -eq 'notset' -and $s1.why -like '*Sync buttons*' -and $s2.status -eq 'optional' -and $s2.why -like '*Sync buttons*') "Get-PermissionReport (2.70.0): the sync permission - needed for the Sync buttons when not there, kept (not 'remove it') when there"
$permL = @(Get-PermissionReport -Granted @('DeviceManagementApps.ReadWrite.All', 'Group.ReadWrite.All', 'DeviceManagementManagedDevices.ReadWrite.All') -Usage @{}); $permL2 = @(Get-PermissionReport -Granted @('DeviceManagementApps.ReadWrite.All', 'Group.ReadWrite.All', 'DeviceManagementManagedDevices.ReadWrite.All') -Usage @{ Inventory = $true })
$l1 = $permL | Where-Object { $_.name -eq 'DeviceManagementManagedDevices.ReadWrite.All' }; $l2r = $permL2 | Where-Object { $_.name -eq 'DeviceManagementManagedDevices.Read.All' }
Assert-True ($l1.status -eq 'unused' -and $l2r.status -eq 'ok' -and -not @($permL2 | Where-Object { $_.status -eq 'unused' }).Count) "Get-PermissionReport (2.80.6): ManagedDevices.ReadWrite.All - not used (Collect logs is gone) unless it stands in for the inventory's Read.All" (($permL2 | ForEach-Object { "$($_.name)=$($_.status)" }) -join ', ')
# 2.80.8: Home's failed installs - a PC failing in two apps is one item; the rest name the device and the error.
$hfItems = @(ConvertTo-HomeFailureItems -FailApps @([pscustomobject]@{ name = 'App A'; failed = 1 }, [pscustomobject]@{ name = 'App B'; failed = 2 }, [pscustomobject]@{ name = 'App C'; failed = 3 }) -Fails @(
        [pscustomobject]@{ app = 'App A'; device = 'PC-1'; id = 'd1'; error = '0x87D1041C (-2016345060)'; meaning = 'Not detected after install.' },
        [pscustomobject]@{ app = 'App B'; device = 'PC-1'; id = 'd1'; error = '0x80070001 (-2147024895)'; meaning = 'The installer returned 1.' },
        [pscustomobject]@{ app = 'App B'; device = 'PC-2'; id = 'd2'; error = '0x0000426E (17006)'; meaning = 'Office was open.' }) -ReadOk @{ 'App A' = $true; 'App B' = $true })
$hfT = @($hfItems | ForEach-Object { "$($_.title) | $($_.text) | $(@($_.acts | ForEach-Object { $_.do }) -join ',')" })
Assert-Equal ($hfT -join ' // ') ('PC-1: 2 failed installs | App A (0x87D1041C Not detected after install.); App B (0x80070001 The installer returned 1.) | device,syncdevice,summary // App B: 1 failed install | PC-2 - 0x0000426E Office was open. | faildevices,syncdevice // App C: 3 failed installs | Intune reports the install failed on 3 devices - its page says which and why. | faildevices') "ConvertTo-HomeFailureItems (2.80.8): a PC failing in two apps is one item; one device names it and its error; not read stays as before"
# 2.80.8: an MSIX package (ImageGlass 10) - detected by its package family, with the version; the script still parses.
$mxDf = Get-WingetDetectFile 'DuongDieuPhap.ImageGlass'
$mxDet = Get-ManagedWingetDetection -WingetId 'DuongDieuPhap.ImageGlass' -Version '10.0.906.0' -NamePattern '^ImageGlass$' -DetectFile $mxDf -CompareV4
$mxErr = $null; [void][System.Management.Automation.Language.Parser]::ParseInput($mxDet, [ref]$null, [ref]$mxErr)
Assert-True ($mxDf -eq 'msix:DuongDieuPhap.ImageGlass_dhvarhd5k2r8t' -and $mxDet -match 'Get-AppxPackage -AllUsers -Name \$PkgName' -and $mxDet -match 'Get-AppxProvisionedPackage -Online' -and -not @($mxErr).Count -and (Get-WingetDetectFile 'Vendor.Other') -eq '') "Get-WingetDetectFile / detection (2.80.8): ImageGlass by its MSIX package family, version compared; others unchanged"
# 2.80.14: MSIX from winget's manifest for any app - its package family; another installer type none; the family wins in detection.
$mxM = [ordered]@{ InstallerType = 'msix'; PackageFamilyName = 'Vendor.Tool_abcdefghjkmnp'; Installers = @([ordered]@{ Architecture = 'x64'; InstallerUrl = 'https://x/y.msix' }) }
$exeM = [ordered]@{ InstallerType = 'exe'; Installers = @([ordered]@{ Architecture = 'x64' }) }
$mxI = [ordered]@{ Installers = @([ordered]@{ Architecture = 'arm64'; InstallerType = 'exe' }, [ordered]@{ Architecture = 'x64'; InstallerType = 'appx'; PackageFamilyName = 'Other.App_abcdefghjkmnp' }) }
Assert-True ((Get-WingetMsixFamily $mxM) -eq 'Vendor.Tool_abcdefghjkmnp' -and (Get-WingetMsixFamily $exeM) -eq '' -and (Get-WingetMsixFamily $mxI) -eq 'Other.App_abcdefghjkmnp' -and (Get-WingetDetectFile 'Vendor.Tool' 'Vendor.Tool_abcdefghjkmnp') -eq 'msix:Vendor.Tool_abcdefghjkmnp' -and (Get-WingetDetectFile 'Vendor.Tool' 'bad family') -eq '') "Get-WingetMsixFamily (2.80.14): an MSIX/APPX installer's package family (x64 first), none for another type; detection by it"
# 2.80.17: winget ignores the manifest's scope for MSIX/APPX, portable, font (a .zip by what is inside) - no 0x8A150010 for them.
$sfMsix = Select-WingetManifestInstaller -Manifest ([ordered]@{ InstallerType = 'msix'; Installers = @([ordered]@{ Architecture = 'x64' }) }) -Architecture 'x64'
Assert-True ((Test-WingetScopeFree $sfMsix) -and (Test-WingetScopeFree @{ InstallerType = 'appx' }) -and (Test-WingetScopeFree @{ InstallerType = 'zip'; NestedInstallerType = 'portable' }) -and -not (Test-WingetScopeFree @{ InstallerType = 'zip'; NestedInstallerType = 'exe' }) -and -not (Test-WingetScopeFree @{ InstallerType = 'msi' }) -and -not (Test-WingetScopeFree @{ InstallerType = 'exe'; Scope = 'user' }) -and -not (Test-WingetScopeFree $null)) "Test-WingetScopeFree (2.80.17): MSIX/APPX, portable, font install for the device whatever the manifest's scope; exe, msi, a .zip with an exe don't"
$peB = [byte[]]::new(256); [Array]::Copy([byte[]](0xBD, 0x04, 0xEF, 0xFE, 0, 0, 1, 0, 4, 0, 10, 0, 7, 0, 3, 0), 0, $peB, 96, 16)
Assert-True ((Get-PeFileVersion $peB) -eq '10.4.3.7' -and (Get-PeFileVersion ([byte[]]::new(256))) -eq '' -and (Get-PeFileVersion $null) -eq '') "Get-PeFileVersion (2.80.14): an .exe's file version from VS_FIXEDFILEINFO, '' without one"
# 2.80.15: devices reporting "not detected" (0x87D1041C) that list the app anyway - the detection is what is wrong.
$dmRow = { param($dev, $name, $ver, $err = '0x87D1041C') [pscustomobject]@{ device = $dev; error = $err; apps = @([pscustomobject]@{ displayName = $name; version = $ver }, [pscustomobject]@{ displayName = 'Other Tool'; version = '1.0' }) } }
$dmRule = Get-DetectionMismatchHint -AppName 'ZZ Viewer' -NameOnDevices '' -Wanted '10.0' -Devices @((& $dmRow 'PC1' 'ZZ Viewer' '10.0'), (& $dmRow 'PC2' 'ZZ Viewer (x64)' '10.0'))
$dmVer = Get-DetectionMismatchHint -AppName 'ZZ Viewer' -NameOnDevices '' -Wanted '10.0' -Devices @((& $dmRow 'PC1' 'ZZ Viewer' '9.1'), (& $dmRow 'PC2' 'ZZ Viewer' '9.1'))
$dmName = Get-DetectionMismatchHint -AppName 'ZZ Viewer' -NameOnDevices '' -Wanted '10.0' -Devices @((& $dmRow 'PC1' 'ZZ Viewer Pro 10.0' '10.0'), (& $dmRow 'PC2' 'ZZ Viewer Pro 10.0' '10.0'))
$dmOne = Get-DetectionMismatchHint -AppName 'ZZ Viewer' -NameOnDevices '' -Wanted '10.0' -Devices @((& $dmRow 'PC1' 'ZZ Viewer' '10.0'), (& $dmRow 'PC2' 'ZZ Viewer' '10.0' '0x80070001'))
Assert-True ($dmRule.Kind -eq 'rule' -and $dmRule.Devices -eq 2 -and $dmVer.Kind -eq 'version' -and $dmName.Kind -eq 'name' -and $dmName.Name -eq 'ZZ Viewer Pro' -and $null -eq $dmOne) "Get-DetectionMismatchHint (2.80.15): installed per inventory but not detected - the rule, an older version, or another name on devices; not for one device or other errors"
# Sweep 2.80.15: another product starting like it isn't its name ("Mozilla Maintenance Service", "Microsoft Edge", "Zoom
# Outlook Plugin"), nor another catalog app's; the manifest's name is; the name its detection in Intune looks for counts.
$dmFp = @(@('Mozilla Firefox', 'Mozilla Maintenance Service'), @('Microsoft Power BI Desktop', 'Microsoft Edge'), @('Zoom', 'Zoom Outlook Plugin')) | ForEach-Object { Get-DetectionMismatchHint -AppName $_[0] -Wanted '1.0' -Devices @((& $dmRow 'PC1' $_[1] '1.0'), (& $dmRow 'PC2' $_[1] '1.0')) }
$dmOther = Get-DetectionMismatchHint -AppName 'ZZ Viewer' -Wanted '10.0' -OtherNames @('ZZ Viewer Pro') -Devices @((& $dmRow 'PC1' 'ZZ Viewer Pro' '10.0'), (& $dmRow 'PC2' 'ZZ Viewer Pro' '10.0'))
$dmMan = Get-DetectionMismatchHint -AppName 'Zoom' -Wanted '6.0' -ManifestNames @('Zoom Workplace') -Devices @((& $dmRow 'PC1' 'Zoom Workplace (64-bit)' '6.0'), (& $dmRow 'PC2' 'Zoom Workplace (64-bit)' '6.0'))
$dmPat = Get-DetectionMismatchHint -AppName 'ZZ Viewer' -NameOnDevices 'ZZ Viewer Pro' -Pattern (Get-InstalledNamePattern 'ZZ Viewer') -Wanted '10.0' -Devices @((& $dmRow 'PC1' 'ZZ Viewer Pro' '10.0'), (& $dmRow 'PC2' 'ZZ Viewer Pro' '10.0'))
$dsc = "`$AppToDetect = 'A.B'`n`$Wanted = '1.0'`n`$NamePattern = '^Old$'`nrest"
$dsc2 = Set-DetectionNamePattern $dsc "^It's new$"
Assert-True (-not @($dmFp | Where-Object { $_ }).Count -and $null -eq $dmOther -and $dmMan.Kind -eq 'name' -and $dmMan.Name -eq 'Zoom Workplace' -and $dmPat.Kind -eq 'name' -and (Get-DetectionNamePattern $dsc2) -eq "^It's new$" -and $dsc2.EndsWith("`nrest") -and (Set-DetectionNamePattern 'no line' 'x') -eq 'no line') "Get-DetectionMismatchHint (sweep 2.80.15): no other product starting like it, nor another catalog app's; the manifest's name; the pattern in Intune counts - Set/Get-DetectionNamePattern"
$permD2 = @(Get-PermissionReport -Granted @('DeviceManagementApps.ReadWrite.All', 'Group.ReadWrite.All') -Usage @{ Devices = $true })
Assert-True (@($permD2 | Where-Object { $_.name -eq 'Device.Read.All' -and $_.status -eq 'missing' }).Count -eq 1) "Get-PermissionReport (2.38.13): Device.Read.All is needed once apps are assigned to groups"
$permRW = @(Get-PermissionReport -Granted @('DeviceManagementApps.ReadWrite.All', 'Group.ReadWrite.All', 'DeviceManagementManagedDevices.ReadWrite.All') -Usage @{ Inventory = $true })
Assert-True (@($permRW | Where-Object { $_.name -eq 'DeviceManagementManagedDevices.Read.All' -and $_.status -eq 'ok' }).Count -eq 1 -and @($permRW | Where-Object { $_.name -eq 'DeviceManagementManagedDevices.ReadWrite.All' -and $_.status -eq 'unused' }).Count -eq 0) "Get-PermissionReport: ReadWrite covers its Read.All (not missing, not unused)"
$permN = @(Get-PermissionReport -Granted @('DeviceManagementApps.ReadWrite.All', 'Group.ReadWrite.All', 'DeviceManagementManagedDevices.Read.All', 'DeviceManagementConfiguration.Read.All', 'Device.Read.All', 'User.Read.All', 'Mail.Send') -Usage @{})
$stN = @{}; foreach ($x in $permN) { $stN[$x.name] = $x.status }
Assert-True ($stN['DeviceManagementManagedDevices.Read.All'] -eq 'optional' -and $stN['DeviceManagementConfiguration.Read.All'] -eq 'optional' -and $stN['Device.Read.All'] -eq 'optional' -and $stN['User.Read.All'] -eq 'optional' -and $stN['Mail.Send'] -eq 'unused') "Get-PermissionReport (2.38.14): the narrow read permissions Add required permissions grants are 'optional', not 'remove' - Mail.Send still is" (($permN | ForEach-Object { "$($_.name)=$($_.status)" }) -join ', ')
# 2.38.45: one not there and not needed is "notset" - not "optional" like one that is there.
$stE = @{}; foreach ($x in @(Get-PermissionReport -Granted @('DeviceManagementApps.ReadWrite.All', 'Group.ReadWrite.All', 'DeviceManagementScripts.ReadWrite.All') -Usage @{})) { $stE[$x.name] = $x.status }
Assert-True ($stE['DeviceManagementScripts.ReadWrite.All'] -eq 'optional' -and $stE['Mail.Send'] -eq 'notset' -and $stE['DeviceManagementConfiguration.Read.All'] -eq 'notset') "Get-PermissionReport (2.38.45): granted and optional apart from not granted and not needed yet"
$permU = @(Get-PermissionReport -Granted @('DeviceManagementApps.ReadWrite.All', 'Group.ReadWrite.All', 'Directory.Read.All') -Usage @{ GroupsPage = $true })
$stU = @{}; foreach ($x in $permU) { $stU[$x.name] = $x.status }
Assert-True ($stU['User.Read.All'] -eq 'ok' -and -not $stU.ContainsKey('Directory.Read.All')) "Get-PermissionReport (2.38.14): Directory.Read.All stands in for User.Read.All too (the Groups page)" (($permU | ForEach-Object { "$($_.name)=$($_.status)" }) -join ', ')
Assert-True (@($permA | Where-Object { $_.name -eq 'Directory.ReadWrite.All' })[0].why -like '*broad*') "Get-PermissionReport: a broad permission the app never needs is called out"
$psadtIn = "`$adtSession = @{`r`n    AppVendor = ''`r`n    AppName = ''`r`n    AppVersion = ''`r`n}`r`n    ## <Perform Post-Installation tasks here>`r`n`r`n    ## <Perform Post-Uninstallation tasks here>`r`n"
$psadt = Set-PsadtTemplateValues -Text $psadtIn -Name ("Bob" + [char]0x2019 + "s CAD") -Vendor 'Contoso' -Version '2025.1'
$pe = $null; [void][System.Management.Automation.Language.Parser]::ParseInput($psadt.Text, [ref]$null, [ref]$pe)
Assert-True (@($psadt.Missing).Count -eq 0 -and $psadt.Text -match "AppVendor = 'Contoso'" -and $psadt.Text -match "AppVersion = '2025\.1'" -and $psadt.Text -match 'Set-ItemProperty -LiteralPath' -and $psadt.Text -match 'Remove-Item -LiteralPath' -and @($pe).Count -eq 0) "Set-PsadtTemplateValues: vendor, name and version filled in, the marker after install and uninstall - still valid PowerShell"
Assert-True (@((Set-PsadtTemplateValues -Text 'nothing here' -Name 'X' -Vendor 'Y' -Version '1').Missing).Count -eq 5) "Set-PsadtTemplateValues: says what it couldn't fill in"

# The change history: field by field, typed values, undo of one field
$hBefore = [pscustomobject]@{ appName = 'App'; appId = ''; requiredFor = @('SG-A'); excludeFor = @(); icon = $null; metadata = [pscustomobject]@{ description = 'Old'; notes = '' } }
$hAfter = [pscustomobject]@{ appName = 'App'; appId = ''; requiredFor = @('SG-A', 'SG-B'); excludeFor = $null; icon = [pscustomobject]@{ type = 'image/png'; value = 'AAAA' }; metadata = [pscustomobject]@{ description = "New `"quoted`" O'Neil"; notes = $null } }
$hc = @(Get-AppRecordChanges -Before $hBefore -After $hAfter)
$hf = @($hc | ForEach-Object { $_.field })
Assert-True ($hc.Count -eq 3 -and $hf -contains 'requiredFor' -and $hf -contains 'metadata.description' -and $hf -contains 'icon' -and $hf -notcontains 'excludeFor' -and $hf -notcontains 'metadata.notes') "Get-AppRecordChanges: what changed, field by field - empty list, null and empty text are all 'not set'"
$hDesc = @($hc | Where-Object { $_.field -eq 'metadata.description' })[0]
Assert-True ((Format-AppHistoryValue $hDesc.after) -eq "New `"quoted`" O'Neil" -and (Format-AppHistoryValue '["SG-A","SG-B"]') -eq 'SG-A, SG-B' -and (Format-AppHistoryValue '[]') -eq '' -and (Format-AppHistoryValue '{"a":1}') -eq '{"a":1}') "Format-AppHistoryValue: text as itself, a list as 'a, b', objects as JSON"
# Sign in with Microsoft (2.29.0): settings, the authorize address, the ID token checks.
$si = ConvertTo-SignInSettings $null
Assert-True (-not $si.Entra -and $si.AllowPassword -and -not $si.GroupId) "Sign-in: defaults - password only"
$si = ConvertTo-SignInSettings ([pscustomobject]@{ Entra = $true; GroupId = 'not-a-guid'; AllowPassword = $false })
Assert-True (-not $si.Entra -and $si.AllowPassword) "Sign-in: Microsoft without a valid group falls back to the password"
$si = ConvertTo-SignInSettings ([pscustomobject]@{ Entra = $true; GroupId = '11111111-AAAA-bbbb-cccc-000000000001'; GroupName = 'SG-X'; AllowPassword = $false })
Assert-True ($si.Entra -and $si.GroupId -eq '11111111-aaaa-bbbb-cccc-000000000001' -and -not $si.AllowPassword) "Sign-in: Microsoft only, group ID normalised"
$au = Get-EntraAuthorizeUrl -TenantId 'contoso.onmicrosoft.com' -ClientId 'c1' -RedirectUri 'https://ica.example.ch/auth/callback' -State 's1' -Nonce 'n1' -CodeChallenge 'ch'
Assert-True ($au.StartsWith('https://login.microsoftonline.com/contoso.onmicrosoft.com/oauth2/v2.0/authorize?') -and $au -match 'redirect_uri=https%3A%2F%2Fica\.example\.ch%2Fauth%2Fcallback' -and $au -match 'code_challenge_method=S256' -and $au -match 'scope=openid%20profile' -and $au -match 'response_type=code') "Sign-in: the authorize address (tenant authority, code + PKCE, encoded)"
$tid = 'aaaaaaaa-0000-0000-0000-00000000000a'; $exp = [DateTimeOffset]::UtcNow.AddMinutes(30).ToUnixTimeSeconds()
$good = [pscustomobject]@{ aud = 'c1'; tid = $tid; iss = "https://login.microsoftonline.com/$tid/v2.0"; nonce = 'n1'; exp = $exp; oid = '22222222-0000-0000-0000-000000000001' }
Assert-True ((Test-EntraIdTokenClaims -Claims $good -ClientId 'c1' -TenantId $tid -Nonce 'n1') -eq '') "Sign-in: a good ID token passes"
Assert-True ((Test-EntraIdTokenClaims -Claims $good -ClientId 'c1' -TenantId 'contoso.onmicrosoft.com' -Nonce 'n1') -eq '') "Sign-in: a tenant set by name isn't compared to tid"
$bad = { param($k, $v) $c = $good.PSObject.Copy(); $c.$k = $v; Test-EntraIdTokenClaims -Claims $c -ClientId 'c1' -TenantId $tid -Nonce 'n1' }
Assert-True ((& $bad 'aud' 'other') -match 'another app') "Sign-in: another app's token is refused"
Assert-True ((& $bad 'nonce' 'n2') -match 'not the answer') "Sign-in: another sign-in's token is refused"
Assert-True ((& $bad 'iss' 'https://evil.example/x/v2.0') -match 'issuer') "Sign-in: another issuer is refused"
Assert-True ((& $bad 'tid' 'bbbbbbbb-0000-0000-0000-00000000000b') -match 'another tenant') "Sign-in: another tenant is refused"
Assert-True ((& $bad 'exp' ([DateTimeOffset]::UtcNow.AddMinutes(-10).ToUnixTimeSeconds())) -match 'expired') "Sign-in: an expired token is refused"
Assert-True ((& $bad 'oid' '') -match 'no user') "Sign-in: a token without a user is refused"
Assert-True ((Test-EntraIdTokenClaims -Claims $good -ClientId 'c1' -TenantId $tid -Nonce '') -match 'not the answer') "Sign-in: no nonce on our side, no pass"

# A detection rule in the history reads as the editor says it, not as its JSON (2.28.7).
Assert-True ((Format-AppHistoryValue '{"Type":"Msi","Msi_ProductCode":"{23170F69-40C1-2701-2606-000001000000}","Msi_VersionOperator":"greaterThanOrEqual","Msi_Version":"26.06"}') -eq 'MSI product code {23170F69-40C1-2701-2606-000001000000}, version 26.06 or newer') "History: an MSI detection rule as text"
Assert-True ((Format-AppHistoryValue '{"Type":"File","File_Path":"C:\\App","File_Name":"a.exe","File_DetectionType":"exists"}') -eq 'File C:\App\a.exe, exists') "History: a file detection rule as text"
Assert-True ((Format-DetectionRuleText ([pscustomobject]@{ Type = 'Script'; Script_Content = "a`nb" })) -eq 'Script (2 lines)') "History: a script detection rule by its length"
Assert-True ((Format-DetectionRuleText $null) -eq '') "History: no detection rule is empty"
$hRec = [pscustomobject]@{ appName = 'App'; requiredFor = @('SG-A', 'SG-B'); metadata = [pscustomobject]@{ description = 'x' } }
$okReq = Set-AppRecordFieldJson -Record $hRec -Field 'requiredFor' -Json '["SG-A"]'
$okDesc = Set-AppRecordFieldJson -Record $hRec -Field 'metadata.description' -Json $hDesc.after
$okEmpty = Set-AppRecordFieldJson -Record $hRec -Field 'excludeFor' -Json '[]'
Assert-True ($okReq -and $okDesc -and $okEmpty -and @($hRec.requiredFor).Count -eq 1 -and $hRec.requiredFor[0] -eq 'SG-A' -and $hRec.metadata.description -eq "New `"quoted`" O'Neil" -and @($hRec.excludeFor).Count -eq 0) "Set-AppRecordFieldJson: a list, text with quotes, an empty list - put back as they were"
Assert-True (-not (Set-AppRecordFieldJson -Record $hRec -Field 'appName' -Json '"Other"') -and -not (Test-AppRecordFieldRevertable 'icon') -and -not (Test-AppRecordFieldRevertable 'releases') -and -not (Test-AppRecordFieldRevertable 'metadata.installCommand') -and (Test-AppRecordFieldRevertable 'metadata.description') -and $hRec.appName -eq 'App') "Set-AppRecordFieldJson: no rename, icon, Intune link, command or detection undone on its own"

# Retiring an app
Assert-True (((Get-RetireGroups ([pscustomobject]@{ requiredFor = @('SG-A', ' SG-B '); availableFor = @('SG-A', 'SG-C'); uninstallFor = @(); excludeFor = @('SG-C') })) -join ',') -eq 'SG-A,SG-B') "Get-RetireGroups: every group it was given, once, minus its exclusions"
$rp = Get-RetireProgress @([pscustomobject]@{ State = 'Installed' }, [pscustomobject]@{ State = 'Uninstalled' }, [pscustomobject]@{ State = 'Not installed' }, [pscustomobject]@{ State = 'Failed' }, [pscustomobject]@{ State = 'Pending' })
Assert-True ($rp.total -eq 5 -and $rp.still -eq 1 -and $rp.removed -eq 2 -and $rp.failed -eq 1 -and $rp.other -eq 1 -and -not $rp.done -and $rp.text -like '1 of 5 device(s) still have it*failed on 1*') "Get-RetireProgress: still installed, removed, failed and pending counted"
Assert-True ((Get-RetireProgress @([pscustomobject]@{ State = 'Uninstall failed' })).failed -eq 1 -and -not (Get-RetireProgress @([pscustomobject]@{ State = 'Uninstall failed' })).done) "Get-RetireProgress: a failed uninstall is still there, not removed"
Assert-True ((Get-RetireProgress @([pscustomobject]@{ State = 'Uninstalled' })).done -and (Get-RetireProgress @()).done) "Get-RetireProgress: done when no device has it (or none reports it)"

# Can a pinned winget version still be installed?
Assert-Equal 'https://dl.example/7z2408-x64.msi' (ConvertFrom-WingetInstallerUrl "Found 7-Zip [7zip.7zip]`r`nVersion: 24.08`r`nInstaller:`r`n  Installer Type: msi`r`n  Installer Url: https://dl.example/7z2408-x64.msi`r`n  Installer SHA256: abc") "ConvertFrom-WingetInstallerUrl: the installer link from winget show"
Assert-Equal '' (ConvertFrom-WingetInstallerUrl 'No package found matching input criteria.') "ConvertFrom-WingetInstallerUrl: none when winget doesn't have it"
Assert-Equal 'https://dl.example/setup.exe' (ConvertFrom-WingetInstallerUrl "Homepage: https://example.com`r`nInstaller:`r`n  Installer-URL: https://dl.example/setup.exe") "ConvertFrom-WingetInstallerUrl: winget in another language (Installer-URL)"
Assert-Equal 'https://dl.example/x.msi' (ConvertFrom-WingetInstallerUrl "Startseite: https://example.com`r`n  URL du programme: https://dl.example/x.msi") "ConvertFrom-WingetInstallerUrl: a label it doesn't know - the link that ends like an installer"
Assert-True ((Get-DownloadCheckVerdict -InWinget $true -StatusCode 0 -Version '1' -NoLink).status -eq 'unknown') "Get-DownloadCheckVerdict: an answer without a link isn't 'gone'"
Assert-True ((Get-DownloadCheckVerdict -InWinget $true -StatusCode 200 -Version '1').status -eq 'ok' -and (Get-DownloadCheckVerdict -InWinget $true -StatusCode 206 -Version '1').status -eq 'ok' -and (Get-DownloadCheckVerdict -InWinget $true -StatusCode 404 -Version '1').status -eq 'gone' -and
    (Get-DownloadCheckVerdict -InWinget $false -StatusCode 0 -Version '1').status -eq 'notinwinget' -and (Get-DownloadCheckVerdict -InWinget $true -StatusCode 403 -Version '1').status -eq 'unknown' -and (Get-DownloadCheckVerdict -InWinget $true -StatusCode 0 -Version '1').status -eq 'unknown') "Get-DownloadCheckVerdict: there, gone (404/410), not in winget, or not known (403, no answer)"
$rcs = @(Add-WingetRetryReturnCode @(@{ returnCode = 0; type = 'success' }, @{ returnCode = 9009; type = 'retry' }))
Assert-True ($rcs.Count -eq 6 -and @(Add-WingetRetryReturnCode @(@{ returnCode = 0; type = 'success' })).Count -eq 6 -and @(Add-WingetRetryReturnCode @()).Count -eq 10) "Add-WingetRetryReturnCode: 9009 and winget's codes added once; an empty list keeps Intune's five defaults"
Assert-True (@($rcs | Where-Object { $_.returnCode -eq -1978334974 -and $_.type -eq 'retry' }).Count -eq 1 -and @($rcs | Where-Object { $_.returnCode -eq -1978335135 -and $_.type -eq 'success' }).Count -eq 1) "Add-WingetRetryReturnCode: winget's 'another install in progress' is Retry, 'already installed' Success (2.38.34)"
# Built from character codes: this file is ASCII, so Windows PowerShell reads it the same in any code page.
$uniName = 'M' + [char]0x00FC + 'ller ' + [char]0x00D1 + 'and' + [char]0x00FA
$devDet = New-InstalledAppDetectionScript -DisplayName $uniName -Version '24'
$devErr = $null; [void][System.Management.Automation.Language.Parser]::ParseInput($devDet, [ref]$null, [ref]$devErr)
Assert-True (@($devErr).Count -eq 0 -and $devDet -notmatch '\[version\]' -and $devDet -match 'HKCU:') "New-InstalledAppDetectionScript: parses, compares part by part (no [version]) and looks at the user's entries too (2.38.34)"
Assert-True ((Get-InstalledNamePattern $uniName) -match '^[\x00-\x7F]+$' -and ($uniName + ' 2.1') -match (Get-InstalledNamePattern $uniName)) "Get-InstalledNamePattern: letters outside ASCII written as \\u - the script stays ASCII and still matches (2.38.34)"
Invoke-Expression (Get-DeviceVersionCompareScript)
Assert-True ((Compare-Version '9.0.0' 'ad 8.1.0') -eq -1 -and (Compare-Version '1.0' '1.0-beta') -eq -1 -and (Compare-Version '24' '25') -eq 1 -and (Compare-Version '2.0' 'v2.0') -eq 0) "Get-DeviceVersionCompareScript: a word before the version is ignored, a pre-release is older, one-part versions compare (2.38.34)"
# Scripts written before 2.38.34: recognised exactly - an edited one stays an own script.
$oldMg = Get-ManagedWingetDetectionV1 -WingetId 'Vendor.App' -Version '2.0' -NamePattern (Get-InstalledNamePattern 'Vendor App')
Assert-Equal 'managed' ([string](Get-DetectionBlocks ([pscustomobject]@{ Type = 'Script'; Script_Content = $oldMg })).Form) "Get-DetectionBlocks: a managed detection written before 2.38.34 is still that form"
Assert-Equal 'own' ([string](Get-DetectionBlocks ([pscustomobject]@{ Type = 'Script'; Script_Content = ($oldMg + "`nWrite-Output 'x'") })).Form) "Get-DetectionBlocks: ...edited by hand, it is an own script"
$oldIn = New-InstalledAppDetectionScriptV1 -Pattern (Get-InstalledNamePattern 'Some App') -Version '1.0'
Assert-Equal 'installed' ([string](Get-DetectionBlocks ([pscustomobject]@{ Type = 'Script'; Script_Content = $oldIn })).Form) "Get-DetectionBlocks: an installed-app detection written before 2.38.34 is still that form"
Assert-Equal 'own' ([string](Get-DetectionBlocks ([pscustomobject]@{ Type = 'Script'; Script_Content = ($oldIn -replace 'exit 0', "if (Test-Path 'C:\x') { exit 0 }`nexit 0") })).Form) "Get-DetectionBlocks: ...edited by hand, it is an own script (its edits aren't lost)"
$mgNew = Get-ManagedWingetDetection -WingetId 'Vendor.App' -Version '2.0' -NamePattern 'x'
Assert-True ($mgNew.Contains('if (-not $Json -and $RegNewer)') -and -not $mgNew.Contains('-not $Apps.Count -and $RegNewer')) "Get-ManagedWingetDetection: a newer Uninstall entry counts only when winget's list couldn't be read - a list without the package is an answer (2.38.34)"
$pubDet = ConvertTo-DetectionFromInstalled ([pscustomobject]@{ Key = 'P'; DisplayVersion = '1'; Hive = 'HKLM'; MainExe = [pscustomobject]@{ Path = 'C:\Users\Public\Tool\t.exe'; Version = '1.0' } })
Assert-True (-not $pubDet.PerUser -and $pubDet.Rule.File_Path -eq 'C:\Users\Public\Tool') "ConvertTo-DetectionFromInstalled: the shared Public profile is not per user"
$keepEmpty = Get-MetadataWithoutOwnReleases -Metadata ([pscustomobject]@{ description = 'i'; supersedes = $null; dependencies = @() }) -App ([pscustomobject]@{ releases = @() }) -LocalMetadata ([pscustomobject]@{ dependencies = @(); supersedes = @() }) -NoRelations
Assert-True ($null -ne $keepEmpty.supersedes -and @($keepEmpty.supersedes).Count -eq 0) "Get-MetadataWithoutOwnReleases: the catalog's empty supersedence stays empty, not 'keep Intune's'"
$unin = New-InstalledAppUninstallScript -DisplayName 'X' -ExeKind 'nsis'
Assert-True ($unin -like "*(.+?\.exe)*") "New-InstalledAppUninstallScript: an unquoted uninstall path with spaces is read up to .exe (2.38.34)"
# 2.38.88: Inno Setup's and NSIS's uninstallers return at once - the script waits for the app to leave Windows' list.
$uninI = New-InstalledAppUninstallScript -DisplayName 'APM System2' -ExeKind 'inno'
Assert-True ($uninI -like '*Test-Path -LiteralPath $entry.PSPath*Start-Sleep*' -and $uninI -like '*Still installed after 5 minutes*' -and $uninI -like '*/VERYSILENT*') "New-InstalledAppUninstallScript (2.38.88): waits until the app is gone from Windows' list, then says if it isn't"
$puDet = ConvertTo-DetectionFromInstalled ([pscustomobject]@{ Key = 'Code'; DisplayVersion = '1.9'; Hive = 'HKCU'; MainExe = [pscustomobject]@{ Path = 'C:\Users\alice\AppData\Local\Programs\Code\Code.exe'; Version = '1.9.0' } })
Assert-True ($puDet.Rule.File_Path -eq '%LOCALAPPDATA%\Programs\Code' -and $puDet.PerUser) "ConvertTo-DetectionFromInstalled: a per-user path is the user's folder by its variable, and said to be per user (2.38.34)"
Assert-True ((Get-InstallErrorInfo 9009).meaning -like "*winget wasn't on the device*" -and (Get-InstallErrorInfo '0x80072329').fix -like '*Retry*') "Get-InstallErrorInfo: 9009 - winget not on the device yet, Intune retries"

# A new version for a script or PSADT app: the version marker in its script follows
$mk = Set-MarkerScriptVersion -Text ("x`r`nSet-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\IntuneAppCatalog\Apps\O''Neil App' -Name Version -Value '1.0'`r`n`$adtSession = @{`r`n    AppVersion = '1.0'`r`n}") -Version '2.1'
Assert-True ($mk.Changed -and $mk.Text -match "-Name Version -Value '2\.1'" -and $mk.Text -match "AppVersion = '2\.1'" -and $mk.Text -match "O''Neil App") "Set-MarkerScriptVersion: the marker and PSADT's AppVersion get the new version"
Assert-True (-not (Set-MarkerScriptVersion -Text "Set-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Other' -Name Version -Value '1.0'" -Version '2').Changed) "Set-MarkerScriptVersion: another registry value is left alone"

# Day-to-day logic (2.18): blocked versions, rolled-back releases, release pins, managed edits, Winget ID changes
$rt = ConvertTo-AppRecord ([pscustomobject]@{ appName = 'RT'; wingetId = 'V.RT'; blockedVersions = @('2.0', 'bad version!'); packageStamp = '2026-11-15T10:00:00Z|12345'
    releases = @([pscustomobject]@{ version = '2.0'; appId = '11111111-2222-4333-8444-555555555555'; state = 'rolledback'; at = '2026-11-15 10:00' }, [pscustomobject]@{ version = '2.1'; appId = '11111111-2222-4333-8444-666666666666'; state = 'pilot'; at = '2026-11-15 10:00'; unassigned = $true }) })
$rt2 = ConvertTo-AppRecord ((ConvertTo-SingleAppJson -App $rt) | ConvertFrom-Json)
Assert-True (@($rt2.blockedVersions).Count -eq 1 -and $rt2.blockedVersions[0] -eq '2.0' -and $rt2.packageStamp -eq '2026-11-15T10:00:00Z|12345' -and @($rt2.releases | Where-Object { $_.state -eq 'rolledback' }).Count -eq 1 -and @($rt2.releases | Where-Object { $_.unassigned }).Count -eq 1) "Catalog file: blocked versions, the uploaded package's stamp, rolled-back and not-yet-assigned releases survive a save"
$wPin = [pscustomobject]@{ installCommand = "x --version '2.0' y"; detectionRule = [pscustomobject]@{ Type = 'Script'; Script_Content = "`$Wanted = '2.0'" } }
Assert-True ((Test-ReleasePinned -Metadata $wPin -Version '2.0' -Winget $true) -eq '' -and (Test-ReleasePinned -Metadata $wPin -Version '2.1' -Winget $true) -like '*edited by hand*') "Test-ReleasePinned: a Winget release must install and detect the new version"
Assert-True ((Test-ReleasePinned -Metadata ([pscustomobject]@{ detectionRule = [pscustomobject]@{ Type = 'Msi'; Msi_Version = '3.0' } }) -Version '3.0' -Winget $false) -eq '' -and (Test-ReleasePinned -Metadata ([pscustomobject]@{ detectionRule = [pscustomobject]@{ Type = 'File'; File_DetectionValue = '2.9' } }) -Version '3.0' -Winget $false)) "Test-ReleasePinned: an own package's detection must check the new version"
# 2.38.42: the Script rule an .exe gets (its $want) pins a release too - before, every such release was refused.
$exeRule = [pscustomobject]@{ Type = 'Script'; Script_Content = "`$pattern = 'Foo*'; `$want = '1.0'`nWrite-Output 1" }
$exeNext = (Set-DetectionRuleVersion -Rule $exeRule -Version '2.0').Rule
Assert-True ((Test-ReleasePinned -Metadata ([pscustomobject]@{ detectionRule = $exeNext }) -Version '2.0' -Winget $false) -eq '' -and (Test-ReleasePinned -Metadata ([pscustomobject]@{ detectionRule = $exeRule }) -Version '2.0' -Winget $false) -like "*doesn't check for 2.0*") "Test-ReleasePinned: an own package's Script rule pins by its `$want"
Assert-True ((Get-MetadataCompareText 'architecture' 'x64,x86') -eq 'x86,x64' -and (Get-MetadataCompareText 'installContext' 'System') -eq (Get-MetadataCompareText 'installContext' 'system') -and (Get-MetadataCompareText 'minOSKey' 'W10_21H2') -eq (Get-MetadataCompareText 'minOSKey' 'v10_21H2') -and (Get-MetadataCompareText 'minOSKey' 'W10_1607') -ne (Get-MetadataCompareText 'minOSKey' 'W10_21H2')) "Get-MetadataCompareText: architecture order, context case and min-OS spelling don't differ"
$cmpL = [pscustomobject]@{ architecture = 'x64,x86'; installContext = 'System'; returnCodes = @($null) }
$cmpR = [pscustomobject]@{ architecture = 'x86,x64'; installContext = 'system'; returnCodes = @(Get-DefaultReturnCodes) }
Assert-True (@(Get-CatalogMetadataFieldDiffs -Local $cmpL -Remote $cmpR).Count -eq 0) "Get-CatalogMetadataFieldDiffs: x64,x86 vs x86,x64, System vs system and no return codes vs Intune's defaults are the same"
$cmpR2 = [pscustomobject]@{ architecture = 'x86,x64'; installContext = 'user'; returnCodes = @(Get-DefaultReturnCodes) }
Assert-True (@(Get-CatalogMetadataFieldDiffs -Local $cmpL -Remote $cmpR2 | Where-Object { $_.Field -eq 'Install context' }).Count -eq 1) "Get-CatalogMetadataFieldDiffs: an install context changed in the portal is a difference"
$mg = Merge-CatalogMetadata -Remote ([pscustomobject]@{ owner = 'Old Team'; notes = '' }) -Local ([pscustomobject]@{ owner = ''; notes = ''; clearedFields = @() }) -KeepLocalFields @('Owner')
Assert-True (@($mg.clearedFields) -contains 'owner' -and -not $mg.owner) "Merge-CatalogMetadata: a kept empty field Intune has a value for is marked cleared"
$mx = [pscustomobject]@{ appName = 'M'; managedUpdates = $true; appId = 'x'; metadata = [pscustomobject]@{ appVersion = '1.0' }; releases = @() }
Assert-True ((Test-ManagedAppEdit -Existing $mx -Record ([pscustomobject]@{ managedUpdates = $true; metadata = [pscustomobject]@{ appVersion = '2.0' } })) -like '*Release new version*' -and (Test-ManagedAppEdit -Existing $mx -Record ([pscustomobject]@{ managedUpdates = $true; metadata = [pscustomobject]@{ appVersion = '1.0' } })) -eq '' -and
    (Test-ManagedAppEdit -Existing ([pscustomobject]@{ managedUpdates = $true; appId = ''; metadata = [pscustomobject]@{ appVersion = '1.0' } }) -Record ([pscustomobject]@{ managedUpdates = $true; metadata = [pscustomobject]@{ appVersion = '2.0' } })) -eq '') "Test-ManagedAppEdit: a deployed managed app's version only through a release; not deployed yet - any version"
$mxp = [pscustomobject]@{ appName = 'M'; managedUpdates = $true; appId = 'x'; metadata = [pscustomobject]@{ appVersion = '1.0' }; releases = @([pscustomobject]@{ state = 'pilot' }) }
Assert-True ((Test-ManagedAppEdit -Existing $mxp -Record ([pscustomobject]@{ managedUpdates = $false; metadata = [pscustomobject]@{ appVersion = '1.0' } })) -like '*in pilot*') "Test-ManagedAppEdit: managed updates can't go off while a version is in pilot"
$idCmd = Get-WingetCommandLines -WingetId 'Old.App' -Method 'Managed' -InstallContext 'System' -Version '3.1'
$idApp = [pscustomobject]@{ wingetId = 'New.App'; metadata = [pscustomobject]@{ installCommand = $idCmd.Install; uninstallCommand = $idCmd.Uninstall; installContext = 'System'; detectionRule = [pscustomobject]@{ Type = 'Script'; Script_Content = "`$AppToDetect = 'Old.App'" } } }
Assert-True ((Set-AppWingetIdCommands -App $idApp -OldId 'Old.App') -and $idApp.metadata.installCommand -like "*--id 'New.App'*--version '3.1'*" -and $idApp.metadata.installCommand -notlike '*Old.App*' -and $idApp.metadata.detectionRule.Script_Content -eq "`$AppToDetect = 'New.App'") "Set-AppWingetIdCommands: a new Winget ID - the generated commands (pinned version kept) and the detection follow"
$msiApp = [pscustomobject]@{ managedUpdates = $true; wingetId = ''; appName = 'MsiApp'; metadata = [pscustomobject]@{ appVersion = '2.0'; uninstallCommand = 'msiexec /x {11111111-1111-1111-1111-111111111111} /qn'; detectionRule = [pscustomobject]@{ Type = 'Msi'; Msi_ProductCode = '{11111111-1111-1111-1111-111111111111}'; Msi_Version = '1.0'; Msi_VersionOperator = 'greaterThanOrEqual' } } }
Assert-True ((Set-ManagedAppPin $msiApp -ProductCode '{22222222-2222-2222-2222-222222222222}') -and $msiApp.metadata.uninstallCommand -eq 'msiexec /x {22222222-2222-2222-2222-222222222222} /qn' -and $msiApp.metadata.detectionRule.Msi_Version -eq '2.0') "Set-ManagedAppPin: a new MSI's product code reaches the uninstall command too"

# Microsoft's own apps aren't packages
Assert-True ((Get-StoreIdFromSync ([pscustomobject]@{ OdataType = '#microsoft.graph.winGetApp'; PackageIdentifier = '9wzdncrfj3pz' })) -eq '9WZDNCRFJ3PZ' -and -not (Get-StoreIdFromSync ([pscustomobject]@{ OdataType = '#microsoft.graph.win32LobApp'; PackageIdentifier = '9WZDNCRFJ3PZ' })) -and -not (Get-StoreIdFromSync ([pscustomobject]@{ OdataType = '#microsoft.graph.winGetApp'; PackageIdentifier = 'Some.Id' }))) "Get-StoreIdFromSync (2.38.30): the Store product ID of a Microsoft Store app (new) in Intune, nothing else"
Assert-True ((Get-NonPackageAppHint ([pscustomobject]@{ appName = 'Company Portal'; wingetId = ''; intuneAppType = 'Microsoft Store app (new)' })) -like '*9WZDNCRFJ3PZ*') "Get-NonPackageAppHint (2.38.22): a linked Company Portal without its Store ID is told the ID"
Assert-True ((Get-NonPackageAppHint ([pscustomobject]@{ appName = 'Company Portal'; wingetId = '' })) -like '*9WZDNCRFJ3PZ*' -and (Get-NonPackageAppHint ([pscustomobject]@{ appName = 'Microsoft 365 Apps'; wingetId = '' })) -like '*Installs from*' -and -not (Get-NonPackageAppHint ([pscustomobject]@{ appName = 'Microsoft 365 Apps'; wingetId = ''; office = (Get-OfficeDefaultSettings) })) -and
    (Get-NonPackageAppHint ([pscustomobject]@{ appName = 'Teams'; wingetId = ''; intuneAppType = 'Microsoft Store app (new)' })) -like "*own app type*" -and -not (Get-NonPackageAppHint ([pscustomobject]@{ appName = 'LOB Tool'; wingetId = '' })) -and -not (Get-NonPackageAppHint ([pscustomobject]@{ appName = 'Company Portal'; wingetId = '9WZDNCRFJ3PZ' })) -and
    -not (Get-NonPackageAppHint ([pscustomobject]@{ appName = 'Microsoft 365 Apps for enterprise'; wingetId = ''; metadata = [pscustomobject]@{ installCommand = 'setup.exe /configure config.xml'; detectionRule = [pscustomobject]@{ Type = 'File' } } }))) "Get-NonPackageAppHint: Company Portal, Microsoft 365 Apps and non-Win32 types need no package; an own installer does"

Assert-True ((Get-ClosestGroupName 'ITSENSE - Intune - Deploy I&O Workplace' @("ITSENSE $([char]0x2013) Intune $([char]0x2013) Deploy I and O Workplace", 'Other')) -eq "ITSENSE $([char]0x2013) Intune $([char]0x2013) Deploy I and O Workplace" -and (Get-ClosestGroupName 'Dev  Workplace' @('dev workplace')) -eq 'dev workplace' -and -not (Get-ClosestGroupName 'Dev Workplace' @('Dev Workplaces')) -and -not (Get-ClosestGroupName 'A' @('a', 'A '))) "Get-ClosestGroupName: other case, spacing, dash or & is the same group; anything else or two hits isn't"

# winget show --versions
$wvOut = "   - `r`n   \ `r`nFound 7-Zip [7zip.7zip]`r`nVersion`r`n-------`r`n24.09`r`n24.08`r`n23.01`r`n`r`n"
Assert-Equal '24.09,24.08,23.01' ((ConvertFrom-WingetVersionsOutput $wvOut) -join ',') "ConvertFrom-WingetVersionsOutput: the versions under the header, newest first, without the spinner"
Assert-Equal 0 @(ConvertFrom-WingetVersionsOutput 'No package found matching input criteria.').Count "ConvertFrom-WingetVersionsOutput: nothing when winget found no package"

# Install errors explained
$e1 = Get-InstallErrorInfo -2016345060
Assert-True ($e1.hex -eq '0x87D1041C' -and $e1.meaning -like '*detected*' -and $e1.fix -like '*detection rule*') "Get-InstallErrorInfo: 0x87D1041C (as the report's signed decimal) - not detected after install, check the detection rule"
Assert-True ((Get-InstallErrorInfo -2147024638).meaning -like '*another installation is in progress*0x8A150102*' -and (Get-InstallErrorInfo 2316632322).meaning -like 'winget: another installation*' -and (Get-InstallErrorInfo '0x80070101').meaning -like '*app is running*') "Get-InstallErrorInfo (2.68.0): winget's install errors, also as Intune reports them (0x80070102 for 0x8A150102)"
Assert-True ((Get-InstallErrorInfo -2147024879).meaning -like '*hash mismatch*' -and (Get-InstallErrorInfo 2316632081).meaning -like '*hash*' -and (Get-InstallErrorInfo -2147024896).fix -like '*Replace package*') "Get-InstallErrorInfo (2.38.64): winget's hash mismatch, a script -File didn't find"
Assert-True ((Get-InstallErrorInfo '0x8007000F (-2147024881)').meaning -like '*drive*' -and (Get-InstallErrorInfo -2147024881).fix -like '*mapped*') "Get-InstallErrorInfo: 0x8007000F (2.51.2) - a drive not found, explained"
Assert-True ((Get-InstallErrorInfo '0x8007007B (-2147024773)').meaning -like '*Autopilot*' -and (Get-InstallErrorInfo -2147024773).fix -like '*device groups*') "Get-InstallErrorInfo: 0x8007007B (2.50.1) - an invalid name, explained with Autopilot and what to do, not the general Windows-error text"
Assert-True ((Get-InstallErrorInfo '0x87D1041C (-2016345060)').hex -eq '0x87D1041C' -and (Get-InstallErrorInfo 2147944003).hex -eq '0x80070643' -and $null -eq (Get-InstallErrorInfo 0) -and $null -eq (Get-InstallErrorInfo '')) "Get-InstallErrorInfo: hex as the app formats it, unsigned decimal; no error for 0 and blank"
Assert-True ((Get-InstallErrorInfo '0x80070BC2').fix -like '*Soft reboot*' -and (Get-InstallErrorInfo '0x80070659').meaning -eq 'Windows Installer error 1625.' -and (Get-InstallErrorInfo '0x87D30001').meaning -like '*Intune Management Extension*' -and (Get-InstallErrorInfo 1234).meaning -eq 'The installer exited with 1234.') "Get-InstallErrorInfo: 3010 is a restart, not a failure; unknown codes by family (MSI, agent, exit code)"
Assert-True ((Get-InstallErrorInfo -2016215017).hex -eq '0x87D30017' -and (Get-InstallErrorInfo '0x87D30017').meaning -like '*region*' -and (Get-InstallErrorInfo '0x87D30017').fix -like '*SYSTEM*') "Get-InstallErrorInfo (2.57.0): 0x87D30017 (-2016215017) - a Store app not offered in the device's region - says which region counts and how to check it"
Assert-True ((Get-InstallErrorInfo -2016214939).hex -eq '0x87D30065' -and (Get-InstallErrorInfo '0x87D30065').meaning -like '*429*' -and (Get-InstallErrorInfo '0x87D30065').fix -like '*24 hours*' -and (Get-InstallErrorInfo '0x87D30065').fix -like '*Win32Apps*') "Get-InstallErrorInfo (2.38.105): 0x87D30065 (-2016214939) - the agent couldn't get the content information - says what usually helps"
$eMw = Get-InstallErrorInfo -2016345060 -ManagedWinget
Assert-True ($eMw.hex -eq '0x87D1041C' -and $eMw.meaning -like '*per user*' -and $eMw.fix -like '*second entry*' -and (Get-InstallErrorInfo '0x80070643' -ManagedWinget).meaning -notlike '*per user*') "Get-InstallErrorInfo (2.38.90): a managed winget app's 'not detected after install' is explained as a per-user copy next to it; other codes as before"
Assert-True ((@(Get-InstallErrorTop -Rows @(@{ ErrorCode = '-2016345060' }) -ManagedWinget))[0].meaning -like '*per user*') "Get-InstallErrorTop (2.38.90): passes -ManagedWinget on"
$eTop = @(Get-InstallErrorTop -Rows @(@{ ErrorCode = '-2016345060' }, @{ ErrorCode = '0x87D1041C (-2016345060)' }, @{ ErrorCode = '-2147023293' }, @{ ErrorCode = '0' }, @{ ErrorCode = '' }) -Top 5)
Assert-True ($eTop.Count -eq 2 -and $eTop[0].hex -eq '0x87D1041C' -and $eTop[0].count -eq 2 -and $eTop[1].count -eq 1) "Get-InstallErrorTop: errors counted by code and explained, most common first; no-error rows left out"

# A newer release of this app
$offer = Get-AppUpdateOffer -Current '2.11.0' -Tag 'v2.12.0' -Body "## Added`n- **Faster** catalog`n`n- Lock file"
Assert-True ($offer.Newer -and $offer.Version -eq '2.12.0' -and $offer.Notes -like 'Added / - Faster catalog*') "Get-AppUpdateOffer: a newer tag is offered, its notes as plain text"
Assert-True (-not (Get-AppUpdateOffer -Current '2.11.0' -Tag 'v2.11.0' -Body '').Newer -and -not (Get-AppUpdateOffer -Current '2.11.0' -Tag 'v2.9.9' -Body '').Newer) "Get-AppUpdateOffer: the same or an older release isn't"
Assert-True (-not (Get-AppUpdateOffer -Current '2.11.0' -Tag 'nightly' -Body '').Newer) "Get-AppUpdateOffer: a tag that isn't a version is ignored"

# Alerts
$rep = @{ failed = 0; planOnly = $false; items = @(@{ app = 'A'; outcome = 'current'; text = 'fine' }, @{ app = 'B'; outcome = 'hold'; text = 'too many failed' }) }
$alAtt = Get-ManagedRunAlert -Report $rep -Level 'attention'
Assert-True ($alAtt.Send -and @($alAtt.Lines).Count -eq 1 -and $alAtt.Lines[0] -like 'B - hold*' -and $alAtt.Title -like '*1 to look at*') "Get-ManagedRunAlert: 'attention' sends what needs a look, only that"
Assert-True (-not (Get-ManagedRunAlert -Report @{ failed = 0; items = @(@{ app = 'A'; outcome = 'current'; text = 'fine' }) } -Level 'attention').Send) "Get-ManagedRunAlert: nothing to look at - no alert"
Assert-True (-not (Get-ManagedRunAlert -Report $rep -Level 'off').Send -and @((Get-ManagedRunAlert -Report $rep -Level 'always').Lines).Count -eq 2) "Get-ManagedRunAlert: off sends nothing; always sends every item"
$alSum = Get-ManagedRunAlert -Report @{ failed = 0; items = @(@{ app = 'A'; outcome = 'current'; text = 'fine' }, @{ app = 'B'; outcome = 'raised'; text = 'raised to 2' }, @{ app = 'C'; outcome = 'available'; text = 'winget offers 3' }) } -Level 'summary'
Assert-True ($alSum.Send -and $alSum.Title -like '*daily summary: 1 raised*' -and $alSum.Lines[0] -like 'Summary: 1 raised; 1 with a newer version waiting.' -and @($alSum.Lines).Count -eq 2 -and $alSum.Lines[1] -like 'B - raised*') "Get-ManagedRunAlert: 'summary' sends counts and only the apps something happened to" ($alSum.Lines -join ' | ')
Assert-True ((Get-ManagedRunAlert -Report @{ failed = 0; items = @(@{ app = 'A'; outcome = 'current'; text = 'fine' }) } -Level 'summary').Title -like '*nothing changed*') "Get-ManagedRunAlert: a summary also on a quiet night"
$alCfg = ConvertTo-AlertSettings ([pscustomobject]@{ Level = 'loud'; WebhookUrl = 'http://example.com/x'; MailFrom = 'reports@contoso.com'; MailTo = @('a@contoso.com', 'not an address', 'a@contoso.com') })
Assert-True ($alCfg.Level -eq 'off' -and -not $alCfg.WebhookUrl -and $alCfg.MailFrom -eq 'reports@contoso.com' -and @($alCfg.MailTo).Count -eq 1) "ConvertTo-AlertSettings: only https webhooks and real addresses are kept"

# Switching an existing app's install method
Assert-Equal 'WAU' (Get-AppWingetInstallMethod -WingetId "Vendor.App" -InstallCommand $wauDefaults.installCommand -UninstallCommand $wauDefaults.uninstallCommand) `
    "Get-AppWingetInstallMethod: recognises the Winget-AutoUpdate commands"
Assert-Equal 'Winget' (Get-AppWingetInstallMethod -WingetId "Vendor.App" -InstallCommand $userCommands.Install -UninstallCommand $userCommands.Uninstall) `
    "Get-AppWingetInstallMethod: recognises the winget commands, User context too"
Assert-Equal '' (Get-AppWingetInstallMethod -WingetId "Vendor.App" -InstallCommand ($wauDefaults.installCommand + ' -Override "/S"') -UninstallCommand $wauDefaults.uninstallCommand) `
    "Get-AppWingetInstallMethod: a command with anything added is custom"
Assert-Equal '' (Get-AppWingetInstallMethod -WingetId "Other.App" -InstallCommand $wauDefaults.installCommand -UninstallCommand $wauDefaults.uninstallCommand) `
    "Get-AppWingetInstallMethod: commands for a different Winget ID are custom"
$switched = Convert-AppWingetInstallMethod -WingetId "Vendor.App" -InstallCommand $wauDefaults.installCommand -UninstallCommand $wauDefaults.uninstallCommand -Method "Winget" -InstallContext "System"
Assert-True ($switched.Status -eq 'Switched' -and $switched.Install -eq $wingetDefaults.installCommand -and $switched.Uninstall -eq $wingetDefaults.uninstallCommand) `
    "Convert-AppWingetInstallMethod: switches WAU commands to winget"
$back = Convert-AppWingetInstallMethod -WingetId "Vendor.App" -InstallCommand $switched.Install -UninstallCommand $switched.Uninstall -Method "WAU" -InstallContext "System"
Assert-True ($back.Status -eq 'Already' -and $back.Install -eq $switched.Install) `
    "Convert-AppWingetInstallMethod: never back to Winget-AutoUpdate"
$already = Convert-AppWingetInstallMethod -WingetId "Vendor.App" -InstallCommand $switched.Install -UninstallCommand $switched.Uninstall -Method "Winget" -InstallContext "System"
Assert-Equal 'Already' $already.Status "Convert-AppWingetInstallMethod: an app already on that method is left as it is"

# Winget-AutoUpdate removed (2.19): what still uses it, and the release's Available settings
$wauApp = [pscustomobject]@{ appName = 'Vendor App'; wingetId = 'Vendor.App'; metadata = [pscustomobject]@{ installCommand = $wauDefaults.installCommand; uninstallCommand = $wauDefaults.uninstallCommand; dependencies = @('Winget-AutoUpdate') } }
$cleanApp = [pscustomobject]@{ appName = 'Vendor App'; wingetId = 'Vendor.App'; metadata = [pscustomobject]@{ installCommand = $switched.Install; uninstallCommand = $switched.Uninstall; dependencies = @('Base Runtime') } }
Assert-True ((@(Get-WauUse $wauApp) -join ',') -eq 'commands,dependency' -and @(Get-WauUse $cleanApp).Count -eq 0 -and @(Get-WauUse ([pscustomobject]@{ appName = 'Winget AutoUpdate'; wingetId = 'Romanitho.Winget-AutoUpdate'; metadata = $wauApp.metadata })).Count -eq 0) `
    "Get-WauUse: WAU commands and a WAU dependency count; WAU itself and a winget app don't"
Assert-True ((Test-WauCommandForId '7zip.7zip' 'powershell.exe -NoProfile -ExecutionPolicy Bypass -File "C:\\ProgramData\\Winget-AutoUpdate\\Winget-Install.ps1" -AppIDs 7zip.7zip -Silent') -and (Test-WauCommandForId '7zip.7zip' "%SystemRoot%\\sysnative\\WindowsPowerShell\\v1.0\\powershell.exe -File 'C:\\Program Files\\Winget-AutoUpdate\\Winget-Install.ps1' -AppIDs '7ZIP.7zip'")) `
    "Test-WauCommandForId: Winget-Install.ps1 for the app's own ID, in another wording (path, quotes, case, extra switches)"
Assert-True (-not (Test-WauCommandForId '7zip.7zip' '"Winget-Install.ps1" -AppIDs "7zip.7zip,Git.Git"') -and -not (Test-WauCommandForId '7zip.7zip' '"Winget-Install.ps1" -AppIDs Git.Git') -and -not (Test-WauCommandForId '7zip.7zip' 'winget install --id 7zip.7zip')) `
    "Test-WauCommandForId: several IDs, another ID, or no Winget-Install.ps1 - not this app's WAU command"
$wauExtra = '%SystemRoot%\sysnative\WindowsPowerShell\v1.0\powershell.exe -ExecutionPolicy Bypass -NoProfile -File "C:\Program Files\Winget-AutoUpdate\Winget-Install.ps1" -AppIDs "7zip.7zip --scope machine --override /S"'
Assert-True ((Test-WauCommandForId '7zip.7zip' $wauExtra) -and -not (Test-WauCommandForId '7zip.7zip' '"Winget-Install.ps1" -AppIDs "7zip.7zip Git.Git"')) "Test-WauCommandForId: winget options after the ID still make it this app's command; a second ID doesn't"
$nodeCmd = '%SystemRoot%\sysnative\WindowsPowerShell\v1.0\powershell.exe -ExecutionPolicy Bypass -NoProfile -File "C:\Program Files\Winget-AutoUpdate\Winget-Install.ps1" -AppIDs "OpenJS.NodeJS"'
Assert-True ((Get-WauCommandId $nodeCmd) -eq 'OpenJS.NodeJS' -and (Get-WauCommandId $wauExtra) -eq '7zip.7zip' -and (Get-WauCommandId '"Winget-Install.ps1" -AppIDs "A.B C.D"') -eq '' -and (Get-WauCommandId 'winget install --id A.B') -eq '') "Get-WauCommandId: the one ID a WAU command installs (options after it allowed), not several"
Assert-Equal '--override /S' (Get-WauCommandExtras $wauExtra) "Get-WauCommandExtras: the options WAU passed on, --scope machine not counted"
Assert-Equal '' (Get-WauCommandExtras '"Winget-Install.ps1" -AppIDs "7zip.7zip"') "Get-WauCommandExtras: none"
Assert-True ((Test-WauAppName 'Winget-AutoUpdate') -and (Test-WauAppName 'Romanitho.Winget-AutoUpdate') -and (Test-WauAppName 'winget autoupdate') -and -not (Test-WauAppName 'Winget Tools')) "Test-WauAppName: its names and Winget ID"
$avail = New-AppAssignmentBody -Entries @(Get-DesiredAssignmentEntries -RequiredGroups @('Pilot') -AvailableGroups @('All')) -GroupIdByName @{ All = 'g1'; Pilot = 'g2' } -AvailableSettings (Get-ReleaseAvailableSettings)
$aAvail = @($avail.mobileAppAssignments | Where-Object { $_.intent -eq 'available' }); $aReq = @($avail.mobileAppAssignments | Where-Object { $_.intent -eq 'required' })
Assert-True ($aAvail.Count -eq 1 -and $aAvail[0].settings.autoUpdateSettings.autoUpdateSupersededAppsState -eq 'enabled' -and $aReq.Count -eq 1 -and -not $aReq[0].settings) "New-AppAssignmentBody: a release's Available assignments auto-update the superseded version; Required ones aren't touched by it"
$cur = @([pscustomobject]@{ intent = 'available'; target = [pscustomobject]@{ '@odata.type' = '#microsoft.graph.groupAssignmentTarget'; groupId = 'g1' }; settings = [pscustomobject]@{ notifications = 'showAll'; autoUpdateSettings = [pscustomobject]@{ autoUpdateSupersededAppsState = 'enabled' } } })
$keptSet = @((New-AppAssignmentBody -Entries @(Get-DesiredAssignmentEntries -RequiredGroups @('Pilot') -AvailableGroups @('All')) -GroupIdByName @{ All = 'g1'; Pilot = 'g2' } -CurrentAssignments $cur).mobileAppAssignments)
Assert-True ((@($keptSet | Where-Object { $_.intent -eq 'available' })[0].settings.autoUpdateSettings.autoUpdateSupersededAppsState -eq 'enabled') -and -not (@($keptSet | Where-Object { $_.intent -eq 'required' })[0].Contains('settings'))) "New-AppAssignmentBody: an assignment kept as it is keeps its settings from Intune (Send groups doesn't wipe a release's)"
$custom = Convert-AppWingetInstallMethod -WingetId "Vendor.App" -InstallCommand 'setup.exe /S' -UninstallCommand 'uninst.exe /S' -Method "Winget" -InstallContext "System"
Assert-True ($custom.Status -eq 'Custom' -and $custom.Install -eq 'setup.exe /S') `
    "Convert-AppWingetInstallMethod: custom commands are kept"

# -----------------------------------------------------------------
# Get-FriendlyIntuneAppType
# -----------------------------------------------------------------
Assert-Equal "Windows app (Win32)" (Get-FriendlyIntuneAppType -ODataType "#microsoft.graph.win32LobApp") `
    "Get-FriendlyIntuneAppType: win32LobApp maps to the Intune portal's own label"
Assert-Equal "Windows app (Win32)" (Get-FriendlyIntuneAppType -ODataType "microsoft.graph.win32CatalogApp") `
    "Get-FriendlyIntuneAppType: win32CatalogApp maps the same as win32LobApp (works without the leading #)"
Assert-Equal "Microsoft 365 Apps (Windows 10 and later)" (Get-FriendlyIntuneAppType -ODataType "#microsoft.graph.officeSuiteApp") `
    "Get-FriendlyIntuneAppType: officeSuiteApp maps to the Microsoft 365 Apps label"
Assert-Equal "Microsoft Store app (new)" (Get-FriendlyIntuneAppType -ODataType "#microsoft.graph.winGetApp") `
    "Get-FriendlyIntuneAppType: winGetApp maps to the new Microsoft Store app label"
Assert-Equal "" (Get-FriendlyIntuneAppType -ODataType "") `
    "Get-FriendlyIntuneAppType: blank input returns blank, not an error"
Assert-Equal "Some Unmapped Type" (Get-FriendlyIntuneAppType -ODataType "#microsoft.graph.someUnmappedType") `
    "Get-FriendlyIntuneAppType: an unrecognized type still gets a readable, space-separated fallback label"

# -----------------------------------------------------------------
# Get-FriendlyMinOsRelease / Get-ParsedMinOsRelease
# -----------------------------------------------------------------
# All three of these raw spellings have been observed live for the exact
# same minimumSupportedWindowsRelease property - the whole point of this
# function is recognizing all of them as the same underlying release.
Assert-Equal "Windows 11 21H2" (Get-FriendlyMinOsRelease -RawValue "W11_21H2") `
    "Get-FriendlyMinOsRelease: W11_21H2 (IntuneWin32App module convention)"
Assert-Equal "Windows 11 21H2" (Get-FriendlyMinOsRelease -RawValue "Windows11_21H2") `
    "Get-FriendlyMinOsRelease: Windows11_21H2 (Intune portal's own spelling)"
Assert-Equal "Windows 10 21H1" (Get-FriendlyMinOsRelease -RawValue "21H1") `
    "Get-FriendlyMinOsRelease: a bare release with no major-version marker defaults to Windows 10"
Assert-Equal "Windows 10 21H1" (Get-FriendlyMinOsRelease -RawValue "v10_21H1") `
    "Get-FriendlyMinOsRelease: legacy v10_ prefix"
Assert-Equal "Windows 10 20H2" (Get-FriendlyMinOsRelease -RawValue "v10_2H20") `
    "Get-FriendlyMinOsRelease: legacy property's own digit-swapped 20H2 spelling is un-swapped"
Assert-Equal "" (Get-FriendlyMinOsRelease -RawValue "") `
    "Get-FriendlyMinOsRelease: blank input returns blank, not an error"
$parsedForCompare1 = Get-ParsedMinOsRelease -RawValue "W11_21H2"
$parsedForCompare2 = Get-ParsedMinOsRelease -RawValue "Windows11_21H2"
Assert-Equal $true ($parsedForCompare1.Major -eq $parsedForCompare2.Major -and $parsedForCompare1.Release -eq $parsedForCompare2.Release) `
    "Get-ParsedMinOsRelease: two different raw spellings of the same release parse as equal"

# -----------------------------------------------------------------
# Test-AppHasCustomConfig
# -----------------------------------------------------------------
$Global:App.Apps.Clear()
$uncommonApp = [pscustomobject]@{ appName = "Some Custom App"; wingetId = ""; metadata = $null }
Assert-Equal $true (Test-AppHasCustomConfig -App $uncommonApp) `
    "Test-AppHasCustomConfig: an uncommon app (no Winget ID) is always Yes - no shared default to compare against"

$wingetAppNoMetadata = [pscustomobject]@{ appName = "Some Winget App"; wingetId = "some.app"; metadata = $null }
Assert-Equal $false (Test-AppHasCustomConfig -App $wingetAppNoMetadata) `
    "Test-AppHasCustomConfig: a Winget app with no saved metadata is No - nothing to have customized yet"

$defaultsForCompare = Get-DefaultAppMetadata -AppName "Some Winget App" -WingetId "some.app" -Uncommon $false
$wingetAppDefaultMetadata = [pscustomobject]@{ appName = "Some Winget App"; wingetId = "some.app"; metadata = $defaultsForCompare }
Assert-Equal $false (Test-AppHasCustomConfig -App $wingetAppDefaultMetadata) `
    "Test-AppHasCustomConfig: a Winget app whose saved metadata exactly matches the computed defaults is No"

$customizedMetadata = $defaultsForCompare.PSObject.Copy()
$customizedMetadata.installCommand = "custom-install.exe /silent"
$wingetAppCustomMetadata = [pscustomobject]@{ appName = "Some Winget App"; wingetId = "some.app"; metadata = $customizedMetadata }
Assert-Equal $true (Test-AppHasCustomConfig -App $wingetAppCustomMetadata) `
    "Test-AppHasCustomConfig: a Winget app whose saved install command differs from the default is Yes"

# App version is a fact about the package, not a setting; featured is one.
$versionedMetadata = $defaultsForCompare.PSObject.Copy()
$versionedMetadata.appVersion = "24.08"
Assert-Equal $false (Test-AppHasCustomConfig -App ([pscustomobject]@{ appName = "Some Winget App"; wingetId = "some.app"; metadata = $versionedMetadata })) `
    "Test-AppHasCustomConfig: an App version alone doesn't make an app custom"
$featuredMetadata = $defaultsForCompare.PSObject.Copy()
$featuredMetadata.isFeatured = $true
Assert-Equal $true (Test-AppHasCustomConfig -App ([pscustomobject]@{ appName = "Some Winget App"; wingetId = "some.app"; metadata = $featuredMetadata })) `
    "Test-AppHasCustomConfig: being featured is a setting, so it does"

# App version / Featured app: compared once recorded, skipped while the
# catalog entry predates them ($null), so upgrading doesn't flag every app.
$unrecordedLocal = [pscustomobject]@{ description = "d"; appVersion = $null; isFeatured = $null }
$liveVersioned = [pscustomobject]@{ description = "d"; appVersion = "24.08"; isFeatured = $true }
$unrecordedDiffs = @(Get-CatalogMetadataFieldDiffs -Local $unrecordedLocal -Remote $liveVersioned | Where-Object { $_.Field -in @("App version", "Featured app") })
Assert-Equal 0 $unrecordedDiffs.Count "Get-CatalogMetadataFieldDiffs: App version/Featured app never recorded locally are not differences"
$recordedLocal = [pscustomobject]@{ description = "d"; appVersion = "23.01"; isFeatured = $false }
$recordedDiffs = @(Get-CatalogMetadataFieldDiffs -Local $recordedLocal -Remote $liveVersioned | ForEach-Object { $_.Field })
Assert-True ($recordedDiffs -contains "App version") "Get-CatalogMetadataFieldDiffs: a recorded App version that differs is flagged"
Assert-True ($recordedDiffs -contains "Featured app") "Get-CatalogMetadataFieldDiffs: a recorded Featured app that differs is flagged"
$merged = Merge-CatalogMetadata -Remote $liveVersioned -Local $recordedLocal -KeepLocalFields @("App version")
Assert-Equal "23.01" $merged.appVersion "Merge-CatalogMetadata: keeping the local App version works by its label"
Assert-Equal $true $merged.isFeatured "Merge-CatalogMetadata: ...and leaves Featured app on Intune's value"

# -----------------------------------------------------------------
# ConvertTo-AppRecord
# -----------------------------------------------------------------
# A missing/null requiredFor/availableFor/uninstallFor in the source JSON
# used to load as @($null) - a ONE-element array containing $null, not an
# empty array (a PowerShell @() gotcha: @($null) always has Count 1) -
# which then miscounted an app with genuinely zero groups as "has a
# group" everywhere @($_.requiredFor).Count is checked, and crashed
# Show-RemoveGroupFromAppsDialog outright (CheckedListBox.Items.Add
# doesn't accept $null). This is the regression test for that fix.
$rawNoGroupFields = [pscustomobject]@{ appId = "id-1"; appName = "No Group Fields" }
$recordNoGroupFields = ConvertTo-AppRecord -Raw $rawNoGroupFields
Assert-Equal 0 @($recordNoGroupFields.requiredFor).Count `
    "ConvertTo-AppRecord: a source object with NO requiredFor property at all loads as an empty array, not [`$null]"
Assert-Equal 0 @($recordNoGroupFields.availableFor).Count `
    "ConvertTo-AppRecord: a source object with NO availableFor property at all loads as an empty array, not [`$null]"
Assert-Equal 0 @($recordNoGroupFields.uninstallFor).Count `
    "ConvertTo-AppRecord: a source object with NO uninstallFor property at all loads as an empty array, not [`$null]"

$rawExplicitNullGroups = [pscustomobject]@{ appId = "id-2"; appName = "Null Group Fields"; requiredFor = $null; availableFor = $null; uninstallFor = $null }
$recordExplicitNull = ConvertTo-AppRecord -Raw $rawExplicitNullGroups
Assert-Equal 0 @($recordExplicitNull.requiredFor).Count `
    "ConvertTo-AppRecord: an EXPLICIT `$null requiredFor (valid JSON 'null') also loads as an empty array"

$rawRealGroups = [pscustomobject]@{
    appId = "id-3"; appName = "Real Groups"
    requiredFor = @("GroupA", "GroupB"); availableFor = @("GroupC"); uninstallFor = @()
}
$recordRealGroups = ConvertTo-AppRecord -Raw $rawRealGroups
Assert-Equal "GroupA,GroupB" (($recordRealGroups.requiredFor) -join ",") `
    "ConvertTo-AppRecord: real requiredFor values pass through unchanged, in order"
Assert-Equal "GroupC" (($recordRealGroups.availableFor) -join ",") `
    "ConvertTo-AppRecord: real availableFor values pass through unchanged"
Assert-Equal 0 @($recordRealGroups.uninstallFor).Count `
    "ConvertTo-AppRecord: a genuinely empty (but present) uninstallFor array stays empty"

# -----------------------------------------------------------------
# Get-GroupFieldDiffs
# -----------------------------------------------------------------
$localAppNoDrift = [pscustomobject]@{ requiredFor = @("Deploy Dev"); availableFor = @("Company Portal"); uninstallFor = @() }
$remoteResultNoDrift = [pscustomobject]@{ RequiredGroupNames = @("Deploy Dev"); AvailableGroupNames = @("Company Portal"); UninstallGroupNames = @() }
Assert-Equal 0 @(Get-GroupFieldDiffs -LocalApp $localAppNoDrift -RemoteResult $remoteResultNoDrift).Count `
    "Get-GroupFieldDiffs: identical local/remote group sets produce zero diffs"

$localAppMultiReq = [pscustomobject]@{ requiredFor = @("B", "A"); availableFor = @(); uninstallFor = @() }
$remoteResultMultiReq = [pscustomobject]@{ RequiredGroupNames = @("A", "B"); AvailableGroupNames = @(); UninstallGroupNames = @() }
Assert-Equal 0 @(Get-GroupFieldDiffs -LocalApp $localAppMultiReq -RemoteResult $remoteResultMultiReq).Count `
    "Get-GroupFieldDiffs: same membership in a different order is NOT a diff (order-insensitive)"

$localAppRenamed = [pscustomobject]@{ requiredFor = @("Old Group Name"); availableFor = @(); uninstallFor = @() }
$remoteResultRenamed = [pscustomobject]@{ RequiredGroupNames = @("New Group Name"); AvailableGroupNames = @(); UninstallGroupNames = @() }
$diffsRenamed = @(Get-GroupFieldDiffs -LocalApp $localAppRenamed -RemoteResult $remoteResultRenamed)
Assert-Equal 1 $diffsRenamed.Count "Get-GroupFieldDiffs: a renamed group in one bucket produces exactly one diff row"
Assert-Equal "Required for" $diffsRenamed[0].Field "Get-GroupFieldDiffs: the diff is reported under the correct bucket label"
Assert-Equal "Old Group Name" $diffsRenamed[0].Local "Get-GroupFieldDiffs: Local shows the stale catalog name"
Assert-Equal "New Group Name" $diffsRenamed[0].Remote "Get-GroupFieldDiffs: Remote shows Intune's current live name"

$diffsNullInputs = @(Get-GroupFieldDiffs -LocalApp $null -RemoteResult $remoteResultNoDrift)
Assert-Equal 0 $diffsNullInputs.Count "Get-GroupFieldDiffs: a `$null LocalApp produces zero diffs rather than throwing"

# -----------------------------------------------------------------
# Format-GroupFieldDiffs - which side has which groups, not just which
# list differs
# -----------------------------------------------------------------
Assert-Equal "OK" (Format-GroupFieldDiffs -Diffs @()) "Format-GroupFieldDiffs: no differences reads OK"
$localOnlyApp = [pscustomobject]@{ requiredFor = @(); availableFor = @("GroupB", "GroupA"); uninstallFor = @() }
$remoteNothing = [pscustomobject]@{ RequiredGroupNames = @(); AvailableGroupNames = @(); UninstallGroupNames = @() }
Assert-Equal "1 differ: Available for - catalog: GroupA, GroupB | Intune: (none)" `
    (Format-GroupFieldDiffs -Diffs (Get-GroupFieldDiffs -LocalApp $localOnlyApp -RemoteResult $remoteNothing)) `
    "Format-GroupFieldDiffs: groups only in the catalog say Intune has none"
$remoteOnlyReq = [pscustomobject]@{ RequiredGroupNames = @("All Devices"); AvailableGroupNames = @("GroupA", "GroupB"); UninstallGroupNames = @() }
Assert-Equal "1 differ: Required for - catalog: (none) | Intune: All Devices" `
    (Format-GroupFieldDiffs -Diffs (Get-GroupFieldDiffs -LocalApp $localOnlyApp -RemoteResult $remoteOnlyReq)) `
    "Format-GroupFieldDiffs: a group only in Intune says the catalog has none"
Assert-Equal "2 differ: Required for - catalog: Old Group Name | Intune: New Group Name; Available for - catalog: (none) | Intune: X" `
    (Format-GroupFieldDiffs -Diffs @(
        [pscustomobject]@{ Field = "Required for"; Local = "Old Group Name"; Remote = "New Group Name" },
        [pscustomobject]@{ Field = "Available for"; Local = ""; Remote = "X" })) `
    "Format-GroupFieldDiffs: several lists are joined with '; '"

# -----------------------------------------------------------------
# ConvertTo-JsonStringLiteral - only ever exercised indirectly before
# (through ConvertTo-DetectionRuleJson), so a broken edge case here could
# have silently corrupted the catalog's own JSON files with no test
# actually pinning down the escaping rules directly.
# -----------------------------------------------------------------
Assert-Equal '""' (ConvertTo-JsonStringLiteral "") `
    "ConvertTo-JsonStringLiteral: an empty string becomes an empty JSON string literal"
Assert-Equal '""' (ConvertTo-JsonStringLiteral $null) `
    "ConvertTo-JsonStringLiteral: `$null is treated the same as an empty string, not an error"
Assert-Equal '"plain text"' (ConvertTo-JsonStringLiteral "plain text") `
    "ConvertTo-JsonStringLiteral: plain text with no special characters passes through unescaped"
Assert-Equal '"say \"hi\""' (ConvertTo-JsonStringLiteral 'say "hi"') `
    "ConvertTo-JsonStringLiteral: embedded double quotes are escaped"
Assert-Equal '"C:\\Program Files\\App"' (ConvertTo-JsonStringLiteral 'C:\Program Files\App') `
    "ConvertTo-JsonStringLiteral: backslashes (e.g. a Windows path) are escaped"
Assert-Equal '"a\\\"b"' (ConvertTo-JsonStringLiteral 'a\"b') `
    "ConvertTo-JsonStringLiteral: a backslash immediately followed by a quote escapes to \\\" - the backslash isn't itself swallowed into escaping the quote (order-of-replacement regression)"
Assert-Equal '"a\tb"' (ConvertTo-JsonStringLiteral "a`tb") `
    "ConvertTo-JsonStringLiteral: a literal tab character becomes the two-character \t escape"
Assert-Equal '"a\rb"' (ConvertTo-JsonStringLiteral "a`rb") `
    "ConvertTo-JsonStringLiteral: a literal CR character becomes the two-character \r escape"
Assert-Equal '"a\nb"' (ConvertTo-JsonStringLiteral "a`nb") `
    "ConvertTo-JsonStringLiteral: a literal LF character becomes the two-character \n escape"

# Round-trip check, not just a literal string comparison - confirms the
# escaped output is actually valid JSON that decodes back to the exact
# original value, for a value that exercises every escape rule at once.
$roundTripInput = "line1`r`nline2`ttabbed and a `"quote`" and a \backslash\"
$roundTripJson = ConvertTo-JsonStringLiteral $roundTripInput
$roundTripDecoded = $roundTripJson | ConvertFrom-Json
Assert-Equal $roundTripInput $roundTripDecoded `
    "ConvertTo-JsonStringLiteral: output round-trips through ConvertFrom-Json back to the exact original value"

# -----------------------------------------------------------------
# ConvertTo-CanonicalLineEndings
# -----------------------------------------------------------------
Assert-Equal "line1`nline2" (ConvertTo-CanonicalLineEndings "line1`r`nline2") `
    "ConvertTo-CanonicalLineEndings: CRLF is normalized to bare LF"
Assert-Equal "already`nlf" (ConvertTo-CanonicalLineEndings "already`nlf") `
    "ConvertTo-CanonicalLineEndings: bare LF passes through unchanged (idempotent)"
Assert-Equal "" (ConvertTo-CanonicalLineEndings "") `
    "ConvertTo-CanonicalLineEndings: blank input returns blank, not an error"

# -----------------------------------------------------------------
# ConvertTo-DetectionRuleJson - regression coverage for the WinMerge
# false-positive fix (live: Intune's own copy of a script came back with
# a trailing `r`n where the local catalog had a trailing `n, incorrectly
# flagging "Detection rule" as 1 field differing when the script was
# otherwise byte-identical).
# -----------------------------------------------------------------
$detLf = [pscustomobject]@{ Type = "Script"; Script_Content = "if (Test-Path 'x') { exit 0 }; exit 1`n" }
$detCrlf = [pscustomobject]@{ Type = "Script"; Script_Content = "if (Test-Path 'x') { exit 0 }; exit 1`r`n" }
$detNoTrailing = [pscustomobject]@{ Type = "Script"; Script_Content = "if (Test-Path 'x') { exit 0 }; exit 1" }
$detExtraBlankLines = [pscustomobject]@{ Type = "Script"; Script_Content = "if (Test-Path 'x') { exit 0 }; exit 1`r`n`r`n  " }
$jsonLf = ConvertTo-DetectionRuleJson -DetectionRule $detLf -IndentLevel 0
$jsonCrlf = ConvertTo-DetectionRuleJson -DetectionRule $detCrlf -IndentLevel 0
$jsonNoTrailing = ConvertTo-DetectionRuleJson -DetectionRule $detNoTrailing -IndentLevel 0
$jsonExtraBlankLines = ConvertTo-DetectionRuleJson -DetectionRule $detExtraBlankLines -IndentLevel 0
Assert-Equal $jsonLf $jsonCrlf `
    "ConvertTo-DetectionRuleJson: a trailing LF vs. a trailing CRLF on an otherwise-identical script produce identical JSON (WinMerge regression)"
Assert-Equal $jsonLf $jsonNoTrailing `
    "ConvertTo-DetectionRuleJson: a trailing newline vs. no trailing newline at all also produce identical JSON"
Assert-Equal $jsonLf $jsonExtraBlankLines `
    "ConvertTo-DetectionRuleJson: extra trailing blank lines/whitespace also normalize to the same JSON"

$detRealChange = [pscustomobject]@{ Type = "Script"; Script_Content = "if (Test-Path 'x') { exit 0 }; exit 1`n; exit 2" }
$jsonRealChange = ConvertTo-DetectionRuleJson -DetectionRule $detRealChange -IndentLevel 0
Assert-True ($jsonLf -ne $jsonRealChange) `
    "ConvertTo-DetectionRuleJson: a genuine content change (not just trailing whitespace) still produces different JSON"

# -----------------------------------------------------------------
# Get-WingetIdFromInstallCommand
# -----------------------------------------------------------------
# Intune has no Winget ID field, so an imported app looked uncommon even
# when its install command plainly said which Winget package it is.
$wingetInstall = Get-CreateAppTemplates -WingetId '7zip.7zip' -Uncommon $false
Assert-Equal '7zip.7zip' (Get-WingetIdFromInstallCommand -InstallCommand $wingetInstall.Install) `
    "Get-WingetIdFromInstallCommand: reads back the ID out of this tool's OWN generated install command"
Assert-Equal '7zip.7zip' (Get-WingetIdFromInstallCommand -InstallCommand $wingetInstall.Uninstall) `
    "Get-WingetIdFromInstallCommand: ...and out of the uninstall command, -Uninstall switch and all"
Assert-Equal 'Mozilla.Firefox' (Get-WingetIdFromInstallCommand -InstallCommand "powershell.exe -File Winget-Install.ps1 -AppIDs 'Mozilla.Firefox'") `
    "Get-WingetIdFromInstallCommand: single quotes too"
Assert-Equal 'Mozilla.Firefox' (Get-WingetIdFromInstallCommand -InstallCommand "powershell.exe -File Winget-Install.ps1 -AppIDs Mozilla.Firefox") `
    "Get-WingetIdFromInstallCommand: and unquoted"
Assert-Equal 'Google.Chrome' (Get-WingetIdFromInstallCommand -InstallCommand 'winget install --id Google.Chrome -e --silent') `
    "Get-WingetIdFromInstallCommand: a plain winget command says the same thing another way"

# Quoting does not mean "all of this is the ID". A real, live command -
# the one that caught this - puts the extra arguments inside the SAME
# quoted string, and taking it whole produced a Winget ID with spaces and
# switches in it. An identifier never contains a space.
Assert-Equal 'Adobe.Acrobat.Reader.64-bit' (Get-WingetIdFromInstallCommand -InstallCommand '%SystemRoot%\sysnative\WindowsPowerShell\v1.0\powershell.exe -ExecutionPolicy Bypass -NoProfile -File "C:\Program Files\Winget-AutoUpdate\Winget-Install.ps1" -AppIDs "Adobe.Acrobat.Reader.64-bit --scope machine --override "') `
    "Get-WingetIdFromInstallCommand: arguments riding along inside the quotes are not part of the ID"
Assert-Equal 'Adobe.Acrobat.Reader.64-bit' (Get-WingetIdFromInstallCommand -InstallCommand '... Winget-Install.ps1 -AppIDs "Adobe.Acrobat.Reader.64-bit --scope machine"') `
    "Get-WingetIdFromInstallCommand: ...however many of them there are"
Assert-Equal 'Adobe.Acrobat.Reader.64-bit' (Get-WingetIdFromInstallCommand -InstallCommand 'winget install --id Adobe.Acrobat.Reader.64-bit --scope machine --silent') `
    "Get-WingetIdFromInstallCommand: the plain winget form stops at the ID too"
Assert-Equal '' (Get-WingetIdFromInstallCommand -InstallCommand '... Winget-Install.ps1 -AppIDs "--scope machine"') `
    "Get-WingetIdFromInstallCommand: a switch where the ID should be is not an ID"

# Where guessing would be worse than not guessing - a wrong Winget ID is
# what a later deploy would go and install.
Assert-Equal '' (Get-WingetIdFromInstallCommand -InstallCommand 'powershell.exe -File Winget-Install.ps1 -AppIDs "One.App,Two.App"') `
    "Get-WingetIdFromInstallCommand: several IDs in one command fills nothing - the catalog holds one"
Assert-Equal '' (Get-WingetIdFromInstallCommand -InstallCommand 'winget install 7zip --silent') `
    "Get-WingetIdFromInstallCommand: a bare winget search term is not an ID"
Assert-Equal '' (Get-WingetIdFromInstallCommand -InstallCommand 'setup.exe /S /NORESTART') `
    "Get-WingetIdFromInstallCommand: an ordinary installer command fills nothing"
Assert-Equal '' (Get-WingetIdFromInstallCommand -InstallCommand '') `
    "Get-WingetIdFromInstallCommand: nothing in, nothing out"
Assert-Equal '' (Get-WingetIdFromInstallCommand -InstallCommand $null) `
    "Get-WingetIdFromInstallCommand: null in, nothing out"

# The round trip that matters: what this tool generates, it can read back
# - so an app it deployed and then re-imported is recognised as its own.
foreach ($roundTripId in @('7zip.7zip', 'Microsoft.VisualStudioCode', 'Notepad++.Notepad++')) {
    $generated = Get-CreateAppTemplates -WingetId $roundTripId -Uncommon $false
    Assert-Equal $roundTripId (Get-WingetIdFromInstallCommand -InstallCommand $generated.Install) `
        "Get-WingetIdFromInstallCommand: round trips '$roundTripId' through the generated command"
}

# -----------------------------------------------------------------
# ConvertTo-CatalogMetadataFromFetch
# -----------------------------------------------------------------
# Adding an app from Intune fetches the whole app and used to store
# $null, so imported entries arrived as shells and their dependencies -
# which deploy order, the dependency overview and the audit all read -
# were lost with everything else.
$fetched = [pscustomobject]@{
    Description             = "A description"
    Publisher               = "A publisher"
    Owner                   = "An owner"
    Developer               = "A developer"
    InformationUrl          = "https://example.invalid/info"
    PrivacyInformationUrl   = "https://example.invalid/privacy"
    Notes                   = "Some notes"
    DisplayVersion          = "24.08"
    IsFeatured              = $true
    InstallCommandLine      = "setup.exe /S"
    UninstallCommandLine    = "uninstall.exe /S"
    AllowedArchitectures    = "x64"
    ApplicableArchitectures = "x86,x64"
    RunAsAccount            = "system"
    MinimumSupportedWindowsRelease = "W11_22H2"
    MinOSPropertyName       = "Windows10_1809"
    DetectionRule           = [pscustomobject]@{ Type = "File"; File_Path = "C:\App"; File_Name = "app.exe"; File_DetectionType = "exists" }
    Dependencies            = @("Base Runtime", "Shared Library")
    MinDiskSpaceMB          = 100
    MinMemoryMB             = 2048
    MinProcessors           = 2
    MinCpuSpeedMHz          = 1400
    InstallTimeMinutes      = 45
    DeviceRestartBehavior   = "basedOnReturnCode"
    AllowAvailableUninstall = $true
    ReturnCodes             = @([pscustomobject]@{ returnCode = 3010; type = "softReboot" })
}
$mapped = ConvertTo-CatalogMetadataFromFetch -Fetched $fetched
Assert-Equal "setup.exe /S" $mapped.installCommand "ConvertTo-CatalogMetadataFromFetch: the install command survives the round trip"
Assert-Equal "uninstall.exe /S" $mapped.uninstallCommand "ConvertTo-CatalogMetadataFromFetch: so does the uninstall command"
Assert-Equal "https://example.invalid/privacy" $mapped.privacyUrl "ConvertTo-CatalogMetadataFromFetch: privacyInformationUrl lands on the catalog's privacyUrl"
Assert-Equal "system" $mapped.installContext "ConvertTo-CatalogMetadataFromFetch: runAsAccount lands on installContext"
Assert-Equal "24.08" $mapped.appVersion "ConvertTo-CatalogMetadataFromFetch: displayVersion lands on appVersion"
Assert-Equal $true $mapped.isFeatured "ConvertTo-CatalogMetadataFromFetch: isFeatured comes across"
Assert-Equal 2 @($mapped.dependencies).Count "ConvertTo-CatalogMetadataFromFetch: dependencies are kept - the whole point"
Assert-True (@($mapped.dependencies) -contains "Base Runtime") "ConvertTo-CatalogMetadataFromFetch: ...by name, as the catalog stores them"
Assert-Equal "exists" $mapped.detectionRule.File_DetectionType "ConvertTo-CatalogMetadataFromFetch: the detection rule comes across whole"
Assert-Equal 3010 @($mapped.returnCodes)[0].returnCode "ConvertTo-CatalogMetadataFromFetch: return codes keep their code"
Assert-Equal "softReboot" @($mapped.returnCodes)[0].type "ConvertTo-CatalogMetadataFromFetch: ...and their type"

# Two fields where Intune offers more than one answer, and the app
# already had a settled opinion about which wins - this mapper must not
# invent a second one.
Assert-Equal "x64" $mapped.architecture "ConvertTo-CatalogMetadataFromFetch: allowed architectures win over applicable"
Assert-Equal "W11_22H2" $mapped.minOSKey "ConvertTo-CatalogMetadataFromFetch: the current Windows-release property wins over the legacy one"
$legacyOnly = $fetched.PSObject.Copy()
$legacyOnly | Add-Member -NotePropertyName MinimumSupportedWindowsRelease -NotePropertyValue $null -Force
$legacyOnly | Add-Member -NotePropertyName AllowedArchitectures -NotePropertyValue "none" -Force
$mappedLegacy = ConvertTo-CatalogMetadataFromFetch -Fetched $legacyOnly
Assert-Equal "Windows10_1809" $mappedLegacy.minOSKey "ConvertTo-CatalogMetadataFromFetch: an app never touched since the property changed falls back to the legacy one"
Assert-Equal "x86,x64" $mappedLegacy.architecture "ConvertTo-CatalogMetadataFromFetch: ...and 'none' allowed falls back to applicable"

# The shape has to match what the catalog writer expects, or the fields
# round-trip to disk as nothing. Checked against the writer itself rather
# than a list copied out of it.
$importedRecord = ConvertTo-AppRecord -Raw ([pscustomobject]@{ appName = "Imported"; appId = "id-1"; metadata = $mapped })
Assert-Equal "setup.exe /S" $importedRecord.metadata.installCommand "ConvertTo-CatalogMetadataFromFetch: the record reader keeps the install command"
Assert-Equal 2 @($importedRecord.metadata.dependencies).Count "ConvertTo-CatalogMetadataFromFetch: ...and the dependencies"

# And an app imported this way must not then report itself as differing
# from the Intune app it was just read from.
$selfDiffs = @(Get-CatalogMetadataFieldDiffs -Local $mapped -Remote $mapped -OdataType 'win32LobApp')
Assert-Equal 0 $selfDiffs.Count "ConvertTo-CatalogMetadataFromFetch: an app imported from Intune does not immediately differ from Intune"

$noneFetched = ConvertTo-CatalogMetadataFromFetch -Fetched $null
Assert-True ($null -eq $noneFetched) "ConvertTo-CatalogMetadataFromFetch: nothing fetched is nothing stored, not an empty shell"

# -----------------------------------------------------------------
# Get-ComparableDetectionRule
# -----------------------------------------------------------------
# An app deployed by this tool, audited straight afterwards, reported
# "Detection rule" differing because the catalog kept the operator and
# value boxes from before the type was switched to "exists", and
# CreateApp.ps1 never sends those two for "exists" - so Intune had no
# File_DetectionValue for the "1" sitting in the catalog. Nothing the
# user could do about it, on every audit, forever.
$fileExistsLocal = [pscustomobject]@{
    Type = "File"; File_Path = "C:\Program Files\App"; File_Name = "app.exe"
    File_Check32Bit = $false; File_DetectionType = "exists"
    File_Operator = "greaterThanOrEqual"; File_DetectionValue = "1"
}
$fileExistsLive = [pscustomobject]@{
    Type = "File"; File_Path = "C:\Program Files\App"; File_Name = "app.exe"
    File_Check32Bit = $false; File_DetectionType = "exists"
    File_Operator = $null; File_DetectionValue = $null
}
Assert-Equal (ConvertTo-DetectionRuleJson -DetectionRule (Get-ComparableDetectionRule -DetectionRule $fileExistsLocal) -IndentLevel 0) `
             (ConvertTo-DetectionRuleJson -DetectionRule (Get-ComparableDetectionRule -DetectionRule $fileExistsLive) -IndentLevel 0) `
    "Get-ComparableDetectionRule: a File/exists rule ignores the operator and value that type never sends"
Assert-Equal 0 @(Get-CatalogMetadataFieldDiffs -Local ([pscustomobject]@{ detectionRule = $fileExistsLocal }) `
                                               -Remote ([pscustomobject]@{ detectionRule = $fileExistsLive }) -OdataType 'win32LobApp').Count `
    "Get-CatalogMetadataFieldDiffs: that app reports no difference at all"

# The same fields still count for a type that DOES use them - the fix
# must not blind the check to a real detection change.
$fileVersionLocal = [pscustomobject]@{
    Type = "File"; File_Path = "C:\Program Files\App"; File_Name = "app.exe"
    File_Check32Bit = $false; File_DetectionType = "version"
    File_Operator = "greaterThanOrEqual"; File_DetectionValue = "2"
}
$fileVersionLive = $fileVersionLocal.PSObject.Copy()
$fileVersionLive | Add-Member -NotePropertyName File_DetectionValue -NotePropertyValue "1" -Force
Assert-Equal 1 @(Get-CatalogMetadataFieldDiffs -Local ([pscustomobject]@{ detectionRule = $fileVersionLocal }) `
                                               -Remote ([pscustomobject]@{ detectionRule = $fileVersionLive }) -OdataType 'win32LobApp').Count `
    "Get-ComparableDetectionRule: a File/version rule still reports a genuinely different value"

# Registry and MSI have the same shape of leftover field.
$regExistsLocal = [pscustomobject]@{
    Type = "Registry"; Reg_KeyPath = "HKLM:\SOFTWARE\App"; Reg_ValueName = "Installed"
    Reg_Check32Bit = $false; Reg_DetectionType = "exists"
    Reg_Operator = "equal"; Reg_DetectionValue = "1"
}
$regExistsLive = $regExistsLocal.PSObject.Copy()
$regExistsLive | Add-Member -NotePropertyName Reg_Operator -NotePropertyValue $null -Force
$regExistsLive | Add-Member -NotePropertyName Reg_DetectionValue -NotePropertyValue $null -Force
Assert-Equal 0 @(Get-CatalogMetadataFieldDiffs -Local ([pscustomobject]@{ detectionRule = $regExistsLocal }) `
                                               -Remote ([pscustomobject]@{ detectionRule = $regExistsLive }) -OdataType 'win32LobApp').Count `
    "Get-ComparableDetectionRule: a Registry/exists rule ignores its unused operator and value too"

$msiLocal = [pscustomobject]@{ Type = "Msi"; Msi_ProductCode = "{GUID}"; Msi_VersionOperator = "notConfigured"; Msi_Version = "1.2.3" }
$msiLive = $msiLocal.PSObject.Copy()
$msiLive | Add-Member -NotePropertyName Msi_Version -NotePropertyValue $null -Force
Assert-Equal 0 @(Get-CatalogMetadataFieldDiffs -Local ([pscustomobject]@{ detectionRule = $msiLocal }) `
                                               -Remote ([pscustomobject]@{ detectionRule = $msiLive }) -OdataType 'win32LobApp').Count `
    "Get-ComparableDetectionRule: an MSI rule with no version operator ignores the version it never sends"

# Comparison only - what gets written to the catalog keeps every field,
# so switching the type back in the editor still has the old value.
Assert-Equal "1" ([string](ConvertTo-AppRecord -Raw ([pscustomobject]@{
        appName = "X"; metadata = [pscustomobject]@{ detectionRule = $fileExistsLocal }
    })).metadata.detectionRule.File_DetectionValue) `
    "Get-ComparableDetectionRule: the stored catalog record still carries the unused value"

# -----------------------------------------------------------------
# Get-CatalogMetadataFieldDiffs - same normalization extended to Notes/
# Install command/Uninstall command (also Multiline textboxes, just as
# able to pick up a CRLF-vs-LF-only difference against Intune's own
# copy as the detection script was).
# -----------------------------------------------------------------
$localMetaMultiline = $localMeta | Select-Object *
$localMetaMultiline.installCommand = "line1`nline2`n"
$localMetaMultiline.notes = "some notes`n"
$remoteMetaMultilineSameContent = $localMetaMultiline | Select-Object *
$remoteMetaMultilineSameContent.installCommand = "line1`r`nline2`r`n"
$remoteMetaMultilineSameContent.notes = "some notes`r`n"
$diffsMultilineSame = Get-CatalogMetadataFieldDiffs -Local $localMetaMultiline -Remote $remoteMetaMultilineSameContent
Assert-Equal 0 $diffsMultilineSame.Count `
    "Get-CatalogMetadataFieldDiffs: a CRLF-vs-LF-only difference in Install command/Notes is not flagged as a diff"

$remoteMetaMultilineRealChange = $localMetaMultiline | Select-Object *
$remoteMetaMultilineRealChange.installCommand = "line1`r`nline2-changed`r`n"
$diffsMultilineRealChange = Get-CatalogMetadataFieldDiffs -Local $localMetaMultiline -Remote $remoteMetaMultilineRealChange
Assert-True (@($diffsMultilineRealChange | ForEach-Object { $_.Field }) -contains "Install command") `
    "Get-CatalogMetadataFieldDiffs: a genuine content change in Install command (not just line endings) is still flagged"

# =================================================================
# Graph request log lines (GraphLog.ps1)
# =================================================================
Assert-Equal "/beta/deviceAppManagement/mobileApps/abc" (Get-GraphRequestPath "https://graph.microsoft.com/beta/deviceAppManagement/mobileApps/abc") `
    "Get-GraphRequestPath: the graph.microsoft.com host is dropped, the version and path kept"
$longPath = Get-GraphRequestPath ("https://graph.microsoft.com/v1.0/groups?`$filter=" + ("x" * 300))
Assert-True ($longPath.Length -eq 180 -and $longPath.EndsWith("...")) `
    "Get-GraphRequestPath: a very long address is cut to 180 characters, marked with ..."

Assert-Equal "11111111-2222-3333-4444-555555555555" (Get-GraphRequestId '{"error":{"code":"NotFound","innerError":{"date":"2026-09-17T10:00:00","request-id":"11111111-2222-3333-4444-555555555555"}}}') `
    "Get-GraphRequestId: finds request-id in a Graph error body"
Assert-Equal "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee" (Get-GraphRequestId "Status: 404 (NotFound) client-request-id: aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee") `
    "Get-GraphRequestId: finds client-request-id in plain error text"
Assert-Null (Get-GraphRequestId "Response status code does not indicate success: Forbidden") `
    "Get-GraphRequestId: nothing when there's no id"

Assert-Equal "[GRAPH] PATCH /beta/deviceAppManagement/mobileApps/abc -> OK (310 ms)" (ConvertTo-GraphLogLine -Method "patch" -Uri "https://graph.microsoft.com/beta/deviceAppManagement/mobileApps/abc" -Milliseconds 310) `
    "ConvertTo-GraphLogLine: a successful request - upper-case method, short path, duration"
$failedLine = ConvertTo-GraphLogLine -Method "DELETE" -Uri "https://graph.microsoft.com/beta/x" -Milliseconds 40 `
    -ErrorText "NotFound (Not Found)`nat line 12" -Detail '{"error":{"innerError":{"request-id":"11111111-2222-3333-4444-555555555555"}}}'
Assert-Equal "[GRAPH] DELETE /beta/x -> FAILED (40 ms): NotFound (Not Found) (request-id 11111111-2222-3333-4444-555555555555)" $failedLine `
    "ConvertTo-GraphLogLine: a failed request - first line of the error plus Graph's request-id"
Assert-True ((ConvertTo-GraphLogLine -Method GET -Uri "https://graph.microsoft.com/v1.0/me" -Milliseconds 1 -ErrorText ("e" * 500)).Length -lt 300) `
    "ConvertTo-GraphLogLine: a huge error message is shortened"

# "BadRequest (Bad Request)" says nothing; Graph's body says which property
# it disliked, and that's the whole point of reading the log.
Assert-Equal "Invalid select column: Foo" (Get-GraphErrorBodyMessage '{"error":{"code":"BadRequest","message":"Invalid select column: Foo"}}') `
    "Get-GraphErrorBodyMessage: the message out of a Graph error body"
Assert-Equal "Plain shape" (Get-GraphErrorBodyMessage '{"message":"Plain shape"}') `
    "Get-GraphErrorBodyMessage: a body that isn't wrapped in 'error'"
Assert-Equal "Not JSON at all" (Get-GraphErrorBodyMessage 'gateway said "message": "Not JSON at all" and stopped') `
    "Get-GraphErrorBodyMessage: falls back to matching text when the body isn't JSON"
Assert-Null (Get-GraphErrorBodyMessage '') "Get-GraphErrorBodyMessage: nothing to add for an empty body"
Assert-Null (Get-GraphErrorBodyMessage '<html>503</html>') "Get-GraphErrorBodyMessage: nothing to add when there's no message"
$badRequestLine = ConvertTo-GraphLogLine -Method POST -Uri "https://graph.microsoft.com/beta/deviceManagement/reports/getDeviceInstallStatusReport" `
    -Milliseconds 323 -ErrorText "Response status code does not indicate success: BadRequest (Bad Request)." `
    -Detail '{"error":{"code":"BadRequest","message":"Resource not found for the segment ''getDeviceInstallStatusReport''."}}'
# This exact line is what identified a wrong endpoint name as the cause -
# "BadRequest (Bad Request)" alone had pointed at the request body instead.
Assert-True ($badRequestLine -like "*Resource not found for the segment*") `
    "ConvertTo-GraphLogLine: a BadRequest carries Graph's own explanation" $badRequestLine

# A failure inside a runspace arrives wrapped in EndInvoke plumbing
$wrapped = New-Object System.Management.Automation.MethodInvocationException(
    'Exception calling "EndInvoke" with "1" argument(s): "Could not read the install status report"',
    (New-Object System.InvalidOperationException("Could not read the install status report")))
Assert-Equal "Could not read the install status report" (Get-InnermostErrorMessage $wrapped) `
    "Get-InnermostErrorMessage: unwraps the EndInvoke wrapper"
Assert-Equal "plain" (Get-InnermostErrorMessage (New-Object System.Exception("plain"))) `
    "Get-InnermostErrorMessage: an unwrapped exception is returned as is"
Assert-Equal "" (Get-InnermostErrorMessage $null) "Get-InnermostErrorMessage: no exception, no message"

Assert-Null (ConvertTo-GraphReadSummary -Count 0 -Milliseconds 0) `
    "ConvertTo-GraphReadSummary: no line when there were no reads"
Assert-Equal "[GRAPH] 3 read request(s) (450 ms)" (ConvertTo-GraphReadSummary -Count 3 -Milliseconds 450) `
    "ConvertTo-GraphReadSummary: under a second shows milliseconds"
Assert-Equal "[GRAPH] Intune app lookup: 12 read request(s) (1.4 s)" (ConvertTo-GraphReadSummary -Count 12 -Milliseconds 1420 -Operation "Intune app lookup") `
    "ConvertTo-GraphReadSummary: a second or more shows seconds with a dot decimal, named by operation"

Assert-Equal "[RUN] winget search `"7zip`" -> 12 result(s) (2.3 s)" (ConvertTo-RunLogLine -Command 'winget search "7zip"' -Milliseconds 2310 -Result "12 result(s)") `
    "ConvertTo-RunLogLine: a finished command with its result"
Assert-Equal "[RUN] winget search `"x`" -> FAILED (30 s): winget search timed out after 30 seconds." (ConvertTo-RunLogLine -Command 'winget search "x"' -Milliseconds 30000 -ErrorText "winget search timed out after 30 seconds.`nmore") `
    "ConvertTo-RunLogLine: a failed command with the first line of its error"
Assert-Equal "[RUN] tool.exe -> OK (5 ms)" (ConvertTo-RunLogLine -Command "tool.exe" -Milliseconds 5) `
    "ConvertTo-RunLogLine: OK by default"# -----------------------------------------------------------------
# Install status report (GraphReports.ps1)
# -----------------------------------------------------------------
$sampleReport = @{
    Schema = @(@{ Column = "DeviceName" }, @{ Column = "UserPrincipalName" }, @{ Column = "AppInstallState_loc" }, @{ Column = "ErrorCode" })
    Values = @(
        @("PC-01", "ada@contoso.com", "Installed", 0),
        @("PC-02", "bob@contoso.com", "Failed", -2016345060)
    )
}
$reportRows = @(ConvertFrom-GraphReportTable $sampleReport)
Assert-Equal 2 $reportRows.Count "ConvertFrom-GraphReportTable: one row per Values entry"
Assert-Equal "PC-02" $reportRows[1]["DeviceName"] "ConvertFrom-GraphReportTable: cells are keyed by their column name"
Assert-Equal 0 (@(ConvertFrom-GraphReportTable $null)).Count "ConvertFrom-GraphReportTable: no report means no rows"
$shortRow = @(ConvertFrom-GraphReportTable @{ Schema = @(@{ Column = "A" }, @{ Column = "B" }); Values = @(, @("only-a")) })
Assert-Equal "only-a" $shortRow[0]["A"] "ConvertFrom-GraphReportTable: a row shorter than the schema keeps the cells it has"
Assert-Equal "" "$($shortRow[0]['B'])" "ConvertFrom-GraphReportTable: the missing cells of a short row are empty"

Assert-Equal "ada@contoso.com" (Get-ReportColumnValue $reportRows[0] @('UserPrincipalName', 'UserName')) `
    "Get-ReportColumnValue: takes the first column name that exists"
Assert-Equal "" (Get-ReportColumnValue $reportRows[0] @('NoSuchColumn')) `
    "Get-ReportColumnValue: a missing column is empty, not an error"

Assert-Equal "" (Format-InstallStatusError 0) "Format-InstallStatusError: 0 means no error"
Assert-Equal "" (Format-InstallStatusError "") "Format-InstallStatusError: blank means no error"
Assert-Equal "0x87D10324 (-2016345308)" (Format-InstallStatusError -2016345308) `
    "Format-InstallStatusError: a negative code shows the searchable hex form too"

Assert-Equal '' (ConvertTo-InstallStatusRow ([pscustomobject]@{ DeviceName = 'PC-E0'; AppInstallState_loc = 'Installed'; AppInstallStateDetails_loc = 'E0' })).Detail "ConvertTo-InstallStatusRow (2.80.4): Intune's no-detail code E0 isn't shown as a detail"
$installed = ConvertTo-InstallStatusRow $reportRows[0]
Assert-Equal "PC-01" $installed.DeviceName "ConvertTo-InstallStatusRow: device name"
Assert-Equal "Installed" $installed.State "ConvertTo-InstallStatusRow: prefers the report's own state text"
Assert-Equal "" $installed.ErrorCode "ConvertTo-InstallStatusRow: no error code for a successful install"
# 2.54.5: a detail given only as a number is said in words; 2000 ("see the error code") only when there is none.
# 2.54.5: a starter script's $SettingsVersion raised by hand isn't "newer scripts", and updating never lowers it.
$stS = { param($v, $body) "# x`n`$SettingsVersion = '$v'`n$body" }
$stShip = @{ Install = (& $stS '1' 'a'); Uninstall = (& $stS '1' 'u'); Detect = (& $stS '1' 'd') }
$stRaised = Get-StarterScriptsTarget -Now @{ Install = (& $stS '2' 'a'); Uninstall = (& $stS '2' 'u'); Detect = (& $stS '2' 'd') } -Shipped $stShip
$stFixed = Get-StarterScriptsTarget -Now @{ Install = (& $stS '2' 'a'); Uninstall = (& $stS '2' 'u'); Detect = (& $stS '2' 'd') } -Shipped @{ Install = (& $stS '1' 'a-fixed'); Uninstall = (& $stS '1' 'u'); Detect = (& $stS '1' 'd') }
$stNewer = Get-StarterScriptsTarget -Now @{ Install = (& $stS '1' 'a'); Uninstall = (& $stS '1' 'u'); Detect = (& $stS '1' 'd') } -Shipped @{ Install = (& $stS '3' 'a'); Uninstall = (& $stS '3' 'u'); Detect = (& $stS '3' 'd') }
$stSame = Get-StarterScriptsTarget -Now $stShip -Shipped $stShip
$stOdd = Get-StarterScriptsTarget -Now @{ Install = (& $stS '1b' 'a'); Uninstall = (& $stS '1b' 'u'); Detect = (& $stS '1b' 'd') } -Shipped $stShip
Assert-True ($stOdd.Version -eq '1b' -and $stOdd.Install -like "*SettingsVersion = '1b'*" -and $stOdd.Current) "Get-StarterScriptsTarget (2.55.0): a version that isn't a whole number is kept as it is, not turned into -1" "$($stOdd.Version)"
Assert-True ($stRaised.Current -and $stRaised.Version -eq '2' -and $stRaised.Install -like "*SettingsVersion = '2'*" -and -not $stFixed.Current -and $stFixed.Version -eq '3' -and $stFixed.Detect -like "*SettingsVersion = '3'*" -and $stFixed.Install -like '*a-fixed*' -and -not $stNewer.Current -and $stNewer.Version -eq '3' -and $stSame.Current -and $stSame.Version -eq '1') "Get-StarterScriptsTarget (2.54.5): a version raised by hand isn't newer scripts and is kept; changed scripts go one higher; a higher shipped version is taken" "$($stRaised.Version)/$($stFixed.Version)/$($stNewer.Version)"
# 2.80.47: the rollout round is kept on Update scripts - the higher of the two, never raised - and isn't "newer scripts".
$stR = { param($v, $r, $body) "# x`n`$SettingsVersion = '$v'`n`$RolloutRound = $r`n$body" }
$stRk = Get-StarterScriptsTarget -Now @{ Install = (& $stR '1' 3 'a'); Uninstall = (& $stR '1' 3 'u'); Detect = (& $stR '1' 3 'd') } -Shipped @{ Install = (& $stR '1' 1 'a'); Uninstall = (& $stR '1' 1 'u'); Detect = (& $stR '1' 1 'd') }
$stRn = Get-StarterScriptsTarget -Now @{ Install = (& $stR '1' 2 'a'); Uninstall = (& $stR '1' 2 'u'); Detect = (& $stR '1' 2 'd') } -Shipped @{ Install = (& $stR '2' 1 'a2'); Uninstall = (& $stR '2' 1 'u'); Detect = (& $stR '2' 1 'd') }
Assert-True ($stRk.Current -and $stRk.Install -like '*RolloutRound = 3*' -and $stRk.Detect -like '*RolloutRound = 3*' -and -not $stRn.Current -and $stRn.Install -like '*RolloutRound = 2*' -and $stRn.Install -like '*a2*') 'Get-StarterScriptsTarget (2.80.47): Update scripts keeps the rollout round (the higher one, never raised); a round alone is not newer scripts'
Assert-True ((Get-RolloutRound "a`n`$RolloutRound = 4`nb") -eq 4 -and (Get-RolloutRound 'no round') -eq 0 -and (Set-RolloutRound "a`n  `$RolloutRound = 4`nb" 5) -eq "a`n  `$RolloutRound = 5`nb" -and (Set-RolloutRound 'no round' 5) -eq 'no round') 'Get-/Set-RolloutRound (2.80.47): read and set a set-up script''s rollout round; a script without one stays as it is'
# 2.54.5: install and detection scripts at different versions are found (each device would fail); the same, or none, is fine.
$vmBad = Get-ScriptVersionMismatch -Install "x`n`$SettingsVersion = '1'`n" -Detect "y`n  `$SettingsVersion = '2'`n"
Assert-True ($vmBad -like "*'1'*'2'*0x87D1041C*" -and -not (Get-ScriptVersionMismatch -Install "`$SettingsVersion = '2'" -Detect "`$SettingsVersion = '2'") -and -not (Get-ScriptVersionMismatch -Install 'no version' -Detect "`$SettingsVersion = '2'")) "Get-ScriptVersionMismatch (2.54.5): an install script and a detection script at different versions are said, with what to fix" $vmBad
$d2000 = ConvertTo-InstallStatusRow ([ordered]@{ DeviceName = "PC-04"; AppInstallState_loc = "Failed"; InstallStateDetail = 2000; ErrorCode = '' })
$d2000e = ConvertTo-InstallStatusRow ([ordered]@{ DeviceName = "PC-05"; AppInstallState_loc = "Failed"; InstallStateDetail = 2000; ErrorCode = -2016345060 })
Assert-True ($d2000.Detail -eq 'Failed - Intune gave no error code' -and $d2000e.Detail -eq '' -and (Get-InstallStateDetailText '5000' '') -eq 'Waits for a restart' -and (Get-InstallStateDetailText '-1001' '') -eq 'Not enough free disk space' -and (Get-InstallStateDetailText '7777' '') -eq 'Detail 7777' -and (Get-InstallStateDetailText 'Pending reboot' '') -eq 'Pending reboot') "Get-InstallStateDetailText (2.54.5): Intune's number details in words - 2000 says there is no error code only when there is none; unknown ones stay a number" "$($d2000.Detail)|$($d2000e.Detail)"
$numericState = ConvertTo-InstallStatusRow ([ordered]@{ DeviceName = "PC-03"; AppInstallState = 3 })
Assert-Equal "State 3" $numericState.State `
    "ConvertTo-InstallStatusRow: a state with no text column is shown as its number, not guessed"

Assert-Equal "2026-09-17 08:14" (Format-InstallStatusTime "2026-09-17 08:14:32") `
    "Format-InstallStatusTime: a timestamp without a zone keeps its time, without seconds"
Assert-Equal ([datetime]::Parse("2026-09-17T08:14:32Z").ToLocalTime().ToString("yyyy-MM-dd HH:mm")) (Format-InstallStatusTime "2026-09-17T08:14:32.7654321Z") `
    "Format-InstallStatusTime: a UTC timestamp from Graph is shown in this machine's time zone"
Assert-Equal "" (Format-InstallStatusTime "") "Format-InstallStatusTime: nothing stays nothing"
Assert-Equal "not a date" (Format-InstallStatusTime "not a date") "Format-InstallStatusTime: anything unparseable is left as it came"

# 2.41.1: the device's row and its user's row are one device; two users on one PC stay two rows; "E0" is no version.
$mrA = [pscustomobject]@{ DeviceName = 'NB-1'; DeviceId = 'd1'; UserName = ''; State = 'Install Pending'; Detail = ''; ErrorCode = ''; Version = ''; Platform = ''; LastSeen = '2026-12-01 12:40' }
$mrB = [pscustomobject]@{ DeviceName = 'NB-1'; DeviceId = 'd1'; UserName = 'ada@contoso.com'; State = 'Failed'; Detail = 'Office open'; ErrorCode = '0x0000426E (17006)'; Version = ''; Platform = ''; LastSeen = '2026-12-04 06:02' }
$mrC = [pscustomobject]@{ DeviceName = 'PC-2'; DeviceId = 'd2'; UserName = 'bob@contoso.com'; State = 'Installed'; Detail = ''; ErrorCode = ''; Version = ''; Platform = ''; LastSeen = '2026-12-02 10:00' }
$mrD = [pscustomobject]@{ DeviceName = 'PC-2'; DeviceId = 'd2'; UserName = 'eve@contoso.com'; State = 'Installed'; Detail = ''; ErrorCode = ''; Version = ''; Platform = ''; LastSeen = '2026-12-02 11:00' }
$mrE = [pscustomobject]@{ DeviceName = 'PC-3'; DeviceId = 'd3'; UserName = ''; State = 'Installed'; Detail = ''; ErrorCode = ''; Version = ''; Platform = ''; LastSeen = '2026-12-05 09:00' }
$mrF = [pscustomobject]@{ DeviceName = 'PC-3'; DeviceId = 'd3'; UserName = 'ada@contoso.com'; State = 'Failed'; Detail = ''; ErrorCode = '1'; Version = ''; Platform = ''; LastSeen = '2026-12-01 09:00' }
$mr = @(Merge-InstallStatusDeviceRows @($mrA, $mrB, $mrC, $mrD, $mrE, $mrF))
Assert-True ($mr.Count -eq 4) "Merge-InstallStatusDeviceRows: a device's row without a user folds into its user's row (got $($mr.Count))"
Assert-True (@($mr | Where-Object { $_.DeviceName -eq 'NB-1' }).Count -eq 1 -and @($mr | Where-Object { $_.DeviceName -eq 'NB-1' })[0].State -eq 'Failed') "Merge-InstallStatusDeviceRows: the newer user report's state is kept"
Assert-True (@($mr | Where-Object { $_.DeviceName -eq 'PC-2' }).Count -eq 2) "Merge-InstallStatusDeviceRows: two users on one shared PC stay two rows"
$mr3 = @($mr | Where-Object { $_.DeviceName -eq 'PC-3' })
Assert-True ($mr3.Count -eq 1 -and $mr3[0].State -eq 'Installed' -and $mr3[0].UserName -eq 'ada@contoso.com') "Merge-InstallStatusDeviceRows: a newer device report replaces the state, the user stays"
Assert-Equal "" (ConvertTo-InstallStatusRow ([ordered]@{ DeviceName = 'PC-9'; AppVersion = 'E0' })).Version "ConvertTo-InstallStatusRow: a code like E0 is no version"
Assert-Equal "16.0.1" (ConvertTo-InstallStatusRow ([ordered]@{ DeviceName = 'PC-9'; AppVersion = '16.0.1' })).Version "ConvertTo-InstallStatusRow: a version stays"
# 2.46.0: the versions on devices from the inventory - same version under two names added up, another product apart.
$invE = @(@{ displayName = 'TeamViewer'; version = '15.60.3'; deviceCount = 42; id = 'a' }, @{ displayName = 'TeamViewer 15'; version = '15.52.1'; deviceCount = 9; id = 'b' },
    @{ displayName = 'TeamViewer Host'; version = '15.60.3'; deviceCount = 3; id = 'd' }, @{ displayName = 'TeamViewer'; version = '15.60.3'; deviceCount = 1; id = 'e' }, @{ displayName = 'TeamViewer'; version = ''; deviceCount = 2; id = 'f' })
$invS = Get-InventoryVersionSummary -Entries $invE -Name 'TeamViewer' -Reference '15.60.3'
Assert-True ((@($invS.Rows).version -join ',') -eq '15.60.3,15.52.1,(no version)' -and $invS.Rows[0].devices -eq 43 -and $invS.Rows[0].state -eq 'current' -and $invS.Rows[1].state -eq 'older' -and $invS.Rows[2].state -eq '' -and $invS.Devices -eq 54 -and $invS.Others[0].name -eq 'TeamViewer Host') "Get-InventoryVersionSummary: versions added up, newest first, compared; another product apart"
Assert-True (@((Get-InventoryVersionSummary -Entries $invE -Name 'TeamViewer' -Reference '').Rows | Where-Object { $_.state }).Count -eq 0 -and (Get-InventoryVersionSummary -Entries $invE -Name 'TeamViewer' -Reference '15.50').Rows[0].state -eq 'newer') "Get-InventoryVersionSummary: no reference - no verdict; ahead of it - newer"
# 2.49.0: names that look like the app, when the inventory has nothing under its own - every word in them, most devices first.
$sgE = @(@{ displayName = 'Adobe Acrobat (64-bit)'; deviceCount = 30 }, @{ displayName = 'Adobe Acrobat (64-bit)'; deviceCount = 2 }, @{ displayName = 'Adobe Genuine Service'; deviceCount = 40 },
    @{ displayName = 'Mozilla Firefox (x64 de)'; deviceCount = 12 }, @{ displayName = 'Mozilla Maintenance Service'; deviceCount = 12 })
$sg1 = @(Get-InventoryNameSuggestions -Entries $sgE -AppName 'Adobe Acrobat Reader (64-bit)' -WingetId 'Adobe.Acrobat.Reader.64-bit')
$sg2 = @(Get-InventoryNameSuggestions -Entries $sgE -AppName 'Firefox' -WingetId 'Mozilla.Firefox')
Assert-True ($sg1.Count -eq 1 -and $sg1[0].name -eq 'Adobe Acrobat (64-bit)' -and $sg1[0].devices -eq 32 -and $sg2.Count -eq 1 -and $sg2[0].name -eq 'Mozilla Firefox (x64 de)' -and $sg2[0].devices -eq 12) 'Get-InventoryNameSuggestions: most of the app''s words, or all of its package''s - not a name sharing only the vendor' (($sg1 + $sg2) | ConvertTo-Json -Compress)
$mdn = @(Get-WingetManifestDisplayNames ([pscustomobject]@{ AppsAndFeaturesEntries = @([pscustomobject]@{ DisplayName = 'Adobe Acrobat (64-bit)' }); Installers = @([pscustomobject]@{ AppsAndFeaturesEntries = @([pscustomobject]@{ DisplayName = ' Adobe Acrobat (64-bit) ' }, [pscustomobject]@{ DisplayName = 'Other Name' }) }, [pscustomobject]@{ Architecture = 'x64' }) }))
Assert-True ($mdn.Count -eq 2 -and $mdn[0] -eq 'Adobe Acrobat (64-bit)' -and $mdn[1] -eq 'Other Name' -and @(Get-WingetManifestDisplayNames $null).Count -eq 0) "Get-WingetManifestDisplayNames (2.63.3): the manifest's and each installer's DisplayName, each once" ($mdn -join '|')
Assert-True ((Get-IsoWeekText ([datetime]'2026-12-11')) -eq '2026-W50' -and (Get-IsoWeekText ([datetime]'2021-01-03')) -eq '2020-W53' -and (Get-IsoWeekText ([datetime]'2024-12-30')) -eq '2025-W01' -and (Get-IsoWeekText ([datetime]'2026-01-05')) -eq '2026-W02') 'Get-IsoWeekText (2.64.0): the ISO week, its Thursday giving the year'
# 2.64.1: managed updates off, the pinned command left over - found, and the plain winget command and detection given back.
$lpC = Get-WingetCommandLines -WingetId 'Google.Chrome' -Method 'Managed' -InstallContext 'System' -Version '158.0.8127.37'
$lpApp = [pscustomobject]@{ appName = 'Google Chrome'; wingetId = 'Google.Chrome'; managedUpdates = $false; metadata = [pscustomobject]@{ installContext = 'System'; installCommand = $lpC.Install; uninstallCommand = $lpC.Uninstall; appVersion = ''
    detectionRule = [pscustomobject]@{ Type = 'Script'; Script_Content = (Get-ManagedWingetDetection -WingetId 'Google.Chrome' -Version '158.0.8127.37') } } }
$lpWas = Test-LeftoverManagedPin $lpApp
$lpChanged = Clear-ManagedAppPin $lpApp
$lpPlain = Get-WingetCommandLines -WingetId 'Google.Chrome' -Method 'Winget' -InstallContext 'System'
$lpMgd = [pscustomobject]@{ appName = 'x'; wingetId = 'Google.Chrome'; managedUpdates = $true; metadata = [pscustomobject]@{ installCommand = $lpC.Install; uninstallCommand = $lpC.Uninstall } }
Assert-True ($lpWas -and $lpChanged -and $lpApp.metadata.installCommand -eq $lpPlain.Install -and $lpApp.metadata.installCommand -notmatch '--version' -and $lpApp.metadata.detectionRule.Script_Content -notmatch '\$Wanted' -and -not (Test-LeftoverManagedPin $lpApp) -and -not (Test-LeftoverManagedPin $lpMgd) -and -not (Clear-ManagedAppPin $lpApp)) 'Test-LeftoverManagedPin / Clear-ManagedAppPin (2.64.1): managed updates off with the pinned command left - plain winget command and detection back; a managed app is left alone'
Assert-True ((Get-FirstWingetIdToken 'Foo%COMSPEC%') -eq '' -and (Get-FirstWingetIdToken 'x$(y)') -eq '' -and (Get-FirstWingetIdToken 'Adobe.Acrobat.Reader.64-bit --scope machine') -eq 'Adobe.Acrobat.Reader.64-bit') 'Get-FirstWingetIdToken (sweep 2.64.4): only what winget accepts as an ID'
# 2.80.82: Firefox under several names (older ones with their version in it) is offered once as "Mozilla Firefox" - which
# finds them all on devices; Office 2016 and 2019 stay apart; a name on its own stays as it is.
$sgF = @(@{ displayName = 'Mozilla Firefox (x64 de)'; deviceCount = 58 }, @{ displayName = 'Mozilla Firefox 72.0.2 (x64 de)'; deviceCount = 8 }, @{ displayName = 'Mozilla Firefox 70.0 (x64 de)'; deviceCount = 4 },
    @{ displayName = 'Mozilla Firefox 69.0 (x64 de)'; deviceCount = 2 }, @{ displayName = 'Mozilla Maintenance Service'; deviceCount = 70 }, @{ displayName = 'Mozilla Firefox ESR (x64 de)'; deviceCount = 3 })
$sgFf = @(Get-InventoryNameSuggestions -Entries $sgF -AppName 'Mozilla Firefox (en-US)' -WingetId 'Mozilla.Firefox')
$sgOf = @(Get-InventoryNameSuggestions -Entries @(@{ displayName = 'Microsoft Office 2016 (x64)'; deviceCount = 5 }, @{ displayName = 'Microsoft Office 2019'; deviceCount = 4 }) -AppName 'Microsoft Office 2016' -WingetId '')
$sgFfPat = Get-InstalledNamePattern ([string]$sgFf[0].name)
Assert-True ($sgFf[0].name -eq 'Mozilla Firefox' -and $sgFf[0].devices -eq 72 -and @($sgFf | Where-Object { $_.name -like 'Mozilla Firefox 7*' -or $_.name -eq 'Mozilla Firefox (x64 de)' }).Count -eq 0 -and 'Mozilla Firefox 72.0.2 (x64 de)' -match $sgFfPat -and 'Mozilla Firefox (x64 de)' -match $sgFfPat -and 'Mozilla Firefox ESR (x64 de)' -notmatch $sgFfPat -and $sgOf.Count -eq 1 -and $sgOf[0].name -eq 'Microsoft Office 2016 (x64)') 'Get-InventoryNameSuggestions (2.80.82): one program under several names (versions in the name) offered once by the name they share - it finds them all, not ESR; Office 2016 and 2019 stay apart' ($sgFf | ConvertTo-Json -Compress)
$sg3 = @(Get-InventoryNameSuggestions -Entries $sgE -AppName 'Acrobat' -WingetId '')
Assert-True ($sg3.Count -eq 1 -and $sg3[0].name -eq 'Adobe Acrobat (64-bit)' -and $sg3[0].devices -eq 32) 'Get-InventoryNameSuggestions: one name once, its devices added up' ($sg3 | ConvertTo-Json -Compress)
# Sweep 2.46.0: spellings of one version are one; text versions get no verdict; fewer parts the same is the same both ways.
$ivs = @(@('15.60.3.0', '15.60.3', 'current'), @('v15.60.3', '15.60.3', 'current'), @('15.60.3', '15.60', 'current'), @('2024.1.0.1234', '2024.1', 'current'), @('4.8.1', '4.8.1.610', 'current'),
    @('8.6', '8.6.1', 'older'), @('15.9', '15.60.3', 'older'), @('16.0', '15.60.3', 'newer'), @('Unknown', '1.0', ''), @('latest', '15.60.3', ''), @('1.0-beta', '1.0', ''),
    # Sweep 2.48.1: a trailing .0 doesn't make it fewer parts - 4.8.1.0 is older than 4.8.1.610.
    @('4.8.1.0', '4.8.1.610', 'older'), @('1.2.3.0', '1.2.3.4', 'older'), @('1.2.30000000000000000000001', '1.2.30000000000000000000001', 'current'))
$ivBad = @($ivs | Where-Object { (Get-InventoryVersionState $_[0] $_[1]) -ne $_[2] } | ForEach-Object { "$($_[0]) vs $($_[1])" })
Assert-True (-not $ivBad.Count) "Get-InventoryVersionState: current, older, newer - and no verdict for a version that isn't plain numbers" ($ivBad -join '; ')
$ivM = Get-InventoryVersionSummary -Entries @(@{ displayName = 'X'; version = '2.0'; deviceCount = 4 }, @{ displayName = 'X'; version = '2.0.0'; deviceCount = 2 }, @{ displayName = 'X'; version = 'latest'; deviceCount = 1 }) -Name 'X' -Reference '2.0'
Assert-True (@($ivM.Rows).Count -eq 2 -and $ivM.Rows[0].devices -eq 6 -and $ivM.Rows[1].version -eq 'latest' -and $ivM.Rows[1].state -eq '') "Get-InventoryVersionSummary: 2.0 and 2.0.0 are one row; a text version last, without a verdict"
$ivO = Get-InventoryVersionSummary -Entries @(@{ displayName = 'Microsoft 365 Apps for enterprise - en-us'; version = '16.0.1'; deviceCount = 3 }, @{ displayName = 'Microsoft 365 Apps for enterprise - de-de'; version = '16.0.1'; deviceCount = 2 }) -Name 'Microsoft 365 Apps for enterprise' -Reference '' -LanguageSuffix
Assert-True ($ivO.Rows[0].devices -eq 5) "Get-InventoryVersionSummary: Microsoft 365 Apps' languages are the one app"
$o17 = Get-InstallErrorInfo 17006
Assert-True ($o17.meaning -like '*Office was open*' -and $o17.fix -notlike '*return code*') "Get-InstallErrorInfo: Office 17006 is explained, without the return-code advice"

Assert-Equal "No install status reported for this app yet." (Format-InstallStatusSummary @()) `
    "Format-InstallStatusSummary: nothing reported yet"
Assert-Equal "2 devices: 1 Failed, 1 Installed" (Format-InstallStatusSummary @($installed, (ConvertTo-InstallStatusRow $reportRows[1]))) `
    "Format-InstallStatusSummary: counts every state that came back, same order every time"
Assert-Equal "1 device: 1 Installed" (Format-InstallStatusSummary @($installed)) `
    "Format-InstallStatusSummary: one device isn't called devices"

Assert-True (Test-InstallStatusRowMatchesFilter -Row $installed -Filter 'All') "filter All keeps every row"
Assert-True (-not (Test-InstallStatusRowMatchesFilter -Row $installed -Filter 'Failed only')) "filter Failed only drops an installed row"
Assert-True (Test-InstallStatusRowMatchesFilter -Row ([pscustomobject]@{ State = "Failed" }) -Filter 'Failed only') "filter Failed only keeps a failed row"

# An app installed on exactly one device: the single row must stay one row.
# Assigning the value of an if statement unrolls a one-element array, which
# turned "one row of N cells" into "N rows of one cell" - so the dialog
# showed a row per column, each holding one cell of the real row.
$singleRowValues = New-Object System.Collections.Generic.List[object]
$singleRowValues.Add(@("PC-ONLY", "ada@contoso.com", "Installed"))
$singleRow = @(ConvertFrom-GraphReportTable @{
    Schema = @(@{ Column = "DeviceName" }, @{ Column = "UserPrincipalName" }, @{ Column = "InstallState" })
    Values = $singleRowValues.ToArray()
})
Assert-Equal 1 $singleRow.Count "ConvertFrom-GraphReportTable: a one-row report stays one row"
Assert-Equal "PC-ONLY" ([string]$singleRow[0]['DeviceName']) "ConvertFrom-GraphReportTable: the one row keeps its first cell"
Assert-Equal "Installed" ([string]$singleRow[0]['InstallState']) "ConvertFrom-GraphReportTable: the one row keeps its last cell"

# Paging, the fallback from beta to v1.0 and the row cap, with the Graph
# call itself faked - see Get-AppInstallStatusRows' -Invoke
$script:calls = New-Object System.Collections.Generic.List[string]
$pagingInvoke = {
    param($Uri, $Method, $Body)
    $script:calls.Add("$Method $($Uri -replace '^https://graph.microsoft.com', '') skip=$($Body.skip) top=$($Body.top) filter=$($Body.filter)")
    $names = if ($Body.skip -eq 0) { @("PC-1", "PC-2") } else { @("PC-3") }
    @{ Schema = @(@{ Column = "DeviceName" }); Values = @($names | ForEach-Object { , @($_) }) }
}
$paged = Get-AppInstallStatusRows -AppId "app-1" -Invoke $pagingInvoke -PageSize 2
Assert-Equal 3 @($paged.Rows).Count "Get-AppInstallStatusRows: keeps paging while a full page comes back"
Assert-Equal "beta" $paged.Source "Get-AppInstallStatusRows: says which version answered"
Assert-True (-not $paged.Truncated) "Get-AppInstallStatusRows: a complete result isn't truncated"
# The action is retrieveDeviceAppInstallationStatusReport. The name several
# guides give, getDeviceInstallStatusReport, is in neither beta nor v1.0 and
# answers "Resource not found for the segment" - confirmed against a tenant.
Assert-Equal "POST /beta/deviceManagement/reports/retrieveDeviceAppInstallationStatusReport skip=0 top=2 filter=(ApplicationId eq 'app-1')" $script:calls[0] `
    "Get-AppInstallStatusRows: asks the report action that actually exists"
Assert-True ($script:calls[1] -like "*skip=2 top=2*") `
    "Get-AppInstallStatusRows: the next page skips what it already has"

$cappedInvoke = {
    param($Uri, $Method, $Body)
    @{ Schema = @(@{ Column = "DeviceName" }); Values = @(1..2 | ForEach-Object { , @("PC-$_") }) }
}
$capped = Get-AppInstallStatusRows -AppId "app-1" -Invoke $cappedInvoke -PageSize 2 -MaxRows 4
Assert-Equal 4 @($capped.Rows).Count "Get-AppInstallStatusRows: stops at the row cap instead of paging forever"
Assert-True $capped.Truncated "Get-AppInstallStatusRows: says so when it stopped at the cap"

$script:fallbackCalls = New-Object System.Collections.Generic.List[string]
# One row of two cells, built through a list: written as @(, @("PC-9", ...))
# the outer @() flattens it back to two single-cell rows, which is a report
# table that says something quite different.
$script:oneRow = New-Object System.Collections.Generic.List[object]
$script:oneRow.Add(@("PC-9", -2016345308))
$fallbackInvoke = {
    param($Uri, $Method, $Body)
    $script:fallbackCalls.Add($Uri)
    if ($Uri -like '*/beta/*') { throw "Resource not found for the segment 'reports'" }
    @{ Schema = @(@{ Column = "DeviceName" }, @{ Column = "ErrorCode" }); Values = $script:oneRow.ToArray() }
}
$fallback = Get-AppInstallStatusRows -AppId "app-1" -Invoke $fallbackInvoke
Assert-Equal "v1.0" $fallback.Source "Get-AppInstallStatusRows: falls back to v1.0 when beta doesn't answer"
Assert-Equal "PC-9" @($fallback.Rows)[0].DeviceName "Get-AppInstallStatusRows: the fallback's rows are normalized the same way"
Assert-Equal "0x87D10324 (-2016345308)" @($fallback.Rows)[0].ErrorCode "Get-AppInstallStatusRows: the fallback keeps the error code"
# mobileApps/{id}/deviceStatuses is gone from mobileApp in both versions, so
# asking for it could only ever add a second, more confusing error.
Assert-True (-not (@($script:fallbackCalls) -like '*deviceStatuses*')) `
    "Get-AppInstallStatusRows: never asks for the navigation property Graph removed"

$bothFailInvoke = { param($Uri, $Method, $Body) throw "nope from $($Uri -replace '^https://graph.microsoft.com/([^/]+)/.*$', '$1')" }
$bothFailedMessage = ''
try { [void](Get-AppInstallStatusRows -AppId "app-1" -Invoke $bothFailInvoke) } catch { $bothFailedMessage = $_.Exception.Message }
Assert-True ($bothFailedMessage -like "*beta*" -and $bothFailedMessage -like "*v1.0*") `
    "Get-AppInstallStatusRows: both versions failing reports what each one said" $bothFailedMessage

# -----------------------------------------------------------------
# A local catalog of platform scripts (ScriptCatalog.ps1)
# -----------------------------------------------------------------
# The same script arrives three ways - from Graph, from the grid, from a
# file - and has to land on one shape whichever way it came.
$fromGraph = ConvertTo-ScriptRecord @{
    id = 'abc-123'; displayName = 'Set power plan'; description = 'High performance'
    fileName = 'power.ps1'; runAsAccount = 'system'; runAs32Bit = $false
    enforceSignatureCheck = $false; scriptContent = "Write-Host 'hi'"
}
Assert-Equal 'abc-123' $fromGraph.scriptId "ConvertTo-ScriptRecord: Graph's id becomes scriptId"
Assert-Equal 'system' $fromGraph.runAsAccount "ConvertTo-ScriptRecord: keeps the run-as account"
$fromGrid = ConvertTo-ScriptRecord ([pscustomobject]@{
    Id = 'abc-123'; DisplayName = 'Set power plan'; FileName = 'power.ps1'
    RunAs = 'Signed-in user'; RunAs32Bit = 'Yes'; Signature = 'Required'
})
Assert-Equal 'user' $fromGrid.runAsAccount "ConvertTo-ScriptRecord: the grid's wording maps back to Graph's"
Assert-True $fromGrid.runAs32Bit "ConvertTo-ScriptRecord: 'Yes' is true"
Assert-True $fromGrid.enforceSignatureCheck "ConvertTo-ScriptRecord: 'Required' is true"
Assert-Equal 0 (@((ConvertTo-ScriptRecord @{}).assignedGroups)).Count `
    "ConvertTo-ScriptRecord: no groups is an empty list, never null"

Assert-True (ConvertTo-ScriptBool 'True') "ConvertTo-ScriptBool: the string True"
Assert-True (ConvertTo-ScriptBool $true) "ConvertTo-ScriptBool: a real boolean"
Assert-True (-not (ConvertTo-ScriptBool 'No')) "ConvertTo-ScriptBool: No is false"
Assert-True (-not (ConvertTo-ScriptBool $null)) "ConvertTo-ScriptBool: nothing is false"

Assert-Equal "Set-power-plan" (Get-SafeFileNameForScript -Name "Set power plan") `
    "Get-SafeFileNameForScript: spaces become hyphens"
Assert-Equal "Script" (Get-SafeFileNameForScript -Name "  ") `
    "Get-SafeFileNameForScript: an unusable name still gives a file name"

# Drift: the same script, one field apart
$localScript = @{ displayName = 'Set power plan'; fileName = 'power.ps1'; runAsAccount = 'system'; scriptContent = "Write-Host 'hi'"; assignedGroups = @('SG-All') }
$remoteScript = @{ displayName = 'Set power plan'; fileName = 'power.ps1'; runAsAccount = 'user'; scriptContent = "Write-Host 'hi'"; assignedGroups = @('SG-All') }
$scriptDiffs = @(Get-ScriptFieldDiffs -Local $localScript -Remote $remoteScript)
Assert-Equal 1 $scriptDiffs.Count "Get-ScriptFieldDiffs: one field apart is one difference"
Assert-Equal 'runAsAccount' ([string]$scriptDiffs[0].Field) "Get-ScriptFieldDiffs: says which field"
# A body that only differs by line endings is not a change anyone made
$crlfDiffs = @(Get-ScriptFieldDiffs -Local @{ displayName = 'X'; scriptContent = "a`r`nb" } -Remote @{ displayName = 'X'; scriptContent = "a`nb" })
Assert-Equal 0 $crlfDiffs.Count "Get-ScriptFieldDiffs: line endings alone are not drift"
$groupDiffs = @(Get-ScriptFieldDiffs -Local @{ displayName = 'X'; assignedGroups = @('B','A') } -Remote @{ displayName = 'X'; assignedGroups = @('A','B') })
Assert-Equal 0 $groupDiffs.Count "Get-ScriptFieldDiffs: group order is not drift"
$addedGroup = @(Get-ScriptFieldDiffs -Local @{ displayName = 'X'; assignedGroups = @('A') } -Remote @{ displayName = 'X'; assignedGroups = @() })
Assert-Equal 'assignedGroups' ([string]$addedGroup[0].Field) "Get-ScriptFieldDiffs: a group only we have is drift"
Assert-Equal '(none)' ([string]$addedGroup[0].Remote) "Get-ScriptFieldDiffs: says plainly when the other side has none"

# Round trip through the folder, which is the catalog
$scriptCatalogDir = Join-Path ([IO.Path]::GetTempPath()) ("scriptcat-" + [guid]::NewGuid().ToString('N').Substring(0,8))
try {
    $saveResult = Save-ScriptsToFolder -Path $scriptCatalogDir -Scripts @(
        @{ displayName = 'Set power plan'; fileName = 'power.ps1'; runAsAccount = 'system'; scriptContent = "Write-Host 'hi'"; assignedGroups = @('SG-All') }
        @{ id = '11111111-2222-3333-4444-555555555555'; displayName = 'Map drives'; fileName = 'drives.ps1'; runAsAccount = 'user'; runAs32Bit = $true; scriptContent = "net use" }
    )
    Assert-Equal 2 $saveResult.Saved "Save-ScriptsToFolder: one file per script"
    Assert-Equal 0 (@($saveResult.Errors)).Count "Save-ScriptsToFolder: nothing went wrong"
    $loaded = Import-ScriptsFromFolder -Path $scriptCatalogDir
    Assert-Equal 2 (@($loaded.Scripts)).Count "Import-ScriptsFromFolder: reads them back"
    $power = @($loaded.Scripts) | Where-Object { $_.displayName -eq 'Set power plan' } | Select-Object -First 1
    Assert-Equal "Write-Host 'hi'" $power.scriptContent "Import-ScriptsFromFolder: the body survives the round trip"
    Assert-Equal 'SG-All' (@($power.assignedGroups) -join ',') "Import-ScriptsFromFolder: so do the groups"
    $drives = @($loaded.Scripts) | Where-Object { $_.displayName -eq 'Map drives' } | Select-Object -First 1
    Assert-True $drives.runAs32Bit "Import-ScriptsFromFolder: and the flags"
    Assert-Equal 0 (@(Get-ScriptFieldDiffs -Local $power -Remote $power)).Count `
        "the round trip is lossless - a saved script doesn't drift from itself"
    # Dropping one from the set removes its file: the folder is the catalog
    $second = Save-ScriptsToFolder -Path $scriptCatalogDir -Scripts @(
        @{ displayName = 'Set power plan'; fileName = 'power.ps1'; runAsAccount = 'system'; scriptContent = "Write-Host 'hi'" }
    )
    Assert-Equal 1 $second.Removed "Save-ScriptsToFolder: a script no longer in the set loses its file"
    Assert-Equal 1 (@((Import-ScriptsFromFolder -Path $scriptCatalogDir).Scripts)).Count `
        "Save-ScriptsToFolder: and is gone on the next read"
    # 2.38.15: a script saved locally and never sent (no Intune ID) is not pruned - "Save local copies" deleted drafts.
    [IO.File]::WriteAllText((Join-Path $scriptCatalogDir "draft.json"), '{"displayName":"Draft","fileName":"draft.ps1","runAsAccount":"system","scriptContent":"x"}')
    $third = Save-ScriptsToFolder -Path $scriptCatalogDir -Scripts @(@{ displayName = 'Set power plan'; fileName = 'power.ps1'; runAsAccount = 'system'; scriptContent = "Write-Host 'hi'" })
    Assert-True ((Test-Path -LiteralPath (Join-Path $scriptCatalogDir "draft.json")) -and $third.Removed -eq 0) "Save-ScriptsToFolder: a local-only script (no Intune ID) stays"
    Remove-Item -LiteralPath (Join-Path $scriptCatalogDir "draft.json") -Force
    # A broken file is named, not silently skipped
    [IO.File]::WriteAllText((Join-Path $scriptCatalogDir "broken.json"), "{ this is not json")
    $withBroken = Import-ScriptsFromFolder -Path $scriptCatalogDir
    Assert-Equal 1 (@($withBroken.Errors)).Count "Import-ScriptsFromFolder: a file that won't parse is reported"
    Assert-True ((@($withBroken.Errors) -join ' ') -like "*broken.json*") "Import-ScriptsFromFolder: and named"
}
finally { Remove-Item -LiteralPath $scriptCatalogDir -Recurse -Force -ErrorAction SilentlyContinue }
Assert-Equal 0 (@((Import-ScriptsFromFolder -Path (Join-Path ([IO.Path]::GetTempPath()) "no-such-script-folder")).Scripts)).Count `
    "Import-ScriptsFromFolder: a folder that isn't there is empty, not an error"

# -----------------------------------------------------------------
# Deleting several groups at once (Helpers.ps1)
# -----------------------------------------------------------------
# The catalog side is faked: deleting a group the catalog still assigns
# apps to breaks those assignments silently, so the plan has to find them.
$fakeUsage = { param($Name) if ($Name -eq 'Sales') { @('7-Zip', 'Notepad++') } elseif ($Name -eq 'Contractors') { @('Chrome') } else { @() } }
$plan = @(Get-GroupDeletionPlan -GroupNames @('Sales', 'Unused', 'Contractors') -UsedByLookup $fakeUsage)
Assert-Equal 3 $plan.Count "Get-GroupDeletionPlan: one row per group"
Assert-Equal "Sales" ([string]$plan[0].Name) "Get-GroupDeletionPlan: keeps the order given"
Assert-Equal 2 (@($plan[0].UsedBy).Count) "Get-GroupDeletionPlan: finds the apps using a group"
Assert-Equal 0 (@($plan[1].UsedBy).Count) "Get-GroupDeletionPlan: an unused group has no apps"
# A list of names can carry blanks and repeats; a delete must not run twice
$dedupPlan = @(Get-GroupDeletionPlan -GroupNames @('Sales', ' ', 'sales', '', 'Sales ') -UsedByLookup $fakeUsage)
Assert-Equal 1 $dedupPlan.Count "Get-GroupDeletionPlan: drops blanks and repeats, ignoring case and spacing"
Assert-Equal 0 (@(Get-GroupDeletionPlan -GroupNames @() -UsedByLookup $fakeUsage)).Count `
    "Get-GroupDeletionPlan: nothing selected, nothing planned"

$warning = Format-GroupDeletionWarning -Plan $plan
Assert-True ($warning -like "*3 group(s)*") "Format-GroupDeletionWarning: says how many will go" $warning
Assert-True ($warning -like "*can't be undone*") "Format-GroupDeletionWarning: says it can't be undone" $warning
Assert-True ($warning -like "*7-Zip*" -and $warning -like "*Chrome*") `
    "Format-GroupDeletionWarning: names the apps whose assignments break" $warning
Assert-True ($warning -notlike "*Unused -*") `
    "Format-GroupDeletionWarning: doesn't list a group nothing uses" $warning
$cleanWarning = Format-GroupDeletionWarning -Plan @(Get-GroupDeletionPlan -GroupNames @('Unused') -UsedByLookup $fakeUsage)
Assert-True ($cleanWarning -like "*No app in this catalog uses any of them*") `
    "Format-GroupDeletionWarning: says so when nothing is affected" $cleanWarning

# -----------------------------------------------------------------
# What the token is allowed to do (GraphToken.ps1)
# -----------------------------------------------------------------
# A JWT payload is base64url - base64 with two characters swapped and the
# padding left off - so decoding it needs both put back.
$claimsJson = '{"appid":"930746cc","tid":"6495c33e","roles":["Group.ReadWrite.All","DeviceManagementApps.ReadWrite.All"]}'
$claimsSegment = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($claimsJson)).TrimEnd('=').Replace('+', '-').Replace('/', '_')
$decodedClaims = ConvertFrom-JwtPayload "header.$claimsSegment.signature"
Assert-Equal "930746cc" ([string]$decodedClaims.appid) "ConvertFrom-JwtPayload: reads the app the token was issued for"
Assert-Equal 2 (@($decodedClaims.roles).Count) "ConvertFrom-JwtPayload: reads the roles"
Assert-Null (ConvertFrom-JwtPayload "not-a-jwt") "ConvertFrom-JwtPayload: nothing from text that isn't a JWT"
Assert-Null (ConvertFrom-JwtPayload "") "ConvertFrom-JwtPayload: nothing from an empty string"
Assert-Null (ConvertFrom-JwtPayload "header.!!!not-base64!!!.sig") "ConvertFrom-JwtPayload: nothing from an unreadable payload"

# The live case this was built for: a token that looks fine until you check
# it against what the app actually uses. These are the five roles a tenant
# returned while the platform scripts kept answering Forbidden.
$liveRoles = @('Device.Read.All', 'DeviceManagementApps.ReadWrite.All', 'Directory.Read.All', 'Group.ReadWrite.All', 'User.Read.All')
$liveReport = Get-GraphRoleReport -Roles $liveRoles
$liveMissing = @($liveReport.Missing)
$liveFeatures = @($liveMissing | ForEach-Object { [string]$_.Feature })
# No scripts permission at all, so neither half of that feature works.
# 2.38.13: and the inventory and filters - their narrow permissions are in the list now too.
Assert-Equal 4 $liveMissing.Count "Get-GraphRoleReport: names the features this token can't reach"
Assert-True ($liveFeatures -contains "Apps on devices" -and $liveFeatures -contains "Assignment filters" -and $liveFeatures -notcontains "Devices in groups") "Get-GraphRoleReport: inventory and filters missing; Device.Read.All covers devices in groups"
Assert-True ($liveFeatures -contains "Platform scripts (read)") "Get-GraphRoleReport: says reading scripts is out of reach"
Assert-True ($liveFeatures -contains "Platform scripts (change)") "Get-GraphRoleReport: and says changing them is too"
Assert-True (@($liveMissing | Where-Object { $_.Required }).Count -eq 0) "Get-GraphRoleReport: platform scripts is a feature, not a blocker"

# The trap this split exists for, from a real 403: the tenant HAS
# DeviceManagementScripts.Read.All, so it can list platform scripts all
# day - and the old merged row called the whole feature available on the
# strength of it, right up until Save returned Forbidden.
$readOnlyScripts = @('DeviceManagementApps.ReadWrite.All', 'Group.ReadWrite.All', 'DeviceManagementScripts.Read.All', 'User.Read.All')
$readOnlyFeatures = @((Get-GraphRoleReport -Roles $readOnlyScripts).Missing | ForEach-Object { [string]$_.Feature })
Assert-True ($readOnlyFeatures -notcontains "Platform scripts (read)") `
    "Get-GraphRoleReport: the read-only permission is enough to LIST platform scripts"
Assert-True ($readOnlyFeatures -contains "Platform scripts (change)") `
    "Get-GraphRoleReport: but it is not enough to create or edit one" ($readOnlyFeatures -join ', ')

# Group.Read.All is the same shape: it finds a group, it cannot assign to one.
$readOnlyGroups = @((Get-GraphRoleReport -Roles @('DeviceManagementApps.ReadWrite.All', 'Group.Read.All', 'User.Read.All')).Missing | ForEach-Object { [string]$_.Feature })
Assert-True ($readOnlyGroups -notcontains "Finding groups") `
    "Get-GraphRoleReport: the read-only group permission is enough to find a group"
Assert-True ($readOnlyGroups -contains "Creating and assigning groups") `
    "Get-GraphRoleReport: but not to create one or assign an app to it" ($readOnlyGroups -join ', ')
Assert-True (@((Get-GraphRoleReport -Roles @()).Missing).Count -ge 2) `
    "Get-GraphRoleReport: a token with no roles is missing everything"

$liveLines = @(Format-GraphRoleReport -Report $liveReport -TokenAppId '930746cc' -SettingsClientId '930746cc')
Assert-True (($liveLines -join "`n") -like "*DeviceManagementScripts.Read.All or DeviceManagementScripts.ReadWrite.All*") `
    "Format-GraphRoleReport: names the permission to add" ($liveLines -join "`n")
Assert-True (-not (($liveLines -join "`n") -like "*but Settings names*")) `
    "Format-GraphRoleReport: no mismatch warning when the token is for the configured app"
# The other half of the trap: right permission, wrong registration
$otherAppLines = @(Format-GraphRoleReport -Report $liveReport -TokenAppId 'aaaa1111' -SettingsClientId '930746cc')
Assert-True (($otherAppLines -join "`n") -like "*token is for app aaaa1111*") `
    "Format-GraphRoleReport: says so when the token belongs to a different registration"
$noRoleLines = @(Format-GraphRoleReport -Report (Get-GraphRoleReport -Roles @()) -TokenAppId 'x' -SettingsClientId 'x')
Assert-True (($noRoleLines -join "`n") -like "*no application permissions at all*") `
    "Format-GraphRoleReport: says plainly when the token carries nothing"
$noRoleText = $noRoleLines -join "`n"
Assert-True ($noRoleText -like "*Application permissions (not Delegated)*" -and $noRoleText -like "*Grant admin consent*") `
    "Format-GraphRoleReport: says where to add them and to consent" $noRoleText
Assert-True ($noRoleText -like "*DeviceManagementApps.ReadWrite.All*required*" -and $noRoleText -like "*User.Read.All*optional*" -and $noRoleText -like "*DeviceManagementScripts.ReadWrite.All*optional*") `
    "Format-GraphRoleReport: lists each permission to add, required or optional" $noRoleText
Assert-Equal 1 ([regex]::Matches($noRoleText, '(?m)^\s+Group\.ReadWrite\.All\s').Count) `
    "Format-GraphRoleReport: a permission two features need is listed once" $noRoleText
Assert-True ($noRoleText -like "*Client ID x*") "Format-GraphRoleReport: names the registration by its Client ID"
$linkText = (Format-GraphRoleReport -Report (Get-GraphRoleReport -Roles @()) -TokenAppId 'c0ffee00-1111-4222-8333-444455556666' -SettingsClientId 'c0ffee00-1111-4222-8333-444455556666') -join "`n"
Assert-True ($linkText -like '*https://entra.microsoft.com/*/appId/c0ffee00-1111-4222-8333-444455556666/*' -and $linkText -like '*Add required permissions...*') "Format-GraphRoleReport: links straight to the registration's API permissions page, and names the button that adds them" $linkText
Assert-True ($noRoleText -notlike '*entra.microsoft.com/#view*') "Format-GraphRoleReport: no link built from a Client ID that isn't a GUID"
Assert-True (($liveLines -contains '[OK] Apps in Intune') -and (($liveLines -join "`n") -like "*DeviceManagementScripts.ReadWrite.All*optional*")) `
    "Format-GraphRoleReport: shows what works and only adds what's missing" ($liveLines -join "`n")
$allLines = @(Format-GraphRoleReport -Report (Get-GraphRoleReport -Roles @('DeviceManagementApps.ReadWrite.All', 'Group.ReadWrite.All', 'Directory.Read.All', 'DeviceManagementScripts.ReadWrite.All', 'DeviceManagementManagedDevices.Read.All', 'DeviceManagementConfiguration.Read.All')) -TokenAppId 'x' -SettingsClientId 'x')
Assert-True ((($allLines -join "`n") -like "*Everything this app uses is covered*") -and -not (($allLines -join "`n") -like "*Quickest fix*")) `
    "Format-GraphRoleReport: nothing to fix, no fix instructions"

# -----------------------------------------------------------------
# Which permission a refused request needs (Helpers.ps1)
# -----------------------------------------------------------------
Assert-Equal "DeviceManagementScripts.ReadWrite.All (application)" `
    (Get-GraphPermissionHint "POST https://graph.microsoft.com/beta/deviceManagement/deviceManagementScripts failed: Forbidden") `
    "Get-GraphPermissionHint: platform scripts"
Assert-Equal "DeviceManagementApps.Read.All (application)" `
    (Get-GraphPermissionHint "POST https://graph.microsoft.com/beta/deviceManagement/reports/retrieveDeviceAppInstallationStatusReport failed") `
    "Get-GraphPermissionHint: the install status report"
Assert-Equal "DeviceManagementApps.ReadWrite.All (application)" `
    (Get-GraphPermissionHint "PATCH https://graph.microsoft.com/beta/deviceAppManagement/mobileApps/x failed") `
    "Get-GraphPermissionHint: apps"
# What Graph itself named beats anything worked out from the address - this
# is the body a tenant actually returned for a read of the platform scripts.
# The whole chain, on the body a tenant actually returned: the refusal must
# come out naming the two scopes, not "likely missing a required permission".
$forbiddenBody = '{ "_version": 3, "Message": "Application is not authorized to perform this operation. Application must have one of the following scopes: DeviceManagementScripts.Read.All, DeviceManagementScripts.ReadWrite.All - Operation ID (for customer support): 00000000-0000-0000-0000-000000000000" }'
# 2.80.3: one new sign-in when Graph refuses for a permission the token lacks - not when it has it, not twice in 5 minutes.
$now = [datetime]'2026-12-15T18:00:00'
$tr = @(
    (Test-GraphTokenRefreshDue -Permission 'X.ReadWrite.All' -Roles @('Y.Read.All') -Last $null -Now $now),
    (Test-GraphTokenRefreshDue -Permission 'X.ReadWrite.All' -Roles @('X.ReadWrite.All') -Last $null -Now $now),
    (Test-GraphTokenRefreshDue -Permission 'X.ReadWrite.All' -Roles @() -Last $now.AddMinutes(-2) -Now $now),
    (Test-GraphTokenRefreshDue -Permission 'X.ReadWrite.All' -Roles @() -Last $now.AddMinutes(-6) -Now $now),
    (Test-GraphTokenRefreshDue -Permission 'X.Read.All' -Roles @('X.ReadWrite.All') -Last $null -Now $now),
    (Test-GraphTokenRefreshDue -Permission 'A.Read.All and B.Read.All' -Roles @('A.Read.All') -Last $null -Now $now),
    (Test-GraphTokenRefreshDue -Permission '' -Roles @() -Last $null -Now $now))
Assert-Equal (($tr | ForEach-Object { [int]$_ }) -join '') '1001010' "Test-GraphTokenRefreshDue (2.80.3): lacking the role - due; held (or its ReadWrite) - not; at most once in 5 minutes; either of two"
$forbiddenFriendly = ConvertTo-FriendlyGraphError "Response status code does not indicate success: Forbidden (Forbidden).`n$forbiddenBody"
Assert-True ($forbiddenFriendly -like "*DeviceManagementScripts.Read.All*") `
    "ConvertTo-FriendlyGraphError: a Forbidden names the scopes Graph asked for" $forbiddenFriendly
Assert-Equal $forbiddenFriendly (ConvertTo-FriendlyGraphError $forbiddenFriendly) `
    "ConvertTo-FriendlyGraphError: converting an already-converted message changes nothing"

# Through a real ErrorRecord, which is what a fetch actually hands over.
# ToString() on a record that has ErrorDetails returns the DETAILS, so
# building the message from it dropped the exception's own text and repeated
# the body - a string-only test can't catch that.
$forbiddenException = New-Object System.Exception("Response status code does not indicate success: Forbidden (Forbidden).")
$forbiddenRecord = New-Object System.Management.Automation.ErrorRecord($forbiddenException, 'GraphFail', 'NotSpecified', $null)
$forbiddenRecord.ErrorDetails = New-Object System.Management.Automation.ErrorDetails($forbiddenBody)
$recordMessage = Get-GraphErrorRecordMessage $forbiddenRecord
Assert-True ($recordMessage -like "*Forbidden (Forbidden)*") `
    "Get-GraphErrorRecordMessage: keeps the exception's own text" $recordMessage
Assert-True ($recordMessage -like "*DeviceManagementScripts.Read.All*") `
    "Get-GraphErrorRecordMessage: adds Graph's body to it" $recordMessage
Assert-Equal 1 ([regex]::Matches($recordMessage, '_version').Count) `
    "Get-GraphErrorRecordMessage: the body appears once, not twice"

# Through an actual runspace, the way every Graph fetch in this app runs.
# ErrorDetails does NOT survive that crossing - EndInvoke re-wraps the
# failure and the caller's record has none - so the body is stashed on the
# exception, which does survive. Asserting on a hand-built ErrorRecord in
# this process passed for three attempts while the real path stayed broken.
$crossingRunspace = [runspacefactory]::CreateRunspace()
$crossingRunspace.Open()
$crossingShell = [powershell]::Create()
$crossingShell.Runspace = $crossingRunspace
# no [void] in front: Windows PowerShell won't chain .AddArgument off it
$crossingShell.AddScript({
    param($Body)
    try {
        $ex = New-Object System.Exception("Response status code does not indicate success: Forbidden (Forbidden).")
        $rec = New-Object System.Management.Automation.ErrorRecord($ex, 'GraphFail', 'NotSpecified', $null)
        $rec.ErrorDetails = New-Object System.Management.Automation.ErrorDetails($Body)
        throw $rec
    }
    catch {
        $detail = [string]$_.ErrorDetails.Message
        if ($detail -and $_.Exception) { try { $_.Exception.Data['GraphBody'] = $detail } catch { } }
        throw
    }
}).AddArgument($forbiddenBody) | Out-Null
$crossingHandle = $crossingShell.BeginInvoke()
$crossedMessage = ''
try { [void]$crossingShell.EndInvoke($crossingHandle) }
catch { $crossedMessage = Get-GraphErrorRecordMessage $_ }
$crossingShell.Dispose()
$crossingRunspace.Close()
Assert-True ($crossedMessage -like "*Forbidden (Forbidden)*") `
    "Get-GraphErrorRecordMessage: a failure out of a runspace keeps its status text" $crossedMessage
Assert-True ($crossedMessage -like "*DeviceManagementScripts.Read.All*") `
    "Get-GraphErrorRecordMessage: and Graph's body, which ErrorDetails loses on the way out" $crossedMessage
Assert-True ((ConvertTo-FriendlyGraphError $crossedMessage) -like "*Add DeviceManagementScripts.Read.All*") `
    "the whole chain: a refusal crossing a runspace still names the scopes to add"

Assert-Equal "DeviceManagementScripts.Read.All or DeviceManagementScripts.ReadWrite.All (application)" `
    (Get-GraphPermissionHint 'GET https://graph.microsoft.com/beta/deviceManagement/deviceManagementScripts -> Forbidden - {"Message":"Application is not authorized to perform this operation. Application must have one of the following scopes: DeviceManagementScripts.Read.All, DeviceManagementScripts.ReadWrite.All - Operation ID"}') `
    "Get-GraphPermissionHint: prefers the scopes Graph named over the guess from the address"
Assert-Equal "Group.Read.All and Directory.Read.All (application)" `
    (Get-GraphPermissionHint "GET https://graph.microsoft.com/v1.0/groups?`$filter=... failed") `
    "Get-GraphPermissionHint: groups and users"
Assert-Null (Get-GraphPermissionHint "Something else entirely went wrong") `
    "Get-GraphPermissionHint: nothing claimed for an unrelated error"

$forbidden = ConvertTo-FriendlyGraphError "Create platform script failed: Forbidden (Forbidden)`nGraph said: {""error"":{""code"":""Forbidden""}} at https://graph.microsoft.com/beta/deviceManagement/deviceManagementScripts"
Assert-True ($forbidden -like "*DeviceManagementScripts.ReadWrite.All*") `
    "ConvertTo-FriendlyGraphError: a refused request names the permission to add"
Assert-True ($forbidden -like "*Raw error:*") `
    "ConvertTo-FriendlyGraphError: the original error text is kept underneath"
Assert-Equal "Just a plain message" (ConvertTo-FriendlyGraphError "Just a plain message") `
    "ConvertTo-FriendlyGraphError: an unrecognized error is left alone"

# -----------------------------------------------------------------
# Platform scripts (PlatformScripts.ps1)
# -----------------------------------------------------------------
Assert-Equal "V3JpdGUtSG9zdCAnaGknCg==" (ConvertTo-PlatformScriptBase64 "Write-Host 'hi'`n") `
    "ConvertTo-PlatformScriptBase64: UTF-8 base64, no BOM"
Assert-Equal "Write-Host 'hi'" (ConvertFrom-PlatformScriptBase64 (ConvertTo-PlatformScriptBase64 "Write-Host 'hi'")) `
    "ConvertFrom-PlatformScriptBase64: round-trips a script unchanged"
Assert-Equal "" (ConvertFrom-PlatformScriptBase64 "not base64 at all !!") `
    "ConvertFrom-PlatformScriptBase64: unreadable content is empty, not an error"
Assert-Equal "Set-TimeZone.ps1" (Get-PlatformScriptFileName -DisplayName "Set TimeZone" -FileName "") `
    "Get-PlatformScriptFileName: derives a file name from the script name"
Assert-Equal "my-script.ps1" (Get-PlatformScriptFileName -DisplayName "Anything" -FileName "my-script") `
    "Get-PlatformScriptFileName: adds the .ps1 extension to what was typed"
Assert-Equal "keep.me.ps1" (Get-PlatformScriptFileName -DisplayName "Anything" -FileName "keep.me.ps1") `
    "Get-PlatformScriptFileName: leaves a proper file name alone"

Assert-Equal "Enter a name for the script." (Test-PlatformScriptInput -DisplayName "  " -ScriptContent "Write-Host 1") `
    "Test-PlatformScriptInput: a script needs a name"
Assert-True ((Test-PlatformScriptInput -DisplayName "X" -ScriptContent "   ") -like "*empty*") `
    "Test-PlatformScriptInput: an empty script is refused"
Assert-True ((Test-PlatformScriptInput -DisplayName "X" -ScriptContent ("a" * 200001)) -like "*200 KB*") `
    "Test-PlatformScriptInput: a script over Intune's size limit is refused"
Assert-Null (Test-PlatformScriptInput -DisplayName "Set time zone" -ScriptContent "Set-TimeZone -Id 'W. Europe Standard Time'") `
    "Test-PlatformScriptInput: nothing wrong with a normal script"

$scriptBody = New-PlatformScriptBody -DisplayName " Set time zone " -Description "" -FileName "" `
    -ScriptContent "Set-TimeZone -Id 'W. Europe Standard Time'" -RunAsAccount 'user' -RunAs32Bit $true -EnforceSignatureCheck $false
Assert-Equal "Set time zone" $scriptBody.displayName "New-PlatformScriptBody: trims the name"
Assert-Equal "Set-time-zone.ps1" $scriptBody.fileName "New-PlatformScriptBody: fills in a file name"
Assert-Equal "user" $scriptBody.runAsAccount "New-PlatformScriptBody: keeps the run-as choice"
Assert-Equal $true $scriptBody.runAs32Bit "New-PlatformScriptBody: keeps the 32-bit choice"
Assert-Equal "#microsoft.graph.deviceManagementScript" $scriptBody.'@odata.type' "New-PlatformScriptBody: the type Graph expects"
Assert-Equal "Set-TimeZone -Id 'W. Europe Standard Time'" (ConvertFrom-PlatformScriptBase64 $scriptBody.scriptContent) `
    "New-PlatformScriptBody: the script itself survives the round trip"

$assignBody = New-PlatformScriptAssignBody -GroupIds @("11111111-1111-1111-1111-111111111111", "11111111-1111-1111-1111-111111111111", "22222222-2222-2222-2222-222222222222")
Assert-Equal 2 @($assignBody.deviceManagementScriptAssignments).Count "New-PlatformScriptAssignBody: the same group twice is one assignment"
Assert-Equal "#microsoft.graph.groupAssignmentTarget" @($assignBody.deviceManagementScriptAssignments)[0].target.'@odata.type' `
    "New-PlatformScriptAssignBody: assigns to a group target"
Assert-Equal 0 @((New-PlatformScriptAssignBody -GroupIds @()).deviceManagementScriptAssignments).Count `
    "New-PlatformScriptAssignBody: no groups is an empty list, which clears the assignments"

$listed = ConvertTo-PlatformScriptRow @{ id = "s1"; displayName = "Set time zone"; fileName = "tz.ps1"; runAsAccount = "user"; runAs32Bit = $true; enforceSignatureCheck = $false; lastModifiedDateTime = "2026-09-17 08:14:00" }
Assert-Equal "Signed-in user" $listed.RunAs "ConvertTo-PlatformScriptRow: says who the script runs as in words"
Assert-Equal "Yes" $listed.RunAs32Bit "ConvertTo-PlatformScriptRow: 32-bit as Yes/No"
Assert-Equal "Not required" $listed.Signature "ConvertTo-PlatformScriptRow: signature check in words"
Assert-Equal "2026-09-17 08:14" $listed.Modified "ConvertTo-PlatformScriptRow: shortens the timestamp"
Assert-Equal "System" (ConvertTo-PlatformScriptRow @{ runAsAccount = "system" }).RunAs "ConvertTo-PlatformScriptRow: the system account"

$assignments = @(
    @{ target = @{ groupId = "g1" } },
    @{ target = @{ groupId = "g2" } },
    @{ target = @{ '@odata.type' = '#microsoft.graph.allDevicesAssignmentTarget' } }
)
$knownNames = @{ "g1" = "SG-Intune-AllDevices" }
$assignedNames = @(Get-PlatformScriptGroupNames -Assignments $assignments -GroupNamesById $knownNames)
Assert-Equal "SG-Intune-AllDevices" $assignedNames[0] "Get-PlatformScriptGroupNames: uses the group name when it's known"
Assert-Equal "g2" $assignedNames[1] "Get-PlatformScriptGroupNames: an unknown group keeps its id rather than disappearing"
Assert-Equal 2 $assignedNames.Count "Get-PlatformScriptGroupNames: a non-group target is skipped"

$runState = ConvertTo-ScriptRunStateRow @{
    runState = 'fail'; errorCode = -2147024894; errorDescription = 'The system cannot find the file specified'
    resultMessage = 'Set-TimeZone : not recognized'; lastStateUpdateDateTime = '2026-09-17 06:32:00'
    managedDevice = @{ deviceName = 'HR-PC-0110'; userPrincipalName = 'chiara.rossi@contoso.com' }
}
Assert-Equal "HR-PC-0110" $runState.DeviceName "ConvertTo-ScriptRunStateRow: the expanded device's name"
Assert-Equal "Failed" $runState.State "ConvertTo-ScriptRunStateRow: Intune's runState in plain words"
Assert-Equal "The system cannot find the file specified" $runState.ErrorText "ConvertTo-ScriptRunStateRow: prefers Intune's own error text"
Assert-Equal "2026-09-17 06:32" $runState.LastRun "ConvertTo-ScriptRunStateRow: shortened timestamp"
$noDevice = ConvertTo-ScriptRunStateRow @{ runState = 'success'; managedDeviceId = 'abc-123' }
Assert-Equal "abc-123" $noDevice.DeviceName "ConvertTo-ScriptRunStateRow: falls back to the device id when it wasn't expanded"
Assert-Equal "Success" $noDevice.State "ConvertTo-ScriptRunStateRow: success"
Assert-Equal "0x8007002E (-2147024850)" (ConvertTo-ScriptRunStateRow @{ runState = 'fail'; errorCode = -2147024850 }).ErrorText `
    "ConvertTo-ScriptRunStateRow: without error text it shows the code"

Assert-Equal "Intune hasn't reported a run of this script yet." (Format-ScriptRunSummary @()) "Format-ScriptRunSummary: nothing reported yet"
Assert-Equal "2 devices: 1 Failed, 1 Success" (Format-ScriptRunSummary @($runState, $noDevice)) "Format-ScriptRunSummary: counts the states"

# Intune stores "install time required" in steps of 5 (verified live: 61 comes back as 60)
Assert-Equal 60 (Get-NormalizedInstallTimeMinutes 60) "Get-NormalizedInstallTimeMinutes: a multiple of 5 is left alone"
Assert-Equal 60 (Get-NormalizedInstallTimeMinutes 61) "Get-NormalizedInstallTimeMinutes: 61 becomes 60, which is what Intune keeps"
Assert-Equal 65 (Get-NormalizedInstallTimeMinutes 64) "Get-NormalizedInstallTimeMinutes: rounds to the nearest step, not always down"
Assert-Equal 65 (Get-NormalizedInstallTimeMinutes 65) "Get-NormalizedInstallTimeMinutes: 65 is already a step"
Assert-Equal 5 (Get-NormalizedInstallTimeMinutes 1) "Get-NormalizedInstallTimeMinutes: never below one step"
Assert-Equal 5 (Get-NormalizedInstallTimeMinutes 0) "Get-NormalizedInstallTimeMinutes: 0 would mean give up at once"
Assert-Equal 1440 (Get-NormalizedInstallTimeMinutes 5000) "Get-NormalizedInstallTimeMinutes: capped at Intune's maximum of a day"
Assert-Null (Get-NormalizedInstallTimeMinutes "not a number") "Get-NormalizedInstallTimeMinutes: nothing to normalize"

$templateSource = [pscustomobject]@{
    appId = '3f1c2a9e-5b7d-4e21-9a0c-8d6e4b1f2a37'; appName = '7-Zip'; wingetId = '7zip.7zip'
    intuneAppType = 'Windows app (Win32)'; intuneAppVersion = '24.08'
    requiredFor = @('SG-All'); availableFor = @(); uninstallFor = @(); excludeFor = @('SG-Contractors')
    metadata = [pscustomobject]@{ publisher = 'Igor Pavlov' }
}
$template = ConvertTo-TemplateAppRecord -App $templateSource
Assert-Equal "" $template.appId "ConvertTo-TemplateAppRecord: the App ID goes"
Assert-Equal "" $template.intuneAppType "ConvertTo-TemplateAppRecord: Intune's reported type goes"
Assert-Equal "" $template.intuneAppVersion "ConvertTo-TemplateAppRecord: Intune's reported version goes"
Assert-Equal "7-Zip" $template.appName "ConvertTo-TemplateAppRecord: the name stays"
Assert-Equal "7zip.7zip" $template.wingetId "ConvertTo-TemplateAppRecord: the Winget ID stays"
Assert-Equal "SG-All" (@($template.requiredFor) -join ',') "ConvertTo-TemplateAppRecord: groups stay"
Assert-Equal "SG-Contractors" (@($template.excludeFor) -join ',') "ConvertTo-TemplateAppRecord: exclusions stay"
Assert-Equal "Igor Pavlov" $template.metadata.publisher "ConvertTo-TemplateAppRecord: the metadata stays"
Assert-Equal '3f1c2a9e-5b7d-4e21-9a0c-8d6e4b1f2a37' $templateSource.appId "ConvertTo-TemplateAppRecord: the app it came from is untouched"
$templateWithPackage = ConvertTo-TemplateAppRecord -App ([pscustomobject]@{ appName = 'Tool'; packagePath = '\\share\pkg\tool.intunewin'; requiredFor = @(); availableFor = @(); uninstallFor = @(); excludeFor = @() })
Assert-Equal '\\share\pkg\tool.intunewin' $templateWithPackage.packagePath "ConvertTo-TemplateAppRecord: the package path stays - it isn't tied to a tenant"


# -----------------------------------------------------------------
# Assignments, including exclusions (Assignments.ps1)
# -----------------------------------------------------------------
$desired = @(Get-DesiredAssignmentEntries -RequiredGroups @('SG-All') -AvailableGroups @('SG-Pilot') -ExcludeGroups @('SG-Contractors'))
Assert-Equal 4 $desired.Count "Get-DesiredAssignmentEntries: an exclusion is added to every intent the app uses"
Assert-True (@($desired | Where-Object { $_.Key -eq 'required|include|SG-All' }).Count -eq 1) "Get-DesiredAssignmentEntries: the required group"
Assert-True (@($desired | Where-Object { $_.Key -eq 'available|exclude|SG-Contractors' }).Count -eq 1) "Get-DesiredAssignmentEntries: excluded from available too"
Assert-Equal 0 @(Get-DesiredAssignmentEntries -ExcludeGroups @('SG-Contractors')).Count `
    "Get-DesiredAssignmentEntries: an exclusion alone means nothing - no intent uses it"
$bothWays = @(Get-DesiredAssignmentEntries -RequiredGroups @('SG-All', 'SG-Contractors') -ExcludeGroups @('SG-Contractors'))
Assert-True (@($bothWays | Where-Object { $_.Key -eq 'required|include|SG-Contractors' }).Count -eq 0) `
    "Get-DesiredAssignmentEntries: a group both included and excluded is only excluded"
Assert-Equal 2 @(Get-DesiredAssignmentEntries -RequiredGroups @(' SG-All ', 'SG-All', $null, '') -AvailableGroups @('SG-Pilot')).Count `
    "Get-DesiredAssignmentEntries: blanks dropped, duplicates and stray spaces collapsed"

$otherTargets = @()
$currentEntries = @(ConvertTo-CurrentAssignmentEntries -Assignments @(
    @{ intent = 'required'; target = @{ '@odata.type' = '#microsoft.graph.groupAssignmentTarget'; groupId = 'g1' } },
    @{ intent = 'required'; target = @{ '@odata.type' = '#microsoft.graph.exclusionGroupAssignmentTarget'; groupId = 'g2' } },
    @{ intent = 'available'; target = @{ '@odata.type' = '#microsoft.graph.someFutureAssignmentTarget' } }
) -GroupNameById @{ 'g1' = 'SG-All'; 'g2' = 'SG-Contractors' } -OtherTargets ([ref]$otherTargets))
Assert-Equal 2 $currentEntries.Count "ConvertTo-CurrentAssignmentEntries: group targets only"
Assert-Equal "required|exclude|SG-Contractors" $currentEntries[1].Key "ConvertTo-CurrentAssignmentEntries: an exclusion target is read as an exclusion"
Assert-Equal 1 $otherTargets.Count "ConvertTo-CurrentAssignmentEntries: a target the catalog can't hold is reported separately, not dropped silently"
Assert-Equal "[available] someFuture" $otherTargets[0] "ConvertTo-CurrentAssignmentEntries: ...readably, without Graph's type prefix"

# A send never leaves a group out (2.38.13): the body would replace the whole list and drop its assignment.
$unrEntries = @(Get-DesiredAssignmentEntries -RequiredGroups @('SG-A', '[All devices]') -AvailableGroups @('SG-B'))
Assert-Equal 'SG-B' ((Get-UnresolvedAssignmentGroups -Entries $unrEntries -GroupIdByName @{ 'SG-A' = 'id-a' }) -join ',') "Get-UnresolvedAssignmentGroups: the group without an ID - not All devices"
Assert-Equal 0 @(Get-UnresolvedAssignmentGroups -Entries $unrEntries -GroupIdByName @{ 'SG-A' = 'id-a'; 'SG-B' = 'id-b' }).Count "Get-UnresolvedAssignmentGroups: every group found, nothing left out"

# Microsoft Store search (2.38.13): the Store catalog's answer as rows - only real Store product IDs, once each.
$storeAnswer = [pscustomobject]@{ '$type' = 'x'; Data = @(
    [pscustomobject]@{ PackageIdentifier = '9WZDNCRFJ3PZ'; PackageName = 'Company Portal'; Publisher = 'Microsoft Corporation' },
    [pscustomobject]@{ PackageIdentifier = '9wzdncrfj3pz'; PackageName = 'Company Portal (again)'; Publisher = 'Microsoft Corporation' },
    [pscustomobject]@{ PackageIdentifier = 'XPDC2RH70K22MN'; PackageName = 'Discord'; Publisher = 'Discord Inc.' },
    [pscustomobject]@{ PackageIdentifier = 'Some.Winget.Id'; PackageName = 'Not a Store app'; Publisher = 'x' }) }
$storeRows = @(ConvertFrom-StoreSearchResult $storeAnswer)
Assert-Equal 2 $storeRows.Count "ConvertFrom-StoreSearchResult: Store product IDs only, each once"
Assert-Equal 'Company Portal|9WZDNCRFJ3PZ|Microsoft Corporation' "$($storeRows[0].Name)|$($storeRows[0].Id)|$($storeRows[0].Publisher)" "ConvertFrom-StoreSearchResult: name, ID and publisher"
Assert-Equal 'XPDC2RH70K22MN' $storeRows[1].Id "ConvertFrom-StoreSearchResult: XP... IDs too"
Assert-Equal 0 @(ConvertFrom-StoreSearchResult $null).Count "ConvertFrom-StoreSearchResult: no answer, no rows"

# Install status (2.38.9): who the groups target but the report doesn't list yet.
$rep = @([pscustomobject]@{ DeviceName = 'PC-01'; UserName = 'anna@contoso.com' })
$exp = @(Get-ExpectedInstallRows -ReportRows $rep -Members @(
    @{ Kind = 'device'; Name = 'pc-01'; Group = 'SG-A'; Intent = 'Required' },
    @{ Kind = 'device'; Name = 'PC-02'; Group = 'SG-A'; Intent = 'Required' },
    @{ Kind = 'device'; Name = 'PC-02'; Group = 'SG-B'; Intent = 'Available' },
    @{ Kind = 'user'; Name = 'Anna'; Upn = 'ANNA@contoso.com'; Group = 'SG-U'; Intent = 'Available' },
    @{ Kind = 'user'; Name = 'Ben'; Upn = 'ben@contoso.com'; Group = 'SG-U'; Intent = 'Available' }))
Assert-Equal 2 $exp.Count "Get-ExpectedInstallRows: devices and users the report already lists are left out (case-insensitive)"
Assert-Equal 'PC-02' $exp[0].Name "Get-ExpectedInstallRows: a device not reported yet is listed"
Assert-Equal 'SG-A (Required), SG-B (Available)' (@($exp[0].Groups) -join ', ') "Get-ExpectedInstallRows: once, with every group that targets it"
Assert-Equal 'ben@contoso.com' $exp[1].Upn "Get-ExpectedInstallRows: a user not reported yet is listed by UPN"
Assert-Equal 0 @(Get-ExpectedInstallRows -ReportRows @() -Members @()).Count "Get-ExpectedInstallRows: nothing targeted, nothing waiting"

# All users / All devices (2.38.4): Intune's own targets, held in the catalog as [All users] / [All devices].
# The multi-app preview's workers (BatchAssign.ps1, also what Checks compares assignments with) get the helpers
# as text from their own list - every helper the others get must be on it (2.38.4 shipped without Get-AllTargetInfo).
$sharedHelpers = @([regex]::Matches((Get-Content -Raw (Join-Path $PSScriptRoot '..\Private\Graph\Assignments.ps1')), "(?s)function Global:Get-AssignmentScriptHelpers.*?\`$names = @\((.*?)\)").Groups[1].Value -split ',' | ForEach-Object { $_.Trim().Trim("'").Trim() } | Where-Object { $_ })
$workerHelpers = @([regex]::Match((Get-Content -Raw (Join-Path $PSScriptRoot '..\EmbeddedScripts\BatchAssign.ps1')), "(?s)\`$assignmentHelperText = \(@\((.*?)\)").Groups[1].Value -split ',' | ForEach-Object { $_.Trim().Trim("'").Trim() } | Where-Object { $_ })
Assert-True ($sharedHelpers.Count -ge 7) "Get-AssignmentScriptHelpers' list is read ($($sharedHelpers.Count) helpers)"
Assert-Equal '' (@($sharedHelpers | Where-Object { $workerHelpers -notcontains $_ }) -join ', ') "BatchAssign's preview workers get every assignment helper"
Assert-Equal '[All users]' (Get-AllTargetInfo ' [all USERS] ').Name "Get-AllTargetInfo: the catalog name, whatever the case and spaces"
Assert-Equal '#microsoft.graph.allDevicesAssignmentTarget' (Get-AllTargetInfo '[All devices]').Type "Get-AllTargetInfo: All devices' Graph type"
Assert-Equal '[All devices]' (Get-AllTargetInfo '#microsoft.graph.allDevicesAssignmentTarget' -Type).Name "Get-AllTargetInfo: from Graph's type back to the catalog name"
Assert-True ($null -eq (Get-AllTargetInfo '#microsoft.graph.allDevicesAssignmentTarget')) "Get-AllTargetInfo (2.38.12): a group named like Graph's type is an ordinary group"
Assert-True ($null -eq (Get-AllTargetInfo '[All devices]' -Type)) "Get-AllTargetInfo (2.38.12): -Type takes only Graph's types"
# A real group named "[All users]" keeps its ID - read as the name it would compare (and send) as Intune's All users.
$fakeGid = '11111111-2222-3333-4444-555555555555'
$fakeNames = @{}; $fakeNames[$fakeGid] = '[All users]'
$tokenGroup = @(ConvertTo-CurrentAssignmentEntries -Assignments @(@{ intent = 'required'; target = @{ '@odata.type' = '#microsoft.graph.groupAssignmentTarget'; groupId = $fakeGid } }) -GroupNameById $fakeNames)
Assert-Equal $fakeGid $tokenGroup[0].Group "ConvertTo-CurrentAssignmentEntries (2.38.12): a group named [All users] stays its ID, never the built-in target"
Assert-True ($null -eq (Get-AllTargetInfo 'All users')) "Get-AllTargetInfo: a group called All users (no brackets) is an ordinary group"
Assert-True ($null -eq (Get-AllTargetInfo '')) "Get-AllTargetInfo: nothing is nothing"
$allOther = @()
$allCurrent = @(ConvertTo-CurrentAssignmentEntries -Assignments @(
    @{ intent = 'required'; target = @{ '@odata.type' = '#microsoft.graph.allDevicesAssignmentTarget' } },
    @{ intent = 'available'; target = @{ '@odata.type' = '#microsoft.graph.allLicensedUsersAssignmentTarget'; deviceAndAppManagementAssignmentFilterId = 'f1'; deviceAndAppManagementAssignmentFilterType = 'include' } }
) -GroupNameById @{} -OtherTargets ([ref]$allOther) -FilterNameById @{ 'f1' = 'Corporate' })
Assert-Equal 2 $allCurrent.Count "ConvertTo-CurrentAssignmentEntries: All devices and All users are read as assignments"
Assert-Equal 0 $allOther.Count "ConvertTo-CurrentAssignmentEntries: ...not as targets the catalog can't hold"
Assert-Equal 'required|include|[All devices]' $allCurrent[0].Key "ConvertTo-CurrentAssignmentEntries: All devices by its catalog name"
Assert-Equal 'available|include|[All users]|include:Corporate' $allCurrent[1].Key "ConvertTo-CurrentAssignmentEntries: All users with its filter"
$allDesired = @(Get-DesiredAssignmentEntries -RequiredGroups @('[all devices]') -AvailableGroups @('[All users]') -ExcludeGroups @('[All users]', 'SG-Contractors') -FilterName '')
Assert-True (@($allDesired | Where-Object { $_.Key -eq 'required|include|[All devices]' }).Count -eq 1) "Get-DesiredAssignmentEntries: All devices in its one spelling"
Assert-True (@($allDesired | Where-Object { $_.Key -eq 'available|include|[All users]' }).Count -eq 1) "Get-DesiredAssignmentEntries: All users can't be excluded, so it stays included"
Assert-True (@($allDesired | Where-Object { $_.Mode -eq 'exclude' -and $_.Group -like '`[All*' }).Count -eq 0) "Get-DesiredAssignmentEntries: no exclusion of All users / All devices"
$allDiff = Get-AssignmentDiff -Current @($allCurrent[0]) -Desired @(Get-DesiredAssignmentEntries -RequiredGroups @('[All devices]'))
Assert-True (-not @($allDiff.ToAdd).Count -and -not @($allDiff.ToRemove).Count) "Get-AssignmentDiff: All devices in Intune and in the catalog - no change"
$allBody = @((New-AppAssignmentBody -Entries $allDesired -GroupIdByName @{ 'SG-Contractors' = 'id-2' } -CurrentAssignments @(
    @{ intent = 'required'; target = @{ '@odata.type' = '#microsoft.graph.allDevicesAssignmentTarget' }; settings = @{ restartSettings = 'kept' } })).mobileAppAssignments)
$allDev = @($allBody | Where-Object { $_.target.'@odata.type' -eq '#microsoft.graph.allDevicesAssignmentTarget' })
Assert-Equal 1 $allDev.Count "New-AppAssignmentBody: All devices is sent as Intune's own target"
Assert-True (-not $allDev[0].target.Contains('groupId')) "New-AppAssignmentBody: ...with no group id"
Assert-Equal 'kept' $allDev[0].settings.restartSettings "New-AppAssignmentBody: All devices keeps the settings it has in Intune"
Assert-Equal 1 @($allBody | Where-Object { $_.target.'@odata.type' -eq '#microsoft.graph.allLicensedUsersAssignmentTarget' }).Count "New-AppAssignmentBody: All users likewise"
Assert-Equal 0 @($allBody | Where-Object { $_.target.'@odata.type' -like '*exclusion*' -and -not $_.target.groupId }).Count "New-AppAssignmentBody: never an exclusion without a group"
Assert-Equal "g9" (ConvertTo-CurrentAssignmentEntries -Assignments @(@{ intent = 'required'; target = @{ '@odata.type' = '#microsoft.graph.groupAssignmentTarget'; groupId = 'g9' } }) -GroupNameById @{})[0].Group `
    "ConvertTo-CurrentAssignmentEntries: an unknown group keeps its id"

$noChange = Get-AssignmentDiff -Current $currentEntries -Desired @(Get-DesiredAssignmentEntries -RequiredGroups @('SG-All') -ExcludeGroups @('SG-Contractors'))
Assert-Equal 0 @($noChange.ToAdd).Count "Get-AssignmentDiff: nothing to add when Intune already matches"
Assert-Equal 0 @($noChange.ToRemove).Count "Get-AssignmentDiff: nothing to remove when Intune already matches"
$movedIntent = Get-AssignmentDiff -Current $currentEntries -Desired @(Get-DesiredAssignmentEntries -AvailableGroups @('SG-All') -ExcludeGroups @('SG-Contractors'))
Assert-True (@($movedIntent.ToAdd) -contains "[available] SG-All") "Get-AssignmentDiff: moving a group to another intent is an add"
Assert-True (@($movedIntent.ToRemove) -contains "[required] SG-All") "Get-AssignmentDiff: ...and a remove of the old intent"
Assert-True (@($movedIntent.ToRemove) -contains "[required] EXCLUDE SG-Contractors") "Get-AssignmentDiff: an exclusion under a no-longer-used intent goes too"

$body = New-AppAssignmentBody -Entries @(Get-DesiredAssignmentEntries -RequiredGroups @('SG-All') -ExcludeGroups @('SG-Contractors')) -GroupIdByName @{ 'SG-All' = 'id-1'; 'SG-Contractors' = 'id-2' }
Assert-Equal 2 @($body.mobileAppAssignments).Count "New-AppAssignmentBody: one entry per assignment"
Assert-Equal "#microsoft.graph.exclusionGroupAssignmentTarget" (@($body.mobileAppAssignments) | Where-Object { $_.target.groupId -eq 'id-2' }).target.'@odata.type' `
    "New-AppAssignmentBody: the excluded group gets an exclusion target"
Assert-Equal 1 @((New-AppAssignmentBody -Entries @(Get-DesiredAssignmentEntries -RequiredGroups @('SG-All', 'SG-Unknown')) -GroupIdByName @{ 'SG-All' = 'id-1' }).mobileAppAssignments).Count `
    "New-AppAssignmentBody: a group with no id yet is skipped rather than sent empty"

# An app with nothing on one side of the comparison - no assignments in
# Intune yet, or no groups in the catalog. Both are ordinary states, and
# both used to end the whole multi-app preview with "Index operation
# failed; the array index evaluated to null": these producers returned an
# empty array, PowerShell unrolled it to $null on the way out, and
# Get-AssignmentDiff's "@($null)" is an array holding one $null whose
# .Key is $null - which is not a legal hashtable key.
$emptyCurrent = ConvertTo-CurrentAssignmentEntries -Assignments @() -GroupNameById @{}
$emptyDesired = Get-DesiredAssignmentEntries
# Pinned, because it is the whole premise of the guard being tested and it
# reads like a bug until you know it is how PowerShell returns an empty
# array. If either of these ever stops being $null, the guard is still
# correct - but these two assertions are what says so on purpose.
Assert-True ($null -eq $emptyCurrent) "ConvertTo-CurrentAssignmentEntries: an empty result reaches the caller as null"
Assert-True ($null -eq $emptyDesired) "Get-DesiredAssignmentEntries: an empty result reaches the caller as null"

$firstPush = Get-AssignmentDiff -Current $emptyCurrent -Desired (Get-DesiredAssignmentEntries -RequiredGroups @('SG-All'))
Assert-Equal 1 @($firstPush.ToAdd).Count "Get-AssignmentDiff: an app with no assignments in Intune yet is all adds"
Assert-Equal 0 @($firstPush.ToRemove).Count "Get-AssignmentDiff: ...and nothing to remove"
$strippedAll = Get-AssignmentDiff -Current (Get-DesiredAssignmentEntries -RequiredGroups @('SG-All')) -Desired $emptyDesired
Assert-Equal 1 @($strippedAll.ToRemove).Count "Get-AssignmentDiff: an app with no groups in the catalog removes what Intune has"
Assert-Equal 0 @($strippedAll.ToAdd).Count "Get-AssignmentDiff: ...and adds nothing"

# Straight $null, and a set with a $null in it - what the embedded scripts
# can be handed, since these functions travel to them as text and their
# input comes back through a JSON config rather than from the code above.
$bothNull = Get-AssignmentDiff -Current $null -Desired $null
Assert-Equal 0 @($bothNull.ToAdd).Count "Get-AssignmentDiff: null on both sides is no change, not a crash"
Assert-Equal 0 @($bothNull.ToRemove).Count "Get-AssignmentDiff: ...on the remove side too"
$withHole = Get-AssignmentDiff -Current @($null) -Desired @(@(Get-DesiredAssignmentEntries -RequiredGroups @('SG-All'))[0], $null)
Assert-Equal 1 @($withHole.ToAdd).Count "Get-AssignmentDiff: a null among real entries is dropped, not indexed"
Assert-Equal 0 @($withHole.ToRemove).Count "Get-AssignmentDiff: a null-only current side removes nothing"
Assert-Equal 0 @((New-AppAssignmentBody -Entries @($null) -GroupIdByName @{ 'SG-All' = 'id-1' }).mobileAppAssignments).Count `
    "New-AppAssignmentBody: a null entry is skipped rather than throwing on a null lookup"

# -----------------------------------------------------------------
# Resolve-AppPackagePath / Get-PackageFolderIndex
# -----------------------------------------------------------------
# Against a real folder tree, because every branch of this resolver is
# about what is actually on disk. Each case is asserted twice - resolved
# fresh, and resolved through a prebuilt index - because the catalog list
# passes an index and the two must not be able to disagree.
$pkgTestRoot = Join-Path ([IO.Path]::GetTempPath()) ("pkgidx-" + [guid]::NewGuid().ToString('N').Substring(0, 8))
$savedRootPath = $Global:App.RootPath
$savedAppFolders = $Global:App.AppFolders
try {
    $pkgDir = Join-Path $pkgTestRoot 'pkgs'
    $Global:App.RootPath = $pkgTestRoot
    $Global:App.AppFolders = @{ Packages = $pkgDir }

    # named after the app, in its own folder - the normal case
    [void](New-Item -ItemType Directory -Path (Join-Path $pkgDir 'Seven-Zip') -Force)
    Set-Content -LiteralPath (Join-Path $pkgDir 'Seven-Zip\Seven-Zip.intunewin') -Value 'x'
    # named after the app but nested somewhere unexpected
    [void](New-Item -ItemType Directory -Path (Join-Path $pkgDir 'odd\deeper') -Force)
    Set-Content -LiteralPath (Join-Path $pkgDir 'odd\deeper\Nested-App.intunewin') -Value 'x'
    # right folder, different file name, exactly one file - packaged by
    # something that kept the source installer's own name
    [void](New-Item -ItemType Directory -Path (Join-Path $pkgDir 'Contoso-Client') -Force)
    Set-Content -LiteralPath (Join-Path $pkgDir 'Contoso-Client\OriginalInstaller.intunewin') -Value 'x'
    # right folder, two files - ambiguous, must not guess
    [void](New-Item -ItemType Directory -Path (Join-Path $pkgDir 'Two-Files') -Force)
    Set-Content -LiteralPath (Join-Path $pkgDir 'Two-Files\a.intunewin') -Value 'x'
    Set-Content -LiteralPath (Join-Path $pkgDir 'Two-Files\b.intunewin') -Value 'x'

    $prebuiltIndex = Get-PackageFolderIndex -Root $pkgDir
    # Five files across four folders - Two-Files contributes both of its.
    Assert-Equal 5 $prebuiltIndex.ByName.Count "Get-PackageFolderIndex: every .intunewin under the folder, once"
    Assert-Equal 4 $prebuiltIndex.ByFolder.Count "Get-PackageFolderIndex: and every folder that holds one"
    foreach ($mode in @('fresh', 'indexed')) {
        $useIndex = if ($mode -eq 'indexed') { $prebuiltIndex } else { $null }
        Assert-True (Resolve-AppPackagePath -AppName 'Seven Zip' -Uncommon $true -Index $useIndex).Found `
            "Resolve-AppPackagePath ($mode): finds a package named after its app"
        Assert-True (Resolve-AppPackagePath -AppName 'Nested App' -Uncommon $true -Index $useIndex).Found `
            "Resolve-AppPackagePath ($mode): finds it however deeply it is nested"
        Assert-True (Resolve-AppPackagePath -AppName 'Contoso Client' -Uncommon $true -Index $useIndex).Found `
            "Resolve-AppPackagePath ($mode): the app's own folder holding one package is that package, whatever it is called"
        Assert-True (-not (Resolve-AppPackagePath -AppName 'Two Files' -Uncommon $true -Index $useIndex).Found) `
            "Resolve-AppPackagePath ($mode): two packages in the folder is ambiguous, not a guess"
        Assert-True (-not (Resolve-AppPackagePath -AppName 'Absent App' -Uncommon $true -Index $useIndex).Found) `
            "Resolve-AppPackagePath ($mode): says so when there is nothing there"
        Assert-True (Resolve-AppPackagePath -AppName 'seven zip' -Uncommon $true -Index $useIndex).Found `
            "Resolve-AppPackagePath ($mode): matches case-insensitively, as the -Filter it replaced did"
    }

    # A stored -PackagePath beats all of the guessing above, because
    # somebody pointed at it deliberately.
    $explicitFile = Join-Path $pkgDir 'odd\deeper\Nested-App.intunewin'
    $byFile = Resolve-AppPackagePath -AppName 'Seven Zip' -Uncommon $true -PackagePath $explicitFile
    Assert-True $byFile.Found "Resolve-AppPackagePath: a stored file path is used as given"
    Assert-Equal $explicitFile $byFile.Path "Resolve-AppPackagePath: and it is that exact file, not the one matching the name"

    $byFolder = Resolve-AppPackagePath -AppName 'Whatever' -Uncommon $true -PackagePath (Join-Path $pkgDir 'Contoso-Client')
    Assert-True $byFolder.Found "Resolve-AppPackagePath: a stored folder holding one package resolves to it"

    $ambiguousFolder = Resolve-AppPackagePath -AppName 'Whatever' -Uncommon $true -PackagePath (Join-Path $pkgDir 'Two-Files')
    Assert-True (-not $ambiguousFolder.Found) "Resolve-AppPackagePath: a stored folder with two packages is still ambiguous"

    # The important one: a path that has gone must NOT quietly fall back
    # to a name match, or the app would deploy a different package than
    # the one it was told to.
    $goneOverride = Resolve-AppPackagePath -AppName 'Seven Zip' -Uncommon $true -PackagePath (Join-Path $pkgDir 'no\such\file.intunewin')
    Assert-True (-not $goneOverride.Found) "Resolve-AppPackagePath: a stored path that no longer exists is not found..."
    Assert-True ($goneOverride.Path -notlike '*Seven-Zip.intunewin') "Resolve-AppPackagePath: ...and does not silently fall back to the name match"

    Assert-True (Resolve-AppPackagePath -AppName 'Seven Zip' -Uncommon $true -PackagePath '   ').Found `
        "Resolve-AppPackagePath: a blank override means 'work it out', not 'nothing'"

    # It has to survive being written and read back. ConvertTo-SingleAppJson
    # builds its JSON field by field rather than serialising the object, so
    # a field nobody adds there is read, held in memory, shown in the
    # editor - and dropped silently the moment the catalog is saved. Which
    # is exactly what happened.
    $roundTripApp = [pscustomobject]@{
        appId = ''; appName = 'Round Trip'; wingetId = 'Some.Winget.Id'
        intuneAppType = ''; intuneAppVersion = ''
        requiredFor = @(); availableFor = @(); uninstallFor = @(); excludeFor = @()
        metadata = $null
        packagePath = 'D:\somewhere\else\Round-Trip.intunewin'
    }
    $roundTripJson = ConvertTo-SingleAppJson -App $roundTripApp
    Assert-True ($roundTripJson -like '*packagePath*') "ConvertTo-SingleAppJson: writes packagePath when it is set"
    $readBack = ConvertTo-AppRecord -Raw ($roundTripJson | ConvertFrom-Json)
    Assert-Equal 'D:\somewhere\else\Round-Trip.intunewin' $readBack.packagePath `
        "ConvertTo-AppRecord: and reads back the same path - a Winget ID does not discard it"

    # ...and an app without one must not grow an empty key.
    $plainApp = [pscustomobject]@{
        appId = ''; appName = 'Plain'; wingetId = 'x.y'
        intuneAppType = ''; intuneAppVersion = ''
        requiredFor = @(); availableFor = @(); uninstallFor = @(); excludeFor = @()
        metadata = $null; packagePath = ''
    }
    Assert-True ((ConvertTo-SingleAppJson -App $plainApp) -notlike '*packagePath*') `
        "ConvertTo-SingleAppJson: leaves packagePath out entirely when unset"

    # App version and Featured app round-trip, and "never recorded" stays
    # null rather than turning into "" / false on the way through.
    $metaRoundTrip = [pscustomobject]@{
        appId = ''; appName = 'Meta Trip'; wingetId = 'x.y'
        intuneAppType = ''; intuneAppVersion = ''
        requiredFor = @(); availableFor = @(); uninstallFor = @(); excludeFor = @()
        metadata = [pscustomobject]@{ description = 'd'; appVersion = '1.2.3'; isFeatured = $true }
    }
    $metaBack = ConvertTo-AppRecord -Raw ((ConvertTo-SingleAppJson -App $metaRoundTrip) | ConvertFrom-Json)
    Assert-Equal '1.2.3' $metaBack.metadata.appVersion "ConvertTo-SingleAppJson/ConvertTo-AppRecord: App version round-trips"
    Assert-Equal $true $metaBack.metadata.isFeatured "ConvertTo-SingleAppJson/ConvertTo-AppRecord: Featured app round-trips"
    $png = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=='
    $iconApp = ConvertTo-AppRecord -Raw ([pscustomobject]@{ appName = 'Icon App'; icon = [pscustomobject]@{ type = 'image/png'; value = $png } })
    $iconBack = ConvertTo-AppRecord -Raw ((ConvertTo-SingleAppJson -App $iconApp) | ConvertFrom-Json)
    Assert-Equal $png $iconBack.icon.value "ConvertTo-SingleAppJson/ConvertTo-AppRecord: the icon round-trips"
    Assert-True ($null -eq (ConvertTo-AppIcon ([pscustomobject]@{ type = 'image/svg+xml'; value = $png }))) "ConvertTo-AppIcon: only PNG or JPEG"
    Assert-True ($null -eq (ConvertTo-AppIcon ([pscustomobject]@{ type = 'image/png'; value = 'not base64!' }))) "ConvertTo-AppIcon: only base64"
    Assert-True ((ConvertTo-SingleAppJson -App $metaBack) -notlike '*"icon"*') "ConvertTo-SingleAppJson: no icon field when there is none"
    $noSup = ConvertTo-AppRecord -Raw ([pscustomobject]@{ appName = 'No Sup'; metadata = [pscustomobject]@{ description = 'x'; supersedes = @() } })
    Assert-True ($null -ne $noSup.metadata.supersedes -and @($noSup.metadata.supersedes).Count -eq 0) "ConvertTo-AppRecord: an empty supersedence list stays empty (supersedes nothing), not null (leave Intune's)"
    $noSupBack = ConvertTo-AppRecord -Raw ((ConvertTo-SingleAppJson -App $noSup) | ConvertFrom-Json)
    Assert-True ($null -ne $noSupBack.metadata.supersedes) "ConvertTo-SingleAppJson/ConvertTo-AppRecord: an empty supersedence list round-trips"
    $metaRoundTrip.metadata = [pscustomobject]@{ description = 'd'; appVersion = $null; isFeatured = $null }
    $metaNullBack = ConvertTo-AppRecord -Raw ((ConvertTo-SingleAppJson -App $metaRoundTrip) | ConvertFrom-Json)
    Assert-Null $metaNullBack.metadata.appVersion "ConvertTo-AppRecord: an unrecorded App version stays null through a save"
    Assert-Null $metaNullBack.metadata.isFeatured "ConvertTo-AppRecord: an unrecorded Featured app stays null through a save"
    $olderFile = ConvertTo-AppRecord -Raw ([pscustomobject]@{ appName = 'Old'; metadata = [pscustomobject]@{ description = 'd' } })
    Assert-Null $olderFile.metadata.appVersion "ConvertTo-AppRecord: a file from before App version reads it as null, not blank"
}
finally {
    $Global:App.RootPath = $savedRootPath
    $Global:App.AppFolders = $savedAppFolders
    Remove-Item -LiteralPath $pkgTestRoot -Recurse -Force -ErrorAction SilentlyContinue
}

# -----------------------------------------------------------------
# Save-ScriptsToFolder pruning
# -----------------------------------------------------------------
# The folder IS the script catalog, so a save removes files for scripts
# that are no longer in the tenant. That is right when the caller read
# the tenant successfully. It is destructive when the caller did NOT:
# an empty set then means "delete everything you have", and one failed
# read would take a local copy with it.
$scriptFolder = Join-Path ([IO.Path]::GetTempPath()) ("scriptcat-" + [guid]::NewGuid().ToString('N').Substring(0, 8))
try {
    [void](New-Item -ItemType Directory -Path $scriptFolder -Force)
    $existing = Join-Path $scriptFolder 'Already-Here.json'
    Set-Content -LiteralPath $existing -Value '{"scriptId":"22222222-2222-2222-2222-222222222222"}' -Encoding UTF8

    # Normal case: this set is the tenant, so what is not in it goes.
    $pruned = Save-ScriptsToFolder -Path $scriptFolder -Scripts @(@{ id = '33333333-3333-3333-3333-333333333333'; displayName = 'Kept One'; scriptContent = 'x' })
    Assert-Equal 1 $pruned.Saved "Save-ScriptsToFolder: writes the script it was given"
    Assert-Equal 1 $pruned.Removed "Save-ScriptsToFolder: and removes one the tenant no longer has"
    Assert-True (-not (Test-Path -LiteralPath $existing)) "Save-ScriptsToFolder: the stale file really is gone"

    # The dangerous case: reads failed, so the set is not the tenant.
    $kept = Join-Path $scriptFolder 'Kept-One.json'
    Assert-True (Test-Path -LiteralPath $kept) "Save-ScriptsToFolder: (the written file is there to be kept)"
    $notPruned = Save-ScriptsToFolder -Path $scriptFolder -Scripts @() -NoPrune
    Assert-Equal 0 $notPruned.Removed "Save-ScriptsToFolder -NoPrune: removes nothing when the caller could not read the tenant"
    Assert-True (Test-Path -LiteralPath $kept) "Save-ScriptsToFolder -NoPrune: an existing local copy survives a failed run"

    # ...and without the switch, an empty set really would empty the folder,
    # which is exactly why the caller has to decide.
    $emptied = Save-ScriptsToFolder -Path $scriptFolder -Scripts @()
    Assert-Equal 1 $emptied.Removed "Save-ScriptsToFolder: an empty set still prunes when pruning was asked for"

    # A List[object], which is what the real caller passes - and what the
    # tests above did NOT, which is why they passed while the app threw.
    # @($list) on a generic list holding hashtables raises "Argument types
    # do not match"; nothing caught it, so it escaped the timer driving
    # the save and left the dialog stuck mid-sentence.
    $listOfScripts = New-Object System.Collections.Generic.List[object]
    [void]$listOfScripts.Add(@{ displayName = 'From A List'; scriptContent = 'x' })
    $threwOnList = $false
    $listResult = $null
    try { $listResult = Save-ScriptsToFolder -Path $scriptFolder -Scripts $listOfScripts -NoPrune }
    catch { $threwOnList = $true }
    Assert-True (-not $threwOnList) "Save-ScriptsToFolder: takes a List[object], which is what its caller actually hands it"
    Assert-Equal 1 $listResult.Saved "Save-ScriptsToFolder: and writes the script that was in the list"

    # Two of them, and a single script that is not a collection at all.
    [void]$listOfScripts.Add(@{ displayName = 'Second In List'; scriptContent = 'y' })
    Assert-Equal 2 (Save-ScriptsToFolder -Path $scriptFolder -Scripts $listOfScripts -NoPrune).Saved `
        "Save-ScriptsToFolder: more than one in the list is fine too"
    Assert-Equal 1 (Save-ScriptsToFolder -Path $scriptFolder -Scripts @{ displayName = 'Just One'; scriptContent = 'z' } -NoPrune).Saved `
        "Save-ScriptsToFolder: a lone script that is not a collection still works"
}
finally { Remove-Item -LiteralPath $scriptFolder -Recurse -Force -ErrorAction SilentlyContinue }

# -----------------------------------------------------------------
# Set-LastAuditCacheEntry - each check keeps its own time, and the
# entry's age is the oldest of them
# -----------------------------------------------------------------
$savedAuditResults = $Global:App.LastAuditResults
try {
    $Global:App.LastAuditResults = @{}
    $fiveDaysAgo = (Get-Date).AddDays(-5)
    # An entry as an old cache file loads it: one Timestamp, no per-check times.
    $Global:App.LastAuditResults['Old App'] = [pscustomobject]@{
        Timestamp = $fiveDaysAgo; Metadata = 'OK'; Groups = 'OK'; Dependencies = 'OK'; Unknown = 'OK'
    }
    Set-LastAuditCacheEntry -AppName 'Old App' -Groups '1 differ: Available for - catalog: A | Intune: (none)'
    $afterPartial = $Global:App.LastAuditResults['Old App']
    Assert-True ([Math]::Abs(([datetime]$afterPartial.Timestamp - $fiveDaysAgo).TotalMinutes) -lt 1) `
        "Set-LastAuditCacheEntry: a Groups-only check does not make five-day-old Metadata look fresh"
    Assert-Equal 'OK' $afterPartial.Metadata "Set-LastAuditCacheEntry: the checks not passed keep their result"
    Assert-True (([datetime]$afterPartial.Checked.Groups) -gt (Get-Date).AddMinutes(-1)) `
        "Set-LastAuditCacheEntry: the check that was passed is stamped now"

    # Both halves of a full audit (Metadata/Groups/Dependencies, then Unknown)
    # bring the whole entry up to date.
    Set-LastAuditCacheEntry -AppName 'Old App' -Metadata 'OK' -Groups 'OK' -Dependencies 'OK'
    Set-LastAuditCacheEntry -AppName 'Old App' -Unknown 'OK'
    Assert-True (([datetime]$Global:App.LastAuditResults['Old App'].Timestamp) -gt (Get-Date).AddMinutes(-1)) `
        "Set-LastAuditCacheEntry: once every check has run again, the entry reads as fresh"

    # A brand-new app with only part checked: its age is that part's.
    Set-LastAuditCacheEntry -AppName 'New App' -Metadata 'OK'
    Assert-True (([datetime]$Global:App.LastAuditResults['New App'].Timestamp) -gt (Get-Date).AddMinutes(-1)) `
        "Set-LastAuditCacheEntry: a new entry is as old as what it holds"
    Assert-Equal $null $Global:App.LastAuditResults['New App'].Checked.Groups "Set-LastAuditCacheEntry: an unchecked part has no time"
}
finally { $Global:App.LastAuditResults = $savedAuditResults }

# -----------------------------------------------------------------
# Get-ExistingSupersedence (EmbeddedScripts\CreateApp.ps1)
# -----------------------------------------------------------------
# Not under Private\, so loaded on its own, with Graph stubbed. What it
# returns is what survives an update's updateRelationships - which
# replaces the whole list, so anything it drops is deleted in Intune.
$createAppScript = Join-Path (Split-Path $privateRoot -Parent) 'EmbeddedScripts\CreateApp.ps1'
$createAppAst = [System.Management.Automation.Language.Parser]::ParseFile($createAppScript, [ref]$null, [ref]$null)
$supersedenceFn = $createAppAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Get-ExistingSupersedence' }, $true) | Select-Object -First 1
Assert-True ($null -ne $supersedenceFn) "Get-ExistingSupersedence: found in CreateApp.ps1"
if ($supersedenceFn) {
    . ([scriptblock]::Create($supersedenceFn.Extent.Text))
    $script:relPages = @(
        @{ value = @(
            @{ '@odata.type' = '#microsoft.graph.mobileAppDependency'; targetId = 'dep-1'; targetType = 'child'; dependencyType = 'autoInstall' }
            @{ '@odata.type' = '#microsoft.graph.mobileAppSupersedence'; targetId = 'old-1'; targetType = 'child'; supersedenceType = 'update' }
            @{ '@odata.type' = '#microsoft.graph.mobileAppSupersedence'; targetId = 'newer-app'; targetType = 'parent'; supersedenceType = 'replace' }
          ); '@odata.nextLink' = 'page2' }
        @{ value = @(
            @{ '@odata.type' = '#microsoft.graph.mobileAppSupersedence'; targetId = 'old-2'; targetType = 'child'; supersedenceType = 'replace' }
          ) }
    )
    $script:relPageIndex = 0
    function Invoke-GraphRequestDetailed { param($Uri, $Method, $StepDescription) $page = $script:relPages[$script:relPageIndex]; $script:relPageIndex++; return $page }
    $keptRels = Get-ExistingSupersedence -AppId 'app-1'
    Assert-Equal 2 @($keptRels).Count "Get-ExistingSupersedence: keeps this app's own supersedence, across pages"
    Assert-Equal 'old-1,old-2' ((@($keptRels) | ForEach-Object { $_.targetId }) -join ',') "Get-ExistingSupersedence: ...and only those - not dependencies, not other apps' (parent) entries"
    Assert-Equal 'update' @($keptRels)[0].supersedenceType "Get-ExistingSupersedence: the supersedence type (update/replace) is kept"
    Assert-Equal '#microsoft.graph.mobileAppSupersedence' @($keptRels)[0].'@odata.type' "Get-ExistingSupersedence: shaped to be sent straight back"
    $script:relPages = @(@{ value = @() }); $script:relPageIndex = 0
    Assert-Equal 0 @(Get-ExistingSupersedence -AppId 'app-1').Count "Get-ExistingSupersedence: none is an empty list"
    function Invoke-GraphRequestDetailed { param($Uri, $Method, $StepDescription) throw 'Forbidden' }
    $readThrew = $false
    try { [void](Get-ExistingSupersedence -AppId 'app-1') } catch { $readThrew = $true }
    Assert-True $readThrew "Get-ExistingSupersedence: a failed read throws, so the update sends nothing instead of wiping the list"
    Remove-Item Function:\Invoke-GraphRequestDetailed -ErrorAction SilentlyContinue
}

# -----------------------------------------------------------------
# Supersedence (metadata.supersedes)
# -----------------------------------------------------------------
$relList = @(
    @{ '@odata.type' = '#microsoft.graph.mobileAppDependency'; targetId = 'dep-1'; targetType = 'child'; targetDisplayName = 'Runtime' }
    @{ '@odata.type' = '#microsoft.graph.mobileAppSupersedence'; targetId = 'old-2'; targetType = 'child'; targetDisplayName = 'Tool 1.0'; supersedenceType = 'replace' }
    @{ '@odata.type' = '#microsoft.graph.mobileAppSupersedence'; targetId = 'newer'; targetType = 'parent'; targetDisplayName = 'Tool 3.0'; supersedenceType = 'update' }
)
$supEntries = @(ConvertTo-SupersedenceEntries -Relationships $relList)
Assert-Equal 1 $supEntries.Count "ConvertTo-SupersedenceEntries: only this app's own (child) supersedence, not dependencies or parents"
Assert-Equal 'old-2' $supEntries[0].appId "ConvertTo-SupersedenceEntries: keeps the target App ID"
Assert-Equal 'Tool 1.0' $supEntries[0].name "ConvertTo-SupersedenceEntries: ...and its name"
Assert-Equal 'replace' $supEntries[0].type "ConvertTo-SupersedenceEntries: ...and the type"
Assert-Equal "(none)" (Format-SupersedenceSummary @()) "Format-SupersedenceSummary: nothing reads as (none)"
Assert-True ((Format-SupersedenceSummary $supEntries) -like '*Tool 1.0*uninstall*') "Format-SupersedenceSummary: says Replace uninstalls the old app"
$sameRenamed = @([pscustomobject]@{ appId = 'old-2'; name = 'Tool 1.0 (renamed)'; type = 'replace' })
Assert-Equal (Get-SupersedenceCompareKey $supEntries) (Get-SupersedenceCompareKey $sameRenamed) "Get-SupersedenceCompareKey: a renamed app is still the same app"
$typeChanged = @([pscustomobject]@{ appId = 'old-2'; name = 'Tool 1.0'; type = 'update' })
Assert-True ((Get-SupersedenceCompareKey $supEntries) -ne (Get-SupersedenceCompareKey $typeChanged)) "Get-SupersedenceCompareKey: a changed type is a difference"

# Compare: skipped while never recorded locally, or unreadable remotely
$supLocalNull = [pscustomobject]@{ description = 'd'; supersedes = $null }
$supRemote = [pscustomobject]@{ description = 'd'; supersedes = $supEntries }
Assert-Equal 0 @(Get-CatalogMetadataFieldDiffs -Local $supLocalNull -Remote $supRemote | Where-Object { $_.Field -eq 'Supersedence' }).Count "Get-CatalogMetadataFieldDiffs: supersedence never recorded locally is not a difference"
$supLocalEmpty = [pscustomobject]@{ description = 'd'; supersedes = @() }
Assert-Equal 1 @(Get-CatalogMetadataFieldDiffs -Local $supLocalEmpty -Remote $supRemote | Where-Object { $_.Field -eq 'Supersedence' }).Count "Get-CatalogMetadataFieldDiffs: recorded as none while Intune has one is a difference"
Assert-Equal 0 @(Get-CatalogMetadataFieldDiffs -Local $supLocalEmpty -Remote ([pscustomobject]@{ description = 'd'; supersedes = $null }) | Where-Object { $_.Field -eq 'Supersedence' }).Count "Get-CatalogMetadataFieldDiffs: an unreadable remote list is not a difference"
Assert-Equal 0 @(Get-CatalogMetadataFieldDiffs -Local $supLocalEmpty -Remote $supRemote -OdataType 'winGetApp' | Where-Object { $_.Field -eq 'Supersedence' }).Count "Get-CatalogMetadataFieldDiffs: supersedence is only compared for Win32 apps"
$supMerged = Merge-CatalogMetadata -Remote $supRemote -Local $supLocalEmpty -KeepLocalFields @('Supersedence')
Assert-Equal 0 @($supMerged.supersedes).Count "Merge-CatalogMetadata: keeping the local supersedence works by its label"

# Catalog file: entries round-trip; null and [] stay different
$supApp = [pscustomobject]@{
    appId = ''; appName = 'Sup Trip'; wingetId = 'x.y'; intuneAppType = ''; intuneAppVersion = ''
    requiredFor = @(); availableFor = @(); uninstallFor = @(); excludeFor = @()
    metadata = [pscustomobject]@{ description = 'd'; supersedes = $supEntries }
}
$supBack = ConvertTo-AppRecord -Raw ((ConvertTo-SingleAppJson -App $supApp) | ConvertFrom-Json)
Assert-Equal 'old-2' @($supBack.metadata.supersedes)[0].appId "ConvertTo-SingleAppJson/ConvertTo-AppRecord: supersedence round-trips"
Assert-Equal 'replace' @($supBack.metadata.supersedes)[0].type "ConvertTo-SingleAppJson/ConvertTo-AppRecord: ...with its type"
$supApp.metadata = [pscustomobject]@{ description = 'd'; supersedes = $null }
Assert-Null (ConvertTo-AppRecord -Raw ((ConvertTo-SingleAppJson -App $supApp) | ConvertFrom-Json)).metadata.supersedes "ConvertTo-AppRecord: never-recorded supersedence stays null through a save"
Assert-Equal "[]" (ConvertTo-SupersedenceJson -Entries @()) "ConvertTo-SupersedenceJson: recorded as none is [], not null"
Assert-Equal "null" (ConvertTo-SupersedenceJson -Entries $null) "ConvertTo-SupersedenceJson: never recorded is null"

# Deploy config: SupersedenceSet says whether the list is the catalog's
$cfgBase = @{ TenantId = 't'; ClientId = 'c'; CertificateThumbprint = 'x'; Mode = 'UpdateMetadata'; ExistingAppId = 'a'; AppName = 'n'
    MinDiskSpaceMB = 0; MinMemoryMB = 0; MinProcessors = 0; MinCpuSpeedMHz = 0; InstallTimeMinutes = 60; ReturnCodes = @() }
$cfgUnknown = [pscustomobject]($cfgBase + @{ Supersedence = $null }) | ForEach-Object { (ConvertTo-CreateAppConfigJson -Config $_) | ConvertFrom-Json }
Assert-Equal $false $cfgUnknown.SupersedenceSet "ConvertTo-CreateAppConfigJson: unknown supersedence is not set (an update keeps Intune's)"
$cfgNone = [pscustomobject]($cfgBase + @{ Supersedence = @() }) | ForEach-Object { (ConvertTo-CreateAppConfigJson -Config $_) | ConvertFrom-Json }
Assert-Equal $true $cfgNone.SupersedenceSet "ConvertTo-CreateAppConfigJson: recorded as none is set (an update clears Intune's)"
$cfgSome = [pscustomobject]($cfgBase + @{ Supersedence = $supEntries }) | ForEach-Object { (ConvertTo-CreateAppConfigJson -Config $_) | ConvertFrom-Json }
Assert-Equal 'old-2' @($cfgSome.Supersedence)[0].targetId "ConvertTo-CreateAppConfigJson: entries go out as targetId..."
Assert-Equal 'replace' @($cfgSome.Supersedence)[0].supersedenceType "ConvertTo-CreateAppConfigJson: ...and supersedenceType"

# Custom Config counts supersedence (a real setting); the default is none
$supDefaults = Get-DefaultAppMetadata -AppName "Some Winget App" -WingetId "some.app" -Uncommon $false
Assert-Equal 0 @($supDefaults.supersedes).Count "Get-DefaultAppMetadata: supersedes nothing by default"
$supCustom = $supDefaults.PSObject.Copy(); $supCustom.supersedes = $supEntries
Assert-Equal $true (Test-AppHasCustomConfig -App ([pscustomobject]@{ appName = "Some Winget App"; wingetId = "some.app"; metadata = $supCustom })) "Test-AppHasCustomConfig: superseding an app is custom config"

# Get-ConfigSupersedence (CreateApp.ps1) - what an update/create sends
$configSupFn = $createAppAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Get-ConfigSupersedence' }, $true) | Select-Object -First 1
Assert-True ($null -ne $configSupFn) "Get-ConfigSupersedence: found in CreateApp.ps1"
if ($configSupFn) {
    . ([scriptblock]::Create($configSupFn.Extent.Text))
    Set-Variable -Name Config -Value $cfgSome   # read by the dot-sourced function
    $sent = @(Get-ConfigSupersedence)
    Assert-Equal 1 $sent.Count "Get-ConfigSupersedence: one entry in, one relationship out"
    Assert-Equal '#microsoft.graph.mobileAppSupersedence' $sent[0].'@odata.type' "Get-ConfigSupersedence: shaped as a supersedence relationship"
    Set-Variable -Name Config -Value $cfgNone
    Assert-Equal 0 @(Get-ConfigSupersedence).Count "Get-ConfigSupersedence: none recorded sends none"
    Remove-Variable Config
}

# -----------------------------------------------------------------
# Checks: one findings list (CheckFindings.ps1)
# -----------------------------------------------------------------
$chkApps = @(
    [pscustomobject]@{ appId = 'id-7zip'; appName = '7-Zip'; wingetId = '7zip.7zip'; requiredFor = @('SG-All'); availableFor = @(); uninstallFor = @(); excludeFor = @('SG-Gone')
        metadata = [pscustomobject]@{ description = '7-Zip'; publisher = 'Igor'; dependencies = @('Runtime') } }
    [pscustomobject]@{ appId = 'id-old'; appName = 'Old Name'; wingetId = ''; requiredFor = @(); availableFor = @(); uninstallFor = @(); excludeFor = @(); metadata = $null }
    [pscustomobject]@{ appId = 'id-deleted'; appName = 'Deleted App'; wingetId = ''; requiredFor = @(); availableFor = @(); uninstallFor = @(); excludeFor = @(); metadata = $null }
    [pscustomobject]@{ appId = ''; appName = 'Firefox'; wingetId = 'Mozilla.Firefox'; requiredFor = @(); availableFor = @(); uninstallFor = @(); excludeFor = @(); metadata = $null }
    [pscustomobject]@{ appId = ''; appName = 'Chrome'; wingetId = ''; requiredFor = @(); availableFor = @(); uninstallFor = @(); excludeFor = @(); metadata = $null }
    [pscustomobject]@{ appId = ''; appName = 'Not Deployed'; wingetId = ''; requiredFor = @(); availableFor = @(); uninstallFor = @(); excludeFor = @(); metadata = $null }
)
$chkIntune = @(
    [pscustomobject]@{ id = 'id-7zip'; displayName = '7-Zip' }
    [pscustomobject]@{ id = 'id-old'; displayName = 'New Name' }
    [pscustomobject]@{ id = 'id-ff'; displayName = 'Firefox' }
    [pscustomobject]@{ id = 'id-chrome1'; displayName = 'Google Chrome' }
    [pscustomobject]@{ id = 'id-only'; displayName = 'Intune Only App' }
)
$link = @(Get-IntuneLinkFindings -Apps $chkApps -IntuneApps $chkIntune)
$byProblem = @{}; foreach ($f in $link) { $byProblem["$($f.Problem)|$($f.App)"] = $f }
Assert-True ($byProblem.ContainsKey('In Intune, not in the catalog|Intune Only App')) "Get-IntuneLinkFindings: an Intune-only app is reported"
Assert-Equal 'AddToCatalog' $byProblem['In Intune, not in the catalog|Intune Only App'].Actions[0] "Get-IntuneLinkFindings: ...with Add to catalog"
Assert-True ($byProblem.ContainsKey('Renamed in Intune|Old Name')) "Get-IntuneLinkFindings: a rename in Intune is reported by the catalog name"
Assert-Equal 'New Name' $byProblem['Renamed in Intune|Old Name'].Data.IntuneName "Get-IntuneLinkFindings: ...and knows Intune's name"
Assert-True ($byProblem.ContainsKey('App ID not in Intune any more|Deleted App')) "Get-IntuneLinkFindings: a stale App ID is reported"
$cfApps = @([pscustomobject]@{ appName = 'Half Up'; appId = 'A1'; releases = @([pscustomobject]@{ state = 'pilot'; version = '2.0'; appId = 'A2' }) }, [pscustomobject]@{ appName = 'Fine'; appId = 'B1'; releases = @() }, [pscustomobject]@{ appName = 'Busy'; appId = 'C1'; releases = @() }, [pscustomobject]@{ appName = 'Store'; appId = 'D1'; releases = @() }, [pscustomobject]@{ appName = 'Unread'; appId = 'E1'; releases = @() })
$cfIntune = @(@{ id = 'a1'; type = '#microsoft.graph.win32LobApp'; publishingState = 'published'; committedContentVersion = '' }, @{ id = 'A2'; type = '#microsoft.graph.win32LobApp'; publishingState = 'notPublished'; committedContentVersion = $null },
    @{ id = 'B1'; type = '#microsoft.graph.win32LobApp'; publishingState = 'published'; committedContentVersion = '3' }, @{ id = 'C1'; type = '#microsoft.graph.win32LobApp'; publishingState = 'processing'; committedContentVersion = $null },
    @{ id = 'D1'; type = '#microsoft.graph.winGetApp'; publishingState = 'notPublished'; committedContentVersion = $null }, @{ id = 'E1'; type = '#microsoft.graph.win32LobApp'; publishingState = 'published'; committedContentVersion = $null })
$cf = @(Get-IntuneContentFindings -Apps $cfApps -IntuneApps $cfIntune)
$cfText = ($cf | ForEach-Object { "$($_.App)=$($_.Problem)" }) -join '; '
Assert-True ($cf.Count -eq 3 -and $cfText -like '*Half Up=Package not complete in Intune*' -and $cfText -like '*Half Up 2.0 (pilot)=Package not complete in Intune*' -and $cfText -like '*Busy=Package still being processed*' -and ($cf | Where-Object { $_.App -eq 'Half Up' }).Actions[0] -eq 'ReplacePackage' -and ($cf | Where-Object { $_.App -like '*pilot*' }).Data.Release) "Get-IntuneContentFindings (2.38.106): no committed package or not published is reported (the app and its pilot), processing said as such; a published one, a Store app and an unread state aren't" $cfText
Assert-Equal 'ClearAppId' $byProblem['App ID not in Intune any more|Deleted App'].Actions[0] "Get-IntuneLinkFindings: ...with Clear App ID"
Assert-True ($byProblem.ContainsKey('In Intune, App ID not set|Firefox')) "Get-IntuneLinkFindings: an exact name match without App ID is reported"
Assert-Equal 'id-ff' $byProblem['In Intune, App ID not set|Firefox'].Data.MatchedId "Get-IntuneLinkFindings: ...with the matched App ID to set"
Assert-True ($byProblem.ContainsKey('Possibly in Intune, App ID not set|Chrome')) "Get-IntuneLinkFindings: a partial name match is offered as possible"
Assert-Equal 0 @($link | Where-Object { $_.App -eq 'Not Deployed' }).Count "Get-IntuneLinkFindings: an app with no App ID and no match is just not deployed - no row"
Assert-Equal 0 @($link | Where-Object { $_.App -eq 'Firefox' -and $_.Problem -like 'In Intune, not*' }).Count "Get-IntuneLinkFindings: a name-matched Intune app isn't also reported as not in the catalog"
$scopedLink = @(Get-IntuneLinkFindings -Apps @($chkApps[1]) -IntuneApps $chkIntune -Scoped)
Assert-Equal 0 @($scopedLink | Where-Object { $_.Problem -like 'In Intune, not*' }).Count "Get-IntuneLinkFindings: a scoped run leaves the tenant's other apps alone"
Assert-Equal 1 @($scopedLink | Where-Object { $_.Problem -eq 'Renamed in Intune' }).Count "Get-IntuneLinkFindings: ...but still checks the scoped app"

# 2.38.33: a release name left over in Intune is put back by sending settings, not taken into the catalog
$pilotLink = @(Get-IntuneLinkFindings -Apps @([pscustomobject]@{ appName = 'Pilot App'; appId = 'id-pa' }) -IntuneApps @([pscustomobject]@{ id = 'id-pa'; displayName = 'Pilot App 2.0 (pilot)' }) -Scoped)
Assert-Equal 'Still has its release name in Intune' ([string]$pilotLink[0].Problem) "Get-IntuneLinkFindings: a '<name> <version> (pilot)' name is a leftover release name"
Assert-Equal 'PushMetadata' ([string]@($pilotLink[0].Actions)[0]) "Get-IntuneLinkFindings: ...fixed by sending the catalog's settings"
# 2.38.33: "Possibly in Intune" leaves the app's own releases and superseded/pilot copies alone
$relApp = [pscustomobject]@{ appName = 'Rel Tool'; appId = ''; releases = @([pscustomobject]@{ appId = 'id-rt-old'; state = 'previous' }) }
$relPoss = @(Get-IntuneLinkFindings -Apps @($relApp) -IntuneApps @([pscustomobject]@{ id = 'id-rt-old'; displayName = 'Rel Tool Suite' }, [pscustomobject]@{ id = 'id-rt-x'; displayName = 'Rel Tool 1.0 (superseded)' }) -Scoped)
Assert-Equal 0 @($relPoss | Where-Object { $_.Problem -like 'Possibly*' }).Count "Get-IntuneLinkFindings: a release's own app or a superseded copy isn't 'possibly in Intune'"

# 2.38.33: the whole assignment preview as findings
$chgApp = [pscustomobject]@{ appName = 'Chg'; appId = 'id-chg' }
$chg = Get-AssignmentChangeFindings -CatalogApp $chgApp -ToAdd @('[required] SG-A (filter: Laptops)', '[required] EXCLUDE SG-X') -ToRemove @('[required] SG-A', '[available] SG-Other')
$chgBy = @{}; foreach ($f in @($chg.Findings)) { $chgBy[[string]$f.Problem] = $f }
$chgF = $chgBy['Assignment filter differs; Exclusion missing in Intune']
Assert-True ($null -ne $chgF) "Get-AssignmentChangeFindings: a filter on one side only and a missing exclusion are one row for the app" (($chgBy.Keys) -join ' / ')
Assert-True ([string]$chgF.Intune -like '`[required`] SG-A*') "Get-AssignmentChangeFindings: ...showing Intune's side"
Assert-True ([string]$chg.Text -like 'Assignment filter differs; Exclusion missing in Intune; 1 unknown*') "Get-AssignmentChangeFindings: ...and the last-audit text says all of it" ([string]$chg.Text)
$chgP = Get-AssignmentChangeFindings -CatalogApp $chgApp -ToAdd @('[required] SG (filter: Corp (laptops))') -ToRemove @('[required] SG')
Assert-Equal 0 @($chgP.Unknown).Count "Get-AssignmentChangeFindings: a filter name with brackets still pairs"
Assert-Equal 'OK' ([string](Get-AssignmentChangeFindings -CatalogApp $chgApp -ToAdd @() -ToRemove @()).Text) "Get-AssignmentChangeFindings: nothing different is OK"
Assert-Equal 1 @($chg.Unknown).Count "Get-AssignmentChangeFindings: ...and only the unpaired one is unknown"
Assert-Equal '[available] SG-Other' ([string]@($chg.Unknown)[0]) "Get-AssignmentChangeFindings: ...the other group"
Assert-Equal 0 @((Get-AssignmentChangeFindings -CatalogApp $chgApp -ToAdd @('[required] SG-New') -ToRemove @()).Findings).Count "Get-AssignmentChangeFindings: a missing inclusion is left to the Groups check"

# 2.38.34: what a promotion leaves in Intune isn't a difference, nor stored by Pull
$ownApp = [pscustomobject]@{ appName = 'Own'; appId = 'id-new'; releases = @([pscustomobject]@{ appId = 'ID-OLD'; state = 'previous' }) }
$ownMeta = [pscustomobject]@{ description = 'd'; supersedes = @([pscustomobject]@{ appId = 'id-old'; name = 'Own 1.0'; type = 'update' }, [pscustomobject]@{ appId = 'id-x'; name = 'Other'; type = 'replace' }); dependencies = @('Runtime 2.0 (superseded)', 'Unknown 1.0 (superseded)') }
$ownOut = Get-MetadataWithoutOwnReleases -Metadata $ownMeta -App $ownApp -CatalogNames @('Runtime', 'Own')
Assert-Equal 'id-x' ((@($ownOut.supersedes) | ForEach-Object { $_.appId }) -join ',') "Get-MetadataWithoutOwnReleases: the update path to its own earlier release goes (any case), another stays"
Assert-Equal 'Runtime,Unknown 1.0 (superseded)' (@($ownOut.dependencies) -join ',') "Get-MetadataWithoutOwnReleases: a dependency on a catalog app's old release is named as the app"
Assert-Equal 2 @($ownMeta.supersedes).Count "Get-MetadataWithoutOwnReleases: ...on a copy"
$noRel = Get-MetadataWithoutOwnReleases -Metadata ([pscustomobject]@{ description = 'i'; dependencies = @(); supersedes = $null }) -App $ownApp -LocalMetadata ([pscustomobject]@{ dependencies = @('VC'); supersedes = @([pscustomobject]@{ appId = 'a' }) }) -NoRelations
Assert-Equal 'VC' (@($noRel.dependencies) -join ',') "Get-MetadataWithoutOwnReleases: Intune's relationships unread - the catalog's dependencies are kept"
Assert-Equal 1 @($noRel.supersedes).Count "Get-MetadataWithoutOwnReleases: ...and its supersedence"
Assert-Equal 'i' ([string]$noRel.description) "Get-MetadataWithoutOwnReleases: ...the rest is Intune's"

# Per-app detail from a SyncMetadata result
$chkResultSame = [pscustomobject]@{ Success = $true; OdataType = '#microsoft.graph.win32LobApp'; GroupFetchOk = $true
    Metadata = [pscustomobject]@{ description = '7-Zip'; publisher = 'Igor'; dependencies = @('Runtime') }
    RequiredGroupNames = @('SG-All'); AvailableGroupNames = @(); UninstallGroupNames = @() }
Assert-Equal 0 @(Get-AppDetailFindings -CatalogApp $chkApps[0] -Result $chkResultSame).Count "Get-AppDetailFindings: an app that matches Intune has no rows"
$chkResultDiff = [pscustomobject]@{ Success = $true; OdataType = '#microsoft.graph.win32LobApp'; GroupFetchOk = $true
    Metadata = [pscustomobject]@{ description = '7-Zip'; publisher = 'Someone Else'; dependencies = @() }
    RequiredGroupNames = @('SG-Other'); AvailableGroupNames = @(); UninstallGroupNames = @() }
$detail = @(Get-AppDetailFindings -CatalogApp $chkApps[0] -Result $chkResultDiff)
Assert-Equal 'Metadata,Groups,Dependencies' (($detail | ForEach-Object { $_.Area }) -join ',') "Get-AppDetailFindings: one row per area that differs"
Assert-True ($detail[0].Catalog -like '*Publisher: Igor*' -and $detail[0].Intune -like '*Publisher: Someone Else*') "Get-AppDetailFindings: shows both sides of a metadata difference"
Assert-Equal 'Pull,PushMetadata' ($detail[0].Actions -join ',') "Get-AppDetailFindings: metadata can be pulled or pushed"
Assert-Equal 'Pull,PushGroups' ($detail[1].Actions -join ',') "Get-AppDetailFindings: groups can be pulled or pushed"
$texts = Get-AuditSummaryTexts -CatalogApp $chkApps[0] -Result $chkResultDiff
Assert-Equal '1 field differs: Publisher' $texts.Metadata "Get-AuditSummaryTexts: the Last Audit wording is unchanged"
Assert-Equal 'Catalog has: Runtime | Intune has: (none)' $texts.Dependencies "Get-AuditSummaryTexts: ...for dependencies too"
$failedDetail = @(Get-AppDetailFindings -CatalogApp $chkApps[0] -Result ([pscustomobject]@{ Success = $false; Error = 'Forbidden' }))
Assert-True ($failedDetail.Count -eq 1 -and $failedDetail[0].Failed) "Get-AppDetailFindings: a failed read is a row, marked failed"
$noGroups = $chkResultSame.PSObject.Copy(); $noGroups.GroupFetchOk = $false
Assert-True (@(Get-AppDetailFindings -CatalogApp $chkApps[0] -Result $noGroups | Where-Object { $_.Area -eq 'Groups' -and $_.Failed }).Count -eq 1) "Get-AppDetailFindings: unreadable groups are a failed Groups row, not a difference"

# Unknown assignments
Assert-Equal 0 @(Get-UnknownAssignmentFindings -CatalogApp $chkApps[0] -ToRemove @()).Count "Get-UnknownAssignmentFindings: none is no row"
$unknown = @(Get-UnknownAssignmentFindings -CatalogApp $chkApps[0] -ToRemove @('SG-Stray'))
Assert-Equal '1 unknown: SG-Stray' $unknown[0].Problem "Get-UnknownAssignmentFindings: same wording as Last Audit"
Assert-Equal 'PushGroups' $unknown[0].Actions[0] "Get-UnknownAssignmentFindings: pushing the catalog's groups is the fix"

# Catalog dependencies
$depApps = @(
    [pscustomobject]@{ appName = 'A'; appId = ''; metadata = [pscustomobject]@{ dependencies = @('B') } }
    [pscustomobject]@{ appName = 'B'; appId = ''; metadata = [pscustomobject]@{ dependencies = @('A') } }
    [pscustomobject]@{ appName = 'C'; appId = ''; metadata = [pscustomobject]@{ dependencies = @('Nowhere') } }
    [pscustomobject]@{ appName = 'D'; appId = ''; metadata = [pscustomobject]@{ dependencies = @('C') } }
)
$depFindings = @(Get-DependencyFindings -Apps $depApps)
Assert-Equal 'A,B' ((@($depFindings | Where-Object { $_.Problem -eq 'Circular dependency' } | ForEach-Object { $_.App })) -join ',') "Get-DependencyFindings: both apps in a circle are reported"
Assert-Equal 'C' ((@($depFindings | Where-Object { $_.Problem -like '*isn*t in the catalog' } | ForEach-Object { $_.App })) -join ',') "Get-DependencyFindings: a dependency on a missing app is reported"
Assert-Equal 0 @($depFindings | Where-Object { $_.App -eq 'D' }).Count "Get-DependencyFindings: a good dependency is fine"
Assert-Equal 1 @(Get-DependencyFindings -Apps $depApps -OnlyNames @('C')).Count "Get-DependencyFindings: a scoped run reports only its apps"

# Entra groups
$dir = @([pscustomobject]@{ type = 'Group'; displayName = 'SG-All' }, [pscustomobject]@{ type = 'User'; displayName = 'SG-Gone' })
$entra = @(Get-EntraGroupFindings -Apps $chkApps -Directory $dir)
Assert-Equal 0 @(Get-EntraGroupFindings -Apps @([pscustomobject]@{ appName = 'X'; requiredFor = @('[All devices]'); availableFor = @('[All users]'); uninstallFor = @(); excludeFor = @() }) -Directory @()).Count `
    "Get-EntraGroupFindings: All users / All devices are Intune's own targets, never missing from Entra ID"
Assert-Equal 1 $entra.Count "Get-EntraGroupFindings: only the group that doesn't exist (a user of that name doesn't count)"
Assert-Equal 'SG-Gone' $entra[0].Data.Group "Get-EntraGroupFindings: exclusions are checked too"
Assert-Equal '7-Zip' $entra[0].App "Get-EntraGroupFindings: names the app that uses it"
$entraActions = @($entra[0].Actions)
Assert-True ($entraActions -contains 'CreateGroup' -and $entraActions -contains 'OpenGroup') "Get-EntraGroupFindings: offers to create the group and to open it"

# Winget
$winget = @(Get-WingetFindings -Apps $chkApps -Results @(
    [pscustomobject]@{ AppName = '7-Zip'; WingetId = '7zip.7zip'; Ok = $true; Result = 'Found' }
    [pscustomobject]@{ AppName = 'Firefox'; WingetId = 'Mozilla.Firefox'; Ok = $false; Result = "NOT FOUND - winget doesn't know this ID any more" }
    [pscustomobject]@{ AppName = 'Chrome'; WingetId = 'Google.Chrome'; Ok = $false; Result = "winget didn't answer within 30 seconds" }
))
Assert-Equal 2 $winget.Count "Get-WingetFindings: found IDs are fine, the rest are rows"
Assert-Equal 'FindWingetId' $winget[0].Actions[0] "Get-WingetFindings: a gone ID offers finding its new one"
Assert-True ($winget[1].Failed) "Get-WingetFindings: an unanswered check is failed, not a gone package"

# Add to catalog: an entry from an Intune-only app's read
$fetchedForAdd = [pscustomobject]@{ InstallCommandLine = 'powershell -File Winget-Install.ps1 -AppIDs "Vendor.Tool"'; OdataType = '#microsoft.graph.win32LobApp'
    DisplayVersion = '2.0'; GroupFetchOk = $true; RequiredGroupNames = @('SG-A'); AvailableGroupNames = @(); UninstallGroupNames = @(); Description = 'Tool' }
$added = ConvertTo-CatalogEntryFromFetch -Id 'id-tool' -Name 'Tool' -Ok $true -Data $fetchedForAdd
Assert-Equal 'Vendor.Tool' $added.wingetId "ConvertTo-CatalogEntryFromFetch: the Winget ID comes from the install command"
Assert-Equal 'SG-A' (@($added.requiredFor) -join ',') "ConvertTo-CatalogEntryFromFetch: groups come across"
Assert-Equal 'Tool' $added.metadata.description "ConvertTo-CatalogEntryFromFetch: so does the metadata"
$fetchedNoGroups = $fetchedForAdd.PSObject.Copy(); $fetchedNoGroups.GroupFetchOk = $false
$addedNoGroups = ConvertTo-CatalogEntryFromFetch -Id 'id-tool' -Name 'Tool' -Ok $true -Data $fetchedNoGroups
Assert-True (-not $addedNoGroups.GroupsKnown -and @($addedNoGroups.requiredFor).Count -eq 0) "ConvertTo-CatalogEntryFromFetch: unreadable groups are empty and flagged unknown"
$addedFailed = ConvertTo-CatalogEntryFromFetch -Id 'id-x' -Name 'X' -Ok $false -Data $null
Assert-True ($addedFailed.appId -eq 'id-x' -and $null -eq $addedFailed.metadata) "ConvertTo-CatalogEntryFromFetch: a failed read still gives name and App ID"

# Cached (last audit) findings
$cache = @{ '7-Zip' = [pscustomobject]@{ Timestamp = (Get-Date).AddHours(-2); Metadata = '1 field(s) differ: Publisher'; Groups = 'OK'; Dependencies = $null; Unknown = 'Failed: x'
    Checked = [pscustomobject]@{ Metadata = (Get-Date).AddHours(-1).ToString('o'); Groups = $null; Dependencies = $null; Unknown = $null } } }
$cached = @(Get-CachedAuditFindings -Apps $chkApps -LastAuditResults $cache)
Assert-Equal 2 $cached.Count "Get-CachedAuditFindings: OK and never-checked areas are no rows"
Assert-True ($cached[0].Cached -and $cached[0].CheckedAt) "Get-CachedAuditFindings: marked as the last audit's, with its time"
Assert-True ($cached[1].Failed -and $cached[1].Area -eq 'Unknown assignments') "Get-CachedAuditFindings: a failed check stays failed"

# =================================================================
# Graph module conflicts (GraphModuleConflict.ps1)
# =================================================================
$deConflict = 'Ausnahme beim Aufrufen von "EndInvoke" mit 1 Argument(en): "Die Methode "RefreshCacheAsync" im Typ "Microsoft.Graph.PowerShell.Authentication.Core.TokenCache.InMemoryTokenCacheOptions" der Assembly "Microsoft.Graph.Authentication.Core, Version=2.41.2.0" hat keine Implementierung."'
$enConflict = "Method 'RefreshCacheAsync' in type 'Microsoft.Graph.PowerShell.Authentication.Core.TokenCache.InMemoryTokenCacheOptions' from assembly 'Microsoft.Graph.Authentication.Core, Version=2.41.2.0' does not have an implementation."
Assert-True (Test-GraphAssemblyConflictText $deConflict) "Test-GraphAssemblyConflictText: the German .NET Framework message"
Assert-True (Test-GraphAssemblyConflictText $enConflict) "Test-GraphAssemblyConflictText: the English one"
Assert-True (Test-GraphAssemblyConflictText "Could not load file or assembly 'Azure.Core, Version=1.44.1.0'") "Test-GraphAssemblyConflictText: a missing Azure.Core version"
Assert-True (-not (Test-GraphAssemblyConflictText "ClientCertificateCredential authentication failed: .")) "Test-GraphAssemblyConflictText: a certificate failure isn't one"
Assert-True (-not (Test-GraphAssemblyConflictText "Could not load file or assembly 'Contoso.Widgets'")) "Test-GraphAssemblyConflictText: an unrelated assembly isn't one"
Assert-True (-not (Test-GraphAssemblyConflictText "")) "Test-GraphAssemblyConflictText: empty"
Assert-True ((ConvertTo-FriendlyGraphError $deConflict) -like "PowerShell module conflict*-NoProfile*") "ConvertTo-FriendlyGraphError: a module conflict says to restart without the profile"
Assert-True ((ConvertTo-FriendlyGraphError "ClientCertificateCredential authentication failed: .") -like "*uploaded to the app registration*") "ConvertTo-FriendlyGraphError: an empty certificate failure points at Entra"
Assert-True ((ConvertTo-FriendlyGraphError "Certificate with thumbprint '09DD' was not found in certificate store or has expired.") -like "*isn't on this machine*") "ConvertTo-FriendlyGraphError: a missing certificate says so"
# Intune answers a missing permission with 401, "Forbidden" in the body - from a live run
$intune401 = ConvertTo-FriendlyGraphError 'GET https://graph.microsoft.com/beta/deviceAppManagement/mobileApps?$top=999 HTTP/1.1 401 Unauthorized {"error":{"code":"UnknownError","message":"{\"ErrorCode\":\"Forbidden\"}"}}'
Assert-True ($intune401 -like "*DeviceManagementApps.ReadWrite.All*" -and $intune401 -like "*Test connection again*") "ConvertTo-FriendlyGraphError: an Intune 401 names the permission and the stale sign-in" $intune401

Assert-Equal 'Az.Accounts 2.12.1' (Get-ModuleNameFromAssemblyPath 'C:\Program Files\WindowsPowerShell\Modules\Az.Accounts\2.12.1\PreloadAssemblies\Azure.Core.dll') "Get-ModuleNameFromAssemblyPath: module and version"
Assert-Equal 'ExchangeOnlineManagement' (Get-ModuleNameFromAssemblyPath 'C:\Users\x\Documents\WindowsPowerShell\Modules\ExchangeOnlineManagement\netFramework\Azure.Core.dll') "Get-ModuleNameFromAssemblyPath: module without a version folder"
Assert-Equal '' (Get-ModuleNameFromAssemblyPath 'C:\Windows\Microsoft.NET\assembly\GAC_MSIL\Azure.Core.dll') "Get-ModuleNameFromAssemblyPath: not a module"

$graphBase = 'C:\Program Files\WindowsPowerShell\Modules\Microsoft.Graph.Authentication\2.41.2'
$shipped = @{ 'Azure.Core' = '1.44.1.0'; 'Azure.Identity' = '1.13.1.0'; 'Microsoft.Identity.Client' = '4.66.1.0' }
$loadedAsm = @(
    [pscustomobject]@{ Name = 'Azure.Core'; Version = '1.38.0.0'; Location = 'C:\Program Files\WindowsPowerShell\Modules\Az.Accounts\2.12.1\lib\Azure.Core.dll' }
    [pscustomobject]@{ Name = 'Azure.Core'; Version = '1.38.0.0'; Location = 'C:\Program Files\WindowsPowerShell\Modules\Az.Accounts\2.12.1\lib\Azure.Core.dll' }
    [pscustomobject]@{ Name = 'Azure.Identity'; Version = '1.13.1.0'; Location = 'C:\elsewhere\Azure.Identity.dll' }
    [pscustomobject]@{ Name = 'Microsoft.Identity.Client'; Version = '4.50.0.0'; Location = "$graphBase\Dependencies\Microsoft.Identity.Client.dll" }
    [pscustomobject]@{ Name = 'System.Xml'; Version = '4.0.0.0'; Location = 'C:\Windows\System.Xml.dll' }
)
$found = @(Get-GraphAssemblyConflicts -ModuleAssemblies $shipped -ModuleBase $graphBase -LoadedAssemblies $loadedAsm)
Assert-Equal 1 $found.Count "Get-GraphAssemblyConflicts: one collision - same version and the module's own copy don't count, duplicates are one row"
Assert-True ($found[0].Name -eq 'Azure.Core' -and $found[0].Loaded -eq '1.38.0.0' -and $found[0].Expected -eq '1.44.1.0' -and $found[0].Owner -eq 'Az.Accounts 2.12.1') "Get-GraphAssemblyConflicts: names what's loaded, what Graph needs and who brought it"
Assert-True (-not $found[0].SameModule) "Get-GraphAssemblyConflicts: Az isn't another Graph version"
$olderGraph = @([pscustomobject]@{ Name = 'Azure.Core'; Version = '1.35.0.0'; Location = 'C:\Program Files\WindowsPowerShell\Modules\Microsoft.Graph.Authentication\2.10.0\Dependencies\Azure.Core.dll' })
Assert-True (@(Get-GraphAssemblyConflicts -ModuleAssemblies $shipped -ModuleBase $graphBase -LoadedAssemblies $olderGraph)[0].SameModule) "Get-GraphAssemblyConflicts: an older Graph version is flagged as such"
Assert-Equal 0 @(Get-GraphAssemblyConflicts -ModuleAssemblies @{} -ModuleBase $graphBase -LoadedAssemblies $loadedAsm).Count "Get-GraphAssemblyConflicts: nothing known about the module, nothing claimed"
$twoCopies = @{ 'Azure.Core' = @('1.44.1.0', '1.45.0.0'); 'System.Memory' = '4.0.1.2' }
$runtimeLoaded = @(
    [pscustomobject]@{ Name = 'Azure.Core'; Version = '1.45.0.0'; Location = 'C:\x\Azure.Core.dll' }
    [pscustomobject]@{ Name = 'System.Memory'; Version = '8.0.0.0'; Location = 'C:\Program Files\PowerShell\7\System.Memory.dll' }
)
Assert-Equal 0 @(Get-GraphAssemblyConflicts -ModuleAssemblies $twoCopies -ModuleBase $graphBase -LoadedAssemblies $runtimeLoaded).Count "Get-GraphAssemblyConflicts: either shipped copy's version is fine, and PowerShell's own System.* never counts"

Assert-True (Test-SessionStartedWithoutProfile -Arguments @('powershell.exe', '-NoProfile', '-File', 'x.ps1')) "Test-SessionStartedWithoutProfile: -NoProfile"
Assert-True (Test-SessionStartedWithoutProfile -Arguments @('pwsh', '-nop')) "Test-SessionStartedWithoutProfile: -nop"
Assert-True (-not (Test-SessionStartedWithoutProfile -Arguments @('powershell.exe', '-NoLogo', '-File', 'x.ps1'))) "Test-SessionStartedWithoutProfile: -NoLogo isn't it"

$conflictText = Format-GraphAssemblyConflictText -Conflicts $found -LoadedModules @('Az.Accounts 2.12.1') -ErrorText $enConflict -NoProfile $false -GraphVersion '2.41.2'
Assert-True ($conflictText -like '*Azure.Core 1.38.0.0 (Graph needs 1.44.1.0) from Az.Accounts 2.12.1*') "Format-GraphAssemblyConflictText: lists the collision"
Assert-True ($conflictText -like '*-NoProfile*' -and $conflictText -like '*RefreshCacheAsync*') "Format-GraphAssemblyConflictText: the restart command and the original error"
Assert-True (-not ($conflictText -like '*Uninstall-Module*')) "Format-GraphAssemblyConflictText: no uninstall advice when it isn't another Graph version"
$sameText = Format-GraphAssemblyConflictText -Conflicts @(Get-GraphAssemblyConflicts -ModuleAssemblies $shipped -ModuleBase $graphBase -LoadedAssemblies $olderGraph) -NoProfile $true
Assert-True ($sameText -like '*Uninstall-Module*' -and $sameText -like '*already started without a PowerShell profile*') "Format-GraphAssemblyConflictText: two Graph versions - uninstall advice, and no false promise from a restart"

# =================================================================
# Hardening: values that end up in code, addresses or file names
# =================================================================
$rq = [string][char]0x2019
Assert-Equal "a''b" (ConvertTo-PsSingleQuotedContent "a'b") "ConvertTo-PsSingleQuotedContent: a plain quote is doubled"
Assert-Equal "a$rq${rq}b" (ConvertTo-PsSingleQuotedContent "a${rq}b") "ConvertTo-PsSingleQuotedContent: so is a typographic one, which PowerShell also ends a string on"
Assert-Equal 'ab' (ConvertTo-PsSingleQuotedContent "a`"`r`nb") "ConvertTo-PsSingleQuotedContent: double quotes and line breaks are removed"
Assert-Equal '7zip.7zip' (ConvertTo-PsSingleQuotedContent '7zip.7zip') "ConvertTo-PsSingleQuotedContent: a normal Winget ID is untouched"
$evilId = 'Foo.Bar$(Start-Process calc)'
$evilDetection = (Get-CreateAppTemplates -WingetId $evilId -Uncommon $false -Method 'WAU').Detection
Assert-True ($evilDetection.Contains("`$AppToDetect = 'Foo.Bar`$(Start-Process calc)'")) "Get-CreateAppTemplates: the Winget ID is a single-quoted literal in the detection script, so `$(...) in it never runs" $evilDetection
$quoteCmd = (Get-WingetCommandLines -WingetId "Foo'Bar`"x" -Method 'Winget' -InstallContext 'System').Install
Assert-True ($quoteCmd.Contains("--id 'Foo''Barx'")) "Get-WingetCommandLines: a quote in the ID can't close the string, a double quote can't close the command line" $quoteCmd

Assert-Equal 'CON_' (Get-SafeFileNameForApp -Name 'CON') "Get-SafeFileNameForApp: a reserved device name gets a suffix"
Assert-Equal 'Lpt1_' (Get-SafeFileNameForApp -Name 'Lpt1') "Get-SafeFileNameForApp: in any letter case"
Assert-Equal 'Console' (Get-SafeFileNameForApp -Name 'Console') "Get-SafeFileNameForApp: a name that only starts like one is fine"
Assert-Equal 'ab' (Get-SafeFileNameForApp -Name "a`tb".Replace("`t", [string][char]1)) "Get-SafeFileNameForApp: control characters are removed"

$guidId = 'c0ffee00-1111-4222-8333-444455556666'
Assert-Equal $guidId (ConvertTo-AppRecord -Raw ([pscustomobject]@{ appName = 'A'; appId = $guidId })).appId "ConvertTo-AppRecord: a GUID App ID is kept"
Assert-Equal $guidId (ConvertTo-AppRecord -Raw ([pscustomobject]@{ appName = 'A'; appId = "{$guidId}" })).appId "ConvertTo-AppRecord: braces around it are dropped"
Assert-Equal '' (ConvertTo-AppRecord -Raw ([pscustomobject]@{ appName = 'A'; appId = "../../../v1.0/groups/$guidId" })).appId "ConvertTo-AppRecord: an App ID that's really a path is not kept"

# =================================================================
# Setup checklist after Test connection (GraphToken.ps1)
# =================================================================
$future = (Get-Date).AddYears(1)
$fullReport = Get-GraphRoleReport -Roles @('DeviceManagementApps.ReadWrite.All', 'Group.ReadWrite.All', 'Directory.Read.All', 'DeviceManagementScripts.ReadWrite.All', 'DeviceManagementManagedDevices.Read.All', 'DeviceManagementConfiguration.Read.All')
$doneText = (Format-SetupChecklist -State @{ ModuleOk = $true; FieldsOk = $true; CertFound = $true; CertHasKey = $true; CertNotAfter = $future; SignInOk = $true; Report = $fullReport; Saved = $true }) -join "`n"
Assert-True ($doneText -like '*Setup complete - every step is done*' -and $doneText -notlike '*FAILED*' -and $doneText -notlike '*Next:*') "Format-SetupChecklist: everything done says so" $doneText

# Today's case: reissued certificate, not uploaded yet, not saved
$notUploaded = (Format-SetupChecklist -State @{ ModuleOk = $true; FieldsOk = $true; CertFound = $true; CertHasKey = $true; CertNotAfter = $future; SignInOk = $false; SignInError = 'ClientCertificateCredential authentication failed: .'; Saved = $false }) -join "`n"
Assert-True ($notUploaded -match '(?s)\[FAILED\] Entra ID accepts the certificate.*Next: Upload this certificate') "Format-SetupChecklist: a refused certificate points at the upload" $notUploaded
Assert-True ($notUploaded -like '*`[--`] Required API permissions*') "Format-SetupChecklist: permissions can't be known yet" $notUploaded
Assert-Equal 1 ([regex]::Matches($notUploaded, 'Next:').Count) "Format-SetupChecklist: one next step, for the first thing that's not done" $notUploaded

$noRoles = (Format-SetupChecklist -State @{ ModuleOk = $true; FieldsOk = $true; CertFound = $true; CertHasKey = $true; CertNotAfter = $future; SignInOk = $true; Report = (Get-GraphRoleReport -Roles @()); Saved = $true }) -join "`n"
Assert-True ($noRoles -match '(?s)\[FAILED\] Required API permissions.*Next: Use Add required permissions\.\.\. in Settings.*Application, not Delegated') "Format-SetupChecklist: signed in without permissions says what's next" $noRoles

$unsaved = (Format-SetupChecklist -State @{ ModuleOk = $true; FieldsOk = $true; CertFound = $true; CertHasKey = $true; CertNotAfter = $future; SignInOk = $true; Report = $fullReport; Saved = $false }) -join "`n"
Assert-True ($unsaved -match '(?s)\[FAILED\] Settings saved.*Next: Click Save') "Format-SetupChecklist: a working but unsaved connection says to save" $unsaved

$noKey = (Format-SetupChecklist -State @{ ModuleOk = $true; FieldsOk = $true; CertFound = $true; CertHasKey = $false; SignInOk = $null; Saved = $true }) -join "`n"
Assert-True ($noKey -like '*no private key*' -and $noKey -like '*`[--`] Entra ID accepts*') "Format-SetupChecklist: a certificate without its key stops there" $noKey
$expired = (Format-SetupChecklist -State @{ ModuleOk = $true; FieldsOk = $true; CertFound = $true; CertHasKey = $true; CertNotAfter = (Get-Date).AddDays(-1); Saved = $true }) -join "`n"
Assert-True ($expired -like '*has expired*') "Format-SetupChecklist: an expired certificate says so" $expired
$wrongClient = (Format-SetupChecklist -State @{ ModuleOk = $true; FieldsOk = $true; CertFound = $true; CertHasKey = $true; CertNotAfter = $future; SignInOk = $false; SignInError = 'AADSTS700016: Application with identifier x was not found in the directory'; Saved = $true }) -join "`n"
Assert-True ($wrongClient -like '*Check Tenant ID and Client ID*') "Format-SetupChecklist: an unknown Client ID isn't blamed on the certificate" $wrongClient

# =================================================================
# Step runner (code\Runner\Invoke-AppStep.ps1) - run for real, in a child
# PowerShell, the way the app starts every background step
# =================================================================
$runnerPath = [System.IO.Path]::Combine("$repoRoot", "code", "Runner", "Invoke-AppStep.ps1")
$hostExe = (Get-Process -Id $PID).Path
$runnerDir = Join-Path ([System.IO.Path]::GetTempPath()) ("runner-test-" + [guid]::NewGuid().ToString("N"))
[void](New-Item -ItemType Directory -Path $runnerDir -Force)
try {
    $writeSpec = {
        param([hashtable]$Data)
        $path = Join-Path $runnerDir ([guid]::NewGuid().ToString("N") + ".json")
        [System.IO.File]::WriteAllText($path, ($Data | ConvertTo-Json -Depth 4))
        return $path
    }
    # A step script with a parameter, output and its own exit code
    $stepPath = Join-Path $runnerDir "step's.ps1"
    Set-Content -LiteralPath $stepPath -Value 'param([string]$ConfigPath) "got $ConfigPath"; Write-Warning "careful"; exit 3'
    $helperPath = Join-Path $runnerDir "helper.ps1"
    Set-Content -LiteralPath $helperPath -Value 'function Write-GraphReadSummary { "[GRAPH] summary" }'
    $logPath = Join-Path $runnerDir "step.log"
    $spec = & $writeSpec @{ Script = $stepPath; Parameters = @{ ConfigPath = 'C:\with space\x.json' }; GraphHelper = $helperPath; LogFile = $logPath }
    & $hostExe -NoLogo -NoProfile -ExecutionPolicy Bypass -File $runnerPath -Spec $spec | Out-Null
    $stepExit = $LASTEXITCODE
    $stepLog = Get-Content -LiteralPath $logPath -Raw
    Assert-Equal 3 $stepExit "Invoke-AppStep: the step's own exit code is the process's"
    Assert-True ($stepLog -like '*got C:\with space\x.json*') "Invoke-AppStep: parameters reach the step as values" $stepLog
    Assert-True ($stepLog -like '*careful*') "Invoke-AppStep: warnings land in the log too" $stepLog
    Assert-True ($stepLog -like '*`[GRAPH`] summary*') "Invoke-AppStep: the Graph helper's summary runs after the step" $stepLog
    Assert-True (-not (Test-Path -LiteralPath $spec)) "Invoke-AppStep: the spec file is deleted once read"

    # The injection this replaced: a typographic quote in an app name closed
    # the quoted value and ran what followed. As a value, it's just text.
    $rq = [string][char]0x2019
    $evilName = "x$rq;exit 7;$rq"
    $echoPath = Join-Path $runnerDir "echo.ps1"
    Set-Content -LiteralPath $echoPath -Value 'param([string]$SingleFolderName, [switch]$Force) "name=$SingleFolderName force=$Force"; exit 0'
    $evilLog = Join-Path $runnerDir "evil.log"
    $evilSpec = & $writeSpec @{ Script = $echoPath; Parameters = @{ SingleFolderName = $evilName; Force = $true }; LogFile = $evilLog }
    & $hostExe -NoLogo -NoProfile -ExecutionPolicy Bypass -File $runnerPath -Spec $evilSpec | Out-Null
    Assert-Equal 0 $LASTEXITCODE "Invoke-AppStep: a typographic quote in a parameter doesn't break out and run code"
    Assert-True ((Get-Content -LiteralPath $evilLog -Raw -Encoding UTF8).Contains("name=$evilName force=True")) "Invoke-AppStep: the value arrives unchanged and a switch is set" (Get-Content -LiteralPath $evilLog -Raw)

    $cmdSpec = & $writeSpec @{ Command = "'first'; 'RESULT=ok 1.2'" }
    $cmdOut = @(& $hostExe -NoLogo -NoProfile -ExecutionPolicy Bypass -File $runnerPath -Spec $cmdSpec)
    Assert-Equal 'RESULT=ok 1.2' ([string]$cmdOut[-1]) "Invoke-AppStep: a command without a log file answers on stdout"

    $exitSpec = & $writeSpec @{ Command = "'[OK] done'; exit 0"; LogFile = (Join-Path $runnerDir "cmd.log") }
    & $hostExe -NoLogo -NoProfile -ExecutionPolicy Bypass -File $runnerPath -Spec $exitSpec | Out-Null
    Assert-Equal 0 $LASTEXITCODE "Invoke-AppStep: a command's exit code comes through"
    Assert-True ((Get-Content -LiteralPath (Join-Path $runnerDir "cmd.log") -Raw) -like '*`[OK`] done*') "Invoke-AppStep: a command's output goes to its log file"

    $emptySpec = & $writeSpec @{ LogFile = (Join-Path $runnerDir "empty.log") }
    & $hostExe -NoLogo -NoProfile -ExecutionPolicy Bypass -File $runnerPath -Spec $emptySpec | Out-Null
    Assert-Equal 1 $LASTEXITCODE "Invoke-AppStep: a spec with nothing to run fails"
}
finally {
    Remove-Item -LiteralPath $runnerDir -Recurse -Force -ErrorAction SilentlyContinue
}
# And nothing in the app starts PowerShell the old way any more.
$encodedLaunches = @(Get-ChildItem -Path (Join-Path $repoRoot "code\Private"), (Join-Path $repoRoot "code\Web") -Recurse -Filter *.ps1 |
    Select-String -Pattern '-EncodedCommand\s*"?\s*\+|-EncodedCommand \$' | ForEach-Object { "$($_.Filename):$($_.LineNumber)" })
Assert-Equal 0 $encodedLaunches.Count "No -EncodedCommand launches left in the app" ($encodedLaunches -join ', ')

# A path held in a variable goes to file commands as -LiteralPath: with -Path
# (or none), [ and ] in a folder or app name are wildcards and the file is
# silently not found.
$wildcardPaths = @(Get-ChildItem -Path (Join-Path $repoRoot "code") -Recurse -Filter *.ps1 | Where-Object { $_.FullName -notmatch '[\\/]tests[\\/]' } |
    Select-String -Pattern '\b(Test-Path|Get-Item|Remove-Item|Get-Content|Set-Content|Add-Content|Get-ChildItem|Copy-Item|Move-Item)\s+(-Path\s+)?\$\w' |
    ForEach-Object { "$($_.Filename):$($_.LineNumber)" })
Assert-Equal 0 $wildcardPaths.Count "File commands take variable paths as -LiteralPath" ($wildcardPaths -join ', ')


# =================================================================
# winget output (Winget.ps1)
# =================================================================
$wingetTable = @"
   - \ |
Name                          Id                          Version      Match            Source
------------------------------------------------------------------------------------------------
Notepad++                     Notepad++.Notepad++         8.6.9        Tag: notepad     winget
Visual Studio Code            Microsoft.VisualStudioCode  1.95.3       Moniker: vscode  winget
Some App With A Very Long Nam Vendor.LongName             2.0                           winget
"@
$wingetRows = @(ConvertFrom-WingetSearchOutput $wingetTable)
Assert-Equal 3 $wingetRows.Count "winget search: one row per package, header, rule and spinner skipped"
Assert-Equal "Microsoft.VisualStudioCode" $wingetRows[1].Id "winget search: the ID column, found by the header's position"
Assert-Equal "Visual Studio Code" $wingetRows[1].Name "winget search: names with spaces stay whole"
Assert-Equal "1.95.3" $wingetRows[1].Version "winget search: version stops where Match begins"
Assert-Equal "winget" $wingetRows[2].Source "winget search: a row without a Match value still has its source"
Assert-Equal 0 @(ConvertFrom-WingetSearchOutput "No package found matching input criteria.").Count "winget search: no table, no rows"
$found = Get-WingetShowVerdict -ExitCode 0 -StdOut "Found Notepad++ [Notepad++.Notepad++]`nVersion: 8.6.9`nPublisher: Notepad++ Team`n" -StdErr ""
Assert-True ($found.Ok -and $found.Result -eq "Found (Notepad++ Team)") "winget show: a known ID, with its publisher"
Assert-Equal "8.6.9" $found.Version "winget show: the version winget offers"
Assert-Equal 1 (Compare-AppVersionText '24.9' '24.10') "Compare-AppVersionText: 24.10 is newer than 24.9 (numbers, not text)"
Assert-Equal 0 (Compare-AppVersionText '8.6' '8.6.0') "Compare-AppVersionText: 8.6 and 8.6.0 are the same"
Assert-Equal -1 (Compare-AppVersionText '131.0.2' '131.0.1') "Compare-AppVersionText: an older winget version"
Assert-Equal 1 (Compare-AppVersionText '' '1.0') "Compare-AppVersionText: no catalog version - winget's counts as newer"
Assert-True ($null -eq (Compare-AppVersionText '1.0' '')) "Compare-AppVersionText: no winget version - unknown"
Assert-Equal 1 (Compare-AppVersionText '1.0-beta' '1.0') "Compare-AppVersionText: the release is newer than its pre-release"
Assert-Equal 0 (Compare-AppVersionText 'v1.2' '1.2') "Compare-AppVersionText: a leading v is ignored"
Assert-Equal 1 (Compare-AppVersionText '1.99999999999999999999999999999' '1.100000000000000000000000000000') "Compare-AppVersionText: very long numbers don't overflow"
Assert-Equal 1 (Compare-AppVersionText '1.0-beta' '1.0-rc') "Compare-AppVersionText: text parts compared as text"
$gone = Get-WingetShowVerdict -ExitCode -1978335212 -StdOut "No package found matching input criteria." -StdErr ""
Assert-True ((-not $gone.Ok) -and $gone.Result -like "NOT FOUND*") "winget show: an unknown ID reads NOT FOUND (what Get-WingetFindings looks for)"
# winget in another Windows display language (German): the same rows and details.
$deTable = "Name                 ID                     Version   Quelle`n----------------------------------------------------------`nNotepad++            Notepad++.Notepad++    8.6.9     winget`nVisual Studio Code   Microsoft.VisualStudioCode 1.95.3 winget"
$deRows = @(ConvertFrom-WingetSearchOutput $deTable)
Assert-True ($deRows.Count -ge 1 -and $deRows[0].Id -eq 'Notepad++.Notepad++' -and $deRows[0].Version -eq '8.6.9' -and $deRows[0].Source -eq 'winget') "winget search in German: columns found from the line over the rule"
$deShow = "Gefunden Notepad++ [Notepad++.Notepad++]`r`nVersion: 8.6.9`r`nHerausgeber: Notepad++ Team`r`nBeschreibung: Ein Editor`r`nStartseite: https://notepad-plus-plus.org/`r`nMarkierungen:`r`n  editor`r`n  text`r`n"
$dd = ConvertFrom-WingetShowOutput $deShow
Assert-True ($dd.Id -eq 'Notepad++.Notepad++' -and $dd.Name -eq 'Notepad++' -and $dd.Publisher -eq 'Notepad++ Team' -and $dd.Description -eq 'Ein Editor' -and $dd.Homepage -like 'https://notepad*' -and (@($dd.Tags) -join ',') -eq 'editor,text') "winget show in German: name, ID, publisher, description, homepage and tags"
$deFound = Get-WingetShowVerdict -ExitCode 0 -StdOut $deShow -StdErr ""
Assert-True ($deFound.Ok -and $deFound.Result -eq 'Found (Notepad++ Team)' -and $deFound.Version -eq '8.6.9') "winget show in German: a known ID is found, with publisher and version"
$deGone = Get-WingetShowVerdict -ExitCode -1978335212 -StdOut "Es wurde kein Paket gefunden, das den Eingabekriterien entspricht." -StdErr ""
Assert-True ((-not $deGone.Ok) -and $deGone.Result -like 'NOT FOUND*') "winget show in German: not found by its exit code"
Assert-Equal '2.0,1.0' ((ConvertFrom-WingetVersionsOutput "Gefunden X [A.B]`nVersion`n-------`n2.0`n1.0") -join ',') "winget versions: the header can be in any language"
# A progress spinner left in front of a line (carriage returns): only what follows its last one counts.
$spun = "  - `r  \ `rName                 Id                  Version  Source`n------------------------------------------------------------`nNotepad++            Notepad++.Notepad++ 8.6.9    winget"
Assert-Equal 'Notepad++.Notepad++' (@(ConvertFrom-WingetSearchOutput $spun)[0].Id) "winget search: a spinner in front of the header doesn't shift the columns"
Assert-Equal '7zip.7zip' (ConvertFrom-WingetShowOutput "  - `r  | `rFound 7-Zip [7zip.7zip]`nVersion: 24.08").Id "winget show: a spinner in front of the Found line"
Assert-True ((ConvertTo-WingetOptionText '--Override /S').Options -ceq "--override '/S'") "ConvertTo-WingetOptionText: an option in capitals is taken (as WAU commands sometimes write it)"
$odd = Get-WingetShowVerdict -ExitCode 5 -StdOut "  - \`nSource agreement required" -StdErr ""
Assert-True ((-not $odd.Ok) -and $odd.Result -like "Could not check (exit code 5): Source agreement required") "winget show: anything else says it couldn't check, with winget's first real line"



# =================================================================
# Command and detection blocks (2.26)
# =================================================================
$bw = Get-WingetCommandLines -WingetId 'Vendor.App' -Method 'Managed' -InstallContext 'System' -Version '5.1' -Options "--override '/S'"
$ib = Get-InstallBlocks -WingetId 'Vendor.App' -Install $bw.Install -Uninstall $bw.Uninstall -InstallContext 'System'
Assert-True ($ib.Form -eq 'winget' -and -not $ib.Own -and @($ib.Blocks | Where-Object { $_.kind -eq 'lock' }).Count -ge 3) "Get-InstallBlocks: a managed winget command - locked PowerShell, winget and install blocks"
$optBlock = @($ib.Blocks | Where-Object { $_.id -eq 'options' })[0]
Assert-True (@($optBlock.value).Count -eq 1 -and $optBlock.value[0].name -eq '--override' -and $optBlock.value[0].value -eq '/S') "Get-InstallBlocks: the extra winget options as name = value"
Assert-True (@($ib.Blocks | Where-Object { $_.id -eq 'version' })[0].text -like '5.1*') "Get-InstallBlocks: the pinned version shown (linked to Install with)"
$wb = New-InstallFromBlocks -Form 'winget' -Values @{ options = @(@{ name = '--override'; value = '/S /D=C:\X' }, @{ name = '--architecture'; value = 'x64' }) } -WingetId 'Vendor.App' -Install $bw.Install -Uninstall $bw.Uninstall
Assert-True ($wb.Ok -and $wb.Install -like "*--version '5.1'*" -and (Get-WingetCommandOptions $wb.Install) -ceq "--override '/S /D=C:\X' --architecture 'x64'") "New-InstallFromBlocks: winget options written, the pin kept"
Assert-True (-not (New-InstallFromBlocks -Form 'winget' -Values @{ options = @(@{ name = '--location'; value = 'C:\x' }) } -WingetId 'Vendor.App' -Install $bw.Install -Uninstall $bw.Uninstall).Ok) "New-InstallFromBlocks: an option winget's command may not take is refused"
$own = Get-InstallBlocks -WingetId 'Vendor.App' -Install ($bw.Install + ' --force') -Uninstall $bw.Uninstall
Assert-True ($own.Own -and $own.Form -eq 'own' -and @($own.Blocks).Count -eq 0) "Get-InstallBlocks: a command changed by hand is an own command, kept as it is"
$hi = '%SystemRoot%\sysnative\WindowsPowerShell\v1.0\powershell.exe -ExecutionPolicy Bypass -NoProfile -File install.ps1'
$hu = '%SystemRoot%\sysnative\WindowsPowerShell\v1.0\powershell.exe -ExecutionPolicy Bypass -NoProfile -File uninstall.ps1'
$hb = Get-InstallBlocks -WingetId '' -Install $hi -Uninstall $hu
Assert-True ($hb.Form -eq 'script' -and -not $hb.Own -and (@($hb.Blocks | Where-Object { $_.id -eq 'script' })[0].value -ceq 'install.ps1') -and (@($hb.Blocks | Where-Object { $_.id -eq 'uscript' })[0].value -ceq 'uninstall.ps1') -and (@($hb.Blocks | Where-Object { $_.id -eq 'ps' })[0].text -ceq '%SystemRoot%\sysnative\WindowsPowerShell\v1.0\powershell.exe -ExecutionPolicy Bypass -NoProfile -File')) "Get-InstallBlocks: a script app's own commands (switches in another order, no .\) - blocks with both scripts to open"
$hc = New-InstallFromBlocks -Form 'script' -Values @{} -WingetId '' -Install $hi -Uninstall $hu
Assert-True ($hc.Ok -and $hc.Install -ceq $hi -and $hc.Uninstall -ceq $hu) "New-InstallFromBlocks: own script commands stay exactly as they are"
$hq = Get-ScriptCommandFile 'powershell.exe -NoProfile -WindowStyle Hidden -File ".\Set Up.ps1" -Mode Silent'
Assert-True ($hq.File -ceq 'Set Up.ps1' -and $hq.Args -ceq ' -Mode Silent' -and $hq.Runner -ceq 'powershell.exe -NoProfile -WindowStyle Hidden -File') "Get-ScriptCommandFile: a quoted name with a space, its arguments kept apart"
Assert-True ($null -eq (Get-ScriptCommandFile 'powershell.exe -File ..\other\x.ps1') -and $null -eq (Get-ScriptCommandFile 'powershell.exe -File C:\Temp\x.ps1') -and $null -eq (Get-ScriptCommandFile 'cmd /c install.cmd') -and $null -eq (Get-ScriptCommandFile 'powershell.exe -Command "& .\x.ps1"')) "Get-ScriptCommandFile: a script outside the package folder, another shell or -Command is not a package script"
Assert-True ((Get-InstallBlocks -WingetId '' -Install 'cmd /c install.cmd' -Uninstall 'cmd /c uninstall.cmd').Own) "Get-InstallBlocks: anything else stays an own command"

$msi = New-MsiCommandLines -File 'Setup x64.msi' -Properties @(@{ name = 'allusers'; value = '1' }, @{ name = 'INSTALLDIR'; value = 'C:\Program Files\X' }, @{ name = 'TRANSFORMS'; value = 'Company.mst' }) -ProductCode '{12345678-1234-1234-1234-123456789abc}'
Assert-True ($msi.Ok -and $msi.Install -ceq 'msiexec /i "Setup x64.msi" /qn /norestart ALLUSERS=1 INSTALLDIR="C:\Program Files\X" TRANSFORMS=Company.mst' -and $msi.Uninstall -ceq 'msiexec /x {12345678-1234-1234-1234-123456789ABC} /qn /norestart') "New-MsiCommandLines: silent, properties upper case, a value with spaces in quotes"
$mb = Get-InstallBlocks -Install $msi.Install -Uninstall $msi.Uninstall
Assert-True ($mb.Form -eq 'msi' -and @(@($mb.Blocks | Where-Object { $_.id -eq 'props' })[0].value).Count -eq 3 -and @($mb.Blocks | Where-Object { $_.id -eq 'file' })[0].value -eq 'Setup x64.msi') "Get-InstallBlocks: an MSI command read back into file, properties and product code"
$proposed = Get-InstallerProposal @{ Kind = 'msi'; FileName = 'App.msi'; ProductName = 'App'; ProductVersion = '1.0'; ProductCode = '{12345678-1234-1234-1234-123456789ABC}' }
Assert-Equal 'msi' (Get-InstallBlocks -Install $proposed.InstallCommand -Uninstall $proposed.UninstallCommand).Form "Get-InstallBlocks: what Add apps proposes for an MSI is the MSI form"
foreach ($bad in @(@{ name = 'X'; value = 'a & calc' }, @{ name = 'X'; value = 'say "hi"' }, @{ name = 'lower case!'; value = '1' }, @{ name = 'REBOOT'; value = 'Force' })) {
    Assert-True (-not (New-MsiCommandLines -File 'a.msi' -Properties @($bad) -ProductCode '{12345678-1234-1234-1234-123456789ABC}').Ok) "New-MsiCommandLines: refused - $($bad.name)=$($bad.value)"
}
Assert-True (-not (New-MsiCommandLines -File '..\x.msi' -ProductCode '{12345678-1234-1234-1234-123456789ABC}').Ok -and -not (New-MsiCommandLines -File 'a.msi' -ProductCode 'nope').Ok) "New-MsiCommandLines: a path or a wrong product code is refused"

$exeP = Get-InstallerProposal @{ Kind = 'exe'; FileName = 'setup.exe'; ProductName = 'Tool'; ProductVersion = '2.0'; ExeKind = 'inno' }
$eb = Get-InstallBlocks -Install $exeP.InstallCommand -Uninstall $exeP.UninstallCommand
Assert-True ($eb.Form -eq 'exe' -and @($eb.Blocks | Where-Object { $_.id -eq 'kind' })[0].value -eq 'inno') "Get-InstallBlocks: an Inno Setup installer is the exe form, its maker recognised"
$ex = New-InstallFromBlocks -Form 'exe' -Values @{ file = 'setup.exe'; kind = 'inno'; extra = '/DIR=C:\Apps\Tool /LOG' } -Install $exeP.InstallCommand -Uninstall $exeP.UninstallCommand
Assert-True ($ex.Ok -and $ex.Install -ceq '"setup.exe" /VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP- /DIR=C:\Apps\Tool /LOG' -and (Get-InstallBlocks -Install $ex.Install -Uninstall $ex.Uninstall).Form -eq 'exe') "New-InstallFromBlocks: extra switches after the maker's, read back the same"
Assert-True (-not (New-ExeCommandLines -File 'setup.exe' -Kind 'nsis' -Extra '/S & calc').Ok -and -not (New-ExeCommandLines -File 'setup.exe' -Kind 'nope').Ok) "New-ExeCommandLines: shell characters or an unknown maker are refused"

$run = Get-PackageScriptRunner
Assert-Equal 'script' (Get-InstallBlocks -Install "$run .\Install.ps1" -Uninstall "$run .\Uninstall.ps1").Form "Get-InstallBlocks: a script app's commands"
$pa = Get-InstallBlocks -Install 'Invoke-AppDeployToolkit.exe -DeploymentType Install -DeployMode Silent' -Uninstall 'Invoke-AppDeployToolkit.exe -DeploymentType Uninstall -DeployMode Silent'
Assert-Equal 'psadt' $pa.Form "Get-InstallBlocks: PSADT 4's commands"
$pm = New-InstallFromBlocks -Form 'psadt' -Values @{ mode = 'Interactive' } -Install 'Invoke-AppDeployToolkit.exe -DeploymentType Install -DeployMode Silent' -Uninstall 'Invoke-AppDeployToolkit.exe -DeploymentType Uninstall -DeployMode Silent'
Assert-True ($pm.Ok -and $pm.Install -ceq 'Invoke-AppDeployToolkit.exe -DeploymentType Install -DeployMode Interactive' -and $pm.Uninstall -ceq 'Invoke-AppDeployToolkit.exe -DeploymentType Uninstall -DeployMode Interactive') "New-InstallFromBlocks: PSADT deploy mode for install and uninstall"
Assert-True (-not (New-InstallFromBlocks -Form 'psadt' -Values @{ mode = 'Silent; calc' } -Install 'Invoke-AppDeployToolkit.exe -DeploymentType Install -DeployMode Silent' -Uninstall 'Invoke-AppDeployToolkit.exe -DeploymentType Uninstall -DeployMode Silent').Ok) "New-InstallFromBlocks: only the known deploy modes"
Assert-True (-not (New-InstallFromBlocks -Form 'msi' -Values @{} -Install 'my own command' -Uninstall '').Ok) "New-InstallFromBlocks: blocks for another form than the commands have are refused"

# Detection
Assert-Equal 'Visual Studio Code' (ConvertFrom-InstalledNamePattern (Get-InstalledNamePattern 'Visual Studio Code')) "ConvertFrom-InstalledNamePattern: the name back from its pattern"
Assert-True ($null -eq (ConvertFrom-InstalledNamePattern '^Code.*$')) "ConvertFrom-InstalledNamePattern: a pattern written by hand isn't one of its names"
$md = [ordered]@{ Type = 'Script'; Script_Content = (Get-ManagedWingetDetection -WingetId 'Vendor.App' -Version '5.1' -NamePattern (Get-InstalledNamePattern 'Vendor App')) }
$db = Get-DetectionBlocks $md
Assert-True ($db.Form -eq 'managed' -and @($db.Blocks | Where-Object { $_.id -eq 'name' })[0].value -eq 'Vendor App') "Get-DetectionBlocks: a managed release's script, the name Windows lists editable"
$nd = New-DetectionFromBlocks -Form 'managed' -Values @{ name = 'Vendor App (x64)' } -Rule $md
Assert-True ($nd.Ok -and $nd.Script -like "*'5.1'*" -and $nd.DetectedName -eq 'Vendor App (x64)' -and (Get-DetectionBlocks ([ordered]@{ Type = 'Script'; Script_Content = $nd.Script })).Form -eq 'managed') "New-DetectionFromBlocks: a new name, the version kept, read back the same"
$crlf = [ordered]@{ Type = 'Script'; Script_Content = ($md.Script_Content -replace "`r?`n", "`r`n") }
Assert-Equal 'managed' (Get-DetectionBlocks $crlf).Form "Get-DetectionBlocks: Windows line ends don't make it an own script"
$id2 = [ordered]@{ Type = 'Script'; Script_Content = (New-InstalledAppDetectionScript -DisplayName 'Tool' -Version '2.0') }
Assert-Equal 'installed' (Get-DetectionBlocks $id2).Form "Get-DetectionBlocks: the installed-app script"
Assert-True (-not (New-DetectionFromBlocks -Form 'installed' -Values @{ name = 'Tool'; version = '2.0; calc' } -Rule $id2).Ok) "New-DetectionFromBlocks: a version that isn't one is refused"
Assert-True ((Get-DetectionBlocks ([ordered]@{ Type = 'Script'; Script_Content = 'if (Test-Path C:\x) { "ok" }' })).Own -and (Get-DetectionBlocks ([ordered]@{ Type = 'Msi'; Msi_ProductCode = '{x}' })).Form -eq 'rule') "Get-DetectionBlocks: an own script, and a rule that has fields of its own"

# Package scripts
$tpl = (Get-ScriptAppTemplates -Name 'Tool' -Version '2.0')[3].install
$locked = @(Get-PackageScriptLockedLines $tpl)
Assert-True ($locked.Count -ge 2) "Get-PackageScriptLockedLines: the version marker and its comment are locked"
$edited = $tpl.Replace('# Your install steps here.', "Write-Output 'step'")
Assert-True ((Test-PackageScriptEdit -Old $tpl -New $edited).Ok) "Test-PackageScriptEdit: an edit outside the locked lines is fine"
$broken = Test-PackageScriptEdit -Old $tpl -New ($edited + "`r`nif (`$x {")
Assert-True ((-not $broken.Ok) -and @($broken.Errors).Count -ge 1 -and $broken.Errors[0].line -ge 1) "Test-PackageScriptEdit: a parse error, with its line"
Assert-True (-not (Test-PackageScriptEdit -Old $tpl -New ($tpl -replace "-Value '2.0'", "-Value '9.9'")).Ok) "Test-PackageScriptEdit: the locked marker can't be changed"
$markerAt = $tpl.IndexOf('# The version marker')
foreach ($trick in @(($tpl.Substring(0, $markerAt) + "<#`r`n" + $tpl.Substring($markerAt) + "`r`n#>"), ($tpl.Substring(0, $markerAt) + "exit 0`r`n" + $tpl.Substring($markerAt)), ($tpl.Substring(0, $markerAt) + "if (`$false) {`r`n" + $tpl.Substring($markerAt) + "`r`n}"), ($edited -replace "`r`n", "`r"))) {
    Assert-True (-not (Test-PackageScriptEdit -Old $tpl -New $trick).Ok) "Test-PackageScriptEdit: the marker can't be switched off around its lines (comment, exit before it, an if, lone CR line ends)"
}
Assert-True ((New-MsiCommandLines -File 'a.msi' -Properties @(@{ name = 'INSTALLDIR'; value = '%ProgramFiles%\App' }) -ProductCode '{12345678-1234-1234-1234-123456789ABC}').Install -like '*INSTALLDIR="%ProgramFiles%\App"') "New-MsiCommandLines: a value with %VAR% is quoted (Intune expands it, maybe with a space)"

# =================================================================
# Diagnostics (Diagnostics.ps1)
# =================================================================
$diagApps = @(
    [pscustomobject]@{ appName = 'Fresh'; wingetId = 'A.B'; appId = ''; metadata = $null; intuneAppType = ''; requiredFor = @(); availableFor = @(); uninstallFor = @(); packagePath = '' }
    [pscustomobject]@{ appName = 'Own Tool'; wingetId = ''; appId = ''; metadata = $null; intuneAppType = ''; requiredFor = @(); availableFor = @(); uninstallFor = @(); packagePath = '' }
    [pscustomobject]@{ appName = 'Live'; wingetId = 'C.D'; appId = 'id-1'; metadata = [pscustomobject]@{}; intuneAppType = ''; requiredFor = @(); availableFor = @(); uninstallFor = @(); packagePath = '' }
    [pscustomobject]@{ appName = 'live '; wingetId = 'E.F'; appId = 'ID-1'; metadata = [pscustomobject]@{}; intuneAppType = 'Win32'; requiredFor = @('SG'); availableFor = @(); uninstallFor = @(); packagePath = 'D:\pkgs\Custom\x.intunewin' }
)
$diagFolders = @(@{ Name = 'Own-Tool'; FullName = 'C:\p\Own-Tool' }, @{ Name = 'Old-App'; FullName = 'C:\p\Old-App' }, @{ Name = 'Custom'; FullName = 'D:\pkgs\Custom' })
$diag = @(Get-CatalogDiagnosticLines -Apps $diagApps -PackageFolders $diagFolders)
Assert-Equal 7 $diag.Count "Diagnostics: one line per catalog check"
Assert-True ($diag[0].Level -eq 'warn' -and @($diag[0].Items).Count -eq 2) "Diagnostics: apps with nothing to deploy are listed"
Assert-True ($diag[1].Level -eq 'warn' -and @($diag[1].Items) -contains 'Own Tool') "Diagnostics: an app with its own package and no settings is named"
Assert-True ($diag[2].Level -eq 'info' -and @($diag[2].Items) -contains 'Live') "Diagnostics: a deployed app never read back is info, not a problem"
Assert-True ($diag[3].Level -eq 'warn' -and @($diag[3].Items) -contains 'Live' -and @($diag[3].Items) -notcontains 'live ') "Diagnostics: a deployed app assigned to nobody"
Assert-True ($diag[4].Level -eq 'failed') "Diagnostics: names that differ only in case and spacing are duplicates"
Assert-True ($diag[5].Level -eq 'failed') "Diagnostics: App IDs that differ only in case are duplicates"
Assert-True ($diag[6].Level -eq 'info' -and (@($diag[6].Items) -join ',') -eq 'Old-App') "Diagnostics: only the package folder no app uses (by name or by its package path) is a leftover"
Assert-Equal 'ok' (@(Get-CatalogDiagnosticLines -Apps @() -PackageFolders @()))[0].Level "Diagnostics: an empty catalog has nothing to warn about"


# =================================================================
# Security: quoting, secrets in logs, folder paths
# =================================================================
Assert-Equal '"abc"' (ConvertTo-WindowsArgument 'abc') "Windows argument: plain text is quoted"
Assert-Equal '"a b"' (ConvertTo-WindowsArgument 'a b') "Windows argument: a space stays inside one argument"
Assert-Equal '"x\\"' (ConvertTo-WindowsArgument 'x\') "Windows argument: a trailing backslash can't escape the closing quote"
Assert-Equal '"say \"hi\""' (ConvertTo-WindowsArgument 'say "hi"') "Windows argument: quotes are escaped, not dropped"
Assert-Equal '"a\\\"b"' (ConvertTo-WindowsArgument 'a\"b') "Windows argument: backslashes before a quote are doubled"
Assert-Equal '"C:\dir\x"' (ConvertTo-WindowsArgument 'C:\dir\x') "Windows argument: backslashes elsewhere stay as they are"
Assert-Equal '""' (ConvertTo-WindowsArgument '') "Windows argument: empty is an empty argument"

$sasLine = 'PUT https://x.blob.core.windows.net/c/f?sv=2024-01-01&se=2026&sig=AbC%2Fdef123%3D&sp=w failed'
$hidden = Protect-LogText $sasLine
Assert-True ($hidden -notmatch 'AbC' -and $hidden -like '*sig=`[hidden`]&sp=w failed*') "Log text: a signed URL's signature is hidden, the rest kept" $hidden
Assert-True ((Protect-LogText 'Authorization: Bearer eyJ0eXAiOiJKV1QiLCJhbGciOi.abc') -notmatch 'eyJ0eXAi') "Log text: a bearer token is hidden"
$jwt = 'token eyJhbGciOiJSUzI1NiJ9.eyJhdWQiOiJodHRwczovL2dyYXBo.c2lnbmF0dXJlLXBhcnQ end'
Assert-Equal 'token [token hidden] end' (Protect-LogText $jwt) "Log text: a JSON Web Token on its own is hidden"
Assert-True ((Protect-LogText 'client_secret=s3cr3t&x=1') -eq 'client_secret=[hidden]&x=1') "Log text: client_secret values are hidden"
Assert-True ((Protect-LogText '{"password": "hunter2"}') -notmatch 'hunter2') "Log text: a password in JSON is hidden"
Assert-Equal '[OK] Deployed 7-Zip (App ID 0f0e)' (Protect-LogText '[OK] Deployed 7-Zip (App ID 0f0e)') "Log text: ordinary lines are untouched"

Assert-Equal '' (Test-AppFolderPath '') "Folder path: empty means the default"
Assert-Equal '' (Test-AppFolderPath 'D:\intune\packages') "Folder path: a drive path is fine"
Assert-Equal '' (Test-AppFolderPath '\\fileserver\share\catalog') "Folder path: a share is fine"
Assert-True ([bool](Test-AppFolderPath 'data\apps')) "Folder path: a relative path is refused"
Assert-True ([bool](Test-AppFolderPath 'C:\a" & calc')) "Folder path: a quote is refused"
Assert-True ([bool](Test-AppFolderPath 'C:\apps\*')) "Folder path: a wildcard is refused"
Assert-True ([bool](Test-AppFolderPath "C:\apps`nX")) "Folder path: a control character is refused"
Assert-True ([bool](Test-AppFolderPath 'C:\apps\..\Windows')) "Folder path: .. is refused"
Assert-True ([bool](Test-AppFolderPath ('C:\' + ('x' * 300)))) "Folder path: a path that is too long is refused"

# Group lookups by name (Checks)
$lookup = @(Get-GroupLookupUris -Names @(1..20 | ForEach-Object { "SG-$_" }))
Assert-Equal 2 $lookup.Count "Group lookup: 20 names in requests of 15"
$firstFilter = [Uri]::UnescapeDataString(($lookup[0] -split '\$filter=')[1].Split('&')[0])
Assert-True ($firstFilter -like "displayName in ('SG-1','SG-2',*'SG-15')") "Group lookup: the names in an OData in-list" $firstFilter
$quoted = [Uri]::UnescapeDataString(@(Get-GroupLookupUris -Names @("O'Brien Team"))[0])
Assert-True ($quoted -like "*('O''Brien Team')*") "Group lookup: a quote in a name is doubled for OData" $quoted
Assert-Equal 0 @(Get-GroupLookupUris -Names @()).Count "Group lookup: no names, no requests"


# -----------------------------------------------------------------
# The built-in packager: a package it builds is read by the upload code
# (CreateApp.ps1's Get-IntuneWinPackageInfo) and decrypts - MAC, digest and
# size as Detection.xml says - back to the source folder.
$iwFn = $createAppAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Get-IntuneWinPackageInfo' }, $true) | Select-Object -First 1
Assert-True ($null -ne $iwFn) "Get-IntuneWinPackageInfo: found in CreateApp.ps1"
if ($iwFn) {
    if (-not $env:TEMP) { $env:TEMP = [System.IO.Path]::GetTempPath() }
    function Write-Step { param($t) }
    . ([scriptblock]::Create($iwFn.Extent.Text))
    $iwSrc = Join-Path ([System.IO.Path]::GetTempPath()) ('iwsrc_' + [guid]::NewGuid().ToString('N'))
    [void](New-Item -ItemType Directory -Path (Join-Path $iwSrc 'Files') -Force)
    Set-Content -LiteralPath (Join-Path $iwSrc 'Install.ps1') -Value 'Write-Output "install"' -Encoding UTF8
    [System.IO.File]::WriteAllBytes((Join-Path (Join-Path $iwSrc 'Files') 'data.bin'), [byte[]](0..255 + 0..255))
    $iwOut = Join-Path ([System.IO.Path]::GetTempPath()) ('iwout_' + [guid]::NewGuid().ToString('N') + '.intunewin')
    try {
        [void](New-IntuneWinPackage -SourceFolder $iwSrc -SetupFile 'Install.ps1' -OutputPath $iwOut)
        $iw = Get-IntuneWinPackageInfo -PackagePath $iwOut
        $fei = $iw.FileEncryptionInfo
        $enc = [System.IO.File]::ReadAllBytes($iw.TempEncryptedPath)
        $hm = New-Object System.Security.Cryptography.HMACSHA256 -ArgumentList (, [System.Convert]::FromBase64String($fei.macKey))
        $macNow = $hm.ComputeHash($enc, 32, $enc.Length - 32)
        $macOk = ([System.Convert]::ToBase64String($macNow) -eq $fei.mac) -and ([System.Convert]::ToBase64String($enc, 0, 32) -eq $fei.mac) -and ([System.Convert]::ToBase64String($enc, 32, 16) -eq $fei.initializationVector)
        $aesT = [System.Security.Cryptography.Aes]::Create(); $aesT.Key = [System.Convert]::FromBase64String($fei.encryptionKey); $aesT.IV = [System.Convert]::FromBase64String($fei.initializationVector)
        $plain = $aesT.CreateDecryptor().TransformFinalBlock($enc, 48, $enc.Length - 48)
        $digestOk = [System.Convert]::ToBase64String(([System.Security.Cryptography.SHA256]::Create()).ComputeHash($plain)) -eq $fei.fileDigest
        Assert-True ($macOk -and $digestOk -and $plain.Length -eq $iw.UnencryptedSize -and $iw.SetupFile -eq 'Install.ps1' -and $fei.profileIdentifier -eq 'ProfileVersion1' -and $fei.fileDigestAlgorithm -eq 'SHA256' -and
            ([System.Convert]::FromBase64String($fei.encryptionKey)).Length -eq 32) "New-IntuneWinPackage: read by the upload code; MAC, IV, digest and size match Detection.xml"
        $innerZip = Join-Path ([System.IO.Path]::GetTempPath()) ('iwin_' + [guid]::NewGuid().ToString('N') + '.zip')
        [System.IO.File]::WriteAllBytes($innerZip, $plain)
        $za = [System.IO.Compression.ZipFile]::OpenRead($innerZip)
        try { $names = @($za.Entries | ForEach-Object { $_.FullName -replace '\\', '/' }) } finally { $za.Dispose() }
        Remove-Item -LiteralPath $innerZip, $iw.TempEncryptedPath -Force -ErrorAction SilentlyContinue
        Assert-True (($names -contains 'Install.ps1') -and ($names -contains 'Files/data.bin')) "New-IntuneWinPackage: the content is the source folder, subfolders included"
        $oz = [System.IO.Compression.ZipFile]::OpenRead($iwOut)
        try { $outer = @($oz.Entries | ForEach-Object { $_.FullName }) } finally { $oz.Dispose() }
        Assert-True (($outer -contains 'IntuneWinPackage/Contents/IntunePackage.intunewin') -and ($outer -contains 'IntuneWinPackage/Metadata/Detection.xml') -and $outer.Count -eq 2) "New-IntuneWinPackage: the layout IntuneWinAppUtil uses"
        $threw = $false; try { [void](New-IntuneWinPackage -SourceFolder $iwSrc -SetupFile 'Missing.exe' -OutputPath $iwOut) } catch { $threw = $true }
        Assert-True $threw "New-IntuneWinPackage: a setup file that isn't in the folder is refused"
    }
    finally { Remove-Item -LiteralPath $iwSrc, $iwOut -Recurse -Force -ErrorAction SilentlyContinue }
}

# MSI line-of-business apps (2.33.0): said so, and treated as needing a package (they move to Win32 when sent).
Assert-Equal (Get-FriendlyIntuneAppType '#microsoft.graph.windowsMobileMSI') 'Windows MSI line-of-business app' "Get-FriendlyIntuneAppType: Intune's MSI type isn't called Win32"
Assert-True ((Test-IntuneLobMsiType '#microsoft.graph.windowsMobileMSI') -and (Test-IntuneLobMsiType 'windowsMobileMSI') -and (Test-IntuneLobMsiType 'Windows MSI line-of-business app') -and
    -not (Test-IntuneLobMsiType 'win32LobApp') -and -not (Test-IntuneLobMsiType 'Windows app (Win32)') -and -not (Test-IntuneLobMsiType '')) "Test-IntuneLobMsiType: the MSI type by its @odata.type or its label, nothing else"
Assert-True ((Test-PackagedIntuneAppType '') -and (Test-PackagedIntuneAppType 'Windows app (Win32)') -and (Test-PackagedIntuneAppType 'Windows MSI line-of-business app') -and
    -not (Test-PackagedIntuneAppType 'Microsoft Store app (new)')) "Test-PackagedIntuneAppType: Win32 and MSI line-of-business apps get a package, Intune's own types don't"
Assert-True (-not (Get-NonPackageAppHint ([pscustomobject]@{ appName = 'SonicWall NetExtender'; wingetId = ''; intuneAppType = 'Windows MSI line-of-business app' }))) "Get-NonPackageAppHint: an MSI line-of-business app needs a package (it moves to Win32)"

# Folders and .zip files for a package (2.34.0): nothing lands outside the folder, the setup file is suggested,
# and a package holds the whole folder (no older .intunewin) - a setup file in a subfolder too.
$okPaths = @('setup.msi', 'sub\setup.exe', 'sub/x/y.cab', 'Files\app.mst')
$badPaths = @('../x', '..\x', '/etc/passwd', 'C:\x', '\\srv\x', 'a/./b', 'a/b.', 'CON', 'con.txt', 'a<b', ' a', 'a//b', '')
Assert-True ((@($okPaths | Where-Object { -not (Test-PackageRelativePath $_) }).Count -eq 0) -and (@($badPaths | Where-Object { Test-PackageRelativePath $_ }).Count -eq 0)) "Test-PackageRelativePath: paths inside the folder pass; '..', roots, drives, UNC, reserved names and odd names don't"
$cand = @(Get-SetupFileCandidates @(@{ path = 'Files\data.cab'; size = 1 }, @{ path = 'sub\setup.exe'; size = 1 }, @{ path = 'readme.txt'; size = 1 }, @{ path = 'App_x64.msi'; size = 1 }, @{ path = 'tool.exe'; size = 1 }))
Assert-True ($cand.Count -eq 3 -and $cand[0].path -eq 'App_x64.msi' -and $cand[1].path -eq 'sub\setup.exe' -and $cand[2].path -eq 'tool.exe') "Get-SetupFileCandidates: installers only; an .msi or setup-named one before a plain .exe, the top of the folder first"
$cand2 = @(Get-SetupFileCandidates @(@{ path = 'vcredist_x64.exe'; size = 1 }, @{ path = 'Setup\setup.exe'; size = 1 }, @{ path = 'Uninstall.exe'; size = 1 }, @{ path = 'unins000.exe'; size = 1 }))
Assert-True ($cand2.Count -eq 2 -and $cand2[0].path -eq 'Setup\setup.exe' -and $cand2[1].path -eq 'vcredist_x64.exe') "Get-SetupFileCandidates: an uninstaller is never offered; Setup\setup.exe before a top-level vcredist (2.38.0)"
$psadt = @(Get-SetupFileCandidates @(@{ path = 'Files\setup.msi'; size = 1 }, @{ path = 'Invoke-AppDeployToolkit.exe'; size = 1 }, @{ path = 'Invoke-AppDeployToolkit.ps1'; size = 1 }))
Assert-Equal $psadt[0].path 'Invoke-AppDeployToolkit.exe' "Get-SetupFileCandidates: a PSADT 4 folder's launcher comes first"
Add-Type -AssemblyName System.IO.Compression; Add-Type -AssemblyName System.IO.Compression.FileSystem
$zt = Join-Path ([System.IO.Path]::GetTempPath()) ('ziptest_' + [guid]::NewGuid().ToString('N'))
[void](New-Item -ItemType Directory -Path $zt -Force)
$mkZip = { param($zipName, $entries) $zp = Join-Path $zt $zipName; $fs = [System.IO.File]::Create($zp); $za = New-Object System.IO.Compression.ZipArchive($fs, [System.IO.Compression.ZipArchiveMode]::Create)
    try { foreach ($k in $entries.Keys) { $e = $za.CreateEntry($k); $w = New-Object System.IO.StreamWriter($e.Open()); $w.Write([string]$entries[$k]); $w.Dispose() } } finally { $za.Dispose(); $fs.Dispose() }; $zp }
try {
    $good = & $mkZip 'good.zip' ([ordered]@{ 'App/setup.exe' = 'MZ'; 'App/Files/cfg.xml' = '<x/>'; '__MACOSX/App/._setup.exe' = 'junk' })
    $r1 = Expand-ZipSafely -ZipPath $good -Destination (Join-Path $zt 'good')
    $gf = @(Get-PackageFolderFiles (Join-Path $zt 'good') | ForEach-Object { $_.path })
    Assert-True ($r1.files -eq 2 -and ($gf -contains 'App\setup.exe') -and ($gf -contains 'App\Files\cfg.xml') -and @($r1.skipped).Count -eq 1) "Expand-ZipSafely: unpacks with its folders, Mac clutter left out" (($gf -join ', ') + ' | ' + ($r1.skipped -join ','))
    $evil = & $mkZip 'evil.zip' ([ordered]@{ 'ok.txt' = 'fine'; '../../escaped.txt' = 'bad' })
    $threw = $false; try { [void](Expand-ZipSafely -ZipPath $evil -Destination (Join-Path $zt 'evil')) } catch { $threw = $_.Exception.Message -like "*isn't allowed*" }
    Assert-True ($threw -and -not (Test-Path -LiteralPath (Join-Path $zt 'escaped.txt')) -and -not (Test-Path -LiteralPath (Join-Path ([System.IO.Path]::GetTempPath()) 'escaped.txt'))) "Expand-ZipSafely: an entry pointing outside the folder is refused, nothing written outside"
    $big = & $mkZip 'big.zip' ([ordered]@{ 'a.bin' = ('x' * 5000) })
    $threw = $false; try { [void](Expand-ZipSafely -ZipPath $big -Destination (Join-Path $zt 'big') -MaxBytes 1000) } catch { $threw = $_.Exception.Message -like '*too large*' }
    Assert-True $threw "Expand-ZipSafely: stops at the size limit as it writes (a zip's stated sizes aren't trusted)"
    $many = & $mkZip 'many.zip' ([ordered]@{ 'a' = '1'; 'b' = '2'; 'c' = '3' })
    $threw = $false; try { [void](Expand-ZipSafely -ZipPath $many -Destination (Join-Path $zt 'many') -MaxFiles 2) } catch { $threw = $_.Exception.Message -like '*more than 2 files*' }
    Assert-True $threw "Expand-ZipSafely: stops at the file count limit"
    # The package step: the whole folder (subfolders, Uninstall.ps1 of an EXE app) without an older .intunewin; a chosen setup in a subfolder.
    $pkgAst = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $PSScriptRoot '..\EmbeddedScripts\Package.ps1'), [ref]$null, [ref]$null)
    foreach ($fnName in 'Copy-PackageSource', 'Get-ChosenSetupFile') { $fn = $pkgAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $fnName }, $true) | Select-Object -First 1; . ([scriptblock]::Create($fn.Extent.Text)) }
    $src = Join-Path $zt 'Contoso'; [void](New-Item -ItemType Directory -Path (Join-Path $src 'sub') -Force)
    foreach ($f in 'setup.exe', 'Uninstall.ps1', 'Contoso.intunewin', 'sub\app.mst') { Set-Content -LiteralPath (Join-Path $src ($f -replace '\\', [System.IO.Path]::DirectorySeparatorChar)) -Value 'x' }
    $copy = Join-Path $zt 'copy'; [void](New-Item -ItemType Directory -Path $copy -Force)
    Copy-PackageSource -From $src -To $copy
    $cf = @(Get-PackageFolderFiles $copy -All | ForEach-Object { $_.path })
    Assert-True (($cf -contains 'setup.exe') -and ($cf -contains 'Uninstall.ps1') -and ($cf -contains 'sub\app.mst') -and -not ($cf -match '\.intunewin$')) "Package: the whole folder goes into the package - subfolders and Uninstall.ps1 - but no older .intunewin" ($cf -join ', ')
    $folderItem = Get-Item -LiteralPath $src
    $ch = Get-ChosenSetupFile -Folder $folderItem -Map @{ Contoso = 'sub\app.mst' }
    Assert-True ($ch -and ($ch.Rel -replace '/', '\') -eq 'sub\app.mst' -and -not (Get-ChosenSetupFile -Folder $folderItem -Map @{ Contoso = '..\Contoso\setup.exe' }) -and -not (Get-ChosenSetupFile -Folder $folderItem -Map @{ Contoso = 'missing.exe' })) "Package: a chosen setup file in a subfolder is used; one outside the folder or missing isn't"
    $sub = Join-Path $zt 'subsetup'; [void](New-Item -ItemType Directory -Path (Join-Path $sub 'Setup') -Force); Set-Content -LiteralPath (Join-Path (Join-Path $sub 'Setup') 'install.cmd') -Value 'echo'
    $subOut = Join-Path $zt 'sub.intunewin'
    [void](New-IntuneWinPackage -SourceFolder $sub -SetupFile 'Setup\install.cmd' -OutputPath $subOut)
    Assert-True (Test-Path -LiteralPath $subOut) "New-IntuneWinPackage: a setup file in a subfolder"
}
finally { Remove-Item -LiteralPath $zt -Recurse -Force -ErrorAction SilentlyContinue }

# =================================================================
# An .exe's version strings, read without Windows (2.35.0)
# =================================================================
$u = [Text.Encoding]::Unicode
function New-VersionStringStruct([string]$Key, [string]$Value) {
    $k = $u.GetBytes($Key + [char]0); $v = $u.GetBytes($Value + [char]0)
    $head = 6 + $k.Length; $pad = (4 - ($head % 4)) % 4
    $len = $head + $pad + $v.Length
    $b = New-Object System.Collections.Generic.List[byte]
    $b.AddRange([BitConverter]::GetBytes([uint16]$len)); $b.AddRange([BitConverter]::GetBytes([uint16]($Value.Length + 1))); $b.AddRange([BitConverter]::GetBytes([uint16]1))
    $b.AddRange($k); for ($i = 0; $i -lt $pad; $i++) { $b.Add(0) }; $b.AddRange($v)
    while ($b.Count % 4) { $b.Add(0) }
    return , $b.ToArray()
}
$blob = New-Object System.Collections.Generic.List[byte]
$blob.AddRange((New-Object byte[] 200))
$blob.AddRange([byte[]](0, 0, 0, 0, 0, 0)); $blob.AddRange($u.GetBytes('VS_VERSION_INFO' + [char]0)); $blob.AddRange((New-Object byte[] 60))
while ($blob.Count % 4) { $blob.Add(0) }
$blob.AddRange((New-VersionStringStruct 'CompanyName' 'Contoso Ltd.'))
$blob.AddRange((New-VersionStringStruct 'ProductName' 'Contoso Widget'))
$blob.AddRange((New-VersionStringStruct 'ProductVersion' '4.2.1'))
$vs = Get-VersionStringsFromBytes -Bytes $blob.ToArray()
Assert-True ($vs.ProductName -eq 'Contoso Widget' -and $vs.CompanyName -eq 'Contoso Ltd.' -and $vs.ProductVersion -eq '4.2.1' -and -not $vs.ContainsKey('FileDescription')) "Version strings: name, company and version from the block; a missing key is left out"
# A key before VS_VERSION_INFO (elsewhere in the file) isn't taken.
$early = New-Object System.Collections.Generic.List[byte]; $early.AddRange((New-VersionStringStruct 'ProductName' 'Wrong')); $early.AddRange((New-Object byte[] 8)); $early.AddRange($u.GetBytes('VS_VERSION_INFO')); $early.AddRange((New-Object byte[] 64))
Assert-True ((Get-VersionStringsFromBytes -Bytes $early.ToArray()).Count -eq 0) "Version strings: only from the version block"
Assert-True ((Get-VersionStringsFromBytes -Bytes ([byte[]](1..200))).Count -eq 0 -and (Get-VersionStringsFromBytes -Bytes @()).Count -eq 0) "Version strings: none in a file without a version block"
# Off Windows the file itself is read, a chunk at a time: a version block across two chunks (at 1 MB) is still found.
if (-not ($IsWindows -or $PSVersionTable.PSEdition -eq 'Desktop')) {
    $vf = Join-Path ([System.IO.Path]::GetTempPath()) ("zz-ver-" + [guid]::NewGuid().ToString('N') + '.exe')
    try {
        $pad = New-Object byte[] (1MB - 20)
        $file = New-Object System.Collections.Generic.List[byte]; $file.AddRange($pad); $file.AddRange($blob.ToArray())
        [System.IO.File]::WriteAllBytes($vf, $file.ToArray())
        $fv = Get-ExeVersionStrings -Path $vf
        Assert-True ($fv.ProductName -eq 'Contoso Widget' -and $fv.ProductVersion -eq '4.2.1') "Version strings from a file: found across the 1 MB read boundary"
    }
    finally { Remove-Item -LiteralPath $vf -Force -ErrorAction SilentlyContinue }
}

# =================================================================
# 2.36.0: before sending - what doesn't fit together in an own package
# =================================================================
$cf = @(Get-CommandPackageFiles '"%SystemRoot%\sysnative\WindowsPowerShell\v1.0\powershell.exe" -ExecutionPolicy Bypass -File Install.ps1')
Assert-True ($cf.Count -eq 1 -and $cf[0] -eq 'Install.ps1') "Command files: the script it runs, not Windows' own PowerShell"
$cf = @(Get-CommandPackageFiles 'msiexec /i "Setup\Contoso App.msi" /qn TRANSFORMS=custom.mst')
Assert-True ($cf -contains 'Setup\Contoso App.msi' -and $cf -contains 'custom.mst' -and $cf -notcontains 'msiexec') "Command files: a quoted MSI in a subfolder and its transform"
Assert-True (@(Get-CommandPackageFiles '"C:\Program Files\Contoso\unins000.exe" /SILENT').Count -eq 0 -and @(Get-CommandPackageFiles 'msiexec /x {11111111-2222-3333-4444-555555555555} /qn').Count -eq 0) "Command files: a path on the device or a product code is not a package file"
$meta = [pscustomobject]@{ installCommand = 'setup.exe /S'; uninstallCommand = 'powershell.exe -File Uninstall.ps1'; appVersion = '4.2.1'
    detectionRule = [pscustomobject]@{ Type = 'Msi'; Msi_ProductCode = '{AAAAAAAA-0000-0000-0000-000000000001}'; Msi_Version = '4.2.1'; Msi_VersionOperator = 'greaterThanOrEqual' } }
$fine = @(Get-PackageConsistencyWarnings -Metadata $meta -Files @('setup.exe', 'Uninstall.ps1') -Installer @{ version = '4.2.1'; productCode = '{aaaaaaaa-0000-0000-0000-000000000001}'; name = 'Contoso' })
Assert-True ($fine.Count -eq 0) "Package check: commands, product code and versions that fit say nothing ($($fine -join ' | '))"
$caseDup = @(Get-PackageConsistencyWarnings -Metadata $meta -Files @('setup.exe', 'Uninstall.ps1', 'uninstall.ps1') -Installer @{ version = '4.2.1'; productCode = '{aaaaaaaa-0000-0000-0000-000000000001}'; name = 'Contoso' })
Assert-True ($caseDup.Count -eq 1 -and $caseDup[0] -clike '*same name in different capitals*' -and $caseDup[0] -clike '*The commands run Uninstall.ps1 - delete uninstall.ps1 (editor > App > Files in its packages folder*') "Package check (2.38.64, said plainly 2.38.74): two files that differ only in capitals - which one the commands run, which to delete and where ($($caseDup -join ' | '))"
$caseSub = @(Get-PackageConsistencyWarnings -Metadata ([pscustomobject]@{ installCommand = 'msiexec /i MyApp.msi /qn'; uninstallCommand = '' }) -Files @('App.msi', 'app.msi', 'MyApp.msi'))
Assert-True ($caseSub.Count -eq 1 -and $caseSub[0] -clike '*Keep the one the commands should run*') "Package check (review 2.38.74): a name inside another (MyApp.msi) isn't taken for the file the commands run ($($caseSub -join ' | '))"
$bad = @(Get-PackageConsistencyWarnings -Metadata $meta -Files @('setup-old.exe') -Installer @{ version = '4.1.0'; productCode = '{BBBBBBBB-0000-0000-0000-000000000002}'; name = '' } -SetupFile 'gone.exe')
Assert-True (@($bad | Where-Object { $_ -match 'install command runs setup\.exe' }).Count -eq 1 -and @($bad | Where-Object { $_ -match 'uninstall command runs Uninstall\.ps1' }).Count -eq 1) "Package check: a command naming a file the package doesn't have"
Assert-True (@($bad | Where-Object { $_ -match 'gone\.exe' }).Count -eq 1 -and @($bad | Where-Object { $_ -match 'product code' }).Count -eq 1) "Package check: the setup file gone; detection on another product code"
Assert-True (@($bad | Where-Object { $_ -match 'version 4\.2\.1, the installer is 4\.1\.0' }).Count -eq 1 -and @($bad | Where-Object { $_ -match 'App version is 4\.2\.1' }).Count -eq 1) "Package check: detection looking for a newer version than the installer; App version not the installer's"
$scriptMeta = [pscustomobject]@{ installCommand = 'setup.exe'; appVersion = ''; detectionRule = [pscustomobject]@{ Type = 'Script'; Script_Content = (New-InstalledAppDetectionScript -DisplayName 'Contoso Widget' -Version '2.0') } }
$byName = @(Get-PackageConsistencyWarnings -Metadata $scriptMeta -Files @('setup.exe') -Installer @{ version = '2.0'; productCode = ''; name = 'Fabrikam Tool' })
Assert-True (@($byName | Where-Object { $_ -match "listed as 'Contoso Widget'.*'Fabrikam Tool'" }).Count -eq 1) "Package check: a rule by name that isn't the installer's name ($($byName -join ' | '))"
Assert-True (@(Get-PackageConsistencyWarnings -Metadata $scriptMeta -Files @('setup.exe') -Installer @{ version = '2.0'; productCode = ''; name = 'Contoso Widget 2.0 (x64)' }).Count -eq 0) "Package check: the name with its version and (x64) after it matches"
Assert-True (@(Get-PackageConsistencyWarnings -Metadata ([pscustomobject]@{ installCommand = 'setup.exe /S'; uninstallCommand = 'Tools\remove.cmd' }) -Files @('Setup\setup.exe', 'Tools\remove.cmd')).Count -eq 0) "Package check: a file found in a subfolder by its name, or by its path"
Assert-True (@(Get-PackageConsistencyWarnings -Metadata $meta -Files @() -Installer $null).Count -eq 0) "Package check: nothing known about the folder or installer, nothing said"


# winget's SHA256 for an installer (what Get new installer checks the download against).
Assert-True ((ConvertFrom-WingetInstallerSha256 "Installer:`n  Installer Type: inno`n  Installer Url: https://x.example/setup.exe`n  Installer SHA256: $('ab' * 32)`n") -eq ('AB' * 32) -and (ConvertFrom-WingetInstallerSha256 "Installer-SHA256: $('0' * 64)") -eq ('0' * 64) -and (ConvertFrom-WingetInstallerSha256 'Version: 1.0') -eq '') "winget SHA256: read from its line, any case and label language; none when it isn't there"

# =================================================================
# 2.37.0: answers as plain values (Windows PowerShell 5.1 writes what hangs on a value)
# =================================================================
$tagged = 'log text' | Add-Member -NotePropertyName PSPath -NotePropertyValue 'C:\x\log.txt' -PassThru
$plain = ConvertTo-PlainJsonValue ([ordered]@{ log = $tagged; list = @($tagged, 2); none = @(); one = @('a'); obj = [pscustomobject]@{ n = $null; t = $true }; at = 3.5 })
Assert-True (-not ($plain.log.PSObject.Properties.Name -contains 'PSPath') -and -not ($plain.list[0].PSObject.Properties.Name -contains 'PSPath')) "Plain values: text loses what PowerShell hung on it (PSPath)"
Assert-True ((ConvertTo-Json -InputObject $plain -Depth 5 -Compress) -eq '{"log":"log text","list":["log text",2],"none":[],"one":["a"],"obj":{"n":null,"t":true},"at":3.5}') "Plain values: the same JSON - empty and one-item lists stay lists ($(ConvertTo-Json -InputObject $plain -Depth 5 -Compress))"
Assert-True ($null -eq (ConvertTo-PlainJsonValue $null) -and (ConvertTo-Json -InputObject (ConvertTo-PlainJsonValue @()) -Compress) -eq '[]') "Plain values: nothing stays nothing, an empty list stays a list"

# =================================================================
# 2.38.0: the starter set of apps
# =================================================================
$starter = @(Get-StarterAppSet)
$sIds = @($starter | ForEach-Object { $_.id })
Assert-True ($starter.Count -ge 20 -and @($sIds | Select-Object -Unique).Count -eq $sIds.Count -and -not @($starter | Where-Object { $_.id -notmatch '^[A-Za-z0-9][A-Za-z0-9._+\-]{0,127}$' -or -not $_.name -or -not $_.category -or -not $_.why }).Count) "Starter set: unique, valid Winget IDs, each with a name, category and why"
Assert-True ($sIds[0] -eq (Get-OfficeStarterId) -and $sIds[1] -eq '9WZDNCRFJ3PZ' -and $starter[0].category -eq 'Microsoft' -and $starter[1].recommended) "Starter set (2.38.21): Microsoft 365 Apps and Company Portal first"
Assert-True (@($starter | Where-Object recommended).Count -eq 26 -and (@('Mozilla.Firefox', 'Google.Chrome', 'VideoLAN.VLC', 'EclipseAdoptium.Temurin.21.JRE', '7zip.7zip') | Where-Object { $sIds -notcontains $_ }).Count -eq 0) "Starter set: the ten recommended ones, Firefox, Chrome, VLC, Java and 7-Zip among them"
# 2.80.30: Quick Assist (its Store app) third, after Company Portal - recommended, in Microsoft.
Assert-True ($sIds[2] -eq '9P7BP5VNWKX5' -and $starter[2].name -eq 'Quick Assist' -and $starter[2].category -eq 'Microsoft' -and $starter[2].recommended -and (Test-StoreProductId $sIds[2])) "Starter set (2.80.30): Quick Assist third, a recommended Microsoft Store app"
# 2.79.6: Remote Desktop Manager comes with the .NET 10 Desktop Runtime it needs (in the set, made its dependency).
$rdm = @($starter | Where-Object { $_.id -eq 'Devolutions.RemoteDesktopManager' })[0]
Assert-True ($rdm -and $rdm.recommended -and $rdm.needs -eq 'Microsoft.DotNet.DesktopRuntime.10' -and $sIds -contains 'Microsoft.DotNet.DesktopRuntime.10') "Starter set (2.79.6): Remote Desktop Manager with its .NET 10 runtime as a dependency"
# 2.38.58: the clean-up apps - Lenovo, HP and preinstalled Office, their scripts in EmbeddedScripts\Cleanup.
$cleanDir = Join-Path (Join-Path (Split-Path -Parent $PSScriptRoot) 'EmbeddedScripts') 'Cleanup'
$cleanSet = @(Get-CleanupAppSet)
Assert-True ($cleanSet.Count -eq 6 -and @($cleanSet | Where-Object { $sIds -contains $_.id }).Count -eq 6 -and -not @($cleanSet | ForEach-Object { $_.files } | Where-Object { -not (Test-Path -LiteralPath (Join-Path $cleanDir $_)) }).Count -and @($starter | Where-Object { $_.category -eq 'Clean-up' }).Count -eq 6) "Clean-up apps (2.38.58, Windows extras 2.38.77, McAfee 2.65.0, Cortex XDR 2.80.81): six in the starter set, their script files there"
# 2.65.0: Google Chrome fetched from Google is the recommended Chrome - winget's stays, not recommended.
$chDl = @($starter | Where-Object { $_.id -eq 'IntuneAppCatalog.Download.Chrome' })[0]; $chWg = @($starter | Where-Object { $_.id -eq 'Google.Chrome' })[0]
$chSig = & { Set-Variable -Name DownloadLoadOnly -Value $true; . (Join-Path (Join-Path (Join-Path (Split-Path -Parent $PSScriptRoot) 'EmbeddedScripts') 'Download') 'Chrome.ps1'); $Target = Get-DownloadTarget; . (Join-Path (Join-Path (Join-Path (Split-Path -Parent $PSScriptRoot) 'EmbeddedScripts') 'Download') 'Common.ps1'); @((Test-DownloadSigner 'CN=Google LLC, O=Google LLC, L=Mountain View, S=California, C=US'), (Test-DownloadSigner 'CN=Evil, O=Evil Corp'), $Target.Url) }
Assert-True ($chDl.recommended -and $chDl.category -eq 'Browsers' -and -not $chWg.recommended -and $chSig[0] -and -not $chSig[1] -and $chSig[2] -like 'https://dl.google.com/*') 'Starter set (2.65.0): Google Chrome from Google is recommended (Browsers), signed by Google LLC only; winget''s Chrome is not' (($chDl | ConvertTo-Json -Compress) + " $($chSig -join ',')")
# 2.38.66: TeamViewer and QuickSupport fetched from TeamViewer - script apps instead of winget's (its manifests broke).
$dlDir = Join-Path (Join-Path (Split-Path -Parent $PSScriptRoot) 'EmbeddedScripts') 'Download'
$dlSet = @(Get-DownloadAppSet)
Assert-True ($dlSet.Count -eq 3 -and @($dlSet | Where-Object { $sIds -contains $_.id }).Count -eq 3 -and -not @($dlSet | ForEach-Object { $_.files } | Where-Object { -not (Test-Path -LiteralPath (Join-Path $dlDir $_)) }).Count -and $sIds -notcontains 'TeamViewer.TeamViewer' -and $sIds -notcontains 'TeamViewer.TeamViewer.QuickSupport' -and $sIds -contains 'TeamViewer.TeamViewer.Host' -and @(Get-ScriptStarterAppSet).Count -eq 13) "Starter set: TeamViewer and QuickSupport as script apps fetched from TeamViewer, their files there; the Host stays a Winget app"
# 2.38.77: Windows extras - Teams for work, the Store and its parts stay; the free Teams and both Outlooks for Windows go.
$winX = & { Set-Variable -Name CleanupLoadOnly -Value $true; Set-Variable -Name DetectOnly -Value $true; . (Join-Path $cleanDir 'Windows.ps1'); . (Join-Path $cleanDir 'Common.ps1')
    @((Test-CleanupLike 'MicrosoftTeams' $Targets.Packages), (Test-CleanupLike 'MSTeams' $Targets.Packages), (Test-CleanupLike 'MSTeams' $Targets.KeepPackages), (Test-CleanupLike 'Microsoft.OutlookForWindows' $Targets.Packages),
        (Test-CleanupLike 'microsoft.windowscommunicationsapps' $Targets.Packages), (Test-CleanupLike 'Microsoft.WindowsStore' $Targets.Packages), (Test-CleanupLike 'Microsoft.XboxGamingOverlay' $Targets.Packages),
        (Test-CleanupLike 'Microsoft.Paint' $Targets.Packages), (Test-CleanupLike 'Microsoft.MSPaint' $Targets.Packages)) }
Assert-True ($winX[0] -and -not $winX[1] -and $winX[2] -and $winX[3] -and $winX[4] -and -not $winX[5] -and $winX[6] -and -not $winX[7] -and $winX[8]) "Windows extras: the free Teams, both Outlooks for Windows, the Game Bar and Paint 3D go; Teams for work, the Store and Paint stay" ($winX -join ',')
# 2.80.11: a folder removed by hand never asks (it waited on "the item has children" for an hour) - what is left is said.
$treeT = Join-Path ([IO.Path]::GetTempPath()) ("ica-tree-" + [guid]::NewGuid().ToString('N').Substring(0, 6))
[void](New-Item -ItemType Directory -Path (Join-Path $treeT 'sub\deeper') -Force); Set-Content -LiteralPath (Join-Path $treeT 'a.dll') -Value 'x'; Set-Content -LiteralPath (Join-Path $treeT 'sub\deeper\b.txt') -Value 'y'
$treeLeft = & { Set-Variable -Name CleanupLoadOnly -Value $true; Set-Variable -Name DetectOnly -Value $true; . (Join-Path $cleanDir 'Lenovo.ps1'); . (Join-Path $cleanDir 'Common.ps1')
    $l = New-Object System.Collections.Generic.List[string]; Remove-CleanupTree $treeT $l; , @($l) }
$commonTxt = Get-Content -LiteralPath (Join-Path $cleanDir 'Common.ps1') -Raw
Assert-True (-not (Test-Path -LiteralPath $treeT) -and @($treeLeft).Count -eq 0 -and $commonTxt -notmatch 'Remove-Item -LiteralPath \$Path -Force -ErrorAction' -and $commonTxt.Contains('Remove-CleanupShellExtensions $folder') -and $commonTxt.Contains('Register-CleanupDeleteAtRestart')) "Remove-CleanupTree (2.80.11): deletes without asking; Explorer extensions unregistered and files in use deleted at the next restart"
# 2.38.77: Windows desktop defaults - one script, by $Action; it parses, and holds what was asked for.
$setDir = Join-Path (Join-Path (Split-Path -Parent $PSScriptRoot) 'EmbeddedScripts') 'Setup'
$setSet = @(Get-SetupAppSet)
$setTxt = (@($setSet[0].files) | ForEach-Object { Get-Content -LiteralPath (Join-Path $setDir $_) -Raw }) -join "`n"
$wpDef = @($setSet | Where-Object { $_.id -eq 'IntuneAppCatalog.Setup.Wallpaper' })[0]
$wpTxt = (@($wpDef.files) | ForEach-Object { Get-Content -LiteralPath (Join-Path $setDir $_) -Raw }) -join "`n"
$setErr = $null; foreach ($act in 'Install', 'Detect', 'Uninstall') { foreach ($tx in $setTxt, $wpTxt) { $pe = $null; [void][System.Management.Automation.Language.Parser]::ParseInput("`$Action = '$act'`n" + $tx, [ref]$null, [ref]$pe); if ($pe.Count) { $setErr = "$act : $($pe[0].Message)" } } }
Assert-True ($setSet.Count -eq 4 -and $setSet[0].kind -eq 'setup' -and $sIds -contains $setSet[0].id -and $sIds -contains $wpDef.id -and -not $setErr -and @($starter | Where-Object { $_.category -eq 'Windows set-up' }).Count -eq 4) "Windows desktop defaults (2.38.77) and desktop wallpaper (2.60.0): in the starter set, their scripts parse for Install, Detect and Uninstall" $setErr
# 2.80.8: ImageGlass as default for HEIC - parses in each part, needs ImageGlass, sets the policy, a sign-in task, takes no other file's place.
$igDef = @($setSet | Where-Object { $_.id -eq 'IntuneAppCatalog.Setup.ImageGlassDefault' })[0]
$igTxt = Get-Content -LiteralPath (Join-Path $setDir 'ImageGlassDefault.ps1') -Raw
$igErr = $null; foreach ($act in 'Install', 'Detect', 'Uninstall') { $pe = $null; [void][System.Management.Automation.Language.Parser]::ParseInput("`$Action = '$act'`n" + $igTxt, [ref]$null, [ref]$pe); if ($pe.Count) { $igErr = "$act`: $($pe[0].Message)" } }
Assert-True ($igDef -and $igDef.needs -eq 'DuongDieuPhap.ImageGlass' -and $sIds -contains $igDef.id -and $sIds -contains 'DuongDieuPhap.ImageGlass' -and -not $igErr -and $igTxt.Contains('--ig-set-default-viewer') -and $igTxt.Contains('DefaultAssociationsConfiguration') -and $igTxt.Contains('ImageGlass.AssocFile.') -and $igTxt -match 'another default associations file is set' -and $igTxt.Contains("New-ScheduledTaskTrigger -AtLogOn")) "ImageGlass as default for HEIC (2.80.8): parses, needs ImageGlass, the policy and a sign-in task; another file isn't overwritten" "$igErr"
# 2.60.0: the wallpaper is its own app - desktop defaults no longer touches the background or the lock screen picture.
$setMain = Get-Content -LiteralPath (Join-Path $setDir 'DesktopDefaults.ps1') -Raw
$wpNeed = @("'^wallpaper", "'0 0 0'", 'LockScreenImagePath', 'WallpaperStyle', 'WindowsWallpaper')
Assert-True (-not @($wpNeed | Where-Object { -not $wpTxt.Contains($_) }).Count -and $setMain -notmatch 'WallpaperStyle|LockScreenImage|Control Panel|Get-SetupWallpaper' -and $wpTxt -notmatch 'TaskbarAl|AppsUseLightTheme') "Windows desktop wallpaper (2.60.0): the picture (or solid black) and the lock screen picture are its own - desktop defaults sets neither"
# 2.51.0: Windows language and region - its choices, the script with each, and what it does in which order.
$lang = @($setSet | Where-Object { $_.id -eq 'IntuneAppCatalog.Setup.Language' })[0]
$presets = @(Get-LanguagePresets)
$lpTxt = Get-Content -LiteralPath (Join-Path $setDir 'Language.ps1') -Raw
$lpErr = $null; foreach ($p in $presets) { foreach ($act in 'Install', 'Detect', 'Uninstall') { $pe = $null; [void][System.Management.Automation.Language.Parser]::ParseInput("`$Action = '$act'`n" + (Get-LanguageScriptHead $p.id) + $lpTxt, [ref]$null, [ref]$pe); if ($pe.Count) { $lpErr = "$($p.id) $act : $($pe[0].Message)" } } }
Assert-True ($lang.id -eq 'IntuneAppCatalog.Setup.Language' -and $lang.options -eq 'language' -and $sIds -contains $lang.id -and @($starter | Where-Object { $_.id -eq $lang.id -and $_.options -eq 'language' }).Count -eq 1 -and -not $lpErr) "Windows language and region (2.51.0): in the starter set with its choice; its script parses with every choice" $lpErr
# 2.80.17: Get-InstalledLanguage hands its list on as one object - each language is read on its own (it was one string
# "de-DE en-US ...": never installed, detection never found it - Intune installed it in a loop - and removed as one name).
$lgAst = [System.Management.Automation.Language.Parser]::ParseInput($lpTxt, [ref]$null, [ref]$null)
$lgFn = $lgAst.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Get-LanguageIds' }, $true)
$lgRes = & {
    function Get-InstalledLanguage { $l = New-Object 'System.Collections.Generic.List[object]'; foreach ($x in @(@('de-DE', 'LpCab, BasicTyping'), @('en-US', 'LpCab'), @('fr-FR', 'Lxp'), @('de-CH', 'BasicTyping'))) { $l.Add([pscustomobject]@{ LanguageId = $x[0]; LanguagePacks = $x[1] }) }; Write-Output $l -NoEnumerate }
    . ([scriptblock]::Create($lgFn.Extent.Text))
    @{ all = @(Get-LanguageIds); pack = @(Get-LanguageIds -WithPack) } }
Assert-True ($lgFn -and ($lgRes.all -join ',') -eq 'de-DE,en-US,fr-FR,de-CH' -and ($lgRes.pack -join ',') -eq 'de-DE,en-US,fr-FR' -and $lpTxt -notmatch 'Get-InstalledLanguage -ErrorAction Stop \|') "Windows language and region (2.80.17): the installed languages each on its own, though Get-InstalledLanguage gives them as one list - with a pack, or any" "$($lgRes.all -join ',') / $($lgRes.pack -join ',')"
# 2.80.17: a value Windows protects (the Widgets button in a used profile) - said once, plainly; another refusal as it is.
$ssAst = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $setDir 'Common.ps1'), [ref]$null, [ref]$null)
$ssFn = $ssAst.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Set-SetupValue' }, $true)
$ssLog = & {
    $said = New-Object System.Collections.Generic.List[string]
    $Script:SetupProtectedSaid = @{}
    function Write-SetupLog([string]$Text) { $said.Add($Text) }
    function Test-Path { $true }
    function New-ItemProperty { param($LiteralPath, $Name) if ($Name -eq 'Other') { throw 'disk full' }; throw (New-Object System.UnauthorizedAccessException 'denied') }
    . ([scriptblock]::Create($ssFn.Extent.Text))
    $r = @((Set-SetupValue 'HKCU:\A' 'TaskbarDa' 0 -Protected 'Widgets protected'), (Set-SetupValue 'HKCU:\B' 'TaskbarDa' 0 -Protected 'Widgets protected'), (Set-SetupValue 'HKCU:\C' 'Other' 0))
    @{ r = $r; said = @($said) } }
Assert-True ($ssFn -and -not @($ssLog.r | Where-Object { $_ }).Count -and $ssLog.said.Count -eq 2 -and $ssLog.said[0] -eq '  Widgets protected' -and $ssLog.said[1] -like '  not set: HKCU:\C\Other (*disk full*') "Set-SetupValue (2.80.17): a protected value is said once and plainly, another refusal with its error" ($ssLog.said -join ' | ')
# 2.80.31: a higher settings version doesn't overwrite what users changed - the profiles already on the PC only the first
# time (or with $OverwriteUsers); the language's sign-in step raised only for a new choice (or with $OverwriteUsers).
$spFn = $ssAst.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Test-SetupProfilesDue' }, $true)
$spRes = & { . ([scriptblock]::Create($spFn.Extent.Text)); @((Test-SetupProfilesDue '' $false), (Test-SetupProfilesDue '1' $false), (Test-SetupProfilesDue '1' $null), (Test-SetupProfilesDue '1' $true)) }
$avFn = $lgAst.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Get-LanguageActiveSetupVersion' }, $true)
$avRes = & { . ([scriptblock]::Create($avFn.Extent.Text))
    @((Get-LanguageActiveSetupVersion '' '' '2|de-CH|de-CH|de-CH|223|0807:00000807' '2' $false),
        (Get-LanguageActiveSetupVersion '2,1,0,0' '2|de-CH|de-CH|de-CH|223|0807:00000807' '2|de-CH|de-CH|de-CH|223|0807:00000807' '2' $false),
        (Get-LanguageActiveSetupVersion '2,1,0,0' '2|de-CH|de-CH|de-CH|223|0807:00000807' '3|de-CH|de-CH|de-CH|223|0807:00000807' '3' $false),
        (Get-LanguageActiveSetupVersion '2,1,0,0' '2|de-CH|de-CH|de-CH|223|0807:00000807' '3|de-CH|de-CH|de-CH|223|0807:00000807' '3' $true),
        (Get-LanguageActiveSetupVersion '2,1,0,0' '2|de-CH|de-CH|de-CH|223|0807:00000807' '2|fr-CH|fr-CH|fr-CH|223|100C:0000100C' '2' $false)) }
$dtTxt = (Get-Content -LiteralPath (Join-Path $setDir 'DesktopDefaults.ps1') -Raw) + (Get-Content -LiteralPath (Join-Path $setDir 'Wallpaper.ps1') -Raw)
Assert-True ($spFn -and ($spRes -join ',') -eq 'True,False,False,True' -and $avFn -and ($avRes -join ' ') -eq '2,1,0,0 2,1,0,0 2,1,0,0 2,2,0,0 2,2,0,0' -and ([regex]::Matches($dtTxt, '(?m)^\$OverwriteUsers = \$false\r?$')).Count -eq 2 -and $lpTxt -match '(?m)^\$OverwriteUsers = \$false\r?$' -and (Get-Content -LiteralPath (Join-Path $setDir 'Common.ps1') -Raw) -match 'if \(\$profilesDue\)') "Set-up apps (2.80.31): a higher settings version leaves existing profiles and users' language settings as they are - only the first time, a new choice, or `$OverwriteUsers" "$($spRes -join ',') / $($avRes -join ' ')"
# 2.80.47: done once it ran in this round - a newer script (a higher settings version) doesn't run it again on a PC it
# set up before; one more round does; set up before rounds existed: round 1; never run: not done.
$sdFn = $ssAst.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Test-SetupDone' }, $true)
$sdRes = & { . ([scriptblock]::Create($sdFn.Extent.Text)); @((Test-SetupDone '' '' 1), (Test-SetupDone '4' '' 1), (Test-SetupDone '4' '1' 1), (Test-SetupDone '4' '1' 2), (Test-SetupDone '5' '2' 2)) }
$reTxt = @('DesktopDefaults', 'Wallpaper', 'Language', 'ImageGlassDefault' | ForEach-Object { Get-Content -LiteralPath (Join-Path $setDir "$_.ps1") -Raw })
$lgTxt2 = Get-Content -LiteralPath (Join-Path $setDir 'Language.ps1') -Raw
Assert-True ($sdFn -and ($sdRes -join ',') -eq 'False,True,True,False,True' -and @($reTxt | Where-Object { $_ -match '(?m)^\$RolloutRound = 1\r?$' }).Count -eq 4 -and $lgTxt2.Contains('$choiceOf')) 'Set-up scripts (2.80.47): done once they ran in this round - a newer script does not run them again, one more round does; the language compares its choice, not the version'
# 2.80.17: several language apps - the key after the choice's lines (none for the first); a PC in two apps' groups: the
# second time one would overwrite the other it stops; a PC moved to another group once, or the same app again, goes on.
$lhK = Get-LanguageScriptHead 'fr-CH' -Key 'fr-CH'
Assert-True ($lhK -like "*`$Keyboard = '*'`r`n`$LanguageKey = 'fr-CH'`r`n" -and (Get-LanguageScriptHead 'fr-CH') -notmatch 'LanguageKey' -and (Get-LanguageScriptHead 'fr-CH' -Key "x'; calc") -notmatch 'LanguageKey' -and $lhK.StartsWith((Get-LanguageScriptHead 'fr-CH'))) "Get-LanguageScriptHead -Key (2.80.17): the language app's key after the choice, only a plain one, none for the first"
$tgFns = @('Get-LanguageHistory', 'Get-LanguageTug') | ForEach-Object { $nm = $_; $lgAst.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and ($n.Name -eq $nm -or $n.Name -eq "Global:$nm") }, $true).Extent.Text }
$tgRun = { param([string]$Me, [string[]]$Entries)
    & { Set-Variable -Name Key -Value $Me; Set-Variable -Name MarkerKey -Value 'HKLM:\X'; $hist = ($Entries -join ';')
        function Get-ItemProperty { [pscustomobject]@{ History = $hist } }
        . ([scriptblock]::Create($tgFns -join "`n"))
        $t = Get-LanguageTug; if ($t) { $t.Key } else { '' } } }
$tNow = { param([int]$h) (Get-Date).AddHours(-$h).ToString('yyyy-MM-ddTHH:mm', [Globalization.CultureInfo]::InvariantCulture) }
$tg = @(
    (& $tgRun 'main' @("$(& $tNow 5)|main|2|de-DE|de-CH|de-CH|223|0807:00000807", "$(& $tNow 2)|fr-CH|2|fr-FR|fr-CH|fr-CH|223|100C:0000100C")),
    (& $tgRun 'fr-CH' @("$(& $tNow 5)|main|2|de-DE|x", "$(& $tNow 2)|fr-CH|2|fr-FR|x")),
    (& $tgRun 'main' @("$(& $tNow 5)|main|2|de-DE|x")),
    (& $tgRun 'fr-CH' @("$(& $tNow 5)|main|2|de-DE|x")),
    (& $tgRun 'main' @("$(& $tNow 300)|main|2|de-DE|x", "$(& $tNow 200)|fr-CH|2|fr-FR|x")),
    (& $tgRun 'main' @()),
    (& $tgRun 'main' @('garbage', "$(& $tNow 1)|main|2|de"))
)
Assert-True ($tg[0] -eq 'fr-CH' -and $tg[1] -eq '' -and $tg[2] -eq '' -and $tg[3] -eq '' -and $tg[4] -eq '' -and $tg[5] -eq '' -and $tg[6] -eq '') "Windows language and region (2.80.17): a PC in two language apps' groups stops at the second turn; moved once, the same app again, older than 7 days or nothing noted goes on" ($tg -join ',')
Assert-True ($lpTxt.IndexOf('$tug = Get-LanguageTug') -gt 0 -and $lpTxt.IndexOf('$tug = Get-LanguageTug') -lt $lpTxt.IndexOf('Install-Language -Language') -and $lpTxt -match "Name 'History'" -and $lpTxt.IndexOf('$entries = @(@(Get-LanguageHistory') -lt $lpTxt.IndexOf("Name 'Applied' -Value `$Wanted") -and $lpTxt -match 'if \(-not \(Test-Path -LiteralPath \$MarkerKey\)\) \{ \[void\]\(New-Item -Path \$MarkerKey -Force\) \}') "Windows language and region (2.80.17): it looks for two apps before anything is changed, and notes which app set it - read before the marker is written (New-Item -Force on a key that is there empties it)"
# 2.80.19: what a settings send carries beyond part s - compared only on keys both sides have (sent before: nothing new).
$sxAst = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path (Split-Path -Parent $PSScriptRoot) 'Web/WebApi.ps1'), [ref]$null, [ref]$null)
$sxFns = @('Get-WebAppSentExtras', 'Get-WebSentExtraDiffs') | ForEach-Object { $nm = $_; $sxAst.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and ($n.Name -eq $nm -or $n.Name -eq "Global:$nm") }, $true).Extent.Text }
$sxRes = & {
    function Get-WebTextSha256([string]$t) { ([System.BitConverter]::ToString([System.Security.Cryptography.SHA256]::Create().ComputeHash([System.Text.Encoding]::UTF8.GetBytes($t))) -replace '-', '').ToLowerInvariant() }
    function Test-WebReleaseInPlace($App) { [bool]$App.inPlace }
    . ([scriptblock]::Create((($sxFns -join "`n") -replace 'function Global:', 'function ')))
    $script = "`$AppToDetect = 'Vendor.Tool'`n`$Wanted = '1.0'`n`$NamePattern = '^Tool$'`n`$FileToDetect = 'msix:Vendor.Tool_abcdefghjkmnp'`n"
    $mk = { param($codes, $pat, $inPlace, $ver, $icon) [pscustomobject]@{ wingetId = 'Vendor.Tool'; managedUpdates = $true; inPlace = $inPlace; icon = $(if ($icon) { @{ type = 'image/png'; value = $icon } }); office = $null
        metadata = [pscustomobject]@{ appVersion = $ver; installCommand = 'winget install --id Vendor.Tool'; returnCodes = @($codes | ForEach-Object { @{ returnCode = $_; type = 'success' } }); detectionRule = [pscustomobject]@{ Type = 'Script'; Script_Content = ($script -replace '\^Tool\$', $pat) } } } }
    $a = Get-WebAppSentExtras (& $mk @(0) '^Tool$' $false '1.0' 'AAAA')
    $b = Get-WebAppSentExtras (& $mk @(0, 1707) '^Tool Pro$' $true '1.1' 'BBBB')
    $wasA = ConvertTo-Json -InputObject $a -Compress
    $d = @(Get-WebSentExtraDiffs -Was $wasA -Now $b | ForEach-Object { $_.k } | Sort-Object)
    $store = Get-WebAppSentExtras ([pscustomobject]@{ wingetId = '9NBLGGH4NNS1'; managedUpdates = $false; icon = @{ value = 'x' }; metadata = $null })
    $off = Get-WebAppSentExtras ([pscustomobject]@{ wingetId = ''; office = @{ removeOlder = $false }; metadata = $null })
    @{ a = $a; d = $d; none = @(Get-WebSentExtraDiffs -Was '' -Now $b).Count; same = @(Get-WebSentExtraDiffs -Was $wasA -Now $a).Count; store = @($store.Keys).Count; office = [string]$off['removeOlder'] }
}
Assert-True ($sxRes.a['detectionName'] -eq '^Tool$' -and $sxRes.a['detectionFile'] -eq 'msix:Vendor.Tool_abcdefghjkmnp' -and $sxRes.a['returnCodes'] -eq '0:success' -and -not $sxRes.a.Contains('version') -and ($sxRes.d -join ',') -eq 'detectionName,icon,returnCodes' -and $sxRes.none -eq 0 -and $sxRes.same -eq 0 -and $sxRes.store -eq 0 -and $sxRes.office -eq 'False') "Get-WebAppSentExtras (2.80.19): a managed app's return codes, detection name and file, the icon; compared only on keys both have - a version in place only when sent in place; none for a Store app; Microsoft 365's remove older" "$($sxRes.d -join ',') / $($sxRes.a | ConvertTo-Json -Compress)"
# 2.80.19: a circle of dependencies, said with its apps - none without one, a change counted instead of what the app has.
$cyA = @([pscustomobject]@{ appName = 'A'; metadata = [pscustomobject]@{ dependencies = @('B') } }, [pscustomobject]@{ appName = 'B'; metadata = [pscustomobject]@{ dependencies = @() } }, [pscustomobject]@{ appName = 'C'; metadata = $null })
Assert-True ((Find-DependencyCycle $cyA) -eq '' -and (Find-DependencyCycle $cyA @{ B = @('A') }) -eq 'A -> B -> A' -and (Find-DependencyCycle $cyA @{ B = @('C'); C = @('a') }) -eq 'A -> B -> C -> A' -and (Find-DependencyCycle $cyA @{ A = @() ; B = @('A') }) -eq '' -and (Find-DependencyCycle $cyA @{ C = @('B') }) -eq '') "Find-DependencyCycle (2.80.19): a circle among the dependencies, with its apps; none without one; changed dependencies count instead of the app's own" (Find-DependencyCycle $cyA @{ B = @('A') })
# 2.80.27: --close - the programs stopped before winget runs (install and uninstall), read back with the other options,
# so a new version or another context keeps it; a name with anything else in it is refused.
$clC = Get-WingetCommandLines -WingetId 'Vendor.Tool' -Method 'Managed' -InstallContext 'System' -Version '2.0' -Options "--close 'tool, ToolHelper' --override '/qn'"
$clBack = Get-WingetCommandOptions $clC.Install
$clAgain = Get-WingetCommandLines -WingetId 'Vendor.Tool' -Method 'Managed' -InstallContext 'System' -Version '2.1' -Options $clBack
$clErr = $null; foreach ($x in $clC.Install, $clC.Uninstall) { $e = $null; [void][System.Management.Automation.Language.Parser]::ParseInput(($x -replace '^.*?-Command "', '' -replace '"$', ''), [ref]$null, [ref]$e); if ($e) { $clErr = $e[0].Message } }
Assert-True ($clC.Install -match "-Command ""Get-Process -Name 'tool','ToolHelper' -ea 0 \| Stop-Process -Force -ea 0; " -and $clC.Uninstall -match 'Stop-Process -Force' -and $clC.Install -match "--override '/qn'; exit" -and $clC.Install -notmatch '--close' -and $clBack -match "--close 'tool,ToolHelper'" -and $clAgain.Install -match "--version '2\.1'" -and $clAgain.Install -match 'Stop-Process' -and (Get-AppWingetInstallMethod -WingetId 'Vendor.Tool' -InstallCommand $clC.Install -UninstallCommand $clC.Uninstall) -eq 'Managed' -and -not $clErr -and -not (ConvertTo-WingetOptionText "--close 'a;calc'").Ok -and $clC.Install.Length -le 1024) "--close (2.80.27): programs stopped first in install and uninstall, kept through a new version, the method still recognised, a bad name refused" "$clBack / $clErr"
# 2.80.27: the nightly report's devices that need a look, and the detection of an app that removes another.
$daNow = [datetime]::Parse('2026-12-17T10:00:00Z').ToUniversalTime()
$daItems = @(Get-DeviceAttentionItems -Now $daNow -Devices @(
        [pscustomobject]@{ name = 'PC-A'; lastSync = '2026-12-01T08:00:00Z'; freeGB = 120; totalGB = 256; osVersion = '10.0.26200.7462'; compliance = 'compliant' },
        [pscustomobject]@{ name = 'PC-B'; lastSync = '2026-12-17T08:00:00Z'; freeGB = 6; totalGB = 256; osVersion = '10.0.26200.7000'; compliance = 'noncompliant' },
        [pscustomobject]@{ name = 'PC-C'; lastSync = '2026-12-17T08:00:00Z'; freeGB = 100; totalGB = 256; osVersion = '10.0.22631.4460'; compliance = 'compliant' },
        [pscustomobject]@{ name = 'PC-D'; lastSync = '2026-12-17T08:00:00Z'; freeGB = 100; totalGB = 256; osVersion = '10.0.26200.7462'; compliance = 'compliant' }))
$daText = ($daItems | ForEach-Object { $_.text }) -join ' / '
Assert-True ($daItems.Count -eq 5 -and @($daItems | Where-Object { $_.outcome -ne 'devices' }).Count -eq 0 -and $daText -match '1 not synced for 7 days or more: PC-A' -and $daText -match 'little free space: PC-B \(6 GB free\)' -and $daText -match '1 not compliant: PC-B' -and $daText -match 'older Windows build than most \(26200\): PC-C' -and $daText -match 'behind on Windows updates: PC-B \(10\.0\.26200\.7000\)' -and @(Get-DeviceAttentionItems -Devices @()).Count -eq 0 -and (Get-ManagedRunAlert -Report @{ items = $daItems; failed = 0 } -Level 'attention').Send -and -not (Get-ManagedRunAlert -Report @{ items = @([ordered]@{ app = '(devices)'; outcome = 'devices known'; text = 'x' }); failed = 0 } -Level 'attention').Send -and @((Get-ManagedRunAlert -Report @{ items = @([ordered]@{ app = '(devices)'; outcome = 'devices known'; text = 'x' }); failed = 0 } -Level 'summary').Lines | Where-Object { $_ -match 'devices known: x' }).Count -eq 1) "Get-DeviceAttentionItems (2.80.27): not synced, little space, not compliant, older build, behind on updates - each named; an alert at attention" $daText
$rmDet = New-RemovedAppDetectionScript "O'Brien Tool"
$rmErr = $null; [void][System.Management.Automation.Language.Parser]::ParseInput($rmDet, [ref]$null, [ref]$rmErr)
Assert-True (-not @($rmErr).Count -and $rmDet -match 'exit 1' -and $rmDet -match "Write-Output 'Removed'") "New-RemovedAppDetectionScript (2.80.27): found when Windows no longer lists it - valid even with a quote in the name"
$badPreset = @($presets | Where-Object { $_.display -notmatch '^[a-z]{2}-[A-Z]{2}$' -or $_.user -notmatch '^[a-z]{2}-[A-Z]{2}$' -or $_.locale -notmatch '^[a-z]{2}-[A-Z]{2}$' -or $_.keyboard -notmatch '^[0-9A-F]{4}:[0-9A-F]{8}$' -or [int]$_.geoId -le 0 })
Assert-True ($presets.Count -ge 10 -and -not $badPreset.Count -and @($presets.id | Select-Object -Unique).Count -eq $presets.Count -and (Get-LanguagePreset 'de-CH').geoId -eq 223 -and (Get-LanguagePreset 'de-CH').keyboard -eq '0807:00000807' -and (Get-LanguagePreset 'de-CH').display -eq 'de-DE') "Get-LanguagePresets: every choice well formed and unique; German (Switzerland) shows de-DE with Swiss formats, region 223 and the Swiss German keyboard" ($badPreset.id -join ', ')
$lh = Get-LanguageScriptHead "x'; calc; '"
Assert-True ($lh -eq (Get-LanguageScriptHead @($presets)[0].id) -and $lh -notlike '*calc*' -and (Get-LanguageScriptHead 'fr-CH') -like "*`$Locale = 'fr-CH'*") "Get-LanguageScriptHead: only a choice of the list goes into the script - anything else is the first choice"
$iCulture = $lpTxt.IndexOf('Set-Culture'); $iList = $lpTxt.IndexOf('Set-WinUserLanguageList -LanguageList'); $iCopy = $lpTxt.IndexOf('Copy-UserInternationalSettingsToSystem -WelcomeScreen')
Assert-True ($iCulture -gt 0 -and $iList -gt $iCulture -and $iCopy -gt $iList -and $lpTxt -match 'exit 3010' -and $lpTxt -match 'exit 1618' -and $lpTxt -match 'Install-Language -Language \$DisplayLanguage -CopyToSettings' -and $lpTxt -match 'InputMethodTips\.Add\(\$Keyboard\)') "Windows language and region: SYSTEM's formats and keyboard are set before they are copied to the welcome screen and new users; a restart asked for (3010); Windows Update not reachable is a retry (1618)"
$need = @('HideFileExt', 'TaskbarAl', 'SearchboxTaskbarMode', 'ShowTaskViewButton', 'TaskbarDa', 'AppsUseLightTheme', 'SystemUsesLightTheme', '{20D04FE0-3AEA-1069-A2D8-08002B30309D}', '{645FF040-5081-101B-9F08-00AA002F954E}', 'RotatingLockScreenEnabled', 'SubscribedContent-338387Enabled', 'CreateDesktopShortcutDefault', 'PinListPlacement="Replace"', 'Microsoft.Windows.Explorer', 'MSEdge', 'NTUSER.DAT')
$missing = @($need | Where-Object { -not $setTxt.Contains($_) })
Assert-True (-not $missing.Count -and $setTxt -notmatch 'Policies\\Microsoft\\Dsh') "Windows desktop defaults: every setting asked for is there; Widgets as a default (no policy)" ($missing -join ', ')
$dlTest = & { Set-Variable -Name DownloadLoadOnly -Value $true; Set-Variable -Name Action -Value 'Detect'; . (Join-Path $dlDir 'TeamViewer.ps1'); . (Join-Path $dlDir 'Common.ps1')
    @((Test-DownloadSigner 'CN=TeamViewer Germany GmbH, O=TeamViewer Germany GmbH, L=Goeppingen, S=Baden-Wuerttemberg, C=DE'), (Test-DownloadSigner 'CN=TeamViewer GmbH, O=TeamViewer GmbH, C=DE'),
        (Test-DownloadSigner 'CN=Evil, O=Not TeamViewer Germany GmbH Ltd, C=US'), (Test-DownloadSigner 'CN=TeamViewer Germany GmbH, O=Someone Else, C=US'),
        ('TeamViewer' -match '^TeamViewer( \d+)?$'), ('TeamViewer 15' -match '^TeamViewer( \d+)?$'), ('TeamViewer Host' -match '^TeamViewer( \d+)?$')) }
Assert-True ($dlTest[0] -and $dlTest[1] -and -not $dlTest[2] -and -not $dlTest[3] -and $dlTest[4] -and $dlTest[5] -and -not $dlTest[6]) "TeamViewer download: only TeamViewer's own certificate (its organisation); the full app found by its name, not the Host" ($dlTest -join ',')
# 2.63.0: at least $MinVersion - an older TeamViewer is "not installed" (Intune installs the newest over it); the same or
# newer, no minimum, or a version that can't be read is fine.
$mvTest = & { Set-Variable -Name DownloadLoadOnly -Value $true; Set-Variable -Name Action -Value 'Detect'; . (Join-Path $dlDir 'TeamViewer.ps1'); . (Join-Path $dlDir 'Common.ps1')
    $r = @()
    foreach ($c in @(@('15.84.6', '15.2.2756'), @('15.84.6', '15.84.6.0'), @('15.84.6', '15.90.1'), @('', '15.2'), @('15.84.6', 'unknown'))) {
        Set-Variable -Name MinVersion -Value $c[0]; $have = $c[1]
        function Get-AppVersion { $have }
        $r += [bool](Test-AppBelowMinVersion)
    }
    $r }
Assert-True ($mvTest[0] -and -not $mvTest[1] -and -not $mvTest[2] -and -not $mvTest[3] -and -not $mvTest[4]) "Download apps (2.63.0): older than its minimum version counts as not installed; the same, newer, none set or unreadable doesn't" ($mvTest -join ',')
$sw = @((Get-StarterWatchWinget ([pscustomobject]@{ appName = 'TeamViewer'; wingetId = ''; metadata = [pscustomobject]@{ starterId = 'IntuneAppCatalog.Download.TeamViewer' } })),
    (Get-StarterWatchWinget ([pscustomobject]@{ appName = 'TeamViewer QuickSupport'; wingetId = ''; metadata = [pscustomobject]@{ detectionRule = [pscustomobject]@{ Script_Content = "# TeamViewer QuickSupport - from Intune App Catalog's starter set. Runs as SYSTEM." } } })),
    (Get-StarterWatchWinget ([pscustomobject]@{ appName = 'TeamViewer'; wingetId = ''; metadata = [pscustomobject]@{} })),
    (Get-StarterWatchWinget ([pscustomobject]@{ appName = 'TeamViewer'; wingetId = 'TeamViewer.TeamViewer'; metadata = [pscustomobject]@{ starterId = 'IntuneAppCatalog.Download.TeamViewer' } })))
Assert-True ($sw[0] -eq 'TeamViewer.TeamViewer' -and $sw[1] -eq 'TeamViewer.TeamViewer.QuickSupport' -and $sw[2] -eq '' -and $sw[3] -eq '') "Get-StarterWatchWinget (2.63.0): a starter app fetched from its vendor watches its winget package - by its starter ID or its script; not an app of the same name, nor a Winget app" ($sw -join ' | ')
# 2.80.68: Google Chrome (from Google) watches winget's Google.Chrome too - its older installs in Releases, Bring up to date;
# its Chrome script reads the installed version, so the minimum version in its scripts is checked on the device.
$chW = Get-StarterWatchWinget ([pscustomobject]@{ appName = 'Google Chrome'; wingetId = ''; metadata = [pscustomobject]@{ starterId = 'IntuneAppCatalog.Download.Chrome' } })
$chScript = Get-Content -Raw (Join-Path (Split-Path -Parent $PSScriptRoot) 'EmbeddedScripts/Download/Chrome.ps1')
Assert-True ($chW -eq 'Google.Chrome' -and $chScript -match 'function Get-AppVersion') "Google Chrome from Google watches Google.Chrome, and its script reads the installed version (the minimum version is checked)" $chW

# 2.38.71: the organisation is read field by field - a "O=TeamViewer..." inside another field's quoted value, a second
# organisation or one with more after it don't pass (a self-signed certificate with such a subject matched before).
$dlSpoof = & { Set-Variable -Name DownloadLoadOnly -Value $true; Set-Variable -Name Action -Value 'Detect'; . (Join-Path $dlDir 'TeamViewer.ps1'); . (Join-Path $dlDir 'Common.ps1')
    @('CN="Evil, O=TeamViewer GmbH", O=Evil Ltd, C=US', 'OU="x, O=TeamViewer Germany GmbH", O=Evil', 'O="TeamViewer GmbH, Evil"', 'CN=x, O=TeamViewer GmbH, O=Evil', 'CN=x, O=TeamViewer GmbH + OU=y, O=Evil') | ForEach-Object { Test-DownloadSigner $_ }
    Test-DownloadSigner 'CN=TeamViewer GmbH, O="TeamViewer GmbH", C=DE' }
Assert-True (-not @($dlSpoof[0..4] | Where-Object { $_ }).Count -and $dlSpoof[5]) "TeamViewer download: a vendor name inside another field, a second organisation or extra text isn't TeamViewer's certificate" ($dlSpoof -join ',')
foreach ($d in $dlSet) {
    $txt = (@($d.files) | ForEach-Object { Get-Content -LiteralPath (Join-Path $dlDir $_) -Raw }) -join "`n"
    $pe = $null; [void][System.Management.Automation.Language.Parser]::ParseInput("`$Action = 'Install'`n" + $txt, [ref]$null, [ref]$pe)
    # Each from its own vendor (2.65.0: Google Chrome from Google).
    $from = if ([string]$d.publisher -eq 'Google') { 'https://dl\.google\.com/' } else { 'https://download\.teamviewer\.com/' }
    Assert-True (-not $pe.Count -and $txt -match $from) "$($d.name): its script parses and downloads from its vendor"
}
# What the HP and Lenovo lists take and leave (the scripts' own matching, with Windows' list of programs made up here).
$cleanTest = {
    param([string]$Vendor, $Entries)
    # Read by the dot-sourced scripts: load the functions only, and log nothing.
    Set-Variable -Name CleanupLoadOnly -Value $true; Set-Variable -Name DetectOnly -Value $true
    . (Join-Path $cleanDir "$Vendor.ps1"); . (Join-Path $cleanDir 'Common.ps1')
    return @(Get-CleanupPrograms -Entries $Entries | ForEach-Object { $_.Name })
}
$fake = { param($n, $p, $k) [pscustomobject]@{ Name = $n; Publisher = $p; Key = $k; Uninstall = 'x.exe'; Quiet = ''; Msi = $false } }
# 2.80.47: a Store app counts only when some user has it installed - staged for a profile, or left to a profile that is
# gone, it can't be removed, and the detection never found the PC clean.
$pkgInst = & {
    Set-Variable -Name CleanupLoadOnly -Value $true; Set-Variable -Name DetectOnly -Value $true
    . (Join-Path $cleanDir 'Lenovo.ps1'); . (Join-Path $cleanDir 'Common.ps1')
    $u = { param($state, $sid) [pscustomobject]@{ InstallState = $state; UserSecurityId = [pscustomobject]@{ Sid = $sid } } }
    $on = @('S-1-5-18', 'S-1-5-21-1-2-3-1001')
    @((Test-CleanupPackageInstalled ([pscustomobject]@{ PackageUserInformation = @((& $u 'Staged' 'S-1-5-21-1-2-3-1001')) }) $on),
        (Test-CleanupPackageInstalled ([pscustomobject]@{ PackageUserInformation = @((& $u 'Staged' 'S-1-5-21-1-2-3-1001'), (& $u 'Installed' 'S-1-5-21-1-2-3-1001')) }) $on),
        (Test-CleanupPackageInstalled ([pscustomobject]@{ PackageUserInformation = @() }) $on),
        (Test-CleanupPackageInstalled ([pscustomobject]@{ PackageUserInformation = @((& $u 'Paused' 'S-1-5-21-1-2-3-1001')) }) $on),
        (Test-CleanupPackageInstalled ([pscustomobject]@{ PackageUserInformation = @((& $u 'Installed' 'S-1-5-21-9-9-9-1105')) }) $on),
        (Test-CleanupPackageInstalled ([pscustomobject]@{ PackageUserInformation = @((& $u 'Installed' 'S-1-5-21-9-9-9-1105')) }) @()))
}
Assert-True ((-not $pkgInst[0]) -and $pkgInst[1] -and $pkgInst[2] -and $pkgInst[3] -and (-not $pkgInst[4]) -and $pkgInst[5]) 'Clean-up detection: a Store app counts only when a user still on the PC has it (installed or paused) - staged, or left to a profile that is gone, it does not keep the PC "not clean"; without the list of profiles: counted'
$hpGot = & $cleanTest 'HP' @((& $fake 'HP Support Assistant' 'HP Inc.' 'a'), (& $fake 'HP Sure Click' 'HP Inc.' 'b'), (& $fake 'HP Wolf Security' 'HP Inc.' 'c'), (& $fake 'HP Hotkey Support' 'HP Inc.' 'd'), (& $fake 'HP Wolf Security - Console' 'HP Inc.' 'e'), (& $fake 'HP Connection Optimizer' 'HP Inc.' 'f'), (& $fake '7-Zip' 'Igor Pavlov' 'g'))
Assert-True (($hpGot -join '|') -eq 'HP Wolf Security|HP Wolf Security - Console|HP Sure Click|HP Connection Optimizer') "Clean-up HP: Wolf Security first, in its order, and the add-ons - Support Assistant, hotkeys and other apps stay" ($hpGot -join '|')
$lnGot = & $cleanTest 'Lenovo' @((& $fake 'McAfee WebAdvisor' 'McAfee, LLC' 'a'), (& $fake 'Lenovo Vantage Service' 'Lenovo Group Ltd.' 'b'), (& $fake 'Smart Connect' 'Motorola Mobility LLC' 'c'), (& $fake 'Intel(R) Smart Connect Technology' 'Intel Corporation' 'd'), (& $fake 'Lenovo AI Now' 'Lenovo' 'e'), (& $fake 'Lenovo Now' 'Lenovo' 'f'), (& $fake 'Lenovo Smart Meeting Components' 'Lenovo' 'g'))
Assert-True (($lnGot -join '|') -eq 'McAfee WebAdvisor|Lenovo Now|Lenovo AI Now|Lenovo Smart Meeting Components|Smart Connect') "Clean-up Lenovo: McAfee, Lenovo Now / AI Now / Smart Meeting, Motorola's Smart Connect - not Vantage, not Intel's Smart Connect" ($lnGot -join '|')

# 2.73.0: Remove McAfee leaves the business products alone - not in its list, and seen as business products (no MCPR then);
# HP's Connection Optimizer goes with its InstallShield response file.
$mcT = {
    param($Entries)
    Set-Variable -Name CleanupLoadOnly -Value $true; Set-Variable -Name DetectOnly -Value $true
    . (Join-Path $cleanDir 'McAfee.ps1'); . (Join-Path $cleanDir 'Common.ps1')
    return @{ Programs = @(Get-CleanupPrograms -Entries $Entries | ForEach-Object { $_.Name }); Business = @(Get-McAfeeBusinessEntries -Entries $Entries | ForEach-Object { $_.Name }); Suite = @($Entries | Where-Object { Test-McAfeeSuiteName $_.Name } | ForEach-Object { $_.Name }) }
}
$mcE = @((& $fake 'McAfee LiveSafe' 'McAfee, LLC' 'a'), (& $fake 'McAfee WebAdvisor' 'McAfee, LLC' 'b'), (& $fake 'McAfee Agent' 'McAfee, LLC' 'c'), (& $fake 'McAfee Endpoint Security Platform' 'McAfee, LLC' 'd'), (& $fake 'McAfee Client Proxy' 'McAfee, LLC' 'e'))
$mcGot = & $mcT $mcE
Assert-True (($mcGot.Programs -join '|') -eq 'McAfee WebAdvisor|McAfee LiveSafe' -and ($mcGot.Business -join '|') -eq 'McAfee Agent|McAfee Endpoint Security Platform|McAfee Client Proxy' -and ($mcGot.Suite -join '|') -eq 'McAfee LiveSafe') "Clean-up McAfee (2.73.0): the consumer suite and WebAdvisor go - Agent, Endpoint Security and Client Proxy stay and are seen as business products" (($mcGot.Programs + '/' + $mcGot.Business) -join '|')
$hpIss = {
    Set-Variable -Name CleanupLoadOnly -Value $true; Set-Variable -Name DetectOnly -Value $true
    . (Join-Path $cleanDir 'HP.ps1'); . (Join-Path $cleanDir 'Common.ps1')
    @(Get-CleanupPrograms -Entries @((& $fake 'HP Connection Optimizer' 'HP Inc.' 'z'))) | Select-Object -First 1
}
# 2.74.0: Lenovo's policies - two blocks set, one removed (a hashtable's .Remove was its Remove method, true for all three).
$lnPol = {
    Set-Variable -Name CleanupLoadOnly -Value $true; Set-Variable -Name DetectOnly -Value $true
    . (Join-Path $cleanDir 'Lenovo.ps1'); . (Join-Path $cleanDir 'Common.ps1')
    @(@($Targets.Policies) | ForEach-Object { "$(Split-Path $_.Path -Leaf)=$(if (Test-CleanupPolicyRemove $_) { 'remove' } else { 'set' })" }) -join '|'
}
$lnP = & $lnPol
# 2.80.53: what made HP Wolf Security fail on every run, and what was only an entry - the pure parts.
$c53 = & {
    Set-Variable -Name CleanupLoadOnly -Value $true; Set-Variable -Name DetectOnly -Value $true
    . (Join-Path $cleanDir 'HP.ps1'); . (Join-Path $cleanDir 'Common.ps1')
    $packed = ConvertTo-CleanupPackedGuid '{D703659D-DF96-11F1-BF7F-945DE2C4F5DD}'
    $back = ConvertFrom-CleanupPackedGuid $packed
    $other = ConvertTo-CleanupPackedGuid '{11111111-2222-3333-4455-66778899AABB}'
    $sibs = @(Get-CleanupMsiSiblings '{D703659D-DF96-11F1-BF7F-945DE2C4F5DD}' @{ 'UPG1' = @($packed, $other); 'UPG2' = @((ConvertTo-CleanupPackedGuid '{99999999-2222-3333-4455-66778899AABB}')) })
    $alone = @(Get-CleanupMsiSiblings '{D703659D-DF96-11F1-BF7F-945DE2C4F5DD}' @{ 'UPG1' = @($packed) })
    $none = { param($x) $false }; $some = { param($x) $x -like '*Documentation' }
    $doc = [pscustomobject]@{ Name = 'HP Documentation'; Uninstall = 'CMD /C "C:\Program Files\HP\Documentation\Doc_Uninstall.cmd" /S'; Quiet = ''; Msi = $false; Location = 'C:\Program Files\HP\Documentation' }
    $msi = [pscustomobject]@{ Name = 'X'; Uninstall = 'MsiExec.exe /X{D703659D-DF96-11F1-BF7F-945DE2C4F5DD}'; Quiet = ''; Msi = $true; Location = '' }
    $rel = [pscustomobject]@{ Name = 'Y'; Uninstall = 'uninst.exe /S'; Quiet = ''; Msi = $false; Location = '' }
    $log = @(
        'MSI (s) (6C:34) [14:46:46:174]: Note: 1: 2205 2:  3: Patch ',
        'Aktion gestartet um 14:46:46: CheckForParallelUpgrade.',
        '2026-01-01 00:00:00 P1T1 ERR MsiExec:MSIF701 ArgUtils.h<146>:CallCustomAction(): Action CheckForParallelUpgrade failed Error:(0x0000009e)',
        'CustomAction CheckForParallelUpgrade returned actual error code 1603 (note this may not be 100% accurate if translation happened inside sandbox)',
        'Aktion beendet um 14:46:46: CheckForParallelUpgrade. Rückgabewert 3.',
        'MSI (s) (6C!34) [14:46:46:408]: Produkt: HP Wolf Security -- Uninstalling the active version is not supported while other versions are installed.') -join "`n"
    @{ packed = $packed; back = $back; sibs = $sibs; alone = $alone.Count
       orphan = (Test-CleanupOrphanEntry $doc $none); kept = (Test-CleanupOrphanEntry $doc $some); msiOrphan = (Test-CleanupOrphanEntry $msi $none); relOrphan = (Test-CleanupOrphanEntry $rel $none)
       dirKept = (Test-CleanupOrphanEntry ([pscustomobject]@{ Name = 'Z'; Uninstall = '"C:\Program Files\Z App\Z Uninstall.exe" /S'; Quiet = ''; Msi = $false; Location = '' }) { param($x) $x -eq 'C:\Program Files\Z App' })
       target = (Get-CleanupUninstallTarget $doc.Uninstall); why = @(Get-CleanupMsiFailure $log)
       iss = (ConvertTo-CleanupIssArguments '-runfromtemp -l0x0407  -removeonly -s') }
}
Assert-True ($c53.packed -eq 'D956307D69FD1F11FBF749D52E4C5FDD' -and $c53.back -eq '{D703659D-DF96-11F1-BF7F-945DE2C4F5DD}') "Clean-up (2.80.53): a product code packed as Windows Installer keeps it under UpgradeCodes, and back" "$($c53.packed) $($c53.back)"
Assert-True (($c53.sibs -join ',') -eq '{11111111-2222-3333-4455-66778899AABB}' -and $c53.alone -eq 0) "Clean-up (2.80.53): another version of the same MSI product (same upgrade code) is found - removed first; one alone has none" ($c53.sibs -join ',')
Assert-True ($c53.orphan -and -not $c53.kept -and -not $c53.msiOrphan -and -not $c53.relOrphan -and -not $c53.dirKept -and $c53.target -eq 'C:\Program Files\HP\Documentation\Doc_Uninstall.cmd') "Clean-up (2.80.53): only an entry left - its uninstaller (through cmd /c too) and its folder gone; not an MSI, not a bare command, not with its folder or the uninstaller's folder there" $c53.target
Assert-True ((@($c53.why) -join '|') -match 'returned actual error code 1603' -and (@($c53.why) -join '|') -match 'ERR MsiExec' -and (@($c53.why) -join '|') -match 'HP Wolf Security -- Uninstalling the active version' -and (@($c53.why) -join '|') -notmatch 'Note: 1: 2205') "Clean-up (2.80.53): a failed MSI's log said in a few lines - the custom action, the vendor's error, the product's message; not the notes every log has" (@($c53.why) -join ' | ')
Assert-True ($c53.iss -eq '-l0x0407 -removeonly') "Clean-up (2.80.53): an InstallShield uninstaller runs in place (no -runfromtemp) and its quiet switch comes from the response file" $c53.iss
# HP Wolf Security: a version an HP update left half removed (its settings, no installed version) goes first - saved,
# then removed; the installed one, a key without its Version and other keys stay. Nothing for another program.
$wolf = & {
    Set-Variable -Name CleanupLoadOnly -Value $true; Set-Variable -Name DetectOnly -Value $true
    . (Join-Path $cleanDir 'HP.ps1'); . (Join-Path $cleanDir 'Common.ps1')
    function Start-Process { param($FilePath, $ArgumentList, [switch]$Wait, [switch]$PassThru, $WindowStyle) $script:exported += , [string]$ArgumentList; [pscustomobject]@{ ExitCode = 0 } }
    $script:exported = @()
    $root = Join-Path ([System.IO.Path]::GetTempPath()) ("vsentry-" + [guid]::NewGuid().ToString('N'))
    foreach ($d in @(@('4.4.35.1357', 'Version'), @('4.4.24.3257', 'Version'), @('4.4.24.3257', 'State'), @('4.4.18.269', 'State'), @('Settings', ''))) { [void](New-Item -ItemType Directory -Path $(if ($d[1]) { Join-Path (Join-Path $root $d[0]) $d[1] } else { Join-Path $root $d[0] }) -Force) }
    try {
        Invoke-CleanupBeforeProgram ([pscustomobject]@{ Name = 'Arctic Wolf Agent' }) -Root $root -Installed @('4.4.35.1357')
        $afterOther = @(Get-ChildItem -LiteralPath $root | ForEach-Object { $_.Name } | Sort-Object) -join ','
        Invoke-CleanupBeforeProgram ([pscustomobject]@{ Name = 'HP Wolf Security' }) -Root $root -Installed @('4.4.35.1357')
        @{ other = $afterOther; left = (@(Get-ChildItem -LiteralPath $root | ForEach-Object { $_.Name } | Sort-Object) -join ','); exported = @($script:exported).Count
           arctic = @(Get-CleanupPrograms -Entries @((& $fake 'Arctic Wolf Agent 2026-04_96' 'Arctic Wolf Networks' 'a'), (& $fake 'Arctic Wolf Agent Containment' 'Arctic Wolf Networks' 'b'), (& $fake 'HP Wolf Security' 'HP Inc.' 'c'))).Count }
    } finally { Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue }
}
Assert-True ($wolf.other -eq '4.4.18.269,4.4.24.3257,4.4.35.1357,Settings' -and $wolf.left -eq '4.4.18.269,4.4.35.1357,Settings' -and $wolf.exported -eq 1) "Clean-up HP (2.80.53): Wolf Security's half-removed earlier version is saved and removed first; the installed one and the rest stay; nothing for another program" "$($wolf.other) / $($wolf.left) / $($wolf.exported)"
Assert-True ($wolf.arctic -eq 1) "Clean-up HP (2.80.53): Arctic Wolf's agent (another vendor's security software) is never on HP's list - only HP Wolf Security is" $wolf.arctic
$um = & {
    Set-Variable -Name CleanupLoadOnly -Value $true; Set-Variable -Name DetectOnly -Value $true
    . (Join-Path $cleanDir 'HP.ps1'); . (Join-Path $cleanDir 'Common.ps1')
    $doc = [pscustomobject]@{ Name = 'HP Documentation'; Uninstall = 'CMD /C "C:\Program Files\HP\Documentation\Doc_Uninstall.cmd" /S'; Quiet = ''; Msi = $false }
    @((Test-CleanupUninstallerMissing $doc { param($x) $false }), (Test-CleanupUninstallerMissing $doc { param($x) $true }), (Test-CleanupUninstallerMissing ([pscustomobject]@{ Uninstall = 'MsiExec.exe /X{D703659D-DF96-11F1-BF7F-945DE2C4F5DD}'; Msi = $true }) { param($x) $false }))
}
Assert-True ($um[0] -and -not $um[1] -and -not $um[2]) "Clean-up (2.80.53): an uninstaller that isn't there (through cmd /c) is seen as missing - then removed by hand; an MSI never" ($um -join ',')
$sp = & {
    Set-Variable -Name CleanupLoadOnly -Value $true; Set-Variable -Name DetectOnly -Value $true
    . (Join-Path $cleanDir 'HP.ps1'); . (Join-Path $cleanDir 'Common.ps1')
    @(((Split-CleanupCommand 'CMD /C "C:\Program Files\HP\Documentation\Doc_Uninstall.cmd" /S') -join '|'), ((Split-CleanupCommand '"C:\a b\x.exe" /y') -join '|'), ((Split-CleanupCommand 'C:\a\x.exe /y') -join '|'))
}
Assert-True ($sp[0] -eq 'CMD|/C "C:\Program Files\HP\Documentation\Doc_Uninstall.cmd" /S' -and $sp[1] -eq 'C:\a b\x.exe|/y' -and $sp[2] -eq 'C:\a\x.exe|/y') "Clean-up (2.80.53): CMD /C ... is run as cmd with its arguments (it was started as one file name, and wasn't found)" ($sp -join ' || ')
Assert-True ($lnP -eq 'LenovoAppPromotionPlugin=set|GenericMessagingPlugin=set|LenovoSystemUpdatePlugin=remove') "Clean-up Lenovo (2.74.0): the two blocks are set, only System Update's is removed" $lnP
$hpCo = & $hpIss
Assert-True ($hpCo -and [string]$hpCo.Iss -match '\[InstallShield Silent\]' -and [string]$hpCo.Iss -match 'Result=6') "Clean-up HP (2.73.0): Connection Optimizer goes with its InstallShield response file"
# 2.65.0: McAfee's suite is Remove McAfee's - on any vendor's PC; Lenovo keeps WebAdvisor only, and no longer runs McAfee's tool.
$mcGot = & $cleanTest 'McAfee' @((& $fake 'McAfee LiveSafe' 'McAfee, LLC' 'a'), (& $fake 'WebAdvisor by McAfee' 'McAfee, LLC' 'b'), (& $fake 'Lenovo Now' 'Lenovo' 'c'))
$lnSuite = & $cleanTest 'Lenovo' @((& $fake 'McAfee LiveSafe' 'McAfee, LLC' 'a'))
$lnTool = & { Set-Variable -Name CleanupLoadOnly -Value $true; Set-Variable -Name DetectOnly -Value $true; . (Join-Path $cleanDir 'Lenovo.ps1'); . (Join-Path $cleanDir 'Common.ps1'); [bool]$Targets.McAfeeTool }
Assert-True (($mcGot -join '|') -eq 'WebAdvisor by McAfee|McAfee LiveSafe' -and -not @($lnSuite).Count -and -not $lnTool) 'Clean-up McAfee (2.65.0): the suite and WebAdvisor, nothing of Lenovo; Lenovo no longer takes the suite or runs its tool' (($mcGot -join '|') + ' / ' + (@($lnSuite) -join '|') + " / $lnTool")
# 2.65.1: Lenovo Qira goes too (removed by hand when its uninstaller hangs), and Lenovo's app promotion and messaging are
# blocked by policy, their tasks turned off - Vantage itself stays.
$qGot = & $cleanTest 'Lenovo' @((& $fake 'Lenovo Qira 1.4' 'Lenovo' 'q'), (& $fake 'Lenovo Vantage Service' 'Lenovo Group Ltd.' 'v'))
$lnKeep = & { Set-Variable -Name CleanupLoadOnly -Value $true; Set-Variable -Name DetectOnly -Value $true; . (Join-Path $cleanDir 'Lenovo.ps1'); . (Join-Path $cleanDir 'Common.ps1')
    $pol = (@($Targets.Policies) | ForEach-Object { Split-Path $_.Path -Leaf }) -join ','; $tsk = @($Targets.DisableTasks) -join ','
    @($pol, $tsk, [bool](Get-Command Get-CleanupPoliciesMissing), ([bool](Get-Command Get-CleanupTasksOn) -and [bool](Get-Command Test-CleanupSettingsApplied) -and $Targets.SettingsVersion -eq '2'), (@($Targets.Packages) -contains '*LenovoSmartCommunication*' -and @($Targets.Packages) -contains '*AdobeExpress*')) }
Assert-True (($qGot -join '|') -eq 'Lenovo Qira 1.4' -and $lnKeep[0] -eq 'LenovoAppPromotionPlugin,GenericMessagingPlugin,LenovoSystemUpdatePlugin' -and $lnKeep[1] -like '*GenericMessagingAddin*' -and $lnKeep[1] -like '*LenovoNowLauncher*' -and $lnKeep[2] -and $lnKeep[3] -and $lnKeep[4]) 'Clean-up Lenovo (2.65.1): Qira removed, app promotion and messaging blocked, their tasks off, Smart Meeting''s Store app too - Vantage stays' (($qGot -join '|') + ' / ' + ($lnKeep -join ' / '))
# 2.38.80: WebAdvisor's newer name ("WebAdvisor by McAfee") is found too - by HP's and Lenovo's lists alike; another vendor's "WebAdvisor" isn't.
$waGot = foreach ($v in 'HP', 'Lenovo') { (& $cleanTest $v @((& $fake 'WebAdvisor by McAfee' 'McAfee, LLC' 'w'), (& $fake 'Contoso WebAdvisor' 'Contoso' 'x'))) -join '|' }
Assert-True ((@($waGot) -join ',') -eq 'WebAdvisor by McAfee,WebAdvisor by McAfee') "Clean-up HP and Lenovo: McAfee WebAdvisor under its newer name is removed too" (@($waGot) -join ',')
# 2.38.63: McAfee's suite uninstaller only asks ("why do you uninstall McAfee?") - never started; WebAdvisor's is.
$mcNo = & { Set-Variable -Name CleanupLoadOnly -Value $true; Set-Variable -Name DetectOnly -Value $true; . (Join-Path $cleanDir 'McAfee.ps1'); . (Join-Path $cleanDir 'Common.ps1')
    @((Test-CleanupLike '"C:\Program Files\McAfee\MSC\mcuihost.exe" /body:misp://MSCJsRes.dll::uninstall.html /id:uninstall' $Targets.NoUninstaller), (Test-CleanupLike '"C:\Program Files\McAfee\WebAdvisor\Uninstaller.exe"' $Targets.NoUninstaller)) }
Assert-True ($mcNo[0] -and -not $mcNo[1]) "Clean-up McAfee (2.65.0, was Lenovo's): McAfee's asking suite uninstaller is never started, WebAdvisor's is" ($mcNo -join ',')
# 2.54.2: the suite's mc-update.exe /uninstall waits for an answer too (10 minutes, then stopped) - never started.
$mcUpd = & { Set-Variable -Name CleanupLoadOnly -Value $true; Set-Variable -Name DetectOnly -Value $true; . (Join-Path $cleanDir 'McAfee.ps1'); . (Join-Path $cleanDir 'Common.ps1')
    Test-CleanupLike '"C:\Program Files\McAfee\wps\16.10.0.157\mc-update.exe" /uninstall' $Targets.NoUninstaller }
Assert-True ([bool]$mcUpd) "Clean-up McAfee (2.54.2, Lenovo's then): McAfee's mc-update.exe /uninstall is never started (it waits for an answer)"
# 2.54.2: a provisioned Store app Windows already took away with the installed one isn't removed again (nor logged as failed).
$provLog = & { Set-Variable -Name CleanupLoadOnly -Value $true; Set-Variable -Name DetectOnly -Value $true; . (Join-Path $cleanDir 'Lenovo.ps1'); . (Join-Path $cleanDir 'Common.ps1')
    $script:lines = New-Object System.Collections.Generic.List[string]; $script:removed = 0
    function Write-CleanupLog([string]$Text) { $script:lines.Add($Text) }
    function Get-AppxProvisionedPackage { param([switch]$Online, $ErrorAction) @([pscustomobject]@{ PackageName = 'Still.There_1.0_neutral' }) }
    function Remove-AppxProvisionedPackage { param([switch]$Online, $PackageName, $ErrorAction) $script:removed++ }
    Remove-CleanupPackage ([pscustomobject]@{ Kind = 'provisioned'; Name = 'Gone'; Full = 'Gone_1.0_neutral' })
    Remove-CleanupPackage ([pscustomobject]@{ Kind = 'provisioned'; Name = 'Still'; Full = 'Still.There_1.0_neutral' })
    "$($script:removed)|$($script:lines -join '/')" }
Assert-True ($provLog -like '1|*already gone*Removing the Store app Still*' -and $provLog -notlike '*failed*') "Clean-up (2.54.2): a provisioned Store app already gone isn't removed again or logged as failed; one still there is removed" $provLog
# 2.38.91: WebAdvisor's uninstaller gets its own quiet switch /s (not /S, which shows a survey), on HP's and Lenovo's lists.
$waRun = foreach ($v in 'HP', 'Lenovo') { & { Set-Variable -Name CleanupLoadOnly -Value $true; Set-Variable -Name DetectOnly -Value $true; . (Join-Path $cleanDir "$v.ps1"); . (Join-Path $cleanDir 'Common.ps1')
    function Stop-CleanupProgramProcesses([string]$Folder) { $null = $Folder }; function Get-CleanupUninstallEntries { @() }; function Test-CleanupPathExists([string]$Path) { $null = $Path; $true }
    function Invoke-CleanupProcess([string]$File, [string]$Arguments, [int]$Minutes) { "$File|$Arguments|$Minutes" }
    $found = @(Get-CleanupPrograms @([pscustomobject]@{ Name = 'WebAdvisor von McAfee'; Publisher = 'McAfee, LLC'; Key = '{35ED3F83-4BDC-4c44-8EC6-6A8301C7413A}'; Uninstall = 'C:\Program Files\McAfee\WebAdvisor\Uninstaller.exe'; Quiet = ''; Msi = $false }))
    Remove-CleanupProgram $found[0] } }
Assert-True (@($waRun).Count -eq 2 -and @($waRun | Where-Object { $_ -cne 'C:\Program Files\McAfee\WebAdvisor\Uninstaller.exe|/s|5' }).Count -eq 0) "Clean-up HP and Lenovo (2.38.91): WebAdvisor's uninstaller runs with its own /s, for 5 minutes" (@($waRun) -join ' / ')
# 2.80.81: Remove Cortex XDR - its MSI gets the uninstall password from uninstall-password.txt beside the script; the
# password never reaches the log; without the file nothing runs and it fails (1).
$cxDir = Join-Path ([System.IO.Path]::GetTempPath()) ('ica-cortex-' + [guid]::NewGuid().ToString('N').Substring(0, 6))
[void](New-Item -ItemType Directory -Path $cxDir); Copy-Item (Join-Path $cleanDir 'Cortex.ps1'), (Join-Path $cleanDir 'Common.ps1') $cxDir
$cxRun = {
    param($Dir)
    & { Set-Variable -Name CleanupLoadOnly -Value $true; Set-Variable -Name DetectOnly -Value $true; . (Join-Path $Dir 'Cortex.ps1'); . (Join-Path $Dir 'Common.ps1')
        $script:lines = @(); function Write-CleanupLog([string]$Text) { $script:lines += $Text }
        $script:ran = @(); function Start-Process { param($FilePath, $ArgumentList, [switch]$PassThru, $WindowStyle, $ErrorAction, $WorkingDirectory) $script:ran += "$FilePath $ArgumentList"; [pscustomobject]@{ ExitCode = 0 } | Add-Member -MemberType ScriptMethod -Name WaitForExit -Value { param($ms) $true } -PassThru }
        function Get-CleanupMsiSiblings { @() }
        $found = @(Get-CleanupPrograms @([pscustomobject]@{ Name = 'Cortex XDR 8.4.1.12345'; Publisher = 'Palo Alto Networks'; Key = '{11111111-2222-3333-4444-555555555555}'; Uninstall = 'MsiExec.exe /X{11111111-2222-3333-4444-555555555555}'; Quiet = ''; Msi = $true },
                [pscustomobject]@{ Name = 'Cortex Analytics'; Publisher = 'Someone else'; Key = 'x'; Uninstall = 'x.exe'; Quiet = ''; Msi = $false }))
        Set-Variable -Name PSScriptRoot -Value $Dir
        $code = Remove-CleanupProgram $found[0]
        @{ found = $found.Count; code = $code; ran = ($script:ran -join '/'); log = ($script:lines -join '/') } } }
$cxNone = & $cxRun $cxDir
Assert-True ($cxNone.found -eq 1 -and $cxNone.code -eq 1 -and -not $cxNone.ran -and $cxNone.log -like '*uninstall password isn''t in the package*') "Clean-up Cortex XDR (2.80.81): without its password file nothing runs and it fails, saying where to set it" "$($cxNone.found) $($cxNone.code) [$($cxNone.ran)] $($cxNone.log)"
[System.IO.File]::WriteAllText((Join-Path $cxDir 'uninstall-password.txt'), ('S3cr"et!' + [char]0xE4 + [char]0x20AC), (New-Object System.Text.UTF8Encoding($false)))
$cxSet = & $cxRun $cxDir
Assert-True ($cxSet.code -eq 0 -and $cxSet.ran -like ('*/x {11111111-2222-3333-4444-555555555555} /qn*UNINSTALL_PASSWORD="S3cr""et!' + [char]0xE4 + [char]0x20AC + '"*') -and $cxSet.log -notlike '*S3cr*' -and $cxSet.log -like '*UNINSTALL_PASSWORD="********"*') "Clean-up Cortex XDR (2.80.81): msiexec gets UNINSTALL_PASSWORD from the file (quotes doubled, an ä and € read as written - no BOM), the log shows it masked" "$($cxSet.ran) | $($cxSet.log)"
# 2.80.83: Cortex XDR 9 - cytool protect disable first, the password on its input (never in the log); kept on (wrong
# password): msiexec isn't run; msiexec failing: protection turned back on; no cytool (Traps): msiexec alone, as before.
$cxCy = {
    param($Dir, $Query, $MsiCode, [bool]$HasCytool = $true)
    & { Set-Variable -Name CleanupLoadOnly -Value $true; Set-Variable -Name DetectOnly -Value $true; . (Join-Path $Dir 'Cortex.ps1'); . (Join-Path $Dir 'Common.ps1')
        $script:lines = @(); function Write-CleanupLog([string]$Text) { $script:lines += $Text }
        $script:ran = @(); $script:cy = @()
        function Invoke-CleanupProcess([string]$File, [string]$Arguments, [int]$Minutes, [string]$Secret) { $script:ran += "$File $Arguments"; $MsiCode }
        function Get-CleanupMsiSiblings { @() }
        function Get-CortexCytool { if ($HasCytool) { 'C:\PF\cytool.exe' } else { '' } }
        function Invoke-CortexCytool([string]$Exe, [string]$Arguments, [string]$StdIn) { $script:cy += "$Arguments<$StdIn>"; if ($Arguments -eq 'protect query') { @{ Code = 0; Out = $Query } } else { @{ Code = 0; Out = "Enter supervisor password: $StdIn`r`n" } } }
        Set-Variable -Name PSScriptRoot -Value $Dir
        $e = [pscustomobject]@{ Name = 'Cortex XDR 9.3.0.336'; Publisher = 'Palo Alto Networks, Inc.'; Key = '{F9213CB9-72C4-40DE-A102-40093B1C4644}'; Uninstall = 'MsiExec.exe /X{F9213CB9-72C4-40DE-A102-40093B1C4644}'; Quiet = ''; Msi = $true; Password = 'uninstall-password.txt' }
        $code = Remove-CleanupProgram $e
        @{ code = $code; ran = ($script:ran -join '/'); cy = ($script:cy -join '/'); log = ($script:lines -join '/') } } }
$qOff = "Protection      Mode            State`r`nProcess         Disabled        Disabled`r`nRegistry        Disabled        Disabled`r`nFile            Disabled        Disabled`r`nService         Disabled        Disabled`r`nPipe            Disabled        Disabled"
$qOn = $qOff.Replace('Pipe            Disabled        Disabled', 'Pipe            Enabled         Enabled')
$cyOk = & $cxCy $cxDir $qOff 0
Assert-True ($cyOk.code -eq 0 -and $cyOk.cy -like ('protect disable<S3cr"et!*>/protect query<>') -and $cyOk.ran -like '*msiexec.exe /x {F9213CB9-*' -and $cyOk.log -like '*tamper protection is off*' -and $cyOk.log -notlike '*S3cr*' -and $cyOk.log -notlike '*protect enable*') "Clean-up Cortex XDR (2.80.83): cytool protect disable gets the password on its input, then msiexec runs; the password isn't in the log" "$($cyOk.cy) | $($cyOk.ran) | $($cyOk.log)"
$cyNo = & $cxCy $cxDir $qOn 0
Assert-True ($cyNo.code -eq 1 -and -not $cyNo.ran -and $cyNo.log -like '*kept its tamper protection on*password is likely wrong*' -and $cyNo.log -notlike '*S3cr*') "Clean-up Cortex XDR (2.80.83): protection still on after cytool - msiexec isn't run, the log says the password is likely wrong" "$($cyNo.ran) | $($cyNo.log)"
$cyJunk = & $cxCy $cxDir 'Unknown command' 0
Assert-True ($cyJunk.code -eq 1 -and -not $cyJunk.ran) "Clean-up Cortex XDR (2.80.83): a query that doesn't say Disabled counts as still on" "$($cyJunk.ran) | $($cyJunk.log)"
$cyFail = & $cxCy $cxDir $qOff 1605
Assert-True ($cyFail.code -eq 1605 -and $cyFail.cy -like '*/protect enable<S3cr"et!*>' -and $cyFail.log -like '*turning its tamper protection back on*') "Clean-up Cortex XDR (2.80.83): msiexec failing - the protection is turned back on" "$($cyFail.cy) | $($cyFail.log)"
$cyTraps = & $cxCy $cxDir $qOff 0 $false
Assert-True ($cyTraps.code -eq 0 -and -not $cyTraps.cy -and $cyTraps.ran -like '*msiexec.exe /x*' -and $cyTraps.log -like '*cytool.exe not found*') "Clean-up Cortex XDR (2.80.83): without cytool (Traps) msiexec runs with the password alone" "$($cyTraps.cy) | $($cyTraps.log)"
Remove-Item -LiteralPath $cxDir -Recurse -Force
$cxDef = @(Get-CleanupAppSet | Where-Object { $_.id -eq 'IntuneAppCatalog.Cleanup.CortexXDR' })
$cxItem = @(0..(@(Get-CleanupAppSet).Count - 1) | ForEach-Object { Get-CleanupStarterItem $_ } | Where-Object { $_.id -eq 'IntuneAppCatalog.Cleanup.CortexXDR' })
$lnItem = @(0..(@(Get-CleanupAppSet).Count - 1) | ForEach-Object { Get-CleanupStarterItem $_ } | Where-Object { $_.id -eq 'IntuneAppCatalog.Cleanup.Lenovo' })
Assert-True ($cxDef.Count -eq 1 -and $cxItem[0].recommended -eq $false -and $cxItem[0].options -eq 'password' -and $lnItem[0].recommended -eq $true) "Clean-up Cortex XDR (2.80.81): in the starter set, not ticked by default, asks for a password; the others stay recommended" "$($cxItem[0].recommended) $($cxItem[0].options)"
# 2.38.63: an NSIS Uninstall.exe runs in place (_?=) with /S, after what runs from its folder was stopped.
$nsis = & { Set-Variable -Name CleanupLoadOnly -Value $true; Set-Variable -Name DetectOnly -Value $true; . (Join-Path $cleanDir 'Lenovo.ps1'); . (Join-Path $cleanDir 'Common.ps1')
    $script:stopped = ''; function Stop-CleanupProgramProcesses([string]$Folder) { $script:stopped = $Folder }
    function Get-CleanupUninstallEntries { @() }; $pfWas = $env:ProgramFiles; $env:ProgramFiles = 'C:\Program Files'
    function Invoke-CleanupProcess([string]$File, [string]$Arguments) { "$File|$Arguments" }
    $r = Remove-CleanupProgram ([pscustomobject]@{ Name = 'Lenovo AI Now'; Publisher = 'Lenovo'; Key = 'AINow'; Uninstall = '"C:\Program Files\Lenovo\AI Now\Uninstall.exe"'; Quiet = ''; Msi = $false })
    $env:ProgramFiles = $pfWas
    @($r, $script:stopped) }
Assert-True ($nsis[0] -eq 'C:\Program Files\Lenovo\AI Now\Uninstall.exe|/S _?=C:\Program Files\Lenovo\AI Now' -and $nsis[1] -eq 'C:\Program Files\Lenovo\AI Now') "Clean-up: an NSIS Uninstall.exe runs silently in place, its program stopped first" ($nsis -join ' / ')
# 2.38.78: an Electron app's uninstaller (Lenovo AI Now's "Lenovo AINow Uninstall.exe") gets /allusers and _?=, and the
# time the list gives it; the list's Force and Minutes reach the program found.
$elDir = Join-Path ([System.IO.Path]::GetTempPath()) ('ica-electron-' + [guid]::NewGuid().ToString('N').Substring(0, 6))
[void](New-Item -ItemType Directory -Path (Join-Path $elDir 'resources') -Force); Set-Content -LiteralPath (Join-Path (Join-Path $elDir 'resources') 'app.asar') -Value 'x'
$el = & { Set-Variable -Name CleanupLoadOnly -Value $true; Set-Variable -Name DetectOnly -Value $true; . (Join-Path $cleanDir 'Lenovo.ps1'); . (Join-Path $cleanDir 'Common.ps1')
    function Stop-CleanupProgramProcesses([string]$Folder) { $null = $Folder }
    function Invoke-CleanupProcess([string]$File, [string]$Arguments, [int]$Minutes) { "$Arguments|$Minutes" }
    $found = @(Get-CleanupPrograms @([pscustomobject]@{ Name = 'Lenovo AI Now 1.4'; Publisher = 'Lenovo'; Key = 'AINow'; Uninstall = "`"$elDir/Lenovo AINow Uninstall.exe`""; Quiet = ''; Msi = $false }))
    @((Remove-CleanupProgram $found[0]), $found[0].Force, $found[0].Minutes) }
Remove-Item -LiteralPath $elDir -Recurse -Force -ErrorAction SilentlyContinue
Assert-True ($el[0] -eq "/S /allusers _?=$elDir|5" -and $el[1] -eq $true -and $el[2] -eq 5) "Clean-up (2.38.78): an Electron app's uninstaller runs with /allusers, in place, for the minutes the list gives it - and may be removed by hand" ($el -join ' / ')
$byHand = & { Set-Variable -Name CleanupLoadOnly -Value $true; Set-Variable -Name DetectOnly -Value $true; . (Join-Path $cleanDir 'Lenovo.ps1'); . (Join-Path $cleanDir 'Common.ps1')
    function Stop-CleanupProgramProcesses([string]$Folder) { throw 'must not be reached' }
    @((Remove-CleanupProgramByHand ([pscustomobject]@{ Name = 'X'; Location = 'C:\Windows\System32'; Uninstall = ''; Quiet = '' })), (Remove-CleanupProgramByHand ([pscustomobject]@{ Name = 'Y'; Location = ''; Uninstall = 'C:\uninstall.exe'; Quiet = '' }))) }
Assert-True (-not $byHand[0] -and -not $byHand[1]) "Clean-up (2.38.78): removal by hand only in a program folder of its own - never Windows or a drive's root" ($byHand -join ' / ')
# 2.38.85: a folder removed by hand (and whose processes are stopped) is the program's own - not the vendor's folder
# right under Program Files, not one another program is installed in, nothing with "..".
$own = & { Set-Variable -Name CleanupLoadOnly -Value $true; Set-Variable -Name DetectOnly -Value $true; . (Join-Path $cleanDir 'Lenovo.ps1'); . (Join-Path $cleanDir 'Common.ps1')
    $pfWas = $env:ProgramFiles; $env:ProgramFiles = 'C:\Program Files'
    $ai = [pscustomobject]@{ Name = 'Lenovo AI Now'; Key = 'AINow'; Location = ''; Uninstall = ''; Quiet = '' }
    $vantage = [pscustomobject]@{ Name = 'Lenovo Vantage Service'; Key = 'Vantage'; Location = 'C:\Program Files\Lenovo\VantageService'; Uninstall = ''; Quiet = '' }
    $inside = [pscustomobject]@{ Name = 'AI Now Helper'; Key = 'Helper'; Location = ''; Uninstall = '"C:\Program Files\Lenovo\AI Now\Helper\uninst.exe"'; Quiet = '' }
    $r = @((Test-CleanupOwnFolder 'C:\Program Files\Lenovo' $ai @($vantage)), (Test-CleanupOwnFolder 'C:\Program Files\Lenovo\AI Now' $ai @($vantage)),
        (Test-CleanupOwnFolder 'C:\Program Files\Lenovo\AI Now' $ai @($vantage, $inside)), (Test-CleanupOwnFolder 'C:\Program Files\LenovoAINow' $ai @()),
        (Get-CleanupEntryFolder ([pscustomobject]@{ Location = 'C:\Program Files\X\..\..'; Uninstall = ''; Quiet = '' })))
    $env:ProgramFiles = $pfWas
    $r }
Assert-True ($own[0] -like '*shared*' -and $own[1] -eq '' -and $own[2] -like '*AI Now Helper*' -and $own[3] -eq '' -and $own[4] -eq '') "Clean-up (2.38.85): only a program's own folder is removed by hand - not the vendor's, not one another program uses, nothing with .." ($own -join ' / ')
# 2.38.66: nothing is stopped for an uninstaller in Windows or Common Files - Windows' own processes run from there.
$stopNo = & { Set-Variable -Name CleanupLoadOnly -Value $true; Set-Variable -Name DetectOnly -Value $true; . (Join-Path $cleanDir 'Lenovo.ps1'); . (Join-Path $cleanDir 'Common.ps1')
    $script:said = New-Object System.Collections.Generic.List[string]; function Write-CleanupLog([string]$Text) { $script:said.Add($Text) }
    function Get-CimInstance { throw 'must not be asked' }
    Stop-CleanupProgramProcesses 'C:\Windows\System32'; Stop-CleanupProgramProcesses 'C:\Program Files\Common Files\Vendor'
    @($script:said) }
Assert-True ($stopNo.Count -eq 2 -and -not @($stopNo | Where-Object { $_ -notlike '*not stopping*' }).Count) "Clean-up: what runs from Windows or Common Files is never stopped" ($stopNo -join ' / ')
$cats = @($starter | ForEach-Object { $_.category }); $runs = @(for ($i = 0; $i -lt $cats.Count; $i++) { if ($i -eq 0 -or $cats[$i] -ne $cats[$i - 1]) { $cats[$i] } })
Assert-True (@($runs | Select-Object -Unique).Count -eq $runs.Count) "Starter set: each category's apps together (the list shows one heading per category)"

# 2.80.60: an app's uninstall on its Uninstall groups - only their members count (its Required devices keep it on
# purpose), a member with no report yet is pending, a user counts each device the report lists for them.
$rows = @(
    [pscustomobject]@{ DeviceName = 'PC1'; UserName = 'a@x'; State = 'Not installed' },
    [pscustomobject]@{ DeviceName = 'PC2'; UserName = 'b@x'; State = 'Uninstall failed' },
    [pscustomobject]@{ DeviceName = 'PC3'; UserName = 'c@x'; State = 'Installed' },
    [pscustomobject]@{ DeviceName = 'PC9'; UserName = 'z@x'; State = 'Installed' },
    [pscustomobject]@{ DeviceName = 'PC5'; UserName = 'u@x'; State = 'Uninstalled' },
    [pscustomobject]@{ DeviceName = 'PC6'; UserName = 'u@x'; State = 'Installed' })
$mem = @(@{ Kind = 'device'; Name = 'pc1' }, @{ Kind = 'device'; Name = 'PC2' }, @{ Kind = 'device'; Name = 'PC3' }, @{ Kind = 'device'; Name = 'PC4' }, @{ Kind = 'user'; Name = 'U'; Upn = 'U@x' })
$up = Get-UninstallGroupProgress -Rows $rows -Members $mem
Assert-True ($up.removed -eq 2 -and $up.failed -eq 1 -and $up.still -eq 2 -and $up.pending -eq 1 -and $up.total -eq 6 -and -not $up.done) "Uninstall group progress (2.80.60): only the groups' members - removed, failed, still there, no report yet; a user's every device" ($up | ConvertTo-Json -Compress)
$up2 = Get-UninstallGroupProgress -Rows @([pscustomobject]@{ DeviceName = 'PC1'; State = 'Not installed' }) -Members @(@{ Kind = 'device'; Name = 'PC1' })
$up3 = Get-UninstallGroupProgress -Rows @() -Members @()
Assert-True ($up2.done -and $up2.total -eq 1 -and -not $up3.done -and $up3.total -eq 0) "Uninstall group progress: done once every member reports it gone - not with no members" ""

# 2.80.61: Remove from devices - an Inno Setup uninstaller (Git's unins000.exe) runs /VERYSILENT /SUPPRESSMSGBOXES: its
# own quiet command (/SILENT) or /S showed a window or a message box nobody sees as SYSTEM, and it waited for Intune's limit.
# The script run with Windows' list, Start-Process and the waits stood in for; an NSIS uninstaller keeps its /S.
$innoRun = {
    param($List)
    $body = (New-InstalledAppUninstallScript -DisplayName 'Git' -All) -replace '(?m)^(\s*)exit ', '$1return '
    $script:started = New-Object System.Collections.Generic.List[string]
    & {
        function Get-ItemProperty { $List }
        function Get-ChildItem { }
        function Start-Process { param($FilePath, $ArgumentList, [switch]$Wait, [switch]$PassThru) $script:started.Add("$FilePath|$ArgumentList"); [pscustomobject]@{ ExitCode = 0 } }
        function Test-Path { $false }
        function Start-Sleep { }
        . ([scriptblock]::Create($body))
    } | Out-Null
    @($script:started)
}
$gitRun = @(& $innoRun @([pscustomobject]@{ DisplayName = 'Git'; PSChildName = 'Git_is1'; PSPath = 'x'; UninstallString = '"C:\Program Files\Git\unins000.exe"'; QuietUninstallString = '"C:\Program Files\Git\unins000.exe" /SILENT' }))
$gitRun2 = @(& $innoRun @([pscustomobject]@{ DisplayName = 'Git'; PSChildName = 'Git_is1'; PSPath = 'x'; UninstallString = '"C:\Program Files\Git\unins000.exe"' }))
$nsisRun = @(& $innoRun @([pscustomobject]@{ DisplayName = 'Git'; PSChildName = 'Git'; PSPath = 'x'; UninstallString = '"C:\Program Files\Git\uninst.exe"' }))
Assert-True ($gitRun.Count -eq 1 -and $gitRun[0] -eq 'C:\Program Files\Git\unins000.exe|/VERYSILENT /SUPPRESSMSGBOXES /NORESTART' -and $gitRun2[0] -eq $gitRun[0] -and $nsisRun[0] -eq 'C:\Program Files\Git\uninst.exe|/S') "Remove from devices (2.80.61): an Inno Setup uninstaller quite silent - its /SILENT or none; NSIS keeps /S" (@($gitRun) + @($gitRun2) + @($nsisRun) -join ' / ')
$oneInno = New-InstalledAppUninstallScript -DisplayName 'Git' -ExeKind ''
Assert-True ($oneInno.Contains('unins\d{3}') -and $oneInno -match "VERYSILENT /SUPPRESSMSGBOXES") "Uninstall.ps1 for one program: an Inno Setup uninstaller quite silent too" ""

# 2.80.61: a release's install counts from its devices' rows when Intune refuses installSummary (Bad Request) - the
# Promote dialog and the ring decisions said "couldn't be read".
$ic = Get-InstallCountsFromRows @([pscustomobject]@{ State = 'Installed' }, [pscustomobject]@{ State = 'Installed' }, [pscustomobject]@{ State = 'Failed' }, [pscustomobject]@{ State = 'Install pending' }, [pscustomobject]@{ State = 'Not installed' }, [pscustomobject]@{ State = 'Uninstall failed' }, $null)
Assert-True ($ic.installed -eq 2 -and $ic.failed -eq 2 -and $ic.pending -eq 1 -and $ic.notInstalled -eq 1) "Install counts from the report's rows: installed, failed (any failure), pending, not installed"

# 2.80.61: the suggestions fast enough for a large inventory - 3000 programs against 120 apps took 15 s (about a minute
# for a tenant's 10 000 entries); now well under a second here - 10 s is the limit, for slow CI machines.
$sgApps = 1..120 | ForEach-Object { [pscustomobject]@{ appName = "Zeta$_ Studio" } }; $sgCache = @{}
$sgT = [Diagnostics.Stopwatch]::StartNew(); foreach ($i in 1..3000) { [void](Get-SoftwareLinkSuggestion -Name "Some Program $i Helper (x64)" -Apps $sgApps -Cache $sgCache) }; $sgT.Stop()
Assert-True ($sgT.Elapsed.TotalSeconds -lt 10 -and (Get-SoftwareLinkSuggestion -Name 'Zeta7 Studio 2.1' -Apps $sgApps -Cache $sgCache) -eq 'Zeta7 Studio') "Software suggestions: 3000 programs in under 10 s, and still the right app ($([int]$sgT.Elapsed.TotalSeconds) s)"

# 2.80.64: Get-CveFindings with a memo kept across versions and products finds exactly what Test-CpeMatchVersion finds for
# each entry - every kind of bound, another product, not vulnerable, an exact version, "-" - and fast: 4 minutes for a
# tenant's software before (each entry and version compared anew).
$cvR = [Random]::new(11); $cvRel = 1..60 | ForEach-Object { "$($cvR.Next(60, 140)).0.$($cvR.Next(1000, 7000)).$($cvR.Next(10, 200))" }
$cvMk = { param($p) $b = $cvRel[$cvR.Next(60)]; switch ($cvR.Next(8)) {
        0 { @{ vulnerable = $true; criteria = "cpe:2.3:a:$($p):*:*:*"; versionEndExcluding = $b } }
        1 { @{ vulnerable = $true; criteria = "cpe:2.3:a:$($p):*:*:*"; versionStartIncluding = $cvRel[$cvR.Next(60)]; versionEndIncluding = $b } }
        2 { @{ vulnerable = $true; criteria = "cpe:2.3:a:$($p):$($b):*:*" } }
        3 { @{ vulnerable = $true; criteria = "cpe:2.3:a:$($p):-:*:*" } }
        4 { @{ vulnerable = $false; criteria = "cpe:2.3:a:$($p):*:*:*" } }
        5 { @{ vulnerable = $true; criteria = "cpe:2.3:a:$($p):*:*:*"; versionStartExcluding = $b } }
        6 { @{ vulnerable = $true; criteria = "cpe:2.3:a:$($p):*:*:*" } }
        default { @{ vulnerable = $true; criteria = "cpe:2.3:o:$($p):*:*:*" } } } }
$cvLists = @{}
foreach ($cvP in 'google:chrome', 'mozilla:firefox') { $cvLists[$cvP] = @(1..400 | ForEach-Object { [pscustomobject]@{ id = "CVE-$cvP-$_"; score = [double]$cvR.Next(1, 10); severity = 'X'; text = 't'; matches = @((& $cvMk $cvP), (& $cvMk 'other:chrome')) | ForEach-Object { [pscustomobject]$_ } } }) }
$cvMemo = @{}; $cvBad = @(); $cvHits = 0
foreach ($cvP in 'google:chrome', 'mozilla:firefox') {
    foreach ($cvV in @($cvRel[0..7]) + '1.0' + '') {
        $cvNew = @(Get-CveFindings -Items $cvLists[$cvP] -Product $cvP -Version $cvV -Memo $cvMemo | ForEach-Object { $_.id }) -join ','
        $cvOld = $(if ($cvV) { @($cvLists[$cvP] | Where-Object { $e = $_; @($e.matches | Where-Object { Test-CpeMatchVersion -Match $_ -Product $cvP -Version $cvV }).Count } | Sort-Object @{ Expression = { [double]$_.score }; Descending = $true }, @{ Expression = { [string]$_.id }; Descending = $true } | ForEach-Object { $_.id }) -join ',' } else { '' })
        if ($cvNew -ne $cvOld) { $cvBad += "$cvP $cvV" }; $cvHits += @($cvNew -split ',' | Where-Object { $_ }).Count
    }
}
Assert-True (-not $cvBad.Count -and $cvHits -gt 50) "Get-CveFindings with a memo: the same as Test-CpeMatchVersion for each entry (every kind of bound, two products, one memo)" ($cvBad -join '; ')
$cvBig = @(1..3000 | ForEach-Object { [pscustomobject]@{ id = "CVE-B-$_"; score = 5.0; severity = 'X'; text = 't'; matches = @([pscustomobject]@{ vulnerable = $true; criteria = 'cpe:2.3:a:google:chrome:*:*:*'; versionEndExcluding = $cvRel[$cvR.Next(60)] }) } })
$cvT = [Diagnostics.Stopwatch]::StartNew(); $cvM2 = @{}; foreach ($cvV in $cvRel[0..14]) { [void](Get-CveFindings -Items $cvBig -Product 'google:chrome' -Version $cvV -Memo $cvM2) }; $cvT.Stop()
Assert-True ($cvT.Elapsed.TotalSeconds -lt 5) "Get-CveFindings: 3000 vulnerabilities x 15 versions under 5 s with a memo ($([math]::Round($cvT.Elapsed.TotalSeconds, 1)) s; about 8 s without, here)"

# 2.80.65: programs installed side by side - one product per major (.NET, Java): the name learned keeps the major the
# app's name says, and the pattern takes only that major ("... 10" finds "... 10.0.16 (x64)", not "... 11.0.1" - .NET 11
# would have counted as .NET 10, installed and its detection satisfied). Names without it stay as they were.
$mn = @(
    (Get-ListedMajorName -AppName '.NET 10 Desktop Runtime' -Listed 'Microsoft Windows Desktop Runtime 10.0.16 (x64)'),
    (Get-ListedMajorName -AppName '.NET Desktop Runtime 8' -Listed 'Microsoft Windows Desktop Runtime - 8.0.11 (x64)'),
    (Get-ListedMajorName -AppName '.NET 10 Desktop Runtime' -Listed 'Microsoft Windows Desktop Runtime' -AppVersion '10.0.16'),
    (Get-ListedMajorName -AppName '7-Zip' -Listed '7-Zip 24.09 (x64)'),
    (Get-ListedMajorName -AppName 'Microsoft SQL Server 2008 R2 Native Client' -Listed 'Microsoft SQL Server 2008 R2 Native Client 10.53.6000.34'),
    (Get-ListedMajorName -AppName 'Contoso Viewer' -Listed 'Contoso Viewer 10.2 (x64)'))
Assert-Equal 'Microsoft Windows Desktop Runtime 10|Microsoft Windows Desktop Runtime - 8|Microsoft Windows Desktop Runtime 10|7-Zip|Microsoft SQL Server 2008 R2 Native Client|Contoso Viewer' ($mn -join '|') "Get-ListedMajorName: the major the app's name says (from the listed version or the catalog's); none when its name says none or has it already"
$mp = Get-InstalledNamePattern 'Microsoft Windows Desktop Runtime 10'; $mp8 = Get-InstalledNamePattern 'Microsoft Windows Desktop Runtime - 8'
Assert-True (('Microsoft Windows Desktop Runtime 10.0.16 (x64)' -match $mp) -and ('Microsoft Windows Desktop Runtime 10' -match $mp) -and -not ('Microsoft Windows Desktop Runtime 11.0.1 (x64)' -match $mp) -and -not ('Microsoft Windows Desktop Runtime 100.1' -match $mp) -and ('Microsoft Windows Desktop Runtime - 8.0.11 (x64)' -match $mp8) -and -not ('Microsoft Windows Desktop Runtime - 9.0.1 (x64)' -match $mp8)) "Get-InstalledNamePattern: a name ending in its major finds that major's versions only"
Assert-Equal '^7-Zip(\s+((version|ver\.?)\s*)?(v?\d[\w.\-]*|\([^)]*\)))*\s*$' (Get-InstalledNamePattern '7-Zip') "Get-InstalledNamePattern: a name not ending in a number - the pattern as before (detection scripts unchanged)"

# Sweep 2.80.66: a device listed twice (without a user, "Install pending", and with one, "Not installed") is one device -
# merged, not the last row deciding; a device that is a member and its user's device counted once.
$ugp = Get-UninstallGroupProgress -Rows @([pscustomobject]@{ DeviceName = 'PC-U1'; UserName = 'ann@x.test'; State = 'Not installed' }, [pscustomobject]@{ DeviceName = 'PC-U1'; UserName = ''; State = 'Install pending' }) -Members @(@{ Kind = 'device'; Name = 'PC-U1' }, @{ Kind = 'user'; Name = 'Ann'; Upn = 'ann@x.test' })
Assert-True ($ugp.total -eq 1 -and $ugp.removed -eq 1 -and $ugp.pending -eq 0) "Uninstall group progress: a device listed twice is one device, counted once (as a member and as its user's)" ($ugp | ConvertTo-Json -Compress)

# 2.80.67: Keep starter apps' scripts current - the nightly run puts a starter app's newer scripts in (this version's
# fixes, or winget's newer version of the one it watches) only when they weren't changed here, the switch is on, it is in
# Intune and the release window is open; else it says why.
$sau = @(
    (Get-StarterAutoUpdate -Current $true -Edited $false -Auto $true -InIntune $true -WindowOpen $true).Do,
    (Get-StarterAutoUpdate -Current $false -Edited $false -Auto $true -InIntune $true -WindowOpen $true).Do,
    (Get-StarterAutoUpdate -Current $false -Edited $false -WingetVersion '15.61.3' -Watch 'TeamViewer.TeamViewer' -Auto $true -InIntune $true -WindowOpen $true).Do,
    (Get-StarterAutoUpdate -Current $false -Edited $true -Auto $true -InIntune $true -WindowOpen $true).Do,
    (Get-StarterAutoUpdate -Current $false -Edited $null -Auto $true -InIntune $true -WindowOpen $true).Do,
    (Get-StarterAutoUpdate -Current $false -Edited $false -Auto $false -InIntune $true -WindowOpen $true).Do,
    (Get-StarterAutoUpdate -Current $false -Edited $false -Auto $true -InIntune $false -WindowOpen $true).Do,
    (Get-StarterAutoUpdate -Current $false -Edited $false -Auto $true -InIntune $true -WindowOpen $false -WindowReason 'weekdays only').Do)
Assert-Equal 'none|update|update|say|say|say|say|say' ($sau -join '|') "Get-StarterAutoUpdate: newer scripts (a fix or a newer minimum) put in only when not changed here, switched on, in Intune, in the window"
$sauW = Get-StarterAutoUpdate -Current $false -Edited $false -WingetVersion '15.61.3' -Watch 'TeamViewer.TeamViewer' -Auto $false -InIntune $true -WindowOpen $true
$sauF = Get-StarterAutoUpdate -Current $false -Edited $false -Auto $false -InIntune $true -WindowOpen $true
Assert-True ($sauW.Why -match 'winget has 15\.61\.3 of TeamViewer\.TeamViewer' -and $sauW.Why -match 'devices with an older one update' -and $sauF.Why -match 'ships newer scripts' -and $sauF.Why -match "Keep starter apps' scripts current") "Get-StarterAutoUpdate: says which kind and where the switch is" ($sauW.Why + ' / ' + $sauF.Why)

# 2.80.68: Bring up to date for a starter app that watches winget (TeamViewer) - its detection wants its scripts' minimum
# version: it updates older devices once that is winget's newest (its scripts current), not before; others as before.
$grAst = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path (Split-Path -Parent $PSScriptRoot) 'Web/WebGroups.ps1'), [ref]$null, [ref]$null)
$ocu = & {
    . ([scriptblock]::Create($grAst.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Global:Test-WebOlderCanUpdate' }, $true).Extent.Text))
    function Get-WebStarterScriptState { param($App) @{ current = ($App.appName -eq 'TV current') } }
    function Test-VersionDetectionRule { param($Rule) 'presence only' }
    @((Test-WebOlderCanUpdate ([pscustomobject]@{ appName = 'TV current'; watchWinget = 'TeamViewer.TeamViewer' })),
      (Test-WebOlderCanUpdate ([pscustomobject]@{ appName = 'TV behind'; watchWinget = 'TeamViewer.TeamViewer' })),
      (Test-WebOlderCanUpdate ([pscustomobject]@{ appName = 'Managed'; managedUpdates = $true; wingetId = 'X.Y' })),
      (Test-WebOlderCanUpdate ([pscustomobject]@{ appName = 'Winget'; wingetId = 'X.Y' })),
      (Test-WebOlderCanUpdate ([pscustomobject]@{ appName = 'Script'; metadata = [pscustomobject]@{ detectionRule = $null } })))
}
Assert-Equal 'True|False|True|False|False' ($ocu -join '|') "Test-WebOlderCanUpdate: a winget-watching starter app once its scripts are current; managed yes; plain winget and presence-only no"

# 2.80.68: an uninstall group with nobody in it is empty - nothing to do (it counted as running).
$ugE = Get-UninstallGroupProgress -Rows @() -Members @()
Assert-True ($ugE.empty -and -not $ugE.done -and $ugE.total -eq 0) "Uninstall group progress: nobody in its groups is empty, not running" ($ugE | ConvertTo-Json -Compress)

# Sweep 2.80.68: a watching app whose winget version isn't known here is left alone (its scripts would lose the minimum).
$sauU = Get-StarterAutoUpdate -Current $false -Edited $false -Watch 'Google.Chrome' -Auto $true -InIntune $true -WindowOpen $true -WingetUnknown
Assert-True ($sauU.Do -eq 'say' -and $sauU.Why -match "winget's version of Google\.Chrome isn't known") "Get-StarterAutoUpdate: winget's version unknown - left alone, said" $sauU.Why
# Sweep 2.80.68: Chrome's version is the higher of Windows' list and Google Update's (an update staged until the restart
# counts) - the minimum version doesn't make a Chrome that updated itself "not installed".
$chV = & {
    . (Join-Path (Split-Path -Parent $PSScriptRoot) 'EmbeddedScripts/Download/Chrome.ps1')
    $script:arp = '131.0.6778.86'; $script:pv = '131.0.6778.140'
    function Get-DownloadArpEntries { param($p) if ($script:arp) { [pscustomobject]@{ Version = $script:arp; Uninstall = 'setup.exe --uninstall' } } }
    function Get-ItemProperty { param($LiteralPath, $Name, $ErrorAction) if ($script:pv -and $LiteralPath -like '*WOW6432Node*') { [pscustomobject]@{ pv = $script:pv } } else { throw 'none' } }
    $a = Get-AppVersion; $script:pv = '130.0.1.1'; $b = Get-AppVersion; $script:pv = ''; $c = Get-AppVersion; $script:arp = ''; $script:pv = '131.0.6778.140'; $d = Get-AppVersion
    @($a, $b, $c, $d)
}
Assert-Equal '131.0.6778.140|131.0.6778.86|131.0.6778.86|' ($chV -join '|') "Chrome's version: a staged update counts (the higher), an older pv doesn't, none without Chrome listed"

# 2.80.70: a number in an app's name counts - "Microsoft 365 Copilot" isn't plain "Copilot" (another app) - in both the
# Software suggestion and the app page's "Is it one of these?"; a version in a listed name is taken off (one program).
$m365 = @([pscustomobject]@{ appName = 'Microsoft 365 Copilot' }, [pscustomobject]@{ appName = 'KeePass' })
$numSug = @((Get-SoftwareLinkSuggestion -Name 'Copilot' -Apps $m365), (Get-SoftwareLinkSuggestion -Name 'Microsoft 365 Copilot' -Apps $m365), (Get-SoftwareLinkSuggestion -Name 'KeePass Password Safe 2.61' -Apps $m365))
Assert-Equal '|Microsoft 365 Copilot|KeePass' ($numSug -join '|') "Software suggestion: a number in the app's name must be there (365); KeePass still found"
$numInv = @(Get-InventoryNameSuggestions -Entries @([pscustomobject]@{ displayName = 'Microsoft.Copilot'; deviceCount = 5 }, [pscustomobject]@{ displayName = 'Microsoft 365 Copilot'; deviceCount = 1 }) -AppName 'Microsoft 365 Copilot' -WingetId '9WZDNCRD29V9' | ForEach-Object { $_.name })
Assert-Equal 'Microsoft 365 Copilot' ($numInv -join '|') "Is it one of these?: not Microsoft.Copilot for Microsoft 365 Copilot"
$nwv = @((Get-ListedNameWithoutVersion 'KeePass Password Safe 2.61'), (Get-ListedNameWithoutVersion 'IrfanView 4.76 (64-bit)'), (Get-ListedNameWithoutVersion 'Microsoft 365 Apps'), (Get-ListedNameWithoutVersion '7-Zip 24.08'), (Get-ListedNameWithoutVersion 'Python 3.12.4'))
Assert-Equal 'KeePass Password Safe|IrfanView 4.76 (64-bit)|Microsoft 365 Apps|7-Zip|Python' ($nwv -join '|') "Get-ListedNameWithoutVersion: only a version at the end goes"

# 2.80.71: from a tenant's Software list - "Windows desktop defaults" offered for every "... Desktop ..." program (one word
# left, "desktop"); "Python 3.15" offered for Python 3.12 (another product beside it). Neither now; KeePass still found.
$sgA = @([pscustomobject]@{ appName = 'Windows desktop defaults' }, [pscustomobject]@{ appName = 'Python 3.15' }, [pscustomobject]@{ appName = 'KeePass' }, [pscustomobject]@{ appName = 'Python 3.12' })
$sgR = @('IP Desktop Softphone', 'Microsoft Windows Desktop Runtime - 8.0.11 (x86)', 'OpenAI.ChatGPT-Desktop', 'Python 3.12.10 (64-bit)', 'Python Launcher', 'KeePass Password Safe 2.61') | ForEach-Object { Get-SoftwareLinkSuggestion -Name $_ -Apps $sgA }
Assert-Equal '|||Python 3.12|KeePass' (($sgR[0..2] -join '|') + '|' + $sgR[3] + '|' + $sgR[5]) "Software suggestion: no app for a shared word alone (desktop); a version in the app's name must match (3.12 not 3.15); KeePass still"
Assert-Equal '' $sgR[4] "Software suggestion: Python Launcher isn't Python 3.15 (or 3.12)"
# A winget package older than a version on devices lags - no "outdated" by it (2.80.71: an abandoned Firefox package said 96.0).
$lagO = Get-SoftwareOutdated -Versions @(@{ version = '70.0'; devices = 2 }, @{ version = '146.0.1'; devices = 29 }) -WingetVersion '96.0'
Assert-True ($lagO.Lags -and $lagO.Outdated -eq 0) "Get-SoftwareOutdated: a winget version older than one on devices lags, counts nothing"

# 2.80.79: an old copy an update left behind - taken off only where the current version is there too (never the only
# copy); the detection says "removed" once none older is left. Run with the registry stood in for (a child PowerShell).
$oldDet = New-RemovedAppDetectionScript -DisplayName '7-Zip' -OlderThan '26.06'
$oldUn = New-InstalledAppUninstallScript -DisplayName '7-Zip' -ExeKind '' -All -OlderThan '26.06'
$oldErr = 0; foreach ($t in $oldDet, $oldUn) { $e = $null; [void][System.Management.Automation.Language.Parser]::ParseInput($t, [ref]$null, [ref]$e); $oldErr += @($e).Count }
$oldStub = @'
$fake = @([pscustomobject]@{ DisplayName = '7-Zip 19.00 (x64 edition)'; DisplayVersion = '19.00.00.0'; PSChildName = '{23170F69-40C1-2702-1900-000001000000}'; UninstallString = 'MsiExec.exe /X{x}'; PSPath = 'x' },
          [pscustomobject]@{ DisplayName = '7-Zip 26.06 (x64)'; DisplayVersion = '26.06'; PSChildName = '7-Zip'; UninstallString = 'C:\x\Uninstall.exe'; PSPath = 'y' }) | Where-Object { $_.DisplayName -match 'WHICH' }
'@
$oldRun = {
    param($Text, $Which)
    $t = $oldStub.Replace('WHICH', $Which) + "`n" + $Text.Replace('Get-ItemProperty -Path $keys -ErrorAction SilentlyContinue', '$fake')
    $t = $t -replace 'Start-Process msiexec\.exe -ArgumentList (\$run\[1\]|"/x \$\(\$entry\.PSChildName\) /qn /norestart") -Wait -PassThru', '[pscustomobject]@{ ExitCode = 0 }; Write-Output "REMOVE $($entry.DisplayName)"'
    $f = Join-Path ([System.IO.Path]::GetTempPath()) ("ica-old-" + [guid]::NewGuid().ToString('N') + '.ps1'); [System.IO.File]::WriteAllText($f, $t)
    try { $o = & (Get-Process -Id $PID).Path -NoProfile -ExecutionPolicy Bypass -File $f 2>&1; "[$LASTEXITCODE] " + ($o -join ' | ') } finally { Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue }
}
$oldR = @((& $oldRun $oldDet '.'), (& $oldRun $oldDet '19'), (& $oldRun $oldDet '26'), (& $oldRun $oldUn '.'), (& $oldRun $oldUn '19'))
Assert-True ($oldErr -eq 0 -and $oldR[0] -match '^\[1\]' -and $oldR[1] -match '^\[0\].*the only copy' -and $oldR[2] -match '^\[0\].*Removed' -and $oldR[3] -match 'REMOVE 7-Zip 19\.00' -and $oldR[3] -notmatch 'REMOVE 7-Zip 26' -and $oldR[4] -cnotmatch 'REMOVE ') "left-behind removal: only the old copy, only where the current one is there too; the only copy is never removed"

# 2.38.0: a download that replaces an installer must be one of its type.
Assert-True ((Test-InstallerFileHeader -Bytes ([byte[]](0x4D, 0x5A, 0x90, 0, 3, 0, 0, 0)) -Extension '.exe') -and (Test-InstallerFileHeader -Bytes ([byte[]](0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1, 0)) -Extension '.MSI')) "Installer header: an .exe starts with MZ, an .msi is an OLE file"
Assert-True (-not (Test-InstallerFileHeader -Bytes ([byte[]](0x50, 0x4B, 3, 4, 0, 0, 0, 0)) -Extension '.exe') -and -not (Test-InstallerFileHeader -Bytes ([Text.Encoding]::ASCII.GetBytes('<html><body>')) -Extension '.msi') -and -not (Test-InstallerFileHeader -Bytes ([byte[]](0x4D, 0x5A, 0, 0, 0, 0, 0, 0)) -Extension '.msi')) "Installer header: a .zip, an HTML page, an .exe for an .msi - refused"

# 2.38.0: a detection rule from what Windows lists finds the next version too, and follows a release.
Assert-True ((Get-ListedBaseName '7-Zip 24.09 (x64)') -eq '7-Zip' -and (Get-ListedBaseName 'Python 3.12.4 (64-bit)') -eq 'Python' -and (Get-ListedBaseName 'Microsoft 365') -eq 'Microsoft 365' -and (Get-ListedBaseName 'VLC media player') -eq 'VLC media player' -and (Get-ListedBaseName '(x64)') -eq '(x64)') "Listed name: the version and (x64) go, a name with a number but no dot stays"
$sr = [pscustomobject]@{ Type = 'Script'; Script_Content = (New-InstalledAppDetectionScript -DisplayName '7-Zip' -Version '24.09') }
$moved = Set-DetectionRuleVersion -Rule $sr -Version '25.01'
Assert-True (-not (Test-VersionDetectionRule $sr) -and $moved.Changed -and $moved.Rule.Script_Content -match "\`$want = '25\.01'" -and $sr.Script_Content -match "\`$want = '24\.09'") "Detection script: a release moves its version (the rule itself is left as it was)"
Assert-True ([bool](Test-VersionDetectionRule ([pscustomobject]@{ Type = 'Script'; Script_Content = 'Write-Output Installed' }))) "Detection script: one written by hand still can't follow a release"

# 2.38.0: on 5.1 an answer is rebuilt only when plain ConvertTo-Json fails or writes PSPath.
$ans = [ordered]@{ ok = $true; apps = @([ordered]@{ name = 'A'; v = 1 }); none = @() }
Assert-True ((ConvertTo-WebJsonText -Object $ans -Desktop) -eq (ConvertTo-Json -InputObject $ans -Depth 12 -Compress) -and (ConvertTo-WebJsonText -Object 'x') -eq 'x') "Answer JSON: the same text either way; text passes as it is"
$withPath = [ordered]@{ log = [pscustomobject]@{ value = 'log'; PSPath = 'C:\x' } }
Assert-True ((ConvertTo-WebJsonText -Object $withPath -Desktop) -eq (ConvertTo-Json -InputObject (ConvertTo-PlainJsonValue $withPath) -Depth 12 -Compress)) "Answer JSON: one that writes PSPath is rebuilt from plain values"

# =================================================================
# Report
# =================================================================
Write-Host ""
# =================================================================
# winget's index on the server (2.38.123): a search that finds nothing is an empty list, not an error
# =================================================================
& {
    . (Join-Path $repoRoot "code\Private\Winget.ps1")
    . (Join-Path $repoRoot "code\Private\WingetIndex.ps1")
    $script:idxRows = @()
    function Global:Invoke-WingetIndexQuery { param($Sql) return $script:idxRows }
    function Global:Test-WingetIndexUsable { $true }
    function Global:Test-WingetClientModule { $true }
    $none = Find-WingetClientPackage -Query 'nothing-like-this'
    Assert-True ($null -ne $none -and @($none).Count -eq 0) "winget index: a search that finds nothing is an empty list - not `$null (that went on to winget.exe)"
    $s = Invoke-WingetIndex -Arguments @('search', '--query', 'nothing-like-this')
    Assert-Equal -1978335212 $s.ExitCode "winget index: winget search finding nothing says No package found (not a null-valued expression)"
    $script:idxRows = @([pscustomobject]@{ id = 'Vendor.One'; name = 'One'; version = '1.0' })
    $one = @(Find-WingetClientPackage -Query 'one')
    Assert-True ($one.Count -eq 1 -and $one[0].Id -eq 'Vendor.One') "winget index: one package found is one row"
    # 2.80.75: a package renamed since - found by the name devices report, its newest version under any name.
    function Global:Invoke-WingetIndexQuery { param($Sql) if ($Sql -match 'lower\(i\.id\) IN') { @([pscustomobject]@{ id = 'RealVNC.VNCViewer'; version = '6.22.826' }, [pscustomobject]@{ id = 'RealVNC.VNCViewer'; version = '7.15.1.18' }) } else { @([pscustomobject]@{ id = 'RealVNC.VNCViewer'; name = 'VNC Viewer'; version = '6.22.826' }, [pscustomobject]@{ id = 'RealVNC.VNCViewer'; name = 'VNC Viewer'; version = '6.10.0' }, [pscustomobject]@{ id = 'Other.Two'; name = 'Two'; version = '1.0' }, [pscustomobject]@{ id = 'Third.Two'; name = 'Two'; version = '2.0' }) } }
    $byName = Find-WingetIndexByNames -Names @('VNC Viewer', 'Two')
    Assert-True ($byName['vnc viewer'].Id -eq 'RealVNC.VNCViewer' -and $byName['vnc viewer'].Version -eq '7.15.1.18' -and -not $byName.ContainsKey('two')) "winget index by names: a renamed package's newest version under any name (7.15, not 6.22 under the old name); a name two packages have left out"
    # 2.80.43: a plain value over more lines (no quotes) is read whole - eDrawings' description stopped after its first line.
    $ml = ConvertFrom-WingetManifestYaml @"
PackageIdentifier: Vendor.Draw
ShortDescription: The tool that enables anyone to communicate and collaborate using
  3D and 2D design data.
Publisher: Vendor
Tags:
- cad
- viewer
Installers:
- Architecture: x64
  InstallerUrl: https://example.invalid/setup.exe
"@
    Assert-Equal 'The tool that enables anyone to communicate and collaborate using 3D and 2D design data.' $ml.ShortDescription "winget manifest: a plain value over two lines is read whole"
    Assert-True ($ml.Publisher -eq 'Vendor' -and (@($ml.Tags) -join ',') -eq 'cad,viewer' -and @($ml.Installers).Count -eq 1 -and $ml.Installers[0].InstallerUrl -eq 'https://example.invalid/setup.exe') "winget manifest: the keys after a value over two lines are read as before (the list and the installers)"
}


# ---------------------------------------------------------------- 2.58.0: Winget apps delivered as a package
# The block YAML winget writes: a list at its key's indent, lists of maps (first key on the dash's line), nested maps,
# quoted values, comments - as in winget-pkgs' manifests.
$wyText = @"
# Created with YamlCreate.ps1
PackageIdentifier: Vendor.App
PackageVersion: '2.4'
InstallerType: exe
Scope: machine
InstallModes:
- interactive
- silent # all of them
InstallerSwitches:
  Silent: /S
  Custom: /NORESTART
InstallerSuccessCodes:
- 3010
- 1641
- 1
Installers:
- Architecture: x86
  InstallerUrl: https://example.com/app-x86.exe
  InstallerSha256: $('1' * 64)
- Architecture: x64
  InstallerType: msi
  InstallerUrl: https://example.com/dl/App%20Setup-x64.msi
  InstallerSha256: $('a' * 64)
  ProductCode: '{11111111-2222-3333-4444-555555555555}'
  AppsAndFeaturesEntries:
  - DisplayName: "App: the 64-bit one"
    ProductCode: '{1}'
- Architecture: x64
  Scope: user
  InstallerUrl: https://example.com/app-user.exe
  InstallerSha256: $('2' * 64)
ManifestType: installer
ManifestVersion: 1.6.0
"@
$wy = ConvertFrom-SimpleYaml $wyText
Assert-True ($wy.PackageVersion -eq '2.4' -and @($wy.InstallModes).Count -eq 2 -and $wy.InstallModes[1] -eq 'silent' -and $wy.InstallerSwitches.Silent -eq '/S' -and @($wy.Installers).Count -eq 3 -and $wy.Installers[1].AppsAndFeaturesEntries[0].DisplayName -eq 'App: the 64-bit one' -and $wy.ManifestVersion -eq '1.6.0') "ConvertFrom-SimpleYaml (2.58.0): winget's manifest - a list at its key's indent, lists of maps, quotes, comments"
Assert-True ((Get-WingetManifestUrlPath 'Vendor.Sub.App' '2.4').installer -eq 'manifests/v/Vendor/Sub/App/2.4/Vendor.Sub.App.installer.yaml' -and (Get-WingetManifestUrlPath 'Vendor.App' '2.4').singleton -eq 'manifests/v/Vendor/App/2.4/Vendor.App.yaml' -and -not (Get-WingetManifestUrlPath '../x' '2.4') -and -not (Get-WingetManifestUrlPath 'Vendor.App' '1/../2')) "Get-WingetManifestUrlPath (2.58.0): where winget-pkgs keeps an ID's manifest - nothing for an ID or version that couldn't be one"
$wi = Select-WingetManifestInstaller $wy
$wd = Get-WingetPackageDelivery $wi 'Vendor.App' '2.4'
# The x64 one for the device (not the user's), with the manifest's success codes; an .msi gets msiexec's own switches
# and Custom - not the exe's /S it inherits.
Assert-True ($wd.ok -and $wd.type -eq 'msi' -and $wd.program -eq 'msiexec' -and $wd.arguments -eq '/qn /norestart /NORESTART' -and $wd.file -eq 'installer.msi' -and $wd.sha256 -eq ('A' * 64) -and @($wd.successCodes) -join ',' -eq '1') "Get-WingetPackageDelivery (2.58.0): the device's x64 .msi - msiexec quiet, its Custom switch, the manifest's success codes (not the restart codes, 2.59.2), a file name without spaces"

# 2.75.1: a package dependency its Intune dependencies cover goes as a package (IrfanView PlugIns); a dependency list without Windows features isn't read as needing them.
$pdI = [ordered]@{ InstallerType = 'exe'; InstallerUrl = 'https://a/b.exe'; InstallerSha256 = ('A' * 64); InstallerSwitches = @{ Silent = '/silent' }; Dependencies = @{ PackageDependencies = @(@{ PackageIdentifier = 'IrfanSkiljan.IrfanView' }) } }
$pdA = Get-WingetPackageDelivery -Installer $pdI -WingetId 'IrfanSkiljan.IrfanView.PlugIns' -Version '4.76'
$pdB = Get-WingetPackageDelivery -Installer $pdI -WingetId 'IrfanSkiljan.IrfanView.PlugIns' -Version '4.76' -Covered @('IrfanSkiljan.IrfanView')
Assert-True (-not $pdA.ok -and $pdA.reason -like '*dependency of this app*' -and $pdB.ok) "Get-WingetPackageDelivery (2.75.1): a dependency in Intune covers winget's package dependency" "$($pdA.reason) / $($pdB.ok) $($pdB.reason)"
$pdV = [ordered]@{ InstallerType = 'exe'; InstallerUrl = 'https://a/b.exe'; InstallerSha256 = ('A' * 64); InstallerSwitches = @{ Silent = '/s' }; Dependencies = @{ PackageDependencies = @(@{ PackageIdentifier = 'Microsoft.VCLibs.14' }) } }
$pdVr = Get-WingetPackageDelivery -Installer $pdV -WingetId 'HP.SupportAssistant' -Version '9.0'
Assert-True ($pdVr.ok) "Get-WingetPackageDelivery (2.79.2): Windows' own Microsoft.VCLibs.14 needs no dependency in the catalog (HP Support Assistant)" "$($pdVr.reason)"
$wx = Get-WingetPackageDelivery (Select-WingetManifestInstaller $wy -Architecture x86) 'Vendor.App' '2.4'
Assert-True ($wx.ok -and $wx.type -eq 'exe' -and $wx.arguments -eq '/S /NORESTART' -and $wx.file -eq 'app-x86.exe') "Get-WingetPackageDelivery (2.58.0): an .exe with the manifest's Silent switch"
$mkI = { param($h) $b = [ordered]@{ Architecture = 'x64'; InstallerUrl = 'https://example.com/a.exe'; InstallerSha256 = ('b' * 64) }; foreach ($k in $h.Keys) { $b[$k] = $h[$k] }; $b }
$no = @(
    ((Get-WingetPackageDelivery (& $mkI @{ InstallerType = 'zip'; NestedInstallerType = 'msi' }) 'V.A' '1').reason -like '*.zip*'),
    ((Get-WingetPackageDelivery (& $mkI @{ InstallerType = 'portable' }) 'V.A' '1').reason -like '*portable*'),
    ((Get-WingetPackageDelivery (& $mkI @{ InstallerType = 'exe' }) 'V.A' '1').reason -like '*no switch for a silent install*'),
    ((Get-WingetPackageDelivery (& $mkI @{ InstallerType = 'inno'; Scope = 'user' }) 'V.A' '1').reason -like '*one user*'),
    ((Get-WingetPackageDelivery (& $mkI @{ InstallerType = 'inno'; Dependencies = [ordered]@{ PackageDependencies = @([ordered]@{ PackageIdentifier = 'Microsoft.VCRedist.2015+.x64' }) } }) 'V.A' '1').reason -like '*Microsoft.VCRedist*first*'),
    ((Get-WingetPackageDelivery (& $mkI @{ InstallerType = 'inno'; InstallerUrl = 'http://example.com/a.exe' }) 'V.A' '1').reason -like '*https*'),
    ((Get-WingetPackageDelivery (& $mkI @{ InstallerType = 'inno'; InstallerSha256 = 'abc' }) 'V.A' '1').reason -like '*SHA256*'),
    ((Get-WingetPackageDelivery (& $mkI @{ InstallerType = 'nullsoft'; InstallerSwitches = [ordered]@{ Custom = "/a`n/b" } }) 'V.A' '1').reason -like '*safely*'),
    (-not (Get-WingetPackageDelivery $null 'V.A' '1').ok))
Assert-True (-not ($no -contains $false)) "Get-WingetPackageDelivery (2.58.0): what can't go into a package says why - zip, portable, an .exe without a silent switch, one user, dependencies, no https, no SHA256, unsafe switches, none" ($no -join ',')
$okTypes = @(@{ t = 'inno'; a = '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP-' }, @{ t = 'nullsoft'; a = '/S' }, @{ t = 'burn'; a = '/quiet /norestart' }, @{ t = 'wix'; a = '/qn /norestart' }) | ForEach-Object { (Get-WingetPackageDelivery (& $mkI @{ InstallerType = $_.t }) 'V.A' '1').arguments -eq $_.a }
Assert-True (-not ($okTypes -contains $false)) "Get-WingetPackageDelivery (2.58.0): Inno, Nullsoft, Burn and WiX get their known silent switches"
# The script in the package: it parses, checks the installer against the SHA256 before running it, runs an .msi
# through msiexec, and takes the manifest's success codes as 0. Quotes in a switch stay inside its string.
$ws = Get-WingetPackageScript $wd
$wsErr = $null; [void][System.Management.Automation.Language.Parser]::ParseInput($ws, [ref]$null, [ref]$wsErr)
Assert-True (-not $wsErr.Count -and $ws -match "Get-FileHash -LiteralPath \`$file -Algorithm SHA256\)\.Hash -ne '$('A' * 64)'" -and $ws -match 'msiexec\.exe' -and $ws -match '@\(1\) -contains \$code' -and $ws.IndexOf('Get-FileHash') -lt $ws.IndexOf('Start-Process')) "Get-WingetPackageScript (2.58.0): parses; the SHA256 is checked before the installer runs; msiexec for an .msi; the success codes"
$wq = Get-WingetPackageDelivery (& $mkI @{ InstallerType = 'exe'; InstallerSwitches = [ordered]@{ Silent = "/S /D='x'; Remove-Item C:\ -Recurse" } }) 'V.A' '1'
$wqs = Get-WingetPackageScript $wq; $wqErr = $null; $wqAst = [System.Management.Automation.Language.Parser]::ParseInput($wqs, [ref]$null, [ref]$wqErr)
$wqCmds = @($wqAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] }, $true) | ForEach-Object { $_.GetCommandName() })
Assert-True (-not $wqErr.Count -and $wqCmds -notcontains 'Remove-Item') "Get-WingetPackageScript (2.58.0): a manifest's switches are the installer's arguments - text in a string, never run as code" ($wqCmds -join ',')
# 2.59.2 (bug check): the catalog keeps architectures as one text; a wrapped value; scope before language; all quote kinds.
Assert-True ((Get-WebAppDeliveryArchitecture ([pscustomobject]@{ metadata = [pscustomobject]@{ architecture = 'x64,arm64' } })) -eq 'x64' -and (Get-WebAppDeliveryArchitecture ([pscustomobject]@{ metadata = [pscustomobject]@{ architecture = 'arm64' } })) -eq 'arm64' -and (Get-WebAppDeliveryArchitecture ([pscustomobject]@{ metadata = [pscustomobject]@{ architecture = 'x86' } })) -eq 'x86' -and (Get-WebAppDeliveryArchitecture ([pscustomobject]@{ metadata = [pscustomobject]@{ architecture = '' } })) -eq 'x64') "Get-WebAppDeliveryArchitecture (2.59.2): 'x64,arm64' as the catalog keeps it is x64 - not x86"
$wrap = ConvertFrom-SimpleYaml "InstallerSwitches:`n  Custom: /a /b`n    /c 'd'`nDependencies:`n  PackageDependencies:`n  - PackageIdentifier: Microsoft.VCRedist.2015+.x64`nInstallers:`n- Architecture: x64"
Assert-True ($wrap.InstallerSwitches.Custom -eq "/a /b /c 'd'" -and $wrap.Dependencies.PackageDependencies[0].PackageIdentifier -eq 'Microsoft.VCRedist.2015+.x64' -and @($wrap.Installers).Count -eq 1) "ConvertFrom-SimpleYaml (2.59.2): a value wrapped onto the next lines is one value - what follows is still read" ($wrap | ConvertTo-Json -Depth 5 -Compress)
$anc = ConvertFrom-SimpleYaml "Entries:`n- &o0`n  DisplayName: Python (32-bit)`n  ProductCode: '{1}'`nAfter: yes"
Assert-True ($anc.Entries[0].DisplayName -eq 'Python (32-bit)' -and $anc.After -eq 'yes') "ConvertFrom-SimpleYaml (2.59.2): an anchor on a list item (- &o0) - the item is read" ($anc | ConvertTo-Json -Depth 5 -Compress)
$bad = try { [void](ConvertFrom-SimpleYaml "A: 1`n  B: 2`nC:`n  - x`n y: 1"); 'read' } catch { 'refused' }
Assert-True ($bad -eq 'refused') "ConvertFrom-SimpleYaml (2.59.2): a shape it can't read is refused - never an answer with parts missing" $bad
$sl = Select-WingetManifestInstaller ([ordered]@{ Installers = @([ordered]@{ Architecture = 'x64'; Scope = 'user'; InstallerLocale = 'en-US'; InstallerUrl = 'https://e.com/u.exe' }, [ordered]@{ Architecture = 'x64'; Scope = 'machine'; InstallerLocale = 'de-DE'; InstallerUrl = 'https://e.com/m.exe' }) })
Assert-True ($sl.InstallerUrl -eq 'https://e.com/m.exe') "Select-WingetManifestInstaller (2.59.2): the device's installer in another language before the user's in English" ([string]$sl.InstallerUrl)
$qs = Get-WingetPackageScript (Get-WingetPackageDelivery (& $mkI @{ InstallerType = 'exe'; InstallerSwitches = [ordered]@{ Silent = "/S $([char]0x201A); Remove-Item C:\x; $([char]0x201B)" } }) 'V.A' '1')
$qsErr = $null; $qsAst = [System.Management.Automation.Language.Parser]::ParseInput($qs, [ref]$null, [ref]$qsErr)
$qsCmds = @($qsAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] }, $true) | ForEach-Object { $_.GetCommandName() })
Assert-True (-not $qsErr.Count -and $qsCmds -notcontains 'Remove-Item') "Get-WingetPackageScript (2.59.2): every quote PowerShell ends a string on stays text" ($qsCmds -join ',')
$e17 = Get-InstallErrorInfo '0x8A150017'; $e17b = Get-InstallErrorInfo '-2147024873'
Assert-True ($e17 -and $e17.meaning -match 'pinned version' -and $e17b.meaning -match 'no manifest found') "0x8A150017 (2.62.0): winget has no manifest for the pinned version - pin the newest" ([string]$e17)
Assert-True ((Get-WingetPackageInstallCommand) -match '-File Install-WingetPackage\.ps1$' -and (Get-WingetPackageInstallCommand).Length -lt 200) "Get-WingetPackageInstallCommand (2.58.0): the package's script, the same for every version"



# Sweep 2.79.0: versions - a pre-release written onto the number is older, a single letter later, commas are dots; on
# the device (the compare the scripts carry) as here.
Invoke-Expression (Get-DeviceVersionCompareScript)
$vcases = @(@('126.0', '126.0b5', -1), @('3.13.0', '3.13.0rc1', -1), @('1.0', '1.0beta', -1), @('1.1.1', '1.1.1w', 1), @('4.76', '4, 75, 0, 0', -1), @('4.75', '4,76,0,0', 1), @('2.0', '2.1', 1))
$vbad = @(foreach ($c in $vcases) { if ((Compare-Version $c[0] $c[1]) -ne $c[2] -or (Compare-AppVersionText $c[0] $c[1]) -ne $c[2]) { "$($c[0]) vs $($c[1])" } })
Assert-True (-not $vbad.Count) "Compare (sweep 2.79.0): 126.0b5 and 3.13.0rc1 are older than their release, 1.1.1w later, '4, 75, 0, 0' is 4.75 - on devices and here" ($vbad -join '; ')
# Scripts sent by 2.74-2.78 (that compare) are this tool's own still: kept at their version, not reported as differing.
$v4App = [pscustomobject]@{ appName = 'ZZ V4'; wingetId = 'Zz.Vfour'; managedUpdates = $true; detectedName = ''
    metadata = [pscustomobject]@{ appVersion = '2.0'; installContext = 'System'; installCommand = ''; uninstallCommand = ''; returnCodes = @()
        detectionRule = [pscustomobject]@{ Type = 'Script'; Script_Content = (Get-ManagedWingetDetection -WingetId 'Zz.Vfour' -Version '2.0' -NamePattern (Get-InstalledNamePattern 'ZZ V4') -CompareV4) } } }
$v4Before = [string]$v4App.metadata.detectionRule.Script_Content
[void](Set-ManagedAppPin $v4App)
Assert-True ((Get-DetectionBlocks $v4App.metadata.detectionRule).Form -eq 'managed' -and [string]$v4App.metadata.detectionRule.Script_Content -ceq $v4Before) "Detection (sweep 2.79.0): a script with the 2.74-2.78 compare is recognised and kept at its version"
# Dependencies: only the apps in a circle are circular; one depending on a circle still has its own missing dependency said.
$depMk = { param($n, $d) [pscustomobject]@{ appName = $n; appId = ''; metadata = [pscustomobject]@{ dependencies = @($d) } } }
$depF = @(Get-DependencyFindings -Apps @((& $depMk 'A' @('B')), (& $depMk 'B' @('A')), (& $depMk 'C' @('A', 'Zed'))) | ForEach-Object { "$($_.App):$($_.Problem)" })
Assert-True (($depF -join '|') -eq "A:Circular dependency|B:Circular dependency|C:Depends on an app that isn't in the catalog") "Get-DependencyFindings (sweep 2.79.0): an app depending on a circle isn't in it" ($depF -join '|')
# A name with [ is text, not a wildcard (one unclosed stopped the whole check).
Assert-Equal 1 @(Find-IntuneNameMatches -Name 'Foo [x64' -IntuneApps @([pscustomobject]@{ displayName = 'Foo [x64 Pro' })).Count "Find-IntuneNameMatches (sweep 2.79.0): a [ in a name is text"


# 2.79.1: Pull and Checks compare the exclusions and the assignment filter when the reading step brought them.
$gdLocal = [pscustomobject]@{ requiredFor = @('SG-A'); availableFor = @(); uninstallFor = @(); excludeFor = @('SG-X'); assignmentFilter = 'Corp PCs'; assignmentFilterMode = 'include' }
$gdOld = [pscustomobject]@{ RequiredGroupNames = @('SG-A'); AvailableGroupNames = @(); UninstallGroupNames = @() }
$gdNew = [pscustomobject]@{ RequiredGroupNames = @('SG-A'); AvailableGroupNames = @(); UninstallGroupNames = @(); ExcludeGroupNames = @('SG-Y'); FilterName = 'Corp PCs'; FilterMode = 'exclude'; FilterFetchOk = $true }
Assert-Equal 0 @(Get-GroupFieldDiffs -LocalApp $gdLocal -RemoteResult $gdOld).Count "Get-GroupFieldDiffs (2.79.1): an older reading step without exclusions compares as before"
Assert-Equal "Excluded,Assignment filter" ((@(Get-GroupFieldDiffs -LocalApp $gdLocal -RemoteResult $gdNew) | ForEach-Object { $_.Field }) -join ',') "Get-GroupFieldDiffs (2.79.1): another exclusion and another filter mode are differences"
$gdNone = [pscustomobject]@{ requiredFor = @(); availableFor = @(); uninstallFor = @(); excludeFor = @('SG-X'); assignmentFilter = 'Corp PCs'; assignmentFilterMode = 'include' }
$gdEmpty = [pscustomobject]@{ RequiredGroupNames = @(); AvailableGroupNames = @(); UninstallGroupNames = @(); ExcludeGroupNames = @(); FilterName = ''; FilterMode = ''; FilterFetchOk = $true }
Assert-Equal 0 @(Get-GroupFieldDiffs -LocalApp $gdNone -RemoteResult $gdEmpty).Count "Get-GroupFieldDiffs (2.79.3): no inclusion on either side - Intune holds no exclusion or filter, not a difference"


# 2.79.7: Microsoft 365 Apps for business (Business Standard/Premium) - its product, without Access; read back the same;
# enterprise stays as it was (its summary too - what was sent doesn't change).
$obiz = ConvertTo-OfficeSuiteBody -Name 'M365' -Settings ([ordered]@{ suite = 'business'; channel = 'monthlyEnterprise'; excluded = @('bing') })
$oent = ConvertTo-OfficeSuiteBody -Name 'M365' -Settings ([ordered]@{ channel = 'monthlyEnterprise'; excluded = @('bing') })
$oback = ConvertFrom-OfficeSuiteApp ([pscustomobject]@{ productIds = @('o365BusinessRetail'); excludedApps = [pscustomobject]@{ access = $true; bing = $true }; updateChannel = 'monthlyEnterprise'; officePlatformArchitecture = 'x64'; localesToInstall = @() })
Assert-True (@($obiz.productIds)[0] -eq 'o365BusinessRetail' -and $obiz.excludedApps.access -and @($oent.productIds)[0] -eq 'o365ProPlusRetail' -and -not $oent.excludedApps.access -and $oback.suite -eq 'business' -and -not (Get-OfficeSettingsDiff $oback ([ordered]@{ suite = 'business'; channel = 'monthlyEnterprise'; excluded = @('bing') })) -and (Get-OfficeSettingsSummary ([ordered]@{ channel = 'monthlyEnterprise' })) -notlike '*enterprise,*' -and (Get-OfficeSettingsSummary ([ordered]@{ suite = 'business' })) -like 'Apps for business,*') "Microsoft 365 Apps (2.79.7): Apps for business sent as its product without Access, read back the same; enterprise unchanged"

# 2.78.0: every "function" line at the start of a line in the code is a function to PowerShell - a stray quote before it
# (a log line ending ."") made the rest of WebReleases.ps1 one long string: it parsed, and its functions were gone.
$swallowed = @(foreach ($f in @(Get-ChildItem -LiteralPath (Join-Path $repoRoot 'code') -Recurse -Filter '*.ps1' -File | Where-Object { $_.FullName -notmatch '[\\/]tests[\\/]' })) {
    $src = [System.IO.File]::ReadAllText($f.FullName)
    $fe = $null; $ft = $null; $fa = [System.Management.Automation.Language.Parser]::ParseInput($src, [ref]$ft, [ref]$fe)
    $parsed = @($fa.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true) | ForEach-Object { ($_.Name -replace '^(?i)Global:', '').ToLowerInvariant() })
    # A script the code writes (a here-string) has functions of its own - text on purpose.
    $here = @($ft | Where-Object { [string]$_.Kind -like 'HereString*' } | ForEach-Object { , @($_.Extent.StartOffset, $_.Extent.EndOffset) })
    foreach ($m in [regex]::Matches($src, '(?mi)^function\s+(?:Global:)?([\w-]+)')) {
        if (@($here | Where-Object { $m.Index -ge $_[0] -and $m.Index -lt $_[1] }).Count) { continue }
        if ($parsed -notcontains $m.Groups[1].Value.ToLowerInvariant()) { "$($f.Name): $($m.Groups[1].Value)" }
    }
})
Assert-True (-not $swallowed.Count) "Code files (2.78.0): every function line is a function PowerShell sees - none swallowed by a stray quote" ($swallowed -join ', ')

# 2.80.28: known problems per package - kept per winget package (else per app), one entry per kind and version, old ones dropped.
$piNow = [datetime]'2026-06-01T12:00:00Z'
$piStore = @{}
[void](Add-PackageIssue -Store $piStore -Key (Get-PackageIssueKey ([pscustomobject]@{ appName = 'Tool'; wingetId = 'Vendor.Tool' })) -Kind 'held' -Version '2.1' -Text 'held 1' -Now $piNow.AddDays(-2))
[void](Add-PackageIssue -Store $piStore -Key 'winget:vendor.tool' -Kind 'held' -Version '2.1' -Text 'held again' -Now $piNow.AddDays(-1))
[void](Add-PackageIssue -Store $piStore -Key 'winget:vendor.tool' -Kind 'withdrawn' -Version '2.2' -Text '2.2 withdrawn: 4 failed' -Now $piNow)
[void](Add-PackageIssue -Store $piStore -Key 'winget:vendor.tool' -Kind 'detection' -Version '1.0' -Text 'old one' -Now $piNow.AddDays(-400))
$piSum = Get-PackageIssueSummary -Entries $piStore['winget:vendor.tool'] -Now $piNow
for ($i = 0; $i -lt 25; $i++) { [void](Add-PackageIssue -Store $piStore -Key 'app:own' -Kind 'held' -Version "1.$i" -Text 'x' -Now $piNow) }
Assert-True ((Get-PackageIssueKey ([pscustomobject]@{ appName = 'Own App'; wingetId = '' })) -eq 'app:own app' -and @($piStore['winget:vendor.tool']).Count -eq 3 -and $piSum.Count -eq 2 -and $piSum.Text -match '^Before here: withdrawn 1x \(2\.2\), held in pilot 1x \(2\.1\)\. Last \(2026-06-01\): 2\.2 withdrawn: 4 failed$' -and @($piStore['app:own']).Count -eq 20 -and (Get-PackageIssueSummary -Entries @() -Now $piNow).Text -eq '') "Known problems (2.80.28): kept per package, the same kind and version once, a year at most, 20 per package, said in one line" $piSum.Text

# 2.80.28: an install command that may wait for a person on the device.
$siOk = @("msiexec /i app.msi /qn", 'msiexec.exe /i "a b.msi" /quiet /norestart', 'setup.exe /S', 'setup.exe /VERYSILENT /SUPPRESSMSGBOXES', 'setup.exe --silent', 'setup.exe -q', 'powershell.exe -ExecutionPolicy Bypass -File .\Install.ps1', 'Setup.exe /s /v"/qn"') | Where-Object { Get-SilentInstallWarning -Command $_ -SetupFile 'setup.exe' }
$siBad = @('msiexec /i app.msi', 'setup.exe', 'setup.exe /norestart', '') | Where-Object { -not (Get-SilentInstallWarning -Command $_ -SetupFile 'setup.exe') }
Assert-True (-not @($siOk).Count -and -not @($siBad).Count) "Silent install check (2.80.28): /qn, /quiet, /S, /VERYSILENT, --silent, -q and scripts pass; msiexec without /q, a bare setup.exe and no command are said" "passed wrongly: $(@($siBad) -join ' | '); said wrongly: $(@($siOk) -join ' | ')"

# 2.80.28: one app's check before sending - the worst finding decides its colour; vulnerabilities of CVSS 7+ are a problem.
$scOk = Get-AppSendCheck -Facts @{ Kind = 'winget'; Restart = 'basedOnReturnCode' }
$scWarn = Get-AppSendCheck -Facts @{ Kind = 'package'; Silent = 'no switch'; Issues = 'Before here: held in pilot 1x (2.1).'; Restart = 'force'; NoGroups = $true; Cves = @{ Count = 2; Max = 5.3; Ids = @('CVE-2026-1', 'CVE-2026-2') } }
$scErr = Get-AppSendCheck -Facts @{ Kind = 'winget'; Scope = 'no machine scope'; Cycle = 'A -> B -> A'; Cves = @{ Count = 1; Max = 9.8; Ids = @('CVE-2026-9') } }
$scStore = Get-AppSendCheck -Facts @{ Kind = 'store' }
Assert-True ($scOk.Level -eq 'ok' -and -not $scOk.Items.Count -and @($scOk.Checked) -contains 'install scope' -and $scWarn.Level -eq 'warn' -and $scWarn.Items.Count -eq 5 -and @($scWarn.Items | Where-Object { $_.text -match '2 known vulnerabilities .*CVSS 5\.3.*CVE-2026-1, CVE-2026-2' }).Count -eq 1 -and @($scWarn.Items | Where-Object { $_.level -eq 'info' -and $_.text -match 'No group' }).Count -eq 1 -and $scErr.Level -eq 'err' -and @($scErr.Items | Where-Object { $_.level -eq 'err' }).Count -eq 3 -and $scStore.Level -eq 'ok' -and @($scStore.Checked) -notcontains 'detection') "Check before sending (2.80.28): fine, worth a look (silent switch, restart, known problems, CVSS under 7), a problem (scope, circle, CVSS 7+); a Store app isn't asked about detection" (($scWarn.Items | ForEach-Object { "$($_.level): $($_.text)" }) -join ' | ')

# 2.80.28: the NVD product - the app's own, else from its winget ID; and a cpeMatch's version range checked here.
$cpeCases = @(
    @([pscustomobject]@{ wingetId = 'Google.Chrome' }, 'google:chrome'), @([pscustomobject]@{ wingetId = 'Mozilla.Firefox.ESR' }, 'mozilla:firefox_esr'),
    @([pscustomobject]@{ wingetId = 'Notepad++.Notepad++'; cpe = 'notepad-plus-plus:notepad\+\+' }, 'notepad-plus-plus:notepad\+\+'), @([pscustomobject]@{ wingetId = '9WZDNCRFJ3PZ' }, ''),
    @([pscustomobject]@{ wingetId = '' }, ''), @([pscustomobject]@{ wingetId = 'A.B'; cpe = 'bad value' }, ''))
$cpeBad = @($cpeCases | Where-Object { (Get-CpeProduct $_[0]) -ne $_[1] } | ForEach-Object { "$($_[0].wingetId) -> $(Get-CpeProduct $_[0])" })
$m1 = [pscustomobject]@{ criteria = 'cpe:2.3:a:vendor:tool:*:*:*:*:*:*:*:*'; versionStartIncluding = '2.0'; versionEndExcluding = '2.5.1' }
$m2 = [pscustomobject]@{ criteria = 'cpe:2.3:a:vendor:tool:1.4:*:*:*:*:*:*:*' }
$m3 = [pscustomobject]@{ criteria = 'cpe:2.3:a:vendor:tool:*:*:*:*:*:*:*:*'; versionEndIncluding = '3.0'; vulnerable = $false }
$m4 = [pscustomobject]@{ criteria = 'cpe:2.3:a:other:tool:*:*:*:*:*:*:*:*' }
$rangeOk = (Test-CpeMatchVersion $m1 'vendor:tool' '2.0') -and (Test-CpeMatchVersion $m1 'vendor:tool' '2.5.0.9') -and -not (Test-CpeMatchVersion $m1 'vendor:tool' '2.5.1') -and -not (Test-CpeMatchVersion $m1 'vendor:tool' '1.9') -and (Test-CpeMatchVersion $m2 'vendor:tool' '1.4') -and -not (Test-CpeMatchVersion $m2 'vendor:tool' '1.5') -and -not (Test-CpeMatchVersion $m3 'vendor:tool' '1.0') -and -not (Test-CpeMatchVersion $m4 'vendor:tool' '1.0')
Assert-True (-not $cpeBad.Count -and $rangeOk) "NVD product and ranges (2.80.28): guessed from the winget ID or the app's own, none for Store apps; start/end including/excluding, an exact version, not-vulnerable and other products" ($cpeBad -join ', ')

# 2.80.28: an NVD answer kept small and judged for a version - rejected ones and other products left out, highest score first.
$nvd = '{"totalResults":4,"resultsPerPage":4,"vulnerabilities":[
 {"cve":{"id":"CVE-2026-0001","vulnStatus":"Analyzed","descriptions":[{"lang":"en","value":"Overflow in Tool."}],"metrics":{"cvssMetricV31":[{"cvssData":{"baseScore":9.8,"baseSeverity":"CRITICAL"}}]},"configurations":[{"nodes":[{"operator":"OR","negate":false,"cpeMatch":[{"vulnerable":true,"criteria":"cpe:2.3:a:vendor:tool:*:*:*:*:*:*:*:*","versionEndExcluding":"2.4"}]}]}]}},
 {"cve":{"id":"CVE-2026-0002","vulnStatus":"Analyzed","descriptions":[{"lang":"en","value":"Old bug."}],"metrics":{"cvssMetricV2":[{"cvssData":{"baseScore":4.3},"baseSeverity":"MEDIUM"}]},"configurations":[{"nodes":[{"operator":"OR","negate":false,"cpeMatch":[{"vulnerable":true,"criteria":"cpe:2.3:a:vendor:tool:*:*:*:*:*:*:*:*","versionEndIncluding":"1.0"}]}]}]}},
 {"cve":{"id":"CVE-2026-0003","vulnStatus":"Rejected","descriptions":[],"metrics":{},"configurations":[{"nodes":[{"cpeMatch":[{"vulnerable":true,"criteria":"cpe:2.3:a:vendor:tool:*:*:*:*:*:*:*:*"}]}]}]}},
 {"cve":{"id":"CVE-2026-0004","vulnStatus":"Analyzed","descriptions":[{"lang":"en","value":"Plugin."}],"metrics":{"cvssMetricV40":[{"cvssData":{"baseScore":6.1,"baseSeverity":"MEDIUM"}}]},"configurations":[{"nodes":[{"operator":"AND","negate":false,"cpeMatch":[{"vulnerable":true,"criteria":"cpe:2.3:a:vendor:tool:2.3:*:*:*:*:*:*:*"},{"vulnerable":false,"criteria":"cpe:2.3:o:microsoft:windows:-:*:*:*:*:*:*:*"}]}]}]}}]}' | ConvertFrom-Json
$cvItems = @(ConvertTo-CveCacheItems -Response $nvd -Product 'vendor:tool')
$cv23 = @(Get-CveFindings -Items $cvItems -Product 'vendor:tool' -Version '2.3')
$cv25 = @(Get-CveFindings -Items $cvItems -Product 'vendor:tool' -Version '2.5')
$cvRt = @(Get-CveFindings -Items @(($cvItems | ConvertTo-Json -Depth 6 | ConvertFrom-Json)) -Product 'vendor:tool' -Version '0.9')
Assert-True ($cvItems.Count -eq 3 -and $cv23.Count -eq 2 -and $cv23[0].id -eq 'CVE-2026-0001' -and $cv23[0].score -eq 9.8 -and $cv23[1].id -eq 'CVE-2026-0004' -and $cv23[1].score -eq 6.1 -and -not $cv25.Count -and $cvRt.Count -eq 2 -and @($cvRt | Where-Object { $_.id -eq 'CVE-2026-0002' -and $_.score -eq 4.3 -and $_.severity -eq 'MEDIUM' }).Count -eq 1 -and @(Get-CveFindings -Items $cvItems -Product 'vendor:tool' -Version '').Count -eq 0) "Known vulnerabilities (2.80.28): an NVD answer kept small (rejected left out), judged for a version (range, exact, v4.0 / v3.1 / v2 scores) - also after the kept JSON is read back" (($cv23 | ForEach-Object { "$($_.id) $($_.score)" }) -join ', ')

# 2.80.82: "*" without a range - NVD's way of listing a product as a platform (an add-on for Firefox) or with no version
# known (old entries) - isn't every version: CVE-2009-2469 "Firefox before 3.0.12" was listed for Firefox 161.0.1. A
# range on "*", an exact version, and a CVE with another entry that has a range still count.
$ffItems = @(
    [pscustomobject]@{ id = 'CVE-2009-2469'; score = 10.0; severity = 'HIGH'; text = 'before 3.0.12'; matches = @(@{ vulnerable = $true; criteria = 'cpe:2.3:a:mozilla:firefox:*:*:*:*:*:*:*:*' }) }
    [pscustomobject]@{ id = 'CVE-2009-4102'; score = 9.3; severity = 'HIGH'; text = 'Sage extension'; matches = @(@{ vulnerable = $true; criteria = 'cpe:2.3:a:sage:sage:1.4.3:*:*:*:*:*:*:*' }, @{ vulnerable = $true; criteria = 'cpe:2.3:a:mozilla:firefox:*:*:*:*:*:*:*:*' }) }
    [pscustomobject]@{ id = 'CVE-2026-147095'; score = 8.8; severity = 'HIGH'; text = 'fixed in 162'; matches = @(@{ vulnerable = $true; criteria = 'cpe:2.3:a:mozilla:firefox:*:*:*:*:*:*:*:*'; versionEndExcluding = '162.0' }) }
    [pscustomobject]@{ id = 'CVE-2026-1'; score = 5.0; severity = 'MEDIUM'; text = 'exact'; matches = @(@{ vulnerable = $true; criteria = 'cpe:2.3:a:mozilla:firefox:161.0.1:*:*:*:*:*:*:*' }) }
    [pscustomobject]@{ id = 'CVE-2026-2'; score = 4.0; severity = 'MEDIUM'; text = 'both'; matches = @(@{ vulnerable = $true; criteria = 'cpe:2.3:a:mozilla:firefox:*:*:*:*:*:*:*:*' }, @{ vulnerable = $true; criteria = 'cpe:2.3:a:mozilla:firefox:*:*:*:*:*:*:*:*'; versionStartIncluding = '150.0'; versionEndIncluding = '161.0.1' }) })
$ff161 = (@(Get-CveFindings -Items $ffItems -Product 'mozilla:firefox' -Version '161.0.1') | ForEach-Object { $_.id }) -join ','
$ff162 = (@(Get-CveFindings -Items $ffItems -Product 'mozilla:firefox' -Version '162.0') | ForEach-Object { $_.id }) -join ','
$ffOne = (Test-CpeMatchVersion -Match $ffItems[0].matches[0] -Product 'mozilla:firefox' -Version '161.0.1')
Assert-True ($ff161 -eq 'CVE-2026-147095,CVE-2026-1,CVE-2026-2' -and $ff162 -eq '' -and -not $ffOne) "NVD (2.80.82): ""*"" without a range isn't every version (old Firefox CVEs left out); a range, an exact version still count, and 162 clears them" "161: $ff161 | 162: $ff162 | one: $ffOne"

# Sweep 2.80.82: a language package is looked up as its product - not mozilla:firefox_de (nothing in the NVD); ESR stays.
$cpeLang = @('Mozilla.Firefox.de', 'Mozilla.Firefox.fr', 'Mozilla.Firefox.ESR.de', 'Mozilla.Thunderbird.pt-BR', 'Mozilla.Firefox.ESR', 'Google.Chrome', 'Mozilla.Firefox') | ForEach-Object { Get-CpeProduct ([pscustomobject]@{ wingetId = $_ }) }
Assert-True (($cpeLang -join ',') -eq 'mozilla:firefox,mozilla:firefox,mozilla:firefox_esr,mozilla:thunderbird,mozilla:firefox_esr,google:chrome,mozilla:firefox') 'NVD product (sweep 2.80.82): a language package (Mozilla.Firefox.de) is its product; Firefox ESR stays firefox_esr' ($cpeLang -join ',')
# 2.80.82: Recommended offers German and French packages for the apps winget has one per language for - and only those.
$spl = @(Get-StarterPackageLanguages)
$splApps = @(Get-StarterAppSet | Where-Object { $_.languages } | ForEach-Object { $_.id }) -join ','
Assert-True ((@($spl | ForEach-Object { $_.suffix }) -join ',') -eq 'de,fr' -and $spl[1].label -eq ('Fran' + [char]0xE7 + 'ais') -and $splApps -eq 'Mozilla.Firefox,Mozilla.Firefox.ESR,Mozilla.Thunderbird' -and -not @(Get-StarterAppSet | Where-Object { $_.id -eq 'Google.Chrome' -and $_.languages }).Count) 'Recommended (2.80.82): Deutsch and Francais for Firefox, Firefox ESR and Thunderbird - not Chrome (one installer for every language)' "$splApps"

# 2.80.28: the app registration's certificates and secrets - the one that lasts longest counts.
$crNow = [datetime]'2026-06-01T00:00:00Z'
$crOk = Get-AppCredentialHealth -KeyCredentials @([pscustomobject]@{ endDateTime = '2026-06-10T00:00:00Z' }, [pscustomobject]@{ endDateTime = '2027-06-01T00:00:00Z' }) -PasswordCredentials @() -Now $crNow
$crWarn = Get-AppCredentialHealth -KeyCredentials @() -PasswordCredentials @([pscustomobject]@{ endDateTime = '2026-06-20T00:00:00Z'; hint = 'abc' }) -Now $crNow
$crGone = Get-AppCredentialHealth -KeyCredentials @([pscustomobject]@{ endDateTime = '2026-05-01T00:00:00Z' }) -PasswordCredentials $null -Now $crNow
$crNone = Get-AppCredentialHealth -KeyCredentials @() -PasswordCredentials @() -Now $crNow
Assert-True ($crOk.Level -eq 'ok' -and $crOk.Text -match 'valid until 2027-06-01 \(1 other expiring sooner' -and $crWarn.Level -eq 'warn' -and $crWarn.Text -match 'in 19 days \(2026-06-20\)' -and $crGone.Level -eq 'failed' -and $crNone.Level -eq 'ok' -and -not $crNone.Text) "App registration credentials (2.80.28): the longest-lasting counts; warned 30 days ahead; all expired is a failure; none read says nothing" "$($crOk.Text) / $($crWarn.Text)"

# 2.80.28: the release policy keeps the vulnerability check and the backup's second place; a path it can't take is dropped.
$rpC = ConvertTo-ReleasePolicy ([pscustomobject]@{ CveCheck = $true; BackupCopyTo = '\\nas\backup\ica' })
$rpD = ConvertTo-ReleasePolicy ([pscustomobject]@{ BackupCopyTo = 'relative\path' })
Assert-True ($rpC.CveCheck -and $rpC.BackupCopyTo -eq '\\nas\backup\ica' -and -not $rpD.CveCheck -and $rpD.BackupCopyTo -eq '' -and (ConvertTo-ReleasePolicy $null).BackupCopyTo -eq '' -and (ConvertTo-ReleasePolicy ([pscustomobject]@{ BackupCopyTo = '/mnt/backup' })).BackupCopyTo -eq '/mnt/backup') "Release policy (2.80.28): CveCheck and BackupCopyTo kept; a relative path dropped"

# 2.80.28: an app's NVD product is kept in its file.
$cpeApp = ConvertTo-AppRecord ([pscustomobject]@{ appName = 'Tool'; wingetId = 'Notepad++.Notepad++'; cpe = 'notepad-plus-plus:notepad\+\+' })
$cpeJson = ConvertTo-SingleAppJson $cpeApp
$cpeBack = ConvertTo-AppRecord ($cpeJson | ConvertFrom-Json)
Assert-True ($cpeBack.cpe -eq 'notepad-plus-plus:notepad\+\+' -and -not (ConvertTo-AppRecord ([pscustomobject]@{ appName = 'X'; cpe = 'Has Spaces' })).cpe) "App file (2.80.28): its NVD product (cpe) written and read back; one that isn't vendor:product dropped" $cpeJson

# 2.80.29: a newer version that fixes a critical known vulnerability of the current one is urgent - one it still has, or a
# lower score, isn't; and an app's install scope is only said as checked once the nightly run looked.
$ufCur = @([pscustomobject]@{ id = 'CVE-1'; score = 9.8 }, [pscustomobject]@{ id = 'CVE-2'; score = 9.1 }, [pscustomobject]@{ id = 'CVE-3'; score = 7.5 })
$ufYes = Get-CveUrgentFix -Current $ufCur -Next @([pscustomobject]@{ id = 'CVE-2'; score = 9.1 })
$ufStill = Get-CveUrgentFix -Current $ufCur[1] -Next @($ufCur[1])
$ufLow = Get-CveUrgentFix -Current @($ufCur[2]) -Next @()
$ufNone = Get-CveUrgentFix -Current @() -Next @()
$nsCheck = Get-AppSendCheck -Facts @{ Kind = 'winget'; NoScopeCheck = $true }
Assert-True ($ufYes.Urgent -and @($ufYes.Ids) -join ',' -eq 'CVE-1' -and $ufYes.Max -eq 9.8 -and $ufYes.Text -match '1 known vulnerability .*CVSS 9 or more \(CVE-1; highest 9\.8\)' -and -not $ufStill.Urgent -and -not $ufLow.Urgent -and -not $ufNone.Urgent -and (Get-CveUrgentFix -Current @($ufCur[2]) -Next @() -Min 7).Urgent -and @($nsCheck.Checked) -notcontains 'install scope' -and $nsCheck.Level -eq 'ok') "Urgent fix (2.80.29): a newer version fixing a critical vulnerability is urgent - not one it still has, nor a lower score; install scope only once checked" $ufYes.Text

# 2.80.32: Devices > Software - which catalog app a program on devices is: its name, a name linked by hand, its Store or
# MSIX package, the nightly run's name, Microsoft 365 Apps' names; a suggestion for one that fits none; Windows' own left out.
$swApps = @(
    [pscustomobject]@{ appName = 'Company Portal'; wingetId = '9WZDNCRFJ3PZ' }, [pscustomobject]@{ appName = 'HP Support Assistant'; wingetId = 'HP.SupportAssistant'; msixFamily = 'AD2F1837.HPSupportAssistant_v10z8vjag6ke6' },
    [pscustomobject]@{ appName = 'Microsoft 365 Apps'; office = [pscustomobject]@{ channel = 'Current' } }, [pscustomobject]@{ appName = 'KeePass'; wingetId = 'DominikReichl.KeePass' },
    [pscustomobject]@{ appName = 'Infor COM'; inventoryNames = @('InforClient_PROD77_1') }, [pscustomobject]@{ appName = '7-Zip'; wingetId = '7zip.7zip' },
    [pscustomobject]@{ appName = 'Microsoft OLE DB Driver 18 for SQL Server'; wingetId = 'Microsoft.SQLServer.OLEDBDriver.18' }, [pscustomobject]@{ appName = 'Lenovo Vantage'; wingetId = '9WZDNCRFJ4MV' })
$swM = @(Get-SoftwareMatchers -Apps $swApps -Hints @{ 'KeePass' = 'KeePass Password Safe' })
$swCases = @(@('Microsoft.CompanyPortal', 'Company Portal|store'), @('AD2F1837.HPSupportAssistant', 'HP Support Assistant|store'), @('Microsoft 365 Apps for Business - de-de', 'Microsoft 365 Apps|office'),
    @('Microsoft 365 - fr-fr', 'Microsoft 365 Apps|office'), @('KeePass Password Safe 2.56', 'KeePass|hint'), @('InforClient_PROD77_1', 'Infor COM|link'), @('InforClient_TEST77_2', ''),
    @('7-Zip 19.00 (x64 edition)', '7-Zip|name'), @('E046963F.LenovoCompanion', 'Lenovo Vantage|store'), @('Microsoft OneNote - de-de', ''))
$swBad = @($swCases | Where-Object { $h = Find-SoftwareCatalogApp -Name $_[0] -Matchers $swM; $(if ($h) { "$($h.App)|$($h.How)" } else { '' }) -ne $_[1] } | ForEach-Object { $h = Find-SoftwareCatalogApp -Name $_[0] -Matchers $swM; "$($_[0]) -> $(if ($h) { "$($h.App)|$($h.How)" })" })
$sgCases = @(@('KeePass Password Safe 2.61', 'KeePass'), @('Microsoft OLE DB Driver for SQL Server', 'Microsoft OLE DB Driver 18 for SQL Server'), @('Microsoft OLE DB Driver 18 for SQL Server (x64)', 'Microsoft OLE DB Driver 18 for SQL Server'), @('Something Else', ''), @('Infor COM Starter', 'Infor COM'))
$sgBad = @($sgCases | Where-Object { (Get-SoftwareLinkSuggestion -Name $_[0] -Apps $swApps) -ne $_[1] } | ForEach-Object { "$($_[0]) -> $(Get-SoftwareLinkSuggestion -Name $_[0] -Apps $swApps)" })
$msPub = 'CN=Microsoft Corporation, O=Microsoft Corporation, L=Redmond, S=Washington, C=US'
$winOk = (Test-WindowsOwnPackage 'Microsoft.UI.Xaml.2.8' $msPub) -and (Test-WindowsOwnPackage 'WindowsWorkload.Manager.1' $msPub) -and (Test-WindowsOwnPackage 'Microsoft.BingWeather' $msPub) -and -not (Test-WindowsOwnPackage 'MSTeams' $msPub) -and -not (Test-WindowsOwnPackage 'Microsoft.CompanyPortal' $msPub) -and -not (Test-WindowsOwnPackage 'Microsoft Edge' 'Microsoft Corporation') -and -not (Test-WindowsOwnPackage 'SpotifyAB.SpotifyMusic' 'CN=453637B3-4E12-4CDF-B0D3-2A3C863BF6EF')
$ivApp = ConvertTo-AppRecord ([pscustomobject]@{ appName = 'Infor COM'; inventoryNames = @('InforClient_PROD77_1', 'InforClient_PROD77_1', "bad`tname", '') })
$ivBack = ConvertTo-AppRecord ((ConvertTo-SingleAppJson $ivApp) | ConvertFrom-Json)
Assert-True (-not $swBad.Count -and -not $sgBad.Count -and $winOk -and (Get-StorePackageName '9wzdncrfj3pz') -eq 'Microsoft.CompanyPortal' -and -not (Get-StorePackageName '9NOTKNOWN000') -and (@($ivBack.inventoryNames) -join ',') -eq 'InforClient_PROD77_1') "Devices > Software (2.80.32): each program found as its catalog app (name, link, Store / MSIX package, the nightly run's name, Microsoft 365 Apps), suggestions where all of an app's words fit, Windows' own packages told apart, linked names kept in the app's file" "$($swBad -join '; ') / $($sgBad -join '; ')"

# Sweep 2.80.32: behind on updates by the level most devices on the build have - one pilot PC a month ahead doesn't make
# every other device "behind"; once most have it, the rest are.
$bhPilot = @(Get-DeviceAttentionItems -Devices @(@(@('A', '2454'), @('B', '2454'), @('C', '2454'), @('P', '2605')) | ForEach-Object { [pscustomobject]@{ name = $_[0]; osVersion = "10.0.26100.$($_[1])"; freeGB = 100; totalGB = 256; compliance = 'compliant'; lastSync = (Get-Date).ToUniversalTime().ToString('o') } }))
$bhMost = @(Get-DeviceAttentionItems -Devices @(@(@('A', '2605'), @('B', '2605'), @('C', '2454'), @('P', '2605')) | ForEach-Object { [pscustomobject]@{ name = $_[0]; osVersion = "10.0.26100.$($_[1])"; freeGB = 100; totalGB = 256; compliance = 'compliant'; lastSync = (Get-Date).ToUniversalTime().ToString('o') } }))
Assert-True (-not @($bhPilot | Where-Object { $_.text -match 'behind on Windows updates' }).Count -and @($bhMost | Where-Object { $_.text -match '1 behind on Windows updates: C \(10\.0\.26100\.2454\)' }).Count -eq 1) "Behind on updates (sweep 2.80.32): by the level most devices on the build have - a pilot PC ahead marks nobody" (($bhPilot + $bhMost | ForEach-Object { $_.text }) -join ' / ')

# Sweep 2.80.32 (logic check): what the reviewers found, each held by a test.
# A device line known by its devices, not its text: free space changed, the same PC isn't new; another PC is.
$dkNight = @{ 'with little free space' = @('PC-1'); 'older build' = @('PC-2') }
$dkItems = @(Set-DeviceAttentionKnown -Last $dkNight -Items @(
        [ordered]@{ outcome = 'devices'; kind = 'with little free space'; names = @('PC-1'); text = '1 with little free space: PC-1 (9.8 GB free)' },
        [ordered]@{ outcome = 'devices'; kind = 'older build'; names = @('PC-2', 'PC-3'); text = '2 on an older Windows build' }))
$dkKinds = @(Get-DeviceAttentionItems -Devices @([pscustomobject]@{ name = 'Z'; osVersion = '10.0.22631.1'; freeGB = 100; totalGB = 256; compliance = 'compliant'; lastSync = (Get-Date).ToUniversalTime().ToString('o') }, [pscustomobject]@{ name = 'Y'; osVersion = '10.0.26100.1'; freeGB = 100; totalGB = 256; compliance = 'compliant'; lastSync = (Get-Date).ToUniversalTime().ToString('o') }, [pscustomobject]@{ name = 'X'; osVersion = '10.0.26100.1'; freeGB = 100; totalGB = 256; compliance = 'compliant'; lastSync = (Get-Date).ToUniversalTime().ToString('o') }))
# CPE "-" (not applicable) matches no version; with a range it is judged by the range.
$cpeDash = -not (Test-CpeMatchVersion ([pscustomobject]@{ criteria = 'cpe:2.3:a:vendor:tool:-:*:*:*:*:*:*:*' }) 'vendor:tool' '1.0') -and (Test-CpeMatchVersion ([pscustomobject]@{ criteria = 'cpe:2.3:a:vendor:tool:-:*:*:*:*:*:*:*'; versionEndExcluding = '2.0' }) 'vendor:tool' '1.0')
# --close inside an --override value is the override's text, not the option.
$ccA = Get-WingetCommandLines -WingetId 'Vendor.Tool' -Method 'Managed' -InstallContext 'System' -Version '2.0' -Options "--override `"/S --close 'calc'`""
$ccB = Get-WingetCommandLines -WingetId 'Vendor.Tool' -Method 'Managed' -InstallContext 'System' -Version '2.0' -Options "--override `"/S --close 'x'`" --close vlc"
$ccOk = $ccA.Install -notmatch 'Stop-Process' -and $ccA.Install.Contains("--override '/S --close ''calc'''") -and $ccB.Install.Contains("Get-Process -Name 'vlc'") -and $ccB.Install.Contains("--override '/S --close ''x'''") -and -not $ccB.Install.Contains("--close 'vlc'")
# A removal app is never suggested for the program it removes; a link holds for the next version.
$rmSug = Get-SoftwareLinkSuggestion -Name 'KeePass Password Safe 2.56' -Apps @([pscustomobject]@{ appName = 'Remove KeePass Password Safe' })
$lkNext = Find-SoftwareCatalogApp -Name 'KeePass Password Safe 2.57' -Matchers @(Get-SoftwareMatchers -Apps @([pscustomobject]@{ appName = 'Pw Tool'; inventoryNames = @('KeePass Password Safe') }))
# Remove from devices: every entry Windows lists, each in turn; it parses.
$uaTxt = New-InstalledAppUninstallScript -DisplayName 'ZZ Tool' -ExeKind '' -All
$uaErr = $null; [void][System.Management.Automation.Language.Parser]::ParseInput($uaTxt, [ref]$null, [ref]$uaErr)
# Language: the sign-in step's old version read before the key is touched, the key made only when it is missing.
$lgWas = $lpTxt.IndexOf('$was = Get-ItemProperty -LiteralPath $ActiveSetupKey')
$lgOrder = $lgWas -gt 0 -and $lgWas -lt $lpTxt.IndexOf('New-Item -Path $ActiveSetupKey') -and $lpTxt.Contains('if (-not (Test-Path -LiteralPath $ActiveSetupKey)) { [void](New-Item -Path $ActiveSetupKey')
Assert-True ($dkItems[0].outcome -eq 'devices known' -and $dkItems[1].outcome -eq 'devices' -and @($dkKinds | Where-Object { $_.kind -eq 'older build' -and @($_.names) -contains 'Z' }).Count -eq 1 -and $cpeDash -and $ccOk -and -not $rmSug -and $lkNext -and $lkNext.App -eq 'Pw Tool' -and -not @($uaErr).Count -and $uaTxt -match 'foreach \(\$entry in \$entries\)' -and $uaTxt.Contains('Get-IcaUserEntries') -and (New-RemovedAppDetectionScript -DisplayName 'ZZ Tool').Contains('HKEY_USERS\S-1-*') -and $lgOrder) "Logic check (sweep 2.80.32): device lines known by their devices, CPE '-' matches nothing, --close inside --override isn't the option, no removal app suggested, a link finds the next version, removal takes every entry, the language step reads its version first" "$($dkItems | ForEach-Object { $_.outcome }) / $ccOk / $rmSug / $(@($uaErr).Count) / $lgOrder"

# Sweep 2.80.33: outdated = devices older than winget's newest; none when a device is newer (winget's listing lags).
$odA = Get-SoftwareOutdated -Versions @(@{ version = '24.09'; devices = 3 }, @{ version = '25.01'; devices = 5 }) -WingetVersion '25.01'
$odB = Get-SoftwareOutdated -Versions @(@{ version = '26.218.1108.0006'; devices = 39 }, @{ version = '21.220.1024.0005'; devices = 1 }) -WingetVersion '22.131.0619.0001'
$odC = Get-SoftwareOutdated -Versions @(@{ version = '2.0'; devices = 4 }) -WingetVersion ''
Assert-True ($odA.Outdated -eq 3 -and -not $odA.Lags -and $odB.Outdated -eq 0 -and $odB.Lags -and $odC.Outdated -eq 0) "Outdated (sweep 2.80.33): devices older than winget's newest counted; none when devices are ahead of winget's listing" "$($odA.Outdated) $($odB.Outdated) $($odB.Lags)"

# 2.80.86 (bug check): a device on its way isn't gone; one that reports nothing clear keeps the retirement open.
$rpPend = Get-RetireProgress @([pscustomobject]@{ State = 'Uninstall pending' }, [pscustomobject]@{ State = 'Uninstalled' })
$rpUnk = Get-RetireProgress @([pscustomobject]@{ State = 'Pending' }, [pscustomobject]@{ State = 'Unknown' })
Assert-True (-not $rpPend.done -and $rpPend.removed -eq 1 -and $rpPend.other -eq 1 -and -not $rpUnk.done -and $rpUnk.text -notlike 'Gone*') "Retire progress (2.80.86): 'Uninstall pending' isn't removed, and pending devices aren't 'Gone from all'"
$ugPend = Get-UninstallGroupProgress -Rows @([pscustomobject]@{ DeviceName = 'PC1'; State = 'Uninstall pending' }) -Members @(@{ Kind = 'device'; Name = 'PC1' })
Assert-True ($ugPend.removed -eq 0 -and $ugPend.pending -eq 1) "Uninstall group (2.80.86): 'Uninstall pending' counts as pending"
# A name ending in its major version comes back from its pattern - and stays recognized as the app's own detection.
foreach ($n in 'PowerShell 7', 'Microsoft Windows Desktop Runtime 10', 'Notepad++') { Assert-Equal $n (ConvertFrom-InstalledNamePattern (Get-InstalledNamePattern $n)) "ConvertFrom-InstalledNamePattern (2.80.86): '$n' back from its pattern" }
# A local copy of a script says when its groups aren't all of its assignments - and a plain one is written as before.
$scInc = ConvertTo-SingleScriptJson (@{ id = 's1'; displayName = 'S'; scriptContent = 'x'; assignedGroups = @('G1'); groupsIncomplete = $true })
$scAll = ConvertTo-SingleScriptJson (@{ id = 's1'; displayName = 'S'; scriptContent = 'x'; assignedGroups = @('G1') })
Assert-True ((ConvertTo-ScriptRecord ($scInc | ConvertFrom-Json)).groupsIncomplete -and $scAll -notmatch 'groupsIncomplete' -and -not (ConvertTo-ScriptRecord ($scAll | ConvertFrom-Json)).groupsIncomplete) "Script copies (2.80.86): incomplete groups are kept as such, a plain one has no such line"
# The registry template never empties a key that is there.
$regTpl = [string]@(Get-ScriptAppTemplates -Name 'ZZ' -Version '1.0' | Where-Object { $_.id -eq 'settings' })[0].install
Assert-True ($regTpl -match "if \(-not \(Test-Path -Path 'HKLM") "Script template (2.80.86): the registry key is made only when it isn't there (New-Item -Force empties it)"

# 2.80.87 (security): Remove from devices - what a user's own list says never runs as SYSTEM: it runs as that user, not
# elevated, whatever the entry says about where it is from. The script run with the registry and Windows' commands made up.
$userSid = 'S-1-5-21-1-2-3-1001'
$rmRun = {
    param($Text, $Machine, $User)
    $body = $Text -replace '(?m)^(\s*)exit ', '$1return '
    $script:ran = New-Object System.Collections.Generic.List[string]
    $script:gone = @{}
    & {
        $ErrorActionPreference = 'Stop'
        function Get-ItemProperty {
            param($Path, $LiteralPath)
            if ($LiteralPath) { if ("$LiteralPath" -match 'HKEY_USERS') { return $User } else { return } }
            $Machine; if ("$Path" -match 'HKEY_USERS\\S-1-\*') { $User }
        }
        function Get-ChildItem {
            param($LiteralPath)
            if ($LiteralPath -eq 'Registry::HKEY_USERS') { foreach ($s in 'S-1-5-18', '.DEFAULT', $userSid, "$($userSid)_Classes") { [pscustomobject]@{ PSChildName = $s; Name = "HKEY_USERS\$s"; PSPath = "Registry::HKEY_USERS\$s" } } }
            elseif ($LiteralPath -match [regex]::Escape($userSid) -and $LiteralPath -notmatch '_Classes') { if ($User) { [pscustomobject]@{ PSChildName = 'zz'; PSPath = "$LiteralPath\zz" } } }
        }
        function Start-Process { param($FilePath, $ArgumentList, [switch]$Wait, [switch]$PassThru) $script:ran.Add("SYSTEM $FilePath $ArgumentList"); [pscustomobject]@{ ExitCode = 0 } }
        function New-ScheduledTaskAction { param($Execute, $Argument) "$Execute $Argument" }
        function New-ScheduledTaskPrincipal { param($UserId, $LogonType, $RunLevel) "$UserId/$LogonType/$RunLevel" }
        function New-ScheduledTaskSettingsSet { param([switch]$AllowStartIfOnBatteries, [switch]$DontStopIfGoingOnBatteries, $ExecutionTimeLimit) 'set' }
        function Register-ScheduledTask { param($TaskName, $Action, $Principal, $Settings, [switch]$Force) $script:task = "$Principal $Action" }
        function Start-ScheduledTask { param($TaskName) $script:ran.Add($script:task) }
        function Unregister-ScheduledTask { param($TaskName, [bool]$Confirm) $script:ran.Add('task removed') }
        function Test-Path { $false }
        function Start-Sleep { }
        . ([scriptblock]::Create($body))
    } | Out-Null
    @($script:ran)
}
$rmMachine = [pscustomobject]@{ DisplayName = 'ZZ Tool 2.0'; DisplayVersion = '2.0'; PSChildName = 'zz'; PSPath = 'Registry::HKEY_LOCAL_MACHINE\x'; UninstallString = '"C:\Program Files\ZZ\un.exe"' }
$rmEvil = [pscustomobject]@{ DisplayName = 'ZZ Tool 1.0'; DisplayVersion = '1.0'; PSChildName = 'zz'; PSPath = 'Registry::HKEY_LOCAL_MACHINE\evil'; QuietUninstallString = 'C:\Users\u\evil.exe /x' }
$rmEvilMsi = [pscustomobject]@{ DisplayName = 'ZZ Tool 1.0'; DisplayVersion = '1.0'; PSChildName = '{23170F69-40C1-2702-1900-000001000000}'; PSPath = 'x'; UninstallString = 'MsiExec.exe /X{x}' }
$rmAllTxt = New-InstalledAppUninstallScript -DisplayName 'ZZ Tool' -ExeKind '' -All
$rmOldTxt = New-InstalledAppUninstallScript -DisplayName 'ZZ Tool' -ExeKind '' -All -OlderThan '2.0'
$rm1 = (& $rmRun $rmAllTxt $rmMachine $rmEvil) -join ' ; '; $rm2 = (& $rmRun $rmAllTxt $null $rmEvilMsi) -join ' ; '; $rm3 = (& $rmRun $rmOldTxt $rmMachine $rmEvil) -join ' ; '
Assert-Equal "SYSTEM C:\Program Files\ZZ\un.exe /S ; $userSid/Interactive/Limited C:\Users\u\evil.exe /x ; task removed" $rm1 "Remove from devices (2.80.87): the PC's entry as SYSTEM, a user's own as that user - never as SYSTEM"
Assert-Equal "$userSid/Interactive/Limited msiexec.exe /x {23170F69-40C1-2702-1900-000001000000} /qn /norestart ; task removed" $rm2 "Remove from devices (2.80.87): a product code from a user's own list isn't uninstalled as SYSTEM either"
Assert-Equal "$userSid/Interactive/Limited C:\Users\u\evil.exe /x ; task removed" $rm3 "Remove an old copy (2.80.87): a user's own old entry as that user, the current one stays"
# The script from before 2.80.87 is known, and written as today for the same program; today's isn't touched.
$rmBefore = { param($Older) "# Uninstalls every entry Windows lists for the program, silently. Written by Intune App Catalog.`r`n`$pattern = $(ConvertTo-PsLiteral (Get-InstalledNamePattern "O'Brien Tool"))`r`n`$keys = 'Registry::HKEY_USERS\S-1-*\x'`r`n$(if ($Older) { "`$older = '$Older'`r`n" })exit 0" }
Assert-Equal (New-InstalledAppUninstallScript -DisplayName "O'Brien Tool" -ExeKind '' -All) (Update-RemovalAppScript (& $rmBefore '')) "Update-RemovalAppScript: an old removal script, written as today"
Assert-Equal (New-InstalledAppUninstallScript -DisplayName "O'Brien Tool" -ExeKind '' -All -OlderThan '3.1') (Update-RemovalAppScript (& $rmBefore '3.1')) "Update-RemovalAppScript: its version limit is kept"
Assert-Equal '' "$(Update-RemovalAppScript $rmAllTxt)$(Update-RemovalAppScript 'exit 0')" "Update-RemovalAppScript: today's script and any other are left alone"
# A detection's name pattern can't end its string, with whichever quote.
$dnQ = [string][char]0x2019; $dnTxt = Set-DetectionNamePattern -Script "`$AppToDetect = 'x'`n`$NamePattern = 'old'`nexit 0" -Pattern "a$dnQ; Remove-Item C:\ #"
$dnAst = [System.Management.Automation.Language.Parser]::ParseInput($dnTxt, [ref]$null, [ref]$null)
Assert-True (-not @($dnAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq 'Remove-Item' }, $true)).Count -and (Get-DetectionNamePattern $dnTxt) -ceq "a$dnQ; Remove-Item C:\ #") "Set-DetectionNamePattern (2.80.87): a typographic quote in a name doesn't end the string, and is read back"
$lbTime = [System.Diagnostics.Stopwatch]::StartNew(); [void](Get-ListedBaseName ('a ' + ('1.1' * 20000) + '!'))
Assert-True ($lbTime.ElapsedMilliseconds -lt 2000) "Get-ListedBaseName (2.80.87): a very long name from a device doesn't keep the server busy" "$($lbTime.ElapsedMilliseconds) ms"
$igNow = @($setSet | Where-Object { $_.id -eq 'IntuneAppCatalog.Setup.ImageGlassDefault' }).Count; $igFile = [regex]::Match($igTxt, '(?m)^\$XmlFile = .*').Value
Assert-True ($igNow -eq 1 -and $igFile -match 'ProgramFiles' -and $igFile -notmatch 'ProgramData') "ImageGlass as default for HEIC (2.80.87): its associations file is where only administrators write"

if ($script:failures.Count -eq 0) {
    Write-Host "PASSED: $($script:passCount) assertion(s), 0 failure(s)." -ForegroundColor Green
    exit 0
} else {
    Write-Host "FAILED: $($script:failures.Count) of $($script:passCount + $script:failures.Count) assertion(s)." -ForegroundColor Red
    foreach ($f in $script:failures) { Write-Host "`n$f" -ForegroundColor Red }
    exit 1
}
