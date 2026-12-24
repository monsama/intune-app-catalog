// Intune App Catalog - layout test data (2.49.0): generic, made-up apps, groups, devices and users.
const G = ['intune-appgroup-win-device-standard', 'intune-appgroup-win-user-finance', 'intune-appgroup-win-device-pilot', 'SG-Intune-Required-Group-With-A-Long-Name', 'intune-appgroup-win-device-developers', 'All-Staff', '[All devices]', 'intune-appgroup-win-device-test'];
const now = '2026-12-09T09:00:00Z';
const raw = [
  ['Google Chrome', 'Google.Chrome', '131.0.6778.86', { managed: true, newerOnWinget: true, wingetVersion: '131.0.6778.109' }],
  ['Mozilla Firefox', 'Mozilla.Firefox', '133.0', { managed: true, pilotVersion: '133.0.3', pilotRing: 0 }],
  ['Microsoft Visual C++ 2015-2022 Redistributable (x64) Extended Edition', 'Microsoft.VCRedist.2015+.x64', '14.42.34433.0', { managed: true }],
  ['7-Zip', '7zip.7zip', '24.08', { managed: true, newerOnWinget: true, wingetVersion: '24.09' }],
  ['Notepad++', 'Notepad++.Notepad++', '', {}],
  ['Adobe Acrobat Reader DC (64-bit) with extended language support', 'Adobe.Acrobat.Reader.64-bit', '24.004.20272', { managed: true }],
  ['Company Portal', '9WZDNCRFJ3PZ', '', {}],
  ['Microsoft 365 Apps for enterprise', '', '', { office: true, officeText: 'Current channel, 64-bit' }],
  ['Contoso Line-of-Business Client', '', '5.2.1', { hasInstall: true, hasDetection: true, type: 'Windows app (Win32)' }],
  ['Fabrikam Timesheet', '', '2.0.0', { hasInstall: true, hasDetection: true, packageToSend: true, type: 'Windows app (Win32)' }],
  ['Zoom Workplace', 'Zoom.Zoom', '6.2.11', { managed: true, unsent: 'settings' }],
  ['VLC media player', 'VideoLAN.VLC', '3.0.21', { managed: true }],
  ['Git', 'Git.Git', '', {}],
  ['Visual Studio Code', 'Microsoft.VisualStudioCode', '', {}],
  ['Python 3.12', 'Python.Python.3.12', '3.12.7', { managed: true, newerOnWinget: true, wingetVersion: '3.12.8' }],
  ['Draft package without detection', '', '', { hasInstall: true }],
  ['Cisco Secure Client - AnyConnect VPN', '', '5.1.4.74', { hasInstall: true, hasDetection: true, packageStale: true, packageBuilt: now, type: 'Windows app (Win32)' }],
  ['Microsoft Teams', '', '', { msHint: 'Added in Intune itself' }],
  ['WinSCP', 'WinSCP.WinSCP', '6.3.5', { managed: true, audit: '2 issues' }],
  ['KeePassXC', 'KeePassXCTeam.KeePassXC', '2.7.9', { managed: true, unsent: 'groups' }],
  ['PowerToys', 'Microsoft.PowerToys', '', {}],
  ['Greenshot', 'Greenshot.Greenshot', '1.2.10', { managed: true, pilotVersion: '1.3.0', pilotRing: 1 }],
  ['Paint.NET', 'dotPDN.PaintDotNet', '', {}],
  ['Remote Desktop Manager Enterprise Edition', 'Devolutions.RemoteDesktopManager', '2024.3.20', { managed: true }],
  ['Not yet sent app', 'Some.Package', '', {}],
];
const apps = raw.map(([name, w, v, x], i) => {
  const inIntune = !['Not yet sent app', 'Draft package without detection', 'Microsoft Teams', 'Notepad++'].includes(name);
  const req = i % 3 === 0 ? [G[0], G[3]] : i % 3 === 1 ? [G[0]] : [];
  const av = i % 2 ? [G[1], G[4]] : [G[5]];
  const groups = [...req, ...av];
  const appId = inIntune ? `${(i + 10).toString(16).padStart(8, '0')}-aaaa-bbbb-cccc-dddddddddddd` : '';
  return Object.assign({ name, wingetId: w, version: v, appId, hasAppId: !!appId, requiredFor: req, availableFor: av, uninstallFor: [], excludeFor: i % 5 === 0 ? [G[2]] : [], groups,
    required: req.length, available: av.length, uninstall: 0, managed: false, sentAt: appId ? { p: '2026-12-01T10:00:00Z', s: '2026-12-09T08:00:00Z', g: '2026-11-20T10:00:00Z' } : null,
    status: appId ? '' : 'No App ID', hasInstall: true, hasDetection: true, updGroup: x.managed ? G[0] + '-upd' : '' }, x);
});
const ids = apps.filter(a => a.appId).map(a => a.appId);
const installOverview = { ok: true, at: '09:00', rows: apps.filter(a => a.appId).map((a, i) => ({ name: a.name, installed: 40 + i * 7, failed: i % 4 === 1 ? 3 + i : 0, pending: i % 3, notInstalled: i % 5 })) };
const updRows = apps.filter(a => a.managed).map((a, i) => ({ name: a.name, kind: 'winget', refKind: 'winget', managed: true, deployed: true, current: a.version, installed: 40 + i, failed: i % 3, pending: 1, notInstalled: 2,
  available: a.newerOnWinget ? a.wingetVersion : '', previous: i % 2 ? ['23.0', '22.1'] : [], older: i % 3 === 0 ? { devices: 7, versions: [{ version: '20.1', devices: 4 }, { version: '19.0', devices: 3 }] } : null,
  pilot: a.pilotVersion ? { version: a.pilotVersion, ring: a.pilotRing, ringCount: 3, action: i % 2 ? 'hold' : 'promote', reason: 'Only 3 of 10 pilot devices have it after 2 days - waiting for at least 80 % before it goes to everyone', at: '2026-12-01' } : null, notes: [],
  // 2.58.0: Chrome is past its pinned version on many devices (it updates itself), 7-Zip is sent as a package.
  newerDevices: a.name === 'Google Chrome' ? 25 : 0, updatesItself: false, delivery: a.name === '7-Zip' ? 'package' : 'winget' }));
