function Global:Get-IntuneCatalogDrift {
    # The three-way comparison of the catalog with Intune's apps that the
    # Intune link findings (Get-IntuneLinkFindings) are built from.
    param([array]$Apps, [array]$IntuneApps)

    $catalogByNormName = @{}
    $catalogByAppId = @{}
    # A managed app's pilot and superseded releases are its own apps in Intune, under other names - not drift.
    $releaseIds = @{}
    foreach ($app in $Apps) {
        $normName = ($app.appName.Trim() -replace '\s+', ' ')
        $catalogByNormName[$normName] = $true
        if ($app.appId) { $catalogByAppId[$app.appId] = $app }
        foreach ($r in @($app.releases)) {
            if ($r -and $r.appId) { $relKey = [string]$r.appId; $releaseIds[$relKey] = $true }
        }
        # An MSI app waiting to be retired (sweep 2.80.14): the app's own too, under its name until it is retired.
        if ($app.PSObject.Properties['lobToRetire'] -and [string]$app.lobToRetire) { $releaseIds[[string]$app.lobToRetire] = $true }
    }

    # Every ID actually live in Intune right now, for the third comparison
    # direction below - a catalog entry can only be flagged as genuinely
    # deleted if its own stored ID isn't in this set at all, not just
    # absent from a name-based lookup.
    # Any case (2.38.32): an App ID typed in capitals read as "not in Intune any more", with Clear App ID offered.
    $intuneIds = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($ia in $IntuneApps) { [void]$intuneIds.Add($ia.id) }

    $missing = New-Object System.Collections.Generic.List[object]
    $renamed = New-Object System.Collections.Generic.List[object]
    $duplicates = New-Object System.Collections.Generic.List[object]
    $notReleases = @($IntuneApps | Where-Object { $relId = [string]$_.id; -not $releaseIds.ContainsKey($relId) })
    foreach ($ia in $notReleases) {
        $normIntuneName = ($ia.displayName.Trim() -replace '\s+', ' ')
        if ($catalogByAppId.ContainsKey($ia.id)) {
            # Known App ID - check whether the catalog's name still matches
            $catalogApp = $catalogByAppId[$ia.id]
            $normCatalogName = ($catalogApp.appName.Trim() -replace '\s+', ' ')
            if ($normCatalogName -ne $normIntuneName) {
                $renamed.Add([pscustomobject]@{ IntuneName = $ia.displayName; CatalogName = $catalogApp.appName; Id = $ia.id })
            }
        }
        elseif (-not $catalogByNormName.ContainsKey($normIntuneName)) {
            $missing.Add($ia)
        }
        else {
            # 2.80.14: the name of a catalog app that is linked to another app in Intune - a second one (ImageGlass made again
            # as a dependency while the first stayed in Intune): it went unnoticed, and it kept failing on devices.
            # Sweep: only while the catalog's own app is in Intune (else this one is the app to link to), and not a web link.
            $linked = @($Apps | Where-Object { ($_.appName.Trim() -replace '\s+', ' ') -eq $normIntuneName -and $_.appId -and $_.appId -ne $ia.id -and $intuneIds.Contains([string]$_.appId) }) | Select-Object -First 1
            $isWeb = $ia.PSObject.Properties['@odata.type'] -and [string]$ia.'@odata.type' -match '(?i)webApp$'
            if ($linked -and -not $isWeb) { $duplicates.Add([pscustomobject]@{ Id = [string]$ia.id; Name = [string]$ia.displayName; CatalogName = [string]$linked.appName; CatalogId = [string]$linked.appId }) }
        }
    }

    # The third direction, walked from the CATALOG's own side rather than
    # Intune's - the two loops above only ever iterate Intune's app list,
    # so a catalog entry whose own stored App ID has been deleted from
    # Intune entirely (not renamed - genuinely gone, e.g. removed directly
    # in the portal, bypassing this tool) would never surface in either
    # "Not in catalog" or "Renamed in Intune", since neither of those
    # checks ever looks the other way.
    $deletedFromIntune = New-Object System.Collections.Generic.List[object]
    foreach ($app in $Apps) {
        if ($app.appId -and -not $intuneIds.Contains($app.appId)) {
            $deletedFromIntune.Add($app)
        }
    }

    return [pscustomobject]@{
        Missing           = $missing
        Renamed           = $renamed
        DeletedFromIntune = $deletedFromIntune
        Duplicates        = $duplicates
    }
}

function Global:Get-FriendlyAge {
    param([datetime]$Timestamp)

    $span = (Get-Date) - $Timestamp
    if ($span.TotalSeconds -lt 60) { return "just now" }
    if ($span.TotalMinutes -lt 60) { return "$([int]$span.TotalMinutes)m ago" }
    if ($span.TotalHours -lt 24) { return "$([int]$span.TotalHours)h ago" }
    return "$([int]$span.TotalDays)d ago"
}

function Global:Get-LastAuditSummary {
    param([string]$AppName)

    if (-not $Global:App.LastAuditResults.ContainsKey($AppName)) { return "Never audited" }
    $entry = $Global:App.LastAuditResults[$AppName]
    $checked = @($entry.Metadata, $entry.Groups, $entry.Dependencies, $entry.Unknown) | Where-Object { $null -ne $_ }
    $age = Get-FriendlyAge -Timestamp $entry.Timestamp

    if (@($checked | Where-Object { $_ -like "Failed*" }).Count -gt 0) { return "Check failed ($age)" }
    $issueCount = @($checked | Where-Object { $_ -ne "OK" }).Count
    if ($issueCount -eq 0) { return "OK ($age)" }
    return "$issueCount issue$(if ($issueCount -ne 1) { 's' }) ($age)"
}

function Global:ConvertTo-SupersedenceEntries {
    # Intune's relationship list for one app -> the catalog's supersedes
    # entries. Only "child" relationships are this app's own (it supersedes
    # the target); "parent" ones are other apps superseding this one.
    param($Relationships)
    return @(@($Relationships) | Where-Object {
        $_ -and ([string]$_.'@odata.type') -like '*mobileAppSupersedence' -and (-not [string]$_.targetType -or [string]$_.targetType -eq 'child')
    } | ForEach-Object {
        [pscustomobject]@{
            appId = [string]$_.targetId
            name  = [string]$_.targetDisplayName
            type  = if ([string]$_.supersedenceType -eq 'replace') { 'replace' } else { 'update' }
        }
    })
}

function Global:Format-SupersedenceSummary {
    # One line for a compare row or a confirmation: "Old App (update), ...".
    # "replace" is shown as what it does - the old app is uninstalled.
    param($Entries)
    $items = @(@($Entries) | Where-Object { $_ -and $_.appId })
    if ($items.Count -eq 0) { return "(none)" }
    return (@($items | Sort-Object { [string]$_.name } | ForEach-Object {
        $label = if ([string]$_.name) { [string]$_.name } else { [string]$_.appId }
        "$label ($(if ($_.type -eq 'replace') { 'replace - uninstalls it' } else { 'update' }))"
    }) -join ", ")
}

function Global:Get-SupersedenceCompareKey {
    # By App ID and type only - a renamed app in Intune is the same app.
    param($Entries)
    return ((@(@($Entries) | Where-Object { $_ -and $_.appId } | ForEach-Object { "$([string]$_.appId):$([string]$_.type)" }) | Sort-Object) -join "|")
}

function Global:Get-CatalogMetadataSimpleFields {
    return @(
        @{ Key = "description"; Label = "Description" }
        @{ Key = "publisher"; Label = "Publisher" }
        @{ Key = "owner"; Label = "Owner" }
        @{ Key = "developer"; Label = "Developer" }
        @{ Key = "informationUrl"; Label = "Information URL" }
        @{ Key = "privacyUrl"; Label = "Privacy URL" }
        @{ Key = "notes"; Label = "Notes" }
        # Unrecorded: skipped while the catalog entry doesn't have the
        # field at all ($null - it predates it), rather than every app
        # with a version or a featured flag in Intune showing as different
        # the first time it is checked. Pull or a save fills it in.
        @{ Key = "isFeatured"; Label = "Featured app"; Unrecorded = $true }
        # Win32Only fields below only exist as concepts on a win32LobApp -
        # Graph has no installCommandLine/architecture/requirements/
        # installExperience/returnCodes (or detection rules, handled
        # separately below) for any other app type, so it always reports
        # them blank/null for e.g. a "Microsoft Store app (new)" like
        # Company Portal. Comparing those against this tool's own Win32-
        # shaped local defaults (installTimeMinutes: 60,
        # deviceRestartBehavior: "basedOnReturnCode", ...) produced a
        # permanent, unfixable "N fields differ" on every single sync for
        # every non-Win32 app in the catalog - see Get-CatalogMetadataFieldDiffs's
        # own -OdataType gating.
        # displayVersion exists on win32LobApp, not on Store apps
        @{ Key = "appVersion"; Label = "App version"; Win32Only = $true; Unrecorded = $true }
        @{ Key = "installCommand"; Label = "Install command"; Win32Only = $true }
        @{ Key = "uninstallCommand"; Label = "Uninstall command"; Win32Only = $true }
        @{ Key = "architecture"; Label = "Architecture"; Win32Only = $true }
        @{ Key = "minDiskSpaceMB"; Label = "Disk space requirement"; Win32Only = $true }
        @{ Key = "minMemoryMB"; Label = "Memory requirement"; Win32Only = $true }
        @{ Key = "minProcessors"; Label = "Min. processors requirement"; Win32Only = $true }
        @{ Key = "minCpuSpeedMHz"; Label = "Min. CPU speed requirement"; Win32Only = $true }
        @{ Key = "installTimeMinutes"; Label = "Install time required"; Win32Only = $true }
        @{ Key = "deviceRestartBehavior"; Label = "Device restart behavior"; Win32Only = $true }
        @{ Key = "allowAvailableUninstall"; Label = "Allow available uninstall"; Win32Only = $true }
        # Compared (and kept in Pull) since 2.38.42 - before, a change in the portal was neither seen nor asked about,
        # and Pull replaced the catalog's silently. Compared by meaning (Get-MetadataCompareText).
        @{ Key = "installContext"; Label = "Install context"; Win32Only = $true; Unrecorded = $true }
        @{ Key = "minOSKey"; Label = "Minimum OS"; Win32Only = $true; Unrecorded = $true }
    )
}

function Global:Get-MetadataCompareText {
    <#
      Pure (2.38.42): a field's value the way it is compared - architectures in one order (the form posts them in
      page order, Intune lists them x86,x64,arm64), install context in any case, minimum OS keys in one spelling
      (W10_21H2, Windows10_21H2, v10_21H2, 21H2 are the same).
    #>
    param([string]$Key, [string]$Value)
    switch ($Key) {
        'architecture' { $t = @($Value -split '[,.\s]+' | ForEach-Object { $_.Trim().ToLowerInvariant() } | Where-Object { $_ }); return ((@('x86', 'x64', 'arm64') | Where-Object { $t -contains $_ }) + @($t | Where-Object { $_ -notin 'x86', 'x64', 'arm64' } | Sort-Object)) -join ',' }
        'installContext' { return $Value.Trim().ToLowerInvariant() }
        'minOSKey' {
            $v = $Value.Trim()
            if ($v -match '^(?i)(?:W|Windows)(10|11)_(.+)$') { $mj = $Matches[1]; $r = $Matches[2].ToUpperInvariant() }
            elseif ($v -match '^(?i)v10_(.+)$') { $mj = '10'; $r = $Matches[1].ToUpperInvariant() }
            elseif ($v -match '^(?i)(\d{4}|\d{2}H\d|2H20)$') { $mj = '10'; $r = $v.ToUpperInvariant() }
            else { return $v.ToUpperInvariant() }
            if ($r -eq '2H20') { $r = '20H2' }; if ($r -eq '0') { $r = '1607' }
            return "W$($mj)_$r"
        }
    }
    return $Value
}

function Global:Get-WingetIdFromInstallCommand {
    <#
      The Winget ID an install command is really installing, or "" when it
      is not installing one.

      An app imported from Intune has no Winget ID, because Intune has no
      such field - but the command line usually says. This tool's own
      Winget apps call "winget install --id Some.App", and commands of
      Winget-AutoUpdate's Winget-Install.ps1 (-AppIDs "Some.App", from
      before 2.19 or other tools) say the same thing another way.
      Reading it back turns an imported app that IS a Winget app into one
      the catalog knows is a Winget app, which is the difference between
      deploying it from the shared package and treating it as uncommon.

      Deliberately conservative. A command naming SEVERAL ids returns
      nothing: the catalog has one wingetId per app, and picking the first
      of three would quietly describe the app as something it is not.
      Guessing wrong here is worse than not guessing, because a wrong
      Winget ID is what a later deploy would install.
    #>
    param([string]$InstallCommand)

    if ([string]::IsNullOrWhiteSpace($InstallCommand)) { return "" }

    # -AppIDs "X" / -AppIDs 'X' / -AppIDs X, the Winget-AutoUpdate form.
    $appIdsMatch = [regex]::Match($InstallCommand, '(?i)-AppIDs\s+("([^"]+)"|''([^'']+)''|([^\s"'']+))')
    if ($appIdsMatch.Success) {
        $captured = @($appIdsMatch.Groups[2].Value, $appIdsMatch.Groups[3].Value, $appIdsMatch.Groups[4].Value) |
            Where-Object { $_ } | Select-Object -First 1
        return (Get-FirstWingetIdToken -Captured $captured)
    }

    # winget install --id X / -e --id X, the same intent without the
    # wrapper. "winget install X" with a bare package name is NOT matched:
    # that argument is a search term, which Winget resolves to whatever it
    # happens to find, and a search term is not an id.
    $wingetMatch = [regex]::Match($InstallCommand, '(?i)\bwinget\b[^\r\n]*?\s--id\s+("([^"]+)"|''([^'']+)''|([^\s"'']+))')
    if ($wingetMatch.Success) {
        $captured = @($wingetMatch.Groups[2].Value, $wingetMatch.Groups[3].Value, $wingetMatch.Groups[4].Value) |
            Where-Object { $_ } | Select-Object -First 1
        return (Get-FirstWingetIdToken -Captured $captured)
    }
    return ""
}

function Global:Get-FirstWingetIdToken {
    <#
      The Winget ID out of whatever was found after -AppIDs or --id.

      Quoting does not mean "this is all the ID". A real, live command
      reads -AppIDs "Adobe.Acrobat.Reader.64-bit --scope machine
      --override " - the extra arguments ride along inside the same quoted
      string, and taking the quoted string whole gave a "Winget ID" with
      spaces and switches in it. A Winget package identifier never
      contains a space, so the ID is the first token and the rest is
      arguments.

      Still nothing when the first token names several packages, and
      nothing when it is itself a switch - "-AppIDs --scope" is a command
      this function has no business having an opinion about.
    #>
    param([string]$Captured)

    if ([string]::IsNullOrWhiteSpace($Captured)) { return "" }
    $first = @($Captured.Trim() -split '\s+') | Where-Object { $_ } | Select-Object -First 1
    if (-not $first) { return "" }
    if ($first -match '[,;]') { return "" }
    if ($first.StartsWith('-')) { return "" }
    # Only what winget would accept as an ID (sweep 2.64.4): a command another admin set in Intune ("Foo%COMSPEC%") came
    # into the catalog as a Winget ID that every other path refuses.
    if ($first -notmatch '^[A-Za-z0-9][A-Za-z0-9._+\-]{0,127}$') { return "" }
    return $first
}

function Global:ConvertTo-CatalogMetadataFromFetch {
    <#
      A catalog "metadata" object from what Start-AppMetadataFetch returns.

      That fetch already reads the WHOLE app - commands, detection rule,
      requirements, install experience, dependencies - and the two places
      that add an app from Intune both threw all of it away and stored
      $null, leaving entries that had to be filled in by hand afterwards
      for information the tool had already been handed. Same Graph round
      trip either way; only the keeping was missing.

      The shape produced here is the one SyncMetadata.ps1 writes, field for
      field, because the catalog has one metadata shape and a second
      almost-identical one is how they drift. The fetch hands its fields
      back flat and PascalCase; the catalog stores them nested and camel.

      Architecture and minimum-OS follow the precedence Show-
      CreateInIntuneDialog's own auto-fetch already uses - allowed before
      applicable, the current Windows-release property before the legacy
      one - rather than a second opinion about the same two fields.
    #>
    param($Fetched)

    if (-not $Fetched) { return $null }

    $architecture = ""
    if ($Fetched.AllowedArchitectures -and $Fetched.AllowedArchitectures -ne "none") {
        $architecture = [string]$Fetched.AllowedArchitectures
    }
    elseif ($Fetched.ApplicableArchitectures -and $Fetched.ApplicableArchitectures -ne "none") {
        $architecture = [string]$Fetched.ApplicableArchitectures
    }

    # The live property wins; the legacy one is only a fallback for an app
    # never touched since Microsoft's switch. Stored raw - Get-Parsed
    # MinOsRelease is what turns either spelling into something comparable,
    # and it is the editor's job to match it to a dropdown entry.
    $minOsKey = if ($Fetched.MinimumSupportedWindowsRelease) { [string]$Fetched.MinimumSupportedWindowsRelease }
                elseif ($Fetched.MinOSPropertyName) { [string]$Fetched.MinOSPropertyName }
                else { "" }

    $returnCodes = @()
    if (@($Fetched.ReturnCodes).Count -gt 0) {
        $returnCodes = @(@($Fetched.ReturnCodes) | Where-Object { $_ } | ForEach-Object {
            [pscustomobject]@{ returnCode = $_.returnCode; type = $_.type }
        })
    }

    return [pscustomobject]@{
        description      = [string]$Fetched.Description
        publisher        = [string]$Fetched.Publisher
        owner            = [string]$Fetched.Owner
        developer        = [string]$Fetched.Developer
        informationUrl   = [string]$Fetched.InformationUrl
        privacyUrl       = [string]$Fetched.PrivacyInformationUrl
        notes            = [string]$Fetched.Notes
        appVersion       = [string]$Fetched.DisplayVersion
        isFeatured       = [bool]$Fetched.IsFeatured
        installCommand   = [string]$Fetched.InstallCommandLine
        uninstallCommand = [string]$Fetched.UninstallCommandLine
        architecture     = $architecture
        installContext   = [string]$Fetched.RunAsAccount
        minOSKey         = $minOsKey
        detectionRule    = $Fetched.DetectionRule
        dependencies     = @($Fetched.Dependencies)
        # $null when the relationships couldn't be read - not "none"
        supersedes       = $Fetched.Supersedence
        minDiskSpaceMB          = $Fetched.MinDiskSpaceMB
        minMemoryMB             = $Fetched.MinMemoryMB
        minProcessors           = $Fetched.MinProcessors
        minCpuSpeedMHz          = $Fetched.MinCpuSpeedMHz
        installTimeMinutes      = $Fetched.InstallTimeMinutes
        deviceRestartBehavior   = [string]$Fetched.DeviceRestartBehavior
        allowAvailableUninstall = $Fetched.AllowAvailableUninstall
        returnCodes             = $returnCodes
    }
}

function Global:Get-ComparableDetectionRule {
    <#
      A detection rule with the fields its own detection type does not use
      blanked out, for comparing local against live.

      The catalog stores every field the editor has a box for, whichever
      type is selected - switch a File rule from "version" to "exists" and
      the operator and value boxes keep what was in them. CreateApp.ps1
      does NOT send those two for "exists", because Intune has no such
      concept there, so the live app comes back without them. Comparing
      the two raw then reports a rule that differs on fields neither side
      can act on, over and over, with nothing the user can do about it:
      "Intune has no File_DetectionValue 1" for an app that was deployed
      from this very catalog seconds earlier.

      The conditions below mirror CreateApp.ps1's own send conditions
      exactly. If those ever change, these have to change with them - they
      are two halves of one rule about which fields a detection type uses.

      Comparison only. What is PERSISTED keeps every field, so switching
      the type back and forth in the editor doesn't silently discard what
      was typed.
    #>
    param($DetectionRule)

    if (-not $DetectionRule) { return $null }
    $comparable = $DetectionRule.PSObject.Copy()
    switch ([string]$DetectionRule.Type) {
        "Msi" {
            # CreateApp.ps1: productVersion is sent only alongside a real
            # operator.
            if (-not $DetectionRule.Msi_VersionOperator -or [string]$DetectionRule.Msi_VersionOperator -eq "notConfigured") {
                $comparable | Add-Member -NotePropertyName Msi_Version -NotePropertyValue "" -Force
            }
        }
        "File" {
            if (@("modifiedDate", "createdDate", "version", "sizeInMB") -notcontains [string]$DetectionRule.File_DetectionType) {
                $comparable | Add-Member -NotePropertyName File_Operator -NotePropertyValue "" -Force
                $comparable | Add-Member -NotePropertyName File_DetectionValue -NotePropertyValue "" -Force
            }
        }
        "Registry" {
            if (@("string", "integer", "version") -notcontains [string]$DetectionRule.Reg_DetectionType) {
                $comparable | Add-Member -NotePropertyName Reg_Operator -NotePropertyValue "" -Force
                $comparable | Add-Member -NotePropertyName Reg_DetectionValue -NotePropertyValue "" -Force
            }
        }
    }
    return $comparable
}

function Global:Get-CatalogMetadataFieldDiffs {
    # -OdataType is the live app's raw @odata.type (with or without the
    # "#microsoft.graph." prefix) - pass it whenever it's known (the bulk
    # "Pull metadata and groups from Intune..." flow always has it) so Win32Only fields are
    # skipped for a non-Win32 app instead of producing a permanent false
    # "N fields differ". Left blank/omitted, this assumes Win32 - the
    # right default for every OTHER caller (Test-AppHasCustomConfig, the
    # single-app auto-fetch), which only ever deal with apps this tool
    # itself deploys as win32LobApp.
    # -FirstOnly (2.38.22): only whether anything differs - stops at the first difference that isn't one of
    # -IgnoreFields (labels). The Apps list asks this for every app (Test-AppHasCustomConfig).
    param($Local, $Remote, [string]$OdataType = "", [switch]$FirstOnly, [string[]]$IgnoreFields = @())

    $diffs = New-Object System.Collections.Generic.List[object]
    if (-not $Local) { return $diffs.ToArray() }

    # The set of app types that decides whether this tool's Win32-shaped deploy flow applies to a given live
    # Intune app - types that behave like a Win32 app for the Win32Only
    # fields below.
    $win32LikeOdataTypes = @("win32LobApp", "win32CatalogApp", "windowsMobileMSI")
    $rawOdataType = $OdataType -replace '^#?microsoft\.graph\.', ''
    $isWin32 = (-not $rawOdataType) -or ($win32LikeOdataTypes -contains $rawOdataType)

    # These four fields use the same "0 = not required" convention the
    # editor's own "Requirements (0 = not required)" label documents -
    # Intune reports an unset requirement as blank/null, not 0, so a
    # local "0" and a live blank are the SAME thing (no requirement),
    # not a real difference worth flagging. Confirmed as a real false
    # positive live: memory/processors/CPU speed all showing local "0"
    # vs Intune "(blank)" as a 3-field diff for an app where nothing had
    # actually changed.
    $zeroEqualsBlankFields = @("minDiskSpaceMB", "minMemoryMB", "minProcessors", "minCpuSpeedMHz")

    foreach ($f in (Get-CatalogMetadataSimpleFields)) {
        if ($f.Win32Only -and -not $isWin32) { continue }
        if ($f.Unrecorded -and $null -eq $Local.($f.Key)) { continue }
        $localVal = [string]$Local.($f.Key)
        $remoteVal = [string]$Remote.($f.Key)
        # The same text is the same after any normalising - the usual case, without two function calls (2.38.22).
        if ($localVal -ceq $remoteVal) { continue }
        # Same "a line-ending/trailing-whitespace-only difference is not a
        # real change" normalization ConvertTo-DetectionRuleJson applies for
        # the detection script (confirmed live, WinMerge: Intune's own copy
        # of a script came back with a trailing `r`n where the local
        # catalog had a trailing `n). Notes/Install command/Uninstall
        # command are all Multiline textboxes just as capable of the same
        # CRLF-vs-LF round trip against Intune's own copy - applied to
        # every simple field here, not just those three, since it's a
        # no-op for a genuinely single-line value (no `r`n or trailing
        # whitespace to strip) and cheaper than maintaining a field-by-field
        # allowlist that's one rediscovery of this same bug away from
        # needing a third entry.
        $compareLocal = Get-MetadataCompareText -Key $f.Key -Value (ConvertTo-CanonicalLineEndings $localVal).TrimEnd()
        $compareRemote = Get-MetadataCompareText -Key $f.Key -Value (ConvertTo-CanonicalLineEndings $remoteVal).TrimEnd()
        # Not read from Intune (an older step, another app type): not a difference.
        if ($f.Key -in 'installContext', 'minOSKey' -and -not $compareRemote) { continue }
        if ($zeroEqualsBlankFields -contains $f.Key) {
            if ($compareLocal -eq "0") { $compareLocal = "" }
            if ($compareRemote -eq "0") { $compareRemote = "" }
        }
        # Case counts (sweep 2.78.0): /S and /s are other switches to an installer, and Changes to send saw the difference
        # while Checks and Pull didn't (Pull then took Intune's back without asking) - true/false in any case still match.
        $isBool = $compareLocal -in 'true', 'false' -and $compareRemote -in 'true', 'false'
        if ($(if ($isBool) { $compareLocal -ne $compareRemote } else { $compareLocal -cne $compareRemote })) {
            $diffs.Add([pscustomobject]@{ Field = $f.Label; Local = $localVal; Remote = $remoteVal })
            if ($FirstOnly -and $IgnoreFields -notcontains $f.Label) { return $diffs.ToArray() }
        }
    }

    # Detection rule and return codes are Win32Only concepts too, same
    # reasoning as above - skipped entirely for a non-Win32 app rather
    # than comparing against Intune's inherent blank/null for both.
    if ($isWin32) {
        # ConvertTo-Json is not used here - it's confirmed (see ConvertTo-DetectionRuleJson's
        # own comment) to sometimes silently return an empty result for certain inputs,
        # which made multi-line Script detection rules (e.g. winget apps) show up as a
        # spurious "Detection rule" diff on every sync even when nothing had changed.
        # Through Get-ComparableDetectionRule first - see its own note for
        # why a raw comparison reports a permanent difference on fields the
        # selected detection type does not use.
        $localDetSummary = if ($Local.detectionRule) { ConvertTo-DetectionRuleJson -DetectionRule (Get-ComparableDetectionRule -DetectionRule $Local.detectionRule) -IndentLevel 0 } else { "" }
        $remoteDetSummary = if ($Remote.detectionRule) { ConvertTo-DetectionRuleJson -DetectionRule (Get-ComparableDetectionRule -DetectionRule $Remote.detectionRule) -IndentLevel 0 } else { "" }
        if ($localDetSummary -cne $remoteDetSummary) {
            $diffs.Add([pscustomobject]@{ Field = "Detection rule"; Local = $localDetSummary; Remote = $remoteDetSummary })
            if ($FirstOnly) { return $diffs.ToArray() }
        }

        # No return codes in the catalog are sent as Intune's five defaults (2.38.42) - compared as those, not as "".
        $rcOf = { param($list) $l = @(@($list) | Where-Object { $_ }); if (-not $l.Count) { $l = @(Get-DefaultReturnCodes) }; (@($l | ForEach-Object { "$([int]$_.returnCode):$([string]$_.type)" }) | Sort-Object) -join ', ' }
        $localRcSummary = & $rcOf $Local.returnCodes
        $remoteRcSummary = & $rcOf $Remote.returnCodes
        if ($localRcSummary -ne $remoteRcSummary) {
            $diffs.Add([pscustomobject]@{ Field = "Return codes"; Local = $localRcSummary; Remote = $remoteRcSummary })
        }
    }

    # Supersedence (Win32 apps only). Skipped while the catalog never
    # recorded any ($null), and when the other side couldn't be read
    # ($null) - neither is a difference anyone can act on.
    if ($isWin32 -and $null -ne $Local.supersedes -and $null -ne $Remote.supersedes) {
        if ((Get-SupersedenceCompareKey $Local.supersedes) -ne (Get-SupersedenceCompareKey $Remote.supersedes)) {
            $diffs.Add([pscustomobject]@{ Field = "Supersedence"; Local = (Format-SupersedenceSummary $Local.supersedes); Remote = (Format-SupersedenceSummary $Remote.supersedes) })
        }
    }

    return $diffs.ToArray()
}

function Global:Set-ClearedFields {
    <#
      Pure apart from changing -New (2.38.34): which of the fields Intune keeps unless told otherwise were emptied on
      purpose between -Old and -New - added to New.clearedFields when one went from a value to empty, taken off when it
      has a value again. The next send empties them in Intune too. Used by the editor, batch edit and CSV import.
    #>
    param($Old, $New)
    if (-not $New) { return }
    $cleared = New-Object System.Collections.Generic.List[string]
    foreach ($c in @($(if ($null -ne $New.clearedFields) { $New.clearedFields } elseif ($Old) { $Old.clearedFields }))) { if ($c -and -not $cleared.Contains([string]$c)) { $cleared.Add([string]$c) } }
    foreach ($f in 'owner', 'developer', 'informationUrl', 'privacyUrl', 'notes', 'appVersion') {
        $was = [string]$(if ($Old) { $Old.$f }); $now = [string]$New.$f
        if ($now.Trim()) { [void]$cleared.Remove($f) }
        elseif ($was.Trim() -and -not $cleared.Contains($f)) { $cleared.Add($f) }
    }
    if ($New.PSObject.Properties['clearedFields']) { $New.clearedFields = @($cleared) } else { $New | Add-Member -NotePropertyName clearedFields -NotePropertyValue @($cleared) }
    # The content a Microsoft Store app or Microsoft 365 Apps gets from Microsoft (2.38.52): taken over in Intune only
    # once changed here (Get-OwnContentFields) - a description changed or emptied now is one of them from now on.
    $own = New-Object System.Collections.Generic.List[string]
    foreach ($c in @($(if ($null -ne $New.ownFields) { $New.ownFields } elseif ($Old) { $Old.ownFields }))) { if ($c -and -not $own.Contains([string]$c)) { $own.Add([string]$c) } }
    if ($Old) { foreach ($f in (Get-OwnContentFieldNames)) { if ((ConvertTo-CanonicalLineEndings ([string]$Old.$f)).Trim() -cne (ConvertTo-CanonicalLineEndings ([string]$New.$f)).Trim() -and -not $own.Contains($f)) { $own.Add($f) } } }
    if ($New.PSObject.Properties['ownFields']) { $New.ownFields = @($own) } else { $New | Add-Member -NotePropertyName ownFields -NotePropertyValue @($own) }
}

function Global:Get-OwnContentFieldNames {
    # Pure: the fields Microsoft fills in for its own app types (Store apps, Microsoft 365 Apps) - see Test-OwnContentField.
    return @('description', 'publisher', 'informationUrl', 'privacyUrl')
}

function Global:Test-OwnContentField {
    <#
      Pure (2.38.52): whether the catalog's -Field of -App goes to Intune and is compared with it. Always for Win32 apps;
      for a Microsoft Store app and Microsoft 365 Apps, the description, publisher and links come from Microsoft and
      are kept up there - only one changed in the catalog (metadata.ownFields) is taken over. Owner, developer,
      notes and Featured are the organisation's own and always go.
    #>
    param($App, [string]$Field)
    if ((Get-OwnContentFieldNames) -notcontains $Field) { return $true }
    $msOwn = [bool]$App.office -and -not ([string]$App.wingetId).Trim()
    if (-not $msOwn -and -not (Test-StoreProductId ([string]$App.wingetId))) { return $true }
    return (@($(if ($App.metadata) { $App.metadata.ownFields })) -contains $Field)
}

function Global:Get-MetadataLocalOnlyFields {
    <#
      Pure (2.52.0): the metadata fields that exist only in the catalog - never in Intune, never sent, not a change
      to compare with Intune: where a starter set app came from and its scripts' hash, the language app's choice, the
      fields a Store app has its own value for. One list, used wherever that matters (Pull keeps them, the sent
      fingerprint and the Intune comparison leave them out) - it was copied by hand in four places, and a Pull lost them.
    #>
    return @('starterId', 'starterScriptHash', 'languagePreset', 'languageKey', 'ownFields')
}

function Global:Copy-MetadataLocalOnlyFields {
    # Pure (2.52.0): -To (metadata taken from Intune) with -From's catalog-only fields - returned, -To is not changed.
    param($From, $To)
    $out = if ($To) { $To.PSObject.Copy() } else { [pscustomobject]@{} }
    if (-not $From) { return $out }
    foreach ($k in (Get-MetadataLocalOnlyFields)) {
        $v = if ($From -is [System.Collections.IDictionary]) { $From[$k] } elseif ($From.PSObject.Properties[$k]) { $From.$k } else { $null }
        if ($null -ne $v -and "$v" -ne '') { $out | Add-Member -NotePropertyName $k -NotePropertyValue $v -Force }
    }
    return $out
}

function Global:Merge-CatalogMetadata {
    param($Remote, $Local, [string[]]$KeepLocalFields)

    # What only the catalog has comes along whatever is taken from Intune (2.52.0).
    $merged = Copy-MetadataLocalOnlyFields -From $Local -To $Remote
    if (-not $Local -or @($KeepLocalFields).Count -eq 0) { return $merged }

    foreach ($f in (Get-CatalogMetadataSimpleFields)) {
        if ($KeepLocalFields -contains $f.Label) {
            $merged | Add-Member -NotePropertyName $f.Key -NotePropertyValue $Local.($f.Key) -Force
        }
    }
    if ($KeepLocalFields -contains "Detection rule") {
        $merged | Add-Member -NotePropertyName "detectionRule" -NotePropertyValue $Local.detectionRule -Force
    }
    if ($KeepLocalFields -contains "Return codes") {
        $merged | Add-Member -NotePropertyName "returnCodes" -NotePropertyValue $Local.returnCodes -Force
    }
    if ($KeepLocalFields -contains "Supersedence") {
        $merged | Add-Member -NotePropertyName "supersedes" -NotePropertyValue $Local.supersedes -Force
    }
    # Sweep 2.78.0: the catalog's dependencies kept - Pull asks about them now.
    if ($KeepLocalFields -contains "Dependencies") {
        $merged | Add-Member -NotePropertyName "dependencies" -NotePropertyValue @($Local.dependencies) -Force
    }
    # A kept field the catalog emptied on purpose stays marked (2.38.34) - else the next send left Intune's value.
    $keptCleared = New-Object System.Collections.Generic.List[string]
    foreach ($c in @(@($Local.clearedFields) | Where-Object { $_ -and -not ([string]$merged.$_).Trim() })) { $keptCleared.Add([string]$c) }
    # Kept empty where Intune has a value (2.38.42): marked too - else a send never empties it and the difference stays.
    foreach ($f in (Get-CatalogMetadataSimpleFields)) {
        if ($f.Key -in 'owner', 'developer', 'informationUrl', 'privacyUrl', 'notes', 'appVersion' -and $KeepLocalFields -contains $f.Label -and -not ([string]$Local.($f.Key)).Trim() -and ([string]$Remote.($f.Key)).Trim() -and -not $keptCleared.Contains($f.Key)) { $keptCleared.Add($f.Key) }
    }
    $keptCleared = $keptCleared.ToArray()
    $merged | Add-Member -NotePropertyName "clearedFields" -NotePropertyValue $keptCleared -Force
    return $merged
}

function Global:Get-GroupFieldDiffs {
    param($LocalApp, $RemoteResult)

    $diffs = New-Object System.Collections.Generic.List[object]
    if (-not $LocalApp -or -not $RemoteResult) { return $diffs.ToArray() }

    $fields = @(
        @{ Key = "requiredFor"; RemoteKey = "RequiredGroupNames"; Label = "Required for" }
        @{ Key = "availableFor"; RemoteKey = "AvailableGroupNames"; Label = "Available for" }
        @{ Key = "uninstallFor"; RemoteKey = "UninstallGroupNames"; Label = "Uninstall for" }
    )
    foreach ($f in $fields) {
        $localStr = (@($LocalApp.($f.Key)) | Sort-Object) -join ", "
        $remoteStr = (@($RemoteResult.($f.RemoteKey)) | Sort-Object) -join ", "
        if ($localStr -ne $remoteStr) {
            $diffs.Add([pscustomobject]@{ Field = $f.Label; Local = $localStr; Remote = $remoteStr })
        }
    }
    # 2.79.1: the exclusions and the assignment filter, when the reading step brought them (older ones didn't).
    # Only where either side assigns it at all (2.79.3): without an inclusion Intune holds neither - not a difference.
    $incl = { param($x) @(@($x) | Where-Object { $_ }).Count }
    $anyIncl = (& $incl $LocalApp.requiredFor) + (& $incl $LocalApp.availableFor) + (& $incl $LocalApp.uninstallFor) + (& $incl $RemoteResult.RequiredGroupNames) + (& $incl $RemoteResult.AvailableGroupNames) + (& $incl $RemoteResult.UninstallGroupNames)
    if ($anyIncl -and $RemoteResult.PSObject.Properties['ExcludeGroupNames']) {
        $localStr = (@(@($LocalApp.excludeFor) | Where-Object { $_ }) | Sort-Object) -join ", "
        $remoteStr = (@(@($RemoteResult.ExcludeGroupNames) | Where-Object { $_ }) | Sort-Object) -join ", "
        if ($localStr -ne $remoteStr) { $diffs.Add([pscustomobject]@{ Field = 'Excluded'; Local = $localStr; Remote = $remoteStr }) }
    }
    if ($anyIncl -and $RemoteResult.PSObject.Properties['FilterFetchOk'] -and $RemoteResult.FilterFetchOk) {
        $fText = { param($n, $m) $n = ([string]$n).Trim(); if (-not $n) { '' } else { "$n ($(if ([string]$m -eq 'exclude') { 'exclude' } else { 'include' }))" } }
        $localStr = & $fText $LocalApp.assignmentFilter $LocalApp.assignmentFilterMode
        $remoteStr = & $fText $RemoteResult.FilterName $RemoteResult.FilterMode
        if ($localStr -ne $remoteStr) { $diffs.Add([pscustomobject]@{ Field = 'Assignment filter'; Local = $localStr; Remote = $remoteStr }) }
    }
    return $diffs.ToArray()
}

function Global:Format-GroupFieldDiffs {
    # What a group difference says wherever it is shown - the audit's
    # Groups cell, Last Audit, the app editor. "1 differ: Available for"
    # was all any of them said, with both sides already in hand: you could
    # not tell whether the catalog or Intune was the one with groups in it,
    # which is the whole question when deciding between Pull and Push.
    # "OK" for no differences, so callers can store it as they did before.
    param($Diffs)
    $list = @($Diffs | Where-Object { $_ })
    if ($list.Count -eq 0) { return "OK" }
    $parts = foreach ($d in $list) {
        $localText = if ([string]$d.Local) { [string]$d.Local } else { "(none)" }
        $remoteText = if ([string]$d.Remote) { [string]$d.Remote } else { "(none)" }
        "$($d.Field) - catalog: $localText | Intune: $remoteText"
    }
    return "$($list.Count) differ: $($parts -join '; ')"
}

function Global:Test-AppIsUncommon {
    param($App)
    return [string]::IsNullOrWhiteSpace($App.wingetId)
}

function Global:Test-PackageRelativePath {
    <#
      Pure: whether a path is a safe file path inside an app's packages folder - relative, no '..' or '.' parts,
      no drive or UNC root, no characters Windows refuses, at most 20 levels and 400 characters. For uploaded
      folders and .zip entries (nothing may land outside the folder) and the chosen setup file.
    #>
    param([string]$Path)
    if (-not $Path -or $Path.Length -gt 400) { return $false }
    if ($Path -match '^[\\/]|^[A-Za-z]:|[\x00-\x1F<>:"|?*]') { return $false }
    $parts = @($Path -split '[\\/]')
    if ($parts.Count -gt 20) { return $false }
    foreach ($p in $parts) {
        if (-not $p -or $p -eq '.' -or $p -eq '..' -or $p.Trim() -ne $p -or $p.EndsWith('.')) { return $false }
        if ($p -match '^(?i:CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(\..*)?$') { return $false }
    }
    return $true
}

function Global:Test-IntuneLobMsiType {
    # Pure: whether an Intune app type (an @odata.type, with or without its prefix, or its friendly label) is the MSI line-of-business type.
    param([string]$Type)
    $t = ($Type -replace '^#?microsoft\.graph\.', '').Trim()
    return ($t -eq 'windowsMobileMSI' -or $t -eq 'Windows MSI line-of-business app')
}

function Global:Test-PackagedIntuneAppType {
    # Pure: an Intune app type this tool builds a package for - Win32, or an MSI line-of-business app (moved to Win32
    # when it's sent; Test-IntuneLobMsiType). Blank (not synced, not deployed) counts too.
    param([string]$Label)
    return (-not $Label -or $Label -eq 'Windows app (Win32)' -or (Test-IntuneLobMsiType $Label))
}

function Global:Get-FriendlyIntuneAppType {
    param([string]$ODataType)

    if (-not $ODataType) { return "" }
    $typeName = $ODataType -replace '^#?microsoft\.graph\.', ''

    $knownTypes = @{
        "win32LobApp"             = "Windows app (Win32)"
        "win32CatalogApp"         = "Windows app (Win32)"
        "officeSuiteApp"          = "Microsoft 365 Apps (Windows 10 and later)"
        "windowsMicrosoftEdgeApp" = "Microsoft Edge, version 77 and later"
        "windowsStoreApp"         = "Microsoft Store app (legacy)"
        "winGetApp"               = "Microsoft Store app (new)"
        "windowsUniversalAppX"    = "Microsoft Store app (legacy)"
        "windowsAppX"             = "Windows app package (.appx)"
        "windowsPhone81AppX"      = "Windows Phone app package (.appx)"
        "windowsWebApp"           = "Web link"
        "webApp"                  = "Web link"
        # Intune's own MSI type (an .msi uploaded as a line-of-business app) - not Win32: it can't be updated as one,
        # and Intune never gives the .msi back. Said so, so it isn't mistaken for a Win32 app (2.33.0).
        "windowsMobileMSI"        = "Windows MSI line-of-business app"
    }
    if ($knownTypes.ContainsKey($typeName)) { return $knownTypes[$typeName] }

    $spaced = $typeName -creplace '([a-z0-9])([A-Z])', '$1 $2'
    if ($spaced.Length -gt 0) { return $spaced.Substring(0,1).ToUpper() + $spaced.Substring(1) }
    return $spaced
}

function Global:Get-ParsedMinOsRelease {
    param([string]$RawValue)

    if (-not $RawValue) { return $null }
    if ($RawValue -match '^(?i)(?:W|Windows)(10|11)[_\s]?(.+)$') {
        return @{ Major = $Matches[1]; Release = $Matches[2].ToUpperInvariant() }
    }
    if ($RawValue -match '^(?i)v10_(.+)$') {
        # Same digit-swapped "20H2" quirk as the legacy property's own
        # v10_2H20.
        $release = $Matches[1].ToUpperInvariant()
        if ($release -eq "2H20") { $release = "20H2" }
        return @{ Major = "10"; Release = $release }
    }
    # No recognizable major-version marker at all (e.g. a bare "21H1",
    # observed live) - every release token seen without one so far
    # predates Windows 11 (which only exists from 21H2 onward), so
    # Windows 10 is a safe default rather than leaving it unlabeled.
    return @{ Major = "10"; Release = $RawValue.ToUpperInvariant() }
}

function Global:Get-FriendlyMinOsRelease {
    param([string]$RawValue)
    $parsed = Get-ParsedMinOsRelease -RawValue $RawValue
    if (-not $parsed) { return "" }
    return "Windows $($parsed.Major) $($parsed.Release)"
}

function Global:Get-SafeFileNameForApp {
    param([string]$Name)
    $safeName = $Name -replace '[<>:"/\\|?*\x00-\x1f]', ''
    $safeName = $safeName -replace '\s+', ' '
    $safeName = $safeName -replace '\s', '-'
    $safeName = $safeName -replace '[.-]+', '-'
    $safeName = $safeName.Trim('-')
    if ([string]::IsNullOrWhiteSpace($safeName)) { $safeName = "App" }
    # Windows' reserved device names can't be folder names (a folder "CON"
    # can't be created or deleted normally).
    if ($safeName -match '^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])$') { $safeName += "_" }
    return $safeName
}

function Global:Get-PackageFolderIndex {
    <#
      Every .intunewin under the packages folder, listed once, as
      @{ Root; ByName; ByFolder } - file name to full path, and folder to
      the files in it. Both are what Resolve-AppPackagePath asks about.

      It exists because that resolver used to walk the whole packages tree
      per app, and Update-Grid calls it per uncommon app on every rebuild -
      which includes every keystroke in the search box. Twenty uncommon
      apps meant twenty full recursive walks per keystroke.

      Keys are lower-cased because the Get-ChildItem -Filter this replaces
      matched case-insensitively, and a catalog app called "7-zip" must
      still find "7-Zip.intunewin".
    #>
    param([string]$Root)
    $index = @{ Root = $Root; ByName = @{}; ByFolder = @{} }
    if (-not $Root -or -not (Test-Path -LiteralPath $Root)) { return $index }
    foreach ($file in @(Get-ChildItem -LiteralPath $Root -Recurse -Filter '*.intunewin' -File -ErrorAction SilentlyContinue)) {
        $nameKey = $file.Name.ToLowerInvariant()
        if (-not $index.ByName.ContainsKey($nameKey)) { $index.ByName[$nameKey] = $file.FullName }
        $folderKey = ([string]$file.DirectoryName).ToLowerInvariant()
        if (-not $index.ByFolder.ContainsKey($folderKey)) {
            $index.ByFolder[$folderKey] = New-Object System.Collections.Generic.List[string]
        }
        $index.ByFolder[$folderKey].Add($file.FullName)
    }
    return $index
}

function Global:Resolve-AppPackagePath {
    # -Index: a Get-PackageFolderIndex built once by a caller resolving
    # many apps at a time. Without it this builds its own, so a single
    # call still behaves exactly as it always did.
    #
    # -PackagePath: this app's stored override, when it has one. It wins
    # over everything below, because somebody pointed at it deliberately
    # and a prediction should not argue with that. A path that no longer
    # exists is reported as not found rather than silently falling back -
    # quietly deploying a different package than the one named would be
    # the worst outcome available.
    param([string]$AppName, [bool]$Uncommon, $Index, [string]$PackagePath)

    if (-not [string]::IsNullOrWhiteSpace($PackagePath)) {
        $chosen = $PackagePath.Trim()
        if (Test-Path -LiteralPath $chosen -PathType Leaf) { return @{ Path = $chosen; Found = $true } }
        if (Test-Path -LiteralPath $chosen -PathType Container) {
            # A folder is allowed because that is how people think about
            # it - "the package is in here" - and how the build output is
            # shaped. One file in it is unambiguous; more than one is the
            # same refusal to guess as below.
            $inFolder = @(Get-ChildItem -LiteralPath $chosen -Filter '*.intunewin' -File -ErrorAction SilentlyContinue)
            if ($inFolder.Count -eq 1) { return @{ Path = $inFolder[0].FullName; Found = $true } }
            return @{ Path = $chosen; Found = $false }
        }
        return @{ Path = $chosen; Found = $false }
    }

    if (-not $Uncommon) {
        # The expected location, or wherever an older install left one -
        # Get-SharedPackagePath does both, and remembers the expensive
        # half. This used to repeat that search itself, so a catalog with
        # no init.intunewin walked the whole app folder twice per app.
        $initPath = Get-SharedPackagePath
        return @{ Path = $initPath; Found = (Test-Path -LiteralPath $initPath) }
    }

    $safeName = Get-SafeFileNameForApp -Name $AppName
    $uncommonRoot = Get-AppFolder -Kind Packages
    $packageIndex = if ($Index -and $Index.Root -eq $uncommonRoot) { $Index } else { Get-PackageFolderIndex -Root $uncommonRoot }
    if (Test-Path -LiteralPath $uncommonRoot) {
        # Its own folder's package first (2.38.59): the index below matches names without case, and on Linux a second
        # folder spelled with other capitals ("APM-System2" beside "apm-system2") could hand over that one's package.
        $direct = Join-Path (Join-Path $uncommonRoot $safeName) "$safeName.intunewin"
        if (Test-Path -LiteralPath $direct -PathType Leaf) { return @{ Path = $direct; Found = $true } }
        $wantedName = "$safeName.intunewin".ToLowerInvariant()
        if ($packageIndex.ByName.ContainsKey($wantedName)) {
            return @{ Path = $packageIndex.ByName[$wantedName]; Found = $true }
        }

        # The .intunewin file itself doesn't always end up named after the
        # app the way this tool's own packaging step names it - a file
        # someone packaged with a different tool (or a raw win32 content
        # prep utility) commonly keeps the SOURCE installer's own name
        # instead (e.g. "OpenXMLSDKV25.intunewin" for "Open XML SDK 2.5
        # for Microsoft Office"). The FOLDER, though, is still reliably
        # this app's own - it's this same $safeName, created by whatever
        # put the package there. So: if that expected folder exists and
        # holds exactly one .intunewin file, that's this app's package,
        # regardless of what it's actually called. More than one is
        # ambiguous (which one's real?) - falls through to "not found"
        # rather than guessing wrong.
        $expectedFolder = (Join-Path $uncommonRoot $safeName).ToLowerInvariant()
        if ($packageIndex.ByFolder.ContainsKey($expectedFolder)) {
            $filesInFolder = @($packageIndex.ByFolder[$expectedFolder])
            if ($filesInFolder.Count -eq 1) { return @{ Path = $filesInFolder[0]; Found = $true } }
        }
    }
    # Not found under the predicted name - still return the guess so the
    # dialog can show it (crossed out / flagged) alongside a Browse button.
    return @{ Path = (Join-Path $uncommonRoot "$safeName\$safeName.intunewin"); Found = $false }
}

function Global:Find-DependencyCycle {
    <#
      Pure (2.80.19): a circle among the catalog's dependencies - "A -> B -> A" - or ''. -Apps: the catalog; -Changed: the
      dependencies some apps get now (name -> list), in place of theirs. Intune can't install a circle (each waits for the
      other): saved, it was refused only by Intune, at the send.
    #>
    param([object[]]$Apps, [hashtable]$Changed = @{})
    $deps = @{}
    foreach ($a in @($Apps)) { if ($a -and $a.appName) { $deps[([string]$a.appName).ToLowerInvariant()] = @(@($(if ($a.metadata) { $a.metadata.dependencies })) | Where-Object { $_ } | ForEach-Object { [string]$_ }) } }
    $label = @{}; foreach ($a in @($Apps)) { if ($a -and $a.appName) { $label[([string]$a.appName).ToLowerInvariant()] = [string]$a.appName } }
    foreach ($k in @($Changed.Keys)) { $deps[([string]$k).ToLowerInvariant()] = @(@($Changed[$k]) | Where-Object { $_ } | ForEach-Object { [string]$_ }); if (-not $label.ContainsKey(([string]$k).ToLowerInvariant())) { $label[([string]$k).ToLowerInvariant()] = [string]$k } }
    $state = @{}
    $path = New-Object System.Collections.Generic.List[string]
    $res = @{ found = $null }
    $visit = $null
    $visit = {
        param([string]$n)
        if ($res.found) { return }
        $state[$n] = 1; $path.Add($n)
        foreach ($d in @($deps[$n])) {
            $dl = ([string]$d).ToLowerInvariant()
            if ($state[$dl] -eq 1) { $i = $path.IndexOf($dl); $res.found = @($path[$i..($path.Count - 1)]) + $dl; return }
            if (-not $state[$dl] -and $deps.ContainsKey($dl)) { & $visit $dl; if ($res.found) { return } }
        }
        $state[$n] = 2; $path.RemoveAt($path.Count - 1)
    }
    foreach ($n in @($deps.Keys | Sort-Object)) { if (-not $state[$n]) { & $visit $n }; if ($res.found) { break } }
    if (-not $res.found) { return '' }
    return (@($res.found | ForEach-Object { if ($label.ContainsKey($_)) { $label[$_] } else { $_ } }) -join ' -> ')
}

function Global:Get-DependencyOrderedApps {
    param($Apps)

    $byName = @{}
    foreach ($a in $Apps) { $byName[$a.appName] = $a }
    $namesInBatch = $byName.Keys

    # Only dependencies that are THEMSELVES part of this batch are tracked -
    # a dependency that's already deployed (has its own App ID) or simply
    # wasn't selected for this run doesn't need to be waited on here; its
    # App ID gets resolved separately at actual create time regardless.
    $remainingDeps = @{}
    foreach ($a in $Apps) {
        # A set that ignores case: "dep" and "Dep" are the same app (as -contains says), and removing one is cheap
        # (a scriptblock predicate per pair took Checks from seconds to 44 s for 500 apps on Windows PowerShell 5.1).
        $depsInBatch = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
        foreach ($depName in @($a.metadata.dependencies)) {
            if ($namesInBatch -contains $depName) { [void]$depsInBatch.Add([string]$depName) }
        }
        $remainingDeps[$a.appName] = $depsInBatch
    }

    $ordered = New-Object System.Collections.Generic.List[object]
    $remainingNames = New-Object System.Collections.Generic.List[string]
    foreach ($a in $Apps) { $remainingNames.Add($a.appName) }

    while ($remainingNames.Count -gt 0) {
        $readyName = $null
        foreach ($name in $remainingNames) {
            if ($remainingDeps[$name].Count -eq 0) { $readyName = $name; break }
        }
        if (-not $readyName) {
            # Nothing left is ready - a circular dependency among whatever
            # remains. Added in their original order rather than failing
            # outright, so the caller can still show and warn about exactly
            # which apps are involved instead of aborting with nothing.
            foreach ($name in $remainingNames) { $ordered.Add($byName[$name]) }
            return [pscustomobject]@{ Ordered = $ordered.ToArray(); CircularNames = @($remainingNames) }
        }

        $ordered.Add($byName[$readyName])
        [void]$remainingNames.Remove($readyName)
        # Case doesn't matter (the sets ignore it): a dependency typed "dep" for the app "Dep" isn't a circle.
        foreach ($name in $remainingNames) {
            [void]$remainingDeps[$name].Remove($readyName)
        }
    }

    return [pscustomobject]@{ Ordered = $ordered.ToArray(); CircularNames = @() }
}

function Global:Get-NormalizedInstallTimeMinutes {
    <#
      "Install time required" as Intune will actually store it.

      Confirmed against a live tenant: Intune keeps this value in steps of
      5 minutes - send 61 and reading the app back gives 60. Sending the
      raw number therefore left the catalog saying 61 while Intune said
      60, which the audit and the Deploy dialog's drift check then reported
      as a difference on every single run. Snapping here, before anything
      is sent, keeps both sides equal.

      Also clamps to 5..1440 minutes: Microsoft documents 1440 (a day) as
      the maximum, and 0 would mean "give up immediately".
    #>
    param($Minutes)
    $value = 0
    if (-not [int]::TryParse("$Minutes".Trim(), [ref]$value)) { return $null }
    if ($value -le 0) { return 5 }
    if ($value -gt 1440) { return 1440 }
    $rounded = [int]([Math]::Round($value / 5.0, [System.MidpointRounding]::AwayFromZero) * 5)
    if ($rounded -lt 5) { $rounded = 5 }
    if ($rounded -gt 1440) { $rounded = 1440 }
    return $rounded
}

function Global:ConvertTo-TemplateAppRecord {
    <#
      The same app with everything that ties it to ONE tenant removed:
      the App ID, and the type/version Intune itself reported. Everything
      that was actual work - the name, Winget ID, groups, metadata - stays.

      That's what makes a catalog reusable as a starting point: in another
      tenant (or after the Intune apps are gone) these entries deploy as
      new apps instead of pointing at IDs that don't exist there.
    #>
    param($App)
    return [pscustomobject]@{
        appId            = ""
        appName          = [string]$App.appName
        wingetId         = [string]$App.wingetId
        intuneAppType    = ""
        intuneAppVersion = ""
        # Where the package is on disk isn't tied to a tenant - it stays.
        packagePath      = [string]$App.packagePath
        requiredFor      = @($App.requiredFor)
        availableFor     = @($App.availableFor)
        uninstallFor     = @($App.uninstallFor)
        excludeFor       = @($App.excludeFor)
        assignmentFilter     = [string]$App.assignmentFilter
        assignmentFilterMode = [string]$App.assignmentFilterMode
        notifications    = [string]$App.notifications
        icon             = $App.icon
        # Managed stays; its releases are this tenant's apps - dropped.
        managedUpdates   = [bool]$App.managedUpdates
        releaseRule      = $App.releaseRule
        detectedName     = [string]$App.detectedName
        cpe              = [string]$App.cpe
        inventoryNames   = @($App.inventoryNames)
        autoRelease      = [bool]$App.autoRelease
        downloadUrl      = [string]$App.downloadUrl
        watchWinget      = [string]$App.watchWinget
        office           = $App.office
        releases         = @()
        metadata         = $App.metadata
    }
}

function Global:Get-FactoryAppSettings {
    <#
      The defaults this app ships with, as an object shaped exactly like
      $Global:App.DefaultAppSettings.

      One definition: app start and resetting to the built-in defaults
      both use it, so the two can't drift apart.

      A fresh object every call - the caller edits what it gets back, and
      a shared one would mean editing the factory settings themselves.
    #>
    return [pscustomobject]@{
        Architecture             = "x64"
        InstallContext           = "System"
        # Newest Windows 10 release, not Windows 11 - a sensible default
        # shouldn't silently require Windows 11 for every new app.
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
        # The app(s) every OTHER app defaults to depending on, when an app
        # by that name exists in the catalog - an empty array means "no
        # default dependencies".
        DefaultDependencyAppNames = @()
        # How a Winget app's generated install and uninstall commands run
        # winget: "Managed" pinned to the App version, "Winget" the newest.
        # New Winget apps: a pinned version, new ones released through the pilot groups (managed updates).
        WingetInstallMethod      = "Managed"
        # Who owns apps in Intune (Owner field) - filled into new apps and Fill in details; empty: none.
        DefaultOwner             = ""
    }
}

function Global:ConvertTo-PsLiteral {
    <#
      Pure: -Text as a whole single-quoted PowerShell string, for scripts this
      app writes (detection, uninstall, templates, test scripts): every kind
      of single quote doubled - PowerShell also ends a string on U+2018 to
      U+201B - and line breaks and other control characters removed, so a
      name from an installer can't end the string or a comment line. Double
      quotes stay (a command line needs them).
    #>
    param([string]$Text)
    return "'" + ((([string]$Text) -replace '[\x00-\x1f\x7f]', '') -replace "['\u2018\u2019\u201A\u201B]", '$0$0') + "'"
}

function Global:Get-TextLineDiff {
    <#
      Pure (2.38.98): what changed between two texts, line by line - for
      showing a script's changes before they are taken. @{ Rows; Added;
      Removed; Same }. Rows: @{ op = '+' | '-' | ' ' | '~'; text; old; new }
      ('~' is unchanged lines left out, text says how many; old/new are line
      numbers). -Context lines of unchanged text are kept around each change.
      Longest common subsequence; texts over -MaxLines lines are compared as
      wholly replaced.
    #>
    param([string]$Old, [string]$New, [int]$Context = 3, [int]$MaxLines = 4000)
    $split = { param($t) if ([string]::IsNullOrEmpty($t)) { ,@() } else { ,@(([string]$t -replace "`r`n", "`n" -replace "`r", "`n") -replace "`n\z", '' -split "`n") } }
    $a = & $split $Old; $b = & $split $New
    $n = $a.Count; $m = $b.Count
    $ops = New-Object System.Collections.Generic.List[object]
    if ($n -gt $MaxLines -or $m -gt $MaxLines) {
        for ($i = 0; $i -lt $n; $i++) { $ops.Add(@{ op = '-'; text = $a[$i]; old = $i + 1; new = $null }) }
        for ($j = 0; $j -lt $m; $j++) { $ops.Add(@{ op = '+'; text = $b[$j]; old = $null; new = $j + 1 }) }
    }
    else {
        # Lengths of the longest common tails, then one walk from the start.
        # One flat array, row by row (cell i,j at i*w+j): Windows PowerShell 5.1 can't read "$L[$i, $j]" inside a method call.
        $w = $m + 1
        $L = New-Object 'int[]' (($n + 1) * $w)
        for ($i = $n - 1; $i -ge 0; $i--) {
            for ($j = $m - 1; $j -ge 0; $j--) {
                if ($a[$i] -ceq $b[$j]) { $L[$i * $w + $j] = $L[($i + 1) * $w + $j + 1] + 1 }
                else { $down = $L[($i + 1) * $w + $j]; $right = $L[$i * $w + $j + 1]; $L[$i * $w + $j] = if ($down -ge $right) { $down } else { $right } }
            }
        }
        $i = 0; $j = 0
        while ($i -lt $n -or $j -lt $m) {
            if ($i -lt $n -and $j -lt $m -and $a[$i] -ceq $b[$j]) { $ops.Add(@{ op = ' '; text = $a[$i]; old = $i + 1; new = $j + 1 }); $i++; $j++; continue }
            $down = if ($i -lt $n) { $L[($i + 1) * $w + $j] } else { -1 }
            $right = if ($j -lt $m) { $L[$i * $w + $j + 1] } else { -1 }
            # Removed before added, as diffs read.
            if ($i -lt $n -and ($j -ge $m -or $down -ge $right)) { $ops.Add(@{ op = '-'; text = $a[$i]; old = $i + 1; new = $null }); $i++ }
            else { $ops.Add(@{ op = '+'; text = $b[$j]; old = $null; new = $j + 1 }); $j++ }
        }
    }
    $added = @($ops | Where-Object { $_.op -eq '+' }).Count; $removed = @($ops | Where-Object { $_.op -eq '-' }).Count
    # Unchanged lines further than -Context from any change: left out, said how many.
    $keep = New-Object 'bool[]' $ops.Count
    for ($k = 0; $k -lt $ops.Count; $k++) { if ($ops[$k].op -ne ' ') { for ($c = [Math]::Max(0, $k - $Context); $c -le [Math]::Min($ops.Count - 1, $k + $Context); $c++) { $keep[$c] = $true } } }
    $rows = New-Object System.Collections.Generic.List[object]
    $skip = 0
    for ($k = 0; $k -lt $ops.Count; $k++) {
        if ($keep[$k]) { if ($skip) { $rows.Add(@{ op = '~'; text = "$skip unchanged line$(if ($skip -ne 1) { 's' })"; old = $null; new = $null }); $skip = 0 }; $rows.Add($ops[$k]) }
        else { $skip++ }
    }
    if ($skip) { $rows.Add(@{ op = '~'; text = "$skip unchanged line$(if ($skip -ne 1) { 's' })"; old = $null; new = $null }) }
    return @{ Rows = $rows.ToArray(); Added = $added; Removed = $removed; Same = ($added + $removed -eq 0) }
}

function Global:Test-InventoryVersionOlder {
    <#
      Pure (2.38.97): is a version Intune's inventory reports for a device
      older than the app's current one? Windows' list often has fewer parts
      than winget's version (TreeSize Free: "4.8.1" for 4.8.1.610) - a
      version whose parts are all the current one's first parts is the same
      version, not an older one - when it has three parts at least (2.38.103):
      Notepad++ 8.6 lists itself as "8.6", an older version than 8.6.1.
    #>
    param([string]$Version, [string]$Current)
    $v = ([string]$Version).Trim(); $c = ([string]$Current).Trim()
    if (-not $v -or -not $c -or (Compare-AppVersionText $v $c) -ne 1) { return $false }
    $pv = @($v -replace '^[vV](?=\d)', '' -split '\.'); $pc = @($c -replace '^[vV](?=\d)', '' -split '\.')
    if ($pv.Count -ge 3 -and $pv.Count -lt $pc.Count -and -not @($pv | Where-Object { $_ -notmatch '^\d+$' }).Count) {
        $same = $true
        for ($i = 0; $i -lt $pv.Count; $i++) { if ([string]$pv[$i].TrimStart('0') -ne [string]$pc[$i].TrimStart('0')) { $same = $false; break } }
        if ($same) { return $false }
    }
    return $true
}

function Global:Get-InventoryVersionKey {
    # Pure (2.46.0): one key for versions that are the same - "v15.60.3", "15.60.3" and "15.60.3.0" - leading v and
    # trailing ".0" parts dropped; '' for a version that isn't numbers and dots ("Unknown", "latest", "1.0-beta").
    param([string]$Version)
    $v = ([string]$Version).Trim() -replace '^[vV](?=\d)', ''
    if ($v -notmatch '^\d+(\.\d+)*$') { return '' }
    $p = [System.Collections.Generic.List[string]]@($v -split '\.' | ForEach-Object { $t = $_.TrimStart('0'); if ($t) { $t } else { '0' } })
    while ($p.Count -gt 1 -and $p[$p.Count - 1] -eq '0') { $p.RemoveAt($p.Count - 1) }
    return ($p -join '.')
}

function Global:Get-InventoryVersionState {
    <#
      Pure (2.46.0): a version on devices against the one they should have - current | older | newer, '' when either
      isn't a plain version (numbers and dots) and can't be judged. Fewer parts the same is the same version both ways:
      "4.8.1" listed for 4.8.1.610 (as Test-InventoryVersionOlder, three parts at least), and a catalog's "2024.1" for
      devices on 2024.1.0.1234 (two parts at least).
    #>
    param([string]$Version, [string]$Reference)
    $kv = Get-InventoryVersionKey $Version; $kr = Get-InventoryVersionKey $Reference
    if (-not $kv -or -not $kr) { return '' }
    if ($kv -eq $kr) { return 'current' }
    $pv = @($kv -split '\.'); $pr = @($kr -split '\.')
    # Fewer parts as written, not after the trailing ".0" were dropped (sweep 2.48.1): "4.8.1.0" is four parts - older than 4.8.1.610.
    $nv = @((([string]$Version).Trim() -replace '^[vV](?=\d)', '') -split '\.').Count; $nr = @((([string]$Reference).Trim() -replace '^[vV](?=\d)', '') -split '\.').Count
    $prefix = { param($short, $long) for ($i = 0; $i -lt $short.Count; $i++) { if ($short[$i] -ne $long[$i]) { return $false } }; $true }
    if ($pv.Count -lt $pr.Count -and $nv -lt $nr -and $pv.Count -ge 3 -and (& $prefix $pv $pr)) { return 'current' }
    if ($pr.Count -lt $pv.Count -and $nr -lt $nv -and $pr.Count -ge 2 -and (& $prefix $pr $pv)) { return 'current' }
    $c = Compare-AppVersionText $kr $kv
    if ($c -eq 1) { return 'newer' } elseif ($c -eq -1) { return 'older' } elseif ($c -eq 0) { return 'current' } else { return '' }
}

function Global:Get-InventoryNameSuggestions {
    <#
      Pure (2.49.0): when Intune's inventory has nothing under an app's name, the names it does have that look like
      the app - most of the words of the app's name (or all of its winget package's name) found in them, ranked by how many
      devices have them. "Adobe Acrobat Reader (64-bit)" -> "Adobe Acrobat (64-bit)"; "Notepad++" -> "Notepad++ (64-bit
      x64)". Versions and architectures in a name don't count as words. @(@{ name; devices }), at most -Max.
    #>
    param($Entries, [string]$AppName, [string]$WingetId, [int]$Max = 5)
    $noise = @('x64', 'x86', 'arm64', '64', '32', 'bit', '64-bit', '32-bit', 'the', 'for', 'and', 'by', 'version', 'edition', 'app', 'apps', 'windows', 'win')
    $words = {
        param([string]$t)
        @(([string]$t).ToLowerInvariant() -split '[^a-z0-9+#]+' | Where-Object { $_ -and $_.Length -ge 2 -and $_ -notmatch '^\d+$' -and $noise -notcontains $_ } | Select-Object -Unique)
    }
    $want = @(& $words $AppName)
    # A number the app's name has (2.80.70: "Microsoft 365 Copilot", "Office 2016") - not a version - must be there too:
    # "Microsoft.Copilot", another app, was offered for Microsoft 365 Copilot.
    $mustNum = @([regex]::Matches([string]$AppName, '(?<![\d.])\d{3,}(?![\d.])') | ForEach-Object { $_.Value } | Select-Object -Unique)
    $pkg = @(if ($WingetId -match '\.') { & $words ((([string]$WingetId) -split '\.' | Select-Object -Skip 1) -join ' ') })
    if (-not $want.Count -and -not $pkg.Count) { return @() }
    $by = @{}
    foreach ($e in @($Entries)) {
        if (-not $e -or -not [string]$e.displayName) { continue }
        $n = ([string]$e.displayName).Trim()
        $have = @(& $words $n)
        # Most of the app's words (two of three: "Acrobat Reader" is installed as "Adobe Acrobat"), or all of its package's.
        $appShare = if ($want.Count) { @($want | Where-Object { $have -contains $_ }).Count / $want.Count } else { 0 }
        $hitPkg = $pkg.Count -and -not @($pkg | Where-Object { $have -notcontains $_ }).Count
        if ($appShare -lt 0.6 -and -not $hitPkg) { continue }
        if (-not $hitPkg -and @($mustNum | Where-Object { $n -notmatch "(?<![\d.])$_(?![\d.])" }).Count) { continue }
        $score = [Math]::Max($appShare, $(if ($hitPkg) { 1 } else { 0 }))
        if (-not $by.ContainsKey($n)) { $by[$n] = @{ devices = 0; score = $score } }
        $by[$n].devices += [int]$e.deviceCount
    }
    # 2.80.82: one program under several names - "Mozilla Firefox (x64 de)", "Mozilla Firefox 72.0.2 (x64 de)" (older
    # Firefox had its version in the name) - is offered once, as the name they share ("Mozilla Firefox"): as a name on
    # devices it finds every one of them, the old versions too. Not when that name loses a number the app needs (Office
    # 2016 and 2019 aren't one), nor most of the app's words.
    $baseOf = { param([string]$t) ([regex]::Replace($t, '(\s+(((version|ver\.?)\s*)?v?\d[\w.\-]*|\([^)]*\)))+\s*$', '')).Trim() }
    $groups = @{}
    foreach ($n in @($by.Keys)) { $b = & $baseOf $n; if ($b -and $b -ne $n) { if (-not $groups.ContainsKey($b)) { $groups[$b] = @() }; $groups[$b] += $n } }
    foreach ($b in @($groups.Keys)) {
        $names = @($groups[$b]); if ($by.ContainsKey($b)) { $names += $b }
        if (@($names | Select-Object -Unique).Count -lt 2) { continue }
        $have = @(& $words $b)
        $appShare = if ($want.Count) { @($want | Where-Object { $have -contains $_ }).Count / $want.Count } else { 0 }
        $hitPkg = $pkg.Count -and -not @($pkg | Where-Object { $have -notcontains $_ }).Count
        if ($appShare -lt 0.6 -and -not $hitPkg) { continue }
        if (@($mustNum | Where-Object { $b -notmatch "(?<![\d.])$_(?![\d.])" }).Count) { continue }
        $sum = 0; $best = 0
        foreach ($n in @($names | Select-Object -Unique)) { $sum += [int]$by[$n].devices; $best = [Math]::Max($best, [double]$by[$n].score); $by.Remove($n) }
        $by[$b] = @{ devices = $sum; score = $best }
    }
    return @($by.Keys | Sort-Object @{ Expression = { $by[$_].score }; Descending = $true }, @{ Expression = { $by[$_].devices }; Descending = $true }, @{ Expression = { $_.Length } } | Select-Object -First $Max | ForEach-Object { [ordered]@{ name = $_; devices = $by[$_].devices } })
}

function Global:Get-IsoWeekText {
    # Pure (2.64.0): the ISO 8601 week of -Date as "2026-W50" - the week's Thursday says its year (Windows PowerShell 5.1
    # has no ISOWeek class, and -UFormat %G/%V isn't in it either).
    param([datetime]$Date)
    $day = [int]$Date.DayOfWeek; if ($day -eq 0) { $day = 7 }
    $thu = $Date.Date.AddDays(4 - $day)
    return ('{0}-W{1:00}' -f $thu.Year, ([math]::Floor(($thu.DayOfYear - 1) / 7) + 1))
}

function Global:Get-WingetManifestDisplayNames {
    <#
      Pure (2.63.3): the names winget's installer manifest says Windows lists the app under (AppsAndFeaturesEntries'
      DisplayName, for the whole manifest and per installer) - "Adobe.Acrobat.Reader.64-bit" installs as "Adobe Acrobat
      (64-bit)". Each once, in the manifest's order.
    #>
    param($Manifest)
    $names = New-Object System.Collections.Generic.List[string]
    $add = { param($entries) foreach ($e in @($entries)) { $n = if ($e) { ([string]$e.DisplayName).Trim() } else { '' }; if ($n -and $n.Length -le 100 -and -not ($names -contains $n)) { $names.Add($n) } } }
    if ($Manifest) {
        & $add $Manifest.AppsAndFeaturesEntries
        foreach ($i in @($Manifest.Installers)) { if ($i) { & $add $i.AppsAndFeaturesEntries } }
    }
    return @($names)
}

function Global:Get-InventoryVersionSummary {
    <#
      Pure (2.46.0): what Intune's inventory (detectedApps) says is on devices for one app - the versions, how often
      each was found, and how each compares with -Reference (the version devices should have, if one is known).
      -Entries: detectedApps rows (displayName, version, deviceCount, id). -Name: the app's name on devices; only rows
      whose name is it (Get-InstalledNamePattern; -LanguageSuffix also " - en-us", as Microsoft 365 Apps lists itself)
      count - "<name> Helper" is another product, listed in -Others so a wrong name is easy to spot. The same version
      under several spellings ("15.60.3", "15.60.3.0", "v15.60.3") or names is one row.
      Returns @{ Rows = @(@{ version; devices; ids; names; state }); Devices; Others }; state: Get-InventoryVersionState.
      Rows: newest first, then versions that aren't plain numbers, then "(no version)".
    #>
    param([object[]]$Entries, [string]$Name, [string]$Reference, [switch]$LanguageSuffix)
    $same = Get-InstalledNamePattern $Name
    if ($LanguageSuffix) { $same = $same -replace '\\s\*\$$', '(\s+-\s+[a-zA-Z]{2,3}(-[a-zA-Z0-9]{2,8})*)?\s*$' }
    $byVer = [ordered]@{}; $others = @{}
    foreach ($e in @($Entries | Where-Object { $_ })) {
        $dn = ([string]$e.displayName).Trim()
        if ($dn -notmatch $same) { if ($dn) { $others[$dn] = [int]$others[$dn] + [int]$e.deviceCount }; continue }
        $v = ([string]$e.version).Trim(); if (-not $v) { $v = '(no version)' }
        $key = Get-InventoryVersionKey $v; if (-not $key) { $key = "text:$v" }
        if (-not $byVer.Contains($key)) { $byVer[$key] = @{ version = $v; devices = 0; ids = New-Object System.Collections.Generic.List[string]; names = New-Object System.Collections.Generic.List[string] } }
        $byVer[$key].devices += [int]$e.deviceCount
        if ([string]$e.id) { $byVer[$key].ids.Add([string]$e.id) }
        if (-not $byVer[$key].names.Contains($dn)) { $byVer[$key].names.Add($dn) }
    }
    $rows = @(foreach ($k in @($byVer.Keys)) {
            $r = $byVer[$k]
            [ordered]@{ version = $r.version; devices = [int]$r.devices; ids = @($r.ids); names = @($r.names); state = $(if ($r.version -eq '(no version)') { '' } else { Get-InventoryVersionState $r.version $Reference }); key = [string]$k }
        })
    $plain = @($rows | Where-Object { $_.key -notlike 'text:*' })
    $sorted = New-Object System.Collections.Generic.List[object]
    foreach ($r in $plain) {
        $i = 0
        while ($i -lt $sorted.Count -and (Compare-AppVersionText $sorted[$i].key $r.key) -ne 1) { $i++ }
        $sorted.Insert($i, $r)
    }
    foreach ($r in @($rows | Where-Object { $_.key -like 'text:*' -and $_.version -ne '(no version)' })) { $sorted.Add($r) }
    foreach ($r in @($rows | Where-Object { $_.version -eq '(no version)' })) { $sorted.Add($r) }
    foreach ($r in $sorted) { $r.Remove('key') }
    return @{ Rows = $sorted.ToArray(); Devices = [int](($rows | ForEach-Object { $_.devices } | Measure-Object -Sum).Sum); Others = @($others.Keys | Sort-Object | ForEach-Object { [ordered]@{ name = $_; devices = $others[$_] } }) }
}

function Global:Get-InstalledNamePattern {
    # Pure: a regex for a product's name as Windows lists it - the name itself, or followed by a version ("2.1", "v2.1",
    # "Version 2.1" - 2.38.18) or "(x64)" - not "<name> Meeting Add-in", another product.
    param([string]$Name)
    # Letters outside ASCII as \uXXXX (2.38.34): the pattern lands in a script Windows PowerShell may read in the ANSI
    # code page, where a letter like N-tilde (UTF-8 C3 91) ends a quoted string.
    $esc = [regex]::Replace([regex]::Escape(([string]$Name).Trim()), '[^\x00-\x7F]', { param($c) '\u{0:X4}' -f [int][char]$c.Value })
    # Any words in parentheses (sweep 2.74.0: 2.73.0 took only architecture and edition words - "(German)", "(Preview)",
    # "(en-US)", "(x86_64)" were missed and a device's app not found); scripts written by 2.73.x keep theirs.
    # A name that ends in its major version (2.80.65: "Microsoft Windows Desktop Runtime 10", learned so for one major of
    # programs installed side by side) - the rest of the version straight after it: "... 10.0.16 (x64)", not "... 11.0.1".
    $more = if (([string]$Name).Trim() -match '\s\d+$') { '(\.\d[\w.\-]*)?' } else { '' }
    return '^' + $esc + $more + '(\s+((version|ver\.?)\s*)?(v?\d[\w.\-]*|\([^)]*\)))*\s*$'
}

function Global:Get-StarterAutoUpdate {
    <#
      Pure (2.80.67): what the nightly run does with a starter app whose scripts aren't this version's (-Current $false) -
      @{ Do = update|say|none; Why }: 'update' puts the newer scripts in, builds and sends them; 'say' tells why not.
      -WingetVersion: a newer version winget has of the package it watches (its minimum version raised) - else this
      version's newer scripts (often a fix). Never when they were changed here (or may have been), the switch is off, it
      isn't in Intune yet, or outside the release window.
    #>
    # -WingetUnknown (sweep 2.80.68): it watches -Watch, but winget's version isn't known here - the scripts this version
    # would write carry no minimum version: left alone.
    param([bool]$Current, $Edited, [string]$WingetVersion, [string]$Watch, [bool]$Auto, [bool]$InIntune, [bool]$WindowOpen, [string]$WindowReason = '', [switch]$WingetUnknown)
    if ($Current) { return @{ Do = 'none'; Why = '' } }
    if ($WingetUnknown) { return @{ Do = 'say'; Why = "winget's version of $Watch isn't known here yet - its scripts are left as they are (Check winget for new versions, then Update scripts)." } }
    $why = if ($WingetVersion) { "winget has $WingetVersion of $Watch" } else { 'this version of the app ships newer scripts for it' }
    if ($Edited -ne $false) { return @{ Do = 'say'; Why = "$why - its scripts $(if ($Edited) { 'were changed here' } else { 'may have been changed here (added before that was kept)' }), so they aren't updated by itself: Update scripts (its page) shows what changes, then Send to Intune." } }
    if (-not $Auto) { return @{ Do = 'say'; Why = "$why - Update scripts and Send to Intune$(if ($WingetVersion) { ', so devices with an older one update' }) (or turn on Settings > Releases > Nightly run > Keep starter apps' scripts current)." } }
    if (-not $InIntune) { return @{ Do = 'say'; Why = "$why - it isn't in Intune yet: Update scripts, then send it." } }
    if (-not $WindowOpen) { return @{ Do = 'say'; Why = "$why - its scripts are updated and sent in the release window: $WindowReason." } }
    return @{ Do = 'update'; Why = $why }
}

function Global:Get-ListedNameWithoutVersion {
    # Pure (2.80.70): a listed name without the version written at its end - "KeePass Password Safe 2.61" is "KeePass
    # Password Safe" - Software shows one program with its versions, not one row per version. Nothing else is taken off
    # ("(x64)", "(64-bit)", a year): those can be other programs.
    param([string]$Name)
    $n = ([string]$Name).Trim()
    $b = ($n -replace '\s+v?\d+(\.\d+)+[a-z]?\s*$', '').Trim()
    if ($b) { return $b } else { return $n }
}

function Global:Get-ListedMajorName {
    <#
      Pure (2.80.65): the name on devices to learn for a catalog app from the name Windows lists (-Listed, with its
      version) - without the version (Get-ListedBaseName), but with its major version when the app's own name has that
      number: ".NET 10 Desktop Runtime" listed as "Microsoft Windows Desktop Runtime 10.0.16 (x64)" is "Microsoft Windows
      Desktop Runtime 10". Programs installed side by side (.NET, Java, Python ...) are one product per major - without
      it, .NET 11 would count as .NET 10 (installed, its detection satisfied). -AppVersion: when -Listed has no version
      (a name kept without it), the catalog's version gives the major.
    #>
    param([string]$AppName, [string]$Listed, [string]$AppVersion = '')
    $base = Get-ListedBaseName $Listed
    $rest = ([string]$Listed).Trim()
    $major = if ($rest.Length -gt $base.Length -and $rest.StartsWith($base, [StringComparison]::OrdinalIgnoreCase)) { [regex]::Match($rest.Substring($base.Length), '^\s*-?\s*v?(\d+)\.').Groups[1].Value } else { '' }
    if (-not $major -and $AppVersion) { $major = [regex]::Match([string]$AppVersion, '^\s*v?(\d+)\.').Groups[1].Value }
    if (-not $major) { return $base }
    # Only a number the app's name says (".NET 10", "Java 21") - and not one the listed name has already ("SQL Server 2008").
    if ([string]$AppName -notmatch "(^|[^\w.])$major([^\w.]|$)" -or $base -match "(^|\D)$major(\D|$)") { return $base }
    return "$base $major"
}

function Global:ConvertTo-PsSingleQuotedContent {
    <#
      Pure: text made safe to put between single quotes in PowerShell code
      that runs somewhere else - every kind of single quote doubled, which
      includes the typographic ones (U+2018 to U+201B) PowerShell also ends a
      string on, and the characters that would break the command line it
      sits in (double quote, line breaks) removed. Used for the Winget ID in
      the generated install, uninstall and detection scripts, which run as
      SYSTEM on every targeted device.
    #>
    param([string]$Text)
    if ($null -eq $Text) { return '' }
    $clean = $Text -replace '["\r\n\x00-\x1f]', ''
    return ($clean -replace "['\u2018\u2019\u201A\u201B]", '$0$0')
}

function Global:Get-CreateAppTemplates {
    param([string]$WingetId, [bool]$Uncommon, [string]$Method)

    if (-not $Uncommon -and $WingetId) {
        if (-not $Method) { $Method = [string]$Global:App.DefaultAppSettings.WingetInstallMethod }
        # Winget-AutoUpdate is no longer generated (2.19).
        if ($Method -eq 'WAU') { $Method = 'Winget' }
        $commands = Get-WingetCommandLines -WingetId $WingetId -Method $Method -InstallContext ([string]$Global:App.DefaultAppSettings.InstallContext)
        $install = $commands.Install
        $uninstall = $commands.Uninstall
        $detection = @"
`$AppToDetect = '$(ConvertTo-PsSingleQuotedContent $WingetId)'

Function Get-WingetCmd {
    `$WingetCmd = `$null
    try {
        `$WingetInfo = (Get-Item "`$env:ProgramFiles\WindowsApps\Microsoft.DesktopAppInstaller_*_8wekyb3d8bbwe\winget.exe").VersionInfo | Sort-Object -Property FileVersionRaw
        `$WingetCmd = `$WingetInfo[-1].FileName
    }
    catch {
        if (Test-Path "`$env:LocalAppData\Microsoft\WindowsApps\Microsoft.DesktopAppInstaller_8wekyb3d8bbwe\winget.exe") {
            `$WingetCmd = "`$env:LocalAppData\Microsoft\WindowsApps\Microsoft.DesktopAppInstaller_8wekyb3d8bbwe\winget.exe"
        }
    }
    return `$WingetCmd
}

`$winget   = Get-WingetCmd
`$JsonFile = "`$env:TEMP\InstalledApps-`$([guid]::NewGuid().ToString('N')).json"
& `$Winget export -o `$JsonFile --accept-source-agreements | Out-Null
`$Json     = Get-Content `$JsonFile -Raw | ConvertFrom-Json
`$Packages = `$Json.Sources.Packages
Remove-Item `$JsonFile -Force
`$Apps = `$Packages | Where-Object { `$_.PackageIdentifier -eq `$AppToDetect }
if (`$Apps) { return "Installed!" }
"@
        return @{ Install = $install; Uninstall = $uninstall; Detection = $detection }
    }
    else {
        $install = "%SystemRoot%\sysnative\WindowsPowerShell\v1.0\powershell.exe -ExecutionPolicy Bypass -NoProfile -File install.ps1"
        $uninstall = "%SystemRoot%\sysnative\WindowsPowerShell\v1.0\powershell.exe -ExecutionPolicy Bypass -NoProfile -File uninstall.ps1"
        return @{ Install = $install; Uninstall = $uninstall; Detection = "" }
    }
}

function Global:ConvertTo-WingetOptionText {
    <#
      Pure: an app's extra winget install options, checked and written the
      one way the generated install command carries them -
      @{ Ok; Options; Error }. Options is '' for none, else e.g.
      "--override '/S' --architecture 'x64'".

      They end up in the install command that runs as SYSTEM on every
      targeted device, so only these winget install options are taken, each
      once: --override and --custom (the installer's own switches),
      --architecture, --locale and --installer-type. Values are plain ASCII
      without the characters that could leave the quoting or the command
      line (double quotes, backtick, $, %, ;, &, |, <, >, ^, line breaks);
      a single quote is doubled. Anything else is refused, never cleaned up.
      Input values can be in double or single quotes, or one bare word.
    #>
    param([string]$Text)
    $t = ([string]$Text).Trim()
    if (-not $t) { return @{ Ok = $true; Options = ''; Error = '' } }
    # Intune takes install commands up to 1024 characters; the generated one leaves room for about 200 more.
    if ($t.Length -gt 200) { return @{ Ok = $false; Options = ''; Error = 'The extra winget options are too long (200 characters at most - Intune takes install commands up to 1024).' } }
    $allowed = [ordered]@{
        '--override' = '^[A-Za-z0-9 _\-./\\:=+,@()\[\]{}!#~'']{1,180}$'
        '--custom' = '^[A-Za-z0-9 _\-./\\:=+,@()\[\]{}!#~'']{1,180}$'
        '--architecture' = '^(?i:x86|x64|arm|arm64|neutral)$'
        '--locale' = '^[A-Za-z]{2,3}(-[A-Za-z0-9]{2,8}){0,3}$'
        '--installer-type' = '^(?i:msi|msix|appx|exe|inno|nullsoft|wix|burn|portable|zip)$'
        # 2.80.27: not winget's - the programs closed before winget runs (process names without .exe, comma between):
        # an update over a running program failed (NetExtender exit code 15) or left the old version (VLC).
        '--close' = '^[A-Za-z0-9._\-]{1,40}( ?, ?[A-Za-z0-9._\-]{1,40}){0,9}$'
    }
    $seen = [ordered]@{}
    $i = 0
    while ($i -lt $t.Length) {
        if ([char]::IsWhiteSpace($t[$i])) { $i++; continue }
        $m = [regex]::Match($t.Substring($i), '(?i)^(--[a-z][a-z\-]*)(?:\s+|=|$)')
        if (-not $m.Success) { return @{ Ok = $false; Options = ''; Error = "Extra winget options: '$($t.Substring($i).Split(' ')[0])' isn't an option (they start with --, e.g. --override `"/S`")." } }
        $name = $m.Groups[1].Value.ToLowerInvariant()
        if (-not $allowed.Contains($name)) { return @{ Ok = $false; Options = ''; Error = "Extra winget options: $name isn't taken - only $(@($allowed.Keys) -join ', ')." } }
        if ($seen.Contains($name)) { return @{ Ok = $false; Options = ''; Error = "Extra winget options: $name is there twice." } }
        $i += $m.Length
        while ($i -lt $t.Length -and [char]::IsWhiteSpace($t[$i])) { $i++ }
        if ($i -ge $t.Length) { return @{ Ok = $false; Options = ''; Error = "Extra winget options: $name has no value." } }
        $value = ''
        if ($t[$i] -eq '"') {
            $end = $t.IndexOf('"', $i + 1)
            if ($end -lt 0) { return @{ Ok = $false; Options = ''; Error = "Extra winget options: the value of $name has no closing double quote." } }
            $value = $t.Substring($i + 1, $end - $i - 1); $i = $end + 1
        }
        elseif ($t[$i] -eq "'") {
            $sb = New-Object System.Text.StringBuilder
            $j = $i + 1; $closed = $false
            while ($j -lt $t.Length) {
                if ($t[$j] -eq "'") { if ($j + 1 -lt $t.Length -and $t[$j + 1] -eq "'") { [void]$sb.Append("'"); $j += 2; continue }; $closed = $true; break }
                [void]$sb.Append($t[$j]); $j++
            }
            if (-not $closed) { return @{ Ok = $false; Options = ''; Error = "Extra winget options: the value of $name has no closing single quote." } }
            $value = $sb.ToString(); $i = $j + 1
        }
        else {
            $end = $i
            while ($end -lt $t.Length -and -not [char]::IsWhiteSpace($t[$end])) { $end++ }
            $value = $t.Substring($i, $end - $i); $i = $end
        }
        if ($i -lt $t.Length -and -not [char]::IsWhiteSpace($t[$i])) { return @{ Ok = $false; Options = ''; Error = "Extra winget options: put a space after the value of $name." } }
        $value = $value.Trim()
        if ($value -cnotmatch $allowed[$name]) {
            $why = if ($name -in '--override', '--custom') { "plain letters, digits, spaces and / \ - _ . : = + , @ ( ) [ ] { } ! # ~ ' - no double quotes, backtick, `$, %, ;, &, |, <, > or ^" } else { 'not a value winget knows' }
            return @{ Ok = $false; Options = ''; Error = "Extra winget options: the value of $name isn't allowed ($why)." }
        }
        $seen[$name] = $value
    }
    $parts = foreach ($k in $seen.Keys) { "$k '$($seen[$k].Replace("'", "''"))'" }
    # Values (sweep 2.80.32): each option's value as read - "--close" taken from here, not found again in the joined text
    # (where an --override value holding "--close 'x'" was taken for it).
    return @{ Ok = $true; Options = (@($parts) -join ' '); Error = ''; Values = $seen }
}

function Global:Get-WingetCommandOptions {
    <#
      Pure: the extra winget options a generated install command carries
      ('' when none) - read back from the command, so they stay through a
      new pinned version, a new Winget ID or another install context. Only
      options in the exact checked form count (ConvertTo-WingetOptionText).
    #>
    param([string]$InstallCommand)
    $m = [regex]::Match([string]$InstallCommand, ' --accept-source-agreements (--.+); exit \$LASTEXITCODE"$')
    $winget = ''
    if ($m.Success) { $o = ConvertTo-WingetOptionText $m.Groups[1].Value; if ($o.Ok -and $o.Options -ceq $m.Groups[1].Value) { $winget = $o.Options } }
    # The programs closed first (2.80.27, --close) - read back from the front of the command.
    $c = [regex]::Match([string]$InstallCommand, '-Command "Get-Process -Name ((?:''[A-Za-z0-9._\-]+'',?)+) -ea 0 \| Stop-Process -Force -ea 0; ')
    if (-not $c.Success) { return $winget }
    $names = @([regex]::Matches($c.Groups[1].Value, "'([^']+)'") | ForEach-Object { $_.Groups[1].Value })
    $all = ConvertTo-WingetOptionText ((@($winget, "--close '$($names -join ',')'") | Where-Object { $_ }) -join ' ')
    if ($all.Ok) { return $all.Options }
    return $winget
}

function Global:Get-WingetCommandLines {
    <#
      The install and uninstall command lines for a Winget app.

      "Managed" pins -Version; "Winget" (also what anything else falls back
      to) installs the newest. Both call winget.exe itself: under SYSTEM it isn't on PATH, so the command finds
      it in the App Installer package folder first, and falls back to plain
      "winget" for a user install, which can't list that folder.
    #>
    param([string]$WingetId, [string]$Method, [string]$InstallContext, [string]$Version,
        # The form before 2.17 (no waiting for winget) - only to recognise commands generated then.
        [switch]$Legacy,
        # The form of 2.17-2.21 (System context also looked for winget.exe on PATH) - only to recognise commands generated then.
        [switch]$PathFallback,
        # The form of 2.17-2.50 (winget.exe found was taken as working) - only to recognise commands generated then.
        [switch]$Before251,
        # Extra winget install options (2.25), as ConvertTo-WingetOptionText writes them - added to the install command only.
        [string]$Options)

    $ps = "%SystemRoot%\sysnative\WindowsPowerShell\v1.0\powershell.exe -ExecutionPolicy Bypass -NoProfile"
    # The ID ends up in code and command lines that run as SYSTEM on the
    # devices - escaped for its single quotes, and anything that would close
    # the surrounding double quotes removed (see ConvertTo-PsSingleQuotedContent).
    # A backslash never belongs in a winget ID - and one at the end would escape the closing quote of the WAU form.
    $WingetId = (ConvertTo-PsSingleQuotedContent $WingetId).Replace('\', '')
    # "Managed": winget itself, pinned to -Version - a release of exactly that
    # version (Get-ManagedWingetDetection checks for it or newer). Without a
    # version yet it is the plain winget form.
    $pin = ""
    if ($Method -eq "Managed") {
        $Method = "Winget"
        if ($Version -and (Test-ReleaseVersionText $Version)) { $pin = " --version '$(ConvertTo-PsSingleQuotedContent $Version)'" }
    }
    # "WAU" is only asked for to recognise commands of Winget-AutoUpdate's
    # Winget-Install.ps1 (before 2.19), so they can be switched to managed
    # updates - it is never generated for an app any more.
    # Checked again here: whatever reaches this point runs as SYSTEM on the devices.
    $opts = ''; $close = ''
    if ($Options) {
        $o = ConvertTo-WingetOptionText $Options
        if (-not $o.Ok) { throw $o.Error }
        # --close (2.80.27) isn't winget's: the programs it names are stopped first, in front of everything else; the
        # rest go to winget as they are.
        if ($o.Values -and $o.Values.Contains('--close')) {
            $names = @(([string]$o.Values['--close']) -split '\s*,\s*' | Where-Object { $_ })
            $close = 'Get-Process -Name ' + (@($names | ForEach-Object { "'$_'" }) -join ',') + ' -ea 0 | Stop-Process -Force -ea 0; '
            $rest = @(foreach ($k in $o.Values.Keys) { if ($k -ne '--close') { "$k '$(([string]$o.Values[$k]).Replace("'", "''"))'" } }) -join ' '
            $opts = $(if ($rest) { " $rest" } else { '' })
        }
        else { $opts = $(if ($o.Options) { " $($o.Options)" } else { '' }) }
    }
    if ($Method -ne "WAU") {
        $scope = if ($InstallContext -eq "User") { "" } else { " --scope machine" }
        # Newest App Installer first: there can be more than one version
        # side by side, and a plain name sort puts 1.9 after 1.21.
        # SYSTEM never takes a winget.exe from PATH (a folder there may be writable by users): only the protected App Installer folder.
        # A user install may - it can't list that folder, and runs as that user anyway.
        $pathPart = if ($InstallContext -eq "User" -or $PathFallback) { 'if (-not $w) { $w = (Get-Command winget.exe -ErrorAction SilentlyContinue).Source }; ' } else { "" }
        $find = if ($Legacy) { "`$w = Get-Item `$env:ProgramFiles\WindowsApps\Microsoft.DesktopAppInstaller_*_8wekyb3d8bbwe\winget.exe -ErrorAction SilentlyContinue | Sort-Object { `$_.VersionInfo.FileVersionRaw } | Select-Object -Last 1 -ExpandProperty FullName; if (-not `$w) { `$w = 'winget' }" }
        # A new device (Autopilot) can get its apps before App Installer is
        # registered: winget is looked for up to 5 minutes, then the command
        # exits 9009 - a Retry return code (Add-WingetRetryReturnCode), so
        # Intune tries again later instead of reporting a failure.
        elseif ($Before251 -or $PathFallback) { "`$w = `$null; for (`$i = 0; `$i -lt 30 -and -not `$w; `$i++) { `$w = Get-Item `$env:ProgramFiles\WindowsApps\Microsoft.DesktopAppInstaller_*_8wekyb3d8bbwe\winget.exe -ErrorAction SilentlyContinue | Sort-Object { `$_.VersionInfo.FileVersionRaw } | Select-Object -Last 1 -ExpandProperty FullName; $($pathPart)if (-not `$w) { Start-Sleep 10 } }; if (-not `$w) { exit 9009 }" }
        # 2.51.0: found isn't enough - right after Autopilot winget.exe was there but didn't start (0xC000007B: every
        # winget app failed within a second while the others installed). Now winget has to answer -v before it is
        # used. Waited for 2 minutes only, then 9009 (Retry): Intune installs apps one after the other - a long wait here
        # held every app behind it (and the Enrollment Status Page); on Retry it goes on with the others and tries this
        # one again about 5 minutes later, three times. Short aliases (gi, sort, select, sleep):
        # Intune takes 1024 characters, and the longest ID, version and options must still fit.
        else { "`$w = `$null; for (`$i = 0; `$i -lt 12 -and -not `$w; `$i++) { `$w = gi `$env:ProgramFiles\WindowsApps\Microsoft.DesktopAppInstaller_*_8wekyb3d8bbwe\winget.exe -ea 0 | sort { `$_.VersionInfo.FileVersionRaw } | select -l 1 -exp FullName; $($pathPart)if (`$w) { & `$w -v *> `$null; if (`$LASTEXITCODE) { `$w = `$null } }; if (-not `$w) { sleep 10 } }; if (-not `$w) { exit 9009 }" }
        return @{
            Install   = "$ps -Command `"$close$find; & `$w install --id '$WingetId' -e$pin --source winget$scope --silent --accept-package-agreements --accept-source-agreements$opts; exit `$LASTEXITCODE`""
            Uninstall = "$ps -Command `"$close$find; & `$w uninstall --id '$WingetId' -e --source winget$scope --silent --accept-source-agreements; exit `$LASTEXITCODE`""
        }
    }
    return @{
        Install   = "$ps -File `"C:\Program Files\Winget-AutoUpdate\Winget-Install.ps1`" -AppIDs `"$WingetId`""
        Uninstall = "$ps -File `"C:\Program Files\Winget-AutoUpdate\Winget-Install.ps1`" -AppIDs `"$WingetId`" -Uninstall"
    }
}

function Global:Get-AppWingetInstallMethod {
    <#
      Which generated form an app's install and uninstall commands are:
      "WAU", "Winget", or "" when they are anything else - typed by hand,
      tuned with extra switches, or for a different Winget ID. Only an
      exact match counts, so a command someone edited is never mistaken
      for one this tool may rewrite.
    #>
    param([string]$WingetId, [string]$InstallCommand, [string]$UninstallCommand)

    if (-not $WingetId) { return "" }
    # Extra winget options (2.25) are part of the generated form: compared with them.
    $opts = Get-WingetCommandOptions $InstallCommand
    # A pinned winget command is the managed form, whatever version it pins.
    if ($InstallCommand -match " --version '((?:[^']|'')+)'") {
        $pinned = $Matches[1] -replace "''", "'"
        foreach ($context in @("System", "User")) {
            foreach ($form in 'now', 'v250', 'path', 'legacy') {
                $generated = Get-WingetCommandLines -WingetId $WingetId -Method "Managed" -InstallContext $context -Version $pinned -Legacy:($form -eq 'legacy') -PathFallback:($form -eq 'path') -Before251:($form -eq 'v250') -Options $(if ($form -in 'now', 'v250') { $opts } else { '' })
                if ($InstallCommand -eq $generated.Install -and $UninstallCommand -eq $generated.Uninstall) { return "Managed" }
            }
        }
        return ""
    }
    foreach ($method in @("WAU", "Winget")) {
        foreach ($context in @("System", "User")) {
            foreach ($form in 'now', 'v250', 'path', 'legacy') {
                $generated = Get-WingetCommandLines -WingetId $WingetId -Method $method -InstallContext $context -Legacy:($form -eq 'legacy') -PathFallback:($form -eq 'path') -Before251:($form -eq 'v250') -Options $(if ($form -in 'now', 'v250' -and $method -ne 'WAU') { $opts } else { '' })
                if ($InstallCommand -eq $generated.Install -and $UninstallCommand -eq $generated.Uninstall) { return $method }
            }
        }
    }
    return ""
}

function Global:Convert-AppWingetInstallMethod {
    <#
      An app's install and uninstall commands switched to -Method.

      Status says what happened: "Switched", "Already" (it uses that method
      now), or "Custom" (its commands aren't a generated form - see
      Get-AppWingetInstallMethod - and are handed back unchanged, because
      rewriting a command someone tuned by hand loses their change).
    #>
    param([string]$WingetId, [string]$InstallCommand, [string]$UninstallCommand, [string]$Method, [string]$InstallContext)

    $current = Get-AppWingetInstallMethod -WingetId $WingetId -InstallCommand $InstallCommand -UninstallCommand $UninstallCommand
    if (-not $current) { return @{ Status = "Custom"; Install = $InstallCommand; Uninstall = $UninstallCommand } }
    # Never back to Winget-AutoUpdate (2.19): its commands only switch away.
    if ($Method -eq 'WAU') { $Method = 'Winget' }
    $wanted = Get-WingetCommandLines -WingetId $WingetId -Method $Method -InstallContext $InstallContext -Options (Get-WingetCommandOptions $InstallCommand)
    if ($wanted.Install -eq $InstallCommand -and $wanted.Uninstall -eq $UninstallCommand) {
        return @{ Status = "Already"; Install = $InstallCommand; Uninstall = $UninstallCommand }
    }
    return @{ Status = "Switched"; Install = $wanted.Install; Uninstall = $wanted.Uninstall }
}

function Global:Get-CatalogNameLookup {
    <#
      The catalog's app names as a hashtable (case-insensitive, like -eq),
      built once per catalog list - the same list object, count and last
      name - not for every app. No @() on the list: in Get-DefaultAppMetadata's
      callers that trips PowerShell ("Argument types do not match").
    #>
    $appsNow = $Global:App.Apps
    # Count and last name read straight off the list, so a cache hit doesn't walk it.
    $count = 0; $last = ''
    if ($appsNow -is [System.Collections.IList]) { $count = $appsNow.Count; if ($count) { $last = [string]$appsNow[$count - 1].appName } }
    else { foreach ($a in $appsNow) { $count++; $last = [string]$a.appName } }
    $identity = 0
    if ($null -ne $appsNow) { $identity = [System.Runtime.CompilerServices.RuntimeHelpers]::GetHashCode($appsNow) }
    $cache = $Global:App.CatalogNamesCache   # one object, replaced whole: a request in another runspace never sees half of it
    if ($cache -and $cache['Identity'] -eq $identity -and $cache['N'] -eq $count -and $cache['Last'] -ceq $last) { return $cache['Names'] }
    $names = @{}
    foreach ($a in $appsNow) { if ($a.appName) { $names[[string]$a.appName] = $true } }
    if ($null -ne $appsNow) { $Global:App['CatalogNamesCache'] = @{ Identity = $identity; N = $count; Last = $last; Names = $names } }
    return $names
}

function Global:Get-DefaultAppMetadata {
    param([string]$AppName, [string]$WingetId, [bool]$Uncommon)

    $templates = Get-CreateAppTemplates -WingetId $WingetId -Uncommon $Uncommon
    $das = $Global:App.DefaultAppSettings
    # Each configured name only counts as a default dependency if an app by
    # that name actually exists in the catalog (same as the single-
    # dependency version this replaced) AND isn't this app itself - a
    # default dependency list that happens to include the app currently
    # being defaulted (e.g. computing Winget AutoUpdate's own defaults)
    # would otherwise make it depend on itself.
    # One pass over the catalog into a lookup, rather than a pipeline scan
    # of every app per configured dependency name. This function runs once
    # per app on every grid refresh (via Test-AppHasCustomConfig), so the
    # scan it replaces was the whole catalog walked once per dependency
    # name per app - quadratic in catalog size, for a question that is just
    # "is there an app called this?". A PowerShell hashtable matches names
    # case-insensitively, exactly as the -eq it replaces did.
    # The name lookup is built once per catalog list (the same list object), not for every app - for the
    # Apps list that was every app walked once per app.
    $catalogNames = Get-CatalogNameLookup
    $defaultDeps = @(
        $das.DefaultDependencyAppNames | Where-Object {
            $depName = $_
            $depName -and $depName -ne $AppName -and $catalogNames.ContainsKey([string]$depName)
        }
    )

    return [pscustomobject]@{
        description      = $AppName
        publisher        = ""
        owner            = ""
        developer        = ""
        informationUrl   = ""
        privacyUrl       = ""
        notes            = ""
        appVersion       = ""
        isFeatured       = $false
        installCommand   = $templates.Install
        uninstallCommand = $templates.Uninstall
        architecture     = $das.Architecture
        installContext   = $das.InstallContext
        minOSKey         = $das.MinOSKey
        detectionRule    = if ($templates.Detection) { [pscustomobject]@{ Type = "Script"; Script_Content = $templates.Detection } } else { $null }
        dependencies     = $defaultDeps
        # Nothing superseded by default. Empty, not $null: this is what a
        # new app is created with, and what Custom Config compares against.
        supersedes       = @()
        minDiskSpaceMB          = $das.MinDiskSpaceMB
        minMemoryMB             = $das.MinMemoryMB
        minProcessors           = $das.MinProcessors
        minCpuSpeedMHz          = $das.MinCpuSpeedMHz
        installTimeMinutes      = $das.InstallTimeMinutes
        deviceRestartBehavior   = $das.DeviceRestartBehavior
        allowAvailableUninstall = $das.AllowAvailableUninstall
        # The generated winget commands exit 9009 when winget isn't on a new device yet - Retry, not Failed.
        returnCodes             = $(if ([string]$templates.Install -like '*exit 9009*') { @(Add-WingetRetryReturnCode @($das.ReturnCodes)) } else { @($das.ReturnCodes) })
    }
}

function Global:Test-AppHasCustomConfig {
    param($App)

    if (Test-AppIsUncommon -App $App) { return $true }
    if (-not $App.metadata) { return $false }

    $defaults = Get-DefaultAppMetadata -AppName $App.appName -WingetId $App.wingetId -Uncommon $false
    # App version is a fact about the package, not a setting - an app
    # whose version was pulled from Intune isn't custom because of it.
    $diffs = @(Get-CatalogMetadataFieldDiffs -Local $App.metadata -Remote $defaults -FirstOnly -IgnoreFields 'App version' | Where-Object { $_.Field -ne "App version" })
    return ($diffs.Count -gt 0)
}

function Global:Test-ReleaseVersionText {
    # Pure: a version a release can pin - letters, digits and . - + _ only, at most 64 characters (it goes into a command line).
    param([string]$Version)
    return [bool]($Version -match '^[0-9A-Za-z][0-9A-Za-z.\-+_]{0,63}$')
}

function Global:Test-LeftoverManagedPin {
    # Pure (2.64.1): a winget app without managed updates whose install command is still the managed (pinned) form -
    # left over from managed updates turned off. It keeps installing that one version, though the catalog says "newest".
    param($App)
    if ($App.managedUpdates -or -not [string]$App.wingetId -or (Test-StoreProductId ([string]$App.wingetId)) -or -not $App.metadata) { return $false }
    return (Get-AppWingetInstallMethod -WingetId ([string]$App.wingetId) -InstallCommand ([string]$App.metadata.installCommand) -UninstallCommand ([string]$App.metadata.uninstallCommand)) -eq 'Managed'
}

function Global:Clear-ManagedAppPin {
    <#
      Pure apart from changing -App (2.64.1): such an app (Test-LeftoverManagedPin) gets the plain winget commands back - its
      install context and extra options kept - and, when its detection is the managed one (the version it pinned or newer),
      the plain winget detection. Returns whether anything changed.
    #>
    param($App)
    if (-not (Test-LeftoverManagedPin $App)) { return $false }
    $m = $App.metadata
    $c = Get-WingetCommandLines -WingetId ([string]$App.wingetId) -Method 'Winget' -InstallContext ([string]$m.installContext) -Options (Get-WingetCommandOptions ([string]$m.installCommand))
    $m.installCommand = $c.Install; $m.uninstallCommand = $c.Uninstall
    $det = if ($m.detectionRule -and [string]$m.detectionRule.Type -eq 'Script') { [string]$m.detectionRule.Script_Content } else { '' }
    if ($det -match "(?m)^\`$AppToDetect = '" -and $det -match "(?m)^\`$Wanted = '") {
        $t = Get-CreateAppTemplates -WingetId ([string]$App.wingetId) -Uncommon $false -Method 'Winget'
        if ($t.Detection) { $m.detectionRule = [pscustomobject]@{ Type = 'Script'; Script_Content = [string]$t.Detection } }
    }
    return $true
}

function Global:Get-WingetDetectFile {
    # Pure (2.76.1): a file to detect a winget package by when it puts no entry in Apps & Features - '' for the others.
    # IrfanView PlugIns copies its plug-ins into IrfanView's folder; Avif.dll carries the plug-ins' version (4.76.0.0).
    param([string]$WingetId, [string]$MsixFamily = '')
    # 2.80.14: an MSIX package's family from its winget manifest (the app's msixFamily) - any app, not only those below.
    if ($MsixFamily -match '^[A-Za-z0-9.\-]{3,100}_[a-z0-9]{13}$') { return "msix:$MsixFamily" }
    switch ($WingetId) {
        'IrfanSkiljan.IrfanView.PlugIns' { return '%ProgramFiles%\IrfanView\Plugins\Avif.dll|%ProgramFiles(x86)%\IrfanView\Plugins\Avif.dll' }
        # 2.80.8: an MSIX package (ImageGlass 10) - winget sets it up for every user: no Apps & Features entry, no folder
        # under Program Files; Windows knows it by its package family, with the version winget gives it (10.0.906.0).
        'DuongDieuPhap.ImageGlass' { return 'msix:DuongDieuPhap.ImageGlass_dhvarhd5k2r8t' }
    }
    return ''
}

function Global:Get-PeFileVersion {
    # A Windows .exe's file version from its bytes (2.80.14): VS_FIXEDFILEINFO (signature 0xFEEF04BD) holds it as two
    # 32-bit numbers - read directly, as FileVersionInfo doesn't read a Windows file on another system. '' without one.
    param([byte[]]$Bytes)
    if (-not $Bytes -or $Bytes.Length -lt 64) { return '' }
    for ($i = 0; $i -le $Bytes.Length - 20; $i += 4) {
        if ($Bytes[$i] -eq 0xBD -and $Bytes[$i + 1] -eq 0x04 -and $Bytes[$i + 2] -eq 0xEF -and $Bytes[$i + 3] -eq 0xFE) {
            $ms = [BitConverter]::ToUInt32($Bytes, $i + 8); $ls = [BitConverter]::ToUInt32($Bytes, $i + 12)
            return '{0}.{1}.{2}.{3}' -f ($ms -shr 16), ($ms -band 0xFFFF), ($ls -shr 16), ($ls -band 0xFFFF)
        }
    }
    return ''
}

function Global:Test-WingetScopeFree {
    <#
      Pure (2.80.17): whether winget sets up -Installer (Select-WingetManifestInstaller's) for the device whatever scope its
      manifest gives - winget ignores the manifest's scope for MSIX/APPX, portable, font and Store installers (its own
      DoesInstallerTypeIgnoreScopeFromManifest; a .zip by the installer inside): --scope machine finds them all the same
      (MSIX: provisioned for every user). Not "no applicable installer" for them.
    #>
    param($Installer)
    if (-not $Installer) { return $false }
    $type = ([string]$Installer['InstallerType']).ToLowerInvariant()
    if ($type -eq 'zip') { $type = ([string]$Installer['NestedInstallerType']).ToLowerInvariant() }
    return ($type -in 'msix', 'appx', 'portable', 'font', 'msstore')
}

function Global:Get-WingetMsixFamily {
    # Pure (2.80.14): an MSIX/APPX package's family from a winget manifest (ConvertFrom-WingetManifestYaml) - when winget
    # installs it as one (the installer winget picks for x64, else the first) - '' for any other installer.
    param($Manifest)
    if (-not $Manifest) { return '' }
    $inst = @($Manifest.Installers | Where-Object { $_ }) 
    $pick = @($inst | Where-Object { [string]$_['Architecture'] -eq 'x64' }) + @($inst) | Select-Object -First 1
    $type = ([string]$(if ($pick -and $pick['InstallerType']) { $pick['InstallerType'] } else { $Manifest['InstallerType'] })).ToLowerInvariant()
    if ($type -notin 'msix', 'appx') { return '' }
    $fam = [string]$(if ($pick -and $pick['PackageFamilyName']) { $pick['PackageFamilyName'] } else { $Manifest['PackageFamilyName'] })
    if ($fam -match '^[A-Za-z0-9.\-]{3,100}_[a-z0-9]{13}$') { return $fam }
    return ''
}

function Global:Get-ManagedWingetDetection {
    <#
      Pure: the detection script of a managed release - installed when
      winget lists -WingetId at -Version or newer. Newer counts too: a
      device a later release (or the app itself) already updated must not
      get the older version again.

      -NamePattern (Get-InstalledNamePattern of the name Windows lists it
      under): the Uninstall entries are looked at first - fast, and it works
      while winget isn't there yet. Only when no entry has the version or
      newer does winget get asked (an entry under another name, or none).
    #>
    # -DetectFile (2.76.1): a package that puts no entry in Apps & Features (IrfanView PlugIns only copies its files into
    # IrfanView's folder) - a file it installs, at -Version or newer, counts as installed; '|' between places to look.
    param([string]$WingetId, [string]$Version, [string]$NamePattern = '', [switch]$CompareV2, [string]$DetectFile = '', [switch]$CompareV3, [switch]$CompareV4)
    $id = ConvertTo-PsSingleQuotedContent $WingetId
    $v = ConvertTo-PsSingleQuotedContent $Version
    $np = ConvertTo-PsSingleQuotedContent $NamePattern
    $fileCheck = if ($DetectFile) { @"

# No entry in Apps & Features for it (2.76.1): a file it installs, at this version or newer - or (2.80.8, msix:) the MSIX
# package set up for every user or installed for one, by its package family.
`$FileToDetect = '$(ConvertTo-PsSingleQuotedContent $DetectFile)'
foreach (`$Place in `$FileToDetect.Split('|')) {
    if (`$Place -like 'msix:*') {
        `$Family = `$Place.Substring(5); `$PkgName = (`$Family -split '_')[0]
        `$Found = @(Get-AppxPackage -AllUsers -Name `$PkgName -ErrorAction SilentlyContinue | Where-Object { `$_.PackageFamilyName -eq `$Family } | ForEach-Object { [string]`$_.Version }) +
            @(Get-AppxProvisionedPackage -Online -ErrorAction SilentlyContinue | Where-Object { `$_.DisplayName -eq `$PkgName } | ForEach-Object { [string]`$_.Version })
        foreach (`$PkgVersion in `$Found) { if (`$PkgVersion -and (Compare-Version `$Wanted `$PkgVersion) -ge 0) { return "Installed!" } }
        continue
    }
    `$File = [Environment]::ExpandEnvironmentVariables(`$Place)
    if (-not (Test-Path -LiteralPath `$File)) { continue }
    `$FileVersion = [string](Get-Item -LiteralPath `$File).VersionInfo.FileVersion
    if (`$FileVersion -and (Compare-Version `$Wanted `$FileVersion) -ge 0) { return "Installed!" }
}
"@ } else { '' }
    return @"
`$AppToDetect = '$id'
`$Wanted = '$v'
`$NamePattern = '$np'

Function Get-WingetCmd {
    `$WingetCmd = `$null
    try {
        `$WingetInfo = (Get-Item "`$env:ProgramFiles\WindowsApps\Microsoft.DesktopAppInstaller_*_8wekyb3d8bbwe\winget.exe").VersionInfo | Sort-Object -Property FileVersionRaw
        `$WingetCmd = `$WingetInfo[-1].FileName
    }
    catch {
        if (Test-Path "`$env:LocalAppData\Microsoft\WindowsApps\Microsoft.DesktopAppInstaller_8wekyb3d8bbwe\winget.exe") {
            `$WingetCmd = "`$env:LocalAppData\Microsoft\WindowsApps\Microsoft.DesktopAppInstaller_8wekyb3d8bbwe\winget.exe"
        }
    }
    return `$WingetCmd
}

$(Get-DeviceVersionCompareScript -V2:$CompareV2 -V3:$CompareV3 -V4:$CompareV4)
$fileCheck
# First the Uninstall entries Windows keeps (64-bit, 32-bit, the user's). The same version there is enough; a newer one
# only while winget isn't there to say which package it is (2.38.34: "Node.js" 22 counted for an LTS 20 pin).
`$RegNewer = `$false
if (`$NamePattern) {
    foreach (`$Root in 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall', 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall') {
        foreach (`$Key in @(Get-ChildItem -LiteralPath `$Root -ErrorAction SilentlyContinue)) {
            `$Entry = Get-ItemProperty -LiteralPath `$Key.PSPath -ErrorAction SilentlyContinue
            if (-not (`$Entry -and [string]`$Entry.DisplayName -match `$NamePattern -and `$Entry.DisplayVersion)) { continue }
            `$Cmp = Compare-Version `$Wanted ([string]`$Entry.DisplayVersion)
            if (`$Cmp -eq 0) { return "Installed!" }
            if (`$Cmp -gt 0) { `$RegNewer = `$true }
        }
    }
}

`$winget   = Get-WingetCmd
if (-not `$winget) { if (`$RegNewer) { return "Installed!" }; return }
`$JsonFile = "`$env:TEMP\InstalledApps-`$([guid]::NewGuid().ToString('N')).json"
& `$winget export -o `$JsonFile --include-versions --accept-source-agreements | Out-Null
`$Json     = Get-Content `$JsonFile -Raw | ConvertFrom-Json
Remove-Item `$JsonFile -Force -ErrorAction SilentlyContinue
`$Apps = @(`$Json.Sources.Packages | Where-Object { `$_.PackageIdentifier -eq `$AppToDetect })
foreach (`$App in `$Apps) {
    if (`$App.Version -and (Compare-Version `$Wanted ([string]`$App.Version)) -ge 0) { return "Installed!" }
}
# The export failed (no list at all): the newer Uninstall entry counts, as without winget. A list without this package
# is an answer - another package under the same name ("Node.js" 22 for an LTS 20 pin) doesn't count.
if (-not `$Json -and `$RegNewer) { return "Installed!" }
"@
}

function Global:Get-DeviceVersionCompareScript {
    <#
      Pure (2.38.34): the Compare-Version function the detection scripts carry to the device - the same rules as
      Compare-AppVersionText here: numbers as numbers part by part, a leading "v" or word ("ad 8.1.0") ignored, and a
      pre-release ("1.0-beta") older than its release. Before, any word counted as newer than any number, so an
      older build was reported as installed.
    #>
    # -V2 (2.73.0): the compare written from 2.38.34 to 2.72 - kept only to recognise scripts already in the catalog.
    # -V3 (2.74.0): the compare written by 2.73.x - kept the same way, scripts sent then are recognised too.
    # -V4 (2.79.0): the compare written from 2.74.0 to 2.78.x - kept the same way.
    param([switch]$V2, [switch]$V3, [switch]$V4)
    if ($V4) { return @'
# 1 when $b is newer than $a, 0 the same, -1 older: numbers as numbers, part by part; "1.0-beta" is older than "1.0", a
# number newer than a word ("2.0.5" than "2.0.rc1"); "+build" and a trailing "(x64)" aren't part of the version.
Function Compare-Version([string]$a, [string]$b) {
    # The build ("+5", "(31030)") apart - it decides only when the rest is the same.
    $ba = [regex]::Match(([string]$a).Trim(), '(?:\+([^\s(]+))?\s*(?:\(([^)]*)\))?\s*$'); $bb = [regex]::Match(([string]$b).Trim(), '(?:\+([^\s(]+))?\s*(?:\(([^)]*)\))?\s*$')
    $buildA = ($ba.Groups[1].Value + ' ' + $ba.Groups[2].Value).Trim(); $buildB = ($bb.Groups[1].Value + ' ' + $bb.Groups[2].Value).Trim()
    $a = ([string]$a).Trim() -replace '\s*\([^)]*\)\s*$', '' -replace '\+.*$', '' -replace '^[^\d]*(?=\d)', ''; $b = ([string]$b).Trim() -replace '\s*\([^)]*\)\s*$', '' -replace '\+.*$', '' -replace '^[^\d]*(?=\d)', ''
    $pa = @($a -split '[.\-+_ ]' | Where-Object { $_ -ne '' }); $pb = @($b -split '[.\-+_ ]' | Where-Object { $_ -ne '' })
    for ($i = 0; $i -lt [Math]::Max($pa.Count, $pb.Count); $i++) {
        $x = if ($i -lt $pa.Count) { $pa[$i] } else { $null }; $y = if ($i -lt $pb.Count) { $pb[$i] } else { $null }
        if ($null -eq $x) { if ($y -match '^\d+$') { if ($y.TrimStart('0')) { return 1 } else { continue } } else { return -1 } }
        if ($null -eq $y) { if ($x -match '^\d+$') { if ($x.TrimStart('0')) { return -1 } else { continue } } else { return 1 } }
        if ($x -match '^\d+$' -and $y -match '^\d+$') {
            $xs = $x.TrimStart('0'); $ys = $y.TrimStart('0')
            if ($xs.Length -ne $ys.Length) { return [Math]::Sign($ys.Length - $xs.Length) }
            $c = [string]::CompareOrdinal($ys, $xs); if ($c) { return [Math]::Sign($c) }
        }
        elseif ($x -match '^(\d+)(.*)$' -and $y -match '^\d') {
            # Both start with a number ("1w", "02a"): by the number, then a letter after it is later ("1.1.1w" after "1.1.1").
            $xn = [regex]::Match($x, '^\d+').Value.TrimStart('0'); $yn = [regex]::Match($y, '^\d+').Value.TrimStart('0')
            if ($xn.Length -ne $yn.Length) { return [Math]::Sign($yn.Length - $xn.Length) }
            $c = [string]::CompareOrdinal($yn, $xn); if ($c) { return [Math]::Sign($c) }
            $c = [string]::CompareOrdinal($y.Substring([regex]::Match($y, '^\d+').Length).ToLowerInvariant(), $x.Substring([regex]::Match($x, '^\d+').Length).ToLowerInvariant()); if ($c) { return [Math]::Sign($c) }
        }
        elseif ($x -match '^\d') { return -1 }
        elseif ($y -match '^\d') { return 1 }
        elseif ($x -ne $y) { return [Math]::Sign([string]::CompareOrdinal($y.ToLowerInvariant(), $x.ToLowerInvariant())) }
    }
    if ($buildA -ne $buildB -and $buildA -match '\d' -and $buildB -match '\d') { return (Compare-Version $buildA $buildB) }
    return 0
}
'@ }
    if ($V3) { return @'
# 1 when $b is newer than $a, 0 the same, -1 older: numbers as numbers, part by part; "1.0-beta" is older than "1.0", a
# number newer than a word ("2.0.5" than "2.0.rc1"); "+build" and a trailing "(x64)" aren't part of the version.
Function Compare-Version([string]$a, [string]$b) {
    $a = ([string]$a).Trim() -replace '\s*\([^)]*\)\s*$', '' -replace '\+.*$', '' -replace '^[^\d]*(?=\d)', ''; $b = ([string]$b).Trim() -replace '\s*\([^)]*\)\s*$', '' -replace '\+.*$', '' -replace '^[^\d]*(?=\d)', ''
    $pa = @($a -split '[.\-+_ ]' | Where-Object { $_ -ne '' }); $pb = @($b -split '[.\-+_ ]' | Where-Object { $_ -ne '' })
    for ($i = 0; $i -lt [Math]::Max($pa.Count, $pb.Count); $i++) {
        $x = if ($i -lt $pa.Count) { $pa[$i] } else { $null }; $y = if ($i -lt $pb.Count) { $pb[$i] } else { $null }
        if ($null -eq $x) { if ($y -match '^\d+$') { if ($y.TrimStart('0')) { return 1 } else { continue } } else { return -1 } }
        if ($null -eq $y) { if ($x -match '^\d+$') { if ($x.TrimStart('0')) { return -1 } else { continue } } else { return 1 } }
        if ($x -match '^\d+$' -and $y -match '^\d+$') {
            $xs = $x.TrimStart('0'); $ys = $y.TrimStart('0')
            if ($xs.Length -ne $ys.Length) { return [Math]::Sign($ys.Length - $xs.Length) }
            $c = [string]::CompareOrdinal($ys, $xs); if ($c) { return [Math]::Sign($c) }
        }
        elseif ($x -match '^\d+$') { return -1 }
        elseif ($y -match '^\d+$') { return 1 }
        elseif ($x -ne $y) { return [Math]::Sign([string]::CompareOrdinal($y.ToLowerInvariant(), $x.ToLowerInvariant())) }
    }
    return 0
}
'@ }
    if ($V2) { return @'
# 1 when $b is newer than $a, 0 the same, -1 older: numbers as numbers, part by part; "1.0-beta" is older than "1.0".
Function Compare-Version([string]$a, [string]$b) {
    $a = ([string]$a).Trim() -replace '^[^\d]*(?=\d)', ''; $b = ([string]$b).Trim() -replace '^[^\d]*(?=\d)', ''
    $pa = @($a -split '[.\-+_ ]' | Where-Object { $_ -ne '' }); $pb = @($b -split '[.\-+_ ]' | Where-Object { $_ -ne '' })
    for ($i = 0; $i -lt [Math]::Max($pa.Count, $pb.Count); $i++) {
        $x = if ($i -lt $pa.Count) { $pa[$i] } else { $null }; $y = if ($i -lt $pb.Count) { $pb[$i] } else { $null }
        if ($null -eq $x) { if ($y -match '^\d+$') { if ($y.TrimStart('0')) { return 1 } else { continue } } else { return -1 } }
        if ($null -eq $y) { if ($x -match '^\d+$') { if ($x.TrimStart('0')) { return -1 } else { continue } } else { return 1 } }
        if ($x -match '^\d+$' -and $y -match '^\d+$') {
            $xs = $x.TrimStart('0'); $ys = $y.TrimStart('0')
            if ($xs.Length -ne $ys.Length) { return [Math]::Sign($ys.Length - $xs.Length) }
            $c = [string]::CompareOrdinal($ys, $xs); if ($c) { return [Math]::Sign($c) }
        }
        elseif ($x -ne $y) { return [Math]::Sign([string]::CompareOrdinal($y.ToLowerInvariant(), $x.ToLowerInvariant())) }
    }
    return 0
}
'@ }
    return @'
# 1 when $b is newer than $a, 0 the same, -1 older: numbers as numbers, part by part; "1.0-beta" is older than "1.0", a
# number newer than a word ("2.0.5" than "2.0.rc1"); "+build" and a trailing "(x64)" aren't part of the version.
Function Compare-Version([string]$a, [string]$b) {
    # The build ("+5", "(31030)") apart - it decides only when the rest is the same.
    $ba = [regex]::Match(([string]$a).Trim(), '(?:\+([^\s(]+))?\s*(?:\(([^)]*)\))?\s*$'); $bb = [regex]::Match(([string]$b).Trim(), '(?:\+([^\s(]+))?\s*(?:\(([^)]*)\))?\s*$')
    $buildA = ($ba.Groups[1].Value + ' ' + $ba.Groups[2].Value).Trim(); $buildB = ($bb.Groups[1].Value + ' ' + $bb.Groups[2].Value).Trim()
    # "4, 75, 0, 0" (a file's version in C++ style) is 4.75.0.0.
    $a = ([string]$a).Trim() -replace ',\s*', '.'; $b = ([string]$b).Trim() -replace ',\s*', '.'
    $a = ([string]$a).Trim() -replace '\s*\([^)]*\)\s*$', '' -replace '\+.*$', '' -replace '^[^\d]*(?=\d)', ''; $b = ([string]$b).Trim() -replace '\s*\([^)]*\)\s*$', '' -replace '\+.*$', '' -replace '^[^\d]*(?=\d)', ''
    $pa = @($a -split '[.\-+_ ]' | Where-Object { $_ -ne '' }); $pb = @($b -split '[.\-+_ ]' | Where-Object { $_ -ne '' })
    for ($i = 0; $i -lt [Math]::Max($pa.Count, $pb.Count); $i++) {
        $x = if ($i -lt $pa.Count) { $pa[$i] } else { $null }; $y = if ($i -lt $pb.Count) { $pb[$i] } else { $null }
        if ($null -eq $x) { if ($y -match '^\d+$') { if ($y.TrimStart('0')) { return 1 } else { continue } } else { return -1 } }
        if ($null -eq $y) { if ($x -match '^\d+$') { if ($x.TrimStart('0')) { return -1 } else { continue } } else { return 1 } }
        if ($x -match '^\d+$' -and $y -match '^\d+$') {
            $xs = $x.TrimStart('0'); $ys = $y.TrimStart('0')
            if ($xs.Length -ne $ys.Length) { return [Math]::Sign($ys.Length - $xs.Length) }
            $c = [string]::CompareOrdinal($ys, $xs); if ($c) { return [Math]::Sign($c) }
        }
        elseif ($x -match '^(\d+)(.*)$' -and $y -match '^\d') {
            # Both start with a number ("1w", "02a"): by the number, then a letter after it is later ("1.1.1w" after "1.1.1").
            $xn = [regex]::Match($x, '^\d+').Value.TrimStart('0'); $yn = [regex]::Match($y, '^\d+').Value.TrimStart('0')
            if ($xn.Length -ne $yn.Length) { return [Math]::Sign($yn.Length - $xn.Length) }
            $c = [string]::CompareOrdinal($yn, $xn); if ($c) { return [Math]::Sign($c) }
            # A pre-release written onto the number ("0b5", "0rc1", "0beta") is older than the number alone - a single letter
            # ("1.1.1w") stays later.
            $sx = $x.Substring([regex]::Match($x, '^\d+').Length).ToLowerInvariant(); $sy = $y.Substring([regex]::Match($y, '^\d+').Length).ToLowerInvariant()
            $isPre = { param($t) $t -match '^(alpha|beta|rc|pre|preview|dev)\d*$|^[ab]\d+$' }
            if (-not $sx -and (& $isPre $sy)) { return -1 }
            if (-not $sy -and (& $isPre $sx)) { return 1 }
            $c = [string]::CompareOrdinal($y.Substring([regex]::Match($y, '^\d+').Length).ToLowerInvariant(), $x.Substring([regex]::Match($x, '^\d+').Length).ToLowerInvariant()); if ($c) { return [Math]::Sign($c) }
        }
        elseif ($x -match '^\d') { return -1 }
        elseif ($y -match '^\d') { return 1 }
        elseif ($x -ne $y) { return [Math]::Sign([string]::CompareOrdinal($y.ToLowerInvariant(), $x.ToLowerInvariant())) }
    }
    if ($buildA -ne $buildB -and $buildA -match '\d' -and $buildB -match '\d') { return (Compare-Version $buildA $buildB) }
    return 0
}
'@
}

function Global:Set-ManagedAppPin {
    <#
      Pure apart from changing -App: a managed app's install and uninstall
      commands and detection rule, pinned to its App version (metadata.appVersion).
      Commands someone edited by hand (neither generated form) are left
      alone. Returns whether anything changed.
    #>
    param($App, [string]$ProductCode)
    if (-not $App.managedUpdates -or -not $App.metadata) { return $false }
    $m = $App.metadata
    $version = [string]$m.appVersion
    if (-not (Test-ReleaseVersionText $version)) { return $false }
    # An app with its own package: the version is in its detection rule (and an MSI's product code, which a new MSI usually changes).
    if (-not $App.wingetId) {
        $oldCode = [string]$(if ($m.detectionRule) { $m.detectionRule.Msi_ProductCode })
        $rule = Set-DetectionRuleVersion -Rule $m.detectionRule -Version $version -ProductCode $ProductCode
        if (-not $rule.Changed) { return $false }
        $m.detectionRule = $rule.Rule
        # A new MSI usually has a new product code: "msiexec /x {old}" would uninstall nothing.
        $newCode = [string]$rule.Rule.Msi_ProductCode
        # Detected by name and version (sweep 2.72.0): no code in the rule - the uninstall command's own msiexec /x {code}
        # follows the new installer's code all the same, as it did with an MSI rule.
        if (-not $oldCode -and [string]$rule.Rule.Type -eq 'Script' -and $ProductCode -match '^\{[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}\}$' -and [string]$m.uninstallCommand -match '(?i)msiexec(\.exe)?\s+/x\s*"?(\{[0-9A-Fa-f-]{36}\})') {
            $oldCode = $Matches[2]; $newCode = $ProductCode.ToUpperInvariant()
        }
        if ($oldCode -and $newCode -and $oldCode -ne $newCode -and [string]$m.uninstallCommand -and ([string]$m.uninstallCommand).IndexOf($oldCode, [StringComparison]::OrdinalIgnoreCase) -ge 0) {
            $m.uninstallCommand = [regex]::Replace([string]$m.uninstallCommand, [regex]::Escape($oldCode), $newCode.Replace('$', '$$'), 'IgnoreCase')
        }
        return $true
    }
    if (-not (Get-AppWingetInstallMethod -WingetId $App.wingetId -InstallCommand $m.installCommand -UninstallCommand $m.uninstallCommand) -and $m.installCommand) { return $false }
    $c = Get-WingetCommandLines -WingetId $App.wingetId -Method "Managed" -InstallContext $m.installContext -Version $version -Options (Get-WingetCommandOptions ([string]$m.installCommand))
    $onDevices = ([string]$(if ([string]$App.detectedName) { $App.detectedName } else { $App.appName })).Trim()
    $dFile = Get-WingetDetectFile ([string]$App.wingetId) ([string]$App.msixFamily)
    $detect = Get-ManagedWingetDetection -WingetId $App.wingetId -Version $version -NamePattern $(if ($onDevices) { Get-InstalledNamePattern $onDevices } else { '' }) -DetectFile $dFile
    # This tool's script from before (sweep 2.74.0): kept while its version is this one - rewritten only by a release, so
    # an upgrade doesn't make every managed app differ from Intune; written anew it keeps the name pattern it had.
    $old = if ($m.detectionRule -and [string]$m.detectionRule.Type -eq 'Script') { ([string]$m.detectionRule.Script_Content) -replace "`r`n", "`n" } else { '' }
    $om = [regex]::Match($old, "^\`$AppToDetect = '((?:[^']|'')*)'\n\`$Wanted = '((?:[^']|'')*)'\n\`$NamePattern = '((?:[^']|'')*)'\n")
    $oldFile = [regex]::Match($old, "(?m)^\`$FileToDetect = '((?:[^']|'')*)'").Groups[1].Value -replace "''", "'"
    if ($om.Success -and (Get-DetectionBlocks $m.detectionRule).Form -eq 'managed' -and ($om.Groups[1].Value -replace "''", "'") -eq [string]$App.wingetId -and $oldFile -eq $dFile) {
        if (($om.Groups[2].Value -replace "''", "'") -eq $version) { $detect = [string]$m.detectionRule.Script_Content }
        else { $detect = Get-ManagedWingetDetection -WingetId $App.wingetId -Version $version -NamePattern ($om.Groups[3].Value -replace "''", "'") -DetectFile $dFile }
    }
    $changed = ($m.installCommand -ne $c.Install) -or ($m.uninstallCommand -ne $c.Uninstall) -or -not ($m.detectionRule -and $m.detectionRule.Type -eq 'Script' -and $m.detectionRule.Script_Content -eq $detect)
    $m.installCommand = $c.Install; $m.uninstallCommand = $c.Uninstall
    $m.detectionRule = [pscustomobject]@{ Type = 'Script'; Script_Content = $detect }
    # The install command exits 9009 when winget never turned up (a new device): Retry, not a failure.
    $codes = @(Add-WingetRetryReturnCode $m.returnCodes)
    if (@($m.returnCodes).Count -ne $codes.Count) {
        if ($m.PSObject.Properties['returnCodes']) { $m.returnCodes = $codes } else { $m | Add-Member -NotePropertyName returnCodes -NotePropertyValue $codes }
        $changed = $true
    }
    return $changed
}

function Global:Test-VersionDetectionRule {
    # Pure: why -Rule can't follow a new version ('' when it can) - an MSI rule, or a file or registry rule that compares a version.
    param($Rule)
    if (-not $Rule) { return 'It has no detection rule.' }
    switch ([string]$Rule.Type) {
        'Msi' { return '' }
        'File' { if ([string]$Rule.File_DetectionType -eq 'version') { return '' } }
        'Registry' { if ([string]$Rule.Reg_DetectionType -eq 'version') { return '' } }
        # The script this app writes (by the name Windows lists, 2.35.0): its "$want" is the version (2.38.0).
        'Script' { if ([string]$Rule.Script_Content -match "(?m)^\`$pattern = '(?:[^']|'')*'; \`$want = '(?:[^']|'')*'") { return '' } }
    }
    return "Its detection rule doesn't compare a version (an MSI rule, or a file or registry rule detecting by version) - a release couldn't tell the new version from the old one. Change it in the editor's Deploy settings."
}

function Global:Set-DetectionRuleVersion {
    <#
      Pure: a copy of -Rule that detects -Version or newer: the MSI version
      (and -ProductCode when given), or the file / registry version. The
      operator becomes "greater than or equal" when it was not a version
      comparison. @{ Rule; Changed }; an unsuitable rule comes back as it was.
    #>
    param($Rule, [string]$Version, [string]$ProductCode)
    if (Test-VersionDetectionRule $Rule) { return @{ Rule = $Rule; Changed = $false } }
    # A copy for a dictionary too (sweep 2.72.0: PSObject.Copy() gave back the same [ordered] rule, changed in place).
    $r = if ($Rule -is [System.Collections.IDictionary]) { [pscustomobject]$Rule } else { $Rule.PSObject.Copy() }
    $before = ($Rule | ConvertTo-Json -Compress -Depth 4)
    $ops = 'greaterThanOrEqual', 'greaterThan', 'equal'
    switch ([string]$r.Type) {
        'Msi' {
            $r.Msi_Version = $Version
            if ([string]$r.Msi_VersionOperator -notin $ops) { $r.Msi_VersionOperator = 'greaterThanOrEqual' }
            if ($ProductCode -match '^\{[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}\}$') { $r.Msi_ProductCode = $ProductCode.ToUpperInvariant() }
        }
        'File' { $r.File_DetectionValue = $Version; if ([string]$r.File_Operator -notin $ops) { $r.File_Operator = 'greaterThanOrEqual' } }
        'Registry' { $r.Reg_DetectionValue = $Version; if ([string]$r.Reg_Operator -notin $ops) { $r.Reg_Operator = 'greaterThanOrEqual' } }
        'Script' {
            # Written anew in today's form (2.73.0) when it is this tool's "installed" script - an older version compare or the
            # one before 2.38.34 moves on with the release; its name pattern is kept as it is. An own script: only its version.
            $sc = [string]$r.Script_Content
            # Only when its version changes (sweep 2.74.0) - a save with the same version leaves it as it is.
            $curWant = if ($sc -match "(?m)^\`$pattern = '(?:[^']|'')*'; \`$want = '((?:[^']|'')*)'") { $Matches[1] -replace "''", "'" } else { $null }
            if ($curWant -ne $Version -and (Get-DetectionBlocks $r).Form -eq 'installed' -and $sc -match "(?m)^\`$pattern = '((?:[^']|'')*)'; \`$want = ") {
                $r.Script_Content = New-InstalledAppDetectionScript -Pattern ($Matches[1] -replace "''", "'") -Version $Version
                break
            }
            $lit = ConvertTo-PsLiteral $Version
            # The first such line only (sweep 2.72.0: a count of 1 there was read as RegexOptions.IgnoreCase).
            $rx = [regex]::new("(?m)^(\`$pattern = '(?:[^']|'')*'; \`$want = )'(?:[^']|'')*'")
            $r.Script_Content = $rx.Replace([string]$r.Script_Content, [System.Text.RegularExpressions.MatchEvaluator] { param($m) $m.Groups[1].Value + $lit }.GetNewClosure(), 1)
        }
    }
    return @{ Rule = $r; Changed = (($r | ConvertTo-Json -Compress -Depth 4) -ne $before) }
}

function Global:Format-ReleaseSpan {
    # Pure: a pilot's length for the reasons - hours below a day (a fast-track release), days otherwise.
    param([double]$Days)
    if ($Days -lt 1) { $h = [Math]::Floor($Days * 24); return "$h hour$(if ($h -ne 1) { 's' })" }
    $d = [Math]::Floor($Days); return "$d day$(if ($d -ne 1) { 's' })"
}

function Global:Get-ReleaseDecision {
    <#
      Pure: what to do with a pilot release now. -Counts: the pilot app's
      installed / failed / pending devices (Intune's install summary).
      -Policy: Days (in this ring at least this long - a fraction for a
      fast-track release counted in hours), MaxFailedPercent (of installed
      + failed), MinInstalled (devices). -Ring / -RingCount: which release
      ring the release is in (0 = the pilot groups) and how many there are.
      Action: promote (to everyone), advance (to the next ring), wait, or
      hold (something is wrong - a person looks).
    #>
    param([datetime]$ReleasedAt, [datetime]$Now, $Counts, $Policy, [int]$Ring = 0, [int]$RingCount = 1)
    $days = [double]$Policy.Days; $max = [double]$Policy.MaxFailedPercent; $min = [int]$Policy.MinInstalled
    $age = ($Now - $ReleasedAt).TotalDays
    $installed = [int]$Counts.installed; $failed = [int]$Counts.failed
    $tried = $installed + $failed
    $pct = if ($tried) { [Math]::Round(100.0 * $failed / $tried, 1) } else { 0 }
    $where = if ($RingCount -gt 1) { "ring $($Ring + 1) of $RingCount" } else { 'pilot' }
    $summary = "$installed installed, $failed failed$(if ([int]$Counts.pending) { ", $([int]$Counts.pending) pending" }) on $(if ($RingCount -gt 1) { 'release-ring' } else { 'pilot' }) devices"
    $span = if ($days -lt 1) { Format-ReleaseSpan $age } else { "$([Math]::Floor($age))" }
    # Held on a few tries too (2.73.0: one failure of one device held it within minutes) - from 3 tries, or once its time is up.
    if ($tried -and $pct -gt $max -and ($tried -ge 3 -or $age -ge $days)) { return @{ Action = 'hold'; Reason = "$summary - $pct % failed, more than the $max % allowed. Look at Install status, then promote or withdraw it." } }
    if ($age -lt $days) { return @{ Action = 'wait'; Reason = "$summary - in $where for $span of $(Format-ReleaseSpan $days)." } }
    # Not on without a single device that tried it (2.73.0: a minimum of 0 let an untried release go to everyone).
    if (-not $tried) {
        if ($age -ge 2 * [Math]::Max($days, 1)) { return @{ Action = 'hold'; Reason = "$summary - no device has tried it after $(Format-ReleaseSpan $age). Check the groups have devices." } }
        return @{ Action = 'wait'; Reason = "$summary - waiting for a device to try it." }
    }
    if ($installed -lt $min) {
        if ($age -ge 2 * [Math]::Max($days, 1)) { return @{ Action = 'hold'; Reason = "$summary - fewer than $min after $(Format-ReleaseSpan $age). Check the groups have devices." } }
        return @{ Action = 'wait'; Reason = "$summary - waiting for at least $min." }
    }
    $how = "$summary$(if ($tried) { " ($pct % failed)" }) after $(Format-ReleaseSpan $age)"
    if ($Ring -lt $RingCount - 1) { return @{ Action = 'advance'; Reason = "$how in $where - ready for the next ring." } }
    return @{ Action = 'promote'; Reason = "$how." }
}

function Global:Get-EffectiveReleaseRule {
    <#
      Pure: the rule a pilot release is judged by - the release policy,
      with the app's own values (releaseRule) over it; a fast-track
      release waits FastTrackHours instead of the days.
    #>
    param($Policy, $App, $Release)
    $rule = @{ Days = [double]$Policy.Days; MaxFailedPercent = [double]$Policy.MaxFailedPercent; MinInstalled = [int]$Policy.MinInstalled; Own = $false; FastTrack = $false }
    $own = if ($App) { $App.releaseRule } else { $null }
    if ($own) {
        if ($null -ne $own.days) { $rule.Days = [double]$own.days; $rule.Own = $true }
        if ($null -ne $own.maxFailedPercent) { $rule.MaxFailedPercent = [double]$own.maxFailedPercent; $rule.Own = $true }
        if ($null -ne $own.minInstalled) { $rule.MinInstalled = [int]$own.minInstalled; $rule.Own = $true }
    }
    if ($Release -and $Release.fastTrack) {
        $hours = [int]$Policy.FastTrackHours; if ($hours -lt 1) { $hours = 4 }
        $rule.Days = $hours / 24.0; $rule.FastTrack = $true
    }
    return $rule
}

function Global:Get-ReleaseRingGroups {
    # Pure: the groups a release in ring -Ring is assigned to - the pilot groups and every ring up to this one.
    param($Rings, [int]$Ring)
    $out = New-Object System.Collections.Generic.List[string]
    $list = @($Rings)
    for ($i = 0; $i -le $Ring -and $i -lt $list.Count; $i++) { foreach ($g in @($list[$i].Groups)) { if ($g -and -not $out.Contains([string]$g)) { $out.Add([string]$g) } } }
    return $out.ToArray()
}

function Global:ConvertFrom-ReleaseRingText {
    <#
      Pure: the release rings after the pilot groups, from Settings' text -
      one ring per line, "Name: group, group". @{ Rings; Error }.
    #>
    param([string]$Text)
    $rings = New-Object System.Collections.Generic.List[object]
    $n = 0
    foreach ($line in @(([string]$Text) -split "`r?`n")) {
        $n++
        $t = $line.Trim(); if (-not $t) { continue }
        $m = [regex]::Match($t, '^([^:]{1,60}):\s*(.+)$')
        if (-not $m.Success) { return @{ Rings = @(); Error = "Line ${n}: write it as ""Name: group, group""." } }
        $groups = @($m.Groups[2].Value -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ } | Select-Object -Unique)
        if (-not $groups.Count) { return @{ Rings = @(); Error = "Line ${n}: no group." } }
        $rings.Add([ordered]@{ Name = $m.Groups[1].Value.Trim(); Groups = $groups })
    }
    if ($rings.Count -gt 5) { return @{ Rings = @(); Error = 'At most five rings after the pilot groups.' } }
    return @{ Rings = $rings.ToArray(); Error = '' }
}

function Global:Get-ReleaseAssignmentSettings {
    <#
      Pure: the settings for a release's Required assignments (Win32):
      the install deadline (DeadlineDays after now; a fast-track release
      installs as soon as possible, in the foreground), the restart grace
      period and the notifications. $null when every one is Intune's
      default - the assignments are then sent without settings, as before.
    #>
    param($Policy, [bool]$FastTrack, [datetime]$NowUtc)
    $deadlineDays = if ($FastTrack) { 0 } else { [int]$Policy.DeadlineDays }
    $grace = [int]$Policy.RestartGraceMinutes
    $notif = [string]$Policy.Notifications; if ($notif -cnotin 'showAll', 'showReboot', 'hideAll') { $notif = 'showAll' }
    if (-not $FastTrack -and -not $deadlineDays -and -not $grace -and $notif -eq 'showAll') { return $null }
    $s = [ordered]@{ '@odata.type' = '#microsoft.graph.win32LobAppAssignmentSettings'; notifications = $notif
        deliveryOptimizationPriority = $(if ($FastTrack) { 'foreground' } else { 'notConfigured' }); installTimeSettings = $null; restartSettings = $null }
    if ($deadlineDays) { $s.installTimeSettings = [ordered]@{ useLocalTime = $false; startDateTime = $null; deadlineDateTime = $NowUtc.AddDays($deadlineDays).ToString('yyyy-MM-ddTHH:mm:ssZ', [Globalization.CultureInfo]::InvariantCulture) } }
    if ($grace) { $s.restartSettings = [ordered]@{ gracePeriodInMinutes = $grace; countdownDisplayBeforeRestartInMinutes = [Math]::Min(15, $grace); restartNotificationSnoozeDurationInMinutes = [Math]::Min(240, $grace) } }
    return $s
}

function Global:Get-DeviceAttentionItems {
    <#
      Pure (2.80.27): the nightly report's devices that need a look - from Intune's device list (Find-WebDevices' rows:
      lastSync, freeGB, totalGB, osVersion, compliance): not synced for 7 days, little free space (under 15 GB or 10 %),
      not compliant, an older Windows build than most have, behind on Windows updates (its build's update level older
      than the newest of the devices on the same build). One report item each (outcome 'devices'), the first ten
      named. -Now: the time to compare with.
    #>
    param([object[]]$Devices, [datetime]$Now = (Get-Date).ToUniversalTime())
    $build = { param($d) if ([string]$d.osVersion -match '^10\.0\.(\d+)') { [int]$Matches[1] } else { 0 } }
    $counts = @{}; foreach ($d in @($Devices)) { $b = & $build $d; if ($b) { $counts[$b] = 1 + [int]$counts[$b] } }
    # The update level most devices on a build have (sweep 2.80.32: the newest one - a pilot PC with next month's or the
    # optional preview update made every other device "behind"); a tie goes to the newer level.
    $revs = @{}; foreach ($d in @($Devices)) { if ([string]$d.osVersion -match '^10\.0\.(\d+)\.(\d+)') { $b = [int]$Matches[1]; $r = [int]$Matches[2]; if (-not $revs.ContainsKey($b)) { $revs[$b] = @{} }; $revs[$b][$r] = 1 + [int]$revs[$b][$r] } }
    $newest = @{}; foreach ($b in @($revs.Keys)) { $newest[$b] = [int](@($revs[$b].GetEnumerator() | Sort-Object @{ Expression = { $_.Value }; Descending = $true }, @{ Expression = { [int]$_.Key }; Descending = $true })[0].Key) }
    $most = if ($counts.Count) { [int](@($counts.GetEnumerator() | Sort-Object @{ Expression = { $_.Value }; Descending = $true }, @{ Expression = { [int]$_.Key }; Descending = $true })[0].Key) } else { 0 }
    $kinds = @(
        @{ Text = 'not synced for 7 days or more'; Hit = { param($d) $t = [datetime]::MinValue; [datetime]::TryParse([string]$d.lastSync, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::AdjustToUniversal, [ref]$t) -and $t.Year -gt 2000 -and ($Now - $t).TotalDays -ge 7 }; Say = { param($d) [string]$d.name } },
        @{ Text = 'with little free space'; Hit = { param($d) [double]$d.totalGB -gt 0 -and $null -ne $d.freeGB -and ([double]$d.freeGB -lt 15 -or [double]$d.freeGB / [double]$d.totalGB -lt 0.1) }; Say = { param($d) "$($d.name) ($($d.freeGB) GB free)" } },
        @{ Text = 'not compliant'; Hit = { param($d) [string]$d.compliance -match '^(noncompliant|error|conflict)$' }; Say = { param($d) [string]$d.name } },
        @{ Kind = 'older build'; Text = "on an older Windows build than most ($most)"; Hit = { param($d) $b = & $build $d; $b -gt 0 -and $most -gt 0 -and $b -lt $most }; Say = { param($d) "$($d.name) ($(& $build $d))" } },
        # Behind on Windows updates: its build's last number older than the newest of your devices on the same build.
        @{ Text = 'behind on Windows updates'; Hit = { param($d) if ([string]$d.osVersion -match '^10\.0\.(\d+)\.(\d+)') { [int]$Matches[2] -lt [int]$newest[[int]$Matches[1]] } else { $false } }; Say = { param($d) "$($d.name) ($($d.osVersion))" } }
    )
    $out = New-Object System.Collections.Generic.List[object]
    foreach ($k in $kinds) {
        $hit = @(@($Devices) | Where-Object { $_ -and (& $k.Hit $_) } | Sort-Object { [string]$_.name })
        if (-not $hit.Count) { continue }
        $names = @($hit | Select-Object -First 10 | ForEach-Object { & $k.Say $_ }) -join ', '
        # kind and names (sweep 2.80.32): which devices, to tell what is new since the night before (Set-DeviceAttentionKnown).
        $out.Add([ordered]@{ app = '(devices)'; outcome = 'devices'; text = "$($hit.Count) $($k.Text): $names$(if ($hit.Count -gt 10) { ", and $($hit.Count - 10) more" }) - Devices shows them."
                kind = $(if ($k.Kind) { [string]$k.Kind } else { [string]$k.Text }); names = @($hit | ForEach-Object { [string]$_.name }) })
    }
    return $out.ToArray()
}

function Global:Set-DeviceAttentionKnown {
    <#
      Pure (sweep 2.80.32): the device items (Get-DeviceAttentionItems) whose every device was in the same kind last night
      (-Last: kind -> device names) marked 'devices known' - those don't alert at the attention level. Compared by device,
      not by the line's text (free space or a version in it changed each night, so the same PC alerted every night).
    #>
    param([object[]]$Items, [hashtable]$Last = @{})
    foreach ($it in @($Items)) {
        if (-not $it) { continue }
        $was = @($Last[[string]$it.kind])
        $new = @(@($it.names) | Where-Object { $was -notcontains $_ })
        if (@($it.names).Count -and -not $new.Count) { $it.outcome = 'devices known' }
    }
    return @($Items)
}

function Global:Get-ManagedRunAlert {
    <#
      Pure: whether a run's report is worth an alert, and its text.
      -Level: off, attention (something failed, is on hold, is ready for a
      person, or was released / promoted / advanced), summary (every run, short), or always.
      @{ Send; Title; Lines }.
    #>
    param($Report, [string]$Level)
    $items = @($Report.items)
    $loud = @('failed', 'hold', 'ready', 'promoted', 'released', 'advanced', 'advance', 'withdrawn', 'drift', 'fixed', 'health', 'devices', 'cve')
    $hits = @($items | Where-Object { $loud -contains [string]$_.outcome })
    # summary (2.45.0): after every run, short - how many of each outcome, then only the apps something happened to.
    # A fast-track run (every 2 hours while one is in pilot) sends only what needs a look - the summary is the nightly run's.
    if ($Level -eq 'summary' -and $Report.fastTrack) { $Level = 'attention' }
    if ($Level -eq 'summary') {
        $quiet = @('current', 'available', 'wait', 'skipped', 'cleanup', 'unmanaged', 'older', 'backup', 'none')
        $order = @('failed', 'hold', 'withdrawn', 'throttled', 'ready', 'advance', 'released', 'raised', 'promoted', 'advanced', 'cleaned', 'groups', 'drift', 'fixed', 'health', 'devices', 'devices known', 'cve', 'cve known')
        $counts = @($order | ForEach-Object { $o = $_; $n = @($items | Where-Object { [string]$_.outcome -eq $o }).Count; if ($n) { "$n $o" } })
        $did = @($items | Where-Object { $quiet -notcontains [string]$_.outcome })
        $avail = @($items | Where-Object { [string]$_.outcome -eq 'available' }).Count
        $head = if ($counts.Count) { $counts -join ', ' } else { 'nothing changed' }
        $sumLines = @("Summary: $head$(if ($avail) { "; $avail with a newer version waiting" }).") + @($did | ForEach-Object { "$($_.app) - $($_.outcome): $($_.text)" })
        return @{ Send = $true; Title = "Managed updates, daily summary: $head$(if ($Report.planOnly) { ' (plan only)' })"; Lines = $sumLines }
    }
    $send = switch ($Level) { 'always' { $true } 'attention' { $hits.Count -gt 0 } default { $false } }
    $failed = [int]$Report.failed
    $title = "Managed updates: " + $(if ($failed) { "$failed failed" } elseif ($hits.Count) { "$($hits.Count) to look at" } else { 'nothing to do' }) + $(if ($Report.planOnly) { ' (plan only)' })
    $lines = @($(if ($Level -eq 'always') { $items } else { $hits }) | ForEach-Object { "$($_.app) - $($_.outcome): $($_.text)" })
    return @{ Send = $send; Title = $title; Lines = $lines }
}

function Global:Test-ReleaseWindow {
    <#
      Pure: may the nightly run release, advance or promote now? -Policy:
      ReleaseDays (weekday numbers, 0 = Sunday ... 6 = Saturday) and
      SkipLastWeek (not in a month's last seven days). @{ Open; Reason }.
      Fast-track releases and a person's own clicks don't ask.
    #>
    param([datetime]$Now, $Policy)
    $names = @('Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday')
    $days = @(@($Policy.ReleaseDays) | Where-Object { "$_" -match '^[0-6]$' } | ForEach-Object { [int]"$_" })
    if ($days.Count -and $days -notcontains [int]$Now.DayOfWeek) { return @{ Open = $false; Reason = "no releases on $($names[[int]$Now.DayOfWeek])s (release window: $(($days | Sort-Object | ForEach-Object { $names[$_].Substring(0, 3) }) -join ', '))" } }
    if ($Policy.SkipLastWeek -and $Now.Day -gt [DateTime]::DaysInMonth($Now.Year, $Now.Month) - 7) { return @{ Open = $false; Reason = "no releases in the last week of the month" } }
    return @{ Open = $true; Reason = '' }
}

function Global:Get-InstallErrorSummary {
    <#
      Pure: why devices failed, from install status rows (State, ErrorCode,
      Detail) - the failed ones grouped by error code, most common first.
      @{ Failed; Top = @(@{ code; detail; devices }); Text }.
    #>
    param($Rows, [int]$Top = 3)
    $failed = @(@($Rows) | Where-Object { $_ -and ([string]$_.State -match 'fail|error' -or ([string]$_.ErrorCode -and [string]$_.ErrorCode -notmatch '^(0|0x0+)$')) -and [string]$_.State -notmatch '^installed$' })
    $groups = @($failed | Group-Object { if ([string]$_.ErrorCode) { [string]$_.ErrorCode } else { '(no code)' } } | Sort-Object @{ Expression = 'Count'; Descending = $true }, @{ Expression = 'Name'; Descending = $false })
    $topList = @($groups | Select-Object -First $Top | ForEach-Object {
            $detail = @($_.Group | ForEach-Object { [string]$_.Detail } | Where-Object { $_ } | Select-Object -First 1)
            [ordered]@{ code = $_.Name; detail = $(if ($detail.Count) { $detail[0] } else { '' }); devices = $_.Count } })
    $text = if ($failed.Count) { (@($topList | ForEach-Object { "$($_.devices) device$(if ($_.devices -ne 1) { 's' }): $($_.code)$(if ($_.detail) { " ($($_.detail))" })" }) -join '; ') + $(if ($groups.Count -gt $Top) { "; $($groups.Count - $Top) other error(s)" }) } else { '' }
    return @{ Failed = $failed.Count; Top = $topList; Text = $text }
}

function Global:Test-AutoWithdraw {
    # Pure: should the nightly run withdraw a release by itself - failed at least -Percent (0 = never) of at least three devices that tried?
    param($Counts, [double]$Percent)
    if ($Percent -le 0) { return $false }
    $installed = [int]$Counts.installed; $failed = [int]$Counts.failed
    $tried = $installed + $failed
    return [bool]($tried -ge 3 -and (100.0 * $failed / $tried) -ge $Percent)
}

function Global:Get-CertificateHealth {
    # Pure: the connection certificate's state from its expiry - @{ Level = ok|warn|failed; Text }. Warns from 30 days ahead.
    param($NotAfter, [datetime]$Now)
    if (-not $NotAfter) { return @{ Level = 'failed'; Text = 'The connection certificate is not on this PC (CurrentUser\My or LocalMachine\My) - every Intune step fails.' } }
    $left = [Math]::Floor(([datetime]$NotAfter - $Now).TotalDays)
    $when = ([datetime]$NotAfter).ToString('yyyy-MM-dd')
    if ($left -lt 0) { return @{ Level = 'failed'; Text = "The connection certificate expired on $when - every Intune step fails. Make a new one (Settings > Connection) and upload it to the app registration." } }
    if ($left -le 30) { return @{ Level = 'warn'; Text = "The connection certificate expires in $left day$(if ($left -ne 1) { 's' }) ($when). Make a new one (Settings > Connection) and upload it to the app registration before then." } }
    return @{ Level = 'ok'; Text = "The connection certificate is valid until $when." }
}

function Global:Get-InventorySuggestions {
    <#
      Pure: apps worth adding to the catalog - Intune's inventory of apps on
      devices (displayName, version, deviceCount) grouped by name, on at
      least -MinDevices devices, not already in the catalog (its names and
      names on devices, also followed by a version or "(x64)"), and not
      parts of Windows or drivers. Most devices first.
    #>
    param($Detected, $Apps, [int]$MinDevices = 3, [int]$Max = 40)
    $known = @(@($Apps) | ForEach-Object { [string]$_.appName; [string]$_.detectedName } | Where-Object { $_ } | ForEach-Object { Get-InstalledNamePattern $_ })
    $system = '^(Microsoft (Visual C\+\+|Edge( Update| WebView2)?|Update Health Tools|\.NET|Windows Desktop Runtime|ASP\.NET|Intune Management Extension|Teams Meeting Add-in|OneDrive|GameInput|Policy Platform)|Windows |Update for |Security Update|Hotfix|Intel\(R\)|Realtek|NVIDIA|AMD |Dell |HP |Lenovo )'
    $byName = @{}
    foreach ($d in @($Detected)) {
        $name = ([string]$d.displayName).Trim()
        if (-not $name -or $name -match $system) { continue }
        $base = ($name -replace '(\s+((version|ver\.?)\s*)?(v?\d[\w.\-]*|\([^)]*\)))+\s*$', '').Trim()
        if (-not $base) { $base = $name }
        $hit = $false; foreach ($k in $known) { if ($name -match $k -or $base -match $k) { $hit = $true; break } }
        if ($hit) { continue }
        if (-not $byName.ContainsKey($base)) { $byName[$base] = @{ devices = 0; versions = New-Object System.Collections.Generic.List[string] } }
        $byName[$base].devices += [int]$d.deviceCount
        $v = [string]$d.version; if ($v -and -not $byName[$base].versions.Contains($v)) { $byName[$base].versions.Add($v) }
    }
    return @($byName.Keys | Where-Object { $byName[$_].devices -ge $MinDevices } | Sort-Object @{ Expression = { $byName[$_].devices }; Descending = $true }, @{ Expression = { $_ }; Descending = $false } | Select-Object -First $Max | ForEach-Object {
            [ordered]@{ name = $_; devices = $byName[$_].devices; versions = @($byName[$_].versions | Select-Object -First 5) } })
}

function Global:Get-GateVersion {
    <#
      Pure: the newest version a production catalog may release, when a
      test tenant's catalog gates it: the test catalog's current version of
      the same app (same Winget ID, else the same name) - only once it's
      newer than ours. @{ Version; Reason }; Version '' = nothing to release.
    #>
    param($App, $GateApps)
    $mine = [string]$(if ($App.metadata) { $App.metadata.appVersion })
    $twin = @(@($GateApps) | Where-Object { $_ -and (($App.wingetId -and [string]$_.wingetId -eq [string]$App.wingetId) -or (-not $App.wingetId -and [string]$_.appName -eq [string]$App.appName)) }) | Select-Object -First 1
    if (-not $twin) { return @{ Version = ''; Reason = 'not in the test catalog - nothing is released here until it is tested there' } }
    $theirs = [string]$(if ($twin.metadata) { $twin.metadata.appVersion })
    if (-not $theirs -or -not $twin.appId) { return @{ Version = ''; Reason = 'not deployed in the test tenant yet' } }
    if ((Compare-AppVersionText $mine $theirs) -ne 1) { return @{ Version = ''; Reason = "the test tenant is at $theirs - nothing newer approved" } }
    return @{ Version = $theirs; Reason = "$theirs is promoted in the test tenant" }
}

function Global:Get-GonePilotReplacement {
    <#
      Pure (2.38.89): the version that replaces a pilot release whose download is
      gone from winget - new pilot devices can't install it, so the pilot would
      wait for ever. -Latest is winget's newest version; -Gate, when a test
      tenant gates releases, Get-GateVersion's answer. @{ Version; Reason };
      Version '' = nothing to replace it with (the pilot stays as it is).
    #>
    param([string]$PilotVersion, [string]$Latest, [string[]]$Blocked = @(), $Gate = $null)
    $v = $Latest
    if ($null -ne $Gate) {
        if (-not $Gate.Version) { return @{ Version = ''; Reason = "the test tenant gates releases: $($Gate.Reason)" } }
        $v = [string]$Gate.Version
    }
    if (-not $v) { return @{ Version = ''; Reason = 'winget gave no newer version this time' } }
    if ((Compare-AppVersionText $PilotVersion $v) -ne 1) { return @{ Version = ''; Reason = "$(if ($null -ne $Gate) { 'the test tenant has' } else { 'winget has' }) nothing newer than $PilotVersion" } }
    if (@($Blocked) -contains $v) { return @{ Version = ''; Reason = "$v was withdrawn or rolled back before - release it by hand to try it again" } }
    return @{ Version = $v; Reason = "$v replaces it" }
}

function Global:Get-MonthlyReportData {
    <#
      Pure: a month's managed-updates summary from the nightly reports
      (started, items, trend): what was released, promoted, advanced,
      withdrawn, held or failed, per app, and the share of devices on the
      current version at the start and end of the month.
    #>
    param($Reports, [string]$Month)
    $inMonth = @(@($Reports) | Where-Object { $_ -and ([string]$_.started).StartsWith($Month) } | Sort-Object { [string]$_.started })
    $events = New-Object System.Collections.Generic.List[object]
    $kinds = @('released', 'promoted', 'advanced', 'withdrawn', 'hold', 'failed', 'drift', 'health')
    $seen = @{}
    foreach ($r in $inMonth) {
        foreach ($i in @($r.items)) {
            if ($kinds -notcontains [string]$i.outcome) { continue }
            $key = "$($i.app)|$($i.outcome)|$($i.text)"
            if ($seen.ContainsKey($key)) { continue }
            $seen[$key] = $true
            $events.Add([ordered]@{ at = ([string]$r.started); app = [string]$i.app; outcome = [string]$i.outcome; text = [string]$i.text })
        }
    }
    $trend = @($inMonth | Where-Object { $_.trend -and $null -ne $_.trend.onCurrentPercent })
    $count = { param($o) @($events | Where-Object { $_.outcome -eq $o }).Count }
    return [ordered]@{ month = $Month; runs = $inMonth.Count
        released = (& $count 'released'); promoted = (& $count 'promoted'); withdrawn = (& $count 'withdrawn'); held = (& $count 'hold'); failed = (& $count 'failed')
        startPercent = $(if ($trend.Count) { $trend[0].trend.onCurrentPercent } else { $null }); endPercent = $(if ($trend.Count) { $trend[-1].trend.onCurrentPercent } else { $null })
        events = $events.ToArray() }
}

# ---------------------------------------------------------------- adding apps: winget details, installers, script apps

function Global:Get-WingetShowLabelMap {
    <#
      Pure: winget show's labels (lowercase) -> the field they fill. winget
      writes them in Windows' display language, so the common translations
      are here too (German, French, Spanish, Italian, Portuguese, Dutch).
      A label that isn't known is just left out.
    #>
    $m = @{}
    $add = { param($Field, [string[]]$Labels) foreach ($l in $Labels) { $m[$l.ToLowerInvariant()] = $Field } }
    & $add 'Version' @('Version', ('Versi' + [char]0xF3 + 'n'), 'Versione', ('Vers' + [char]0xE3 + 'o'), 'Versie')
    & $add 'Publisher' @('Publisher', 'Herausgeber', ([string][char]0xC9 + 'diteur'), 'Editeur', 'Editor', 'Publicador', 'Autore', 'Uitgever')
    & $add 'SupportUrl' @('Publisher Support Url', 'Herausgeber-Support-URL', 'Support-URL des Herausgebers', ("URL du support de l'" + [char]0xE9 + 'diteur'), 'URL de soporte del editor', "URL dell'assistenza dell'editore", 'URL de suporte do editor', 'Ondersteunings-URL van uitgever')
    & $add 'PublisherUrl' @('Publisher Url', 'Herausgeber-URL', ("URL de l'" + [char]0xE9 + 'diteur'), 'URL del editor', 'URL del publicador', "URL dell'editore", 'URL do editor', 'Uitgever-URL')
    & $add 'Description' @('Description', 'Short Description', 'Beschreibung', 'Kurzbeschreibung', ('Descripci' + [char]0xF3 + 'n'), 'Descrizione', ('Descri' + [char]0xE7 + [char]0xE3 + 'o'), 'Beschrijving')
    & $add 'Homepage' @('Homepage', 'Startseite', "Page d'accueil", ('P' + [char]0xE1 + 'gina principal'), ('P' + [char]0xE1 + 'gina inicial'), 'Home page', 'Startpagina')
    & $add 'License' @('License', 'Lizenz', 'Licence', 'Licencia', 'Licenza', ('Licen' + [char]0xE7 + 'a'), 'Licentie')
    & $add 'PrivacyUrl' @('Privacy Url', 'Datenschutz-URL', ('URL de confidentialit' + [char]0xE9), 'URL de privacidad', 'URL della privacy', 'URL de privacidade', 'Privacy-URL')
    & $add 'Tags' @('Tags', 'Markierungen', 'Balises', 'Etiquetas', 'Etichette', 'Marcas')
    & $add 'Author' @('Author', 'Autor', 'Auteur', 'Autore', 'Auteur(s)')
    return $m
}
function Global:Get-AppDetailsFill {
    <#
      Pure: what Fill in details sets on an app - only fields that are empty
      now (a description equal to the app's name counts as empty: Add apps
      writes the name when it has nothing better), never the App version.
      -Details: what winget show says (ConvertFrom-WingetShowOutput), or an
      installer's own (ProductName, Manufacturer). Returns an ordered field ->
      value list (empty when there's nothing to fill).
    #>
    param($Metadata, $Details, [string]$AppName, [string]$DefaultOwner)
    # A field the app's settings don't have at all counts as empty ('' - never $null, which has no .Trim()).
    $now = { param($k) $v = if ($Metadata -and $Metadata.PSObject.Properties[$k]) { $Metadata.$k } else { $null }; if ($null -eq $v) { '' } else { [string]$v } }
    $url = { param($u) $t = ([string]$u).Trim(); if ($t -match '^https?://[^\s"<>]{3,500}$') { $t } else { '' } }
    $out = [ordered]@{}
    $publisher = ([string]$Details.Publisher).Trim()
    if ($publisher -and -not (& $now 'publisher').Trim()) { $out.publisher = $publisher.Substring(0, [Math]::Min($publisher.Length, 200)) }
    $desc = ([string]$Details.Description).Trim()
    $haveDesc = (& $now 'description').Trim()
    if ($desc -and (-not $haveDesc -or $haveDesc -eq ([string]$AppName).Trim())) { $out.description = $desc.Substring(0, [Math]::Min($desc.Length, 2000)) }
    # The package's homepage; else the publisher's site; else its support page - any of them tells people where the app comes from.
    $info = & $url $(if ($Details.Homepage) { $Details.Homepage } elseif ($Details.PublisherUrl) { $Details.PublisherUrl } else { $Details.SupportUrl })
    if ($info -and -not (& $now 'informationUrl').Trim()) { $out.informationUrl = $info }
    $privacy = & $url $Details.PrivacyUrl
    if ($privacy -and -not (& $now 'privacyUrl').Trim()) { $out.privacyUrl = $privacy }
    $dev = ([string]$(if ($Details.Author) { $Details.Author } else { $Details.Publisher })).Trim()
    if ($dev -and -not (& $now 'developer').Trim()) { $out.developer = $dev.Substring(0, [Math]::Min($dev.Length, 200)) }
    $owner = ([string]$DefaultOwner).Trim()
    if ($owner -and -not (& $now 'owner').Trim()) { $out.owner = $owner }
    return $out
}

function Global:ConvertFrom-WingetShowOutput {
    <#
      Pure: "winget show --id X --exact" as @{ Name; Id; Version; Publisher;
      PublisherUrl; Description; Homepage; License; PrivacyUrl; Tags }. Keys
      are at the start of a line ("Key: value"); a value can continue on
      indented lines (a long description, the tags).
    #>
    param([string]$Text)
    $out = [ordered]@{ Name = ''; Id = ''; Version = ''; Publisher = ''; PublisherUrl = ''; SupportUrl = ''; Author = ''; Description = ''; Homepage = ''; License = ''; PrivacyUrl = ''; Tags = @() }
    $map = Get-WingetShowLabelMap
    $key = ''
    foreach ($raw in @(([string]$Text) -split "`r?`n")) {
        # After a progress spinner's last carriage return; control characters out.
        $line = (([string]$raw) -split "`r")[-1] -replace '[\x00-\x08\x0B\x0C\x0E-\x1F]', ''
        # "Found 7-Zip [7zip.7zip]" ("Gefunden ...", "Trouve ..." in other Windows languages): the first line ending in [Id].
        $m = [regex]::Match($line, '^\S+\s+(.+?)\s+\[([A-Za-z0-9][A-Za-z0-9.\-_+]*)\]\s*$')
        if ($m.Success -and -not $out.Id) { $out.Name = $m.Groups[1].Value.Trim(); $out.Id = $m.Groups[2].Value.Trim(); $key = ''; continue }
        $m = [regex]::Match($line, "^(\p{L}[\p{L} '\-]*?):\s*(.*)$")
        if ($m.Success) {
            $k = $m.Groups[1].Value.ToLowerInvariant()
            $key = if ($map.ContainsKey($k)) { $map[$k] } else { '' }
            if ($key -eq 'Description' -and $out.Description) { $key = ''; continue }
            if ($key -eq 'Tags') { if ($m.Groups[2].Value.Trim()) { $out.Tags = @($m.Groups[2].Value.Trim()) } }
            elseif ($key) { $out[$key] = $m.Groups[2].Value.Trim() }
            continue
        }
        if ($key -and $line -match '^\s+\S') {
            $v = $line.Trim()
            if ($key -eq 'Tags') { $out.Tags = @($out.Tags) + $v }
            elseif ($key -eq 'Description') { $out.Description = ($out.Description + ' ' + $v).Trim() }
            continue
        }
        if ($line -notmatch '^\s') { $key = '' }
    }
    return $out
}

function Global:Get-InstallerKind {
    # Pure: an .exe installer's maker from strings in its first megabytes - inno, nsis, installshield, burn (WiX bundle), advanced (Advanced Installer), or '' when unknown.
    param([string]$Sample)
    if ($Sample -match 'Inno Setup') { return 'inno' }
    if ($Sample -match 'Nullsoft|NSIS Error') { return 'nsis' }
    if ($Sample -match 'WixBundle|\.wixburn|WiX Toolset') { return 'burn' }
    if ($Sample -match 'InstallShield') { return 'installshield' }
    if ($Sample -match 'Advanced Installer') { return 'advanced' }
    return ''
}

function Global:Get-InstallerProposal {
    <#
      Pure: how to deploy an installer, from what was read from it -
      -Info: @{ Kind = msi|exe; FileName; ProductName; Manufacturer;
      ProductVersion; ProductCode; ExeKind }. @{ Name; Publisher; Version;
      InstallCommand; UninstallCommand; Detection; NeedsUninstallScript;
      Notes = @(); ManagedOk }. MSI: msiexec, the product code and a
      version check (managed updates possible). EXE: the maker's silent
      switch, an uninstall script that finds the app's own uninstaller,
      and a detection script by the name and version Windows lists.
    #>
    param($Info)
    $file = [string]$Info.FileName
    $name = ([string]$Info.ProductName).Trim()
    # From the file's own name - it may be a path in an uploaded folder (Setup\setup.exe), on any system.
    if (-not $name) { $name = ([System.IO.Path]::GetFileNameWithoutExtension(($file -split '[\\/]')[-1]) -replace '[_\-.]+(x64|x86|amd64|win64|win32|setup|installer|install)$', '' -replace '[_]+', ' ' -replace '\s+v?\d[\d.]*$', '').Trim() }
    $version = ([string]$Info.ProductVersion).Trim() -replace '[^0-9A-Za-z.\-+_].*$', ''
    $notes = New-Object System.Collections.Generic.List[string]
    $p = [ordered]@{ Name = $name; Publisher = ([string]$Info.Manufacturer).Trim(); Version = $version; InstallCommand = ''; UninstallCommand = ''; Detection = $null; NeedsUninstallScript = $false; Notes = $null; ManagedOk = $false }
    $ps = '%SystemRoot%\sysnative\WindowsPowerShell\v1.0\powershell.exe -NoProfile -ExecutionPolicy Bypass -File'
    if ([string]$Info.Kind -eq 'msi') {
        $p.InstallCommand = "msiexec /i `"$file`" /qn /norestart"
        $code = [string]$Info.ProductCode
        if ($code -match '^\{[0-9A-Fa-f-]{36}\}$') {
            $p.UninstallCommand = "msiexec /x $($code.ToUpperInvariant()) /qn /norestart"
            $p.Detection = [ordered]@{ Type = 'Msi'; Msi_ProductCode = $code.ToUpperInvariant(); Msi_VersionOperator = $(if ($version) { 'greaterThanOrEqual' } else { 'notConfigured' }); Msi_Version = $version }
            $p.ManagedOk = [bool]$version
        }
        else { $notes.Add("The MSI's product code couldn't be read - set the uninstall command and the detection rule in the editor.") }
        $p.Notes = $notes.ToArray()
        return $p
    }
    # The maker's silent switches - one table (Get-ExeSilentSwitches), which the editor's blocks read too.
    $switches = Get-ExeSilentSwitches ([string]$Info.ExeKind)
    $p.InstallCommand = "`"$file`"$(if ($switches) { " $switches" })"
    if (-not $switches) { $notes.Add("The installer's maker wasn't recognised - add its silent switch to the install command (the vendor's documentation, or try /S, /quiet or /silent).") }
    $p.UninstallCommand = "$ps .\Uninstall.ps1"
    $p.NeedsUninstallScript = $true
    $label = if ($name) { $name } else { $file }
    $p.Detection = [ordered]@{ Type = 'Script'; Script_Content = (New-InstalledAppDetectionScript -DisplayName $label -Version $version) }
    $notes.Add("Detected by the name and version Windows lists under Apps ('$label' $(if ($version) { "$version or newer" } else { 'any version' })) - check that name after a test install. For managed updates, switch to a file rule by version.")
    $p.Notes = $notes.ToArray()
    return $p
}

function Global:New-InstalledAppDetectionScript {
    # Pure: a detection script - the app is installed when Windows lists it (Uninstall keys, both views) by -DisplayName (exactly, or with a version or "(x64)" after it) with -Version or newer.
    # -Pattern (2.73.0): the pattern as it is (a release writes the script anew, keeping it); -CompareV2: the compare before 2.73.0.
    param([string]$DisplayName, [string]$Version, [string]$Pattern, [switch]$CompareV2, [switch]$CompareV3, [switch]$CompareV4)
    $pat = ConvertTo-PsLiteral $(if ($Pattern) { $Pattern } else { Get-InstalledNamePattern $DisplayName }); $v = ConvertTo-PsLiteral $Version
    return @"
$(Get-DeviceVersionCompareScript -V2:$CompareV2 -V3:$CompareV3 -V4:$CompareV4)
`$pattern = $pat; `$want = $v
# The user's entries too (2.38.34): an app installed per user, in the user's context, is listed only there.
`$keys = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*'
foreach (`$e in @(Get-ItemProperty -Path `$keys -ErrorAction SilentlyContinue | Where-Object { [string]`$_.DisplayName -match `$pattern })) {
    if (-not `$want) { Write-Output 'Installed'; exit 0 }
    # Part by part (2.38.34): a version cast refused "24" and five-part versions, so an updated app never counted.
    if ((Compare-Version `$want ([string]`$e.DisplayVersion)) -ge 0) { Write-Output 'Installed'; exit 0 }
}
exit 0
"@
}

function Global:Get-OlderEntriesScriptBlock {
    <#
      Pure (2.80.79): the lines a device script uses to find the entries of a program OLDER than -OlderThan - and only where
      that version (or a newer one) is there too: an update that installed beside the old one (7-Zip's MSI, a copy one user
      installed) left it behind. Where the current version isn't there, nothing counts as old - the only copy is never
      removed. Needs $pattern and $keys; sets $older, $machine, $users (Get-IcaUserEntries, where the script has it),
      $all (both), $new (the current or newer entries). PowerShell 5.1.
    #>
    param([string]$OlderThan)
    $lit = ConvertTo-PsLiteral $OlderThan
    return @'
$older = OLDER_LIT
# Numbers part by part (19.00.00.0 before 26.06); the version from DisplayVersion, else from the name ("7-Zip 19.00").
function Get-IcaVersionParts([string]$v) { @([regex]::Matches($v, '\d+') | ForEach-Object { [long]$_.Value }) }
function Test-IcaOlder([string]$a, [string]$b) {
    $x = @(Get-IcaVersionParts $a); $y = @(Get-IcaVersionParts $b); if (-not $x.Count -or -not $y.Count) { return $false }
    for ($i = 0; $i -lt [Math]::Max($x.Count, $y.Count); $i++) { $p = if ($i -lt $x.Count) { $x[$i] } else { 0 }; $q = if ($i -lt $y.Count) { $y[$i] } else { 0 }; if ($p -lt $q) { return $true }; if ($p -gt $q) { return $false } }
    return $false
}
function Get-IcaEntryVersion($e) { if ([string]$e.DisplayVersion) { [string]$e.DisplayVersion } else { [regex]::Match([string]$e.DisplayName, '\d+(\.\d+)+').Value } }
$machine = @(Get-ItemProperty -Path $keys -ErrorAction SilentlyContinue | Where-Object { [string]$_.DisplayName -match $pattern })
$users = @(if (Get-Command Get-IcaUserEntries -ErrorAction SilentlyContinue) { Get-IcaUserEntries })
$all = $machine + @($users | ForEach-Object { $_.Entry })
$new = @($all | Where-Object { $v = Get-IcaEntryVersion $_; $v -and -not (Test-IcaOlder $v $older) })
if (-not $new.Count) { Write-Output "$older (or newer) isn't here - the only copy isn't removed."; exit 0 }
'@.Replace('OLDER_LIT', $lit)
}

function Global:New-RemovedAppDetectionScript {
    # Pure (2.80.27): the detection of an app that removes another - "installed" (exit 0) once Windows lists nothing by
    # -DisplayName (exactly, or with a version or "(x64)" after it) in any Uninstall key; still there: not yet (exit 1).
    param([string]$DisplayName, [string]$OlderThan)
    $pat = ConvertTo-PsLiteral (Get-InstalledNamePattern $DisplayName)
    if ($OlderThan) {
        # 2.80.79: "removed" once no entry older than -OlderThan is left beside the current one (or the current isn't there).
        return @"
`$pattern = $pat
`$keys = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*', 'Registry::HKEY_USERS\S-1-*\Software\Microsoft\Windows\CurrentVersion\Uninstall\*'
$(Get-OlderEntriesScriptBlock -OlderThan $OlderThan)
if (@(`$all | Where-Object { Test-IcaOlder (Get-IcaEntryVersion `$_) `$older }).Count) { exit 1 }
Write-Output 'Removed'
exit 0
"@
    }
    return @"
`$pattern = $pat
# The PC's programs and (2.80.34) those installed for one user only, of the users signed in (their hives are loaded).
`$keys = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*', 'Registry::HKEY_USERS\S-1-*\Software\Microsoft\Windows\CurrentVersion\Uninstall\*'
if (@(Get-ItemProperty -Path `$keys -ErrorAction SilentlyContinue | Where-Object { [string]`$_.DisplayName -match `$pattern }).Count) { exit 1 }
Write-Output 'Removed'
exit 0
"@
}

function Global:New-InstalledAppUninstallScript {
    # Pure: Uninstall.ps1 for an .exe app - runs the uninstaller Windows lists for -DisplayName (exactly, or with a version or "(x64)" after it), silently.
    # -All (sweep 2.80.32, Remove from devices): every entry Windows lists under the name, not the first only - a program
    # listed twice (64-bit and 32-bit) was still found after the install, which then failed on every device.
    param([string]$DisplayName, [string]$ExeKind, [switch]$All, [string]$OlderThan)
    $pat = ConvertTo-PsLiteral (Get-InstalledNamePattern $DisplayName)
    if ($All) { return (New-InstalledAppUninstallAllScript -Pattern $pat -OlderThan $OlderThan) }
    $sw = switch ($ExeKind) { 'inno' { '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART' } 'nsis' { '/S' } 'burn' { '/uninstall /quiet /norestart' } 'installshield' { '/s' } default { '/S' } }
    return @"
# Uninstalls the app: the uninstaller Windows lists for it, silently. Written by Intune App Catalog.
`$pattern = $pat
`$keys = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*'
`$entry = @(Get-ItemProperty -Path `$keys -ErrorAction SilentlyContinue | Where-Object { [string]`$_.DisplayName -match `$pattern }) | Select-Object -First 1
if (-not `$entry) { Write-Output 'Not installed.'; exit 0 }
if (`$entry.PSChildName -match '^\{[0-9A-Fa-f-]{36}\}$' -and `$entry.UninstallString -match 'msiexec') {
    `$p = Start-Process msiexec.exe -ArgumentList "/x `$(`$entry.PSChildName) /qn /norestart" -Wait -PassThru; exit `$p.ExitCode
}
`$cmd = if (`$entry.QuietUninstallString) { [string]`$entry.QuietUninstallString } else { [string]`$entry.UninstallString + ' $sw' }
`$m = [regex]::Match(`$cmd, '^\s*"([^"]+)"\s*(.*)$')
# Unquoted, with spaces in the path ("C:\Program Files\App\uninst.exe /S" - NSIS often writes it so): up to the first .exe.
if (-not `$m.Success) { `$m = [regex]::Match(`$cmd, '(?i)^\s*(.+?\.exe)(?:\s+(.*))?`$') }
if (-not `$m.Success) { Write-Output "Can't read the uninstall command: `$cmd"; exit 1 }
# An Inno Setup uninstaller (unins000.exe - Git, Notepad++ ...): /VERYSILENT /SUPPRESSMSGBOXES (2.80.61) - its /SILENT or /S
# showed a window or a message box nobody sees as SYSTEM, and it waited until Intune gave up.
`$a = `$m.Groups[2].Value; if (`$m.Groups[1].Value -match '(?i)\\unins\d{3}\.exe`$') { `$a = '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART' }
`$p = Start-Process -FilePath `$m.Groups[1].Value -ArgumentList `$a -Wait -PassThru
if (`$p.ExitCode -in 1641, 3010) { exit `$p.ExitCode }
# Inno Setup's and NSIS's uninstallers start a copy of themselves from the temp folder and return at once: up to five
# minutes for the app to leave Windows' list - else the detection, run right after, still finds it and the uninstall
# counts as failed although it finishes a moment later.
for (`$i = 0; `$i -lt 60 -and (Test-Path -LiteralPath `$entry.PSPath); `$i++) { Start-Sleep -Seconds 5 }
if (Test-Path -LiteralPath `$entry.PSPath) { Write-Output "Still installed after 5 minutes (the uninstaller ended with `$(`$p.ExitCode))."; exit `$(if (`$p.ExitCode) { `$p.ExitCode } else { 1 }) }
exit 0
"@
}

function Global:New-InstalledAppUninstallAllScript {
    <#
      Pure (sweep 2.80.32): New-InstalledAppUninstallScript -All - each entry Windows lists under -Pattern (a PowerShell
      literal) uninstalled in turn, silently; the first failure's code, else a restart's (3010/1641), else 0.
      2.80.87 (security): what one user's own list says is run AS THAT USER, never as SYSTEM. Anybody can write their own
      HKEY_CURRENT_USER: an entry there with the program's name and any command ran with the PC's highest rights. Which
      list an entry comes from is known by where it was read, not by anything written in it.
    #>
    param([string]$Pattern, [string]$OlderThan)
    $sel = if ($OlderThan) { (Get-OlderEntriesScriptBlock -OlderThan $OlderThan) + "`n" + '$old = { Test-IcaOlder (Get-IcaEntryVersion $_) $older }; $entries = @($machine | Where-Object $old); $userEntries = @($users | Where-Object { @($_.Entry | Where-Object $old).Count })' }
    else { '$entries = @(Get-ItemProperty -Path $keys -ErrorAction SilentlyContinue | Where-Object { [string]$_.DisplayName -match $pattern }); $userEntries = @(Get-IcaUserEntries)' }
    return @'
# Uninstalls every entry Windows lists for the program, silently. Written by Intune App Catalog.
$pattern = PATTERN_LIT
# The PC's programs, and SYSTEM's own (only SYSTEM can write there): run as SYSTEM.
$keys = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*', 'Registry::HKEY_USERS\S-1-5-18\Software\Microsoft\Windows\CurrentVersion\Uninstall\*'
USER_ENTRIES
function Get-IcaUninstallCommand($Entry) {
    # @(program, arguments) that take -Entry off silently; $null when its command can't be read.
    if ($Entry.PSChildName -match '^\{[0-9A-Fa-f-]{36}\}$' -and [string]$Entry.UninstallString -match 'msiexec') { return @('msiexec.exe', "/x $($Entry.PSChildName) /qn /norestart") }
    $cmd = if ($Entry.QuietUninstallString) { [string]$Entry.QuietUninstallString } else { [string]$Entry.UninstallString + ' /S' }
    $m = [regex]::Match($cmd, '^\s*"([^"]+)"\s*(.*)$')
    if (-not $m.Success) { $m = [regex]::Match($cmd, '(?i)^\s*(.+?\.exe)(?:\s+(.*))?$') }
    if (-not $m.Success) { return $null }
    # An Inno Setup uninstaller (unins000.exe - Git, Notepad++ ...) quite silent (2.80.61): its /SILENT or /S showed a window
    # or a message box nobody sees as SYSTEM, and it waited until Intune gave up.
    $a = $m.Groups[2].Value; if ($m.Groups[1].Value -match '(?i)\\unins\d{3}\.exe$') { $a = '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART' }
    return @($m.Groups[1].Value, $a)
}
function Wait-IcaEntryGone($Path, [int]$Rounds) {
    # Inno Setup's and NSIS's uninstallers return at once and finish from a copy - five seconds a round for the entry to go.
    for ($i = 0; $i -lt $Rounds -and (Test-Path -LiteralPath $Path); $i++) { Start-Sleep -Seconds 5 }
    return -not (Test-Path -LiteralPath $Path)
}
SELECT_ENTRIES
if (-not $entries.Count -and -not $userEntries.Count) { Write-Output 'Not installed.'; exit 0 }
$fail = 0; $reboot = 0
foreach ($entry in $entries) {
    $run = Get-IcaUninstallCommand $entry
    if (-not $run) { Write-Output "Can't read the uninstall command of $($entry.DisplayName)."; if (-not $fail) { $fail = 1 }; continue }
    if ($run[0] -eq 'msiexec.exe') {
        $p = Start-Process msiexec.exe -ArgumentList $run[1] -Wait -PassThru
        if ($p.ExitCode -in 1641, 3010) { $reboot = $p.ExitCode } elseif ($p.ExitCode -notin 0, 1605 -and -not $fail) { $fail = $p.ExitCode }
        continue
    }
    $p = if ([string]$run[1]) { Start-Process -FilePath $run[0] -ArgumentList $run[1] -Wait -PassThru } else { Start-Process -FilePath $run[0] -Wait -PassThru }
    if ($p.ExitCode -in 1641, 3010) { $reboot = $p.ExitCode; continue }
    if (-not (Wait-IcaEntryGone $entry.PSPath 60) -and -not $fail) { Write-Output "$($entry.DisplayName) still installed after 5 minutes (its uninstaller ended with $($p.ExitCode))."; $fail = $(if ($p.ExitCode) { $p.ExitCode } else { 1 }) }
}
# Installed for one user only: their own command with their own rights - a task for that user, run once, never elevated.
foreach ($u in $userEntries) {
    $run = Get-IcaUninstallCommand $u.Entry
    if (-not $run) { Write-Output "Can't read the uninstall command of $($u.Entry.DisplayName) (installed for one user)."; if (-not $fail) { $fail = 1 }; continue }
    $task = 'IntuneAppCatalog-Uninstall-' + [guid]::NewGuid().ToString('N')
    try {
        $act = if ([string]$run[1]) { New-ScheduledTaskAction -Execute $run[0] -Argument $run[1] } else { New-ScheduledTaskAction -Execute $run[0] }
        $prn = New-ScheduledTaskPrincipal -UserId $u.Sid -LogonType Interactive -RunLevel Limited
        $set = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Minutes 10)
        [void](Register-ScheduledTask -TaskName $task -Action $act -Principal $prn -Settings $set -Force -ErrorAction Stop)
        Start-ScheduledTask -TaskName $task -ErrorAction Stop
        if (-not (Wait-IcaEntryGone $u.Path 60)) { Write-Output "$($u.Entry.DisplayName) (installed for one user) is still there after 5 minutes."; if (-not $fail) { $fail = 1 } }
    }
    catch { Write-Output "$($u.Entry.DisplayName) (installed for one user) couldn't be removed as that user: $($_.Exception.Message)"; if (-not $fail) { $fail = 1 } }
    finally { Unregister-ScheduledTask -TaskName $task -Confirm:$false -ErrorAction SilentlyContinue }
}
if ($fail) { exit $fail }
exit $reboot
'@.Replace('USER_ENTRIES', (Get-UserEntriesScriptBlock)).Replace('SELECT_ENTRIES', $sel).Replace('PATTERN_LIT', $Pattern)
}

function Global:Get-UserEntriesScriptBlock {
    # Pure (2.80.87): the lines a device script uses to list what is installed for one user only, of the people signed in
    # (their registry is loaded): @{ Sid; Path; Entry } each - the user from where it was read. Needs $pattern. PowerShell 5.1.
    return @'
function Get-IcaUserEntries {
    foreach ($h in @(Get-ChildItem -LiteralPath 'Registry::HKEY_USERS' -ErrorAction SilentlyContinue)) {
        $sid = [string]$h.PSChildName
        if ($sid -notmatch '^S-1-(5-21|12-1)-[\d-]+$') { continue }
        foreach ($k in @(Get-ChildItem -LiteralPath "Registry::HKEY_USERS\$sid\Software\Microsoft\Windows\CurrentVersion\Uninstall" -ErrorAction SilentlyContinue)) {
            $path = [string]$k.PSPath
            $e = Get-ItemProperty -LiteralPath $path -ErrorAction SilentlyContinue
            if ($e -and [string]$e.DisplayName -match $pattern) { [pscustomobject]@{ Sid = $sid; Path = $path; Entry = $e } }
        }
    }
}
'@
}

function Global:Update-RemovalAppScript {
    # Pure (2.80.87): an Install.ps1 this app wrote for "Remove <program>" before 2.80.87 - it ran what a user's own list
    # says as SYSTEM - as it is written now: the same program, the same version limit. '' when -Text isn't such a script.
    param([string]$Text)
    if ($Text -notmatch '(?m)^# Uninstalls every entry Windows lists for the program, silently\. Written by Intune App Catalog\.' -or $Text -match 'Get-IcaUserEntries') { return '' }
    $lit = "'(?:[^'\u2018\u2019\u201A\u201B\r\n]|(['\u2018\u2019\u201A\u201B])\1)*'"
    $p = [regex]::Match($Text, '(?m)^\$pattern = (?<v>' + $lit + ')\s*$'); if (-not $p.Success) { return '' }
    $o = [regex]::Match($Text, "(?m)^\`$older = '(?<v>\d[0-9A-Za-z.+\-]*)'\s*$")
    return (New-InstalledAppUninstallAllScript -Pattern $p.Groups['v'].Value -OlderThan $(if ($o.Success) { $o.Groups['v'].Value } else { '' }))
}

function Global:Get-ScriptAppTemplates {
    # Pure: the starting points for a script app: @(@{ id; label; install; uninstall }), with the app's name and version filled in. Each install writes the version marker the detection rule reads.
    param([string]$Name, [string]$Version)
    # Quoted for PowerShell (ConvertTo-PsLiteral): a name or version can't end a string in the scripts.
    $key = ConvertTo-PsLiteral ("HKLM:\SOFTWARE\IntuneAppCatalog\Apps\" + ([string]$Name -replace '[\\/]', '-')); $ver = ConvertTo-PsLiteral $Version; $folderName = ConvertTo-PsLiteral ([string]$Name -replace '[\\/:*?"<>|]', '-')
    $marker = @"
# The version marker Intune's detection rule reads (HKLM\SOFTWARE\IntuneAppCatalog\Apps\<name>, Version) - keep it last.
New-Item -Path $key -Force | Out-Null
Set-ItemProperty -LiteralPath $key -Name Version -Value $ver
"@
    $unmarker = "Remove-Item -LiteralPath $key -Recurse -Force -ErrorAction SilentlyContinue"
    $head = "`$ErrorActionPreference = 'Stop'`r`n# Runs as SYSTEM from the package folder (every file you put in Packages\<app> is next to it).`r`n"
    return @(
        [ordered]@{ id = 'installer'; label = 'Run an installer with arguments'
            install = $head + "`$p = Start-Process -FilePath (Join-Path `$PSScriptRoot 'setup.exe') -ArgumentList '/S' -Wait -PassThru`r`nif (`$p.ExitCode -notin 0, 1641, 3010) { exit `$p.ExitCode }`r`n" + $marker + "`r`nexit `$p.ExitCode"
            uninstall = $head + "`$p = Start-Process -FilePath (Join-Path (Join-Path `$env:ProgramFiles $folderName) 'uninstall.exe') -ArgumentList '/S' -Wait -PassThru`r`n$unmarker`r`nexit `$p.ExitCode" },
        [ordered]@{ id = 'files'; label = 'Copy files to Program Files'
            install = $head + "`$target = Join-Path `$env:ProgramFiles $folderName`r`nNew-Item -ItemType Directory -Path `$target -Force | Out-Null`r`nCopy-Item -Path (Join-Path `$PSScriptRoot 'files\*') -Destination `$target -Recurse -Force`r`n" + $marker
            uninstall = $head + "Remove-Item -Path (Join-Path `$env:ProgramFiles $folderName) -Recurse -Force -ErrorAction SilentlyContinue`r`n$unmarker" },
        [ordered]@{ id = 'settings'; label = 'Set registry values (a configuration)'
            install = $head + "# Made only when it isn't there: New-Item -Force empties a key that is, other settings in it too.`r`nif (-not (Test-Path -Path 'HKLM:\SOFTWARE\Policies\Vendor\App')) { New-Item -Path 'HKLM:\SOFTWARE\Policies\Vendor\App' -Force | Out-Null }`r`nSet-ItemProperty -Path 'HKLM:\SOFTWARE\Policies\Vendor\App' -Name 'Setting' -Value 1 -Type DWord`r`n" + $marker
            uninstall = $head + "Remove-ItemProperty -Path 'HKLM:\SOFTWARE\Policies\Vendor\App' -Name 'Setting' -ErrorAction SilentlyContinue`r`n$unmarker" },
        [ordered]@{ id = 'blank'; label = 'Empty script'
            install = $head + "# Your install steps here.`r`n" + $marker
            uninstall = $head + "# Your uninstall steps here.`r`n$unmarker" }
    )
}

function Global:Get-ScriptAppMarkerRule {
    # Pure: the detection rule for a script app - its version marker, this version or newer (so managed updates can follow it).
    param([string]$Name, [string]$Version)
    return [ordered]@{ Type = 'Registry'; Reg_KeyPath = "HKEY_LOCAL_MACHINE\SOFTWARE\IntuneAppCatalog\Apps\$($Name -replace '[\\/]', '-')"; Reg_ValueName = 'Version'; Reg_Check32Bit = $false
        Reg_DetectionType = $(if ($Version) { 'version' } else { 'exists' }); Reg_Operator = $(if ($Version) { 'greaterThanOrEqual' } else { 'notConfigured' }); Reg_DetectionValue = [string]$Version }
}

# ---------------------------------------------------------------- convenience: profiles, installed apps, lists

function Global:ConvertTo-AssignmentProfiles {
    # Pure: assignment profiles from settings or the page - at most 30, each with a name and at least one group; groups trimmed and unique.
    param($Raw)
    $clean = { param($l) @(@($l) | ForEach-Object { ([string]$_).Trim() } | Where-Object { $_ } | Select-Object -Unique) }
    return @(@($Raw) | Where-Object { $_ -and ([string]$_.Name).Trim() } | ForEach-Object {
            [ordered]@{ Name = ([string]$_.Name).Trim().Substring(0, [Math]::Min(([string]$_.Name).Trim().Length, 60)); Required = (& $clean $_.Required); Available = (& $clean $_.Available); Exclude = (& $clean $_.Exclude) }
        } | Where-Object { ($_.Required.Count + $_.Available.Count + $_.Exclude.Count) -gt 0 } | Select-Object -First 30)
}

function Global:ConvertTo-DetectionFromInstalled {
    <#
      Pure: a detection rule for an app as Windows lists it (an Uninstall
      key: Key = its name, WindowsInstaller, DisplayVersion, InstallLocation,
      DisplayIcon; Hive = HKLM / HKLM-WOW / HKCU; MainExe = the program's
      file and its version, when found). An MSI: its product code, this
      version or newer. Otherwise the program's file by version, or the
      Uninstall key's DisplayVersion. @{ Rule; Text }.
    #>
    param($Entry)
    $ver = ([string]$Entry.DisplayVersion).Trim()
    if ([string]$Entry.Key -match '^\{[0-9A-Fa-f-]{36}\}$' -and [int]$Entry.WindowsInstaller -eq 1) {
        return @{ Rule = [ordered]@{ Type = 'Msi'; Msi_ProductCode = ([string]$Entry.Key).ToUpperInvariant(); Msi_VersionOperator = $(if ($ver) { 'greaterThanOrEqual' } else { 'notConfigured' }); Msi_Version = $ver }; Text = "MSI product code $(([string]$Entry.Key).ToUpperInvariant())$(if ($ver) { ", $ver or newer" })" }
    }
    if ($Entry.MainExe -and $Entry.MainExe.Path -and $Entry.MainExe.Version) {
        $p = [string]$Entry.MainExe.Path
        # A Windows path, split by hand (the System.IO helpers don't know "\" off Windows).
        $cut = $p.LastIndexOf('\')
        $file = $p.Substring($cut + 1)
        $folder = $p.Substring(0, [Math]::Max($cut, 0)) -replace '^C:\\Program Files \(x86\)', '%ProgramFiles(x86)%' -replace '^C:\\Program Files', '%ProgramFiles%'
        # A per-user install (2.38.34): the PC's own profile path ("C:\Users\alice\...") matches on no other device -
        # the user's folder by its variable instead, and it only works when the app installs in the user's context.
        # Not the shared Public or Default profile - those are the same folder for everyone.
        $perUser = $folder -match '^[A-Za-z]:\\Users\\(?!(Public|Default)(\\|$))[^\\]+(\\|$)'
        $folder = $folder -replace '^[A-Za-z]:\\Users\\(?!(Public|Default)\\)[^\\]+\\AppData\\Local(?=\\|$)', '%LOCALAPPDATA%' -replace '^[A-Za-z]:\\Users\\(?!(Public|Default)\\)[^\\]+\\AppData\\Roaming(?=\\|$)', '%APPDATA%' -replace '^[A-Za-z]:\\Users\\(?!(Public|Default)(\\|$))[^\\]+(?=\\|$)', '%USERPROFILE%'
        return @{ Rule = [ordered]@{ Type = 'File'; File_Path = $folder; File_Name = $file; File_Check32Bit = $false; File_DetectionType = 'version'; File_Operator = 'greaterThanOrEqual'; File_DetectionValue = [string]$Entry.MainExe.Version }; PerUser = $perUser
            Text = "$file in $folder, version $($Entry.MainExe.Version) or newer$(if ($perUser) { ' - installed per user: set Install for to User, or the rule finds nothing when Intune installs as SYSTEM' })" }
    }
    $root = switch ([string]$Entry.Hive) { 'HKCU' { 'HKEY_CURRENT_USER\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall' } 'HKLM-WOW' { 'HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall' } default { 'HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall' } }
    $key = "$root\$($Entry.Key)"
    $perUser = [string]$Entry.Hive -eq 'HKCU'
    return @{ PerUser = $perUser; Rule = [ordered]@{ Type = 'Registry'; Reg_KeyPath = $key; Reg_ValueName = 'DisplayVersion'; Reg_Check32Bit = ([string]$Entry.Hive -eq 'HKLM-WOW'); Reg_DetectionType = $(if ($ver) { 'version' } else { 'exists' }); Reg_Operator = $(if ($ver) { 'greaterThanOrEqual' } else { 'notConfigured' }); Reg_DetectionValue = $ver }; Text = "the Uninstall key $($Entry.Key)$(if ($ver) { ", DisplayVersion $ver or newer" })$(if ($perUser) { ' - installed per user: set Install for to User, or the rule finds nothing when Intune installs as SYSTEM' })" }
}

function Global:ConvertFrom-WingetExportJson {
    # Pure: the package IDs in a "winget export" file (Sources[].Packages[].PackageIdentifier), each once.
    param([string]$Json)
    try { $o = $Json | ConvertFrom-Json } catch { return @{ Ids = @(); Error = "That isn't a winget export file (JSON)." } }
    $ids = @(@($o.Sources) | ForEach-Object { @($_.Packages) } | ForEach-Object { [string]$_.PackageIdentifier } | Where-Object { $_ -match '^[A-Za-z0-9][A-Za-z0-9.\-_+]{0,127}$' } | Select-Object -Unique)
    if (-not $ids.Count) { return @{ Ids = @(); Error = 'No winget package in that file - make it with "winget export -o apps.json".' } }
    return @{ Ids = $ids; Error = '' }
}


function Global:Get-AppUpdateOffer {
    # Pure: whether a GitHub release (tag "vX.Y.Z", its notes) is newer than -Current - @{ Newer; Version; Notes (the first lines, as plain text) }.
    param([string]$Current, [string]$Tag, [string]$Body)
    $v = ([string]$Tag).Trim() -replace '^[vV]', ''
    if ($v -notmatch '^\d+(\.\d+){1,3}$') { return @{ Newer = $false; Version = ''; Notes = '' } }
    $newer = (Compare-AppVersionText $Current $v) -eq 1
    $notes = @(([string]$Body -split "`r?`n") | ForEach-Object { ($_ -replace '[#*`>\[\]]', '').Trim() } | Where-Object { $_ } | Select-Object -First 6) -join ' / '
    if ($notes.Length -gt 400) { $notes = $notes.Substring(0, 400) + '...' }
    return @{ Newer = [bool]$newer; Version = $v; Notes = $notes }
}


function Global:Test-StoreProductId {
    # Pure: is -Id a Microsoft Store product ID ("9N..." 12 or "XP..." 14 letters and digits) - winget's msstore source, Intune's "Microsoft Store app (new)"?
    param([string]$Id)
    return [bool]([string]$Id -cmatch '^(9[0-9A-Z]{11}|XP[0-9A-Z]{12})$')
}

function Global:Set-DetectionNamePattern {
    # Pure (sweep 2.80.15): a managed detection script with another $NamePattern (the app's name on devices changed) -
    # Set-ManagedAppPin keeps the pattern a script has, so a new name never reached Intune. The script as it was when it
    # has no such line.
    param([string]$Script, [string]$Pattern)
    $rx = [regex]"(?m)^\`$NamePattern = '(?:[^']|'')*'"
    if (-not $rx.IsMatch($Script)) { return $Script }
    # 2.80.87: every kind of single quote doubled (ConvertTo-PsLiteral), as where the line was first written.
    $line = '$NamePattern = ' + (ConvertTo-PsLiteral $Pattern)
    return $rx.Replace($Script, { param($mm) $line }.GetNewClosure(), 1)
}

function Global:Get-DetectionNamePattern {
    # Pure (sweep 2.80.15): the $NamePattern a managed detection script looks for - '' without one.
    param([string]$Script)
    $mm = [regex]::Match([string]$Script, "(?m)^\`$NamePattern = '((?:[^']|'')*)'")
    if ($mm.Success) { return ($mm.Groups[1].Value -replace "(['\u2018\u2019\u201A\u201B])\1", '$1') }
    return ''
}

function Global:Get-DetectionMismatchHint {
    <#
      2.80.15, pure: an app's devices that report "not detected after install" (0x87D1041C) against Intune's inventory of
      apps on those devices - when two or more of them list the app anyway, its detection rule is what is wrong, not the
      install. -Devices: @(@{ device; error; apps = @(@{ displayName; version }) }) - the failed rows with their inventory.
      -Pattern: the name pattern its detection in Intune looks for (else the one of -NameOnDevices / -AppName).
      -OtherNames: the other catalog apps' names (theirs aren't this one's); -ManifestNames: the names winget's manifest
      says Windows lists it under. $null, or @{ Kind = 'name' | 'version' | 'rule'; Devices; Name; Versions; Title; Text }:
        name    - listed under another name: one of the manifest's, or one holding every word of its own (not another
                  catalog app's) - the most common on those devices;
        version - listed under its name, with an older version than the one it should have: the install didn't update it;
        rule    - listed under its name and version: the rule doesn't match what the installer leaves behind.
    #>
    param([string]$AppName, [string]$NameOnDevices, [string]$Wanted, [object[]]$Devices, [string]$Pattern, [string[]]$OtherNames, [string[]]$ManifestNames)
    $notDetected = @(@($Devices) | Where-Object { $_ -and [string]$_.error -match '(?i)87D1041C|-2016345060' -and $null -ne $_.apps })
    if ($notDetected.Count -lt 2) { return $null }
    $own = if ($NameOnDevices) { $NameOnDevices } else { $AppName }
    $pattern = if ($Pattern) { $Pattern } else { Get-InstalledNamePattern $own }
    $words = @(([string]$own -split '[^A-Za-z0-9+#]+') | Where-Object { $_.Length -ge 2 })
    $others = @(@($OtherNames) | Where-Object { $_ -and $_ -ne $own -and $_ -ne $AppName } | ForEach-Object { Get-InstalledNamePattern $_ })
    $manifest = @(@($ManifestNames) | Where-Object { $_ } | ForEach-Object { Get-InstalledNamePattern $_ })
    $byName = New-Object System.Collections.Generic.List[object]; $byOther = New-Object System.Collections.Generic.List[object]
    foreach ($d in $notDetected) {
        $hit = @(@($d.apps) | Where-Object { $_ -and [string]$_.displayName -match $pattern }) | Select-Object -First 1
        if ($hit) { $byName.Add($hit); continue }
        $seen = @{}
        foreach ($x in @($d.apps)) {
            if (-not $x) { continue }
            $dn = [string]$x.displayName
            if ($seen.ContainsKey($dn)) { continue }
            $isManifest = @($manifest | Where-Object { $dn -match $_ }).Count -gt 0
            # A one-word name ("Zoom") only by the manifest's names - "Zoom Outlook Plugin" is another product.
            $hasWords = $words.Count -ge 2 -and -not @($words | Where-Object { $dn -notmatch ('(?i)(^|[^A-Za-z0-9])' + [regex]::Escape($_) + '($|[^A-Za-z0-9])') }).Count
            if (-not ($isManifest -or $hasWords)) { continue }
            if (@($others | Where-Object { $dn -match $_ }).Count) { continue }
            $seen[$dn] = $true; $byOther.Add($x)
        }
    }
    $vers = { param($l) @($l | ForEach-Object { ([string]$_.version).Trim() } | Where-Object { $_ } | Sort-Object -Unique) }
    $n = $notDetected.Count
    if ($byName.Count -ge 2) {
        $v = @(& $vers $byName)
        $older = $Wanted -and @($v | Where-Object { Test-InventoryVersionOlder $_ $Wanted }).Count -eq $v.Count -and $v.Count
        if ($older) {
            return @{ Kind = 'version'; Devices = $byName.Count; Name = $own; Versions = $v
                Title = "${AppName}: the install doesn't update it"; Text = "$($byName.Count) of $n devices that report it not detected (0x87D1041C) list $own $($v -join ', ') - older than $Wanted. The installer ran but left the old version: an app that updates itself or a running app may hold it back - see why on its failed devices." }
        }
        return @{ Kind = 'rule'; Devices = $byName.Count; Name = $own; Versions = $v
            Title = "${AppName}: installed, but its detection doesn't find it"; Text = "$($byName.Count) of $n devices that report it not detected (0x87D1041C) list $own$(if ($v.Count) { ' ' + ($v -join ', ') }) - the detection rule doesn't match what the installer leaves behind. Check its detection (where it looks, the version it wants)." }
    }
    if ($byOther.Count -ge 2) {
        # Each name as Windows lists it without the version after it ("Foo Bar 2.1 (x64)" -> "Foo Bar"), the most common.
        $bareOf = { param($t) $b = ([string]$t -replace '(\s+((version|ver\.?)\s*)?(v?\d[\w.\-]*|\([^)]*\)))+\s*$', '').Trim(); if ($b) { $b } else { [string]$t } }
        $names = @($byOther | Group-Object { & $bareOf $_.displayName } | Sort-Object Count -Descending)
        if ([int]$names[0].Count -ge 2) {
            $bare = [string]$names[0].Name
            return @{ Kind = 'name'; Devices = [int]$names[0].Count; Name = $bare; Versions = @(& $vers @($names[0].Group))
                Title = "${AppName}: listed as '$bare' on devices"; Text = "$($names[0].Count) of $n devices that report it not detected (0x87D1041C) list '$bare' - its detection looks for '$own'. Use the name on devices, then Send settings." }
        }
    }
    return $null
}

function Global:ConvertTo-HomeFailureItems {
    <#
      2.80.8: Home's failed installs, which device and why - pure. -FailApps: @{ name; failed } per app with failures;
      -Fails: @{ app; device; id; error; meaning } per failed device (read from each app's install status); -ReadOk:
      app name -> $true when its status was read. A PC with failures in two or more apps is one item of its own (its
      apps and their errors; Open device, Sync, Error summary); the rest one item per app - the device and its error
      when one, the devices and the commonest error when more, or as before when its status wasn't read.
      Items @{ title; text; acts }.
    #>
    param([object[]]$FailApps, [object[]]$Fails, [hashtable]$ReadOk)
    if (-not $ReadOk) { $ReadOk = @{} }
    $fails = @($Fails | Where-Object { $_ })
    $short = { param($f) $e = ([string]$f.error -split '\s')[0]; $m = [string]$f.meaning; if ($m.Length -gt 70) { $m = $m.Substring(0, 67).TrimEnd() + '...' }; (@($e, $m) | Where-Object { $_ }) -join ' ' }
    $key = { param($f) if ($f.id) { ([string]$f.id).ToLowerInvariant() } else { ([string]$f.device).ToLowerInvariant() } }
    $out = New-Object System.Collections.Generic.List[object]
    $byDev = @($fails | Where-Object { $_.device } | Group-Object { & $key $_ } | Where-Object { @($_.Group | ForEach-Object { $_.app } | Select-Object -Unique).Count -ge 2 })
    $onDevItem = @{}
    foreach ($g in $byDev) {
        $f0 = $g.Group[0]; $appsOn = @($g.Group | Sort-Object app -Unique)
        foreach ($f in $g.Group) { $onDevItem["$($f.app)|$($g.Name)"] = $true }
        $acts = @()
        if ($f0.id) { $acts = @([ordered]@{ do = 'device'; id = [string]$f0.id; device = [string]$f0.device; label = 'Open device' }, [ordered]@{ do = 'syncdevice'; id = [string]$f0.id; device = [string]$f0.device; label = 'Sync' }, [ordered]@{ do = 'summary'; id = [string]$f0.id; device = [string]$f0.device; label = 'Error summary...' }) }
        $out.Add([ordered]@{ title = "$($f0.device): $(Format-Count $appsOn.Count 'failed install')"; text = ((@($appsOn | ForEach-Object { "$($_.app) ($(& $short $_))" })) -join '; '); acts = $acts })
    }
    foreach ($x in @($FailApps | Where-Object { $_ })) {
        $nm = [string]$x.name
        $all = @($fails | Where-Object { $_.app -eq $nm })
        $mine = @($all | Where-Object { -not $onDevItem["$nm|$(& $key $_)"] })
        if ($ReadOk[$nm] -and $all.Count -and -not $mine.Count) { continue }
        $n = if ($ReadOk[$nm] -and $mine.Count) { $mine.Count } else { [int]$x.failed }
        $text = if (-not $ReadOk[$nm] -or -not $mine.Count) { "Intune reports the install failed on $(Format-Count ([int]$x.failed) 'device') - its page says which and why." }
            elseif ($mine.Count -eq 1) { "$($mine[0].device) - $(& $short $mine[0])" }
            else { $top = @($mine | Group-Object error | Sort-Object Count -Descending)[0]; "$(Format-Count $mine.Count 'device'): $((@($mine | Select-Object -First 4 | ForEach-Object { $_.device })) -join ', ')$(if ($mine.Count -gt 4) { ', ...' }) - mostly $(& $short $top.Group[0])" }
        $acts = @([ordered]@{ do = 'faildevices'; app = $nm; label = 'See why' })
        if ($mine.Count -eq 1 -and $mine[0].id) { $acts += [ordered]@{ do = 'syncdevice'; app = $nm; id = [string]$mine[0].id; device = [string]$mine[0].device; label = 'Sync' } }
        $out.Add([ordered]@{ title = "$($nm): $(Format-Count $n 'failed install')"; text = $text; acts = $acts })
    }
    return $out.ToArray()
}

function Global:Get-PermissionReport {
    <#
      Pure: the Graph application permissions the app registration has
      (-Granted) against what this app uses, by feature (-Usage: Scripts,
      Inventory, Mail, GroupsPage as booleans). Rows @{ name; status = ok |
      missing | partly | unused | optional | notset; for; why }: missing and
      partly are to add; unused is granted but not needed - removing it shrinks
      what the certificate can do; optional is granted and fine to keep;
      notset is neither granted nor needed yet.
    #>
    param([string[]]$Granted, $Usage)
    $g = @($Granted | ForEach-Object { ([string]$_).Trim() } | Where-Object { $_ })
    $has = { param($n) $g -contains $n }
    $rows = New-Object System.Collections.Generic.List[object]
    $row = { param($name, $status, $for, $why) $rows.Add([ordered]@{ name = $name; status = $status; for = $for; why = $why }) }
    & $row 'DeviceManagementApps.ReadWrite.All' $(if (& $has 'DeviceManagementApps.ReadWrite.All') { 'ok' } else { 'missing' }) 'Apps in Intune: create and update them (Send to Intune, Send settings, package upload), assign them (Send groups, releases), read them (Checks, Read from Intune, Updates, install status, Home) and delete or retire them' 'Everything about apps needs it - without it the app can do nothing in Intune.'
    if (& $has 'Group.ReadWrite.All') { & $row 'Group.ReadWrite.All' 'ok' 'Groups: find the groups apps are assigned to (every send, Checks), create missing ones (Send groups, release rings), and on the Groups page rename them and change members and descriptions' '' }
    elseif (& $has 'Group.Read.All') { & $row 'Group.ReadWrite.All' 'partly' 'Groups: find the groups apps are assigned to (every send, Checks), create missing ones (Send groups, release rings), and on the Groups page rename them and change members and descriptions' 'Group.Read.All finds groups, but missing groups can''t be created and the Groups page can''t change them.' }
    else { & $row 'Group.ReadWrite.All' 'missing' 'Groups: find the groups apps are assigned to (every send, Checks), create missing ones, rename them, change members' 'Assignments name groups - they are looked up and created with it.' }
    $feat = @(
        @('DeviceManagementScripts.ReadWrite.All', [bool]$Usage.Scripts, 'Platform scripts (the Scripts page): list the PowerShell scripts in Intune, upload and edit them, assign them to groups - and Get error summary on a device''s page (a temporary script)', 'There are platform scripts in the scripts folder.'),
        @('DeviceManagementManagedDevices.Read.All', [bool]$Usage.Inventory, 'Intune''s app inventory (Discovered apps), read only: Updates > On older versions, Apps worth adding, and the version counts of the nightly run', 'Apps have managed updates - the Updates page reads the inventory.'),
        @('Mail.Send', [bool]$Usage.Mail, 'Email alerts from the nightly run, sent from the mailbox set under Alerts (limit it to that mailbox with an application access policy)', 'Email alerts are set up.'),
        @('User.Read.All', [bool]$Usage.GroupsPage, 'Users, read only: the Groups page searches users to add as members and shows the members'' names', 'The Groups page adds users to groups.'),
        @('DeviceManagementConfiguration.Read.All', [bool]$Usage.Filters, 'Assignment filters, read only: the editor lists them, and each send looks the app''s filter up by its name', 'Apps have an assignment filter - it is looked up by name.'),
        @('DeviceManagementManagedDevices.PrivilegedOperations.All', [bool]$Usage.SyncDevices, 'Sync devices: ask devices to check in with Intune now - Sync now on a device''s page, Sync beside a failed install (an app''s Devices tab), Sync the devices of an error (Why installs fail), and right after a release the devices of its ring (Settings > Releases)', 'Releases sync the devices of their ring (Settings > Releases).'),
        # 2.80.14: Microsoft's service health of Intune on Home - optional, read only.
        @('ServiceHealth.Read.All', $false, 'Intune''s service health on Home (Microsoft''s own word when Intune is busy or broken), read only', ''),
        # 2.80.28: the app registration's own certificates and secrets in Entra ID - when the last one expires - optional, read only.
        @('Application.Read.All', $false, 'App registrations, read only: when this app''s own certificates and client secrets in Entra ID expire (the nightly run''s health check and Home warn 30 days ahead)', ''),
        @('Device.Read.All', [bool]$Usage.Devices, 'Devices, read only: install status lists the devices in an app''s groups that haven''t reported yet, and the Groups page shows device members by name', 'Apps are assigned to groups - install status lists their devices that haven''t reported yet; without it Graph gives those devices no name.')
    )
    foreach ($f in $feat) {
        # A ReadWrite permission covers its Read.All.
        $isGranted = (& $has $f[0]) -or ($f[0] -match '\.Read\.All$' -and (& $has ($f[0] -replace '\.Read\.All$', '.ReadWrite.All'))) -or ($f[0] -in 'Device.Read.All', 'User.Read.All' -and (& $has 'Directory.Read.All'))
        if ($f[1]) { & $row $f[0] $(if ($isGranted) { 'ok' } else { 'missing' }) $f[2] $f[3] }
        # 2.38.13: the Scripts page reads and sends platform scripts in Intune, whether or not this folder has one yet.
        elseif ($isGranted -and $f[0] -eq 'DeviceManagementScripts.ReadWrite.All') { & $row $f[0] 'optional' $f[2] 'For the Scripts page (platform scripts in Intune) and Get error summary on a device''s page - keep it if you use them, remove it if you don''t.' }
        # Narrow read permissions "Add required permissions" grants: kept, not "remove it" (Mail.Send can send as anyone - that one is flagged).
        # 2.70.0: the Sync buttons use it whenever someone clicks them - kept, not "remove it".
        elseif ($isGranted -and $f[0] -eq 'DeviceManagementManagedDevices.PrivilegedOperations.All') { & $row $f[0] 'optional' $f[2] 'For the Sync buttons (a device''s page, a failed install, an error''s failed devices) - syncing after a release is off (Settings > Releases). It lets this app ask devices to check in, nothing more.' }
        elseif (-not $isGranted -and $f[0] -eq 'DeviceManagementManagedDevices.PrivilegedOperations.All') { & $row $f[0] 'notset' $f[2] 'Needed for the Sync buttons (a device''s page, beside a failed install, an error''s failed devices) - without it they say it is missing. Add it if you want to sync devices from here.' }
        elseif ($f[0] -eq 'Application.Read.All') { & $row $f[0] $(if ($isGranted) { 'optional' } else { 'notset' }) $f[2] $(if ($isGranted) { 'The nightly run warns 30 days before the app registration''s last certificate or secret expires.' } else { 'Optional - with it the nightly run warns before the app registration''s certificates and secrets in Entra ID expire (this computer''s certificate is checked either way).' }) }
        elseif ($f[0] -eq 'ServiceHealth.Read.All') { & $row $f[0] $(if ($isGranted) { 'optional' } else { 'notset' }) $f[2] $(if ($isGranted) { 'Home''s health line says how Microsoft sees Intune.' } else { 'Optional - with it Home says when Microsoft reports Intune busy or broken.' }) }
        elseif ($isGranted -and $f[0] -ne 'Mail.Send') { & $row $f[0] 'optional' $f[2] 'Read only - nothing here uses it yet; it is used as soon as you do. Fine to keep.' }
        elseif ($isGranted) { & $row $f[0] 'unused' $f[2] $(if ($f[0] -eq 'Mail.Send') { 'No email alerts are set up - and Mail.Send can send as any mailbox: remove it, or limit it with an application access policy.' } else { 'Nothing here uses it yet.' }) }
        # Not there and not needed yet (2.38.45): its own status - "Optional" alone read the same as one that is there.
        else { & $row $f[0] 'notset' $f[2] 'Not needed yet - add it once you use this.' }
    }
    $known = @('DeviceManagementApps.ReadWrite.All', 'Group.ReadWrite.All', 'Group.Read.All', 'DeviceManagementScripts.ReadWrite.All', 'DeviceManagementManagedDevices.Read.All', 'DeviceManagementManagedDevices.PrivilegedOperations.All', 'ServiceHealth.Read.All', 'Application.Read.All', 'Mail.Send', 'User.Read.All', 'DeviceManagementConfiguration.Read.All', 'Device.Read.All')
    # Directory.Read.All covers Device.Read.All and User.Read.All - known (not "remove it") when it stands in for it.
    if (($Usage.Devices -and -not (& $has 'Device.Read.All')) -or ($Usage.GroupsPage -and -not (& $has 'User.Read.All'))) { $known += 'Directory.Read.All' }
    # ReadWrite stands in for Read.All when filters are used; otherwise it's a broad one never needed (below).
    if ($Usage.Filters -and -not (& $has 'DeviceManagementConfiguration.Read.All')) { $known += 'DeviceManagementConfiguration.ReadWrite.All' }
    if ($Usage.Inventory -and -not (& $has 'DeviceManagementManagedDevices.Read.All')) { $known += 'DeviceManagementManagedDevices.ReadWrite.All' }
    if ((& $has 'Group.Read.All') -and (& $has 'Group.ReadWrite.All')) { & $row 'Group.Read.All' 'unused' 'Reading groups' 'Group.ReadWrite.All covers it.' }
    $broad = '^(Directory\.ReadWrite\.All|Application\.ReadWrite\.All|AppRoleAssignment\.ReadWrite\.All|RoleManagement\.ReadWrite\.Directory|DeviceManagementConfiguration\.ReadWrite\.All|DeviceManagementRBAC\.ReadWrite\.All|Sites\.FullControl\.All|Mail\.ReadWrite|Files\.ReadWrite\.All|User\.ReadWrite\.All)$'
    foreach ($p in @($g | Where-Object { $known -notcontains $_ } | Sort-Object)) {
        & $row $p 'unused' 'Not used by this app' $(if ($p -match $broad) { 'A broad permission this app never needs - remove it: the certificate could otherwise change far more than apps.' } elseif ($p -in 'Directory.Read.All', 'Device.Read.All') { 'User.Read.All, Device.Read.All and Group.ReadWrite.All cover what this app reads.' } else { 'Not used by this app.' })
    }
    # One row per pipeline object (callers wrap it in @()); there's always at least the apps row.
    return $rows.ToArray()
}

function Global:Set-PsadtTemplateValues {
    <#
      Pure: a PSADT 4 Invoke-AppDeployToolkit.ps1 with this app filled in -
      AppVendor, AppName, AppVersion in $adtSession, and the version marker
      (the detection rule's) written after the install and removed after the
      uninstall, at the template's "Perform Post-Installation /
      Post-Uninstallation tasks here" lines. @{ Text; Filled = @(...); Missing = @(...) }.
    #>
    param([string]$Text, [string]$Name, [string]$Vendor, [string]$Version)
    $filled = New-Object System.Collections.Generic.List[string]; $missing = New-Object System.Collections.Generic.List[string]
    $t = [string]$Text
    foreach ($pair in @(@('AppVendor', $Vendor), @('AppName', $Name), @('AppVersion', $Version))) {
        $rx = '(?m)^(\s*' + $pair[0] + '\s*=\s*)''[^''\r\n]*'''
        if ($t -match $rx) { $lit = (ConvertTo-PsLiteral $pair[1]).Replace('$', '$$'); $t = ([regex]$rx).Replace($t, ('${1}' + $lit), 1); $filled.Add($pair[0]) } else { $missing.Add($pair[0]) }
    }
    $key = ConvertTo-PsLiteral ("HKLM:\SOFTWARE\IntuneAppCatalog\Apps\" + ([string]$Name -replace '[\\/]', '-'))
    $ver = ConvertTo-PsLiteral $Version
    $add = "`r`n    ## The version marker Intune's detection rule reads (added by Intune App Catalog) - keep it.`r`n    New-Item -Path $key -Force | Out-Null`r`n    Set-ItemProperty -LiteralPath $key -Name Version -Value $ver`r`n"
    $remove = "`r`n    ## The version marker (added by Intune App Catalog).`r`n    Remove-Item -LiteralPath $key -Recurse -Force -ErrorAction SilentlyContinue`r`n"
    $rxIn = '(?m)^(\s*## <Perform Post-Installation tasks here>[^\r\n]*)'
    if ($t -match $rxIn) { $t = ([regex]$rxIn).Replace($t, ('${1}' + $add.Replace('$', '$$')), 1); $filled.Add('marker after install') } else { $missing.Add('marker after install') }
    $rxUn = '(?m)^(\s*## <Perform Post-Uninstallation tasks here>[^\r\n]*)'
    if ($t -match $rxUn) { $t = ([regex]$rxUn).Replace($t, ('${1}' + $remove.Replace('$', '$$')), 1); $filled.Add('marker after uninstall') } else { $missing.Add('marker after uninstall') }
    return @{ Text = $t; Filled = $filled.ToArray(); Missing = $missing.ToArray() }
}

function Global:Get-InstallErrorInfo {
    <#
      Pure: what an install error code from Intune's install status report
      means and what usually fixes it - @{ hex; meaning; fix }, $null for no
      error. The code as the report gives it (decimal, signed or not) or as
      hex ("0x87D1041C"). Codes it doesn't know get the general reading of
      their family (a Windows / Windows Installer error, an Intune agent
      error) and the hex to search for.
      -ManagedWinget (2.38.90): the app installs a pinned winget version - "not
      detected after install" then most often means an older copy installed
      per user (or another installer type) next to it, so that is said.
    #>
    param($Code, [switch]$ManagedWinget)
    $text = ([string]$Code).Trim()
    if (-not $text) { return $null }
    $n = 0L
    # Hex with or without 0x, the last 8 digits of a longer one (sweep 2.72.0: "87D1041C" was read as 87).
    if ($text -match '^0x[0-9A-Fa-f]*?([0-9A-Fa-f]{1,8})(?![0-9A-Fa-f])' -or $text -match '^(?=[0-9A-Fa-f]*[A-Fa-f])([0-9A-Fa-f]{8})(?![0-9A-Fa-f])') { $n = [Convert]::ToInt64($Matches[1], 16) }
    elseif ($text -match '^(-?\d{1,18})(?!\d)') { $n = [long]$Matches[1] } else { return $null }
    $u = [uint32]($n -band 0xFFFFFFFFL)
    if ($u -eq 0) { return $null }
    # A Windows Installer exit code as it is (1603) reads like Intune's 0x80070643 (sweep 2.72.0).
    if ($u -ge 1600 -and $u -le 1650) { $u = [uint32](0x80070000L + $u) }
    $hex = '0x{0:X8}' -f $u
    $known = @{
        '0x87D1041C' = @('The installer finished, but the app wasn''t detected afterwards.', 'The detection rule doesn''t match what the installer leaves behind: check the rule (path, registry key, MSI product code, version marker) - for a newer version, the version it checks for.')
        '0x80070643' = @('The installer failed (Windows Installer error 1603, a fatal error during installation).', 'Usually something the installer needs: a prerequisite, a running copy of the app, or a path SYSTEM can''t reach. Install it by hand as SYSTEM (psexec -s) with logging (/l*v) to see why.')
        '0x80070652' = @('Another installation was already running (Windows Installer error 1618).', 'Intune tries again by itself. If it keeps happening, add 1618 as a Retry return code.')
        '0x80070666' = @('Another version of the product is already installed (Windows Installer error 1638).', 'Uninstall the old version first: supersede it with this app (uninstall the previous one), or add the old version''s uninstall to the install script.')
        '0x80070667' = @('The installer''s command line is invalid (Windows Installer error 1639).', 'Check the install command''s switches and quoting.')
        '0x80070642' = @('The installation was cancelled (Windows Installer error 1602).', 'Someone cancelled it, or the installer showed a prompt. Make the install command silent (/qn, /S) and run it as SYSTEM.')
        '0x80070641' = @('The Windows Installer service couldn''t be reached (error 1601).', 'Usually passes on the next try; repeated, the device''s Windows Installer needs repair.')
        '0x80070645' = @('This only works for an installed product (Windows Installer error 1605).', 'Typically an uninstall of something that isn''t there - check the uninstall command''s product code.')
        '0x8007064C' = @('The installer''s source isn''t available (Windows Installer error 1612).', 'The installer needs files that aren''t in the package - put them into the app''s package folder and rebuild it.')
        '0x80070BC2' = @('Installed, but a restart is needed (exit code 3010).', 'Not a real failure: add 3010 as a Soft reboot return code so Intune reports it as success.')
        '0x80070BC9' = @('Installed, but a restart is needed to finish (exit code 3017).', 'Add 3017 as a Soft reboot return code, or let the device restart.')
        '0x80070002' = @('A file wasn''t found (Windows error 2).', 'The install command names a file that isn''t in the package (or the wrong path) - check it against the package folder, and rebuild the package.')
        '0x80070003' = @('A path wasn''t found (Windows error 3).', 'The install command uses a folder that doesn''t exist on the device - check paths and quoting.')
        '0x80070005' = @('Access denied (Windows error 5) - or the installer ended with exit code 5 (Inno Setup: the installation was aborted).', 'Access: install for the system, not the user, and check that nothing (antivirus, policies) blocks it. Inno Setup: usually a running copy of the app (files in use) or a requirement the setup checks - add /LOG="C:\Windows\Temp\setup.log" to the install command and read its end.')
        # 2.38.64: what came up on a real device. Intune shows a program's exit code made into a Windows error (0x8007xxxx).
        '0x8A150011' = @('winget: the downloaded installer doesn''t match the hash in winget''s manifest.', 'The vendor replaced the file at the same address, and winget''s manifest catches up hours to a day later - it passes by itself then (Sync the devices, or Intune tries again). If it keeps happening for this app, deploy it from its vendor instead: a download app (Google Chrome and TeamViewer are in the recommended apps) - or pin a newer version (the side panel''s Version).')
        # 2.62.0: a pinned version winget's repository no longer has (Chrome's older versions go soon after a new one).
        '0x8A150017' = @('winget has no manifest for what was asked - usually the pinned version isn''t in winget''s repository any more.', 'Pin a version winget has (the side panel''s Version: Pin newest), or leave it on the newest - Google Chrome''s older versions are taken out soon after a new one.')
        '0x80070017' = @('For a Winget app: winget''s "no manifest found" (0x8A150017) as Intune reports it - the pinned version isn''t in winget''s repository any more. Otherwise Windows error 23 (a data error).', 'Pin a version winget has (the side panel''s Version: Pin newest), or leave it on the newest.')
        '0x80070011' = @('For a Winget app: winget''s "installer hash mismatch" (0x8A150011) as Intune reports it. Otherwise Windows error 17 (another drive).', 'The vendor replaced the file at the same address, and winget''s manifest catches up hours to a day later - it passes by itself then (Sync the devices, or Intune tries again). If it keeps happening for this app, deploy it from its vendor instead: a download app (Google Chrome and TeamViewer are in the recommended apps) - or pin a newer version (the side panel''s Version).')
        '0x80070000' = @('For a PowerShell script command (-File): the script wasn''t found - PowerShell ended with 0xFFFD0000.', 'The package in Intune doesn''t have the script the command names: build the package (with the script in its folder) and upload it - Send, or More > Replace package with managed updates.')
        '0x800705B4' = @('The installation timed out.', 'The installer took longer than the maximum install time - often a hidden prompt waiting for an answer. Make it silent, or raise the install time in the app''s deploy settings.')
        '0x80072329' = @('winget wasn''t on the device (exit code 9009) - usually a new device still setting up (Autopilot).', 'Nothing to do: the install command waits 2 minutes for winget to start and Intune tries again later (9009 is a Retry return code). If it stays, check that App Installer is on the device.')
        # 2.38.105: the agent's own content errors, which came up on real devices.
        # 2.51.2: seen with a winget app on one device of several.
        '0x8007000F' = @('A drive wasn''t found (Windows error 15) - or the installer ended with exit code 15.', 'Usually a path to a drive the device doesn''t have when it installs: a mapped network drive or D: in the install command or the installer''s settings (as the system nothing is mapped), or a folder redirected to a drive that isn''t there. For a winget app: the installer''s own exit code 15 - its log is under C:\Windows\Temp (or C:\Windows\System32\config\systemprofile\AppData\Local\Temp) on the device. Installed fine on the other devices: look at that device (its drives, a folder redirection, a USB drive removed during the install) - Intune tries again by itself.')
        # 2.50.1: seen on new devices during Autopilot - the user's profile isn't there yet, or the device restarted.
        '0x8007007B' = @('A file, folder or drive name in the install is invalid (Windows error 123) - or the installer ended with exit code 123. On a device just set up (Autopilot) it is most often the setup itself: an install for the user ran before the user''s profile was there, or the device restarted in the middle.', 'Several apps failing on the same new device at the same minute: Intune tries again by itself - look again in a day. Assign the apps to device groups (installed for the system), not to user groups, so Autopilot''s first part installs them. If it stays on one app on devices in use: its install command - a path in quotes ending with a backslash, a variable such as %LOCALAPPDATA% that isn''t set for the system, a file name with characters Windows refuses; IntuneManagementExtension\Logs\AppWorkload.log on the device has the command that ran.')
        '0x87D30065' = @('Intune didn''t give the agent the download - nothing was installed. Most often Intune refused for a moment (429, too many check-ins right after group changes, or many apps at once on a device being set up with Autopilot); not a broken package.', 'Intune tries again about 24 hours after the failure (a Sync doesn''t make it sooner). To retry now, on the device as administrator: 1. under HKLM\SOFTWARE\Microsoft\IntuneManagementExtension\Win32Apps\<user ID> delete the key <app ID>_<number> and the key under GRS that holds the app''s ID; 2. restart the Microsoft Intune Management Extension service. Without "statuscode is 429" in IntuneManagementExtension.log: Checks says whether the upload finished (Package not complete in Intune).')
        '0x87D300C9' = @('The Intune agent couldn''t unpack the downloaded package.', 'Usually too little free disk space on the device, or a download that broke off - free some space; Intune downloads it again on the next try. If it keeps happening on every device, build the package again and send it.')
        # 2.41.1: Microsoft 365 Apps (Office Click-to-Run) setup's own codes - not return codes to add.
        '0x0000426A' = @('Office setup couldn''t finish (Click-to-Run 17002) - cancelled, another Office install running, or too little disk space.', 'Intune tries again by itself. If it keeps happening: free disk space, and check that no other Office version or Office install is running on the device.')
        '0x0000426C' = @('Office setup couldn''t get its files (Click-to-Run 17004) - the Office download was blocked or broke off.', 'Check that the device reaches Microsoft''s Office CDN (proxy, firewall); Intune tries again by itself.')
        '0x0000426E' = @('Office was open: setup can''t install or update Office while Word, Outlook, Teams add-ins or another Office program runs (Click-to-Run 17006).', 'Nothing broken - Intune tries again by itself. Faster: close all Office programs on the device and sync in Company Portal, or restart it.')
        # 2.57.0: a Microsoft Store app (new) on some devices - the Store checks the device's region.
        '0x87D30017' = @('The Microsoft Store doesn''t offer the app in the region the device is set to (Intune: "not available in the store region for this device"). A Store app installs as the device (SYSTEM), so it is the device''s own region that counts - a user''s Country or region doesn''t.', 'On the device, as administrator: Get-WinHomeLocation in a SYSTEM PowerShell (psexec -s), or HKEY_USERS\.DEFAULT\Control Panel\International\Geo > Nation (a GeoID: 223 Switzerland, 94 Germany, 244 United States). Wrong or empty: set it (Set-WinHomeLocation as SYSTEM, or the Windows language and region app with the right region), then Intune tries again. Right: usually passes on its own - the Store answered for a while that it isn''t offered there. An app already on the device (a version shown) keeps working meanwhile.')
        # 2.68.0: winget's install errors (0x8A1501xx) - Intune keeps only their last 16 bits and reports 0x8007xxxx.
        '0x8A150101' = @('winget: the app is running - its installer cant replace it while it is open (0x8A150101).', 'Nothing broken: Intune tries again (Sync the device to make it sooner) - closing the app on the device lets it through.')
        '0x80070101' = @('For a Winget app: winget''s "the app is running - its installer cant replace it while it is open" (0x8A150101) as Intune reports it. Otherwise Windows error 257 (or exit code 257 from the installer).', 'Nothing broken: Intune tries again (Sync the device to make it sooner) - closing the app on the device lets it through.')
        '0x8A150102' = @('winget: another installation is in progress (0x8A150102).', 'Nothing broken: often the installer itself was still busy (one installer starting another), or Windows Installer was busy with another app. Intune tries again; Installed afterwards means it went through.')
        '0x80070102' = @('For a Winget app: winget''s "another installation is in progress" (0x8A150102) as Intune reports it. Otherwise Windows error 258 (or exit code 258 from the installer).', 'Nothing broken: often the installer itself was still busy (one installer starting another), or Windows Installer was busy with another app. Intune tries again; Installed afterwards means it went through.')
        '0x8A150103' = @('winget: one or more files are in use (0x8A150103).', 'Close the app on the device (or restart it) - Intune tries again.')
        '0x80070103' = @('For a Winget app: winget''s "one or more files are in use" (0x8A150103) as Intune reports it. Otherwise Windows error 259 (or exit code 259 from the installer).', 'Close the app on the device (or restart it) - Intune tries again.')
        '0x8A150104' = @('winget: a dependency the installer needs is missing (0x8A150104).', 'Install that dependency first (as a dependency of the app in the catalog).')
        '0x80070104' = @('For a Winget app: winget''s "a dependency the installer needs is missing" (0x8A150104) as Intune reports it. Otherwise Windows error 260 (or exit code 260 from the installer).', 'Install that dependency first (as a dependency of the app in the catalog).')
        '0x8A150105' = @('winget: the disk is full (0x8A150105).', 'Free space on the device - Intune tries again.')
        '0x80070105' = @('For a Winget app: winget''s "the disk is full" (0x8A150105) as Intune reports it. Otherwise Windows error 261 (or exit code 261 from the installer).', 'Free space on the device - Intune tries again.')
        '0x8A150106' = @('winget: there isnt enough memory (0x8A150106).', 'Usually passes on the next try; restart the device if it keeps happening.')
        '0x80070106' = @('For a Winget app: winget''s "there isnt enough memory" (0x8A150106) as Intune reports it. Otherwise Windows error 262 (or exit code 262 from the installer).', 'Usually passes on the next try; restart the device if it keeps happening.')
        '0x8A150107' = @('winget: the installer needs a network connection (0x8A150107).', 'Intune tries again once the device is online (and reaches the vendors server).')
        '0x80070107' = @('For a Winget app: winget''s "the installer needs a network connection" (0x8A150107) as Intune reports it. Otherwise Windows error 263 (or exit code 263 from the installer).', 'Intune tries again once the device is online (and reaches the vendors server).')
        '0x8A150108' = @('winget: the installer failed - the vendor says to contact support (0x8A150108).', 'Run the install by hand as SYSTEM to see its own message.')
        '0x80070108' = @('For a Winget app: winget''s "the installer failed - the vendor says to contact support" (0x8A150108) as Intune reports it. Otherwise Windows error 264 (or exit code 264 from the installer).', 'Run the install by hand as SYSTEM to see its own message.')
        '0x8A150109' = @('winget: installed - a restart finishes it (0x8A150109).', 'Nothing to do: the restart finishes it.')
        '0x80070109' = @('For a Winget app: winget''s "installed - a restart finishes it" (0x8A150109) as Intune reports it. Otherwise Windows error 265 (or exit code 265 from the installer).', 'Nothing to do: the restart finishes it.')
        '0x8A15010A' = @('winget: a restart is needed before it can install (0x8A15010A).', 'Restart the device - Intune tries again after.')
        '0x8007010A' = @('For a Winget app: winget''s "a restart is needed before it can install" (0x8A15010A) as Intune reports it. Otherwise Windows error 266 (or exit code 266 from the installer).', 'Restart the device - Intune tries again after.')
        '0x8A15010B' = @('winget: the installer started a restart (0x8A15010B).', 'Nothing to do - the next check after the restart decides.')
        '0x8007010B' = @('For a Winget app: winget''s "the installer started a restart" (0x8A15010B) as Intune reports it. Otherwise Windows error 267 (or exit code 267 from the installer).', 'Nothing to do - the next check after the restart decides.')
        '0x8A15010C' = @('winget: the installation was cancelled (0x8A15010C).', 'Someone cancelled it, or the installer asked something - Intune tries again.')
        '0x8007010C' = @('For a Winget app: winget''s "the installation was cancelled" (0x8A15010C) as Intune reports it. Otherwise Windows error 268 (or exit code 268 from the installer).', 'Someone cancelled it, or the installer asked something - Intune tries again.')
        '0x8A15010D' = @('winget: another version is already installed (0x8A15010D).', 'Often a copy installed per user or by another installer - remove it, then Intune tries again.')
        '0x8007010D' = @('For a Winget app: winget''s "another version is already installed" (0x8A15010D) as Intune reports it. Otherwise Windows error 269 (or exit code 269 from the installer).', 'Often a copy installed per user or by another installer - remove it, then Intune tries again.')
        '0x8A15010E' = @('winget: a newer version is installed (no downgrade) (0x8A15010E).', 'The device has a newer version than the pinned one - pin the newer one, or leave it.')
        '0x8007010E' = @('For a Winget app: winget''s "a newer version is installed (no downgrade)" (0x8A15010E) as Intune reports it. Otherwise Windows error 270 (or exit code 270 from the installer).', 'The device has a newer version than the pinned one - pin the newer one, or leave it.')
        '0x8A15010F' = @('winget: a policy on the device blocks the install (0x8A15010F).', 'Check the devices software restriction / AppLocker policies.')
        '0x8007010F' = @('For a Winget app: winget''s "a policy on the device blocks the install" (0x8A15010F) as Intune reports it. Otherwise Windows error 271 (or exit code 271 from the installer).', 'Check the devices software restriction / AppLocker policies.')
        '0x8A150110' = @('winget: a dependency failed to install (0x8A150110).', 'The dependencys own error says why.')
        '0x80070110' = @('For a Winget app: winget''s "a dependency failed to install" (0x8A150110) as Intune reports it. Otherwise Windows error 272 (or exit code 272 from the installer).', 'The dependencys own error says why.')
        '0x8A150111' = @('winget: the package is in use by another application (0x8A150111).', 'Close the app using it (or restart the device) - Intune tries again.')
        '0x80070111' = @('For a Winget app: winget''s "the package is in use by another application" (0x8A150111) as Intune reports it. Otherwise Windows error 273 (or exit code 273 from the installer).', 'Close the app using it (or restart the device) - Intune tries again.')
        '0x8A150112' = @('winget: an invalid parameter was passed to the installer (0x8A150112).', 'Check the apps install switches (Override) in the catalog.')
        '0x80070112' = @('For a Winget app: winget''s "an invalid parameter was passed to the installer" (0x8A150112) as Intune reports it. Otherwise Windows error 274 (or exit code 274 from the installer).', 'Check the apps install switches (Override) in the catalog.')
        '0x8A150113' = @('winget: the installer doesnt support this system (0x8A150113).', 'The devices Windows version or architecture isnt supported by this version.')
        '0x80070113' = @('For a Winget app: winget''s "the installer doesnt support this system" (0x8A150113) as Intune reports it. Otherwise Windows error 275 (or exit code 275 from the installer).', 'The devices Windows version or architecture isnt supported by this version.')
        '0x8A150114' = @('winget: the installer cant upgrade the installed version (0x8A150114).', 'Uninstall the installed version first (supersede it with uninstall).')
        '0x80070114' = @('For a Winget app: winget''s "the installer cant upgrade the installed version" (0x8A150114) as Intune reports it. Otherwise Windows error 276 (or exit code 276 from the installer).', 'Uninstall the installed version first (supersede it with uninstall).')
        # 2.74.0: winget found no installer for this device - most often the manifest gives no Scope and the command asks
        # for --scope machine (IrfanView PlugIns), or no installer for the device's architecture.
        '0x8A150010' = @('winget: no applicable installer for this device (0x8A150010).', 'Most often its manifest gives no scope and the install command asks for --scope machine, or it has no installer for the device''s architecture. Send it as a package (the side panel''s Delivery: Package) - the installer goes in the package, no winget on the device.')
        '0x80070010' = @('For a Winget app: winget''s "no applicable installer" (0x8A150010) as Intune reports it. Otherwise Windows error 16.', 'Most often its manifest gives no scope and the install command asks for --scope machine, or it has no installer for the device''s architecture. Send it as a package (the side panel''s Delivery: Package) - the installer goes in the package, no winget on the device.')
        '0x80070001' = @('The installer returned 1 (incorrect function / generic failure).', 'Exit code 1 is the installer''s own "failed" - run it by hand as SYSTEM to see why; for scripts, check the script''s errors.')
    }
    if ($ManagedWinget -and $hex -eq '0x87D1041C') {
        return [ordered]@{ hex = $hex; meaning = 'winget finished, but the pinned version wasn''t detected afterwards. With a winget app this is most often an older copy installed per user (in the user''s profile) or with another installer type: winget leaves it, or installs next to it, and Windows still lists the old version.'
            fix = 'Signed in on the device as the user who has it (a copy installed for one user shows only in that user''s Settings > Apps), uninstall the second entry of the app. Intune tries the install again about 24 hours after the failure - a Sync doesn''t make it sooner; to retry now, on the device under HKLM\SOFTWARE\Microsoft\IntuneManagementExtension\Win32Apps\<user ID> delete the key <app ID>_<number> and the key under GRS that holds the app''s ID, then restart the Microsoft Intune Management Extension service. If there is no second entry, check the detection rule.' }
    }
    if ($known.ContainsKey($hex)) { return [ordered]@{ hex = $hex; meaning = $known[$hex][0]; fix = $known[$hex][1] } }
    if (($u -band 0xFFFF0000L) -eq 0x80070000L) {
        $w = [int]($u -band 0xFFFF)
        if ($w -ge 1600 -and $w -le 1650) { return [ordered]@{ hex = $hex; meaning = "Windows Installer error $w."; fix = "Look up MSI error $w; run the installer by hand as SYSTEM with logging (/l*v) to see the cause." } }
        return [ordered]@{ hex = $hex; meaning = "Windows error $w (or exit code $w from the installer)."; fix = "Search for $hex; if it is the installer's own exit code, its vendor documents it - add it to the return codes if it means success." }
    }
    if (($u -band 0xFFF00000L) -eq 0x87D00000L) { return [ordered]@{ hex = $hex; meaning = 'An error of the Intune Management Extension (the agent that installs Win32 apps).'; fix = "Search for $hex; the device's IntuneManagementExtension.log has the details." } }
    if ($u -eq 9009) { return [ordered]@{ hex = $hex; meaning = $known['0x80072329'][0]; fix = $known['0x80072329'][1] } }
    if ($u -lt 0x10000L) { return [ordered]@{ hex = $hex; meaning = "The installer exited with $u."; fix = "An exit code Intune doesn't know as success: the installer's documentation says what $u means - add it to the return codes if it means success." } }
    return [ordered]@{ hex = $hex; meaning = 'An error Intune reported.'; fix = "Search for $hex." }
}

function Global:Get-InstallErrorTop {
    <#
      Pure: the most common install errors in an install status report's
      rows (each with ErrorCode), most frequent first -
      @(@{ hex; count; meaning; fix }), at most -Top.
    #>
    param($Rows, [int]$Top = 5, [switch]$ManagedWinget)
    $byHex = @{}
    foreach ($r in @($Rows)) {
        if (-not $r) { continue }
        $code = if ($r -is [System.Collections.IDictionary]) { $r['ErrorCode'] } else { $r.ErrorCode }
        # The report's ErrorCode can come formatted ("0x87D1041C (-2016345060)") - the hex is first.
        $info = Get-InstallErrorInfo $code -ManagedWinget:$ManagedWinget
        if (-not $info) { continue }
        if (-not $byHex.ContainsKey($info.hex)) { $byHex[$info.hex] = [ordered]@{ hex = $info.hex; count = 0; meaning = $info.meaning; fix = $info.fix } }
        $byHex[$info.hex].count++
    }
    return @($byHex.Values | Sort-Object @{ Expression = { $_.count }; Descending = $true }, @{ Expression = { $_.hex } } | Select-Object -First $Top)
}

function Global:Get-AppRecordFieldValues {
    <#
      Pure: an app record's fields as field -> compact JSON, for the change
      history: 'metadata.<name>' for each Intune detail, the icon only as a
      fingerprint (an image isn't history text).
    #>
    param($Record)
    $out = [ordered]@{}
    if (-not $Record) { return $out }
    $pairs = if ($Record -is [System.Collections.IDictionary]) { @($Record.Keys | ForEach-Object { @{ Name = [string]$_; Value = $Record[$_] } }) } else { @($Record.PSObject.Properties | ForEach-Object { @{ Name = $_.Name; Value = $_.Value } }) }
    foreach ($p in $pairs) {
        if ($p.Name -eq 'metadata') {
            $m = $p.Value
            if ($m) {
                $mp = if ($m -is [System.Collections.IDictionary]) { @($m.Keys | ForEach-Object { @{ Name = [string]$_; Value = $m[$_] } }) } else { @($m.PSObject.Properties | ForEach-Object { @{ Name = $_.Name; Value = $_.Value } }) }
                # Which fields wait to be emptied in Intune is bookkeeping, not a change anyone made (2.38.34).
                # Nor where a starter set app came from and its scripts' hash (2.38.82).
                foreach ($q in $mp) { if ($q.Name -eq 'clearedFields' -or $q.Name -in (Get-MetadataLocalOnlyFields)) { continue }; $j = ConvertTo-Json -InputObject $q.Value -Compress -Depth 12; $out["metadata.$($q.Name)"] = $(if ($j) { [string]$j } else { 'null' }) }
            }
            continue
        }
        if ($p.Name -eq 'icon') {
            $v = if ($p.Value) { [string]$p.Value.value } else { '' }
            $out['icon'] = $(if ($v) { $sha = [System.Security.Cryptography.SHA256]::Create(); try { '"image ' + ([System.BitConverter]::ToString($sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($v)), 0, 6) -replace '-', '') + '"' } finally { $sha.Dispose() } } else { 'null' })
            continue
        }
        # Windows PowerShell's ConvertTo-Json gives nothing for $null - 'null', as everywhere else.
        $j = ConvertTo-Json -InputObject $p.Value -Compress -Depth 12
        $out[$p.Name] = $(if ($j) { [string]$j } else { 'null' })
    }
    return $out
}

function Global:Get-AppRecordChanges {
    # Pure: the fields that differ between two versions of an app record, @(@{ field; before; after }) with the values as compact JSON.
    param($Before, $After)
    $a = Get-AppRecordFieldValues $Before; $b = Get-AppRecordFieldValues $After
    # '' too: Windows PowerShell's ConvertTo-Json gives nothing at all for $null.
    $empty = @('null', '""', '[]', '')
    $keys = @(@($a.Keys) + @($b.Keys) | Select-Object -Unique)
    return @(foreach ($k in $keys) {
        $x = if ($a.Contains($k)) { [string]$a[$k] } else { 'null' }
        $y = if ($b.Contains($k)) { [string]$b[$k] } else { 'null' }
        # Missing, null, empty text and an empty list all mean "not set" - not a change.
        if ($x -cne $y -and -not ($empty -contains $x -and $empty -contains $y)) { [ordered]@{ field = $k; before = $x; after = $y } }
    })
}

function Global:Test-AppRecordFieldRevertable {
    # Pure: whether the history can put a field back by itself - not the name (a rename), the icon, nor what ties the app to Intune.
    param([string]$Field)
    # Not the commands and detection rule either: they run as SYSTEM on devices, and the history is a file in the Backups
    # folder - those come back only with a whole earlier version (Earlier versions shows the file in full).
    return -not ($Field -in 'appName', 'icon', 'appId', 'intuneAppType', 'intuneAppVersion', 'releases', 'packagePath', 'metadata.installCommand', 'metadata.uninstallCommand', 'metadata.detectionRule')
}

function Global:Set-AppRecordFieldJson {
    <#
      Sets one field of an app record (as Get-AppRecordFieldValues names it)
      from compact JSON. $false for one the history doesn't put back.
    #>
    param($Record, [string]$Field, [string]$Json)
    if (-not (Test-AppRecordFieldRevertable $Field)) { return $false }
    $t = ([string]$Json).Trim()
    # Assigned in each branch, not as "$value = if ...": that goes through the
    # pipeline, which turns a one-item list into the item and an empty one into $null.
    $value = $null
    if ($t -eq '[]') { $value = @() }
    elseif ($t.StartsWith('"')) { $value = [regex]::Unescape($t.Substring(1, $t.Length - 2)) }
    # Piped, so the list is enumerated - Windows PowerShell's ConvertFrom-Json hands a JSON list over as one object.
    elseif ($t.StartsWith('[')) { $parsed = ConvertFrom-Json -InputObject $t; $value = @($parsed | ForEach-Object { $_ }) }
    elseif ($t -and $t -ne 'null') { $value = ConvertFrom-Json -InputObject $t }
    $target = $Record; $name = $Field
    if ($Field -like 'metadata.*') {
        $name = $Field.Substring(9)
        $target = if ($Record -is [System.Collections.IDictionary]) { $Record['metadata'] } else { $Record.metadata }
        if (-not $target) { return $false }
    }
    if ($target -is [System.Collections.IDictionary]) { $target[$name] = $value }
    elseif ($target.PSObject.Properties[$name]) { $target.$name = $value }
    else { $target | Add-Member -NotePropertyName $name -NotePropertyValue $value }
    return $true
}

function Global:Get-CleanupAppSet {
    <#
      Pure (2.38.58): the clean-up apps of the starter set - script apps that remove what PCs come with, unattended,
      as Required apps. Their scripts are in code\EmbeddedScripts\Cleanup: Install.ps1 and the detection script are
      the same text (the files below, in order), the detection one only looks. Found = nothing of the list is left,
      so a PC that gets it back (a vendor tool reinstalling it) is cleaned again.
    #>
    return @(
        [ordered]@{ id = 'IntuneAppCatalog.Cleanup.Lenovo'; name = 'Remove preinstalled vendor apps - Lenovo'; files = @('Lenovo.ps1', 'Common.ps1')
            why = 'For Lenovo PCs: removes Lenovo Now, Lenovo AI Now, Lenovo Qira, Lenovo Smart Meeting (and its Smart Communication app), Motorola Smart Connect, Adobe Express, Adobe Photoshop Express and McAfee WebAdvisor, and stops Lenovo offering new software - unattended. Lenovo Vantage and its driver and BIOS updates stay. McAfee''s suite: Remove McAfee.'
            notes = 'Removes Lenovo Now, Lenovo AI Now, Lenovo Qira, Lenovo Smart Meeting Components and Lenovo Smart Communication, Motorola Smart Connect, Adobe Photoshop Express / Adobe Express (for every user and from the image) and McAfee WebAdvisor (the list is at the top of Install.ps1 and of the detection script - keep them the same). Once per version of its settings it blocks Lenovo''s app promotion and messaging plug-ins (HKLM\SOFTWARE\Policies\Lenovo\ImController), takes off a block of System Update''s plug-in and turns off Lenovo Now''s and Vantage''s message tasks. McAfee''s suite is Remove McAfee''s (2.65.0). Test on one PC first; the log is C:\ProgramData\Microsoft\IntuneManagementExtension\Logs\IntuneAppCatalog-Cleanup-Lenovo.log.' }
        [ordered]@{ id = 'IntuneAppCatalog.Cleanup.HP'; name = 'Remove preinstalled vendor apps - HP'; files = @('HP.ps1', 'Common.ps1')
            why = 'For HP PCs: removes HP Wolf Security (Sure Click, Sure Sense, Sure Run, Sure Recover, Client Security Manager), HP''s add-ons (myHP, Insights, Connection Optimizer, Notifications, Presence Video, QuickDrop, WorkWell, JumpStarts, EasyClean, Privacy Settings, Hardware Diagnostics, ...) and McAfee WebAdvisor - unattended. HP Support Assistant and what keys, audio, power, docks and the BIOS need stay. McAfee''s suite: Remove McAfee.'
            notes = 'Removes HP Wolf Security, HP''s add-ons and McAfee WebAdvisor; HP Support Assistant stays (the list is at the top of Install.ps1 and of the detection script - keep them the same). Test on one PC first; the log is C:\ProgramData\Microsoft\IntuneManagementExtension\Logs\IntuneAppCatalog-Cleanup-HP.log.' },
        [ordered]@{ id = 'IntuneAppCatalog.Cleanup.Office'; name = 'Remove preinstalled Office'; files = @('Office.ps1')
            why = 'Removes the consumer Microsoft 365 trial PCs come with (Family/Personal, in every language) and the free OneNote that comes with it - Microsoft 365 Apps for enterprise, Visio, Project and bought Office stay.'
            notes = 'Removes the Microsoft 365 Family/Personal trial a PC came with (and the free OneNote), in every language, with Office''s own uninstall commands (nothing downloaded). Microsoft 365 Apps for enterprise or business, Visio, Project and volume-licensed Office stay. If it runs while Microsoft 365 Apps installs, one of them fails and Intune tries again later. The log is C:\ProgramData\Microsoft\IntuneManagementExtension\Logs\IntuneAppCatalog-Cleanup-Office.log.' },
        # 2.65.0: McAfee on its own - every vendor's PCs come with it (Lenovo, HP, Dell, Acer), and its removal tool is large.
        [ordered]@{ id = 'IntuneAppCatalog.Cleanup.McAfee'; name = 'Remove McAfee'; files = @('McAfee.ps1', 'Common.ps1')
            why = 'Removes the consumer McAfee from any PC - the suite (with McAfee''s removal tool MCPR), its Store app and WebAdvisor - unattended. A restart may finish it. McAfee''s business products (Agent, Endpoint Security, ...) stay.'
            notes = 'Removes McAfee''s suite, its Store app and WebAdvisor (the list is at the top of Install.ps1 and of the detection script - keep them the same). The suite needs McAfee''s removal tool: the script fetches it from McAfee (download.mcafee.com must be reachable) - newer builds won''t run unattended, so put the files of an MCPR that does (mccleanup.exe 10.4 and the rest) in its packages folder: editor > Upload another..., Into a folder of its own, then Build package. It stops once McAfee is gone; a restart clears what is left. Test on one PC first; the log is C:\ProgramData\Microsoft\IntuneManagementExtension\Logs\IntuneAppCatalog-Cleanup-McAfee.log.' }
        # 2.38.77: Windows' own extras - for every PC, whatever its vendor.
        [ordered]@{ id = 'IntuneAppCatalog.Cleanup.Windows'; name = 'Remove Windows extras'; files = @('Windows.ps1', 'Common.ps1')
            why = 'Removes the Store apps Windows comes with that a work PC doesn''t need: Xbox and the Game Bar, Solitaire, Clipchamp, News, Weather, Tips, Get Help, Feedback Hub, To Do, Teams (free), Mail and Calendar, the new Outlook (Outlook comes with Microsoft 365), Maps, Movies & TV, Paint 3D, People, Microsoft Family, Power Automate, Cortana and Bing Search, and the promoted apps (Spotify, Disney+, Netflix, Prime Video, TikTok, Instagram, Facebook, LinkedIn, Candy Crush, ...). The Store, Calculator, Photos, Notepad, Paint, Snipping Tool, Terminal, Camera and Teams for work stay.'
            notes = 'Removes these Store apps for every user and from the Windows image, so new users don''t get them (the list is at the top of Install.ps1 and of the detection script - keep them the same). Windows may bring one back with a feature update - the detection then finds it and it is removed again. The log is C:\ProgramData\Microsoft\IntuneManagementExtension\Logs\IntuneAppCatalog-Cleanup-Windows.log.' }
        # 2.80.81: Cortex XDR - when an organization leaves Palo Alto's endpoint protection. Not ticked by default: it
        # needs Cortex XDR's uninstall password (set on its page - kept in its package, never in its scripts).
        [ordered]@{ id = 'IntuneAppCatalog.Cleanup.CortexXDR'; name = 'Remove Cortex XDR'; files = @('Cortex.ps1', 'Common.ps1'); options = 'password'; recommended = $false
            why = 'Removes Palo Alto Networks'' Cortex XDR agent (and its earlier name, Traps) unattended, with its uninstall password - for leaving Cortex XDR. Set the password on its page before sending it; a restart may finish it.'
            notes = 'Removes the Cortex XDR agent (also Traps) with its uninstall password: first cytool protect disable turns off its tamper protection (Cortex XDR 9 refuses msiexec while it is on - Error 29000), then msiexec with UNINSTALL_PASSWORD. If Cortex XDR keeps the protection on (a wrong password), nothing else is tried; if msiexec fails, the protection is turned back on. The password is the one of the Agent Settings profile the devices have in Cortex XDR: set it on this app''s page (Uninstall password...) - it goes into its packages folder as uninstall-password.txt, into its package only (not into its scripts or the detection rule, which Intune shows), and is never written to the log. Build package and send it after setting it. Anyone who can read the package (Intune admins, the device while it installs) can read the password: change it in Cortex XDR once the devices are clean. Without it every device fails and says so. The log is C:\ProgramData\Microsoft\IntuneManagementExtension\Logs\IntuneAppCatalog-Cleanup-CortexXDR.log.' }
    )
}

function Global:Get-DownloadAppSet {
    <#
      Pure (2.38.66): the starter set's apps fetched from their vendor when they install - script apps for software
      whose winget manifest keeps breaking (the vendor replaces the file at the same address: "installer hash mismatch").
      Their scripts are in code\EmbeddedScripts\Download: Install.ps1, Uninstall.ps1 and the detection script are the
      same text (the files below, in order) - $Action says which part runs. The file is used only when it is signed by
      the vendor.
    #>
    return @(
        [ordered]@{ id = 'IntuneAppCatalog.Download.TeamViewer'; name = 'TeamViewer'; files = @('TeamViewer.ps1', 'Common.ps1'); kind = 'download'; publisher = 'TeamViewer'; watch = 'TeamViewer.TeamViewer'
            why = 'Remote support - the full app, for the support team (a TeamViewer licence for business use). Downloaded from TeamViewer when it installs, always the newest - not through winget, whose manifest breaks whenever TeamViewer replaces the file.'
            notes = 'Downloads TeamViewer_Setup_x64.exe from download.teamviewer.com when it installs (the PC must reach it) and installs it only when it is signed by TeamViewer. TeamViewer updates itself afterwards, as set in its options. The log is C:\ProgramData\Microsoft\IntuneManagementExtension\Logs\IntuneAppCatalog-TeamViewer.log.' },
        [ordered]@{ id = 'IntuneAppCatalog.Download.TeamViewerQS'; name = 'TeamViewer QuickSupport'; files = @('TeamViewerQS.ps1', 'Common.ps1'); kind = 'download'; publisher = 'TeamViewer'; watch = 'TeamViewer.TeamViewer.QuickSupport'
            why = 'On users'' PCs: the user starts it and gives support the ID - nothing runs in the background. Downloaded from TeamViewer when it installs, put in Program Files with a Start menu and desktop shortcut.'
            notes = 'Downloads TeamViewerQS_x64.exe from download.teamviewer.com when it installs (the PC must reach it) and uses it only when it is signed by TeamViewer: put in C:\Program Files\TeamViewer QuickSupport, with shortcuts in the Start menu and on the desktop. It is the version of the day it was installed - Uninstall and install it again (or a new release of this app) for a newer one. The log is C:\ProgramData\Microsoft\IntuneManagementExtension\Logs\IntuneAppCatalog-TeamViewerQS.log.' }
        # 2.65.0: Chrome from Google - its winget manifest lags behind Google's MSI (0x8A150011 until it caught up).
        # 2.80.68: it watches winget's Google.Chrome - its scripts want that version at least (an older Chrome gets the newest
        # MSI), and Releases shows the older installs with Bring up to date. winget lags behind Google: never too high.
        [ordered]@{ id = 'IntuneAppCatalog.Download.Chrome'; name = 'Google Chrome'; files = @('Chrome.ps1', 'Common.ps1'); kind = 'download'; publisher = 'Google'; watch = 'Google.Chrome'; category = 'Browsers'
            why = 'Chrome''s enterprise MSI for all users, downloaded from Google when it installs - not through winget, whose manifest lags behind each new Chrome (installs failed with "installer hash mismatch" meanwhile). Chrome updates itself afterwards; manage it by policy.'
            notes = 'Downloads googlechromestandaloneenterprise64.msi from dl.google.com when it installs (the PC must reach it) and installs it only when it is signed by Google LLC, for all users. Chrome updates itself afterwards - set its updates and settings by policy (Intune settings catalog, Google Chrome). The log is C:\ProgramData\Microsoft\IntuneManagementExtension\Logs\IntuneAppCatalog-GoogleChrome.log.' }
    )
}

function Global:Get-StarterWatchWinget {
    <#
      Pure (2.63.0): the winget package a starter app fetched from its vendor is watched by (TeamViewer: TeamViewer.TeamViewer)
      - its newest version is what devices should have, and what its detection asks for at least. By its starter ID, else
      (added before 2.38.79) by its name with the starter set's script as its detection. '' for any other app.
    #>
    param($Raw)
    if (-not $Raw -or [string]$Raw.wingetId) { return '' }
    $m = $Raw.metadata
    $sid = if ($m -and $m.PSObject.Properties['starterId']) { [string]$m.starterId } else { '' }
    $set = @(Get-DownloadAppSet)
    $hit = @(if ($sid) { $set | Where-Object { $_.id -eq $sid } } else {
            $det = if ($m -and $m.detectionRule -and $m.detectionRule.PSObject.Properties['Script_Content']) { [string]$m.detectionRule.Script_Content } else { '' }
            if ($det -like "*from Intune App Catalog's starter set*") { $set | Where-Object { $_.name -eq [string]$Raw.appName } } })
    if ($hit.Count -and $hit[0].watch) { return [string]$hit[0].watch }
    return ''
}

function Global:Get-SetupAppSet {
    <#
      Pure (2.38.77): the starter set's Windows set-up apps - script apps that set how a new PC looks (defaults each user
      can change afterwards). Their scripts are in code\EmbeddedScripts\Setup: Install.ps1, Uninstall.ps1 and the
      detection script are the same text - $Action says which part runs. Found = this version was applied.
    #>
    return @(
        [ordered]@{ id = 'IntuneAppCatalog.Setup.DesktopDefaults'; name = 'Windows desktop defaults'; files = @('DesktopDefaults.ps1', 'Common.ps1'); kind = 'setup'
            why = 'How a new PC looks at the first sign-in: only File Explorer and Edge on the taskbar, search as an icon, the taskbar on the left, no Widgets, Task view, Chat or Copilot buttons; dark mode; no desktop shortcuts except TeamViewer (Edge doesn''t put its own back), This PC and the Recycle Bin shown; the lock screen without Windows spotlight, fun facts and tips; no suggestions, welcome pages or apps Windows installs on its own. Defaults - each user can change them.'
            notes = 'The settings go into the default profile (everyone who signs in for the first time) and the profiles already on the PC (after they sign in again); the taskbar''s pins only for new profiles. Only Edge''s desktop shortcut is held back by a policy. The wallpaper and the lock screen picture are their own app since 2.60.0 - Windows desktop wallpaper. To apply a changed script again, raise $SettingsVersion at its top (in Install.ps1 and the detection script). The log is C:\ProgramData\Microsoft\IntuneManagementExtension\Logs\IntuneAppCatalog-WindowsDesktopDefaults.log.' }
        # 2.60.0: the wallpaper and the lock screen picture, out of Windows desktop defaults - one can be had without the other.
        [ordered]@{ id = 'IntuneAppCatalog.Setup.Wallpaper'; name = 'Windows desktop wallpaper'; files = @('Wallpaper.ps1', 'Common.ps1'); kind = 'setup'
            why = 'Your wallpaper on the desktop and the lock screen of a new PC (the lock screen on Windows Enterprise and Education only - Pro keeps Windows'' own) - or a solid black desktop until you add one. A default - each user can change it.'
            notes = 'Put your wallpaper in its packages folder as wallpaper.jpg (or .png) - editor > App > Upload another... - then Build package; without one the desktop is solid black. Added to a catalog that has Windows desktop defaults with a wallpaper in its folder, that picture is copied here. It goes into the default profile (everyone who signs in for the first time) and the profiles already on the PC (after they sign in again). The lock screen picture needs Windows Enterprise or Education (Pro shows Windows'' own picture). Another picture: put it in the packages folder and raise $SettingsVersion at the top of the scripts (in Install.ps1 and the detection script), then send. The log is C:\ProgramData\Microsoft\IntuneManagementExtension\Logs\IntuneAppCatalog-WindowsWallpaper.log.' }
        # 2.51.0: the language, formats, region and keyboard of a new PC - chosen when it is added (options = 'language').
        [ordered]@{ id = 'IntuneAppCatalog.Setup.Language'; name = 'Windows language and region'; files = @('Language.ps1'); kind = 'setup'; options = 'language'
            why = 'Sets the display language, formats, region and keyboard of a PC for the welcome screen, new users and - once, at their next sign-in - the users already on it; other language packs are removed. The language is installed from Windows Update when the Windows image doesn''t have it. For Autopilot: assign it to device groups and put it on the Enrollment Status Page''s list.'
            notes = 'Chosen when it is added; the app''s page > Language and region... changes it (then Send to Intune). Installs the display language from Windows Update when it isn''t there (the PC must reach Windows Update - it tries again when it can''t), sets the system locale, region, formats and keyboard, and copies them to the welcome screen and the template for new users. Users already on the PC get the language list (only the chosen language and keyboard), formats, region and display language once, at their next sign-in (Active Setup); after that each can change them. Language packs other than the chosen ones and the one Windows was installed with are removed. Needs Windows 11 22H2 or later; it asks for a restart (3010, a soft reboot). The log is C:\ProgramData\Microsoft\IntuneManagementExtension\Logs\IntuneAppCatalog-WindowsLanguage.log.' }
        # 2.80.8: ImageGlass opens iPhone photos for everyone - it registers itself per user, Windows' default associations
        # policy makes it the default. needs: ImageGlass comes along and is its dependency (Intune installs it first).
        [ordered]@{ id = 'IntuneAppCatalog.Setup.ImageGlassDefault'; name = 'ImageGlass as default for HEIC'; files = @('ImageGlassDefault.ps1'); kind = 'setup'; needs = 'DuongDieuPhap.ImageGlass'; recommended = $false
            why = 'iPhone photos (.heic, .heif) open in ImageGlass for everyone on the PC - Windows'' own viewer needs the HEVC codec for them, which isn''t free to deploy. Needs ImageGlass, which comes along.'
            notes = 'ImageGlass registers itself for the formats at each sign-in (a scheduled task, a minute late - its own command, no window), and Windows'' default associations policy makes it the default: from the next sign-in (the one after for a new user). Users can open a file with something else; the default comes back at the next sign-in. The policy takes one file per PC - when your organisation sets one already, this stops and its log says so.' }
    )
}

function Global:Get-LanguagePresets {
    <#
      Pure (2.51.0): the choices of "Windows language and region" - the display language (the language pack installed),
      the users' language (in their language list), the formats and system locale, the region (Windows' GeoId) and the
      keyboard (an input method tip, language:layout). The first is the default when nothing else fits.
    #>
    return @(
        [ordered]@{ id = 'de-CH'; label = 'German (Switzerland)'; display = 'de-DE'; user = 'de-CH'; locale = 'de-CH'; geoId = 223; keyboard = '0807:00000807' }
        [ordered]@{ id = 'fr-CH'; label = 'French (Switzerland)'; display = 'fr-FR'; user = 'fr-CH'; locale = 'fr-CH'; geoId = 223; keyboard = '100C:0000100C' }
        [ordered]@{ id = 'it-CH'; label = 'Italian (Switzerland)'; display = 'it-IT'; user = 'it-CH'; locale = 'it-CH'; geoId = 223; keyboard = '0810:0000100C' }
        [ordered]@{ id = 'en-CH'; label = 'English, with Swiss formats and keyboard (Swiss German)'; display = 'en-US'; user = 'en-US'; locale = 'de-CH'; geoId = 223; keyboard = '0409:00000807' }
        [ordered]@{ id = 'de-DE'; label = 'German (Germany)'; display = 'de-DE'; user = 'de-DE'; locale = 'de-DE'; geoId = 94; keyboard = '0407:00000407' }
        [ordered]@{ id = 'de-AT'; label = 'German (Austria)'; display = 'de-DE'; user = 'de-AT'; locale = 'de-AT'; geoId = 14; keyboard = '0C07:00000407' }
        [ordered]@{ id = 'fr-FR'; label = 'French (France)'; display = 'fr-FR'; user = 'fr-FR'; locale = 'fr-FR'; geoId = 84; keyboard = '040C:0000040C' }
        [ordered]@{ id = 'it-IT'; label = 'Italian (Italy)'; display = 'it-IT'; user = 'it-IT'; locale = 'it-IT'; geoId = 118; keyboard = '0410:00000410' }
        [ordered]@{ id = 'nl-NL'; label = 'Dutch (Netherlands)'; display = 'nl-NL'; user = 'nl-NL'; locale = 'nl-NL'; geoId = 176; keyboard = '0413:00020409' }
        [ordered]@{ id = 'es-ES'; label = 'Spanish (Spain)'; display = 'es-ES'; user = 'es-ES'; locale = 'es-ES'; geoId = 217; keyboard = '0C0A:0000040A' }
        [ordered]@{ id = 'en-GB'; label = 'English (United Kingdom)'; display = 'en-GB'; user = 'en-GB'; locale = 'en-GB'; geoId = 242; keyboard = '0809:00000809' }
        [ordered]@{ id = 'en-US'; label = 'English (United States)'; display = 'en-US'; user = 'en-US'; locale = 'en-US'; geoId = 244; keyboard = '0409:00000409' }
    )
}

function Global:Get-LanguagePreset {
    # Pure (2.51.0): one choice by its id ($null when there is none by that id).
    param([string]$Id)
    return @(Get-LanguagePresets | Where-Object { $_.id -eq $Id }) | Select-Object -First 1
}

function Global:Get-LanguageScriptHead {
    # Pure (2.51.0): the lines at the top of "Windows language and region"'s scripts that say the choice - values from
    # the fixed list only, so nothing typed ends up in a script that runs as SYSTEM.
    # -Key (2.80.17): which of several language apps this is - after the choice's lines (Get-WebAppLanguagePreset reads
    # those back as they are); none for the first, whose scripts stay as they were.
    param([string]$PresetId, [string]$Key = '')
    $p = Get-LanguagePreset $PresetId
    if (-not $p) { $p = @(Get-LanguagePresets)[0] }
    $k = if ($Key -match '^[A-Za-z0-9-]{1,24}$') { "`$LanguageKey = '$Key'`r`n" } else { '' }
    return ("# The choice: {0}`r`n`$DisplayLanguage = '{1}'`r`n`$UserLanguage = '{2}'`r`n`$Locale = '{3}'`r`n`$GeoId = {4}`r`n`$Keyboard = '{5}'`r`n" -f $p.label, $p.display, $p.user, $p.locale, [int]$p.geoId, $p.keyboard) + $k
}

function Global:Get-SetupStarterItem {
    # Pure (2.38.77): one Windows set-up app as a starter set entry.
    param([int]$Index)
    $c = @(Get-SetupAppSet)[$Index]
    # 2.51.0: an app with a choice to make when it is added (options = 'language').
    # 2.80.8: one not every PC wants (ImageGlass as default for HEIC) says recommended = $false.
    $item = [ordered]@{ id = $c.id; name = $c.name; category = 'Windows set-up'; recommended = -not ($c.Contains('recommended') -and -not $c.recommended); why = $c.why }
    if ($c.options) { $item.options = [string]$c.options }
    return $item
}

function Global:Get-ScriptStarterAppSet {
    # Pure (2.38.66): every script app of the starter set - the clean-up apps, the ones fetched from their vendor and
    # (2.38.77) the Windows set-up ones.
    return @(@(Get-CleanupAppSet) + @(Get-DownloadAppSet) + @(Get-SetupAppSet))
}

function Global:Get-DownloadStarterItem {
    # Pure (2.38.66): one app fetched from its vendor as a starter set entry.
    param([int]$Index)
    $c = @(Get-DownloadAppSet)[$Index]
    return [ordered]@{ id = $c.id; name = $c.name; category = $(if ($c.category) { [string]$c.category } else { 'Remote access' }); recommended = $true; why = $c.why }
}

function Global:Get-CleanupStarterItem {
    # Pure (2.38.58): one clean-up app as a starter set entry.
    param([int]$Index)
    $c = @(Get-CleanupAppSet)[$Index]
    # 2.80.81: one not every organization wants (Remove Cortex XDR - it needs a password) says recommended = $false.
    $item = [ordered]@{ id = $c.id; name = $c.name; category = 'Clean-up'; recommended = -not ($c.Contains('recommended') -and -not $c.recommended); why = $c.why }
    if ($c.options) { $item.options = [string]$c.options }
    return $item
}

function Global:Get-StarterPackageLanguages {
    # Pure (2.80.82): the language packages offered in Recommended for Firefox, Firefox ESR and Thunderbird (languages =
    # $true) - winget has one per language ("Mozilla.Firefox.de"); the plain package is English (US). Chrome and Edge
    # need none: one installer follows Windows' language. The c-cedilla as [char]: Windows PowerShell 5.1 reads this
    # ASCII file in the ANSI code page.
    return @([ordered]@{ suffix = 'de'; label = 'Deutsch' }, [ordered]@{ suffix = 'fr'; label = ('Fran' + [char]0xE7 + 'ais') })
}

function Global:Get-StarterAppSet {
    <#
      Pure (2.38.0, more in 2.38.1): a starter set of Winget apps organisations deploy, by category. "recommended"
      marks the ones nearly every organisation deploys (browsers, 7-Zip, a PDF reader, a text editor, VLC, Java and
      the Visual C++ runtime) - shown as "common", not ticked (2.38.2: nothing is ticked by default). Every ID was checked against winget's index when it was written.
      Java is Eclipse Temurin (no Oracle licence needed); Chrome is Google's enterprise MSI. Not here: what Windows
      or Microsoft 365 bring (Edge, OneDrive), and VPN clients winget doesn't have (FortiClient, Cisco).
      2.38.21: Microsoft's own two first - Microsoft 365 Apps (Get-OfficeStarterId: Intune's own Office app, with
      Get-OfficeDefaultSettings) and Company Portal (its Microsoft Store app).
    #>
    return @(
        [ordered]@{ id = (Get-OfficeStarterId); name = 'Microsoft 365 Apps'; category = 'Microsoft'; recommended = $true; why = 'Word, Excel, Outlook, PowerPoint, OneNote, Teams, OneDrive and Access - Intune''s own Office app: Monthly Enterprise Channel, 64-bit, the language of Windows, older Office removed (each changeable in the editor).' },
        [ordered]@{ id = '9WZDNCRFJ3PZ'; name = 'Company Portal'; category = 'Microsoft'; recommended = $true; why = 'Where users install the apps they are offered (Available) - the Microsoft Store app, kept up to date by the Store.' },
        # 2.80.30: Quick Assist (its Microsoft Store app) - a device's page helps its user through it (Help the user...).
        [ordered]@{ id = '9P7BP5VNWKX5'; name = 'Quick Assist'; category = 'Microsoft'; recommended = $true; why = 'Remote help for users at their PC: they give you a code and allow you to look or take control - a device''s page here walks you through it. Windows 11 brings it; the Store app keeps it on every PC and current.' },
        # 2.38.58: script apps that take what PCs come with off them - see Get-CleanupAppSet.
        (Get-CleanupStarterItem 0), (Get-CleanupStarterItem 1), (Get-CleanupStarterItem 2), (Get-CleanupStarterItem 3), (Get-CleanupStarterItem 4), (Get-CleanupStarterItem 5),
        # 2.38.77: how a new PC looks - see Get-SetupAppSet.
        (Get-SetupStarterItem 0), (Get-SetupStarterItem 1), (Get-SetupStarterItem 2), (Get-SetupStarterItem 3),
        [ordered]@{ languages = $true; id = 'Mozilla.Firefox'; name = 'Mozilla Firefox'; category = 'Browsers'; recommended = $true; why = 'A second browser beside Edge - many sites and admins expect one.' },
        # 2.65.0: the recommended Chrome is the one fetched from Google (below); winget's stays for who wants it.
        (Get-DownloadStarterItem 2),
        [ordered]@{ id = 'Google.Chrome'; name = 'Google Chrome'; category = 'Browsers'; recommended = $false; why = 'Chrome''s enterprise MSI through winget - fails for a day or so after each new Chrome ("installer hash mismatch") until winget''s manifest catches up; the recommended Google Chrome is fetched from Google instead.' },
        [ordered]@{ languages = $true; id = 'Mozilla.Firefox.ESR'; name = 'Mozilla Firefox ESR'; category = 'Browsers'; recommended = $false; why = 'Instead of Firefox: a release a year, security fixes only - fewer changes for users.' },
        [ordered]@{ id = '7zip.7zip'; name = '7-Zip'; category = 'Files and documents'; recommended = $true; why = 'Opens .7z, .rar, .tar and more - Windows itself only does .zip well.' },
        [ordered]@{ id = 'Adobe.Acrobat.Reader.64-bit'; name = 'Adobe Acrobat Reader'; category = 'Files and documents'; recommended = $true; why = 'Forms and signatures in PDFs that the browser viewers handle badly.' },
        [ordered]@{ id = 'Notepad++.Notepad++'; name = 'Notepad++'; category = 'Files and documents'; recommended = $true; why = 'A text editor for logs, scripts and config files.' },
        [ordered]@{ id = 'Adobe.Acrobat.Pro'; name = 'Adobe Acrobat (Pro / Standard)'; category = 'Files and documents'; recommended = $false; why = 'Editing and creating PDFs - needs an Adobe licence; it replaces Reader.' },
        [ordered]@{ id = 'geeksoftwareGmbH.PDF24Creator'; name = 'PDF24 Creator'; category = 'Files and documents'; recommended = $false; why = 'Free PDF printer and tools: merge, split, compress, convert.' },
        [ordered]@{ id = 'PDFsam.PDFsam'; name = 'PDFsam Basic'; category = 'Files and documents'; recommended = $false; why = 'Merges, splits and rotates PDFs.' },
        [ordered]@{ id = 'SumatraPDF.SumatraPDF'; name = 'SumatraPDF'; category = 'Files and documents'; recommended = $false; why = 'A small, fast PDF reader - instead of Acrobat where forms are not needed.' },
        [ordered]@{ id = 'TheDocumentFoundation.LibreOffice'; name = 'LibreOffice'; category = 'Files and documents'; recommended = $false; why = 'An office suite where there is no Microsoft 365 licence.' },
        [ordered]@{ id = 'Ringler.SnapformViewer'; name = 'Snapform Viewer'; category = 'Files and documents'; recommended = $false; why = 'Fills, saves and submits Snapform forms (.qdf) - Swiss authorities and insurers use them; free.' },
        [ordered]@{ id = 'voidtools.Everything'; name = 'Everything'; category = 'Files and documents'; recommended = $false; why = 'Finds any file by name at once.' },
        [ordered]@{ id = 'JAMSoftware.TreeSize.Free'; name = 'TreeSize Free'; category = 'Files and documents'; recommended = $false; why = 'Shows what fills a disk.' },
        [ordered]@{ id = 'Microsoft.Teams'; name = 'Microsoft Teams'; category = 'Communication'; recommended = $false; why = 'Where Microsoft 365 Apps do not bring it already (the new Teams, for all users).' },
        [ordered]@{ id = 'Zoom.Zoom'; name = 'Zoom'; category = 'Communication'; recommended = $false; why = 'Where customers or partners meet on Zoom.' },
        [ordered]@{ id = 'Cisco.Webex'; name = 'Webex'; category = 'Communication'; recommended = $false; why = 'Where meetings run on Webex.' },
        [ordered]@{ id = 'Jabra.Direct'; name = 'Jabra Direct'; category = 'Communication'; recommended = $false; why = 'For Jabra headsets: firmware updates and settings, and call control in Teams and softphones.' },
        [ordered]@{ id = 'SlackTechnologies.Slack'; name = 'Slack'; category = 'Communication'; recommended = $false; why = 'Where teams or partners chat on Slack.' },
        [ordered]@{ languages = $true; id = 'Mozilla.Thunderbird'; name = 'Thunderbird'; category = 'Communication'; recommended = $false; why = 'A mail client where Outlook is not used.' },
        # 2.79.6: with its .NET 10 runtime (needs) - added first and made its dependency, so it can go as a package too.
        [ordered]@{ id = 'Devolutions.RemoteDesktopManager'; name = 'Remote Desktop Manager'; category = 'Remote access'; recommended = $true; needs = 'Microsoft.DotNet.DesktopRuntime.10'; why = 'For IT: every remote connection (RDP, SSH, VNC, web) in one place, with shared credentials. Comes with the .NET 10 Desktop Runtime it needs - added too, as its dependency, so Intune installs it first.' },
        [ordered]@{ id = 'Citrix.Workspace'; name = 'Citrix Workspace'; category = 'Remote access'; recommended = $false; why = 'For Citrix virtual apps and desktops.' },
        [ordered]@{ id = 'OpenVPNTechnologies.OpenVPNConnect'; name = 'OpenVPN Connect'; category = 'Remote access'; recommended = $false; why = 'For an OpenVPN-based company VPN.' },
        [ordered]@{ id = 'WireGuard.WireGuard'; name = 'WireGuard'; category = 'Remote access'; recommended = $false; why = 'For a WireGuard-based company VPN.' },
        [ordered]@{ id = 'AnyDesk.AnyDesk'; name = 'AnyDesk'; category = 'Remote access'; recommended = $false; why = 'Remote support - needs an AnyDesk licence for business use.' },
        # 2.38.66: TeamViewer and QuickSupport fetched from TeamViewer itself - winget's manifests broke whenever TeamViewer
        # replaced its files (0x8A150011). See Get-DownloadAppSet.
        (Get-DownloadStarterItem 0),
        [ordered]@{ id = 'TeamViewer.TeamViewer.Host'; name = 'TeamViewer Host'; category = 'Remote access'; recommended = $false; why = "On users' PCs: support connects to them unattended (the PC is assigned to the company's TeamViewer account)." },
        (Get-DownloadStarterItem 1),
        [ordered]@{ id = 'Dropbox.Dropbox'; name = 'Dropbox'; category = 'Cloud storage'; recommended = $false; why = 'Where files are shared on Dropbox (OneDrive comes with Windows).' },
        [ordered]@{ id = 'Google.GoogleDrive'; name = 'Google Drive'; category = 'Cloud storage'; recommended = $false; why = 'Where files are shared on Google Drive.' },
        [ordered]@{ id = 'Box.Box'; name = 'Box Drive'; category = 'Cloud storage'; recommended = $false; why = 'Where files are shared on Box.' },
        [ordered]@{ id = 'KeePassXCTeam.KeePassXC'; name = 'KeePassXC'; category = 'Passwords'; recommended = $false; why = 'A local password manager, where no company one is in use.' },
        [ordered]@{ id = 'Bitwarden.Bitwarden'; name = 'Bitwarden'; category = 'Passwords'; recommended = $false; why = 'Where the company password manager is Bitwarden.' },
        [ordered]@{ id = 'AgileBits.1Password'; name = '1Password'; category = 'Passwords'; recommended = $false; why = 'Where the company password manager is 1Password.' },
        [ordered]@{ id = 'VideoLAN.VLC'; name = 'VLC media player'; category = 'Media and design'; recommended = $true; why = 'Plays nearly every audio and video format without extra codecs.' },
        # 2.63.2: iPhone photos (HEIC) - Windows needs the HEVC codec for them, which is no longer free to deploy; ImageGlass
        # opens them with its own, and HEIF Image Extensions is Windows' part for devices that have HEVC.
        [ordered]@{ id = 'DuongDieuPhap.ImageGlass'; name = 'ImageGlass'; category = 'Media and design'; recommended = $true; why = 'A fast image viewer that opens iPhone photos (HEIC/HEIF) and AVIF with its own decoder - no Windows codec needed. Open source, free at work too.' },
        [ordered]@{ id = '9PMMSR1CGPWG'; name = 'HEIF Image Extensions'; category = 'Media and design'; recommended = $true; why = 'Windows'' own HEIF/HEIC support (Microsoft Store, free): iPhone photos in Photos and the Explorer preview on devices that have the HEVC codec - ImageGlass opens them on every device.' },
        [ordered]@{ id = 'Greenshot.Greenshot'; name = 'Greenshot'; category = 'Media and design'; recommended = $false; why = 'Screenshots with arrows and blur - for support tickets and documentation.' },
        [ordered]@{ id = 'IrfanSkiljan.IrfanView'; name = 'IrfanView'; category = 'Media and design'; recommended = $true; why = 'A fast image viewer that opens almost any format.' },
        # 2.64.3: its plug-ins - more formats (2.76.1: not HEIC - IrfanView reads that through Windows' codecs only). needs: added after IrfanView (which comes along
        # when it isn't in the catalog) and installed after it - IrfanView is its dependency.
        [ordered]@{ id = 'IrfanSkiljan.IrfanView.PlugIns'; name = 'IrfanView PlugIns'; category = 'Media and design'; recommended = $true; needs = 'IrfanSkiljan.IrfanView'; why = 'IrfanView''s plug-ins: more formats - camera RAW, JPEG XL, AVIF, PDF and more. Not iPhone photos (HEIC): IrfanView opens those only with Windows'' HEIF and HEVC codecs - for them, ImageGlass. IrfanView comes along and is installed first; keep both on the same version.' },
        [ordered]@{ id = 'dotPDN.PaintDotNet'; name = 'Paint.NET'; category = 'Media and design'; recommended = $false; why = 'Simple image editing beyond Paint.' },
        [ordered]@{ id = 'GIMP.GIMP.3'; name = 'GIMP'; category = 'Media and design'; recommended = $false; why = 'Full image editing, free.' },
        [ordered]@{ id = 'Inkscape.Inkscape'; name = 'Inkscape'; category = 'Media and design'; recommended = $false; why = 'Vector graphics: logos, diagrams, SVG.' },
        [ordered]@{ id = 'Audacity.Audacity'; name = 'Audacity'; category = 'Media and design'; recommended = $false; why = 'Records and edits audio.' },
        [ordered]@{ id = 'OBSProject.OBSStudio'; name = 'OBS Studio'; category = 'Media and design'; recommended = $false; why = 'Records screens and webinars, streams.' },
        [ordered]@{ id = 'SolidWorks.eDrawings'; name = 'eDrawings Viewer'; category = 'Media and design'; recommended = $false; why = 'Views and measures CAD drawings and 3D models (SOLIDWORKS, DWG, STEP) without a CAD licence - free; a large download.' },
        [ordered]@{ id = 'Adobe.CreativeCloud'; name = 'Adobe Creative Cloud'; category = 'Media and design'; recommended = $false; why = 'Installs and updates the Adobe apps a licence includes.' },
        [ordered]@{ id = 'Figma.Figma'; name = 'Figma'; category = 'Media and design'; recommended = $false; why = 'Design and prototypes - for design teams.' },
        [ordered]@{ id = 'Miro.Miro'; name = 'Miro'; category = 'Media and design'; recommended = $false; why = 'The whiteboard app - where Miro is used.' },
        [ordered]@{ id = 'Notion.Notion'; name = 'Notion'; category = 'Media and design'; recommended = $false; why = 'Notes and wikis - where Notion is used.' },
        [ordered]@{ id = 'Microsoft.PowerBI'; name = 'Power BI Desktop'; category = 'Media and design'; recommended = $false; why = 'Builds Power BI reports - for analysts.' },
        # 2.38.25: the PC makers' tools - drivers, BIOS and firmware updates, warranty; Lenovo Vantage only from the Store (9WZDNCRFJ4MV, checked).
        [ordered]@{ id = 'HP.SupportAssistant'; name = 'HP Support Assistant'; category = 'Device vendor tools'; recommended = $false; why = 'On HP PCs: driver, BIOS and firmware updates and diagnostics for the user.' },
        [ordered]@{ id = 'HP.ImageAssistant'; name = 'HP Image Assistant'; category = 'Device vendor tools'; recommended = $false; why = 'On HP business PCs: IT keeps drivers and BIOS current, silently and by policy.' },
        [ordered]@{ id = '9WZDNCRFJ4MV'; name = 'Lenovo Vantage'; category = 'Device vendor tools'; recommended = $false; why = 'On consumer Lenovo PCs (IdeaPad, Legion): updates, warranty and settings (Microsoft Store app).' },
        [ordered]@{ id = 'Lenovo.SystemUpdate'; name = 'Lenovo System Update'; category = 'Device vendor tools'; recommended = $false; why = 'On Lenovo PCs: drivers and BIOS updates without Vantage - scriptable for IT.' },
        [ordered]@{ id = 'Dell.CommandUpdate.Universal'; name = 'Dell Command | Update'; category = 'Device vendor tools'; recommended = $false; why = 'On Dell business PCs: drivers, BIOS and firmware updates, silently and by policy.' },
        [ordered]@{ id = 'EclipseAdoptium.Temurin.25.JRE'; name = 'Java 25 (Eclipse Temurin JRE)'; category = 'Runtimes'; recommended = $true; why = 'Java without an Oracle licence: the current long-term version, for Java apps.' },
        [ordered]@{ id = 'EclipseAdoptium.Temurin.21.JRE'; name = 'Java 21 (Eclipse Temurin JRE)'; category = 'Runtimes'; recommended = $false; why = 'The previous long-term Java - for apps not yet certified on 25.' },
        [ordered]@{ id = 'EclipseAdoptium.Temurin.17.JRE'; name = 'Java 17 (Eclipse Temurin JRE)'; category = 'Runtimes'; recommended = $false; why = 'An older long-term Java - for apps that still need 17.' },
        [ordered]@{ id = 'EclipseAdoptium.Temurin.8.JRE'; name = 'Java 8 (Eclipse Temurin JRE)'; category = 'Runtimes'; recommended = $false; why = 'Only for old apps that need Java 8.' },
        [ordered]@{ id = 'Microsoft.VCRedist.2015+.x64'; name = 'Visual C++ Redistributable (x64)'; category = 'Runtimes'; recommended = $true; why = 'Needed by many desktop apps - better installed once than by each app.' },
        [ordered]@{ id = 'Microsoft.VCRedist.2015+.x86'; name = 'Visual C++ Redistributable (x86)'; category = 'Runtimes'; recommended = $false; why = 'The same for 32-bit apps.' },
        [ordered]@{ id = 'Microsoft.DotNet.DesktopRuntime.8'; name = '.NET 8 Desktop Runtime'; category = 'Runtimes'; recommended = $false; why = 'For apps built on .NET 8 that do not bring it themselves.' },
        [ordered]@{ id = 'Microsoft.DotNet.DesktopRuntime.9'; name = '.NET 9 Desktop Runtime'; category = 'Runtimes'; recommended = $false; why = 'For apps built on .NET 9 that do not bring it themselves.' },
        [ordered]@{ id = 'Microsoft.DotNet.DesktopRuntime.10'; name = '.NET 10 Desktop Runtime'; category = 'Runtimes'; recommended = $false; why = 'For apps built on .NET 10 that do not bring it themselves (Remote Desktop Manager).' },
        [ordered]@{ id = 'Microsoft.PowerShell'; name = 'PowerShell 7'; category = 'IT and developers'; recommended = $false; why = 'The current PowerShell, beside Windows PowerShell 5.1.' },
        [ordered]@{ id = 'Microsoft.PowerToys'; name = 'PowerToys'; category = 'IT and developers'; recommended = $false; why = 'Window layouts, quick launcher, file tools - for power users.' },
        [ordered]@{ id = 'Microsoft.VisualStudioCode'; name = 'Visual Studio Code'; category = 'IT and developers'; recommended = $false; why = 'A code editor - for IT and developers.' },
        [ordered]@{ id = 'Git.Git'; name = 'Git'; category = 'IT and developers'; recommended = $false; why = 'Version control - for IT and developers.' },
        [ordered]@{ id = 'Python.Python.3.13'; name = 'Python 3.13'; category = 'IT and developers'; recommended = $false; why = 'For scripts and tools written in Python.' },
        [ordered]@{ id = 'OpenJS.NodeJS.LTS'; name = 'Node.js (LTS)'; category = 'IT and developers'; recommended = $false; why = 'For developers and tools built on Node.js.' },
        [ordered]@{ id = 'Microsoft.AzureCLI'; name = 'Azure CLI'; category = 'IT and developers'; recommended = $false; why = 'Manages Azure from the command line.' },
        [ordered]@{ id = 'Microsoft.Azure.StorageExplorer'; name = 'Azure Storage Explorer'; category = 'IT and developers'; recommended = $false; why = 'Browses Azure storage accounts.' },
        [ordered]@{ id = 'Microsoft.SQLServerManagementStudio'; name = 'SQL Server Management Studio'; category = 'IT and developers'; recommended = $false; why = 'Manages SQL Server and Azure SQL.' },
        [ordered]@{ id = 'Postman.Postman'; name = 'Postman'; category = 'IT and developers'; recommended = $false; why = 'Tries and tests web APIs.' },
        [ordered]@{ id = 'WinMerge.WinMerge'; name = 'WinMerge'; category = 'IT and developers'; recommended = $false; why = 'Compares files and folders.' },
        [ordered]@{ id = 'PuTTY.PuTTY'; name = 'PuTTY'; category = 'IT and developers'; recommended = $false; why = 'SSH and serial connections to network devices.' },
        [ordered]@{ id = 'WinSCP.WinSCP'; name = 'WinSCP'; category = 'IT and developers'; recommended = $false; why = 'Copies files over SFTP and SCP.' },
        [ordered]@{ id = 'WiresharkFoundation.Wireshark'; name = 'Wireshark'; category = 'IT and developers'; recommended = $false; why = 'Captures and reads network traffic - for network admins.' }
    )
}

function Global:Get-ListedBaseName {
    <#
      Pure (2.38.0): the name Windows lists an app under, without the version and the (x64) after it - "7-Zip 24.09
      (x64)" is "7-Zip", "Python 3.12.4 (64-bit)" is "Python". A detection rule by that name finds the next version
      too (the version is checked apart). Only version-like parts go (with a dot): "Microsoft 365" stays.
    #>
    param([string]$Name)
    $n = ([string]$Name).Trim(); $before = $null
    # 2.80.87: a name comes from devices - one of thousands of blanks kept the patterns below busy for minutes.
    if ($n.Length -gt 300) { $n = $n.Substring(0, 300).Trim() }
    # A dated build too (2.73.1): "Arctic Wolf Agent 2026-04_96" is "Arctic Wolf Agent" - a year, then month and build.
    while ($n -ne $before) { $before = $n; $n = ($n -replace '\s+\([^()]*\)\s*$', '' -replace '\s+v?\d+(\.\d+)+[\w\-.]*\s*$', '' -replace '\s+(19|20)\d{2}[-_.]\d{1,2}([-_.]\d+)*\s*$', '').Trim() }
    if (-not $n) { return ([string]$Name).Trim() }
    return $n
}

function Global:Test-InstallerFileHeader {
    <#
      Pure (2.38.0): whether a file's first bytes are what its type says - an .exe starts with "MZ", an .msi is
      an OLE compound file (D0 CF 11 E0 A1 B1 1A E1). A download replacing an installer must be one: a .zip or
      an HTML error page under the installer's name would be packaged and sent to devices.
    #>
    param([byte[]]$Bytes, [string]$Extension)
    if (-not $Bytes -or $Bytes.Length -lt 8) { return $false }
    switch (([string]$Extension).ToLowerInvariant()) {
        '.exe' { return ($Bytes[0] -eq 0x4D -and $Bytes[1] -eq 0x5A) }
        '.msi' { $sig = [byte[]](0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1); for ($i = 0; $i -lt 8; $i++) { if ($Bytes[$i] -ne $sig[$i]) { return $false } }; return $true }
        default { return $false }
    }
}

function Global:Read-FileHead {
    # The first -Count bytes of a file (fewer when it is shorter).
    param([string]$Path, [int]$Count = 8)
    $fs = [System.IO.File]::OpenRead($Path)
    try { $b = New-Object byte[] $Count; $n = $fs.Read($b, 0, $Count); if ($n -lt $Count) { $b = $b[0..([Math]::Max(0, $n - 1))] }; return , $b }
    finally { $fs.Dispose() }
}

function Global:Get-CommandPackageFiles {
    <#
      Pure: the package's own files a command runs or reads ("setup.exe", "Files\app.msi", TRANSFORMS=x.mst,
      -File Install.ps1) - not Windows' own programs, not a path on the device (C:\..., %ProgramFiles%\...).
    #>
    param([string]$Command)
    $system = @('msiexec.exe', 'cmd.exe', 'powershell.exe', 'pwsh.exe', 'wscript.exe', 'cscript.exe', 'rundll32.exe', 'reg.exe', 'regsvr32.exe', 'conhost.exe', 'start.exe', 'sc.exe', 'net.exe', 'taskkill.exe', 'dism.exe')
    $out = New-Object System.Collections.Generic.List[string]
    foreach ($m in [regex]::Matches([string]$Command, '"([^"]+)"|(\S+)')) {
        $t = if ($m.Groups[1].Success) { $m.Groups[1].Value } else { $m.Groups[2].Value }
        # A path on the device (C:\..., %ProgramFiles%\..., \\server\...) isn't in the package.
        if ($t -match '^(?i)([a-z]:|%|\\\\|\$env:|\$)') { continue }
        # PROPERTY=value (TRANSFORMS=x.mst), /switch:value - the value.
        $t = ($t -replace '^/?[A-Za-z_][A-Za-z0-9_]*(=|:(?![\\/]))', '').Trim('"', "'", ';', ',')
        if ($t -notmatch '(?i)\.(msi|exe|ps1|cmd|bat|mst|msp|vbs)$') { continue }
        if ($t -match '^(?i)([a-z]:|%|\\\\|\$env:|\$)') { continue }
        $t = $t -replace '^\.[\\/]', '' -replace '/', '\'
        if ($system -contains ($t -split '\\')[-1].ToLowerInvariant()) { continue }
        if (-not $out.Contains($t)) { $out.Add($t) }
    }
    return $out.ToArray()
}

function Global:Get-PackageConsistencyWarnings {
    <#
      Pure (2.36.0): what doesn't fit together in an own package before it is sent - a command naming a file
      the package doesn't have, the chosen setup file gone, the detection rule looking for another product
      code, version or name than the installer's, the App version not the installer's. Warnings, not blockers:
      each can be on purpose. -Files: the folder's files (relative paths); -Installer: @{ file; version;
      productCode; name } (Get-WebInstallerInfo).
    #>
    param($Metadata, [string[]]$Files = @(), $Installer = $null, [string]$SetupFile = '')
    $w = New-Object System.Collections.Generic.List[string]
    if (-not $Metadata) { return @() }
    $have = @{}; foreach ($f in @($Files)) { if ($f) { $p = ([string]$f -replace '/', '\').ToLowerInvariant(); $have[$p] = $true; $have[($p -split '\\')[-1]] = $true } }
    $hasFiles = $have.Count -gt 0
    # Files whose names differ only in capitals (2.38.64): two files on the server (Linux), one on a PC - which one the
    # device gets is chance ("Uninstall.ps1" beside "uninstall.ps1").
    # 2.38.74: said plainly - what the folder holds, why it matters, which one the commands run, and where to delete.
    # The files the commands name (Get-CommandPackageFiles), compared case-sensitively - not any text in them (review:
    # "MyApp.msi" counted as running App.msi).
    $cmdFiles = @(@(Get-CommandPackageFiles ([string]$Metadata.installCommand)) + @(Get-CommandPackageFiles ([string]$Metadata.uninstallCommand)) | ForEach-Object { [string]$_ -replace '/', '\' })
    foreach ($grp in @(@($Files | Where-Object { $_ } | ForEach-Object { [string]$_ -replace '/', '\' }) | Group-Object { $_.ToLowerInvariant() } | Where-Object { $_.Count -gt 1 })) {
        $names = @($grp.Group | Sort-Object)
        $used = @($names | Where-Object { $n = $_; $leaf = ($n -split '\\')[-1]; @($cmdFiles | Where-Object { $_ -ceq $n -or ($_ -split '\\')[-1] -ceq $leaf }).Count -gt 0 })
        $keep = if ($used.Count -eq 1) { $used[0] } else { '' }
        $drop = @($names | Where-Object { $_ -cne $keep })
        $w.Add("Its packages folder has $($names.Count) files with the same name in different capitals: $($names -join ', '). Windows treats them as one file, so the package can hold only one of them - which one the device gets is chance. " +
            $(if ($keep) { "The commands run $keep - delete $($drop -join ', ') (editor > App > Files in its packages folder, the x beside it), then build the package again." }
              else { "Keep the one the commands should run and delete the other (editor > App > Files in its packages folder, the x beside it), then build the package again." }))
    }
    if ($hasFiles) {
        foreach ($k in 'installCommand', 'uninstallCommand') {
            foreach ($f in @(Get-CommandPackageFiles ([string]$Metadata.$k))) {
                $key = $f.ToLowerInvariant()
                if (-not ($have.ContainsKey($key) -or $have.ContainsKey(($key -split '\\')[-1]))) {
                    $w.Add("The $(if ($k -eq 'installCommand') { 'install' } else { 'uninstall' }) command runs $f, but the package has no such file.")
                }
            }
        }
        if ($SetupFile -and -not $have.ContainsKey(($SetupFile -replace '/', '\').ToLowerInvariant())) { $w.Add("The setup file chosen for it ($SetupFile) isn't in its folder any more.") }
    }
    $rule = $Metadata.detectionRule
    $iv = if ($Installer) { [string]$Installer.version } else { '' }
    $ipc = if ($Installer) { [string]$Installer.productCode } else { '' }
    $iname = if ($Installer) { [string]$Installer.name } else { '' }
    if ($rule -and $rule.Type) {
        $detVer = ''; $op = ''
        switch ([string]$rule.Type) {
            'Msi' {
                if ($ipc -and $rule.Msi_ProductCode -and ([string]$rule.Msi_ProductCode).Trim('{}').ToLowerInvariant() -ne $ipc.Trim('{}').ToLowerInvariant()) {
                    $w.Add("The detection rule looks for product code $($rule.Msi_ProductCode), the installer's is $ipc - it would never be found installed.")
                }
                $detVer = [string]$rule.Msi_Version; $op = [string]$rule.Msi_VersionOperator
            }
            'File' { if ([string]$rule.File_DetectionType -eq 'version') { $detVer = [string]$rule.File_DetectionValue; $op = [string]$rule.File_Operator } }
            'Registry' { if ([string]$rule.Reg_DetectionType -eq 'version') { $detVer = [string]$rule.Reg_DetectionValue; $op = [string]$rule.Reg_Operator } }
            'Script' {
                $sc = [string]$rule.Script_Content
                $m = [regex]::Match($sc, "(?m)\`$want = '((?:[^']|'')*)'")
                if ($m.Success) { $detVer = $m.Groups[1].Value -replace "''", "'"; $op = 'greaterThanOrEqual' }
                # A rule this app wrote (by the name Windows lists): the installer's own name should match it.
                $pm = [regex]::Match($sc, "(?m)^\`$pattern = '((?:[^']|'')*)'")
                if ($pm.Success -and $iname) {
                    $ok = $false; try { $ok = $iname -match ($pm.Groups[1].Value -replace "''", "'") } catch { $ok = $true }
                    if (-not $ok) {
                        $shown = $pm.Groups[1].Value.Replace("''", "'") -replace '^\^', '' -replace '\(\\s\+.*$', ''
                        try { $shown = [regex]::Unescape($shown) } catch { }
                        $w.Add("The detection rule looks for an app listed as '$shown', the installer calls itself '$iname' - a test install shows the name Windows lists (Settings > Apps).")
                    }
                }
            }
        }
        # Looking for a newer version than the installer installs: never found, installed again and again.
        if ($detVer -and $iv -and $op -in 'greaterThanOrEqual', 'equal', 'greaterThan' -and (Compare-AppVersionText $iv $detVer) -eq 1) {
            $w.Add("The detection rule looks for version $detVer, the installer is $iv - it would never be found installed.")
        }
    }
    $av = [string]$Metadata.appVersion
    if ($av -and $iv -and (Compare-AppVersionText $av $iv) -ne 0) { $w.Add("The App version is $av, the installer is $iv - Intune and the Company Portal would show the wrong one.") }
    return $w.ToArray()
}

function Global:Format-DetectionRuleText {
    <#
      Pure: a catalog detection rule as one line, as the editor says it - for the history and the comparisons
      (they showed its JSON). "MSI product code {...}, version 26.06 or newer", "File C:\...\7zFM.exe exists", ...
    #>
    param($Rule)
    if (-not $Rule -or -not $Rule.Type) { return '' }
    $op = { param($o) switch ([string]$o) { 'greaterThanOrEqual' { 'or newer' } 'greaterThan' { 'newer than' } 'equal' { 'exactly' } 'lessThan' { 'older than' } 'lessThanOrEqual' { 'or older' } 'notEqual' { 'not' } default { [string]$o } } }
    $ver = { param($o, $v) if (-not $v) { '' } elseif ([string]$o -in 'greaterThanOrEqual', 'lessThanOrEqual') { "$v $(& $op $o)" } else { "$(& $op $o) $v" } }
    $where = { param($a, $b) (@([string]$a, [string]$b) | Where-Object { $_ }) -join '\' }
    switch ([string]$Rule.Type) {
        'Msi' { $v = & $ver $Rule.Msi_VersionOperator $Rule.Msi_Version; return "MSI product code $($Rule.Msi_ProductCode)$(if ($v) { ", version $v" })" }
        'File' {
            $what = & $where $Rule.File_Path $Rule.File_Name
            $how = switch ([string]$Rule.File_DetectionType) { 'version' { "version $(& $ver $Rule.File_Operator $Rule.File_DetectionValue)" } 'exists' { 'exists' } 'doesNotExist' { "doesn't exist" } '' { 'exists' } default { "$($Rule.File_DetectionType) $(& $ver $Rule.File_Operator $Rule.File_DetectionValue)".Trim() } }
            return "File $what, $how$(if ($Rule.File_Check32Bit) { ' (32-bit)' })"
        }
        'Registry' {
            $what = (@([string]$Rule.Reg_KeyPath, [string]$Rule.Reg_ValueName) | Where-Object { $_ }) -join ' : '
            $how = switch ([string]$Rule.Reg_DetectionType) { 'exists' { 'exists' } 'doesNotExist' { "doesn't exist" } '' { 'exists' } default { "$($Rule.Reg_DetectionType) $(& $ver $Rule.Reg_Operator $Rule.Reg_DetectionValue)".Trim() } }
            return "Registry $what, $how$(if ($Rule.Reg_Check32Bit) { ' (32-bit)' })"
        }
        'Script' { $lines = @(([string]$Rule.Script_Content) -split "`r?`n" | Where-Object { $_.Trim() }).Count; return "Script ($lines line$(if ($lines -ne 1) { 's' }))" }
        default { return [string]$Rule.Type }
    }
}

function Global:Format-AppHistoryValue {
    # Pure: a history value (compact JSON) as short text - a list as "a, b", text as itself, '' for not set.
    param([string]$Json, [int]$Max = 300)
    $t = ([string]$Json).Trim()
    $text = if ($t -in 'null', '""', '[]', '') { '' }  # '' - Windows PowerShell's JSON for $null
        elseif ($t.StartsWith('"')) { [regex]::Unescape($t.Substring(1, $t.Length - 2)) }
        elseif ($t.StartsWith('{') -and $t -match '"Type"\s*:') { $d = try { ConvertFrom-Json -InputObject $t } catch { $null }; $(if ($d) { Format-DetectionRuleText $d } else { $t }) }
        elseif ($t.StartsWith('[')) {
            $items = @(try { $parsed = ConvertFrom-Json -InputObject $t; $parsed | ForEach-Object { $_ } } catch { })
            if ($items.Count -and -not @($items | Where-Object { $_ -isnot [string] }).Count) { $items -join ', ' } else { $t }
        }
        else { $t }
    if ($text.Length -gt $Max) { $text = $text.Substring(0, $Max) + '...' }
    return $text
}

function Global:Get-RetireGroups {
    # Pure: the groups an app being retired gets an Uninstall for - every group it was given, minus its exclusions.
    param($App)
    $excluded = @(@($App.excludeFor) | ForEach-Object { ([string]$_).Trim() } | Where-Object { $_ })
    return @(@(@($App.requiredFor) + @($App.availableFor) + @($App.uninstallFor)) | ForEach-Object { ([string]$_).Trim() } | Where-Object { $_ -and $excluded -notcontains $_ } | Select-Object -Unique)
}

function Global:Get-RetireProgress {
    <#
      Pure: how far an app's retirement is, from its install status rows
      (State as the report shows it) - @{ total; still; removed; failed; other; done; text }.
      done: every device that reported it says it is gone - one pending or unknown may still have it (2.80.86).
    #>
    param($Rows)
    $still = 0; $removed = 0; $failed = 0; $other = 0
    foreach ($r in @($Rows)) {
        if (-not $r) { continue }
        $s = ([string]$r.State).Trim()
        if ($s -match '^installed$') { $still++ }
        # Failed first: "Uninstall failed" is still there.
        elseif ($s -match 'fail|error') { $failed++ }
        # On its way isn't gone (2.80.86): "Uninstall pending" counted as removed.
        elseif ($s -match 'pending|progress|waiting') { $other++ }
        elseif ($s -match 'uninstall|not installed|not applicable') { $removed++ }
        else { $other++ }
    }
    $total = $still + $removed + $failed + $other
    $text = if (-not $total) { 'No device reports this app - nothing left to uninstall.' }
        elseif (-not $still -and -not $failed -and -not $other) { "Gone from all $total device(s) that reported it." }
        else { "$still of $total device(s) still have it$(if ($failed) { "; the uninstall failed on $failed" })$(if ($other) { "; $other pending or unknown" })." }
    return [ordered]@{ total = $total; still = $still; removed = $removed; failed = $failed; other = $other; done = [bool](-not $still -and -not $failed -and -not $other); text = $text }
}

function Global:Get-UninstallGroupProgress {
    <#
      Pure (2.80.60): how far an app's uninstall on its Uninstall groups' members is, from its install status rows
      (DeviceName, UserName, State as the report shows them) and the groups' members (@{ Kind = device|user; Name; Upn }).
      Only the members count - the app's Required devices have it installed on purpose. A member with no row yet is
      pending; a user counts every device the report lists for that user. @{ total; removed; failed; still; pending; done }.
    #>
    param($Rows, $Members)
    # A device listed twice - without a user and with one (sweep 2.80.66) - is one device: merged as everywhere else, or
    # the last row decided (an older state) and a device that is a member and its user's device counted twice.
    $Rows = @(Merge-InstallStatusDeviceRows @(@($Rows) | Where-Object { $_ }))
    $byDevice = @{}; $byUser = @{}
    foreach ($r in @($Rows)) {
        if (-not $r) { continue }
        $d = ([string]$r.DeviceName).ToLowerInvariant(); $u = ([string]$r.UserName).ToLowerInvariant()
        if ($d) { $byDevice[$d] = $r }
        if ($u) { if (-not $byUser.ContainsKey($u)) { $byUser[$u] = New-Object System.Collections.Generic.List[object] }; $byUser[$u].Add($r) }
    }
    $removed = 0; $failed = 0; $still = 0; $pending = 0
    $one = { param($row) $s = ([string]$row.State).Trim()
        if ($s -match 'fail|error') { 'failed' } elseif ($s -match '^installed$') { 'still' } elseif ($s -match 'pending|progress|waiting') { 'pending' } elseif ($s -match 'uninstall|not installed|not applicable') { 'removed' } else { 'pending' } }
    $seen = @{}
    foreach ($m in @($Members)) {
        if (-not $m) { continue }
        $hits = @()
        if ([string]$m.Kind -eq 'user') { foreach ($k in @(([string]$m.Upn).ToLowerInvariant(), ([string]$m.Name).ToLowerInvariant())) { if ($k -and $byUser.ContainsKey($k)) { $hits = $byUser[$k].ToArray(); break } } }
        else { $k = ([string]$m.Name).ToLowerInvariant(); if ($k -and $byDevice.ContainsKey($k)) { $hits = @($byDevice[$k]) } }
        if (-not $hits.Count) { $key = 'm:' + ([string]$m.Name).ToLowerInvariant(); if (-not $seen.ContainsKey($key)) { $seen[$key] = $true; $pending++ }; continue }
        foreach ($row in $hits) {
            $key = 'r:' + ([string]$row.DeviceName).ToLowerInvariant() + '|' + ([string]$row.UserName).ToLowerInvariant()
            if ($seen.ContainsKey($key)) { continue }; $seen[$key] = $true
            switch (& $one $row) { 'failed' { $failed++ } 'still' { $still++ } 'removed' { $removed++ } default { $pending++ } }
        }
    }
    $total = $removed + $failed + $still + $pending
    # empty (2.80.68): nobody in its groups - nothing to do, not running.
    return [ordered]@{ total = $total; removed = $removed; failed = $failed; still = $still; pending = $pending; done = [bool]($total -and $removed -eq $total); empty = [bool](-not $total) }
}

function Global:Get-InstallCountsFromRows {
    <#
      Pure (2.80.61): an app's install counts from its install status report's device rows (State as the report shows
      it) - what Intune's installSummary gives, when that one is refused (Bad Request for some apps): @{ installed;
      failed; pending; notInstalled }.
    #>
    param($Rows)
    $c = [ordered]@{ installed = 0; failed = 0; pending = 0; notInstalled = 0 }
    foreach ($r in @($Rows)) {
        if (-not $r) { continue }
        $s = ([string]$r.State).Trim()
        if ($s -match 'fail|error') { $c.failed++ } elseif ($s -match '^installed$') { $c.installed++ }
        elseif ($s -match 'pending|progress|download|waiting|unknown') { $c.pending++ } else { $c.notInstalled++ }
    }
    return $c
}

function Global:ConvertFrom-WingetInstallerUrl {
    <#
      Pure: the installer link in "winget show" output ('' when there's none).
      winget's labels follow Windows' language ("Installer Url", "Installer-URL",
      ...): a link on a line whose label has "Installer" in it, else one that
      ends like an installer file.
    #>
    param([string]$Text)
    $links = @(foreach ($line in @(([string]$Text) -split "`r?`n")) { if ($line -match '^\s*([^:]*):\s*(https?://\S+)\s*$') { [pscustomobject]@{ Label = $Matches[1]; Url = $Matches[2] } } })
    $byLabel = @($links | Where-Object { $_.Label -match 'install' }) | Select-Object -First 1
    if ($byLabel) { return $byLabel.Url }
    $byFile = @($links | Where-Object { $_.Url -match '\.(exe|msi|msix|msixbundle|appx|appxbundle|zip)(\?|$)' }) | Select-Object -First 1
    if ($byFile) { return $byFile.Url }
    return ''
}

function Global:ConvertFrom-WingetInstallerSha256 {
    # Pure (2.36.0): the installer's SHA256 in "winget show" output ('' when there's none) - on a line whose label has SHA256 in it.
    param([string]$Text)
    foreach ($line in @(([string]$Text) -split "`r?`n")) {
        $m = [regex]::Match($line, '^\s*[^:]*SHA-?256[^:]*:\s*([0-9A-Fa-f]{64})\s*$')
        if ($m.Success) { return $m.Groups[1].Value.ToUpperInvariant() }
    }
    return ''
}

function Global:Get-DownloadCheckVerdict {
    <#
      Pure: whether a pinned version can still be installed by winget on a
      device - @{ status = ok | gone | notinwinget | unknown; text }.
      -InWinget: winget still knows the version; -StatusCode: what its
      installer link answered (0 when it couldn't be asked).
    #>
    param([bool]$InWinget, [int]$StatusCode, [string]$Version, [switch]$NoLink)
    if ($NoLink) { return @{ status = 'unknown'; text = "winget's answer about $Version couldn't be read (no installer link in it)." } }
    if (-not $InWinget) { return @{ status = 'notinwinget'; text = "winget no longer has $Version - devices that don't have it yet can't install it. Release a newer version." } }
    if ($StatusCode -in 200, 206) { return @{ status = 'ok'; text = "$Version can still be downloaded." } }
    if ($StatusCode -in 404, 410) { return @{ status = 'gone'; text = "The vendor removed the $Version download (HTTP $StatusCode) - devices that don't have it yet fail to install it. Release a newer version (fast track for a quick one); if this keeps happening, the vendor only keeps its latest version online." } }
    if ($StatusCode -le 0) { return @{ status = 'unknown'; text = "Couldn't ask for the $Version download (no answer)." } }
    return @{ status = 'unknown'; text = "The $Version download answered HTTP $StatusCode - it may need a browser or be blocked here; devices may still get it." }
}

function Global:Get-DefaultReturnCodes {
    # Pure (2.38.42): Intune's five default return codes - what a send uses when the catalog has none (CreateApp).
    return @(@{ c = 0; t = 'success' }, @{ c = 1707; t = 'success' }, @{ c = 3010; t = 'softReboot' }, @{ c = 1641; t = 'hardReboot' }, @{ c = 1618; t = 'retry' }) | ForEach-Object { [pscustomobject]@{ returnCode = $_.c; type = $_.t } }
}

function Global:Set-AppRecordInvariants {
    <#
      Pure (2.52.0): what must hold for every app record whatever changed it - applied where every catalog write goes
      through (Save-WebAppJson), not by each path that changes a record (batch edit, CSV import, undo and restore
      wrote winget commands that exit 9009 without the Retry code, and an install right after Autopilot failed).
        - An install command that can exit 9009 (winget not ready) has 9009 = retry in its return codes.
      Changes the record in place; returns $true when it changed something.
    #>
    param($App)
    if (-not $App -or -not $App.metadata) { return $false }
    $m = $App.metadata
    if ([string]$m.installCommand -like '*exit 9009*' -and -not @(@($m.returnCodes) | Where-Object { $_ -and [int]$_.returnCode -eq 9009 -and [string]$_.type -eq 'retry' }).Count) {
        $codes = @(Add-WingetRetryReturnCode $m.returnCodes)
        if ($m -is [System.Collections.IDictionary]) { $m['returnCodes'] = $codes }
        elseif ($m.PSObject.Properties['returnCodes']) { $m.returnCodes = $codes }
        else { $m | Add-Member -NotePropertyName returnCodes -NotePropertyValue $codes }
        return $true
    }
    return $false
}

function Global:Add-WingetRetryReturnCode {
    <#
      Pure: return codes with 9009 = retry added - what a winget install
      command exits with when winget isn't on the device yet (a new device
      still setting up, Autopilot), so Intune tries again later instead of
      reporting a failure. An empty list stands for Intune's defaults, which
      are kept.
    #>
    param($ReturnCodes)
    $list = @(@($ReturnCodes) | Where-Object { $_ } | ForEach-Object { [pscustomobject]@{ returnCode = [int]$_.returnCode; type = [string]$_.type } })
    if (-not $list.Count) {
        $list = @(Get-DefaultReturnCodes)
    }
    # winget's own exit codes (2.38.34) - it turns the installer's into these, so 1618 and 3010 above never reach Intune:
    #   0x8A150102 another installation is in progress -> retry; 0x8A150109 a restart finishes it -> soft reboot;
    #   0x8A15002B no applicable update and 0x8A150061 already installed -> success (detection decides after).
    foreach ($w in @(@{ c = 9009; t = 'retry' }, @{ c = -1978334974; t = 'retry' }, @{ c = -1978334967; t = 'softReboot' }, @{ c = -1978335189; t = 'success' }, @{ c = -1978335135; t = 'success' })) {
        if (-not @($list | Where-Object { $_.returnCode -eq $w.c }).Count) { $list = @($list) + [pscustomobject]@{ returnCode = $w.c; type = $w.t } }
    }
    # Never empty, so unrolled is fine - callers wrap it in @().
    return $list
}

function Global:Get-ScriptVersionMismatch {
    <#
      Pure (2.54.5): an install script and a detection script with different $SettingsVersion = '<n>' lines - the
      install writes one version, the detection looks for the other, and Intune reports 0x87D1041C on every device
      (Windows desktop defaults: the detection raised to '2', Install.ps1 still '1'). '' when they agree or either has
      no such line; else what to fix.
    #>
    param([string]$Install, [string]$Detect)
    $re = "(?m)^\s*\`$SettingsVersion\s*=\s*'([^']*)'"
    $i = [regex]::Match([string]$Install, $re); $d = [regex]::Match([string]$Detect, $re)
    if (-not $i.Success -or -not $d.Success -or $i.Groups[1].Value -ceq $d.Groups[1].Value) { return '' }
    return "Install.ps1 sets `$SettingsVersion '$($i.Groups[1].Value)', the detection script looks for '$($d.Groups[1].Value)' - every device would report it as not detected (0x87D1041C). Set both to the same version (the editor: Files > Install.ps1, and Detection), then send."
}

function Global:Get-StarterScriptsTarget {
    <#
      Pure (2.54.5): the starter scripts Update scripts writes, against the ones the app has now. A starter script's
      $SettingsVersion = '<n>' line is raised by hand to apply it again on devices - that alone isn't "newer scripts",
      and updating never lowers it (it reset a raised '2' to '1': the devices would not run it again).
      -Now and -Shipped: @{ Install; Uninstall; Detect }. Returns @{ Install; Uninstall; Detect; Version; Current }:
      Current - the same apart from the version, and the shipped version not higher. The version written: the higher
      of the two - and one more when the scripts changed but the version wouldn't (devices that ran it would skip it).
    #>
    param($Now, $Shipped)
    $re = "(?m)^(\s*\`$SettingsVersion\s*=\s*)'([^']*)'"
    $verOf = { param($t) $m = [regex]::Match([string]$t, $re); if ($m.Success) { $m.Groups[2].Value } else { '' } }
    # 2.80.47: the rollout round ($RolloutRound = <n>, raised by "Apply again on all PCs...") is kept - the higher of the
    # two, never raised here - and isn't a difference of the scripts.
    $reRound = "(?m)^(\s*\`$RolloutRound\s*=\s*)(\d+)"
    $strip = { param($t) ([regex]::Replace([regex]::Replace(([string]$t -replace "`r`n", "`n").TrimStart([char]0xFEFF).TrimEnd(), $re, '$1<v>'), $reRound, '$1<r>')) }
    $num = { param($v) $n = 0; if ([int]::TryParse([string]$v, [ref]$n)) { $n } else { -1 } }
    $keys = 'Install', 'Uninstall', 'Detect'
    $nowVer = @($keys | ForEach-Object { & $verOf $Now.$_ } | Where-Object { $_ } | Sort-Object { & $num $_ } -Descending)[0]
    $shipVer = @($keys | ForEach-Object { & $verOf $Shipped.$_ } | Where-Object { $_ })[0]
    $sameText = -not @($keys | Where-Object { (& $strip $Now.$_) -cne (& $strip $Shipped.$_) }).Count
    $out = [ordered]@{ Install = [string]$Shipped.Install; Uninstall = [string]$Shipped.Uninstall; Detect = [string]$Shipped.Detect; Version = [string]$shipVer; Current = $false }
    $roundOf = { param($t) $m = [regex]::Match([string]$t, $reRound); if ($m.Success) { [int]$m.Groups[2].Value } else { 0 } }
    $round = @(@($keys | ForEach-Object { & $roundOf $Now.$_ }) + @($keys | ForEach-Object { & $roundOf $Shipped.$_ }) | Sort-Object -Descending)[0]
    if ($round -gt 0) { foreach ($k in $keys) { $out[$k] = [regex]::Replace([string]$out[$k], $reRound, ('${1}' + "$round")) } }
    if (-not $shipVer) { $out.Current = $sameText; return $out }
    $n = & $num $nowVer; $s = & $num $shipVer
    # Not a whole number on either side (2.55.0): left as it is - the current one, else the shipped one - never bumped.
    if ($n -lt 0 -or $s -lt 0) {
        $keepVer = if ($nowVer) { [string]$nowVer } else { [string]$shipVer }
        $out.Current = $sameText; $out.Version = $keepVer
        foreach ($k in $keys) { $out[$k] = [regex]::Replace([string]$out[$k], $re, ('${1}' + "'$keepVer'")) }
        return $out
    }
    $out.Current = $sameText -and -not ($s -gt $n)
    $v = if ($n -gt $s) { $n } else { $s }
    if (-not $sameText -and $n -ge 0 -and $v -eq $n) { $v = $n + 1 }
    $out.Version = [string]$v
    foreach ($k in $keys) { $out[$k] = [regex]::Replace([string]$out[$k], $re, ('${1}' + "'$v'")) }
    return $out
}

function Global:Get-RolloutRound {
    # Pure (2.80.47): a set-up script's rollout round ($RolloutRound = <n>), or 0 when it has none (scripts before rounds).
    param([string]$Text)
    $m = [regex]::Match($Text, "(?m)^\s*\`$RolloutRound\s*=\s*(\d+)")
    if ($m.Success) { return [int]$m.Groups[1].Value } else { return 0 }
}
function Global:Set-RolloutRound {
    # Pure (2.80.47): the script with its rollout round set to -Round (every $RolloutRound = <n> line; the text as it is
    # when it has none).
    param([string]$Text, [int]$Round)
    return [regex]::Replace($Text, "(?m)^(\s*\`$RolloutRound\s*=\s*)\d+", ('${1}' + $Round))
}

function Global:Set-MarkerScriptVersion {
    <#
      Pure: a script app's or PSADT app's script with its version set to
      -Version - the version marker this app writes
      (Set-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\IntuneAppCatalog\Apps\...' -Name Version -Value '<v>')
      and, in a PSADT script, AppVersion = '<v>'. So the script writes the
      version its detection rule checks for. @{ Text; Changed }.
    #>
    param([string]$Text, [string]$Version)
    $lit = (ConvertTo-PsLiteral $Version).Replace('$', '$$')
    $t = [regex]::Replace([string]$Text, "(?m)(Set-ItemProperty\s+-LiteralPath\s+'HKLM:\\SOFTWARE\\IntuneAppCatalog\\Apps\\(?:[^']|'')*'\s+-Name\s+Version\s+-Value\s+)'(?:[^']|'')*'", ('${1}' + $lit))
    $t = [regex]::Replace($t, "(?m)^(\s*AppVersion\s*=\s*)'(?:[^']|'')*'", ('${1}' + $lit))
    return @{ Text = $t; Changed = ($t -cne [string]$Text) }
}

function Global:Test-ReleasePinned {
    <#
      Pure: why a release's settings don't install and detect -Version ('' when
      they do). A Winget app: its install command pins the version and the
      detection checks it; an own package: its detection rule checks it. Hand-
      edited commands aren't re-pinned (Set-ManagedAppPin) - a release would
      then install the old version and still count as installed.
    #>
    param($Metadata, [string]$Version, [bool]$Winget)
    if (-not $Metadata) { return 'It has no settings to release with.' }
    if ($Winget) {
        if ([string]$Metadata.installCommand -notlike "*--version '$Version'*") { return "Its install command doesn't install $Version (it was edited by hand) - make it the generated one again (editor: clear the install and uninstall commands, or switch managed updates off and on), then release." }
        $d = [string]$(if ($Metadata.detectionRule) { $Metadata.detectionRule.Script_Content })
        if ($d -notlike "*'$Version'*") { return "Its detection doesn't check for $Version - it was edited by hand." }
        return ''
    }
    $r = $Metadata.detectionRule
    $v = switch ([string]$(if ($r) { $r.Type })) { 'Msi' { [string]$r.Msi_Version } 'File' { [string]$r.File_DetectionValue } 'Registry' { [string]$r.Reg_DetectionValue } 'Script' { if ([string]$r.Script_Content -match "(?m)^\`$pattern = '(?:[^']|'')*'; \`$want = '((?:[^']|'')*)'") { $Matches[1].Replace("''", "'") } else { '' } } default { '' } }
    if ($v -ne $Version) { return "Its detection rule doesn't check for $Version - it would count the old version as installed." }
    return ''
}

function Global:Test-ManagedAppEdit {
    <#
      Pure: why an edit to an app with managed updates that is in Intune can't
      be saved ('' when it can). Its version only changes through a release
      (pilot first) - a version typed in would reach everyone on the next send,
      and an own package's detection would check a version its package
      doesn't have. Managed updates can't be switched off while a version is
      in pilot (it would drop off the Updates page, still assigned).
    #>
    param($Existing, $Record)
    if (-not $Existing -or -not $Existing.managedUpdates -or -not $Existing.appId) { return '' }
    $was = [string]$(if ($Existing.metadata) { $Existing.metadata.appVersion }); $now = [string]$(if ($Record.metadata) { $Record.metadata.appVersion })
    if ($was -and $now -ne $was -and $Record.managedUpdates) { return "$($Existing.appName) has managed updates and is in Intune: a new version goes to the pilot groups first - use Release new version (More), not the App version field." }
    if (-not $Record.managedUpdates -and @(@($Existing.releases) | Where-Object { $_ -and $_.state -eq 'pilot' }).Count) { return "A version of $($Existing.appName) is in pilot - promote or withdraw it before switching managed updates off." }
    return ''
}

function Global:Set-AppWingetIdCommands {
    <#
      Pure apart from changing -App: an app whose Winget ID changed from -OldId
      gets its generated install and uninstall commands for the new ID (any
      form: winget, managed with its pinned version, the old WAU form), and its detection
      script's ID too. Commands edited by hand are left alone. Returns whether
      anything changed.
    #>
    param($App, [string]$OldId)
    $m = $App.metadata
    $new = [string]$App.wingetId
    if (-not $m -or -not $OldId -or -not $new -or $OldId -eq $new) { return $false }
    $changed = $false
    $method = Get-AppWingetInstallMethod -WingetId $OldId -InstallCommand ([string]$m.installCommand) -UninstallCommand ([string]$m.uninstallCommand)
    if ($method) {
        $pinned = ''
        if ($method -eq 'Managed' -and [string]$m.installCommand -match " --version '((?:[^']|'')+)'") { $pinned = $Matches[1] -replace "''", "'" }
        # Never written again (2.19): an app on the old WAU form gets the winget command for its new ID.
        if ($method -eq 'WAU') { $method = 'Winget' }
        $c = Get-WingetCommandLines -WingetId $new -Method $method -InstallContext ([string]$m.installContext) -Version $pinned -Options (Get-WingetCommandOptions ([string]$m.installCommand))
        $m.installCommand = $c.Install; $m.uninstallCommand = $c.Uninstall; $changed = $true
    }
    $rule = $m.detectionRule
    if ($rule -and [string]$rule.Type -eq 'Script') {
        $q = "'" + (ConvertTo-PsSingleQuotedContent $OldId) + "'"
        $s = [string]$rule.Script_Content
        if ($s.Contains($q)) { $r = $rule.PSObject.Copy(); $r.Script_Content = $s.Replace($q, "'" + (ConvertTo-PsSingleQuotedContent $new) + "'"); $m.detectionRule = $r; $changed = $true }
    }
    return $changed
}

function Global:Get-StoreIdFromSync {
    # Pure (2.38.30): the Store product ID Intune has for a "Microsoft Store app (new)" (winGetApp) - '' for anything else.
    param($Result)
    if (-not $Result) { return '' }
    $id = ([string]$Result.PackageIdentifier).Trim().ToUpperInvariant()
    if ((([string]$Result.OdataType) -replace '^#?microsoft\.graph\.', '') -eq 'winGetApp' -and (Test-StoreProductId $id)) { return $id }
    return ''
}

function Global:Get-MetadataWithoutOwnReleases {
    <#
      Pure (2.38.34): a copy of $Metadata without what an app's own release
      steps put there - the update path to its earlier releases (supersedes
      whose appId is one of $App.releases) and dependencies on
      "<catalog app> <version> (superseded|pilot|rolled back)", named back as the catalog
      app. Used on both sides of a compare (Checks) and before Pull stores
      Intune's values, so neither shows nor stores a promotion as a difference.
      -LocalMetadata with -NoRelations: Intune's relationships couldn't be read,
      so the catalog's own dependencies and supersedence are kept instead.
    #>
    param($Metadata, $App, [string[]]$CatalogNames = @(), $LocalMetadata = $null, [switch]$NoRelations)
    if ($null -eq $Metadata) { return $null }
    $m = $Metadata.PSObject.Copy()
    $set = { param($n, $v) if ($m.PSObject.Properties[$n]) { $m.$n = $v } else { $m | Add-Member -NotePropertyName $n -NotePropertyValue $v -Force } }
    if ($NoRelations) {
        # Passed as they are - a $( ) would turn an empty supersedence list ("none") into $null ("keep Intune's").
        if ($LocalMetadata) { & $set 'dependencies' $LocalMetadata.dependencies; & $set 'supersedes' $LocalMetadata.supersedes }
        else { & $set 'dependencies' @(); & $set 'supersedes' $null }
        return $m
    }
    $own = @{}; foreach ($r in @($App.releases)) { if ($r -and $r.appId) { $own[([string]$r.appId).ToLowerInvariant()] = $true } }
    if ($null -ne $m.supersedes -and $own.Count) {
        $kept = @(@($m.supersedes) | Where-Object { $_ -and -not $own.ContainsKey(([string]$_.appId).ToLowerInvariant()) })
        & $set 'supersedes' $kept
    }
    if (@($m.dependencies).Count) {
        $names = @{}; foreach ($c in @($CatalogNames)) { if ($c) { $names[([string]$c).ToLowerInvariant()] = [string]$c } }
        $deps = @(@($m.dependencies) | ForEach-Object {
                $d = [string]$_
                if ($d -match '^(.+?) \S+ \((superseded|pilot|rolled back)\)$' -and $names.ContainsKey($Matches[1].ToLowerInvariant())) { $names[$Matches[1].ToLowerInvariant()] } else { $d }
            } | Select-Object -Unique)
        & $set 'dependencies' $deps
    }
    return $m
}

function Global:Test-KnownSelfUpdatingApp {
    <#
      Pure (2.38.40): a Winget ID whose app keeps itself up to date on the device (its own updater, often weekly) - a
      browser, a meeting client. Pinning such an app's version gains little: winget drops old versions fast ("can no
      longer be downloaded"), and the app is past the pin on its own by then. Winget's latest is the better fit.
    #>
    param([string]$WingetId)
    $id = ([string]$WingetId).Trim()
    if (-not $id) { return $false }
    return $id -match '^(?i)(Google\.Chrome(\.EXE)?|Mozilla\.Firefox(\.[A-Za-z\-]+)?|Mozilla\.Firefox\.ESR(\.[A-Za-z\-]+)?|Microsoft\.Edge|Brave\.Brave|Opera\.Opera|Vivaldi\.Vivaldi|Zoom\.Zoom|Microsoft\.Teams|Cisco\.Webex|Cisco\.WebexTeams|Spotify\.Spotify|SlackTechnologies\.Slack|Discord\.Discord|Dropbox\.Dropbox|Google\.GoogleDrive)$'
}

function Global:Test-AppUpdatesItself {
    # Pure (2.38.40): the app updates itself - set in its editor (selfUpdating), else known by its Winget ID.
    param($App)
    if (-not $App -or -not $App.wingetId -or (Test-StoreProductId ([string]$App.wingetId))) { return $false }
    if ($App.PSObject.Properties['selfUpdating'] -and $null -ne $App.selfUpdating) { return [bool]$App.selfUpdating }
    return (Test-KnownSelfUpdatingApp ([string]$App.wingetId))
}

function Global:Format-Count {
    # Pure (2.38.41): "1 app", "3 apps" - instead of "3 app(s)". -Word is the singular; the plural adds an s.
    param($N, [string]$Word)
    $n = $N; if ($null -eq $n) { $n = 0 }
    return "$n $Word$(if ([double]$n -ne 1) { 's' })"
}

function Global:Get-NonPackageAppHint {
    <#
      Pure: why an app without a Winget ID needs no package of its own ('' when
      it does need one) - an Intune app type other than Win32 (Store, Microsoft
      365 Apps, ...), or, before it's in Intune, one of Microsoft's apps that
      Intune itself provides: Company Portal (the Store app) and Microsoft 365 Apps.
    #>
    param($App)
    if (([string]$App.wingetId).Trim()) { return '' }
    # Microsoft 365 Apps with its settings in the catalog (2.38.21): sent from here, as Intune's own Office app.
    if ($App.office) { return '' }
    $t = [string]$App.intuneAppType
    # Company Portal as a Store app in Intune but without its Store ID here (2.38.22): the ID is what it needs - said first.
    if ($t -and -not (Test-PackagedIntuneAppType $t) -and (Test-CompanyPortalName ([string]$App.appName).Trim())) { return "Company Portal is a Microsoft Store app: put 9WZDNCRFJ3PZ in its Store product ID and it's sent as one - nothing to package." }
    if (-not (Test-PackagedIntuneAppType $t)) { return "$($App.appName) is Intune's own app type ($t) - there's nothing to package." }
    # By name only for an app that has nothing of its own: an install command, a detection rule or a package path
    # means someone packaged it as Win32 (an Office Deployment Tool package, say) - that one is built and sent as usual.
    $m = $App.metadata
    if (($t -and (Test-PackagedIntuneAppType $t)) -or [string]$App.packagePath -or ($m -and ([string]$m.installCommand).Trim() -and $m.detectionRule)) { return '' }
    $n = ([string]$App.appName).Trim()
    if (Test-CompanyPortalName $n) { return "Company Portal is a Microsoft Store app: put 9WZDNCRFJ3PZ in its Store product ID and it's sent as one - nothing to package." }
    if ($n -match '^(Microsoft\s+)?(365|Office)\b|^Microsoft 365 Apps') { return "$n is Intune's own Microsoft 365 Apps - set it to install from Microsoft 365 in the editor (Basics > Installs from) and it's sent with its settings - nothing to package." }
    return ''
}

function Global:Get-ClosestGroupName {
    <#
      Pure: the one name in -Candidates that is -Name written differently -
      other case, spacing, dash kind (- vs an en dash) or & vs "and" - else ''.
    #>
    param([string]$Name, [string[]]$Candidates)
    $norm = { param($s) ((([string]$s).ToLowerInvariant() -replace '[\u2010-\u2015]', '-' -replace '\s*&\s*', ' and ' -replace '[\s_\-]+', ' ')).Trim() }
    $want = & $norm $Name
    $hits = @(@($Candidates) | Where-Object { $_ -and $_ -cne $Name -and (& $norm $_) -eq $want } | Select-Object -Unique)
    if ($hits.Count -eq 1) { return [string]$hits[0] }
    return ''
}


function Global:Test-WauAppName {
    # Pure: whether a catalog app name or Winget ID is Winget-AutoUpdate itself.
    param([string]$Name)
    return ([string]$Name -match '(?i)^\s*(Romanitho\.)?winget[\s\-_.]*auto[\s\-_]*update\s*$')
}

function Global:Test-WauCommandForId {
    <#
      Pure: whether -Command runs Winget-AutoUpdate's Winget-Install.ps1 for
      exactly -WingetId (-AppIDs "Id", 'Id' or Id), in whatever wording -
      another PowerShell path, other quotes, extra switches. WAU is gone
      (2.19), so such a command has nothing left worth keeping; one for
      several IDs or another ID is not this app's and stays.
    #>
    param([string]$WingetId, [string]$Command)
    if (-not $WingetId -or -not $Command) { return $false }
    if ($Command -notmatch '(?i)Winget-Install\.ps1') { return $false }
    $m = [regex]::Match($Command, '(?i)-AppIDs?\s+(?:"([^"]*)"|''([^'']*)''|(\S+))')
    if (-not $m.Success) { return $false }
    $ids = ($m.Groups[1].Value + $m.Groups[2].Value + $m.Groups[3].Value).Trim()
    # WAU passes what follows the ID on to winget: "7zip.7zip --scope machine --override /S" is still this app's.
    $parts = @($ids -split '\s+' | Where-Object { $_ })
    if (-not $parts.Count -or $parts[0] -ine $WingetId) { return $false }
    return ($parts.Count -eq 1 -or $parts[1].StartsWith('--'))
}

function Global:Get-WauCommandId {
    <#
      Pure: the one Winget ID a WAU command installs (-AppIDs "Some.App", maybe
      with winget options after it) - '' when it isn't a Winget-Install.ps1
      command, or names several IDs.
    #>
    param([string]$Command)
    if ([string]$Command -notmatch '(?i)Winget-Install\.ps1') { return '' }
    $m = [regex]::Match([string]$Command, '(?i)-AppIDs?\s+(?:"([^"]*)"|''([^'']*)''|(\S+))')
    if (-not $m.Success) { return '' }
    $parts = @((($m.Groups[1].Value + $m.Groups[2].Value + $m.Groups[3].Value).Trim()) -split '\s+' | Where-Object { $_ })
    if (-not $parts.Count -or ($parts.Count -gt 1 -and -not $parts[1].StartsWith('--'))) { return '' }
    if ($parts[0] -notmatch '^[A-Za-z0-9][A-Za-z0-9.\-_+]{0,127}$') { return '' }
    return $parts[0]
}

function Global:Get-WauCommandExtras {
    <#
      Pure: the winget options a WAU command passed after the app's ID
      ("--override /S"), which the switch to winget's own command leaves
      out - '' when there are none. --scope machine isn't counted: the
      generated command installs for the machine already (System context).
    #>
    param([string]$Command)
    $m = [regex]::Match([string]$Command, '(?i)-AppIDs?\s+(?:"([^"]*)"|''([^'']*)''|(\S+))')
    if (-not $m.Success) { return '' }
    $ids = ($m.Groups[1].Value + $m.Groups[2].Value + $m.Groups[3].Value).Trim()
    $rest = (($ids -split '\s+', 2) | Select-Object -Skip 1) -join ''
    return ([regex]::Replace([string]$rest, '(?i)--scope\s+machine', '') -replace '\s+', ' ').Trim()
}

function Global:Get-WauUse {
    <#
      Pure: how an app still relies on Winget-AutoUpdate, which this catalog
      no longer uses (2.19) - @() when it doesn't. 'commands': its install
      commands run Winget-Install.ps1; 'dependency': it depends on the WAU app.
      WAU itself isn't counted (it's retired, not switched).
    #>
    param($App)
    if ((Test-WauAppName $App.appName) -or (Test-WauAppName $App.wingetId)) { return @() }
    $m = $App.metadata
    $use = @()
    if ($App.wingetId -and $m -and (Get-AppWingetInstallMethod -WingetId $App.wingetId -InstallCommand ([string]$m.installCommand) -UninstallCommand ([string]$m.uninstallCommand)) -eq 'WAU') { $use += 'commands' }
    elseif ($m -and ([string]$m.installCommand) -match '(?i)Winget-AutoUpdate\\Winget-Install\.ps1') { $use += 'commands' }
    if ($m -and @(@($m.dependencies) | Where-Object { Test-WauAppName ([string]$_) }).Count) { $use += 'dependency' }
    return $use
}

function Global:Get-ReleaseAvailableSettings {
    <#
      Pure: settings for the Available assignments of a release that replaces
      an older one - Intune updates the devices that installed the older
      version from Company Portal too (auto-update superseded apps), not only
      the Required groups.
    #>
    return [ordered]@{ '@odata.type' = '#microsoft.graph.win32LobAppAssignmentSettings'; notifications = 'showAll'
        autoUpdateSettings = [ordered]@{ '@odata.type' = '#microsoft.graph.win32LobAppAutoUpdateSettings'; autoUpdateSupersededAppsState = 'enabled' } }
}

function Global:Test-CompanyPortalName {
    # Pure: whether a catalog name is Intune's Company Portal app.
    param([string]$Name)
    return (([string]$Name).Trim() -match '^(Microsoft\s+|Intune\s+)?Company Portal$')
}

function Global:ConvertFrom-WingetVersionsOutput {
    <#
      Pure: "winget show --id X --exact --versions" as the versions it lists,
      newest first as winget gives them - the lines under the "Version" header
      and its dashes; progress spinners and blank lines left out.
    #>
    param([string]$Text)
    # A spinner overwrites itself with carriage returns: what's left of a line is after its last one.
    $lines = New-Object System.Collections.Generic.List[string]
    foreach ($raw in ([string]$Text).Split("`n")) {
        $last = ''
        foreach ($part in $raw.Split("`r")) { if ($part.Trim()) { $last = $part.Trim() } }
        if ($last -match '^[\-\\|/]$') { $last = '' }
        $lines.Add($last)
    }
    $start = -1
    # The header is "Version" in English, "Version" with accents, ... in other Windows languages: any one-word line over the dashes.
    for ($i = 0; $i -lt $lines.Count - 1; $i++) { if ($lines[$i] -match '^\S+$' -and $lines[$i] -notmatch '^-+$' -and $lines[$i + 1] -match '^-{3,}$') { $start = $i + 2; break } }
    if ($start -lt 0) { return @() }
    return @($lines[$start..($lines.Count - 1)] | Where-Object { $_ -match '^[0-9A-Za-z][0-9A-Za-z.\-_+]{0,63}$' } | Select-Object -First 100)
}

# ---------------------------------------------------------------- command and detection blocks (2.26)
<#
  The install and uninstall commands and the detection script, as blocks:
  locked ones (what this tool writes the same way for every app - the
  64-bit PowerShell, finding winget, msiexec's silent switches, the frame of
  a detection script) and editable ones (what each app chooses - its MSI
  file and properties, its winget options, the name Windows lists it
  under). The blocks are read from the commands themselves and written
  back to them - the commands stay the one stored truth, so nothing can get
  out of step. A command that isn't one of these forms is the app's own
  ("Own"): kept exactly as it is.
#>

function Global:New-CommandBlock {
    # Pure: one block for the editor. -Kind: lock (fixed), edit (this app's value), link (another field's value), list (name = value pairs), action (opens something).
    param([string]$Id, [string]$Kind, [string]$Label, [string]$Text = '', $Value = $null, [string]$Type = 'text', $Choices = @(), [string]$Link = '', [string]$Help = '', [string]$Part = 'install')
    return [ordered]@{ id = $Id; kind = $Kind; label = $Label; text = $Text; value = $Value; type = $Type; choices = @($Choices); link = $Link; help = $Help; part = $Part }
}

function Global:Get-ExeSilentSwitches {
    # Pure: the silent install switches for an .exe installer's maker (Get-InstallerKind) - '' when unknown.
    param([string]$Kind)
    switch ($Kind) {
        'inno' { return '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP-' }
        'nsis' { return '/S' }
        'burn' { return '/quiet /norestart' }
        'installshield' { return '/s /v"/qn REBOOT=ReallySuppress"' }
        'advanced' { return '/exenoui /qn /norestart' }
    }
    return ''
}

function Global:Get-ScriptCommandFile {
    <#
      Pure: a command that runs a PowerShell script from the package folder - Windows PowerShell (by its full
      path or not, quoted or not) with the usual switches in any order, then -File and a .ps1 file name (with or
      without .\ and quotes) and maybe its own arguments. @{ Runner; File; Args } or $null when it's anything else.
    #>
    param([string]$Command)
    $c = ([string]$Command).Trim()
    $re = '^(?<runner>"?(?:(?:%SystemRoot%|%windir%|[A-Za-z]:\\Windows)\\(?:sysnative|System32|SysWOW64)\\WindowsPowerShell\\v1\.0\\)?powershell(?:\.exe)?"?' +
        '(?:\s+-(?:NoProfile|NonInteractive|NoLogo|Sta|Mta|ExecutionPolicy\s+(?:Bypass|Unrestricted|RemoteSigned|AllSigned)|WindowStyle\s+(?:Hidden|Minimized|Normal)))*\s+-File)' +
        '\s+(?:"(?:\.\\)?(?<qfile>[A-Za-z0-9][A-Za-z0-9 ._\-]{0,80}\.ps1)"|(?:\.\\)?(?<file>[A-Za-z0-9][A-Za-z0-9._\-]{0,80}\.ps1))(?<args>(?:\s+.*)?)$'
    $m = [regex]::Match($c, $re, 'IgnoreCase')
    if (-not $m.Success) { return $null }
    $file = if ($m.Groups['qfile'].Success) { $m.Groups['qfile'].Value } else { $m.Groups['file'].Value }
    return @{ Runner = $m.Groups['runner'].Value; File = $file; Args = $m.Groups['args'].Value }
}

function Global:Get-PackageScriptRunner {
    # Pure: how a package's own PowerShell script is run - 64-bit Windows PowerShell, no profile, from the package folder.
    return '%SystemRoot%\sysnative\WindowsPowerShell\v1.0\powershell.exe -NoProfile -ExecutionPolicy Bypass -File'
}

function Global:Test-BlockValueText {
    # Pure: whether -Text is a value that can go into a command line as it is - plain ASCII, no quotes, no characters a shell or PowerShell acts on, at most -Max characters.
    param([string]$Text, [int]$Max = 200, [switch]$AllowPercent, [switch]$AllowSemicolon)
    if ($null -eq $Text -or $Text.Length -gt $Max) { return $false }
    $extra = $(if ($AllowPercent) { '%' } else { '' }) + $(if ($AllowSemicolon) { ';' } else { '' })
    return ($Text -cmatch ('^[A-Za-z0-9 _\-./\\:=+,@()\[\]{}!#~''' + [regex]::Escape($extra) + ']*$'))
}

function Global:New-MsiCommandLines {
    <#
      Pure: an MSI's install and uninstall commands from its blocks -
      @{ Ok; Install; Uninstall; Error }. -Properties: @(@{ name; value })
      public properties (upper case) such as ALLUSERS=1 or TRANSFORMS=x.mst;
      a value with a space is put in double quotes.
    #>
    param([string]$File, $Properties = @(), [string]$ProductCode)
    $f = ([string]$File).Trim()
    if ($f -notmatch '^[A-Za-z0-9 _\-.()\[\]+,@!#~]{1,120}\.msi$') { return @{ Ok = $false; Error = "The MSI file must be a file name in the package folder, ending in .msi (no path, no quotes)." } }
    $code = ([string]$ProductCode).Trim().ToUpperInvariant()
    if ($code -notmatch '^\{[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}\}$') { return @{ Ok = $false; Error = 'The product code must look like {12345678-1234-1234-1234-123456789ABC}.' } }
    $parts = New-Object System.Collections.Generic.List[string]
    $seen = @{}
    foreach ($p in @($Properties)) {
        if (-not $p) { continue }
        $n = ([string]$p.name).Trim().ToUpperInvariant(); $v = ([string]$p.value).Trim()
        if (-not $n -and -not $v) { continue }
        if ($n -notmatch '^[A-Z_][A-Z0-9_.]{0,63}$') { return @{ Ok = $false; Error = "'$n' isn't an MSI property name (letters, digits, _ and . - public properties are upper case)." } }
        if ($n -in 'REBOOT', 'REBOOTPROMPT') { return @{ Ok = $false; Error = "$n is set by the tool already (/norestart) - leave it out." } }
        if ($seen.ContainsKey($n)) { return @{ Ok = $false; Error = "$n is there twice." } }
        if (-not (Test-BlockValueText $v -AllowPercent -AllowSemicolon)) { return @{ Ok = $false; Error = "The value of $n isn't allowed: plain letters, digits, spaces and / \ - _ . : = + , @ ( ) [ ] { } ! # ~ ' % ; - no double quotes, &, |, <, > or ^ (200 characters at most)." } }
        $seen[$n] = $true
        # In double quotes when it has a space - or a %VAR%, which Intune expands (Program Files has a space).
        $parts.Add($(if ($v -match '[\s%]' -or $v -eq '') { "$n=`"$v`"" } else { "$n=$v" }))
    }
    $install = "msiexec /i `"$f`" /qn /norestart" + $(if ($parts.Count) { ' ' + ($parts -join ' ') } else { '' })
    if ($install.Length -gt 1024) { return @{ Ok = $false; Error = "The install command would be $($install.Length) characters - Intune takes 1024 at most." } }
    return @{ Ok = $true; Install = $install; Uninstall = "msiexec /x $code /qn /norestart"; Error = '' }
}

function Global:New-ExeCommandLines {
    # Pure: an .exe installer's commands from its blocks - the maker's silent switches, extra switches, and Uninstall.ps1 (which finds the app's own uninstaller). @{ Ok; Install; Uninstall; Error }.
    param([string]$File, [string]$Kind, [string]$Extra)
    $f = ([string]$File).Trim()
    if ($f -notmatch '^[A-Za-z0-9 _\-.()\[\]+,@!#~]{1,120}\.exe$') { return @{ Ok = $false; Error = 'The installer must be a file name in the package folder, ending in .exe (no path, no quotes).' } }
    if ($Kind -and -not (Get-ExeSilentSwitches $Kind)) { return @{ Ok = $false; Error = "'$Kind' isn't an installer maker this tool knows." } }
    $x = ([string]$Extra).Trim()
    if ($x -and -not (Test-BlockValueText $x)) { return @{ Ok = $false; Error = "The extra switches aren't allowed: plain letters, digits, spaces and / \ - _ . : = + , @ ( ) [ ] { } ! # ~ ' - no quotes, %, ;, &, |, <, > or ^ (200 characters at most)." } }
    $sw = Get-ExeSilentSwitches $Kind
    $install = "`"$f`"" + $(if ($sw) { " $sw" } else { '' }) + $(if ($x) { " $x" } else { '' })
    return @{ Ok = $true; Install = $install; Uninstall = "$(Get-PackageScriptRunner) .\Uninstall.ps1"; Error = '' }
}

function Global:Get-InstallBlocks {
    <#
      Pure: an app's install and uninstall commands as blocks - @{ Form;
      Own; Blocks; Note }. Form: winget, msi, exe, script, psadt, or own
      (a command this tool doesn't write - kept as it is, Blocks empty).
      Each form is recognised only when writing its blocks back gives
      exactly the same commands.
    #>
    param([string]$WingetId, [string]$Install, [string]$Uninstall, [string]$InstallContext)
    $own = @{ Form = 'own'; Own = $true; Blocks = @(); Note = 'An own command: kept exactly as it is.' }
    $Install = [string]$Install; $Uninstall = [string]$Uninstall
    if (-not $Install.Trim()) { return @{ Form = 'none'; Own = $true; Blocks = @(); Note = 'No install command yet.' } }

    # Winget: the generated forms (Get-AppWingetInstallMethod), pinned or newest, with extra options.
    if ($WingetId -and -not (Test-StoreProductId $WingetId)) {
        $method = Get-AppWingetInstallMethod -WingetId $WingetId -InstallCommand $Install -UninstallCommand $Uninstall
        if ($method -in 'Managed', 'Winget') {
            $pinned = ''
            if ($method -eq 'Managed' -and $Install -match " --version '((?:[^']|'')+)'") { $pinned = $Matches[1] -replace "''", "'" }
            $opts = Get-WingetCommandOptions $Install
            $list = @(foreach ($m in [regex]::Matches($opts, "(--[a-z\-]+) '((?:[^']|'')*)'")) { [ordered]@{ name = $m.Groups[1].Value; value = ($m.Groups[2].Value -replace "''", "'") } })
            $machine = $Install -match ' --scope machine'
            $blocks = @(
                (New-CommandBlock -Id 'ps' -Kind 'lock' -Label 'PowerShell' -Text '64-bit Windows PowerShell, no profile' -Help "Intune's agent is 32-bit: sysnative reaches the 64-bit PowerShell.")
                (New-CommandBlock -Id 'find' -Kind 'lock' -Label 'Find winget' -Text 'the newest App Installer, once it starts - waits 2 minutes on a new device, else exit 9009 (Intune retries later)')
                (New-CommandBlock -Id 'cmd' -Kind 'link' -Label 'Install' -Text "winget install --id $WingetId -e --source winget --silent" -Link 'aWinget' -Help "The Winget ID - changed here or on Basics, the commands follow. -e (exactly this ID), --source winget and --silent are always there - an install with nobody at the device needs them. More switches go in Extra winget options; Edit as text makes it an own command.")
                (New-CommandBlock -Id 'version' -Kind 'link' -Label 'Version' -Text $(if ($pinned) { "$pinned - pinned (managed updates)" } else { 'the newest winget has' }) -Link 'aMethod' -Help 'The newest winget has, or pinned to the App version (managed updates) - changed here or with Install with on Basics.')
                (New-CommandBlock -Id 'scope' -Kind 'link' -Label 'For' -Text $(if ($machine) { 'the device (--scope machine)' } else { 'the signed-in user' }) -Link 'xContext' -Help 'Who it installs for - the same as Install for in the requirements; changed here or there, the commands follow.')
                (New-CommandBlock -Id 'options' -Kind 'list' -Label 'Extra winget options' -Value $list -Choices @('--close', '--override', '--custom', '--architecture', '--locale', '--installer-type') -Help 'Most packages need none - winget installs silently with the package''s own switches. --close (2.80.27, not winget''s): programs closed before it installs or uninstalls - process names without .exe, a comma between (NEGui, vlc) - an update over a running program fails or leaves the old version.')
                (New-CommandBlock -Id 'uninstall' -Kind 'lock' -Label 'Uninstall' -Text "winget uninstall --id $WingetId -e --silent" -Part 'uninstall')
            )
            # An older generated form (before 2.22) still counts, but a change writes today's form - said up front.
            $today = Get-WingetCommandLines -WingetId $WingetId -Method $method -InstallContext $(if ($machine) { 'System' } else { 'User' }) -Version $pinned -Options $opts
            $note = if ($today.Install -cne $Install -or $today.Uninstall -cne $Uninstall) { "Written in an older form - a change here writes today's form." } else { '' }
            return @{ Form = 'winget'; Own = $false; Blocks = $blocks; Note = $note }
        }
        return $own
    }

    # MSI: msiexec /i "file.msi" /qn /norestart [PROPERTY=value ...], uninstalled by its product code.
    $mi = [regex]::Match($Install, '^msiexec /i "([^"]+)" /qn /norestart((?: [A-Z_][A-Z0-9_.]*=(?:"[^"]*"|[^\s"]+))*)$')
    $mu = [regex]::Match($Uninstall, '^msiexec /x (\{[0-9A-F-]{36}\}) /qn /norestart$')
    if ($mi.Success -and $mu.Success) {
        $props = @(foreach ($m in [regex]::Matches($mi.Groups[2].Value, ' ([A-Z_][A-Z0-9_.]*)=(?:"([^"]*)"|([^\s"]+))')) { [ordered]@{ name = $m.Groups[1].Value; value = ($m.Groups[2].Value + $m.Groups[3].Value) } })
        $again = New-MsiCommandLines -File $mi.Groups[1].Value -Properties $props -ProductCode $mu.Groups[1].Value
        if ($again.Ok -and $again.Install -ceq $Install -and $again.Uninstall -ceq $Uninstall) {
            $blocks = @(
                (New-CommandBlock -Id 'msiexec' -Kind 'lock' -Label 'Run' -Text 'msiexec /i')
                (New-CommandBlock -Id 'file' -Kind 'edit' -Label 'MSI file' -Value $mi.Groups[1].Value -Help 'A file in the app''s package folder.')
                (New-CommandBlock -Id 'silent' -Kind 'lock' -Label 'Silent' -Text '/qn /norestart - no windows, no restart (Intune restarts by the return code)')
                (New-CommandBlock -Id 'props' -Kind 'list' -Label 'Properties' -Value $props -Help 'Public MSI properties, e.g. ALLUSERS=1, TRANSFORMS=Company.mst, INSTALLDIR=C:\Apps\X.')
                (New-CommandBlock -Id 'msix' -Kind 'lock' -Label 'Uninstall' -Text 'msiexec /x' -Part 'uninstall')
                (New-CommandBlock -Id 'code' -Kind 'edit' -Label 'Product code' -Value $mu.Groups[1].Value -Part 'uninstall' -Help 'The MSI''s ProductCode - read from the installer when it was added.')
                (New-CommandBlock -Id 'usilent' -Kind 'lock' -Label 'Silent' -Text '/qn /norestart' -Part 'uninstall')
            )
            return @{ Form = 'msi'; Own = $false; Blocks = $blocks; Note = '' }
        }
        return $own
    }

    # EXE: "setup.exe" with the maker's silent switches and extra ones; Uninstall.ps1 runs the app's own uninstaller.
    $me = [regex]::Match($Install, '^"([^"]+\.exe)"(.*)$')
    if ($me.Success -and $Uninstall -ceq "$(Get-PackageScriptRunner) .\Uninstall.ps1") {
        $rest = $me.Groups[2].Value.Trim(); $kind = ''; $extra = $rest
        foreach ($k in 'inno', 'nsis', 'burn', 'installshield', 'advanced') {
            $sw = Get-ExeSilentSwitches $k
            if ($rest -ceq $sw -or $rest.StartsWith("$sw ", [StringComparison]::Ordinal)) { $kind = $k; $extra = $rest.Substring($sw.Length).Trim(); break }
        }
        $again = New-ExeCommandLines -File $me.Groups[1].Value -Kind $kind -Extra $extra
        if ($again.Ok -and $again.Install -ceq $Install) {
            $choices = @([ordered]@{ value = ''; label = '(unknown - switches below)' }) + @(foreach ($k in 'inno', 'nsis', 'burn', 'installshield', 'advanced') { [ordered]@{ value = $k; label = "$(@{ inno = 'Inno Setup'; nsis = 'NSIS'; burn = 'WiX bundle (Burn)'; installshield = 'InstallShield'; advanced = 'Advanced Installer' }[$k]) - $(Get-ExeSilentSwitches $k)" } })
            $blocks = @(
                (New-CommandBlock -Id 'file' -Kind 'edit' -Label 'Installer' -Value $me.Groups[1].Value -Help 'A file in the app''s package folder.')
                (New-CommandBlock -Id 'kind' -Kind 'edit' -Label 'Made with' -Type 'select' -Value $kind -Choices $choices -Help 'Sets the silent switches its maker uses.')
                (New-CommandBlock -Id 'extra' -Kind 'edit' -Label 'Extra switches' -Value $extra -Help 'Added after the silent switches, e.g. /DIR=C:\Apps\X or /LOG.')
                (New-CommandBlock -Id 'uninstall' -Kind 'action' -Label 'Uninstall' -Text 'Uninstall.ps1 - runs the uninstaller Windows lists for the app, silently' -Value 'Uninstall.ps1' -Part 'uninstall')
            )
            return @{ Form = 'exe'; Own = $false; Blocks = $blocks; Note = '' }
        }
        return $own
    }

    # A script app: Install.ps1 and Uninstall.ps1 in its package folder.
    $run = Get-PackageScriptRunner
    if ($Install -ceq "$run .\Install.ps1" -and $Uninstall -ceq "$run .\Uninstall.ps1") {
        $blocks = @(
            (New-CommandBlock -Id 'ps' -Kind 'lock' -Label 'PowerShell' -Text '64-bit Windows PowerShell, no profile, from the package folder')
            (New-CommandBlock -Id 'script' -Kind 'action' -Label 'Install' -Text 'Install.ps1' -Value 'Install.ps1')
            (New-CommandBlock -Id 'uscript' -Kind 'action' -Label 'Uninstall' -Text 'Uninstall.ps1' -Value 'Uninstall.ps1' -Part 'uninstall')
        )
        return @{ Form = 'script'; Own = $false; Blocks = $blocks; Note = '' }
    }

    # A script app written another way (by hand, from Intune, another tool): Windows PowerShell running a .ps1 from
    # the package folder - any order of the usual switches, with or without .\ or quotes, any file name. Shown as
    # blocks with the scripts to open; the commands stay exactly as they are (nothing in them is rewritten).
    $si = Get-ScriptCommandFile $Install
    $su = Get-ScriptCommandFile $Uninstall
    if ($si -and $si.File -ine 'Invoke-AppDeployToolkit.ps1') {
        $blocks = New-Object System.Collections.Generic.List[object]
        $blocks.Add((New-CommandBlock -Id 'ps' -Kind 'lock' -Label 'PowerShell' -Text $si.Runner))
        $blocks.Add((New-CommandBlock -Id 'script' -Kind 'action' -Label 'Install' -Text "$($si.File)$($si.Args)" -Value $si.File))
        if ($su) {
            if ($su.Runner -cne $si.Runner) { $blocks.Add((New-CommandBlock -Id 'ups' -Kind 'lock' -Label 'PowerShell' -Text $su.Runner -Part 'uninstall')) }
            $blocks.Add((New-CommandBlock -Id 'uscript' -Kind 'action' -Label 'Uninstall' -Text "$($su.File)$($su.Args)" -Value $su.File -Part 'uninstall'))
        }
        else { $blocks.Add((New-CommandBlock -Id 'ucmd' -Kind 'lock' -Label 'Runs' -Text $Uninstall -Part 'uninstall')) }
        return @{ Form = 'script'; Own = $false; Blocks = $blocks.ToArray(); Note = 'Your own script commands - kept exactly as they are; open the scripts below.' }
    }

    # PSADT 4: Invoke-AppDeployToolkit (.exe, or the .ps1 with PowerShell), its deploy mode.
    $mp = [regex]::Match($Install, '^(Invoke-AppDeployToolkit\.exe|' + [regex]::Escape($run) + ' Invoke-AppDeployToolkit\.ps1) -DeploymentType Install -DeployMode (Silent|NonInteractive|Interactive)$')
    if ($mp.Success -and $Uninstall -ceq "$($mp.Groups[1].Value) -DeploymentType Uninstall -DeployMode $($mp.Groups[2].Value)") {
        $blocks = @(
            (New-CommandBlock -Id 'run' -Kind 'lock' -Label 'Run' -Text $mp.Groups[1].Value.Replace($run, '64-bit PowerShell:'))
            (New-CommandBlock -Id 'type' -Kind 'lock' -Label 'Deployment' -Text '-DeploymentType Install (Uninstall for the uninstall command)')
            (New-CommandBlock -Id 'mode' -Kind 'edit' -Label 'Deploy mode' -Type 'select' -Value $mp.Groups[2].Value -Choices @([ordered]@{ value = 'Silent'; label = 'Silent - no windows' }, [ordered]@{ value = 'NonInteractive'; label = 'NonInteractive - progress, no questions' }, [ordered]@{ value = 'Interactive'; label = 'Interactive - asks the user (close apps, defer)' }))
            (New-CommandBlock -Id 'script' -Kind 'action' -Label 'Script' -Text 'Invoke-AppDeployToolkit.ps1' -Value 'Invoke-AppDeployToolkit.ps1')
        )
        return @{ Form = 'psadt'; Own = $false; Blocks = $blocks; Note = '' }
    }
    return $own
}

function Global:New-InstallFromBlocks {
    <#
      Pure: the commands written from -Values (block id -> value) for -Form,
      starting from the current commands (what isn't a block stays as it
      is: the pinned version, the install context, the PSADT runner).
      @{ Ok; Install; Uninstall; Error }. Every value is checked here - these
      commands run as SYSTEM on every device.
    #>
    param([string]$Form, $Values, [string]$WingetId, [string]$Install, [string]$Uninstall, [string]$InstallContext)
    $now = Get-InstallBlocks -WingetId $WingetId -Install $Install -Uninstall $Uninstall -InstallContext $InstallContext
    if ($now.Form -ne $Form) { return @{ Ok = $false; Error = "The commands aren't the $Form form any more (changed meanwhile) - open the app again." } }
    $get = { param($k) if ($Values -is [System.Collections.IDictionary]) { $Values[$k] } elseif ($Values) { $Values.$k } }
    switch ($Form) {
        'winget' {
            $method = Get-AppWingetInstallMethod -WingetId $WingetId -InstallCommand $Install -UninstallCommand $Uninstall
            $pinned = ''
            if ($method -eq 'Managed' -and $Install -match " --version '((?:[^']|'')+)'") { $pinned = $Matches[1] -replace "''", "'" }
            $text = (@(foreach ($o in @(& $get 'options')) { if ($o -and ([string]$o.name).Trim()) { "$(([string]$o.name).Trim()) '$(([string]$o.value).Replace("'", "''"))'" } }) -join ' ')
            $o = ConvertTo-WingetOptionText $text
            if (-not $o.Ok) { return @{ Ok = $false; Error = $o.Error } }
            $context = if ($Install -match ' --scope machine') { 'System' } else { 'User' }
            $c = Get-WingetCommandLines -WingetId $WingetId -Method $method -InstallContext $context -Version $pinned -Options $o.Options
            if ($c.Install.Length -gt 1024) { return @{ Ok = $false; Error = "With these options the install command is $($c.Install.Length) characters - Intune takes 1024 at most." } }
            return @{ Ok = $true; Install = $c.Install; Uninstall = $c.Uninstall; Error = '' }
        }
        'msi' { $r = New-MsiCommandLines -File ([string](& $get 'file')) -Properties @(& $get 'props') -ProductCode ([string](& $get 'code')); return $r }
        'exe' { return (New-ExeCommandLines -File ([string](& $get 'file')) -Kind ([string](& $get 'kind')) -Extra ([string](& $get 'extra'))) }
        'psadt' {
            $mode = [string](& $get 'mode')
            if ($mode -notin 'Silent', 'NonInteractive', 'Interactive') { return @{ Ok = $false; Error = 'Deploy mode must be Silent, NonInteractive or Interactive.' } }
            $runner = ([regex]::Match($Install, '^(.+?) -DeploymentType Install')).Groups[1].Value
            return @{ Ok = $true; Install = "$runner -DeploymentType Install -DeployMode $mode"; Uninstall = "$runner -DeploymentType Uninstall -DeployMode $mode"; Error = '' }
        }
        'script' { return @{ Ok = $true; Install = $Install; Uninstall = $Uninstall; Error = '' } }
    }
    return @{ Ok = $false; Error = "An own command has no blocks - it's edited as text." }
}

function Global:ConvertFrom-InstalledNamePattern {
    # Pure: the name Get-InstalledNamePattern made -Pattern from ('' when it isn't one of its patterns) - so the name can be shown and edited instead of the regex.
    param([string]$Pattern)
    if (-not $Pattern) { return '' }
    # Today's ending, and the one before 2.38.18 (scripts already in the catalog and in Intune have it).
    $tails = @('(\s+((version|ver\.?)\s*)?(v?\d[\w.\-]*|\((v?\d[^)]*|[^)]*\b(x64|x86|amd64|arm64|64-bit|32-bit|64 bit|32 bit|edition|machine|machine-wide|user|msi)\b[^)]*)\)))*\s*$', '(\s+((version|ver\.?)\s*)?(v?\d[\w.\-]*|\([^)]*\)))*\s*$', '(\s+(v?\d[\w.\-]*|\([^)]*\)))*\s*$')
    if (-not $Pattern.StartsWith('^', [StringComparison]::Ordinal)) { return $null }
    foreach ($tail in $tails) {
        if (-not $Pattern.EndsWith($tail, [StringComparison]::Ordinal)) { continue }
        $escaped = $Pattern.Substring(1, $Pattern.Length - 1 - $tail.Length)
        # A name ending in its major version has the rest of it straight after (2.80.65) - part of the pattern, not of the name.
        $more = '(\.\d[\w.\-]*)?'
        if ($escaped.EndsWith($more, [StringComparison]::Ordinal)) { $escaped = $escaped.Substring(0, $escaped.Length - $more.Length) } else { $more = '' }
        try { $name = [regex]::Unescape($escaped) } catch { return $null }
        if ($more -and $name -notmatch '\s\d+$') { return $null }
        # As written today (letters outside ASCII as \uXXXX, 2.38.34) or before.
        $plain = [regex]::Escape(([string]$name).Trim())
        $ascii = [regex]::Replace($plain, '[^\x00-\x7F]', { param($c) '\u{0:X4}' -f [int][char]$c.Value })
        if (('^' + $plain + $more + $tail) -cne $Pattern -and ('^' + $ascii + $more + $tail) -cne $Pattern) { return $null }
        return $name
    }
    return $null
}

function Global:Get-ManagedWingetDetectionV1 {
    # The script before 2.38.34, kept only to recognise it exactly (Get-DetectionBlocks) - never written any more.
    <#
      Pure: the detection script of a managed release - installed when
      winget lists -WingetId at -Version or newer. Newer counts too: a
      device a later release (or the app itself) already updated must not
      get the older version again.

      -NamePattern (Get-InstalledNamePattern of the name Windows lists it
      under): the Uninstall entries are looked at first - fast, and it works
      while winget isn't there yet. Only when no entry has the version or
      newer does winget get asked (an entry under another name, or none).
    #>
    param([string]$WingetId, [string]$Version, [string]$NamePattern = '')
    $id = ConvertTo-PsSingleQuotedContent $WingetId
    $v = ConvertTo-PsSingleQuotedContent $Version
    $np = ConvertTo-PsSingleQuotedContent $NamePattern
    return @"
`$AppToDetect = '$id'
`$Wanted = '$v'
`$NamePattern = '$np'

Function Get-WingetCmd {
    `$WingetCmd = `$null
    try {
        `$WingetInfo = (Get-Item "`$env:ProgramFiles\WindowsApps\Microsoft.DesktopAppInstaller_*_8wekyb3d8bbwe\winget.exe").VersionInfo | Sort-Object -Property FileVersionRaw
        `$WingetCmd = `$WingetInfo[-1].FileName
    }
    catch {
        if (Test-Path "`$env:LocalAppData\Microsoft\WindowsApps\Microsoft.DesktopAppInstaller_8wekyb3d8bbwe\winget.exe") {
            `$WingetCmd = "`$env:LocalAppData\Microsoft\WindowsApps\Microsoft.DesktopAppInstaller_8wekyb3d8bbwe\winget.exe"
        }
    }
    return `$WingetCmd
}

# 1 when `$b is newer than `$a, 0 the same, -1 older: numbers as numbers, part by part.
Function Compare-Version([string]`$a, [string]`$b) {
    `$pa = @(`$a -split '[.\-+_ ]' | Where-Object { `$_ -ne '' }); `$pb = @(`$b -split '[.\-+_ ]' | Where-Object { `$_ -ne '' })
    for (`$i = 0; `$i -lt [Math]::Max(`$pa.Count, `$pb.Count); `$i++) {
        `$x = if (`$i -lt `$pa.Count) { `$pa[`$i] } else { '0' }; `$y = if (`$i -lt `$pb.Count) { `$pb[`$i] } else { '0' }
        if (`$x -match '^\d+$' -and `$y -match '^\d+$') {
            `$xs = `$x.TrimStart('0'); `$ys = `$y.TrimStart('0')
            if (`$xs.Length -ne `$ys.Length) { return [Math]::Sign(`$ys.Length - `$xs.Length) }
            `$c = [string]::CompareOrdinal(`$ys, `$xs); if (`$c) { return [Math]::Sign(`$c) }
        }
        elseif (`$x -ne `$y) { return [Math]::Sign([string]::CompareOrdinal(`$y.ToLowerInvariant(), `$x.ToLowerInvariant())) }
    }
    return 0
}

# First the Uninstall entries Windows keeps (64-bit, 32-bit, the user's).
if (`$NamePattern) {
    foreach (`$Root in 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall', 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall') {
        foreach (`$Key in @(Get-ChildItem -LiteralPath `$Root -ErrorAction SilentlyContinue)) {
            `$Entry = Get-ItemProperty -LiteralPath `$Key.PSPath -ErrorAction SilentlyContinue
            if (`$Entry -and [string]`$Entry.DisplayName -match `$NamePattern -and `$Entry.DisplayVersion -and (Compare-Version `$Wanted ([string]`$Entry.DisplayVersion)) -ge 0) { return "Installed!" }
        }
    }
}

`$winget   = Get-WingetCmd
if (-not `$winget) { return }
`$JsonFile = "`$env:TEMP\InstalledApps-`$([guid]::NewGuid().ToString('N')).json"
& `$winget export -o `$JsonFile --include-versions --accept-source-agreements | Out-Null
`$Json     = Get-Content `$JsonFile -Raw | ConvertFrom-Json
Remove-Item `$JsonFile -Force -ErrorAction SilentlyContinue
`$Apps = @(`$Json.Sources.Packages | Where-Object { `$_.PackageIdentifier -eq `$AppToDetect })
foreach (`$App in `$Apps) {
    if (`$App.Version -and (Compare-Version `$Wanted ([string]`$App.Version)) -ge 0) { return "Installed!" }
}
"@
}

function Global:New-InstalledAppDetectionScriptV1 {
    # The script before 2.38.34, kept only to recognise it exactly - takes the pattern as it stands in the script (-Pattern).
    # Pure: a detection script - the app is installed when Windows lists it (Uninstall keys, both views) by -DisplayName (exactly, or with a version or "(x64)" after it) with -Version or newer.
    param([string]$Pattern, [string]$Version)
    $pat = ConvertTo-PsLiteral $Pattern; $v = ConvertTo-PsLiteral $Version
    return @"
`$pattern = $pat; `$want = $v
`$keys = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
foreach (`$e in @(Get-ItemProperty -Path `$keys -ErrorAction SilentlyContinue | Where-Object { [string]`$_.DisplayName -match `$pattern })) {
    if (-not `$want) { Write-Output 'Installed'; exit 0 }
    try { if ([version]([string]`$e.DisplayVersion -replace '[^0-9.].*$', '') -ge [version](`$want -replace '[^0-9.].*$', '')) { Write-Output 'Installed'; exit 0 } } catch { if ([string]`$e.DisplayVersion -eq `$want) { Write-Output 'Installed'; exit 0 } }
}
exit 0
"@
}

function Global:Get-DetectionBlocks {
    <#
      Pure: a detection rule as blocks - @{ Form; Own; Blocks; Note }.
      Form: managed (the managed winget release's script), installed (the
      name and version Windows lists), rule (an MSI, file or registry rule -
      already fields of their own), own (a script this tool didn't write),
      none. A script counts as a form only when writing it again from its
      blocks gives exactly the same script.
    #>
    param($Rule)
    if (-not $Rule -or -not [string]$Rule.Type) { return @{ Form = 'none'; Own = $true; Blocks = @(); Note = '' } }
    if ([string]$Rule.Type -ne 'Script') { return @{ Form = 'rule'; Own = $false; Blocks = @(); Note = '' } }
    $s = ([string]$Rule.Script_Content) -replace "`r`n", "`n"
    $q = "'((?:[^']|'')*)'"
    $un = { param($t) $t -replace "''", "'" }
    $m = [regex]::Match($s, "^\`$AppToDetect = $q\n\`$Wanted = $q\n\`$NamePattern = $q\n")
    if ($m.Success) {
        $id = & $un $m.Groups[1].Value; $ver = & $un $m.Groups[2].Value; $pat = & $un $m.Groups[3].Value
        $name = ConvertFrom-InstalledNamePattern $pat
        # The script before 2.38.34 (another version compare) is this form too - written anew when saved from the blocks.
        # Exactly as written today, or exactly as written before (2.38.34) - an edited script stays an own script.
        $legacyM = ((Get-ManagedWingetDetectionV1 -WingetId $id -Version $ver -NamePattern $pat) -replace "`r`n", "`n") -ceq $s
        $df = [regex]::Match($s, "(?m)^\`$FileToDetect = '((?:[^']|'')*)'").Groups[1].Value -replace "''", "'"
        $v2M = (((Get-ManagedWingetDetection -WingetId $id -Version $ver -NamePattern $pat -CompareV2 -DetectFile $df) -replace "`r`n", "`n") -ceq $s) -or (((Get-ManagedWingetDetection -WingetId $id -Version $ver -NamePattern $pat -CompareV3 -DetectFile $df) -replace "`r`n", "`n") -ceq $s) -or (((Get-ManagedWingetDetection -WingetId $id -Version $ver -NamePattern $pat -CompareV4 -DetectFile $df) -replace "`r`n", "`n") -ceq $s)
        if ($null -ne $name -and ($legacyM -or $v2M -or ((Get-ManagedWingetDetection -WingetId $id -Version $ver -NamePattern $pat -DetectFile $df) -replace "`r`n", "`n") -ceq $s)) {
            $blocks = @(
                (New-CommandBlock -Id 'read' -Kind 'lock' -Label 'First' -Text "Windows' Uninstall entries (64-bit, 32-bit, the user's)" -Part 'detection')
                (New-CommandBlock -Id 'name' -Kind 'edit' -Label 'Name Windows lists' -Value $name -Part 'detection' -Help 'Exactly, or with a version or "(x64)" after it - looked for first; winget is asked when it isn''t found.')
                (New-CommandBlock -Id 'version' -Kind 'link' -Label 'Version at least' -Text $ver -Link 'mAppVersion' -Part 'detection' -Help 'The App version - a release moves it. Newer counts too.')
                (New-CommandBlock -Id 'id' -Kind 'link' -Label 'Else winget' -Text "winget lists $id" -Link 'aWinget' -Part 'detection')
                (New-CommandBlock -Id 'result' -Kind 'lock' -Label 'Found' -Text "writes 'Installed!' - what Intune counts as installed" -Part 'detection')
            )
            return @{ Form = 'managed'; Own = $false; Blocks = $blocks; Note = '' }
        }
    }
    # Today's script starts with the version compare (2.38.34); the one before with the pattern line - both are this form
    # (the old one is written anew in today's form when it is saved from the blocks).
    $m = [regex]::Match($s, "(?m)^\`$pattern = $q; \`$want = $q\n")
    if ($m.Success) {
        $pat = & $un $m.Groups[1].Value; $ver = & $un $m.Groups[2].Value
        $name = ConvertFrom-InstalledNamePattern $pat
        $legacy = $m.Index -eq 0 -and ((New-InstalledAppDetectionScriptV1 -Pattern $pat -Version $ver) -replace "`r`n", "`n") -ceq $s
        # Also with the pattern as it stands (2.73.0: a narrower one is written now - an older is kept by releases) and the compare before 2.73.0.
        $same = { param($t) ($t -replace "`r`n", "`n") -ceq $s }
        if ($name -and ($legacy -or (& $same (New-InstalledAppDetectionScript -DisplayName $name -Version $ver)) -or (& $same (New-InstalledAppDetectionScript -Pattern $pat -Version $ver)) -or (& $same (New-InstalledAppDetectionScript -Pattern $pat -Version $ver -CompareV2)) -or (& $same (New-InstalledAppDetectionScript -Pattern $pat -Version $ver -CompareV3)) -or (& $same (New-InstalledAppDetectionScript -Pattern $pat -Version $ver -CompareV4)))) {
            $blocks = @(
                (New-CommandBlock -Id 'read' -Kind 'lock' -Label 'Look in' -Text "Windows' Uninstall entries (64-bit and 32-bit)" -Part 'detection')
                (New-CommandBlock -Id 'name' -Kind 'edit' -Label 'Name Windows lists' -Value $name -Part 'detection' -Help 'Exactly, or with a version or "(x64)" after it - not another product that starts the same.')
                (New-CommandBlock -Id 'version' -Kind 'edit' -Label 'Version at least' -Value $ver -Part 'detection' -Help 'Empty: any version.')
                (New-CommandBlock -Id 'result' -Kind 'lock' -Label 'Found' -Text "writes 'Installed', exit 0 - what Intune counts as installed" -Part 'detection')
            )
            return @{ Form = 'installed'; Own = $false; Blocks = $blocks; Note = '' }
        }
    }
    return @{ Form = 'own'; Own = $true; Blocks = @(); Note = 'An own script: kept exactly as it is.' }
}

function Global:New-DetectionFromBlocks {
    # Pure: the detection script written from -Values for -Form, from the current -Rule (what isn't a block stays). @{ Ok; Script; DetectedName; Error }.
    param([string]$Form, $Values, $Rule)
    $now = Get-DetectionBlocks $Rule
    if ($now.Form -ne $Form) { return @{ Ok = $false; Error = "The detection script isn't the $Form form any more - open the app again." } }
    $get = { param($k) if ($Values -is [System.Collections.IDictionary]) { $Values[$k] } elseif ($Values) { $Values.$k } }
    $name = ([string](& $get 'name')).Trim()
    # At most 100 (what the catalog keeps as the name on devices), one line, and no quotes the script would have to change.
    if ($name.Length -gt 100 -or $name -match '[\x00-\x1f]') { return @{ Ok = $false; Error = 'The name must be one line of at most 100 characters.' } }
    if ($name -match "[`"\u2018-\u201F]") { return @{ Ok = $false; Error = 'The name can''t contain double quotes or typographic quotes - leave them out (the rest of the name still matches).' } }
    $s = ([string]$Rule.Script_Content) -replace "`r`n", "`n"
    $q = "'((?:[^']|'')*)'"
    if ($Form -eq 'managed') {
        # Empty would be filled with the app's name again at the next release (Set-ManagedAppPin) - so it's needed here.
        if (-not $name) { return @{ Ok = $false; Error = 'The name Windows lists is needed - the next release writes the detection from it.' } }
        $m = [regex]::Match($s, "^\`$AppToDetect = $q\n\`$Wanted = $q\n")
        $script = Get-ManagedWingetDetection -WingetId ($m.Groups[1].Value -replace "''", "'") -Version ($m.Groups[2].Value -replace "''", "'") -NamePattern $(if ($name) { Get-InstalledNamePattern $name } else { '' })
        return @{ Ok = $true; Script = $script; DetectedName = $name; Error = '' }
    }
    if ($Form -eq 'installed') {
        if (-not $name) { return @{ Ok = $false; Error = 'The name Windows lists is needed.' } }
        $ver = ([string](& $get 'version')).Trim()
        if ($ver -and -not (Test-ReleaseVersionText $ver)) { return @{ Ok = $false; Error = "'$ver' isn't a version (digits, letters, . - + _)." } }
        return @{ Ok = $true; Script = (New-InstalledAppDetectionScript -DisplayName $name -Version $ver); DetectedName = ''; Error = '' }
    }
    return @{ Ok = $false; Error = "This detection rule has no blocks." }
}

# ---------------------------------------------------------------- package scripts in the editor (2.26)

function Global:Get-PackageScriptLockedLines {
    <#
      Pure: the lines of a package script this tool owns - the version
      marker the detection rule reads (and its comment), which a release
      moves to the new version. The editor keeps them as they are; zero-based
      line numbers.
    #>
    param([string]$Text)
    $lines = ([string]$Text) -split "`r?`n"
    $locked = New-Object System.Collections.Generic.List[int]
    for ($i = 0; $i -lt $lines.Count; $i++) {
        # PSADT's AppVersion = '<v>' - a release writes it (Set-MarkerScriptVersion).
        if ($lines[$i] -match "^\s*AppVersion\s*=\s*'") { $locked.Add($i); continue }
        if ($lines[$i] -match 'IntuneAppCatalog\\Apps\\') {
            $locked.Add($i)
            if ($i -gt 0 -and $lines[$i - 1] -match '^\s*#.*version marker' -and -not $locked.Contains($i - 1)) { $locked.Add($i - 1) }
            if ($i + 1 -lt $lines.Count -and $lines[$i + 1] -match '^\s*Set-ItemProperty\b.*-Name\s+Version\b' -and -not $locked.Contains($i + 1)) { $locked.Add($i + 1) }
        }
    }
    return @($locked | Sort-Object -Unique)
}

function Global:Get-MarkerCommandPlaces {
    <#
      Pure: where in -Text the version marker is written - for each
      Set-ItemProperty ... IntuneAppCatalog\Apps\... -Name Version: the blocks
      around it (functions by name, if, loops, script blocks) and how many
      unconditional exits, returns or throws come before it at its own level.
      Test-PackageScriptEdit compares these, so the marker can't be switched
      off without changing its own line (commented out, put in an if, after
      an exit).
    #>
    param([string]$Text)
    $ast = [System.Management.Automation.Language.Parser]::ParseInput([string]$Text, [ref]$null, [ref]$null)
    $cmds = @($ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq 'Set-ItemProperty' -and $n.Extent.Text -match 'IntuneAppCatalog\\Apps\\' -and $n.Extent.Text -match '-Name\s+Version\b' }, $true))
    $places = foreach ($c in $cmds) {
        $path = New-Object System.Collections.Generic.List[string]
        $stmt = $c
        while ($stmt.Parent -and -not ($stmt.Parent -is [System.Management.Automation.Language.NamedBlockAst] -or $stmt.Parent -is [System.Management.Automation.Language.StatementBlockAst])) { $stmt = $stmt.Parent }
        $n = $c.Parent
        while ($n) {
            if ($n -is [System.Management.Automation.Language.FunctionDefinitionAst]) { $path.Add('function ' + $n.Name) }
            elseif (-not ($n -is [System.Management.Automation.Language.PipelineAst] -or $n -is [System.Management.Automation.Language.NamedBlockAst] -or $n -is [System.Management.Automation.Language.StatementBlockAst])) { $path.Add($n.GetType().Name) }
            $n = $n.Parent
        }
        $before = 0
        if ($stmt.Parent) {
            foreach ($s in @($stmt.Parent.Statements)) {
                if ([object]::ReferenceEquals($s, $stmt)) { break }
                if ($s -is [System.Management.Automation.Language.ReturnStatementAst] -or $s -is [System.Management.Automation.Language.ExitStatementAst] -or $s -is [System.Management.Automation.Language.ThrowStatementAst] -or $s -is [System.Management.Automation.Language.BreakStatementAst] -or $s -is [System.Management.Automation.Language.ContinueStatementAst]) { $before++ }
            }
        }
        "$($path -join '/')|$before"
    }
    return @(@($places) | Sort-Object)
}

function Global:Test-PackageScriptEdit {
    <#
      Pure: whether -New may replace -Old - @{ Ok; Error; Errors }. It must
      parse as PowerShell (Errors: @{ line; column; message }, one-based) and
      keep the locked lines of -Old (Get-PackageScriptLockedLines) unchanged
      and in their order.
    #>
    param([string]$Old, [string]$New)
    if (([string]$New).Length -gt 262144) { return @{ Ok = $false; Error = 'The script is too long (256 KB at most).'; Errors = @() } }
    # A lone carriage return is a line break to PowerShell but not to the line checks below.
    if ([string]$New -match "`r(?!`n)") { return @{ Ok = $false; Error = 'The script has a line break the editor doesn''t write (a carriage return on its own) - take it out.'; Errors = @() } }
    $errs = $null
    [void][System.Management.Automation.Language.Parser]::ParseInput([string]$New, [ref]$null, [ref]$errs)
    $list = @(foreach ($e in @($errs)) { if ($e) { [ordered]@{ line = $e.Extent.StartLineNumber; column = $e.Extent.StartColumnNumber; message = $e.Message } } })
    if ($list.Count) { return @{ Ok = $false; Error = "It doesn't parse: $($list[0].message) (line $($list[0].line))."; Errors = $list } }
    $oldLines = ([string]$Old) -split "`r?`n"; $newLines = ([string]$New) -split "`r?`n"
    $want = @(foreach ($i in (Get-PackageScriptLockedLines $Old)) { $oldLines[$i] })
    $have = @(foreach ($i in (Get-PackageScriptLockedLines $New)) { $newLines[$i] })
    if (($want -join "`n") -cne ($have -join "`n")) { return @{ Ok = $false; Error = "The locked lines (the version marker the detection rule reads) must stay as they are."; Errors = @() } }
    # The lines alone aren't enough: the marker must still run where it ran (not commented out, in an if, after an exit).
    $was = @(Get-MarkerCommandPlaces $Old)
    if ($was.Count -and (($was -join "`n") -cne (@(Get-MarkerCommandPlaces $New) -join "`n"))) { return @{ Ok = $false; Error = 'The version marker must still run as it did - not commented out, inside a condition or a block of its own, or after an exit, return or throw.'; Errors = @() } }
    return @{ Ok = $true; Error = ''; Errors = @() }
}


function Global:Get-ExpectedInstallRows {
    <#
      Pure (2.38.9): who the app's groups target but Intune's install status report doesn't list yet - a device that
      hasn't checked in and tried the app, or a user with no device reporting. -Members: @(@{ Kind = 'device'|'user';
      Name; Upn; Group; Intent }) from the groups' members (excluded groups' members already taken out). A device is
      matched by its name, a user by UPN (else name) - case-insensitive. One row each, its groups joined.
    #>
    param($ReportRows, $Members)
    $devices = @{}; $users = @{}
    foreach ($r in @($ReportRows)) {
        if (-not $r) { continue }
        if ([string]$r.DeviceName) { $devices[([string]$r.DeviceName).ToLowerInvariant()] = $true }
        if ([string]$r.UserName) { $users[([string]$r.UserName).ToLowerInvariant()] = $true }
    }
    $out = [ordered]@{}
    foreach ($m in @($Members)) {
        if (-not $m) { continue }
        $kind = [string]$m.Kind
        $key = if ($kind -eq 'user') { ([string]$(if ($m.Upn) { $m.Upn } else { $m.Name })).ToLowerInvariant() } else { ([string]$m.Name).ToLowerInvariant() }
        if (-not $key) { continue }
        if (($kind -eq 'user' -and ($users.ContainsKey($key) -or $users.ContainsKey(([string]$m.Name).ToLowerInvariant()))) -or ($kind -ne 'user' -and $devices.ContainsKey($key))) { continue }
        $where = "$($m.Group) ($($m.Intent))"
        $k = "$kind|$key"
        if ($out.Contains($k)) { if (@($out[$k].Groups) -notcontains $where) { $out[$k].Groups += $where } ; continue }
        $out[$k] = [ordered]@{ Kind = $kind; Name = [string]$m.Name; Upn = [string]$m.Upn; Groups = @($where) }
    }
    return @($out.Values)
}


function Global:ConvertFrom-StoreSearchResult {
    <#
      Pure (2.38.13): the Microsoft Store catalog's answer to a search (the service winget's msstore source asks -
      storeedgefd ... /manifestSearch) as rows @{ Name; Id; Publisher }. Only real Store product IDs (Test-StoreProductId)
      are kept - those Intune deploys as its own Store app type; the rest are dropped. Tolerant of the answer's shape:
      Data (or data) holding PackageIdentifier / PackageName / Publisher, as the service writes them.
    #>
    param($Answer)
    $data = @(if ($Answer) { if ($Answer.PSObject.Properties['Data']) { $Answer.Data } elseif ($Answer.PSObject.Properties['data']) { $Answer.data } })
    $seen = @{}
    return @(foreach ($d in $data) {
        if (-not $d) { continue }
        $id = ([string]$d.PackageIdentifier).Trim().ToUpperInvariant()
        if (-not (Test-StoreProductId $id) -or $seen.ContainsKey($id)) { continue }
        $seen[$id] = $true
        $name = ([string]$d.PackageName).Trim(); if (-not $name) { $name = $id }
        [ordered]@{ Name = $name; Id = $id; Publisher = ([string]$d.Publisher).Trim() }
    })
}

# ---------------------------------------------------------------- Microsoft 365 Apps (2.38.21)

function Global:Get-OfficeAppKeys {
    # Pure: the apps of Microsoft 365 Apps Intune can leave out (its excludedApps), with the names people know.
    return [ordered]@{ access = 'Access'; bing = 'Bing (search in the browser)'; excel = 'Excel'; groove = 'OneDrive for Business (Groove)'; infoPath = 'InfoPath'
        lync = 'Skype for Business'; oneDrive = 'OneDrive'; oneNote = 'OneNote'; outlook = 'Outlook'; powerPoint = 'PowerPoint'; publisher = 'Publisher (retired)'
        sharePointDesigner = 'SharePoint Designer'; teams = 'Teams'; word = 'Word' }
}

function Global:Get-OfficeProducts {
    # Pure (2.38.81): what Intune installs as well as Microsoft 365 Apps - Visio and Project are products of their own
    # (productIds), each needing its own licence. Not apps of the suite: before, "Visio" was a box among the apps left
    # out, and ticking it installed nothing (only Microsoft 365 Apps was ever sent as a product).
    return [ordered]@{ visio = @{ id = 'visioProRetail'; name = 'Visio' }; project = @{ id = 'projectProRetail'; name = 'Project' } }
}

function Global:Get-OfficeChannels {
    # Pure: Intune's update channels (officeUpdateChannel) - the value and its name.
    return [ordered]@{ current = 'Current Channel'; monthlyEnterprise = 'Monthly Enterprise Channel'; deferred = 'Semi-Annual Enterprise Channel'
        firstReleaseCurrent = 'Current Channel (Preview)'; firstReleaseDeferred = 'Semi-Annual Enterprise Channel (Preview)' }
}

function Global:Get-OfficeStarterId {
    # Pure: the starter set's ID for Microsoft 365 Apps - not a Winget ID (it has none); Add apps makes it Intune's own Office app.
    return 'Microsoft.365Apps.Intune'
}

function Global:Get-OfficeDefaultSettings {
    <#
      Pure: Microsoft 365 Apps as most organisations deploy it - Monthly Enterprise Channel (one update a month, on
      Patch Tuesday), 64-bit, the language of Windows, older Office removed first, no shared computer activation; left
      out: what is retired or replaced (Groove, Skype for Business, InfoPath, SharePoint Designer, Publisher, Bing) and
      no Visio or Project, which need licences of their own (2.38.23, 2.38.81).
    #>
    return [ordered]@{ channel = 'monthlyEnterprise'; architecture = 'x64'; locales = @(); excluded = @('bing', 'groove', 'infoPath', 'lync', 'publisher', 'sharePointDesigner')
        products = @(); sharedActivation = $false; removeOlder = $true; suite = 'enterprise' }
}

function Global:ConvertTo-OfficeSettings {
    # Pure: Microsoft 365 Apps' settings as the catalog keeps them - only known values; $null when -Raw isn't any.
    param($Raw)
    if (-not $Raw) { return $null }
    $get = { param($k) if ($Raw -is [System.Collections.IDictionary]) { if ($Raw.Contains($k)) { $Raw[$k] } } else { $Raw.$k } }
    # Whether a setting is there at all: an empty list ("no apps left out") is a choice, not a missing value (2.38.23) -
    # through & $get it came back as nothing, and the default exclusions returned.
    $has = { param($k) if ($Raw -is [System.Collections.IDictionary]) { $Raw.Contains($k) } else { [bool]$Raw.PSObject.Properties[$k] } }
    $d = Get-OfficeDefaultSettings
    $ch = "$(& $get 'channel')"; if (-not $ch -or -not (Get-OfficeChannels).Contains($ch)) { $ch = $d.channel }
    $arch = if ([string](& $get 'architecture') -eq 'x86') { 'x86' } else { 'x64' }
    $locales = @(@(& $get 'locales') | ForEach-Object { ([string]$_).Trim().ToLowerInvariant() } | Where-Object { $_ -match '^[a-z]{2,3}(-[a-z0-9]{2,8}){1,2}$' } | Select-Object -Unique -First 20)
    $keys = @((Get-OfficeAppKeys).Keys)
    # Not through if/else or & - both turn an empty list into nothing.
    $exRaw = $null; $exHas = & $has 'excluded'
    if ($Raw -is [System.Collections.IDictionary]) { if ($exHas) { $exRaw = $Raw['excluded'] } } elseif ($exHas) { $exRaw = $Raw.PSObject.Properties['excluded'].Value }
    [string[]]$excluded = @($d.excluded)
    if ($exHas -and $null -ne $exRaw) { [string[]]$excluded = @(@($exRaw) | ForEach-Object { $k = [string]$_; @($keys | Where-Object { $_ -ieq $k })[0] } | Where-Object { $_ } | Select-Object -Unique) }
    # Visio and Project as well (2.38.81) - only the known ones, in one order.
    $pRaw = @(@(& $get 'products') | ForEach-Object { [string]$_ })
    [string[]]$products = @(@((Get-OfficeProducts).Keys) | Where-Object { $k = $_; @($pRaw | Where-Object { $_ -ieq $k }).Count })
    $sa = & $get 'sharedActivation'; $ro = & $get 'removeOlder'
    # 2.79.7: Apps for business (Business Standard/Premium) or Apps for enterprise (E3/E5) - Office as the licence has it;
    # Access isn't part of Apps for business. Enterprise when not said (every catalog before).
    $suite = if ([string](& $get 'suite') -eq 'business') { 'business' } else { 'enterprise' }
    if ($suite -eq 'business' -and $excluded -notcontains 'access') { [string[]]$excluded = @(@($excluded) + 'access') }
    return [ordered]@{ channel = $ch; architecture = $arch; locales = $locales; excluded = $excluded; products = $products
        sharedActivation = [bool]$sa; removeOlder = $(if ($null -eq $ro) { $true } else { [bool]$ro }); suite = $suite }
}

function Global:ConvertFrom-OfficeSuiteApp {
    # Pure (2.38.23): Intune's Microsoft 365 Apps (officeSuiteApp, as Graph gives it) as the catalog's settings.
    param($App)
    if (-not $App) { return $null }
    $ex = $App.excludedApps
    $left = @(foreach ($k in (Get-OfficeAppKeys).Keys) { if ($ex -and $ex.$k -eq $true) { $k } })
    $pids = @(@($App.productIds) | ForEach-Object { [string]$_ }); $op = Get-OfficeProducts
    $prods = @(foreach ($k in $op.Keys) { if (@($pids | Where-Object { $_ -ieq $op[$k].id }).Count) { $k } })
    return (ConvertTo-OfficeSettings ([ordered]@{ channel = [string]$App.updateChannel; architecture = [string]$App.officePlatformArchitecture
                locales = @($App.localesToInstall); excluded = $left; products = $prods; sharedActivation = [bool]$App.useSharedComputerActivation
                removeOlder = [bool]$App.shouldUninstallOlderVersionsOfOffice; suite = $(if (@($pids | Where-Object { $_ -ieq 'o365BusinessRetail' }).Count) { 'business' } else { 'enterprise' }) }))
}

function Global:ConvertTo-OfficeSuiteBody {
    <#
      Pure: the Graph body for Intune's Microsoft 365 Apps (officeSuiteApp) from the catalog's settings - every app
      Intune knows in excludedApps (true = left out), the licence terms accepted for the users, no progress shown.
    #>
    param([string]$Name, [string]$Description, $Settings)
    $s = ConvertTo-OfficeSettings $Settings
    if (-not $s) { $s = Get-OfficeDefaultSettings }
    $excluded = [ordered]@{ '@odata.type' = 'microsoft.graph.excludedApps' }
    foreach ($k in (Get-OfficeAppKeys).Keys) { $excluded[$k] = [bool](@($s.excluded) -contains $k) }
    # Visio with its product only (2.38.81) - Intune's excludedApps has it too.
    $excluded['visio'] = -not (@($s.products) -contains 'visio')
    $op = Get-OfficeProducts
    $productIds = @($(if ($s.suite -eq 'business') { 'o365BusinessRetail' } else { 'o365ProPlusRetail' })) + @(foreach ($k in $op.Keys) { if (@($s.products) -contains $k) { $op[$k].id } })
    return [ordered]@{
        '@odata.type' = '#microsoft.graph.officeSuiteApp'
        displayName = $(if ($Name) { $Name } else { 'Microsoft 365 Apps' })
        description = $(if ($Description) { $Description } else { 'Microsoft 365 Apps for Windows' })
        publisher = 'Microsoft'
        productIds = $productIds
        excludedApps = $excluded
        useSharedComputerActivation = [bool]$s.sharedActivation
        updateChannel = [string]$s.channel
        officePlatformArchitecture = [string]$s.architecture
        localesToInstall = @($s.locales)
        installProgressDisplayLevel = 'none'
        shouldUninstallOlderVersionsOfOffice = [bool]$s.removeOlder
        autoAcceptEula = $true
        # Required by Intune (2.38.27: "A valid office default file format version must be selected") - Office Open
        # XML (.docx, .xlsx, .pptx), the format Intune's own Microsoft 365 Apps page picks.
        officeSuiteAppDefaultFileFormat = 'officeOpenXMLFormat'
    }
}

function Global:Get-OfficeSettingsDiff {
    <#
      Pure (2.38.54): only what differs between two Microsoft 365 Apps settings, in words - @{ Local; Remote } or $null.
      Checks showed both whole summaries, cut off after two lines, so the one app that differed (Bing) was hard to find.
      The same settings Get-OfficeSettingsSummary names (channel, bitness, languages, shared activation, the apps left out, Visio and Project).
    #>
    param($Local, $Remote)
    $l = ConvertTo-OfficeSettings $Local; $r = ConvertTo-OfficeSettings $Remote
    if (-not $l -or -not $r) { return $null }
    $loc = New-Object System.Collections.Generic.List[string]; $rem = New-Object System.Collections.Generic.List[string]
    $ch = Get-OfficeChannels
    $suiteName = { param($x) if ($x.suite -eq 'business') { 'Apps for business' } else { 'Apps for enterprise' } }
    if ($l.suite -ne $r.suite) { $loc.Add((& $suiteName $l)); $rem.Add((& $suiteName $r)) }
    if ($l.channel -ne $r.channel) { $loc.Add($ch[$l.channel]); $rem.Add($ch[$r.channel]) }
    if ($l.architecture -ne $r.architecture) { $loc.Add($(if ($l.architecture -eq 'x86') { '32-bit' } else { '64-bit' })); $rem.Add($(if ($r.architecture -eq 'x86') { '32-bit' } else { '64-bit' })) }
    $lang = { param($s) if (@($s.locales).Count) { 'languages ' + (@($s.locales) -join ', ') } else { "Windows' language" } }
    if ((@($l.locales | Sort-Object) -join ',') -ne (@($r.locales | Sort-Object) -join ',')) { $loc.Add((& $lang $l)); $rem.Add((& $lang $r)) }
    if ([bool]$l.sharedActivation -ne [bool]$r.sharedActivation) { $loc.Add($(if ($l.sharedActivation) { 'shared computer activation' } else { 'no shared computer activation' })); $rem.Add($(if ($r.sharedActivation) { 'shared computer activation' } else { 'no shared computer activation' })) }
    $names = Get-OfficeAppKeys
    $onlyL = @($names.Keys | Where-Object { @($l.excluded) -contains $_ -and @($r.excluded) -notcontains $_ })
    $onlyR = @($names.Keys | Where-Object { @($r.excluded) -contains $_ -and @($l.excluded) -notcontains $_ })
    if ($onlyL.Count) { $t = ($onlyL | ForEach-Object { $names[$_] }) -join ', '; $loc.Add("leaves out $t"); $rem.Add("installs $t") }
    if ($onlyR.Count) { $t = ($onlyR | ForEach-Object { $names[$_] }) -join ', '; $loc.Add("installs $t"); $rem.Add("leaves out $t") }
    $op = Get-OfficeProducts
    foreach ($k in $op.Keys) {
        $inL = @($l.products) -contains $k; $inR = @($r.products) -contains $k
        if ($inL -ne $inR) { $loc.Add($(if ($inL) { "with $($op[$k].name)" } else { "without $($op[$k].name)" })); $rem.Add($(if ($inR) { "with $($op[$k].name)" } else { "without $($op[$k].name)" })) }
    }
    if (-not $loc.Count) { return $null }
    return @{ Local = ($loc -join '; '); Remote = ($rem -join '; ') }
}

function Global:Get-OfficeSettingsSummary {
    # Pure: the settings in one line, as people read them ("Monthly Enterprise Channel, 64-bit, Windows' language; without Groove, ...").
    param($Settings)
    $s = ConvertTo-OfficeSettings $Settings; if (-not $s) { return '' }
    $names = Get-OfficeAppKeys
    $lang = if (@($s.locales).Count) { (@($s.locales) -join ', ') } else { "Windows' language" }
    # Apps for business said (2.79.7); enterprise, as every catalog had it before, not - its summary (what was sent) stays the same.
    $parts = @(@($(if ($s.suite -eq 'business') { 'Apps for business' })) + @((Get-OfficeChannels)[$s.channel], $(if ($s.architecture -eq 'x86') { '32-bit' } else { '64-bit' }), $lang) | Where-Object { $_ })
    if ($s.sharedActivation) { $parts += 'shared computer activation' }
    $txt = $parts -join ', '
    # In one order (2.38.54) - the same apps picked in another order, or read from Intune, read the same.
    if (@($s.excluded).Count) { $txt += '; without ' + ((@($names.Keys | Where-Object { @($s.excluded) -contains $_ }) | ForEach-Object { $names[$_] }) -join ', ') }
    $op = Get-OfficeProducts
    if (@($s.products).Count) { $txt += '; with ' + ((@($op.Keys | Where-Object { @($s.products) -contains $_ }) | ForEach-Object { $op[$_].name }) -join ', ') }
    return $txt
}

# ---------------------------------------------------------------- winget apps delivered as a package (2.58.0)
# A Winget app with managed updates can be delivered two ways: "winget" (as before: the device runs winget, which
# downloads the installer from the vendor) or "package" (the catalog downloads the installer winget's manifest names,
# checks it against the manifest's SHA256 and puts it into the app's Intune package - the device installs from there,
# without winget and without the vendor's site). The catalog keeps its winget commands either way; only what is sent
# differs, so an app switches back and forth with one setting.

function Global:ConvertFrom-SimpleYaml {
    <#
      Pure: the block YAML winget's manifests are written in, as hashtables and arrays - maps (key: value), lists
      (- item, also at the same indent as their key, as winget writes them), lists of maps, quoted and plain
      scalars, comments. Not flow style ([a, b] stays text, except an empty []), not anchors or multi-line strings
      (a | or > value is read as its following lines joined) - a winget manifest doesn't need them.
    #>
    param([string]$Text)
    $lines = New-Object System.Collections.Generic.List[object]
    foreach ($raw in ($Text -replace "`r", '' -split "`n")) {
        if ($raw -match '^\s*(#|$)' -or $raw -match '^(---|\.\.\.)\s*$') { continue }
        $indent = $raw.Length - $raw.TrimStart(' ').Length
        $lines.Add([pscustomobject]@{ Indent = $indent; Text = $raw.Substring($indent) })
    }
    $scalar = {
        param([string]$v)
        $v = $v.Trim()
        if ($v -eq '[]') { return , @() }
        if ($v.Length -ge 2 -and $v[0] -eq "'" ) { $end = $v.LastIndexOf("'"); if ($end -gt 0) { return $v.Substring(1, $end - 1).Replace("''", "'") } }
        if ($v.Length -ge 2 -and $v[0] -eq '"') { $end = $v.LastIndexOf('"'); if ($end -gt 0) { return ($v.Substring(1, $end - 1) -replace '\\"', '"' -replace '\\\\', '\') } }
        # A comment after a plain value: " #" (a # inside a URL has no space before it).
        $c = $v.IndexOf(' #'); if ($c -ge 0) { $v = $v.Substring(0, $c).TrimEnd() }
        return $v
    }
    # The read position, shared by the nested calls below (a plain variable would be copied into each one's scope).
    $st = @{ pos = 0 }
    $isItem = { param($l) $l.Text.StartsWith('- ') -or $l.Text -eq '-' }
    $parse = $null
    $parse = {
        param([int]$Indent)
        if ($st.pos -ge $lines.Count) { return $null }
        if (& $isItem $lines[$st.pos]) {
            $list = New-Object System.Collections.Generic.List[object]
            while ($st.pos -lt $lines.Count -and $lines[$st.pos].Indent -eq $Indent -and (& $isItem $lines[$st.pos])) {
                $rest = if ($lines[$st.pos].Text.Length -gt 2) { $lines[$st.pos].Text.Substring(2) } else { '' }
                # An anchor on the item ("- &o0", as a few manifests have) names it - the item itself is what follows.
                $rest = $rest -replace '^&\S+\s*', ''
                if ($rest -match '^[^''"\s][^:]*:(\s|$)') {
                    # A map as the item: its first key on the dash's line - read as if the dash were a space.
                    $lines[$st.pos] = [pscustomobject]@{ Indent = $Indent + 2; Text = $rest }
                    $list.Add((& $parse ($Indent + 2)))
                }
                elseif (-not $rest.Trim()) { $st.pos++; if ($st.pos -lt $lines.Count -and $lines[$st.pos].Indent -gt $Indent) { $list.Add((& $parse $lines[$st.pos].Indent)) } else { $list.Add($null) } }
                else { $list.Add((& $scalar $rest)); $st.pos++ }
            }
            return , $list.ToArray()
        }
        $map = [ordered]@{}
        while ($st.pos -lt $lines.Count -and $lines[$st.pos].Indent -eq $Indent -and -not (& $isItem $lines[$st.pos])) {
            $t = $lines[$st.pos].Text
            $i = $t.IndexOf(':')
            if ($i -lt 1) { $st.pos++; continue }
            $key = [string](& $scalar $t.Substring(0, $i))
            $val = $t.Substring($i + 1)
            $st.pos++
            if ($val.Trim() -in '|', '>', '|-', '>-') {
                $parts = @(); while ($st.pos -lt $lines.Count -and $lines[$st.pos].Indent -gt $Indent) { $parts += $lines[$st.pos].Text; $st.pos++ }
                $map[$key] = ($parts -join $(if ($val.Trim().StartsWith('|')) { "`n" } else { ' ' })); continue
            }
            if ($val.Trim()) {
                # A value wrapped onto more-indented lines (a long plain or quoted value): those lines are part of it.
                while ($st.pos -lt $lines.Count -and $lines[$st.pos].Indent -gt $Indent) { $val += ' ' + $lines[$st.pos].Text; $st.pos++ }
                $map[$key] = (& $scalar $val); continue
            }
            $next = if ($st.pos -lt $lines.Count) { $lines[$st.pos] } else { $null }
            if ($next -and ($next.Indent -gt $Indent -or ($next.Indent -eq $Indent -and (& $isItem $next)))) { $map[$key] = (& $parse $next.Indent) }
            else { $map[$key] = $null }
        }
        return $map
    }
    if (-not $lines.Count) { return [ordered]@{} }
    $doc = & $parse $lines[0].Indent
    # A line left unread means a shape this reader doesn't know - better no answer than one with parts missing.
    if ($st.pos -lt $lines.Count) { throw "Couldn't read line '$($lines[$st.pos].Text)' of the manifest." }
    return $doc
}

function Global:Get-WingetManifestUrlPath {
    <#
      Pure: where an ID's installer manifest is in winget's community repository (microsoft/winget-pkgs):
      manifests/<first letter>/<ID's parts as folders>/<version>/<ID>.installer.yaml - and, for the older
      one-file manifests, <ID>.yaml in the same folder. $null for an ID or version that couldn't be one.
    #>
    param([string]$WingetId, [string]$Version)
    if ($WingetId -notmatch '^[A-Za-z0-9][A-Za-z0-9._+-]{0,127}$' -or $WingetId -notmatch '\.' -or -not (Test-ReleaseVersionText $Version)) { return $null }
    $folder = 'manifests/' + $WingetId.Substring(0, 1).ToLowerInvariant() + '/' + ($WingetId -split '\.' -join '/') + '/' + $Version
    return [ordered]@{ installer = "$folder/$WingetId.installer.yaml"; singleton = "$folder/$WingetId.yaml" }
}

function Global:Get-WebAppDeliveryArchitecture {
    # Pure: the architecture a package is made for: the app's, x64 when it has x64 or none said.
    param($App)
    # Kept as one text with commas ("x64,arm64") - each part counts.
    $arch = @($(if ($App.metadata) { @($App.metadata.architecture) }) | ForEach-Object { ([string]$_).ToLowerInvariant() -split '[,;\s]+' } | Where-Object { $_ })
    if (-not $arch.Count -or $arch -contains 'x64') { return 'x64' }
    if ($arch -contains 'arm64') { return 'arm64' }
    return 'x86'
}

function Global:Select-WingetManifestInstaller {
    <#
      Pure: the installer of a winget manifest (ConvertFrom-SimpleYaml) a device gets - for -Architecture (x64:
      x64, then neutral, then x86), installed for the device (machine scope, or none said) rather than for one
      user, with the manifest's top-level values (type, scope, switches, success codes, dependencies...) under the
      installer's own. $null when there is none for the architecture.
    #>
    param($Manifest, [string]$Architecture = 'x64')
    if (-not $Manifest) { return $null }
    $inherit = 'InstallerType', 'NestedInstallerType', 'NestedInstallerFiles', 'Scope', 'InstallerSwitches', 'InstallerSuccessCodes', 'Dependencies', 'ElevationRequirement', 'ProductCode', 'InstallerLocale', 'UpgradeBehavior', 'Platform', 'MinimumOSVersion'
    $all = foreach ($i in @($Manifest['Installers'])) {
        if (-not ($i -is [System.Collections.IDictionary])) { continue }
        $m = [ordered]@{}
        foreach ($k in $inherit) { if ($null -ne $Manifest[$k]) { $m[$k] = $Manifest[$k] } }
        foreach ($k in $i.Keys) {
            # Switches merge (an installer may only add Custom): the installer's own win where both have one.
            if ($k -eq 'InstallerSwitches' -and $m['InstallerSwitches'] -is [System.Collections.IDictionary] -and $i[$k] -is [System.Collections.IDictionary]) { $s = [ordered]@{}; foreach ($x in $m[$k].Keys) { $s[$x] = $m[$k][$x] }; foreach ($x in $i[$k].Keys) { $s[$x] = $i[$k][$x] }; $m[$k] = $s }
            else { $m[$k] = $i[$k] }
        }
        $m
    }
    $order = if ($Architecture -eq 'x86') { @('x86', 'neutral') } elseif ($Architecture -eq 'arm64') { @('arm64', 'x64', 'neutral', 'x86') } else { @('x64', 'neutral', 'x86') }
    foreach ($arch in $order) {
        $cands = @($all | Where-Object { ([string]$_['Architecture']).ToLowerInvariant() -eq $arch })
        if (-not $cands.Count) { continue }
        # For the device first, then no scope said; one only for a user comes last (Get-WingetPackageDelivery refuses it).
        # Within the best scope there is, English or no locale first - the others are the same version in another language.
        foreach ($scope in 'machine', '', 'user') {
            $pick = @($cands | Where-Object { [string]$_['Scope'] -eq $scope })
            if (-not $pick.Count) { continue }
            $loc = @($pick | Where-Object { -not [string]$_['InstallerLocale'] -or [string]$_['InstallerLocale'] -like 'en*' })
            return $(if ($loc.Count) { $loc[0] } else { $pick[0] })
        }
        return $cands[0]
    }
    return $null
}

function Global:Get-WingetPackageDelivery {
    <#
      Pure: whether an installer (Select-WingetManifestInstaller) can go into a package - and how it is run there.
      @{ ok; reason; type; file; program; arguments; sha256; url; successCodes }. Types: msi and wix (msiexec /i
      /qn), inno, nullsoft, burn (their known silent switches) and exe with the manifest's own Silent switch.
      Not: zip, portable, msix/appx, an installer only for one user, one that needs other packages or Windows
      features first, one that may not run elevated, a link that isn't https or a SHA256 that isn't one.
    #>
    # -Covered (2.75.1): the winget IDs the app's dependencies in Intune install first - a package that needs one of them
    # can go as a package all the same (IrfanView PlugIns: IrfanView is its dependency in the catalog).
    param($Installer, [string]$WingetId, [string]$Version, [string[]]$Covered = @())
    $no = { param([string]$r) return [ordered]@{ ok = $false; reason = $r } }
    if (-not $Installer) { return (& $no "winget's manifest has no installer for this architecture.") }
    $type = ([string]$Installer['InstallerType']).ToLowerInvariant()
    if ($type -eq 'zip') { return (& $no "The installer is a .zip ($(([string]$Installer['NestedInstallerType']))) - winget unpacks it on the device; that isn't packed here. It stays with winget.") }
    if ($type -in 'portable', 'msix', 'appx', 'pwa') { return (& $no "The installer is a $type package - it stays with winget.") }
    if ($type -notin 'msi', 'wix', 'inno', 'nullsoft', 'burn', 'exe') { return (& $no "The manifest doesn't say what kind of installer it is$(if ($type) { " ('$type')" }) - it stays with winget.") }
    if ([string]$Installer['Scope'] -eq 'user') { return (& $no 'winget only has an installer for one user, not for the device.') }
    if ([string]$Installer['ElevationRequirement'] -eq 'elevationProhibited') { return (& $no 'The installer may not run as administrator - Intune installs as SYSTEM.') }
    $dep = $Installer['Dependencies']
    if ($dep -is [System.Collections.IDictionary]) {
        $pk = @(@($dep['PackageDependencies']) | ForEach-Object { if ($_ -is [System.Collections.IDictionary]) { [string]$_['PackageIdentifier'] } else { [string]$_ } } | Where-Object { $_ })
        $cov = @($Covered | Where-Object { $_ } | ForEach-Object { ([string]$_).ToLowerInvariant() })
        # Windows' own app frameworks (2.79.2: HP Support Assistant needs Microsoft.VCLibs.14): on every Windows 10/11 PC
        # already - Store apps and winget itself use them; not something to add to the catalog first.
        $builtIn = 'microsoft.vclibs.14', 'microsoft.vclibs.desktop.14', 'microsoft.vclibs.140.00', 'microsoft.vclibs.140.00.uwpdesktop'
        $pk = @($pk | Where-Object { $cov -notcontains $_.ToLowerInvariant() -and $builtIn -notcontains $_.ToLowerInvariant() })
        if ($pk.Count) { return (& $no "It needs $($pk -join ', ') installed first - winget does that on the device, a package doesn't. Add $(if ($pk.Count -eq 1) { 'it' } else { 'them' }) to the catalog as $(if ($pk.Count -eq 1) { 'a dependency' } else { 'dependencies' }) of this app (editor > Dependencies) - then it can go as a package.") }
        # Counted as items (2.75.1): @($null).Count is 1 - every manifest with a dependency read as needing Windows features.
        if (@($dep['WindowsFeatures'] | Where-Object { $_ }).Count -or @($dep['WindowsLibraries'] | Where-Object { $_ }).Count -or @($dep['ExternalDependencies'] | Where-Object { $_ }).Count) { return (& $no 'It needs Windows features or other software first - it stays with winget.') }
    }
    $url = [string]$Installer['InstallerUrl']
    if ($url -notmatch '^https://[^\s"''<>]+$') { return (& $no "The manifest's installer link isn't an https address.") }
    $sha = ([string]$Installer['InstallerSha256']).ToUpperInvariant()
    if ($sha -notmatch '^[0-9A-F]{64}$') { return (& $no "The manifest has no SHA256 for the installer, so a download couldn't be checked.") }
    $sw = $Installer['InstallerSwitches']; $silent = ''; $custom = ''
    if ($sw -is [System.Collections.IDictionary]) { $silent = [string]$sw['Silent']; $custom = [string]$sw['Custom'] }
    $msi = $type -in 'msi', 'wix'
    $default = @{ inno = '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP-'; nullsoft = '/S'; burn = '/quiet /norestart' }[$type]
    if ($type -eq 'exe' -and -not $silent) { return (& $no "The installer is an .exe whose manifest gives no switch for a silent install - it stays with winget.") }
    # The file's name: the link's last part when it is a plain file name with the right ending, else installer.msi/.exe.
    $ext = if ($msi) { '.msi' } else { '.exe' }
    $leaf = [Uri]::UnescapeDataString(([Uri]$url).AbsolutePath.Split('/')[-1])
    $file = if ($leaf -match '^[A-Za-z0-9._-]{1,100}$' -and $leaf.ToLowerInvariant().EndsWith($ext)) { $leaf } else { "installer$ext" }
    # An .msi: msiexec's own quiet switches and the manifest's Custom properties only - a Silent switch given for the
    # manifest's .exe installers (/S) is inherited here too, and msiexec refuses what it doesn't know.
    $switches = if ($msi) { (@('/qn', '/norestart', $custom) | Where-Object { $_ }) -join ' ' }
        else { (@($(if ($silent) { $silent } else { $default }), $custom) | Where-Object { $_ }) -join ' ' }
    # Switches go to the installer as its arguments: one line, no characters that would break the script's quoting.
    if ($switches -match "[`r`n``]" -or $switches.Length -gt 600) { return (& $no "The manifest's switches can't be passed on safely - it stays with winget.") }
    $codes = @(@($Installer['InstallerSuccessCodes']) | Where-Object { "$_" -match '^-?\d{1,10}$' } | ForEach-Object { [long]"$_" } | Where-Object { $_ -notin 0, 1641, 3010, 1707 })
    return [ordered]@{ ok = $true; reason = ''; type = $type; file = $file; program = $(if ($msi) { 'msiexec' } else { 'installer' }); arguments = $switches; sha256 = $sha; url = $url
        successCodes = @($codes); productCode = [string]$Installer['ProductCode']; wingetId = $WingetId; version = $Version }
}

function Global:Get-WingetPackageInstallCommand {
    # Pure: the install command of a Winget app sent as a package - always the same; what it installs is in its script.
    return '%SystemRoot%\sysnative\WindowsPowerShell\v1.0\powershell.exe -ExecutionPolicy Bypass -NoProfile -File Install-WingetPackage.ps1'
}

function Global:Get-WingetPackageScript {
    <#
      Pure: Install-WingetPackage.ps1 - the script in the package that installs -Delivery (Get-WingetPackageDelivery):
      it checks the installer against the SHA256 it was packed with, runs it silently (an .msi through msiexec), takes
      the manifest's other success codes as 0 and passes every other exit code on (3010 and 1641 are Intune's restart
      codes). Logs to IntuneAppCatalog-<ID>.log in the Intune agent's log folder.
    #>
    param($Delivery)
    $q = { param($t) "'" + ([string]$t).Replace("'", "''").Replace([string][char]0x2018, "''").Replace([string][char]0x2019, "''").Replace([string][char]0x201A, "''").Replace([string][char]0x201B, "''") + "'" }
    $logName = 'IntuneAppCatalog-' + (([string]$Delivery.wingetId) -replace '[^A-Za-z0-9._-]', '') + '.log'
    # Restart codes stay as they are - Intune reads 3010/1641 as "installed, restart" (soft/hard).
    $sc = @(@($Delivery.successCodes) | Where-Object { "$_" -match '^-?\d{1,10}$' -and [long]"$_" -notin 0, 1641, 3010, 1707 } | ForEach-Object { [string][long]"$_" })
    $codes = '@(' + ($sc -join ', ') + ')'
    $run = if ($Delivery.program -eq 'msiexec') { "`$exe = Join-Path `$env:SystemRoot 'System32\msiexec.exe'; `$argLine = '/i `"' + `$file + '`" ' + $(& $q $Delivery.arguments)" }
        else { "`$exe = `$file; `$argLine = $(& $q $Delivery.arguments)" }
    return @"
# Intune App Catalog: $(([string]$Delivery.wingetId) -replace '[^A-Za-z0-9._+-]', '') $(([string]$Delivery.version) -replace '[^A-Za-z0-9._+-]', '') - the installer winget's manifest names, packed with
# this script after its SHA256 was checked against the manifest. Installs it silently; no winget on the device.
`$ErrorActionPreference = 'Stop'
`$log = Join-Path `$env:ProgramData 'Microsoft\IntuneManagementExtension\Logs\$logName'
function Write-PackageLog([string]`$Text) { try { Add-Content -LiteralPath `$log -Value ('{0} {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), `$Text) -Encoding UTF8 } catch { `$null = `$_ } }
`$file = Join-Path `$PSScriptRoot $(& $q $Delivery.file)
if (-not (Test-Path -LiteralPath `$file)) { Write-PackageLog 'Failed: the installer is not in the package.'; exit 2 }
if ((Get-FileHash -LiteralPath `$file -Algorithm SHA256).Hash -ne $(& $q $Delivery.sha256)) { Write-PackageLog 'Failed: the installer is not the one that was packed (SHA256) - not run.'; exit 1 }
$run
Write-PackageLog "Installing: `$exe `$argLine"
# Not -Wait (sweep 2.65.5): it waits for every process the installer starts too - an app it starts afterwards kept the
# script running until Intune stopped it. 55 minutes for the installer itself, then 1460 (timeout).
try { `$p = Start-Process -FilePath `$exe -ArgumentList `$argLine -PassThru -WindowStyle Hidden; `$null = `$p.Handle } catch { Write-PackageLog "Failed to start the installer: `$(`$_.Exception.Message)"; exit 1 }
if (-not `$p.WaitForExit(55 * 60000)) { try { `$p.Kill() } catch { `$null = `$_ }; Write-PackageLog 'Failed: the installer was still running after 55 minutes - stopped.'; exit 1460 }
`$code = [int]`$p.ExitCode
if ($codes -contains `$code) { Write-PackageLog "Exit code `$code is one of the installer's success codes - reported as 0."; `$code = 0 }
Write-PackageLog "Finished with exit code `$code."
exit `$code
"@
}

# ---------------------------------------------------------------- 2.80.28: known problems, send check, vulnerabilities, credentials

function Global:Get-PackageIssueKey {
    # Pure (2.80.28): the key an app's known problems are kept under - its winget package (every app with it shares them), else its name.
    param($App)
    if (-not $App) { return '' }
    $w = [string]$App.wingetId
    if ($w) { return 'winget:' + $w.ToLowerInvariant() }
    return 'app:' + ([string]$App.appName).ToLowerInvariant()
}

function Global:Add-PackageIssue {
    <#
      Pure (2.80.28): -Store (key -> entries) with one problem added: the same kind and version once (its newest text
      and time kept), entries older than 365 days dropped, at most 20 per key. Kinds: held (a release's pilot held for
      failed installs), withdrawn, rolledback, detection (installed but not detected). Returns the store.
    #>
    param([hashtable]$Store, [string]$Key, [string]$Kind, [string]$Version, [string]$Text, [datetime]$Now)
    if (-not $Store) { $Store = @{} }
    if (-not $Key -or -not $Kind) { return $Store }
    $keep = @(@($Store[$Key]) | Where-Object {
            $_ -and -not ([string]$_.kind -eq $Kind -and [string]$_.version -eq $Version) -and
            $(try { ($Now.ToUniversalTime() - ([datetime]::Parse([string]$_.at, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind)).ToUniversalTime()).TotalDays -le 365 } catch { $false }) })
    $t = ([string]$Text).Trim(); if ($t.Length -gt 400) { $t = $t.Substring(0, 397) + '...' }
    $keep += [ordered]@{ kind = $Kind; version = [string]$Version; text = $t; at = $Now.ToUniversalTime().ToString('o') }
    $Store[$Key] = @($keep | Select-Object -Last 20)
    return $Store
}

function Global:Get-PackageIssueSummary {
    <#
      Pure (2.80.28): what went wrong with a package here before - @{ Count; Text; Last } ('' Text when nothing in the
      last 365 days). "Before here: withdrawn 1x (2.3), held in pilot 2x (2.1, 2.2). Last (2024-05-01): ..."
    #>
    param($Entries, [datetime]$Now)
    $recent = @(@($Entries) | Where-Object { $_ -and [string]$_.kind } | ForEach-Object {
            $at = $null; try { $at = [datetime]::Parse([string]$_.at, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind) } catch { }
            if ($at -and ($Now.ToUniversalTime() - $at.ToUniversalTime()).TotalDays -le 365) { [pscustomobject]@{ kind = [string]$_.kind; version = [string]$_.version; text = [string]$_.text; at = $at } } } | Sort-Object at)
    if (-not $recent.Count) { return @{ Count = 0; Text = ''; Last = $null } }
    $words = [ordered]@{ withdrawn = 'withdrawn'; rolledback = 'rolled back'; held = 'held in pilot'; detection = 'not detected after install' }
    $parts = foreach ($k in $words.Keys) {
        $hit = @($recent | Where-Object { $_.kind -eq $k })
        if ($hit.Count) { $v = @($hit | ForEach-Object { $_.version } | Where-Object { $_ } | Select-Object -Unique); "$($words[$k]) $($hit.Count)x$(if ($v.Count) { " ($($v -join ', '))" })" }
    }
    $last = $recent[-1]
    return @{ Count = $recent.Count; Text = "Before here: $(@($parts) -join ', '). Last ($($last.at.ToString('yyyy-MM-dd'))): $($last.text)"; Last = $last }
}

function Global:Get-SilentInstallWarning {
    <#
      Pure (2.80.28): whether an own package's install command may wait for a person ('' when it looks silent). An
      msiexec without /q, or a setup .exe without a silent switch that installers commonly take: Intune runs it
      without a desktop, so a window that waits makes the install time out (0x87D300C9 after 60 minutes).
    #>
    param([string]$Command, [string]$SetupFile)
    $c = ([string]$Command).Trim()
    if (-not $c) { return 'It has no install command.' }
    if ($c -match '(?i)\.ps1\b|powershell(\.exe)?\b|pwsh\b|\.cmd\b|\.bat\b|cmd(\.exe)?\s+/c|wscript|cscript') { return '' }
    if ($c -match '(?i)\bmsiexec(\.exe)?\b') {
        if ($c -match '(?i)(^|\s)[/-]q(n|b|r|f)?[+-]?!?(\s|$)|(^|\s)[/-]quiet(\s|$)|(^|\s)[/-]passive(\s|$)') { return '' }
        return 'Its msiexec command has no /qn (or /quiet) - the installer window waits for a click that never comes on a device without anyone signed in.'
    }
    $exe = ([string]$SetupFile -match '(?i)\.exe$') -or ($c -match '(?i)\.exe\b')
    if (-not $exe) { return '' }
    if ($c -match '(?i)(^|\s|")(/|-{1,2})(s|q|qn|qb|qb-|silent|verysilent|veryquiet|quiet|passive|unattended|exenoui|sall)(\s|$|=|")|--mode\s+unattended') { return '' }
    return "Its install command has no silent switch that installers commonly take (/S, /silent, /verysilent, /quiet, /qn, --silent) - check the vendor's switches: a window that waits makes the install time out on devices."
}

function Global:Get-AppSendCheck {
    <#
      Pure (2.80.28): one app's check before it is sent or released - @{ Level = ok|warn|err; Items = @(@{ level; text; fix }) ;
      Checked }. -Facts: what the server looked up (all optional): Detection (Test-VersionDetectionRule's text for a managed
      own package), Preflight (Get-ReleasePreflight's lines), Silent (Get-SilentInstallWarning), Restart
      (deviceRestartBehavior), Scope (Get-WebNoMachineScope), Cycle (Find-DependencyCycle), Issues (Get-PackageIssueSummary's
      text), Cves (@{ Count; Max; Ids }), CveCpe (the product looked up, or '' when it isn't), Stale (files changed since the
      package was built), NoGroups, Kind (winget, store, office, package, script).
    #>
    param($Facts)
    $items = New-Object System.Collections.Generic.List[object]
    $add = { param($l, $t, $f) $items.Add([ordered]@{ level = $l; text = $t; fix = [string]$f }) }
    $checked = New-Object System.Collections.Generic.List[string]
    $kind = [string]$Facts.Kind
    if ($kind -in 'package', 'script', 'winget') {
        $checked.Add('detection')
        if ([string]$Facts.Detection) { & $add 'warn' ([string]$Facts.Detection) 'edit' }
        foreach ($p in @($Facts.Preflight | Where-Object { $_ })) { & $add 'warn' ([string]$p) 'edit' }
    }
    if ($kind -eq 'package') {
        $checked.Add('silent install')
        if ([string]$Facts.Silent) { & $add 'warn' ([string]$Facts.Silent) 'edit' }
        if ($Facts.Stale) { & $add 'warn' 'Its files changed since the package was built - build it again before sending.' 'build' }
    }
    if ($kind -in 'package', 'script', 'winget') {
        $checked.Add('restart')
        if ([string]$Facts.Restart -eq 'force') { & $add 'warn' 'It restarts devices without asking after the install (Device restart behavior: force) - people can lose unsaved work.' 'edit' }
        elseif ([string]$Facts.Restart -eq 'allow') { & $add 'info' 'Devices may restart after the install when the installer asks for it (Device restart behavior: allow).' 'edit' }
    }
    # Its install scope (2.80.29: the nightly run's check) - not said as checked before a nightly run looked.
    if ($kind -eq 'winget' -and -not $Facts.NoScopeCheck) {
        $checked.Add('install scope')
        if ([string]$Facts.Scope) { & $add 'err' ([string]$Facts.Scope) 'delivery' }
    }
    $checked.Add('dependencies')
    if ([string]$Facts.Cycle) { & $add 'err' "Its dependencies go round in a circle ($($Facts.Cycle)) - Intune refuses it." 'edit' }
    $checked.Add('known problems')
    if ([string]$Facts.Issues) { & $add 'warn' ([string]$Facts.Issues) '' }
    if ($Facts.Cves) {
        $checked.Add('vulnerabilities')
        $n = [int]$Facts.Cves.Count
        if ($n) {
            $max = [double]$Facts.Cves.Max
            & $add $(if ($max -ge 7) { 'err' } else { 'warn' }) "$n known vulnerabilit$(if ($n -eq 1) { 'y' } else { 'ies' }) in this version (highest CVSS $max): $(@($Facts.Cves.Ids | Select-Object -First 5) -join ', ')$(if ($n -gt 5) { ', ...' }) - a newer version may fix $(if ($n -eq 1) { 'it' } else { 'them' })." 'cve'
        }
    }
    if ($Facts.NoGroups) { & $add 'info' 'No group gets it yet - sending it makes it ready in Intune, nobody installs it.' 'groups' }
    $rank = @{ ok = 0; info = 0; warn = 1; err = 2 }
    $worst = 0; foreach ($i in $items) { if ($rank[$i.level] -gt $worst) { $worst = $rank[$i.level] } }
    return @{ Level = @('ok', 'warn', 'err')[$worst]; Items = $items.ToArray(); Checked = $checked.ToArray() }
}

function Global:Get-CpeProduct {
    <#
      Pure (2.80.28): the vendor:product an app's vulnerabilities are looked up by in the NVD - the app's own (cpe,
      "vendor:product"), else guessed from its winget ID ("Google.Chrome" -> google:chrome, "Mozilla.Firefox.ESR" ->
      mozilla:firefox_esr). '' when there is none: an own package without one, or a Store app.
    #>
    param($App)
    $own = ([string]$App.cpe).Trim().ToLowerInvariant()
    if ($own) { if ($own -match '^[a-z0-9._\-~!+\\]{1,80}:[a-z0-9._\-~!+\\]{1,80}$') { return $own } else { return '' } }
    $w = [string]$App.wingetId
    if (-not $w -or (Test-StoreProductId $w) -or $w -notmatch '\.') { return '' }
    # A language package (sweep 2.80.82: "Mozilla.Firefox.de", "Mozilla.Thunderbird.fr") is the product itself - as
    # mozilla:firefox_de it had no vulnerabilities at all. Lower case only, as winget names them: "Mozilla.Firefox.ESR"
    # stays firefox_esr.
    if (@($w -split '\.').Count -ge 3) { $w = $w -creplace '\.[a-z]{2,3}(-[A-Z]{2}|-[A-Z][a-z]{3})?$', '' }
    $parts = $w.ToLowerInvariant() -split '\.'
    $vendor = $parts[0] -replace '[^a-z0-9_\-]', ''
    $product = (@($parts[1..($parts.Count - 1)]) -join '_') -replace '[^a-z0-9_\-]', ''
    if (-not $vendor -or -not $product) { return '' }
    return "${vendor}:$product"
}

function Global:Test-CpeMatchVersion {
    <#
      Pure (2.80.28): whether an NVD cpeMatch (criteria "cpe:2.3:a:vendor:product:version:...", versionStart/End
      Including/Excluding) names -Product ("vendor:product") at -Version.
    #>
    param($Match, [string]$Product, [string]$Version)
    if (-not $Match -or $Match.vulnerable -eq $false) { return $false }
    $f = ([string]$Match.criteria) -split ':'
    if ($f.Count -lt 6 -or $f[2] -ne 'a' -or "$($f[3]):$($f[4])".ToLowerInvariant() -ne $Product.ToLowerInvariant()) { return $false }
    $v = $f[5] -replace '\\', ''
    $ranged = [string]$Match.versionStartIncluding -or [string]$Match.versionStartExcluding -or [string]$Match.versionEndIncluding -or [string]$Match.versionEndExcluding
    # "-" is "not applicable" in CPE, not "every version" (sweep 2.80.32: it matched each version, so no update cleared it).
    # 2.80.82: nor is "*" without a range - NVD lists a product so where it is only the platform (a Firefox add-on, a
    # plug-in Firefox loads) or its versions weren't known (old entries): CVE-2009-2469 "before 3.0.12" matched 161.0.1.
    if ($v -in '*', '-', '' -and -not $ranged) { return $false }
    if ($v -notin '*', '-', '') { return ((Compare-AppVersionText $v $Version) -eq 0) }
    $cmp = { param($a, $b) Compare-AppVersionText $a $b }
    if ([string]$Match.versionStartIncluding -and (& $cmp ([string]$Match.versionStartIncluding) $Version) -notin 0, 1) { return $false }
    if ([string]$Match.versionStartExcluding -and (& $cmp ([string]$Match.versionStartExcluding) $Version) -ne 1) { return $false }
    if ([string]$Match.versionEndIncluding -and (& $cmp $Version ([string]$Match.versionEndIncluding)) -notin 0, 1) { return $false }
    if ([string]$Match.versionEndExcluding -and (& $cmp $Version ([string]$Match.versionEndExcluding)) -ne 1) { return $false }
    return $true
}

function Global:ConvertTo-CveCacheItems {
    <#
      Pure (2.80.28): an NVD answer (cves/2.0, -Response) for -Product ("vendor:product") kept small - each vulnerability
      that isn't rejected, with its highest CVSS score (v4.0, else v3.1, v3.0, v2), its English text (shortened) and only
      the cpeMatch entries that name the product (vulnerable ones). @(@{ id; score; severity; text; matches }).
    #>
    param($Response, [string]$Product)
    $out = New-Object System.Collections.Generic.List[object]
    $want = $Product.ToLowerInvariant()
    foreach ($v in @($Response.vulnerabilities)) {
        $c = $v.cve
        if (-not $c -or [string]$c.vulnStatus -match '(?i)reject') { continue }
        $ms = New-Object System.Collections.Generic.List[object]
        foreach ($cfg in @($c.configurations)) { foreach ($node in @($cfg.nodes)) {
                if ($node.negate) { continue }
                foreach ($m in @($node.cpeMatch)) {
                    if (-not $m -or $m.vulnerable -eq $false) { continue }
                    $f = ([string]$m.criteria) -split ':'
                    if ($f.Count -ge 6 -and $f[2] -eq 'a' -and "$($f[3]):$($f[4])".ToLowerInvariant() -eq $want) {
                        $e = [ordered]@{ criteria = [string]$m.criteria }
                        foreach ($k in 'versionStartIncluding', 'versionStartExcluding', 'versionEndIncluding', 'versionEndExcluding') { if ([string]$m.$k) { $e[$k] = [string]$m.$k } }
                        $ms.Add($e)
                    }
                } } }
        if (-not $ms.Count) { continue }
        $score = 0.0; $sev = ''
        foreach ($k in 'cvssMetricV40', 'cvssMetricV31', 'cvssMetricV30', 'cvssMetricV2') {
            $mm = @(@($c.metrics.$k) | Where-Object { $_ }) | Select-Object -First 1
            if ($mm -and $mm.cvssData -and $null -ne $mm.cvssData.baseScore) { $score = [double]$mm.cvssData.baseScore; $sev = [string]$(if ($mm.cvssData.baseSeverity) { $mm.cvssData.baseSeverity } else { $mm.baseSeverity }); break }
        }
        $d = @(@($c.descriptions) | Where-Object { [string]$_.lang -eq 'en' } | Select-Object -First 1)
        $text = if ($d.Count) { [string]$d[0].value } else { '' }
        if ($text.Length -gt 200) { $text = $text.Substring(0, 197) + '...' }
        $out.Add([ordered]@{ id = [string]$c.id; score = $score; severity = $sev; text = $text; matches = $ms.ToArray() })
    }
    return $out.ToArray()
}

function Global:Get-CveFindings {
    <#
      Pure (2.80.28): the vulnerabilities among -Items (ConvertTo-CveCacheItems) that name -Product at -Version - the
      version ranges checked here. @(@{ id; score; severity; text }), highest score first.
      -Memo (2.80.64): a hashtable the caller keeps across versions - each product's list read once (only the entries
      that name it, their bounds), and each bound compared with a version once: many vulnerabilities share a bound (all
      fixed in one release). Test-CpeMatchVersion for each entry and version took 4 minutes for a tenant's software.
    #>
    param($Items, [string]$Product, [string]$Version, [hashtable]$Memo = $null)
    if (-not $Version) { return @() }
    if ($null -eq $Memo) { $Memo = @{} }
    # By the product and that very list (another list of the same product is read anew).
    $pk = "prep`n$Product"
    $prep = $Memo[$pk]
    if ($null -eq $prep -or -not [object]::ReferenceEquals($prep.from, $Items)) {
        $list = New-Object System.Collections.Generic.List[object]; $bounds = New-Object System.Collections.Generic.HashSet[string]
        $want = $Product.ToLowerInvariant()
        foreach ($i in @($Items)) {
            if (-not $i) { continue }
            $conds = New-Object System.Collections.Generic.List[object]
            foreach ($m in @($i.matches)) {
                # As Test-CpeMatchVersion reads one: not vulnerable, another product or part - left out here, once.
                if (-not $m -or $m.vulnerable -eq $false) { continue }
                $f = ([string]$m.criteria) -split ':'
                if ($f.Count -lt 6 -or $f[2] -ne 'a' -or "$($f[3]):$($f[4])".ToLowerInvariant() -ne $want) { continue }
                $v = $f[5] -replace '\\', ''
                $sI = [string]$m.versionStartIncluding; $sE = [string]$m.versionStartExcluding; $eI = [string]$m.versionEndIncluding; $eE = [string]$m.versionEndExcluding
                # "-" or "*" without a range (2.80.82): no version known - not every version.
                if ($v -in '*', '-', '' -and -not ($sI -or $sE -or $eI -or $eE)) { continue }
                if ($v -notin '*', '-', '') { $conds.Add(@($v, '', '', '', '')); [void]$bounds.Add($v) }
                else { $conds.Add(@('', $sI, $sE, $eI, $eE)); foreach ($b in $sI, $sE, $eI, $eE) { if ($b) { [void]$bounds.Add($b) } } }
            }
            if ($conds.Count) { $list.Add([pscustomobject]@{ id = [string]$i.id; score = [double]$i.score; severity = [string]$i.severity; text = [string]$i.text; conds = $conds.ToArray() }) }
        }
        $prep = @{ list = $list.ToArray(); bounds = @($bounds); from = $Items }
        $Memo[$pk] = $prep
    }
    # Each bound against the version, both ways (Compare-AppVersionText), worked out once per version: the loop below
    # only looks them up.
    $vk = "cmp`n$Version"; $cv = $Memo[$vk]; if ($null -eq $cv) { $cv = @{ f = @{}; b = @{} }; $Memo[$vk] = $cv }
    $fw = $cv.f; $bw = $cv.b
    foreach ($b in $prep.bounds) { if (-not $fw.ContainsKey($b)) { $fw[$b] = Compare-AppVersionText $b $Version; $bw[$b] = Compare-AppVersionText $Version $b } }
    $hits = foreach ($e in $prep.list) {
        $hit = $false
        foreach ($c in $e.conds) {
            if ($c[0]) { if ($fw[$c[0]] -eq 0) { $hit = $true; break } else { continue } }
            if ($c[1] -and $fw[$c[1]] -notin 0, 1) { continue }
            if ($c[2] -and $fw[$c[2]] -ne 1) { continue }
            if ($c[3] -and $bw[$c[3]] -notin 0, 1) { continue }
            if ($c[4] -and $bw[$c[4]] -ne 1) { continue }
            $hit = $true; break
        }
        if ($hit) { [pscustomobject]@{ id = $e.id; score = $e.score; severity = $e.severity; text = $e.text } }
    }
    return @(@($hits) | Sort-Object @{ Expression = { [double]$_.score }; Descending = $true }, @{ Expression = { [string]$_.id }; Descending = $true })
}

function Global:Get-AppCredentialHealth {
    <#
      Pure (2.80.28): the app registration's own certificates and client secrets in Entra ID (keyCredentials,
      passwordCredentials with endDateTime) - @{ Level = ok|warn|failed; Text }. What counts is the one that lasts
      longest: a newer one uploaded beside an expiring one is fine. Warns from 30 days ahead.
    #>
    param($KeyCredentials, $PasswordCredentials, [datetime]$Now)
    $all = @(@($KeyCredentials) + @($PasswordCredentials) | Where-Object { $_ -and [string]$_.endDateTime } | ForEach-Object {
            try { [pscustomobject]@{ end = ([datetime]::Parse([string]$_.endDateTime, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind)).ToUniversalTime(); name = [string]$_.displayName; secret = [bool]($_.PSObject.Properties.Name -contains 'hint' -or $_.PSObject.Properties.Name -contains 'secretText') } } catch { } })
    if (-not $all.Count) { return @{ Level = 'ok'; Text = '' } }
    $best = @($all | Sort-Object end -Descending)[0]
    $left = [Math]::Floor(($best.end - $Now.ToUniversalTime()).TotalDays)
    $when = $best.end.ToString('yyyy-MM-dd')
    if ($left -lt 0) { return @{ Level = 'failed'; Text = "Every certificate and secret of the app registration in Entra ID has expired (the last on $when) - signing in fails. Upload a new certificate (Settings > Connection)." } }
    if ($left -le 30) { return @{ Level = 'warn'; Text = "The app registration's last valid certificate or secret in Entra ID expires in $left day$(if ($left -ne 1) { 's' }) ($when) - upload a new one before then (Settings > Connection)." } }
    $soon = @($all | Where-Object { $_.end -gt $Now.ToUniversalTime() -and ($_.end - $Now.ToUniversalTime()).TotalDays -le 30 })
    return @{ Level = 'ok'; Text = "The app registration has a certificate or secret valid until $when$(if ($soon.Count) { " ($($soon.Count) other$(if ($soon.Count -ne 1) { 's' }) expiring sooner - can be removed in Entra ID)" })." }
}

function Global:Get-CveUrgentFix {
    <#
      Pure (2.80.29): whether a newer version fixes a known vulnerability of the current one of CVSS -Min or more
      (critical, by default) - -Current / -Next: Get-CveFindings for each version. A vulnerability the newer version
      still has is no reason. @{ Urgent; Ids; Max; Text }.
    #>
    param($Current, $Next, [double]$Min = 9)
    $nextIds = @(@($Next) | Where-Object { $_ } | ForEach-Object { [string]$_.id })
    $fixed = @(@($Current) | Where-Object { $_ -and [double]$_.score -ge $Min -and $nextIds -notcontains [string]$_.id })
    if (-not $fixed.Count) { return @{ Urgent = $false; Ids = @(); Max = 0; Text = '' } }
    $max = [double](@($fixed | ForEach-Object { [double]$_.score }) | Measure-Object -Maximum).Maximum
    $ids = @($fixed | ForEach-Object { [string]$_.id })
    return @{ Urgent = $true; Ids = $ids; Max = $max; Text = "it fixes $($fixed.Count) known vulnerabilit$(if ($fixed.Count -eq 1) { 'y' } else { 'ies' }) of the current version with CVSS $Min or more ($(@($ids | Select-Object -First 3) -join ', ')$(if ($ids.Count -gt 3) { ', ...' }); highest $max)" }
}

# ---------------------------------------------------------------- 2.80.32: Devices > Software - which catalog app a program is

function Global:Get-StorePackageName {
    <#
      Pure (2.80.32): the package name Windows lists a Microsoft Store app under (Intune's inventory shows that, not the
      Store's name) - Microsoft's own apps and those on the recommended list. '' for one not known here; Devices >
      Software links it by hand then.
    #>
    param([string]$StoreId)
    $map = @{
        '9WZDNCRFJ3PZ' = 'Microsoft.CompanyPortal'; '9P7BP5VNWKX5' = 'MicrosoftCorporationII.QuickAssist'; '9MZ95KL8MR0L' = 'Microsoft.ScreenSketch'
        '9PMMSR1CGPWG' = 'Microsoft.HEIFImageExtension'; '9WZDNCRFJ4MV' = 'E046963F.LenovoCompanion'; '9WZDNCRD29V9' = 'Microsoft.MicrosoftOfficeHub'
        '9N0DX20HK701' = 'Microsoft.WindowsTerminal'; '9MSPC6MP8FM4' = 'Microsoft.Whiteboard'; '9NBLGGH5R558' = 'Microsoft.Todos'
        '9NFTCH6J7FHV' = 'Microsoft.PowerAutomateDesktop'; '9WZDNCRFJ3PS' = 'Microsoft.RemoteDesktop'; '9WZDNCRFHVN5' = 'Microsoft.WindowsCalculator'
        '9WZDNCRFJBH4' = 'Microsoft.Windows.Photos'
    }
    $k = ([string]$StoreId).Trim().ToUpperInvariant()
    if ($map.ContainsKey($k)) { return $map[$k] }
    return ''
}

function Global:Get-SoftwareMatchers {
    <#
      Pure (2.80.32): how Devices > Software finds each catalog app among the programs on devices - by what it is, first
      match wins: a name linked by hand (inventoryNames), its name on devices (or its own), its Store package or MSIX
      package name, the names the nightly run found on devices for it (-Hints: app -> name), Microsoft 365 Apps' own
      names. Only for the list: an app's detection in Intune isn't touched by any of this. @(@{ App; How; Pat }).
    #>
    param([object[]]$Apps, [hashtable]$Hints = @{})
    $out = New-Object System.Collections.Generic.List[object]
    $exact = { param($n) '^' + [regex]::Escape(([string]$n).Trim()) + '$' }
    # Linked by hand: by the name without its version (sweep 2.80.32: "KeePass Password Safe 2.56" linked didn't find 2.57).
    foreach ($a in @($Apps | Where-Object { $_ -and $_.appName })) { foreach ($n in @($a.inventoryNames | Where-Object { $_ })) { $out.Add(@{ App = [string]$a.appName; How = 'link'; Pat = (Get-InstalledNamePattern (Get-ListedBaseName ([string]$n))) }) } }
    foreach ($a in @($Apps | Where-Object { $_ -and $_.appName -and -not $_.office })) { $out.Add(@{ App = [string]$a.appName; How = 'name'; Pat = (Get-InstalledNamePattern $(if ($a.detectedName) { [string]$a.detectedName } else { [string]$a.appName })) }) }
    foreach ($a in @($Apps | Where-Object { $_ -and $_.appName })) {
        $w = [string]$a.wingetId
        $pkg = if ($w -and (Test-StoreProductId $w)) { Get-StorePackageName $w } elseif ([string]$a.msixFamily) { ([string]$a.msixFamily -split '_')[0] } else { '' }
        if ($pkg) { $out.Add(@{ App = [string]$a.appName; How = 'store'; Pat = (& $exact $pkg) }) }
        if ($Hints -and $Hints.ContainsKey([string]$a.appName) -and [string]$Hints[[string]$a.appName]) { $out.Add(@{ App = [string]$a.appName; How = 'hint'; Pat = (Get-InstalledNamePattern ([string]$Hints[[string]$a.appName])) }) }
        if ($a.office -and -not $w) { $out.Add(@{ App = [string]$a.appName; How = 'office'; Pat = '^Microsoft 365( Apps)?( for (business|enterprise))? - [a-z]{2,3}-[a-z]{2,4}$|^Microsoft Office (Professional|Standard|Home|365)\b' }) }
    }
    return $out.ToArray()
}

function Global:Find-SoftwareCatalogApp {
    # Pure (2.80.32): the catalog app -Name is (Get-SoftwareMatchers, first match) - @{ App; How } or $null.
    param([string]$Name, [object[]]$Matchers)
    foreach ($m in @($Matchers)) { try { if ($Name -match "(?i)$($m.Pat)") { return @{ App = [string]$m.App; How = [string]$m.How } } } catch { } }
    return $null
}

function Global:Get-SoftwareLinkSuggestion {
    <#
      Pure (2.80.32): a catalog app a program on devices that matched none looks like - every word of the app's name
      (three letters or more, not one of the words most names share) is in the program's name. "KeePass Password Safe
      2.56" -> KeePass; "Microsoft OLE DB Driver for SQL Server" -> Microsoft OLE DB Driver 18 for SQL Server. Only a
      suggestion - linked once someone says so. '' for none (or when two apps would fit as well).
    #>
    # -Cache: a hashtable kept across calls (an app's words worked out once, not for each of hundreds of programs).
    param([string]$Name, [object[]]$Apps, [hashtable]$Cache = $null)
    # 2.80.71: words many programs share - "Windows desktop defaults" left only "desktop", and every "... Desktop ..." program
    # (Desktop Runtime, Threema Desktop, ChatGPT Desktop) was offered it.
    $common = @('microsoft', 'windows', 'app', 'apps', 'the', 'for', 'and', 'client', 'software', 'tool', 'tools', 'edition', 'bit', 'x64', 'x86', 'version', 'setup', 'installer', 'runtime', 'default', 'defaults', 'remove', 'settings', 'config',
        'desktop', 'service', 'services', 'manager', 'agent', 'driver', 'drivers', 'update', 'updater', 'assistant', 'launcher', 'plugin', 'plugins', 'components', 'support', 'utility', 'utilities', 'center', 'control', 'panel', 'helper')
    # A number of three digits or more is a word too (2.80.70: "Microsoft 365 Copilot" needs 365 - plain "Copilot", another
    # app, was offered for it); a version (with dots) isn't.
    # Plain loops and sets (2.80.61): the pipelines took about 5 ms a program - a minute for a tenant's 10 000 entries,
    # while Software said Intune answered slowly.
    $skip = [System.Collections.Generic.HashSet[string]]::new([string[]]$common)
    $words = { param($t) $set = [System.Collections.Generic.List[string]]::new()
        foreach ($m in [regex]::Matches(([string]$t).ToLowerInvariant(), '[a-z][a-z0-9+]{2,}|(?<![\d.])\d{3,}(?![\d.])')) { $w = $m.Value; if (-not $skip.Contains($w) -and -not $set.Contains($w)) { $set.Add($w) } }
        , $set.ToArray() }
    $have = [System.Collections.Generic.HashSet[string]]::new([string[]](& $words $Name))
    if (-not $have.Count) { return '' }
    # A version in the app's name (2.80.71: "Python 3.15") must be the program's too - Python 3.12 is another product beside it.
    $nameVers = @([regex]::Matches([string]$Name, '\d+\.\d+') | ForEach-Object { $_.Value })
    # Not one of the removal apps (sweep 2.80.32: "Remove KeePass Password Safe" was offered for KeePass on devices).
    $best = ''; $bestScore = 0; $tie = $false
    foreach ($ap in @($Apps)) {
        if (-not $ap -or -not $ap.appName) { continue }
        $an = [string]$ap.appName; if ($an -match '^Remove ') { continue }
        if ($null -ne $Cache -and $Cache.ContainsKey($an)) { $need = $Cache[$an] } else { $need = & $words $an; if ($null -ne $Cache) { $Cache[$an] = $need } }
        if (-not $need.Count) { continue }
        $av = [regex]::Match($an, '(?<![\d.])\d+\.\d+').Value
        if ($av -and -not @($nameVers | Where-Object { $_ -eq $av -or $_.StartsWith("$av.") -or ("$_.").StartsWith("$av.") }).Count) { continue }
        $all = $true; foreach ($w in $need) { if (-not $have.Contains($w)) { $all = $false; break } }
        if (-not $all) { continue }
        if ($need.Count -gt $bestScore) { $best = $an; $bestScore = $need.Count; $tie = $false } elseif ($need.Count -eq $bestScore) { $tie = $true }
    }
    if (-not $bestScore -or $tie) { return '' }
    return $best
}

function Global:Get-SoftwareOutdated {
    <#
      Pure (sweep 2.80.33): how many devices have a version older than winget's newest (-Versions: @{ version; devices }).
      @{ Outdated; Lags } - Lags when a device has a newer version than winget's: its listing lags behind (OneDrive and Edge
      update themselves), so nothing is counted by it. (2.80.27 counted the devices with a NEWER version as outdated.)
    #>
    param([object[]]$Versions, [string]$WingetVersion)
    $vs = @(@($Versions) | Where-Object { $_ -and [string]$_.version })
    if (-not $WingetVersion -or -not $vs.Count) { return @{ Outdated = 0; Lags = $false } }
    $lags = @($vs | Where-Object { (Compare-AppVersionText $WingetVersion ([string]$_.version)) -eq 1 }).Count -gt 0
    if ($lags) { return @{ Outdated = 0; Lags = $true } }
    $n = 0; foreach ($v in $vs) { if ((Compare-AppVersionText ([string]$v.version) $WingetVersion) -eq 1) { $n += [int]$v.devices } }
    return @{ Outdated = $n; Lags = $false }
}

function Global:Test-WindowsOwnPackage {
    <#
      Pure (2.80.32): one of Windows' own packages - the frameworks, runtimes, AI workloads, language and handwriting
      packs, codecs and the apps Windows comes with (Microsoft's MSIX packages, signed "CN=Microsoft Corporation" or
      "CN=Microsoft Windows"). Devices > Software hides them unless asked; the Microsoft apps people use on their own
      (Teams, the new Outlook, Copilot, Company Portal, Quick Assist, To Do, Whiteboard ...) stay shown.
    #>
    param([string]$Name, [string]$Publisher)
    if ([string]$Name -match '^WindowsWorkload\.') { return $true }
    if ([string]$Publisher -notmatch '^CN=Microsoft (Corporation|Windows)\b') { return $false }
    $keep = @('MSTeams', 'MicrosoftTeams', 'Microsoft.OutlookForWindows', 'Microsoft.Copilot', 'Microsoft.MicrosoftOfficeHub', 'Microsoft.CompanyPortal', 'MicrosoftCorporationII.QuickAssist',
        'Microsoft.RemoteDesktop', 'Microsoft.Whiteboard', 'Microsoft.PowerAutomateDesktop', 'Microsoft.Todos', 'Microsoft.MicrosoftJournal', 'Microsoft.WindowsTerminal', 'Microsoft.Office.OneNote',
        'Microsoft.SkypeApp', 'Microsoft.M365Companions', 'Microsoft.Office.Desktop.Outlook', 'Microsoft.Office.Excel', 'Microsoft.Office.Desktop.Publisher')
    return ($keep -notcontains [string]$Name)
}
