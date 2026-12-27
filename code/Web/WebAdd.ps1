# Intune App Catalog & Deployment
# Copyright (C) 2026 Viktor Ljuca <https://monsama.ch>
# SPDX-License-Identifier: GPL-2.0-or-later

<#
.SYNOPSIS
    Adding apps: the Add apps dialog's three ways in.

    - Winget: search, pick one or several, and each is added with what
      "winget show" knows (publisher, description, homepage, privacy URL).
    - An installer (MSI or EXE), dropped on the page: uploaded in chunks
      (JSON, so every request is checked like any other), read - an MSI's
      properties, an EXE's version information and maker - and added as an
      own package with its commands and detection rule worked out, the file
      in its packages folder.
    - A PowerShell script app: Install.ps1 / Uninstall.ps1 from a template,
      detected by the version marker the install script writes.
#>

function Global:Get-WebAddGroupLists {
    # The groups the dialog sends, one per entry, trimmed.
    param($Data)
    return @{
        Required  = @(@($Data.requiredFor) | ForEach-Object { ([string]$_).Trim() } | Where-Object { $_ } | Select-Object -Unique)
        Available = @(@($Data.availableFor) | ForEach-Object { ([string]$_).Trim() } | Where-Object { $_ } | Select-Object -Unique)
        # A profile's excluded groups too (2.35.0 - the default profile, or one applied in Add apps).
        Exclude   = @(@($Data.excludeFor) | ForEach-Object { ([string]$_).Trim() } | Where-Object { $_ } | Select-Object -Unique)
    }
}

function Global:Test-WebAddName {
    # '' when -Name can be a new app's name, else why not.
    param([string]$Name, $Apps)
    if (-not $Name.Trim()) { return 'The app needs a name.' }
    if ($Name.Length -gt 100) { return 'The name is too long (100 characters at most).' }
    if (@($Apps | Where-Object { [string]$_.appName -eq $Name.Trim() }).Count) { return "There is already an app called '$($Name.Trim())'." }
    # Different names, one file and one packages folder ("7-Zip", "7 Zip", "7.Zip"): one would change the other's installer (2.38.0).
    $file = Get-SafeFileNameForApp -Name $Name.Trim()
    $twin = @($Apps | Where-Object { $_ -and (Get-SafeFileNameForApp -Name ([string]$_.appName)) -eq $file }) | Select-Object -First 1
    if ($twin) { return "'$($Name.Trim())' would share '$($twin.appName)''s file and packages folder ($file) - choose a different name." }
    return ''
}

function Global:Get-WebHttpUrl {
    # A URL the catalog accepts (http/https, no spaces), or ''.
    param([string]$Url)
    $u = ([string]$Url).Trim()
    if ($u -match '^https?://\S+$' -and $u.Length -le 2000) { return $u }
    return ''
}

# ---------------------------------------------------------------- winget

function Global:Get-WebWingetDetails {
    # What winget show knows about one package (Add apps shows it before adding).
    param($Data)
    $id = ([string]$Data.id).Trim()
    if ($id -notmatch '^[A-Za-z0-9][A-Za-z0-9.\-_+]{0,127}$') { return @{ ok = $false; error = "'$id' isn't a Winget ID." } }
    try { $r = Invoke-Winget -Arguments @('show', '--id', $id, '--exact', '--accept-source-agreements', '--disable-interactivity') }
    catch { return @{ ok = $false; error = $_.Exception.Message } }
    $d = ConvertFrom-WingetShowOutput $r.StdOut
    if (-not $d.Id) { return @{ ok = $false; error = "winget doesn't know '$id'." } }
    return @{ ok = $true; details = $d }
}

function Global:Add-WebWingetApps {
    <#
      Adds the chosen Winget packages: each with winget's details, the
      groups given, and managed updates (pinned to winget's current
      version) when asked. Packages already in the catalog are skipped.
    #>
    param($Data)
    $groups = Get-WebAddGroupLists $Data
    $added = New-Object System.Collections.Generic.List[string]
    $skipped = New-Object System.Collections.Generic.List[string]
    # Added without winget's details (winget show didn't answer, twice): said in the result - Fill in details does it later.
    $noDetails = New-Object System.Collections.Generic.List[string]
    $asPackage = New-Object System.Collections.Generic.List[string]
    # 2.64.3: a starter set app that needs another (IrfanView's plug-ins need IrfanView): the other comes first - added too
    # when it isn't in the catalog or picked - and becomes the app's dependency, so Intune installs it first.
    # 2.80.8: a script app of the starter set can need one too (ImageGlass as default for HEIC needs ImageGlass).
    $needsOf = @{}; foreach ($s in @(@(Get-StarterAppSet) + @(Get-ScriptStarterAppSet))) { if ($s.needs) { $needsOf[([string]$s.id).ToLowerInvariant()] = [string]$s.needs } }
    $setDep = { param([string]$AppName, [string]$Need)
        $dep = if ($Need) { @((Read-WebCatalogRecords).Apps | Where-Object { [string]$_.wingetId -eq $Need }) | Select-Object -First 1 }
        if ($dep) { $dn = [string]$dep.appName; [void](Update-WebCatalogApp -Name $AppName -Change { param($x) if ($x.metadata) { $x.metadata | Add-Member -NotePropertyName dependencies -NotePropertyValue @(@(@($x.metadata.dependencies) | Where-Object { $_ }) + $dn | Select-Object -Unique) -Force } }.GetNewClosure()) } }
    $picked = New-Object System.Collections.Generic.List[object]
    foreach ($item in @($Data.items | Select-Object -First 50)) {
        $need = $needsOf[([string]$item.id).Trim().ToLowerInvariant()]
        if ($need -and -not @($picked | Where-Object { [string]$_.id -eq $need }).Count -and -not @((Read-WebCatalogRecords).Apps | Where-Object { [string]$_.wingetId -eq $need }).Count) {
            $s = @(Get-StarterAppSet | Where-Object { $_.id -eq $need }) | Select-Object -First 1
            $picked.Add([pscustomobject]@{ id = $need; name = $(if ($s) { [string]$s.name } else { '' }); version = ''; publisher = '' })
        }
        if (-not @($picked | Where-Object { [string]$_.id -eq ([string]$item.id).Trim() }).Count) { $picked.Add($item) }
    }
    foreach ($item in $picked) {
        $id = ([string]$item.id).Trim()
        $apps = @((Read-WebCatalogRecords).Apps)
        # Microsoft 365 Apps from the starter set (2.38.21): Intune's own Office app with the usual settings - no Winget ID.
        if ($id -eq (Get-OfficeStarterId)) {
            $r = Add-WebOfficeApp -Groups $groups -Apps $apps
            if ($r.ok) { $added.Add($r.name) } else { $skipped.Add("Microsoft 365 Apps ($($r.error))") }
            continue
        }
        # The clean-up apps of the starter set (2.38.58): script apps with their scripts from EmbeddedScripts\Cleanup.
        $clean = @(Get-ScriptStarterAppSet | Where-Object { $_.id -eq $id }) | Select-Object -First 1
        if ($clean) {
            $r = Add-WebCleanupApp -Definition $clean -Data $Data -Apps $apps
            if ($r.ok) { $added.Add($r.name); if ($clean.needs) { & $setDep $r.name ([string]$clean.needs) } } else { $skipped.Add("$($clean.name) ($($r.error))") }
            continue
        }
        if ($id -notmatch '^[A-Za-z0-9][A-Za-z0-9.\-_+]{0,127}$') { $skipped.Add("$id (not a Winget ID)"); continue }
        $twin = @($apps | Where-Object { [string]$_.wingetId -eq $id }) | Select-Object -First 1
        if ($twin) { $skipped.Add("$id (already in the catalog as $($twin.appName))"); continue }
        $det = Get-WebWingetDetails @{ id = $id }
        # One more try: a slow index or manifest download is the usual reason (not for Store apps - winget has no details for them).
        if (-not $det.ok -and -not (Test-StoreProductId $id) -and -not $Global:App.TestGraph) { Start-Sleep -Seconds 2; $det = Get-WebWingetDetails @{ id = $id } }
        $d = if ($det.ok) { $det.details } else { @{ Name = [string]$item.name; Version = [string]$item.version; Publisher = [string]$item.publisher } }
        $name = ([string]$(if ([string]$item.name) { $item.name } else { $d.Name })).Trim()
        if (Test-WebAddName $name $apps) { $name = "$name ($id)" }
        $why = Test-WebAddName $name $apps
        if ($why) { $skipped.Add("$id ($why)"); continue }
        # The publisher may come from the request (a Store row when winget can't be asked): one line, at most 256 characters.
        $pub = (([string]$d.Publisher) -replace '[\x00-\x1f]', ' ').Trim()
        if ($pub.Length -gt 256) { $pub = $pub.Substring(0, 256) }
        $isStore = Test-StoreProductId $id
        # An app that updates itself (a browser, a meeting app - 2.38.40) stays on winget's latest even when managed
        # updates are the default: a pinned version of it falls behind within days.
        $managed = [bool]$Data.managed -and -not $isStore -and -not (Test-KnownSelfUpdatingApp $id)
        $edit = [pscustomobject]@{ appName = $name; wingetId = $id; appId = ''; requiredFor = $groups.Required; availableFor = $groups.Available; uninstallFor = @(); excludeFor = $groups.Exclude
            managedUpdates = $managed
            metadata = [pscustomobject]@{ description = $(if ($d.Description) { ([string]$d.Description).Substring(0, [Math]::Min(([string]$d.Description).Length, 2000)) } else { $name }); publisher = $pub
                informationUrl = (Get-WebHttpUrl $(if ($d.Homepage) { $d.Homepage } else { $d.PublisherUrl })); privacyUrl = (Get-WebHttpUrl $d.PrivacyUrl)
                appVersion = $(if ($managed -and (Test-ReleaseVersionText ([string]$d.Version))) { [string]$d.Version } else { '' }); owner = [string]$Global:App.DefaultAppSettings.DefaultOwner; developer = ''; notes = (@($(if ($isStore) { 'A Microsoft Store app: sent to Intune as its Store type - the Store installs and updates it.' }), $(if ($d.License) { "License: $($d.License)" })) | Where-Object { $_ }) -join ' '
                installCommand = ''; uninstallCommand = '' } }
        # The commands are the Winget defaults (the editor fills them the same way).
        $defaults = Get-DefaultAppMetadata -AppName $name -WingetId $id -Uncommon $false
        $edit.metadata.installCommand = [string]$defaults.installCommand; $edit.metadata.uninstallCommand = [string]$defaults.uninstallCommand
        $r = Save-WebApp @{ originalName = ''; version = ''; app = $edit }
        if ($r.ok) {
            $added.Add($r.name)
            # 2.80.14: an MSIX package (winget's manifest) - detected by its package family from the start.
            try { [void](Update-WebMsixFamilies -Names @($r.name)) } catch { $null = $_ }
            # The app it needs is its dependency (2.64.3) - set once saved (a new app's settings start from the defaults).
            $need = $needsOf[$id.ToLowerInvariant()]
            $dep = if ($need) { @((Read-WebCatalogRecords).Apps | Where-Object { [string]$_.wingetId -eq $need }) | Select-Object -First 1 }
            if ($dep) {
                $dn = [string]$dep.appName
                [void](Update-WebCatalogApp -Name $r.name -Change { param($x) if ($x.metadata) { $x.metadata | Add-Member -NotePropertyName dependencies -NotePropertyValue @(@(@($x.metadata.dependencies) | Where-Object { $_ }) + $dn | Select-Object -Unique) -Force } }.GetNewClosure())
            }
            # No installer winget takes for the whole device (2.75.0: a manifest without a scope) - a new managed app goes
            # as a package at once: with winget on the device it would fail for sure. Said in the result.
            if ($managed -and -not $isStore) {
                try {
                    $na = @((Read-WebCatalogRecords).Apps | Where-Object { $_.appName -eq $r.name }) | Select-Object -First 1
                    $ns = Get-WebNoMachineScope -App $na
                    if ($ns -and (Get-WebDeliveryCheck -App $na).can) {
                        [void](Update-WebCatalogApp -Name $r.name -Change { param($x) Set-WebAppField -App $x -Name 'delivery' -Value 'package' }.GetNewClosure())
                        $asPackage.Add("$($r.name): as a package - its winget manifest gives no scope for an install for the whole device, so winget on the device would find no installer.")
                        Write-Log "[OK] $($r.name): delivered as a package - $ns"
                    }
                } catch { Write-Log "[WARN] $($r.name): its manifest's scope couldn't be checked: $($_.Exception.Message)" }
            }
            if (-not $det.ok -and -not $isStore) { $noDetails.Add($r.name); Write-Log "[WARN] $($r.name) added without winget's details (publisher, description, links): $($det.error) - Home > Fill them in reads them later." }
        }
        else { $skipped.Add("$id ($($r.error))") }
    }
    Write-Log "[OK] Add apps (winget): $($added.Count) added$(if ($skipped.Count) { ", skipped: $($skipped -join '; ')" })."
    return @{ ok = $true; added = $added.ToArray(); skipped = $skipped.ToArray(); noDetails = $noDetails.ToArray(); asPackage = $asPackage.ToArray() }
}

function Global:Get-WebCleanupScripts {
    # A clean-up app's scripts (2.38.58): @{ Install; Detect; Uninstall } - Install.ps1 and the detection script are the
    # same files, the detection one only looks ($DetectOnly).
    # -LanguageKey (2.80.17): which language app (Get-WebAppLanguageKey) - '' for the first.
    param($Definition, [string]$Preset, [string]$LanguageKey = '')
    # The ones fetched from their vendor and (2.38.77) the Windows set-up ones run by $Action; the clean-up ones by $DetectOnly.
    # A choice made when it was added (2.51.0: Windows language and region) - its lines go under $Action, in all three.
    $download = [string]$Definition.kind -in 'download', 'setup'
    $sub = switch ([string]$Definition.kind) { 'download' { 'Download' } 'setup' { 'Setup' } default { 'Cleanup' } }
    $dir = Join-Path (Join-Path (Join-Path $Global:App.RootPath 'code') 'EmbeddedScripts') $sub
    $body = (@($Definition.files) | ForEach-Object { (Get-Content -LiteralPath (Join-Path $dir $_) -Raw -Encoding UTF8).TrimEnd() }) -join "`r`n`r`n"
    $head = "# $($Definition.name) - from Intune App Catalog's starter set. Runs as SYSTEM.`r`n"
    if ([string]$Definition.options -eq 'language') { $body = (Get-LanguageScriptHead $Preset -Key $LanguageKey) + "`r`n" + $body }
    # 2.63.0: an app fetched from its vendor asks for at least winget's newest version of it (when one is known) - devices
    # with an older one get the newest. A newer one from winget makes these scripts "newer scripts" (Update scripts).
    if ($Definition.watch -and $Global:App.WingetLatest) {
        $mv = [string]$Global:App.WingetLatest[([string]$Definition.watch).ToLowerInvariant()]
        if ($mv -match '^\d+(\.\d+){1,3}$') { $body = "# At least this version on devices (winget's newest of $($Definition.watch) when written) - older ones get the newest.`r`n`$MinVersion = '$mv'`r`n`r`n" + $body }
    }
    # An app fetched from its vendor (2.38.66): the same text three times - $Action says which part runs.
    if ($download) {
        return @{
            Install   = $head + "`$Action = 'Install'`r`n`r`n" + $body + "`r`n"
            Detect    = $head + "# The detection script: the same as Install.ps1, but it only looks.`r`n`$Action = 'Detect'`r`n`r`n" + $body + "`r`n"
            Uninstall = $head + "`$Action = 'Uninstall'`r`n`r`n" + $body + "`r`n"
        }
    }
    return @{
        Install   = $head + "`$DetectOnly = `$false`r`n`r`n" + $body + "`r`n"
        Detect    = $head + "# The detection script: the same as Install.ps1, but it only looks. Found = nothing of the list is installed.`r`n`$DetectOnly = `$true`r`n`r`n" + $body + "`r`n"
        Uninstall = $head + "# Nothing to put back - what Install.ps1 removed isn't installed again.`r`nexit 0`r`n"
    }
}

