# Tenant test checklist

The automated tests never sign in to Microsoft Graph: they check the page,
the server and the logic, and stop at "Set up the connection first". Run
through this once against a **test tenant** (never production) before
relying on a release. About 45 minutes, plus about 30 for managed updates
(section 10), 15 for what 2.20-2.24 added (section 10b) and 20 for the
blocks and the code editor (section 10c).

## Quick round (2.80.41 and later)

The short version - one test app, one test PC, about an hour. The full sections below follow it.

The automated tests run without a real Intune tenant. This round checks the parts that need one. Use **one test app**
(a small Winget app, e.g. a text editor) and **one test PC** that you can sign in to. It takes about an hour, most of
it waiting for the PC to check in.

Tick each step; if one doesn't do what it says, note what you saw (a screenshot of the page and of the bell is enough).

### Before you start
- [ ] Settings > Connection: *Test connection* is green; Settings > Connection > Permissions shows nothing missing.
- [ ] Settings > Releases: at least one pilot group that contains the test PC.

### Add and send
1. [ ] Apps > *Add apps...* > Winget: add the test app with managed updates. It appears in the list as *Draft* or *Ready*.
2. [ ] Pin its version in the side panel (Overview > Version) - not the newest one, one before it.
3. [ ] Give it a Required group that contains the test PC (side panel > Assignments > + Add).
4. [ ] Select it: the toolbar button says *Send to Intune*. Send it - the corner card ends green; the app shows *In Intune*.
5. [ ] Change one setting in the editor (e.g. its description) and save. The toolbar button now says *Send changes*;
   sending it sends only the settings (the card says so).

### On the PC
6. [ ] On the device page (Devices > the test PC): *Sync now*. Within an hour the app is installed; the side panel's
   *Devices* tab shows the PC as *Installed*.
7. [ ] *Error summary...* on the device page returns a summary within an hour (it runs as a platform script).

### Release a newer version
8. [ ] Releases: the test app shows the newer winget version. *Release...* sends it to the pilot groups.
9. [ ] The side panel's *Versions* tab shows it in the pilot at its top, with its status (*Waiting* / *Ready*).
10. [ ] After the PC installed it: *Promote...* (or *Next ring...*) gives it to everyone; Versions shows *Everyone has* the new version.

### Older versions and removal
11. [ ] Bring up to date: from the device page (*Bring up to date...*) and from the app (Releases > the app's row) - both
    open, and a name in one opens the other.
12. [ ] App menu > *Remove...* > *Uninstall on some devices*: choose the test PC. It goes into the app's uninstall group;
    after a sync the app is gone from the PC.

### Software, security, reports
13. [ ] Apps > Software lists the programs on the devices; the test PC's programs are among them (the inventory is
    renewed about once a week - it may lag).
14. [ ] Settings > Security: paste the NVD API key, *Test the key* says the NVD takes it, *Save*. After the next nightly
    run, *What it found* and the Risk column in Software are filled.
15. [ ] *Reports* (Settings > Reports & alerts > All reports...): *This week* creates the summary; *Compliance (CSV)* downloads.

### Afterwards
- [ ] App menu > *Remove...* > *Retire* the test app (or keep it).
- [ ] The bell lists what happened; *All activity...* shows the same with the catalog's changes and the log.

## Setup

- A test tenant, and an Entra ID app registration for it - Settings > Setup
  guide walks through it.