// 2.80.31: an own package that isn't managed, whose detection ignores the version - its note pill and its second line
// ("Custom installer · updates not managed") are shown whole where the column has room.
updRows.push({ name: 'ZZ Custom Installer Tool', kind: 'package', refKind: 'noversion', managed: false, deployed: true, current: '', installed: 12, failed: 0, pending: 0, notInstalled: 1,
  available: '', previous: [], older: null, pilot: null, notes: [], newerDevices: 0, updatesItself: false, delivery: 'winget',
  detectionProblem: "Its detection rule doesn't compare a version - a release couldn't tell the new version from the old one." });
const attention = [
  { level: 'err', title: 'Mozilla Firefox: 3 installs failed', text: 'Firefox failed on 3 devices - 0x87D1041C: the app was not detected after install', go: 'updates', acts: [{ label: 'Promote 133.0.3', do: 'promote', app: 'Mozilla Firefox' }, { label: 'Withdraw', do: 'withdraw', app: 'Mozilla Firefox' }] },
  { level: 'err', title: 'Fabrikam Timesheet: new package to send', text: 'Its package was built again from changed files - Intune still installs the old one.', go: 'apps:all', acts: [{ label: 'Send to Intune', do: 'deploy', app: 'Fabrikam Timesheet' }] },
  { level: 'warn', title: 'Google Chrome 131.0.6778.109 is available', text: 'winget has a newer version than the pinned 131.0.6778.86', go: 'updates', acts: [{ label: 'Release...', do: 'release', app: 'Google Chrome' }] },
  { level: 'warn', title: '7-Zip 24.09 is available', text: 'winget has 24.09', go: 'updates', acts: [{ label: 'Release...', do: 'release', app: '7-Zip' }] },
  { level: 'warn', title: 'Greenshot is in Ring 2 since 8 days', text: 'All ring devices have 1.3.0 - promote it to everyone', go: 'updates', acts: [{ label: 'Promote 1.3.0', do: 'promote', app: 'Greenshot' }] },
  { level: 'warn', title: 'Zoom Workplace: changes to send', text: 'Its settings changed in the catalog since the last send', go: 'apps:all', acts: [{ label: 'Send settings', do: 'sendsettings', app: 'Zoom Workplace' }] },
  { level: 'info', title: 'Not in Intune yet', text: '4 apps are in the catalog only', go: 'apps:notdeployed' },
  { level: 'info', title: 'A new version of the catalog app', text: '2.49.0 is out', go: 'open:release' },
];
const homeLocal = { ok: true, items: attention, setup: [], apps: apps.length, deployed: ids.length, managed: apps.filter(a => a.managed).length, connected: true, lastRun: '2026-12-09T02:00:00Z' };
const homeIntune = { ok: true, items: [], summary: { onCurrentPercent: 87, devices: 312 } };
const groupsResp = { ok: true, favorites: [G[0]], groups: G.filter(g => !g.startsWith('[')).map(g => ({ name: g, apps: apps.filter(a => a.groups.includes(g)).length, uses: apps.filter(a => a.groups.includes(g)).map(a => ({ app: a.name, role: a.requiredFor.includes(g) ? 'Required' : 'Available' })) })) };
const groupGet = b => ({ ok: true, found: true, id: '11111111-2222-3333-4444-555555555555', name: b.name, description: 'Standard apps for every Windows device', duplicates: 1,
  members: Array.from({ length: 9 }, (_, i) => ({ id: 'm' + i, name: i % 2 ? 'DESKTOP-' + (1000 + i) + 'ABCDEF' : 'Firstname Lastname ' + i, type: i % 2 ? 'Device' : 'User', upn: i % 2 ? '' : `firstname.lastname${i}@contoso-example.com` })),
  uses: (groupsResp.groups.find(g => g.name === b.name) || { uses: [] }).uses });