function Global:Test-WebScriptStarterMatch($App, $Definition) {
    # A catalog app is this script starter app (sweep 2.65.5): by the starterId it was added with - by name only for one
    # without (added before 2.38.79) that isn't a winget app: the winget Google Chrome isn't the downloaded one.
    $m = $App.metadata
    if ($m -and $m.PSObject.Properties['starterId'] -and [string]$m.starterId) { return ([string]$m.starterId -eq [string]$Definition.id) }
    return (-not $App.wingetId -and ([string]$App.appName) -eq [string]$Definition.name)
}

function Global:Add-WebCleanupApp {
    # One of the starter set's clean-up apps (Get-CleanupAppSet) as a script app, with the groups the dialog chose.
    # $Data.languageKey (2.80.17: Add-WebLanguageApp): another language app beside the first, under $Data.name.
    param($Definition, $Data, [object[]]$Apps)
    $lkey = if ([string]$Definition.options -eq 'language' -and [string]$Data.languageKey -match '^[A-Za-z0-9-]{1,24}$') { [string]$Data.languageKey } else { '' }
    $twin = @($Apps | Where-Object { Test-WebScriptStarterMatch $_ $Definition }) | Select-Object -First 1
    if ($twin -and -not $lkey) { return @{ ok = $false; error = "already in the catalog as $($twin.appName)" } }
    # Its name taken by another app (sweep 2.65.5: the winget Google Chrome) - added beside it under another name.
    $name = if ($lkey -and [string]$Data.name) { [string]$Data.name } else { [string]$Definition.name }
    if (@($Apps | Where-Object { ([string]$_.appName) -eq $name }).Count) { $name = "$name ($(if ([string]$Definition.kind -eq 'download') { 'download' } else { 'script' }))" }
    # The choice (2.51.0): the one asked for, when it is one of the list - else the list's first.
    $preset = if ([string]$Definition.options -eq 'language') { $p = Get-LanguagePreset ([string]$Data.languagePreset); if ($p) { [string]$p.id } else { [string]@(Get-LanguagePresets)[0].id } } else { '' }
    $sc = Get-WebCleanupScripts $Definition $preset $lkey
    $r = Add-WebScriptApp @{ name = $name; publisher = $(if ($Definition.publisher) { [string]$Definition.publisher } else { 'IT' }); version = ''; description = $Definition.why
        install = $sc.Install; uninstall = $sc.Uninstall; detectScript = $sc.Detect; managed = $false
        requiredFor = @($Data.requiredFor); availableFor = @($Data.availableFor); excludeFor = @($Data.excludeFor) }
    # Three hours to run (2.38.61): Intune stops an install after 60 minutes by default - several uninstallers (10 to 30
    # minutes each) and McAfee's removal tool can take longer, and the removal was stopped half way.
    $minutes = switch ([string]$Definition.kind) { 'download' { 75 } 'setup' { 30 } default { 180 } }
    # The language from Windows Update (2.51.2): on a new device's network that can take a while - past the time Intune
    # stops it, it was a failure, not the retry the script asks for.
    if ([string]$Definition.options -eq 'language') { $minutes = 120 }
    # Where it came from, and its scripts as added (2.38.79): a later version of the app knows it is newer, and whether
    # they were changed here since.
    $starterId = [string]$Definition.id; $hash = Get-WebScriptTextHash @($sc.Install, $sc.Uninstall, $sc.Detect)
    if ($r.ok) { [void](Update-WebCatalogApp -Name $r.name -Change { param($a) $a.metadata.notes = [string]$Definition.notes; $a.metadata | Add-Member -NotePropertyName installTimeMinutes -NotePropertyValue $minutes -Force
        $a.metadata | Add-Member -NotePropertyName starterId -NotePropertyValue $starterId -Force; $a.metadata | Add-Member -NotePropertyName starterScriptHash -NotePropertyValue $hash -Force
        if ($preset) { $a.metadata | Add-Member -NotePropertyName languagePreset -NotePropertyValue $preset -Force }
        if ($lkey) { $a.metadata | Add-Member -NotePropertyName languageKey -NotePropertyValue $lkey -Force } }.GetNewClosure()) }
    # 2.60.0: the wallpaper was Windows desktop defaults' - the picture in its packages folder comes along to the new app.
    if ($r.ok -and $starterId -eq 'IntuneAppCatalog.Setup.Wallpaper') {
        try {
            $dd = @($Apps | Where-Object { ($_.metadata -and $_.metadata.PSObject.Properties['starterId'] -and [string]$_.metadata.starterId -eq 'IntuneAppCatalog.Setup.DesktopDefaults') -or [string]$_.appName -eq 'Windows desktop defaults' }) | Select-Object -First 1
            if ($dd) {
                $pk = Get-AppFolder -Kind Packages
                $from = Join-Path $pk (Get-SafeFileNameForApp -Name $dd.appName); $to = Join-Path $pk (Get-SafeFileNameForApp -Name $r.name)
                foreach ($f in @(Get-ChildItem -LiteralPath $from -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^wallpaper.*\.(jpe?g|png|bmp)$' -and -not (Test-WebPathThroughLink $_.FullName) })) {
                    [void](New-Item -ItemType Directory -Path $to -Force); Copy-Item -LiteralPath $f.FullName -Destination (Join-Path $to $f.Name) -Force
                    Write-Log "[OK] $($r.name): $($f.Name) copied from $($dd.appName)'s packages folder."
                }
            }
        }
        catch { Write-Log "[WARN] $($r.name): the wallpaper of Windows desktop defaults couldn't be copied: $($_.Exception.Message)" }
    }
    return $r
}

function Global:Get-WebAppLanguagePreset {
    # The language choice an app from the starter set keeps (2.51.0) - '' for the others.
    param($App)
    if ($App -and $App.metadata -and $App.metadata.PSObject.Properties['languagePreset'] -and [string]$App.metadata.languagePreset) { return [string]$App.metadata.languagePreset }
    # Added in 2.51.0/2.51.1, the choice wasn't kept (2.51.2): read back from its detection script - the choice whose
    # lines it has. '' when none fits: never the list's first, which would offer to rewrite it to another language.
    $det = if ($App -and $App.metadata -and $App.metadata.detectionRule -and $App.metadata.detectionRule.PSObject.Properties['Script_Content']) { [string]$App.metadata.detectionRule.Script_Content } else { '' }
    if ($det -match "(?m)^\`$DisplayLanguage = '([^']+)'" ) {
        $d = $det -replace "`r", ''
        # -split, not .Split(string, int): Windows PowerShell 5.1's .NET has no such overload.
        foreach ($p in @(Get-LanguagePresets)) { if ($d.Contains(((((Get-LanguageScriptHead $p.id) -replace "`r", '') -split "`n", 2)[1]).Trim())) { return [string]$p.id } }
    }
    return ''
}

function Global:Get-WebAppLanguageKey {
    # Which language app it is (2.80.17): the key a further one was added with - '' for the first (and any other app).
    param($App)
    if ($App -and $App.metadata -and $App.metadata.PSObject.Properties['languageKey'] -and [string]$App.metadata.languageKey -match '^[A-Za-z0-9-]{1,24}$') { return [string]$App.metadata.languageKey }
    return ''
}

function Global:Add-WebLanguageApp {
    <#
      /api/language-add (2.80.17): another "Windows language and region" for other PCs - one per language, each assigned
      to its own device group (the first one's assignment then excludes that group). Named after its language, added
      without groups: they are chosen in its editor. Not a second app for a language one already has.
    #>
    param($Data)
    $p = Get-LanguagePreset ([string]$Data.preset)
    if (-not $p) { return @{ ok = $false; error = 'Choose one of the list.' } }
    $apps = @((Read-WebCatalogRecords).Apps)
    $def = @(Get-ScriptStarterAppSet | Where-Object { [string]$_.options -eq 'language' }) | Select-Object -First 1
    if (-not $def) { return @{ ok = $false; error = 'This version has no Windows language and region.' } }
    $langApps = @($apps | Where-Object { $d = Get-WebStarterDefinition $_; $d -and [string]$d.options -eq 'language' })
    $same = @($langApps | Where-Object { (Get-WebAppLanguagePreset $_) -eq [string]$p.id }) | Select-Object -First 1
    if ($same) { return @{ ok = $false; error = "$($same.appName) sets $($p.label) already - assign it to those PCs' group too." } }
    $keys = @($langApps | ForEach-Object { Get-WebAppLanguageKey $_ })
    $key = [string]$p.id; $n = 2; while ($keys -contains $key) { $key = "$($p.id)-$n"; $n++ }
    $name = "$($def.name) - $($p.label)"; $n = 2
    while (@($apps | Where-Object { [string]$_.appName -eq $name }).Count) { $name = "$($def.name) - $($p.label) ($n)"; $n++ }
    $r = Add-WebCleanupApp $def @{ languagePreset = [string]$p.id; languageKey = $key; name = $name; requiredFor = @(); availableFor = @(); excludeFor = @() } $apps
    if ($r.ok) { Write-Log "[OK] $($r.name) added - assign it to the group of the PCs that get $($p.label), and exclude that group in the other language app$(if ($langApps.Count -gt 1) { 's' }) ($((@($langApps | ForEach-Object { $_.appName })) -join ', '))." }
    if ($r.ok) { $r.others = @($langApps | ForEach-Object { [string]$_.appName }) }
    return $r
}

function Global:Set-WebLanguagePreset {
    <#
      "Windows language and region" with another choice (2.51.0): the choice is kept with the app and its scripts are
      written again (Update-WebStarterScripts - the old ones go to Backups); Send to Intune then sends them.
    #>
    param($Data)
    $name = [string]$Data.name
    $p = Get-LanguagePreset ([string]$Data.preset)
    if (-not $p) { return @{ ok = $false; error = 'Choose one of the list.' } }
    $app = @((Read-WebCatalogRecords).Apps | Where-Object { $_.appName -eq $name }) | Select-Object -First 1
    if (-not $app) { return @{ ok = $false; error = "No app called '$name' in the catalog." } }
    $def = Get-WebStarterDefinition $app
    if (-not $def -or [string]$def.options -ne 'language') { return @{ ok = $false; error = "$name isn't the starter set's Windows language and region." } }
    # The choice is kept together with the scripts written for it (2.51.2) - not before, so a failed write leaves both as they were.
    $r = Update-WebStarterScripts @{ name = $app.appName; preset = [string]$p.id }
    if ($r.ok) { Write-Log "[OK] $($app.appName): $($p.label) now - Send to Intune sends it." }
    return $r
}

function Global:Get-WebScriptTextHash {
    # One SHA-256 over script texts, the same whatever their line endings or trailing blanks (2.38.79).
    param([string[]]$Texts)
    $joined = (@($Texts) | ForEach-Object { ([string]$_ -replace "`r`n", "`n").TrimEnd() }) -join "`n----`n"
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try { return (($sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($joined)) | ForEach-Object { $_.ToString('x2') }) -join '') } finally { $sha.Dispose() }
}

function Global:Get-WebUninstallPasswordFile {
    # 2.80.81: where a starter app that needs an uninstall password (Remove Cortex XDR, options = 'password') keeps it -
    # uninstall-password.txt in its packages folder: into its package only, never into its scripts. '' for other apps.
    param($App)
    $d = Get-WebStarterDefinition $App
    if (-not $d -or [string]$d.options -ne 'password') { return '' }
    return (Join-Path (Join-Path (Get-AppFolder -Kind Packages) (Get-SafeFileNameForApp -Name $App.appName)) 'uninstall-password.txt')
}

function Global:Get-WebUninstallPasswordState {
    # 2.80.81: whether the app needs an uninstall password and whether it is set - never the password itself.
    param($App)
    $f = Get-WebUninstallPasswordFile $App
    if (-not $f) { return $null }
    $set = $false; try { $set = (Test-Path -LiteralPath $f) -and [bool]([string](@(Get-Content -LiteralPath $f -ErrorAction Stop) | Select-Object -First 1)).Trim() } catch { $set = $false }
    return @{ needs = $true; set = $set }
}

function Global:Set-WebUninstallPassword {
    <#
      /api/app-uninstall-password (2.80.81): the uninstall password of an app that needs one (Remove Cortex XDR), into its
      packages folder - Build package and send it after. -clear takes it out. The password is never sent back nor logged.
    #>
    param($Data)
    $a = @((Read-WebCatalogRecords).Apps | Where-Object { $_.appName -eq [string]$Data.name }) | Select-Object -First 1
    if (-not $a) { return @{ ok = $false; error = 'Not in the catalog.' } }
    $f = Get-WebUninstallPasswordFile $a
    if (-not $f) { return @{ ok = $false; error = "$($a.appName) doesn't need an uninstall password." } }
    if ($Data.clear) {
        Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue
        Write-Log "[OK] $($a.appName): its uninstall password was taken out of its packages folder - Build package and send it."
        return @{ ok = $true; set = $false }
    }
    $pw = [string]$Data.password
    if (-not $pw.Trim()) { return @{ ok = $false; error = 'Type the uninstall password.' } }
    if ($pw.Length -gt 256 -or $pw -match '[\x00-\x1f]') { return @{ ok = $false; error = 'That password has a line break or control character in it - type it as Cortex XDR shows it.' } }
    [void](New-Item -ItemType Directory -Path (Split-Path $f) -Force)
    [System.IO.File]::WriteAllText($f, $pw.Trim(), (New-Object System.Text.UTF8Encoding($false)))
    Write-Log "[OK] $($a.appName): its uninstall password is set (in its packages folder) - Build package and send it."
    return @{ ok = $true; set = $true }
}

function Global:Get-WebStarterDefinition {
    # The starter set's script app an app came from (2.38.79): by the id it keeps - or, added before, by its name.
    param($App)
    if (-not $App -or ([string]$App.wingetId).Trim()) { return $null }
    $id = if ($App.metadata -and $App.metadata.PSObject.Properties['starterId']) { [string]$App.metadata.starterId } else { '' }
    $set = @(Get-ScriptStarterAppSet)
    # @(...) around the whole if: one hit stays a list (else $hit[0] was the first value of the entry itself).
    # By name only when its detection script says it came from the starter set (2.38.85): an app packaged by hand and
    # named like one ("TeamViewer") was offered "Update scripts" - and got TeamViewer's download scripts.
    $fromSet = $App.metadata -and $App.metadata.detectionRule -and [string]$App.metadata.detectionRule.Script_Content -like "*from Intune App Catalog's starter set*"
    if (-not $id -and -not $fromSet) { return $null }
    $hit = @(if ($id) { $set | Where-Object { $_.id -eq $id } } else { $set | Where-Object { $_.name -eq [string]$App.appName } })
    if ($hit.Count) { return $hit[0] }
    return $null
}

function Global:Get-WebStarterScriptState {
    # An app from the starter set's script apps against the scripts this version of the app ships (2.38.79):
    # @{ id; current = they are the same; edited = changed here since it was added ($null: not known - added before) }.
    param($App)
    $def = Get-WebStarterDefinition $App
    if (-not $def) { return $null }
    # A language app whose choice isn't known: not compared (it would be with another language's scripts).
    $lp = Get-WebAppLanguagePreset $App
    if ([string]$def.options -eq 'language' -and -not $lp) { return @{ id = [string]$def.id; name = [string]$def.name; current = $true; edited = $null } }
    $sc = Get-WebCleanupScripts $def $lp (Get-WebAppLanguageKey $App)
    $folder = Join-Path (Get-AppFolder -Kind Packages) (Get-SafeFileNameForApp -Name $App.appName)
    $read = { param($f) $p = Join-Path $folder $f; if (Test-Path -LiteralPath $p -PathType Leaf) { [System.IO.File]::ReadAllText($p) } else { '' } }
    $det = if ($App.metadata -and $App.metadata.detectionRule -and $App.metadata.detectionRule.PSObject.Properties['Script_Content']) { [string]$App.metadata.detectionRule.Script_Content } else { '' }
    $texts = @{ Install = (& $read 'Install.ps1'); Uninstall = (& $read 'Uninstall.ps1'); Detect = $det }
    $now = Get-WebScriptTextHash @($texts.Install, $texts.Uninstall, $texts.Detect)
    $added = if ($App.metadata.PSObject.Properties['starterScriptHash']) { [string]$App.metadata.starterScriptHash } else { '' }
    # Its $SettingsVersion raised by hand isn't "newer scripts" (2.54.5) - Get-StarterScriptsTarget compares without it.
    $target = Get-StarterScriptsTarget -Now $texts -Shipped @{ Install = $sc.Install; Uninstall = $sc.Uninstall; Detect = $sc.Detect }
    return @{ id = [string]$def.id; name = [string]$def.name; current = [bool]$target.Current; edited = $(if ($added) { $now -ne $added } else { $null }) }
}

function Global:Get-WebStarterDiff {
    # What Update scripts would change (2.38.98): each script as it is now (its packages folder, its detection rule) next
    # to the one this version ships, line by line. Nothing is written.
    param($Data)
    $name = [string]$Data.name
    $app = @((Read-WebCatalogRecords).Apps | Where-Object { $_.appName -eq $name }) | Select-Object -First 1
    if (-not $app) { return @{ ok = $false; error = "No app called '$name' in the catalog." } }
    $def = Get-WebStarterDefinition $app
    if (-not $def) { return @{ ok = $false; error = "$name isn't one of the starter set's script apps." } }
    $sc = Get-WebCleanupScripts $def (Get-WebAppLanguagePreset $app) (Get-WebAppLanguageKey $app)
    $folder = Join-Path (Get-AppFolder -Kind Packages) (Get-SafeFileNameForApp -Name $app.appName)
    $read = { param($f) $p = Join-Path $folder $f; if ((Test-Path -LiteralPath $p -PathType Leaf) -and -not (Test-WebPathThroughLink $p)) { [System.IO.File]::ReadAllText($p) } else { '' } }
    $detNow = [string]$(if ($app.metadata -and $app.metadata.detectionRule -and [string]$app.metadata.detectionRule.Type -eq 'Script') { $app.metadata.detectionRule.Script_Content })
    # What Update scripts writes (2.54.5): the shipped scripts with the version never lowered - shown as it will be.
    $sc = Get-StarterScriptsTarget -Now @{ Install = (& $read 'Install.ps1'); Uninstall = (& $read 'Uninstall.ps1'); Detect = $detNow } -Shipped @{ Install = $sc.Install; Uninstall = $sc.Uninstall; Detect = $sc.Detect }
    $files = foreach ($f in @(@{ file = 'Install.ps1'; now = (& $read 'Install.ps1'); new = [string]$sc.Install }, @{ file = 'Uninstall.ps1'; now = (& $read 'Uninstall.ps1'); new = [string]$sc.Uninstall }, @{ file = 'Detection script'; now = $detNow; new = [string]$sc.Detect })) {
        $d = Get-TextLineDiff ([string]$f.now).TrimStart([char]0xFEFF) ([string]$f.new).TrimStart([char]0xFEFF)
        [ordered]@{ file = $f.file; added = $d.Added; removed = $d.Removed; same = $d.Same; missing = -not [string]$f.now
            rows = @($d.Rows | ForEach-Object { [ordered]@{ op = $_.op; text = [string]$_.text; old = $_.old; new = $_.new } }) }
    }
    return @{ ok = $true; name = $app.appName; files = @($files) }
}

function Global:Update-WebStarterScripts {
    # Its scripts as this version of the app ships them (2.38.79): Install.ps1, Uninstall.ps1 and the detection script -
    # nothing else (App ID, groups, settings and the other files in its folder stay). The old ones go to Backups first.
    # Send to Intune then builds the package again and sends it.
    param($Data)
    $name = [string]$Data.name
    $app = @((Read-WebCatalogRecords).Apps | Where-Object { $_.appName -eq $name }) | Select-Object -First 1
    if (-not $app) { return @{ ok = $false; error = "No app called '$name' in the catalog." } }
    $def = Get-WebStarterDefinition $app
    if (-not $def) { return @{ ok = $false; error = "$name isn't one of the starter set's script apps." } }
    # A new choice (Language and region...): the scripts for it; else the one it has.
    $preset = if ([string]$def.options -eq 'language' -and $Data.preset -and (Get-LanguagePreset ([string]$Data.preset))) { [string]$Data.preset } else { Get-WebAppLanguagePreset $app }
    if ([string]$def.options -eq 'language' -and -not $preset) { return @{ ok = $false; error = "$name's language and region isn't known - choose it (its page > Language and region...)." } }
    $sc = Get-WebCleanupScripts $def $preset (Get-WebAppLanguageKey $app)
    $folder = Join-Path (Get-AppFolder -Kind Packages -Create) (Get-SafeFileNameForApp -Name $app.appName)
    [void](New-Item -ItemType Directory -Path $folder -Force)
    # Its version never lowered (2.54.5): raised by hand, it stays - and goes one up when the scripts change.
    $readNow = { param($f) $p = Join-Path $folder $f; if ((Test-Path -LiteralPath $p -PathType Leaf) -and -not (Test-WebPathThroughLink $p)) { [System.IO.File]::ReadAllText($p) } else { '' } }
    $detNow = [string]$(if ($app.metadata -and $app.metadata.detectionRule -and [string]$app.metadata.detectionRule.Type -eq 'Script') { $app.metadata.detectionRule.Script_Content })
    $sc = Get-StarterScriptsTarget -Now @{ Install = (& $readNow 'Install.ps1'); Uninstall = (& $readNow 'Uninstall.ps1'); Detect = $detNow } -Shipped @{ Install = $sc.Install; Uninstall = $sc.Uninstall; Detect = $sc.Detect }
    foreach ($f in 'Install.ps1', 'Uninstall.ps1') { if (Test-WebPathThroughLink (Join-Path $folder $f)) { return @{ ok = $false; error = "$f in its packages folder is a link - not written." } } }
    $bk = Join-Path (Join-Path (Get-AppFolder -Kind Backups -Create) ('starter-update_' + (Get-Date -Format 'yyyy-MM-dd_HHmmss'))) (Split-Path $folder -Leaf)
    [void](New-Item -ItemType Directory -Path $bk -Force)
    foreach ($f in 'Install.ps1', 'Uninstall.ps1') { $p = Join-Path $folder $f; if (Test-Path -LiteralPath $p) { Copy-Item -LiteralPath $p -Destination $bk -Force } }
    if ($app.metadata -and $app.metadata.detectionRule) { ($app.metadata.detectionRule | ConvertTo-Json -Depth 5) | Set-Content -LiteralPath (Join-Path $bk 'detection-rule.json') -Encoding UTF8 }
    $utf8 = New-Object System.Text.UTF8Encoding($true)
    [System.IO.File]::WriteAllText((Join-Path $folder 'Install.ps1'), (ConvertTo-CanonicalLineEndings $sc.Install), $utf8)
    [System.IO.File]::WriteAllText((Join-Path $folder 'Uninstall.ps1'), (ConvertTo-CanonicalLineEndings $sc.Uninstall), $utf8)
    $rule = [pscustomobject][ordered]@{ Type = 'Script'; Script_Content = (ConvertTo-CanonicalLineEndings $sc.Detect).TrimEnd() }
    $id = [string]$def.id; $hash = Get-WebScriptTextHash @($sc.Install, $sc.Uninstall, $sc.Detect)
    try {
        # The notes stay as they are (2.38.85: they were replaced by the starter set's, unbacked).
        [void](Update-WebCatalogApp -Name $app.appName -Change { param($a) $a.metadata.detectionRule = $rule
            if ($preset) { $a.metadata | Add-Member -NotePropertyName languagePreset -NotePropertyValue $preset -Force }
            # The time the app's scripts need (2.52.0) - raised for apps added before it was (the language app: 2 hours).
            if ([string]$def.options -eq 'language' -and [int]$a.metadata.installTimeMinutes -lt 120) { $a.metadata | Add-Member -NotePropertyName installTimeMinutes -NotePropertyValue 120 -Force }
            $a.metadata | Add-Member -NotePropertyName starterId -NotePropertyValue $id -Force; $a.metadata | Add-Member -NotePropertyName starterScriptHash -NotePropertyValue $hash -Force }.GetNewClosure())
    }
    catch { return @{ ok = $false; error = "The scripts are written, but saving the detection rule failed: $($_.Exception.Message) - the old ones are in $bk." } }
    Write-Log "[OK] $($app.appName): its scripts are the ones of this version now - the old ones are in $bk. Send to Intune builds and sends them."
    return @{ ok = $true; name = $app.appName; backup = $bk }
}

function Global:Invoke-WebSetupReapply {
    # "Apply again on all PCs..." (2.80.47): a set-up app's next rollout round - in Install.ps1 and its detection script
    # alike - so it runs once more on every PC (it runs once per PC and round). The old ones go to Backups; the package is
    # built and sent after (the page does that).
    param($Data)
    $name = [string]$Data.name
    $app = @((Read-WebCatalogRecords).Apps | Where-Object { $_.appName -eq $name }) | Select-Object -First 1
    if (-not $app) { return @{ ok = $false; error = "No app called '$name' in the catalog." } }
    $folder = Join-Path (Get-AppFolder -Kind Packages) (Get-SafeFileNameForApp -Name $app.appName)
    $inst = Join-Path $folder 'Install.ps1'
    if (-not (Test-Path -LiteralPath $inst -PathType Leaf) -or (Test-WebPathThroughLink $inst)) { return @{ ok = $false; error = "$name has no Install.ps1 in its packages folder." } }
    $det = [string]$(if ($app.metadata -and $app.metadata.detectionRule -and [string]$app.metadata.detectionRule.Type -eq 'Script') { $app.metadata.detectionRule.Script_Content })
    $instText = [System.IO.File]::ReadAllText($inst)
    $now = [Math]::Max((Get-RolloutRound $instText), (Get-RolloutRound $det))
    if (-not (Get-RolloutRound $instText) -or -not (Get-RolloutRound $det)) { return @{ ok = $false; error = "$name's scripts have no rollout round yet - Update scripts first (its page), then try again." } }
    $next = $now + 1
    $uni = Join-Path $folder 'Uninstall.ps1'
    $uniText = if ((Test-Path -LiteralPath $uni -PathType Leaf) -and -not (Test-WebPathThroughLink $uni)) { [System.IO.File]::ReadAllText($uni) } else { $null }
    $bk = Join-Path (Join-Path (Get-AppFolder -Kind Backups -Create) ('reapply_' + (Get-Date -Format 'yyyy-MM-dd_HHmmss'))) (Split-Path $folder -Leaf)
    [void](New-Item -ItemType Directory -Path $bk -Force)
    Copy-Item -LiteralPath $inst -Destination $bk -Force
    if ($null -ne $uniText) { Copy-Item -LiteralPath $uni -Destination $bk -Force }
    ($app.metadata.detectionRule | ConvertTo-Json -Depth 5) | Set-Content -LiteralPath (Join-Path $bk 'detection-rule.json') -Encoding UTF8
    $utf8 = New-Object System.Text.UTF8Encoding($true)
    $newInst = Set-RolloutRound $instText $next; $newDet = Set-RolloutRound $det $next
    [System.IO.File]::WriteAllText($inst, $newInst, $utf8)
    # The three are one text (review 2.80.47): the uninstall script gets the round too.
    $newUni = if ($null -ne $uniText) { Set-RolloutRound $uniText $next } else { $null }
    if ($null -ne $newUni) { [System.IO.File]::WriteAllText($uni, $newUni, $utf8) }
    $rule = [pscustomobject][ordered]@{ Type = 'Script'; Script_Content = $newDet }
    # Not "changed here" afterwards (review 2.80.47): the starter scripts' hash follows - only when it matched before, so
    # scripts really edited here stay said as such.
    $oldHash = Get-WebScriptTextHash @($instText, [string]$uniText, $det)
    $newHash = if ([string]$app.metadata.starterScriptHash -eq $oldHash) { Get-WebScriptTextHash @($newInst, [string]$newUni, $newDet) } else { $null }
    try { [void](Update-WebCatalogApp -Name $app.appName -Change { param($a) $a.metadata.detectionRule = $rule; if ($newHash) { $a.metadata | Add-Member -NotePropertyName starterScriptHash -NotePropertyValue $newHash -Force } }.GetNewClosure()) }
    catch { return @{ ok = $false; error = "Install.ps1 has round $next now, but saving the detection rule failed: $($_.Exception.Message) - the old ones are in $bk." } }
    Write-Log "[OK] ${name}: rollout round $next - it runs once more on every PC once it is built and sent. The old scripts are in $bk."
    return @{ ok = $true; name = $app.appName; round = $next; backup = $bk }
}

function Global:Add-WebOfficeApp {
    # Microsoft 365 Apps into the catalog (2.38.21): Intune's own Office app with Get-OfficeDefaultSettings - changed in the editor.
    param($Groups, [object[]]$Apps, [string]$Name, $Settings)
    $twin = @($Apps | Where-Object { $_.office }) | Select-Object -First 1
    if ($twin) { return @{ ok = $false; error = "already in the catalog as $($twin.appName)" } }
    $name = if ($Name) { $Name.Trim() -replace '\s+', ' ' } else { 'Microsoft 365 Apps' }
    if (-not $Name -and (Test-WebAddName $name $Apps)) { $name = 'Microsoft 365 Apps for enterprise' }
    $why = Test-WebAddName $name $Apps
    if ($why) { return @{ ok = $false; error = $why } }
    $edit = [pscustomobject]@{ appName = $name; wingetId = ''; appId = ''; requiredFor = $Groups.Required; availableFor = $Groups.Available; uninstallFor = @(); excludeFor = $Groups.Exclude
        managedUpdates = $false; office = $(if ($Settings) { ConvertTo-OfficeSettings $Settings } else { Get-OfficeDefaultSettings })
        metadata = [pscustomobject]@{ description = 'Microsoft 365 Apps for Windows: Word, Excel, PowerPoint, Outlook, OneNote and Teams.'; publisher = 'Microsoft'
            informationUrl = 'https://www.microsoft.com/microsoft-365'; privacyUrl = 'https://privacy.microsoft.com/privacystatement'; appVersion = ''
            # No developer or notes of its own (2.38.54): filler that Intune didn't have for an app sent before 2.38.42 -
            # Read from Intune and Checks kept showing them as differences. Who makes it is the publisher, Microsoft.
            owner = [string]$Global:App.DefaultAppSettings.DefaultOwner; developer = ''; notes = ''
            installCommand = ''; uninstallCommand = '' } }
    $r = Save-WebApp @{ originalName = ''; version = ''; app = $edit }
    if ($r.ok) { Write-Log "[OK] $($r.name) added: Microsoft 365 Apps ($(Get-OfficeSettingsSummary $edit.office))." }
    return $r
}

function Global:Add-WebOfficeFromDialog {
    # Add apps > Microsoft 365 (2.38.24): its name, settings and the dialog's groups. @{ ok; name } or @{ ok = $false; error }.
    param($Data)
    $s = ConvertTo-OfficeSettings $Data.office
    if (-not $s) { return @{ ok = $false; error = 'No Microsoft 365 settings were sent.' } }
    if (@($s.excluded).Count -ge @((Get-OfficeAppKeys).Keys).Count) { return @{ ok = $false; error = 'Every app is left out - keep at least one.' } }
    $r = Add-WebOfficeApp -Groups (Get-WebAddGroupLists $Data) -Apps @((Read-WebCatalogRecords).Apps) -Name ([string]$Data.name) -Settings $s
    if (-not $r.ok -and $r.error -like 'already in the catalog as*') { $r.error = "Microsoft 365 Apps is $($r.error) - there is one per catalog; change its settings in the editor." }
    return $r
}

# ---------------------------------------------------------------- an installer, uploaded

function Global:Get-WebUploads {
    if (-not $Global:App.Uploads) { $Global:App.Uploads = [hashtable]::Synchronized(@{}) }
    return $Global:App.Uploads
}

function Global:Start-WebUpload {
    # Begins an installer upload: an .msi or .exe of at most 8 GB, into a temporary file of its own. @{ ok; uploadId }.
    param($Data)
    $name = [System.IO.Path]::GetFileName(([string]$Data.fileName).Trim())
    $size = [long]0; [void][long]::TryParse([string]$Data.size, [ref]$size)
    # An export of apps to import (2.38.65): a .zip of up to 64 GB, kept as it is - Import reads it.
    $library = [string]$Data.purpose -eq 'library'
    if ($library) {
        if ($name -notmatch '^[^<>:"/\\|?*\x00-\x1F]{1,150}\.zip$') { return @{ ok = $false; error = 'Choose the .zip an export made (the file name may not hold < > : " / \ | ? *).' } }
        if ($size -le 0 -or $size -gt 64GB) { return @{ ok = $false; error = 'The .zip must be between 1 byte and 64 GB.' } }
    }
    elseif ($name -notmatch '^[^<>:"/\\|?*\x00-\x1F]{1,150}\.(msi|exe|zip)$') { return @{ ok = $false; error = 'Choose an .msi or .exe installer, or a .zip of its folder (the file name may not hold < > : " / \ | ? *).' } }
    elseif ($size -le 0 -or $size -gt 8GB) { return @{ ok = $false; error = 'The installer must be between 1 byte and 8 GB.' } }
    $uploads = Get-WebUploads
    # Unfinished uploads older than a day go (a closed tab never finishes its own).
    Remove-WebStaleUploads $uploads
    $id = [guid]::NewGuid().ToString('N')
    $dir = Join-Path ([System.IO.Path]::GetTempPath()) "intunecat-upload-$id"
    [void](New-Item -ItemType Directory -Path $dir -Force)
    $uploads[$id] = @{ Path = (Join-Path $dir $name); FileName = $name; Size = $size; Received = [long]0; Started = (Get-Date); Info = $null
        Kind = $(if ($library) { 'library' } elseif ($name -match '(?i)\.zip$') { 'zip' } else { 'file' }); Root = (Join-Path $dir 'tree'); Setup = '' }
    [System.IO.File]::WriteAllBytes($uploads[$id].Path, [byte[]]@())
    return @{ ok = $true; uploadId = $id }
}

function Global:Remove-WebStaleUploads {
    # Unfinished uploads older than a day go (a closed tab never finishes its own) - their whole temporary folder.
    param($Uploads)
    foreach ($k in @($Uploads.Keys)) { if ($Uploads[$k].Started -lt (Get-Date).AddDays(-1)) { Remove-Item -LiteralPath (Split-Path $Uploads[$k].Path -Parent) -Recurse -Force -ErrorAction SilentlyContinue; $Uploads.Remove($k) } }
}

function Global:Start-WebFolderUpload {
    <#
      Begins a folder upload (2.34.0): -files @(@{ path; size }) - paths relative to the folder, each one checked
      (Test-PackageRelativePath: nothing can land outside it), at most 5000 files and 8 GB. The files then come
      piece by piece (Add-WebUploadChunk with -index), into a temporary folder of their own.
    #>
    param($Data)
    $list = @($Data.files)
    if (-not $list.Count) { return @{ ok = $false; error = 'The folder is empty.' } }
    if ($list.Count -gt 5000) { return @{ ok = $false; error = "The folder holds $($list.Count) files - at most 5000 go into one package." } }
    $seen = @{}; [long]$total = 0
    $files = New-Object System.Collections.Generic.List[object]
    foreach ($f in $list) {
        $p = ([string]$f.path) -replace '/', '\'
        if (-not (Test-PackageRelativePath $p)) { return @{ ok = $false; error = "'$($f.path)' isn't a name a package file can have - nothing was uploaded." } }
        $key = $p.ToLowerInvariant()
        if ($seen.ContainsKey($key)) { return @{ ok = $false; error = "'$p' is in the folder twice." } }
        $seen[$key] = $true
        $size = [long]0; [void][long]::TryParse([string]$f.size, [ref]$size)
        if ($size -lt 0) { return @{ ok = $false; error = "'$p' has no size." } }
        $total += $size
        $files.Add(@{ Path = $p; Size = $size; Received = [long]0 })
    }
    if ($total -gt 8GB) { return @{ ok = $false; error = 'The folder is larger than 8 GB.' } }
    $uploads = Get-WebUploads
    Remove-WebStaleUploads $uploads
    $id = [guid]::NewGuid().ToString('N')
    $dir = Join-Path ([System.IO.Path]::GetTempPath()) "intunecat-upload-$id"
    $root = Join-Path $dir 'tree'
    [void](New-Item -ItemType Directory -Path $root -Force)
    $sep = [System.IO.Path]::DirectorySeparatorChar
    # Every file made now - empty ones need no piece.
    foreach ($f in $files) {
        $dest = Join-Path $root ($f.Path -replace '\\', $sep)
        $d = Split-Path -Parent $dest; if (-not (Test-Path -LiteralPath $d)) { [void](New-Item -ItemType Directory -Path $d -Force) }
        [System.IO.File]::WriteAllBytes($dest, [byte[]]@())
    }
    $name = ([string]$Data.folderName).Trim(); if (-not $name -or $name -match '[\\/:*?"<>|]') { $name = 'folder' }
    $uploads[$id] = @{ Path = (Join-Path $dir '.folder'); FileName = $name; Size = $total; Received = [long]0; Started = (Get-Date); Info = $null; Kind = 'folder'; Root = $root; Files = $files.ToArray(); Setup = '' }
    return @{ ok = $true; uploadId = $id }
}

function Global:Add-WebUploadChunk {
    # One piece of an upload (base64, at most 6 MB), at the offset the server expects next. One piece of an upload at
    # a time (2.38.0): two sent at once both passed the offset check, and both were appended.
    param($Data)
    $u = (Get-WebUploads)[[string]$Data.uploadId]
    if (-not $u) { return @{ ok = $false; error = 'That upload is no longer known - start again.' } }
    [System.Threading.Monitor]::Enter($u)
    try { return (Add-WebUploadChunkHeld -Upload $u -Data $Data) }
    finally { [System.Threading.Monitor]::Exit($u) }
}

function Global:Add-WebUploadChunkHeld {
    # Add-WebUploadChunk with the upload held.
    param($Upload, $Data)
    $u = $Upload
    $offset = [long]0; [void][long]::TryParse([string]$Data.offset, [ref]$offset)
    if ($u.Kind -eq 'folder') {
        # One piece of one of the folder's files (-index), in order.
        $i = -1; [void][int]::TryParse([string]$Data.index, [ref]$i)
        if ($i -lt 0 -or $i -ge @($u.Files).Count) { return @{ ok = $false; error = 'No such file in this upload.' } }
        $f = $u.Files[$i]
        if ($offset -ne $f.Received) { return @{ ok = $false; error = "Upload out of order (expected byte $($f.Received) of $($f.Path))."; expected = $f.Received } }
        try { $bytes = [Convert]::FromBase64String([string]$Data.data) } catch { return @{ ok = $false; error = 'A piece of the upload was damaged.' } }
        if ($bytes.Length -eq 0 -or $bytes.Length -gt 6MB -or $f.Received + $bytes.Length -gt $f.Size) { return @{ ok = $false; error = "That piece is larger than $($f.Path)." } }
        $fs = [System.IO.File]::Open((Join-Path $u.Root ($f.Path -replace '\\', [System.IO.Path]::DirectorySeparatorChar)), [System.IO.FileMode]::Append, [System.IO.FileAccess]::Write)
        try { $fs.Write($bytes, 0, $bytes.Length) } finally { $fs.Dispose() }
        $f.Received += $bytes.Length; $u.Received += $bytes.Length
        return @{ ok = $true; received = $u.Received; fileReceived = $f.Received }
    }
    if ($offset -ne $u.Received) { return @{ ok = $false; error = "Upload out of order (expected byte $($u.Received))."; expected = $u.Received } }
    try { $bytes = [Convert]::FromBase64String([string]$Data.data) } catch { return @{ ok = $false; error = 'A piece of the upload was damaged.' } }
    if ($bytes.Length -eq 0 -or $bytes.Length -gt 6MB -or $u.Received + $bytes.Length -gt $u.Size) { return @{ ok = $false; error = 'That piece is larger than the file.' } }
    $fs = [System.IO.File]::Open($u.Path, [System.IO.FileMode]::Append, [System.IO.FileAccess]::Write)
    try { $fs.Write($bytes, 0, $bytes.Length) } finally { $fs.Dispose() }
    $u.Received += $bytes.Length
    return @{ ok = $true; received = $u.Received }
}

function Global:Get-WebInstallerFacts {
    <#
      What an installer says about itself: an MSI's ProductName,
      ProductVersion, Manufacturer and ProductCode (Windows Installer); an
      EXE's product name, company and version, and its maker (Inno Setup,
      NSIS, ...). Off Windows only the file name is known.
    #>
    param([string]$Path)
    $info = [ordered]@{ Kind = ([System.IO.Path]::GetExtension($Path)).TrimStart('.').ToLowerInvariant(); FileName = [System.IO.Path]::GetFileName($Path); ProductName = ''; Manufacturer = ''; ProductVersion = ''; ProductCode = ''; ExeKind = ''; Signer = '' }
    if ($info.Kind -eq 'msi') {
        # Windows Installer on Windows, msitools on Linux (the container).
        $props = Get-MsiPropertyValues -Path $Path -Names @('ProductName', 'ProductVersion', 'Manufacturer', 'ProductCode')
        foreach ($k in @($props.Keys)) { $info[$k] = [string]$props[$k] }
    }
    else {
        # What it says about itself - read by Windows, or (the server) from its version block in the file:
        # Inno Setup and NSIS installers name the app and its version there (2.35.0).
        try {
            $vs = Get-ExeVersionStrings -Path $Path
            $info.ProductName = [string]$vs.ProductName; $info.Manufacturer = [string]$vs.CompanyName
            # A setup's own description ("Contoso Setup") isn't the app's name.
            if (-not $info.ProductName -and $vs.FileDescription -and $vs.FileDescription -notmatch '(?i)\b(setup|install(er)?)\b') { $info.ProductName = [string]$vs.FileDescription }
            $info.ProductVersion = Get-ExeVersionText -Path $Path
            if (-not $info.ProductVersion -and $vs.ProductVersion) { $info.ProductVersion = ([string]$vs.ProductVersion -replace ',\s*', '.') }
        }
        catch { }
        try {
            $fs = [System.IO.File]::OpenRead($Path)
            try { $buf = New-Object byte[] ([Math]::Min($fs.Length, 4MB)); [void]$fs.Read($buf, 0, $buf.Length) } finally { $fs.Dispose() }
            $info.ExeKind = Get-InstallerKind ([Text.Encoding]::ASCII.GetString($buf) + [Text.Encoding]::Unicode.GetString($buf))
        }
        catch { }
    }
    if (Get-Command Get-AuthenticodeSignature -ErrorAction SilentlyContinue) {
        try { $sig = Get-AuthenticodeSignature -LiteralPath $Path; if ($sig.Status -eq 'Valid') { $info.Signer = [string]$sig.SignerCertificate.Subject } } catch { }
    }
    return $info
}

