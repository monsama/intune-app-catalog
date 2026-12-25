# Intune App Catalog & Deployment

[![tests](https://github.com/monsama/intune-app-catalog/actions/workflows/tests.yml/badge.svg)](https://github.com/monsama/intune-app-catalog/actions/workflows/tests.yml)
[![license: GPL-2.0-or-later](https://img.shields.io/badge/license-GPL--2.0--or--later-blue)](LICENSE)
[![PowerShell 7 in Docker](https://img.shields.io/badge/PowerShell-7%20%C2%B7%20Docker-5391FE)](#requirements)

A PowerShell tool for managing Intune Win32 apps. Each app is a JSON file
in a folder you choose (it can live in git). From there you package,
deploy and assign the apps, and check that Intune still matches.

It runs as a Linux container (Docker) on your own server, behind an HTTPS
proxy: people open it in the browser and sign in, and the nightly run
happens on the server. Nothing is hosted by anyone else.

![The app catalog](docs/images/apps.png)

## What it does

**Catalog**
- One file per app: name, Winget ID, App ID, groups, and the full Intune
  settings (install/uninstall commands, detection rule, requirements,
  return codes, dependencies).
- Winget apps get their install command, uninstall command and detection
  rule generated, so a new app is usually just a name and a Winget ID -
  **Find...** looks the ID up on winget.
- A backup before every change, and a check that two apps can never
  overwrite each other's file.

**Intune**
- Deploy one app or several, in dependency order. Push settings without
  uploading a package.
- Assign groups per app - Required, Available, Uninstall, plus **Excluded**,
  with a preview of exactly what will change before anything is pushed.
- Batch edit settings, and add, remove or replace groups, on several apps
  at once - with a preview of every change before it's written, and
  **Undo** for the last bulk change.
- **Home**: what needs a look, with the button that fixes it. **Ctrl+K**
  finds any app, page or action.
- **Group picker** with suggestions from favourites, the catalog and Entra
  ID; **assignment profiles**; a **groups and apps grid** for every
  assignment at once.
- **Detection from an app installed on a PC** (a small script run there, its answer pasted).
- **Add apps** three ways: **winget** (search as you type, pick several,
  each added with winget's publisher, description and links), an
  **installer** dropped on the page (an MSI's name, version and product
  code, an EXE's maker and silent switch - commands and detection worked
  out, the file put in its packages folder), or a **PowerShell script** app
  from a template, detected by a version marker.
- **Export / Import** a CSV (More > Whole catalog): edit many apps in
  Excel; the import shows every change first and is checked like the editor.
- Saved views in the Apps list, and `group:name` in the search box.
- **Set up this tenant** (More > Whole catalog, or the banner after copying a
  catalog): stale App IDs, missing groups, apps to deploy and groups to
  push, step by step.
- **Every app at a glance** (More > Whole catalog): which group gets which
  app, and the install status of every app at once, worst first.
- App **icons**, sent to Intune and the Company Portal; **supersedence** in
  the editor; **newer versions on winget** flagged in the list.
- **Earlier versions** show what each save changed.
- **Managed updates** for Winget apps: each app installs a fixed version;
  a new one is released to a pilot group first (a new Intune app that
  supersedes the current one), then promoted to everyone - or withdrawn.
  Intune reports every device's state per version. Own packages too: the
  version comes from the installer in the app's folder. The **Updates**
  tab shows them all: versions, pilot verdicts, devices on the current
  version (and a 30-day trend), older versions found on devices, a CSV
  export. Release rings, a fast track for security fixes, per-app rules,
  install deadlines, and Teams / email alerts from the nightly run, which
  also checks its own health, looks for drift, backs up the catalog,
  writes a monthly report and can wait for a test tenant. See
  [docs/managed-updates.md](docs/managed-updates.md).
- **Nightly run** (the server's own schedule, turned on in Settings): promotes pilot releases by a rule (days, failure %, installs),
  releases new winget versions to pilot, and writes a report.
- **Roll back** to the previous version, and **delete old versions** from
  Intune (one is always kept for rollback) - by hand or in the nightly run.
- Pull settings and groups back from Intune, field by field.
- **Checks**: every way the catalog and Intune can disagree - apps renamed
  in Intune, App IDs that no longer exist, apps only in Intune, settings,
  groups, dependencies, assignments the catalog doesn't know, groups that
  don't exist in Entra ID, Winget IDs winget no longer knows - each with its
  fix.
- Install status per app: which devices and users have it, and which
  failed with what error.
- Platform scripts: list, add, change, delete the PowerShell scripts Intune
  runs on enrolled devices, keep local copies, and see how each ran.
- Delete from Intune.

**Entra ID**
- Groups: members, description, create, rename (the catalog follows),
  delete one or several.

**Everything it sends**
- Lines starting with `[GRAPH]` in the Activity log show every change sent
  to Microsoft Graph, a summary of the reads, and every failure with
  Graph's request-id.
- Tokens, headers and request bodies are never logged.

One app, with its groups and the settings Intune gets:

![The app editor](docs/images/app-editor.png)

![Deploy settings](docs/images/deploy-settings.png)

Checks, with a fix for each finding:

![Checks](docs/images/checks.png)

Groups, and the platform scripts Intune runs on enrolled devices:

![Groups](docs/images/groups.png)

![Platform scripts](docs/images/platform-scripts.png)

Who actually has an app, and which devices failed:

![Install status](docs/images/install-status.png)

## Requirements

- A Linux server with **Docker** (and Compose), reachable through an HTTPS
  reverse proxy under a name of its own (e.g. `apps.example.com`).
- An **Entra ID app registration** with a certificate, for app-only
  sign-in. Settings > Setup guide walks through it.
- A **Windows PC** now and then, for the small helper scripts the app hands
  out: the Entra setup script (adds the certificate and the permissions,
  you sign in there), and reading a PC's apps or an app's detection.

Everything else is in the image: PowerShell 7, the Microsoft Graph module,
winget's package index and the app's own packager.

## Getting started

1. Set it up on the server - see [docs/docker.md](docs/docker.md):
   ```bash
   sudo ICA_HOST=apps.example.com ./deploy-ica.sh
   ```
2. Open it in the browser and sign in with the admin password the script
   printed.
3. **Settings > Connection**: fill in Tenant ID and Client ID, then a
   certificate (Create new... makes one on the server, Import a .pfx...
   takes the one the app registration already has). **Entra setup
   script...** downloads a script for a Windows PC that uploads the
   certificate and adds the permissions; then an admin grants consent in
   Entra, and **Test connection**. The setup guide on that page has the
   steps.
4. **Checks** lists the apps already in Intune - tick them and **Add to
   catalog**. Or **Add app**: search winget and pick several, drop an MSI
   or EXE, or write a PowerShell script app (see
   [docs/adding-apps.md](docs/adding-apps.md)).

Updates: `./scripts/update-ica.sh <version>` on the server (it backs up
first). Releases are listed on the
[releases page](https://github.com/monsama/intune-app-catalog/releases).

## Permissions the app registration needs

Application permissions, with admin consent:

| Permission | For |
| --- | --- |
| `DeviceManagementApps.ReadWrite.All` | Apps: deploy, update, assign, delete, install status |
| `Group.ReadWrite.All` | Creating and managing the groups apps are assigned to |
| `User.Read.All`, `Device.Read.All` | Group members on the Groups page, and install status by user and device (optional) |
| `DeviceManagementScripts.ReadWrite.All` | Platform scripts only |
| `DeviceManagementManagedDevices.Read.All` | Detected apps (older versions still on devices) only |
| `Mail.Send` | Email alerts only - added by hand, and best limited to the sending mailbox with an application access policy |
| `DeviceManagementConfiguration.Read.All` | Assignment filters only (looked up by name) |

The **Entra setup script** in Settings adds them for you, except `Mail.Send`.
`Directory.Read.All` isn't needed - the permissions above cover what the app reads. When Graph
refuses a request, the app says which of these is likely missing.
**Settings > Help & diagnostics > Check permissions** compares what the
registration has with the features you use: what to add, and what to
remove - the fewer it has, the less its certificate can do.

## Documentation

- [CHANGELOG.md](CHANGELOG.md) - what changed per version.
- [SECURITY.md](SECURITY.md) - what the app exposes and keeps, and how to
  report a problem.
- [docs/tenant-test-checklist.md](docs/tenant-test-checklist.md) - a pass
  through a **test tenant** for the parts that can only be verified live.
- [code/tests/README.md](code/tests/README.md) - the test suites, what they
  cover and, just as importantly, what they don't.

## Tests

```powershell
pwsh -NoProfile -File code/tests/CatalogLogic.Tests.ps1   # pure logic, runs anywhere
pwsh -NoProfile -File code/tests/WebServer.Tests.ps1      # the real server, over HTTP
node code/tests/ui/WebUi.Tests.mjs                        # every page in Chromium
```

Every pull request runs the logic, server and browser tests on Linux (the
server in server mode, signed in, as in its container), and the logic tests
again in Windows PowerShell 5.1 - the version the scripts the app sends to
the devices run in.

## License

Copyright (C) 2026 Viktor Ljuca <https://monsama.ch>

This program is free software: you can redistribute it and/or modify it
under the terms of the **GNU General Public License version 2**, or (at
your option) any later version - `SPDX-License-Identifier:
GPL-2.0-or-later`. It is distributed in the hope that it will be useful,
but WITHOUT ANY WARRANTY; without even the implied warranty of
MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See
[LICENSE](LICENSE) for the full text.

It talks to Microsoft Intune and Microsoft Entra ID through the Microsoft
Graph API and uses the `Microsoft.Graph.Authentication` PowerShell module,
which is Microsoft's own and carries its own license.

## What it is not

Not a general Intune console. It handles apps, their groups and platform
scripts; compliance policies, configuration profiles, device actions and
enrollment stay in the portal. It signs in as one app registration, so
Intune's audit log shows the app, not the person at the keyboard.