// Some not synced for weeks and one without a primary user (2.57.0): the list's chips show, as on a real tenant.
const devices = Array.from({ length: 30 }, (_, i) => ({ id: 'd' + i, name: 'CONTOSO-LT-' + (4000 + i), user: i === 7 ? '' : `first.last${i}@contoso-example.com`, userName: i === 7 ? '' : 'First Last ' + i, lastSync: i % 4 === 3 ? '2026-10-01T10:00:00Z' : '2026-12-08T10:00:00Z' }));
const devApps = { ok: true, device: { id: 'd1', name: 'CONTOSO-LT-4001', user: 'first.last1@contoso-example.com', os: 'Windows 11 Enterprise 24H2', lastSync: '2026-12-08T10:00:00Z', entraId: 'e1' }, groupsRead: true,
  groups: G.slice(0, 8),
  assigned: apps.slice(0, 19).map((a, i) => ({ app: a.name, role: i % 6 === 5 ? 'Excluded' : i % 4 === 0 ? 'Available' : 'Required', via: [a.groups[0] || G[0]], inIntune: !!a.appId, found: i % 3 ? a.version || '1.0' : (i % 2 ? '' : '0.9'), current: a.version })),
  older: [{ app: 'Google Chrome', version: '130.0.1' }], current: [{ app: 'Some other app', version: '1.0' }] };
// 2.54.5: one failure reported long ago, without an error code (Intune's "Detail 2000") - an old state, not today's.
const devStates = b => ({ ok: true, states: Object.fromEntries(b.apps.map((n, i) => [n, i === 2 ? { state: 'Failed', error: '', meaning: '', detail: 'Failed - Intune gave no error code', lastSeen: '2026-11-13 12:07' }
  : { state: i % 5 === 2 ? 'Failed' : i % 7 === 3 ? 'Pending' : 'Installed', error: i % 5 === 2 ? '0x87D1041C' : '', meaning: i % 5 === 2 ? 'The app was not detected after install' : '', lastSeen: new Date(Date.now() - 3600e3).toISOString() }])) });   // recent, whatever today is (a fixed date turned "old")
const installStatus = { ok: true, summary: '120 installed, 3 failed, 4 pending', topErrors: [{ count: 3, hex: '0x87D1041C', meaning: 'The application was not detected after installation completed successfully.', fix: 'Check the detection rule.' }],
  rows: Array.from({ length: 12 }, (_, i) => ({ device: 'CONTOSO-LT-' + (4000 + i), user: `first.last${i}@contoso-example.com`, state: i % 4 === 1 ? 'Failed' : i % 5 === 2 ? 'Pending' : 'Installed', detail: i % 4 === 1 ? 'Install failed' : 'Installed', error: i % 4 === 1 ? '0x87D1041C' : '', meaning: i % 4 === 1 ? 'The application was not detected after installation completed successfully' : '', version: '133.0', lastSeen: now })) };
const appGet = b => { const a = apps.find(x => x.name === b.name) || apps[0]; return { ok: true, app: Object.assign({}, a, { appName: a.name, metadata: { publisher: 'Mozilla', description: 'A fast, private browser.', appVersion: a.version || '', installCommand: a.wingetId ? '' : 'setup.exe /S', uninstallCommand: a.wingetId ? '' : 'uninstall.exe /S', installContext: 'System' }, installCommand: 'setup.exe /S', uninstallCommand: 'uninstall.exe /S',
  releases: [{ version: '131.0', state: 'superseded', at: '2026-11-01' }, { version: '133.0', state: 'current', at: '2026-11-20' }, { version: '133.0.3', state: 'pilot', at: '2026-12-01' }] }), knownGroups: G }; };
module.exports = { G, apps, ids, installOverview, updRows, homeLocal, homeIntune, groupsResp, groupGet, devices, devApps, devStates, installStatus, appGet };