function Global:Complete-WebUpload {
    # The upload is whole: read the installer and propose how to add it.
    param($Data)
    $u = (Get-WebUploads)[[string]$Data.uploadId]
    if (-not $u) { return @{ ok = $false; error = 'That upload is no longer known - start again.' } }
    if ($u.Received -ne $u.Size) { return @{ ok = $false; error = "Only $($u.Received) of $($u.Size) bytes arrived - start again." } }
    # An export to import: kept as it is - /api/library-import-preview reads it.
    if ($u.Kind -eq 'library') { return @{ ok = $true; uploadId = [string]$Data.uploadId } }
    if ($u.Kind -eq 'file') {
        $u.Info = Get-WebInstallerFacts $u.Path
        $u.Proposal = Get-InstallerProposal $u.Info
        return (Get-WebUploadAnswer $u)
    }
    # A .zip: unpacked without trusting it (Expand-ZipSafely); one folder at its top is the folder itself.
    if ($u.Kind -eq 'zip') {
        try { [void](Expand-ZipSafely -ZipPath $u.Path -Destination $u.Root) }
        catch { Remove-Item -LiteralPath $u.Root -Recurse -Force -ErrorAction SilentlyContinue; return @{ ok = $false; error = $_.Exception.Message } }
        Remove-Item -LiteralPath $u.Path -Force -ErrorAction SilentlyContinue
        $top = @(Get-ChildItem -LiteralPath $u.Root -Force)
        if ($top.Count -eq 1 -and $top[0].PSIsContainer) { $u.Root = $top[0].FullName; $u.TopFolder = $top[0].Name }
        if (-not @(Get-PackageFolderFiles $u.Root).Count) { return @{ ok = $false; error = 'The .zip holds no files.' } }
        $u.FileName = [System.IO.Path]::GetFileNameWithoutExtension($u.FileName)
    }
    $cands = @(Get-SetupFileCandidates (Get-PackageFolderFiles $u.Root))
    $u.Setup = $(if ($cands.Count) { [string]$cands[0].path } else { '' })
    Set-WebUploadProposal $u
    return (Get-WebUploadAnswer $u)
}