- Two throwaway groups, e.g. `ZZ-Test-A` and `ZZ-Test-B` (you'll create
  them in section 6 if they don't exist).
- Work on a copy of your catalog (Settings > Storage > Folders), or remove
  the test apps afterwards.
- Keep an eye on **Settings > Help & diagnostics > Activity** and the black log box of each
  dialog. Settings > Apps & defaults > Automatic checks > **Detailed Graph log** stays off
  until section 1 says otherwise.

## 1. Connection, certificate, permissions

- [ ] **Create new certificate...** - the thumbprint fills in, and the .cer
      is in the certificates folder (**Open certificates folder**).
- [ ] **Upload this certificate** - a console window asks you to sign in;
      afterwards **Check certificates** lists it in Entra ID.
- [ ] **Add required permissions...** - adds them as Application
      permissions; **Open in Entra** shows them waiting for consent. Grant it.
- [ ] **Test connection** - signed in, every required permission ticked, the
      checklist all green. **Save**.
- [ ] Settings > Prerequisites says the Graph module is installed in each
      PowerShell. Settings > **Run diagnostics** shows "Connected - N
      app(s) in Intune".
- [ ] Turn on **Detailed Graph log**, run Checks - one `[GRAPH] GET ...`
      line per request in Activity. Turn it off again.
- [ ] Nothing in Activity or the log file (Settings > Folders > Logs)
      contains a token, `Bearer`, or `sig=`.

## 2. Checks and Add to catalog

- [ ] **Checks > Run checks** with both switches on. The log shows the
      detailed read and the assignment comparison; the notes say how many
      apps and groups were compared.
- [ ] Apps that are only in Intune appear as "In Intune, not in the
      catalog". Tick two, **Add to catalog** - they appear on Apps with
      their settings and groups, and their JSON files have both.
- [ ] Rename one of those apps in the Intune portal, **Re-check** - "Renamed
      in Intune", and **Use Intune's name** renames the catalog file.
- [ ] Change an added app's description in the portal, Re-check - a
      Metadata finding. **Pull** shows the field; keep the catalog's value -
      **Push settings** then puts it back in the portal.
- [ ] On that Metadata finding press **Compare**: catalog left, Intune
      right, the differing lines and characters marked; a detection script
      is shown line by line. Tick findings and the toolbar's buttons
      light up - the table doesn't move when you tick.

- [ ] **Groups**: type part of a group's name (e.g. "intune") and press
      Enter - the list shows every Entra ID group containing it, with its
      kind; `intune*` only those starting with it. **New group**, create
      it - the page shows it as created right away (or "Just created" for a
      few seconds), not "Not in Entra ID", and it appears in the search.

## 3. Add and deploy a Winget app

- [ ] **Add app**, **Find...** next to Winget ID, search `7zip` and **Use**
      `7zip.7zip`. Set `ZZ-Test-A` as Required. Save.
- [ ] Settings > Storage: tool found, init.intunewin built (build it if
      not).
- [ ] **Send to Intune** - the plan says Create; the log shows `[GRAPH] POST ...`
      lines for the create and the upload, and **no** line containing
      `blob.core.windows.net`.
- [ ] Afterwards the app has an App ID (Apps list: Deployed) and the portal
      shows it, assigned to `ZZ-Test-A` (Settings > Automatic checks: push
      groups after creating is on by default).
- [ ] Select another new app with the same name as something already in
      Intune and press Deploy - it is skipped with "already in Intune -
      link it" instead of creating a second one.
- [ ] Deploy another test app and **close the app window while it runs**.
      The console says it waits for the running step; once it has
      finished, start the app again - the app has its App ID in the
      catalog, and Activity says its groups weren't pushed.
- [ ] Deploy one more and **reload the page (F5)** while it runs - within
      about 20 seconds of the step ending, the app shows as Deployed.

## 4. Deploy settings and an app with its own package

- [ ] Add an app without a Winget ID, put an installer in its package
      folder, **More > Package** - the .intunewin is built.
- [ ] Deploy it without a detection rule - skipped, pointing to Deploy
      settings. Set a File or Registry rule in the editor's **Deploy
      settings**, Deploy again - created; the portal shows the same rule.
- [ ] Change the install time to 61 - it is saved as 60 (Intune's 5-minute
      steps). Return codes and dependencies arrive in the portal as set.

## 5. Groups on apps

- [ ] Add `ZZ-Test-B` under **Excluded** for the 7-Zip test app, **Push
      groups** - the preview lists `[required] EXCLUDE ZZ-Test-B`; Apply; the
      portal shows the exclusion.
- [ ] Assign the app to "All devices" in the portal, then preview a push -
      the preview says that target will be removed. Cancel.
- [ ] Select two test apps, **More > Add groups...** `ZZ-Test-A` as
      Available, with "then push" ticked - the push preview opens for both.
- [ ] **More > Remove groups...** takes it away again.
- [ ] **More > Batch edit...** on both: tick Owner, type a value, keep "then
      push" - both show it in the portal.

## 6. Groups page

- [ ] **Groups**: `ZZ-Test-A` lists the apps using it. Open it - its
      members from Entra ID.
- [ ] Search a user, **Add**, **Update group** - the portal shows the
      member. **Remove** takes them out again.
- [ ] **New group** `ZZ-Test-C`, Create - it exists in Entra ID.
- [ ] **Rename** `ZZ-Test-A` to `ZZ-Test-A2` - Entra ID has the new name,
      and every catalog app that used it now says `ZZ-Test-A2` (including
      Excluded).
- [ ] **Delete several...** `ZZ-Test-C` - gone from Entra ID.

## 7. Platform scripts

- [ ] **Platform scripts** lists what the portal shows under Devices >
      Scripts and remediations > Platform scripts.
- [ ] **New script**, `Write-Output "hello"`, name `ZZ-Test-Script`, group
      `ZZ-Test-B`, tick "send these groups", **Create in Intune** - the
      portal shows it, assigned, with the text intact (no stray characters
      at the top).
- [ ] **Edit** loads the text and the group back. Empty the group list and
      save - asked first; afterwards the portal shows no assignment.
- [ ] **Save local copies** - every script gets a local copy ("Saved");
      change one in the portal - it reads "Differs".
- [ ] **Run status** shows rows per device once it has run (a new script
      may have none yet).
- [ ] **Delete** asks, and removes it from Intune; the local copy stays
      until the next Save local copies.

## 8. Install status, delete

- [ ] **More > Install status** on a deployed app - rows per device, the
      counts match the portal's "Device install status".
- [ ] Select two test apps, **More > Delete from Intune** - asked once,
      both gone from the portal, their App IDs cleared in the catalog.
- [ ] On a failed device's row, the **Error** column explains the code, and
      *Why installs fail* above the table lists the most common ones.
- [ ] **More > Retire...** on a test app with groups: its assignments in
      the portal become Uninstall for the same groups, the list says
      *Retiring*, and the dialog counts the devices that still have it.
      **Finish** deletes it from the portal, and **More > Whole catalog > Retired
      apps** lists it; **Restore** brings it back without App ID or groups.

## 8b. Assignment filters, history, built-in packages

- [ ] Create a filter in Intune (Tenant administration > Filters). In an
      app's *Assignments*, pick it (the list offers the tenant's filters),
      save, **Send groups only**: in the portal, every included group has
      the filter, the excluded group none. Checks reports no difference;
      change the filter mode to *exclude* and it reports one.
