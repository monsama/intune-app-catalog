# Changelog

## 2.80.88

- **An app's page, Versions: room around the buttons** - Turn on managed updates and those beside it touched each other and the heading below.

## 2.80.87

A security check of the whole app - the sign-in and the server, what it takes in, the scripts for the devices, the container.

- **Remove from devices: a user could get the PC's highest rights.** The script ran every uninstall command Windows lists for the program as SYSTEM - also those in a user's own list, which anyone can write. A program installed for one user only is now removed as that user, with their rights. **Apps you already have keep the old script:** Home says so with a problem on top - Update them puts the new script in, then builds and sends.
- **The container has a supported PowerShell: 7.6 LTS** (until November 2028). It was 7.5.0 of January 2025 - Microsoft's image is no longer updated, and 7.5 has had no fixes since November. The image now takes Ubuntu's and Microsoft's own package, checked against its SHA256; a build says when there is a newer one. backup.sh and update.sh use a supported Alpine.
- **Sign in with Microsoft: the group that may sign in, and turning the admin password off, are the admin password's own.** A member of the group could name another group and lock everybody else out. To turn the password off: somebody signs in with Microsoft once, then the admin signs in with the password and does it. Is it off already, it stays off; a member can turn it on again.
- A winget app sent as a package: its installer is downloaded from public addresses only, each redirect checked, 4 GB at most - a link in winget's list could make the server ask an address in its own network.
- ImageGlass as default for HEIC: its file is under Program Files - in ProgramData a user could make the folder first and change the defaults of everyone on the PC. Update scripts, then send.
- Clean-up scripts (HP): left-over folders are removed only when SYSTEM made them, never through a link. Update scripts, then send.
- A very long program name from a device no longer keeps the server busy; a name with a typographic quote can't end a line of a detection script.

## 2.80.86

A bug check of the whole app - the pages, the server, the steps it runs, the scripts for the devices and the server.

- **Settings can't be lost by a full disk.** They were written straight into the file; cut off, the next start began with the defaults - connection, sign-in and rules gone. Now written beside it and moved over. A file that can't be read is said in the log, and a copy of it kept.
- **backup.sh keeps the backup there until the new one is written.** Those older than 14 days went first: a failed backup after three weeks left none. **update.sh goes back to the version before** also when the new one can't be started at all.
- **An answer that arrives late no longer lands on the wrong app.** With another app opened meanwhile, its groups, uninstall state, editor fields, icon, winget details, older devices or script status could show for this one - and Send, Delete and Save worked with them. A device put in a group: the one it was asked for.
- **Retire: Finish is offered only once no device has the app.** "Uninstall pending" counted as removed, and devices without a clear answer as gone. The nightly clean-up leaves an app being retired alone, and no device is put in a group that uninstalls it.
- **Older devices:** a device that couldn't be taken out of the group is tried again the next night - it was forgotten and stayed in. One app that can't be sent no longer holds up the others.
- **Settings: a save keeps what isn't saved yet in the other cards**, and Security saves a new NVD key together with the ticks beside it - the ticks were lost. Connection and Sign-in no longer say "Unsaved changes" after a save.
- Groups: removing a member or an assignment keeps who is still to be added, and the description typed.
- Apps: a version being typed in the list stays when the list is drawn again; sorted by status, names with a digit at the start are in their own stage.
- Uninstalls: a list that couldn't be read says so and is read again, instead of "No uninstalls".
- Add: a PSADT app closed with an error although it was added; a second script app started with the first one's scripts.
- **Platform scripts:** the groups are checked before the script is made (a wrong name left a second script at each try), two groups of the same name are refused, and an excluded group no longer comes back as an assigned one in a local copy.
- **Build package for several apps:** one with a comma in its name was left out and the build called done; a package is always named after its folder, so an older one is never sent in its place.
- Certificate added or removed: the ones there are read with their content first; when Graph doesn't give it, nothing is changed.
- Deleting an app from Intune clears its links to other apps first.
- A script written in the old Windows encoding keeps its umlauts; times from Intune are in the server's time zone everywhere; a winget version published again with another file is read again; the detection of apps like PowerShell 7 is recognized as the app's own again.
- The "Set registry values" script makes the key only when it isn't there - with other values in it, those were lost. **Scripts already made from it keep the old line**: on the app's Scripts, put the New-Item line in `if (-not (Test-Path ...)) { }`.
- Test connection with another tenant's values never takes the app's other requests there. Two changes at once to a known problem or a product name are both kept. A step followed in two tabs shows its next step in both.
- deploy.sh takes several names (ICA_HOST with commas) and says the image that is running; `ICA_ALLOW_PFX_EXPORT` in .env reaches the app.
- A new test suite, Steps: the step scripts against a made-up Graph, the server's scripts against a made-up docker.

## 2.80.85

- **Software on your devices: winget's newer version has its own column**, Newer in winget - it was a label behind the versions. A click on its header sorts by how many devices have an older version.
- **An app's page: the text beside a label is level with it** - the Overview's Check, Uninstall password and Vulnerabilities, the Activity's rows, the date beside Old.

## 2.80.84

- **An app's Devices: the app a dependency came with has its own column**, Came with - it was a label behind the device's name. The column shows only when a device has one.
- An app's Devices: a gap between Sync and Retry now...
- An app's Devices: the free width goes to the Error column again, not to Version.
- **Tables with labels: the text is level with the label**, not 2 px above it (an app's Devices, Versions and Activity, a device's apps, a group's apps, the dialogs, the permissions in Settings).

## 2.80.83

- **Remove Cortex XDR works with Cortex XDR 9.** Its tamper protection refused msiexec ("Error 29000 ... Anti-Tampering is enabled") before it looked at the uninstall password. Now `cytool protect disable` turns it off first, with the same password given on its input (never on its command line or in the log), and `cytool protect query` confirms it:
  - still on (a wrong password): nothing else is tried, and the log says to check the password;
  - msiexec fails anyway: the protection is turned back on - the device doesn't stay unprotected;
  - no cytool (Traps, older agents): msiexec with the password alone, as before.
  - Apps already sent: take the newer scripts on its page, Build package and send it.
- **Send to Intune is refused while its uninstall password isn't set** (Remove Cortex XDR) - every device would fail without it. Settings alone still go.
- **An app's page: one part per tab.** The bar above is real tabs - Overview, Settings, Devices, Versions, Activity each show their own part (read when first opened), not one long page with every part under the Overview again.
  - The Overview: the status card and two tiles, Version and Assignments, out to the right edge. The Devices tile is a row of the status card ("47 of 53 installed · 4 failed", a click opens the Devices tab); when Intune last checked is in its Check row; the App ID with Copy and Open in Intune is the last row of Settings.
  - Test is a tab only while a test runs; Test on a device... above starts one.
- **The status card as a table**: label, what it is, its button at the right edge - Check, Devices, Uninstall password, Vulnerabilities. The list of known vulnerabilities is folded under its row (Show all N).
- **Uninstall password set right in its row** (was a dialog): typed hidden with Save, Cancel and Remove, and one word for where it stands - Not set, Not in the package, Not sent, Set. Settings has the same row under Installs, with Build package or Send to Intune beside it.
- Assignments: the pilot groups in a box like the other groups; every group box reaches the tile's right edge.
- Sweep: Set product... on the card kept the uninstall password row; a check that couldn't run still shows the Devices row.

## 2.80.82

- **Vulnerabilities: no more decades-old CVEs for a current version.** An NVD entry that lists a product as `*` without a version range (the product as the platform of an add-on or plug-in, or old entries with no version known) no longer counts as "every version" - Firefox 161.0.1 was shown CVE-2009-2469 ("before 3.0.12") and other ones from 2007-2011. Entries with a range or an exact version count as before; a CVE fixed in the next release still shows.
- **Recommended apps: Firefox, Firefox ESR and Thunderbird in German or French.** Their row has a language choice - English (US), Deutsch, Français - that adds winget's package for it (`Mozilla.Firefox.de`, `Mozilla.Firefox.fr`); the plain package is English (US) whatever Windows' language. Chrome and Edge need none: one installer follows Windows' language.
  - Their vulnerabilities are looked up as Firefox's / Thunderbird's own: a language package (`Mozilla.Firefox.de`) was looked up as a product the NVD doesn't have, and showed none (sweep).
- **Names on devices: one program under several names is offered once.** "Mozilla Firefox (x64 de)", "Mozilla Firefox 72.0.2 (x64 de)", "Mozilla Firefox 70.0 (x64 de)" (older Firefox had its version in the name) are now one suggestion, "Mozilla Firefox", with all their devices - taken, it finds the old versions too (before, the name taken missed them). Names that would lose a number the app needs (Office 2016 and 2019) stay apart.

## 2.80.81

- **Remove Cortex XDR** in the starter set (Clean-up, not ticked by default): removes Palo Alto Networks' Cortex XDR agent (and its earlier name, Traps) unattended with msiexec and its uninstall password - for leaving Cortex XDR.
  - The password is set on its page (Overview > Uninstall password > Set...) - typed hidden, kept in its packages folder as uninstall-password.txt, so it goes into its package only: not into its scripts or the detection rule (Intune shows those), never sent back to the page, never written to the device's log (masked in Windows Installer's log too). Build package and send it after setting it.
  - Without the password a device does nothing and fails, saying where to set it. A restart may finish the removal (3010).
  - The package's script editor doesn't show or change that file, and a password with letters such as ä or € reaches msiexec as typed (sweep).
- Clean-up apps: an MSI that needs a password gets it from a file beside the script; any password among an uninstaller's arguments is masked in the log.

## 2.80.80

- The navigation on the left collapses to icons: the toggle at its foot (remembered by the browser) - the names as tooltips, the counts as small badges on the icons, the tables about 160 px wider. Under 1400 px it is collapsed by itself until you choose; a medium window (under 1100 px) shows the icons anyway.
- Tests: a toast shown while a dialog is open no longer counts as cut off by the dialog (it sits on the window) - the Batch edit check failed now and then for it.

## 2.80.79

- **No side panel.** A click on an app opens its page (the panel's Overview is the page's Overview; Devices, Versions and Activity are there too). Ctrl or Shift and the checkboxes select apps for the toolbar's actions, as before; the panel's More and buttons for several apps are the toolbar's. More > Versions and release opens the page's Versions.
- **Installed in the Apps list**: every device that has the app, by Intune's inventory - "55 on devices · 7 older", the bar current against older, older opening Bring up to date - and under it Intune's own count for the devices it is assigned to ("Intune: 3 of 3 installed"). An app installed by hand or by an older package showed only Intune's 3. The Older column is gone (it is in Installed).
- **Bring up to date** (Older):
  - An old copy an update left behind is found: a device with the current version **and** an old one (an update installed beside an old MSI, or a copy one user installed) is marked "old copy left" - not older, not put in the group again. **Remove the old ones...** adds a script app "Remove old <app> (before <version>)" for those devices: it takes the versions older than the current one off, each by its own uninstaller - only where the current one is there too, so the only copy is never removed.
  - How far the devices put in the group got: up to date, installed (the inventory catches up within days), failed, waiting - from Intune's install status; a failed device is marked in the list.
- **Home: the most urgent updates** - programs with known vulnerabilities of CVSS 7 or more on devices, worst first, most devices next (from the Software list, no Graph call); its button opens Software's Vulnerable programs.

## 2.80.78

- The server's other scripts have the same names as the other apps too: `deploy.sh` (was `deploy-ica.sh`) and `scripts/backup.sh` (was `scripts/backup-ica.sh`). The old names still work for a while: they say the new name and run it. A `git pull` on the server brings them.

## 2.80.77

- The server's update script is `scripts/update.sh` - the same name as the other apps (it was `update-ica.sh`). `update-ica.sh` still works for a while: it says the new name and runs `update.sh`. The server gets the new name with a `git pull` (or `sudo ./scripts/update-ica.sh` without a version, which pulls first).

## 2.80.76

- **The server version (Docker) is the only version.** The Windows desktop variant - IntuneDeployment.ps1 started on a PC, with its app window - is gone; the server version never used its parts. Nothing the server version does changes. Gone with it:
  - the start token, the app window, the loopback ports and the 6-hour idle stop (the server signs in and runs until its container stops);
  - Open folder (catalog, scripts, reports, certificates, a package's folder) - the files are on the server's data volume;
  - the Windows scheduled tasks and "Run while nobody is signed in" (the server's own schedule runs the nightly and fast-track runs);
  - Upload this certificate, Check certificates and Add required permissions with a sign-in window - the **Entra setup script** does it on a Windows PC;
  - Settings > Prerequisites and Install the WinGet module (the image has what it needs), the packaging tool (IntuneWinAppUtil.exe) and Build packages with (the app's own packager), the Folders card;
  - Detection from an app on this PC and Read this PC's apps - the PC helper scripts do both on any PC;
  - the release zip: a release is its entry on GitHub and the image on ghcr.io.
- What runs **on the devices** (install, detection, clean-up, download and retry scripts) stays as it is, in Windows PowerShell 5.1 there.
- Tests: every suite starts the server as the container runs it (server mode, signed in). CI runs them on Linux only - plus the logic tests in Windows PowerShell 5.1, for the device scripts - so a release takes less time.

## 2.80.75

- Apps > Software: "x in winget" was the OLDEST version of the package winget lists under that name, since 2.80.27 (the comparison the wrong way round) - "1.60.33 in winget" for Logitech Presentation (2.10.34). Now the newest, and by the package's newest version under any of its names - a package renamed since kept its old versions under the name devices report: "6.22 in winget" for VNC Viewer (7.15), "1.3.8.1" for UltraVNC (1.8.3.2), "96.0" for Firefox.

## 2.80.74

- Retry now (a failed install in an app's Devices list) sets it up on the device itself: a temporary platform script for that one device clears the app's saved state there (its result and Intune's 24-hour wait - this app only, for the device and each user) and restarts the Intune agent a minute later, which then tries the app again within minutes. It runs at the device's next check-in (the device is asked to check in now too); the bell says when it ran. The script and its group are removed when done (after 24 hours without a run too); the agent's restart is a one-time scheduled task that removes itself, expires, and is removed by the next run if it couldn't. Copy script is still there in the question, to run it on the PC yourself.
- No new permission: the error summary's (platform scripts and groups).

## 2.80.73

- Fix: Apps > Software showed no newer versions from winget ("winget's index couldn't be read for newer versions - Argument types do not match") since 2.80.71 - the versions of a program's names were handed on in a form PowerShell couldn't bind. "Outdated" and "x in winget" are back.
- The tests now read Software with a winget index too (the server's way on Linux) - the path that broke had none.

## 2.80.72

- One look on every page (a measured audit of every page and the Settings sections):
  - The app page's cards are as square as every other card (they had round corners - the app's look is square since 2.80.37).
  - The section headings of a device's and a group's page ("Groups (8)", "Catalog apps", "Members") are the app page's section size - they had the browser's own.
  - Every filter chip is one height (Uninstalls' and the app page's were 2px lower than Software's and Devices'); the group chips one size (a device's were larger).
  - The toolbar's Send all waiting is the size of the buttons beside it; a stage button in the list ("Changes to send") as bold as the other badges.
- A layout test measures this on every page, light and dark - a new rule that leaves the scale shows up.

## 2.80.71

- Apps > Software's "looks like ..." from a tenant's list:
  - Words many programs share (desktop, service, manager, agent, driver, update ...) don't make a match alone - "Windows desktop defaults" was offered for every "... Desktop ..." program (Desktop Runtime, Threema, ChatGPT, IP Desktop Softphone).
  - A version in the app's name must be the program's: "Python 3.15" isn't offered for Python 3.12 or the Python Launcher.
  - A catalog app that has its program already isn't offered for others - its components were ("TeamViewer Meeting", "Arctic Wolf Agent Containment", "Lenovo Vantage Service"). Link one by hand when it is the same app (Belongs to a catalog app).
- Apps > Software: a winget package older than a version on devices of the same program doesn't make it "outdated" - an abandoned Firefox package said "96.0 in winget" next to Firefox 70.

## 2.80.70

- A number in an app's name counts when the app looks for its name on devices: "Microsoft 365 Copilot" (the Store app, formerly Office) was offered "Copilot" / Microsoft.Copilot - Windows' Copilot app, another one - in Software ("looks like") and on its page ("Is it one of these?"). A version isn't such a number.
- Apps > Software: a program with its version in its name ("KeePass Password Safe 2.56", "... 2.61") is one row with its versions - each version was a row of its own. Only a version at the end of the name goes: "(x64)", "(64-bit)" or a year stay (those can be other programs).
- Sweep: a catalog app whose name on devices was learned with its version (before 2.80.32) still finds its program in Software, now that the version is taken off the program's name.

## 2.80.69

- Less text:
  - A device's page: the group an app comes through is its role's tooltip - written under it only where it isn't the group most of its apps come through (that line under every row was most of the page); an error reads as its code and the first clause of its meaning (the whole and the fix on hover); Other software's intro is one line.
  - Settings: the hints on group names, favourites, profiles, release rings, alerts and the NVD are one line each - the whole text on hover.
  - Devices and Groups with nothing picked: "Search for a PC on the left." / "Pick a group on the left - or search Entra ID." - the rest on hover.

## 2.80.68

- Releases and the Apps list show the older installs of a starter app that watches winget (TeamViewer, QuickSupport), with Bring up to date - its page found them, the list left them out (only managed updates and own packages were offered). Its detection wants the minimum version its scripts carry, so it updates older devices once that is winget's newest; before that, Bring up to date says to update its scripts first (or turn on Keep starter apps' scripts current). A device's Bring up to date takes them too.
- Google Chrome (from Google) watches winget's Google.Chrome as TeamViewer watches its package: its scripts want that version at least, and Releases shows its older installs with Bring up to date. winget lags behind Google - never too high. Once after the update it shows "Newer scripts" (the minimum version goes in): Update scripts and send, or the nightly run with Keep starter apps' scripts current.
- Releases and the Apps list: a rollout of one line ("everyone", "not managed") sits in the middle of its row, as the other columns - an empty second line kept it at the top.
- Apps > Uninstalls: an uninstall group with nobody in it says "nobody in its uninstall group" (not "0 of 0 removed") and isn't counted as running - the tab said 3 for one. Its chips: All, running, done, with failures, retired.
- Sweep: a message showing when a dialog opens is placed again (it lay over the dialog's buttons), and back in the middle of the page when the dialog closes.
- Sweep: the nightly run leaves a watching app's scripts alone while winget's version of its package isn't known here (they would have been written without a minimum version); its texts say a fix from a raised minimum apart.
- Sweep: Bring up to date for a watching app whose scripts are behind says so (not "turn on managed updates").
- Google Chrome's version on a device is the higher of Windows' list and Google Update's - an update Chrome staged until its restart counts, so the minimum version doesn't make it "not installed" meanwhile. To be confirmed on a PC with a pending Chrome update.
- Sweep: the Apps list's cut texts go back and are measured again when the side panel opens, closes or changes width - texts let out for the wide list stayed, and the list ran past its box with the panel open (seen on a slower machine).
- The progress bars (Uninstalls) and Software's version column width show on the server - the page there allows no style attribute, and they were set that way (empty bars). The layout tests now load the page with the server's style rule.

## 2.80.67

- The app page is simpler, with less text:
  - Devices: one box for what needs attention - a line per cause with its fix button, How to fix folded, one fix script (the retry and the reset are one) and Try again on all; the summary sentence is the chips' tooltip; an error the box explains shows as its code in the rows (the meaning on hover); the Details column is the state's tooltip.
  - Versions: "Not managed - winget's newest at install time, not updated afterwards." instead of a paragraph (what managed updates do is the button's tooltip); the repeated "Devices get ..." line and Earlier versions in the catalog are gone - History and restore (Activity) has them.
  - Settings: a Winget app's generated commands have no row of their own (Installs says winget); Detection rule reads "installed when winget lists it".
  - Overview: when each part was sent to Intune is the tooltip of In Intune, not a line of dates.
  - Test: one line ("Test on one PC first - it goes into <group>."), the rest in its tooltip.
- Messages are at the bottom with a dialog open too - at the bottom left, beside the dialog; at the top only when the dialog's buttons are there.
- Settings > Releases > Keep starter apps' scripts current (was: Keep download apps' minimum version current): the nightly run puts in, builds and sends any starter app's newer scripts - this version's fixes too, not only winget's newer version for TeamViewer - in the release window. Scripts changed here and apps not in Intune yet are left alone and said; Home says where the switch is.

## 2.80.66

- Sweep: the nightly run read the Software list kept on disk (2.80.63) instead of Intune - it looked up the vulnerabilities of an old list, weeks old when nobody opened Software. Only the page takes the kept list now (and reads anew behind it).
- Apps > Software's list kept on disk (2.80.63) is read on Windows PowerShell 5.1 too - it never was there (a JSON option PowerShell 7 has only).
- Sweep: the vulnerabilities' speed-up of 2.80.64 now takes full effect - each product's list was still prepared anew for every version (it arrived as a new copy each time).
- Sweep: Apps > Uninstalls counts a device Intune lists twice (without a user and with one) once, with its newer state - the last row decided, and a device that is a member and its user's device counted twice.
- Names on devices: its table the dialogs' own - it had the Apps list's grid, whose top line didn't show, and the table took the focus when it opened (Close has it now).

## 2.80.65

- Names on devices for programs installed side by side - one product per major (.NET, Java ...): the name learned keeps the major the app's name says. ".NET 10 Desktop Runtime" learns "Microsoft Windows Desktop Runtime 10", which finds 10.0.16 but not 11.0.1 - with the name alone, a device with .NET 11 counted as having .NET 10 (its detection satisfied, .NET 10 never installed). A hint kept before gets the major from the catalog's version. .NET 8 and 9 side by side can be offered now too (each its own name).
- Apps > Software: Risk says "-" (not checked, with why on hover) for a program no NVD product is known for - an empty cell looked like a check that found nothing.

## 2.80.64

- Apps > Software: the known vulnerabilities worked out much faster - each product's NVD list read once, and each version bound compared with a version once (many vulnerabilities share one: all fixed in the same release). Each entry was checked anew for each version: 4 minutes of a tenant's 4-minute Software read. The results are the same (a test checks them against the check of each entry).
- Apps > Software: a program whose vulnerabilities can't be worked out is said in the log - they were left out without a word.

## 2.80.63

- Groups > a group > Assign apps opens the same dialog as the Apps list's Add groups - the group ticked as Required (or another assignment, several at once), the apps chosen in it, the ones that have it already said so. Its own dialog before, one assignment at a time. Then send assignments, as Add groups does.
- Apps > Software shows the list from the last read at once - after a restart, or when the hour it is kept is over - and reads it anew behind it, swapped in when it is there (a large inventory waited a minute or more, every time). A changed link or product, or another tenant, throws the kept copy away.
- Apps > Software works out the vulnerabilities about 50 times faster: the kept NVD answers and the products set by hand were looked up on disk for each program and version (6 s of 8 for 3000 programs). The server's log says how long each part took (Intune, matching, winget, vulnerabilities).
- Apps > Software keeps reading when you leave it, and back there it waits for that read - it started a second one (and the wait from the start). Once read, it is kept an hour: back there it shows at once.

## 2.80.62

- Retired apps are in Apps > Uninstalls - its "Retired" chip: each with the date it was retired and Restore (the Retired apps dialog before). Every app on its way out - and gone - in one place; More > Retired apps opens it there.

## 2.80.61

- Promote and the ring decisions: a release's install counts are read from its devices' install report when Intune refuses its summary (Bad Request for some apps) - the Promote dialog said "The pilot's install counts couldn't be read".
- Apps > Software about 20 times faster to work out: the suggestions which catalog app a program looks like took about 5 ms a program - a minute for a large inventory, while the page said Intune answered slowly. The wait now says a large one takes a while.
- Apps > Software: "x in winget" on the middle line of the versions beside it (it sat lower). The layout check now finds a pill off the line of the words beside it, anywhere.
- Apps: the Uninstalls count looks like the Releases one (same size, corners and weight).
- Standard groups (Prepare deployment): "Use other groups..." opens the app's Groups tab - for groups that are in Entra ID already.

## 2.80.60

- Apps > Uninstalls: every uninstall in one place, beside Releases - a program taken off devices (a "Remove ..." app from Devices > Software: its devices where it is gone), a catalog app with an Uninstall group (only those groups' members counted - its Required devices keep it on purpose) and an app being retired. Each with its groups, how far it is (removed, failed, pending, still there) and its next step: Add devices, See why, Finish retire, Send to Intune. The segment counts the ones still running.
- Badges have the corners of the buttons and tags (6 pixels) - less round.
- The Apps list's next steps: every row the same five places - Send, Build, Release, Groups, See why - a step that can be done coloured, one that can't greyed (not clickable, its name on hover). The steps moved from row to row before, and a named main step stood beside the other rows' icons. On a window under 1600 pixels or with the side panel open, only the possible ones show.
- Remove from devices: an Inno Setup uninstaller (Git, Notepad++ ...) runs /VERYSILENT /SUPPRESSMSGBOXES /NORESTART - its own quiet command (/SILENT) or /S showed a window or a message box nobody sees as SYSTEM, and the uninstall waited until Intune gave up ("Remove Git" failed). A "Remove ..." app made before keeps its old script: remove it from the catalog and Intune, then Remove from devices again.
## 2.80.59

- One look for states: every state is a round badge with a dot and its colour as a tint - the Apps list's stages, Home's Problem and Look, a device's Installed / Older / Failed, the checks. They were four different shapes. A version pill (→ 24.09, pilot 1.3.0) keeps no dot.
- Groups are quiet tags in the code font - a name, not a state; a pilot group is a little yellow.
- The Apps list's next step says its name beside its icon on a wide window (1600 pixels and more) - Release, Send to Intune, Next ring, Build - one width for all of them; the other steps stay icons. On a narrower window it is the icon, as before.
- Every part of an app's page is a card: its head with its title and fold, its rows inside - some parts were lines on the page, others boxes.
## 2.80.58

- An app's page, tidied - the same facts, said once:
  - One status card on top: what is going on and its next step, where its release stands (the stages), and the check before sending (fine, or what to look at, and its known vulnerabilities). The banner, the Release block and the Before sending column said much of it twice or three times.
  - Three tiles beside each other: Version (its version, pilot, delivery), Devices (installed, failed, pending), Assignments.
  - An app in pilot shows its pilot release's groups in Assignments - "Pilot 2027.1.8.0" with the ring groups that get it, an app of its own in Intune that replaces this version. The card showed only the catalog app's groups.
  - Intune's details (the App ID with copy and open, when it was last sent, the last check) are one line under the tiles.
  - Settings in five plain rows: Installs (source, version and updates, for the device or the user), Commands (a Winget app's generated PowerShell lines say "made from its Winget ID"; an own command shows as it is), Detection rule, Requirements (with the number of return codes), Dependencies. The whole commands and return codes are in each row's tooltip and in the editor.
- The side panel keeps its layout.
## 2.80.57

- Settings > Apps & defaults: the default hardware minimums (disk, memory, CPUs, CPU speed) are one line, as in the app editor - open when one is set, the line says which.
- Settings > Security: What it found shows once the lookup is on - with it off, the card only said so beside the switch itself.
- Settings > Help & diagnostics: the Activity log starts folded (a large box with one line in it) and opens by itself when something is written to it.
## 2.80.56

- Nothing cut while there is room: with the side panel open, the Apps list's stage ("Update availa...", "Rebuild packa...") and a newer or pilot version ("ilot 1.3.0") show whole - a version and its newer one stack.
- An app's check (Before sending) no longer says "Checked: ." when the answer names nothing.
- Apps: Send all waiting sits in the toolbar beside Send to Intune - it stood alone on a row of its own. The search's hint is Search apps (group:name searches a group's apps, as its tooltip says) - the longer hint no longer fit.
- Releases: where no release runs, Rollout says "everyone" quietly - a green Everyone pill on every row hid the releases that do run. The column On older versions is Older (it broke over three lines).
- A device: Help the user... is in More (six buttons in its head). Error summary stays beside it - its button shows when one is waiting or ready. The group an app comes through stands in small type under its role (three lines to two), and the list's chips have short labels (the sentence on hover); A user... and Software are one row of equal buttons.
- A group: the role counts over its apps show only when there are two or more roles - "Required 17" alone repeated the table's column.
- Settings > Connection: Prerequisites sits under the setup guide, beside Connection - that column stood empty.
## 2.80.55

- The app editor, tidied:
  - App holds Version and updates - its own tab had two fields, and both pages stood two thirds empty. A Store or Microsoft 365 app has none of it, as before.
  - Requirements is its own tab for a Winget app too - with the dependencies and supersedence. Install & detection was the one page that scrolled, Requirements cut off at its foot.
  - A tab with a change not saved yet has a dot - red where a required field is empty. Cancel only said "your changes", somewhere behind up to six tabs.
  - The footer has the main button last, as every dialog: Cancel, Save, Save and send for an app in Intune (Save and send stood between the other two); a new app ends with Save.
  - Ready to send is a pill, not a button - it is a status (it still opens its list).
  - Assignments: a long group name shows whole, broken at its hyphens - it was cut with ... with room below.
  - Notifications on the device: its note under the field, not squeezed beside it.
  - The icon: one button - the icon itself and Change - with Choose image..., From Intune, Find one and Remove in its menu (two buttons before).
  - Details: Owner, Developer, Privacy URL and Notes under More details - open when one is set, its line says which. Description, Publisher and Information URL stay in view.
  - Requirements: the hardware minimums (disk, memory, CPUs, CPU speed) one line - open when one is set.
  - App ID in Intune one quiet line: its label, the ID and Link... beside each other.
  - Assignments: Fill groups... holds the standard groups (add, or take off) and the assignment profiles - a button and a list before.
  - Install & detection: the steps every Winget app has the same (which PowerShell, finding winget) named once under the rows - all of it is in The commands as Intune gets them.
  - A greyed menu item says its reason once (the icon's Remove said it twice).
## 2.80.54

- The code editor's tabs: the app's detection rule beside its package files (Install.ps1, Uninstall.ps1, ...) when it is a script - one click from the install script to the detection and back. It is no file: it goes into the app's settings with Apply, so its tab is set apart - in the page's font, with a dashed border, a little gap. Going on to a file applies what was typed (asked first, Discard drops it) and keeps the editor open. Shown for the app open in the app editor, with its detection a script of its own or edited as text (a generated one shows read-only).
- The open file's tab (and a highlighted button in a joined group - Releases' Release all) shows its blue border on both sides: the next tab, joined 1 px over it, covered its right edge in grey.
## 2.80.53

- The editor's detection script is a plain field again, as the install and uninstall commands are - their colours are in the code editor (Open in the code editor). The colours under the field (2.80.47) broke on a selection: the browser's own selection colour covered them in bars.
- Remove preinstalled vendor apps (HP, Lenovo, Windows, McAfee): an MSI with another version of itself installed (the same upgrade code) has that version removed first - HP Wolf Security refuses to remove its active version while an older one is installed, and failed with 1603 on every run. An MSI that still fails with 1603 is run once more with Windows Installer's log, and the reason it gives is written to the clean-up log (the full log beside it). A program whose uninstaller and folder are both gone - only its entry left in Windows' list (HP Documentation) - no longer counts as installed, and its entry is removed. An InstallShield uninstaller (HP Connection Optimizer) runs in place: it returned at once and went on unseen, and the next MSI found Windows Installer busy (1618). Apps already in Intune get it with Update scripts, then Build and send.
- Remove preinstalled vendor apps - HP: an earlier HP Wolf Security version an HP update left half removed - its settings under Bromium\vSentry still there, no such version installed any more - is cleared first (its settings saved as a .reg file beside the log): HP's own uninstaller found "other versions installed" and refused, on every run. A program whose uninstaller is gone but whose folder is still there (HP Documentation) is removed by hand, as for one the list marks so. Another vendor's security software named alike (Arctic Wolf's agent) is never on HP's list.
- Remove preinstalled vendor apps: an uninstall command that starts with a bare program name (HP Documentation's CMD /C "...\Doc_Uninstall.cmd" /S) is run as that program with its arguments - it was started as one file name, and Windows said it couldn't find the file.
## 2.80.52

- Changes to send for an app's groups asks Intune first (on opening its card, and before Send changes): when Intune has the catalog's groups already - a group taken off or changed in the Intune portal, a note of an earlier send left behind - that is noted as sent, the pill goes, and nothing is sent. Before, it showed the groups of the last send from here as what Intune "still has".
- When Intune has something else than both the catalog and the last send from here, the card says the assignments were changed outside this app, with what a send would add or remove, and offers Read from Intune... beside Send assignments.
- Checks (Assignments) and the nightly run do the same for every app: one whose groups in Intune are the catalog's loses a "Changes to send" left standing. Nothing is sent.
- The card's wording: "changed since it was last sent from here" (it said Intune still has the old ones, which only the last send knew).
- The side panel's group boxes stay inside the panel: a long group name ran past its right edge. The name breaks at its hyphens instead.
- A group marked ⚠ in the assignments card says why beside the mark: no members, or not in Entra ID. The marks are read again right after a group is changed in this app (they waited for the next reload of the list), and a group read with members - in the card or on the Groups page - loses its mark at once: a member added outside this app showed the group as empty for up to 10 minutes.
## 2.80.51

- The assignments card (the Assignments column's groups, on hover): Add members... beside Open in Groups... adds users, devices or groups to the group right there - one search, as on the Groups page. Before it adds, it says what else the group delivers (its other apps, Required or Available, and what it uninstalls or keeps from them), and a word where the member and the app's install don't match (a user for an app that installs for the device, a device for one that installs for the signed-in user). Each member has a × to take it out of the group, asked first. Entra ID only - nothing needs sending to Intune.
- A group whose members come from a rule (dynamic) or from on-premises Active Directory (synced) offers neither, and says why.
## 2.80.50

- One way in for each kind of step - the More menu is about a third shorter, nothing is gone:
  - Remove... is the only removal entry, for one app or several: it lists Uninstall on some devices, Retire, Delete from Intune, Delete from Intune and the catalog, and Remove from the catalog, each with what it does. What needs one app (Retire, Uninstall on some devices) is greyed with the reason when several are selected. The four separate entries are gone; the Delete key still removes from the catalog (asked first).
  - Groups... lists Add groups, Remove groups, Standard groups, Remove standard groups, Replace a group (in these apps or in every app) - five menu entries before, and Replace a group in all apps under Whole catalog.
  - Send to Intune... lists What is missing (was Prepare deployment), Changes to send (reviewed app by app), and, to send again, Everything, Settings only or Assignments only - four menu entries before. What doesn't apply is greyed with the reason.
  - Whole catalog: Export... and Import... ask CSV or library (.zip) - four entries before. Fill in details from winget asks the selected apps or every Winget app (it was an entry here and one in the app menu). Catalog changes and Undo last bulk change are in Activity (the bell), as before; an app's History goes there with Every app's changes....
  - Every app at a glance: the groups and apps grid and the install status of every app are two tabs of one window (Assignments, Install status) - a grid with changes asks before it switches.
  - Certificates: one list of the machine's certificates with Use and Delete on each row - Choose one... and Delete one... were two windows. Only a certificate with a private key that hasn't expired can be used, said on its button.
- The certificate list says why when it can't be read (it would have stayed at Reading...). Install status and Set up this tenant from the command palette say first that they need the connection. Messages that named a removed entry (Import library, Replace a group in all apps) name the new way.
## 2.80.49

- Back and forth buttons (Send all, Update scripts for several apps, Checks' compare) sit side by side before the name or count - in one place whatever its length, so they can be clicked again and again without moving the mouse. Their arrows are drawn in the button's middle (a text arrow sat low, on the font's baseline).

## 2.80.48

- Send settings only (More, and Checks' Send settings) asks first when an app's package changed and isn't in Intune yet (Install.ps1 or another file in its folder): with its package - built and sent together, recommended - or the settings only. The settings alone would put the new detection rule and commands in Intune with the old installer, and installs could fail as "not detected". An unchanged package asks as before.
- After saving an app whose package changed, the message's button says Build and send now (it was Send settings now, and sent the package all the same).
- Send all (Home's "apps with changes not in Intune yet", and the toolbar's Send for several apps) shows what goes, app by app, as Update scripts shows its changes: ‹ › (or the arrow keys) from one app to the next, what the catalog has now against what Intune has, a new package said, and a tick "Send this one"; Send all sends the ticked ones (it was one question listing the names).
- Changes to send shows the catalog on the left and what Intune has on the right (it was the other way round), as Checks' compare does.
- Two questions in a row: the first one's closing no longer answers the second with Cancel.
- Checks: an app sent with its package from Send settings drops its finding once it went through (as the settings-only send does).

## 2.80.47

- Remove preinstalled vendor apps (Lenovo, HP, Office, Windows): a Store app counts as still there only when a user still on the PC has it (installed, or paused in the middle of an update). A package only staged for a profile, or still registered to a profile that is gone (its SID no longer in Windows' list of profiles), can't be removed - the detection never found the PC clean, and Intune tried again and again. The removal still tries every match. Apps already in Intune get it with Update scripts, then Build and send.
- Stuck? in an app's device list is a small button like Retry now..., its words in the warning colour (it was a boxed label).
- Set-up scripts (Windows desktop defaults, desktop wallpaper, language, ImageGlass as default) run once per PC and rollout round: a newer version of the script (Update scripts, a higher settings version) doesn't run them again on a PC they set up before - only new PCs get the new version. Before, Update scripts raised the version whenever the scripts changed, and every PC ran them again. To run one again on every PC (a new wallpaper picture), "Apply again on all PCs..." on its page (Overview, Rollout) raises its round in Install.ps1 and the detection script (the old ones to Backups) and builds and sends it. Update scripts keeps the round. The users already on a PC keep what they changed, unless the script says $OverwriteUsers = $true. Another language, region or keyboard in the language app always applies. Apps already in Intune get it with Update scripts, then Build and send - their PCs don't run them again for that.
- One filter for a newer version: "Newer version available" also holds what Releases' counts call newer (the separate "Newer version to release" is gone; a view saved with it opens with the merged one). "Not on every device yet" is called "Not on the current version everywhere" - it is not the same as Failed installs.
- An app's release steps in one place: the More menu has one entry, Versions and release..., which opens the side panel's Versions (it had six: release, promote, withdraw, sync the ring, roll back, delete old versions). Versions has every step now, also Sync its ring and Delete old versions. Roll back, Delete old versions and Sync its ring are there also for an app whose updates aren't managed (any more), and Release new version... for a custom package whose new installer's version isn't known here.
- Settings: the nightly run is part of Releases (it was a section of its own). A link or a saved place that names it opens Releases at the Nightly run card; texts say Settings > Releases > Nightly run.
- The assignments card's groups look like the group boxes' chips (panel, editor, Add apps).
- Hiding a column (View options) gives its room to the names it cut right away - before, only on the next redraw.
- The editor's detection script is shown in the code editor's colours (comments, strings, variables, commands), and is still typed in as before.


## 2.80.46

- Update scripts for several apps is one dialog: ‹ › (or the arrow keys) go from one app's changes to the next, each with a tick "Update this one"; Update all puts in every ticked app at once, then one Build and send for them. A single app works as before.
- Nothing cut, nothing on two lines where there is room:
  - A field's hint (placeholder) is always shown in full: a field narrower than its hint gets the hint's width, never more than the room it is in. Fixed: the Devices search, the exit-code fields in Settings, the mail sender field on a small window.
  - The assignments card is as wide as its groups need (up to 680 px): each group's name on one line, the note (with "Dashed: its update group") and Edit groups on one line. A group's full name is in its tooltip.
  - Home's tiles keep their words on one line (fewer per row on a small window); its "N more - less urgent" line too. Short column heads in the device tables stay on one line.
- Settings' button rows are one width each, as in dialogs - again when a button shows or goes.
- Settings no longer fails on an answer without its list (Nightly run's runs and steps).

## 2.80.45

Consolidation: fewer controls that say the same thing twice.
- One toolbar in Releases. Releases' steps (Release all, Promote ready, Release tools) are in the Apps toolbar, beside its own buttons. Release all is the main button there; Add apps gives way. Release tools holds what was under Releases' More, plus Check winget for new versions.
- One status line. When Intune was read shows once (Releases' line in Releases mode, the list's elsewhere).
- One Reload. In Releases mode the list's Reload reads Intune's counts too.
- One filter. Releases' number chips are the list's filter: a chip pressed chooses its filter in the Show list (Releases: Newer version to release, Release on hold, Release ready, Not on every device yet, Devices on older versions; In pilot and Managed updates as before), and the filter chosen shows its chip pressed. The separate "N apps ... Show all" line is gone.
- Releases' old table is removed from the code (hidden since 2.80.44): its rows, sorting and empty page. Its tiles, steps and counts stay.
- Checks has no segment of its own. The Show list has "Checks found something", also as a chip above the list. Chosen, it says how many findings there are and offers Open Checks... (every finding, the fixes, the run) and Run checks. Home, Run checks and the Apps tab's count still lead there.
- The side panel's Rollout and Versions are one tab, Versions: where the release stands on top, then its versions in Intune. The app page has the same part. A link or a saved tab that names Rollout opens Versions.
- The trend of devices on the current version is on Home, under Needs attention (it was under Releases' list). Its last point is Home's live value; the nightly points are read at most every 5 minutes, and the chart is drawn again only when they change.
- A Releases filter goes back to All apps when you leave Releases. A Releases filter picked from the Show list in the plain list reads Intune's counts first. F5 in Releases reads the counts too.
- The app page's Versions part starts with where the release stands and reads it again after a change (its Rollout jump button is gone). On the Checks page the Apps segments are still reached by Tab.
- About 45 style rules of the old Releases table are removed.
- Test mode: Graph's call log is written with a short retry when another writer holds it (the server and a run it starts, on Windows). It used to fail the nightly run's test on Windows PowerShell 5.1.

## 2.80.44

- Releases is the Apps list. Apps > Releases shows the same table, the same search, selection and side panel, in its Releases mode:
  - The columns Rollout and On older versions are added. Rollout shows the version in release with its ring and its verdict, "Everyone" once a version is out, a newer version ready to release, "as a package" and "updates itself?". On older versions shows the devices, and a click opens Bring up to date.
  - Source, Assignments, Stage, App ID and Sent are left out (Next step and Rollout cover Stage), so the table fits a 1440 px window.
  - Releases' steps (Release all, Promote ready, Check winget, More), its number chips and the trend are above the list. A chip narrows the list, as it narrowed Releases' own table.
  - A release's steps are each app's Next step and the side panel's Rollout.
  - The list shows the apps in Intune. With none yet, it says how to start.
  Releases' own table is gone; its data refreshes after a release, promote or withdraw.
  - Rollout also keeps what Releases' table showed: the test tenant's gate, the versions a release replaced, the reason a release is on hold or waiting, and its notes (detects no version, download gone, own release rule, released automatically). They fit on one line under the release; more than two become "+N more" with the rest in its tooltip. Failed devices stay in the Installed column.
  - Every row is two lines high. On a window narrower than 2200 px the ring line shows only the current ring; its tooltip lists them all.
  - The head and trend sit above the list and the side panel, so an open panel no longer pushes them aside.
  - An empty list always offers Show all, which clears the tile, the search and the filter. "Only in Intune" doesn't apply there.
  - Rollout shows "…" while the counts load. Sorted by a Releases column, the list goes back to by name outside Releases.
- One component for an app's groups: the side panel's Required, Available, Uninstall and Excluded use the same group boxes as the editor and Add apps - chips with x, "Add...", the same group suggestions - and save at once. Changes save one after the other; a failed save puts the box back. Backspace doesn't take a group off there (one key would remove an assignment).
- The bell offers the last bulk change's Undo for 15 minutes after the change. Its own message offers it at once, and Activity > Catalog changes keeps it without a time limit.
- Home's Needs attention buttons are one width again, so they line up. A test checks it.
- Buttons of one group are measured again when one of them grows after the first measurement (for example when a font loads late), so they stay one width.

## 2.80.43

- Descriptions from winget are read whole. A manifest value without quotes that goes on over several lines (eDrawings' description) was cut after its first line. A test covers it. Apps added before keep their cut description: in the editor (Details), empty the field and press "Fill from winget".
- A tick box that spans the whole width keeps its gap before its words (Settings > Releases: "Put devices with an older version in an update group..."). A test checks every tick box in Settings.
- Groups > By kind > "Pilot and ring groups" lists every pilot and ring group set in Settings > Releases, also when no catalog app has it. A pilot group is given to a release, not to the app, so it wasn't listed at all.

## 2.80.42

- Every dialog is the same way round: Cancel or Close first, the main step (blue) last, and steps that delete, retire or withdraw in red. A test checks this for every dialog. The one dialog that had it the other way (Names on devices) is fixed, and deleting a platform script is red now. A question whose button deletes, retires or withdraws shows that button in red, however the question begins.
- One word for one thing: the texts say Releases, Send, Catalog changes, Help & diagnostics and Storage, as the pages are called now - not Updates page, Push, Recent changes or the older settings names. A test finds the older ones in the page and its scripts.
- docs/tenant-test-checklist.md starts with a quick round for a real tenant: one test app and one test PC, about an hour. It covers what the automated tests can't: send, rollout, Bring up to date, Remove, Software, the NVD key and reports. The docs use today's names throughout.

## 2.80.41

- Add apps has a tab "More sources". It lists the other ways an app comes into the catalog, each opening where it is done:
  - apps Intune has that the catalog doesn't (Checks, "Add to catalog");
  - the programs on your devices (Software, filtered to those not in the catalog);
  - Apps worth adding.
- An app's side panel shows what the last Checks found for it, with "Fix in Checks...". Checks still lists every app's findings.
- The Apps list shows how many devices have an older version of an app (from Releases, once it has been read), and a click opens Bring up to date.
- Groups has a "Favourites" view. It lists every favourite group, also one no app uses yet, and right-click adds or removes favourites there. Settings > Apps & defaults says so.
- The editor's Assignments offers "Remove standard groups..." beside "Standard groups...". It takes them out of the editor's fields, and Save keeps that.
- The buttons of one group in a dialog have one width: the row buttons in Reports, Remove and More sources, and the buttons at a dialog's foot. They are measured when the dialog opens, and are never wider than 240 px.
- Fixed:
  - Releases keeps its release rings when it is read. A change in this version had cut that off; a test now guards it.
  - An open side-panel tab is read again when its app changed, for example after a promote or an undo.
  - "N older" in the Apps list only shows where Bring up to date can update the devices.
  - The Checks count in the panel matches the Checks list.
  - Releases' Save no longer saves a group name typed in Apps & defaults.
  - Back from an app's page says "Releases" or "Software".

## 2.80.40

- Fewer buttons on a device's page: Bring up to date, Help the user, Sync now and Error summary stay in view. Test an app here, Put in a group and Logs in Intune are in a More menu, and Reload is the round icon the other pages have.
- An app's page has one Language button. It offers "Change its language..." and "Add another language..." (two buttons before).
- Remove: an app's menu has one "Remove..." that lists every way to get rid of it, each with what it does:
  - Uninstall on some devices (new from here: choose the devices Intune reports it installed on, and they go into its uninstall group).
  - Retire.
  - Delete from Intune.
  - Delete from Intune and the catalog.
  - Remove from the catalog.
  The single items are still under More actions.
- The clock button on the Apps page is gone. The bell has it all: its dot says a bulk change can be undone, its list offers that Undo, and "All activity..." opens the Catalog changes.
- Settings has one tab "Help & diagnostics" with the version, updates, diagnostics, the log and the project's links. Diagnostics and About were two tabs. Links to Settings > About land there.
- Home keeps to what needs a look. Its Recent activity card is gone, and "All activity..." beside Needs attention opens the Activity window. Without Getting started, Home is one column.

## 2.80.39

- Reports in one place: the "Reports" window lists every report and export with its button.
  - Last month's report and this week's summary.
  - The compliance report (CSV).
  - The install status of every app.
  - The catalog as CSV.
  - The reports folder (desktop).
  It opens from Settings > Reports & alerts ("All reports..."), from Releases > More > Reports... and from Ctrl+K.
- Bringing older versions up to date has one name and both directions:
  - The dialog is "Bring up to date" whether it starts from an app (its devices with an older version) or from a device (its apps with an older version).
  - Releases > More > "Bring a device up to date...".
  - In the app's dialog a device's name opens that device's dialog, and in the device's dialog an app's name opens that app's dialog.
- Every group name the catalog makes is set in one card: Settings > Apps & defaults > Group names, for both standard groups and update groups. Releases > Advanced says where the setting moved.
- Groups can be shown by kind:
  - standard groups of apps
  - update groups
  - pilot and ring groups
  - test groups
  - the groups of "Remove ..." apps
- On an app's page the editor fills the page. Closed, the app's page is there again. Opened from anywhere else, it keeps its usual size.
- Testing an app on a PC was already one flow ("Test on a device..." on the app, "Test an app here..." on the device). Nothing changed there.

## 2.80.38

- One place for what happened: the dialog "Activity" has three tabs.
  - Notifications: what the bell shows, all of it.
  - Catalog changes: the former Recent changes, with Undo.
  - Log: this session's log, with a filter.
  The bell's list has "All activity..." at its foot, and the clock button on the Apps page opens Catalog changes. Ctrl+K finds "Activity". Settings > Diagnostics keeps its live log.
- One Send for the selected apps. When each of them is in Intune and has something waiting, the Apps toolbar's button reads "Send changes" and sends only what changed: settings, assignments, or a new package. It says which before it starts. Otherwise it is "Send to Intune" as before. More > Send to Intune... still sends everything again.
- Fewer places in the menu on the left: Home, Apps, Groups, Devices, Settings.
  - Apps has four views above it: Apps, Releases, Software (moved from Devices) and Checks (moved from the menu). Checks still shows its count.
  - Devices has two views: Devices and Platform scripts (moved from the menu).
  - The Software button on Devices and "Show vulnerable programs" in Settings > Security open the Software view.
- An app's page has the side panel's Rollout part too: Overview, Rollout, Settings, Devices, Versions, Activity and Test.
- Apps and their updates are closer together:
  - The Updates view is now called Releases, beside Apps.
  - The Releases toolbar keeps the main steps (Release all, Promote ready, Check winget). Names on devices, By device, Get new installers, Check downloads and the Compliance report moved into a More menu.
- An app's side panel has the app page's parts as tabs: Overview, Rollout, Devices, Versions and Activity, so one app is looked at in one place. The tab chosen last stays.
- The new Rollout tab says where the app's release stands: the version everyone has, the version in release with its ring and status, its devices, a newer version, and earlier releases. It also shows what went wrong with this package before, and the release steps (release, next ring, promote, withdraw, roll back). An app without managed updates says how it is updated and offers to turn managed updates on.
- The whole app has square corners: buttons, fields, cards, pills, chips and badges. Only status dots stay round.
- When Checks has findings, the Apps entry in the menu shows a dot, so it is seen on every page.
- A side-panel tab that is open keeps what it read while the list refreshes. It is read again when you click the tab or choose another app, or after two minutes.

## 2.80.36

- Settings is regrouped into clearer tabs:
  - Connection now includes Permissions.
  - Updates is renamed Releases.
  - Nightly run keeps the schedule, the runs and its other jobs.
  - Reports & alerts is new: the reports and their switches, Teams and email.
  - Security is new: the vulnerability lookup and the NVD API key.
  - Packaging & folders is renamed Storage and gets a Backup card.
  - The About card for this app's own updates is now called "Updates of this app", so it is no longer confused with Releases.
- In Settings, an option that only counts when another is on is indented and greyed out while that one is off.
- Text fields in Settings are as wide as a path needs, not the whole page.
- Settings > Security has "Test the key". It asks the NVD once with the pasted key (or the saved one) and says whether the NVD takes it. Nothing is saved.
- Settings > Security has "What it found": the critical and high counts and the programs with the worst known vulnerabilities. "Show vulnerable programs" opens Devices > Software filtered to them.
- An app's Devices list has "Retry now..." on a failed device. It copies a script to run on that PC as administrator, and Intune tries the install again within minutes instead of after 24 hours. "Why installs fail" offers the same script.
- A device's page is shorter:
  - Catalog apps that none of the device's groups gives are rows of the Catalog apps table, marked "Not assigned". They no longer have a table of their own.
  - "Other software on it" leaves out the catalog apps shown above; a chip shows them.
  - The assignment's group stands on the same line as its pill.
  - Intune's routine "Superseded applications are detected." is in the tooltip, not on every row.
  - Uninstall... shows on the row the pointer is on.
- A platform script's Run status with no run reported yet shows the sentence alone, without an empty table under it.
- The reset script clears the Intune agent's state for every Win32 app. This is the reset that worked on a stuck PC. A reset of one app could leave the agent waiting, because the agent records when it last looked at an app under a hashed name that does not contain the app's ID. Installed apps are only detected again, not installed again.

## 2.80.35

- Devices > Software shows known vulnerabilities for every program on your devices, not only catalog apps. A new Risk column gives the highest CVSS score of the installed versions. A Vulnerable filter and a sort by risk put the worst programs first.
- The software panel shows the CVEs per installed version, linked to the NVD, and the NVD product the program is looked up by. You can change it (vendor:product), set it to none, or let it be guessed again.
- The nightly vulnerability lookup now also covers the products of the programs on your devices. The nightly report names programs outside the catalog with a critical vulnerability (CVSS 9 or higher).
- Settings > Automation has a field for a free NVD API key. With a key the nightly run looks up about 400 products instead of 40. The key stays on the server; the page only learns whether one is saved.
- A Store or MSIX package's publisher shows its organisation instead of the full certificate subject (CN=..., O=..., L=...). A Store ID shows as "Store publisher". The full text is in the tooltip.
- A version that is not a version (Intune sometimes reports a folder path) shows as "(no version)".
- In a software panel, the version bars now start in one line.
- A device's software list says "Uninstall..." for every program. The panel says "Uninstall from devices..." for every program too.
- Filter chips show their count as a badge.
- A device's software list hides Windows' own packages (frameworks, AI workloads, language packs) by default. A chip shows them, as in Devices > Software.

## 2.80.34

- Devices > Software, an open row: its versions beside a card - newest first, a bar for how many devices have each, those older than winget's marked; with many versions the first five and Show all. The card says who publishes it, on how many devices, whether and how it is in the catalog and what winget has, with what can be done below it (Remove from devices set apart). Devices opens and closes a version's devices in place.
- Uninstall on chosen devices - a catalog app too: Devices > Software has Uninstall from devices... for a catalog app and Remove from devices... for another program, each with the devices that have it to choose from (all ticked; untick the ones that keep it). A device's page has Uninstall here... / Remove here... beside each program. A catalog app's own uninstall command runs: the devices go into its standard uninstall group (your naming pattern, made when missing), which becomes an Uninstall group of the app, and its groups are sent. In Intune a Required assignment wins over Uninstall - a device in the app's own install group is taken out of it, one that gets the app through another group (or All devices) is said before anything changes. Another program gets one "Remove <program>" app (the one there already is used again), its devices in its install group.
- Remove from devices finds a program installed for one user only too (in the profiles of the users signed in), and the device counts as done only once it is gone there as well.
- Outdated counted the wrong devices: those with a NEWER version than winget's (OneDrive and Edge were "outdated" on nearly every device). It counts those with an older one now - and none when devices are ahead of winget's listing (it lags behind apps that update themselves); the card says so.

## 2.80.33

A full logic and bug check of 2.80.27 to 2.80.32 - what it found, fixed:

- Windows language and region: the users' sign-in step read its earlier version after New-Item had emptied its key - a higher settings version gave every user their language settings again (what 2.80.31 meant to stop), and a new language choice never reached the users already on a PC. It reads first now, and makes the key only when it is missing.
- The server and the nightly run (another process) share the known vulnerabilities and the known problems: the server read each file once and kept it - it never saw the night's vulnerabilities until a restart, and wrote its old copy over the known problems the night had added. Both are read again when the file changed, and a change is put onto what is on disk.
- Behind on Windows updates (the device list and the nightly report): measured against the update level most devices on a build have, not the newest one - a pilot PC with next month's or the optional preview update marked every other device as behind.
- Nightly report: a device line is new only when one of its devices is new since the night before - the free space in its text changed each night, and the same PC alerted every night. The device and vulnerability lines are in a plan-only run too, and inside the run's lock.
- Known vulnerabilities: a CPE entry with the version "-" (not applicable) no longer counts as every version - no update could clear it. Look up now no longer fails for good after a month without an NVD call (a number too large for its type).
- Backup: a copy to the second place that fails no longer skips the commit to the catalog's git repository.
- Remove from devices: not offered for Microsoft Store / MSIX packages (it found nothing there and said "Removed"); every entry Windows lists is uninstalled (a program listed twice failed on every device); by the name without its version, so a device that updated meanwhile is still found.
- --close inside an --override value ("/S --close 'x'") is the override's text, not the option - it was taken for the programs to close and broke the command.
- Devices > Software: a program linked by hand is matched by its name without the version (the next version showed unlinked); the 20-link limit is checked before anything changes; an app being retired isn't offered; a removal app is never suggested for the program it removes. Names on devices: two apps that would share one (.NET Desktop Runtime 8 and 9) aren't offered it.
- Before sending: an own package can be given its NVD product (there was no place to set it); a dependency circle is said only for an app in it (by name, not part of one).
- Home: "Show fewer" only when it would hide something (every problem stays). The room given to cut text in long lists is worked out per column - a list of hundreds of apps no longer takes seconds, and text given part of the room keeps it.

## 2.80.32

- Devices > Software finds more programs as the catalog app they are - for this list only (an app's detection in Intune isn't touched): Microsoft Store apps by the package name Windows lists them under (Company Portal is Microsoft.CompanyPortal, Snipping Tool Microsoft.ScreenSketch, Lenovo Vantage E046963F.LenovoCompanion, Quick Assist, HEIF, Microsoft 365 Copilot and other Microsoft apps), apps that install as an MSIX package by that package's name, the names the nightly run found on devices (KeePass Password Safe for KeePass), and Microsoft 365 Apps by their editions and languages ("Microsoft 365 Apps for Business - de-de", "Microsoft 365 - fr-fr").
- A program that matches none: "looks like KeePass?" when every word of a catalog app's name is in it - Link to KeePass takes it with one click; Belongs to... links it to any catalog app (InforClient_PROD77 to Infor COM); Unlink takes it back. Kept in the app's file (inventoryNames); nothing is sent.
- Windows' own packages - frameworks, runtimes, AI workloads, language and handwriting packs, codecs and the apps Windows comes with - are left out of the list until shown (a chip with their count); the Microsoft apps people use on their own (Teams, the new Outlook, Copilot, Company Portal, Quick Assist ...) stay.
- A name on devices is kept without its version: Use these names... (and Enter another name...) took "Microsoft Windows Desktop Runtime 10.0.16 (x64)" as it was - a detection by that name found only 10.0.16 and lost the app after its next update. It is "Microsoft Windows Desktop Runtime" now, which finds every version (the version is checked apart). Taken already: Enter another name... on the app's page (Versions) without the number.
- Apps list, installed: "4 of 5" for four PCs that all had it - Intune's summary counts a signed-in user once more besides the device. The apps not on every device yet are counted per PC now, as their Devices tab does (before, only those with failures).
- Devices > Software sorts by its columns: a click on Name, Publisher, Devices, Versions or In the catalog (again: the other way); most devices first until then.

## 2.80.31

- No text cut with "..." while there is room for it: the Apps and Updates lists give names, second lines ("Custom installer · updates not managed"), versions and note pills the room their table has to spare. The caps that keep a table inside its window stay; on a wider window the text gets the rest - again when the window or a side panel changes size. Rows stay one line.
- Updates: the note "detection ignores version" is "detects no version" now (its tooltip says the rest), and a note wraps inside its pill rather than being cut when the column is narrow.
- Windows set-up apps don't overwrite what users changed: a higher $SettingsVersion in desktop defaults or the desktop wallpaper sets the PC and the default profile (new users) again, and the profiles already on the PC only the first time. Windows language and region gives its users their settings again only for a new choice (another language, region or keyboard), not for a higher settings version. $OverwriteUsers = $true at the top of a script does it for everyone, e.g. a new company wallpaper for all. A script that is only updated (same settings version) runs nothing on PCs that have it, as before.
- A layout test for this kind of case: on every page the layout tests open, at every window size, each text cut with "..." is let out for a moment - if its table still fits its box and the page doesn't scroll sideways, the test fails.

## 2.80.30

- Help the user... on a device's page: helping a user at their PC with Quick Assist (Microsoft's, in Windows) in three steps - Ctrl + Windows key + Q on your PC gives a code; type it in and a message for the user with the code is copied (German when the browser is), to send by Teams or mail; they enter it and allow you to look or take control. With the device's primary user, Windows version and last sync beside it; Remote Help in Intune (Intune Suite) opens the device in Intune instead. Quick Assist can't be embedded or started from a web page - Microsoft allows neither.
- Quick Assist is on the recommended list (Add apps > Recommended, Microsoft) as its Microsoft Store app - Windows 11 brings it; the Store app puts it on every PC and keeps it current. The button says so while it isn't in the catalog.

## 2.80.29

- Security fixes go faster: when the known-vulnerability check is on and winget's newer version fixes a vulnerability of CVSS 9 or more in the version devices have, the nightly run releases it on the fast track (pilot for hours, then everyone) - outside the release window too. With automatic release off it is said as ready, to release by hand. The NVD is asked before the releases now, so the decision uses that night's answers.
- Home: every problem stays shown, however many - only what is less urgent waits behind "N more".
- Before sending opens faster: whether winget can install an app for the whole device comes from the nightly run's check (as on Home), not from the winget manifest read live; before a nightly run has looked, it isn't listed as checked.

## 2.80.28

- Known problems per package: a release held in pilot for failed installs, withdrawn (by hand or by the nightly run), rolled back, or not detected on devices after the install is kept for its package (a year, shared by every app with the same winget package). The Release dialog and the app's page say it before the next release ("Before here: withdrawn 1x (2.3), held in pilot 2x ...").
- Before sending, on an app's page: one check of what tends to go wrong on devices - detection that can follow a new version, an install command without a silent switch (an own package's .exe without /S, /quiet, /verysilent..., msiexec without /qn), forced restarts, a winget package that can't install for the whole device, dependencies in a circle, known problems and known vulnerabilities - as Looks fine, Worth a look or Problem, each with where to fix it.
- Known vulnerabilities (NVD): Settings > Automation can look up the versions in Intune in the National Vulnerability Database once a week (services.nvd.nist.gov, products guessed from the winget ID - Google.Chrome is google:chrome - or set on the app's page). The app's page lists them with their CVSS score and a link; one of CVSS 7 or more is on Home and in the nightly report, and alerted when new. Look up now asks at once.
- Devices > Software: a Not in winget view - programs neither in the catalog nor in winget, the ones only an own package keeps current - with Add as own package... in the row.
- Backup in a second place: Settings > Automation copies the nightly catalog backup to a share or another disk too (the last 30 kept); a copy that fails is a failure in the report.
- The app registration's own certificates and client secrets in Entra ID: the nightly health check warns 30 days before the last one expires (with Application.Read.All, optional - offered by Add required permissions). This computer's certificate was checked before already.
- Home shows the three items that matter most first (problems before the rest); the others are one click away.
- Pilot stop: a release whose pilot or ring has more failed installs than Settings > Updates allows was already held there (and can be withdrawn by itself); such a hold is now also kept as a known problem of the package.

## 2.80.27

- Close programs before installing: a winget app's Extra winget options take --close 'NEGui, vlc' - those programs are stopped before winget installs, updates or uninstalls it (an update over a running program failed, as NetExtender's exit code 15, or left the old version). It stays through new versions and releases like the other options.
- Devices > Software, a program not in the catalog: Remove from devices... adds a script app that runs its own uninstaller silently (an MSI by its product code) and counts as installed once Windows lists it no more - assign it to the devices' group, then send it.
- Devices > Software: what winget has newer for programs not in the catalog (by their name in winget's source) - "x.y in winget" beside the versions, an Outdated view, and Add to the catalog... (managed updates) to keep them current from now on.
- The nightly report lists the devices that need a look: not synced for a week, little free space, not compliant, an older Windows build than most, behind on Windows updates. Only what is new since the night before raises an alert at the attention level (some PC is always short of space); the daily summary lists them all.
- Behind on Windows updates: the device list marks a device whose update level is older than the newest of your devices on the same build (they all get the same monthly update), with a view of its own; a device's page shows its Windows version and free space.

## 2.80.26

Seeing what is on the devices, and which of them need a look:
- A device's page lists all software on it from Intune's inventory - name, version, publisher, filtered as you type, the catalog app it is linked (below "Other catalog apps found on it").
- Devices > Software: everything Intune's inventory lists on your Windows devices, by name - on how many devices, its versions; a version opens the devices it is on. Chips for In the catalog, Not in the catalog and Several versions. Kept an hour (Refresh reads anew); Intune renews a device's inventory about once a week, so it isn't live.
- Stuck devices: on an app's Devices part a device that checked in more than a day after its last state for the app (or after the app's groups were sent, when it never reported - and joined Intune more than a day ago) and still hasn't moved is marked "Stuck?" - its Intune agent keeps a broken state, which a sync or Try again doesn't change. A line above the list says how many, and Copy reset script gives the script that starts the app over on the PC (and, commented, the reset of every app's state there).
- The device list says what needs a look: little free space (under 15 GB or 10 %), an older Windows build than most of your devices have, not compliant - marked beside the name and as views to filter by.

## 2.80.25

- One Try again: "Try again on all devices..." both beside Refresh and under "Why installs fail" - the same upload of its package (every device checks the app again); from an error it also asks the devices that failed with it to check in now. "Try again now" sounded like only the failed ones.
- A dependency added to an app in Intune: the editor says that devices that have the app already don't get it - Intune installs a dependency only along with the app - and how to reach them (assign it to the app's groups too).
- A new installer uploaded for an app in Intune offers Build and send (it offered only Package, and the new installer waited for a send).

## 2.80.24

- Update scripts on an app's own page offers Build and send right after, as Home's "apps with newer scripts" already did - one step instead of three (scripts, package, send), so the package isn't left out.

## 2.80.23

- Windows desktop defaults: File Explorer shows file name extensions (a file called "Invoice.pdf.exe" isn't taken for a PDF). For PCs set up from now on - its settings version stays, so PCs that have it keep what they have (Update scripts, then Send to Intune).

## 2.80.22

- Try again on all devices... beside Refresh in an app's Devices part, for any app with a package in Intune (not only from "Why installs fail"): its package uploaded again, so devices where it failed or got stuck (waiting for a report) try it at their next check-in without Intune's 24-hour wait. It doesn't reach PCs that get the app only as another app's dependency - assign it to their group for that.

## 2.80.21

- Windows language and region: its sign-in step's log in each user's temp folder is written in UTF-8 - Windows' own messages in German (umlauts) came out garbled. Update scripts, then Send to Intune.

## 2.80.20

- While Intune is read, no part of a page stands empty: the device page (its groups, apps and other apps), a group's members, a user's apps, devices and groups and the app page's parts show placeholders or "Reading...", are marked busy for screen readers, and after 5 seconds say how long it has taken so far ("Still reading from Intune - it is answering slowly (12 s)") - a slow Intune no longer looks like a page that hangs.
- Dependencies that go round in a circle (A needs B, B needs A) are refused in the editor and batch edit - only Intune refused them, at the send; Home says so for one saved before.

## 2.80.19

Every change reaches Intune - a sweep of editing, saving and sending:
- An MSIX app's detection (its package family) went to Intune as a name-only one on every send and release - the catalog kept the right one. Now sent as it is.
- An app whose dependency isn't in Intune yet is refused (Send settings, a send without the plan) instead of sent without it and noted as sent - Send to Intune with both sends them in order.
- Name on devices typed in the editor reaches a managed app's detection too (only the quick edit did).
- Changes to send now also shows what a settings send carries beyond the settings list: a managed app's return codes, the name and the file or MSIX package its detection looks for, its winget options and - raised in place, where a send failed - its version; the icon; Microsoft 365 Apps' Remove older versions. Compared from the next send on, so nothing shows up only because of the update.
- Managed updates turned on for an app in Intune: its pinned commands and detection are kept as commands to send (Home) until its settings are sent.
- Install for changed on an app in Intune is refused when sent, with what to do instead - Intune can't change it and refused the whole send, every time after. The editor says so on the field.
- A Microsoft Store app compares only what its update carries - its Win32 fields showed as Changes to send and were then "sent" though Intune never took them.
- An App version emptied by a quick edit (Unpin, none) is emptied in Intune on the next send too.
- Restore and Undo keep what sends noted since (the package sent, delivery, releases) - an Undo after Save and send uploaded the package again; Earlier versions also tell copies apart by managed updates, release settings, name on devices, icon and Microsoft 365 settings.
- A renamed app keeps what its package was built from - a rebuild of the same files no longer uploads it again.

## 2.80.18

- A failed install's Sync button no longer says the install is tried again then: a Sync makes the device check in and report, but Intune tries a failed install again only 24 hours after the failure. Its tooltip and message, and Sync the devices under "Why installs fail", say so now.
- Try again now... under "Why installs fail": the app's package uploaded again under it (a winget app: the shared one - the same version and settings), so Intune counts the app as changed and the devices where it failed try it at their next check-in - they are asked to check in right away. Devices that have it only check it again. Not while a version is in pilot.

## 2.80.17

- Windows language and region for other PCs: Add another language... on its page adds one more, named after its language (Windows language and region - French (Switzerland)), to assign to the group of the PCs that get it - the first one's assignment then excludes that group. A PC in two of their groups doesn't have them take turns for ever: the second time one would overwrite the other, it stops (it fails on that PC, its log says why) and the language set first stays. Home warns while two language apps can reach the same PCs (neither excludes the other's group). Update scripts covers each of them.
- Intune's service health needs ServiceHealth.Read.All, which is optional: not having it is no warning in the log any more (said once as information), and Diagnostics says it isn't granted, as it does for the Sync buttons' permission.
- A request Graph refuses is named in the log (GET /deviceManagement/...): the Graph module's own error said only "Forbidden", not what was refused.
- Windows language and region installed itself again and again: Windows hands its installed languages over as one list, and the script read them as one name ("de-DE en-US fr-FR ...") - so the chosen language never counted as installed, the detection never found it (since 2.80.12 it asks for it) and Intune ran the install again; the removal of the other languages got them all as one name as well. Each language is now read on its own. Home's "apps with newer scripts" offers the update for it in Intune.
- Home's "winget can't install for the whole device" no longer counts MSIX, portable and font packages (ImageGlass 10): winget ignores their manifest's scope and installs them for the device all the same - the warning was wrong for them, and "Send as package" can't take an MSIX anyway. The list from an older nightly run is set aside until the next one.
- Windows desktop defaults: the Widgets button Windows protects in profiles already used is said once and plainly in its log ("left as it is there") - not an "unauthorized operation" error for each profile.
- Where an app really has no installer for the device and can't go as a package either (a .zip with an installer inside, for one), the hint says so and why, and offers its page instead of Send as package.

## 2.80.16

Tidied up inside - nothing looks or works differently:
- One reader for a device's apps in Intune's inventory, shared by the device page and Home's detection hints (kept 30 minutes) - Home no longer reads again what the device page just read.
- One lookup for the name an app is listed under on devices, for an app's page (Versions) and Names on devices (and so Home's hint from the nightly run) - they can't answer differently any more.
- What was read from Intune is forgotten in one place after a step (the apps in Intune, Home, the app pages - each step cleared only its own before), and all of it when the connection is saved for another tenant or app registration.
- The style rules of the cards in the corner together in one place, in the order they had (checked: every part of them looks the same as before).

## 2.80.15

- The action and send cards at the bottom right: their state is one button, the same width in every state - Running · Hide while it runs, ✓ Done (green) and ✕ Failed (red) close the card, no × beside them. The head takes the state's color, and a line under it says how it ended: how long it took and its last word, or why it failed (the log's error line) - no need to open the log for it. A waiting send's button takes it out of the queue (Waiting · Remove).
- Home: an app that devices report "not detected after install" (0x87D1041C) while Intune's inventory lists it on two or more of them - its detection is what is wrong, not the install. Said with what the devices list: under another name (Use this name - then Send settings), an older version (the install didn't update it), or its name and version (Its detection... opens the editor).
- Home: winget apps devices list under another name than the catalog's (the name winget's manifest gives) - found by the nightly run, taken with Use these names... (as Updates > Names on devices). Nothing is changed by itself: the name is part of the detection sent to Intune.
- A log's error line: its time lines up with the others' (its highlight put it 4px to the left). The cards sit above the status bar (they covered the version) and are wider (420px); a failed send's card with its log open is as wide as the action card's.

Sweep:
- The "listed as another name" hint takes only a name holding every word of the app's own, or one winget's manifest gives - never another product starting like it ("Mozilla Maintenance Service" for Firefox, "Microsoft Edge" for Power BI) nor another catalog app's - and the most common one on the devices.
- A name on devices taken (here or in Updates > Names on devices) changes a managed app's detection too - it kept the name it had, so Send settings sent nothing new. Until it is sent, Home says so instead of blaming the rule; the hint reads the name the detection in Intune looks for.
- A card's time counts from its own start (an action that waited counted the one before), its reason comes from its own part of the log, and "Error:" lines count.
- Up to 1000px wide the cards fit the column - they were cut off on the left.
- A missing permission for the devices' inventory is said, not swallowed. A plan-only nightly run reads and writes nothing for names on devices and MSIX packages.

## 2.80.14

- Checks: a second Intune app under a catalog app's name (another App ID - ImageGlass made again as a dependency while the first stayed) is said - "A second app of this name in Intune", with Delete it in Intune (never the catalog's own or one of its releases). It went unnoticed and kept failing on devices.
- MSIX for any winget app: winget's manifest says which install as an MSIX/APPX package - their package family is kept (msixFamily, looked up when an app is added and by the nightly run) and their detection asks Windows for the package and its version, as ImageGlass's does.
- Home: Intune's service health - Microsoft's own word when Intune is busy or broken, its open issues on hover (optional ServiceHealth.Read.All, offered by Add required permissions...).
- Remove McAfee: the deploy plan warns when its packages folder has no McAfee removal tool, or one from 10.5 on (read from mccleanup.exe) - those don't run unattended and McAfee's suite stays; MCPR 10.4 does.
- What's new: once after an update, a note says which version came and links to its section of the changelog.
- Not built: Microsoft 365's "close open Office apps" option - Intune can't change an existing Microsoft 365 app's settings format; it would mean deleting and creating the app again.

Sweep:
- Delete it in Intune is only offered while the catalog's own app is still in Intune (otherwise the other one is the app to link to), never for an MSI app waiting to be retired or a web link. It refuses any catalog app's own app or release, an app renamed since, and one another app still depends on; it clears the app's own relationships first and takes it out of the catalog's supersedence.
- An editor save kept the app's MSIX package family. Before, it was dropped and the detection was written without it until the nightly run.
- The MSIX lookup reads the app's pinned version (it always read the newest).
- The McAfee check picks the same mccleanup.exe as the devices do.
- The MSIX lookup runs only where winget's index can be read (the server version) - elsewhere it wrote an error for every app, and the nightly run under Windows PowerShell failed.

## 2.80.13

Home, full width - and the bell doesn't miss what happened:

- Home: full width; Recent activity beside Needs attention on a wide screen (the bell's latest - released, sent, failed, a device that checked in - each opening what it is about); the tiles open what they count (Apps, Updates); the health line as pills; the note above only when it says something.
- What is watched for the bell (an error summary, devices asked to sync) is kept on disk: a restart or an update takes it up again - an error summary asked for before an update came only when someone opened the device page. One the nightly run asks for (a ring's sync) is handed to the server, which watches it.
- The nightly run's lines (released, held, failed, a ring synced) reach the bell and Activity - it is its own process, and they went only to the log file.
- After a restart the bell and Activity show the last 24 hours from the log files - an update emptied them. What was read or cleared stays so.

Sweep:

- Error summary: "Last errors of the Intune Management Extension" was always empty (a second match replaced the first's groups); after a restart the next save dropped every finished summary and their times were shown off by the time zone (the time read back as a date, compared as text).
- What was watched before a restart is taken up at the start - a Sync in the first two minutes saved alone and overwrote it. A watch handed over by the nightly run is written whole before the server reads it.
- Activity and the bell: the start's own lines no longer twice (the 24 hours read back stop where this start began); the nightly run's lines from just before midnight aren't lost; "all N devices checked in" no longer links a device that doesn't exist; with nothing watched the server no longer looks for handed-over watches five times a second.

Also (2.80.12 wasn't released on its own):

- Windows language and region is detected right after it is set: its detection no longer also wants the PC's current display language - Windows shows the new one only after the restart, so Intune reported "not detected" (0x87D1041C) for a language that was set. Found = this choice applied (the marker, written last) and its display language installed. Send it again (Build package, Send to Intune) for the new detection.
- Error summary on the device's head: its button says waiting, or its time with a dot once it is there; a click shows it in a window (Copy, Read again). It names each app once - its newest failure and when Intune last tried it - says when the Intune Management Extension was last active, and lists Windows Installer's failures of the last 7 days (product and result).
- Error summary, clearer: an app the catalog doesn't know is named as Intune has it ("ImageGlass (in Intune, not in the catalog)", or "no longer in Intune"); the Intune Management Extension's lines are those that say an error (it logs notes as errors too); Office's background service no longer counts as an Office program running.

## 2.80.11

- Clean-up apps: removing a program by hand no longer hangs. A folder that still held a file in use (Lenovo AI Now's OverlayIcon.dll, an icon overlay Explorer keeps loaded) made PowerShell ask "the item has children" - nobody answers, and Intune stopped the run after an hour. Now Explorer extensions in the program's folder are unregistered, files still in use are deleted by Windows at the next restart, the run goes on, and the log says which ("removing its folder (N files)", "N file(s) still in use").

## 2.80.10

- Send to Intune when Intune is busy: an app whose first upload failed is deleted again with up to three more tries (15, 30, 60 seconds) - Intune answered 509 HttpSysQueueTimeout and the half-made app stayed. Sending an app that matches such a leftover by name ("the first content version is not committed" - it can't take a package) deletes the leftover and says to send again, which creates it anew.

## 2.80.9

- A device's catalog apps: an app Intune reports installed that its inventory doesn't list at all (Store apps, scripts like a clean-up or a printer, packages without their own Apps & Features entry) says "Not listed", not "Inventory behind" - it never shows there, it isn't late. "Inventory behind" is kept for an older version the inventory still lists.

## 2.80.8

Home, clearer - and ImageGlass detected, and the default for iPhone photos:

- New in the starter set (Windows set-up): ImageGlass as default for HEIC - .heic and .heif open in ImageGlass for everyone on the PC. ImageGlass registers itself at each sign-in (its own command, from a scheduled task) and Windows' default associations policy makes it the default from the next sign-in. ImageGlass comes along as its dependency. A script app of the starter set can need another now, as winget ones could.
- Failed installs say which device and why right on the line ("ARGONB35 - 0x0000426E Office was open..."), with Sync beside a single device. A PC with failures in two or more apps is one line of its own - its apps and their errors, with Open device, Sync and Error summary.
- The health line's amber items open where to look: empty or missing groups the Groups page with them listed (a new "Used, empty" filter there), Intune throttling what it means.
- ImageGlass (10 and later) is detected as installed: winget sets it up as an MSIX package for every user - no Apps & Features entry, no Program Files folder - and its detection now asks Windows for the package (DuongDieuPhap.ImageGlass_dhvarhd5k2r8t) and its version. It failed with 0x87D1041C although it was installed.
- Delete from Intune and catalog offers to delete the apps' standard groups too (a box to tick, off by default): only those in Entra ID that no other catalog app and no release ring names - asked again once the apps are gone.
- The note above no longer repeats the last nightly run (the health line has it); the Shortcuts card is gone (Ctrl+K says it); on a wide screen Home keeps to 1500px.

## 2.80.7

- Get error summary waits 24 hours (8 before) before it removes its temporary script and group - a laptop asleep over night no longer ends it. Asking for it also asks the device to check in now (Sync), and the device page says how to have it run at once: restart the PC, or Restart-Service IntuneManagementExtension.
- An app's Devices: a Refresh button reads Intune's install status again at once - waiting for a sync, F5 was the only way - and a Last sync column says when each device last checked in with Intune (after Sync now, whether it has yet). The device page has it in its head, refreshed by Reload.
- An app's Devices fact: its label on the first line when the counts wrap (a phone, Windows fonts) - it sat a line low.
- An app's Version: its label sits on the line of the dropdown (it was 10px low, centred on the lines under it too) - and a layout check now keeps every fact's label on the line of its value.

## 2.80.6

- Devices: Collect logs and its Logs collected list are gone - Intune refuses its device diagnostics to an app's own sign-in (also with every permission granted), so they could never work here. Get error summary replaces them; "Full logs in Intune" beside it opens the device in the Intune admin center, where Collect diagnostics gives all of its logs. DeviceManagementManagedDevices.ReadWrite.All is no longer asked for (Check permissions says it can go, unless it stands in for the inventory's Read.All).

## 2.80.5

- Devices: Get error summary - Intune's device diagnostics refuse an app's own sign-in, so a temporary platform script (in a temporary group with only that PC) reads it instead: restart pending, free space, the apps Intune failed to install with their errors (named by the catalog), the last errors of the Intune Management Extension, this catalog's install logs, Office and the Office programs running. Intune brings the script's output back at the PC's next check-in; the bell says when it is there, the device page shows it, and the script and the group are removed. It changes nothing on the PC. Needs DeviceManagementScripts.ReadWrite.All and Group.ReadWrite.All.

## 2.80.4

- Notifications for what was asked of devices: logs asked for with Collect logs - the bell says when they are collected (a click opens the device page to download them), when Intune couldn't collect them, or when they haven't come in 3 hours. Devices asked to sync (Sync now, Sync beside a failed install, Sync the devices of an error, a release ring) - the bell says when they checked in with Intune, or which hadn't within 2 hours. The server looks every 2 minutes, also with no page open; a restart forgets what it was watching.
- Collect logs: when Intune refuses the device diagnostics to this app although the permission is granted (it does them for an admin in the Intune admin center), the device page says so and opens the device in Intune, where Collect diagnostics works - not "the permission is missing".
- A device's apps: Intune's no-detail code "E0" no longer shows under every Installed.

## 2.80.3

- A permission just added and consented in Entra ID works at once: Graph refusing a request for a permission the app's sign-in doesn't hold yet signs in again (at most every 5 minutes per permission) and tries the request once more. Before, it said the permission was missing for up to an hour, until the token was renewed or Check permissions was run.
- Graph refusing a request (403) while the sign-in holds the permission no longer says the permission is missing: the message gives Intune's own answer.

## 2.80.2

- Editor: Save and send for an app not in Intune yet opens Send to Intune at once - its plan (the package built, what it depends on sent first), sent with one more click. It only saved and offered the button before.
- Collect logs asked for the wrong permission: Graph takes DeviceManagementManagedDevices.ReadWrite.All for it, not PrivilegedOperations.All (that stays for the Sync buttons). Check permissions, Diagnostics and Add required permissions... list it on its own, optional.
- Member search: a member added and removed again can be added again from the results - they still said "Added" until the next search.

## 2.80.1

Sweep over 2.79.6-2.80.0.

- Editor: switched back to winget, the Delivery line no longer says "(Intune: winget until it is sent)" for an app Intune has as winget.
- Activity and History on a narrow window: the changes under a line sit under it again (a wide indent came after the narrow rule).
- Collect logs: opening another device while a request was going no longer leaves its list at "Reading...", nor enables the button for the wrong device; an expired collection (older than 28 days) says so instead of offering a Download that fails; its size read from Graph's sizeInKB.
- An app's Devices (a dependency): the PCs marked "with <app>" are those the app comes to (not where it is Not applicable / Not installed); the needing apps' reports are read once in 5 minutes, not on every open; a cut-off report is said.
- Installed column: dependencies get their own share of the per-PC recount (with many failing apps they were never reached), and a dependency with a very large report shows at least the PCs read instead of Intune's 0.
- Microsoft 365 Apps: back from Apps for business to enterprise, Access is as it was before (it stayed unticked); the Add button follows the edition.

## 2.80.0

- Devices: Collect logs on a device's page - Intune collects its diagnostics (Intune's and this app's logs, event logs, registry) when it checks in; Logs collected lists them with when, size and Download (the ZIP straight from Microsoft, kept 28 days). Needs DeviceManagementManagedDevices.PrivilegedOperations.All, as Sync does.
- An app's Devices: a dependency needed by one app (SonicWall NetExtender for its Config) showed "Method invocation failed ... ToArray" instead of its devices - the one app came back as text, not a list (2.79.4).
- Editor: Delivery's Change... (winget / as a package) is saved at once - the open editor now takes the file's new version, so its Save isn't refused as "changed since you opened it". Its Delivery line shows the new delivery at once (it kept the old one until the editor was opened again).

## 2.79.7

- Microsoft 365 Apps: an Edition to choose - Apps for enterprise (E3/E5, as before) or Apps for business (Business Standard/Premium, without Access). Sent as that product; another edition than the one on the PCs made Intune try to change Office on every PC, and that failed whenever Office was open (0x0000426E / 17006). Read from Intune and Checks see it too.

## 2.79.6

- Recommended apps: Remote Desktop Manager (Remote access), with the .NET 10 Desktop Runtime it needs - added with it and made its dependency, so Intune installs it first and it can go as a package. The .NET 10 Desktop Runtime is in Runtimes too.
- Quieter lists: the nightly runs, Activity and an app's History show a small mark and plain words instead of a coloured pill on every row - only a failure in colour, "Nothing to do" muted; the time and the state in two columns, a thin line between the rows and one fold mark on every such list.

## 2.79.5

- Server: loading the Graph module waits at most 60 s for another request's load (it waited for ever - one load that never ended left every page that reads Intune loading, with nothing in the log); a slow load or sign-in to Graph is said in the log.

## 2.79.4

- Apps list, Installed: an app that comes only as another app's dependency (no group of its own) shows how many PCs have it - read from its device report, where Intune lists the PCs it went to with the app that needs it (its summary counts by assignments, so it showed nothing). The same for one that has groups of its own as well: the PCs of both ways, each once. The tooltip says which app it came with; a click lists the PCs.
- An app's Devices: for a dependency, each PC that has the app needing it is marked "with <app>" - the way it most likely came there (Intune reports no reason per device). With groups of its own as well, the list splits: With <app> / By its groups.

## 2.79.3

- Script editor: changed, then another file's tab (Install.ps1 -> Uninstall.ps1) or Close - Save is offered beside Discard and Cancel (only Discard was); the commands and the detection script offer Apply.
- Script editor: the hint in its foot sits on the buttons' middle line. A layout test checks every text and button in that row.
- Editor: Edit Install.ps1 and Edit Uninstall.ps1 are one width.
- Read from Intune and Checks: a filter on [All devices] / [All users] is read (it counted as no filter - Read from Intune took that, and the next Send assignments dropped it); an app assigned to nobody isn't compared for exclusions or a filter (Intune can't hold them then); taking Intune's exclusions or filter notes the groups as sent.
- Add to catalog from Intune: an app's exclusions and assignment filter come along (the first Send assignments stripped them).
- Rename: refused, with why, when the packages folder can't follow the new name (another app's package is in it, or a folder of that name is there) - it stayed behind and the app lost its package and its scripts' version; on Windows a rename by capitals only says nothing (it said "there already").
- Releases: an app without any App version (it installed winget's newest) can be released again - 2.79.0 refused its first release. The nightly run says when the clean-up of old releases waited for a release or send of the app.
- Member search (Groups, standard groups, test groups): a user found comes with their devices - the PCs Intune has them as primary user of - set in under them, each to add on its own (the Entra ID device object a group takes).
- Editor, Dependencies: a dependency not in Intune yet, ticked for an app that is - "Save and send it first..." saves the app and opens Send to Intune: the dependency first (its package built if needed), then the app's settings with the link to it.

## 2.79.2

- Send as package: Windows' own app frameworks (Microsoft.VCLibs.14 and its desktop form) a manifest names as package dependencies don't keep an app with winget - they are on every Windows 10/11 PC (HP Support Assistant from the recommended apps couldn't go as a package).
- Nightly run: a passing error from Intune (Internal Server Error, Service Unavailable, Bad Gateway) on an older-version group is waited out and tried once more, then left for the next run - not reported as a failure of the run (VLC's group).

## 2.79.1

The points left open by the sweep in 2.79.0.

- Read from Intune and Checks: the exclusions and the assignment filter are read and compared too - they can be taken from Intune or kept. A Pull noted the groups as sent without them, and the next Send assignments replaced what the portal had.
- Promote: settings sent while a version was in pilot went to the old release only - they stay under Changes to send after the promotion (they were noted as sent on the new one), and the promotion says so.
- Home: an app's failed installs are counted per PC, as its page counts them (Intune's summary counts a PC for its device and for its user).
- Rename: the packages folder stays when another app's package is in it (it would lose it), or when a folder of the new name is there already (said, not silently); the app's own stored package path follows a moved folder.

## 2.79.0

Sweep over everything: releases, sends, the server, the pages, the catalog.

- Server: a folder (Settings > Folders) can't be pointed at /app/data itself or its home, tmp or hidden folders - the home holds .NET's certificate store (the connection's key without a password), and a packages folder pointed there could be exported from the page.
- Send to Intune: an app with one return code is sent (it went as an object, not a list, and Intune refused every send).
- Send to Intune: a large package gets longer to be committed by Intune (up to 30 minutes, by its size) - a new app whose upload had gone through was deleted after 2 minutes.
- Send to Intune: dependencies or supersedence that couldn't be set leave the app under Changes to send (it was noted as sent).
- Delete from Intune: only a real "not found" counts as already deleted - a 404 inside an ID in the message made a refused delete look done (and the App ID was forgotten).
- Groups: a group whose creation answered with an error but was made all the same isn't made a second time.
- Versions: a pre-release written onto the number (126.0b5, 3.13.0rc1, 1.0beta) is older than its release, on devices and here - a beta counted as the final version installed. A file version written with commas ("4, 75, 0, 0") is read as 4.75.0.0. Detection scripts sent by 2.74-2.78 are recognised and kept at their version.
- Editor: a group typed but not yet turned into a chip is saved (it was lost); Escape on a "?" help closes the help, not the editor.
- Send assignments: Apply can be clicked again after a failure. Send to Intune: a double click while the delivery is switched sends once.
- Browser Back closes the window on top (History over the editor closed the editor; the corner card took it from an app's page).
- Apps list: the Winget apps / Custom package views match the Source column (Store apps, Microsoft 365 and Microsoft's apps were counted in).
- Scripts: a platform script with an exclusion or All devices / All users isn't sent back from the page - its assignments were replaced by plain groups (an excluded group got it).
- Home: the last nightly run is found while a fast-track pilot reports every 2 hours (its problems, drift and "hasn't run lately" disappeared).
- Throttling by Intune is recognised everywhere: the last install counts are shown instead of "couldn't be read", and the nightly older-version groups wait and retry instead of failing.
- Device page: an app's state is folded as on the app's page (the device's row and its user's), and Up to date is judged by the same version as Updates.
- Groups: a rename by case only keeps the group's kept ID.
- Releases: rollback puts back the old version's MSI product code when its detection is by name and version (the newer one's stayed in the uninstall command); a release needs a valid current App version (else the rollback target was lost); cleanup drops from the catalog only the releases actually deleted (two of one version took both); retire and the cleanup of old releases wait for a release, promotion or send of the app.
- Editor: renamed and given a new version in one save, an own package's scripts get the new version (they kept the old one).
- Checks: only the apps in a dependency circle are called circular; an app name with [ ] is text, not a wildcard (one unclosed bracket stopped the Intune link check).

## 2.78.0

Sweep: the states in Intune and the catalog, and what has to be packaged.

- Send all waiting: an app whose delivery changed (winget / as a package) is sent in full - a settings-only send never switches it, so the stage stayed "Changes to send" for good. The list's Changes to send view counts these apps too.
- Managed updates turned off on an app sent as a package: the next send notes Intune's delivery as winget again (its winget command goes) - Checks compared the package script's command with it for good.
- Read from Intune: groups are noted as sent only when the app's notifications are as last sent too (Pull doesn't read them - a change there disappeared from Changes to send).
- Checks and Read from Intune: letter case counts in commands and texts (/S is not /s) and in detection scripts - Changes to send saw it, Checks didn't, and Read from Intune took Intune's value back without asking. true/false still match in any case.
- Read from Intune: the dependencies are compared and asked about (they were replaced by Intune's without a word), and can be kept.
- Checks: a managed app's detection script sent by an earlier version of this tool for the same version (kept in Intune after a promotion or rollback rewrote the catalog's) is no difference.
- Send to Intune: an own package with managed updates that is built as part of the send warns that the send doesn't upload it (Replace package, or Release new version).
- Releases: what the uploaded package was built from is noted - a later rebuild of the same files no longer counts as a new package to send.
- Home: the "winget can't install for the whole device" item shows on Windows PowerShell 5.1 with more than one app (the report was read as one entry).
- A test reads every code file for functions PowerShell doesn't see (a stray quote can turn the rest of a file into one string that still parses).
- Checks: the Options drop-down opens inside the window (it ran off the right edge). A layout test now opens every drop-down on every page and checks it stays inside the window.

## 2.77.3

- Editor: Delivery (winget on the device, or as a package) shows on Install & detection under the commands - it was on the Details tab.

## 2.77.2

- Delete from Intune: an app that depends on another one itself (IrfanView PlugIns on IrfanView) is deleted - Intune deletes no app with a dependency of its own ("the parent of another app"), so that dependency is removed first (its other relationships kept) and the delete tried again. An app another one depends on still stops with that app's name.

## 2.77.1

- Read from Intune: an app sent as a package no longer asks about its install command - Intune runs its package's script, and the catalog keeps the winget command (what the package installs, and what a switch back to winget sends). Taking Intune's value had put the package script's command into the catalog.
- Checks: the same for an app sent as a package without managed updates (2.76.2 covered only those with them).
- Read from Intune: its log is folded under the choices (Log) - opened by itself when reading failed.

## 2.77.0

- Devices: Sync now on a device's page - asks that device to check in with Intune at once (it installs what it is due and reports its apps again); asked once while the page is open, Reload shows its state after a few minutes.
- Diagnostics lists the API permissions too: what is missing, and - as a warning - that the Sync buttons need DeviceManagementManagedDevices.PrivilegedOperations.All when it isn't granted (optional, so only a refused Sync said so before). Check permissions says it in its summary as well.

## 2.76.2

- Checks: an app sent as a package is compared with the install command Intune really has (its package's script) - not reported as differing from the winget command.
- Checks and saves: detection scripts written by 2.73.x (that version's compare and name pattern) are recognised as this tool's and kept at their version - they were reported as differing from the catalog's.

## 2.76.1

- IrfanView PlugIns is detected by a file it installs (Avif.dll, at the version or newer): it puts no entry in Apps & Features of its own, so it was never seen as installed (0x87D1041C) - as a package or with winget. Its description no longer promises iPhone photos: IrfanView opens HEIC only with Windows' HEIF and HEVC codecs - for them, ImageGlass.
- Send as package... switches only when the app is sent: Send to Intune opens with the switch waiting, and Cancel leaves everything as it was (the catalog was switched first - Intune kept winget and the hint was gone). An app whose delivery differs from what Intune has shows Changes to send with Send to Intune.

## 2.76.0

- Editor > Install & detection: a Winget app with managed updates shows its Delivery under its commands - winget on the device or as a package - with Change... and, when winget can't install it for the whole device, the same note and Send as package... as its side panel. Before, the choice was only in the side panel and the app's page.

## 2.75.1

- Delivery as a package: a winget package that needs another one first (IrfanView PlugIns needs IrfanView) goes as a package when that one is its dependency in the catalog - Intune installs it first, as winget would. Otherwise the message says how: add it as a dependency.
- Delivery as a package: a manifest that names dependencies but no Windows features was read as needing Windows features (an empty list counted as one) - every such app stayed with winget.

## 2.75.0

- Winget apps winget can't install for the whole device - their manifest gives the installer no scope (or one for a single user), so winget on the device finds none for --scope machine ("no applicable installer", 0x8A150010; IrfanView PlugIns):
  - Added with managed updates: delivered as a package from the start - the installer goes into its Intune package - and the add says so.
  - Already in the catalog: a suggestion, not a change - its side panel says it under Delivery with Send as package..., Home lists them (checked by the nightly run) with the same button, and the release dialog says it for the next version.
  - Apps installed for the user aren't affected and aren't flagged.

## 2.74.0

Sweep of 2.73.

- Detection scripts written before 2.73.0 are kept while their version is the same - rewritten only by a release (with the name pattern they had). 2.73.0 rewrote them on every save, so every managed winget app differed from Intune after the upgrade, every night.
- Name patterns take any words in parentheses again - the narrower ones of 2.73.0 missed "(German)", "(Preview)", "(en-US)", "(x86_64)"; scripts written by 2.73.x are still read.
- Version compare: a build ("+5", "(31040)") decides when the rest is the same; a letter after a number is later ("1.1.1w" after "1.1.1", "1.10a" after "1.9"); a word part is still a pre-release ("2.0.rc1" before "2.0.5").
- Release rings: a later ring is judged by its own installs, but a hold on the totals stands - earlier failures that recovered no longer hide this ring's; a ring that added no device (groups overlapping the earlier ones) is judged on the totals, not held. Its reason says "This ring so far".
- The failure trend compares only counts of the same kind (per PC, or Intune's summary) - a night that fell back to the summary isn't a doubling.
- Rollback warning names the product codes the right way round; the release dialog's checks run only with a newer installer in the folder.
- Remove preinstalled vendor apps - Lenovo: Lenovo's app promotion and messaging plug-ins are blocked as meant - the script removed all three of its policies instead (a hashtable's .Remove read as its own Remove method, true for every one). Its settings version is 2: PCs that got version 1 have the blocks set at the app's next run.
- Install errors: winget's "no applicable installer" (0x8A150010, as Intune reports it 0x80070010) explained - most often a manifest without a scope (IrfanView PlugIns), with the way out: Delivery: Package.
- Every action shows its progress in the card in the corner, as sending, building and releases already did - saving a group and changing its members (the Groups page), sending a platform script to Intune, the CSV import, a release from its dialog, Bring up to date, sending assignments and reading from Intune. Their log no longer opens in the page or dialog they were started from. What is a result stays where it is: Checks, Diagnostics, Activity, Send assignments' preview and Read from Intune. The steps of one action (a CSV import's apps, a release's build and start, Bring up to date's groups and push) go on in one card, failures kept; an action refused because another runs doesn't touch that one's card; a question asked before it starts doesn't leave a Failed card.
- The corner card grows while its log is open - wider (600 px) and its log taller - and is as small as before when it is folded; a failure opens it as before. The send cards beside it move over.

## 2.73.1

- Save and send sends the settings also when what Intune has isn't known here (an app never sent from here, or sent before that was kept) - it only saved, and said nothing.
- A name with a dated build is read without it - "Arctic Wolf Agent 2026-04_96" is "Arctic Wolf Agent" - so a detection by name and version finds the next build too (Detect by name and version, the installer's name).

## 2.73.0

Reliability.

- Release rings are judged by what each ring added: the install counts are kept when a release enters a ring, and a later ring is judged by the installs and failures since - the earlier rings' installs no longer make up its minimum, nor water its failures down. A release that no device tried never goes on (a minimum of 0 let it go to everyone), and one failure of one device no longer holds a release within minutes - from three tries, or once its time is up.
- Rollback and withdraw of an own MSI package detected by its product code, when the two versions have different codes: the dialog says that the devices with the newer version won't be detected afterwards (Intune would install the older MSI over it and fail), with the way out - detect by name and version first. The nightly run logs it.
- Version compare: a number is newer than a word ("2.0.5" than "2.0.rc1", "1.0.0.1" than "1.0.0-beta"), and "+build" and a trailing "(x64)" aren't part of the version - on the server and in the detection scripts on devices.
- Detection scripts this tool wrote are written anew in today's form at the next release - the older version compare (and the one before 2.38.34, with its [version] cast) moves on with the app; a script's own name pattern is kept as it is. Managed winget apps get theirs at their next version too.
- New name patterns take only what tells builds apart in parentheses - the architecture, an edition, a version - so "Contoso Agent (Remove only)" isn't Contoso Agent.
- The release dialog checks an own package before it goes out: whether the name its detection looks for is the installer's own, whether the MSI's product code changed (and what that means for a rollback), and whether the uninstall command removes the new MSI.
- Tests for the clean-up apps' matching: Remove McAfee keeps the business products and sees them as such, HP Connection Optimizer goes with its response file.
- The sync after a release reads the ring's devices with the read permissions and syncs with the sync permission - a read refused is no longer said to be the sync permission missing.
- Groups that reach nobody: two or more groups of one name are marked in the assignments card - rename one.
- The nightly run says when an app's failed installs rose by 5 or more since the last night, at least doubling - so Teams or mail hear it, not only Home.

## 2.72.0

Full bug sweep.

- Remove McAfee: the guard for McAfee's business products works - with McAfee Agent or Endpoint Security on a PC, McAfee's removal tool and the removal of McAfee's scheduled tasks are skipped (it looked in the list that had already left them out); more business products are kept (Client Proxy, SiteAdvisor Enterprise, MOVE, Security for Microsoft Exchange/SharePoint, ePolicy).
- Clean-up apps: an uninstaller that found another installation running (1618) isn't followed by the removal by hand - the retry does it properly; Remove preinstalled Office says 1618 too when Office or another installation was busy. HP Connection Optimizer's InstallShield result code is read from its log - setup.exe exits 0 whatever happened.
- Download apps (Chrome, TeamViewer): a restart the installer asks for is passed on to Intune (3010) instead of hidden.
- The nightly run: one app's error no longer stops the whole run (a download address that wasn't valid stopped every app after it, the clean-up, the backup and the weekly summary, every night); the run lock removes only a stale lock it read, so two runs can't both start.
- Releases of an own MSI package detected by name and version: the uninstall command's msiexec /x {code} follows each new installer's code, and the release keeps the code; Detect by name and version takes the name without its version ("M-Files 23.11.13135.3" never matched the next version).
- A user: a name that finds nobody says so (it showed a nameless user with every app for [All users]).
- Groups that reach nobody: two groups of one name aren't judged; after a group is made or its members change, the marks and the members read again.
- Home's health line: the certificate said by its state - expired, expiring, missing - not "valid until" a past date; Intune throttling counted from the nightly and fast-track runs too; what each item means is read out, not only shown on hover.
- Update scripts > Build and send builds every package before sending (an app without a package built here got only its settings - new detection, old scripts).
- Device page: Bring up to date leaves out the apps whose inventory is behind; an app's Devices tab keeps "Asked" after a sync while the list is redrawn, and each Sync button names its device.
- Assignments card: a device link closes it; it is placed again when a group's members open in it.
- Release timeline: a release in a ring removed since says where it is (it read "is with undefined").
- Detect by name and version: for the app it was asked for, even if another opens meanwhile.
- Install errors: hex without 0x, longer hex and a raw Windows Installer code (1603) are read right; catalog files escape every control character.
- Smaller: the webhook's response disposed, a dictionary detection rule copied before it is changed, dead CSS removed, Language and Wallpaper log lines say what really happens.

## 2.71.0

- Apps: the side panel's stage box has no tinted background any more - a plain outline, the stage's colour in its dot and heading; with nothing to do there is no box. Its step has no "Next step:" label, its buttons are the same width (side by side when they fit), and the release timeline stands under the box, not in it - and isn't shown when it has only one stage ("Everyone": no pilot groups, no rings). In the side panel it has a heading (Release) and says in a sentence which version is where and what comes next.
- Logs: a line with a time first (Activity, a step's script output) is shaped like the others - "12:00:01 === Packaging ===" is a heading and "12:00:01 ----" a rule that isn't drawn; before, they showed as written. Copy still gives the log as written.
- The corner card's last line shows what is happening without rules or the rule around a heading ("Packaging", not "=== Packaging ===").
- Logs: "Error: ..." and "Failed to ..." lines are failures (red, and the log opens) - the scripts say it in words, with a colour the page never got; [SKIPPED] and [-] are marks like [OK] and [WARN].

## 2.70.0

- The permission to sync devices (DeviceManagementManagedDevices.PrivilegedOperations.All) is offered by Add required permissions... and the Entra setup script - the Sync buttons' error sent there, and it wasn't listed. Not a setup requirement: setup is complete without it.
- Diagnostics > Check permissions says what it is for - the Sync buttons beside a failed install and for an error's failed devices, and the sync after a release - instead of "not needed yet", or "remove it" when syncing after a release is off.

## 2.69.0

- Apps: the side panel's stage box is gone when all is fine and there is nothing to do (In Intune); where something is to do, the stage is the box's heading - a coloured dot and the stage on one line, centred - with what it means below in the text colour.

## 2.68.0

- Install errors: winget's install errors (0x8A150101 to 0x8A150114 - the app is running, another installation in progress, files in use, a restart needed, ...) are explained - also as Intune reports them, keeping only their last 16 bits (0x80070102 is winget's "another installation is in progress", not a timeout).
- Editor > Detection: under an MSI product code rule, a note that an app which updates itself gets a new product code with each version - a PC with the newer one isn't detected, and Intune installs again and fails ("a newer version is installed", 1603). Firm when this catalog has seen the app's product code change. Detect by name and version instead makes a detection script by the name Windows lists, this version or newer, whatever the code.
- Devices: when Intune reports an app installed while its inventory still lists the older version (or none), the Inventory column says "Inventory behind" - the inventory is renewed later, often within a day - and the count above the table follows.

## 2.67.0

- Apps: an app whose groups all reach nobody (not in Entra ID, or without members) is marked on its group count (⚠), and the assignments card marks each such group. Read after the list with $batch, kept 10 minutes.
- Home: a health line - the last nightly run, the certificate's expiry, how often Intune throttled in the last 24 hours, the pilot releases (out, held, ready to go on) and the groups that reach nobody.
- Devices: A user... - what one user gets: the catalog apps their groups (or [All users]) give them, by role and through which group, excluded ones said; their devices (each opens here) and their groups.
- An app's Devices tab: Sync beside a failed install - the device checks in now and Intune tries the install again.
- Update scripts from Home: after the newer scripts are in, Build and send sends them with their packages in one go.
- Remove preinstalled vendor apps - HP: HP Connection Optimizer is uninstalled with an InstallShield response file - its uninstaller wasn't quiet without one.
- Windows desktop wallpaper: on Windows Pro or Home the log says the lock screen keeps Windows' own picture.
- The Teams webhook is posted through the handler that connects only to the address it checked (DNS rebinding), as the downloads; behind a proxy the log says once that addresses are checked only before a request.

## 2.66.0

- Apps: the groups in the assignments card are buttons - a click shows the group's members right there (how many devices and users, the first 50, devices linked to the Devices page), or that Entra ID has no such group or it is empty; Open in Groups... opens the whole group. Members are read when clicked, not on hover, and kept for 3 minutes. [All users] and [All devices] stay plain.

## 2.65.5

Sweep.

- The recommended Google Chrome (downloaded from Google) can be added to a catalog that has the winget Google Chrome: script starter apps are matched by the starter app they were added as, not by name - and added as "Google Chrome (download)" when the name is taken.
- Remove McAfee leaves McAfee's business products alone (McAfee Agent, Endpoint Security, VirusScan Enterprise, DLP, Drive Encryption, ...): never removed, and with one of them on the PC McAfee's removal tool isn't run.
- Windows language and region says what it does: users already on the PC get the language, formats and region once at their next sign-in, and other language packs are removed.
- Winget-package installs no longer wait for apps the installer starts afterwards (Start-Process -Wait waited until Intune stopped the install); the installer gets 55 minutes, then 1460.
- Download apps (TeamViewer, QuickSupport, Chrome): an older copy still there after a failed install reports the installer's own exit code, not success.
- Clean-up apps: an uninstaller that found another installation running (1618) makes Intune try again instead of failing; an uninstaller that couldn't start logs its exit code properly.
- The nightly installer download replaces the installer Package and the release use (its setup file, PSADT's Files folder) - not the newest .msi or .exe in the folder.
- Managed updates: the run lock is taken in one step, and a run removes only its own lock.
- The release's completion routes (promoted, rolled back, advanced, withdrawn) only run through the release flow.
- Public-address checks also refuse IPv6 addresses carrying a private IPv4 one (6to4, NAT64, IPv4-compatible) and 192.0.0.0/24, 198.18.0.0/15.
- Stopping a run after the current step ends with "Stopped", not "Failed".
- Add apps... and Use Google's Chrome... don't replace the list of a minimized Add dialog.
- The Send dialog's button can't stay disabled after a build; Send changes doesn't send an app's groups twice when its package goes along.
- Accessibility: the finished card's button is named Done; every dialog is named by its heading; two search fields have labels.
- Dead code from the removed deploy queue removed; the send plan shows "Ready" instead of a "Waiting" that never changed.
- Remove preinstalled vendor apps - Lenovo names Adobe Express too.

## 2.65.4

- Recommended apps' descriptions say what they do: Remove Windows extras names every app it removes (People, Microsoft Family, Power Automate, Cortana, Bing Search, Netflix, Prime Video, ... were missing); Windows desktop defaults also names the Chat and Copilot buttons, the suggestions, welcome pages and apps Windows installs on its own, and Edge not putting its desktop shortcut back; Remove preinstalled vendor apps - HP names the rest of Wolf Security and HP's add-ons it removes; Remove preinstalled Office also names the free OneNote; Windows desktop wallpaper says the lock screen is set on Enterprise and Education only.

## 2.65.3

### Improved
- **"Not detected" on an app's own package has its fix.** In "Why installs fail", 0x87D1041C on a custom package or script app now offers "Build and replace package". Intune's package is often older than the detection rule, when the detection went without the package (as with Windows desktop defaults). The button builds the package from its folder and puts it under the app in Intune, and the devices install it again.
- **winget's "installer hash mismatch" explained, with what to do.** For 0x8A150011 (0x80070011 as Intune reports it), the explanation now says it passes by itself once winget's manifest catches up, usually within hours to a day, and "Sync the devices" retries then. If it keeps happening, deploy the app from its vendor instead. For winget's Chrome, "Use Google's Chrome..." opens the recommended apps.

### Security
- **Downloads checked for a public address connect only to the address checked** (PowerShell 7, the server version). Before, the name was checked, then resolved again for the connection, so a name answering with an internal address the second time (DNS rebinding) got past the check. Windows PowerShell 5.1, or a proxy in between, keeps the check as before.

### Removed
- **The Send to Intune dialog's own queue**, unused since the send runs as the card at the bottom right (2.64.0): its Stop and Retry buttons and its progress bar.

### Fixed (sweep)
- **Lenovo's offer blocks are applied once per settings version, not checked each time.** Vantage turns its message tasks back on when its add-ins update, and an admin's own policy may block a plug-in on purpose. Checked each time, the detection failed again and Intune reinstalled the clean-up over and over. A marker now records that the settings were applied, and a setting that can't be set is logged instead of failing the install.
- **The Lenovo clean-up's description lists everything it removes:**
  - Qira, Smart Communication and Adobe Photoshop Express / Adobe Express.
  - The ImController blocks and the tasks it turns off.
- **"Build and replace package" isn't offered for Microsoft's own app types**, which have no package of their own.
- **The finished card's "Done" is still read out by screen readers**, and its button is named for what it shows.
- **The Home note about moving McAfee goes once the Lenovo clean-up's scripts are updated.**
- **Google Chrome reports its own version.** Of its two entries in Windows' list, it reads Chrome's own, not the MSI's encoded one. It uninstalls as the MSI it was installed as.
- **The address-checked downloads don't try to compile their helper again** after it failed once.

## 2.65.2

### Improved
- **Windows desktop defaults no longer mentions the wallpaper in Add apps.** Windows desktop wallpaper is its own app since 2.60.0 and is listed right beside it. Its notes still say so.
- **Option buttons have their dot in the centre.** The dot is now drawn by the circle itself; before, it sat off centre at most zoom levels. In the many places where an option sits in a label (the upload's "Where its files go", among others), a checked one also gets its accent-coloured ring and dot again, where another style had kept it grey.

## 2.65.1

### Improved
- **The Lenovo clean-up removes Lenovo Qira**, Lenovo's AI assistant ("Lenovo Qira 1.4"). Its uninstaller is given 5 minutes; if it hangs, Qira is removed by hand, as Lenovo AI Now is. Smart Meeting's Store app (Lenovo Smart Communication), which stayed after its components were removed, goes too. So does Adobe Express (and Photoshop Express), which Lenovo PCs come with as a Store app.
- **No new software offered by Lenovo.** The Lenovo clean-up blocks Lenovo's app promotion and messaging plug-ins (Lenovo's own policy switch for its ImController) and turns off the scheduled tasks that show Lenovo Now and Vantage's messages. Lenovo's "fix your PC" notification after setup is turned off too. Lenovo Vantage stays, with the plug-ins for drivers, battery and keys. Driver and BIOS updates must work, so System Update's plug-in is never left blocked: a block set elsewhere (a debloat script, an old template) is taken off. A PC cleaned before gets these settings once, because the detection checks them too.

## 2.65.0

### New
- **Remove McAfee, a clean-up app of its own.** It removes McAfee's suite (with McAfee's removal tool MCPR), its Store app and WebAdvisor from any PC, whatever its vendor: Lenovo, HP, Dell, Acer. It is the same removal as before, including turning off McAfee's self-protection, removing its scheduled tasks and stopping once McAfee is gone. MCPR's files go only into this app's folder.
- **The Lenovo clean-up no longer takes McAfee's suite**, once its scripts are updated. It removes Lenovo's apps and WebAdvisor, and its package shrinks from about 14 MB to a few KB once the MCPR files leave its folder. HP's clean-up keeps WebAdvisor, as before.
- **Home says how to move:**
  1. Add Remove McAfee and put MCPR in its folder.
  2. Assign it like the Lenovo clean-up and send it.
  3. Then use Update scripts for the Lenovo clean-up.
- **Google Chrome, fetched from Google, is the recommended Chrome.** Google's enterprise MSI is downloaded from dl.google.com when Chrome installs and used only when signed by Google LLC. Through winget, every install failed with "installer hash mismatch" (0x8A150011) for a day or so after each new Chrome, until winget's manifest caught up. Chrome updates itself afterwards; set its policies in Intune. Winget's Chrome stays in the list, not recommended.

### Improved
- **The app menu always shows all three ways to take an app away:** Retire, Delete from Intune, and Delete from Intune and catalog. When one doesn't apply to the selection, it is greyed with its reason instead of tucked away under "More actions".
- **A finished card's "Done" closes it.** Where "Done" and × stood side by side, "Done" is now the one button. A failed card keeps "Failed" and ×, with Try again.

## 2.64.4

### Improved
- **"Pick the common ones" is gone from Add apps > From a list.** The recommended apps are listed with their category and why; you tick the ones you want.

### Fixed (bug and security check)
- **McAfee's clean-up no longer runs three times for WebAdvisor alone.** Its tool only runs for McAfee's suite and stops once the suite is gone. WebAdvisor, which some PCs list as "McAfee WebAdvisor", is removed by its own uninstaller. A tool that couldn't start is logged with its exit code.
- **A package goes to Intune before the settings that belong to it, also with managed updates.** Save and send, Send settings and Prepare deployment build the package when needed, replace it under the app, and only then send the new detection. If the replace fails, the settings aren't sent.
- **Clean-up of old releases says when the catalog couldn't be written.** Before, the releases deleted from Intune stayed listed, and every later night failed on them.
- **The "being changed" marker of an app can't be lost between two steps or two processes.** Before, another step could change the same app at the same time.
- **The nightly run:**
  - An automatic withdrawal whose last step failed counts as failed. Before, it was reported as done, and the version could be released again.
  - The weekly summary is sent again on the next night when sending failed.
  - An empty run-lock file no longer stops every run.
- **Inventory of apps on devices:** it is kept per tenant, expired entries are removed, and Reload reads every list of that name afresh. Per-PC counts count "not applicable" per PC too.
- **Apps list:** an older read of the catalog can't overwrite a newer one. "Changes to send" stayed after a send.
- **Waiting its turn:**
  - Delete from Intune also waits for a flow or builds.
  - A flow waits for the send cards.
  - Try again in Send to Intune keeps an app from being sent twice.
- **Platform scripts:** saving is off while a script loads. "Save to Intune" during the load put the text "Loading..." in Intune, and a late answer could fill another script.
- **Remove standard groups:** a late answer from an earlier opening is ignored, and a group that couldn't be read is left alone instead of "Still reading" for good.
- **Security:**
  - Signed in with Microsoft on the server version, the connection certificate's private key is no longer exported, since anyone in the sign-in group could take the app's permissions along. The server's admin password allows it, or ICA_ALLOW_PFX_EXPORT=1 for the container.
  - "Add to catalog" from Intune runs the same checks as every other save, and accepts only a real Winget ID from the install command.
  - Installer downloads are fetched from public addresses only.
  - The Teams webhook must be a public address and isn't followed through a redirect.

## 2.64.3

### Improved
- **Assignments stays in the Apps list with the side panel open**, on a window wider than 1700 pixels. Before, the column went at every width, even where there was plenty of room.
- **IrfanView and its plug-ins are recommended apps.** IrfanView PlugIns (`IrfanSkiljan.IrfanView.PlugIns`) add more formats, iPhone photos (HEIC) among them. Picked alone, they bring IrfanView along, and IrfanView becomes their dependency, so Intune installs it first. A starter set app can now name another app it needs.

### Fixed
- **"Working..." no longer stays after a flow has ended.** Since 2.64.1 it also shows between a flow's steps. After the last step it stayed (Standard groups, Send to Intune...), although nothing was running any more.

## 2.64.2

### Fixed
- **Settings never go to Intune without the package they belong to.** When a custom package's files had changed (Update scripts, an edited Install.ps1), "Send settings", "Send changes" and Prepare deployment sent only the new detection, not the package. Intune's old installer then wrote the old version and the new detection looked for the new one, so every install failed with "not detected" (0x87D1041C). This happened with Windows desktop defaults: the package wrote 1 and the detection looked for 3. Such an app is now built and sent with its package. With managed updates, its package is replaced (same version) along with the settings.
- **"2 of 4" in the Apps list where two PCs failed.** Intune's summary counts a PC twice: once for the device and once for its signed-in user. Two PCs whose device said installed and whose user said failed showed as "2 of 4 · 2 failed", while the app's page listed two PCs, both failed. For apps with failures (up to 15), the list now counts from their install report, one row per PC, as the app's page does.

### Improved
- **Standard groups on every app's row.** In the Apps list, an app with no next step to take shows a small button. "Standard groups..." gives the app its own groups (install, uninstall, available). Once it has them, "Remove standard groups..." takes them off. The button stays faint until the row is pointed at, so a real next step stays what catches the eye.

## 2.64.1

### Fixed
- **Managed updates off no longer leaves the version pinned.** Turning managed updates off kept the pinned install command (`--version '158.0.8127.37'`) and its detection. The app showed "newest - not pinned", but Intune went on installing that one version, and once winget dropped it, every install failed with 0x8A150017. Turning managed updates off (and setting or clearing the version) now restores the plain winget command and detection. Home lists apps still in that state, and "Fix them..." repairs them and sends their settings.

### Improved
- **One action at a time, also between a flow's steps.** An action started while a flow runs waits for it to finish, and says so. This covers Promote, Withdraw, Roll back, Delete from Intune, Test on a device, builds and sends; flows include Send to Intune, Release all and Prepare deployment. Before, such an action could start in the pause between two steps, write into the flow's log and take over its card's title.
- **The name on devices, said plainly.** On an app's page (Versions), "Use this name" is now "Always look for this name", and "Change..." is now "Enter another name...". The text says that only the name looked for on devices changes: the app keeps its own name in the catalog and in Intune. Afterwards a toast offers Send settings, so the detection looks for that name too.
- **Throttling from Intune, said in one line.** When Intune is busy (429 "Too many retries"), the notification now says what wasn't read, for example "its inventory of apps on devices for "Google Chrome"", and to wait a few minutes. Intune's full answer, four JSON blocks, is only in the activity log.
- **Fewer requests to Intune's inventory.** What devices have under a name is kept for 5 minutes, so the app page, its Versions and Names on devices don't ask the same thing again. Reload on the page reads it afresh. Names on devices goes through the apps one by one with a short pause, and waits and tries again when Intune throttles.
- **McAfee's removal stops once McAfee is gone.** The clean-up ran McAfee's tool up to three times, about 7 minutes each. It went on when the tool said "incomplete" (exit code 3) for leftovers, even though McAfee was already uninstalled. Now it checks the list of programs after each run and stops as soon as McAfee is gone; a restart clears the leftovers. Update scripts brings it to the clean-up apps.
- **Stop after this app.** The Send to Intune card has "Stop after this one": the app being sent finishes, and the apps after it wait. Try again sends them later.

## 2.64.0

### New
- **Send all waiting.** One button above the Apps list (and an item on Home) sends everything not in Intune yet: changed settings and assignments, new packages (built first), and replaced packages. It runs as one card, with a step per kind, and one app failing doesn't stop the others.
- **A pinned version gone from winget goes on the fast track.** When winget no longer has the version everyone gets (new devices fail with 0x8A150017), the nightly run releases winget's newest on the fast track: pilot for a few hours, then everyone, also with automatic promotion off. Home's item has a "Release newest" button that does it now.
- **Download apps keep their minimum version current.** For a starter set app that watches a winget package (TeamViewer fetched from TeamViewer), the nightly run updates its scripts to winget's newest, then builds and sends them in the release window, so devices with an older version update. Turn it on in Settings > Automation > "Keep download apps' minimum version current". Scripts changed here are never replaced automatically.
- **Names on devices, for all apps at once.** A button on the Updates page finds every winget app that devices list under another name (the name winget's manifest gives), to take with one click. The Updates page then counts their older versions.
- **Failed installs, with their fix.** "Why installs fail" groups failures by error, as before, and each group now has the fix that fits:
  - Edit detection rule.
  - Release newest, or Change version, when winget no longer has the version.
  - Sync these devices, for errors that pass on the next try (a download cut off, another install running, a restart pending). The devices that failed with that error check in with Intune now, and the install is tried again then.
- **From the inventory to Intune in one click.** In "Apps worth adding", "Add and send..." finds the app in winget, adds it with the default settings and groups, and sends it. With no default groups, Prepare deployment gives it its standard groups first.
- **Weekly summary.** The first nightly run of a week can send what needs a look (new versions waiting, failed installs, changes not sent, pinned versions gone) by email or Teams. Turn it on in Settings > Automation; "Create this week's summary" makes one now.

### Improved
- **Send to Intune runs in the corner.** After you confirm, the Send dialog closes and the send runs as the card at the bottom right, like every other running action, with a step per app, its log, and Try again for the ones that didn't go. Add and send starts there straight away.
- **The cards at the bottom right are steadier.**
  - The action card is never modal any more. It no longer blocks the page over an open editor, and no longer sits blurred behind a dialog opened after it. Toasts and send cards also follow the topmost dialog.
  - A failed action whose card was hidden brings the card back, with its log and Try again.
  - Try again waits for an action that is still running, like a first start does.
  - Sends wait between a flow's steps.
  - A second send of an app that is already being sent is refused.
  - "Send their groups too" starts ticked each time.
  - A flow can't stay marked as running after an error.

## 2.63.3

### Improved
- **An app installed under another name is found by the name winget's manifest gives.** Adobe Acrobat Reader (64-bit) is listed on devices as "Adobe Acrobat (64-bit)". When nothing on devices has the app's name, its page (Versions) now reads the versions under the name in winget's manifest straight away. "Use this name" keeps that name, for the Updates page and the app's detection too.

- **The editor's long texts use the room.** Description, Notes, the detection script and Return codes grow with their text, up to most of the window, instead of a few rows with a scroll bar on an empty page.

### Fixed
- **A starter set script app no longer shows a tool's .exe as a new version to send.** The clean-up with McAfee's MCPR files beside its scripts showed mccertupd.exe's 7.8.0.0 on Updates, with a send button. These apps have no installer of their own.

## 2.63.2

### Added
- **Recommended apps for iPhone photos (HEIC).** Windows needs the HEVC codec for them, and that is no longer free to deploy.
  - **ImageGlass** (winget) opens HEIC/HEIF and AVIF with its own decoder on every device. It is open source and free at work too.
  - **HEIF Image Extensions** (Microsoft Store, free) is Windows' own part, for Photos and the Explorer preview on devices that have HEVC.

## 2.63.1

### Fixed
- **Sending an existing Store app failed every time** with Intune's 400 "The property 'InstallExperience' cannot be patched". How a Store app installs (system or user) is set when it is made, and it is no longer sent again on updates.
- **A new standard group could count as missing** right after Standard groups made it, as in Prepare deployment: "Missing in Entra ID" 8 seconds later. Entra ID can take up to a minute to find a new group by its name. The send now asks again for up to a minute before it calls the group missing.

## 2.63.0

### Added
- **TeamViewer and TeamViewer QuickSupport keep devices up to date.** They are fetched from TeamViewer, not through winget, whose manifest breaks whenever TeamViewer replaces its installer. They now watch their winget package (TeamViewer.TeamViewer, TeamViewer.TeamViewer.QuickSupport) for its newest version, set by themselves, also on apps added before.
  - **Devices on older versions:** Updates and the app's page (Versions) compare with that version. TeamViewer showed none before, as it had no version in the catalog.
  - **At least that version:** their scripts ask for it (`$MinVersion`). A device with an older TeamViewer is "not installed" for Intune, which installs the newest over it. The same or newer counts as installed, and so does a version that can't be read (never a reinstall loop).
  - A newer version on winget makes their scripts "newer scripts": Update scripts, then send. Without a known winget version, nothing changes.
  - It only reaches devices in the app's groups. Devices that got TeamViewer some other way are counted, not updated, until they are in a group.
- **Add apps > Microsoft Store finds an app by its Store ID** (12 letters and digits, e.g. 9N4WGH0Z6VHQ). Some Store apps are hidden from the search by name but found by their ID, as winget finds them, for one "HEVC Video Extensions from Device Manufacturer".

## 2.62.3

### Changed
- **The packages folder's files as folders.**
  - Each folder is a line with its size and number of files. Open it to see what is in it, and × deletes the whole folder (asked first).
  - Past 40 files there is a filter by name. The first 100 lines show, then "show all".
  - Before, the list stopped at 300 files with "... and 200 more" that couldn't be opened.
- **An uploaded .zip or folder: straight in, or into a folder of its own.** The upload's review asks, with the folder's name to fill in (the .zip's top folder, else its name). It starts on its own folder for a script app (an MCPR folder stays MCPR\ instead of 500 files beside Install.ps1) and on straight in for any other app. A setup file in it, and the commands made from it, name the folder in front.
- **Save and send builds the package first** when files in its packages folder changed since the last build, then sends it all. Before, it sent only the settings and groups.

### Fixed
- A script app (the clean-up with an MCPR folder) no longer names an .exe among its files as its installer, and doesn't offer a tool's .exe in a folder of it as its setup file.


## 2.62.2

### Removed
- **The McAfee removal tool source in Settings > Packaging (2.62.0).** An MCPR folder goes into "Remove preinstalled vendor apps - Lenovo" by uploading it to the app (editor > App > Upload an installer or .zip): it lands beside the scripts, and Update scripts keeps it. The device still checks that mccleanup.exe is signed by McAfee before running it.

## 2.62.1

### Changed
- **The version pick list says what each choice does.** A Winget app without managed updates can go back to **newest - not pinned (winget's newest when it installs)** right there; before, that took the editor. winget's versions read "... - pin this version". Under the field, one line says what the current choice means: pinned devices install exactly that version (and fail once winget drops it), not pinned follows winget.

### Fixed
- The Apps list no longer cuts off the version after "newest ·" while the side panel is open.

## 2.62.0

### Added
- **McAfee removal tool source (Settings > Packaging).** Set it to a folder, a .zip on a share, or an https .zip of an MCPR folder whose mccleanup.exe runs unattended (10.4).
  - Every Build package of a clean-up app that removes McAfee ("Remove preinstalled vendor apps - Lenovo") takes it into the package as MCPR\. It is taken again only when the source changed.
  - On Windows it must be validly signed by McAfee. The device checks the signature again before running it; one that isn't McAfee's is skipped.
  - A copy uploaded by hand stays as it is.
  - McAfee's software isn't shipped with this app, so each installation points at its own copy once.

### Fixed
- Intune's 0x8A150017 (as 0x80070017) is explained: winget has no manifest for the pinned version. Google Chrome's older versions leave winget's repository soon after a new one, so pin the newest.

## 2.61.0

### Changed
- **A shorter More menu.** It lists the actions used most, each with an icon (the same as the list's next steps).
  - The less used ones, and those that don't apply right now, are behind **More actions (N)...**: Send settings or assignments only, Replace package, Read from Intune, Duplicate, Export, Batch edit, Fill in details, Replace a group, Remove standard groups, Copy and Clear App ID, Remove from catalog, and Delete from Intune and catalog.
  - More actions lists everything, the greyed-out ones with their reason as before.
- **A quieter side panel.**
  - Next step no longer offers Assignments... when the panel's own Assignments (+ Add) are right below it; Prepare deployment leads.
  - The App ID has two small icons, copy and open in Intune, instead of two buttons.
  - Notifications show only when the app has its own setting.

## 2.60.0

### Changed
- **Windows desktop wallpaper is its own starter app.** The wallpaper (or a solid black desktop) and the lock screen picture are no longer part of Windows desktop defaults, so one can be had without the other.
  - Added to a catalog whose Windows desktop defaults has a wallpaper in its packages folder, that picture is copied to the new app.
  - Windows desktop defaults offers Update scripts. Once updated and sent, it no longer touches the background, so add Windows desktop wallpaper too where you want the picture on new PCs.
- **McAfee removal with an MCPR folder in the packages folder.** McAfee's removal tool from 10.5 on runs only from its own window. An MCPR folder with an older mccleanup.exe (10.4) runs unattended:
  - The tool nearest the top of the folder is used. An MCPR folder also holds OldCert\mccleanup.exe, a 10.5 build that doesn't run unattended.
  - It now also removes WPS, the McAfee suite PCs come with today, and its firewall host. WMIRemover is no longer asked for: no MCPR has it, and it made every run report "incomplete".
  - McAfee's scheduled tasks are removed first, and McAfee's own mc-sec-unprotector.exe from the MCPR folder turns the suite's self-protection off (only when it is signed by McAfee).
  - It runs up to three times, stopping at the first that says done. Its "2" after a real run means a restart finishes it, so the app asks Intune for one (3010) instead of failing.
- **Uploading to a starter set script app adds files beside its scripts.** This covers an MCPR folder for the clean-up and a wallpaper. Upload an installer or .zip never replaces Install.ps1, and nothing of the app is taken from the upload: its setup file, commands and version stay as they are.
- **The editor's Requirements and Dependencies fold back.** After Change, Collapse beside the heading folds them back to their one line. An app opened again starts folded, as before.
- The version moved from the top left to a status bar at the bottom right, with where it runs (Server or This PC).
- The Windows set-up apps share one script part (Setup\Common.ps1): log, registry values, the default profile and the profiles already on the PC.

## 2.59.2

Bug check of the package delivery (2.58.0) and the pages changed since 2.57.1.

### Fixed
- **A package was built with the 32-bit installer.** The catalog keeps an app's architectures as one text ("x64,arm64"), which was read as none of them, so most apps got the x86 installer, or were refused when the manifest had only x64. Each part counts now.
- **Install script quoting.** The script in a package now doubles every quote character PowerShell ends a string on, so a manifest's switches can never break out of their string.
- **Restart codes are passed on.** A manifest's 3010/1641 (and 1707) were turned into 0, so Intune never asked for the restart. Only the other success codes become 0 now.
- **Manifests are read completely or not at all.** A value wrapped onto the next lines is now one value, and a list item with an anchor (`- &o0`) is read. A shape the reader doesn't know refuses the manifest (it stays with winget) instead of quietly dropping what came after, such as the dependencies. Checked against all 16,748 installer manifests of the sample.
- The device's installer in another language is chosen before an English one that is only for one user.
- A built package is built again when its script would differ: switches or success codes changed for the same version, or a fixed script.
- One build of an app at a time: a second click no longer clears the first build's folder.
- **Syncing a ring's devices** asks only that ring's devices, not every ring before it, which used up the 200 places. It also runs after the catalog is free again, so other pages no longer wait for it.
- Importing from the library over an existing app keeps this catalog's note of how Intune has it delivered. From another tenant it starts empty.
- The Delivery row says "until the next release" while a version is in pilot. Send doesn't switch it then.
- Change... (delivery) and syncing a ring's devices can't run twice from a double click.
- The setup guide unfolds again when the connection check fails.

## 2.59.1

### Fixed
- The Apps list loads about twice as fast with a big catalog, most of all on Windows PowerShell 5.1, where 500 apps came close to the 6-second limit. Each app's row no longer works out a Custom Config flag the page never showed, and its previous versions, groups and test group are found with plain loops instead of pipelines.

## 2.59.0

A quieter app editor.

- **A Winget app's install, detection and requirements on one tab.** Its editor has five tabs instead of seven: "Install & detection" holds the commands, the detection rule (made for winget - one line, with "Set a rule of its own") and the requirements (one line, with Change). An own package keeps Install, Detection and Requirements apart - for it they are what the app is about. A save refused for something on that tab brings it up, as before.
- **Save and send is the main button for an app in Intune.** What is changed there usually goes to Intune too; Save (and Ctrl+S) still only saves. A new app, or one not sent yet, keeps Save as its main button.
- **Fixed:** the editor of an own package could stop showing its file list when the server answered without one.
- **Tested:** five tabs for a Winget app (commands, detection and requirements on its fourth), seven for an own package, the requirements' fields after Change, and the main button for an app in Intune and a new one.

## 2.58.0

Winget apps as a package if you want - every app chooses, and stays as it is until you do. The devices of a release synced at once, and a hint for apps that update themselves.

- **Delivery: winget on the device, or as a package.** A Winget app with managed updates has a Delivery line (its page, the side panel): "winget on the device" - as before - or "as a package": the installer winget's manifest names for the pinned version is downloaded here, checked against the manifest's SHA256 and its file type, and put into the app's own Intune package with a small script that installs it silently. The devices then need neither winget nor the vendor's site: a vendor that replaces the file (hash mismatch) or removes old versions no longer breaks the installs, and a new device installs it during setup without waiting for winget.
  - **Checked before it changes.** Change... reads winget's manifest (winget-pkgs) and says what would go into the package and how it runs - or why the app stays with winget: a .zip or portable installer, an .exe whose manifest has no silent switch, an installer only for one user, one that needs other packages first (Visual C++ runtime), no https link or no SHA256. Of 15 common apps tried (7-Zip, Chrome, Firefox, Notepad++, VLC, Git, VS Code, Zoom, Acrobat Reader, PowerToys, Python, WinSCP, Greenshot, KeePassXC, TeamViewer), 12 can go into a package.
  - **The catalog keeps its winget commands either way** - only what is sent differs, so an app goes back to winget with the same setting. Detection and uninstall stay as they are.
  - **When it takes effect:** a new app is sent that way; an app already in Intune switches with its next Send to Intune (the same version's content under the app as it is - devices that have it keep it) or its next release, which goes through the pilot like every release. A version in pilot is never switched underneath it. Raised in place (nobody gets it), the new version's package goes up too.
  - **How it is built:** a step of its own before the send or release, which then follows on by itself (the nightly run too). Built packages are kept per version (Shared package folder, winget-packages) and built again only when winget's manifest names another file.
  - What Intune has is recorded per app and per release (deliverySent, deliveryVersion), so Send settings, promotions and rollbacks keep the install command that fits the content in Intune.
- **Sync the ring's devices.** Settings > Updates: "Sync the ring's devices right after a release" asks the devices of the pilot groups (or the next ring) to check in with Intune as soon as the release is assigned - minutes instead of up to 8 hours. Also by hand: More > Sync its ring's devices now (an app with a version in pilot). Device members and the Windows devices of user members, at most 200, 20 per request. Needs DeviceManagementManagedDevices.PrivilegedOperations.All - Check permissions lists it when the option is on (and as removable when it is off).
- **"updates itself?"** On Updates, an app with managed updates where many devices (at least 3, and a tenth of its devices) have a newer version than the pinned one says so in its second line - it probably updates itself. Its tooltip says the two ways: mark it as updating itself (editor, Updates), or stop its own updater with a policy. Intune's inventory now counts newer versions too, apart from the older ones.
- **Tested:** the manifest reader against winget's own manifest format (lists at their key's indent, lists of maps, quotes, comments), the installer chosen (architecture, the device's not the user's, English), every reason one can't go into a package, the silent switches per installer type, the install script (it parses, checks the SHA256 before it runs anything, takes a manifest's switches only as the installer's arguments - a switch with PowerShell in it isn't run), the server (check, switch and back, kept through an editor save, refused for a .zip and without managed updates - from test manifests, never the network), syncing through fake Graph answers (the group's device and a user's Windows PC, not the iPhone), and the page (the Delivery line, the check before it changes, the menu item only with a pilot, the hints on Updates). Built for real with 7-Zip's current installer: downloaded, SHA256 as in winget's manifest, packed; with a wrong SHA256 nothing is packed.

## 2.57.1

- **The views look like the counts beside them.** On Apps (Needs a look, Changes to send, Assigned to no group, Failed installs, Updates to do) and on Updates (Release on hold, Release ready) the views were small chips next to the bigger row of counts; now they are a row of their own in the same look - one height, the number first in the colour of what it means (orange: needs a look, red: failed, blue: to do), then the words. The counts are one of each; the views stay a group apart beside them.
- **Tested:** the layout test checks that every count and view in the row is the same height and that each view starts with its number.

## 2.57.0

Simpler again, and labels that sit right - with a layout test that keeps them so.

- **Updates: one row of numbers.** The five big tiles are chips like on the Apps page (with managed updates, in release, newer available, on current, older on devices), beside the views (Release on hold, Release ready); one with something in it filters the table, a zero is plain. The long sentence above is a short note - when the counts were read, and if winget was never asked - with the whole sentence as its tooltip. The table starts about 130 px higher.
- **The app's page says things once.** Its overview no longer repeats where it installs from and how it updates - its Settings part right below has both (the side panel keeps them).
- **Settings > Connection: the buttons once.** The setup guide shows its buttons on the step to do now only (they were on every step and again beside it), a done step is its title, and the guide folds once the app is connected - not only after Test connection ran.
- **Checks: one Run checks**, and no empty log box before the first run.
- **Labels in the middle of their pills.** The pills shown as a block for their "..." - the Failed of an install status, the device page's states, the list's stage - had their words at the top since 2.55.1; all pills are centred now.
- **The stage card on the app's page** has its words centred on the round mark, one line or more.
- **Room between the device search and its chips** (they touched); the side panel's close button is the standard size.
- **Install error 0x87D30017 explained:** a Microsoft Store app the Store doesn't offer in the device's region. It said only "an error of the Intune Management Extension"; now it says that the device's own region counts (a Store app installs as SYSTEM) and how to check and set it.
- **A test that keeps it so.** The layout test now goes over every page, the app page's devices, the device page, a group, the side panel, the editor and Add apps, light and dark, and fails when the words in a pill, button or chip aren't in its middle, or when two fields, buttons, chips, pills, cards or tables touch (less than 4 px between them, joined groups aside). The test data has devices not synced for weeks and one without a user, so the device chips are there too.

## 2.56.0

A simpler screen: fewer bars, fewer buttons, one menu.

- **One row above the apps list.** The counts (in the catalog, in Intune, not in Intune yet, only in Intune) and the views (Needs a look, Changes to send, Failed installs, Updates to do) are side by side - they were two rows that both filter the list. When Intune was read moved to the toolbar, after how many apps the list shows (the full sentence in its tooltip).
- **One More menu instead of More and Catalog.** With apps selected it lists their actions and, at its end, Whole catalog - the catalog's actions, with a way back. With nothing selected it opens the catalog's actions straight away. A row's right-click menu stays about that row. The hints that said "Catalog > ..." say "More > Whole catalog > ...".
- **One button per Home row.** Each item shows its main action (a release to give out first); the others and Put aside are in its ⋯ menu - a row had up to three buttons and an ✕.
- **Sent to Intune is off by default** in the apps list - the Stage column already says Changes to send. The column menu turns it back on, and that is kept.
- **Tested:** the one row, the More menu with and without a selection (Whole catalog, Back, Escape, More again closes it, nothing of it on right-click), one button and a ⋯ menu on every Home row, Put aside from it, and the hidden column.

## 2.55.1

One look and one behaviour across the app.

- **One movable divider.** Groups, Devices and the Apps side panel have the same bar between the list and its details: drag it, or the arrow keys (Shift for bigger steps), Home and End; double-click puts the default width back. Each page keeps its own width in this browser (the Groups width saved before stays). Devices had room for it but no bar; the side panel was always 360 px.
- **One scale for sizes.** Font sizes, pill height, card width, popover shadow and the log colours are variables now, and the outliers use them: buttons are 34 or 26 px high (22 inside dense table rows), pills 22 px, page and section titles 16 or 18 px, all headings semibold. The corner cards share one width.
- **Tested:** a layout test measures buttons, pills and headings on every page in light and dark and fails on a size outside the scale; another drags, keys, reloads and double-clicks each divider.

## 2.55.0

One kind of card in the corner, and actions of several steps in one card.

- **The run window is a card like the sends beside it.** The same parts and the same behaviour everywhere: a status mark, the title and what it is about, its state (Running, Done, Failed), a bar while it runs, the log's last line under it, the log folded (open when it failed), Try again. Done folds it and it goes by itself; a failure stays until it is closed.
- **Actions of several steps show them as a list on one card** - each waiting, running, done, failed or not run, with one log and Try again for the failed steps only (the done ones aren't run again):
  - Prepare deployment: the standard groups chosen in their dialog, the settings and assignments Intune doesn't have yet, Send to Intune.
  - Send changes and Save and send: settings and assignments.
  - Build and send (the script editor, Add apps): the build, then the send.
  - Release all and Promote ready: a step per app - one failing doesn't stop the others.
- **Standard groups for every app.** The app page has "Standard groups: Add..." for any app, also one with other groups - only the missing standard groups are added (the dialog says which ones it has already); its other groups stay.
- **Remove standard groups** (the app page and More): its own standard groups (named as in Settings, exactly) taken off - its other groups stay. Optionally the assignments sent and the groups deleted in Entra ID - only a group no other catalog app names, after the send (no assignment left to a deleted group), asked first; the dialog shows each group's members. The catalog's change can be undone.
- **Windows language and region, safer** (from the sweep, after 2.54.5):
  - Users' settings are given again only for a new choice - a reinstall with the same choice no longer resets each user's own language list. The Active Setup version is a counter (its parts stay within Windows' limit - a date in it would have stopped working in January 2027).
  - The users' language and its typing features are kept; only real language packs are removed, after the rest is set, for at most 20 minutes (the Enrollment Status Page waits for this app).
  - The values written into the sign-in script are checked; it writes its own log (%TEMP%\IntuneAppCatalog-WindowsLanguage.log) - a policy refusing unsigned scripts no longer fails without a trace. A user already signed in sees the display language after their second sign-in.
- **Remove standard groups deletes only what this app made**: a group whose description isn't the one this tool gave it is kept, as is one another app (also a selected one) still names; deleting needs the assignments sent first; a group gone already isn't counted as failed; the button says "Remove and delete" when it deletes.
- **The card**: one action at a time - a build or another action clicked during a flow waits (it wiped the flow's log); a card no longer stays at Running when a step was refused or another started; a deferred action doesn't inherit the last flow's steps or failure; Try again keeps the log above it and doesn't send an app or delete a group twice; while it runs its corner button is "Hide" (× only closes). Standard groups: Add... uses the same card.
- **McAfee's tool**: its exit code read reliably, stopped with what it started after 30 minutes, and only its own logs collected (not the shared temp folder).
- Release all: the "in Intune but not given out" note works again, also after Try again.
- Tests for the flows (a failed step and Try again), Remove standard groups, and the card.

## 2.54.5

- **A starter script's version raised by hand isn't "newer scripts" any more.** Raising `$SettingsVersion` to apply its settings again on devices made the app offer Update scripts - which would have set it back to '1', so devices wouldn't run it again. The version is now left out of the comparison, and Update scripts never lowers it: it keeps the higher one, and goes one up when the scripts themselves changed.
- **Intune's install details in words.** Details given only as a number say what they mean ("Detail 2000" was "see the error code" - with no error code it now says "Failed - Intune gave no error code"; others: waits for a restart, a dependency failed, not enough disk space...).
- **Old install states marked.** A state other than Installed not renewed for more than 14 days - or 3 days older than the device's last sync - shows "old", with when it was reported: Intune keeps the last state it got, which may no longer be true.
- **A device's Intune column**: the state and its "old" marker on one line, Failed devices and the reason below it, at its start, the reason no longer cut off.
- **McAfee's removal tool says what it did**: its version, how long it ran, what it wrote and the end of the log files it wrote, in the clean-up's log. Ending at once, the log says newer builds may run only from their own window - an older MCPR's files in the app's packages folder are used instead of the download.
- **The app page's stage card** is calmer: the normal card colour with the stage's colour as a bar on its left and a round symbol (! / i / ✓), the words in the normal text colour, the next step on their right.
- **The app page's tables use its width**: its devices, inventory, versions, activity and backups - not 720 px with the rest of the line empty. Dates, devices and users stay on one line; the column with the text (the error and its explanation, what happened) gets the rest.
- **A device's apps** show the groups they come through in full (wrapped), not cut after 24 characters.
- **Windows language and region reaches every user.** It set the PC's language and the template for new users, but a profile already on the PC (an Autopilot user who signed in before it ran) kept its own: English (US) and (UK) in its list, US formats. Now every user gets the choice once at their next sign-in (Active Setup): only the chosen language with the chosen keyboard in the list, the formats, region and display language. Language packs not chosen are removed (not the one Windows was installed with - Windows can't remove that). Its scripts are at version 2: Home offers the newer scripts - take them, then Send to Intune.
- **Not sent when Install.ps1 and the detection script disagree.** A starter script's `$SettingsVersion` raised in the detection script but not in Install.ps1 (or the other way round) made every device report 0x87D1041C (not detected). Send to Intune, Send settings and Replace package now refuse it and say which versions differ. (A package whose files changed after it was built was already rebuilt by the send.)
- Tests for the version handling, the install details, the device column and the app page's table widths.

## 2.54.4

- **Prepare deployment lets you choose the standard groups.** It made Required and Uninstall, with nothing to choose. Its first step is now the Standard groups dialog: Required, Uninstall and Available to tick, what follows (sent to Intune) below them, then Continue. Uninstall alone is refused - it would install nowhere.
- **The choice is remembered** (in this browser): the Standard groups dialog, Prepare deployment and Add apps' "Make standard groups" start with the groups ticked last.
- Layout test for it.

## 2.54.3

- **Home says when starter apps have newer scripts.** Newer scripts are mostly fixes (2.54.2's clean-up fixes among them); they showed only as the app's stage on the Apps page. Home now lists the apps, with Update scripts: each one's changes are shown and put in, one after another, then one Send to Intune for them. Scripts changed here since the app was added make it a warning - updating replaces those changes (the old ones go to Backups).

## 2.54.2

The preinstalled-apps clean-ups (Lenovo, HP, Windows), from a device's logs.

- **McAfee's removal tool runs in its own folder.** Started from the Intune Management Extension's folder, it ended at once with exit code 2 and removed nothing - McAfee's suite stayed, and the Lenovo clean-up failed with "not detected" after the restart it asked for.
- **"A restart may finish it" only when McAfee's tool worked.** A tool that failed no longer asks for a restart that can't help (exit code 3010 only when there is something a restart finishes).
- **McAfee's mc-update.exe /uninstall isn't started** - it waits for an answer (10 minutes, then stopped). McAfee's tool removes the suite.
- **Store apps provisioned for new users**: Windows 11 takes them away together with the installed app. Already gone, they are no longer removed again and logged as "failed: The system cannot find the path specified".
- To get it on devices: the app's page offers the updated starter scripts - take them, then Build package and Send to Intune.

## 2.54.1

Windows that fit a smaller browser window, and the package script editor's Save button.

- **Package script editor: Save works again.** The Save button ran the Platform scripts page's save, so clicking it did nothing (Ctrl+S worked). "Saved" now also stays on screen instead of being replaced by the syntax check.
- **A moved window stays in sight.** A click on a window's title no longer pins it in place, so it stays centred when the browser window gets smaller. A window that was moved is kept inside the browser window when it shrinks, and goes back to the middle when it no longer fits.
- **Editor tabs**: in a narrow window the tab row scrolls; the part shown is now always in sight in it (Requirements was past the edge).
- **Updates**: in a narrow window its buttons wrap onto a second line instead of running past the card's edge.
- Layout tests: the script editor's Save button saves; the editor stays centred after a click on its title, and inside the window when moved and the window gets smaller.

## 2.54.0

Fewer clicks and steps in the everyday workflows.

- **Save and send**: the editor has a Save and send button (Ctrl+Shift+S). An app with changed settings and groups gets one "Send changes" step instead of two.
- **Batch edit** closes its dialog when applied, sends the settings and offers Undo in the toast.
- **Undo instead of questions**: Clear App ID, managed updates on/off, Pin winget's version and clearing the tenant act at once and offer Undo. Undo only undoes the change it was offered for.
- **Adding apps**: apps added without groups offer Prepare deployment. A summary where every app is ready and has groups goes straight to sending. The starter list has "Pick the common ones", and the first Getting started step opens it.
- **Notifications** name the app as a link to its page (failed installs open its devices).
- **See why** opens the app's devices filtered to the failed ones. A detection error (0x87D1041C) offers "Edit detection rule".
- **Checks**: Send settings from Compare or the hover card no longer asks again.
- **Home** items act on the apps they name: Build them (packages not built), Prepare deployment (not in Intune yet), Open it (Winget-AutoUpdate), and Updates opens filtered to the newer versions.
- **Promote** shows the pilot's install counts in its question. Release all and Promote ready offer "Retry failed"; a release that is in Intune but wasn't given out offers Promote instead of a retry that can't work.
- **Keyboard**: Ctrl+Enter runs the selected app's next step. Ctrl+K lists Send changes, Promote and Failed installs per app.
- **Devices**: Bring up to date opens the device straight away. A failed app on a device links to the app's failed devices.
- Tests for Home's per-app actions, Undo tokens, Batch edit closing, Ctrl+Enter and Bring up to date.

## 2.53.1

- **Send to Intune > What Intune gets, laid out**: the app's facts, its install and uninstall commands as code (monospace, on a background of their own, wrapped), and its groups as chips by role - Required, Available, Uninstall - and its dependencies; the card's content lines up with its header, and the version isn't said twice.

## 2.53.0

- **One main step for a release, on every page**: an app in pilot whose installs failed (or a release on hold) has See why as its main step - on the Apps list, its page and Updates alike, from one rule; else the next ring while there is one, else Promote. Before, Apps said Next ring/Promote where Updates said See why. A layout test checks it.
- **Install counts said one way**: "61 of 64" - the devices that have it of those that should - with failures after it ("· 3 failed"), on the Apps list as on Updates; the side panel and the app page say "61 of 64 installed · 3 failed · 1 pending" and when the counts were read.
- **The Apps list with the side panel open fits**: App ID and Assignments go while it is open (the panel shows both), names, stages and versions are shortened (whole on pointing) and the bar beside Installed goes - the next steps stay in view. Before, the list scrolled sideways and hid them. A layout test checks it.

## 2.52.0

A full sweep - security, bugs and logic, usability - with the rules behind the recent odd bugs now kept in one place each and checked by tests.

- **Security**
  - **Library import** (another catalog's .zip): a winget app always gets the commands this version generates - an export's own commands or detection script for it are not taken over; every app is checked as an editor save is; the preview shows each app's install and uninstall commands and detection script in full. Before, an export could carry hidden commands that ran as SYSTEM after a send.
  - **Server version**: a sign-in with Microsoft is bound to the browser that started it (a cookie); Entra ID's error text is cleaned and shortened before it is logged, and a log entry can't pass for several (its later lines are indented, at most 8000 characters); a request's headers have 6 seconds, not 10.
- **One place for the rules**
  - A winget command that can exit 9009 always has 9009 = Retry - kept where every catalog write goes through. Batch edit, CSV import, Undo and Restore wrote such commands without it, and an install right after Autopilot failed instead of being tried again.
  - What only the catalog has (where a starter set app came from, its scripts' hash, the language choice, a Store app's own fields) is one list - a Pull from Intune keeps it (it was lost), and the sent state and history use the same list. A test checks every field is classified.
- **Fixes**
  - The app page's Settings pencils open the editor on the right tab (they all opened the first one). Its wording is the editor's and the Overview's: a Store app says Microsoft Store, a winget app's detection "Made for winget", return codes and the minimum Windows by name.
  - After an edit the app page shows the new values in all its parts; Devices and Versions are read from Intune again on F5.
  - The Apps list is drawn again once the settings are read - an app in pilot said Promote on the list and Next ring on its page.
  - Windows language and region: apps added before get their 2 hours on Update scripts too; Language and region... asks first also when its choice isn't known; Restore writes its scripts for the restored choice.
  - "New install command not sent yet" follows the app by its Intune ID (a rename lost it) and goes when an Undo put the old command back; Update them can be undone from its message.
  - Home actions without their own handler open the app page (they did nothing).
- **Consistency**: links look like links everywhere; "App page" for the app's page (the side panel said Details); Home's button says Run checks as Checks does; the Updates table is part of the page (it was a short box with 4 of 12 rows); the Updates tile says "apps listed"; a language choice in Recommended apps ticks its row.

## 2.51.2

- **An app's page and its editor linked**: the page has a Settings part - where it installs from, version and updates, its commands, install for, detection rule, return codes, requirements and dependencies - each with a pencil that opens the editor right there. The editor has "App page →" (asked first when something isn't saved). On the Apps list a double-click or Enter opens the editor again, as before 2.50.0; the app's name opens its page.
- **Updates: every step one icon of one size** - the main one filled, its name in the tooltip like the others. A layout test checks it on Apps and Updates. "0 of 0" devices shows "-"; Superseded in the normal font; the trend ends with today's value ("now"), not last night's - it disagreed with the tile above.
- **Windows language and region, added with 2.51.0/2.51.1**: their choice wasn't kept - it is read back from their scripts now, and an unknown one is never taken as German (Switzerland) ("Newer scripts" was offered and would have rewritten them to German). Language and region... shows for every such app, asks first when its scripts were changed here, and keeps the choice only together with the scripts written for it. Undo in its history no longer changes the choice without the scripts. It may run 2 hours, and a language with only its keyboard counts as not installed.
- **New winget commands not sent yet** stay on Home until they are - a managed app's commands don't show as Changes to send. Undo of "Winget commands brought up to date" isn't offered where it would keep the new command without its Retry code.
- **Why installs fail** explains 0x8007000F (a drive not found, or exit code 15). The Details column no longer repeats the error code in Intune's own form ("N2147024881").
- **The history** names one source per change ("Build package" was "Build package Packages folder"). An app's devices and inventory are read again after a change (also one made while they were read) and on a reload of its page.
- **Tests**: every route exists once, every route the page asks for exists, every change has one source name; a language app's choice is read back from its scripts.

## 2.51.1

- **Home > "winget apps with an older install command" > Update them works**: it said "No Winget ID." - its request went to the editor's route of the same name. It has a name of its own now, and a test checks that every route of the server exists only once.

## 2.51.0

- **Winget apps right after Autopilot: tried again instead of failing.** On a new device winget.exe can be there but not start yet. The install command took the file as working, and every winget app failed within a second with 0x8007007B (the exit code 0xC000007B) while the other apps installed. Now winget has to answer before it is used; until it does, the command waits 2 minutes and then ends with 9009, a Retry code - Intune goes on with the other apps and tries this one again about 5 minutes later (three times). A short wait on purpose: Intune installs apps one after the other, and a long one would hold up every app behind it and the Enrollment Status Page.
  - Apps already in the catalog: Home shows "winget apps with an older install command" - Update them, then Send settings for the ones in Intune (no package upload). A new pinned version writes today's command anyway.
- **New in the starter set: Windows language and region.** Sets a PC's display language (installed from Windows Update when the Windows image doesn't have it), formats, system locale, region and keyboard for the welcome screen and everyone who signs in for the first time - for Autopilot, on device groups and the Enrollment Status Page's list.
  - Chosen when it is added (German, French or Italian for Switzerland, English with Swiss formats, German for Germany or Austria, French, Italian, Dutch, Spanish, English UK/US); the app's page > Language and region... changes it.
  - The formats and keyboard are set for the account it runs as before they are copied to the welcome screen and new users - copying alone hands on the old ones. It asks for a restart (3010); Windows Update not reachable yet is a retry (1618). Needs Windows 11 22H2 or later.

## 2.50.1

- **"Why installs fail" explains 0x8007007B**: an invalid file, folder or drive name (Windows error 123). On a device just set up with Autopilot it is most often the setup itself - an install for the user before the user's profile was there, or a restart in the middle - and Intune tries again by itself; otherwise what to look for in the install command and where the device logs it. Before, it showed only the general "Windows error 123" text.
- 0x87D30065 ("Failed to retrieve content information") also names many apps at once on a device being set up with Autopilot as a cause.

## 2.50.0

- **Updates rows two lines high, all the same**: a value on top, what it means below - the app's kind and whether its updates are managed under its name, a release's reason under its stage. Longer text is shortened (whole on pointing); a third note shows as "+N more". The trend chart moved below the table, so the rows are in view first.
- **Tooltips for the step icons**: the step's name and what it does - on pointing after a moment, at once on keyboard focus, always inside the window. On a narrow screen the name stands beside the icon.
- **The main step stands out**: on Updates it is filled and says its name (an icon again below 1600px); on Apps it is tinted. Only a step forward is the main one - never Roll back or Withdraw. A release on hold or with failed installs gets See why... as its main step.
- **Next steps by keyboard on the Apps list too**: the icons are reached by Tab, as on Updates; the list's arrow keys leave a focused button alone.
- **An app's page from Updates opens at its overview**, and on the Apps list a double-click or Enter opens the app's page too (Ctrl+Enter or Edit: the editor).
- **Views**: Updates has Release on hold and Release ready; Devices has Not synced for 7+ days and No primary user - each with its count. The Apps list's "Needs attention" view is called "Needs a look", as its stage label, so it isn't mixed up with Home's.
- **The app page**: Devices shows the first 100 devices with Show all; Activity can show only catalog or only Intune changes, has Undo in the row (with Send to Intune in the toast after it) and Show all.
- **Device names are links** to the device page - from an app's devices, its test, and a group's members. A group's apps open their page.
- **The device page puts problems first**: not found, still there and older first, with their counts in the heading; an Intune error's full text on pointing.
- **Failed installs in view**: on a laptop-wide window the Apps list hides Sent to Intune instead of Installed.
- **Faster app pages**: an app's devices and inventory are read from Intune at most once a minute; a change to the catalog or a finished step reads them again.
- Icons have fixed keys per step; Release and Update to look different now. Screen readers hear an icon's name once.
- **Tests**: the layout test checks the app page at a phone's width, Updates rows of one height, the icon tooltip, the keyboard on next steps and the double-click on a row.

## 2.49.1

- **Next steps as icons**: the Apps list and Updates show each row's next steps as icon buttons of one size (name and what it does on pointing), so every row is one line high. "Only in Intune" rows use the same kind of button for Add to catalog. Build and Build and send, Withdraw, Roll back and Replace package each have their own icon.
- **Stage labels without versions**: "In pilot", "Update available" and "In Intune" - the versions are in their own columns.
- **An app's page is one page**: Overview, Devices, Versions, Activity and Test one under the other. The bar above jumps to a part and marks the part in view while scrolling. Devices, Versions, Activity and Test fold away and stay folded in this browser; a folded part is read from Intune only when it is opened, and a refresh re-reads only parts already shown. A part that can't be shown says why instead of "Reading..." staying. Changing the name on devices re-reads only Versions.
- **Devices on the app page**: failed first, then pending, then the rest by name, with a chip per state and its count to show only those.
- **Activity on the app page**: the last 25 changes - who or what, catalog or Intune - with History and restore... for all of them.
- **Views above the Apps list**: chips for Needs attention, Changes to send, Assigned to no group, Failed installs and Updates to do, each with how many apps it has now (pressed again: all apps). New Show filters: Changes to send, Failed installs.
- **GUI cleanup**: chips use the one chip style; section headings use the heading sizes; the leftover row menu code and CSS for the old text next-step buttons are gone; the app page's bar is a page navigation instead of tabs.
- **Tests**: the layout test also opens the main dialogs (editor, Send to Intune, Add apps, Release) at three widths and checks that every Apps row is one line high.

## 2.49.0

- **The inventory suggests the app's name on devices**: when Intune's inventory has nothing under an app's name (Versions tab), names that look like it are offered with their device counts - one click makes it the app's name on devices. "Adobe Acrobat Reader (64-bit)" finds "Adobe Acrobat (64-bit)"; a winget app is also looked up by its package's name. No more typing it in by hand.
- **A layout test with realistic data**: 25 apps, long group names, releases in pilot, failed installs - Apps, Updates, Home, Groups, Devices and an app's page at 2000, 1440 and 1000 pixels, light and dark. It checks that no page scrolls sideways, no table is wider than its box, no card is wider than its column and no column is squeezed to a sliver - in every test run, also on GitHub. It found right away: on a 1000-pixel window the group details (and on Devices the device's) were squeezed to a sliver since 2.48.7, and members' long sign-in names made their card wider than the page.
- **Updates fits with room to spare**: below 2200 pixels a release shows its current stage only and Superseded is left out; long names and action buttons are capped (their full text on pointing) - with a wider font (as on GitHub's test machines) the table was 50 pixels too wide.
- **Tidier styles**: 164 style settings that a later one always replaced are gone - nothing looks different (checked screenshot by screenshot).
- Sweep of everything since 2.48.1 (bugs, security, usability):
  - Delete from Intune and catalog waits for a running action before it deletes old versions, and says that they go first.
  - Send assignments' comparison notes "nothing to change" as sent only for apps still as they were compared.
  - Rename a group refuses a name that belongs to another group than the one opened; release clean-up of all versions refuses an app with a version in pilot.
  - Home: hiding Getting started no longer hides "Not connected" and missing permissions, and a line says how to show it again; put-aside items stay put aside after a failed read from Intune and when only counts change; "Nothing new - N put aside" instead of "All good"; more than five newer versions are one item; "ready to promote" / "ready for the next ring".
  - App menu: Read from Intune and Fill in details moved to a "Catalog" section (not "More" inside More); on an app's page, what its head already has isn't repeated.
  - Back on an app's page also after the browser's own Back/Forward, and from Devices and Platform scripts.
  - Updates: the column "Source" (Winget, Store, Microsoft 365 Apps, Custom installer) and "Managed updates" (On/Off).
  - Devices: the list is read again on each visit; first page after a reload no longer says "not connected"; clearer counts.
  - Wording: "Send assignments" and "no assignments" everywhere; notifications' Clear and Mark all read explained.

## 2.48.7

- **GUI review with realistic data at 2000, 1440 and 1000 pixels** - what looked squeezed, cut off or uneven:
  - Apps: the list fits its width again - the next-step buttons were off-screen to the right (names capped shorter, Sent items as wide as their text, two next steps stacked, long versions wrap).
  - Updates: headings may wrap, names get more room; on narrower windows the Updates column is left out and a release shows its current stage only. The actions column has one clean dividing line, and a lone button lines up with the others.
  - An app's page: the overview uses the full width in roomier columns, without a flat white box; Versions' tables are as wide as their content; its stage looks as in the list; links look like links.
  - An empty log takes one line instead of a 200-pixel black area (Checks, Groups, Release).
  - Groups: the group list grows on wide windows, long group names no longer break over three lines; Apps in the catalog gives the names more room.
  - Devices: a narrower device list on smaller windows, the apps table gets the room; the inventory labels are one width.
  - Home: the buttons in Needs attention are one width; the shortcuts sit side by side.
  - Checks: the area label is left-aligned and medium width like every other label.
  - Dialogs: footers reach the right edge; disabled buttons look the same everywhere; the editor and other wide dialogs get more room on wide windows (group names were cut); Send assignments shows group names whole.
  - Settings: fields are as wide as useful, not the whole page; "Install time" has the same arrow as every list.

## 2.48.6

- **Send assignments clears a left-over "Changes to send"**: when its comparison finds that Intune already has an app's assignments - nothing to change - that is noted as sent, so the app no longer shows "Changes to send: its groups". Before, only an actual send noted it, and with several apps selected (or a group renamed before 2.48.5) the note stayed although nothing differed.

## 2.48.5

- **"-" instead of "nobody yet"**: an app without assignments shows a plain dash in the Assignments column, Updates' Devices on it and Add apps' summary - like every other empty cell. Pointing at it says why.
- **Needs attention over the full width** on Home; the shortcuts are under it.
- **Pick a group shows the names in full**: in Put the device in which group? (and every other pick list without a type label) the names had only a narrow column and broke after a few letters.
- **Send cards beside a running step's log**: with a step's log open at the bottom right (Standard groups, Package), the Send assignments / Send to Intune cards sit to its left at the bottom - not floating over the side panel in the middle of the page.
- **Renaming a group keeps the apps in step with Intune**: Rename on the Groups page renamed the group in Entra ID and in every catalog app - but what was last sent kept the old name, so those apps showed "Changes to send: its groups" although Intune (which assigns by the group's ID) already had the renamed group. What was sent now follows the rename too.
- **Layout sweep - what else overlapped or squeezed**:
  - Home at 801-900px: the per-app buttons sat on top of the status label.
  - Updates: the release timeline (Pilot > Ring 1 > Everyone) spilled into the Available column; the sticky actions cell lost the row stripe.
  - The notifications list was hidden under the run tray, send cards and minimized windows.
  - Minimized-window chips covered the run tray's Close button, and a maximized dialog's footer.
  - Send cards went into the wrong dialog when a step's log opened over another dialog, and floated mid-page on narrow windows.
  - Apps > Only in Intune: the rows filled every column (they stopped after Stage); Add to catalog is in the next-step column.
  - Editor on narrow windows: package file names got their room back.
  - An app's Devices tab: device and sign-in names break between words, not after every few letters.

## 2.48.4

- **The log is open everywhere**: Checks, Send to Intune and Read from Intune showed theirs folded away, every other step open. Now each shows it the same way - always there, "The log appears here when it runs" until it does.
- **Device details in their own column**: on an app's Devices tab, Intune's detail for a device's state (for example why it is pending) has a Details column of its own instead of a line under the state - and its empty codes like "E0" aren't shown.

## 2.48.3

- **winget search on the server finds every package**: packages without a short name (moniker) - language packages like `Mozilla.Firefox.de` and many others - weren't found by Add apps' winget search in the server version.
- **What Intune gets opens in a card**: in Send to Intune it is a link that shows the install and uninstall commands, detection and groups in a card on hover (click keeps it open) - the list stays one line per app.
- **No language choice in Recommended any more**: Firefox, Firefox ESR and Thunderbird are added as they are. A language package is still one step away: search winget for it (for example `Mozilla.Firefox.de`), or change the Winget ID in the editor.

## 2.48.2

- **A calmer table**: labels and buttons have columns of their own, and the buttons there are one size.
  - Updates: the app's name stands alone; Type (Winget, Custom package, Store, Microsoft 365), Updates (Managed or Not managed), Failed and Notes (detection ignores version, download gone, own release rule, released automatically) are columns; every button, Assignments included, is in the actions column at the right.
  - Apps: the stage is a label only; its next step (Assignments, Prepare deployment, Send to Intune...) is a column of its own at the right.
- **Sorting**: Updates sorts by any column header, by name until another is chosen (it was by what to do first - the tiles and Home show that). Apps sorts by its headers as before, by name by default.
- **Back goes where you came from**: an app's page opened from Updates (the failed count, a name), Home or a device goes back there - its button says where ("← Updates").
- **Devices lists every device**: the page shows every Windows device in Intune at once; typing narrows the list by the device's name, its user's name or sign-in name - anywhere in it, not only the start. With more devices than are read (6000), a search asks Intune too.
- **Home, one item per app**: failed installs, a newer version, a release ready to go on or on hold - each app is its own item, with its own button (See why, Release 1.2..., Promote...). Any item can be put aside with ✕ once seen; it comes back when what it says changes (a new failure, another version), and "N put aside - show" brings them back by hand.
- **Getting started can be hidden**: Hide in its heading; Ctrl+K, "Show Getting started", brings it back.
- **Notifications can be cleared**: Clear empties the list; new ones still come in.
- **A shorter, clearer app menu**: grouped as App, Send to Intune, Versions, Assignments, More and Remove. What the selected apps have nothing for isn't listed (Intune actions for apps not in Intune, Release for apps without managed updates, Get new installer when no winget package is watched, Prepare deployment when nothing is missing); what could apply after a step is still there, greyed out with the reason.
- **Delete from Intune and catalog takes the older versions too**: an app's superseded and rolled-back versions in Intune are deleted first, then the app - it no longer stops with "still has versions in Intune". Only a version in pilot stops it (withdraw or promote it first), and the question says so.

## 2.48.1

- **Calmer install bars**: no red and green. Installed is a quiet blue, failed a muted orange in hatching - a pair colour-blind eyes tell apart too. Pending is hatched grey, not installed plain grey; the "1 failed" text takes the same orange.
- **"detection ignores version" is a quiet note**: grey outline, no bright colour, with space before it. Not shown for Microsoft 365 Apps or apps without a version any more, and Microsoft 365 Apps isn't called a custom package.
- **Buttons only where they can do something**:
  - Updates: "Release X..." (with its version) only when there is a newer version it can really release - not for one held back, without groups, or with a detection that ignores versions. "Update older devices..." only where a group can update them (its detection compares the version).
  - More menu: Prepare deployment only when something is missing (the app page hides it then), Get new installer only when winget has something newer, Release new version only when winget offers a newer one.
  - Updates' More: Get new installers only when an app watches winget; compliance report and download check greyed out, with the reason, when no app has managed updates.
- **Tooltips say where a release goes**: the pilot groups first (by name), or all its assigned groups at once when no pilot groups are set - in Updates, the More menu, the editor, the app page, Home and the version column. The release timeline shows no Pilot stage when there are none.
- **One wording for one action**: "Turn on managed updates..." (its tooltip says on or off), "Send assignments" instead of "Send groups", "Devices..." instead of "Install status...", "Pin winget's newest version", "Send to Intune" / "Build and send to Intune", Promote and Withdraw explained the same on every page.
- **Home**: releases ready for the next ring get a "Next ring" button; actions that open a question end in "..."; the hint labels read "X: why on hold" and "X: failed devices".
- Fixes:
  - The app page's Versions tab counted a device on 4.8.1.0 as current against 4.8.1.610 (the Updates page said older). Very long version parts no longer break the version key.
  - The nightly run no longer fills an older-version group for an app whose detection doesn't compare the version (Intune couldn't update those devices); it says why. The device page's Bring up to date leaves such apps out and compares with the same version as Updates.
  - A Firefox or Thunderbird language package added from Recommended now counts as that app (it was offered again).
  - Release and Release all stop when an own package's scripts couldn't be set to the new version, instead of building the old one.
  - The "not on every device" tile lists only apps with managed updates, like its figure.
  - A failed language lookup in Add apps is tried again; the mouse's back/forward button no longer goes two steps where the browser steps by itself.
  - Changing an app's name on devices reads its older devices again instead of using the last read for 10 minutes.
  - The app-name example in the Versions tab is generic.

## 2.48.0

- **Intune's own words**: "Who gets it" is now **Assignments** everywhere (list column, editor tab, side panel, Add apps, Updates, guides), as in the Intune portal. "Make ready" is now **Prepare deployment**: it creates the standard groups and then sends the app to Intune, so the name says both.

## 2.47.2

- **Language choice for Firefox and Thunderbird in Recommended**: winget has a package per language (for example `Mozilla.Firefox.de`), and the default one is English (US). Add apps now offers the languages winget really has, read live and never fixed in the code, and preselects the browser's language when winget has it.
- **Detection without a version is shown**: an own package whose detection rule doesn't compare a version (a file or script that only checks that it is there) carries "detection ignores version" in Updates. Intune can't tell its versions apart, so it can't have managed updates, and devices on an older version count as installed.
- **"Update to …" only when there is one**: Updates no longer shows a bare "Update..." button for an app nobody gets yet when no newer version is there.
- **Managed updates on only where it works**: the button is no longer offered for such packages. Before, it asked and then changed nothing. The question no longer mentions winget for packages, and a skip says why.

## 2.47.1

- **Install bars without optical illusions**: no colour touches another, so none is judged against its neighbour. Each part stands on its own with a neutral gap around it, which removes the simultaneous contrast that made the same red look different beside amber or green. There are only two hues: green for installed and red for failed. Pending is grey hatching and not installed is plain grey, so the parts are told apart by pattern as well, which helps with colour blindness too.

## 2.47.0

- **Updates shows every app in Intune**: not only those with managed updates. Each row shows its devices (Intune's install counts) and its installs on devices older than the version they should have, from Intune's inventory, whether Intune installed them or not. The version they should have is:
  - managed updates: the pinned version
  - own package: the catalog's version
  - winget app without managed updates: winget's newest

  Microsoft 365, Store apps and scripts with no version have none, and say so.

  An app without managed updates shows "not managed" and offers:
  - **Send** when a newer installer waits in its folder
  - **Update older devices...** to put the devices with an older version in a group that gets it
  - **Managed updates on...**

  Nothing is released for these apps automatically. The first tile filters to the apps with managed updates.
- **One rule for "the version devices should have"**: an app's page (Versions), the Updates list and "devices with an older version" now judge alike. For a winget app without managed updates, that is winget's newest, not the catalog's version from the day it was added.
- **Actions right on Home**: Needs attention offers the step for each app on its line, so it isn't a detour through Updates:
  - Release (or Update, or Send for an app without managed updates) for a newer version.
  - Promote for a release that is ready.
  - Why, or Failed, which opens the app's page with its devices for a release on hold or failed installs.

  Each one asks first, as from Updates. Up to three per line; the button to the page stays.
- **Counted as before**: the share of devices on the current version, the nightly trend, the monthly report and the compliance CSV stay with the apps that have managed updates (a pinned version). The others have no pinned version, so their "installed" says nothing about which version.
- **Install bars without the shimmer**: the failed part of the Installed bar is no longer red right beside blue. The colours are green installed, a softer red failed, amber pending and grey not installed, with a hairline between the parts.
- **Back and forward**: the mouse's back and forward buttons (and Alt+Left/Right) move between pages and an app's page. Back from an app's page goes to where it was opened from. With a dialog open, back or forward closes the dialog (as Escape would) and the page stays.

## 2.46.2

- **The nightly report covers every app in Intune**: the apps without managed updates are in it too. Nothing is released for them; the report only says:
  - Microsoft 365 Apps: Microsoft updates it on its channel.
  - A Store app: the Store updates it.
  - A winget app without a pinned version: it installs the newest anyway.
  - A script with no version: it installs the newest when it installs.
  - An own package (MSI, EXE): whether a newer installer waits in its folder, and how many installs on devices are older than its version, with the versions from Intune's inventory.

  These lines don't count as something to look at, raise no alert, and are only counted in the daily summary.
- **"To look at" means something to do**: the count on a run no longer includes the catalog backup, a possible clean-up or what was done (released, raised, promoted), only what needs a person.

## 2.46.1

- **The log stays after updating a group of older devices**: in "devices with an older version", Update the group (and Stop keeping it current) read the device list again when done and emptied the log with it, so what happened couldn't be read. The list is still read again, but the log now stays until the dialog is opened afresh.

## 2.46.0

- **What is on devices, for every app**: an app's page, Versions, now starts with **On devices (Intune's inventory)**. It lists every version Intune's inventory found and how many devices have each, compared with the version they should have:
  - With managed updates: its pinned version.
  - An own package (EXE, MSI, script with a version): the catalog's version. When a newer installer is already waiting in its folder, it says so.
  - A winget app without managed updates: winget's newest.
  - A script with no version (TeamViewer, downloaded at install): the versions as they are, without a verdict.

  Each version is marked current, older or newer. "15.60.3", "15.60.3.0" and "v15.60.3" count as one version, and a shorter version that matches (4.8.1 for 4.8.1.610) as the same. Text such as "Unknown" gets no verdict instead of a wrong one. Clicking a count lists those devices (name, user, last sync), and each one opens its page on Devices. This works for all apps, not only those with managed updates.
- **Microsoft 365 Apps** are matched under all their languages ("Microsoft 365 Apps for enterprise - en-us", "- de-de", ...). They are shown without a verdict, since Microsoft updates them on their channel. A Store app says the Store updates it.
- **Matched reliably, and adjustable**: only entries whose name is the app's count. "TeamViewer" also matches "TeamViewer 15" and "TeamViewer 15.60 (x64)", but not "TeamViewer Host" or "TeamViewer Meeting Add-in". Those are listed apart as not counted, so a wrong match is visible. When the inventory names the app differently, **Change...** sets its name on devices right there.

## 2.45.5

- **Find a device by its user**: the Devices page's search, and every place a device is picked (Test on a device, Put in a group), also finds devices by their primary user. Type the start of a sign-in name (`anna`), a whole one (`anna.muster@contoso.com`) or a display name (`Anna Muster`). Each result shows its user. Device names are still found by their start.

## 2.45.4

- **Groups by name in every question about them**: as Make ready already does, the questions before these actions name the groups instead of saying "the pilot groups" or "the catalog's groups":
  - Promote and Promote ready: the app's Required and Available groups.
  - Roll back: the groups that go back to the older version.
  - Next ring: the next ring's name and groups.
  - Release all: the pilot groups, or "there are no pilot groups".
  - Managed updates on: the pilot groups new versions go to.

## 2.45.3

- **Make ready names the groups**: before it does anything, Make ready lists each standard group by name, as Settings > Apps & defaults names them, e.g. `firefox-install` and `firefox-uninstall`. It also says whether each group is made new or is there already and used.

## 2.45.2

- **No "newer version" for apps that install the newest anyway**: a Winget app without managed updates installs winget's newest version every time. Its catalog version is only what was current when it was added, so it is never outdated. Updates no longer suggests "Turn on managed updates" for such apps (Google Chrome, for one). The filter "Newer version available" and Check winget's result count only apps with managed updates, and own packages watching winget.

## 2.45.1

- **Install counts on Updates read again**: two requests loading the Microsoft Graph module at the same moment (Updates reads several things at once) made the module's setup fail with "An item with the same key has already been added. Key: Alias". Updates then said the install counts couldn't be read and showed "of 0 devices". The module is now loaded by one request at a time for the whole server, and tried again on exactly that error.
- **"Older installs on devices", not "devices"**: the Updates tile counts catalog apps installed in an older version per app (Intune's inventory), so a device with three older apps counts three times. It was labelled "devices with an older version", which suggested more devices than the tenant has. The tooltip now says how it is counted.

## 2.45.0

- **Bring a device up to date**: the Devices page's button says how many of the device's catalog apps have an older version, e.g. **Bring up to date (3)...**. One step puts the device in their update groups. A device with nothing to update says Up to date.
- **Make ready for several apps**: with several apps selected, the side panel offers **Make ready (n)...** for those without groups of their own. It creates their standard groups and then sends them, showing first what it will do.
- **Release all includes own packages**: for an app with its own package, Release all builds the package from the installer in its folder (the version its detection checks included), then releases it in the same log.
- **Daily summary alert**: a new alert level, "a short summary after every run". It shows how many apps were raised, released, promoted, held or failed, then only the apps something happened to. It is sent by Teams or mail after every nightly run, quiet nights included. Fast-track runs during the day send only what needs a look, and the email is short too.
- **One look, also on the Devices page and an app's page**:
  - Both are now in the automatic screenshots and layout and accessibility checks.
  - The setup banner steps back on Devices, as on Checks and Groups.
  - An app's page shows its tab content without a box in a box, and so does the editor's tab pages.
  - Add apps' Microsoft 365 tab has the old and retired apps in a closed group (as in the editor), and its introduction is one line.
  - About keeps the server name in network paths (`\\server\share\…\folder`).
- **Screenshot comparison** (for development): `node code/tests/ui/CompareShots.mjs <before> <after> --diff <folder>` compares two screenshot runs pixel by pixel. It lists the pages that changed and writes a picture of each with the changes in red.
- **Full width**: an app's page shows its sections (Version, In Intune, Who gets it) in columns across the whole width instead of a narrow column, and Getting started on Home uses the whole card.
- **Steadier tests**: the server test of "a step left unfinished by the last run" has a temp folder of its own. Another test server running at the same time no longer takes the record first.

## 2.44.0

One look across the pages:
- **Toolbars in one order**: search, filters, count, then secondary actions, and the main action on the far right (Apps, Checks, Platform scripts). Platform scripts shows Edit, Run status and Delete only while a script is selected.
- **One main button per page**: Add apps is the main button on Home too. A main button that can't be used right now is plainly grey, not a faded blue.
- **Same card header everywhere**: Home's cards use the same title style as Settings', with no divider bar. Counts next to the search are muted text, not grey chips.
- **Empty states alike**: every page has an icon, a readable line length and one action. Platform scripts with no scripts shows no empty table header.
- **Messages no longer cover dialogs**: while a dialog is open, a message appears at the very top, above the dialog, instead of over its title or buttons.
- **Calmer details**:
  - Settings tabs no longer shift when one is chosen.
  - The big dialogs open at the same height.
  - Status lines in Settings are neutral text with a coloured dot, not green paragraphs.
  - About's links are links.
  - About's folder paths are shortened in the middle, with the full path in the tooltip and a copy button.
- **The setup banner isn't said twice**: on Checks and Groups, where the page itself asks for the connection, the banner steps back.
- **Add apps**: long app descriptions in Recommended are kept to two lines (the full text is in the tooltip). Who gets it is a proper field with Choose... beside it.
- **Microsoft 365 Apps**: the old and retired apps (Publisher, Skype for Business, InfoPath, SharePoint Designer, the old OneDrive) are in a closed group of their own.
- **Batch edit**: it starts with **+ Add a field to change** instead of every field. Only the fields added are shown and changed; unticking one takes it away again.
- **Home before setup**: Getting started comes first, at full width, without the summary line above it repeating it.

## 2.43.0

Updates as a work list:
- **What to do comes first**: the table lists releases on hold first, then ready releases, other releases, newer versions and failures. The rest follow by name.
- **Tiles that filter**: clicking "in release", "newer version available", the devices percentage or "devices with an older version" shows only those apps; clicking again shows all. Tiles at 0 are greyed out.
- **Row opens the app**: clicking an app's row (or its name) opens its page at Versions.
- **Release all / Promote ready**: one click releases every newer winget version, or promotes every release the rule says is ready. It asks first, then runs them one after another in one log. Apps nobody gets are raised in place. Versions that were withdrawn or rolled back before, or that the test tenant holds back, are left out. A release that was created but couldn't be given out counts as failed.
- **Update older devices...**: a row with devices on an older version (Intune's inventory) has the button directly.
- **Nobody yet: Who gets it...**: an app in Intune without groups shows the next step instead of "0 of 0".
- **Flat trend as one line**: when nothing moved in 30 days, the chart becomes "Steady at 100 % for the last 30 days" with Show the chart.
- **Managed updates suggested**: apps without managed updates that winget has a newer version of are listed, with **Turn on managed updates...**.

Automation and settings:
- **Apps nobody gets stay current by themselves**: the nightly run raises a winget app with managed updates that has no groups (and with no pilot groups set) to the newest version in place. It runs only inside the release window, only for a version winget can still download, and it is listed as "Raised in place" in the run (no alert). This is on by default and can be turned off in Settings > Updates.
- **Settings > Updates, shorter**: the pilot ring, the release rule and the automatic options stay visible. More rings, fast track, the release window, automatic withdraw and update groups move under **Advanced**, which opens by itself when a save is refused.

## 2.42.1

- **The Updates count matches the Updates view**: the number next to Updates (and the "Updates to do" filter) now counts only apps with managed updates, which are the ones Updates lists. Before, it also counted an app without managed updates that had a newer winget version, so it said 2 where Updates showed 1.

## 2.42.0

- **Updates is part of Apps**: Updates no longer has its own page in the menu. The Apps page has **All apps | Updates** next to its title. Updates shows the same rollout view as before (tiles, trend, every app's versions, Check winget, By device, devices with an older version) with the Apps tab still selected. A count on Updates shows how many apps have a newer version or a release in pilot.
- **On a phone** the switch replaces the page title, and an app's own page hides the switch.
- **Updates filters in the list**: the Apps filter has an Updates group: **Updates to do** (a newer version or a pilot to promote), Newer version available, In pilot, and Managed updates.

## 2.41.1

- **Install status, one row per device**: Intune reports a device once for the device and once per signed-in user, so the same PC showed twice ("Install Pending" without a user, "Failed" with one) and was counted as two devices. These rows are now merged, and the newer report's state wins. Two users on one shared PC still get two rows.
- **Microsoft 365 Apps errors explained**: the Office setup codes 17002, 17004 and 17006 now say what happened (for example, "Office was open, Intune tries again") instead of suggesting a return code. Codes like "E0" in the report's version column are no longer shown as a version.
- **Raise an app nobody gets to the new version**: a winget app with managed updates that has no groups at all, no pilot groups and no running pilot used to stop at "the new version would go to nobody". Release new version now offers **Update to new version**: the same app in Intune gets the new version, install command and detection. Nothing new is created and nothing is superseded. Once the app has groups, new versions go through a release as before.
- **Second next step as its own button**: "Make ready..." and "Standard groups..." are buttons next to the first step again, not behind an arrow, on every screen width.
- **Consistent corners and type**: boxes use 6px corners, controls 4px, tags 3px. Only dots, badges and progress bars are round, so chips and notes are no longer fully rounded. Page titles, dialog titles and headings follow the scale, and there are no more half-pixel font sizes or odd gaps.

## 2.41.0

- **One design scale**: status pills come in three widths (short, medium, long) instead of a dozen. Headings use four sizes: page title, panel or dialog title, section, and label. Small buttons use two heights. Cards and the side panel share one padding. App states on the device page and the app page always use the same colours (installed, failed, waiting, other).
- **Split button for the next step**: when an app has two next steps in the list, the second one sits behind the arrow of the first instead of being a second button. It is now reachable on narrow screens too.
- **Name of standard groups moved**: the setting is now in Settings > Apps & defaults and is saved with the defaults. Saving the release rule no longer changes it.

## 2.40.2

- **The side panel, tidier**:
  - Its stage, why, next step and release stages sit together in one card, in the stage's colour.
  - Its facts come under three small headings: Version, In Intune, Who gets it.
  - The App ID is in its own box, with smaller Copy ID / Open in Intune buttons.
  - Close is an ×, and the buttons at its foot share the width.
  - The app page's Overview looks the same.
- **Pick from a list, not type a name**: "Test an app here..." (Devices page) lists the catalog's apps, "Test on a device..." lists Intune's devices as you type, and "Put in a group..." lists the groups your apps use (or takes the name typed). Each shows what tells them apart, and arrows plus Enter pick.
- **Version in the list, as a list**: for a winget app, the pencil opens winget's versions (newest first) and the ones kept from earlier releases, as the side panel does, with "Other - type it..." at the end. An app with its own installer still has the field.

## 2.40.1

A sweep over everything since 2.38.120 (how the new parts work together), by three reviewers. Security: nothing found.
- **A dependency is never released as a new Intune app**, also with pilot groups set up. It was refused only without them, so the nightly run could release it to pilot, and the apps that depend on it kept naming the old one. "Update groups for every app" (nightly) leaves dependencies out as well.
- **The bell**: the nightly run's "not released" reasons no longer count as releases every night. Real releases, promotions and withdrawals are logged as done ([OK]) and counted. Escape on its list no longer also leaves an app's page.
- **Test on a device**:
  - The test group is found among the app's groups even after a rename or a changed name pattern. The Test tab no longer says "no test running" while the old group is still Required.
  - A running test's group doesn't count as the app's own group: Make ready, the stage and releases see an app that reaches one PC as one without groups.
  - It no longer says the app was sent when the Send window didn't open.
- **Which devices have it, in one place**: the install status dialog is gone. The list's Installed bar, the side panel ("Devices"), More > Install status and the Updates page open the app page's Devices tab, which now has the full summary and "Why installs fail".
- The app page:
  - A quick edit on its Overview shows at once.
  - Escape in the Devices filter empties it rather than leaving the page.
  - Make ready is off when nothing is missing.
  - The More menu leaves out what its head has and what is worded for several apps. Details, Make ready and Test on a device have their own section at the top of the More menu.
  - Device and user names wrap, dates don't, and State is the second column.
  - One colour per install state everywhere.
- **Devices page**:
  - More than 25 catalog apps on a device are all read; the rest stayed "…".
  - "Older versions..." opens Updates' By device dialog (now titled "Older versions on a device") for that device.
  - Other apps found on it are links to their page.
  - The device read's permissions are named right.
- The list's second next-step button shows only on windows wider than 1600 px (the list scrolled sideways at 1440). The Installed column says it is for wide windows. The Versions tab names every changed field.

## 2.40.0

- **An app's page**: everything about one app on one page, opened from the side panel (Details), More > Details..., or the command palette (an app's name; "Edit <app>" opens the editor). It has four tabs:
  - **Overview**: the side panel's facts and quick edits.
  - **Devices**: every device's install state from Intune, with errors explained, the most common errors and a filter.
  - **Versions**: its releases and the catalog's earlier versions, with History and restore.
  - **Test**: its test group and how the install went on each PC in it.

  Edit, Test on a device, Make ready and More are in its head.
- **Test on a device**: install an app on one PC first, through Intune, exactly as everyone will get it. No sandbox, so the server version (Docker) can do it too.
  - The PC goes into the app's test group, named by Settings' standard group name with "test" (e.g. intune-win-device-7-zip-test). That group becomes a Required group of the app, and its groups are sent. An app not in Intune yet is sent with it.
  - Its Test tab shows each PC in the group with Intune's state and error. "End the test" takes the group off the app again; the PCs keep what was installed.
  - Find it in the More menu, on the app's page, and on the Devices page ("Test an app here...").
- Sweep fixes in this release:
  - Test on a device says plainly when the app has other groups: they are sent with it and, for an app not in Intune yet, get it at the same time. Its group changes not sent yet are named too.
  - The Devices page takes only that device's row from Intune's report, by its ID. A throttled Intune leaves it unknown instead of reading every whole report.
  - The app page:
    - Its Overview looks like the side panel, without repeating the head.
    - Tables take their own height.
    - Back (or Escape) returns to the app's row.
    - The tabs know Home and End.
    - More opens at its button's right edge, without "Details".
    - A rename keeps the page open, and what is being typed isn't thrown away by a reload.
    - The hidden side panel isn't filled behind it.
    - A test group just made says so.
- **Devices**: the catalog apps for a device now also show what Intune itself reports for each on it: installed, failed with its error explained, pending, or not reported yet. The inventory says only whether the app was found.

## 2.39.0

Usability and modernising:
- **Make ready**: what an app still needs, in one go. Its standard groups (install, uninstall) when it has none, then Send to Intune with them (the package built first when needed), or the settings and groups Intune doesn't have yet. It says what it will do first. Find it in the More menu (several apps at once), as the next step of "Ready - no groups" / "In Intune - no groups", and in the command palette.
- **Installed** in the Apps list: a small bar and the count of devices that have it, with the failed in red. It is read from Intune at most every 10 minutes, and clicking it opens the app's install status, device by device. It sorts too, failed first, and can be turned off with the list's columns.
- **Devices** page: find a PC by the start of its name (searched as you type). It shows the PC's primary user, system and last sync; the groups it is in (each opens on the Groups page); the catalog apps those groups give it, with what Intune's inventory finds of each (up to date, older, not found, still there for an uninstall); and the other catalog apps found on it. "Put in a group..." adds it to one.
- **Notifications**: a bell at the top counts what failed or needs a look, and releases (released, promoted, withdrawn, rolled back), the nightly run's too. The list opens under it; what you have seen is kept in this browser.
- **Command palette** (Ctrl+K) does more: find a device, open any group, "Make ready <app>", "Standard groups for <app>", the Devices page.
- **Undo** right after saving an app in the editor: the toast's Undo puts back the copy kept before that save.
- **Version in the list**: a pencil beside an app's version changes it there (Enter saves, Escape cancels). It follows the side panel's rules: not for managed updates in Intune, and a script app's marker follows.
- **Dependencies** in the editor: the whole chain under the list, what the ticked apps need in turn and which apps need this one, each marked in Intune or not.
- **Send to Intune**: a new app has "What Intune gets" folded under it: version, publisher, commands, detection, groups and dependencies, before anything is sent.
- **Add apps**: "Make standard groups for apps added without a group". New apps get their own groups right away (kept as you left it).
- The side panel shows the app's devices (installed, failed, pending; click for the status) and which apps need it.
- Sweep fixes in this release:
  - Clicking a device opened the old "apps on a device" dialog: both had the same function name, and the later script won. Two older clashes of the same kind are fixed too. The editor's command blocks wrote into the connection form's fields instead of the install and uninstall commands, and Ctrl+S in the code editor ran the Platform scripts page's save. A test now finds a function declared twice.
  - Undo:
    - It takes only the copy from that very save, never an older one.
    - It no longer says "changed nothing" for a change to managed updates and the like.
    - A script app's package scripts go back to the old version too.
  - Make ready: an app whose group couldn't be made is no longer sent, and it says which one.
  - Devices:
    - Opened after a reload, its search works.
    - Not connected, it says so in the middle of the page, with Set up the connection.
    - A device clicked after another shows that one, not the slower answer.
    - Only groups are listed, not directory roles.
    - "Put in a group" asks before it makes a new group for a name Entra ID doesn't have, and offers the closest one.
  - Installed:
    - Not readable, it says why instead of "…", and isn't asked again on every reload.
    - Turned back on, it loads.
    - It is left out below 1440 px, where the list scrolled sideways.
    - The counts are kept per tenant.
  - The bell's list is its own panel: Mark all read is a button again, focus moves into it, and the count is readable in dark mode.
  - The version field keeps focus on its row and saves once.
  - Add apps' standard-groups box spans the row, and the folded summary says it is on.
  - The palette lists Make ready and Standard groups only for apps that still need them.
  - Screen readers no longer read whole tables on the Devices page.
- Empty states with a way on: a search that matches nothing has "Show all apps", and a group without members has "Find people or devices".

## 2.38.133

Sweep after 2.38.132:
- Standard groups and update groups: an app name longer than 40 characters is shortened with a short hash of the whole name. Cut at 40, "Microsoft Visual C++ 2015-2022 Redistributable (x64)" and "(x86)" got the same groups - one group for both apps, and an uninstall for one uninstalled the other.
- Standard groups from the editor: closed (or opened on another app) while the groups were made, the editor isn't saved any more - it saved edits that were thrown away, or put the groups on the other app. The groups go to the app's record in the catalog instead.
- Renamed and changed in the same save (an app never sent from here): the other changes show as changes to send too - only the name did.
- Add members: when Intune can't be read (permission, throttled), devices no longer all say "Not in Intune" - the primary user is left out, and a note says why.
- Add members: the list of what was found is no longer cut off - in Standard groups it takes its room in the dialog (only "14 found" showed, the rows were under the dialog's edge); on the Groups page it lies over the page, below the search or above it when there is more room there. Tab out of it closes it; screen readers get it as a combo box.
- Groups: the bar beside the group list keeps the group at least 520 px wide (it could be squeezed to 324 px, its buttons off the side); its handle is easier to see and shows when focused; screen readers get its values from the start.
- Apps: a dependency's Who gets it says "with <app>" instead of "nobody yet". On a narrower window the list's second next-step button (Standard groups...) is left out - the rows were wider than the window.
- The dialogs' reserved log room is smaller on a low window (at most a quarter of its height) - Script and Batch edit scrolled before anything ran.
- Smaller things: "Not in this tenant" no longer cut off on the Groups page; Standard groups' role labels fit them; "N found." ends with a dot; a wrong name pattern in Settings is outlined in red; the update-groups checkbox sits under its field's hint.
- A dependency with managed updates and no groups of its own: Release says how to update it (managed updates off, then Replace package) - a release would be a new Intune app, and the apps that depend on it would still name the old one. The nightly run holds it with that reason instead of failing every night.

## 2.38.132

- Send to Intune: a dependency that isn't in Intune yet is sent with the app, first ("Sent first - X depends on it"). It was left out - the app went to Intune without it, and Intune installed the app with nothing it needs. An app already sent that way gets it once the dependency is in Intune and its settings are sent again.
- Editor, Dependencies: a ticked app that isn't in Intune yet is said under the list - for a new app, Send to Intune sends it first; for one already in Intune, send it first and then this app's settings again (Intune links a dependency only once it has it).
- Apps: an app other apps depend on is "Ready - dependency" with Send to Intune (it needs no group: Intune installs it with them), and "In Intune - dependency" once there - not "no groups".
- Standard groups showed no groups in its table: its table had the id of another dialog's (Suggestions), so its rows went there. Every id in the page is now checked to be used once.
- Add members (the Groups page and Standard groups): what is found drops down under the search, over the page - the log and To add below no longer move. Each match shows its kind and what tells it apart: a user's sign-in name; a device's system, its primary user in Intune and when it was last seen (two PCs of the same name, or one not in Intune, are told apart); a group. Click or Enter adds it, the arrow keys move through it, Escape closes it.
- Groups: the search and the members to add stay while the page reads the group again after a change.
- Groups: a bar between the group list and the group - drag it to make the list wider (long group names on one line), or narrower. Arrow keys move it too (Shift: in bigger steps); double-click puts it back. The width is kept in this browser.

## 2.38.131

- Standard groups: an app's own groups in one go - install (Required), uninstall (Uninstall), available (Available). The editor's Assignments has "Standard groups...", the More menu has it for several apps, and "Ready - no groups" / "In Intune - no groups" offer it beside "Who gets it...". The groups Entra ID doesn't have yet are made (as security groups, the Required one with the members you pick), then added to the app; for apps in Intune, their groups are sent after. Their names come from Settings > Updates, "Name of standard groups": {app}, {role} (install, uninstall, available) and {target} (device, user) - e.g. intune-win-{target}-{app}-{role} gives intune-win-device-pdf24-creator-install. The default is {app}-{role}.
- Groups, Add members: searched while you type, and a user is found by the start of the name, first or last name, sign-in name or mail - also "first last" either way round. Devices are found too (a device group's members are devices). It says how many were found, or how a user is found when nothing was.
- Groups: after Save (or Remove), the log stays - the page was read again and the log was hidden. The members are read again until Entra ID shows the change (it lags a few seconds), instead of the list without the new member.
- Groups: a group created a moment ago no longer shows "Members couldn't be read: NotFound" - Entra ID still copies it; the page says so and looks again.

## 2.38.130

- Groups: an app assigned to the group but not in Intune yet has "Send to Intune..." in its row (its package is built first when it needs one).
- Apps: "In Intune - no groups" and "Ready - no groups" have their next step too: "Who gets it..." opens the editor there. Sending would change nothing - there are no groups to send.
- A dialog's empty log no longer shows the red edge of a run that failed before.
- A new group is made with its members in the same call (up to 20) - By device, Put in group, the group manager. They went in one by one after it, and each first failed while Entra ID was still copying the new group ("does not exist", tried again 5 s later). Should Entra ID refuse the group with them, it is made without, and they are added one by one as before.

## 2.38.129

- Send to Intune (and the export and import dialogs): the progress bar's room is kept from the start - shown when sending began, it pushed the table and the buttons down.
- The dialogs' logs (Release new version, By device, Put in group, Groups, Batch edit, CSV import, Platform scripts) have their room from the start, at one height, with a grey line until they run - shown when the action began, each pushed the buttons down and grew with every line. Buttons that end as "Done" keep their width.
- Withdraw: the pilot's own supersedence of the current version is taken off before it is deleted - Intune refuses to delete an app that has one (400 Bad Request), so it stayed in Intune, without groups, and Withdraw said it couldn't be deleted. Delete old versions takes such a left-behind release off the same way.

## 2.38.128

- Build and send: wherever a Build button is shown - the Apps list's next step, the side panel, the messages after adding an app or changing its version, the code editor - "Build and send" is beside it: the package is built, then Send to Intune opens for it. One step instead of two.

## 2.38.127

- An action chosen in a row's "⋯" menu (Withdraw..., Roll back..., Next ring..., and every other one in such a menu) did nothing: taking the menu away fired its "focus left" event, which closed it a second time - that threw, and the action never ran.
- Renaming an app that is in Intune but was never sent from here (added from Intune, or last sent by an older version - nothing was known of what Intune has): the new name now shows as Changes to send ("Name: old -> new"). Intune still has the old name, so that much is known; the app's other settings count as Intune's.
- A package file saved in the code editor (Install.ps1, ...): the editor's file list behind it shows the new time and "Not built yet" at once - only reopening the app showed it.

## 2.38.126

- Add apps > Installer or package, a folder or .zip whose setup is Install.ps1: Uninstall.ps1 beside it becomes the uninstall command whatever its case (the server's file system tells Uninstall.ps1 from uninstall.ps1, and only the second was found), and Detect.ps1 / Detection.ps1 beside it becomes the detection rule ("The script Detect.ps1 from the folder"). An Install.ps1 that writes only into the signed-in user's profile (%APPDATA%, HKCU) installs as the user (Install context User) - as SYSTEM it went into SYSTEM's own profile.
- Add apps: Detected by offers every kind Intune has, as the editor's Detection tab - a script and an MSI product code as well as a file and a registry value.
- Renaming an app: what was last sent to Intune goes with it to its new name. It was kept under the old name, so nothing was known of the app any more - the new name (its name in Intune) didn't show as a change to send.
- Add apps: a folder's size was always "1 KB" (the files' sizes weren't added up).

## 2.38.125

- Release new version: an app with no Required or Available groups, and no pilot groups set, is refused before anything is made in Intune - the new version would have gone to nobody. It was made, superseding the current one, and then "giving it the app's groups" failed. The dialog says so as it opens.
- Release new version: when the new version is in Intune but giving it its groups (or the pilot groups) fails, the reason stays in the dialog as well - the red message alone went after 8 seconds, before it could be read. Red messages stay 20 seconds now (or until closed); every one is in Settings > Activity too.

## 2.38.124

- Status labels in table columns are one width per column, whatever their text: Send to Intune (Waiting, Building package..., Done), New installers from winget, By device, Platform scripts and their run status, a group's apps (assignment, Intune), the install status and Checks. A status that changes no longer makes the column jump, and the labels line up; a longer text is cut short with ... and shown whole on hover. The same for the labels at the start of a list line - Home's to-do list, Health, the PowerShell modules, and the nightly run's report, whose label now comes first so they line up (it sat after each app's name). "Waiting for the action running now, then building its package..." is "Waiting its turn", the why under it. Small tags after a name ("Store", "in Intune", "pilot 1.2") stay as wide as their text.

## 2.38.123

- Settings > Updates: "Put devices with an older version in an update group for every app (nightly run)". Each night, every app with managed updates that has no update group yet gets one: made (named as Name of new update groups says), Required for the app, with every device that has an older version in it - devices that have the app without being in one of its groups too (installed by hand, or once Available). Devices up to date come out again, as in every update group. A group of that name that is in Entra ID already but wasn't made for the app isn't taken by itself ("Left as it is" in the report). The new groups are sent to Intune together at the end of the run. Off unless switched on.
- Server version: a winget search that finds nothing said "You cannot call a method on a null-valued expression" (and left the last search's rows under it). It says winget found nothing now, and an error clears the rows.

## 2.38.122

- By device: the result labels are left-aligned, like the rest of the table.
- Diagnostics (Settings): its report has the Copy button as well, like every other log.

## 2.38.121

- Putting a device in a group that was only just made: Entra ID can show a new group a while before it takes members into it. The tries waited 3 seconds each, three times - too short, and the device was left out while the step said "Group ready" (By device showed the app as done and sent its group). The tries now wait longer each time (5, 10, 15, 20, 30 seconds - about 1.5 minutes in all), and a device that still couldn't be put in fails the step: By device says the app wasn't done and why, and its group isn't sent.
- Intune throttling while By device reads an app's inventory: tried again after 20, 40 and 60 seconds before it gives up (the Graph module's own tries were over within seconds). Throttled reads say "Intune is busy right now (too many requests) - try again in a few minutes." instead of Intune's answer in several JSON blocks (that goes to the app's log).
- By device: an app Intune already reports as up to date on the device shows "Up to date already" in grey, not "Not done" in red. The result labels are all one width; a long group name is cut short with ... (the whole text on hover).

## 2.38.120

Fixes from a bug, security and usability sweep of 2.38.116-2.38.119.

- By device: a device put in an update group before the app's list of older devices had it isn't taken out again by the next nightly run (or Update the group) as "no longer older" - it is kept for three days while the list catches up. Before, the run could take it out before Intune had updated it.
- By device: a device Intune's install status already reports as up to date is left out even when the app's list doesn't have it yet. Declining "Use it" for an existing group now says so in the log; a step that ran isn't written to the log twice. The log is announced to screen readers; the ticks aren't read out.
- winget's kept versions: writing only the packages just asked over the file - a Check winget on a few apps put this server's older versions back over the nightly run's newer ones. "Winget last checked" is the time every app was asked, not one package. A file that can't be read is started again (it stopped every later save) and said once. Written aside and swapped in, so the server and the nightly run can't half-write it.
- The nightly run releases only a version winget gave on that run - not one kept from an earlier ask when winget can't be asked now.
- Updates: the counts' time is the time they were read (while Intune throttles, the earlier one - not now). "Winget last checked at 03:02" in 24-hour time like the counts, and only when an app uses winget. The page note is announced to screen readers.
- The trend chart redraws with new points that came while its page was hidden.

## 2.38.119

- winget's newest versions are kept (in the catalog's `.integrity` folder, `winget-latest.json`). The nightly run and Run now are processes of their own: what they asked of winget never reached the Updates page or the Apps list, and a restarted server had no winget versions at all, so nothing looked newer until someone clicked Check winget for new versions.
- The nightly run asks winget about every app's package now (Winget apps and the packages own ones watch), not only the managed ones with nothing in release - the lists show the morning's versions. Only the managed ones still count as failed when winget can't be asked.
- Updates says when winget was last asked ("winget checked 03:02").

## 2.38.118

- Updates: the trend chart no longer turns huge now and then. It was drawn at a guessed width while the page was still hidden and then stretched to the full width, text and height with it. It now waits until the page shows, draws at the real width, redraws when the window changes size and is never stretched up.

## 2.38.117

- **Fixed: By device refused a device "No device has an older version ... among the ones chosen".** Intune keeps two
  views of its inventory. By device reads the device's own (PDF24 Creator 11.35.0 on it); the update group checked the
  app's list of devices with an older version, which Intune refreshes apart and later. A device chosen in By device is
  now put in the group even when that list doesn't have it yet. A device Intune says already has the current version
  installed is still left out.
- **By device says why an app wasn't done:** in the log under the table, and on the row's "Not done" label on hover.
  Before, a refused app had nothing in the log.
- **By device: the apps that are up to date have a green tick.**

## 2.38.116

Intune throttles its app inventory (HTTP 429 "TooManyRequests"). The Updates page then waited for minutes, and the
nightly run left an update group as it was ("Too many retries performed").

- **The inventory is read less often.** One app's devices with an older version, and its install status, are read
  at most every 10 minutes. The older-version dialog, putting devices in a group and the nightly run share that read.
  Before, each read it again.
- **The nightly run paces itself.** It waits a few seconds between the apps' update groups. When Intune throttles, it
  waits 45 seconds and tries once more. If Intune still throttles, the report says **Intune busy** and the next run
  tries again; it no longer counts as failed.
- **Batched Graph calls wait when Intune asks them to (Retry-After)** before trying a throttled request again.
- **The Updates page while Intune throttles:** after 20 seconds it says that Intune answers slowly instead of looking
  stuck. When the counts or the inventory can't be read because of throttling, it shows the ones read last, with their
  time.

## 2.38.115

Fixes from a bug, security and usability review of 2.38.104 to 2.38.114.

- **Fixed: "Sent to Intune" times lost their time zone on the server version (PowerShell 7).** Reading `sent.json`
  turned them into dates. Written back, they became "12/01/2026 20:30:45": shown hours off, sorted wrong and the latest
  marked wrong.
- **The nightly drift fix sends the groups for "Notifications on the device differ" too.** Before, it reported the
  drift every night but didn't fix it.
- **"Use Intune's" (notifications) no longer leaves the app under "Changes to send"**, since Intune already has that
  value. "Changes to send" names the field "Notifications on the device" and shows its value in words.
- **By device:**
  - A device Intune already reports as installed is said as such. Before, it showed as put in the group.
  - A dialog closed and opened again during a run is left alone.
  - An app that is in its group but whose groups weren't sent shows "In <group> - groups not sent" instead of "Not
    done".
  - Close is hidden once Done is offered, and the dialog says to choose the device again for its other apps.
- **Checks reads a Win32 app's committed package** by Graph's cast to the Win32 type first, then by a filter. Some
  tenants refuse the plain read. A version in pilot whose upload didn't finish says to withdraw it and release again.
- **Notifications values are checked case-sensitively.** "HIDEALL" in a catalog file was taken and sent to Intune.
- **Who gets it:**
  - The count leaves out excluded groups (an app with only an exclusion said "1 group").
  - Screen readers hear the count.
  - **Edit groups** opens the editor at the groups.
  - The Filter and Notifications rows have no dot, so they don't look like roles.
- **Sent to Intune:**
  - Each item has a name for screen readers, and the faint dash has more contrast.
  - The column hides on windows narrower than 1400 pixels, where it made the list scroll sideways.
- **Shorter error text for 0x87D30065.** It is one line in the install status table; the retry steps are numbered.
- **Smaller fixes:**
  - The older-version dialog's "can be put in a group" count leaves out devices that have the version installed
    already, and their label is shorter ("installed - inventory behind").
  - Terms are aligned ("Required installs", "Who gets it"), and version numbers are gone from tooltips.

## 2.38.114

- **The App ID shows on hover over the app's name only.** It was on the whole row, so it also showed over the groups'
  card and every other cell.
- **"Who gets it" without the dotted underline.** The count turns the accent colour on hover instead.
- **Softer stage labels.** A faint fill instead of an outline, and the state dots are toned towards grey; "needs a
  look" no longer has an orange outline.

## 2.38.113

- **Apps: "Who gets it" shows every group on hover.** Pointing at "4 groups" opens a card with the groups by role:
  Required, Available, Uninstall and Excluded, each with a coloured dot. It also shows the assignment filter and the
  notifications on the device. Intune's own targets such as [All users] are in italics, and the app's update group has
  a dashed outline. Click to keep it open, Esc closes it, and Enter opens it from the keyboard. **Edit groups** opens
  the editor at the groups.

## 2.38.112

- **Stage labels are all one width in the Apps list**, wide enough for long versions such as "In Intune R7.7 SP00
  MS 6". A label that is still longer ends in "..." and shows in full on hover.
- **"Sent to Intune" lines up row under row.** Package, settings and groups each take the same width. A date from
  another year shows as month and year ("Oct 2025"); the day is in the tooltip.

## 2.38.111

- **Calmer stage labels in the Apps list.** Instead of a column of green and orange blocks, each stage is a quiet
  outline in the text colour, with its state as a small dot: green in Intune, orange to look at, blue in pilot, grey a
  draft. Hovering still says why.
- **"Sent to Intune" shows all three at once, compactly.** The package, settings and groups each have a small icon
  with when they were last sent (a time for today, otherwise the date). The latest stands out, and one not recorded yet
  shows a faint dash. Hover for the full time.

## 2.38.110

- **Update groups empty out a day or two sooner.** A device came out of an app's update group only once Intune's
  inventory showed the new version, and the inventory is refreshed about once a day, often later. Now Intune's install
  status counts too: when it says the current version is installed on a device, the nightly run takes the device out
  of the group, and it isn't put in again.
  - Only for apps with managed updates. Their detection checks the version, and each version is an Intune app of its
    own, so "Installed" means the current version. For other apps "Installed" may only mean that the app is there; the
    inventory still decides.
  - The older-version dialog shows such devices as **installed - inventory not updated yet**, and they can't be ticked.

## 2.38.109

- **Notifications on the device apply to every Required install.** Settings > Updates "Notifications on the device"
  (Show all / Only restarts / Hide all) was used only for releases (pilot, promote, rollback). Send groups, By device
  and the older-version groups sent Intune's default. Now every Required assignment of a Win32 app gets it. It stays
  Show all unless you change it, so nothing changes by itself.
- **An app can choose its own** in the editor (Groups, under the assignment filter): As in Settings / Show all / Only
  restarts / Hide all. Hide all suits an agent or a script the user never opens. Available installs (Company Portal)
  always show everything. The side panel says which applies.
- **Sent with the groups.** A changed setting shows the app under "Changes to send". Send groups sets it on Intune's
  Required assignments, also on those that stay as they are, and keeps their other settings (a release's deadline,
  restart grace period). The preview lists it.
- **Checks: "Notifications on the device differ"** when Intune's Required assignments show something else than the
  catalog says, for example after a change in the Intune portal. **Send groups** puts the catalog's on them. **Use
  Intune's** keeps Intune's as the app's own setting, when Intune has one value on all of them.

## 2.38.108

- **Devices with an older version: "in the group" has room next to the device's name.** Its spacing was set inline,
  which the page's security policy doesn't allow - it sat right against the name.
- **The way to retry a failed install now is described exactly** (0x87D30065, 0x87D1041C): under the user's ID in
  `Win32Apps`, the key `<app ID>_<number>` (the last try) and the key under `GRS` that holds the app's ID (the 24-hour
  wait). 2.38.107 named only "the app's key", which isn't enough.

## 2.38.107

- **Updates > By device sends the groups of all apps together, at the end.** Before, it sent each app's groups as soon
  as the device was in that app's group. Every send makes Intune notify the device. A device checked in six times in
  four minutes, Intune answered "429 - too many requests", and the device's agent gave up on two apps with 0x87D30065.
  It doesn't try those again for 24 hours. Now the device goes into every group first, then one send covers all the
  apps, so the device gets one or two notifications instead of one per app.
- **0x87D30065 is explained correctly.** Most often it is Intune throttling the device (429) after many changes for it
  within minutes - not a broken or unfinished package, as 2.38.105 and 2.38.106 said first. The explanation now says
  so, that the next try comes about 24 hours later (a Sync doesn't make it sooner), and how to retry now: delete the
  app's key under `HKLM\SOFTWARE\Microsoft\IntuneManagementExtension\Win32Apps` on the device and restart the
  Microsoft Intune Management Extension service.
  - The same correction for "not detected after install" with managed updates (0x87D1041C).
  - Checks' "Package not complete in Intune" (2.38.106) stays: an upload that didn't finish (the app closed during it)
    gives the same error, but it wasn't the cause here.

## 2.38.106

- **Checks: a package whose upload didn't finish in Intune.** Intune then gives devices nothing to download: they
  fail with 0x87D30065 ("Failed to retrieve content information") before anything is downloaded, while other apps on
  the same device install fine. Checks reads each Win32 app's state in Intune and reports **Package not complete in
  Intune**, for the app and for a version in pilot, with **Replace package** to upload it again. A package Intune is
  still processing is said as such.
- **0x87D30065 is explained more precisely:** not a broken package. When other apps installed on the same device at
  the same time, it is this app's package in Intune, not the network.
- **Apps: a "Sent to Intune" column.** It says what was last sent to Intune from here, and when - the package, its
  settings or its groups. Hover for all three. The side panel lists them too. Sends before this version weren't timed,
  so the column fills in as apps are sent. It can be turned off under Columns; it is hidden on narrow windows and next
  to the side panel.

## 2.38.105

- **Install errors 0x87D30065 and 0x87D300C9 are explained.** Before, they only said "an error of the Intune Management
  Extension".
  - 0x87D30065 (-2016214939, "Failed to retrieve content information"): the agent couldn't get the package's content
    information from Intune, so nothing was downloaded or installed. It mostly passes by itself, as Intune can take a
    while to offer a package that was just uploaded or replaced. If it stays, check that the upload finished and that
    the device reaches Intune's download addresses.
  - 0x87D300C9: the downloaded package couldn't be unpacked - usually too little disk space.

## 2.38.104

- **Updates > By device: the button says Done when it is through.** Before, the list was read again and the button
  offered the same run once more ("Put PC-0042 in 7 groups"), as the inventory shows the new version only after the
  update. Now each app's row says how it went - **In <group>** or **Not done - see the log** - and **Done** closes the
  dialog. Choosing another device starts over.
- **No red error for a device that is in the group already.** It was added again, and Graph's refusal ("One or more
  added object references already exist") showed in the log as a failure. Only devices not in the group yet are added.

## 2.38.103

Fixes from a bug, security and usability review of 2.38.97 to 2.38.102.

- **Fixed: By device made an app's existing update group one the devices stay in.** A group made before the naming in
  Settings changed (for example under the old built-in name) was taken for a shared group: By device marked it so, and
  devices put in it were never taken out again once up to date. The app's own update group is now the one kept for it,
  whatever its name; the older-version dialog tells them apart the same way.
- **Fixed: putting a device in a group the app is Required for forgot the app's own update group.** The devices kept in
  it were then never taken out. Now the device is only added to that group; the update group stays as it was.
- **Fixed: one- and two-part versions were taken for the current one.** Notepad++ lists itself as "8.6", and 8.6
  counted as 8.6.1. Only a version with three parts or more counts as the same release (TreeSize's 4.8.1 for 4.8.1.610).
- **By device asks before it uses a group already in Entra ID** that isn't the app's yet, as the older-version dialog
  does. With the new default naming, a group of the same name was taken over without asking.
- **By device: a filter for the device list.** Type part of a name or user. When Intune has more devices than the list
  holds, it says so. The device list is locked while devices are put in groups, choosing another device no longer
  shows the previous device's title and button meanwhile, and a slow answer for a device chosen before is dropped.
- **"Put PC-0042 in 2 groups" counts groups,** not apps - two apps in one group is one group.
- **Remove the group leaves a shared group alone.** A group the devices belong in, or one another app uses, is no
  longer deleted: it stays on the app and in Entra ID, and is only no longer kept current. The button then says
  **Stop keeping it current**. When removing fails, **Put them in the group** works again.
- **Unticking "Assign ... as Required" stays unticked** while you type a group name.
- **The older-version dialog starts unsorted** for every app, instead of with the order of the app before.
- **Settings > Updates: the name of new update groups is checked as you type,** with the same rule as Save; the field has
  its own heading, and its hint is read with it by screen readers.
- **A packages folder that can't be read completely** (a path too long for Windows PowerShell 5.1) no longer stops the
  pre-send check and Send; it says so instead. A package built without a list of its files no longer keeps the list of
  the build before.
- **The nightly run's report** says when an update group's chosen devices are up to date while others aren't ticked -
  before, it said no device had an older version.
- **Script changes:** a blank line more at the end of a script counts as a change.
- **CSV export:** a cell starting with = + - or @ is saved as text, so Excel doesn't run it as a formula.
- Small things: one wording ("last sync") in By device, the drop zone in Add apps no longer lists the file types twice.

## 2.38.102

- **Updates > By device: choose the device from a list.** The dialog lists the Windows devices in Intune, sorted by
  name, with their user and last sync; no more typing and searching. Opening the dialog again starts clean, without
  the previous device's text.
- **Settings > Updates: name of new update groups.** New update groups are named after a pattern you set; `{app}`
  becomes the app's name. The default is `{app}-update` (7-Zip gives `7-zip-update`); put your own scheme around it,
  e.g. `sg-{app}-update`. Existing groups keep their names.
- The app and its tests no longer use names from one particular company as examples.

## 2.38.101

- **Updates > By device: one device's apps that can be updated.** Type the start of a device name (for example
  PC-0042) and pick the device (2.38.102: chosen from a list); its user and last sync help you pick the right one.
  - It lists its catalog apps that have an older version, from Intune's inventory of apps on that device: what it has
    and what the catalog has. The apps that are up to date are listed below, folded.
  - Tick the apps to update and choose a group for each. The default is the app's update group. You can also pick a
    group the app is already Required for; then it says the device gets every other app of that group too, and stays
    in it.
  - **Put PC-0042 in … groups** adds the device to each group, one app after another, and sends an app's groups when
    one was newly assigned.
  - An update group made this way holds only the devices put in it, so the nightly run doesn't fill it with every
    other device. An existing group keeps its mode. Once the device has the new version, the nightly run takes it
    out of an update group again.
  - Only apps the device has are listed. Apps it is missing are not shown.

## 2.38.100

- **Devices with an older version: sort by any column.** Click a column head (Device, User, Version, Last sync, In
  Entra ID) to sort; click it again to turn the order round. Versions sort as versions, so 1.10 comes after 1.9. The
  ticks stay as they are.
- **Remove the group once every device is up to date.** When no device reports an older version any more (the
  inventory read completely), the dialog says so and shows **Remove the group**. It asks first, then:
  - takes the group off the app's Required groups;
  - sends the app's groups to Intune;
  - deletes the group in Entra ID.

  The nightly run then no longer keeps a group for the app. You can also keep the group: the next version can use it
  again, because the nightly run fills it by itself. Nothing is removed while a device still has an older version, or
  when the group still has a member (one added by hand).
- **Put the devices in a group the app is already Required for.** Under the group name, the dialog offers the app's
  own Required groups (for example its standard group) next to a group of its own.
  - It says plainly that the devices then get every other app assigned to that group too.
  - The devices stay in such a group once they are up to date. Taken out, they would lose those apps. You can untick
    that.
  - No assignment is needed: the app is Required for the group already.
- **Fixed: devices that were in the group before counted as added here.** When they were up to date, the nightly run
  took them out of a group they belonged in. Now only devices this put in the group are ever taken out.

## 2.38.99

- **"Build the package again" now catches every change to an app's files.** Before, it only compared times: a file
  newer than the package. That missed:
  - a file replaced by an older copy, for example a vendor installer copied in Explorer, which keeps its own date;
  - a file deleted, or renamed;
  - a file changed while the package was being built.

  The tool now keeps, next to each package, the list of the files it was built from: name, size and time. Any
  difference counts as a change: a file added, removed, renamed, or changed in size or time. The side panel, Send to
  Intune and the pre-send check say which files changed. Packages built before this version keep the old time check
  until they are built again.
- **The stage labels in the Apps list are the same width** in narrower windows and with the side panel open too.
  Before, each label was as wide as its words.
- **Devices with an older version: put only some of them in the group, for a test.**
  - Each device now has a tick box, and the header box ticks or unticks all of them. The button says how many go in.
  - With only some ticked, the group holds just those. The nightly run takes out the ones that are up to date, but
    adds no others, and its report says how many were left out.
  - To add the rest later, open the dialog again: the devices already in the group are marked "in the group", and you
    tick more. Ticking all of them puts the group back to normal, and the nightly run adds new devices with an older
    version by itself again.
- **Add apps says where a script with files of its own goes.**
  - The tab "Installer (MSI / EXE)" is now **Installer or package**. Its drop area says it also takes a folder or .zip
    with Install.ps1 and the files it needs (a driver, a config).
  - **PowerShell script** says so too, with a link to that tab. That tab is for a script alone; files that go with
    it (like a printer driver) need a package.
- **The same space between words and their list or field everywhere (14 px).** "Setup file" in Add apps had none.
  The others had 8 px, and "Start from" and the upload review's "Setup file" were made wider just before.

## 2.38.98

- **Update scripts shows what changes before it changes anything.** For the starter set's script apps (the clean-up
  apps, TeamViewer, desktop defaults), **Update scripts** opens a comparison first. It shows Install.ps1,
  Uninstall.ps1 and the detection script as they are now against the ones this version ships:
  - removed lines in red and added lines in green, with line numbers and three unchanged lines around each change;
  - longer unchanged parts summed up ("12 unchanged lines");
  - a file without changes says so and stays closed.

  **Update scripts** there takes them; **Cancel** leaves everything as it is.

## 2.38.97

- **Fixed: a device with the current version could be counted as having an older one.**
  - Windows' list of programs, and so Intune's inventory, often shows a shorter version than winget. TreeSize Free
    4.8.1.610 is listed as "4.8.1".
  - "Devices on older versions" counted "4.8.1" as older than 4.8.1.610. It also put such devices in the group for
    devices with an older version.
  - A version whose parts all match the start of the current version now counts as the same version. "4.8.0" and
    "4.8.1.500" still count as older.
  - The version shown for a device is the one Intune's inventory reports, so it can be shorter than the catalog's
    version.

## 2.38.96

Fixes from a bug, security and usability review of 2.38.86 to 2.38.95.

- **The nightly run replaces a pilot version that winget no longer offers more carefully (2.38.89).**
  - The pilot is replaced only when its download was gone at an earlier run too. A link that failed once (a vendor's
    server, a manifest being changed) no longer withdraws a pilot. The first run says it will replace it at the next
    one if it is still gone.
  - A download is checked with GET too when HEAD answers "not found". Some servers answer 404 to HEAD and still serve
    the file.
  - The new version's download must work before the pilot is withdrawn. Before, a refusal after the withdraw left the
    app with no pilot.
  - Without pilot groups nothing is replaced by itself, because the new version would go straight to everyone,
    untested. The report says so.
  - If winget can't be asked, that is reported as a failure, not as "nothing newer".
  - A pilot that isn't replaced now tells you what to do: withdraw it, or release a version by hand.
- **Deleting old versions never deletes the app's current or pilot release.** An App ID set by hand to one of the
  app's old releases would otherwise have been deleted from Intune by the nightly run. This matters more now that
  clean-up is on by default.
- **Group for devices with an older version: no device is taken out when Intune couldn't be read.** A device read
  that was refused (401/403: a token that ran out, a missing permission) counted as read. Still-outdated devices lost
  their Entra ID and the nightly run took them out of the group. Now nothing is taken out that night, and the report
  says why. A read that is cut short no longer reports an empty reason ("nothing taken out this time: .").
- **After a rollback, settings sent to the newer version are no longer counted as on the older one.** "Changes to
  send" could hide a setting that the version rolled back to never got. The groups are recorded as before.
- **The build queue (2.38.94) no longer starts a second round.** Two Builds clicked while another action ran started
  two rounds. The second emptied the log and said "Packaged: ." for nothing.
- **An action that waited for another one now shows its own title in the progress window.** For example, Retire now
  shows its title instead of "Package", and a line in the log separates the two. The message when an action waits
  names it, and says that reloading the page drops it.
- **Devices with an older version:**
  - The button is off while the job waits or runs. A second click used to queue a second job and a second send.
  - The log says when it waits.
  - The dialog is no longer opened again after you closed it.
  - You get one message, not an error followed by a success.
- **Send to Intune** shows "Waiting for the action running now" while an app waits, instead of "Running".
- **The 0x87D1041C advice (2.38.90) is more accurate.** Sign in as the user who has the per-user copy: it shows only
  in that user's Settings > Apps. Intune retries within about a day; Sync in Company Portal is faster.
- **Clean-up: a program's own quiet switch replaces the usual ones (2.38.91).** WebAdvisor with "/S /s" could show its
  survey again.

## 2.38.95

- **Fixed: More in the side panel did nothing when several apps were selected.** It opened the actions menu and the
  same click closed it again. It now opens the menu under the button, as it does for one app.

## 2.38.94

- **Build now queues.** Clicking Build on one app, then on another while the first is building, used to do this:
  - the second build was refused ("Another action is still running");
  - the progress window was emptied and showed the second app, while the first went on building;
  - the list reloaded after the first build alone.

  Now every Build clicked meanwhile is queued, once per app, and builds in order. The progress window keeps its log and
  says what comes next. The list reloads once after the last build, and one message says what was built and what
  failed. This applies to Build in the list, the More menu, the ready checklist and the script editor.
- **Steps with several parts no longer stop halfway when another action runs.** Between two of their parts, another
  action (a queued build or send) could start, and the next part was then refused. These are Release new version,
  Promote and the other release steps, Send to Intune (build, send, groups), Read from Intune, Retire, Delete groups
  and the group for devices with an older version. Each part now waits for the running action, and says so.
- **A second action no longer takes over the window of a running one.** It waits its turn instead.

## 2.38.93

- **Fixed: after a new version was promoted (or rolled back), changing the app's groups showed no "Changes to send".**
  - Promoting moves the app to a new Intune app (the new version). What was last sent was recorded for the old Intune
    app, so it no longer counted. Without that record, nothing could be compared, and a group added in the side panel
    or the editor showed no change in the Apps list. Jabra Direct showed this.
  - The app's own earlier versions now count as the same app. Promoting and rolling back also record the groups they
    gave the new Intune app as sent.
  - This also applies to apps promoted before this version: a group added since now shows "Changes to send". Send
    groups once and it is gone.

- **Deleting older superseded versions from Intune is now on by default.**
  - This applies to new installations, and to ones whose update settings were never saved.
  - After each update, the version before stays in Intune without assignments. Without clean-up, these collected:
    every update of every app left one more.
  - The nightly run deletes all but the newest superseded version, which stays for rollback. Deleting one uninstalls
    nothing on devices.
  - If you saved Settings > Updates before, your choice stays. To turn it on, tick "Delete older superseded versions
    from Intune, keeping one for rollback" and save.

## 2.38.91

- **McAfee WebAdvisor is now removed by "Remove preinstalled vendor apps" (HP and Lenovo).**
  - Its uninstaller ignores /S: it shows a survey ("we would miss you") and waits for an answer. As SYSTEM nobody
    sees it, so it hung until the time limit every run, and WebAdvisor stayed.
  - It is now started with its own quiet switch /s, which removes it without a window (tested on a device).
  - The clean-up list can give a program its own quiet switch for such cases.
  - In the Apps list, click **Update scripts** on the HP and Lenovo clean-up apps, then **Send to Intune**.

## 2.38.90

- **"Not detected after install" now names the most likely cause for winget apps with managed updates.**
  - Intune reports error 0x87D1041C when the installer finished but the app wasn't detected afterwards.
  - With a winget app this is most often an older copy installed for the user only, or with another installer type.
    winget leaves it, or installs next to it, and Windows still lists the old version.
  - The install status now says so: look on the device for a second entry of the app and uninstall it. Intune then
    installs the pinned version at the next check-in.
  - Other apps keep the general explanation (check the detection rule).

## 2.38.89

- **A version in pilot that winget no longer offers is now replaced by itself.**
  - The nightly run already replaced a pinned version that everyone has once winget dropped it (2.38.37). A version
    in pilot was left alone: new pilot devices couldn't install it, and the pilot waited for ever.
  - Now the nightly run withdraws that pilot version and releases winget's newest version to the pilot groups in its
    place. It does this even with automatic release off or outside the release window. The new version still goes
    through the pilot, never straight to everyone.
  - Nothing is replaced when winget has nothing newer, when the newest version was withdrawn or rolled back before, or
    when a test tenant gates releases and hasn't approved a newer one. The report then says why.

## 2.38.88

- **The Uninstall.ps1 the app writes for an installer now waits until the app is really gone.**
  - Inno Setup's and NSIS's uninstallers start a copy of themselves from the temp folder and return at once.
  - Before, Intune's detection ran right after, still found the app, and counted the uninstall as failed, although it
    finished a moment later. This happened with APM System2.
  - The script now waits up to five minutes for the app to leave Windows' list of programs, and says so when it is
    still there.
  - A restart the uninstaller asks for (exit codes 3010 and 1641) is passed on at once.
  - This applies to installers added from now on. An app's existing Uninstall.ps1 stays as it is, including one you
    wrote yourself.

## 2.38.87

- **Devices with an older version: they can now be put in a group.**
  - Intune's inventory lists each device with only its name. The user, last sync and Entra device ID came back empty:
    every device showed "In Entra ID: no" and a last sync of 2001-01-01, so none could go in a group.
  - Each device's details are now read from Intune on their own.
  - A device that never synced shows no date.
- **A release that no device has now says so instead of "waiting" for ever.** A version in pilot was shown as
  "waiting", with "0 installed, 0 failed - in pilot for 1 of 3 days", in two cases:
  - it was never assigned to the pilot groups;
  - there are no pilot groups and no device has it.

  It would never have moved on. The Updates page now marks it **Ready** and explains why: Promote gives it to everyone
  (the app's groups), or set pilot groups first. With "Promote automatically when ready" on, the nightly run promotes
  it, as a release does by itself when there are no pilot groups.

## 2.38.86

- **Windows desktop defaults keeps TeamViewer's shortcuts on the desktop.**
  - The TeamViewer and TeamViewer QuickSupport shortcuts stay. Every other shortcut on the shared desktop still goes.
  - The list of shortcuts to keep (`$keepOnDesktop`) is at the top of that part of the script.
  - Apps already added show "Newer scripts". **Update scripts** and then **Send to Intune** bring the change to the
    devices.
  - PCs that already ran the script keep what they have. To run it again there, raise `$SettingsVersion`.

## 2.38.85

A sweep of everything since 2.38.60, covering security, logic and usability.

- **Groups for devices with an older version: only what the app added is taken out.**
  - Before, every device in the group that wasn't on an old version was removed, every night. That included a shared
    group picked by its name, and devices whose lookup failed that night.
  - The app now remembers the devices it put in the group and only ever takes those out. It takes nothing out when
    Intune's inventory or Entra ID couldn't be read completely.
  - A group that already exists in Entra ID is used only after you confirm. Two groups with the same name are refused.
  - When a device can't be taken out, the step fails instead of saying it was.
  - Renaming the group or the app keeps its group current. Before, the nightly run made a new group under the old name.
  - The nightly report shows "Group updated" for these groups. A group whose app was removed is reported, not dropped
    silently.
- **Clean-up apps only remove a program's own folder by hand.**
  - Lenovo AI Now's folder could have been a vendor folder such as `C:\Program Files\Lenovo`, with Vantage and System
    Update in it.
  - A folder is now removed only when it is named like the program and no other installed program uses it.
  - Paths with `..` are refused, links inside the folder aren't followed, and processes are stopped only in the
    program's own folder.
  - A program's quiet uninstall command now gets the time limit from the list and is waited for. NSIS and Electron
    uninstallers are handled as on the other path.
- **Library import never takes a built package.** An `.intunewin` in an import .zip was sent to Intune as it was. It is
  now dropped, and the package is built from the files.
- **"Newer scripts" only for apps from the starter set.**
  - An app you packaged yourself and named "TeamViewer" was offered **Update scripts**, which would have replaced its
    scripts.
  - Update scripts now keeps the app's notes.
  - The pill is orange when the scripts were changed here.
- **Usability:**
  - Devices with an older version:
    - a failed read no longer shows the last list;
    - it says how many devices can go into a group;
    - the button names that number;
    - when the app isn't in Intune yet, the assignment says it is sent with the app;
    - versions and dates stay on one line.
  - Group suggestions and help popups move with a window's scrolling middle instead of being cut off.
  - Package files: two files whose names differ only in capitals are no longer both marked Setup. The file name stays
    whole and the folder is shortened. "Use as setup" stays on one line.
  - Add apps keeps its tabs on one line.
  - "Send to Intune" is offered after adding only when connected.
  - Batch edit opens on its first checkbox.
  - A few labels and texts are clearer.
- **Windows desktop defaults** logs a user's registry file that couldn't be closed again, and skips one that is a link.

## 2.38.84

- **Updates: devices with an older version are listed and can be updated.** The count in "Devices on older versions"
  opens them. Intune's inventory shows each device with its version, user and last sync, whether Intune installed it
  or someone did by hand. You can also export the list as CSV.
  - **Put them in the group** adds them to a group. The suggested name follows the naming set in
    Settings, e.g. `7-zip-update`. The group is made when it isn't there yet.
  - With **Assign ... as Required** ticked, the group is added to the app's Required groups and sent to Intune, so
    Intune updates those devices.
  - **The group is kept current.** The nightly run adds devices that report an older version and takes out the ones
    that are up to date. Users and devices added to it by hand stay.
  - Said where it matters:
    - devices that aren't in Entra ID can't be put in a group;
    - an app without managed updates may only detect that it is installed, so Intune wouldn't update it;
    - an app not in Intune yet must be sent first.
  - Needs `DeviceManagementManagedDevices.Read.All`, `Device.Read.All` and `Group.ReadWrite.All`.
- **Opening a window puts the cursor in its first field,** not on a scrollable list above it.

## 2.38.83

- **Fixed: an app removed and added again showed the old app's "Changes to send".** What was last sent is kept by the
  app's name. A new app with the same name (TeamViewer QuickSupport, re-created) showed the old one's groups as still
  in Intune, although the new Intune app never had them.
  - Removing an app from the catalog now forgets what was sent for it.
  - What is sent now also records which Intune app it went to. An app linked to another Intune app no longer compares
    against what the old one got.
  - Records from before this version don't know their App ID: an app that still shows the wrong groups loses them
    with one **Send groups**.

## 2.38.82

- **Fixed: every app showed "Changes to send" after 2.38.79.** The two fields that record which starter set script app
  an app came from were counted as settings Intune gets, but they are never sent. They no longer count, and they are
  no longer listed in the change history either.
- **Fixed: Microsoft 365 Apps could show "Changes to send" after 2.38.81.** Sends before 2.38.81 recorded Visio among
  the apps left out. Visio is a product of its own now, so that entry is no longer a difference.

## 2.38.81

- **Microsoft 365 Apps can install Visio and Project.** The editor and Add apps > Microsoft 365 have a new "Also
  install" section with Visio and Project.
  - Each is sent to Intune as a product of its own, and each needs its own licence.
  - Before, "Visio" was a box among the apps of the suite. Ticking it installed nothing, because only Microsoft 365
    Apps was ever sent. The box is gone.
  - Read back from Intune and compared in Checks like the other settings.
  - To install Visio where the old box was ticked, tick Visio under "Also install" and send the app again.

## 2.38.80

- **The HP and Lenovo vendor clean-ups now find McAfee WebAdvisor under its newer name, "WebAdvisor by McAfee".**
  - Before, only "McAfee WebAdvisor" was matched, so the newer version was neither removed nor seen by the detection.
  - In the Apps list, click **Update scripts**, then **Send to Intune**. Devices then remove it on the next check.

## 2.38.79

- **Starter set script apps update with one click.** This covers the clean-up apps, TeamViewer, QuickSupport and
  Windows desktop defaults.
  - When a new version of the app ships newer scripts for one of them, the Apps list shows it as "Newer scripts", with
    **Update scripts**.
  - Update scripts puts in Install.ps1, Uninstall.ps1 and the detection rule as this version ships them. The old ones
    go to the Backups folder first.
  - The App ID, groups, settings and other files in its packages folder (a wallpaper, McAfee's tool) stay.
  - Send to Intune then builds the package and sends it. You no longer remove the app and add it again.
  - Scripts you changed in the app since adding it are noticed: you are told before they are replaced.
  - Apps added before this version are found by their name.
- **Every window scrolls inside itself.** Before, only the app editor did.
  - Its scrollbar is now under the ✕, not at the window's edge.
  - Its title and its buttons stay in view.
  - This also holds when a window is maximized, Add apps included.
  - Opening a window still puts the cursor in its first field.
- **Remove preinstalled vendor apps - HP also removes McAfee WebAdvisor.** The Lenovo one already did. Earlier HP
  apps get it through **Update scripts**.

## 2.38.78

- **Remove preinstalled vendor apps - Lenovo: Lenovo AI Now is removed.**
  - Its uninstaller ("Lenovo AINow Uninstall.exe", an Electron app) hung as SYSTEM until the 10-minute limit. Run
    with only /S, it starts itself again to ask for admin rights and waits for that forever.
  - An Electron app's uninstaller now runs with `/S /allusers`, in place.
  - AI Now gets 5 minutes. If it is still installed after that, it is removed by hand: its processes, its folder, its
    shortcuts and its entry in the list of programs. This only happens for programs the list marks for it, and only
    in a program folder of their own.
- **All clean-up apps remove the Store apps first, then the programs.** A program's uninstaller may wait on its Store
  part, such as AI Now's AINowContextWin11.
- **To use it:** take the new Install.ps1 and detection script from Add apps > Recommended (remove the app from the
  catalog and add it again), then Send to Intune.

## 2.38.77

Two new recommended script apps in the starter set (Add apps > Recommended).

### Windows desktop defaults (category "Windows set-up")

How a new PC looks at the first sign-in.

**Taskbar**
- Only File Explorer and Edge are pinned.
- Search shows as an icon.
- No Widgets, Task view, Chat or Copilot button.
- The taskbar is aligned left.

**Desktop**
- No shortcuts on the shared desktop. Edge doesn't put its shortcut back when it updates.
- This PC and the Recycle Bin are shown.

**Background and theme**
- Your picture as the background: `wallpaper.jpg` or `.png`, uploaded to the app's packages folder with "Upload
  another..." in the editor. Without one, the background is solid black.
- Dark mode for Windows and apps.

**Lock screen and suggestions**
- The lock screen has no Windows spotlight and no "fun facts, tips, tricks".
- No tips, suggestions, "finish setting up" pages, or apps Windows installs on its own.

**How it applies**
- These are defaults, not rules: they go into the default profile (everyone who signs in for the first time) and
  into the profiles already on the PC (after they sign in again). Each user can change them afterwards.
- The taskbar pins apply to new profiles only.
- Only Edge's desktop shortcut is held back by a policy.
- The lock screen picture needs Windows Enterprise or Education. On Pro the lock screen shows Windows' own picture,
  without spotlight.
- Detection: a version marker. Raising `$SettingsVersion` at the top of the script applies a changed script again.
- The log is `IntuneAppCatalog-WindowsDesktopDefaults.log` in the Intune Management Extension's log folder.

### Remove Windows extras (category "Clean-up")

Removes the Store apps Windows comes with that a work PC doesn't need, for every user and from the Windows image.

**Removed**
- Xbox and the Game Bar
- Solitaire
- Clipchamp, News, Weather, Tips, Get Help, Feedback Hub, To Do
- Teams (free)
- Mail and Calendar, and the new Outlook for Windows (Outlook comes with Microsoft 365)
- Maps, Movies & TV, Paint 3D
- Promoted apps: Spotify, Disney+, TikTok and others

**Kept**
- The Store and its parts
- Calculator, Photos, Notepad, Paint, Snipping Tool, Terminal, Camera, Sound Recorder, Clock
- Company Portal, Teams for work and school, Edge

If a feature update brings one back, the detection finds it and it is removed again.

## 2.38.76

- **Send to Intune builds a custom package itself.**
  - If an app has no .intunewin yet, or its files changed after the last build, Send to Intune builds the package
    first, in the same log, then sends it.
  - Before, the app was listed as "Not ready - build it with More > Package", or the old package was sent.
  - Replace package does the same.
  - The send list says "Builds its package first".
  - In the editor's ready list, an uploaded installer is enough; it no longer has to be packaged by hand first.
- **Editor: Detection is its own tab.**
  - The tabs are now App, Updates, Who gets it, Details, Install (the commands), Detection, Requirements.
  - Messages that point to the detection rule now name the Detection tab.

## 2.38.75

- **Scrollbars sit inside the window.**
  - Each scrollbar is a slim bar, with a gap to the edge and clear of the rounded corners.
  - A dialog's scrollbar used to sit at its very edge, further out than the close button.
  - The same look applies across the app, in light and dark, and in the dark logs. Firefox gets a thin bar in the
    same colours.
- **The app editor scrolls only its parts**, between the tabs and the buttons.
  - Its scrollbar sits inside the window, centred under the close button.
  - The title, tabs and buttons stay put.
  - The tabs, the parts and the buttons end on one line.

## 2.38.74

- **Checks compares the assignments again.**
  - A check of many apps could stop with "Collection was modified; enumeration operation may not execute." The
    assignments were then not compared ("see the log").
  - This happened when up to six apps signing in to Graph at the same moment tripped over each other inside the Graph
    module. It had nothing to do with the apps themselves.
  - Each one now signs in again a moment later, and a read that hits this is tried again.
  - If it still fails, the app is checked once more on its own. Reading Intune's app settings does the same.
- **Logs:** the ✓, ⚠ and ✕ marks no longer sit on the time at the start of a timed line.
- **Package files** (editor > App > Files in its packages folder) are a proper table.
  - Columns: name, size, when the file last changed, setup, Open, delete.
  - The summary says when the package was built and how many files changed after it.
  - A file changed after the build is in bold, marked "Not built yet": Intune's package doesn't have it until Build
    package.
  - Files whose names differ only in capitals are marked "Same name". Windows sees one file, as with uninstall.ps1 and
    Uninstall.ps1.
  - Subfolders are quieter than the file name.
- **Review of 2.38.73 (Installs from):**
  - The choice an app has now is always offered. Company Portal, in Intune as a Store app, had its chosen button
    hidden, so nothing showed as chosen.
  - An MSI line-of-business app offers Winget and Custom installer. Send to Intune makes a new Win32 app from it.
  - Linking an App ID (from the list or typed) takes the linked app's own Intune type: Store, Microsoft 365, MSI or
    Win32. Before, every link counted as a Win32 app.
  - Back on Winget, the detection made for winget folds to its one line again.
  - The Remove-from-catalog prompt says "custom installer" too.
- **The package check says plainly what a same-name pair means.** It names which file the commands run and which to
  delete, and where to delete it. Only files the commands name count; a name inside another, such as MyApp.msi for
  App.msi, does not.

## 2.38.73

- **Editor: Requirements is its own tab.**
  - Requirements, dependencies and supersedence moved out of Install & detection, onto the sixth tab, Requirements.
  - The fields show right away there; no line with Change to open first.
  - Install & detection now holds only the commands and the detection rule, and fits without scrolling.
- **The commands show every part.**
  - The fixed parts (PowerShell, Find winget, the uninstall) are always in view, greyed. They used to be folded into
    "3 fixed parts".
  - Install and Uninstall each have a heading.
- **Alignment:**
  - Every value in the commands starts on one line, also plain text such as "winget install --id" or "none".
  - The headings line up with the row labels.
- **Return codes:** shown as a compact list, with long codes such as -1978335135 now readable in full.
- **Installs from, for an app already in Intune, offers only what it can become.**
  - Intune can't change an app's type in place. A Windows app (Win32) shows Winget and Custom installer only; a Store
    app shows only the Store; Microsoft 365 Apps shows only itself.
  - Before, Microsoft 365 and the Store were offered and then refused with an error. The editor also stayed in
    Microsoft 365 mode, with its tabs gone.
  - Unlinking the App ID offers all choices again.
- **"Its own installer" is now "Custom installer" everywhere.**
  - This covers the editor's Installs from, the Apps list's Source column, menus, tooltips and messages.
  - An app's built .intunewin is a "custom package".
- **Switching Installs from back and forth gives you back what you had.**
  - Each choice keeps its own Winget ID, install and uninstall commands, and the detection made for winget.
  - Going from Winget to Custom installer no longer leaves the winget commands and detection in an app without a
    Winget ID.
  - Going back to Winget no longer leaves setup.exe, and the Winget ID is there again.
  - A choice not used before starts empty. A Winget app's commands and detection are then made from its ID when it is
    sent.
  - Managed updates, turned off by choosing the Store or Microsoft 365, come back with Winget or Custom installer.
  - The installer upload ("No installer yet - upload the .msi or .exe ...") shows only for Custom installer. It stayed
    on after switching back to Winget.

## 2.38.72

- **The uninstall command shows again in the editor for Winget apps** (Install & detection). All of its parts are
  fixed, so it sat folded under "3 fixed parts" and couldn't be seen. It is now its own line under Install, Version,
  For and Extra winget options: `winget uninstall --id <ID> -e --silent`. To change it, use Edit as text.

## 2.38.71

Sweep of 2.38.66–2.38.70, plus CI.

- **Security: the vendor check of downloaded files reads the certificate's organisation field by field.**
  - Before, a certificate whose subject held the vendor's name inside another field passed as the vendor. Example:
    `CN="x, O=TeamViewer GmbH", O=Someone`.
  - Now exactly one organisation must be there, and it must be exactly the vendor's.
  - This covers the TeamViewer and QuickSupport downloads, McAfee's removal tool and the packaging tool from
    Microsoft (IntuneWinAppUtil).
- **Uninstalling TeamViewer** stops only the installed app's own processes. A QuickSupport session running from a
  user's TEMP folder stays up.
- **TeamViewer and QuickSupport get 75 minutes to install, not 60.** Three download tries plus setup could take
  longer than the limit, so Intune reported a timeout instead of the script's own result.
- **Send cards:**
  - Replace package followed by another send no longer stops the queue (a script error).
  - Try again after a failure no longer leaves a "Not sent" message when the second try worked.
  - Try again started from Checks now also drops the finding.
  - A failed card is never hidden behind "+N waiting". The chip says what is hidden, e.g. "+2 waiting · +1 sent".
  - Among sent cards, the newest shows first.
- **Logs:**
  - An emptied log is hidden again; before, it was an empty black box. Its Copy button can no longer be reached
    with Tab.
  - A heading keeps its exact text, spaces and tabs included, for Copy.
  - Long logs stay fast: only the new lines are drawn. Activity with 3000 lines took about 37 ms per line and now
    takes 2 ms.
  - Screen readers read a mark once ("OK: done"), not as "check mark [OK] done".
- **Editor:**
  - Escape in a folded menu (Icon ▾, More ▾) closes the menu, not the editor.
  - The Version block offers "keeps itself up to date" too.
  - Picking Managed turns "updates itself" off for good. Before, it came back when managed updates were turned off
    later.
- **Layout:**
  - Send cards no longer cover a dialog's Save, Cancel and the ready chip, the Package window's Close, or the chips
    of minimized dialogs.
  - In narrower windows the cards stand in one column on the right.
  - A failed card's log is as tall as its text.
  - Log lines:
    - The Copy button no longer lets text show through.
    - A timed line that wraps continues under its text, not under the time.
    - Graph's request lines are grey also after a time.
  - History: Undo is on the row's own line.
  - Groups: "New group" is as tall as the scope list beside it.
  - Nightly run: Reload is a button like the others.
  - The ready chip is as tall as the footer buttons.
  - The starter set's header covers the rows scrolled under it.
- **Small dialogs** no longer maximize on a double-click on their title. They offer no Maximize button, so there was
  nothing to restore them with.
- **Delete from Intune and catalog:** the message for an app kept in the catalog now says that the delete in Intune,
  or saving its result, failed.
- **CI:**
  - The unit, lint and UI jobs have time limits, so a test that hangs fails within 20 minutes instead of six hours.
  - The release check compares the zip against every file git has for the app. Before, it used a list kept by hand,
    which missed the clean-up and download scripts.
  - The release image is built from the tests' layer cache, with the same weekly package refresh.
  - New weekly check (vendor-signatures, Tuesdays). It downloads the TeamViewer and QuickSupport installers,
    McAfee's removal tool and IntuneWinAppUtil, and runs the devices' own signature check on each. A vendor that
    renames itself on a new certificate shows up there first, not as a refused install on the devices.

## 2.38.70

- **The logs in the black boxes read like the rest of the app.** This covers Run, Send to Intune, Checks, Read from
  Intune, Activity in Settings and the send cards.
  - "=== Step ===" is a bold heading.
  - Rules of = and - are gone.
  - [OK], [WARN] and [ERROR] are a green ✓, an amber ⚠ and a red ✕.
  - Failed lines are tinted red.
  - Times and Graph's request lines are grey.
  - Blank lines don't pile up.
  - The text itself is unchanged: **Copy** (top right of each log) copies it as the step wrote it, for a ticket.
- **Packaging's log**, step by step:
  - A heading.
  - The packages folder and how many apps there are.
  - Per app, a heading with what it is and the .intunewin made.
  - One line at the end: "1 built, 0 failed, 0 skipped".
  - The console banner and the list of settings are gone.
- **Send to Intune's log** no longer starts with the TLS and Expect100 settings.

## 2.38.69

- **The send cards in the bottom right corner** (Send settings, Send groups, Replace package) look like the dialogs:
  - Each card has a status mark (waiting, a spinner while sending, ✓ sent, ! failed), what it sends and for which
    app, and a thin bar while it runs.
  - The log is folded away. A failed send opens it, with Try again under it.
  - A sent card folds to one line after a few seconds and goes by itself.
  - Several sends at once stand side by side, the newest on the left. At most three cards show (what runs or
    failed first); the rest wait as "+N waiting".
- **Minimized windows' chips** have the same look.
- **Editor:** "Its installer, packaged" in Ready to send has **Build package** right in the list, or goes to the
  upload button.
- **Smaller fixes:**
  - Promote says when no version is in pilot any more (it said "null").
  - Platform scripts has the same round Reload icon as the other pages.
  - The script app's "Start from" sits above its field like the others.
  - The installer drop zone no longer offers a folder twice.
  - The side panel shows the stage on its own line.
  - Updates uses one empty mark.

## 2.38.68

- **"Not connected" is said once:** one banner on the pages that need the connection, with Set up the connection.
  - Apps, Updates, Groups, Platform scripts and Checks no longer say it each in their own words.
  - Home and Settings don't show the banner.
  - A group that couldn't be checked for want of a connection says "Not checked", not an error.
- **Groups:**
  - One search row: the text, and which groups it looks in (catalog, missing, in Entra ID, all of Entra ID). Enter
    searches all of Entra ID.
  - New group sits beside the status.
  - An empty members list says why.
- **Settings > Nightly run:** three parts, each with its own heading and one row of buttons:
  - **Schedule**
  - **Run:** Plan only, Run now and Check health now.
  - **Reports**
- **Editor > Updates:** "Updates itself" is a choice of Install with ("The winget command - the app keeps itself up
  to date"), not a tick box beside it. One control says how a Winget app's versions reach devices.
- **History looks like Recent changes:** one line per change (when, where from, what), opened for its fields, with
  Undo inside.

## 2.38.67

- **The app editor, simplified.** It now has five parts:
  - **App:** name, where it installs from, ID, link to Intune, icon, and its own installer.
  - **Updates:** how new versions reach devices, the App version, and the release rule.
  - **Who gets it:** the assignments.
  - **Details:** what Intune and the Company Portal show.
  - **Install & detection:** commands, detection, requirements and dependencies.
- **Winget apps** have one control for how new versions reach devices ("Install with": managed updates, or the
  winget command), not also a "Managed updates" tick box. A version in pilot or kept as superseded is said under
  the choice.
- **A detection rule made for winget** folds to one line like none at all - nothing to set there.
- **"Ready to send?"** is a chip in the footer, on every part: what is still missing, with the list one click away
  and each item a link to its field.
- **History and Remove from catalog** are under More in the footer; Cancel and Save stand alone on the right.
- **The assignment filter** folds into one line under the groups, open when one is set. The list of groups used in
  the catalog is gone: the group boxes suggest them while you type.
- **Empty install and uninstall commands** say what goes there: for a Winget app they are made when it is sent.

### Editor fixes (review)

- **The icon's menu (From Intune, Find one, Remove) works in the editor.** It opened behind the dialog.
- **Arrow keys work in the footer's More menu.**
- **Focus returns to More** after History closes or a removal is cancelled.
- **A Winget app not sent yet shows its method** ("the winget command" or managed updates) - not "edited by hand".
- **A script app is no longer told to upload an .msi or .exe.**
- **A refused download address opens its field** on Updates.
- **The ready chip says "Still needs: ..."**, and its list opens under it.
- **A tab gives focus to its first visible field.**
- **Microsoft Store without an ID yet** shows only its own parts.
- **A refused save's error goes** once something is changed.
- **Wording:** the icon's menu is "Icon"; Publisher, Owner and Developer share one row on wide windows; the hints
  point to the controls that are there.

### The rest of the app (GUI review)

- **Settings:** every card's button is one primary "Save". On Connection, Save comes first and Test connection is
  a normal button.
- **Home:**
  - Getting started comes first on a narrow window while it is open.
  - The top line no longer repeats the Needs attention count.
  - The Reload button is gone (F5 does it).
- **Catalog menu:** the grid and Check winget are under All apps.
- **More menu:**
  - Batch edit is in the first section.
  - "Turn on/off managed updates..." says what it does.
- **Side panel:**
  - Close and More ▾ are named the same way for one app and for several.
  - "not pinned yet" is orange only for an app in Intune.
- **Read from Intune:**
  - It names the fields as the editor does, not by their keys.
  - Its buttons say "Keep catalog values" and "Take all from Intune".
- **Add groups:**
  - "No favourites yet" is said once, with how to add a group.
  - PSADT says Publisher.
- **Add apps:**
  - On a narrow window the tabs wrap, so every tab stays visible.
  - A failed winget search no longer says "results appear here".
- **File pickers** (CSV, Import library) are no longer cut off.
- **Command palette, grid and other dialogs:**
  - The palette's labels sit on their line.
  - The groups-and-apps grid has no striping.
  - Send groups has a framed table.
  - Small dialogs don't offer Maximize.
  - Apps worth adding focuses its first Add button.
  - The Source column option says it shows on wide windows.
- **Groups page:** on a narrower window the list stands above the group.

## 2.38.66

- **TeamViewer and TeamViewer QuickSupport in the starter set (recommended) are fetched from TeamViewer, not
  winget.**
  - **Why:** winget's manifests for them kept breaking (0x8A150011, "installer hash mismatch"), because TeamViewer
    replaces its files at the same address.
  - **How:** both are now script apps. When they install, they download the newest file from download.teamviewer.com
    and use it only when it is validly signed by TeamViewer.
  - **Safety:** the download goes into a folder only SYSTEM and Administrators can change.
  - **TeamViewer** installs silently for all users and updates itself afterwards, as set in its options.
  - **QuickSupport** is put in C:\Program Files\TeamViewer QuickSupport, with a shortcut in the Start menu and on
    the desktop.
  - **Uninstall** removes either one.
  - TeamViewer Host stays a Winget app.
- **More > Delete from Intune and catalog...**:
  - Deletes the selected apps from Intune first; apps that aren't in Intune yet skip this step.
  - Removes from the catalog only what is gone from Intune, with copies in Backups.
  - Not offered for apps that still have older versions in Intune (pilot, superseded); Retire is for those.
- **One word in the Apps list's Stage column:** "In Intune" (with its version) instead of "Released" for managed
  apps and "Deployed" for the others - both meant the same. How new versions come is in its tooltip.

## 2.38.65

- **Export and import apps** - to move a library to another instance, or one app with everything it has:
  - **Catalog > Export library...** writes every app into one .zip; **More > Export...** writes only the selected
    apps. The .zip holds each app's settings, groups (by name), icon, commands and detection, plus the files in its
    packages folder (installer, scripts, other files). The .intunewin is left out because the other instance builds
    it. The .zip is written in the background and saved in pieces. In Chrome and Edge you choose where it goes, and
    it is written straight to that file, however large.
  - **Catalog > Import library...** uploads the .zip and lists every app in it before anything changes:
    - A new app is added; it can be skipped.
    - An app already in the catalog is skipped unless you choose Replace. Replace moves its file and packages folder
      to Backups first and keeps its link to Intune.
    - An app that can't be added says why (a second Microsoft 365 Apps, a name that shares another app's folder, a
      damaged package path).
  - **Another tenant** (the default) leaves out what only means something in the tenant the apps came from: App
    IDs, releases, supersedence, and the package last uploaded. Send creates the apps there and finds the groups by
    name. **The same tenant** keeps the App IDs, but not one that another app in the catalog already has.
  - Nothing is sent to Intune. Imported own packages are built first (Build package), then sent.
  - Each .zip entry is checked as an upload is: no path out of its folder, no links, and only files under `apps/`
    are read as apps.
- **More > Replace package** says why it is greyed out, and it isn't listed for Winget, Store or Microsoft 365
  apps.

### Sweep (bugs, security, GUI)

- **Import, safety:**
  - Automatic release is turned off for every imported app; a person checks the app and sends it first.
  - The preview shows each app's groups by role, its install command and the App ID it would keep.
- **Import, robustness:**
  - Package files are unpacked into a folder of their own before the catalog is locked, and the lock is then
    held per app only. A large import blocked the catalog for minutes, and a send that finished meanwhile could
    not save its App ID.
  - An unpack that fails leaves the app and its folder as they were.
  - There must be room on the disk first.
  - A folder spelled with other capitals ("apm-system2") is exported, and on Replace it goes to Backups too.
- **Export:**
  - One export at a time, each in a temporary folder of its own.
  - Leftovers from a restart are removed.
- **Replace package:**
  - Refused while a version is in pilot; the built package is that version's.
  - After a release, the "newer than the one in Intune" flag no longer stays on.
- **Clean-up apps:**
  - McAfee's removal tool is downloaded and unpacked in a folder only SYSTEM and Administrators can change (under
    the Intune Management Extension's folder), not the shared temp folder.
  - It is used only when it is signed by McAfee itself.
  - Nothing running from Windows or Common Files is stopped.
- **Steps:** A saved step record may only name step files in the step folders, not any file of the app.
- **GUI:**
  - Selects in tables sit on the row's line, and the import choices are one width.
  - Progress bars span the whole width, with their text below.
  - The Catalog menu has section headings, and menus line up with their buttons.
  - The stage pills shrink when the side panel is open, so "Pin newest" fits.
  - Group labels in the side panel sit on the chips' line.
  - A file picker no longer looks like a focused text box.
  - The Add apps tabs fade at the edges on a narrow window.

## 2.38.64

- **Files that differ only in capitals in a packages folder are named**: on the server (Linux) "Uninstall.ps1" and
  "uninstall.ps1" are two files; on a PC they are one, and which one the device gets is chance. The check before
  sending (and the editor's package warnings) now say so - delete the one you don't use.
- **Replace package** (More menu, and the stage "New package to send" with managed updates): uploads the built package
  under the app as it is in Intune - same version, other files (a script added, a setting changed). With managed updates
  a send never uploaded a new package, so a command changed later ran against the old package on the devices (M-Files:
  "install.ps1" wasn't in it). Asked first; a new version still goes through Release new version.
- **Warned before sending**: the send plan now says when files changed after the package was built ("build it again"),
  and when the package in Intune is older than the built one and the send won't upload it (managed updates).
- **Install status explains more errors**: winget's "installer hash mismatch" (0x8A150011, shown by Intune as
  0x80070011 - the vendor replaced the file, TeamViewer QuickSupport), a script command whose script isn't in the
  package (0x80070000, from PowerShell's 0xFFFD0000), and exit code 5 from an Inno Setup installer (aborted).
- **The editor's package file list shows the real total size** - it said "1 KB" whatever the folder held.

## 2.38.63

- **Remove preinstalled vendor apps - Lenovo: McAfee's survey no longer comes up.** McAfee's suite (LiveSafe, Total
  Protection) has no quiet uninstaller - its own one asks "tell us why you uninstall McAfee" and waits. It is no longer
  started; the suite is removed by McAfee's removal tool (MCPR's mccleanup.exe), which now runs first. When its files
  aren't in the app's packages folder, the script fetches MCPR.exe from McAfee (download.mcafee.com), uses it only when
  validly signed by McAfee, lets it unpack, copies mccleanup.exe and stops it. Without either, the log says what to add. Apps added before: remove the clean-up app from the catalog and
  add it again from the starter set (its scripts are written when it is added).
- **Clean-up apps: uninstallers no longer hang on a running program.** Before an uninstaller starts, what runs from
  the program's folder (processes and services) is stopped - Lenovo AI Now's `Uninstall.exe /S` waited for it to be
  closed until the time limit. An NSIS uninstaller (`Uninstall.exe`) is run in place (`_?=`), so its end is waited for.

## 2.38.62

- **Reload unticks the apps**: the Apps list's Reload button (and F5) start from nothing selected - an action right
  after it no longer hits apps ticked before.

## 2.38.61

A sweep of everything since 2.38.42 - security, bugs, GUI and usability.

- **Packages folders: Clean up moved the wrong folder.** A folder made by hand ("Foo Bar") was turned into an app's
  folder name ("Foo-Bar") and that app's folder was moved instead. It now moves exactly the folder it listed. A folder
  an app's package is found in is no longer listed as unused, and removing an app leaves its folder when another app's
  package path points into it.
- **Removed apps' folders are kept 30 days from the move** - counted by the time in their name; a folder untouched
  for a month went at the next housekeeping.
- **Release steps from the page** take only the app and the step - the flow fields are the server's own (a request
  could skip the hold that keeps two changes of one app apart). Saved step records are only used when their files are
  in the app's folders.
- **Read from Intune** no longer marks excluded groups or the assignment filter as sent (Pull doesn't read them), nor
  settings it couldn't read (Microsoft 365's, relations). It notes what Intune has once for all apps, not per app.
- **Send to Intune while a send runs hidden** goes back to that send instead of starting a second one over it; the
  Working... chip opens a hidden send again instead of an empty tray.
- **Add groups** no longer warns that "G1, G2" is a missing group when two are chosen; with more than 5 apps it says
  how many instead of listing every name.
- **Clean-up apps:** 3 hours to run (Intune stopped them after 60 minutes), they wait up to 3 minutes for uninstallers
  that finish in the background, and "Remove preinstalled Office" removes only the Microsoft 365 Family/Personal trial
  and OneNote - not bought Office (Home & Student, Home & Business, Professional). Their texts say which PCs they are for.
- **Backups:** old ones go after the new one is written (with ICA_BACKUP_KEEP=1 a failed backup left none).
- **Wording and small fixes:** the packages folder is described as holding uploads (not "rebuildable, a scratch disk is
  fine"); new list filter "New package to send", "Package out of date" is now "Rebuild package"; the Package fact says
  "newer than the one in Intune"; "Winget package to watch" no longer shows for Winget apps; the list's "Managed updates"
  says it is for the Winget apps; the Apps list is read again after a failed ring step.

## 2.38.60

- **Settings > Packaging tidied**: the shared Winget package (init.intunewin) and the packages folders are parts of
  their own, each with its own button - "Clean up folders" no longer sits beside "Rebuild init.intunewin". The packages
  folders part always says how they stand ("Every folder belongs to an app in the catalog" when there's nothing to do).

## 2.38.59

- **Packages folders on the server (Linux) with other capitals**: "APM-System2" beside "apm-system2" are two folders
  there. Settings > Packaging's "folders no app uses" now lists the one the app doesn't use (it counted both as used),
  and an app takes the package from its own folder first - not one from the other spelling.
- **Renaming an app with other capitals only** ("apm system2" -> "APM System2"): its packages folder now follows on
  the server too. It stayed behind (the names counted as the same), the app no longer found its package, and an upload
  made a second folder.

## 2.38.58

- **Clean-up apps in the starter set** (Add apps > Starter set, category Clean-up): script apps that take what PCs
  come with off them, unattended, as SYSTEM - groups chosen as for any app.
  - **Remove preinstalled vendor apps - Lenovo**: McAfee (WebAdvisor and the suite), Lenovo Now, Lenovo AI Now, Lenovo
    Smart Meeting Components and Motorola Smart Connect. Lenovo Vantage and System Update stay. McAfee's suite needs
    McAfee's removal tool (MCPR, mccleanup.exe) in the app's packages folder.
  - **Remove preinstalled vendor apps - HP**: HP Wolf Security (Sure Click, Sure Sense, ...) and HP's add-ons (myHP,
    Connection Optimizer, Notifications, ...). HP Support Assistant and what keys, audio, docks and the BIOS need stay.
  - **Remove preinstalled Office**: the consumer Office (Microsoft 365 Family/Personal, Home & Student, ...) in every
    language, with Office's own uninstall commands. Microsoft 365 Apps for enterprise, Visio and Project stay.
  - Detected as "nothing of the list installed", so a PC that gets it back is cleaned again. Programs: MSI with
    msiexec /qn, else the vendor's quiet command, Inno Setup with /VERYSILENT, others /S - 10 minutes each at most.
    Store apps: for every user and from the image. A log in IntuneManagementExtension\Logs.

## 2.38.57

- **Add groups suggests Entra ID's groups**: the "Other group name" fields are group chip boxes now, with the same
  suggestions as the app editor - favourites, the catalog's groups and Entra ID's - as you type. Several groups per
  role, and a name typed but not picked still counts.

## 2.38.56

- **Working... goes to the running step**: clicking it now shows where that step writes its progress - the Checks page
  with its log opened, or the dialog it runs in (restored when minimized) - instead of an empty "Working" tray.

## 2.38.55

- **New package to send**: an app in Intune whose package was built again from *changed* files shows the stage
  **New package to send** with a Send button (side panel: "not in Intune yet, send it"). A rebuild of the same files
  is not a new package: the app keeps a fingerprint of what each package was built from (path and content of its
  files), and Send to Intune no longer uploads a rebuild of the same files again. Apps with managed updates are
  unchanged: a new package goes through Release new version.
- **Changes to send after Read from Intune**: taking Intune's values now counts as what Intune has - before, the
  app said "Changes to send" against the last send from here.
- **Changes to send for Store apps and Microsoft 365 Apps**: fields the app no longer sends since 2.38.52 (description,
  publisher, links unless changed here; Microsoft 365 Apps' Win32 fields) aren't listed as "(empty)" changes, and
  the apps Microsoft 365 leaves out compare in any order.

## 2.38.54

- **Checks: "Could not check: Collection was modified"** - several check workers signing in to Graph at the same moment
  could trip over each other in the Graph module, and the first app (often 7-Zip) showed as not checked. That app is
  now checked once more, a moment later.
- **Checks: Microsoft 365 settings** show only what differs ("installs Bing" against "leaves out Bing"), not both
  whole summaries cut off after two lines. The same in Take from Intune's review.
- **Microsoft 365 Apps, added new**: no longer gets "Microsoft" as developer and a filler note - they only showed up as
  differences against Intune.

## 2.38.53

- **Is it packaged?** The side panel of an app with its own installer now says *Package: built &lt;time&gt;* or *not built yet*.
  When a file in its packages folder changed after the build (a new installer, an edited Install.ps1, a new version),
  it says so, the stage is **Rebuild package** with a Build button, and the Ready checklist no longer ticks "packaged".
  New list filter: **Package out of date**.

## 2.38.52

- **Store apps and Microsoft 365 Apps keep Microsoft's text**: their
  description, publisher and links come from Microsoft and are kept up there.
  An update from the catalog no longer overwrites them with the catalog's copy
  (often an older one) - only a field you changed in the editor goes to
  Intune. Pull takes Microsoft's text without asking, and Changes to send
  doesn't list it. The organisation's own fields - owner, developer, notes,
  Featured - and Microsoft 365's settings go as before.

## 2.38.51

- **Radio buttons you can read**: the chosen one shows its dot again (a rule
  for checkbox rows made the dot zero-sized), and the ring is visible on the
  dark theme - for example Add apps > PowerShell script > Detection.

## 2.38.50

- **Server updates don't fill the disk**: every update backs the data up first,
  and with many updates in a day (the packages folder holds the installers)
  the backups filled the disk - "No space left on device" in the middle of an
  update.
  - backup-ica.sh keeps the newest 5 backups (`ICA_BACKUP_KEEP`), and none
    older than 14 days; the oldest go before the new one is written.
  - Built .intunewin packages are left out (the app builds them again) -
    about half the size for apps with their own installer.
  - It checks the free space first and says how much is needed; a backup that
    couldn't be finished is removed instead of left behind.
  - update-ica.sh removes older images of the app after a successful update,
    keeping the one before (to go back to).

## 2.38.49

- **Script apps build on the server**: Package looked for "install.ps1" by that
  exact name, but script apps write Install.ps1 - the same file on Windows, two
  names on Linux (the server version): "The setup file install.ps1 isn't in
  ...". The script's name is now taken as it is on disk (Uninstall.ps1 and
  detect.ps1 too). A server test builds a script app now.

## 2.38.48

- **Send to Intune can be hidden while it runs**: the window's button reads
  Hide - the send goes on in the background, a note says so, Show brings the
  window back. Before, Cancel and Escape were refused with a red message.
- **Editor**:
  - A managed app in Intune offers the installer upload again (allowed since
    2.38.42) - only not while a version is in pilot, and then it says so.
  - Room under the Managed updates switch.
  - Read-only values in the command blocks (a script's name, fixed parts)
    start in the same column as the text in the fields.

## 2.38.47

- **Packages folders are cleaned up**:
  - Remove from catalog takes an own installer's packages folder along (to the
    Backups folder). Left behind, adding the app again under its name stopped
    at "already holds files" - and on the server nobody could empty it.
  - Adding an installer where an earlier app's files still lie asks to replace
    them (they go to the Backups folder).
  - Settings > Packaging lists packages folders no app uses, with Clean up
    folders.
  - Removed packages folders are deleted from the Backups folder after 30 days.

## 2.38.46

- **Steps start in every container**: the path of the PowerShell the app runs
  in is taken from .NET first, then the process, then PowerShell's own folder.
  Where a container refuses to read the process's main module, the path came
  back empty and a step (Build package, after adding an installer) failed with
  "Cannot start process because a file name has not been provided".

## 2.38.45

- **Permissions say which "optional" they mean**: one that is there and fine
  to keep shows "OK - optional" (green); one that isn't there and isn't needed
  yet shows "Not set - optional". Before both read "Optional".

## 2.38.44

- **Better tests**: a new suite, RoundTrip.Tests.ps1, runs against a fake
  Intune that remembers what it is sent. It sends apps of every kind and
  expects Checks and Pull to find nothing to change - the kind of mismatch
  earlier sweeps found by hand (a second BOM on a script, architectures in
  another order, missing return codes, Featured or supersedence lost). It
  also runs the release flows end to end and a restart in the middle of a
  step. Checks' detail step now runs in the tests too (it never did).
- CI runs once per pull request instead of twice (push and pull request).
- **Check permissions signs in again** before it reads the permissions: one
  just added and consented in Entra ID shows at once, not after the old
  sign-in expires (up to an hour).
- **Install status during an update**: devices that still have the version
  before show it ("Has 3.0.23 - updated when the device checks in") instead
  of only "Waiting for report".
- A step left running is only picked up from its own record file at start -
  nothing else in that folder is read or removed.

## 2.38.43

The larger follow-ups from the 2.38.42 sweep:

- **Release flows run on the server**: Release, Promote, Withdraw, Next ring
  and Roll back are one action each - the server runs their steps one after
  the other and records the result in the catalog. Before, the page started
  each step; a reload or a closed tab in between left Intune changed and the
  catalog behind. The app stays reserved for the whole flow, and taking the
  groups off the old release only touches the release that was current when
  the flow started.
- **Steps survive a restart**: a running step is written down, so after a
  restart of the app or the server (a container update) it is finished -
  App ID saved, release recorded - instead of lost. One whose result is gone
  is named in Activity.
- **"Sent" is what was sent**: Changes to send records the values a send
  started with - an edit saved while it ran stays a change to send.
- **Store apps and Microsoft 365 Apps** send owner, developer, notes and the
  Featured flag too. Microsoft 365 Apps' own settings (channel, apps left out,
  ...) are compared in Checks and can be pulled.
- **Promote keeps the app's Featured flag and supersedence**: a new release is
  created with them, not only superseding the current version.
- **Pull review**: an app changed since the review (a promotion, a send, an
  edit) isn't overwritten with the older values - it is named, to pull again.
- **Server version**: when the server can't be reached (it restarts after an
  update) the page says so and carries on once it answers - instead of asking
  to start a script that doesn't exist there.

## 2.38.42

A sweep for "the page offers it, then it fails" and "sent, stored and compared
don't agree":

- **Own packages with a script detection rule** (any uploaded .exe) can be
  released - every release was refused before ("doesn't check for X").
- **New installer for a managed app in Intune**: the editor's upload takes it
  again (into its folder only), and offers Release new version, which builds
  and sends it pilot first. The messages that pointed elsewhere are fixed.
- **No pilot groups, every path**: the nightly run's own-package release and
  its retry of an unassigned pilot went to a pilot assigned to nobody - they go
  to everyone now. A pilot or ring step with no groups, and a promote or
  rollback of an app without groups, are refused instead of leaving it
  assigned to nobody.
- **Releases**: checked again once the app is reserved (no second pilot app
  when the nightly run and you release at once); not while the app is being
  retired; a retirement includes a version in pilot.
- **Steps that ran but couldn't be saved** (the App ID, the release) count as
  failed, not "Done". A step finished by another page (a second tab, another
  admin) still tells the page that started it how it ended.
- **Sends that bypassed the queue** (batch edit, switching the winget command,
  CSV import, Checks stages) wait for a running send instead of failing with
  "sent for 0 of N".
- **Menus say what the server would refuse**: Send settings and Package are
  hidden for Intune's own non-Win32 apps (and refused on the server), Duplicate
  for Microsoft 365, Retire's Uninstall is disabled with the reason (a pilot,
  apps that depend on it), Roll back no longer needs managed updates, Delete old
  versions counts rolled-back versions and names them, and Check winget works
  when only own packages watch winget. The Send to Intune plan says up front
  when a Store or Microsoft 365 app is linked to a type it can't become.
- **Compared like they are sent**:
  - Detection scripts with non-ASCII text no longer get a second BOM after a
    Pull and a send (PowerShell failed on it, so the app was never detected).
  - Architecture order (x64,x86 vs x86,x64), install context case and minimum
    OS spelling no longer show as differences; install context and minimum OS
    are now compared and offered in Pull instead of replaced silently.
  - No return codes in the catalog equal Intune's five defaults.
  - Sending an app without settings of its own keeps Intune's Featured flag
    and supersedence recorded as unknown, not as off / none.
  - Keeping an empty field in Pull marks it cleared, so the next send empties
    it in Intune.
  - Dependencies on a rolled-back release are named back to the app; deleted
    releases leave the catalog's supersedence.
  - Release assignment steps no longer mark the app's groups as sent.
- **Add apps**: a batch that failed is named in the summary instead of
  disappearing with the dialog.
- Wording: Settings paths and menu names that had moved.

## 2.38.41

- **Release to everyone works**: without pilot groups the server still refused
  the release ("Set the pilot groups first") although the dialog offered
  "Release to everyone" - it goes through now. The dialog's text names the
  version and leaves "(pilot)" out when there is no pilot.
- **GUI review**:
  - Send windows: they no longer stretch to the tallest one, the stack scrolls
    instead of covering the list, a waiting one can be closed (it is taken out
    of the queue), they stay usable over an open dialog, and a sent one still
    closes by itself after the pointer leaves it. Error messages show above
    them and aren't pushed away by a plain note.
  - Counts read "1 app", "3 apps" everywhere (Home, Checks, Diagnostics, the
    logs) - no more "app(s)"; "1 field differs", "2 fields differ".
  - "Send" throughout, where some texts still said Push or deploy.
  - Recent changes names the remaining sources in words (Remove from catalog,
    Installer upload, Packages folder, Duplicate, ...).
  - Empty values read "(empty)" everywhere, values not kept "(not recorded)".
  - Checks: the Area labels and fix buttons are one width; when not connected
    it says "Not connected - only the catalog was checked", with one blue button.
  - Settings > About: the folders use the full width and long paths break at
    their separators; a version newer than the latest release says so.
  - Settings > Updates: label and unit on one line, number fields sized for a
    number. The nightly run's results show their outcome in words.
  - Apps: longer names before they are cut on wide screens; the toolbar says
    "Send to Intune (2)" like "Send groups (2)" and keeps its width.

## 2.38.40

- **Release without pilot groups**: with no pilot groups set, "Release new
  version" was greyed out. It now says "Release to everyone": the new version is
  created, gets the app's groups and replaces the current one at once. The
  nightly run does the same - before, it released to a pilot of nobody.
- **Recent changes reads better**: the source is said in words ("Send to
  Intune", "After the send" - not "This app (deploy-start)", "Step result");
  "Send settings" as on the buttons, without repeating the app's name; field
  names in one spelling ("Return codes"); return codes as what was added and
  removed instead of two lines of JSON; the Intune mark on every line that
  changed Intune (it showed only on the opened ones); "8 apps" instead of
  "8 app(s)".

## 2.38.39

- **One window per send**: each Send settings / Send groups gets its own small
  window, side by side in the bottom right corner - the newest left of the
  others. Each says Waiting, Sending..., Sent or Failed and has its own log;
  a sent one closes by itself after a while, a failed one stays to be read.
  They still go to Intune one after the other.
- **Apps that update themselves**: browsers and meeting apps (Chrome, Firefox,
  Edge, Brave, Zoom, Teams, Webex, Slack, ...) keep themselves current on the
  device, so pinning their version only brings "can no longer be downloaded"
  and weekly releases. They are known now: added from winget they stay on
  winget's latest even when managed updates are the default, Home no longer
  lists them as "without managed updates" and "Turn on for all" leaves them
  out. The editor has "Updates itself" for any Winget app, and says so when
  such an app has managed updates on.
- **Microsoft 365 Apps: Send settings failed with "Property is read-only:
  'Publisher'"**: an existing app's publisher is Intune's own - it isn't sent
  any more when updating, and should Intune name another read-only property,
  the update is tried again without it.

## 2.38.38

- **Managed apps no longer differ for good after "Send settings"**: a managed app
  is sent pinned to its version, with the detection script and return codes as
  this version writes them (new in 2.38.34) - but the catalog file kept the
  older form, so Checks kept reporting "Detection rule, Return codes" differ
  right after a successful send. Checks now compares a managed app as it is
  sent, and a send writes that form into the catalog too.
- **Send settings from Checks queues too**: like on the Apps page (2.38.37), a
  Send settings clicked while another send runs waits its turn instead of being
  refused; the findings are checked again once it is sent. The tray says which
  app is being sent now and which come after.

## 2.38.37

- **Send settings / Send groups queue up**: clicking another app's "Send
  settings" (or "Send groups") while one is still being sent lined nothing up -
  it was refused with "Another action is still running". Now it is queued (once
  per app) and sent right after, one app after the other; the toast at the end
  says what was sent and what wasn't.
- **Stage column**: the next-step buttons beside the stage (Send settings,
  Checks, Edit, ...) are one width, so they line up like the stage labels.

## 2.38.36

- **"Changes to send" no longer shows "(blank)" for what Intune does have**: an
  app sent while it had managed updates doesn't keep its version, commands,
  detection and return codes in the send record (its releases carry them).
  When managed updates are off later, the card showed those fields as blank in
  Intune; it now says "(not kept at the last send)".
- **A pinned version that can't be downloaded any more is replaced by itself**:
  winget keeps only recent versions, so a managed app pinned to an older one
  (e.g. Chrome) can't be installed on new devices. The nightly run now releases
  winget's current version to pilot for such an app even when automatic release
  is off or the release window is closed - through the pilot as always, never
  straight to everyone; a version withdrawn before isn't used.
- **Home**: the buttons in "Needs attention" are one width and line up. The
  message for a pinned version winget no longer offers says the nightly run
  replaces it, and how to do it now.
- **Backups (server)**: backup-ica.sh (also run by update-ica.sh) no longer prints
  "socket ignored" for the running app's scratch folder - it was harmless (the
  sockets aren't data), the folder is now left out entirely.
- **Settings > Packaging and Diagnostics**: one card per row, full width (the
  Activity log reads better wide; on the server Packaging stood alone at half
  width).

## 2.38.35

- **The "what changed" card stays open to be read**: the card that opens when
  pointing at "Changes to send" (and at a finding's fields in Checks) closed as
  soon as it was clicked and scrolled - its own scrolling counted as the page
  scrolling away. Clicked into, it now stays open while it is scrolled (wheel,
  arrow and page keys) and when the pointer leaves it; a click elsewhere or Esc
  closes it.

## 2.38.34

A full review of the app: what runs on the devices, what is sent to Intune,
security, logic, the screens, and the server and release setup.

- **Settings > About**: the version, where it runs (desktop or server),
  PowerShell and the system, the folders, a "Check for updates" button and the
  project's pages (GitHub, changelog, report a problem, security policy,
  license). "Copy details" copies what a bug report needs.

**On the devices**
- Detection scripts with letters outside ASCII in the app's name (é, ü, Ñ) no
  longer break on Windows PowerShell 5.1 - the name is written as \u codes,
  and a script that still has such letters goes up with a BOM.
- Managed updates: an older build no longer counts as installed. The version
  compare ignores a word before the version ("ad 8.1.0") and counts a
  pre-release as older; the Uninstall entry alone is enough only for the exact
  version (a newer one only while winget isn't there yet or can't list the
  installed apps).
- "Installed" detection compares part by part - "24", or five-part versions,
  no longer fail - and looks at the user's Uninstall entries too.
- The generated Uninstall.ps1 reads an unquoted uninstaller path with spaces
  ("C:\Program Files\App\uninst.exe /S").
- winget's own exit codes are mapped: "another install in progress" is Retry,
  "already installed" and "no applicable update" are Success (detection
  decides), "restart required" is a soft reboot. Managed apps get them the next
  time their settings are sent.
- The script-app installer template writes its version marker after exit 1641
  too.
- Detection from an app on a PC: a per-user install's path is written with
  %LOCALAPPDATA% / %APPDATA% (not the technician's profile), and it says to
  install it for the user.

**Sent to Intune**
- Fields emptied in the catalog reach Intune: when Owner, Developer, the links,
  Notes or App version is emptied (in the editor, Batch edit or a CSV import),
  the next send empties it in Intune too (before, Intune kept the old value and
  Checks showed it as a difference for good). A field the catalog never had is
  still left alone, so what was set in the portal stays. Microsoft Store apps:
  the two links (their type takes no owner, developer or notes from here).
- Minimum OS: Windows 10 up to 21H1 is sent as Graph expects ("1607" ...
  "21H1", 20H2 as "2H20") - "Windows10_1607" was refused with a 400. Take from
  Intune reads today's property (Windows 11 values too), and an empty minimum
  OS no longer clears Intune's. Windows 11 23H2 and 24H2 are offered.
- Replacing a package uploads it first, then changes the settings - a failed
  upload no longer leaves new detection rules on the old package.
- Packages over 2 GB upload (read block by block).
- Updating a Store app no longer blanks links and texts set in the portal.
- Assignments and relationships are read page by page; withdrawing a release
  leaves a relationship list it couldn't read fully alone.
- Removing supersedence in the catalog now reaches Intune, and "not set"
  supersedence keeps what was set in the portal.

**Checks and Take from Intune**
- Take from Intune no longer wipes the catalog's dependencies and supersedence
  when Intune's couldn't be read, and doesn't store a promotion's old release.
- Assignment filter and exclusion differences are one row per app, are kept in
  the last audit (Home and the Apps list show them), and a filter name with
  brackets is read right.
- A new App ID is saved even when the catalog was busy (retried), and logged if
  it still can't be.

**Security**
- Package files are never deleted or replaced through a link, and clean-up
  removes links as links.
- The icon finder only reads public addresses (also after redirects).
- The PSADT template needs GitHub's SHA-256, and the toolkit's own scripts must
  be signed too.

**Screens**
- The editor's checklist asks for the Winget ID (or Store ID) when that is
  where the app installs from, not for an installer.
- Checks: no empty band, a "!" icon and "Set up the connection" when not
  connected. Home says "Setting up" until the guide is done.
- "1 app" / "3 apps" instead of "app(s)"; ID and command fields keep the
  monospace font, other fields don't; radio buttons look right in the dark
  theme; Add apps tabs stay on one line when narrow; the Updates empty state has
  an "Open Apps" button; Platform scripts says "3 scripts"; the editor's
  release rule sits right under its heading.

**Server and releases**
- Settings > Folders on the server only takes folders inside /app/data.
- deploy-ica.sh: a host name or image given on a re-run replaces the old one;
  a failed pull no longer builds and labels the checkout as the release
  (BUILD_LOCAL=1 builds it as a local image).
- update-ica.sh pulls the release's image or stops, and says how to restore the
  backup when it goes back.
- The release zip has the LICENSE; test builds are pre-releases; the image is
  only published after the release's version check.
- README: the permissions match what the app checks (no Directory.Read.All).

## 2.38.33

- **Search in "From a list"**: Add apps > From a list has a search box - name, ID,
  category or what the app is for (e.g. "pdf", "vpn", "lenovo"). "Select all"
  ticks only what the search shows.
- **No false findings after a promotion**: the new release superseding the old one
  and apps that depend on "<name> <version> (superseded)" are no longer reported as
  differences. "Send settings" keeps the update path to the app's own earlier
  releases instead of removing it.
- **Leftover release names**: an app still called "<name> <version> (pilot)" in
  Intune (the rename at promotion failed) is reported as such, and "Send settings"
  puts the catalog name back - before, the only offer was to take the pilot name
  into the catalog.
- **"Possibly in Intune"** no longer offers another app's old release or a
  "(superseded)"/"(pilot)" copy as a match.
- **Assignments compared in full**: a different assignment filter now shows as
  "Assignment filter differs" (was an unknown assignment), and an exclusion the
  catalog has but Intune doesn't shows as "Exclusion missing in Intune" (was not
  shown at all). A group whose name can't be read is named in the log instead of
  quietly showing as an unknown ID.
- **Withdraw**: when deleting the pilot from Intune fails, the release is kept as
  rolled back and unassigned, so it isn't lost track of.

## 2.38.32

- **Checks kept showing one app only**: after "Checks" for one app (Apps list,
  Microsoft 365, ...), the "Only <app>" filter stayed when Checks was opened again
  from Home or the menu - "0 finding(s)" while other apps had some. Opening Checks
  any other way now shows every app, and with the filter on, the count says how
  many findings the other apps have.
- **Checks: "Winget no longer has this package" for Store apps** (Company Portal):
  Store product IDs were checked against winget's index, which doesn't have them.
  Store apps aren't asked of winget any more.
- **Checks review** (every kind of finding, for false alarms):
  - iOS, Android and macOS apps in the tenant are no longer "In Intune, not in the
    catalog" with Add to catalog - the catalog is for Windows, as the Apps page.
  - An App ID typed in capitals no longer reads as "not in Intune any more" (with
    Clear App ID offered).
  - A dependency list Intune couldn't be asked for is "could not check", not "Intune
    has (none)" - Take from Intune would have wiped the catalog's.
  - Store apps and Microsoft 365 Apps: no permanent "Dependencies differ" (those
    Intune types take none from here).
  - Nightly run: apps whose groups it pushed back are "fixed", no longer "differ
    from Intune" on Home; it never creates groups unattended (a mistyped group name
    made an empty one); Home reads the last full nightly run, not a fast-track run.

## 2.38.31

Full sweep (GUI alignment on every page and dialog, security, bugs).

- **Bugs**
  - Checks: one app's catalog file busy (another admin saving) while taking a Store
    ID from Intune no longer fails the whole detailed check (and the nightly drift
    check); the Apps list reloads when Checks changed an app.
  - Home "differ from Intune" now clears for Store apps and Microsoft 365 Apps too
    (Intune has no owner/developer/notes on those types), and Home no longer reloads
    the shared check results while a check is saving them.
  - A Store app whose Store ID was changed in the catalog: Send to Intune says that
    Intune can't change an app's Store product (it reported "updated" and nothing
    changed).
  - Stage: an app with only Uninstall or Excluded groups is "no groups" - nobody gets it.
  - Microsoft 365 extra languages: "de" or "fr" alone is refused with a hint (de-de,
    fr-ch) instead of silently dropped.
- **Security**: uploads into a package folder check every folder on the way for links
  before anything is deleted or written - Replace emptied a linked folder's target
  first, and a link higher up the path wasn't seen. Uninstall.ps1 is never written
  through a link.
- **GUI**
  - Add apps: "Fill in by hand..." on the tabs' baseline (with or without a
    scrollbar); the tabs wrap on narrow windows instead of hiding "From a list";
    focus rings no longer clipped; notes and labels in the same size as around them.
  - Dialog window controls level with the title; messages show at the top while a
    dialog is open (they covered its buttons).
  - Group fields as high as the inputs beside them; menu headings in line with their
    items; equal row heights in the Apps list; the icon placeholder as high as its
    buttons; Recommended apps' ticks on the first line; wider names on narrow screens.

## 2.38.30

- **Store apps read from Intune keep their Store ID**: an app that is a "Microsoft
  Store app (new)" in Intune (Company Portal, say) came into the catalog as "Its own
  installer" - Intune's package ID wasn't taken over. Add to catalog and Read from
  Intune now take it as the Store product ID, and Checks takes it over for apps
  already linked (with an entry in the app's history).
- Add apps: "Fill in by hand..." sits on the tab row, not above it.

## 2.38.29

- **Home: "app(s) differ from Intune"** came from the last nightly run and stayed
  until the next one - even when Checks, run later, found everything as the catalog
  says. An app Checks compared since that run and found in order is no longer
  listed there.
- **Company Portal (and any Store app) linked to another app type** in Intune (the
  legacy Store app, a Win32 package): Send to Intune says to clear the App ID and
  send it again (the Store app is created new) instead of failing in Intune. The
  editor's "Use Store ID" item says what it changes: the catalog only - nothing on
  devices.
- Apps list: every stage label the same width.

## 2.38.28

- **Stage says what is true for the devices**: "Released 24.09" (managed updates,
  every ring has that version), "Deployed" (in Intune for its groups), "Update
  25.01" (winget has a newer version - Release... next to it), and "In Intune - no
  groups" (warning) instead of "Everyone" for an app no group gets. Pointing at it
  says which groups have which version.
- Editor: no small scrollbar beside the tabs any more.

## 2.38.27

- **Microsoft 365 Apps: Send to Intune failed** with "A valid office default file
  format version must be selected" - Intune requires the default file format. It
  is now sent as Office Open XML (.docx, .xlsx, .pptx), as Intune's own page sets it.

## 2.38.26

- Recommended apps: Lenovo Commercial Vantage taken out again (its Store ID wasn't
  confirmed); Lenovo Vantage (9WZDNCRFJ4MV, confirmed in the Store) stays.

## 2.38.25

- **Recommended apps**: Snapform Viewer (Ringler.SnapformViewer - Snapform forms,
  .qdf) in Files and documents, and eDrawings Viewer (SolidWorks.eDrawings - CAD
  drawings and 3D models without a CAD licence) in Media and design.
- **Device vendor tools** (a new group of recommended apps): HP Support Assistant,
  HP Image Assistant, Lenovo System Update and Dell Command | Update (winget), and
  Lenovo Commercial Vantage and Lenovo Vantage (Microsoft Store apps).
  Store apps picked from the list are added with their name (winget has none for them).
- Apps list: "Ready - no groups" without the Groups... button next to it - who gets
  an app is set in the editor or the side panel.

## 2.38.24

- **Add apps > Microsoft 365**: a tab of its own for Intune's Microsoft 365 Apps -
  name, update channel, architecture, extra languages, the apps installed, remove
  older Office, shared computer activation (the usual settings filled in), with
  the dialog's groups. Add and send works too (nothing to build). One per catalog:
  when it is there already, the tab says so with Open it.

## 2.38.23

Full sweep (security, bugs, usability).

- **Microsoft 365 Apps**
  - Ticking every app and saving kept the default exclusions - "no app left out" is
    now kept. A minimised editor opened again no longer loses its Microsoft 365
    settings on Save.
  - An app linked to Intune's own Microsoft 365 Apps reads its settings from Intune
    when switched to "Installs from Microsoft 365", so the next send doesn't
    overwrite the tenant's channel, languages and apps with the defaults.
  - Linked to another app type in Intune (an Office Deployment Tool package as
    Win32): Send to Intune says to clear the App ID instead of failing in Intune.
  - Defaults now also leave out Visio (needs its own licence) and Publisher
    (retired); Publisher and Microsoft as publisher/developer are filled in.
  - Not shown as an "own package not built" on Home; can't be duplicated (one per
    catalog); languages like sr-latn-rs are kept; Managed updates on says why it
    doesn't apply.
- **Company Portal** linked to the legacy Store app: the one-click fix creates the
  new Store app instead of sending a body the legacy type can't take; an app
  packaged on purpose is left alone.
- **Editor**: the Install & detection tab is hidden only for apps that really are
  Intune's own types - an app merely named like Office keeps it. No Managed
  updates checkbox for Store apps.
- **Security hardening**
  - "Previous version" of a package file could load another app's copy when names
    had underscores - copies are now kept per app.
  - Saving and Previous version keep the 256 KB limit of opening a file.
  - A file in the ANSI code page refuses characters it can't hold (they became "?").
  - Uploads into a package folder keep a copy of each file they replace (Backups)
    and never write through links.
- **Usability**
  - One name per action: "Pin newest" / "Pin winget's newest version", and
    "Build package" everywhere.
  - The menu no longer offers managed updates or releases for Store and Microsoft
    365 apps; greyed-out menu items look greyed out.
  - Checks that couldn't compare everything no longer show the green all-clear.
  - Home doesn't offer winget details for Store apps; Starter set shows "Intune's
    Office app" and "Store 9WZDNCRFJ3PZ" instead of bare IDs.

## 2.38.22

- **Ready to send? for Microsoft's own apps** says what to do, with a button:
  Company Portal without its Store ID gets "Use Store ID 9WZDNCRFJ3PZ" (it is
  then sent as the Store app); an app named Microsoft 365 / Office gets
  "Install from Microsoft 365". No more "Missing: ... is Intune's own app
  type". A linked Company Portal is told the Store ID too.
- **Editor for Store, Microsoft 365 and Microsoft's own apps**: no Install &
  detection tab (no commands, detection, requirements or dependencies are sent
  for them) and no App version field - Microsoft or the Store keeps it.
  Details stay: description, publisher and links go to Intune.
- More room between the Name field and "Installs from".
- **Send to Intune...** in the app menu (right-click a row, or More...) - not
  only the button top right.
- The Apps list is faster with many apps: the "custom settings" check stops
  at the first difference and skips identical fields without normalising them.

## 2.38.21

- **Microsoft 365 Apps, made and changed in the app**: in the editor, Installs
  from > **Microsoft 365** sends it as Intune's own Office app (Microsoft 365
  Apps for Windows 10 and later) with its settings: update channel,
  architecture, extra languages, the apps installed (Word, Excel, ... - untick
  to leave one out), remove older Office first, shared computer activation.
  Sensible defaults: Monthly Enterprise Channel, 64-bit, the language of
  Windows, older Office removed, retired apps (Skype for Business, InfoPath,
  SharePoint Designer, Groove) and Bing left out. No package or detection - like
  a Store app; a change of its settings shows as "Changes to send".
- **Suggested apps (Add apps > From a list > Starter set)** start with
  Microsoft's own two: **Microsoft 365 Apps** (with the defaults above) and
  **Company Portal** (the Store app 9WZDNCRFJ3PZ). Either is shown as already
  in the catalog when it is - also when linked without a Store ID.
- The list's Source column says "Microsoft 365 Apps" for it, as "(Store)" for a
  Store app.

## 2.38.20

- **Checks said "Nothing to fix" too early**: when "Deployed apps in detail"
  was off, the settings and groups in Intune weren't compared, yet the page said
  "the catalog, Intune and Entra ID agree". It now says what wasn't compared.
  And the box no longer stays off after the check at start (when "full check at
  start" is off) - every later Run checks compares everything again.
- **Company Portal (and other Microsoft apps) linked to Intune** without their
  Store ID now show as "Microsoft (Intune)", not "own installer"; Home's "Fix
  Company Portal" sets the Store ID (9WZDNCRFJ3PZ) for a linked one too.
- **Editor: Installs from** Winget, Its own installer or Microsoft Store - the
  ID field only where it means something (none for an own installer), named
  "Winget ID" or "Store product ID". A new app starts on Winget.
- **Create last month's report** downloads the report (HTML) in the browser -
  on the server the Logs folder was out of reach.
- Upload review: room between "Setup file" and its dropdown.

## 2.38.19

- **Windows Sandbox test removed**: "Test in Windows Sandbox" (the app's menu,
  the side panel, the result dialog), its server download (the zip with
  Start-Test.ps1) and the upload of its result are gone - also the single-use
  /download/ link only it used. Folders earlier versions left for it in the
  user's app data are cleaned up at the next start. Test an app on a pilot
  device instead (a test group as Required).
- **Files next to the setup, in the editor**: dropping or choosing a single
  file that isn't an installer (login.xml, a .cfg) now puts it into the app's
  packages folder beside its setup - the setup file, the commands and the
  detection rule stay as they are (before: "Choose an .msi or .exe installer").

## 2.38.18

- **Detected by, chosen in Add apps > Installer**: besides the app's proposal,
  a file (exists, or version at least) or a registry value (key exists, or a
  value's version at least), each with "32-bit app" - right there, before the
  app is added. For an Inno Setup installer it starts on the registry rule with
  the `Uninstall\{AppId}_is1` key to fill in (DisplayVersion, at least the
  version). When nothing is proposed (a folder whose setup is install.ps1),
  "Add and send" waits until a rule is chosen - Intune takes no app without one.
- **Detection by the name Windows lists**: "apm system2 Version 2.1" now counts
  as "apm system2" in version 2.1 ("Version" / "Ver." before the number) - the
  proposed script would never have found it. Existing scripts keep working.
- **Several files at once**: dropping or choosing several files (the setup with
  its .xml, .inf, .cfg...) uploads all of them together, as one folder named
  after the setup file - before, only the first one was taken. Folders dropped
  along with them keep their subfolders. Also in the editor's upload.

## 2.38.17

- **Edit a package's text files in the app**: the file list on the editor's
  Basics tab has "Open" for every script and text file directly in the app's
  packages folder - .ps1 and now also .cfg, .ini, .xml, .txt, .cmd, .bat,
  .inf, .iss, .json, .reg and .config (e.g. an installer's SilentClient.cfg or a
  client's login.xml). They open in the code editor, with all of them as tabs.
  A text file is saved back exactly as it was written (ANSI, UTF-8 with or
  without BOM, UTF-16; Windows or Unix line ends) - an older setup reads its
  .ini only that way; an .xml must stay well-formed. As with scripts: only
  unchanged since it was opened, the earlier one kept in Backups ("Previous
  version"), the change in the history - and the package needs building again.
- **Packaging on the server said "failed" although it worked**: the packager
  cleared the screen first, which fails without a terminal ("TERM environment
  variable not set"), and that exit code was the job's result. Now the result is
  only whether a package failed.
- **Adding an installer without a detection rule** (a folder whose setup is
  install.ps1 or a .cmd) now says so in the log, instead of "( detection)".

## 2.38.16

Third full sweep (security, bugs, UI).

- **Adding Winget apps without winget's details**: when `winget show` doesn't
  answer (a slow index or manifest download), it is asked once more; if it still
  doesn't, the result now says which apps came without publisher, description
  and links, with a "Fill in details" button - before, they were added silently
  without them (Home later listed them as "details missing").
- **Checks with many apps**: the dependency order no longer takes a minute for
  500 apps (a per-pair comparison in 2.38.16's first build).
- **Checks really re-checks after a fix** now - in 2.38.15 it mostly didn't (the
  fixed row was dropped first, and with it the app's name). It also waits while
  another job runs instead of losing the detailed findings.
- **Package upload**: a second renewal of the upload address no longer reuses
  the refused one, and an address that runs out just before the final commit is
  renewed too.
- **Home and Updates tiles**: the same number of tiles from the start (Home's
  "on the current version" tile shows "–" until Intune answers; Updates always
  has its inventory tile) - the page no longer drops when they fill in.
- **Apps**: selecting a second app no longer moves the page ("Send 2 to Intune"
  has room); the first load no longer jumps (Save view and the chip bar keep
  their place); no sideways scrolling at 800px.
- **Sorting**: a click on a Checks header no longer breaks the Apps list's sort.
- **Updates**: Promote and the menu stay on one line; at 1000px and narrower the
  Superseded and Older-versions columns step aside so the actions stay in view.
- **Editor**: minimize, maximize and close stay above the sticky section tabs.
- **Install status**: Last seen no longer breaks inside the date.
- **Home warns** when the nightly task itself hasn't run (fast-track checks and
  plan-only clicks no longer count as a run).
- **Dependencies** named in other case ("dep" for "Dep") are no longer a
  "circular dependency"; batch edit saves the catalog's spelling.
- **Adding an app that is refused** (e.g. a profile group that doesn't fit)
  no longer leaves files behind that block the next try.
- **Case-only renames**: on Windows the file takes the new spelling too; on the
  server a script renamed by case in Intune leaves no stale copy.
- **Security**: on a PC the step scripts run from your own TEMP folder, not the
  app folder (another user of a shared PC could swap them); the catalog's git
  config is read by git itself for the backup check; the PSADT template must
  match the SHA-256 GitHub publishes; new server installs have the proxy buffer
  request bodies (a slow client can't tie up the app's request slots - for an
  existing proxy site, the deploy script says what to add).
- Small: the toast's close button is a proper target; "Add apps..." the same on
  Home and Apps; placeholder tiles go when Updates can't be read.

## 2.38.15

Second full sweep (security, bugs, UI), and:

- **Package upload refused with 403 "SAS identifier cannot be found"**: the
  upload address Intune just handed out can need ~30 s before Azure Storage
  accepts it. The upload now waits and tries again, and if Azure still refuses,
  asks Intune for a new address and sends the block again (it failed at once).
- **Checks refreshes itself after a fix**: after Take from Intune, Send
  settings, Send groups, Add to catalog or a catalog fix, it checks those apps
  again - the list shows what is still different, not a stale row.
- **Checks: "N selected"** counts only the rows in sight (a tick on a row hidden
  by the area or app filter no longer counts or gets sent).
- **Home warns when the nightly run hasn't run** for a day and a half though it
  is scheduled (the PC was off, the task couldn't start).
- **Apps list**: the version (lock, "-> newer", "pilot") and the stage pill sit
  on one line with the rest of the row.
- **Catalog backup to git** (nightly run): refuses repositories whose config
  could make git run a program (includes, signing, drivers, a .git that points
  elsewhere, filters in any .gitattributes) and runs git with signing and the
  attributes file switched off; the owner check works on Linux too.
- **Scripts > Save local copies** no longer deletes scripts saved locally and
  never sent to Intune.
- **Script run status** no longer lists devices twice when a later page fails.
- **Renaming an app by case only** ("Foo app" -> "Foo App") no longer leaves a
  second file on the server version (Linux).
- **PC test results** with non-English app names are read as UTF-8 on Windows
  PowerShell 5.1 (the detection rule got a garbled name).
- **Install status**: times read the same on any regional setting, and a report
  of exactly 5000 rows is no longer called cut off.
- **UI**: messages at the bottom have a close button; the palette's search box
  uses the whole width; on the Groups page the members table gets the full width
  up to 1600px, names stay on one line and the button just says Remove; the
  Checks App column no longer squeezes to one word a line; the Apps chip says
  "not in Intune yet"; the side panel says "Next step:" before its button.
- **Less movement while loading and clicking**: Home and Updates show
  placeholder tiles from the start (the page no longer drops when the numbers
  come), Home's Shortcuts card no longer shows and then vanishes, the note above
  the buttons has its own line on narrower windows, and the Updates placeholder
  rows use the real columns. The Apps table no longer jumps sideways when the
  side panel opens (Source is simply not shown up to 1600px - it is in the
  panel).
- **Long dialogs**: minimize, maximize and close stay in the top right corner
  while the dialog scrolls (the editor with a section open).
- **Install status on narrower windows**: Detail and Version step aside so Last
  seen stays in view; the error explanation uses the normal font.

## 2.38.14

Full sweep (security, bugs, UI).

- **Permissions**: the check no longer tells you to remove what "Add required
  permissions" just granted - the narrow read-only ones (inventory, filters,
  devices, users) count as optional while nothing uses them yet; only Mail.Send
  is still called out. Directory.Read.All counts for users too (the Groups
  page). The table now spans the whole page, names break only at the dots and
  each note sits on its own line.
- **Install status**: when Intune's report is cut off (over 5000 rows), no
  "Waiting for report" rows are guessed - a note says why.
- **Microsoft Store search**: sends non-Latin searches correctly (UTF-8) and
  uses TLS 1.2 on Windows PowerShell 5.1; a far too large answer isn't read.
  The publisher is cut to 256 characters.
- **Add apps**: each tab (Winget, Microsoft Store) keeps its own picks; a slow
  winget detail no longer lands on the Store tab; no "Store" pill on every Store
  row; texts and column names fit the tab; Store IDs stay in one piece; the
  table doesn't move when switching tabs; the tabs wrap instead of being cut off
  on narrow windows; arrow keys move between tabs.
- **Checks**: while a check runs the list can't be ticked or filtered (keyboard
  included), and the note above it no longer makes the list jump.
- **Batch Send groups**: if a group can't be found, the message says the batch
  stopped there and which apps were changed.
- Entra display names are cleaned of control characters before they go into
  the log; links use the theme's colour; Home's attention buttons keep their
  size on narrow windows.

## 2.38.13

- **Permissions check**: each permission now says exactly what it is used for
  (which pages and steps), not just a short label.
- **Add apps > Microsoft Store**: a tab of its own. It searches the Store's
  catalog (as winget's msstore source does - on the server version too, where
  there is no winget; on Windows winget's own search if the Store doesn't
  answer), shows the publisher and the app's Store page, and adds the apps as
  Intune's Microsoft Store app type - no package, the Store keeps them up to
  date (no managed updates).
- **A send never drops a group.** Send groups and the release steps replace an
  app's whole assignment list in Intune; a group whose ID couldn't be found
  was left out of it - and so lost its assignment, or every assignment when
  none was found. Now the step stops and changes nothing, and says which
  group it couldn't find.
- **Permissions - one list, the narrow ones.** "Add required permissions"
  (and the server's Entra setup script) offered Directory.Read.All while the
  permission check called it "not needed": both now use the narrow ones -
  User.Read.All (group members), Device.Read.All (the devices in an app's
  groups - install status names them with it), DeviceManagementManagedDevices
  .Read.All (apps on devices) and DeviceManagementConfiguration.Read.All
  (assignment filters), besides apps and groups. The check no longer calls
  DeviceManagementScripts.ReadWrite.All "not needed" when this folder has no
  script yet - the Scripts page uses it.
- **Checks: one change to the list.** While the checks run, the list stays as
  it was, dimmed, and the result replaces it in one go - no rows coming and
  going for a few seconds.

## 2.38.12

**A full sweep - security, bugs and the GUI - since 2.38.0.**

Security
- **A group named "[All users]" or "[All devices]" stays a group.** Reading
  assignments from Intune took a real Entra group with such a name for
  Intune's built-in target - and a send would then have assigned the app to
  every user. It is kept by its ID now (with a warning to rename it), and only
  the bracketed names are read as the built-in targets.
- **.pfx export on a PC: only the connection's certificate.** The same store
  holds the user's own certificates (mail, VPN, code signing) - the export
  isn't a general tool for those. The server version's store has only the
  app's own.

Bugs
- **Logs stopped colouring** after the first step that wrote to a dialog's log
  (two logs written at once). Fixed.
- **[All devices] for Available** was accepted, and Intune then refused the
  app's whole assignment list: Available is offered to users. It is refused
  in the editor, Batch edit, the grid, CSV import and Replace group, and not
  offered in the Available pickers.
- **Changes to send** (for an app last sent by an earlier version): the
  change history's rows are only those of the part that has no sent values,
  without a managed app's release fields, and never twice.
- **Install status**: when Entra ID couldn't be read, it said each group
  "isn't in Entra ID" - one note now. The waiting rows say that Available ones
  report once their user installs the app.
- **Groups**: left-over search results could keep offering Delete for a group
  just deleted, and Delete was offered while Entra ID wasn't checked. Fixed.
- **Checks**: the start-up badge, Home's toast and ticked findings left in a
  folded row now count only what the list shows. A change to send's card no
  longer opens after the pointer has left.

GUI
- The hover cards keep the keyboard: Tab past the last button goes back to
  what opened it; "Changes to send" can be reached with Tab.
- Read from Intune and Send to Intune open on what there is to do, not on the
  folded log; on a phone, Read from Intune shows each field above its two
  values.
- Done is the one button left after a send (Send to Intune, Send groups,
  Release, CSV import); "Send their groups too" can't be changed after the
  run; a failed CSV apply can be tried again; Send keeps its tooltip.
- Getting started's permission step says "Grant the missing permissions" with
  a "Check permissions" button; the names are in its tooltip.
- Install status: the summary's sentences are separated.
- Narrow windows: the Apps list hides "Who gets it" at a phone's width so the
  next step fits; Checks hides the Area column there.
- Home: a failed nightly-run step reads "404 Not Found - <Graph's message>",
  not Graph's raw JSON.

## 2.38.11

- **Export the certificate with its private key (.pfx)** - Settings >
  Connection, the certificate menu: as Windows' certificate manager exports
  one, to move the connection to another machine or keep a copy. It takes a
  password of at least 12 characters (typed twice), says first what the file
  can do (sign in to Intune as the app), and every export is in the log with
  who did it. A key kept as not exportable can't leave the machine - the app
  creates its own certificates that way on Windows, and the dialog says so;
  on the server version (and for an imported .pfx) it works.

## 2.38.10

- **Recommended apps: Jabra Direct** (`Jabra.Direct`) under Communication - for
  Jabra headsets: firmware updates and settings, and call control in Teams and
  softphones. 67 apps now.

## 2.38.9

- **Install status lists who is still to come.** Besides the devices Intune's
  report has, it lists the devices and users in the app's Required and
  Available groups (nested groups too, excluded groups' members left out) that
  haven't reported yet, as "Waiting for report" - so a fresh assignment shows
  who gets it instead of an empty table. The summary says how many are still to
  report and why it takes a while (a device reports after it checks in and
  tries the app). All users / All devices aren't listed one by one - a note
  says so; a group that isn't in Entra ID is a note too, never an error.

## 2.38.8

**Changes to send says what changed, logs show their errors, and a round of
GUI fixes.**

- **Changes to send - what changed.** Point at the Apps list's "Changes to
  send" (or click it) for a card with each changed field: what Intune has
  (last sent) next to what the catalog has now, the change marked, with Send
  settings / Send groups. Each send now keeps the values it sent beside its
  fingerprint; for an app last sent by an earlier version the card takes the
  catalog's edits since its last send from the change history.
- **Logs show their errors.** Every log in the app colours its lines - failures
  red, warnings amber, OK green - and a failure opens a folded log by itself.
- **Read from Intune** is simpler: each differing field is a choice between its
  two values - click the one to keep (Intune's is picked), or "Keep all" /
  "All from Intune". The button says what happens ("Save to catalog (1 from
  Intune, 1 kept)"), and the log is folded unless something failed. (The old
  "Keep catalog" tick's screen-reader label said the opposite of what it did.)
- **Done closes.** Send to Intune, CSV import and Release ended on a "Done"
  that was switched off; Send groups' "Done" ran Apply again. Each now closes
  its dialog.
- **Groups: two existing groups selected offered "Create 1" and "Delete 1..."**
  In "All groups in Entra ID", a group the catalog doesn't use counted as
  missing. Fixed - both say "Delete 2..." now, and Create stays off.
- **Getting started** cut off its Open buttons when a step had a long word (the
  missing permission's name). Fixed - and the UI tests now fail on any button
  or field cut off by its box, on every page and dialog they open.
- **Checks: no doubled rows while it runs.** The last audit's rows, shown while
  the checks run, fold "Unknown assignments" into the app's "Groups" row from
  the start - not only once the assignment stage has finished.
- **Install status** with nothing reported yet says why (devices report after
  they check in and try the app) instead of showing empty column headings.

## 2.38.7

- **Server image builds can't hang on a slow package mirror.** Ubuntu's
  package step once took 29 minutes in CI (and one run hung for an hour).
  apt now gives up on a stalled mirror after 30 seconds and tries again (5
  times); CI caches the image's layers, so the packages are only downloaded
  again when the Dockerfile changes or once a week (security fixes still come
  in); and CI's image job stops after 20 minutes instead of holding a release.
  The released image is still built fresh, with every security fix.
- **update-ica.sh / backup-ica.sh**: the backup leaves out the running app's
  scratch folder (tmp/), so tar no longer prints "socket ignored" - those
  were throwaway files, the backups were always complete.

## 2.38.6

- **Checks: one problem, one row.** An app assigned in Intune to a group or
  to All users / All devices the catalog doesn't have showed twice - as
  "Groups: ... differ" and as "Unknown assignments" - with the same fixes.
  The Unknown assignments row is now left out when the app's Groups row
  already shows every item on it. What the Groups row can't show (an
  assignment with a filter, an exclusion, a target the catalog can't hold)
  still gets its own row.
- **Missing Graph permissions are said up front.** Getting started no longer
  ticks "Connect to Intune" while the app registration lacks a permission the
  catalog uses (or one Graph already refused): the step says which, and
  Check permissions opens Settings > Diagnostics and runs the check. Once
  Getting started is done, Home says it instead. "Apps worth adding" shows a
  missing permission as a message with that button, not as a table row.
- **Groups: "Delete by name..." is gone.** Select the groups (Ctrl/Shift+click;
  "All groups in Entra ID" shows those the catalog doesn't use) and press
  Delete - one way, with the groups in front of you.

## 2.38.5

- **Checks failed** with "The term 'Get-AllTargetInfo' is not recognized"
  when it compared assignments (2.38.4): the workers that read each app's
  assignments in parallel weren't handed the new All users / All devices
  helper. Fixed - and a test now fails if those workers miss any assignment
  helper the rest of the app has.
- **Checks**: a finding with nothing stored for the catalog or Intune (an
  earlier audit's) no longer shows "Catalog (blank) / Intune (blank)".

## 2.38.4

**Checks shows what differs side by side, the catalog can assign to All users
and All devices, and lists no longer jump when you open them.**

- **Checks - "Differs"**: the two cut-off Catalog / Intune text columns are one
  column with a chip per field that differs. Point at the chips (or Tab to them
  and press Enter) for a card with the fields side by side - Field, Catalog,
  Intune - the changed part marked, "(blank)" spelled out, and Open full
  compare / Take from Intune / Send settings / Send groups right there. Esc
  closes it.
- **All users / All devices**: Intune's built-in targets can be in an app's
  Required, Available and Uninstall lists as `[All users]` and `[All devices]`
  (the group picker offers them). Send groups assigns them, Take from Intune
  brings them into the catalog, and they are never looked up, created or
  reported missing in Entra ID. Intune can't exclude them, so Excluded refuses
  them. An app assigned to All devices in Intune (Company Portal, say) no
  longer shows as "Unknown assignments" once it's taken from Intune; anything
  else Intune has that the catalog can't hold is named readably instead of as
  a raw Graph type.
- **No jumping lists**: "Pick..." beside App version, "Link..." beside the App
  ID, the assignment profile lists and the Checks area filter keep one width
  when they fill in. The UI tests now open every list on every page and dialog
  they visit and fail if one changes size.

## 2.38.3

**A full GUI sweep: every page, dialog and editor state at four widths, light and
dark - what looked broken is fixed, and the tests now catch squeezed layout.**

- **Release rule** (the editor, managed updates, Change): its three fields were
  squeezed to a few pixels beside the box's heading. Fixed - and the UI tests
  now check every page and dialog they open for squeezed fields and text.
- **Apps list empty** when an app was in a later release ring and the settings
  weren't read yet - fixed.
- **Remove groups offered nothing** to remove - the list now carries each app's
  groups per role.
- **Changing a Winget ID twice quickly** (in its block row) left the commands on
  the one in between - fixed.
- **Long names**: group names pushed the editor's Available/Excluded columns out
  of the dialog (the four boxes now go 2x2, then one column on phones); app names
  pushed Stage off the Apps grid (cut with "..." now, shorter with the side panel
  open); a group name without spaces spilled out of Remove groups.
- **Phones**: Add groups and the group boxes stack; From a list shows the list
  (brought into view); a group's apps table scrolls sideways with Unassign whole;
  the Updates toolbar and the Alerts select fit.
- **Store apps**: no empty command fields, detection rule or empty box - the Store
  installs and detects them.
- Smaller: Settings > Defaults cards full width; "Ready to send?" marks keep
  their shape; the setup guide's steps without divider lines; nothing shows
  above the editor's tabs while scrolling; App ID shows its focus; the managed
  updates note below its label; room between the detection Type field and its
  blocks; the sign-in page follows the system's dark mode; "Scheduled tasks need
  Windows" (it said "To do undefined"); a missing space on Updates.

## 2.38.2

- **Recommended apps: nothing ticked by default** - each app is chosen.
  The eight nearly every organisation deploys (Firefox, Chrome, 7-Zip,
  Acrobat Reader, Notepad++, VLC, Java 25, the Visual C++ runtime) say
  "common" instead.
- **TeamViewer Host and TeamViewer QuickSupport** in the list, right after
  TeamViewer: Host on users' PCs for unattended support, QuickSupport for
  support the user starts; the full TeamViewer for the support team.

## 2.38.1

**More recommended apps, and the list looks right while it scrolls.**

- **64 apps** in Add apps > From a list > Recommended apps (was 28), in
  clearer categories: Browsers, Files and documents, Communication, Remote
  access, Cloud storage, Passwords, Media and design, Runtimes, IT and
  developers. New among them: Microsoft Teams, Slack, Thunderbird, PDF24,
  PDFsam, Acrobat Pro, Everything, TreeSize, OpenVPN, WireGuard, AnyDesk,
  TeamViewer, Dropbox, Google Drive, Box, Bitwarden, 1Password, IrfanView,
  GIMP, Inkscape, Audacity, OBS Studio, Creative Cloud, Figma, Miro,
  Notion, Power BI Desktop, .NET 9, Python, Node.js, Azure CLI, Azure
  Storage Explorer, SQL Server Management Studio, Postman, Wireshark. Every
  ID checked against winget's index; licensed ones say so.
- **Java 25** (Eclipse Temurin) is the ticked Java now - the current
  long-term version; 21, 17 and 8 stay there for apps not certified on it.
  Still 8 ticked by default.
- Not in the list: what Windows or Microsoft 365 bring (Edge, OneDrive,
  Office), and VPN clients winget doesn't have (FortiClient, Cisco Secure
  Client).
- **Fixed:** a category heading stayed at the top of the list while it
  scrolled, over the column names. The column says "App" for this list.

## 2.38.0

**Recommended apps to start with, and a full sweep (security, bugs, UI)
since 2.28.5 - everything it found fixed.**

### Recommended apps
- **Add apps > From a list > Recommended apps**: 28 Winget apps most
  organisations deploy, by category, each with why. Ticked: Firefox,
  Google Chrome (the enterprise MSI), 7-Zip, Adobe Acrobat Reader,
  Notepad++, VLC, Java 21 (Eclipse Temurin - no Oracle licence needed) and
  the Visual C++ runtime. Also there: Firefox ESR, SumatraPDF, LibreOffice,
  Paint.NET, Greenshot, Java 17 and 8, .NET 8, Zoom, Webex, Citrix
  Workspace, KeePassXC, PowerShell 7, PowerToys, VS Code, Git, WinMerge,
  PuTTY, WinSCP. Every ID checked against winget's index.
- The list tab has its own **Managed updates** box (the Settings default) -
  apps added from a list never got managed updates before.

### Security
- **Sign in with Microsoft couldn't be blocked any more.** /auth/login
  needs no sign-in; 50 calls in ten minutes refused every new sign-in (with
  the password off: everyone locked out). Now at most 5 under way per
  client, and the oldest goes when 200 are.
- **Get new installer only takes an installer of the same type**: a link
  to a .zip, .msix or anything else never replaces the folder's .exe or
  .msi, and the download's first bytes must say .exe (MZ) or .msi. The same
  for the nightly download. The question says when the signature can't be
  checked (the server - Windows does that).
- **Different names, one packages folder** ("7-Zip", "7 Zip", "7.Zip"):
  refused when adding or duplicating - one could delete or replace the
  other's installer.
- Install commands from an uploaded folder quote paths with spaces ("My
  App\install.ps1" ran ".\My").
- The server warns when the trusted proxy has no address (wrong passwords
  would be counted for everyone); deploy-ica.sh --no-proxy says to set
  ICA_TRUSTED_PROXY. Two pieces of one upload sent at once are taken one
  after the other.

### Bugs
- The installer's own name was lost on a cached read - the check of a
  detection rule by name almost never ran.
- **Use as the detection rule** takes the name without its version ("7-Zip
  24.09 (x64)" is "7-Zip"), so the next version is found too - and a
  release now moves the version that rule looks for, so a managed own
  package with it can still be released.
- **Retiring** an app also uninstalls and deletes the MSI line-of-business
  app it replaced, when that is still in Intune.
- Uploads into a packages folder and retiring the MSI app don't hold the
  catalog lock the whole time (other saves waited and failed) - only the
  catalog write does.
- The setup file suggested for a folder is never an uninstaller, and a
  setup-named installer or an .msi comes before a plain .exe that is merely
  higher up (Setup\setup.exe before a top-level vcredist). Package itself
  no longer takes an Uninstall.exe as the setup.
- The editor's "setup" mark names the file Package really uses.
- Duplicate app keeps the release rule, automatic release, download address
  and the name Windows lists the app under.
- Get new installers doesn't list an app again whose new installer is
  already in its folder. For a PSADT app it lands in Files\.
- Add apps: emptying both group lists clears a profile's exclusions too.

- **Faster on Windows PowerShell 5.1**: 2.37.0 rebuilt every answer from
  plain values there - the Apps list of 500 apps took 7.7 s instead of
  about 5. Now only an answer that needs it is rebuilt (plain JSON fails or
  carries a file's PSPath).

### UI
- Menus: Escape gives focus back to what opened them; arrow keys skip
  hidden items, Home/End work; the server's Sandbox test menu no longer
  takes focus back from where you clicked, and closes when you Tab out.
- Updates: Get new installers moved into the toolbar's More (it pushed the
  toolbar off a phone screen).
- Send to Intune: package warnings in the warning color, kept while it is
  sent. Add and send's summary: one item per line, focus on Send, no
  greyed-out "Send the 0 ready", Build can't be pressed twice.
- "New apps get" lists profiles as they are typed and keeps the choice
  through a rename; on its own line.
- Get new installers ends with only Close; Sandbox results: each button
  says which entry it takes, one primary, the others off once one is used.
- Package files: columns line up, no "Use as setup" on Uninstall.ps1,
  delete asked as a dangerous step. "Winget package to watch" moved below
  the release rule (two Winget ID fields one above the other were
  confusing).
- Add apps: a name the catalog has turns Add off and offers Open it; small
  files show in KB.

## 2.37.0

**Windows PowerShell 5.1 made safe for every answer, new installers in
one go, and a shorter menu.**

- **Every answer the page gets is plain values on Windows PowerShell
  5.1.** 5.1 writes what PowerShell hangs on a value into the JSON too -
  text read from a file carries its path, drive and provider, many levels
  deep - and the answer then fails (2.36.0 fixed one case, the Sandbox
  log). The server now rebuilds each answer from plain values on 5.1 first,
  so no page can run into it. PowerShell 7 (and the server version) leaves
  those out by itself.
- **Updates > Get new installers...**: every app with its own installer
  that watches a winget package and has a newer version there, in one
  list - each downloaded into its folder one after another (SHA256 as
  winget gives it), then **Release...** (managed) or **Open** (set the App
  version, Package and send) beside it.
- **A shorter More menu**: what can never apply to the selected apps isn't
  listed (Sandbox, Package and Get new installer for Winget apps; Take
  winget's version and Fill in details for own installers; Promote,
  Withdraw, Roll back and clean-up without versions to act on), and a
  section with nothing left loses its heading. What could apply after a
  step stays, greyed out with the reason (Release new version: turn on
  managed updates).
- **Fixed: Fill in details from winget was always greyed out** in the
  menu. "Fill in details" moved from Groups to Package & Intune.
- **The server's side panel has one Sandbox test... button** - download
  the test, or upload its result - instead of two.
- Tested: the last step of Add and send (the summary's Send sends only the
  ready apps, with their groups; Intune's answers stood in for in the
  page), and Get new installers.

## 2.36.0

**New versions of your own packages, the server's Sandbox results, and a
check before sending.**

- **Watch winget for new versions** (an app with its own installer; the
  editor, next to the release rule): a winget package with the same app,
  only watched - devices still install your package. The Apps list shows
  "→ newer" when winget has one (Checks > winget, the nightly run), and
  **More > Get new installer** downloads it into the app's folder under the
  installer's own name - used only if its SHA256 is the one winget gives
  (and on Windows, if the installer there was signed, by the same
  publisher). Then Release new version (managed) or Package + send.
- **Sandbox results on the server**: "Upload test result..." in the side
  panel takes the result.json that Start-Test.ps1 wrote on the PC - shown
  like a test run here, with **Use as the detection rule**. Start-Test.ps1
  says where to upload it.
- **Before sending: what doesn't fit together** in an own package - a
  command running a file the package doesn't have, the chosen setup file
  gone, detection looking for another product code, a newer version or
  another name than the installer's, the App version not the installer's.
  Warnings, not blockers: in Send to Intune, in Add and send's summary
  ("Ready - check", with Fix...) and in Checks (area Package).
- The installer's own name (MSI ProductName, an .exe's version block) is
  read for that check.
- **Fixed: a Sandbox test's progress in Windows PowerShell 5.1.** The
  answer carrying the test's log failed there (5.1 wrote the log file's
  provider details along with its text), so the result never showed.
- Tests for what 2.35.0 left out: the deploy plan's warnings against fake
  Intune answers, "Use as the detection rule" clicked in the page, the
  app's own Uninstall.ps1 following the name, and an .exe's version block
  read from a file across the read boundary.

## 2.35.0

**Adding apps takes fewer steps, and makes fewer duplicates.**

- **Add and send** beside Add (Add apps): it adds the app, builds its
  package, then shows a summary - who gets each app, and Ready or what it
  lacks, with **Build** or **Fix...** (the editor, at that field) - and
  **Send the N ready** to Intune with their groups. It needs a connection;
  without one it is off and says so.
- **Duplicate warnings while adding**: a name that's already in the
  catalog, or an app of that name already in Intune and not linked (link
  it in Checks instead of sending a second one). Winget search marks such
  packages "in Intune".
- **Duplicate app** (the app's menu): a copy with the same groups,
  settings, detection, requirements and icon under a new name - no App ID,
  no supersedence.
- **A default assignment profile** for new apps (Settings > Assignment
  profiles, "New apps get"): Add apps and the editor start with its
  groups, its exclusions too. A profile's exclusions now carry over when
  it is picked in Add apps.
- **Better .exe detection**:
  - The name, publisher and version an installer states about itself
    (Inno Setup, NSIS, ...) are read on the server too, not only on
    Windows.
  - A Sandbox test now records what Windows lists after the install. The
    result shows it with **Use as the detection rule**: a script rule for
    that exact name, that version or newer. An Uninstall.ps1 this app
    wrote looks for the same name. Start-Test.ps1 (the server's Sandbox
    package) prints the name.

## 2.34.0

**Upload whole folders (or a .zip of one) to build the .intunewin** - also
on the server, where the packages folder can't be reached otherwise.

- **A folder, a .zip or a single installer** - in the editor ("Upload an
  installer or .zip...", "Upload a folder...", or drop it on the package
  box) and in Add apps > Installer (drop a folder, or "choose a folder").
  Subfolders come along.
- **The setup file is suggested** (the top of the folder first: a PSADT 4
  launcher, install.ps1, a setup/install installer, an .msi, an .exe) and
  can be changed; the commands, detection rule and version are made from
  it - only where still empty. Package uses that file, in a subfolder too.
- **Replace or add** when the app's folder has files already - asked, not
  guessed. (A new installer of an app with managed updates still goes
  through Release new version.)
- **The packages folder as a list** in the editor: each file and its size,
  which one is the setup file ("Use as setup"), delete a file, and when
  the package was last built.
- **Safe unpacking:** every path is checked (nothing can land outside the
  app's folder - no "..", no root or drive), symbolic links are skipped,
  Mac clutter (__MACOSX, .DS_Store) left out, and at most 5000 files and
  8 GB, counted as they are written.

Fixed:

- **Packages now hold the app's whole folder.** An installer app was built
  from the setup file alone - its other files were left out, among them
  the Uninstall.ps1 an EXE app's uninstall command runs (so that uninstall
  failed on the devices). Rebuild such packages (More > Package) and send
  them again.
- A package no longer contains the .intunewin built before it (script apps
  were packaged with their folder as it was).

## 2.33.0

**MSI line-of-business apps can move to Win32.** An app taken over from
Intune that Intune has as an *MSI line-of-business app* (its own MSI type)
came into the catalog without its .msi - Intune never gives it back - and
couldn't be built or sent: this tool sends Win32 apps, and Intune can't
turn an MSI app into one. Now, the way Microsoft recommends:

1. **Upload the installer right in the editor** (Basics - "Upload the
   installer..."), on the server too. It goes into the app's packages
   folder and fills in what is still empty: the install and uninstall
   commands, the detection rule (MSI product code), the version and the
   publisher. What the app already has is kept.
2. **Send to Intune creates it as a new Win32 app** with its groups. Send
   asks Intune for the linked app's type first; the plan says "Create as
   Win32" and why. The catalog then follows the Win32 app.
3. **Retire the MSI app** from the app's side panel, once the Win32 app has
   its groups - asked first, and only if Intune still says it is an MSI
   line-of-business app. It is deleted from Intune; devices keep the
   software (the Win32 app finds it by the same MSI product code), so
   nothing is uninstalled and installed again.

Also:

- **Its type is said as it is:** "Windows MSI line-of-business app"
  instead of "Windows app (Win32)"; the side panel and the editor explain
  what to do with one.
- Push settings to an MSI line-of-business app is refused with why (its
  settings can't be pushed as a Win32 app's).
- New tests: the type helpers, the installer upload (filled in, kept,
  refused), retiring the MSI app (only an MSI app, only once replaced) and
  the editor upload in the browser.

## 2.32.2

- **Fixed: the side panel's More... did nothing.** It opened the actions
  menu - and the same click closed it again at once.
- **The icon's More... is a real menu now** (it was a drop-down whose
  entries were mostly greyed out with the reason only in a tooltip, so
  picking one seemed to do nothing). What can't be done yet says why under
  its name - in every More menu.
- **The Intune App ID where you look for it:** in the side panel in full,
  with **Copy** and **Open in Intune** (the app's page in the Intune admin
  center); and as an optional **App ID** column in the list (view menu >
  Intune App ID). Hovering a row still shows it too.
- **Fixed: downloads failed on Windows PowerShell 5.1** (the Sandbox test
  zip, helper scripts) - the random link name used a call that only
  PowerShell 7 has. Found by the new Sandbox test.
- The Sandbox test in the server version (a zip for a Windows PC with
  Windows Sandbox) now has a server test of its own.

## 2.32.1

A sweep of 2.29 to 2.32 (the folds, menus and in-place edits):

- **A new Winget ID rewrites the generated commands** - in its row on
  Install & detection or on Basics. Before, the commands kept the old ID
  (and the blocks then showed them as your own command). Commands edited by
  hand are left as typed.
- **A save refused for something folded away opens it:** dependencies or
  supersedence, the detection rule, the requirements, or the release
  rule's download address - the message and the field are both in view.
- **Groups looks again** after the connection is set up, instead of still
  saying it needs one until the app restarts.
- **The new More menus** (Updates) move with the arrow keys like the
  other menus.
- **Clicking a field right after an editor tab** keeps the focus there -
  before, the tab moved it to its first field a moment later, so typing
  could land in the wrong field (Required instead of Available).
- The blocks' tooltips say the Winget ID, version and Install for are
  changed right there (not "set on Basics").

## 2.32.0

Each thing said once, and controls only where they can do something:

- **No "no connection" banner on every page.** The sidebar badge says
  "Not connected - set up" and opens the setup guide; each page says what
  it can't do without the connection.
- **Settings > Connection:** the Entra ID buttons are in the setup guide
  while it is being set up - the row under the connection appears once it
  is (a new certificate, the permissions again later). The guide folds
  away when setup is complete. Choosing a certificate is the first item of
  the **Certificate** menu - one button beside the thumbprint.
- **Updates:** with no app on managed updates, just the message - no zero
  tiles or empty column headers. Check downloads and Compliance report are
  under **More**; Reload is an icon.
- **Checks:** "Deployed apps in detail" and "Ask winget" are under
  **Options** next to Run checks; with no findings, what wasn't compared is
  said once (in the empty state).
- **Groups:** not connected and no group in the catalog - one message with
  **Set up the connection** instead of controls that can't work. Reload is
  an icon next to the search; the selection hint is the list's tooltip.

## 2.31.0

Quieter everywhere - said once, and what most people never change folded:

- **Home:** "Not connected" is said once, in Getting started - not again
  in Needs attention or the banner (other pages keep the banner). An empty
  catalog shows no zero tiles, and Shortcuts appears once Getting started
  is done.
- **Apps list:** Columns, rows and the mouse-and-keys hint are in one icon
  menu next to Reload and Recent changes; **Save view...** only shows when
  there is a search or filter to keep.
- **Editor, Basics:** the release rule is one line ("The rule from
  Settings: 3 days per ring, at most 5 % failed, at least 1 device" -
  **Change**); the App ID reads as plain text; the icon has **Choose
  image...** and one **More...** menu (from Intune, find one, remove).
- **Add apps:** who gets the new apps is one line ("Who gets it: nobody
  yet") - **Choose** brings out the profile, the groups and favourites.

## 2.30.0

- **The editor has 4 tabs instead of 6.** Install & detection holds all of
  how the app installs: the commands, the detection rule, the requirements,
  then dependencies and supersedence - in one column.
- **What most apps never change shows as one line,** with **Change** to
  bring the fields out:
  - *Detection* of a winget app: "Made for winget - installed when winget
    lists <ID>" (**Set a rule of its own** for anything else). Apps with
    their own package show the detection fields as before.
  - *Requirements*: "Windows 10 22H2 or newer · x64 · for the device ·
    60 min · restart: by return code · 7 return codes".
  - *Dependencies*: "Installs on its own · supersedence as Intune has it".
  The Ready checklist, a required field and "go to the field" open the
  part they need by themselves.
- **Install & detection: changed in place.** The Winget ID, the version
  (newest or pinned with managed updates) and who it installs for are
  changed right in their rows - no more jumping to Basics or Requirements.
  They write into the same fields as before, so Save, the checks and the
  commands follow as they always did.
- **Calmer rows:** no icons, no tinted rows - label on the left, value or
  control on the right.
- **Fixed: changing Install for now rewrites generated commands.** Before,
  switching to User (or back) left `--scope machine` in the winget command
  until the install method was chosen again. Own commands are left as
  typed.

## 2.29.2

- **Add apps opens on the kind you added last** (Winget, installer, script,
  PSADT or a list). Opened for a kind (an installer dropped on the window,
  the command palette), it opens on that one as before.
- **The UI tests clean up after themselves:** the `data` and `init` folders
  a run creates are removed again, so the next run starts clean. Folders
  that were there before the run are left alone.

## 2.29.1

- **The shared Winget package builds itself.** `init.intunewin` is built
  when it is missing - at start, before a send, a release and in the
  nightly check - instead of being a step you have to remember. The
  Packaging card says when it was built; the button there rebuilds it.
- **Getting started lists the steps already done** in place (ticked, title
  only), so you see where you are in the whole list.
- **Install & detection is quieter.** The parts the tool writes the same
  for every app fold into one line ("4 fixed parts - the same for every
  app"), click to show them. The raw install/uninstall commands and the
  detection script fold under the blocks ("as Intune gets them"); they
  open by themselves when there are no blocks, the app is your own, or you
  edit as text. The colour legend is gone - the icons keep their tooltips.
- **Add apps: the button names what it adds** ("Add 2 Winget apps", "Add
  installer", "Add script app", "Add PSADT app", "Add 3 from the list").
  Only the open tab is added; what is filled in on the other tabs is left.

## 2.29.0

- **Sign in with Microsoft (the server version).** People sign in with their
  own Entra ID account instead of the shared admin password: Entra ID asks
  for the password and the second factor, so your MFA and Conditional
  Access rules apply. Only members of one Entra ID group get in (checked at
  each sign-in, nested groups included). The history says who changed
  what; the sign-out button says who is signed in.
  - Set up in **Settings > Connection > Sign-in**: the group, on/off, and
    whether the admin password still works. The password can only be
    turned off from a session signed in with Microsoft - the new way in is
    proven first. `ICA_PASSWORD_SIGNIN=1` in `.env` is the way back in.
  - Uses the connection's app registration and certificate (no client
    secret). The **Entra setup script** adds the redirect URI
    `https://<name>/auth/callback` to it.
  - OpenID Connect code flow with PKCE; the ID token is checked (app,
    tenant, issuer, nonce, times); the browser picks the session up with a
    one-time code that never reaches a server. Tested end to end against a
    stand-in for Entra ID (PKCE, the certificate's signature, wrong app,
    wrong nonce, cancelled, not in the group, codes used twice).
  - The sign-in page shows **Sign in with Microsoft** and/or the password,
    and says plainly why a sign-in didn't work.

## 2.28.7

- **Product code: detection and uninstall checked against each other.** An
  MSI app is found and removed by its product code; after an update (a new
  MSI) both must be the new one - detection on the old code says "not
  installed" for ever, an uninstall with the old one removes nothing. When
  they differ, the editor says so under the detection rule and in "Ready to
  send?", with a button for either direction. Not tied together silently:
  they can differ on purpose.
- **The history reads as text.** A detection rule is shown as the editor
  says it ("MSI product code {...}, version 26.06 or newer", "File
  %ProgramFiles%\7-Zip\7zFM.exe, version 24.08 or newer") instead of its
  JSON - in the app's history, Recent changes and the version comparison.
  Recent changes names an app once (it was in the group's line and again
  over its changes).
- **Times in the viewer's own time.** The run list, Home's last run, the
  backups in History and their comparison came as the server's local time
  without its zone, and a browser in another zone read them as its own
  (the same dialog showed one save at 17:01 and 18:01). They come with the
  server's offset now and are all shown the same way. The nightly run's
  time is the server's clock - from another time zone the page says so
  ("server time (UTC+1)").

## 2.28.6

A sweep of the whole app (security, bugs, UI - with every preview checked
against the real data).

- **Previews that said something else than the data:**
  - An app without groups showed "Ready to send - Everything is set" in the
    list and the side panel, while the editor said "4 of 5 - no groups".
    The list now says **Ready - no groups**, with Groups... as next step.
  - The editor's "Ready to send?" list kept "Its installer is packaged"
    when the install command named another installer than the one in the
    packages folder (an MSI file block changed) - it says so now.
  - Home said "last nightly run" for any run (fast track too) - now "last
    managed-updates run".
  - History: Restore was enabled for copies the catalog didn't record (it
    refused them anyway); a batch-edit preview brought back from the tray
    is made again.
- **The server's nightly run never looked for new winget versions** (it
  asked for winget.exe, which Linux hasn't) and reported a failure every
  night - it asks winget's package index now, so automatic releases work.
- **Switching the server's schedule on** after its time started a real run
  at once - today's now counts as done, the first is at the time tomorrow.
- **A refused Save changed nothing** - before, a bad group name was refused
  after the update rules were already applied.
- Settings > Connection: deleting an old certificate no longer puts the
  saved thumbprint back over a new, unsaved one. The setup guide is drawn
  for the server as soon as that is known; the server refuses the desktop's
  sign-in jobs. Help texts point to Settings > Connection (the removed
  cards were still named).
- winget: descriptions over several paragraphs are read whole; installers
  named in capitals (Setup.MSI) are found on the server; XP... Store IDs
  aren't offered for the winget-command switch.
- **Security (server version):** before signing in, a request may carry
  4 KB and has 3 seconds (16 request slots instead of 8); wrong passwords
  are counted per client only as the HTTPS proxy reports it
  (`ICA_TRUSTED_PROXY`, default `nobs-proxy`), IPv6 per /64.
- **CI and release:** the tests run with a read-only token; the signing
  secrets reach only the signing step; the version is passed as data and
  checked; a released image is never overwritten.
- UI: the side panel's Sandbox test is the download on the server; the
  theme says "follows the system"; an unknown page goes to Home instead of
  a blank one; side panel, batch edit and Add apps fit on a phone;
  "Install and uninstall commands".

## 2.28.5

- **Dependabot as in our other apps:** weekly instead of monthly, and now
  also for the Docker base image (`mcr.microsoft.com/powershell`) - a new
  version arrives as a pull request. Still bumped by hand:
  Microsoft.Graph.Authentication in the Dockerfile (PowerShell Gallery) and
  Playwright / axe-core in the UI test.

## 2.28.4

- **Settings > Connection in one form.** The certificate is handled where its
  thumbprint is: **Choose...** beside the field, and a **Certificate** menu
  (create, import a .pfx, download the .cer, open the folder, delete one).
  The Entra ID actions sit in an "In Entra ID" box under it - on the server
  the Entra setup script and Grant consent, on the desktop Upload, Add
  required permissions and Check certificates. The separate Certificate
  and API permissions cards are gone; Setup guide moved to the right.
- **The setup guide on the server** offers what works there: Choose /
  Import a .pfx / Create new for the certificate, and the Entra setup
  script for the certificate and the permissions in Entra ID (it clicked
  the desktop's Upload and Add permissions before).
- **Home uses the whole width** of the window (it stopped at 1180 px).
- **Prerequisites isn't shown on the server**: the image brings the Graph
  module, there is nothing to check or install.
- Home: a nightly run's problem that isn't about one app no longer starts
  with "(all):".

## 2.28.3

- **One button size per row.** The editor's field buttons (Choose image,
  From Intune, Find one, Remove, From an app on a PC, Add an app) and
  Settings' Add a return code / Add a ring are the size of the field
  buttons beside them (Find..., Link..., Choose...); the small size stays
  for table rows, lists, toasts and panels. Groups: the buttons under the
  list line up.
- **Editor:** "Ready to send?" without the extra space above its title; an
  empty dependency list has its note inside the box; on a phone the parts
  scroll on one line and Cancel/Save stay on the right.
- **The nightly run's time** reads the same in the sentence as in the time
  field (12- or 24-hour, as the browser shows times).
- **Groups:** the search box's text isn't cut off; the "set up the
  connection" note shows once, under the select.
- Winget IDs in the search results break at their dots, not mid-word;
  two-column fields line up when one label wraps.

## 2.28.2

A sweep of the whole app (security, bugs, UI), mostly the server version.

- **Security (server version):**
  - Every request has a deadline: someone sending a body a byte at a time
    could hold all request slots and freeze the server without signing in.
    Bodies larger than a sign-in are read only for the open session.
  - Wrong passwords are counted per address (as the proxy saw it): someone
    guessing can no longer lock the admin out, and many guesses at once
    don't get past the limit.
  - An installer's name can't break out of the comment in the Sandbox
    starter script (it could have run a command on the PC outside the
    Sandbox).
  - `localhost` is answered only from inside the container: another
    container on the proxy's network has to go through the HTTPS proxy.
- **Bugs:**
  - Saving Managed updates or Nightly run turned the server's nightly run
    off and set its time back - only Schedule sets them now.
  - .exe installers had no version on the server - it is read from the file.
  - Working files (staged installers, Sandbox zips) are on the data volume,
    not the small /tmp in memory - large installers fit.
  - Open in Entra, What's new and the coffee button open in your browser on
    the server version; folder actions aren't offered there.
  - winget's index: one download at a time for sure; without the CDN, a
    failed download isn't retried for 30 minutes (searches don't wait).
  - The server always packages with the built-in packager; the session's
    state is locked against requests at the same time; Linux folder paths
    are accepted; msiinfo can't hang on its errors.
- **UI:** app icons have their colours again (the page's security policy
  refused how they were set); the server's texts say "the server", not
  "this machine"; menus stay inside the window; settings and Add apps tabs
  scroll on phones; fast-track runs are labelled in the run list; Groups
  says why a search failed; a toast shows above a dialog opened after it.

## 2.28.1

- **The server version: scripts for what needs a Windows PC.** These download
  from the page and run on a Windows PC (right-click > Run with PowerShell):
  - **Entra setup script** (Settings > Connection): you sign in on the PC; it
    adds the chosen certificate and the API permissions to the app
    registration, then opens the page for the admin consent - the desktop
    version's Upload to Entra / Add permissions.
  - **Sandbox test** (app menu > Download a Sandbox test): a zip with the
    package, the test and `Start-Test.ps1`, which opens Windows Sandbox and
    says how the install and the detection went.
  - **Detection from an app on a PC** (editor > Detection): a script lists
    the PC's installed apps; the one you pick goes to the clipboard, pasted
    back it becomes the detection rule.
  - **A PC's apps** (Add apps > From a list): a script runs `winget export`
    on the PC; its file is chosen in From a list as before.
  Download links are single-use and expire after 5 minutes.

## 2.28.0

- **The server version: the app as a Docker container.** The same app, on a
  Linux server next to NOBS Inventory, behind its shared HTTPS proxy -
  `sudo ICA_HOST=apps.example.ch ./deploy-ica.sh` sets it up (image
  `ghcr.io/monsama/intune-app-catalog`), see docs/docker.md. The nightly
  run and the fast-track runs happen on the server: no PC has to stay on.
  - **One admin, one session**: the admin password is a Docker secret;
    signing in ends a session that is open in another browser (it goes
    back to the sign-in page and says why); a session also ends after 2
    hours idle and 12 hours after sign-in; five wrong passwords in a
    minute pause the checks for a minute; Sign out top right.
  - **winget without winget**: search, versions, details, installer links
    and fill-in come from winget's own package index (the same source
    winget reads, from cdn.winget.microsoft.com), refreshed every 6 hours.
  - **The certificate** lives in the server's store on the data volume:
    import the .pfx you have, or create one and download its .cer for
    Entra ID (adding it and the API permissions there is done by hand -
    the server can't sign you in to Entra ID).
  - MSI product codes and versions are read with msitools; packages are
    built with the built-in packager; the deployment steps run with
    PowerShell 7 (the fake-Graph step tests now also run on Linux).
  - Not in the server version: the Windows Sandbox test, Detection from an
    app on this PC, Read this PC's apps, Open folder, IntuneWinAppUtil.exe.
  - The apps you have: send them to Intune from the desktop version, then
    Checks > Add to catalog on the server.
  - The container is read-only and runs without rights; everything it keeps
    is on the volume intune-app-catalog-data. scripts/update-ica.sh updates
    (with a backup, and back again when unhealthy), scripts/backup-ica.sh
    backs up, scripts/docker-smoke.sh tests an image; CI builds and tests
    the image on every push, a release publishes it.
- The desktop version reads certificates through .NET's store (the same
  lists as before) and MSI files through one helper - no change in use.

## 2.27.8

- **A fixed header bar above every page**: the page's name on the left,
  coffee and theme on the right, on the sidebar's colour with a hairline
  under it, the height of the sidebar's brand row. It stays at the top
  while the page scrolls; the two buttons are always in it (on wide
  windows they used to move into each page's own toolbar). Its hairline
  runs on under the logo, so one line goes through the full width of the
  window (also with the narrow icon sidebar).

## 2.27.7

- **Dropdowns look the same everywhere.** One style for all 41 of them on
  every page, Settings section, dialog and editor tab: the app's own
  chevron (the browser's arrow looked different on every system), regular
  text (27 had taken the bold of their label, 12 hadn't), the same size,
  corners, colours, hover and focus; the editor's block rows use the same
  look at a row's height. The open list follows the theme too.

## 2.27.6

- **Script apps written another way get their blocks.** Commands like
  `%SystemRoot%\sysnative\WindowsPowerShell\v1.0\powershell.exe
  -ExecutionPolicy Bypass -NoProfile -File install.ps1` (switches in any
  order, with or without `.\` or quotes, any script name, with arguments)
  are shown as a PowerShell script with its Install and Uninstall scripts
  to open in the code editor - the commands themselves stay exactly as
  they are. Before, only the app's own form was recognised and everything
  else was "an own command".
- **The code editor opens any .ps1 in the app's package folder** (it took
  only Install.ps1, Uninstall.ps1 and Invoke-AppDeployToolkit.ps1, spelled
  exactly so - install.ps1 was refused); its tabs list every script there.
- **Edit as text opens the code editor**: for the install and uninstall
  command, with a tab for each, colours, find, the 1024-character count
  and Apply; for the detection script, with the parse check.
- **Winget: the Install row links to the Winget ID** (it looked locked,
  but the ID is set on Basics); its tip says why -e, --source winget and
  --silent are always there. **"Written in an older form"** has a
  "Write today's form" button - the same values, rewritten in one click.

## 2.27.5

- **The editor, the same pass as Add apps.** Every tab starts its card
  and heading at the same height (Details sat lower because of its Fill
  button, Requirements and Dependencies 12-24 px lower); the install card
  and the detection rule card no longer share an edge; Description and the
  Publisher row, Architecture and its tick boxes, and Managed updates and
  Install with have room between them; this app's release rule has its
  heading inside the box instead of cut into the border (the same for
  every such box in the app).

## 2.27.4

- **Add apps looks right on every tab.** "Fill in by hand..." sits at the
  end of the tab row instead of squeezed against the window's buttons;
  every row has the same room above it (the search hint, Start from,
  Managed updates no longer touch what's above); the Winget results and
  From a list fill the tab, and say what appears there while they're
  empty (no header strip over a blank area); Install.ps1 and
  Uninstall.ps1 are in a code font with lines kept whole; the Detection
  box has its heading inside.
- **A ticked checkbox showed no tick in some places** (Settings > Apps &
  defaults: Architecture, Allow uninstall; the editor's copies) - a field
  rule gave them padding, which pushed the tick out. Every checkbox is now
  the same 16px box everywhere; a check over every page and dialog
  confirms it.
- **Room where things touched**, found by a check over every page,
  Settings section and dialog: Packaging's "Build packages with" and its
  status lines, the platform script dialog's Run as row and its groups
  note ("Assigned to" instead of a second "Groups").

## 2.27.3

- **Home: "Install the WinGet PowerShell module" has an Install it
  button.** It installs Microsoft.WinGet.Client from the PowerShell
  Gallery for your user only (the same way Settings > Prerequisites
  installs the Graph module), into the PowerShell the app runs in, and
  winget is asked through it straight away - no PowerShell window, no
  command to copy, no restart.
- **Apps list**: tick box, icon and name sit on the same line as the
  other cells (the name used to sit a few pixels higher).
- **Home loads faster.** It now comes in two parts, asked at the same
  time: what the app knows itself (catalog, last nightly run, setup) shows
  at once; Intune's release and install counts - the slow part - are added
  when they arrive ("Reading install counts from Intune..." meanwhile).
  The Intune part is kept for 45 seconds (new at once when the catalog
  changes, a step finishes, or you press Reload), the nightly task's
  state for a minute (asking Task Scheduler took a second or more each
  time), and what an own package's installer says (version, product
  code) as long as it's the same file - Home, Updates and the Apps list
  read it often.
- **"N app(s) with details missing" no longer stays forever.** Home asks
  for a publisher, a description and an information link; when winget's
  entry doesn't have one of them, Fill in details couldn't fill it and the
  item never went away. Fill in details now says what winget lacks ("winget
  has no information link for MySQL Workbench - type it in the editor if
  you want it") and Home stops asking for exactly that until the app's
  Winget ID changes. The information link also falls back to the
  publisher's support page when winget has neither a homepage nor a
  publisher site.

## 2.27.2

- **Send settings / Deploy of a managed Winget app sent a detection script
  without the app's name** (`$NamePattern = ''`), so Checks kept reporting
  "Detection rule differs" however often it was sent. The copy pinned to
  the App version for the send now carries the app's name (and the name
  Windows lists it under), so Intune gets exactly the catalog's script.
  Send settings once more for the managed apps already in Intune - a
  re-check then finds nothing. Devices weren't affected beyond the
  detection falling back to winget's list.

## 2.27.1

- **Checks > Compare**: a finding where the catalog and Intune differ
  (settings, detection rule, return codes, groups, dependencies) has a
  Compare button - catalog on the left, Intune on the right, the
  differing lines and characters marked. A detection script is spread out
  line by line instead of one long JSON line. Tick several findings and
  Compare steps through them; Take from Intune / Send settings / Send
  groups are right there.
- **Checks**: the fix buttons stay in the toolbar while there are
  findings (greyed out until something is ticked), so ticking a finding
  no longer pushes the table down.
- **Creating a group**: the few seconds Entra ID needs before a new group
  can be read no longer log red `[GRAPH] ... FAILED ... NotFound` lines;
  the wait says "Entra ID is still copying the new group (normal)".
- **Groups page: search all of Entra ID.** The list showed only the
  groups the catalog's apps use, and Open took the typed text as an exact
  name - so searching for "intune" opened a new, not-yet-created group
  called "intune". Now **Search Entra ID** (or Enter, or "All groups in
  Entra ID" in the list's picker) lists every Entra ID group whose name
  contains the text, `*` as a wildcard, with its kind (Security, dynamic,
  Microsoft 365) and how many catalog apps use it. A search with no match
  in the catalog offers the Entra ID search in one click; with no groups in
  the catalog yet, the page starts on Entra ID's list. New group still
  starts a new one.
- **A group just created shows as created.** Entra ID's search by name
  lags behind a new group for a while, so the page re-read it and said
  "Not in Entra ID" - and Create group again could have made a second one
  with the same name. The app now keeps the new group's ID for 15 minutes:
  the page shows it by that ID ("Just created" while Entra ID catches up,
  then its members), the list counts it as there, and saving it again
  updates that group instead of creating another.
- **Home shows what's running.** A Home button that starts something
  (Take winget's versions, Switch them, Fill them in, ...) spins and says
  "Working...", a bar moves under its row and the card's header says
  Working... - through Home's own refreshes, until it has finished. Check
  everything now spins too ("Checking...").

## 2.27.0

- **Switch from Winget-AutoUpdate**: an app whose catalog entry has no
  Winget ID takes the one its WAU command installs (`-AppIDs
  "OpenJS.NodeJS"`) and is switched. When the catalog's Winget ID is
  another one than the command's, the message now names both, so you can
  set the one you want and switch again - nothing is guessed.
- **Apps list**: an app without an icon shows its first letter on a colour
  of its own, instead of a grey square that looked like a checkbox (rows
  are picked by clicking them; Ctrl or Shift for several).
- Checkboxes everywhere are drawn by the app: a thin outlined box, blue
  with a white tick when ticked (the browser's dark-mode box was a solid
  grey block).
- **Side panel of a Microsoft app** (Microsoft 365 Apps, Company Portal
  before it's set up as a Store app): no Version picker (there's no version
  to pick), no group fields while it isn't in Intune from here (nothing to
  send them to), and no "Next step: Edit" that only opened the editor
  again. Store apps don't show the Version picker either.
- **Messages after an action** (and their Undo) show sharp on top while a
  dialog is open - they were under its dimmed, blurred background and
  couldn't be clicked.
- **Apps list: checkboxes to pick several apps** - one before each app (that
  app in or out, the others stay picked; Shift for a range) and one in the
  header for every app in the view (a dash when only some are picked).
  Clicking a row still picks just that one; Ctrl/Shift+click work as before.
- **Changes to send**: an app in Intune whose settings or groups changed in
  the catalog since they were last sent shows **Changes to send**, with the
  send it needs (Send settings, or Send groups) as its next step; after Save
  a message says Intune still has the old ones, with **Send now**. Known
  for what's sent from this version on (a fingerprint of what was sent is
  kept next to the catalog); a managed app's version, commands and
  detection are left out - releases send those.
- **Reload** button in the Apps toolbar: the catalog and Intune read again.
- **Fill in details from winget** (More, for the selected apps; Catalog >
  Fill in missing details for all): publisher, description, information and
  privacy links and developer from winget, and the **owner** from a new
  setting (Settings > Apps & defaults > Owner) - only where a field is still
  empty, never the App version (managed updates pin and release it). With
  Undo; apps already in Intune then show Changes to send. New Winget apps
  get the default owner too.
  Also in the editor (**Fill from winget** by Intune details - into the form,
  kept with Save) and on Home ("N apps with details missing" - **Fill them
  in**).
- **A missing API permission** says so in one sentence ("the app
  registration is missing the API permission X ... Add required
  permissions... adds it"); the full answer from Graph goes to the log.
  Home shows **Missing API permission** until a call with it works again,
  and Diagnostics > Check permissions counts a ReadWrite permission as
  covering its Read.All.
- **Spacing in forms**: room under every section heading, and a button,
  checkbox or label after a field, list or checkbox no longer touches it
  (Supersedence, Dependencies, Return codes, Allow uninstall, rings).
- Ticked checkboxes inside labels (Settings: release window days, ...) show
  their tick - a stretching rule made them solid blue squares.

## 2.26.3

- The tenant test checklist has a section for the blocks and the code
  editor (10c), and the "renamed group" step says what the app does now.

## 2.26.2

**Bug review fixes.**

- **The app editor's blocks**: a value typed into a block and then Save
  (or Ctrl+S) is saved - it was written into the command only after the
  save. Escape with such a value asks first.
- **The code editor**: minimized and opened again, it comes back as it was
  instead of reloading over what was typed; a detection script is applied
  only to the app it was opened for; Build package's progress shows on top.
- **Ctrl+S** saves the app editor only when it's the window on top (not
  under a question, the history or the code editor); Ctrl+F no longer
  swallows the browser's find in a dialog.
- **Home**: a failed refresh keeps what was shown; a button whose action is
  still running stays disabled through the minute's refresh, and the
  refresh waits while you're on Home's buttons with the keyboard.
- **Being changed (several admins)**: works on PowerShell 7 too (times
  were read differently there), counts another user's window on the same
  PC, refuses a second start in the same window (a double click no longer
  makes two pilot apps), is taken in one step (two PCs can't both get it),
  and now also covers deploy, send groups, delete and retire.
- **Time stamps** are written the same way in every Windows language (a
  time separator other than ":" kept releases from moving on automatically).
- **Groups renamed in Entra ID**: the message points to Replace a group,
  and a rename made here moves the kept object ID with it; the IDs of
  parallel sends are no longer lost.
- winget answers with a progress spinner in front of a line are read
  correctly; WAU options in capitals (--Override) are taken; a carried
  option that makes the pinned command too long for Intune is left out.
- A package script in the ANSI code page (an older one with umlauts)
  opens with its umlauts.

## 2.26.1

**A consistency pass over every page and dialog** (dark and light, wide
and narrow):

- Every page's toolbar is the Apps page's panel now - Home, Updates,
  Checks, Groups and Platform scripts - with related buttons joined into
  one control and counts as badges.
- Checks: the coffee and theme buttons no longer wrap onto a row of their
  own; "1 selected" without the stray colon.
- Updates' tiles are Home's tiles (size, accent edge).
- One style for table headers, pills and chips (square like the rest, not
  rounded ends), and the corner sizes everywhere from the same three steps.
- Every dialog's buttons sit on a footer line, as in the app editor; one
  size for dialog titles.
- The blocks' fields are their own size again (30 px), the return-code x
  is quiet grey, the code editor marks the open file, and its file tabs are
  joined.
- Small tables no longer stretch into an empty band; with the side panel
  open on a narrower screen, the Source column steps aside so Stage stays
  readable; the Apps search box shows its whole hint.

## 2.26.0

**Commands and detection as blocks, and package scripts edited in the app.**

- **Blocks** (editor, *Install & detection*): the install and uninstall
  commands are shown as blocks - **locked** ones (dashed: what the tool
  writes the same way for every app - the 64-bit PowerShell, finding winget,
  msiexec's silent switches) and **editable** ones (this app's values),
  plus **linked** ones set in another field (the pinned version: *Install
  with*; machine or user: *Install for* - a click goes there). The command
  below is the read-only result.
  - **Winget**: extra winget options as blocks (`--override`, `--custom`,
    `--architecture`, `--locale`, `--installer-type`).
  - **MSI**: the file, public properties (`ALLUSERS=1`,
    `TRANSFORMS=Company.mst`, `INSTALLDIR="C:\Apps\X"`) and the product code.
  - **Installer (.exe)**: the file, its maker (Inno Setup, NSIS, WiX
    bundle, InstallShield, Advanced Installer - their silent switches) and
    extra switches.
  - **Script app / PSADT 4**: the scripts (open them in the editor) and
    PSADT's deploy mode (Silent, NonInteractive, Interactive).
  - **Edit as text** makes it your own command, kept exactly as typed; the
    blocks come back when it's one of their forms again.
- **Detection script as blocks**: the managed release's script (the name
  Windows lists editable, the version linked to the App version, winget
  as the fallback) and the installed-app script (name and minimum version).
  An own script opens in the code editor.
- The blocks are read from the commands and written back to them - the
  commands stay the one stored truth, a form counts only when writing it
  again gives exactly the same command, and every value is checked on the
  server (they run as SYSTEM): no quotes or shell characters, known options
  only, within Intune's 1024 characters.
- **Package scripts in the app**: `Install.ps1`, `Uninstall.ps1` and
  `Invoke-AppDeployToolkit.ps1` open in a code editor - line numbers,
  PowerShell colours, Tab, Ctrl+F, Ctrl+S. The version marker the detection
  rule reads is **locked** (grey); the script is checked as you type and
  can't be saved while it doesn't parse. Saving refuses if someone changed
  the file since you opened it, keeps the earlier one in Backups (recorded,
  so **Previous version** can trust it), notes who changed it in Recent
  changes, and offers **Build package**. Only those files, in the app's own
  package folder.
- Reviewed for security, correctness and behaviour before release: the
  version marker is checked by where it runs in the script (not commented
  out, put in a condition or after an exit), MSI values with `%VAR%` are
  quoted, links in the package folders are refused, release marker writes
  share the save lock, and the editor keeps focus, sequence and Ctrl+S to
  itself.

## 2.25.0

**Extra winget options per app.**

- The editor (*Install & detection*, under *Install with*) has **Extra
  winget options**: `--override`, `--custom`, `--architecture`, `--locale`
  and `--installer-type`, added to winget's install command - for the few
  packages whose own silent switches aren't what you want.
- They live in the install command itself and are read back from it, so
  they stay through every new pinned version, a new Winget ID or another
  install context - nothing to keep in sync.
- The command runs as SYSTEM on every device: only those options are
  taken, values are checked (no double quotes, backtick, `$`, `%`, `;`,
  `&`, `|`, `<`, `>`, `^`) and single-quoted, and anything else is refused,
  not cleaned up. Within Intune's 1024 characters for an install command.
- **Switch from Winget-AutoUpdate** carries the winget options WAU passed
  after the ID over (`--override /S` stays `--override '/S'`) instead of
  leaving them out; only options winget's own command can't take are left
  out and listed.

## 2.24.2

- **Switch from Winget-AutoUpdate** also takes WAU commands that pass
  winget options after the ID (`-AppIDs "7zip.7zip --scope machine
  --override /S"`). winget's own command installs for the machine already
  and uses each package's silent switches; any other options left out
  (such as `--override /S`) are listed after the switch, so you can check
  those apps.
- **Home refreshes by itself:** after any change made in the app, when you
  come back to the window, and every minute while it's open (so another
  admin's changes show up too) - quietly, without "Looking..." each time.

## 2.24.1

- **Switch from Winget-AutoUpdate** now also switches apps whose WAU
  commands are worded differently from this tool's (another PowerShell path,
  other quotes, extra switches such as `-Silent`): any command that runs
  `Winget-Install.ps1` for the app's own Winget ID. Only commands for
  several or other IDs are left to you. A switch that changed nothing no
  longer offers Undo.
- **Fix Company Portal** explains why: Company Portal only exists in the
  Microsoft Store, a winget package of it often fails on devices, and
  Intune's Store app type installs it, keeps it updated and reports it
  correctly - and when to skip it.
- **Apps page header:** the controls sit on one panel - a search box with
  a search icon, the view buttons (Save view, Columns, Recent changes) and
  the actions on the selected apps (Send to Intune, More) each joined into
  one control, the app count as a badge. The counters under it are one
  strip, the chosen one marked, with a green dot when Intune was read.
- **Less rounded corners** everywhere: panels, buttons, fields and dialogs
  (6, 4 and 3 px instead of 14, 8 and 6).

## 2.24.0

**Ready for several admins, other Windows languages and larger catalogs.**

- **Who is changing what:** while a release, deploy or push runs on an app,
  the Apps list shows it as **Being changed** - with the Windows user and
  PC, also when that's another admin on another PC (the markers live in the
  catalog's `.integrity` folder). **Recent changes** shows who made each
  change.
- **Groups by object ID:** the first time a group is sent to Intune, its
  Entra ID object ID is remembered next to the catalog. A group renamed in
  Entra ID stops the step with a clear message instead of failing on a
  name lookup, and a name that two groups share is never guessed.
- **winget in any Windows language:** winget's answers are read in German,
  French, Spanish, Italian, Portuguese and Dutch too (search, details,
  versions, Checks). With Microsoft's WinGet PowerShell module installed
  (`Microsoft.WinGet.Client`), it's used first - exact in every language;
  Home suggests it on a non-English Windows.
- **Faster Apps list:** a catalog of 500 apps loads several times faster on
  Windows PowerShell 5.1 (the default values no longer walk the whole
  catalog once per app).
- **Compliance report:** Updates > **Compliance report** (was Export CSV)
  adds per app whether it meets the bar - 90 % of devices on the pinned
  version and that version still downloadable - and a totals row.
- The tenant test checklist has a section for what 2.20 - 2.24 added.

## 2.23.0

**The Backups folder can't be used to slip a change into the catalog.**
The Backups folder may be a share more people can write to than the catalog
folder. What comes back from it is now only taken when the catalog itself
vouches for it:

- Every copy this app writes there (Earlier versions, the copies Undo puts
  back, retired apps) gets its SHA-256 fingerprint recorded in the catalog
  folder (`.integrity\copies.tsv`, with the catalog's permissions).
  **Restore, Undo and Restore a retired app refuse a copy that was changed
  since**, or that was never recorded (put there by hand). Earlier
  versions marks such copies **not verified**.
- **The change history moved next to the catalog** (`.integrity\history`),
  out of the Backups folder. History from before this version is still
  shown, but nothing is undone from it.
- Copies kept before this version can't be verified, so they aren't
  restored automatically; the ones written from now on are.

## 2.22.1

- **Settings > Apps & defaults**: the Architecture checkboxes take a
  field's height, so the two columns of default values line up row by
  row (Install for next to Min. memory, Minimum OS next to Min. CPU
  speed, ...).

## 2.22.0

A second full sweep - bugs, security, usability and the look - with every
finding checked before it was fixed.

**Security**
- **Groups with the same name**: Entra ID allows several groups of one name.
  Sending groups, assigning, deleting and saving a group now refuse when a
  name matches more than one group, instead of taking whichever came
  first - a look-alike group made by someone else can't get an assignment
  (or be deleted in place of the real one).
- **Undo** of one change only applies to that app's own history, and it
  no longer puts back install/uninstall commands or detection rules on
  its own (they run as SYSTEM on devices, and the history is a file in the
  Backups folder) - Earlier versions brings those back with the whole file.
- **Managed apps' commands** can't be changed through Batch edit or a CSV
  import (they follow the pinned version; a CSV could otherwise skip the
  pilot).
- **PSADT template**: every .exe, .psm1 and .psd1 in it must be signed by
  the toolkit's own signer (and .dll files validly signed), not only the
  module.
- **The generated winget command run as SYSTEM** takes winget only from its
  protected App Installer folder, never from PATH (a PATH folder can be
  writable by users). Commands made before are still recognised.

**Bugs**
- **Group boxes**: typing an existing group's exact name and pressing Enter
  added a longer, different group from the suggestions. Nothing is
  highlighted now until Down arrow is used; comma and semicolon always add
  what's typed; the list no longer opens over the fields when a tab is
  switched.
- **"only in Intune"**: a hidden app stayed selected (Enter/Delete acted
  on it), the filter couldn't be left with the dropdown, and with an empty
  catalog nothing showed - all fixed.
- **Minimized windows**: the chips go into the window on top (by opening
  order), stay clickable, sit outside the window's buttons, and no longer
  move along when a window is dragged.
- **Group description** can be cleared.
- **Versions**: the editor's list no longer shows another app's versions;
  "Other" in the side panel doesn't get stuck; a script app's version
  change says to build its package again (with a Build button).
- **Recent changes** keeps open entries open after an Undo, reads only
  what it shows, and is read again when restored; History doesn't offer
  Undo for release steps.
- Checks' group count counts each group once; a BOM in scripts read from
  Intune is removed again on Windows PowerShell.

**Usability**
- **One next step**: the toolbar no longer repeats the row's next step.
  An app in pilot offers **Next ring...** while rings are left (as
  Updates does), **Pin newest** pins winget's newest version of that app
  only, **Needs a look** opens Checks for that app (and checks it).
- **Several apps selected**: the side panel stays, with what they are and
  Send to Intune / Add groups / Batch edit for all of them.
- **One set of words**: In Intune / Not in Intune yet, Send to Intune, Send
  settings, Send groups, Take from Intune - on every page.
- **App ID** is linked by picking an Intune app (or unlinked), not typed;
  **version** fields have a **Pick...** list of winget's versions;
  **Publisher** in Add apps offers the catalog's names; **Install time**
  suggests common values.
- **Settings** shows "Unsaved changes" on a card and asks before leaving.
- Checks' fix buttons show only once findings are ticked; Updates offers
  **Send to Intune...** for apps not in Intune yet; Groups says
  **Unassign** (catalog) and **Remove member** (Entra ID); toasts that tell
  you to send groups have the button; one date format everywhere.
- The editor and Add apps keep one size on every tab.

**Look**
- Buttons, fields and dropdowns share one height (34 px), small buttons
  another (26 px); rows in the apps list are all the same height; IDs no
  longer break inside a word; checkboxes line up with the first line of
  their label; return codes and their type line up; the "?" buttons are
  all the same; the file picker matches the app's buttons; the maximized
  editor keeps its buttons at the bottom; the release-ring arrows are
  visible again.

## 2.21.1

- **The side panel's version picker works for every Winget app.** Change
  (winget's versions, newest first) was missing for an app still on the
  default settings, and the quick edit refused it; picking a version now
  gives it settings of its own (the defaults) with that version.
- **The side panel's version is one steady field**: the version as it is
  now, and opening it lists winget's versions (asked the first time),
  newest first, plus the ones kept from earlier releases and "Other" to
  type one. No button that turns into a list - nothing moves.
- **"only in Intune" shows only those apps.** It added them under the
  whole catalog list; now the list is just the Intune-only apps, and the
  count says so.

## 2.21.0

- **Recent changes.** A clock button on the Apps toolbar (and Catalog >
  Recent changes, Ctrl+K) opens every change to the catalog, newest
  first: when, from where (Editor, Batch edit, Updates, the nightly run,
  ...), what, and which apps - an action on many apps is one entry you
  open to see each app's fields, before and after. Each change can be
  undone on its own, and the last bulk change as a whole ("Undo it").
  The bar over the apps list is gone; a dot on the clock says a bulk
  change can be undone.
- **Apps > Version says which version devices get**, one way per app:
  - **pinned** (managed updates): a lock and the version - with an arrow
    when winget has a newer one to release;
  - **newest** (the winget command): devices get whatever winget has,
    its version today in grey - no arrow, there's nothing to release;
  - **not pinned yet**: managed, but the version to pin isn't set;
  - **Store**, **-** (Microsoft's own apps) and **not set** (own
    installer without a version).
- **Pick instead of typing**:
  - **Version** in the side panel: Change opens winget's versions (newest
    first) and the ones kept from earlier releases; "Other" still lets
    you type one. The editor's App version and Release new version offer
    winget's versions the same way.
  - **Publisher, Owner and Developer** (editor and Batch edit) offer the
    names the catalog already uses, so they're written the same way.
- **Group boxes**: Enter adds what's typed when no suggestion is
  highlighted (it did nothing while the suggestion list was open).

## 2.20.1

The cosmetic leftovers from the 2.20 sweep.

- **Editor > Basics**: the fields get the room; "Ready to send?" is a
  narrower column beside them that stays in view.
- **Add apps** is as tall as the tab's content (no blank band under a
  short tab), and opens near the top so switching tabs doesn't make it
  jump.
- **Groups**: the description has its own **Save** right beside it. The
  button under To add only shows when there are members to add (it says
  how many).
- **Checks**: the fix buttons sit together on a row of their own.

## 2.20.0

A full sweep: the server logic, the pages' behaviour, the layout of every
page and window, and every message checked against a real catalog (49
apps, none in Intune yet, Company Portal, Microsoft 365 Apps).

**Fixed - could go wrong in Intune**
- **Pilot and ring releases with two or more groups** were assigned to one
  made-up group named after all of them (and that group was created). Each
  group is assigned again. The nightly run's health checks and drift
  report, Settings > Diagnostics' health list and CSV import of several
  dependencies had the same cause and are fixed too.
- **Send groups keeps a release's assignment settings** (install deadline,
  restart grace period, Company Portal auto-update) for assignments that
  stay, and sends nothing when nothing differs.
- **Promote and Roll back no longer offer Undo**: Intune has already
  changed, so undoing only the catalog pointed it at the wrong app.
- **The nightly run doesn't release a withdrawn version again** through
  the test-tenant gate, and doesn't say "the newest on winget" when
  winget wasn't asked.
- **Switching from Winget-AutoUpdate**: apps in Intune without an App
  version get the winget command (managed updates once they have a
  version), so Send to Intune really updates them; apps whose WAU commands
  were edited by hand are named instead of being counted as switched.
- **A Win32 package with a Microsoft name** (an Office Deployment Tool
  package called "Microsoft 365 Apps for enterprise") is built and sent as
  usual - only an app with nothing of its own counts as Microsoft's.

**Fixed - what the pages say**
- **Apps > Version shows the App version.** It showed the version Intune
  last reported, so it was empty for apps not in Intune, and managed apps
  looked like they had no version ("Set version").
- **Stages**: Company Portal / Microsoft 365 Apps show "Microsoft app",
  Winget-AutoUpdate "Retire", and an own package without an install
  command or detection rule "Draft" (Send to Intune refuses those). The
  Stage column sorts by stage.
- **Side panel and editor** describe updates per kind: managed, the
  winget command, the Store, an own installer, Microsoft. The editor's
  Ready checklist fits Store and Microsoft apps; the installer box is
  hidden for them and knows script apps.
- **Home**: "Winget apps without managed updates" leaves out Store apps and
  WAU; the WAU advice says "remove from the catalog" when it isn't in
  Intune; "Check everything now" says when Intune wasn't compared; the
  release count matches its list.
- **Checks** shows what was compared apart from what wasn't, and counts
  only the catalog's groups.
- Old names (Deploy, Push groups, Add app, WAU) are gone from texts and
  docs.

**Fixed - windows and pages**
- **A minimized window comes back as it was** when opened again - it was
  refilled before (a half-edited app lost, a running deploy's list reset).
  Its chip works while another window is open, a Sandbox test keeps going
  while minimized, and Tenant setup is read again when restored.
- The side panel no longer shows an app when several are selected; saving
  one Settings card keeps what's typed in the others; the Updates page is
  read again after Promote, Withdraw, Roll back and Advance; the job tray
  no longer blocks the list keys and Ctrl+K; Home and Groups ignore late
  answers; Home's buttons wait for their action.
- **Layout**: the Apps toolbar stays on one line on wide windows (coffee
  and theme top right on narrower ones), Groups' cards stack below
  1360 px, Settings' default values use the full width (return codes and
  dropdowns readable), fields in a row line up, Updates' tiles stay in one
  row, Batch edit's buttons stay in sight, small row buttons have the
  fields' height, focus rings match the app, missing labels added.


**New**
- **Windows have minimize, maximize and close** in their top right
  corner, as in the other NOBS apps. A minimized window keeps what was
  typed in it and waits as a chip at the bottom right (its name restores
  it, x closes it); maximized it fills the window; it moves by its title,
  and a double-click on the title maximizes it. Close asks about unsaved
  changes, as Escape does.
- **Coffee and theme sit at the end of each page's toolbar**, on one line
  with its buttons.
- **Groups and apps**: groups set on apps are columns again (the grid
  could show "0 groups"), the columns sit next to the app names, rows are
  striped, and with no groups yet it says how to add them.
- **Send to Intune isn't shown twice** for several selected apps either.
- **Company Portal: one click.** Home's Microsoft apps item has **Fix
  Company Portal**: it becomes the Microsoft Store app (9WZDNCRFJ3PZ), so
  Send to Intune creates it as Intune's Store type. Microsoft 365 Apps is
  still added in Intune itself.

## 2.19.1

- **Apps > Version** is never just empty. An app without an App version
  shows what devices actually get, greyed: **newest (24.09)** for a Winget
  app (winget's version from the last check), **Store** for a Store app,
  **not set** for an own installer. Hovering explains it.
- **Company Portal and Microsoft 365 Apps** show as **Microsoft (Intune)**
  with the stage **Microsoft app** - not "own installer", "Draft" and
  "Build", since there's nothing to build.
- **Winget-AutoUpdate apps switch by themselves.** At start, apps that
  still have WAU's commands and aren't in Intune yet are switched to the
  default install method (Managed updates or the winget command) - nothing
  to send, so nothing to click. Apps already in Intune stay on Home's
  **Switch them**, which also sends the new commands. Both follow the
  default install method now, not always managed updates.
- **No second "Send to Intune" button**: the next-step button only shows
  when the next step is something else.
- **The Apps toolbar wraps** on narrower windows instead of pushing the
  side panel off the right edge.

## 2.19.0

Winget-AutoUpdate (WAU) is removed. Managed updates are the one way the
catalog updates apps.

- **No more WAU commands.** New apps, the editor's Install with, the
  default setting and batch edit offer Managed updates or the winget
  command only. A setting saved with WAU loads as Managed updates.
- **No WAU dependency.** The default dependency on a "Winget AutoUpdate"
  app is gone, also from settings saved before.
- **Home > Switch them.** Apps still installing through WAU, or depending
  on it, are listed. One click turns managed updates on, pins each to its
  App version (the newest from winget until it has one), removes the WAU
  dependency and pushes the new commands to Intune. Undo works.
- **Home** also says when the WAU app itself is still in the catalog:
  retire it to take it off the devices.
- **Company Portal installs are updated too.** When a release is
  promoted, its Available assignments have Intune's "auto-update
  superseded apps" on, so devices that installed the app themselves get
  the new version - not only the Required groups.

## 2.18.1

Layout fixes, found by checking every page and Settings section for
fields that are cut off, overflow their card or don't line up.

- **Home** is laid out again: the numbers on top, then **Needs
  attention** as one card with a row per item, and Getting started and
  shortcuts beside it (under it on narrow windows).
- **Company Portal and Microsoft 365 Apps** no longer count as "own
  package(s) not built". They are Microsoft's own Intune app types, so
  there's nothing to package: Home lists them apart with what to do
  (Company Portal: use its Store ID 9WZDNCRFJ3PZ as the Winget ID;
  Microsoft 365 Apps: add it in Intune itself), and Deploy says the same
  instead of asking for a package. Apps already in Intune as a Store or
  Microsoft 365 app are never counted.
- **Editor > Basics > Install with** (Winget apps): choose Managed
  updates, Winget-AutoUpdate or the winget command per app. The commands
  are rewritten to match (after asking, when they were edited by hand). A
  line under it says which version devices get: managed apps "exactly
  24.004 (the App version)", WAU and winget "whatever version winget has
  at that moment - nothing is pinned", plus what winget offers now (last
  check) and whether anything updates the app afterwards.
- **Own-package apps** show which installer gets uploaded: the file in
  the package folder and its version, next to the App version, with a
  note when the two differ.
- **The release rule's** three fields line up, also when one label
  wraps onto two lines.
- **Group warnings** under a group box: one left over from before
  (the box emptied, a chip removed, another app opened) is cleared. A
  group that's only written differently in Entra ID (case, spacing, a
  different dash, & or "and") is named: "did you mean ...?". Otherwise
  it says plainly that pushing would create a new, empty group.
- **Settings > Apps & defaults > Winget apps install with**: changing it
  now offers to switch the Winget apps already in the catalog as well
  (and to push the new commands to the ones in Intune). Before, it only
  shaped apps added afterwards. Hand-edited commands and managed apps'
  pinned commands are kept; choosing Managed updates offers to turn them
  on for all.
- **Settings > Updates**: the pilot groups are **Ring 1 - Pilot**, in the
  same row layout as the rings after it, so it's clear the first box is
  the first ring. Ring names and group boxes have the same height.
- **Group boxes** everywhere are as high as the text fields next to them.
- **Settings > Apps & defaults**:
  - The default values no longer run out of their card, and the return
    codes show their full type, with a small x to remove one.
  - Assignment profiles show the name on one line and their three group
    boxes under it. Before, the name box was two letters wide and
    Excluded ran off the card.
- **Headings inside a card** are smaller than the card's title, with even
  spacing and a divider (Nightly run, Updates and others).
- **Toolbars**: all buttons and fields in a row are the same height (Save
  view... and Columns... on the Apps list, the time on Nightly run).
- **The theme and coffee buttons are top right**, as in our other apps, in
  a slim bar above every page that also shows the page's name.

## 2.18.0

Day-to-day logic and leftovers, from a review of how the app is used every
day.

### Releases and updates

- **A withdrawn or rolled-back version isn't released again by itself.**
  The nightly run used to release it again every night. It now says so on
  the Updates page. Releasing that version by hand clears the block.
- **Rollback and clean-up go by version number, not date.**
  - The version rolled back from is kept as *rolled back*. It is never a
    rollback target, and clean-up deletes it.
  - Clean-up finds the release that actually supersedes the one it
    deletes, so it no longer fails after a rollback.
  - Clean-up also runs for apps that no longer have managed updates.
- **A release that wouldn't install the new version is refused.** That
  happens when the install command or detection was edited by hand; before,
  the release installed the old version and was still promoted.
- **A pilot whose assignment failed is assigned by the next nightly run.**
  Before, it stayed in pilot with no groups.
- **The page and the nightly run can't change the same app at the same
  time.** Before, that could create a duplicate pilot or leave the app
  with no groups. One gets "being changed elsewhere".
- **MSI apps**: every release keeps its product code, a rollback restores
  it, and the uninstall command follows a new product code.
- **PSADT apps**: the version is read from the installer in Files, not
  from the toolkit's own exe.

### Sending to Intune

- **An own package (MSI, EXE, script, PSADT) without managed updates**
  that is already in Intune gets its package uploaded again when it's
  newer than the last one. Before, devices kept the old installer.
- **A failed upload no longer leaves an empty app in Intune.** It is
  deleted again, and the encrypted copy of the package is always removed
  from the temp folder.

### Editing

- **The editor can't change the version of a deployed app with managed
  updates.** That goes through Release new version, pilot first. It also
  can't switch managed updates off while a version is in pilot.
- **History**:
  - Undo isn't offered for changes that came with a release step
    (promotion, rollback).
  - Undoing a version change of a deployed managed app is refused.
- **Renaming an app**: other apps' dependencies on it, and its packages
  folder, follow the new name.
- **A new Winget ID**: the generated commands (with the pinned version)
  and the detection follow it, in the editor and in Checks' fix.
- **Renaming a group** on the Groups page also renames it in the pilot
  groups, release rings and assignment profiles. Before, the next pilot
  created the old, empty group.

### Retiring

- **Every version of the app in Intune** gets the Uninstall, counts in
  the progress, and is deleted at Finish (newest first).
- **Retiring an app other apps depend on is refused**, with their names.

### Leftovers and growth

- **Packaging**:
  - The temporary copies are removed when packaging fails too.
  - A packaging tool that hangs is stopped after 30 minutes.
- **Housekeeping at every start and before every nightly run** removes:
  - step files, unfinished uploads and packaging folders older than a day;
  - Sandbox test folders older than 7 days, and a Sandbox folder at once
    when the Sandbox doesn't start;
  - file backups older than 180 days;
  - logs older than 90 days.
- **The nightly run** stops (and cleans up) steps still running at its
  end instead of leaving them running.
- **The log starts a new file every day**, also while the app keeps
  running.
- **Reports**: nightly reports are kept for 400 days. Fast-track runs keep
  their last 60 separately and no longer push the nightly reports out of
  the monthly report and the trend.
- **Unchanged saves** (a Pull of an app that matches Intune) no longer
  write the file or make a backup.
- **The Activity box** keeps the newest ~2000 lines, and keeps getting
  new server lines after the server's list is full.
- **The nightly run's lock** remembers when its process started, so a
  reused process number after a crash doesn't block runs.
- **Pull reviews** left open without applying are dropped after an hour.

## 2.17.1

Fixes from a full sweep of the app (security, bugs, interface).

### Security

- **The PSADT template** is used only from its expected release file, and
  only when its toolkit module carries a valid digital signature.
- **App IDs** have to be GUIDs before they go into a Graph address, in
  every step that assigns or updates apps (Delete already did this).
- **Download checks** only ask https links, and follow redirects only to
  https.
- **Undo (History) and Restore (Retired apps)** only change fields the
  app has. They run the same checks as the editor's Save, and a managed
  app's commands follow its version.
- **Adding a PSADT app** refuses a name that would share a packages folder
  with another app. Before, the other app's script could be overwritten.
- Detection for apps without managed updates uses a temporary file of
  its own, and backslashes never get into a Winget ID in a command.

### Bugs

- **Download check**:
  - Works with winget in any language.
  - Says *winget no longer has it* only when winget really says so. A
    network or source problem is "not known", and no longer blocks a
    release.
- **Script and PSADT apps**: a new version (in the editor, the side panel
  or a release) now also changes the version marker in Install.ps1 /
  Invoke-AppDeployToolkit.ps1. Before, devices reported the app as not
  detected after a release.
- **Retire**: devices where the uninstall failed count as *still have it*,
  not as removed.
- **The 9009 Retry return code** goes to every app with the winget
  commands, not only managed ones.
- **Released versions** keep the Uninstall-entry detection.
- **History**:
  - Times are right on PowerShell 7.
  - Undoing the change that created an app's Intune details takes the
    app back to the defaults, not to empty details.
  - *Undo last bulk change* is recorded in History too.
  - Comparing versions shows changes to the assignment filter and
    retirement.
- Several downloads checked at the same time no longer lose results.

### Interface

- **Editor**:
  - The install and uninstall commands are on the *Install & detection*
    page.
  - "Go to the field" and the *Who gets it* tab put the cursor in the
    group box.
  - Picking a Winget ID with *Find...*, or a detection rule *From an app
    on this PC*, updates the Ready list.
- **Focus** comes back to where it was after a row's "⋯" menu, and after
  a quick edit in the side panel.
- **Menus**: the row menu and Columns close when focus leaves them. Arrow
  keys in Columns move between its options and no longer cause an error.
- **Loading placeholders** are cleared when reading fails.
- **The connection mark** in the icon rail is visible when not connected.
- **Checks** no longer says "agree" when not everything could be
  compared.
- Wording fixes.

## 2.17.0

Making the winget way of installing sturdier:

- **Pinned versions whose download is gone**: winget only knows where the
  vendor keeps the installer, and some vendors keep only their latest
  version online. A pinned version then stops installing - first on new
  devices.
  - Updates > **Check downloads** checks every pinned version (winget's
    installer link for it), and so does the nightly run.
  - A version that's gone shows *download gone* on the Updates page and
    as a problem on Home.
  - A version is not released at all if its download is already gone.
  - When the newest version still downloads, the app says the vendor
    keeps only its latest version online, and suggests fast track or
    managed updates off for that app.
- **Detection without winget**: a managed Winget app's detection script
  looks at the Windows Uninstall entries first (by the app's name, or its
  *Name on devices*). It is faster, and works while winget isn't there.
  Only when no entry has the version or newer is winget asked, as before.
- **New devices (Autopilot)**: the install command waits up to 5 minutes
  for winget, then exits 9009. That is now a *Retry* return code, so
  Intune tries again later instead of reporting a failure. The install
  status explains 9009.
- Apps whose commands were generated before keep being recognised, and
  get the new command, detection and return code the next time they're
  saved or released. Send them to Intune (or release) for devices to get
  them.

## 2.16.0

- **Navigation in a sidebar** with icons. On a medium-width window it is an
  icon rail (names as tooltips); on a phone it stays a top bar. The
  connection, the theme and the coffee button sit at the bottom of the
  sidebar.
- **Theme follows Windows**: one button switches between Automatic,
  Light and Dark. Automatic changes with Windows while the app is open.
- **Home**: what needs attention comes first. Getting started lists only
  the open steps, and the finished ones are one line of ticks.
- **Updates**: each row has one main action, and the others (Promote,
  Withdraw, Roll back) are in a "⋯" menu.
- **Checks**: the fix buttons appear once there are findings. Before the
  first run, the page says what it compares, with a Run checks button.
- **Loading placeholders** instead of "Reading..." in Updates, Home, the
  install status, the install status of every app, History and Retired
  apps.
- **Buttons come in three kinds**: the main action, normal (outlined) and
  quiet (text in the accent colour). The Settings buttons that looked like
  plain text are normal buttons now.
- **The editor's tabs are pages**: Basics, Who gets it, Details,
  Install & detection, Requirements, Dependencies - each shows its part
  only. Save still saves everything; a required field left empty brings
  its page up, and the Ready list's "go to the field" links open the right
  page.
- **Quick edits in the side panel**:
  - Each group has an × to take it off, and "+ Add" adds one, with the
    catalog's groups suggested.
  - The version has Change, for apps that have Intune details and aren't
    deployed with managed updates. Those get new versions through
    Release new version.
  - Changes save at once and show in History as from the side panel.
- **Apps list Columns...**: show or hide Source, Version, Who gets it and
  Stage, and choose Comfortable or Compact rows. This is kept in the
  browser.

## 2.15.0

A visual refresh across every page and dialog:

- Fields are filled, with a soft focus ring instead of an outline. Labels
  are a little stronger, and placeholders are quieter.
- Group chips have square corners everywhere: the side panel, the editor's
  group boxes and favourites. Long group names wrap instead of stretching
  the chip.
- Buttons have a calmer hover, and the primary button has a slight lift.
  Dialogs have rounder corners, a deeper shadow, a lightly blurred page
  behind them and a short slide-in. The slide-in is off when the system asks
  for reduced motion.
- The editor shows each column as a card and separates its sections with
  dividers. Its tabs are an underline bar. The *Ready to send* box is
  tinted, with round check marks.
- Table headings are small capitals.

## 2.14.0

- **Assignment filters**: an app's *Who gets it* takes an Intune
  assignment filter (picked from the tenant's) and whether the devices it
  matches get the app or not. It goes on every included group (Intune
  takes none on exclusions), in pushes, releases and retirements, and the
  drift check sees a changed or removed filter. Reading filters needs
  DeviceManagementConfiguration.Read.All - Check permissions says so when
  an app uses one.
- **Install errors explained**: the install status shows what each error
  code means and what usually fixes it (not detected after install,
  Windows Installer errors, a restart needed, a timeout, file not found and
  more; others by family), and *Why installs fail* lists the most common
  ones. The *N failed* count on the Updates page opens it.
- **Retire an app** (More > Retire...): its groups get it as Uninstall
  (the catalog's groups follow), the dialog counts the devices that still
  have it, and Finish deletes it from Intune, archives it and removes it
  from the catalog. **Catalog > Retired apps** restores one. The nightly
  run leaves an app being retired alone.
- **History** (the editor's History...): every change to an app in the
  catalog, field by field from what to what, with where it came from
  (Editor, Batch edit, Nightly run, Pull from Intune...), and every step
  that changed it in Intune - following renames. **Undo** puts one change
  back (only fields not changed again since). Earlier versions (whole
  files) are below it as before.
- **Built-in packaging**: .intunewin packages are built by the app itself
  (zipped, AES-256 encrypted, HMAC and digest as Intune expects) - no
  IntuneWinAppUtil.exe download needed. Settings > Packaging & folders >
  *Build packages with*: Automatic (the tool when it's there, built in
  otherwise), Built in, or IntuneWinAppUtil.exe. Tested by building a
  package and reading it back with the upload code.

## 2.13.0

- **Check permissions** (Settings > Diagnostics): the Graph permissions
  the app registration has, against what the features in use need - what
  to add, what's only partly there (Group.Read.All instead of
  ReadWrite), and what to remove; broad ones it never uses are called out.
- **Microsoft Store apps** (9N... / XP... IDs) go to Intune as native
  *Microsoft Store app (new)* apps: no package, the Store keeps them
  current, so managed updates and the metadata checks skip them.
- **PSADT 4**: a new tab in *Add apps* downloads the PowerShell App
  Deployment Toolkit 4 template, fills in vendor, name and version, adds a
  version marker for detection, and sets the toolkit's install and
  uninstall commands - managed updates on.
- README lists the two feature-only permissions (detected apps, email
  alerts).

## 2.12.0

### Security

Findings of a review of what was added since 2.5.0, all fixed:

- **The nightly git backup** no longer commits by itself: it's a switch of
  its own (off), runs git with its hooks, fsmonitor and untracked cache off,
  and refuses a repository whose .git belongs to someone else or sets a
  filter - on a share, someone else's .git could otherwise run a command
  as the user who holds the connection's certificate.
- **Downloaded installers** (own packages released by themselves) are used
  only when signed by the same publisher - subject and issuer - as a
  validly signed installer already in the app's folder; with none there,
  nothing is downloaded. Redirects off https are refused, and the size is
  capped.
- **Generated scripts** (detection and uninstall for an EXE, script-app
  templates, Sandbox tests, the unattended setup script) quote every name
  and value safely - typographic quotes doubled, line breaks removed - so a
  crafted product name can't end a string or a comment.
- **Uninstall.ps1 and detection for an EXE** match the product exactly (or
  with a version or "(x64)" after it), not by prefix - "Microsoft Teams"
  no longer matches "Microsoft Teams Meeting Add-in".
- **The unattended setup script and Sandbox tests** are written to your
  own local app data, not the Logs folder (which can be a share); the
  script's SHA256 is in the Activity log.
- **Teams alerts** can't carry links from app names or error texts.
- **Icons from homepages:** https only, a megabyte at most per page and
  icon.
- **The local server** doesn't read the body of a request it will refuse
  (another host or origin, not an API call).

### Added

- **Catalog lock across processes and PCs:** a lock file in the catalog
  folder while a change is written - the nightly run and other PCs using
  the same folder (a share) wait their turn; a long wait names who holds
  it.
- **A newer version of this app** shows on Home (GitHub, at most twice a
  day; *Settings > Apps & defaults > Tell me when a new version is out*).

### Changed

- **Faster with a big catalog** (especially on a share): each app file's
  text is kept until its time or size changes.
- **Start-up** asks for the log and the state at once.
- The Catalog menu's tools and the managed-update actions moved from
  apps.js to tools.js; browser tests for group chips and return-code rows.

## 2.11.0

### Changed

- **One "Send to Intune"** instead of Deploy, Push groups and Push
  settings: it creates or updates the selected apps - settings, package -
  and, with *Send their groups too* (on by default), their assignments.
  *Send groups only* and *Send settings only* are in the More menu.
- **A slimmer Apps list:** App, Source (winget package or "own
  installer"), Version, *Who gets it* ("3 groups" - the roles on hover)
  and Stage. Type and Last audit are gone - Stage says *Needs a look*
  when a check found something. The toolbar is **Add apps**, the selected
  app's **next step**, **Send to Intune**, **More** and **Catalog**; Edit
  is in the side panel, the More menu and a double-click.
- **One row above the list** instead of three banners: the catalog vs
  Intune counts, the other-tenant note and the last bulk change's Undo.
- **The editor's parts as tabs** - Basics, Who gets it, Details, Install
  & detection, Requirements, Replaces: one click to each (the deploy
  settings open by themselves), the part in view highlighted.
- **Check everything now** on Home: what differs shows on Home, on the
  apps (*Needs a look*) and in Checks, which is the detail view.
- **One word per idea:** *Send to Intune* / *Read from Intune*, *Send
  groups*, *version in pilot*, *Ready to send*, *Everyone*, *Only in
  Intune* - in buttons, menus, messages and tooltips.

## 2.10.0

### Added

- **The catalog and Intune, side by side** (Apps page): a strip above the
  list - *in the catalog*, *of them in Intune*, *only in the catalog* (not
  deployed yet), *only in Intune* (Windows apps made in the portal). Each
  is a filter; *only in Intune* adds those apps to the list, greyed, with
  **Add to catalog**. The catalog is the source of truth - anything only
  in Intune should be added to it, or deleted there.
- **Stage and next step:** every app shows where it is - *Draft*, *Ready
  to deploy*, *In Intune*, *In pilot x*, *Everyone*, *Needs a look*, *Other
  tenant* - and the one button that moves it on (Build, Set version,
  Deploy, Promote, Release, Checks, Clear App ID). The toolbar's primary
  button is the selected app's next step (or "Deploy N apps").
- **Side panel:** select one app for its stage, next step, versions,
  source, update mode, groups by role, release timeline and last check -
  with Edit, Install status, Test in Sandbox and More.
- **Groups as chips:** every group box (the editor's four roles, Add apps,
  pilot groups, favourites, profiles, release rings, platform scripts) is
  a row of group chips with an "Add a group" field - suggestions as you
  type, Enter (or comma, or a pasted list) to add, x to remove, Backspace
  for the last one. Alert recipients and default dependencies are chips
  too.
- **Return codes as rows:** an exit code and what it means (Success,
  restart later, restart now, Retry, Failed), Add / Remove - in the
  editor, the defaults and batch edit.
- **Release rings as rows:** a name and its group chips per ring.
- **Ready to deploy?** in the editor: name, installer or Winget ID,
  install command, detection rule, version (managed updates), groups -
  each missing one links to its field.
- **Getting started** on Home: seven steps from connecting to the
  nightly run, done ones ticked, "Do it" on the next.
- **"?" explanations** for managed updates, detection rules, the four
  assignment roles, release rings, fast track and supersedence.
- **Release timeline** (Updates page, side panel): Pilot > rings >
  Everyone, the current stage highlighted.
- **Next steps in messages:** after adding apps (Deploy, Build, Test in
  Sandbox), building, saving the grid (Push groups, Undo) or turning
  managed updates on (Undo).

### Changed

- **Settings** in five sections: *Connection*, *Apps & defaults*
  (default values, profiles, favourites, automatic checks), *Updates*
  (pilot groups, rings, release rule, fast track, window), *Nightly run &
  alerts* (schedule, runs, what else it does, health, running unattended,
  alerts), *Packaging & folders*, *Diagnostics*.
- **Actions run in a tray** in the corner, not a window you wait in -
  *Hide* it and keep working; the "Working..." button at the top shows it
  again.
- **The More menu** has headings (Package & Intune, Releases, Groups, App
  ID, Remove); *Pull from Intune* is **Read from Intune**, *Push settings
  to Intune* is **Send settings to Intune**.
- The **Status** column is **Stage**.

## 2.9.0

### Changed

- **Managed updates are the default.** New Winget apps install a pinned
  version and get new ones through the pilot groups (Settings > Defaults >
  Default values, "Winget apps install with", is *Managed updates* unless
  you chose otherwise). Add apps ticks it for winget packages, for MSIs
  (detected by product code and version) and for script apps (detected by
  their version marker).
- **Home** helps switch over: *Make it the default* when your settings
  still say otherwise, *Turn on for all* for Winget apps without managed
  updates, and *Take winget's versions* for managed apps that have no
  version yet - also ones already in Intune (their first version; deploy
  them again so Intune installs it).

## 2.8.0

### Added

- **Home** (the first tab): what needs a look, worst first, each with the
  button that fixes it - releases on hold or ready, failed installs,
  apps that differ from Intune (last night), certificate expiry, apps not
  deployed or own packages not built, a missing shared package, the
  nightly run unscheduled or with problems - and the catalog at a glance.
- **Group picker:** every "one group per line" box suggests groups as you
  type - favourites first, then the catalog's, then Entra ID's (when
  connected) - arrow keys and Enter to pick. Leaving the box names the
  groups Entra ID doesn't have yet ("a typo?").
- **Assignment profiles** (Settings > Defaults): named sets of Required,
  Available and Excluded groups; *Apply a profile* in the editor and in
  Add apps fills them in.
- **Test in Windows Sandbox** (More menu, own packages and script apps):
  installs the app with its install command in a throwaway Windows,
  checks the detection rule, uninstalls it and checks again - then says
  "ready to deploy" or which step failed, with the log.
- **Detection from an app on this PC** (editor > Deploy settings): pick
  the app from the ones installed here - an MSI by its product code and
  version, an EXE app by its program file's version, else its Uninstall
  entry.
- **Find an icon** (editor): the installer's own icon (an .exe in the
  packages folder), else the homepage's (its Information URL - https,
  PNG or JPEG).
- **Deploy right after adding** (Add apps): own packages are built, then
  the Deploy dialog opens for the new apps.
- **Add apps > From a list:** a `winget export` file from another PC, or
  this PC's own apps - tick and add many at once (five at a time, with
  progress).
- **Ctrl+K:** jump to any app, page, Settings section or action - Add
  apps, the grid, Check winget, Deploy or Release an app, dark mode.
- **Groups and apps grid** (Catalog menu): every app against every group;
  click a cell to go through Required, Available, Uninstall, Excluded and
  none; filters for both; saved with one Undo.

### Fixed

- Opening Settings no longer takes the Add apps tabs out of the keyboard
  order (the Settings tabs and the dialog's shared a class).

## 2.7.0

### Added

- **Add apps** (the Apps tab's Add button, or drop an installer on the
  list) - three ways in, each ending in an app that's ready to deploy:
  - **Winget:** search as you type, tick several packages, add them at
    once. Each gets what `winget show` knows - publisher, description,
    homepage, privacy URL, license - the groups you give, and managed
    updates when ticked. Packages already in the catalog are marked and
    can't be picked twice. A side panel shows the package you clicked.
  - **Installer (MSI / EXE):** drop the file (or choose it). It's uploaded
    in pieces and read: an MSI's ProductName, ProductVersion, Manufacturer
    and ProductCode; an EXE's version information, its maker (Inno Setup,
    NSIS, WiX bundle, InstallShield, Advanced Installer) and signature.
    The install and uninstall commands and the detection rule are worked
    out - msiexec and the product code by version for an MSI (managed
    updates possible); the maker's silent switch, an Uninstall.ps1 that
    runs the uninstaller Windows lists, and detection by name and version
    for an EXE. Everything can be changed before adding. The file goes
    into the app's packages folder, and the package can be built straight
    away.
  - **PowerShell script:** Install.ps1 and Uninstall.ps1 from a template
    (run an installer, copy files, set registry values, empty), checked
    for syntax, run as SYSTEM with 64-bit PowerShell. Detected by a version
    marker the install script writes - a registry rule by version, so
    managed updates can follow it - or by your own detection script.
  - Groups for all of them in one place, with your favourite groups one
    click away. **Empty form...** still opens the full editor.

## 2.6.0

### Added

- **Health checks** first in every nightly run: the connection certificate
  (found, has its private key, warned from 30 days before it expires),
  signing in to Graph, the shared Winget package and the packaging tool
  when apps need them, free disk space. Problems are in the report and
  the alerts. **Check health now** in Settings.
- **Drift every night:** every deployed app against Intune - settings,
  groups, dependencies, assignments the catalog doesn't have - reported
  and alerted. Optionally, the catalog's groups are pushed back when
  assignments drifted.
- **Release window:** the days the nightly run may release and promote by
  itself, and "not in the last week of the month". Fast-track releases and
  your own clicks don't wait.
- **Why a release is on hold:** the failed devices' error codes from the
  install status report, most common first - in the report, the alert and
  the Updates page.
- **Automatic withdraw:** at a failure share you set (at least three
  devices), the nightly run withdraws the release by itself, any day.
- **Own packages released automatically** (per app): a newer installer in
  the app's folder is built and released to pilot by the nightly run.
  Optionally it is downloaded first from an https address - used only with
  a valid digital signature from the same publisher as the installer
  already there, and kept under the folder's file name.
- **Apps worth adding** (Catalog menu): apps Intune's inventory finds on
  three or more devices that the catalog doesn't have - parts of Windows
  and drivers left out. **Add...** opens a new app with winget searched.
- **Catalog backup** every night: a zip of the app files (the last 30
  kept), and a commit when the catalog folder is a git repository.
- **Run while nobody is signed in:** Settings shows what's missing and
  writes a script to run once as administrator - the certificate copied
  to the computer's store, its private key readable by you, both tasks set
  to run whether you are signed in or not (no password stored).
- **Monthly report:** on the first run of a month, last month's
  releases, promotions, withdrawals, holds and the devices on the current
  version - as HTML in Logs\\reports, and by email / Teams when alerts are
  set up. **Create last month's report** in Settings.
- **Test tenant first:** with a test tenant's catalog folder set, Winget
  apps here are released automatically only in a version that is
  promoted there. The Updates page says what the test tenant has.

### Changed

- Install counts the summary report doesn't have, and the inventory of
  apps on devices, are read with Graph's batch requests - 20 apps a call
  instead of one.

## 2.5.0

### Added

- **Alerts from the nightly run:** a card in a Teams channel (a Workflows
  webhook) and/or an email sent with Graph (Mail.Send), after every run or
  only when something needs a look - failed, on hold, ready, released,
  promoted. **Send a test** in Settings. The webhook address is kept on
  this PC and never shown again on the page; an error names only its host.
- **Fast track** for security fixes: a release ticked "Fast track" is
  judged after a few hours (Settings: 4 by default) instead of days,
  downloads in the foreground, skips the release rings and goes to
  everyone. A second scheduled task looks at fast-track releases every two
  hours and promotes them when ready, even with automatic promotion off.
- **An app's own release rule** (editor > Managed updates): its own days,
  failure limit and minimum installs over Settings' rule.
- **Release rings:** further stages after the pilot groups (Settings, one
  per line, "Name: group, group"). A release that passes the rule in one
  ring goes on to the next (**Next ring...**, or the nightly run), then to
  everyone; the days count again in each ring.
- **Install deadline, restart grace period and notifications** on a
  release's Required assignments (Settings > Managed updates). Users can
  install early from the Company Portal; it's forced at the deadline.
- **Older versions on devices** (Updates page): from Intune's inventory of
  apps on devices - also versions installed by hand - per app, with a tile
  for the total. Matched by name (exactly, or with a version or "(x64)"
  after it); **Name on devices** in the editor when it differs. Needs
  DeviceManagementManagedDevices.Read.All.
- **Trend** (Updates page): the share of devices on the current version
  over the last 30 days, from the nightly reports, with a hover read-out
  and a table view.

### Changed

- The Updates page reuses its counts for a minute when you switch tabs
  (Reload reads them again), and a refresh asked for while it is loading
  runs once that load ends - after Promote, say, the page no longer shows
  the old state.
- The column "Pilot" is "In release": the ring (or fast track) and the
  rule's verdict, "ready for next ring" included.

## 2.4.0

### Added

- **Updates page** (a tab between Apps and Checks): every app with managed
  updates in one table - the current version and how many devices have it,
  the version in pilot with its install counts and the release rule's
  verdict (ready, waiting, on hold, and why), the newer version available
  (winget's, or the installer in an own package's folder) and the
  superseded versions kept for rollback.
  - Tiles on top: apps with managed updates, in pilot (ready / on hold),
    newer versions available, and the share of devices on the current
    version.
  - Each row's actions: Release, Promote, Withdraw, Roll back - the same
    dialogs as on the Apps tab; the page reads Intune again when they close.
  - **Check winget for new versions** and **Export CSV** (for an audit or a
    report; cells that would start a formula are quoted).
  - Without a connection, the page shows the catalog's side and says the
    counts are missing.

### Changed

- The install overview and the Updates page read install counts the same
  way: the apps install summary report once, then app by app for any the
  report doesn't list.

## 2.3.1

### Added

- **docs/managed-updates.md:** how managed updates work (current, pilot and
  superseded releases), how to set them up, what the nightly run does with
  each switch, and what to do when something goes wrong.
- **Tenant test checklist, section 10 "Managed updates":** release,
  promote, roll back, delete old versions, withdraw, Plan only, the
  scheduled task and an own MSI package, checked against a test tenant step
  by step.

### Changed

- The checklist's Settings paths follow the four Settings sections.
- **Browser test:** checks the Managed updates card and nightly-run list in
  Settings, and that Release new version is off (and says why) for an app
  without managed updates.

## 2.3.0

### Added

- **Roll back to previous version...** (More menu, apps with managed
  updates):
  - The catalog's groups go back to the newest superseded release, which
    becomes the current one again: its name in Intune, its App ID and
    version in the catalog, and the install command and detection rule
    pinned to it.
  - The release rolled back from stays in Intune as "*App x.y (rolled
    back)*".
  - Devices that already have the newer version keep it; nothing is
    uninstalled.
- **Delete old versions from Intune...** (More menu) deletes an app's
  superseded releases except the newest, which is kept for rollback.
  - Intune won't delete an app another app supersedes, so each one is first
    taken out of the newer release's relationships; that release's other
    relationships, such as dependencies, stay.
  - **The nightly run** does this too when **delete older superseded
    versions** is on (Settings > Defaults > Managed updates). Otherwise its
    report lists what could go.

### Tests

- On Windows, the server test creates the real scheduled task at a given
  time, reads it back and removes it. It also reads a real EXE's version
  from an own package's folder.
- The Graph test covers clean-up (relationship removed, older version
  deleted, newest kept) and rollback, and checks that the plan-only nightly
  run reports the clean-up.

## 2.2.0

### Added

- **Managed updates for your own packages.** An app with its own installer
  can have managed updates too:
  - **Release new version...** reads the version from the installer in
    the app's folder (Packages\<app>): an MSI's ProductVersion and
    ProductCode, or an EXE's version.
  - It builds the `.intunewin` from that folder and releases it to the
    pilot groups, like a Winget app.
  - The detection rule is set to the new version (and the new MSI product
    code), so devices on the old version get the update.
  - The app needs a detection rule that compares a version: MSI, or a file
    or registry rule by version. Managed updates explain when it doesn't.
- **Release rule** (Settings > Defaults > Managed updates). A pilot release
  is ready for everyone after N days in pilot, with at most X % of pilot
  devices failed and at least M installed. It is put on hold as soon as
  too many fail, or when nothing installed it for twice the pilot time.
- **Pilot status before promoting:** Promote shows the pilot devices'
  installed / failed / pending counts from Intune, and what the rule says.
- **Nightly run** (Settings > Defaults > Managed updates):
  - **Schedule** creates a Windows scheduled task that runs
    `IntuneDeployment.ps1 -RunUpdates` every day, as you.
  - **Run now** and **Plan only** start the same run on demand.
  - **Each run, per app with managed updates:**
    - promotes a pilot release the rule says is ready, or reports why it's
      waiting or on hold;
    - releases a newer winget version to the pilot groups;
    - reports a newer installer waiting in an own package's folder.
  - Promoting and releasing happen only when **promote automatically** and
    **release new winget versions automatically** are on; otherwise the run
    reports what it would do.
  - Every run writes a report, HTML and JSON, in Logs\reports. The last ten
    are listed in Settings.

## 2.1.0

### Added

- **Managed updates (Winget apps).** An alternative to Winget-AutoUpdate,
  with rings and reporting in Intune:
  - **A fixed version:** an app with managed updates installs exactly its
    App version (`winget install --version`), and its detection rule
    checks for that version *or newer*. The install command and detection
    follow the App version, so changing the version re-pins them.
  - **Release new version...** (More menu) creates the new version as a
    separate Intune app, "*App 24.09 (pilot)*". It supersedes the current
    one (update) and is assigned Required to the **pilot groups** only
    (Settings > Defaults > Managed updates), so everyone else stays on the
    current version.
  - **Promote pilot release...** gives it the catalog's groups and takes
    them off the old one. It is renamed to the app's name, and the old one
    is kept in Intune as "*App 24.08 (superseded)*".
  - **Withdraw pilot release...** deletes the pilot app; pilot devices keep
    the newer version.
  - **Turning it on:** **Managed updates on/off** (More menu, several apps
    at once), the editor's checkbox, or "Winget apps install with: Managed
    updates" as the default for new apps.
  - **Apps list:** a "pilot x.y" tag, and filters for **Managed updates**
    and **In pilot**. Checks knows a release's apps in Intune, so they
    aren't "not in the catalog".
  - Take winget's version still sets the version of a managed app that
    isn't deployed yet. Once deployed, new versions go through Release.

## 2.0.15

A security, bug and usability sweep.

### Security

- **CSV export:** a value Excel would run as a formula (starting with `=`,
  `+`, `-` or `@`) is written as text, and comes back unchanged on import.
- **Packaging tool:** IntuneWinAppUtil.exe's Microsoft signature is checked
  before every use, not only after download, and the signer must be exactly
  "Microsoft Corporation". This matters when the Tools folder is a share
  others can write to.
- **Activity log:** a step's output reaches the page in whole lines, so the
  secret filter always sees a token or signature in one piece.

### Fixed

- **Deploy:**
  - "Done" deployed everything again when clicked; it is now disabled.
  - A missed status poll left the queue stuck with a dialog that wouldn't
    close; polls are retried, and a lost step ends the wait with a message.
  - A step finished while the window was minimised is no longer completed
    by the server after 15 s (now 2 minutes).
- **Steps:** two quick clicks could start two of them.
- **Lost changes:**
  - "Supersedes nothing" was read back as "leave Intune's alone".
  - Updating an app with no settings of its own cleared Intune's
    supersedence and its Featured flag.
- **Copying a catalog to a new tenant:**
  - Deploy refuses an App ID the connected tenant doesn't have, saying why,
    instead of failing on every app.
  - Clearing App IDs also drops supersedence that points at the old
    tenant's apps.
  - The "push settings / push groups afterwards" choices leave out apps that
    aren't in this tenant.
- **Version comparison:**
  - a pre-release ("1.0-beta") counts as older than its release;
  - a leading "v" is ignored;
  - very long numbers no longer stop the Apps list from loading;
  - an app without a version can take winget's.
- **CSV:**
  - no "sep=" line, so Excel keeps umlauts and accents;
  - a file Excel saved in its own encoding is read correctly;
  - a duplicate row is a warning, not a blocker;
  - group names with `|` survive.
- **Smaller fixes:**
  - Replace a group no longer leaves both "SG-A" and "sg-a" on an app.
  - The icon size limit is the same in the editor and the server.
  - A failed group read no longer leaves its buttons disabled.

### Changed

- **Set up this tenant:**
  - Step 3 says how many apps are ready, lists why the others aren't, and
    links to Packaging when the shared Winget package is missing.
  - Step 2 says the groups are created empty, links to the Groups page, and
    shows "not checked" when Entra ID couldn't be read, instead of a tick.
  - Step 4 is a check you can run again, not a step that is never "done".
- **Apps list:**
  - **Statuses:** "Not deployed" (grey) and "Not deployed - own settings"
    replace "No App ID" and "Metadata saved - ready to deploy". Neither
    counts as needing attention any more. "Custom package" reads
    "Winget ID + own package".
  - **Last audit:** an audit from another tenant shows as "Other tenant".
  - **Type:** short ("Win32", "Store"), with the full name on hover.
  - **Groups column:** headed "R / A / U".
  - **Toolbar:** stays on one row down to about 1100 px.
- **Tenant banner:** **Set up this tenant...** is the main button. "Clear
  their App IDs" is gone, since it is step 1 there.
- **Keyboard:** Enter or Delete on a button, link or menu no longer opens or
  removes the selected app.
- **App editor:**
  - Escape or Cancel asks before discarding changes.
  - The Save/Cancel row stays visible while scrolling.
  - The Uninstall command's tooltip is fixed.
- **Wording and buttons:**
  - Deploy's action for an app in Intune is "Push settings", and apps it
    can't run are "Not ready".
  - Replace a group says "in these apps" or "in all apps".
  - Batch edit, Add groups and CSV import have Cancel until something is
    applied.
  - Clear App IDs explains what stays.
  - New group's button is "Next".
  - The group save button says what it does ("Add 2 members and save",
    "Save description"), and the description sits above the two cards.
- **Smaller changes:**
  - Batch edit doesn't offer the selected apps as their own dependencies.
  - Checks keeps its log folded unless a stage fails.
  - The undo banner shows the date when it isn't today.

## 2.0.14

### Added

- **Set up this tenant** (Catalog menu, and the banner when App IDs don't
  match the tenant). One window lists what the connected tenant still needs
  for the catalog, in order:
  1. clear App IDs from another tenant;
  2. create the groups Entra ID doesn't have;
  3. deploy the apps not in Intune;
  4. push the deployed apps' groups.

  Each step names the apps or groups and opens the usual question or
  preview. The list reads the tenant again after each step.
- **Install status of every app** (Catalog menu): installed, failed,
  pending, not installed and not applicable devices for every deployed app.
  It reads one report, falling back to each app's own summary. Worst first,
  with a filter for failures and **Devices...** for one app's devices.
- **App icons:**
  - in the editor: **Choose image...** (PNG or JPEG; larger than 512 px is
    scaled down; at most 750 KB), **From Intune**, **Remove**;
  - kept in the app's own file, so renames, backups and Undo carry it;
  - shown in the Apps list, and sent to Intune on deploy and on push
    settings. No icon leaves Intune's own alone.
- **Newer on winget:**
  - **Catalog > Check winget for new versions** asks winget for every Winget
    app (Checks' winget stage does too);
  - the Version column shows "→ newer" with a **Newer on winget** filter;
  - **More > Take winget's version** sets the App version, with Undo, then
    offers to push settings.
- **Supersedence in the editor** (Deploy settings): the older apps this one
  updates or replaces (uninstalling the old one), at most 10. These can be
  catalog apps, or any Intune app by App ID. Unticked, Intune's own
  supersedence is left alone, as before.
- **Earlier versions: Compare.** Shows what the save at that time changed
  (before and after), and that version next to the app as it is now.

### Changed

- **Retries:** steps also retry Graph's 502 and 504 gateway errors, and the
  package upload to Azure Storage retries a block that times out, is
  dropped or throttled. Up to 4 tries, waiting 5, 15 and 30 seconds. Before,
  one dropped block failed the deploy.

## 2.0.13

### Added

- **Preview before Batch edit.** The first click shows every field that
  changes, per app, old and new; a second click applies it. A field an app
  already has as asked doesn't count, and that app's file isn't rewritten.
- **Undo the last bulk change.** Batch edit, Add, Remove or Replace groups,
  clearing App IDs and CSV import keep a record. A banner over the Apps list
  names the change, with **Undo** (also in the Catalog menu).
  - Each file gets back its copy from before.
  - A file changed since (an editor save, a deploy's App ID) is left alone
    and named.
- **Replace a group:** one group swapped for another in every role, on all
  apps (Catalog menu), on the selected ones (More), or from the Groups
  page's right-click menu. Catalog only; Rename on the Groups page still
  renames a group in Entra ID.
- **Dependencies in Batch edit:** add the ticked apps, remove them, or set
  exactly them. Before, it could only replace the whole list.
- **CSV export and import** (Catalog menu):
  - **Export** writes one row per app (semicolons, readable by Excel).
    Groups, dependencies, details, requirements and commands are columns;
    lists are separated with `|`.
  - **Import** shows every change first. Values are checked like the editor
    (one wrong row stops the whole import), apps not in the catalog are
    skipped, and appId and wingetId are never changed.
  - After an import, it offers to push settings and groups for deployed
    apps.
- **Deploy queue:**
  - a progress bar and counts;
  - a failure's reason on its row;
  - an app whose dependency failed is skipped, saying which;
  - **Stop after this app**, and **Retry** for whatever failed, was skipped
    or didn't start.
- **Apps list:**
  - **Saved views:** a search and filter kept under a name.
  - New filters: **Deployed** and **Assigned to no group**.
  - `group:name` in the search shows the apps assigned to a group.
- **Several apps at once:** Copy App IDs, Clear App IDs and Remove from
  catalog now take a multi-selection.
- **Groups:** favourites can be added or removed from the right-click
  menu, and are starred in the list.

### Changed

- **Catalog menu:** Reload and Open catalog folder moved there from the
  Apps toolbar, beside CSV, Replace a group and Undo.
- **Settings in four sections:** Connection (with certificate, permissions
  and prerequisites), Defaults (default values, automatic checks,
  favourite groups), Packaging & folders, and Diagnostics (with Activity).
  It used to be one long page with connection parts in both columns.

## 2.0.12

### Changed

- **Groups page.** Built for a catalog that's new to a tenant:
  - **Entra ID status in the list:** a dot per group (green in Entra ID,
    amber not), "x of y not in Entra ID", and a filter for either.
  - **Several groups at once:** Ctrl+click and Shift+click select, Ctrl+A
    selects all. A bar offers Create and Delete for the selection.
  - **Right-click menu:**
    - Open, Copy name, Assign apps;
    - Create in Entra ID, Rename;
    - Remove from all apps (the catalog only; Entra ID keeps the group);
    - Delete from Entra ID.

    The keyboard works too: arrows, the menu key, Delete and Escape.
  - **Apps in the catalog** is a table. Each row shows how the app is
    assigned, whether it's in the tenant, and a Remove button; the app name
    opens the editor. Counts per assignment sit on top, with **Assign
    apps...** (pick the assignment, tick the apps) and **Push groups...**
    for the deployed ones.
  - **A group not in Entra ID** says how many assignments reach nobody,
    with **Create group** right there.
  - Apps and members side by side; "Delete several..." is now "Delete by
    name..." for groups the catalog doesn't use.
- **Checks: Create group.** "Group doesn't exist in Entra ID" findings get
  **Create group** and **Open in Groups**, and the toolbar creates the
  groups of every ticked finding at once.

## 2.0.11

### Changed

- **"Deployed" means deployed in the tenant you're connected to.** Status
  used to say Deployed for any app whose catalog file had an App ID. After
  copying a catalog from another tenant, that was every app. The Apps list
  now checks its App IDs against the connected tenant (read once, kept for
  five minutes):
  - **Deployed:** the tenant has an app with that ID.
  - **Not in this tenant:** the ID is unknown there. The catalog was
    copied from another tenant, or the app was deleted in Intune.
  - **Has App ID:** not checked yet, because there's no connection.

  A banner names how many apps are affected, with **Show them** and
  **Clear their App IDs** (one question for all). Cleared apps keep their
  settings, groups and packages, read "ready to deploy", and Deploy creates
  them in this tenant. "Needs attention" and a new "Not in this tenant"
  filter include them.
- **Dependencies are a list.** In the app editor and Batch edit:
  - the chosen apps show as chips on top, and × removes one;
  - a filter field narrows the list;
  - every app is a full row with its checkbox, in a box that scrolls on
    its own.

### Fixed

- **Keyboard:** the Apps table can be scrolled with the keyboard when it is
  taller than the window.

## 2.0.10

### Changed

- **The badge at the top right says whether the connection really
  works.** It used to say "Connection set up" as soon as the three fields
  were filled in, even if signing in would fail. Now:
  - When the app opens and after Save, it reads one app from Intune with
    the saved settings. It shows **● Connected** in green, **● Connection
    problem** in red, or **Checking connection...** while it runs. The
    tooltip says what it signed in as, the tenant and the time, or the
    error.
  - Test connection updates it straight away.
  - **Not connected** still means nothing is set up yet.
  - Clicking the badge goes to Settings > Connection, with Test connection
    focused.

## 2.0.9

### Fixed

- **The "Open ... folder" buttons seemed to do nothing.** Explorer opened,
  but behind the app window: Windows doesn't let a background process, the
  app's server, bring a new window to the front.
  - Now the folder is opened through Windows' Shell and its Explorer window
    is brought forward; one already showing the folder is reused.
  - Every folder button says what it opened, or why it couldn't. Two of
    them used to ignore errors.

### Added

- **Buy me a coffee:** a small coffee-cup button at the top right, like the
  one in NOBS. It opens https://buymeacoffee.com/monsama in your own
  browser.

### Changed

- **The setup guide is a stepper.**
  - **Five steps** that tick themselves off: app registration, IDs,
    certificate, permissions, Test connection.
  - **Progress:** the next open step is highlighted, and the heading shows
    "2 of 5 done", or "Setup complete".
  - **Each step has its own button:** Open App registrations, Go to
    Connection, Use an existing one / Create new / Upload, Add required
    permissions, Test connection.
  - **How a step counts as done:** from the filled-in fields, the
    certificate on this machine, and the last Test connection (remembered
    in this browser).
  - **"Getting started"** shows the three situations as rows, each with its
    own button: Run Checks, Add app, Open Checks.

- **Using a certificate you already have is easier to find.** Settings >
  Certificate has **Use an existing one...** next to "Create new
  certificate...". It opens the same picker as Choose... in Connection.
  - The picker lists certificates from your user store (CurrentUser\My)
    and the machine store (LocalMachine\My) that can sign in: with a
    private key, and not expired.
  - It also says how many it left out and why (expired, no private key),
    so an empty list explains itself.
  - The choices are proper buttons, so the keyboard works too.

## 2.0.8

### Fixed

- **Starting from a zip that wasn't unblocked.** Windows marks downloaded
  files, and with the usual RemoteSigned policy PowerShell refused every
  file under `code\` with "not digitally signed", once per file.
  - Now the app notices the mark when it starts, says what it means, and
    offers to unblock its own files (`IntuneDeployment.ps1` and `code\`
    only).
  - If the policy still refuses them, it shows one explanation with the
    exact command.
  - Where a group policy requires signed scripts (AllSigned), it says that
    unblocking can't help.
- **Browser features that got in the way in the app window.** The window
  has its own browser profile, and the app now sets that profile up before
  each start; your normal Edge or Chrome isn't touched. Switched off:
  - "Translate this page?";
  - the password manager and form autofill;
  - spelling correction and capitalisation;
  - sync and the "we're syncing your data" sign-in notice.

  The page itself says it is English and shouldn't be translated, and
  every field turns off autofill, spellcheck, autocorrect and
  autocapitalise. Edge's text predictions, the menu on selected text, the
  sidebar and shopping suggestions are switched off by name.
- **Groups page:** the "Used by" and "To add" lists no longer give their
  placeholder line a list-option role. That was an accessibility error,
  added in 2.0.1 by mistake.

## 2.0.7

### Added

- **Keyboard use in the Apps list:**
  - ↑/↓ move the selection, and Shift extends it;
  - Home/End jump to the ends, and Ctrl+A selects everything shown;
  - Enter opens the editor, and Delete asks to remove the app from the
    catalog;
  - Ctrl+S saves in the editor.

  None of these react while you type in a field or a dialog is open.

### Tests and checks

- **Push groups (Apply) is tested without a tenant**, on Windows:
  - the one missing group is created;
  - Intune gets exactly the catalog's groups;
  - an old assignment the catalog no longer has is dropped.
- **Large catalog:** `Scale.Tests.ps1` generates 500 apps and times the
  Apps list, Checks, opening and saving an app, Diagnostics and Groups
  against generous limits. It runs in CI on all three shells.
- **Code checker:** CI runs PSScriptAnalyzer over `code/` with the rules
  that catch real bugs; its settings are in
  `code/tests/PSScriptAnalyzerSettings.psd1`. It found five things, all
  fixed:
  - Packaging assigned to `$Args`, a variable PowerShell fills in itself.
    It works, but one refactor away from passing the wrong arguments.
  - An unused path in the certificate actions.
  - Three in the tests.
- The tests README covers the scale test, the code checker and the weekly
  Graph check.

## 2.0.6

### Added

- **Earlier versions in the app editor.** A copy of an app's file has
  always been kept on every save. Now the editor's **Earlier versions...**
  lists them with what differs from now (name, App ID, groups, settings),
  and **Restore** puts one back. The current version is kept as a copy
  too, so a restore can itself be undone.
  - Two saves within the same second no longer share one copy.
- **A running step shows again after a page reload.** The page asks the
  server what's still running and follows it in the Working dialog.

### Tests and release

- **Steps that change Intune are tested without a tenant**, on Windows.
  Test mode now reaches the steps' own Windows PowerShell:
  - Delete from Intune;
  - a delete blocked by a dependency;
  - renaming a group.

  The test checks what each step sent, and what the catalog does after.
- **Restore:** the server test lists earlier versions, restores one, keeps
  the version before the restore, and refuses an ID that isn't a copy of
  this app.
- **Release workflow:** the GitHub Actions it uses are pinned to exact
  commits, and Dependabot proposes updates. `SECURITY.md` says so.
- README screenshots updated.

## 2.0.5

Usability and speed.

### Changed

- **Questions in the app's own dialog.** All 17 browser popups (`confirm`
  and `prompt`) are gone. Those showed the page's address as their title,
  looked like an error, and Chrome can suppress them after a few. Now:
  - the question is the heading;
  - the button says what happens: Delete, Remove, Clear, Add, Rename,
    Create;
  - destructive questions have a red button, and Cancel has the focus;
  - Escape cancels, and Enter confirms a typed name (New group, Rename).
- **Checks is much faster in a big tenant.** It used to read every group
  and every user in Entra ID on each run, hundreds of pages in a large
  tenant. The users were never needed at all.
  - It now looks up only the groups the catalog names, 15 names per
    request.
  - A tenant that refuses that lookup gets the full group list as before.
  - The notes say how many of the catalog's groups were found.

### Tests

- The browser test fails if any browser popup appears, and checks the
  remove question (red button, Cancel focused, accessibility rules).
- The Graph test checks that Checks asks for the catalog's groups by name
  and reads no users.
- Unit tests for the by-name lookup: requests of 15, OData quoting.
- The tenant checklist covers closing the window and reloading the page
  during a deploy (2.0.4).

## 2.0.4

A bug sweep.

### Fixed

- **Closing the window during a deploy no longer loses the App ID.** The
  server used to stop at once. The step went on in its own process and
  created the app in Intune, but its App ID never reached the catalog, so
  the next Deploy would create a second copy.
  - Now the app waits for running steps before it stops, and finishes them
    as the page would have. The console says so; Ctrl+C stops without
    waiting.
  - What the page would have started next (pushing groups after a deploy)
    is written to the Activity log instead.
- **Reloading the page during a step** no longer leaves it unfinished
  until the app stops. A step that has ended and isn't being watched is
  finished by the server after 15 seconds.
- **Brackets in folder and app names.** File commands read `[` and `]` as
  wildcards, so a package folder like `Tool [x64]`, or the app installed
  under such a folder, was silently not found. Every file command now
  takes the path literally, and a unit test keeps it that way.
- **Single results in Windows PowerShell 5.1.** In some places a list with
  exactly one entry became a single object without a count:
  - **Pull from Intune:** an app whose only difference was one group
    wasn't offered for review.
  - **The setup checklist:** it miscounted a single missing optional
    permission.
  - **Add to catalog:** an app with one group in a role got it as text
    instead of a list.
  - **Packaging:** a folder with one installer.
- API answers are serialized deep enough for every nested result (12
  levels instead of 8).

## 2.0.3

A security sweep. Every finding needed the page's start token or a local
program first, so these are hardening fixes, not open holes.

### Security

- **Deleting a certificate on this machine now deletes its private key
  too.** Before, Windows removed the certificate and left the key file
  behind.
- **Winget search text** is passed as `--query` with correct Windows
  quoting:
  - text that looks like an option (`--help`) can no longer act as one;
  - a trailing backslash can no longer run into the next argument.
- **Folder settings** must be full paths (a drive or `\\server\share`)
  without quotes, wildcards, control characters or `..`. An unknown folder
  kind gets a clear refusal instead of an error.
- **Logs and errors** are filtered for anything shaped like a secret
  before they reach the Activity log, the log file or the page:
  - signed-URL signatures;
  - bearer tokens and JSON Web Tokens;
  - `client_secret`, password and access token values.

  The steps already avoided writing them; this is the second layer.
- **The local server** stops reading request headers past 64 KB and
  handles at most 64 requests at once, so another program can't make it
  use memory without end.
- **Test mode** (`INTUNE_CATALOG_TEST_GRAPH`) now shows a TEST MODE badge
  and banner in the page, not only in the console. Its made-up connection
  IDs are never written to the settings file.

### Documentation

- `SECURITY.md`: what the app exposes, what it keeps and what it never
  does, and how to report a problem.

### Tests

- Unit tests for the quoting, the secret filter and the folder rules.
- **Server tests:**
  - oversized headers;
  - refused folder paths and an unknown folder kind;
  - test mode visible and never writing the settings file.

## 2.0.2

### Changed

- **Tooltips.** About 60 buttons got one, saying what they do and whether
  they change the catalog, Intune or Entra ID - Delete from Intune and
  Remove from catalog, Pull and Push, Upload, Build, Apply.
- **Disabled buttons say why** when you hover them: "Select exactly one app
  to edit", "Only apps already in Intune - deploy X first", "This script is
  only a local copy". This covers the Apps toolbar, the More menu, the
  Checks fixes, Groups and Platform scripts.
- **Status labels:**
  - Every status on the Apps list explains itself and what to do: No App
    ID, Package missing, Custom package, ready to deploy.
  - So does every Last audit result and the connection badge.
- **Column headers** in Apps, Checks, Platform scripts and Push groups
  explain what they show.
- **Fields that are easy to get wrong** explain themselves in the editor,
  the default values and Batch edit: install context, restart, install
  time, detection, return codes, the four assignment kinds and the
  Winget ID.
- The Restart choice "Based on return code" is now "By return code": the
  longer text was cut off in the default values. The saved value is the
  same.

### Tests

- The browser test checks that every greyed-out button has a tooltip.
- **Layout check,** against a mock API in light and dark mode at 1440 and
  820 pixels: buttons in a row line up, nothing overlaps, no text is cut
  off and paddings are consistent. The only problem it found was the
  Restart choice above.

## 2.0.1

### Fixed

- **Checks compared Intune as one app.** With a connection set up, Checks
  handed every app in Intune (and every group in Entra ID) to the
  comparison as a single item, so the Intune and group findings were wrong.
- **A save no longer undoes another change.** Changes to an app's file now
  wait for each other, so a deploy saving its App ID while the editor saves
  the same app no longer loses one of the two. The editor also refuses a
  save when the app was changed since it was opened, instead of writing its
  older copy back over the new App ID.
- **Permission hints name the right permission.** A refused request on the
  Groups page, Checks or Install status said Platform scripts needed
  `DeviceManagementScripts.ReadWrite.All`. Each page now names the
  permission it needs.
- The deploy plan reports an app of the same name already in Intune before
  a missing package, so building the package doesn't lead to a duplicate.
- Messages and Prerequisites no longer talk about "this window" where they
  mean the PowerShell running the app.

### Accessibility

Checked with axe-core against WCAG 2.1 AA:

- Contrast of green and grey text in light mode, and of the primary
  buttons and grey text in dark mode.
- A level-one heading.
- Log boxes can be scrolled with the keyboard.
- Labels for every Batch edit field and the favourite groups.
- Named table headers.

### Tests and release

- **Graph test mode:** with `INTUNE_CATALOG_TEST_GRAPH` naming a file of
  stored answers, Graph calls are answered from it and nothing signs in.
  `WebGraph.Tests.ps1` uses it to check every page that reads Graph:
  - paging;
  - fallbacks;
  - refused requests.

  It found the Checks bug above.
- **The browser test** runs the accessibility rules on every page and the
  main dialogs. It also adds an app through the editor, changes it with
  Batch edit and Add groups, and removes it again.
- **The server test** checks the stale-save refusal and ten changes to one
  app at once.
- **Signing:** releases are signed when the repository has a code-signing
  certificate as secrets.
- **Code layout:** the page script and `WebApi.ps1` are split per page. The
  code is unchanged.

## 2.0.0

The web interface is now the app. `IntuneDeployment.ps1` opens it directly;
the WinForms window is gone.

### Changed

- **One interface.** Everything the classic window did is in the web
  interface: Apps, Checks, Groups, Platform scripts and Settings. Starting
  the app opens an Edge or Chrome app window on a server bound to
  127.0.0.1; closing the window stops it. `-NoBrowser` prints the address
  instead. `-Web` is still accepted, so existing shortcuts keep working.
- **Settings > Automatic checks now does something in the web interface:**
  - "Run Checks when the app opens" runs Checks once when the app opens,
    optionally with every deployed app in detail. The Checks tab shows how
    many findings there are.
  - "Before deploying a new app, look for one of the same name in Intune"
    skips such an app in the deploy plan instead of creating a second one.
- The settings file no longer holds the classic window's column widths,
  sort order and window position. A file that has them still loads; they're
  just not written back.

### Removed

- `MainApp.ps1`, every WinForms dialog (`code/Private/Dialogs`), the
  background fetches built on WinForms timers (`GraphFetch.ps1`) and the
  toolbar quick actions - about 28,000 lines. The functions that both
  interfaces shared stay in `code/Private`, with no WinForms left in them:
  `GuiHelpers.ps1` is now `Helpers.ps1`, packaging logs to the Activity log,
  and the certificate status returns a level instead of a colour.
- The WinForms GUI test suites and their CI jobs.

### Added

- A browser test (`code/tests/ui/WebUi.Tests.mjs`). It runs the real
  server and opens every page in Chromium, in light and dark mode, wide and
  narrow, and fails on page errors, failed requests, unnamed buttons, or a
  page wider than the window. CI keeps the screenshots.
- The README, its screenshots, the test documentation and the tenant test
  checklist describe the web interface.

## 1.14.0

### Added

Web interface, step 3d (`IntuneDeployment.ps1 -Web`) - Settings:

- **Setup guide:** the Entra ID app registration step by step, and getting
  the catalog and Intune to match.
- **Prerequisites:** whether the Microsoft.Graph.Authentication module is
  installed in each PowerShell the app uses, and **Install missing** (for
  your user account, from the PowerShell Gallery).
- **Diagnostics:** this machine's setup, the catalog itself (apps with
  nothing to deploy, deployed apps assigned to nobody, duplicate names and
  App IDs, package folders no app uses) and how it lines up with Intune.
- **Certificates on this machine:** every certificate in the two personal
  stores, marked when it is in use, expired or has no private key, with
  **Delete**.

## 1.13.0

### Added

Web interface, step 3c (`IntuneDeployment.ps1 -Web`):

- **Checks: every check the classic window runs.**
  - The deployed apps in detail: settings, groups and dependencies against
    Intune, and assignments in Intune the catalog doesn't have. The last
    audit (the Apps list's Last audit column) is updated as before.
  - Winget IDs that winget no longer knows.
  - Two switches choose whether to run the slow parts.
  - A log of the run.
- **Checks: every fix.** Pull, Push settings, Push groups, Add to catalog,
  Find Winget ID and Re-check. Tick several rows to fix them in one go.
- **Several apps at once** (More menu, also on right-click):
  - Batch edit: change only the ticked fields, then optionally push the
    settings of the apps already in Intune.
  - Push settings to Intune: the catalog's settings, without uploading a
    package.
  - Add groups (from your favourites or by name) and Remove groups, then
    optionally push groups.
  - Delete from Intune.
- **Find on winget** in the app editor, next to the Winget ID.

### Changed

- Find Winget ID also updates the app's install and uninstall commands
  when they name the old ID. Before, they kept installing the old
  package.
- Deploy's reasons for skipping an app point to the web interface's own
  Package, Settings > Packaging and Deploy settings.

## 1.12.0

### Added

Web interface, step 3b (`IntuneDeployment.ps1 -Web`):

- **Deploy settings in the app editor:** a collapsible section with the
  detection rule (script, MSI product code, file or folder, registry),
  architecture, install context, minimum OS, install time, disk, memory
  and CPU requirements, restart behaviour, Company Portal uninstall,
  return codes and dependencies. Checked like the classic deploy form.
  Install context moved here from the general fields.
- **Groups page:**
  - The groups the catalog assigns apps to, with which apps use each
    one and how.
  - A group's members in Entra ID. Search users and groups to add them,
    remove members, and set the description.
  - Create a group, rename it (the catalog and favourites follow), delete
    one, or delete several at once.
- **Platform scripts page:**
  - Intune's platform scripts beside the local copies, marked Saved,
    Differs, Not saved here or Local only.
  - Edit, create, save locally or to Intune with groups, and delete.
  - Run status for each device, and Save local copies.

### Fixed

- Renaming a group in the classic group manager also renames it where
  apps exclude it. Before, an exclusion kept the old name.
- The editor refuses information and privacy URLs that aren't http or
  https.

## 1.11.0

### Added

Web interface, step 3a (`IntuneDeployment.ps1 -Web`):

- **More menu, also on right-click:**
  - Package (builds the .intunewin for apps with their own installer)
  - Pull from Intune
  - Install status
  - Copy and Clear App ID
  - Delete from Intune
  - Remove from catalog
- **Pull from Intune:** each app's settings and groups come from Intune.
  An app that differs from the catalog is shown field by field, and you
  tick what keeps the catalog's value.
- **Install status:** every device's state for an app, with counts.
- **Delete from Intune:** deletes the app in Intune and clears its App
  ID in the catalog. The catalog entry stays.
- **Settings:**
  - Packaging: tool status, Download packaging tool, Build
    init.intunewin.
  - Automatic checks and pushes.
  - Folders.
  - Default values for new apps, with the same checks as the classic
    dialog.
  - Favourite groups.

### Fixed

- **Saving settings from the web interface wiped the classic window's
  column widths and window position.** They are now kept, and a failed
  save no longer tries to show a classic message box.

## 1.10.0

### Added

- **New web interface (preview).** Start it with
  `IntuneDeployment.ps1 -Web`. It works like the NOBS apps:
  - a small local server answers only on 127.0.0.1, and the token
    changes on every start;
  - the interface opens maximised in an Edge or Chrome app window, a
    normal window you can move, snap, minimise, maximise and close.

  This first step has:
  - **Apps:** the catalog with search, filters (needs attention, not
    deployed, package missing, ...), sorting and coloured status.
  - **Settings:** connection fields, Test connection with the setup
    checklist and permission report, choosing or creating a certificate,
    checking, uploading and deleting certificates in Entra, "Add required
    permissions", and opening Entra for consent.
  - **Activity:** one log of everything, including the output of each
    Entra action.
  - Light and dark mode.

  It also has:
  - **The app editor:** add, edit and remove apps (name, Winget ID, App
    ID, the four assignment lists and the Intune details). Every save
    backs up the app's file first. Names, file names, App IDs and Winget
    IDs are checked before anything is written.
  - **Deploy:** one or more apps, in dependency order. Apps that can't
    be deployed are listed with the reason. Each App ID is saved to the
    catalog as soon as that app is done, and its groups are pushed
    afterwards when the setting says so.
  - **Push groups:** a preview of what will be added and removed in
    Intune, then Apply.
  - **Checks:** catalog dependencies, how the catalog lines up with
    Intune (renamed, not linked, App ID gone, not in the catalog),
    groups missing in Entra ID, and the last audit's findings. One-click
    fixes take Intune's name, link the matching app, clear a stale App
    ID, open the editor or push groups.

  "Open classic window" opens what hasn't moved yet: packaging, the full
  deploy form, metadata sync, platform scripts, groups and the
  remaining fixes. `IntuneDeployment.ps1` still opens the classic window
  by default.

### Fixed

- **Batch Deploy dropped supersedence.** The classic Batch Deploy wrote
  the step's settings in a format the step didn't read for supersedence,
  so it was silently left out. The web Deploy writes it correctly; the
  classic Batch Deploy is unchanged in this release.

### Changed

- App state setup is now shared by both interfaces
  (`code/Private/AppState.ps1`), and so is the catalog list row
  (`Get-CatalogRow`). The app version now lives in `AppState.ps1`.

## 1.9.0

### Added

- **Add required permissions with one button.** Settings > Certificate >
  "Add required permissions..." signs you in once and adds the Microsoft
  Graph application permissions this app uses to the app registration:
  the required ones, and the optional ones if you choose. Anything
  already listed there is kept. It then opens the registration's API
  permissions page in Entra, where an admin clicks "Grant admin consent".
  "Open API permissions in Entra" goes straight to that page at any
  time.
- The permission report and the setup checklist name that button and
  include a clickable link to the registration's API permissions page.

### Changed

- **Faster Test connection and lookups.** The Graph module is looked up
  once per session. Before, every Test connection and some lookups
  searched every module folder on the machine.
- **Smoother catalog list.** The list is double buffered, so it no
  longer flickers when scrolling or filtering. It also no longer creates
  a new font object for every styled cell on every repaint.
- **Readable status colours.** Green, amber, blue and grey status text in
  the list now has at least 4.5:1 contrast. The old DarkOrange and
  SeaGreen were well under that.
- The Settings log says what will appear in it, instead of opening as an
  empty black box.

### Security

- Links in the Settings log only open `https://` addresses. The log
  shows text from Graph error responses, and a `file://` link in one
  could otherwise have started a program.

## 1.8.0

### Security

- **App names can't run code during packaging.** Folder names were
  pasted into PowerShell code with `'` doubled. PowerShell also ends a
  string on the typographic quotes `‘ ’ ‚ ‛`, so a crafted app name (from
  a catalog file, or copied over from Intune) could run its own code on
  Package. Step parameters are now passed as values and never parsed as
  code.
- **Winget IDs can't inject into device scripts.** The generated
  detection script and install and uninstall commands run as SYSTEM on
  every targeted device. A Winget ID is now always a single-quoted,
  escaped literal in them, and a `$(...)` in one is never run.
- **App IDs must be GUIDs.** An App ID from a catalog file goes straight
  into Graph addresses, so a value like `../../v1.0/groups/<id>` could
  aim Delete at a group. The catalog now drops App IDs that aren't
  GUIDs, and the delete step refuses them.
- **The downloaded packaging tool must be signed by Microsoft.**
  IntuneWinAppUtil.exe comes from a GitHub branch and runs on every
  package. It's only kept if it has a valid Microsoft Authenticode
  signature, and its temp files have unique names.
- **Generated certificates have non-exportable private keys.** Only the
  public .cer is ever needed.
- **Certificate upload no longer leaves your sign-in behind.** That
  sign-in carries Application.ReadWrite.All on your own account. It now
  only lasts for the one operation, and isn't cached in your profile.
- **No storage SAS signature in the log.** A failed upload logs the
  address without its signed query.
- Windows' reserved names (`CON`, `NUL`, `COM1`, ...) and control
  characters are kept out of app folder names. Each background step gets
  its own uniquely named script, so two runs of the same step at once
  can't overwrite each other.

### Added

- **Setup checklist after Test connection.** The log now shows each
  step of the first-time setup as done, failed or not checked yet:
  - the Graph module
  - the connection details
  - the certificate on this machine, with its private key and not
    expired
  - Entra accepting the certificate
  - the required permissions with admin consent
  - the settings saved

  Under the first step that isn't done, it says what to do next.

### Changed

- **Background steps no longer look like malware to endpoint
  protection.** Every background PowerShell started with an
  unreadable `-EncodedCommand <base64>` command line, which Cortex XDR,
  Defender ASR and similar tools block or report. This covered pipeline
  steps, module checks and the module installer. They now run
  `powershell.exe -File <app folder>\code\Runner\Invoke-AppStep.ps1
  -Spec <file>.json`, a file that ships with the app. The JSON file says
  in plain text what to run and is deleted as soon as it's read. No
  script runs from `%TEMP%` any more: the Graph helper sits next to the
  step script in the app folder, and the module installer is no longer
  written to a file at all.

## 1.7.0

### Added

- **PowerShell module conflicts are named, with a restart.** When a
  module already loaded in the app's window (usually Az,
  ExchangeOnlineManagement, PnP or an older Microsoft.Graph, from the
  PowerShell profile) brings different versions of the libraries
  Microsoft Graph needs, sign-in used to end in a .NET error such as
  "RefreshCacheAsync ... does not have an implementation". Test
  connection now checks for this first. Any Graph sign-in in the window
  that fails this way also gets the check. It names the module in the
  way and offers to restart the app without the profile.
- **Error and status texts can be copied.** Right-click any text in a
  window, such as the result under Test connection or a check's status,
  and choose Copy.

### Fixed

- **Diagnostics opened from Settings checked the old connection.** With
  a new certificate or Client ID not yet saved, it checked the old one
  and reported it missing. It now offers to save the changes first.
- **A sign-in from before granting permissions kept being used.** The
  app's lookups reuse one Graph sign-in. After Test connection ran
  without permissions, that sign-in stayed in use with a token that had
  no permissions, for up to an hour, and Intune answered 401. Test
  connection no longer leaves its sign-in behind. Saving settings,
  running Diagnostics and changing the certificate all start a fresh
  sign-in, and a 401 now names the missing permission.

### Changed

- **Missing permissions come with the fix.** Test connection and
  Diagnostics list what already works and each permission still to add,
  marked as required or optional with what it's for. They also give the
  path in the Entra admin center (Application, not Delegated), the
  admin consent step, and what to check when a permission shows as
  granted but still doesn't work.
- **Clearer certificate sign-in errors.** A certificate that isn't on
  this machine any more, and one that Entra ID doesn't accept (usually
  not uploaded to the app registration yet), each get their own
  plain-language explanation and not the raw .NET error.

## 1.6.0

### Added

- **Choose how Winget apps install.** "Edit default values" has an
  "Install with" setting: Winget-AutoUpdate (Winget-Install.ps1, as
  before) or the Winget command, which calls winget.exe directly and
  needs nothing else on the device. It decides the install and
  uninstall commands a Winget app gets by default. Apps that already
  have saved commands keep them.
- **Switch existing apps too.** Right-click apps → "Change install
  method..." (or "Install with" in Batch edit Intune fields) moves them
  between Winget-AutoUpdate and the winget command, each with its own
  Winget ID, and pushes the change to Intune - or to the catalog only.
  The confirmation says how many switch; an app whose commands were
  edited by hand keeps them, and the log says so.

## 1.5.0

### Added

- **Checks is one run and one list.** It used to be eight tabs - Sync
  check, App IDs, Audit, Metadata sync, Dependencies, Catalog groups,
  Winget packages, Diagnostics - most answering part of the same
  question, each reading Intune on its own. Now "Run checks" reads
  everything once and lists every problem in one place: how the catalog
  lines up with the apps in Intune (not in the catalog, renamed, App ID
  gone, App ID not set), each deployed app's metadata, groups,
  dependencies and assignments, the catalog's own dependencies, its
  groups against Entra ID, and its Winget IDs ("Skip Winget IDs" leaves
  out the slow part). Each row says what the catalog has and what the
  other side has; the buttons under the list are the fixes for what is
  selected - Pull, Push metadata, Push groups, Add to catalog, Set,
  Choose or Clear App ID, Use Intune's name, Open app, Find Winget ID,
  Re-check. "Show" narrows the list to one area. It opens on what is
  already known (the last audit, the catalog's own dependencies), in
  italics, and still keeps the Last Audit column up to date.
- **Diagnostics is in Settings** ("Run diagnostics..." on the Connection
  tab) - it checks this machine's setup, not the catalog.
- "Get apps from Intune..." on an empty catalog and the grid's "Run
  audit..." open Checks and start straight away; "Pull metadata and
  groups from Intune..." opens the pull itself again.

- **Supersedence, under Dependencies on Requirements and behaviour.** Pick
  the Intune apps this one supersedes - usually an older version that
  only exists in Intune, so the picker lists Intune's apps as well as the
  catalog's - and whether it updates them or replaces them (uninstalling
  the old app). Saved in the catalog by App ID, sent by Deploy, Push
  Metadata and the batch windows, read back by Pull from Intune, and
  compared by Checks and the Local vs. Intune compare. An app that has
  never recorded its supersedence keeps whatever Intune has on an update,
  and isn't reported as different until it does.

- **App version and "Show this as a featured app in the Company Portal"**
  - the two app-information fields Intune has that the catalog didn't.
  Both are on the Metadata tab (App version beside Publisher), saved to
  the catalog, sent by Deploy, Push Metadata and Batch Deploy, read back
  by Pull from Intune, and compared by Checks and the Local vs. Intune
  compare. Batch Edit can set Featured app on several apps at once.
  A blank App version leaves Intune's value alone, like the other
  optional fields. A catalog entry saved before these fields existed
  isn't reported as different by Checks until it has them (a Pull or a
  save fills them in), and an App version on its own doesn't mark an app
  as Custom Config.

### Fixes

- **Updating an app no longer deletes its supersedence.** Intune keeps an
  app's dependencies and supersedence in one list, and setting
  dependencies replaces that whole list - so every Update or Push
  Metadata from here removed any supersedence set in the Intune portal.
  The app's current supersedence is now read first and sent back with the
  dependencies; if it can't be read, the dependency step is skipped
  rather than risk removing it. **If an app of yours had supersedence and
  was pushed from an earlier version, check it in the portal - it may
  need setting again.**
- **Deleting an app that another app depends on keeps that other app's
  remaining relationships intact.** Clearing the blocking dependency
  resent every other relationship as a dependency, supersedence and
  other apps' entries included.
- **Closing the app editor warns about unsaved edits on its Intune
  tabs.** Cancel, the window's X and Previous/Next only asked about the
  Catalog tab's fields, so metadata typed on the Deploy tabs was
  discarded without a word.
- **Batch Edit accepts a change made only on its "Description and
  commands" tab.** Ticking just Publisher (or any text field, or Install
  context) was refused with "Check at least one field to change".

## 1.4.9

### Added

- **Filter the grid by problem** - Has a problem, Differs from Intune,
  Not deployed, Package missing - beside the search box. Copy App ID is
  on the right-click menu.
- **Push metadata from more places.** The main grid's right-click menu,
  the audit's results and the Last Audit window (now a small window with
  Pull from Intune, Push groups and Push metadata, not a message box).
  For one app it opens the app editor on its Deploy side, the compare
  starting on the catalog's values; for several, one window compares
  them with Intune and pushes the ticked ones.
- **The audit says what to do about a difference, and does it.** It
  offers both Pull and Push, with Select all that differ; Push is split
  into Push groups and Push metadata. It opens with the last known
  results and how old they are, and Re-check selected audits just those.
- **Group differences say which side has which groups**, in the audit,
  Last Audit and the app editor. The editor's Assignments tab compares
  its groups with Intune the first time it opens.
- **A Package location card on the app editor's Catalog tab** - the
  resolved package, whether it was found, Open folder and Copy path -
  replacing the grid's Package folder column.

### Fixes

- **Metadata typed in the app editor's Deploy tabs is saved to the
  catalog.** Publisher, Owner, Developer, the two URLs, Notes and every
  other field there were only written by a successful deploy - "Save app
  to catalog" kept whatever metadata was already on file and never read
  those tabs, so values entered without deploying were lost. It now saves
  them whenever one was changed by hand (checking them first, the same
  way "Save local copy..." does); an app nobody edited there keeps its
  metadata exactly as before.
- **A new app no longer deploys with "Package file not found: ...\App.intunewin".**
  "Add app..." builds the Intune tabs before the app has a name or a
  Winget ID, and an empty name resolves to `App`. The tabs only caught
  up when a field lost focus or you switched tabs, so an ID picked with
  "Search winget..." left a Winget app looking like a custom one (no
  commands, no detection, no init.intunewin) until you opened Package
  and detection - and a custom app's package never followed its name at
  all. Deploy now catches the tabs up on the name, Winget ID and package
  path itself before it checks anything, and the search does it at once.
- **The package path set in the app editor is the one Deploy uses.** The
  Intune tabs, and Deploy from the grid, worked the path out from the
  app's name and ignored the one stored for it.
- **Saving metadata no longer forgets an app's package path.** Deploy,
  Push Metadata and "Save local copy..." rebuilt the catalog entry
  without it, as did "Delete from Intune" and exporting the catalog as a
  template - so a package kept somewhere its name doesn't predict had to
  be picked again.
- **Deploying from the grid after changing the display name no longer
  duplicates the app in the catalog.** The result was saved under the
  display name sent to Intune rather than the catalog entry's own name,
  so it landed as a second entry, and the original was then renamed to
  match - two entries with the same name and App ID.
- **A failed read of an app's groups no longer looks like "no groups".**
  Pull groups from Intune used to untick every group and report a match;
  a group name Intune can't resolve no longer shows as a difference or
  gets its ID written into the catalog.
- **Closing the Local vs. Intune compare before an update doesn't send
  it.** From Push metadata, Cancel used to send Intune's own values back
  and save them into the catalog.
- **Last Audit keeps a time per check**, so a partial check no longer
  makes old results look fresh; batch Push metadata no longer marks
  unchecked fields as OK.

### Polish

- The grid drops the Uncommon and App ID columns and counts groups in one
  column; fixed-length columns are sized once to their longest value.
- "Update Metadata" is called Push Metadata, as everywhere else.
- A status with good news plus a note is no longer shown in warning
  orange.
- The audit's buttons stay in place on the Checks tab.
- The release zip holds only what runs the app.

## 1.4.8

### Fixes

- **An app imported from Intune now gets its Winget ID, Type and
  Version.** Type and Version came back with the same fetch that reads
  everything else and were being dropped, which is why an imported app
  showed those columns blank. The Winget ID is not an Intune field at
  all, so it is read out of the install command - an app deployed
  through Winget-Install.ps1 carries `-AppIDs "Some.App"`. That decides
  whether the app is treated as a Winget app or as an uncommon one
  needing its own .intunewin, so it is worth more than a filled column.
- **The Winget ID read back in 1.4.7 could include the command's
  arguments.** A real command puts them inside the same quoted string -
  `-AppIDs "Adobe.Acrobat.Reader.64-bit --scope machine --override "` -
  and the whole string was taken as the ID. It is the first token; an
  identifier never contains a space. **If you imported apps with 1.4.7,
  check the Winget ID column: any value containing a space was stored
  wrong and needs correcting by hand.**
- **The Type/Version backfill could only run once per session.** Its
  guard meant "already ran" and was set even when it found nothing to do,
  so on a complete catalog - or an empty one about to be filled from
  Intune - it was spent seconds after launch and could not run again
  until a restart. Anything arriving afterwards without a type kept blank
  columns: an App ID attached by "Look up App IDs", an app added in the
  editor, an import whose fetch failed. The guard now means "a queue is
  running", so Reload picks up whatever is still missing.

## 1.4.7

### Added

- **An empty catalog can be filled from Intune.** Pointing this at a
  tenant that already has apps in it and starting from nothing is an
  obvious first move, and the empty-catalog screen offered three buttons,
  none of which was it. No new function - the sync check has always
  listed what is in Intune with no catalog entry and added the ones you
  tick; it just lived on a tab of the Checks window, which is not where
  anyone looks when the question is "how do I start".
- **Settings > About**, with the version, the copyright line, the
  GPL-2-or-later notice and warranty disclaimer, links to the site,
  source and licence text, and what is third party. The version used to
  be answerable only from the window title.

### Fixes

- **An app added from Intune arrives whole.** Adding one calls the same
  fetch that reads the ENTIRE app - description, publisher, install and
  uninstall commands, architecture, run-as account, detection rule,
  minimum OS, requirements, install experience, return codes, groups and
  dependencies - and then stored none of it, telling you to fill it in
  by hand afterwards for information the tool had just been handed. Same
  Graph call either way; only the keeping was missing.
- **Dependencies are no longer lost on import,** as one casualty of the
  above, and the one that matters most: deploy order, the dependency
  overview and the audit all read that list. An app whose dependency is
  not in the catalog is now offered rather than left half-imported -
  "what you added depends on 2 app(s) that are not in this catalog ...
  add them too?" - and answering yes catches dependencies of those too.

### Polish

- **The two "add" buttons in the sync check no longer read as a pair.**
  One acts on the tick boxes, the other on the highlighted row, and they
  produce different things. The single-row one is "Review and add..."
  (it opens the editor with the app filled in); the bulk one is "Add
  ticked to catalog" and carries the count. Rows that cannot be ticked
  no longer show a tick box that refuses the click.
- The Deploy button says whether the groups go with it - "Update
  Metadata (Including groups)".
- On the empty-catalog screen, "Getting started..." moves to the end, so
  the buttons that actually fill the catalog sit together.
- A dialog that is busy when the GUI suite tries to close it is no
  longer reported as one that refuses to - test harness only, no app
  behaviour.

## 1.4.6

### Added

- **Deploy can assign the app's groups, instead of stopping at the
  upload.** An app with groups in the catalog used to go live in Intune
  assigned to nobody, and the second step was a separate window you had
  to know to open. Two settings under Settings > Automatic checks decide
  it, and they differ on purpose: a NEW app has no assignments to
  overwrite, so this is on; an UPDATE replaces the app's entire
  assignment list, so a group somebody added in the Intune portal would
  disappear because an install command was edited here - off unless you
  ask for it. The Deploy button says which it is doing ("Update Metadata
  including groups"), so it is never a surprise.
- Groups are assigned but never **created** this way. A name in the
  catalog that does not exist in Entra ID is reported and nothing is
  assigned, rather than a typo quietly becoming a real directory object.
  "Push groups to Intune..." still creates them - there you can see it
  happen.
- **Diagnostics reports every Graph permission**, not only the ones that
  run happens to need. Its checks probe what they use, so a missing
  permission for a feature they do not touch stayed invisible until it
  failed - platform scripts especially: everything passed, then the
  first Save took a 403. It now reads the app registration's own token
  and lists every feature, the same way Settings' "Test connection"
  does.
- The catalog's **Uncommon** column also flags an app pointed at a
  hand-picked .intunewin. It installs from that package rather than the
  shared winget wrapper, which is what the column exists to say, but
  having a Winget ID used to hide it. Status says why ("Custom
  package").

### Fixes

- **One app with no assignments in Intune broke the whole Unknown
  Assignments check** with "Index operation failed; the array index
  evaluated to null". An app with nothing assigned produces an empty
  set, PowerShell returns an empty array as `$null`, and the comparison
  then indexed a hashtable by a null key. A single app was enough to end
  the run for every app in it. The same fault could have sent an empty
  assignment body when pushing groups.
- **A check that had stopped kept saying "(checking...)".** The audit
  runs two fetches; if one failed it wrote its error to the status line
  and stopped, and then the other one finished and overwrote that error
  with a green "Audit complete" - over a column still reading
  "(checking...)" for every row. Failures are now reported at the end,
  every abandoned cell says what actually happened, and a run you stop
  yourself goes back to "(not checked)" rather than claiming to have
  failed.
- **The audit reported a detection rule as differing when it was
  identical.** The catalog keeps every detection field the editor has a
  box for, so a File rule switched to "exists" still carries the
  operator and value from before. Those two are never sent for "exists"
  - Intune has no such concept there - so the comparison flagged two
  fields neither side can act on, permanently, with nothing you could do
  about it. Also affected Registry/"exists" and MSI with no version
  operator.
- The Checks summary counted a check that **failed** as an app that
  **differs**, so "3 app(s) differ" could mean "3 app(s) we could not
  ask about". Those are reported separately now.
- Catalog groups reported every row as not found in Entra ID, rather
  than the rows that actually were.
- The orphan-folder check no longer flags a folder an app deliberately
  points at.

### Polish

- Button sizes follow one scheme across the app, now checked by a test:
  32px for a dialog's footer and primary actions, 30px for a wide
  stacked button, 26px for a small one attached to a control. Seven
  dialogs had "Select all" and "Select none" side by side at different
  widths.
- "Remove group from apps" and "Add favorite to apps" had 6px between
  the app list and the first button and 12px of bottom margin, which
  read as crowded rather than deliberate.

## 1.4.5

### Fixes

- **Deleting a script that only exists locally asked Intune to delete
  it.** A local-only script has no Intune id because it is a file, so
  the request went out with no id at all and Graph answered "No OData
  route exists that match template ~/singleton/navigation with http verb
  DELETE" - true, and no help at all. Delete now recognises which it is:
  a local-only script is a file, named and removed, with nothing sent to
  Intune.
- **"Run status..." had the same hole** - it asks Intune how a script ran
  on each device, which for one that has never been there is the same
  empty request. It is disabled for local-only rows.
- Deleting a script that IS in Intune now says what happens to its local
  copy: it stays until the next "Save local copies".

## 1.4.4

### Fixes

- **"Save local copies" hung, and could have deleted your local copies.**
  Two separate faults. The save unrolled a generic list with `@(...)`,
  which throws "Argument types do not match"; nothing caught it, so the
  exception escaped the timer driving the save and the dialog sat on
  "Reading 'x' (1 of 1)..." with no error and no way forward. And the
  save *prunes* - the folder is the catalog, so files not in the set are
  removed - which meant a failed read would have deleted the local copy
  it had just failed to read. It now prunes only when every script was
  read, and says so when it doesn't.
- **A logging failure could take the app down with it.** A dialog's log
  box arriving empty threw "The property 'SelectionStart' cannot be found
  on this object" at the user, and took the message it was carrying with
  it. Logging now falls back to the main log instead of throwing - and
  the fallback cannot throw either.
- **The package path set in the editor was never saved.** The catalog
  writes its JSON field by field, and that field was not in the list, so
  it read back, showed in the editor and vanished on save. The catalog
  table also ignored it for any app with a Winget ID.
- **"Catalog groups: N not found" counted every group, not the missing
  ones** - a red finding for a catalog with nothing wrong with it.
- **Packages you placed by hand were reported as orphans.** The check
  matched folder names derived from the app and knew nothing about a
  package path you had set.

### The editor fills in what it can

- **The app's name now fills the display name** on the Metadata tab, and
  a Winget ID entered after the fact fills the install command,
  uninstall command and detection script. Both are built before "Add
  app..." has anything to build them from, so both used to stay blank.
  Either stops following the moment you make it deliberately different.

### Plainer answers

- **Checks says what it found**, not just that it finished: "3 app(s)
  differ", "2 group name(s) don't exist in Entra ID - those assignments
  reach nobody". Findings carry their consequence, because a count on its
  own does not tell you whether it matters today.
- **Nothing runs until asked.** Opening a tab used to start its check, so
  clicking along the strip fired off four of them. Every tab has its own
  button, and says "Not checked yet" until it has actually run - an empty
  grid reads as "nothing wrong" to anyone who did not watch it start.
- **The long checks can be stopped** - winget, Sync check and the Audit.
  What was already done is kept.
- **One "New script..."**, with "Save locally" beside "Create in Intune"
  in the editor, rather than two buttons that opened the same editor and
  differed only in where the result went.

### While in there

Platform scripts and Prerequisites moved onto the toolbar; "Look up App
IDs...", "Open other folder..." and the Verify submenu left it. Check
tabs run broad to deep. Dismiss buttons are one height throughout, the
progress bars have room around them, four file pickers open somewhere
sensible rather than wherever Windows last was, and eight buttons whose
consequence was not in their label gained a tooltip. Favorites are
"groups or users", which they always were.

### For maintainers

`GraphContract.Tests.ps1` checks the 57 Graph properties this app depends
on against Microsoft's published `$metadata`, weekly and on demand, so a
rename is news from CI rather than from a failed deployment. It catches
removals and renames; a property Graph still declares but no longer
accepts is beyond it, and the manifest says so.

## 1.4.3

### Fixes

- **"Save local copies" hung on the first platform script.** It read the
  script, its assignments and its groups, and then stopped: no save, no
  error, the status line still mid-sentence. The callback that advances
  to the next script is nested inside another callback, and reached for
  the queue without taking the local alias this codebase needs at that
  depth - so it advanced nothing, and the collection it had been adding
  each script to was not the real one either.
- **A Winget ID entered after "Add app..." left Package and detection
  blank.** Those tabs are built the moment the editor opens, when the
  Winget field is still empty, so they were built for an app with no
  Winget ID - no install command, no uninstall command, no detection
  script, and nothing that would ever fill them. Naming the ID now
  regenerates them, whether it was typed or picked with "Search
  winget...", along with the package path pointing at the shared
  init.intunewin. Anything typed by hand is left alone.
- **"Set default values" cut off every line it listed.** The list could
  not scroll sideways (the scrollbar it carried was never given anything
  to scroll) and had no tooltip either, so the right-hand end of each
  line was simply unreachable. It wraps now, and can be selected and
  copied.
- **Test connection called a feature available when it was not.** A
  registration with only `DeviceManagementScripts.Read.All` was told
  "Platform scripts: yes" - it can list them and gets a 403 on the first
  save. Reading and changing are separate rows now, and `Group.Read.All`
  gets the same treatment: it finds a group, it cannot assign an app to
  one.

### Fewer places to look

- **Intune sync check** is the eighth tab of the Checks window rather
  than a window of its own, and **Look up App IDs...** has gone from the
  menu - it already did nothing but run the lookup and open that same
  window on its App IDs tab.
- **Platform scripts** sits beside Checks on the toolbar, and
  **Prerequisites** beside Settings, where it belongs: it installs the
  missing Graph module rather than reporting on anything. The "Verify"
  submenu held only that, so it is gone.
- **Open other folder...** has gone from the menu too - Settings >
  Folders > Catalog does the same job and shows you where the folder
  currently is. Switching catalogs there now asks before discarding
  unsaved changes, which the menu entry always did and this path did not.
- Catalog maintenance is in alphabetical order.

### While in there

The Checks window no longer describes its tabs as read-only, because
three of them write: Metadata sync, App IDs and the new Sync check. Enter
no longer dismisses it either - fine on a window that only reports, a way
to lose your place on one with per-row action buttons. Esc still closes.
In the app editor, "Push groups to Intune" is the same width as "Pull
groups from Intune" above it.

## 1.4.2

### Where this app keeps things

**Settings... > Folders** lets each folder this app writes to be pointed
somewhere else: the catalog, built packages, the shared Winget package,
the packaging tool, platform script copies, logs and catalog backups.
They were all built as `data\<something>` next to the app, at ten call
sites, with no way to move any of them - which is wrong in both
directions on a machine where the app lives under Program Files, or where
the catalog belongs on a share and the logs do not. Leave a box empty and
that folder follows its default, including if a later version moves it -
and an empty box shows that default greyed inside it, so every row says
where it is actually writing rather than saying nothing at all.

### The suite brings its own packaging

The two files needed before anything can be packaged have never shipped
with this app, and neither had a button:

- **Download packaging tool** fetches Microsoft's Win32 Content Prep Tool.
  It used to download itself silently the first time packaging ran, which
  is fine until the machine has no internet at the moment you press
  Package.
- **Build init.intunewin** makes the one package every Winget app deploys
  with. A missing one failed every Winget app with "Package missing" and
  nothing offered to fix it. **Deploy** now offers to build it - and to
  fetch the tool first if that is missing too - at the moment a Winget app
  finds it gone. Batch Deploy says where the fix is instead of listing
  every common app as "package not built yet".

### Edit default values says what each field shipped as

The page showed the values in force but never what they started from, so
the only way back from one changed field was **Reset to built-in
defaults**, which threw away the other eleven as well. Anything that
differs from the shipped value now carries a **built-in: x64** link that
puts back just that one field. Requirements moved from four boxes across
one row to two rows of two to make room, and the return-codes table fills
its own width instead of sitting in the left half of it.

### Fixes

- **The Settings window hid its last folder row and wasted 86px under the
  buttons.** Its log sat 60px too high, painting over the bottom of the
  tab page below it. Both were the same mistake, measured from the top of
  a window whose height is fixed by the smallest screen it has to fit.
- **On a smaller screen, Checks drew "Sync selected" on top of its own
  log.** 1.4.1 claimed to have fixed this and had not: a dialog that
  becomes a tab was having anything near its bottom edge re-anchored to
  the bottom of the page, and a page can be shorter than the dialog it
  came from - a tab strip costs height, and twice that once the captions
  wrap. A bottom-anchored button on a short page does not scroll into
  view, it rides up over what is above it. Tabs keep the vertical layout
  they were built with now, and a page that wants its content to fill the
  height says which control that is.
- The Metadata sync tab ended in empty space, because it was the one page
  in that window that never named its content control.

## 1.4.1

### Fixes for 1.4.0

- **On a 1024x768 screen, "Check against Intune" drew its metadata log on
  top of the Sync selected button.** That window is 1320 wide and is
  shrunk to fit a smaller screen, and 1.4.0's tidy-up of window margins
  took 14px it could not spare. It keeps its own margins again.
- **"Check Intune when opening Deploy" did nothing when Deploy was opened
  from the app editor**, which is the usual way in since 1.3.3 made an app
  one window. It armed itself on the deploy dialog, and that dialog is no
  longer the window that opens - the editor is.
- **"Refresh from Intune" could not be reached from the app editor at
  all.** It was only ever revealed by the same handler above, so it stayed
  hidden. It is always available now: wanting to re-read an app after
  someone else has touched it has nothing to do with whether the automatic
  check is switched on.

### While in there

The app editor names the app it is editing - **Edit app - 7-Zip** - and
follows renames as you type. Five tabs in, nothing else on screen said
which app you had open. It is also 51px taller, so the Assignments tab
stops scrolling for its last group, and **Refresh from Intune** and
**Compare** sit beside the status text they act on instead of above the
buttons that close the window.

## 1.4.0

### The catalog grid keeps your place

Clicking a column header sorts by it, and clicking it again reverses it.
It never did before: the grid is bound to a plain list, which cannot sort
itself, so the click did nothing at all. The rows are ordered before they
are bound instead, which is also what makes the order survive everything
below.

That matters because the grid is thrown away and rebuilt constantly - on
every save, deploy, sync, and on every keystroke in the search box.
Everything it knew went with it, so after a deploy you were back at the
top with nothing selected. Your selection and your scroll position come
back now, and the selection is remembered by app **name**, not by row or
catalog index, because those shift when an app is added, removed or
sorted.

The one case where a selection cannot come back is an app the current
filter hides. Binding a list selects the first row by itself, so that is
cleared deliberately - otherwise the selection lands on whichever app
happens to sort first, and the next Deploy acts on **that** one.

Sort column, direction and column widths survive a restart, and the
window comes back where it was left. A saved position is used only if it
still lands on a monitor attached right now: undock a laptop and
yesterday's coordinates put the window somewhere unreachable, which looks
exactly like the app failing to start.

### Typing in the search box is not a workout

Every character rebuilt the whole grid, and a rebuild walks
`data\app-packages` recursively for every app with no Winget ID, hunting
its `.intunewin`. A four-letter filter meant four full rebuilds and dozens
of directory walks, felt as the box lagging behind the typing. It waits
250ms for typing to stop now. **Esc** clears the filter.

The status bar said "120 apps" above a grid showing three of them - the
one moment that number is worth reading, and the one moment it was wrong.
It says "Showing 3 of 120 apps" while a filter is on.

Two other things in that same path: working out an app's default metadata
scanned the whole catalog once per configured default dependency, once
per app, on every refresh (333ms to 70ms over 200 apps), and the status
bar's three assignment totals were three separate walks where one does
(29ms to 9ms).

### Every check in one window

Dependencies, catalog groups against Entra ID, Winget IDs and this app's
own diagnostics were four menu entries and four windows, with nothing to
tell you from the outside which one answers the question you have. They
are tabs of **Checks** now.

A tab's check runs when you open that tab, never all four when the window
opens - two of them cost real time. **Run all checks** is there for "is
anything wrong?", and runs them strictly one at a time, because a second
concurrent directory lookup is refused outright and would report a
failure that isn't real. A full run also reads the tenant's groups and
users **once** rather than twice, since two of those checks each read the
whole directory.

### Enter is no longer the answer to "are you sure?"

Twelve confirmations focused **Yes**, so Enter confirmed them - including
several that follow a click which already armed the action, where the
Enter confirming the first thing carried into the second. Saving a
catalog with duplicate App IDs, deploying through a circular dependency,
"Also remove these from the local catalog entirely?" after an Intune
delete, clearing a stale App ID, renaming a group in Entra ID, uploading
a certificate: all default to **No** now. A prompt that only offers a next
step, like batch assign's "Add a favorite group now?", still does not.

### The toolbar says what it is

Nine buttons sat under one box titled "Get started" while doing three
different jobs. They are **Catalog**, **Intune** and **Setup** now, and
the primary nine have Alt-key shortcuts. The three checkboxes that lived
between them are persistent settings, so they moved to Settings' new
**Automatic checks** tab, leaving the toolbar as actions only.

Also in the main window: **Ctrl+F** goes to the search box, **F5**
reloads, and an empty catalog explains what a catalog is and offers the
three ways forward, instead of showing a blank grid and "0 apps".

### Windows that use the window

The app editor and Deploy were a narrow column in a wide window: fields
stopping a third short of the right edge, and group lists so narrow that
`SG-Intune-Win32-Required-Production-AllManagedDevices-EMEA` clipped
mid-word. Everything ends at one right edge now, and those lists are more
than twice as wide.

The status line and the "bold blue label" legend sat in a bordered box
stacked above the log - two blocks above the buttons, both dark in the
dark theme, the upper one usually empty and reading as a second log that
never fills. They are plain lines above the log now, which is the one
block down there. The actions sit on a single row measured from the
window's own edges, so **Update Metadata** joins Cancel on the right
instead of floating on a line of its own above a 440px gap.

### Platform scripts have a local catalog too

The apps have always been a folder of files you can keep in git. The
platform scripts now are as well: **Save local copies** writes what the
tenant has into `data\script-data`, the same shape the apps use.

And it goes both ways. **New local script...** writes one locally without
sending anything anywhere, for preparing it before it goes live. It then
appears in the list as **Local only**, alongside the tenant's own scripts,
because a local script you cannot see is a local script you will forget to
push. Edit opens it straight from its file, and saving creates it in
Intune. A script deleted from the tenant but still in the catalog shows up
the same way, rather than vanishing from view while its file stays on
disk.

### Under the hood

`GridBehavior.GuiTests.ps1` is new: it drives the real grid with the real
`Update-Grid` over a fixture catalog and checks the sort order, the
selection and the scroll position a rebuild has to put back. It caught a
real bug in that rebuild before it shipped, and it runs in CI beside the
other four GUI suites.

## 1.3.3

### An app is one window

Editing an app and deploying it were two windows for one thing. They are
one now: **Catalog, Assignments, Metadata, Package and detection,
Requirements and behaviour**, with the status box, the log and the deploy
button under all five.

Nothing was rewritten to get there - the deploy dialog builds exactly as
before and hands its pages to the host instead of opening a window. What
did need care: the places that closed the deploy window now close whichever
window is showing it, and the catalog save that used to happen when that
window returned now runs the moment a create or update succeeds.

### All three Intune checks in one window

**Look up App IDs**, **Intune audit** and **Sync metadata** ask three
versions of one question and all three began with the same read of every
app in the tenant. They are tabs of **Check against Intune** now, sharing
that one fetch - so the obvious next question no longer costs another
window and another wait.

### Install context can no longer be asked for where it cannot happen

Batch edit offered it for apps already in Intune, which Graph refuses
outright ("The 'RunAsAccount' property cannot be patched for the
'Win32LobApp' type"). It is offered only with **Catalog only** ticked now.

### Dialogs that stopped being walls

- **Deploy to Intune** is three tabs - Metadata, Package and detection,
  Requirements and behaviour - with the status box, the log and the buttons
  below them, since those belong to the whole dialog. Detection moved under
  the install commands, which is what the extra 400px of width was for, so
  the window is 900x912 instead of 1300x1035.
- **Settings** is Connection and Certificate: two unrelated jobs, and only
  one of them is ever the reason it is open. The log stays below both,
  because Test connection sits on Connection and writes into it. 930x970
  becomes 930x658.
- **Batch edit Intune fields** puts its two field columns on tabs and keeps
  the app list beside them - which apps and which fields are one decision.
  1180x900 becomes 870x900.

The layout audit only ever measured whichever tab happened to be open, so
two thirds of Deploy, and every page but the first of the main window, were
never checked at all. It now walks each page in turn - and caught a bug in
this very change within a minute of being taught to.

### Deleting groups

**Group manager > Delete several groups...** ticks off a list instead of
repeating the same three steps per group. Groups the catalog still uses are
marked, and the confirmation names the apps whose assignments would break
rather than counting them. One group failing doesn't abandon the rest.

## 1.3.2

### Install status works against a current tenant

It never had. Two faults, both confirmed fixed live:

- The app asked for `getDeviceInstallStatusReport`, an action that exists in
  neither beta nor v1.0 of Graph - several guides still name it - and got
  "Resource not found for the segment". The action is
  `retrieveDeviceAppInstallationStatusReport`. The fallback to
  `mobileApps/{id}/deviceStatuses` is gone: that navigation property has
  been removed from `mobileApp` in both versions, so it could only ever add
  a second, more confusing error.
- Graph declares that action as a stream, so its JSON arrives as
  `application/octet-stream` and the SDK refuses to parse it. The request
  now asks for the raw response and reads it.

A report holding exactly one device row came back as one row per column,
each with a single cell: `$x = if (...) {...}` sends its value through the
pipeline, which unrolls a one-element array. Every test until now used two
or more rows.

### A refusal now says which permission is missing

"Forbidden" alone never says what to add, and the app answered "likely
missing a required permission" while Graph had already named the scopes it
wanted. Graph's response body was reaching the log and nothing else:
`ErrorDetails` does not survive leaving a runspace, so the dialog got an
exception with none. The body now travels with the exception.

**Settings > Test connection reports what the token is allowed to do** -
the permissions it carries, which feature each missing one blocks, and
whether the token belongs to a different app registration than Settings
names. Signing in successfully and being permitted anything are different
questions, and the test only ever asked the first: an app registration
allowed to do almost nothing still passed it.

### Elsewhere

- "Save changes?" no longer reappears on every close: the question was
  asked without owning the window behind it, so each further Close or Esc
  stacked another copy. Answering Yes with an incomplete Tenant ID, Client
  ID or thumbprint now says what is missing and offers to close anyway.
- The first-time setup guide opens beside Settings instead of on top of it,
  so it can be read while the fields are filled in.
- **Batch edit Intune fields** is laid out in three columns.
- The GUI tests run in parallel: about a quarter of an hour down to five
  minutes.

## 1.3.1

- **"Save changes?" no longer comes back over and over.** The question was
  asked without owning the window behind it, so every further Close or Esc
  stacked another copy of it, and answering Yes with an empty Tenant ID,
  Client ID or thumbprint left the window open with nothing to click. The
  question now blocks its own window, and when the settings can't be saved
  it says why and offers to close and lose the changes. The same ownership
  fix applies to the app editor, the favorite groups manager, the main
  window and every dialog that asks before closing.
- **The first-time setup guide is now a separate window**, opened beside
  Settings instead of on top of it, so the steps can be read while the
  fields are filled in. It closes with Settings.
- **Install status** works again: the report Intune builds needs `select`
  and `orderBy` in the request, and without them every lookup came back as
  BadRequest.
- **Batch edit Intune fields** is laid out in three columns - the apps, the
  requirements and install behaviour, and the description and commands -
  with each text field's label above its box, instead of one very tall
  column.

## 1.3

### Fixes from a live tenant

- **Install time required** is now kept in the 5-minute steps Intune
  actually stores. Entering 61 used to be sent as 61 while Intune kept 60,
  so the catalog and Intune disagreed for ever and the audit reported that
  difference on every run. The field snaps as you leave it (61 -> 60,
  64 -> 65), and is capped at Intune's maximum of 1440 minutes.
- **Deploy to Intune stays open after a successful run**, so the log box
  can still be read - the success popup's OK used to close the whole
  window. The action buttons are disabled afterwards and Cancel becomes
  Close; closing still saves to the catalog exactly as before.
- The app editor's **Excluded from** list was built but never added to the
  window, so exclusions couldn't be seen or changed.

### Templates, and a Deploy dialog that doesn't wait

- Right-click apps > **Clear App ID...** forgets which Intune app an entry
  belongs to (Intune itself is untouched), and **Save as template...**
  copies the selection to a folder without App IDs, so the same
  configuration deploys as new apps - in another tenant, or this one.
- **Check Intune when opening Deploy** (toolbar, Sync box, on by default):
  turn it off and "Deploy to Intune" opens immediately with what's saved
  here, offers **Refresh from Intune**, and checks Intune automatically
  right before an update is sent - the moment where a stale value could
  actually overwrite a newer one. Drift is shown there, field by field,
  before the update continues.
- **Batch edit Intune fields...** can now also change description,
  publisher, owner, developer, information and privacy URL, notes, install
  and uninstall command and install context, and has a **Catalog only**
  mode that contacts Intune not at all - so apps that were never deployed
  can be bulk-edited too.

### Excluded groups

An app can now carry an **Excluded from** list next to Required, Available
and Uninstall: those groups never get the app, whichever list would
otherwise have covered them ("everyone in Sales except contractors").
Before, exclusions had to be set in the portal - and the next push from
here wiped them.

The preview shows exclusions as their own lines, and a target the catalog
can't express (All devices, All users) is now listed as "WILL BE REMOVED"
instead of disappearing without a word.

### Winget package check

**More actions... > Verify > Winget package check...** asks winget on your
machine whether each catalog app's Winget ID still exists. A renamed or
dropped ID keeps working on devices that already have the app, but fails
to install on every new one, which otherwise only surfaces as install
failures much later. Versions aren't compared on purpose: the deployed
install command takes whatever Winget ships at install time, and the
generated detection rule matches the package ID, not a version.

### Platform scripts

**More actions... > Intune > Platform scripts...** lists the PowerShell
scripts Intune runs on enrolled Windows devices, and lets you add, change
and delete them without the portal: paste a script or load a `.ps1`, set
the name, description and file name, choose whether it runs as the system
account or the signed-in user, in 32-bit, and whether a signature is
required, then tick the groups that get it.

Saving replaces that script's assignments in Intune with exactly the
groups ticked, and says so before it does. Changing a script makes Intune
run it again on devices that already had it. Needs
`DeviceManagementScripts.ReadWrite.All` as an application permission
(the older `DeviceManagementConfiguration.ReadWrite.All` also works), plus
the `Group.Read.All` the app already uses to resolve group names.

Each script's **Run status...** shows how it actually went per device -
Intune's own state, its result message, the error of a failure and when it
last ran.

### Installation status of an app

Right-click an app in the catalog and choose **Installation status...** to
see what Intune reports about it, per device: the device, its user, the
state, the error code of a failure (in red, with the searchable hex form),
the version and when it was last reported. **Failed only** filters the
list, **Copy list** puts it on the clipboard, and **Refresh** asks Intune
again. Read-only - nothing here changes Intune or the catalog.

The numbers come from Intune's reporting pipeline, the same one behind the
portal's own "Device install status" view, so a very recent install or
failure takes a while to appear. It reads the report endpoint the portal
uses, and falls back to the older `deviceStatuses` endpoint if a tenant
doesn't answer on it. Needs `DeviceManagementApps.Read.All`, which the app
registration already has.

## 1.2

### See what the app does in Intune

The dialog log boxes and the **Log** tab now show what the app sends to
Microsoft Graph and which programs it runs:

| Line | Meaning |
|---|---|
| `[GRAPH] PATCH /beta/deviceAppManagement/mobileApps/… -> OK (310 ms)` | A change in Intune or Entra ID (create, update, assign, delete). Always shown. |
| `[GRAPH] Intune app lookup: 12 read request(s) (1.4 s)` | Reads, summed up per step. |
| `[GRAPH] GET /v1.0/groups/… -> FAILED (95 ms): … (request-id …)` | A failed request, in red, with Graph's request-id - what Microsoft support asks for. Always shown. |
| `[RUN] winget search "7zip" -> 12 result(s) (2.3 s)` | A program the app ran (winget search, IntuneWinAppUtil). A failed packaging run also shows the tool's last output lines. |

- **Detailed Graph log** (Log tab) shows every read request on its own line
  instead of a summary.
- Lookups started from a dialog (Diagnostics, Group manager, App editor,
  Deploy to Intune) show their lines in that dialog's log box too.
- Only the method, address and outcome are logged - never tokens, headers,
  request contents, or the upload address of a package.
- The Log tab has **Copy log**, **Save log...** and **Open log folder**
  (`data\logs`, one file per day).

### Questions that say what they do

- Questions that delete or replace something (catalog entries, apps and
  assignments in Intune, groups, certificates, package content) now have
  **No** as the default button - pressing Enter no longer confirms them.
- **"Stop and close?"** is asked however a running dialog is closed - Close,
  Esc, the window's X or Alt+F4 - and **No** really keeps it open (before,
  the Close button closed the dialog even after No, and X didn't ask).
  Closing the Intune audit just stops it, since it only reads.
- The **app editor** asks before discarding any unsaved change (Cancel,
  Previous/Next app, X), not only for a deployed but unsaved new app.
- Closing the main window or **Settings** with unsaved changes offers
  **Save / Don't save / Cancel**. **Open other folder...** asks before
  discarding unsaved catalog changes, like **Reload** does.
- Clearer questions: app names instead of App IDs for duplicates, which
  catalog apps use a group before it's deleted or renamed, a warning when a
  local certificate is the one the app signs in with, what Yes changes when
  a dependency blocks a delete. Double questions were merged (last
  certificate, typing DELETE in bulk delete).
- If a duplicate warning during another action is answered with No, the
  Log tab says the change wasn't saved.

### Fixes

- **Batch edit Intune fields**: an empty Dependencies list now removes the
  apps' dependencies (it was listed in the question but skipped). Empty
  Return codes set Intune's standard codes, in the catalog as well.
- **Push groups to Intune (multiple apps)** no longer offers to add a group
  when the apps have no App ID (that led back to the same question).
- Packaging could hang when IntuneWinAppUtil wrote a lot of output.
- The app's runtime `data\` folder is no longer tracked by git.

### Tests

- New GUI test `CloseConfirmation.GuiTests.ps1` for "Stop and close?", and
  the editor's "Discard changes?" in `CatalogCrud.GuiTests.ps1`.
- [docs/tenant-test-checklist.md](docs/tenant-test-checklist.md) lists what
  still needs a real test tenant.