function Global:Set-WebUploadProposal {
    <#
      What an uploaded folder's setup file proposes ($u.Setup, a path in it): an .msi or .exe as a single
      installer does (its path in the commands); the PSADT 4 launcher its Install/Uninstall commands; an
      install.ps1 64-bit PowerShell. Nothing for none - the commands are then written in the editor.
    #>
    param($u)
    $rel = [string]$u.Setup
    $none = [ordered]@{ Name = [string]$u.FileName; Publisher = ''; Version = ''; InstallCommand = ''; UninstallCommand = ''; Detection = $null; NeedsUninstallScript = $false; Notes = @(); ManagedOk = $false }
    $u.Info = $null
    if (-not $rel) { $none.Notes = @('No installer found in it - choose the setup file, or write the commands in the editor.'); $u.Proposal = $none; return }
    $leaf = ($rel -split '[\\/]')[-1]
    $ps = '%SystemRoot%\sysnative\WindowsPowerShell\v1.0\powershell.exe -NoProfile -ExecutionPolicy Bypass -File'
    # In quotes when it needs them (2.38.0): "My App\install.ps1" ran ".\My" with "App\install.ps1" as its argument.
    $quote = { param([string]$p) if ($p -match '[^\w.\\\-]') { '"' + $p + '"' } else { $p } }
    if ($leaf -ieq 'Invoke-AppDeployToolkit.exe' -or $leaf -ieq 'Invoke-AppDeployToolkit.ps1') {
        $run = if ($leaf -ieq 'Invoke-AppDeployToolkit.exe') { & $quote $rel } else { "$ps $(& $quote $rel)" }
        $none.InstallCommand = "$run -DeploymentType Install -DeployMode Silent"; $none.UninstallCommand = "$run -DeploymentType Uninstall -DeployMode Silent"
        $none.Notes = @('A PSADT 4 package - set its detection rule in the editor (Detection).')
        $u.Proposal = $none; return
    }
    if ($leaf -ieq 'install.ps1') {
        $dir = Split-Path -Parent $rel
        $none.InstallCommand = "$ps $(& $quote ".\$rel")"
        # Its uninstall and detection scripts beside it (2.38.126), whatever their case - the server's file system tells
        # Uninstall.ps1 from uninstall.ps1, and only the second was found. Detect.ps1 / Detection.ps1 becomes the
        # detection rule (Intune runs it on its own, so it is read in now - it goes into the package too, unused there).
        $here = Join-Path $u.Root ($dir -replace '\\', [System.IO.Path]::DirectorySeparatorChar)
        $sib = @(Get-ChildItem -LiteralPath $here -File -Filter '*.ps1' -ErrorAction SilentlyContinue)
        $unFile = $sib | Where-Object { $_.Name -ieq 'uninstall.ps1' } | Select-Object -First 1
        if ($unFile) { $un = if ($dir) { "$dir\$($unFile.Name)" } else { $unFile.Name }; $none.UninstallCommand = "$ps $(& $quote ".\$un")" }
        $detFile = $sib | Where-Object { $_.Name -match '^(?i)detect(ion)?\.ps1$' } | Select-Object -First 1
        $notes = @()
        if ($detFile -and $detFile.Length -le 65536) {
            $text = [System.IO.File]::ReadAllText($detFile.FullName)
            if ($text.Trim()) { $none.Detection = [ordered]@{ Type = 'Script'; Script_Content = (ConvertTo-CanonicalLineEndings $text).TrimEnd() }; $none.DetectionFrom = [string]$detFile.Name }
        }
        if (-not $none.Detection) { $notes += 'A script package - set its detection rule in the editor (Detection), or put a Detect.ps1 beside Install.ps1.' }
        if (-not $unFile) { $notes += 'No Uninstall.ps1 beside it - write the uninstall command in the editor, or put one in the folder.' }
        # Into the user's profile only (%APPDATA%, HKCU): installed as the signed-in user - as SYSTEM it went into SYSTEM's own.
        $inst = ''; try { $inst = [System.IO.File]::ReadAllText((Join-Path $u.Root ($rel -replace '\\', [System.IO.Path]::DirectorySeparatorChar))) } catch { }
        $userish = $inst -match '(?i)\$env:(APPDATA|LOCALAPPDATA|USERPROFILE)|HKCU:|HKEY_CURRENT_USER'
        $machine = $inst -match '(?i)HKLM:|HKEY_LOCAL_MACHINE|\$env:(windir|SystemRoot|ProgramData|ProgramFiles)|Program Files'
        if ($userish -and -not $machine) { $none.InstallContext = 'User'; $notes += 'It writes into the signed-in user''s profile - it installs as the user (Install context User; the editor''s Program tab changes it).' }
        else { $notes += 'It installs as SYSTEM (the editor''s Program tab: Install context User for what goes into the signed-in user''s profile).' }
        $none.Notes = $notes
        $u.Proposal = $none; return
    }
    $u.Info = Get-WebInstallerFacts (Join-Path $u.Root ($rel -replace '\\', [System.IO.Path]::DirectorySeparatorChar))
    $u.Info.FileName = $rel
    $u.Proposal = Get-InstallerProposal $u.Info
    # A name only like "setup" or "install" says nothing - the folder's own name does.
    if (-not ([string]$u.Proposal.Name).Trim() -or ([string]$u.Proposal.Name) -match '^(?i)(setup|install|installer)\d*$') { $u.Proposal.Name = [string]$u.FileName }
}