- [ ] Settings > Storage, *Build packages with: Built in*.
      Package an app with its own installer, send it to Intune: the
      upload commits and the app installs on a test device.
- [ ] An app's **History...**: the edits above are listed field by field
      (from the Editor), the group push as an Intune step. **Undo** on one
      change puts those fields back.

## 9. Start-up checks

- [ ] Settings > Apps & defaults > Automatic checks: tick "Run Checks when the app opens",
      Save, close the app window and start the app again - the Checks tab
      shows a count, and Activity says how many findings.

## 10. Managed updates

Use a small Winget app with an older version still in winget (e.g.
`7zip.7zip`), one pilot group with one test device in it, and a second
group with another device.

- [ ] Settings > Releases: pilot group `ZZ-Test-A`, rule
      "0 days, 50 %, 1 installed", all three automatic switches **off**.
      Save.
- [ ] Add the app, tick **Managed updates**, App version = an *older*
      version than winget's newest (e.g. `23.01`). Required for
      `ZZ-Test-B`. The editor's install command ends with `--version
      '23.01'`; Deploy settings > detection is the generated script.
- [ ] **Send to Intune** - one app in Intune under the catalog's name. On the
      `ZZ-Test-B` device, that exact version installs and Intune reports it
      installed (the detection script works under SYSTEM).
- [ ] Releases > Release tools > **Check winget for new versions** (or More > Whole catalog) - the app shows
      "-> newest".
- [ ] **More > Release new version...** with the newest version - a second
      app "*name version (pilot)*" appears in the portal. It supersedes the
      first (Properties > Supersedence) and is assigned Required to
      `ZZ-Test-A` only. The list shows "pilot x.y".
- [ ] On the pilot device the new version installs (an update, not a
      second install). The `ZZ-Test-B` device stays on the old one.
- [ ] **More > Promote pilot release...** shows the pilot counts and "the
      release rule says it is ready". Promote: the pilot app is renamed to
      the app's name and assigned to `ZZ-Test-B`. The old one is renamed
      "*(superseded)*", without assignments. The catalog's App ID is the new
      app's.
- [ ] The `ZZ-Test-B` device updates to the new version.
- [ ] **More > Roll back to previous version...** - the old app gets
      `ZZ-Test-B` again and its name back, and the new one is "*(rolled
      back)*". Devices keep the newer version (nothing is uninstalled).
- [ ] Release and promote once more, so there are two superseded versions.
      **More > Delete old versions from Intune...** - the older one is gone
      from the portal; the newest superseded one is still there, and its
      supersedence to the deleted one is gone.
- [ ] Release once more, then **More > Withdraw pilot release...** - the
      pilot app is deleted from the portal.
- [ ] Settings > Releases > Nightly run > **Plan only** - a report under Logs\reports
      (Open reports folder) lists the app with what the run would do;
      nothing changes in the portal.
- [ ] **Schedule** at a time two minutes from now - the task "Intune App
      Catalog - managed updates" is in Task Scheduler. Turn on "release
      automatically", release nothing yourself, and wait. The run releases
      the newest winget version to pilot, and Settings lists the run.
      Then **Remove** the task.
- [ ] **Release rings:** Settings > Releases > rings
      `Second: ZZ-Test-B`. Release a new version: Releases shows
      "ring 1 of 2 - Pilot". **Next ring...** - the pilot app is now
      assigned Required to `ZZ-Test-A` *and* `ZZ-Test-B`; the row says
      ring 2 of 2. Promote, then clear the rings again.
- [ ] **Install deadline and restart:** set Install deadline 2 days and
      Restart grace period 60. Release a version - in the portal, the pilot
      app's Required assignment shows the deadline (two days on) and the
      restart grace period. Set both back to 0.
- [ ] **Fast track:** Release new version... with **Fast track** ticked.
      The assignment's Delivery optimization priority is "Content download
      in foreground". With the schedule on, the "Intune App Catalog -
      fast-track updates" task exists; once the fast-track hours are over
      and the pilot device installed it, that task promotes it (even with
      automatic promotion off).
- [ ] **App's own rule:** in the editor, Managed updates > this app's rule
      "In each ring at least 0 days". Releases marks it "own rule",
      and the verdict says "This app's own rule".
- [ ] **Older versions on devices:** on a device, install an older 7-Zip by
      hand. A day later (inventory runs about daily) Releases's
      "On older versions" counts it - with the permission
      DeviceManagementManagedDevices.Read.All; without it, the page says
      so.
- [ ] **Alerts:** in a Teams channel, ... > Workflows > "Post to a channel
      when a webhook request is received"; paste its address in Settings >
      Alerts, Send: when something needs a look; Save; **Send a test** - the
      card appears in the channel. With an email (from a mailbox, to you,
      and Mail.Send granted), the test email arrives too.
- [ ] **Trend:** after two nightly runs, Releases shows the line
      "Devices on the current version, last 30 days".
- [ ] **Health:** Settings > **Check health now** - the certificate's expiry
      and "Signing in to Microsoft Graph works".
- [ ] **Release window:** untick today's weekday, turn on automatic
      release, **Run now** - the report says "waiting for the release
      window". Tick it again.
- [ ] **Hold reason and automatic withdraw:** release a version whose
      install fails on the pilot device (e.g. a wrong install command);
      Releases shows "on hold ... Why: 1 device: 0x...". With
      *Withdraw automatically at* 30 % and three failed devices, the next
      run withdraws it.
- [ ] **Drift:** change an app's assignment in the portal, **Run now** -
      the report and alert list it. With *put the catalog's groups back*,
      the next run restores the catalog's groups.
- [ ] **Backup:** after a full run, Backups has `catalog-<date>.zip`.
- [ ] **Apps worth adding:** More > Whole catalog > Apps worth adding... lists apps from
      the devices; **Add...** opens a new app with winget searched.
- [ ] **Unattended:** **Create the setup script**, run it as administrator,
      **Check again** - all three steps OK. Sign out; the next run still
      writes a report.
- [ ] **Monthly report:** **Create last month's report** - an HTML file in
      Logs\\reports (and an email / Teams card with alerts set up).
- [ ] **Test tenant first:** point *Test tenant's catalog folder* at the
      test tenant's catalog; a Winget app newer on winget but not promoted
      there is reported, not released.
- [ ] Optional, own package: an app with its own MSI, detection by MSI
      product code. Tick Managed updates, put a newer MSI in its folder,
      **Release new version...** The version and product code are read
      from the MSI, the package is rebuilt, and the pilot app's detection
      shows the new version and product code.

## 10b. Newer features (2.20 - 2.26)

- [ ] **Groups by object ID:** push groups for the 7-Zip test app, then
      rename `ZZ-Test-A` in the Entra portal and push again - the step stops
      with "renamed in Entra ID to ..." and points to More > Whole catalog > Replace a
      group in all apps; nothing is sent. Replace it there; the next push
      works.
      `<catalog>\.integrity\groups.json` holds the group's ID.
- [ ] **Two groups with one name:** create a second `ZZ-Test-B` in the
      portal and push - the step stops and says the name isn't unique.
      Delete the second one.
- [ ] **Several admins:** on a second PC (or as a second Windows user)
      open the same catalog, start **Release new version...** on the managed
      app; on the first PC the Apps list shows the row as "Being changed"
      with the other user and PC. When it's done, the row is back to normal.
      **More > Whole catalog > Activity > Catalog changes** shows who made each change.
- [ ] **Windows in another language:** on a PC with German (or another)
      display language, without the WinGet PowerShell module: search winget
      on Add apps, open a Winget app's version picker, run Checks with
      Winget IDs - all work, and Home suggests installing the module. Then
      `Install-Module Microsoft.WinGet.Client -Scope CurrentUser`, restart -
      the same, without the hint.
- [ ] **Version picker:** on a Winget app with managed updates, the
      version field lists winget's versions; pick one - the column shows it
      pinned (lock), newest when not pinned.
- [ ] **Backups locked down:** change a copy in Backups by hand, then
      **Restore** it - it's refused as changed outside the app.
- [ ] **Compliance report:** Updates > **Compliance report** - the CSV has
      a Compliance column per app and a totals row; Excel opens it with
      umlauts intact.
- [ ] **Activity > Catalog changes, Undo:** edit an app's owner, then More > Whole catalog > Recent
      changes > **Undo** - the old value is back.

## 10c. Blocks and the code editor (2.25 - 2.26)

About 20 minutes. Use the 7-Zip test app, an MSI app and a script app (Add
apps > Script, any template); keep a test device in the pilot group.

- [ ] **Winget blocks:** open the 7-Zip test app, *Install & detection*. The
      commands show as blocks: PowerShell, Find winget and Install locked;
      Version and For linked (a click goes to Install with / Install for);
      the Install command field below is read-only.
- [ ] **Extra winget option:** *+ Add* > `--override`, value `/S`, Tab. The
      install command now ends with `--override '/S'`. Save, Send to
      Intune, install on the test device - it installs silently. Release a
      newer version: the pilot app's command still has `--override '/S'`.
- [ ] **Refused values:** try `--override` with `/S & calc` - refused with
      a message, the command is unchanged.
- [ ] **Save straight away:** change the option's value and click Save
      without leaving the field first - reopen the app: the new value is in
      the command.
- [ ] **Edit as text:** click it, type something at the end of the install
      command - it stays text (not blocks) while you type; *Back to
      blocks* only appears when it's one of their forms again. Cancel.
- [ ] **MSI blocks:** on the MSI app, add the property `ALLUSERS` = `1` and
      `INSTALLDIR` = `%ProgramFiles%\ZZTest`. The command has
      `INSTALLDIR="%ProgramFiles%\ZZTest"` (quoted). Send to Intune and
      install - it lands in that folder.
- [ ] **Detection blocks:** on a managed Winget app, *Detection rule*:
      Script shows the managed release's blocks. Change *Name Windows
      lists*, Save; Release a newer version - the pilot's detection uses
      that name. Clearing the name is refused (the release needs it).
- [ ] **Own detection script:** set Type to Script with a script of your own
      - *Open in the code editor*: line numbers, colours; a syntax error is
      marked with its line and Apply is disabled; fix it, Apply, Save.
- [ ] **Package script editor:** on the script app, *Edit Install.ps1*. The
      version marker lines are grey and locked: typing, Tab, Backspace at
      the next line's start and dragging text onto them are all refused.
      Add a `Write-Output` line, Ctrl+S - saved; the app editor stays open.
- [ ] **Marker can't be switched off:** put `<#` before the marker lines and
      `#>` after them, Ctrl+S - refused. Same with `exit 0` before them.
- [ ] **Someone else's change:** with the script open, change the same
      `Install.ps1` in Notepad and save it there; then Save in the app -
      refused as changed since you opened it, nothing overwritten.
- [ ] **Previous version and Build:** *Previous version* loads the copy from
      before your save (from Backups); *Build package* closes the editor
      and shows the build on top. Send to Intune and install on the test
      device - the new `Write-Output` is in the IME log.
- [ ] **Minimize:** open Install.ps1, type something, minimize the editor,
      click *Edit Install.ps1* again - it comes back with what you typed.
- [ ] **Several admins (2.26.2):** with the app open on two PCs, start
      Release on one - the other shows "Being changed" with the user and
      PC, and its Release is refused. A double click on Release on one PC
      creates only one pilot app in Intune.
- [ ] **Activity > Catalog changes:** the script save shows there with your user name.

## 11. Clean up

- [ ] Delete the test apps from Intune and the catalog (with every
      superseded or pilot release of the managed one), the test groups, and
      the `ZZ-Test-Script` platform script and its local copy.
- [ ] The script app and its package folder, and `%ProgramFiles%\ZZTest`
      on the test device.
- [ ] Put back anything you changed on a real app while testing.
