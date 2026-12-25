// Intune App Catalog - layout test harness (2.49.0): the web UI served from disk, every /api/ call answered from data.cjs
// (realistic: 25 apps, long group names, pilots, failures) - no server, no tenant.
const { chromium } = require('playwright');
const fs = require('fs'), path = require('path');
const D = require('./data.cjs');
const UI = path.resolve(__dirname, '..', '..', '..', 'Web', 'ui');
module.exports.D = D;
module.exports.open = async function (opts = {}) {
  const browser = opts.browser || await chromium.launch();
  const ctx = await browser.newContext({ viewport: opts.viewport || { width: 1440, height: 900 }, deviceScaleFactor: 1, colorScheme: opts.dark ? 'dark' : 'light' });
  const page = await ctx.newPage();
  const errors = [];
  page.on('pageerror', e => errors.push('page: ' + e.message));
  const answers = Object.assign({
    '/api/state': { ok: true, configured: true, testMode: false, version: '2.48.5', settings: {}, cert: {} },
    '/api/catalog': { ok: true, apps: D.apps, path: '/data' },
    '/api/jobs': { ok: true, jobs: [] }, '/api/log': { ok: true, lines: [] },
    '/api/connection-status': { ok: true, state: 'ok', text: 'Connected', detail: 'contoso.onmicrosoft.com' },
    '/api/intune-apps': { ok: true, ids: D.ids, at: '09:00', apps: D.ids.map(i => ({ id: i, name: 'x', type: 'win32LobApp' })) },
    '/api/install-overview': D.installOverview,
    '/api/attention': b => b.part === 'local' ? D.homeLocal : D.homeIntune,
    '/api/updates-overview': { ok: true, rows: D.updRows, rings: [{ name: 'Pilot', groups: ['intune-appgroup-win-device-pilot'] }, { name: 'Ring 1', groups: ['SG-R1'] }, { name: 'Ring 2', groups: ['SG-R2'] }], summary: { managed: 10, listed: D.updRows.length, inPilot: 2, ready: 1, held: 1, available: 3, onCurrentPercent: 87, devices: 312, olderDevices: 14 }, connected: true, at: '09:00', inventory: true },
    '/api/groups': D.groupsResp, '/api/groups-status': { ok: true, state: 'ok', found: D.groupsResp.groups.slice(0, 5).map(g => ({ name: g.name, id: 'x' })) },
    '/api/group-get': D.groupGet, '/api/device-find': { ok: true, devices: D.devices }, '/api/device-apps': D.devApps, '/api/device-app-states': D.devStates,
    '/api/install-status': D.installStatus, '/api/app-get': D.appGet, '/api/app-backups': { ok: true, backups: [{ at: '2026-12-01T10:00:00Z', changed: ['version'] }, { at: '2026-11-01T10:00:00Z', changed: [] }] },
    '/api/app-inventory': { ok: true, name: 'Firefox', nameIsOwn: true, devices: 120, reference: '133.0', referenceWhat: 'the catalog', kind: 'winget', rows: [{ version: '133.0', devices: 100, state: 'current', names: ['Mozilla Firefox'] }, { version: '131.0', devices: 20, state: 'older', names: ['Mozilla Firefox'] }], others: [] },
    '/api/app-history': { ok: true, entries: [{ at: '2026-12-08T09:12:00Z', source: 'admin@example.com', kind: 'intune', text: 'Sent to Intune: version 133.0, 2 assignments' },
      { at: '2026-12-07T15:40:00Z', source: 'admin@example.com', kind: 'catalog', changes: [{ field: 'version' }, { field: 'requiredFor' }] },
      { at: '2026-11-30T08:05:00Z', source: 'Automatic check', kind: 'catalog', changes: [{ field: 'availableFor' }] }] },
    '/api/standard-groups': b => ({ ok: true, apps: (b.apps || []).map(n => ({ name: n, testFor: 'intune-appgroup-win-device-test' })) }),
    '/api/prefs': { ok: true, checks: { checkDriftOnStartup: true }, folders: [{ key: 'packages', label: 'Packages folder', why: 'Where each app\'s installer files are kept', chosen: 'D:\\IntuneCatalog\\Packages', default: 'Packages' }, { key: 'output', label: 'Output folder', why: 'Where built .intunewin files go', chosen: '', default: 'Output' }],
      defaults: { architecture: ['x64'], installContext: 'System', defaultOwner: 'IT', wingetInstallMethod: 'Managed', minOSKey: 'W10_22H2', installTimeMinutes: 60, minDiskSpaceMB: 0, minMemoryMB: 0, minProcessors: 0, minCpuSpeedMHz: 0, deviceRestartBehavior: 'basedOnReturnCode', allowAvailableUninstall: true, returnCodes: [{ returnCode: 0, type: 'success' }, { returnCode: 3010, type: 'softReboot' }], defaultDependencyAppNames: [] },
      minOsChoices: [{ value: 'W10_22H2', label: 'Windows 10 22H2' }], favoriteGroups: ['intune-appgroup-win-device-standard'], profiles: [{ name: 'Standard device', required: ['intune-appgroup-win-device-standard'], available: ['All-Staff'], exclude: [] }], pilotGroups: ['intune-appgroup-win-device-pilot'],
      releasePolicy: {}, releaseRings: [{ name: 'Ring 1', groups: ['SG-R1'] }, { name: 'Ring 2', groups: ['SG-R2'] }], alerts: {} },
    '/api/updates-trend': { ok: true, points: Array.from({ length: 14 }, (_, i) => ({ day: '2026-11-' + (20 + i), percent: 70 + i, devices: 300 + i })) },
    '/api/script-templates': { ok: true, templates: [{ id: 'installer', label: 'Run an installer', install: 'Start-Process setup.exe', uninstall: '' }] },
    '/api/install-blocks': { ok: true, own: false, blocks: [
      { part: 'install', kind: 'lock', label: 'Runs', text: 'init.ps1 (the shared package)' },
      { part: 'install', kind: 'link', label: 'Winget ID', text: 'Mozilla.Firefox', link: 'aWinget' },
      { part: 'install', kind: 'link', label: 'Version', text: '133.0 (pinned)', link: 'mAppVersion' },
      { part: 'install', kind: 'edit', id: 'scope', label: 'Scope', value: 'machine', type: 'select', choices: [{ value: 'machine', label: 'Machine' }, { value: 'user', label: 'User' }] },
      { part: 'install', kind: 'edit', id: 'args', label: 'Extra arguments', value: '--override "/S /MaxPerformance"' },
      { part: 'uninstall', kind: 'lock', label: 'Runs', text: 'winget uninstall --id Mozilla.Firefox --silent' }] },
    '/api/detection-blocks': { ok: true, own: false, blocks: [{ part: 'detection', kind: 'lock', label: 'Rule', text: 'Script: winget list --id Mozilla.Firefox' }] },
    '/api/packaging': { ok: true, packagerInUse: 'builtin', sharedFound: true, sharedBuilt: '2026-12-01T10:00:00Z', orphans: [] },
    // 2.80.76: the server version (the only one) - its sign-out button, its words.
    '/api/hello': { ok: true, server: true, version: '2.80.76', signIn: { password: true, entra: false } },
  }, opts.answers || {});
  await page.route('http://ui.test/**', async route => {
    const u = new URL(route.request().url());
    if (u.pathname.startsWith('/api/')) {
      let a = answers[u.pathname];
      if (typeof a === 'function') a = await a(JSON.parse(route.request().postData() || '{}'));   // an answer can take its time (a promise)
      return route.fulfill({ contentType: 'application/json', body: JSON.stringify(a || { ok: true }) });
    }
    const f = path.join(UI, u.pathname === '/' ? 'index.html' : u.pathname);
    if (!fs.existsSync(f)) return route.fulfill({ status: 404, body: '' });
    const type = f.endsWith('.js') ? 'text/javascript' : f.endsWith('.css') ? 'text/css' : f.endsWith('.svg') ? 'image/svg+xml' : 'text/html';
    // The page as the server sends it (2.80.68): no style attribute is applied (style-src 'self') - a bar or width set
    // that way showed here and was dropped on the server.
    return route.fulfill({ contentType: type, body: fs.readFileSync(f), headers: type === 'text/html' ? { 'Content-Security-Policy': "style-src 'self'" } : {} });
  });
  await page.addInitScript(([v, dark]) => { try { localStorage.setItem('view', v); if (dark) localStorage.setItem('theme', 'dark'); } catch (e) { } }, [opts.view || 'apps', !!opts.dark]);
  await page.addInitScript(() => { try { sessionStorage.setItem('iacTok', '0'.repeat(64)); } catch (e) { } });
  await page.goto('http://ui.test/');
  await page.waitForTimeout(900);
  return { browser, page, errors, ctx };
};