function Global:Get-WebUploadAnswer {
    # What the page shows of a finished upload: the installer's facts and proposal, and for a folder its files and setup choices.
    param($u)
    $p = $u.Proposal; $i = $u.Info
    $apps = @((Read-WebCatalogRecords).Apps)
    $out = [ordered]@{ ok = $true; fileName = $u.FileName; size = $u.Size; kind = $(if ($i) { $i.Kind } else { '' }); exeKind = $(if ($i) { $i.ExeKind } else { '' }); signer = $(if ($i) { $i.Signer } else { '' }); productCode = $(if ($i) { $i.ProductCode } else { '' })
        name = $p.Name; publisher = $p.Publisher; version = $p.Version; installCommand = $p.InstallCommand; uninstallCommand = $p.UninstallCommand
        detection = $(if ($p.Detection) { $p.Detection.Type } else { '' }); detectionFrom = [string]$p.DetectionFrom; managedOk = [bool]$p.ManagedOk; notes = @($p.Notes); nameProblem = (Test-WebAddName $p.Name $apps); folder = ($u.Kind -ne 'file') }
    if ($u.Kind -ne 'file') {
        $files = @(Get-PackageFolderFiles $u.Root)
        $out.fileCount = $files.Count
        # 2.62.3: the name of a folder of its own, if it goes into one - the .zip's top folder, else the upload's name.
        $out.folderName = [string]$(if ($u.TopFolder) { $u.TopFolder } else { $u.FileName })
        # Summed by hand (2.38.126): Measure-Object reads no property of a hashtable - every folder was "1 KB".
        $sum = [long]0; foreach ($f in $files) { $sum += [long]$f.size }
        $out.size = $sum
        $out.files = @($files | Select-Object -First 300)
        $out.candidates = @(Get-SetupFileCandidates $files | ForEach-Object { $_.path })
        $out.setup = [string]$u.Setup
    }
    return $out
}

function Global:Set-WebUploadSetup {
    # Another setup file for an uploaded folder (one of its files): the proposal is made again from it.
    param($Data)
    $u = (Get-WebUploads)[[string]$Data.uploadId]
    if (-not $u -or $u.Kind -eq 'file' -or -not $u.Proposal) { return @{ ok = $false; error = 'That upload is no longer known - start again.' } }
    $rel = ([string]$Data.setup) -replace '/', '\'
    if ($rel -and -not ((Test-PackageRelativePath $rel) -and (Test-Path -LiteralPath (Join-Path $u.Root ($rel -replace '\\', [System.IO.Path]::DirectorySeparatorChar)) -PathType Leaf))) { return @{ ok = $false; error = "'$rel' isn't a file of this folder." } }
    $u.Setup = $rel
    Set-WebUploadProposal $u
    return (Get-WebUploadAnswer $u)
}

function Global:Test-WebPathThroughLink {
    <#
      Whether -Path, or any folder on the way to it below the Packages root, is a link (symlink or junction) - '' when
      none is, else the part that is (2.38.31). Writing or deleting through one would reach another place on disk.
    #>
    param([string]$Path)
    $root = [System.IO.Path]::GetFullPath((Get-AppFolder -Kind Packages)).TrimEnd('\', '/')
    $full = [System.IO.Path]::GetFullPath($Path)
    if (-not $full.StartsWith($root, [StringComparison]::OrdinalIgnoreCase)) { return $full }
    $p = $full
    while ($p -and $p.Length -gt $root.Length) {
        if (Test-Path -LiteralPath $p) { if ((Get-Item -LiteralPath $p -Force).Attributes -band [System.IO.FileAttributes]::ReparsePoint) { return $p } }
        $p = Split-Path -Parent $p
    }
    return ''
}

function Global:Remove-WebTreeNoFollow {
    <#
      Deletes -Path and what is in it without following links (2.38.34): a junction or symlink inside is removed as the
      link itself - Windows PowerShell's Remove-Item -Recurse could empty the folder it points to first.
    #>
    param([string]$Path)
    $item = Get-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
    if (-not $item) { return }
    if ($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
        if ($item.PSIsContainer) { [System.IO.Directory]::Delete($item.FullName, $false) } else { [System.IO.File]::Delete($item.FullName) }
        return
    }
    # Errors stop here (a locked file): a folder left with children must never reach a Confirm prompt - nobody answers it.
    if ($item.PSIsContainer) {
        foreach ($c in @(Get-ChildItem -LiteralPath $item.FullName -Force -ErrorAction Stop)) { Remove-WebTreeNoFollow $c.FullName }
        # A read-only folder (Remove-Item -Force took those): the attribute off first.
        if ($item.Attributes -band [System.IO.FileAttributes]::ReadOnly) { $item.Attributes = $item.Attributes -band (-bnot [System.IO.FileAttributes]::ReadOnly) }
        [System.IO.Directory]::Delete($item.FullName, $false)
    }
    else { Remove-Item -LiteralPath $item.FullName -Force -ErrorAction Stop }
}

function Global:Copy-WebUploadInto {
    # The uploaded installer (or the uploaded folder's files) into -Folder; -Replace empties it first. The paths written.
    param($u, [string]$Folder, [switch]$Replace)
    # Links checked before anything is deleted or written (2.38.31: Replace emptied a linked folder's target first).
    $link = Test-WebPathThroughLink $Folder
    if ($link) { throw "The package folder goes through a link ($link) - nothing was changed." }
    if ($Replace -and (Test-Path -LiteralPath $Folder)) { foreach ($c in @(Get-ChildItem -LiteralPath $Folder -Force)) { Remove-WebTreeNoFollow $c.FullName } }
    if (-not (Test-Path -LiteralPath $Folder)) { [void](New-Item -ItemType Directory -Path $Folder -Force) }
    # A file it replaces goes to Backups first (2.38.23) - like a save in the script editor; links are never written through.
    $keep = {
        param($dest)
        if (-not (Test-Path -LiteralPath $dest -PathType Leaf)) { return }
        if ((Get-Item -LiteralPath $dest -Force).Attributes -band [System.IO.FileAttributes]::ReparsePoint) { throw "$(Split-Path $dest -Leaf) in the package folder is a link - not replaced." }
        $dir = Join-Path (Join-Path (Get-AppFolder -Kind Backups -Create) ('upload-replaced_' + (Get-Date -Format 'yyyy-MM-dd'))) (Split-Path $Folder -Leaf)
        if (-not (Test-Path -LiteralPath $dir)) { [void](New-Item -ItemType Directory -Path $dir -Force) }
        $copy = Join-Path $dir ("$(Get-Date -Format 'HHmmss')_" + (Split-Path $dest -Leaf)); $n = 1
        while (Test-Path -LiteralPath $copy) { $n++; $copy = Join-Path $dir ("$(Get-Date -Format 'HHmmss')-$($n)_" + (Split-Path $dest -Leaf)) }
        Copy-Item -LiteralPath $dest -Destination $copy
        Add-WebCopyRecord $copy
    }
    if ((Test-Path -LiteralPath $Folder) -and ((Get-Item -LiteralPath $Folder -Force).Attributes -band [System.IO.FileAttributes]::ReparsePoint)) { throw "The package folder is a link - nothing was copied into it." }
    if ($u.Kind -eq 'file') { $dest = Join-Path $Folder $u.FileName; & $keep $dest; Copy-Item -LiteralPath $u.Path -Destination $dest -Force; return @($u.FileName) }
    $sep = [System.IO.Path]::DirectorySeparatorChar
    $written = foreach ($f in @(Get-PackageFolderFiles $u.Root)) {
        $dest = Join-Path $Folder ($f.path -replace '\\', $sep)
        $d = Split-Path -Parent $dest; if (-not (Test-Path -LiteralPath $d)) { [void](New-Item -ItemType Directory -Path $d -Force) }
        $link = Test-WebPathThroughLink $dest
        if ($link) { throw "$($f.path): its path in the package goes through a link ($link) - nothing more was copied." }
        if (-not $Replace) { & $keep $dest }
        Copy-Item -LiteralPath (Join-Path $u.Root ($f.path -replace '\\', $sep)) -Destination $dest -Force
        $f.path
    }
    return @($written)
}

function Global:ConvertTo-WebAddDetection {
    <#
      Detected by from the Add apps dialog: a file (exists, or version at least) or a registry value (key exists, or a
      value's version at least) - as the catalog keeps it. A message (string) when something doesn't fit.
    #>
    param($D)
    $ver = [string]$D.File_DetectionType -eq 'version' -or [string]$D.Reg_DetectionType -eq 'version'
    $value = ([string]$(if ([string]$D.Type -eq 'File') { $D.File_DetectionValue } else { $D.Reg_DetectionValue })).Trim()
    if ($ver -and -not (Test-ReleaseVersionText $value)) { return "'$value' isn't a version (digits and dots, e.g. 2.1)." }
    $bad = '["<>|\x00-\x1f]'
    switch ([string]$D.Type) {
        'File' {
            $path = ([string]$D.File_Path).Trim().TrimEnd('\'); $file = ([string]$D.File_Name).Trim()
            if (-not $path -or -not $file -or $path -match $bad -or $file -match $bad -or $file -match '[\\/]') { return 'Give the folder and the file name (no quotes, the name without a folder).' }
            return [ordered]@{ Type = 'File'; File_Path = $path; File_Name = $file; File_Check32Bit = [bool]$D.File_Check32Bit
                File_DetectionType = $(if ($ver) { 'version' } else { 'exists' }); File_Operator = $(if ($ver) { 'greaterThanOrEqual' } else { 'notConfigured' }); File_DetectionValue = $(if ($ver) { $value } else { '' }) }
        }
        'Registry' {
            $key = ([string]$D.Reg_KeyPath).Trim().TrimEnd('\'); $name = ([string]$D.Reg_ValueName).Trim()
            if ($key -notmatch '^(HKEY_LOCAL_MACHINE|HKEY_CURRENT_USER|HKLM|HKCU)\\.+' -or $key -match $bad -or $key -match '\{AppId\}') { return 'Give the registry key, starting with HKEY_LOCAL_MACHINE\ (or HKEY_CURRENT_USER\).' }
            $key = $key -replace '^HKLM\\', 'HKEY_LOCAL_MACHINE\' -replace '^HKCU\\', 'HKEY_CURRENT_USER\'
            if ($ver -and -not $name) { return 'A version is read from a value - give its name (e.g. DisplayVersion).' }
            return [ordered]@{ Type = 'Registry'; Reg_KeyPath = $key; Reg_ValueName = $name; Reg_Check32Bit = [bool]$D.Reg_Check32Bit
                Reg_DetectionType = $(if ($ver) { 'version' } else { 'exists' }); Reg_Operator = $(if ($ver) { 'greaterThanOrEqual' } else { 'notConfigured' }); Reg_DetectionValue = $(if ($ver) { $value } else { '' }) }
        }
        # A script and an MSI product code too (2.38.126) - every kind Intune has, as on the editor's Detection tab.
        'Script' {
            $text = [string]$D.Script_Content
            if (-not $text.Trim()) { return 'Write the detection script.' }
            if ($text.Length -gt 65536) { return 'The detection script is too long (at most 64 KB).' }
            return [ordered]@{ Type = 'Script'; Script_Content = (ConvertTo-CanonicalLineEndings $text).TrimEnd() }
        }
        'Msi' {
            $code = ([string]$D.Msi_ProductCode).Trim().Trim('{', '}')
            if ($code -notmatch '^[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}$') { return 'Give the MSI product code, e.g. {12345678-90AB-CDEF-1234-567890ABCDEF}.' }
            $v = ([string]$D.Msi_Version).Trim()
            if ($v -and -not (Test-ReleaseVersionText $v)) { return "'$v' isn't a version (digits and dots, e.g. 2.1)." }
            return [ordered]@{ Type = 'Msi'; Msi_ProductCode = "{$($code.ToUpperInvariant())}"; Msi_VersionOperator = $(if ($v) { 'greaterThanOrEqual' } else { 'notConfigured' }); Msi_Version = $v }
        }
        default { return 'Detected by: a script, an MSI product code, a file or a registry value.' }
    }
}

function Global:Add-WebInstallerApp {
    <#
      Adds the uploaded installer as an own-package app: the file goes into
      Packages\<app> (a folder that must not hold another installer yet),
      with Uninstall.ps1 for an EXE; the record gets the commands and the
      detection rule worked out, and the groups given. The page then builds
      the package when asked.
    #>
    param($Data)
    $u = (Get-WebUploads)[[string]$Data.uploadId]
    if (-not $u -or -not $u.Proposal) { return @{ ok = $false; error = 'That upload is no longer known - drop the installer again.' } }
    $name = ([string]$Data.name).Trim() -replace '\s+', ' '
    $why = Test-WebAddName $name @((Read-WebCatalogRecords).Apps)
    if ($why) { return @{ ok = $false; error = $why } }
    $p = $u.Proposal
    $version = ([string]$Data.version).Trim()
    if ($version -and -not (Test-ReleaseVersionText $version)) { return @{ ok = $false; error = "'$version' isn't a version (letters, digits and . - + _)." } }
    $folder = Join-Path (Get-AppFolder -Kind Packages -Create) (Get-SafeFileNameForApp -Name $name)
    # Checked before anything is written into the folder.
    $own = $null
    if ($Data.detection) {
        $own = ConvertTo-WebAddDetection $Data.detection
        if ($own -is [string]) { return @{ ok = $false; error = $own } }
    }
    $folderWasNew = -not (Test-Path -LiteralPath $folder)
    if (Test-Path -LiteralPath $folder) {
        $other = @(Get-PackageFolderFiles $folder | Where-Object { $u.Kind -ne 'file' -or $_.path -ne $u.FileName })
        # No app in the catalog has this name (checked above), so they are left from an earlier one (2.38.47): moved to
        # Backups when asked - on the server nobody could empty the folder by hand.
        if ($other.Count -and $Data.replaceFolder) {
            try { $kept = Move-WebPackageFolderToBackups -Name $name; Write-Log "[INFO] $folder held files from an earlier app - moved to $kept." }
            catch { return @{ ok = $false; error = "The files already in $folder couldn't be moved aside: $($_.Exception.Message)" } }
            $folderWasNew = $true
        }
        elseif ($other.Count) { return @{ ok = $false; folderTaken = $true; files = @($other | ForEach-Object { [string]$_.path }); error = "$folder already holds files from an earlier app ($(@($other | Select-Object -First 3 | ForEach-Object { $_.path }) -join ', '))." } }
    }
    try { [void](Copy-WebUploadInto $u $folder) } catch { return @{ ok = $false; error = $_.Exception.Message } }
    $setup = if ($u.Kind -eq 'file') { '' } else { [string]$u.Setup }
    if ($p.NeedsUninstallScript) {
        $label = if ($u.Info.ProductName) { $u.Info.ProductName } else { $name }
        if (Test-WebPathThroughLink (Join-Path $folder 'Uninstall.ps1')) { throw 'Uninstall.ps1 in the package folder is a link - not written.' }; [System.IO.File]::WriteAllText((Join-Path $folder 'Uninstall.ps1'), (New-InstalledAppUninstallScript -DisplayName $label -ExeKind $u.Info.ExeKind), (New-Object System.Text.UTF8Encoding($true)))
    }
    $groups = Get-WebAddGroupLists $Data
    $install = ([string]$Data.installCommand).Trim(); if (-not $install) { $install = $p.InstallCommand }
    $uninstall = ([string]$Data.uninstallCommand).Trim(); if (-not $uninstall) { $uninstall = $p.UninstallCommand }
    $edit = [pscustomobject]@{ appName = $name; wingetId = ''; appId = ''; requiredFor = $groups.Required; availableFor = $groups.Available; uninstallFor = @(); excludeFor = $groups.Exclude; managedUpdates = $false
        metadata = [pscustomobject]@{ description = $(if ([string]$Data.description) { [string]$Data.description } else { $name }); publisher = ([string]$Data.publisher).Trim(); appVersion = $version
            installCommand = $install; uninstallCommand = $uninstall; owner = [string]$Global:App.DefaultAppSettings.DefaultOwner; developer = ''; informationUrl = ''; privacyUrl = ''
            notes = "Added from $($u.FileName)$(if ($u.Info.Signer) { ", signed by $($u.Info.Signer)" })." } }
    $r = Save-WebApp @{ originalName = ''; version = ''; app = $edit }
    # Refused (a profile's group that doesn't fit, a name taken meanwhile): the folder made for it goes again - a second
    # try would otherwise stop at "already holds files".
    if (-not $r.ok) { if ($folderWasNew) { Remove-Item -LiteralPath $folder -Recurse -Force -ErrorAction SilentlyContinue } elseif ($p.NeedsUninstallScript) { Remove-Item -LiteralPath (Join-Path $folder 'Uninstall.ps1') -Force -ErrorAction SilentlyContinue }; return $r }
    $rule = $p.Detection
    if ($rule -and $version -and $rule.Type -eq 'Msi') { $rule.Msi_Version = $version }
    # Detected by, chosen in the dialog (2.38.18): a file or a registry value instead of the proposal.
    if ($own) { $rule = $own }
    $managed = [bool]$Data.managed -and [bool]$p.ManagedOk
    [void](Update-WebCatalogApp -Name $r.name -Change {
            param($app)
            if ($setup) { $app.setupFile = $setup }
            if ($rule) { $app.metadata.detectionRule = [pscustomobject]$rule }
            if ([string]$p.InstallContext -eq 'User') { if ($app.metadata.PSObject.Properties.Name -contains 'installContext') { $app.metadata.installContext = 'User' } else { $app.metadata | Add-Member -NotePropertyName installContext -NotePropertyValue 'User' } }
            if ($managed) { $app.managedUpdates = $true; [void](Set-ManagedAppPin $app -ProductCode ([string]$u.Info.ProductCode)) }
        }.GetNewClosure())
    Remove-Item -LiteralPath (Split-Path $u.Path -Parent) -Recurse -Force -ErrorAction SilentlyContinue
    (Get-WebUploads).Remove([string]$Data.uploadId)
    # No detection proposed (a folder whose setup is install.ps1 or a .cmd): said plainly - Intune can't send it without one.
    $detText = if ($rule -and [string]$rule.Type) { "$($rule.Type) detection" } else { 'no detection rule yet - set one on Detection before sending' }
    Write-Log "$(if ($rule -and [string]$rule.Type) { '[OK]' } else { '[WARN]' }) Added $($r.name) from $($u.FileName) ($detText) - its installer is in $folder."
    return @{ ok = $true; name = $r.name; folder = $folder }
}

function Global:Set-WebAppInstaller {
    <#
      An uploaded installer for an app already in the catalog (one with its own package, no Winget ID) - an app
      taken over from Intune comes without it (Intune never gives an .msi back). The file goes into its packages
      folder; what is still empty is filled in from it (install and uninstall command, detection rule, version,
      publisher) - what the app already has stays. Package then builds it; Send to Intune sends it.
    #>
    param($Data)
    $u = (Get-WebUploads)[[string]$Data.uploadId]
    if (-not $u -or -not $u.Proposal) { return @{ ok = $false; error = 'That upload is no longer known - choose the installer again.' } }
    $name = [string]$Data.name
    $a = (Read-WebCatalogRecords).Apps | Where-Object { $_.appName -eq $name } | Select-Object -First 1
    if (-not $a) { return @{ ok = $false; error = "No app called '$name' in the catalog." } }
    if (([string]$a.wingetId).Trim()) { return @{ ok = $false; error = "$name installs from winget - it has no installer of its own." } }
    $folder = Join-Path (Get-AppFolder -Kind Packages -Create) (Get-SafeFileNameForApp -Name $a.appName)
    # Files there already: replaced, or added to (-mode) - asked, never guessed. A managed app's new installer
    # only goes into the folder (2.38.42): Release new version then builds and sends it, pilot first - the
    # app's version and detection stay until then. Not while a version is in pilot (that release uses the folder).
    $have = @(Get-PackageFolderFiles $folder)
    $mode = [string]$Data.mode
    # A starter set script app (2.60.0: an MCPR folder for the clean-up, a wallpaper): the upload goes beside its scripts
    # - never replacing them, and nothing of the app is taken from it (its setup file, commands, version stay).
    $starter = [bool](Get-WebStarterDefinition $a)
    if ($starter) { $mode = 'add' }
    $release = [bool]($a.managedUpdates -and $a.appId)
    if ($release -and (Get-WebAppRelease $a)) { return @{ ok = $false; error = "A version of $($a.appName) is in pilot - promote or withdraw it before putting a new installer in its folder." } }
    if ($have.Count) {
        if ($mode -notin 'replace', 'add') { return @{ ok = $false; needsChoice = $true; existing = $have.Count; error = "Its packages folder already holds $(Format-Count ($have.Count) 'file') - replace them, or add to them?" } }
    }
    # 2.62.3: a .zip or a folder for a starter script app goes into a folder of its own (the .zip's top folder, else its
    # name) - an MCPR folder stays MCPR\, not 500 files beside Install.ps1.
    # Asked in the upload's review (-subfolder: '' = straight into it, a name = a folder of its own); not asked: a starter
    # app's goes into its own folder, any other app's straight in.
    $into = $folder
    if ($u.Kind -ne 'file') {
        $want = if ($null -ne $Data.subfolder) { [string]$Data.subfolder } elseif ($starter) { [string]$(if ($u.TopFolder) { $u.TopFolder } else { $u.FileName }) } else { '' }
        if ($want.Trim()) {
            $sub = ($want -replace '[^A-Za-z0-9._ -]', '').Trim(' .')
            if (-not $sub -or $sub.Length -gt 80 -or $sub -match '^(?i)(install|uninstall)\.ps1$') { return @{ ok = $false; error = "'$want' can't be a folder name here - letters, digits, dots, dashes and spaces." } }
            $into = Join-Path $folder $sub
        }
    }
    try { $written = @(Copy-WebUploadInto $u $into -Replace:($mode -eq 'replace')) } catch { return @{ ok = $false; error = $_.Exception.Message } }
    $p = $u.Proposal; $info = $u.Info
    $setup = if ($u.Kind -eq 'file') { [string]$u.FileName } else { [string]$u.Setup }
    # Into a folder of its own (2.62.3): the setup file and the commands made from it name it with that folder in front.
    if ($into -ne $folder -and $setup) {
        $pre = (Split-Path -Leaf $into) + '\'
        foreach ($k in 'InstallCommand', 'UninstallCommand') { if ($p.$k) { $p.$k = ([string]$p.$k).Replace($setup, $pre + $setup) } }
        $setup = $pre + $setup
    }
    if ($starter) {
        Write-Log "[OK] $($a.appName): $(Format-Count ($written.Count) 'file') added to its packages folder$(if ($into -ne $folder) { ' in ' + (Split-Path -Leaf $into) + '\' }) ($($u.FileName)) - Build package, then send it."
        return @{ ok = $true; fileName = $u.FileName; files = $written.Count; setup = ''; filled = @(); release = $false; kind = [string]$(if ($info) { $info.Kind }); folder = $folder; starter = $true }
    }
    if ($p.NeedsUninstallScript -and -not (Test-Path -LiteralPath (Join-Path $folder 'Uninstall.ps1'))) {
        $label = if ($info.ProductName) { $info.ProductName } else { $a.appName }
        if (Test-WebPathThroughLink (Join-Path $folder 'Uninstall.ps1')) { throw 'Uninstall.ps1 in the package folder is a link - not written.' }; [System.IO.File]::WriteAllText((Join-Path $folder 'Uninstall.ps1'), (New-InstalledAppUninstallScript -DisplayName $label -ExeKind $info.ExeKind), (New-Object System.Text.UTF8Encoding($true)))
    }
    $filled = New-Object System.Collections.Generic.List[string]
    [void](Update-WebCatalogApp -Name $a.appName -Change {
            param($app)
            # The setup file Package uses: the one chosen (or the uploaded installer itself).
            if ($setup) { $app.setupFile = $setup }
            if (-not $app.metadata) { $app.metadata = Get-DefaultAppMetadata -AppName $app.appName -WingetId '' -Uncommon $true }
            $m = $app.metadata
            # The placeholder an app without settings gets (install.ps1 / uninstall.ps1 that aren't there) counts as empty.
            $tpl = Get-CreateAppTemplates -WingetId '' -Uncommon $true
            $empty = { param($k) $now = ([string]$m.$k).Trim(); -not $now -or (($now -eq $tpl.Install -or $now -eq $tpl.Uninstall) -and -not (Test-Path -LiteralPath (Join-Path $folder ($(if ($k -eq 'installCommand') { 'install.ps1' } else { 'uninstall.ps1' }))))) }
            $set = { param($k, $v, $label) if ($v -and (& $empty $k)) { $m | Add-Member -NotePropertyName $k -NotePropertyValue $v -Force; $filled.Add($label) } }
            & $set 'installCommand' ([string]$p.InstallCommand) 'the install command'
            & $set 'uninstallCommand' ([string]$p.UninstallCommand) 'the uninstall command'
            $v = [string]$p.Version
            if ($v -and (Test-ReleaseVersionText $v)) { & $set 'appVersion' $v 'the version' }
            & $set 'publisher' ([string]$p.Publisher) 'the publisher'
            if ($p.Detection -and -not $m.detectionRule) {
                $rule = $p.Detection
                $ver = [string]$m.appVersion
                if ($rule.Type -eq 'Msi' -and $ver) { $rule.Msi_Version = $ver }
                $m | Add-Member -NotePropertyName detectionRule -NotePropertyValue ([pscustomobject]$rule) -Force; $filled.Add("the detection rule ($($rule.Type))")
            }
        }.GetNewClosure())
    Remove-Item -LiteralPath (Split-Path $u.Path -Parent) -Recurse -Force -ErrorAction SilentlyContinue
    (Get-WebUploads).Remove([string]$Data.uploadId)
    $what = if ($u.Kind -eq 'file') { $u.FileName } else { "$(Format-Count ($written.Count) 'file') from $($u.FileName)$(if ($setup) { " (setup: $setup)" })" }
    Add-WebHistoryEntry -App $a.appName -Kind 'catalog' -Text "$(if ($mode -eq 'replace') { 'Packages folder replaced with' } else { 'Added to its packages folder:' }) $what$(if ($filled.Count) { "; filled in: $($filled -join ', ')" })"
    Write-Log "[OK] $($a.appName): $what in its packages folder$(if ($filled.Count) { " - filled in $($filled -join ', ')" })."
    return @{ ok = $true; fileName = $u.FileName; files = $written.Count; setup = $setup; filled = $filled.ToArray(); release = $release; kind = [string]$(if ($info) { $info.Kind }); folder = $folder }
}

# ---------------------------------------------------------------- an app's packages folder, as files (2.34.0)

function Global:Get-WebPackageFiles {
    # The files in an own-package app's packages folder (what Package builds into its .intunewin), the setup file, the built package.
    param($Data)
    $a = (Read-WebCatalogRecords).Apps | Where-Object { $_.appName -eq [string]$Data.name } | Select-Object -First 1
    if (-not $a) { return @{ ok = $false; error = "No app called '$($Data.name)' in the catalog." } }
    if (([string]$a.wingetId).Trim()) { return @{ ok = $false; error = "$($a.appName) installs from winget - it has no packages folder of its own." } }
    $folder = Join-Path (Get-AppFolder -Kind Packages) (Get-SafeFileNameForApp -Name $a.appName)
    $files = @(Get-PackageFolderFiles $folder)
    $built = @(Get-PackageFolderFiles $folder -All | Where-Object { $_.path -match '(?i)\.intunewin$' } | Select-Object -First 1)
    # Added up by hand (2.38.64): Measure-Object -Property doesn't read an ordered dictionary's key - the total was 0 ("1 KB").
    $total = [long]0; foreach ($f in $files) { $total += [long]$f.size }
    return @{ ok = $true; folder = $folder; files = $files; total = $total; setupFile = [string]$a.setupFile
        package = $(if ($built.Count) { $built[0] } else { $null }) }
}

function Global:Remove-WebPackageFile {
    # One file out of an app's packages folder - only a file inside it. The chosen setup file, deleted, is forgotten.
    param($Data)
    $a = (Read-WebCatalogRecords).Apps | Where-Object { $_.appName -eq [string]$Data.name } | Select-Object -First 1
    if (-not $a) { return @{ ok = $false; error = "No app called '$($Data.name)' in the catalog." } }
    $rel = (([string]$Data.path) -replace '/', '\').TrimEnd('\')
    if (-not (Test-PackageRelativePath $rel)) { return @{ ok = $false; error = "'$rel' isn't a file of its packages folder." } }
    $folder = Join-Path (Get-AppFolder -Kind Packages) (Get-SafeFileNameForApp -Name $a.appName)
    $sep = [System.IO.Path]::DirectorySeparatorChar
    $root = [System.IO.Path]::GetFullPath($folder).TrimEnd($sep) + $sep
    $full = [System.IO.Path]::GetFullPath((Join-Path $folder ($rel -replace '\\', $sep)))
    # 2.62.3: a whole folder in it (the file list's folders) - only one inside it, not through a link, never Install/Uninstall.ps1's own.
    if ($Data.folder) {
        if (-not $full.StartsWith($root, [System.StringComparison]::OrdinalIgnoreCase) -or -not (Test-Path -LiteralPath $full -PathType Container)) { return @{ ok = $false; error = "'$rel' isn't a folder of its packages folder." } }
        $link = Test-WebPathThroughLink $full
        if ($link) { return @{ ok = $false; error = "'$rel' is reached through a link ($link) - not deleted." } }
        $n = @(Get-ChildItem -LiteralPath $full -Recurse -File -Force -ErrorAction SilentlyContinue).Count
        Remove-WebTreeNoFollow $full
        if ([string]$a.setupFile -and ([string]$a.setupFile).ToLowerInvariant().StartsWith($rel.ToLowerInvariant() + '\')) { [void](Update-WebCatalogApp -Name $a.appName -Change { param($x) $x.setupFile = '' }) }
        Add-WebHistoryEntry -App $a.appName -Kind 'catalog' -Text "Deleted the folder $rel ($n files) from its packages folder"
        return @{ ok = $true; deleted = $n }
    }
    if (-not $full.StartsWith($root, [System.StringComparison]::OrdinalIgnoreCase) -or -not (Test-Path -LiteralPath $full -PathType Leaf)) { return @{ ok = $false; error = "'$rel' isn't a file of its packages folder." } }
    # Not through a link (2.38.34): a folder in it that is a junction or symlink leads elsewhere on disk.
    $link = Test-WebPathThroughLink $full
    if ($link) { return @{ ok = $false; error = "'$rel' is reached through a link ($link) - not deleted. Remove the link by hand." } }
    Remove-Item -LiteralPath $full -Force
    # Folders left empty go too (up to the packages folder itself).
    $d = Split-Path -Parent $full
    while ($d -and ($d.TrimEnd($sep) + $sep).Length -gt $root.Length -and -not @(Get-ChildItem -LiteralPath $d -Force).Count) { Remove-Item -LiteralPath $d -Force; $d = Split-Path -Parent $d }
    if ([string]$a.setupFile -and ([string]$a.setupFile).ToLowerInvariant() -eq $rel.ToLowerInvariant()) { [void](Update-WebCatalogApp -Name $a.appName -Change { param($x) $x.setupFile = '' }) }
    Add-WebHistoryEntry -App $a.appName -Kind 'catalog' -Text "Deleted $rel from its packages folder"
    Write-Log "[OK] $($a.appName): deleted $rel from its packages folder."
    return @{ ok = $true }
}

function Global:Set-WebPackageSetup {
    # The setup file Package uses for an app: one of its packages folder's files ('' - the best one found).
    param($Data)
    $a = (Read-WebCatalogRecords).Apps | Where-Object { $_.appName -eq [string]$Data.name } | Select-Object -First 1
    if (-not $a) { return @{ ok = $false; error = "No app called '$($Data.name)' in the catalog." } }
    $rel = ([string]$Data.path) -replace '/', '\'
    if ($rel) {
        $folder = Join-Path (Get-AppFolder -Kind Packages) (Get-SafeFileNameForApp -Name $a.appName)
        if (-not (Test-PackageRelativePath $rel) -or -not (@(Get-PackageFolderFiles $folder) | Where-Object { $_.path -eq $rel })) { return @{ ok = $false; error = "'$rel' isn't a file of its packages folder." } }
    }
    [void](Update-WebCatalogApp -Name $a.appName -Change { param($x) $x.setupFile = $rel }.GetNewClosure())
    return @{ ok = $true; setupFile = $rel }
}

function Global:Remove-WebUpload {
    # The dialog was closed without adding: the temporary file goes.
    param($Data)
    $u = (Get-WebUploads)[[string]$Data.uploadId]
    if ($u) { Remove-Item -LiteralPath (Split-Path $u.Path -Parent) -Recurse -Force -ErrorAction SilentlyContinue; (Get-WebUploads).Remove([string]$Data.uploadId) }
    return @{ ok = $true }
}

# ---------------------------------------------------------------- a PowerShell script app

function Global:Get-WebScriptTemplates {
    param($Data)
    return @{ ok = $true; templates = @(Get-ScriptAppTemplates -Name ([string]$Data.name) -Version ([string]$Data.version)) }
}

function Global:Add-WebScriptApp {
    <#
      Adds a script app: Install.ps1 and Uninstall.ps1 in Packages\<app>,
      run with 64-bit PowerShell; detected by the version marker the install
      script writes (a registry rule by version - managed updates can follow
      it), or by a detection script of your own.
    #>
    param($Data)
    $name = ([string]$Data.name).Trim() -replace '\s+', ' '
    $why = Test-WebAddName $name @((Read-WebCatalogRecords).Apps)
    if ($why) { return @{ ok = $false; error = $why } }
    $version = ([string]$Data.version).Trim()
    if ($version -and -not (Test-ReleaseVersionText $version)) { return @{ ok = $false; error = "'$version' isn't a version (letters, digits and . - + _)." } }
    $install = [string]$Data.install; $uninstall = [string]$Data.uninstall
    if (-not $install.Trim()) { return @{ ok = $false; error = 'The install script is empty.' } }
    if (-not $uninstall.Trim()) { return @{ ok = $false; error = 'The uninstall script is empty.' } }
    $useMarker = -not ([string]$Data.detectScript).Trim()
    if ($useMarker -and $install -notmatch 'IntuneAppCatalog\\Apps') { return @{ ok = $false; error = "The install script doesn't write the version marker (HKLM:\SOFTWARE\IntuneAppCatalog\Apps\<name>) - keep the template's last lines, or give a detection script of your own." } }
    foreach ($text in $install, $uninstall, [string]$Data.detectScript) {
        if (-not $text) { continue }
        $errs = $null; [void][System.Management.Automation.Language.Parser]::ParseInput($text, [ref]$null, [ref]$errs)
        if ($errs -and $errs.Count) { return @{ ok = $false; error = "A script doesn't parse: $($errs[0].Message) (line $($errs[0].Extent.StartLineNumber))." } }
    }
    $folder = Join-Path (Get-AppFolder -Kind Packages -Create) (Get-SafeFileNameForApp -Name $name)
    if ((Test-Path -LiteralPath (Join-Path $folder 'Install.ps1'))) { return @{ ok = $false; error = "$folder already holds an Install.ps1 - choose another name." } }
    $scriptFolderWasNew = -not (Test-Path -LiteralPath $folder)
    [void](New-Item -ItemType Directory -Path $folder -Force)
    $utf8 = New-Object System.Text.UTF8Encoding($true)
    [System.IO.File]::WriteAllText((Join-Path $folder 'Install.ps1'), (ConvertTo-CanonicalLineEndings $install), $utf8)
    if (Test-WebPathThroughLink (Join-Path $folder 'Uninstall.ps1')) { throw 'Uninstall.ps1 in the package folder is a link - not written.' }; [System.IO.File]::WriteAllText((Join-Path $folder 'Uninstall.ps1'), (ConvertTo-CanonicalLineEndings $uninstall), $utf8)
    $ps = '%SystemRoot%\sysnative\WindowsPowerShell\v1.0\powershell.exe -NoProfile -ExecutionPolicy Bypass -File'
    $groups = Get-WebAddGroupLists $Data
    $edit = [pscustomobject]@{ appName = $name; wingetId = ''; appId = ''; requiredFor = $groups.Required; availableFor = $groups.Available; uninstallFor = @(); excludeFor = $groups.Exclude; managedUpdates = $false
        metadata = [pscustomobject]@{ description = $(if ([string]$Data.description) { [string]$Data.description } else { $name }); publisher = ([string]$Data.publisher).Trim(); appVersion = $version
            installCommand = "$ps .\Install.ps1"; uninstallCommand = "$ps .\Uninstall.ps1"; owner = [string]$Global:App.DefaultAppSettings.DefaultOwner; developer = ''; informationUrl = ''; privacyUrl = ''; notes = 'A script app: Install.ps1 and Uninstall.ps1 in its packages folder.' } }
    $r = Save-WebApp @{ originalName = ''; version = ''; app = $edit }
    if (-not $r.ok) {
        # Refused: the two scripts written for it go again, so the same name can be tried once more.
        Remove-Item -LiteralPath (Join-Path $folder 'Install.ps1'), (Join-Path $folder 'Uninstall.ps1') -Force -ErrorAction SilentlyContinue
        if ($scriptFolderWasNew) { Remove-Item -LiteralPath $folder -Recurse -Force -ErrorAction SilentlyContinue }
        return $r
    }
    $rule = if ($useMarker) { Get-ScriptAppMarkerRule -Name $name -Version $version } else { [ordered]@{ Type = 'Script'; Script_Content = (ConvertTo-CanonicalLineEndings ([string]$Data.detectScript)).TrimEnd() } }
    # Managed updates by default when the version marker detects it (a version-comparing rule), unless turned off.
    $managed = $useMarker -and [bool]$version -and $Data.managed -ne $false
    [void](Update-WebCatalogApp -Name $r.name -Change { param($app) $app.metadata.detectionRule = [pscustomobject]$rule; if ($managed) { $app.managedUpdates = $true } }.GetNewClosure())
    Write-Log "[OK] Added the script app $($r.name) - Install.ps1 and Uninstall.ps1 are in $folder."
    return @{ ok = $true; name = $r.name; folder = $folder }
}

# ---------------------------------------------------------------- a PSADT (PowerShell App Deployment Toolkit) app

function Global:Save-WebPsadtTemplate {
    # The PSADT 4 template from its GitHub release into -Folder (https, 60 MB at most). '' when it worked, else why not.
    param([string]$Folder)
    if ($Global:App.TestGraph) { return 'Test mode: nothing is downloaded.' }
    $tmp = Join-Path ([System.IO.Path]::GetTempPath()) ('psadt-' + [guid]::NewGuid().ToString('N'))
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        $p = @{ Uri = 'https://api.github.com/repos/PSAppDeployToolkit/PSAppDeployToolkit/releases/latest'; Headers = @{ 'User-Agent' = 'IntuneAppCatalog'; Accept = 'application/vnd.github+json' }; TimeoutSec = 15; ErrorAction = 'Stop' }
        $rel = Invoke-RestMethod @p
        $asset = @($rel.assets | Where-Object { [string]$_.name -match '^PSAppDeployToolkit_Template_v4\.zip$' }) | Select-Object -First 1
        if (-not $asset) { return "The PSADT release $($rel.tag_name) has no template zip - download it by hand from GitHub (PSAppDeployToolkit) into $Folder." }
        [void](New-Item -ItemType Directory -Path $tmp -Force)
        $zip = Join-Path $tmp 'template.zip'
        Invoke-WebHttpsGet -Uri ([string]$asset.browser_download_url) -MaxBytes 60MB -OutFile $zip -TimeoutSec 120
        # GitHub publishes each release file's SHA-256: what arrived must be exactly that file (a proxy or mirror can't swap it).
        # Required (2.38.34): without GitHub's digest nothing but TLS said the file was the release's.
        if ([string]$asset.digest -notmatch '^sha256:([0-9a-fA-F]{64})$') { return "GitHub gave no SHA-256 for the PSADT template - not used. Download it by hand from GitHub (PSAppDeployToolkit) into $Folder." }
        $want = $Matches[1]
        if ((Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash -ne $want) { return "The downloaded PSADT template doesn't match the SHA-256 GitHub publishes for it - not used." }
        $out = Join-Path $tmp 'x'
        Expand-Archive -LiteralPath $zip -DestinationPath $out -Force
        $main = Get-ChildItem -LiteralPath $out -Filter 'Invoke-AppDeployToolkit.ps1' -File -Recurse | Select-Object -First 1
        if (-not $main) { return 'The downloaded template has no Invoke-AppDeployToolkit.ps1.' }
        # It runs as SYSTEM on every device it goes to: the toolkit's module must be validly signed (Authenticode) - else nothing is copied.
        $module = @(Get-ChildItem -LiteralPath $main.DirectoryName -Filter 'PSAppDeployToolkit.psm1' -File -Recurse) | Select-Object -First 1
        if (-not $module) { return 'The downloaded template has no PSAppDeployToolkit module - not used.' }
        if (-not (Get-Command Get-AuthenticodeSignature -ErrorAction SilentlyContinue)) { return 'The template''s signature can only be checked on Windows - download it by hand.' }
        $sig = Get-AuthenticodeSignature -LiteralPath $module.FullName
        if ($sig.Status -ne 'Valid') { return "The PSADT module in release $($rel.tag_name) isn't validly signed ($($sig.Status)) - not used. Download the template by hand from GitHub (PSAppDeployToolkit) if you trust it." }
        Write-Log "[INFO] PSADT module signed by: $($sig.SignerCertificate.Subject)"
        # Not only the module: every program and module file runs on the devices too. The .exe, .psm1 and .psd1 files must carry
        # the same signer as the module (a swapped launcher next to the real module isn't accepted), .dll files a valid signature.
        $thumb = [string]$sig.SignerCertificate.Thumbprint
        # The module's own scripts too (2.38.34) - all but the template's Invoke-AppDeployToolkit.ps1, which this app fills in.
        $moduleDir = $module.DirectoryName
        foreach ($f in @(Get-ChildItem -LiteralPath $main.DirectoryName -File -Recurse | Where-Object { $_.Extension -in '.exe', '.psm1', '.psd1', '.dll' -or ($_.Extension -eq '.ps1' -and $_.FullName.StartsWith($moduleDir, [StringComparison]::OrdinalIgnoreCase)) })) {
            $fs = Get-AuthenticodeSignature -LiteralPath $f.FullName
            $sameSigner = $fs.SignerCertificate -and [string]$fs.SignerCertificate.Thumbprint -eq $thumb
            if ($fs.Status -ne 'Valid' -or ($f.Extension -ne '.dll' -and -not $sameSigner)) { return "$($f.Name) in the PSADT release $($rel.tag_name) isn't signed by the toolkit's signer ($($fs.Status)) - the template isn't used. Download it by hand from GitHub (PSAppDeployToolkit) if you trust it." }
        }
        Copy-Item -Path (Join-Path $main.DirectoryName '*') -Destination $Folder -Recurse -Force
        Write-Log "[OK] PSADT $($rel.tag_name) template put in $Folder."
        return ''
    }
    catch { return "The PSADT template couldn't be downloaded: $($_.Exception.Message)" }
    finally { Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue }
}

function Global:Add-WebPsadtApp {
    <#
      Adds an app packaged with the PowerShell App Deployment Toolkit 4: the
      template in Packages\<app> (downloaded, or already put there), its
      Invoke-AppDeployToolkit.ps1 filled in with the vendor, name and version
      and the version marker; installed and uninstalled with the toolkit's
      own commands, detected by the marker (managed updates can follow it).
    #>
    param($Data)
    $name = ([string]$Data.name).Trim() -replace '\s+', ' '
    $all = @((Read-WebCatalogRecords).Apps)
    $why = Test-WebAddName $name $all
    if ($why) { return @{ ok = $false; error = $why } }
    # Its packages folder is named like its catalog file - another app with the same file name would have its template rewritten.
    $clash = @($all | Where-Object { (Get-SafeFileNameForApp -Name $_.appName) -ieq (Get-SafeFileNameForApp -Name $name) }) | Select-Object -First 1
    if ($clash) { return @{ ok = $false; error = "'$name' would share its file and packages folder with '$($clash.appName)' - pick another name." } }
    $version = ([string]$Data.version).Trim()
    if (-not (Test-ReleaseVersionText $version)) { return @{ ok = $false; error = 'Give the version you are packaging (letters, digits and . - + _) - the detection rule checks for it.' } }
    $folder = Join-Path (Get-AppFolder -Kind Packages -Create) (Get-SafeFileNameForApp -Name $name)
    if (-not (Test-Path -LiteralPath $folder)) { [void](New-Item -ItemType Directory -Path $folder -Force) }
    $main = Join-Path $folder 'Invoke-AppDeployToolkit.ps1'
    if (-not (Test-Path -LiteralPath $main)) {
        if (-not $Data.download) { return @{ ok = $false; error = "Put the PSADT 4 template in $folder (Invoke-AppDeployToolkit.ps1 and the PSAppDeployToolkit folder), or tick Download." } }
        $err = Save-WebPsadtTemplate $folder
        if ($err) { return @{ ok = $false; error = $err } }
    }
    $fill = Set-PsadtTemplateValues -Text (Get-Content -LiteralPath $main -Raw -Encoding UTF8) -Name $name -Vendor ([string]$Data.publisher) -Version $version
    [System.IO.File]::WriteAllText($main, $fill.Text, (New-Object System.Text.UTF8Encoding($true)))
    $exe = Test-Path -LiteralPath (Join-Path $folder 'Invoke-AppDeployToolkit.exe')
    $run = if ($exe) { 'Invoke-AppDeployToolkit.exe' } else { '%SystemRoot%\sysnative\WindowsPowerShell\v1.0\powershell.exe -NoProfile -ExecutionPolicy Bypass -File Invoke-AppDeployToolkit.ps1' }
    $groups = Get-WebAddGroupLists $Data
    $edit = [pscustomobject]@{ appName = $name; wingetId = ''; appId = ''; requiredFor = $groups.Required; availableFor = $groups.Available; uninstallFor = @(); excludeFor = $groups.Exclude; managedUpdates = $false
        metadata = [pscustomobject]@{ description = $(if ([string]$Data.description) { [string]$Data.description } else { $name }); publisher = ([string]$Data.publisher).Trim(); appVersion = $version
            installCommand = "$run -DeploymentType Install -DeployMode Silent"; uninstallCommand = "$run -DeploymentType Uninstall -DeployMode Silent"
            owner = [string]$Global:App.DefaultAppSettings.DefaultOwner; developer = ''; informationUrl = ''; privacyUrl = ''; notes = 'Packaged with the PowerShell App Deployment Toolkit 4 - edit Invoke-AppDeployToolkit.ps1 in its packages folder.' } }
    $r = Save-WebApp @{ originalName = ''; version = ''; app = $edit }
    if (-not $r.ok) { return $r }
    $rule = Get-ScriptAppMarkerRule -Name $name -Version $version
    $markerOk = @($fill.Missing | Where-Object { $_ -like 'marker*' }).Count -eq 0
    [void](Update-WebCatalogApp -Name $r.name -Change { param($app) $app.metadata.detectionRule = [pscustomobject]$rule; if ($markerOk) { $app.managedUpdates = $true } }.GetNewClosure())
    Write-Log "[OK] Added the PSADT app $($r.name) - edit Invoke-AppDeployToolkit.ps1 in $folder."
    return @{ ok = $true; name = $r.name; folder = $folder; filled = @($fill.Filled); missing = @($fill.Missing) }
}

function Global:Get-WebWingetVersions {
    # The versions winget has for one package, newest first - for picking an App version instead of typing it. Cached ten minutes.
    param($Data)
    $id = ([string]$Data.id).Trim()
    if ($id -notmatch '^[A-Za-z0-9][A-Za-z0-9.\-_+]{0,127}$') { return @{ ok = $false; error = "'$id' isn't a Winget ID." } }
    if (-not $Global:App.WingetVersionsCache) { $Global:App.WingetVersionsCache = [hashtable]::Synchronized(@{}) }
    $hit = $Global:App.WingetVersionsCache[$id.ToLowerInvariant()]
    if ($hit -and ((Get-Date) - $hit.at).TotalMinutes -lt 10) { return @{ ok = $true; versions = @($hit.versions) } }
    # Microsoft's WinGet module first (objects, any Windows language), else winget.exe's text.
    $viaModule = Find-WingetClientPackage -Id $id
    $v = @(if ($viaModule) { @($viaModule)[0].Versions | Select-Object -First 100 })
    if (-not $v.Count) {
        try { $r = Invoke-Winget -Arguments @('show', '--id', $id, '--exact', '--versions', '--accept-source-agreements', '--disable-interactivity') -TimeoutSeconds 45 }
        catch { return @{ ok = $false; error = $_.Exception.Message } }
        $v = @(ConvertFrom-WingetVersionsOutput $r.StdOut)
    }
    if (-not $v.Count) { return @{ ok = $false; error = "winget lists no versions for '$id'." } }
    $Global:App.WingetVersionsCache[$id.ToLowerInvariant()] = @{ at = (Get-Date); versions = $v }
    return @{ ok = $true; versions = $v }
}

function Global:Invoke-WebFillDetails {
    <#
      Fill in details: the Intune fields still empty on these apps (or every
      Winget app, without -names) taken from winget show - publisher,
      description, information and privacy links, developer - and the owner
      from Settings. Never the App version, never a field already set. winget
      is asked first (outside the lock), the apps are written after, with Undo.
    #>
    param($Data)
    if (-not (Get-Command winget.exe -ErrorAction SilentlyContinue) -and -not (Test-WingetIndexUsable) -and -not $Global:App.TestGraph) { return @{ ok = $false; error = "winget.exe isn't on this machine, so there's nothing to fill the details from. It comes with the 'App Installer' package on Windows 10 and 11." } }
    $all = @((Read-WebCatalogRecords).Apps)
    $names = @($Data.names | ForEach-Object { [string]$_ } | Where-Object { $_ })
    $apps = @($all | Where-Object { $_.wingetId -and (-not $names.Count -or $names -contains $_.appName) })
    if (-not $apps.Count) { return @{ ok = $false; error = 'None of these apps has a Winget ID to ask winget about - fill their details in the editor.' } }
    $owner = [string]$Global:App.DefaultAppSettings.DefaultOwner
    $plans = New-Object System.Collections.Generic.List[object]
    $failed = New-Object System.Collections.Generic.List[string]
    $asked = Read-WebDetailsAsked
    $lacking = New-Object System.Collections.Generic.List[object]
    foreach ($a in ($apps | Select-Object -First 200)) {
        try {
            $r = Invoke-Winget -Arguments @('show', '--id', [string]$a.wingetId, '--exact', '--accept-source-agreements', '--disable-interactivity')
            $d = ConvertFrom-WingetShowOutput $r.StdOut
            if (-not $d.Id) { $failed.Add("$($a.appName) (winget doesn't know $($a.wingetId))"); continue }
            $fill = Get-AppDetailsFill -Metadata $a.metadata -Details $d -AppName $a.appName -DefaultOwner $owner
            if ($fill.Count) { $plans.Add(@{ name = $a.appName; fill = $fill }) }
            # What stays empty because winget's entry doesn't have it: Home stops asking for those (Get-WebDetailsGaps).
            $gaps = @(Get-WebDetailsGaps -App $a -Fill $fill)
            $asked[[string]$a.appName] = @{ id = [string]$a.wingetId; missing = $gaps }
            if ($gaps.Count) { $lacking.Add([ordered]@{ name = [string]$a.appName; fields = $gaps }) }
        }
        catch { $failed.Add("$($a.appName) ($($_.Exception.Message))") }
    }
    $done = New-Object System.Collections.Generic.List[object]
    if ($plans.Count) {
        $undo = New-WebUndo "Fill in details ($($plans.Count) app$(if ($plans.Count -ne 1) { 's' }))"
        Invoke-WithCatalogLock {
            foreach ($p in $plans) {
                try {
                    [void](Update-WebCatalogApp -Name $p.name -Undo $undo -Change {
                            param($app)
                            if (-not $app.metadata) { $app | Add-Member -NotePropertyName metadata -NotePropertyValue ([pscustomobject]@{}) -Force }
                            foreach ($k in @($p.fill.Keys)) {
                                # Still empty now (someone may have typed it meanwhile): only then.
                                $cur = if ($app.metadata.PSObject.Properties[$k] -and $null -ne $app.metadata.$k) { [string]$app.metadata.$k } else { '' }
                                if ($cur.Trim() -and -not ($k -eq 'description' -and $cur.Trim() -eq ([string]$app.appName).Trim())) { continue }
                                if ($app.metadata.PSObject.Properties[$k]) { $app.metadata.$k = $p.fill[$k] } else { $app.metadata | Add-Member -NotePropertyName $k -NotePropertyValue $p.fill[$k] }
                            }
                        }.GetNewClosure())
                    $done.Add([ordered]@{ name = $p.name; fields = @($p.fill.Keys) })
                }
                catch { $failed.Add("$($p.name) ($($_.Exception.Message))") }
            }
        }
        if ($done.Count) { Save-WebUndo $undo }
    }
    try { Save-WebDetailsAsked $asked } catch { Write-Log "[WARN] Couldn't keep what winget lacks: $($_.Exception.Message)" }
    Write-Log "[OK] Fill in details: $(Format-Count ($done.Count) 'app') filled$(if ($lacking.Count) { "; winget has no $((@($lacking | ForEach-Object { "$($_.name): $($_.fields -join ', ')" })) -join '; ')" })$(if ($failed.Count) { "; not asked or not known: $($failed -join '; ')" })."
    return @{ ok = $true; filled = $done.ToArray(); asked = $apps.Count; failed = $failed.ToArray(); lacking = $lacking.ToArray() }
}

# Home's "details missing" counts publisher, description and information link. When winget's entry simply has
# no such field, Fill in details can't fill it - what it lacked (per app and Winget ID) is kept next to the
# catalog (.integrity\details-asked.json), so Home stops asking for it until the Winget ID changes.
function Global:Get-WebDetailsGaps {
    # The Home fields that stay empty after -Fill (labels as people read them).
    param($App, $Fill)
    $m = $App.metadata
    $val = { param($k) if ($Fill -and $Fill.Contains($k)) { [string]$Fill[$k] } elseif ($m -and $m.PSObject.Properties[$k]) { [string]$m.$k } else { '' } }
    $gaps = @()
    if (-not (& $val 'publisher').Trim()) { $gaps += 'publisher' }
    $d = (& $val 'description').Trim()
    if (-not $d -or $d -eq ([string]$App.appName).Trim()) { $gaps += 'description' }
    if (-not (& $val 'informationUrl').Trim()) { $gaps += 'information link' }
    return $gaps
}
function Global:Read-WebDetailsAsked {
    $file = Join-Path (Get-WebIntegrityFolder) 'details-asked.json'
    $map = @{}
    if (Test-Path -LiteralPath $file) {
        try { foreach ($p in (Get-Content -LiteralPath $file -Raw -Encoding UTF8 | ConvertFrom-Json).PSObject.Properties) { $map[$p.Name] = @{ id = [string]$p.Value.id; missing = @($p.Value.missing | ForEach-Object { [string]$_ }) } } } catch { }
    }
    return $map
}
function Global:Save-WebDetailsAsked {
    param([hashtable]$Map)
    $o = [ordered]@{}; foreach ($k in @($Map.Keys | Sort-Object)) { $o[$k] = $Map[$k] }
    [System.IO.File]::WriteAllText((Join-Path (Get-WebIntegrityFolder -Create) 'details-asked.json'), (ConvertTo-Json -InputObject $o -Depth 4), (New-Object System.Text.UTF8Encoding($false)))
}

function Global:Get-WebFillPreview {
    # The editor's Fill from winget: what winget would fill into the fields as they are in the editor now (nothing saved).
    param($Data)
    $r = Get-WebWingetDetails @{ id = [string]$Data.id }
    if (-not $r.ok) { return $r }
    $cur = [pscustomobject]@{ publisher = [string]$Data.publisher; description = [string]$Data.description; informationUrl = [string]$Data.informationUrl; privacyUrl = [string]$Data.privacyUrl; developer = [string]$Data.developer; owner = [string]$Data.owner }
    $fill = Get-AppDetailsFill -Metadata $cur -Details $r.details -AppName ([string]$Data.name) -DefaultOwner ([string]$Global:App.DefaultAppSettings.DefaultOwner)
    return @{ ok = $true; fill = $fill }
}
