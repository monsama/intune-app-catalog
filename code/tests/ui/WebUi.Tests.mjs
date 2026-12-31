// Intune App Catalog & Deployment
// Copyright (C) 2026 Viktor Ljuca <https://monsama.ch>
// SPDX-License-Identifier: GPL-2.0-or-later
//
// The web interface in a real browser, against the real server: starts
// IntuneDeployment.ps1 -NoBrowser, opens every page in Chromium and checks
// what a person would notice first - errors in the page, requests that fail,
// buttons without a name, a page wider than the window, dialogs that open
// and close - and runs axe-core's accessibility rules (WCAG 2.1 A/AA and
// best practices) on every page and the main dialogs. No tenant: the app
// runs unconfigured, the way it starts the first time. One app is added
// through the editor, changed with Batch edit and Add groups, and removed
// again.
//
//   npm install --no-save playwright@1.48.2 axe-core@4.10.2 && npx playwright install chromium
//   node code/tests/ui/WebUi.Tests.mjs [--shots <folder>]
import { spawn } from 'node:child_process';
import { mkdirSync, existsSync, rmSync, writeFileSync, mkdtempSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { createServer } from 'node:net';
import { join, resolve, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { createRequire } from 'node:module';
import { chromium } from 'playwright';

const repo = resolve(dirname(fileURLToPath(import.meta.url)), '../../..');
const shotsArg = process.argv.indexOf('--shots');
const shots = shotsArg > 0 ? resolve(process.argv[shotsArg + 1]) : null;
// --theme light|dark (2.62.2): one theme only - CI runs the two in parallel jobs.
const themeArg = process.argv.indexOf('--theme');
const themes = themeArg > 0 ? [process.argv[themeArg + 1]].filter(t => t === 'light' || t === 'dark') : ['light', 'dark'];
if (shots) mkdirSync(shots, { recursive: true });
const pwsh = process.platform === 'win32' ? 'pwsh.exe' : 'pwsh';
let axePath = null;
try { axePath = createRequire(import.meta.url).resolve('axe-core/axe.min.js', { paths: [repo, process.cwd()] }); } catch (e) { }

let passed = 0;
const failures = [];
const check = (ok, name, detail = '') => { if (ok) passed++; else { failures.push(`${name}${detail ? ' - ' + detail : ''}`); console.log(`FAIL: ${name} ${detail}`); } };

// ---- the server
// What the run itself creates in the repo (the catalog and settings in data\, the shared package in init\) is removed
// again afterwards - so the next run starts clean. Folders that were there before the run are left alone.
const leftovers = ['data', 'init'].map(d => join(repo, d)).filter(d => !existsSync(d));
// 2.80.76: the server version (the only one) - a free port, a throw-away admin password, signed in; the page gets the
// session's token as the sign-in page leaves it (sessionStorage).
const port = await new Promise(res => { const srv = createServer(); srv.listen(0, '127.0.0.1', () => { const p = srv.address().port; srv.close(() => res(p)); }); });
const pwDir = mkdtempSync(join(tmpdir(), 'ica-ui-')), pwFile = join(pwDir, 'pw.txt'), password = 'ui-test-' + Math.random().toString(36).slice(2) + Date.now();
writeFileSync(pwFile, password);
const server = spawn(pwsh, ['-NoLogo', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', join(repo, 'IntuneDeployment.ps1')], { cwd: repo,
  env: { ...process.env, ICA_SERVER: '1', ICA_PORT: String(port), ICA_ADMIN_PASSWORD_FILE: pwFile, ICA_HOST: 'apps.test', ICA_ALLOW_HTTP: '1' } });
let out = '';
server.stdout.on('data', d => { out += d; });
server.stderr.on('data', d => { out += d; });
const url = `http://127.0.0.1:${port}/`;
// One sign-in at a time (a second one takes the session over).
let token = '';
for (const until = Date.now() + 90000; !token && Date.now() < until;) {
  await new Promise(r => setTimeout(r, 500));
  try { const r = await (await fetch(url + 'api/login', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ password }) })).json(); if (r && r.ok && r.token) token = r.token; } catch (e) { /* not listening yet */ }
}
if (!token) throw new Error('the server did not let the admin sign in within 90 s:\n' + out);
rmSync(pwDir, { recursive: true, force: true });
console.log('Server: ' + url);
check(!!axePath, 'axe-core is installed (npm install --no-save axe-core@4.10.2)');
const testApp = 'ZZ UI Test';

const browser = await chromium.launch();
try {
  for (const theme of themes) {
    for (const size of [{ width: 1440, height: 900 }, { width: 820, height: 900 }]) {
      const label = `${theme} ${size.width}px`;
      // 2.61.0: an action of the More menu - behind More actions when it is one of the less used.
      const menuPick = async act => { if (!(await page.isVisible(`#appMenu [data-act="${act}"]`)) && await page.isVisible('#appMenu [data-act="moreacts"]')) { await page.click('#appMenu [data-act="moreacts"]'); await page.waitForTimeout(200); } await page.click(`#appMenu [data-act="${act}"]`); };
      // bypassCSP: the page's own policy (script-src 'self') also forbids the
      // string evaluation Playwright's waitForFunction uses. The page is still
      // served with it - WebServer.Tests.ps1 checks the header and that there
      // is no inline script.
      const ctx = await browser.newContext({ viewport: size, colorScheme: theme, bypassCSP: true });
      await ctx.addInitScript(t => { try { sessionStorage.setItem('iacTok', t); } catch (e) { } }, token);
      const page = await ctx.newPage();
      const errors = [];
      page.on('pageerror', e => errors.push('page: ' + e.message));
      page.on('console', m => { if (m.type() === 'error') errors.push('console: ' + m.text()); });
      page.on('response', r => { if (r.status() >= 400) errors.push(`HTTP ${r.status()} ${r.url().replace(/#.*/, '')}`); });
      // The app asks in its own dialog (ask() in core.js), never with the browser's confirm()/prompt().
      page.on('dialog', d => { errors.push(`native ${d.type()} popup: ${d.message().slice(0, 60)}`); d.dismiss(); });
      await page.addInitScript(t => { try { localStorage.setItem('theme', t); localStorage.setItem('view', 'apps'); } catch (e) { } }, theme);
      await page.goto(url);
      await page.waitForFunction(() => document.getElementById('ver').textContent.startsWith('v'));
      // 2.60.0: the version at the bottom right, with where it runs - not in the top bar.
      const sb = await page.evaluate(() => { const r = document.getElementById('ver').getBoundingClientRect(); return { right: r.right, bottom: r.bottom, w: innerWidth, h: innerHeight, mode: document.getElementById('verMode').textContent, inTop: !!document.querySelector('.topbar #ver') }; });
      check(sb.right > sb.w * 0.7 && sb.bottom > sb.h - 30 && / · (This PC|Server)$/.test(sb.mode) && !sb.inTop, `${label}: the version is at the bottom right, with where it runs`, JSON.stringify(sb));

      const shot = async name => { if (shots) await page.screenshot({ path: join(shots, `${name}-${theme}-${size.width}.png`), fullPage: false }); };
      const noOverflow = async view => {
        const w = await page.evaluate(() => [document.documentElement.scrollWidth, window.innerWidth]);
        check(w[0] <= w[1] + 1, `${label}: ${view} fits the window (no sideways scrolling)`, `${w[0]} > ${w[1]}`);
      };
      // 2.38.3: nothing squeezed - a field a few pixels wide, a label wrapping letter by letter (the release rule's
      // fields sat beside a floated heading). In the open dialog, else the page; only what is shown.
      const squeezed = async view => {
        const bad = await page.evaluate(() => {
          const dlg = [...document.querySelectorAll('dialog[open]')].pop();
          const root = dlg || document.querySelector('.view:not([hidden])') || document.body;
          const shown = e => { const r = e.getBoundingClientRect(); if (!r.width && !r.height) return false; const cs = getComputedStyle(e); return cs.visibility !== 'hidden' && cs.display !== 'none' && cs.clip !== 'rect(0px, 0px, 0px, 0px)' && !e.closest('[hidden]'); };
          const name = e => e.tagName.toLowerCase() + (e.id ? '#' + e.id : '') + (e.className && typeof e.className === 'string' ? '.' + e.className.trim().split(/\s+/).slice(0, 2).join('.') : '');
          const out = [];
          for (const e of root.querySelectorAll('input, select, textarea')) {
            if (['checkbox', 'radio', 'hidden', 'file', 'color', 'range'].includes(e.type) || !shown(e)) continue;
            const w = e.getBoundingClientRect().width;
            if (w > 0 && w < 36) out.push(`${name(e)} is ${Math.round(w)}px wide`);
          }
          for (const e of root.querySelectorAll('label, legend, p, span, td, th, h2, h3, button, a, b, li')) {
            const own = [...e.childNodes].filter(n => n.nodeType === 3).map(n => n.textContent).join('').trim();
            if (own.length < 6 || !shown(e)) continue;
            // Squeezed: narrow and wrapping over several lines (a short ID that is simply narrow is fine).
            const r = e.getBoundingClientRect(), line = parseFloat(getComputedStyle(e).fontSize) * 1.25;
            if (r.width > 0 && r.width < 48 && r.height > 2.5 * line) out.push(`${name(e)} "${own.slice(0, 20)}" is ${Math.round(r.width)}px wide, ${Math.round(r.height)}px high`);
          }
          // 2.38.8: nothing cut off - a button, link or field reaching past a box that hides what sticks out (the
          // Getting started card hid its Open buttons behind a long permission name). Scrolling boxes are fine.
          for (const e of root.querySelectorAll('button, a.btn, select, input:not([type=checkbox]):not([type=radio]):not([type=hidden])')) {
            if (!shown(e)) continue;
            const r = e.getBoundingClientRect();
            if (r.width < 2) continue;
            for (let a = e.parentElement, fixedBelow = getComputedStyle(e).position === 'fixed'; a && a !== document.body; a = a.parentElement) {
              // 2.80.80: above a fixed box (a toast shown while a dialog is open) nothing clips it - its box is the window.
              if (fixedBelow) break;
              const ox = getComputedStyle(a).overflowX;
              if (getComputedStyle(a).position === 'fixed' && ox !== 'hidden' && ox !== 'clip') { fixedBelow = true; continue; }
              if (ox !== 'hidden' && ox !== 'clip') continue;
              const ar = a.getBoundingClientRect();
              if (r.right > ar.right + 1 || r.left < ar.left - 1) { out.push(`${name(e)} "${(e.textContent || e.value || '').trim().slice(0, 16)}" is cut off by ${name(a)} (${Math.round(r.right - ar.right)}px)`); break; }
            }
          }
          return out.slice(0, 5);
        });
        check(!bad.length, `${label}: ${view} - nothing squeezed or cut off (fields, labels and buttons have room)`, bad.join('; '));
      };
      // Every rule axe-core has for WCAG 2.1 A/AA and best practice - in the
      // open dialog when there is one (axe skips what's behind a modal).
      // 2.38.4: opening a list doesn't move things - lists that fill in when clicked (winget's versions, Link...,
      // profiles) keep their width, and so does everything beside them.
      const steady = async view => {
        const where = () => {
          const dlg = [...document.querySelectorAll('dialog[open]')].pop();
          const root = dlg || document.querySelector('.view:not([hidden])') || document.body;
          return [...root.querySelectorAll('select:not([multiple]):not([size])')].filter(e => e.offsetParent !== null && !e.disabled);
        };
        // Measured once the dialog's opening animation is over (it grows from 98%).
        await page.evaluate(() => Promise.all(document.getAnimations().filter(a => a.effect && a.effect.getComputedTiming().iterations !== Infinity).map(a => a.finished.catch(() => { }))));
        const before = await page.evaluate(`(${where})().map(e => [e.id || e.className, Math.round(e.getBoundingClientRect().width)])`);
        await page.evaluate(`(${where})().forEach(e => { e.dispatchEvent(new Event('focus')); e.dispatchEvent(new PointerEvent('pointerdown', { bubbles: true })); })`);
        await page.waitForTimeout(600);
        const after = await page.evaluate(`(${where})().map(e => [e.id || e.className, Math.round(e.getBoundingClientRect().width)])`);
        const moved = before.filter(([id, w]) => { const a = after.find(x => x[0] === id); return a && Math.abs(a[1] - w) > 1; })
          .map(([id, w]) => `${id} ${w}px -> ${after.find(x => x[0] === id)[1]}px`);
        check(!moved.length, `${label}: ${view} - lists keep their size when opened`, moved.join('; '));
      };
      const a11y = async view => {
        await squeezed(view);
        await steady(view);
        if (!axePath) return;
        if (!(await page.evaluate(() => typeof window.axe !== 'undefined'))) await page.addScriptTag({ path: axePath });
        const found = await page.evaluate(async () => {
          const r = await window.axe.run(document, { runOnly: ['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa', 'best-practice'] });
          return r.violations.map(v => `${v.id} (${v.impact}): ${v.nodes.slice(0, 3).map(n => n.target.join(' ')).join(', ')}`);
        });
        check(found.length === 0, `${label}: ${view} passes the accessibility rules`, found.join(' | '));
      };
      const unnamed = async view => {
        const bad = await page.evaluate(() => [...document.querySelectorAll('button, [role=menuitem]')]
          .filter(b => b.offsetParent !== null && !(b.textContent.trim() || b.getAttribute('aria-label') || b.title)).map(b => b.id || b.outerHTML.slice(0, 60)));
        check(bad.length === 0, `${label}: ${view} has no button without a name`, bad.join(', '));
        // A greyed-out button says why on hover.
        const mute = await page.evaluate(() => [...document.querySelectorAll('button:disabled')]
          .filter(b => b.offsetParent !== null && !b.title).map(b => b.id || b.textContent.trim()));
        check(mute.length === 0, `${label}: ${view} - every disabled button has a tooltip`, mute.join(', '));
      };

      // Apps: an unconfigured app opens on Settings; the Apps list is empty but explained.
      await page.click('#tabApps');
      await page.waitForSelector('#emptyState:not([hidden]), #gridBody tr');
      // 2.38.67: one banner on the pages that need the connection (and the sidebar badge) - not each page in its own words.
      check(await page.isVisible('#setupBanner') && /Not connected/.test(await page.textContent('#setupBanner')) && /Not connected - set up/.test(await page.textContent('#connBadge')) && !/Not connected/.test(await page.textContent('#viewApps')), `${label}: "not connected" is one banner (and the badge), not a line of the Apps page`, await page.textContent('#connBadge'));
      await noOverflow('Apps'); await unnamed('Apps'); await a11y('Apps'); await shot('apps');
      // 2.38.3: an app in a later release ring, before the settings are read: the list still shows (it stayed empty).
      const ringOk = await page.evaluate(() => { const keep = prefs; prefs = null; apps.push({ ...(apps[0] || {}), name: 'ZZ ring app', pilotVersion: '2.0', pilotRing: 1, groups: [] });
        let ok = true; try { renderApps(); } catch (e) { ok = false; } apps.pop(); prefs = keep; renderApps(); return ok; });
      check(ringOk, `${label}: the Apps list shows an app in a later release ring before the settings are read`);

      // Add apps: three ways in; the empty form is one click further.
      await page.click('#btnAddApp');
      await page.waitForSelector('#dlgAdd[open]');
      check(await page.isVisible('#awQuery') && await page.isDisabled('#btnAddGo'), `${label}: Add apps opens on the winget search, Add off until something is picked`);
      await unnamed('Add apps (winget)'); await a11y('Add apps (winget)'); await shot('add-winget');
      // 2.38.13: Microsoft Store - the same search, asking the Store (answered here by hand), no managed updates.
      await page.evaluate(`window.__apiS = api; api = (path, body) => path === '/api/store-search' ? Promise.resolve({ ok: true, source: 'store',
        rows: [{ name: 'Company Portal', id: '9WZDNCRFJ3PZ', publisher: 'Microsoft Corporation', version: '' }] }) : window.__apiS(path, body);`);
      await page.click('#atab-store');
      await page.fill('#awQuery', 'company');
      await page.waitForSelector('#awRows tr');
      const sto = await page.evaluate(() => ({ col: document.getElementById('awColLast').textContent, cell: document.querySelector('#awRows tr td:last-child').textContent,
        managed: !document.getElementById('awManagedRow').hidden, note: !document.getElementById('awStoreNote').hidden, ph: document.getElementById('awQuery').placeholder }));
      check(sto.col === 'Publisher' && sto.cell === 'Microsoft Corporation' && !sto.managed && sto.note && /Microsoft Store/.test(sto.ph), `${label}: Add apps > Microsoft Store searches the Store, shows the publisher, no managed updates`, JSON.stringify(sto));
      await page.click('#awRows tr');
      check(await page.textContent('#btnAddGo') === 'Add 1 Store app' && /apps\.microsoft\.com\/detail\/9WZDNCRFJ3PZ/.test(await page.getAttribute('#awDetail a', 'href')), `${label}: a picked Store app - its Store page, and Add names it`, await page.textContent('#btnAddGo'));
      await a11y('Add apps (Microsoft Store)');
      await page.click('#atab-winget');
      check(await page.evaluate(() => document.getElementById('awColLast').textContent === 'Version' && !document.getElementById('awManagedRow').hidden && !document.querySelector('#awRows tr')), `${label}: back on Winget - its own columns, managed updates, the Store picks gone`);
      await page.evaluate('api = window.__apiS;'); await page.fill('#awQuery', '');
      await page.click('#atab-installer');
      check(await page.isVisible('#aiDrop'), `${label}: Add apps has a drop zone for an installer`);
      await a11y('Add apps (installer)');
      // 2.38.18: Detected by chosen in the dialog - and several files at once go up together, as one folder.
      const det = await page.evaluate(() => {
        showUploadReview({ ok: true, fileName: 'ClientSetup.exe', size: 1000, kind: 'exe', exeKind: 'inno', name: 'apm system2', publisher: 'APM', version: '2.1', installCommand: '"ClientSetup.exe" /VERYSILENT', uninstallCommand: 'x', detection: 'Script', notes: [], managedOk: false });
        const out = { proposed: aiDetection(), proposedText: document.getElementById('aiDetType').selectedOptions[0].textContent };
        const t = document.getElementById('aiDetType'); t.value = 'registry'; t.dispatchEvent(new Event('change'));
        out.innoKey = document.getElementById('aiDetKey').value; out.blocked = document.getElementById('btnAddGo').disabled;
        document.getElementById('aiDetKey').value = 'HKEY_LOCAL_MACHINE\\SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\{A6917EBF-00FC-419B-A5D0-42F265CD9C85}_is1';
        document.getElementById('aiDet32').checked = true; document.getElementById('aiDetKey').dispatchEvent(new Event('input'));
        out.rule = aiDetection(); out.boxShown = !document.getElementById('aiDetBox').hidden; out.free = !document.getElementById('btnAddGo').disabled;
        const f = n => new File(['x'], n);
        out.many = pickFromFiles([f('login.xml'), f('ClientSetup.exe'), f('loneos.inf')]);
        out.many = { folderName: out.many.folderName, count: out.many.files.length };
        out.one = !!pickFromFiles([f('ClientSetup.exe')]).file;
        t.value = 'proposed'; t.dispatchEvent(new Event('change'));
        return out;
      });
      check(det.proposed === null && /Proposed: A script/.test(det.proposedText) && /\{AppId\}_is1$/.test(det.innoKey) && det.blocked && det.boxShown && det.free
        && det.rule.Type === 'Registry' && det.rule.Reg_ValueName === 'DisplayVersion' && det.rule.Reg_DetectionType === 'version' && det.rule.Reg_DetectionValue === '2.1' && det.rule.Reg_Check32Bit === true
        && det.many.folderName === 'ClientSetup' && det.many.count === 3 && det.one, `${label}: Detected by is chosen in the Add dialog (Inno: the _is1 key to fill in), and several files go up together`, JSON.stringify(det));
      await page.evaluate(() => resetInstaller());
      await page.click('#atab-script');
      await page.waitForFunction(() => document.getElementById('asTemplate').options.length > 0 && /IntuneAppCatalog/.test(document.getElementById('asInstall').value));
      await page.fill('#asName', 'ZZ UI script');
      check(!(await page.isDisabled('#btnAddGo')), `${label}: a script app can be added once it has a name - the template writes the version marker`);
      check(await page.textContent('#btnAddGo') === 'Add script app', `${label}: the Add button names what it adds`, await page.textContent('#btnAddGo'));
      await unnamed('Add apps (script)'); await a11y('Add apps (script)'); await shot('add-script');
      // 2.38.0: From a list > Recommended apps - the starter set by category, the recommended ones ticked.
      await page.click('#atab-list'); await page.click('#btnAlStarter');
      await page.waitForFunction(() => document.querySelectorAll('#alRows tr').length > 20, null, { timeout: 10000 }).catch(() => {});
      const rec = await page.evaluate(() => ({ pinned: [...document.querySelectorAll('#alRows tr.grouprow > *')].some(c => getComputedStyle(c).position === 'sticky'), heads: document.querySelectorAll('#alRows tr.grouprow').length, ticked: document.querySelectorAll('#alRows input:checked').length, common: [...document.querySelectorAll('#alRows .pill')].filter(p => p.textContent === 'common').length, tv: /TeamViewer Host[\s\S]*TeamViewer QuickSupport/.test(document.getElementById('alRows').textContent), firefox: /Mozilla Firefox/.test(document.getElementById('alRows').textContent), ms: /^Microsoft 365 Apps[\s\S]*Company Portal/.test(document.querySelector('#alRows tr:not(.grouprow) td:nth-child(2)')?.textContent + ' ' + document.querySelectorAll('#alRows tr:not(.grouprow) td:nth-child(2)')[1]?.textContent), cleanup: [...document.querySelectorAll('#alRows td .mono')].filter(m => m.textContent === 'script app').length, button: document.getElementById('btnAddGo').textContent }));
      // 2.80.82: Firefox's row has a language choice (English (US), Deutsch, Francais); choosing one ticks it; Chrome's has none.
      const pl = await page.evaluate(() => { const row = id => [...document.querySelectorAll('#alRows tr')].find(r => [...r.querySelectorAll('.mono')].some(m => m.textContent.trim() === id));
        const ff = row('Mozilla.Firefox'), ch = row('Google.Chrome'), sel = ff && ff.querySelector('select.alopt');
        const opts = sel ? [...sel.options].map(o => o.value).join(',') : '';
        if (sel) { sel.value = 'de'; sel.dispatchEvent(new Event('change')); }
        const ff2 = row('Mozilla.Firefox');
        const r = { opts, ticked: !!(ff2 && ff2.querySelector('input[type=checkbox]').checked), kept: !!(ff2 && ff2.querySelector('select.alopt') && ff2.querySelector('select.alopt').value === 'de'), chrome: !!(ch && ch.querySelector('select.alopt')) };
        const b = ff2 && ff2.querySelector('input[type=checkbox]'); if (b && b.checked) b.click();
        return r; });
      check(pl.opts === ',de,fr' && pl.ticked && pl.kept && !pl.chrome, `${label}: Recommended apps - Firefox has a language choice (English (US), Deutsch, Francais) that ticks it and stays chosen; Chrome has none`, JSON.stringify(pl));
      check(!rec.pinned && rec.heads >= 5 && rec.ticked === 0 && rec.common === 26 && rec.ms && rec.tv && rec.firefox && rec.cleanup === 13 && rec.button === 'Add from the list', `${label}: Recommended apps - by category, nothing ticked, the usual ones marked common (Microsoft 365 Apps, Company Portal and Quick Assist first, the clean-up apps (Remove Cortex XDR among them, not marked common), the desktop defaults and wallpaper, the language and two TeamViewer script apps), TeamViewer Host and QuickSupport there`, JSON.stringify(rec));
      await noOverflow('Add apps (recommended)'); await unnamed('Add apps (recommended)'); await a11y('Add apps (recommended)');
      await page.evaluate(() => { const w = document.getElementById('alGrid').closest('.tablewrap'); w.scrollTop = 400; }); await shot('add-recommended');
      // 2.38.33: the list has a search - every word must match name, ID, category or what it is for; Select all ticks only what shows.
      await page.fill('#alSearch', 'lenovo');
      const srch = await page.evaluate(() => ({ shown: document.getElementById('alSearchRow').hidden === false, rows: [...document.querySelectorAll('#alRows tr:not(.grouprow)')].map(r => r.textContent) }));
      check(srch.shown && srch.rows.length >= 2 && srch.rows.every(t => /lenovo/i.test(t)), `${label}: From a list - the search shows only matching apps`, JSON.stringify(srch));
      await page.evaluate(() => { const a = document.getElementById('alAll'); a.checked = true; a.dispatchEvent(new Event('change')); });
      await page.fill('#alSearch', '');
      const tickedAll = await page.evaluate(() => document.querySelectorAll('#alRows input:checked:not(#alAll)').length);
      check(tickedAll >= 2 && tickedAll <= 4, `${label}: From a list - Select all ticks only the apps the search showed`, String(tickedAll));
      await page.fill('#alSearch', 'zzznothingzzz');
      check(/Nothing in the list matches/.test(await page.textContent('#alRows')), `${label}: From a list - a search without matches says so`);
      await page.fill('#alSearch', '');
      await page.click('#atab-script');
      await page.click('#btnAddBlank');
      await page.waitForSelector('#dlgApp[open]');
      await unnamed('the app editor'); await a11y('the app editor'); await shot('editor');
      // 2.38.3: managed updates on, the release rule opened with Change - its fields have room (they were squeezed).
      await page.evaluate(() => { const m = document.getElementById('aManaged'); m.checked = true; m.dispatchEvent(new Event('change')); });
      await page.click('.edtab[data-i="0"]');   // 2.38.67: the release rule is under Updates (on App since 2.80.55)
      await page.click('#arSum button');
      check(await page.evaluate(() => { const r = document.getElementById('arDays').getBoundingClientRect(); return r.width > 60; }), `${label}: the release rule's fields have room once opened`, String(await page.evaluate(() => document.getElementById('arDays').getBoundingClientRect().width)));
      await squeezed('the app editor (release rule open)');
      // A fresh editor again (the toggle made this one changed - Escape would ask first).
      await page.evaluate(() => { document.getElementById('dlgApp').close(); openEditor(''); });
      await page.waitForSelector('#dlgApp[open]');
      // Each tab is a page of the editor: only its part shows.
      await page.click('.edtab[data-i="5"]');
      check(await page.isVisible('#xType') && !(await page.isVisible('#aName')), `${label}: the editor's Detection tab shows the detection rule, not the basics`);
      await unnamed('the app editor (detection)'); await a11y('the app editor (detection)');
      // 2.38.67: "Ready to send?" is a chip in the footer on every part; it opens the list, and a link in it goes to the field.
      check(await page.isVisible('#readyChip') && /of \d/.test(await page.textContent('#readyChip')), `${label}: the footer says how ready it is, on every part`, await page.textContent('#readyChip'));
      await page.click('#readyChip');
      check(await page.isVisible('#readyBox'), `${label}: the chip opens the list of what it still needs`);
      await page.click('#readyList .linkish');
      check(!(await page.isVisible('#readyBox')) && await page.isVisible('#aName'), `${label}: a link in the list goes to the field (the App part) and closes the list`);
      await page.click('.edtab[data-i="5"]');
      // The name is a required field: the browser itself says so, the save never leaves the page, and the editor shows the name's page.
      await page.click('#btnSaveApp');
      const blocked = await page.evaluate(() => document.getElementById('aName').validity.valueMissing && document.getElementById('dlgApp').open);
      check(blocked && await page.isVisible('#aName'), `${label}: saving an app without a name is stopped, the editor stays open on the name's page`);
      await page.keyboard.press('Escape');
      check(!(await page.isVisible('#dlgApp[open]')), `${label}: Escape closes the editor`);

      // Home: getting started (nothing set up here), what needs a look; Ctrl+K finds pages and actions.
      await page.click('#tabHome');
      await page.waitForFunction(() => !/Looking/.test(document.getElementById('homeNote').textContent));
      check(await page.isVisible('#homeSetup') && /Connect to Intune/.test(await page.textContent('#setupList li.now')), `${label}: Home's getting started points at the first step - connecting`, await page.textContent('#homeSetup'));
      // 2.31.0: said once - in Getting started, not again in Needs attention or the banner; no zero tiles.
      check(!/Not connected/.test(await page.textContent('#homeList')) && !(await page.isVisible('#setupBanner')) && !(await page.isVisible('#homeStats')), `${label}: Home says "not connected" once, in Getting started`, await page.textContent('#homeList'));
      await noOverflow('Home'); await unnamed('Home'); await a11y('Home'); await shot('home');
      // 2.80.28: the three that matter most first - the rest behind one line, which shows them all (and back).
      const top3 = await page.evaluate(() => {
        const keepL = homeLocal, keepI = homeIntune, keepAll = homeShowAll;
        try {
          homeShowAll = false; homeIntune = null;
          homeLocal = { ...(keepL || {}), connected: true, items: [1, 2, 3, 4, 5, 6].map(n => ({ level: n === 5 ? 'err' : 'info', title: `ZZ item ${n}`, text: 'a test item' })), setup: [], apps: 1, deployed: 0, managed: 0, health: null, refused: [] };
          renderHome();
          const titles = () => [...$('homeList').querySelectorAll('li.att:not(.aside) .body b')].map(b => b.textContent);
          const first = titles().join('|'), more = $('homeList').querySelector('.homemore button'), label = more ? more.textContent : '';
          if (more) more.click();
          const all = titles().length, back = ($('homeList').querySelector('.homemore button') || {}).textContent || '';
          homeLocal = { ...homeLocal, items: homeLocal.items.slice(0, 4) }; homeShowAll = false; renderHome();
          const four = titles().length, noMore = !$('homeList').querySelector('.homemore');
          // 2.80.29: every problem stays shown, however many.
          homeLocal = { ...homeLocal, items: [1, 2, 3, 4, 5, 6].map(n => ({ level: n > 2 ? 'err' : 'info', title: `ZZ item ${n}`, text: 'a test item' })) }; renderHome();
          const errs = titles().join('|'), errMore = ($('homeList').querySelector('.homemore button') || {}).textContent || '';
          return { first, label, all, back, four, noMore, errs, errMore };
        } finally { homeLocal = keepL; homeIntune = keepI; homeShowAll = keepAll; try { localStorage.removeItem('homeShowAll'); } catch (e) { } if (keepL) renderHome(); }
      });
      check(top3.first === 'ZZ item 5|ZZ item 1|ZZ item 2' && top3.label === '3 more - less urgent' && top3.all === 6 && top3.back === 'Show fewer' && top3.four === 4 && top3.noMore && top3.errs === 'ZZ item 3|ZZ item 4|ZZ item 5|ZZ item 6' && top3.errMore === '2 more - less urgent', `${label}: Home shows the three that matter most first (a problem before the rest), the others one click away; four are all shown (2.80.28); every problem stays shown (2.80.29)`, JSON.stringify(top3));
      // 2.38.6/2.38.8: connected but a permission missing - the step says which, with its long name, and every Open button
      // stays inside the card.
      await page.evaluate(`homeLocal = { ...homeLocal, setup: homeLocal.setup.map((x, i) => i === 0 ? { ...x, done: true } : x) };
        homeIntune = { ok: true, items: [], summary: null, permMissing: ['DeviceManagementManagedDevices.Read.All'] }; renderHome();`);
      check(/Grant the missing permissions/.test(await page.textContent('#setupList li.now')) && /1 permission is missing/.test(await page.textContent('#setupList li.now'))
        && /DeviceManagementManagedDevices\.Read\.All/.test(await page.getAttribute('#setupList li.now .body', 'title')) && (await page.textContent('#setupList li.now button')) === 'Check permissions',
        `${label}: Getting started keeps Connect open while a permission is missing, and names it`, await page.textContent('#setupList'));
      await squeezed('Home (a permission missing)');
      await page.evaluate('homeIntune = null; loadHome(true);');
      // 2.38.8: Read from Intune - each differing field is a choice between its two values (Intune's picked), the
      // log folded away. Fed a result by hand (no tenant here).
      await page.evaluate(`window.__runJob = runJob; runJob = (body, done) => { done(true, null, { applied: [], failed: [], pending: 'zz',
        review: [{ app: 'ZZ Pull', diffs: [{ field: 'Required for', local: '', intune: '[All devices]' }, { field: 'Publisher', local: 'Old Name Ltd', intune: 'New Name Ltd' }] }] }); return Promise.resolve(true); };
        openPull(['ZZ Pull']);`);
      await page.waitForSelector('#dlgPull[open] #pullReview tr[data-field]');
      const pull0 = await page.evaluate(() => ({ picks: [...document.querySelectorAll('#pullReview tr[data-field]')].map(t => t.dataset.pick).join(','), btn: document.getElementById('btnPullApply').textContent, blank: /\(empty\)/.test(document.getElementById('pullReview').textContent) }));
      check(pull0.picks === 'intune,intune' && /2 from Intune, 0 kept/.test(pull0.btn) && pull0.blank, `${label}: Read from Intune - Intune's value is picked for each field`, JSON.stringify(pull0));
      await page.click('#pullReview tr[data-field="Publisher"] td.pick[data-side="catalog"]');
      const pull1 = await page.evaluate(() => ({ picks: [...document.querySelectorAll('#pullReview tr[data-field]')].map(t => t.dataset.pick).join(','), btn: document.getElementById('btnPullApply').textContent }));
      check(pull1.picks === 'intune,catalog' && /1 from Intune, 1 kept/.test(pull1.btn), `${label}: Read from Intune - clicking the catalog's value keeps it`, JSON.stringify(pull1));
      await page.click('#pullReview .pullall button:first-child');
      check(await page.evaluate(() => [...document.querySelectorAll('#pullReview tr[data-field]')].every(t => t.dataset.pick === 'catalog')), `${label}: Read from Intune - Keep all picks the catalog's values`);
      await a11y('Read from Intune');
      await page.evaluate(`document.getElementById('dlgPull').close(); runJob = window.__runJob;`);
      // 2.38.8: every log colours its lines; a failure opens a folded log.
      await page.evaluate(() => { const l = document.getElementById('pullLog'); l.textContent = '== Step ==\n  [OK] Connected.\n  [WARN] Slow.\n[FAILED] Graph said no.\n[GRAPH] GET /x -> FAILED (9 ms): nope\n'; });
      await page.waitForFunction(() => document.querySelectorAll('#pullLog .lerr').length === 2);
      const logc = await page.evaluate(() => ({ err: document.querySelectorAll('#pullLog .lerr').length, warn: document.querySelectorAll('#pullLog .lwarn').length, ok: document.querySelectorAll('#pullLog .lok').length, text: document.getElementById('pullLog').textContent.split('\n').length }));
      check(logc.err === 2 && logc.warn === 1 && logc.ok === 1 && logc.text === 6, `${label}: logs colour failures, warnings and OK lines`, JSON.stringify(logc));
      await page.evaluate(() => { document.getElementById('pullLog').textContent = ''; });
      await page.keyboard.press('Control+k');
      await page.waitForSelector('#dlgPalette[open]');
      await page.keyboard.type('updates');
      check(/Releases/.test(await page.textContent('#palList li:first-child')), `${label}: Ctrl+K finds the Releases page by "updates"`, await page.textContent('#palList'));
      await a11y('the Ctrl+K palette');
      await page.keyboard.press('Escape');
      check(!(await page.isVisible('#dlgPalette[open]')), `${label}: Escape closes the Ctrl+K palette`);

      // Updates: no app has managed updates yet - the page says how to start.
      // 2.42.0: Updates is a view of Apps - the Apps tab, then All apps | Updates.
      check(!(await page.isVisible('#tabUpdates')), `${label}: Updates has no tab of its own - it is a view of Apps`);
      await page.click('#tabApps');
      check(await page.isVisible('#appSeg') && await page.getAttribute('#segApps', 'aria-selected') === 'true', `${label}: Apps shows All apps | Updates, All apps chosen`);
      await page.click('#segUpdates');
      check(await page.getAttribute('#tabApps', 'aria-selected') === 'true' && await page.getAttribute('#segUpdates', 'aria-selected') === 'true', `${label}: Updates keeps the Apps tab selected`);
      check(await page.isHidden('#btnUpdReleaseAll') && await page.isHidden('#btnAddApp') && await page.isVisible('#btnUpdMore'), `${label}: Releases offers Release all only when there is something to release; its tools are in the Apps toolbar, Add apps gives way`);
      await page.waitForFunction(() => !/Reading/.test(document.getElementById('updNote').textContent));
      // 2.80.44: Releases is the Apps list in its Releases mode - its empty text in the list.
      check(/No app is in Intune yet/.test(await page.textContent('#gridBody')) && await page.isVisible('#relSteps') && await page.isVisible('#setupBanner') && !/Not connected/i.test(await page.textContent('#updNote')), `${label}: Releases explains the empty page; the banner says it isn't connected`, await page.textContent('#updNote'));
      await noOverflow('Updates'); await unnamed('Updates'); await a11y('Updates'); await shot('updates');
      // 2.80.44: the Rollout column - a version in release with its ring and verdict; everyone once it is out (2.80.56: quiet words); Releases' tiles
      // narrow the list (the old Releases table and its row icons are gone - its steps are the list's next step and the panel's Rollout).
      const roll = await page.evaluate(() => {
        const keepApps = apps, keepRows = updRows;
        apps = [...apps, { name: 'ZZ Menu', hasAppId: true, managed: true, version: '1.0', groups: [] }, { name: 'ZZ Out', hasAppId: true, managed: true, version: '3.0', groups: [] }];
        updRows = [{ name: 'ZZ Menu', current: '1.0', deployed: true, managed: true, pilot: { version: '2.0', ring: 0, ringCount: 1, fastTrack: false, action: 'promote', reason: 'x' }, previous: [], available: '', older: null },
          { name: 'ZZ Out', current: '3.0', deployed: true, managed: true, pilot: null, previous: [], available: '', older: { devices: 4, versions: [] } }];
        renderApps();
        const cell = n => { const tr = document.querySelector(`#gridBody tr[data-name="${n}"]`); return tr ? [...tr.querySelectorAll('td.relcol, td.instcol')].map(td => td.textContent.trim()).join(' / ') : ''; };
        const r = { menu: cell('ZZ Menu'), out: cell('ZZ Out') };
        updFilter = 'pilot'; renderApps(); r.filtered = [...document.querySelectorAll('#gridBody tr[data-name]')].map(t => t.dataset.name).join('|');
        updFilter = ''; apps = keepApps; updRows = keepRows; renderApps(); return r;
      });
      check(/2\.0/.test(roll.menu) && /ready/.test(roll.menu) && /everyone/.test(roll.out) && /4 older/.test(roll.out) && roll.filtered.split('|').includes('ZZ Menu') && !roll.filtered.includes('ZZ Out'), `${label}: Releases in the Apps list - the Rollout and older-versions columns, a tile narrows the list`, JSON.stringify(roll));
      // Review of 2.80.44: Releases' head and trend sit outside the list-and-panel grid (open panel: they took its column);
      // the Rollout cell keeps what the old table showed (failed with Why, the test tenant's gate, superseded, notes, the
      // reason on hold); an empty list always has a way back (search too); "Only in Intune" doesn't empty it.
      const rv = await page.evaluate(async () => {
        const keepApps = apps, keepRows = updRows, keepOnly = showIntuneOnly;
        apps = [...apps, { name: 'ZZ Hold', hasAppId: true, managed: true, version: '1.0', groups: [] }, { name: 'ZZ Gate', hasAppId: true, managed: true, version: '3.0', groups: [] }];
        updRows = [{ name: 'ZZ Hold', current: '1.0', deployed: true, managed: true, failed: 3, pilot: { version: '2.0', ring: 0, ringCount: 1, fastTrack: false, action: 'hold', reason: 'Too many failed installs in the pilot' }, previous: [], available: '', older: null },
          { name: 'ZZ Gate', current: '3.0', deployed: true, managed: true, pilot: null, previous: ['2.0', '2.5'], available: '3.1', gate: 'not installed in the test tenant yet', ownRule: true, older: null }];
        const r = {};
        r.headOut = !!$('relHead') && !$('relHead').closest('.appsplit') && !$('updTrend').closest('.appsplit') && !!document.querySelector('#viewApps .appsplit');
        renderApps();
        const tr = n => document.querySelector(`#gridBody tr[data-name="${n}"]`);
        r.hold = tr('ZZ Hold').querySelector('td.relcol').textContent;
        // Failed devices are the Installed column's - not said again in Rollout.
        r.noFailNote = !/failed\b/.test(tr('ZZ Hold').querySelector('td.relcol').textContent.replace('Too many failed installs', ''));
        r.gate = [...tr('ZZ Gate').querySelectorAll('td.relcol, td.relcol [title]')].map(x => x.matches('td') ? x.textContent : x.title).join(' | ');
        $('search').value = 'zz-nothing-matches'; renderApps();
        const reset = [...document.querySelectorAll('#gridBody tr.nomatch button')].find(b => /Show all/.test(b.textContent));
        r.resetShown = !!reset; if (reset) reset.click(); await new Promise(res => setTimeout(res, 100));
        r.searchCleared = $('search').value === '' && !!tr('ZZ Hold');
        showIntuneOnly = true; renderApps(); r.onlyIgnored = !!tr('ZZ Hold') && !document.querySelector('#gridBody tr.ghost');
        showIntuneOnly = keepOnly; apps = keepApps; updRows = keepRows; renderApps(); return r;
      });
      check(rv.headOut && /on hold/.test(rv.hold) && /Too many failed installs/.test(rv.hold) && rv.noFailNote && /test tenant: not installed/.test(rv.gate) && /replaces 2\.5 \+1/.test(rv.gate) && /own release rule/.test(rv.gate)
        && rv.resetShown && rv.searchCleared && rv.onlyIgnored, `${label}: Releases mode - head outside the panel grid, Rollout keeps gate/superseded/notes/hold reason (+N more), an empty list resets the search, Only in Intune ignored`, JSON.stringify(rv));
      // 2.80.45: one toolbar (Releases' steps and its status line in the Apps toolbar, one Reload), Releases' tiles are the
      // list's filter (a tile pressed = its filter chosen, and back), the old table gone, Checks a filter with the way to its
      // page, the trend on Home.
      const cons = await page.evaluate(async () => {
        const sleep = ms => new Promise(res => setTimeout(res, ms));
        const keepApps = apps, keepRows = updRows, keepFind = findings;
        apps = [...apps, { name: 'ZZ H2', hasAppId: true, managed: true, version: '1.0', groups: [] }, { name: 'ZZ E2', hasAppId: true, managed: true, version: '2.0', groups: [] }];
        updRows = [{ name: 'ZZ H2', current: '1.0', deployed: true, managed: true, pilot: { version: '2.0', ring: 0, ringCount: 1, fastTrack: false, action: 'hold', reason: 'x' }, previous: [], available: '', older: null },
          { name: 'ZZ E2', current: '2.0', deployed: true, managed: true, pilot: null, previous: [], available: '', older: null }];
        renderApps(); renderUpdates();
        const r = {}, names = () => [...document.querySelectorAll('#gridBody tr[data-name]')].map(t => t.dataset.name);
        const holdChip = () => [...$('updChips').querySelectorAll('button')].find(b => /on hold/.test(b.textContent));
        holdChip().click(); await sleep(100);
        r.filterHold = $('filter').value === 'rel:hold'; r.rows = names().join('|'); r.pressed = holdChip().getAttribute('aria-pressed') === 'true';
        $('filter').value = 'all'; $('filter').dispatchEvent(new Event('change')); await sleep(100);
        r.unpressed = !$('updChips').querySelector('[aria-pressed="true"]');
        $('filter').value = 'rel:hold'; $('filter').dispatchEvent(new Event('change')); await sleep(100);
        r.selectPresses = holdChip().getAttribute('aria-pressed') === 'true';
        $('filter').value = 'all'; $('filter').dispatchEvent(new Event('change'));
        const bar = document.querySelector('#viewApps > .toolbar');
        r.oneBar = bar.contains($('relSteps')) && bar.contains($('updNote')) && !document.querySelector('#viewUpdates .toolbar') && !$('updGrid') && !$('updFilterBar') && $('btnUpdReload').hidden;
        r.oneNote = getComputedStyle($('whereNote')).display === 'none';
        showView('apps'); findings = [{ app: 'ZZ H2', area: 'Assignments', problem: 'Required for - catalog: A | Intune: B' }];
        $('filter').value = 'findings'; $('filter').dispatchEvent(new Event('change')); await sleep(100);
        r.findRows = names().join('|'); r.hint = !$('findHint').hidden && /Checks found 1 thing/.test($('findHintText').textContent);
        r.noSeg = !$('segChecks');
        $('btnFindOpen').click(); await sleep(100); r.opens = !$('viewChecks').hidden;
        findings = keepFind; showView('apps'); $('filter').value = 'all'; $('filter').dispatchEvent(new Event('change'));
        r.findHidden = $('findHint').hidden;
        r.trendHome = !!$('updTrend').closest('#viewHome');
        // Review of 2.80.45: a Releases tile's filter stays in Releases; Checks keeps a segment reachable by Tab; the hint
        // follows the filter however it is set; the app page has no dead Rollout jump; the trend's points read once a while.
        showView('updates'); updFilter = 'hold'; showView('apps'); r.relReset = $('filter').value === 'all';
        showView('checks'); r.segTab = [...document.querySelectorAll('#appSeg .segbtn')].some(b => b.tabIndex === 0); showView('apps');
        $('filter').value = 'findings'; renderApps(); const hintOn = !$('findHint').hidden; $('filter').value = 'all'; renderApps(); r.hintFollows = hintOn && $('findHint').hidden;
        r.noRolloutJump = !$('aptab-rollout') && !document.querySelector('.aptab[data-tab="rollout"]');
        let calls = 0; const realApi = api; api = async (u, b) => { if (u === '/api/updates-trend') calls++; return realApi(u, b); };
        trendRaw = null; await loadTrend(null, 300000); await loadTrend(null, 300000); api = realApi; r.trendCached = calls === 1;
        // Last: Reload reads the catalog again (the test's apps go).
        showView('updates'); let n = 0; const realLoad = loadUpdates; loadUpdates = async () => { n++; };
        $('btnAppsReload').click(); await sleep(400); loadUpdates = realLoad; r.reload = n >= 1;
        apps = keepApps; updRows = keepRows; showView('updates'); renderApps(); renderUpdates(); return r;
      });
      check(cons.relReset && cons.segTab && cons.hintFollows && cons.noRolloutJump && cons.trendCached && cons.filterHold && cons.rows === 'ZZ H2' && cons.pressed && cons.unpressed && cons.selectPresses && cons.oneBar && cons.oneNote && cons.reload && cons.findRows === 'ZZ H2' && cons.hint && cons.noSeg && cons.opens && cons.findHidden && cons.trendHome,
        `${label}: one toolbar and status line, one Reload, Releases' tiles are the list's filter, Checks a filter with the way to its page, the trend on Home`, JSON.stringify(cons));
      // 2.38.118: the trend is drawn at the plot's own width, never stretched up (text and height grew with it).
      // Drawn while the page is hidden, it waits and draws once the plot has a width.
      await page.evaluate(() => { $('updTrend').hidden = false; $('updTrendPlot').replaceChildren(); $('viewHome').hidden = true;
        trendPoints = [{ day: '2026-11-30', percent: 90, devices: 10 }, { day: '2026-12-01', percent: 100, devices: 12 }]; drawTrend(); $('viewHome').hidden = false; });
      await page.waitForFunction(() => !!document.querySelector('#updTrendPlot svg'), null, { timeout: 5000 }).catch(() => {});
      const tr = await page.evaluate(() => { const s = document.querySelector('#updTrendPlot svg'), p = $('updTrendPlot'); return s ? { w: +s.getAttribute('width'), pw: p.clientWidth, h: s.getBoundingClientRect().height } : null; });
      await page.evaluate(() => showView('updates'));
      check(tr && Math.abs(tr.w - tr.pw) <= 1 && tr.h <= 161, `${label}: the trend is drawn at the plot's width, not stretched (2.38.118) - on Home since 2.80.45`, JSON.stringify(tr));
      await page.evaluate(() => { $('updTrend').hidden = true; trendPoints = []; });
      // 2.39.0: the Devices page, the bell, Installed in the list, an empty search's way back.
      const v39 = await page.evaluate(() => {
        showView('devices'); const devOk = !$('viewDevices').hidden && !!$('devFind') && $('tabDevices').getAttribute('aria-selected') === 'true';
        bellItems = []; bellSeen = new Set();
        bellTake({ Time: '10:00:00', Level: 'error', Text: '[FAILED] Something broke' }); bellTake({ Time: '10:01:00', Level: 'info', Text: 'nothing to say' }); bellTake({ Time: '10:02:00', Level: 'ok', Text: '[OK] 7-Zip 25.01 released to the pilot groups.' });
        bellTake({ Time: '10:03:00', Level: 'info', Text: '[INFO] Managed updates: 7-Zip - winget offers 25.02 (now 25.01) - not released: it was withdrawn or rolled back before.' });
        const bell = { n: bellItems.length, badge: $('bellCount').textContent, shown: !$('bellCount').hidden };
        bellMarkRead(); const after = $('bellCount').hidden;
        showView('apps');
        const was = apps, wasCounts = instCounts;
        apps = [{ name: 'ZZ Inst', hasAppId: true, appId: 'x', groups: [], requiredFor: [], availableFor: [], uninstallFor: [], excludeFor: [] }];
        instCounts = { 'ZZ Inst': { installed: 12, failed: 2, pending: 1, notInstalled: 0, notApplicable: 0 } };
        renderApps(); const cell = (document.querySelector('#gridBody tr[data-name="ZZ Inst"] .insttext') || {}).textContent || '';
        $('search').value = 'zzz-nothing'; renderApps(); const none = !!document.querySelector('#gridBody tr.nomatch button');
        $('search').value = ''; apps = was; instCounts = wasCounts; renderApps();
        return { devOk, bell, after, cell, none };
      });
      check(v39.devOk, `${label}: the Devices page opens from its tab (2.39.0)`);
      // 2.40.0: an app's page - its head, tabs, back to the list.
      const v40 = await page.evaluate(async () => {
        const was = apps;
        apps = [{ name: 'ZZ Page', hasAppId: false, groups: [], requiredFor: [], availableFor: [], uninstallFor: [], excludeFor: [] }];
        showView('apps'); openAppPage('ZZ Page', 'devices');
        const shown = !$('viewApp').hidden && $('viewApps').hidden && $('apTitle').textContent === 'ZZ Page';
        await new Promise(r => setTimeout(r, 100));
        const notSent = /Not in Intune yet/.test($('apBody').textContent);
        const tabSel = document.querySelector('.aptab[data-tab="devices"]').getAttribute('aria-current') === 'location' ? 'true' : 'false';
        // 2.48.2: back where it was opened from - the browser's own step back, which comes a moment later.
        const label = $('btnApBack').textContent; $('btnApBack').click(); await new Promise(r => setTimeout(r, 300)); const back = $('viewApp').hidden && !$('viewApps').hidden && label === '← Apps';
        apps = was; renderApps();
        return { shown, notSent, tabSel, back };
      });
      // 2.80.7: an app's Devices - Refresh reads Intune's install status again, fresh.
      const apref = await page.evaluate(async () => {
        const was = apps, keep = api, asked = [];
        apps = [{ name: 'ZZ Ref', hasAppId: true, appId: 'x', groups: [], requiredFor: [], availableFor: [], uninstallFor: [], excludeFor: [] }];
        api = (path, body) => { if (path === '/api/install-status') { asked.push(String(!!(body && body.fresh))); return Promise.resolve({ ok: true, rows: [], counts: {}, topErrors: [] }); } return keep(path, body); };
        try {
          showView('apps'); openAppPage('ZZ Ref', 'devices'); await new Promise(r => setTimeout(r, 300));
          const b = [...document.querySelectorAll('#apsec-devices button')].find(x => x.textContent === 'Refresh');
          if (b) { b.click(); await new Promise(r => setTimeout(r, 300)); }
          return { button: !!b, asked: asked.join(','), freshAfter: apFresh };
        } finally { api = keep; apps = was; showView('apps'); renderApps(); }
      }).catch(e => ({ error: String(e) }));
      check(apref.button && /^false(,false)*,true/.test(apref.asked) && apref.freshAfter === false, `${label}: an app's Devices - Refresh reads the install status again, fresh, once`, JSON.stringify(apref));
      // 2.80.8: a question with a box to tick - shown with its label, its state given back; without one, hidden.
      const askChk = await page.evaluate(async () => {
        const c = { checked: false, label: 'Also delete the 2 standard groups from Entra ID: a, b' };
        const p = ask('Delete "ZZ"?\n\nIt goes.', { check: c }); await new Promise(r => setTimeout(r, 30));
        const shown = !$('askCheckRow').hidden && $('askCheckText').textContent === c.label && !$('askCheck').checked;
        $('askCheck').click(); $('askOk').click(); const ok = await p;
        const p2 = ask('Delete "ZZ2"?'); await new Promise(r => setTimeout(r, 30)); const hidden = $('askCheckRow').hidden; $('askCancel').click(); await p2;
        return { shown, ok, checked: c.checked, hidden };
      }).catch(e => ({ error: String(e) }));
      check(askChk.shown && askChk.ok === true && askChk.checked === true && askChk.hidden, `${label}: a question with a box to tick - its label shown, its state given back; hidden without one`, JSON.stringify(askChk));
      // 2.40.2: a list to pick one from - filtered as typed, Enter picks the first.
      const pk = await page.evaluate(async () => {
        const p = pickOne({ title: 'Pick a fruit', source: q => ['Apple', 'Banana', 'Cherry'].filter(x => x.toLowerCase().includes(q.toLowerCase())).map(x => ({ value: x, label: x })) });
        await new Promise(r => setTimeout(r, 50));
        const all = $('pickList').children.length;
        $('pickQuery').value = 'an'; $('pickQuery').dispatchEvent(new Event('input')); await new Promise(r => setTimeout(r, 50));
        const one = [...$('pickList').children].map(li => li.textContent).join(',');
        $('pickQuery').dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', bubbles: true }));
        const got = await p; return { all, one, got: got && got.value, closed: !$('dlgPick').open };
      });
      check(pk.all === 3 && pk.one === 'Banana' && pk.got === 'Banana' && pk.closed, `${label}: pick one from a list - filtered as typed, Enter picks (2.40.2)`, JSON.stringify(pk));
      check(v40.shown && v40.notSent && v40.tabSel === 'true' && v40.back, `${label}: an app's page opens on a tab, says what isn't there yet, and goes back to the list (2.40.0)`, JSON.stringify(v40));
      check(v39.bell.n === 2 && v39.bell.badge === '2' && v39.bell.shown && v39.after, `${label}: the bell counts what failed and releases - not the rest - and clears when read (2.39.0)`, JSON.stringify(v39.bell));
      check(v39.cell === '12 of 15 · 2 failed', `${label}: Installed in the list shows the count of all and the failed (2.39.0, "of" since 2.53.0)`, v39.cell);
      check(v39.none, `${label}: a search that matches nothing offers Show all apps (2.39.0)`);
      // 2.45.0: the Devices page and an app's page in the screenshots and the layout checks, like every other page.
      await page.evaluate(() => showView('devices'));
      await noOverflow('Devices'); await unnamed('Devices'); await a11y('Devices'); await shot('devices');
      await page.evaluate(() => { window.__apWas = apps; apps = [{ name: 'ZZ Page', version: '1.2.3', hasAppId: false, groups: [], requiredFor: ['SG-ZZ-Install'], availableFor: [], uninstallFor: [], excludeFor: [] }]; openAppPage('ZZ Page', 'overview'); });
      await page.waitForTimeout(150);
      await noOverflow('an app\'s page'); await unnamed('an app\'s page'); await a11y('an app\'s page'); await shot('apppage');
      await page.evaluate(() => { $('btnApBack').click(); apps = window.__apWas; renderApps(); });
      // 2.80.28: Before sending on an app's page - its findings (a vulnerability not listed twice), its version's known
      // vulnerabilities linked to the NVD, the product it is looked up by.
      const ckUi = await page.evaluate(async () => {
        const wasApi = api;
        api = (path, body) => path === '/api/app-check' ? Promise.resolve({ ok: true, level: 'err', checked: ['detection', 'restart', 'vulnerabilities'], cveOn: true,
          items: [{ level: 'warn', text: 'Before here: held in pilot 1x (2.1).', fix: '' }, { level: 'err', text: '1 known vulnerability in this version', fix: 'cve' }, { level: 'warn', text: 'Restarts devices', fix: 'edit' }],
          cves: { product: 'vendor:tool', version: '2.0', checked: true, at: new Date().toISOString(), count: 1, max: 9.8, ids: ['CVE-2026-1'], items: [{ id: 'CVE-2026-1', score: 9.8, severity: 'CRITICAL', text: 'Bad.' }] } }) : wasApi(path, body);
        try {
          const box = el('section', { class: 'psec pcheck' }); $('viewApps').append(box);
          await fillAppCheck({ name: 'ZZ Check' }, box);
          // 2.80.83: the card's rows - Check, then Vulnerabilities with its list folded under it.
          const rowOf = k => [...box.querySelectorAll('.ckrow')].find(r => r.querySelector(':scope > .k').textContent === k);
          const vr = rowOf('Vulnerabilities');
          const out = { head: rowOf('Check').querySelector('.v .pill').textContent, items: box.querySelectorAll('.cklist li').length, edit: [...box.querySelectorAll('.cklist button')].map(b => b.textContent).join('|'),
            cve: vr.querySelector('.cvelist a').getAttribute('href'), state: vr.querySelector('.v .pill').textContent, product: vr.querySelector('.ckprod code').textContent, folded: vr.querySelector('.ckmore').hidden };
          box.remove(); return out;
        } finally { api = wasApi; }
      });
      check(ckUi.head === 'Problem' && ckUi.items === 2 && ckUi.edit === 'Edit...' && ckUi.cve === 'https://nvd.nist.gov/vuln/detail/CVE-2026-1' && /^1 known in 2\.0 - highest CVSS 9\.8$/.test(ckUi.state) && ckUi.product === 'vendor:tool' && ckUi.folded, `${label}: an app's page - Before sending lists its findings and its version's known vulnerabilities, linked to the NVD (2.80.28), folded under their row (2.80.83)`, JSON.stringify(ckUi));
      // 2.47.0: back and forward move between the pages; with a dialog open, back closes it and the page stays.
      await page.evaluate(() => { showView('groups'); showView('checks'); });
      await page.goBack({ waitUntil: 'commit' }).catch(() => {}); await page.waitForTimeout(150);
      const navBack = await page.evaluate(() => !$('viewGroups').hidden);
      await page.goForward({ waitUntil: 'commit' }).catch(() => {}); await page.waitForTimeout(150);
      const navFwd = await page.evaluate(() => !$('viewChecks').hidden);
      await page.evaluate(() => { showView('groups'); $('dlgAsk').showModal(); });
      await page.goBack({ waitUntil: 'commit' }).catch(() => {}); await page.waitForTimeout(150);
      const navDlg = await page.evaluate(() => ({ closed: !$('dlgAsk').open, stayed: !$('viewGroups').hidden }));
      check(navBack && navFwd && navDlg.closed && navDlg.stayed, `${label}: back and forward move between pages; back with a dialog open closes the dialog (2.47.0)`, JSON.stringify({ navBack, navFwd, navDlg }));
      await page.evaluate(() => showView('apps'));
      // 2.46.0: Versions shows what Intune's inventory has on devices, compared with the version they should have.
      const invUi = await page.evaluate(async () => {
        const was = apps, wasApi = api;
        apps = [{ name: 'ZZ Inv', version: '2.0', hasAppId: true, groups: [], requiredFor: [], availableFor: [], uninstallFor: [], excludeFor: [] }];
        api = (path, body) => path === '/api/app-inventory' ? Promise.resolve({ ok: true, app: 'ZZ Inv', name: 'ZZ Inv', nameIsOwn: false, reference: '2.0', referenceWhat: "the catalog's version", installerWaiting: '',
          rows: [{ version: '2.0', devices: 40, state: 'current', names: ['ZZ Inv'] }, { version: '1.5', devices: 3, state: 'older', names: ['ZZ Inv'] }], devices: 43, others: [{ name: 'ZZ Inv Helper', devices: 2 }], truncated: false })
          : path === '/api/app-get' ? Promise.resolve({ ok: true, app: { releases: [] } }) : path === '/api/app-backups' ? Promise.resolve({ ok: true, backups: [] }) : wasApi(path, body);
        openAppPage('ZZ Inv', 'versions');
        for (let i = 0; i < 40 && !document.querySelector('.apinvtable'); i++) await new Promise(r => setTimeout(r, 50));
        const t = document.querySelector('.apinv') ? document.querySelector('.apinv').textContent : '';
        const pills = [...document.querySelectorAll('.apinvtable .pill')].map(p => p.textContent).join(',');
        // 2.80.45: where its release stands is the top of Versions, and is read again after a change (it was the Rollout part).
        const top = !!document.querySelector('#apsec-versions .apsecbody > .vrollout + .vlist');
        let ro = 0; const realRo = panelRollout; panelRollout = async () => { ro++; }; appPageRefresh(); panelRollout = realRo;
        $('btnApBack').click(); apps = was; api = wasApi; renderApps();
        return { t, pills, top, refreshed: ro >= 1 };
      });
      check(invUi.top && invUi.refreshed, `${label}: the app page's Versions starts with where its release stands, read again after a change (2.80.45)`, JSON.stringify(invUi));
      check(/3 on an older version than 2\.0/.test(invUi.t) && invUi.pills === 'current,older' && /ZZ Inv Helper \(2\)/.test(invUi.t), `${label}: an app's Versions shows the versions on devices, compared - another product apart (2.46.0)`, JSON.stringify(invUi));
      // 2.38.132: a dependency not in Intune yet is said where it is ticked.
      const depNote = await page.evaluate(() => {
        const was = apps; apps = [{ name: 'ZZ Dep', hasAppId: false }, { name: 'ZZ Dep2', hasAppId: true }];
        $('xDeps').replaceChildren(); appPicker($('xDeps'), ['ZZ Dep', 'ZZ Dep2'], new Set(['ZZ Dep', 'ZZ Dep2']), 'data-dep', 'None');
        $('aAppId').value = ''; depsNote(); const a = $('xDepsNote').hidden ? '' : $('xDepsNote').textContent;
        // 2.79.4: the app in Intune already - a button saves it and sends the dependency first.
        $('aAppId').value = '11111111-2222-3333-4444-555555555555'; depsNote(); const btn = $('xDepsNote').querySelector('button'); const c = btn ? btn.textContent : '';
        $('aAppId').value = '';
        document.querySelector('#xDeps [data-dep="ZZ Dep"]').click(); const b = $('xDepsNote').hidden;
        apps = was; return { a, b, c };
      });
      check(/^ZZ Dep isn't in Intune yet - Send to Intune sends it first/.test(depNote.a) && depNote.b, `${label}: a dependency not in Intune is said under Dependencies, and gone when unticked (2.38.132)`, JSON.stringify(depNote));
      check(depNote.c === 'Save and send it first...', `${label}: for an app in Intune, a button saves it and sends the dependency first (2.79.4)`, JSON.stringify(depNote));
      // 2.38.132: the bar between the group list and the group widens the list (arrow keys here), double-click resets it.
      // Not connected here, so the page hides the list (noconn) - shown for this check.
      await page.evaluate(() => showView('groups')); await page.waitForTimeout(300);
      const hadNoconn = await page.evaluate(() => { const had = $('viewGroups').classList.contains('noconn'); $('viewGroups').classList.remove('noconn'); return had; });
      const gw = async () => page.evaluate(() => Math.round(document.querySelector('#viewGroups .panel.side').getBoundingClientRect().width));
      if (await page.evaluate(() => getComputedStyle($('groupSplitter')).display !== 'none')) {
        const w0 = await gw();
        await page.focus('#groupSplitter'); await page.keyboard.press('ArrowRight'); await page.keyboard.press('ArrowRight');
        const w1 = await gw();
        const box = await page.evaluate(() => { const r = $('groupSplitter').getBoundingClientRect(); return `${Math.round(r.width)}x${Math.round(r.height)}`; });
        await page.evaluate(() => $('groupSplitter').dispatchEvent(new MouseEvent('dblclick', { bubbles: true })));
        const w2 = await gw();
        check(w1 - w0 >= 30 && w1 - w0 <= 34 && w2 === w0, `${label}: the bar beside the group list widens it, double-click resets it (2.38.132)`, `${w0} ${w1} ${w2} bar ${box}`);
      }
      await page.evaluate(had => { if (had) $('viewGroups').classList.add('noconn'); showView('updates'); }, hadNoconn);

      // Checks: runs, and says Intune wasn't checked.
      await page.click('#tabApps'); await page.evaluate(() => showView('checks'));   // 2.80.45: no segment - the filter, Home and Run checks lead there
      await page.click('#btnRunChecks');
      await page.waitForFunction(() => document.getElementById('btnRunChecks').textContent === 'Run checks');
      // 2.32.0: said once - in the empty state, not again in the note above it.
      check(/not checked/i.test(await page.textContent('#checkEmptyText')) && !/not checked/i.test(await page.textContent('#checkNotes')), `${label}: Checks says once that Intune wasn't checked`, await page.textContent('#checkNotes'));
      await noOverflow('Checks'); await unnamed('Checks'); await a11y('Checks'); await shot('checks');
      // 2.38.4: "Differs" - a chip per field; pointing at them shows the values side by side, Esc closes, and from the
      // keyboard the focus goes into the card and back. Findings put in by hand (there is no tenant here).
      await page.evaluate(`findings = [
        { area: 'Metadata', app: 'ZZ Card', catalogName: 'ZZ Card', problem: '3 field(s) differ', actions: ['Pull', 'PushMetadata'],
          data: { Diffs: [{ Field: 'Description', Local: 'A file archiver', Remote: 'A file manager' }, { Field: 'Publisher', Local: 'Igor Pavlov', Remote: '' },
            { Field: 'Return codes', Local: '[{"returnCode":0,"type":"success"},{"returnCode":3010,"type":"softReboot"}]', Remote: '[{"returnCode":0,"type":"success"}]' }] } },
        { area: 'Unknown assignments', app: 'ZZ Portal', catalogName: 'ZZ Portal', problem: '1 unknown', catalog: '(not in the catalog)', intune: '[required] All devices', actions: ['PushGroups', 'Pull'] }];
        renderChecks();`);
      const chips = await page.$$eval('#checkBody .difs .dchip', a => a.map(x => x.textContent));
      check(chips.join('|') === 'Description|Publisher|Return codes', `${label}: Checks lists the differing fields as chips`, chips.join('|'));
      check(/Intune.*All devices/.test(await page.textContent('#checkBody tr:nth-child(2) td.dif')), `${label}: a finding without fields shows its catalog and Intune lines`);
      await page.hover('#checkBody .difs');
      await page.waitForSelector('#cmpCard:not([hidden])', { timeout: 3000 }).catch(() => { });
      const card = await page.evaluate(() => { const c = document.getElementById('cmpCard'); if (!c || c.hidden) return null; const r = c.getBoundingClientRect();
        return { rows: c.querySelectorAll('tbody tr').length, marks: c.querySelectorAll('mark.del, mark.add').length, blank: /\(empty\)/.test(c.textContent),
          inside: r.left >= 0 && r.right <= innerWidth && r.top >= 0 && r.bottom <= innerHeight, take: [...c.querySelectorAll('button')].map(b => b.textContent).join('|') }; });
      check(card && card.rows === 3 && card.marks >= 2 && card.blank, `${label}: hovering the chips shows the fields side by side, the changes marked`, JSON.stringify(card));
      check(card && card.inside, `${label}: the hover card fits the window`, JSON.stringify(card));
      check(card && card.take === 'Open full compare|Take from Intune|Send settings', `${label}: the hover card offers the fixes`, card && card.take);
      await a11y('Checks hover card');
      await page.mouse.move(2, 2); await page.waitForTimeout(400);
      check(await page.evaluate(() => document.getElementById('cmpCard').hidden), `${label}: the hover card closes when the pointer leaves`);
      // 2.38.35: clicked into, it stays - scrolling inside it and moving the pointer away don't close it; Esc does.
      await page.hover('#checkBody .difs');
      await page.waitForSelector('#cmpCard:not([hidden])', { timeout: 3000 }).catch(() => { });
      await page.click('#cmpCard header');
      await page.evaluate(() => { const b = document.querySelector('#cmpCard .hcbody'); b.dispatchEvent(new Event('scroll')); });
      await page.mouse.move(2, 2); await page.waitForTimeout(400);
      check(await page.evaluate(() => !document.getElementById('cmpCard').hidden), `${label}: the hover card, clicked into, stays while it is scrolled and the pointer leaves`);
      await page.keyboard.press('Escape');
      check(await page.evaluate(() => document.getElementById('cmpCard').hidden), `${label}: ...and Esc closes it`);
      await page.focus('#checkBody .difs'); await page.keyboard.press('Enter');
      check(await page.evaluate(() => { const c = document.getElementById('cmpCard'); return !c.hidden && c.contains(document.activeElement); }), `${label}: Enter on the chips opens the card and moves into it`);
      await page.keyboard.press('Escape');
      check(await page.evaluate(() => document.getElementById('cmpCard').hidden && document.activeElement.classList.contains('difs') && !document.querySelector('dialog[open]')), `${label}: Esc closes the card and goes back to the chips`);
      // 2.38.113: Who gets it - the count opens the same card with the groups by role, the filter and the notifications.
      const who = await page.evaluate(() => { const td = whoCell({ name: 'ZZ Who', groups: ['SG-A', 'zz-who-update', '[All users]', 'SG-No'], required: 2, available: 1, uninstall: 0,
        requiredFor: ['SG-A', 'zz-who-update'], availableFor: ['[All users]'], uninstallFor: [], excludeFor: ['SG-No'], updGroup: 'zz-who-update', assignmentFilter: 'Corp laptops', assignmentFilterMode: 'include', notif: 'hideAll', notifOwn: true });
        document.body.append(td); const b = td.querySelector('.whocell'); whoCard(b, { name: 'ZZ Who', requiredFor: ['SG-A', 'zz-who-update'], availableFor: ['[All users]'], uninstallFor: [], excludeFor: ['SG-No'], updGroup: 'zz-who-update', assignmentFilter: 'Corp laptops', assignmentFilterMode: 'include', notif: 'hideAll', notifOwn: true });
        const c = document.getElementById('cmpCard'); const r = { text: b.textContent, open: !c.hidden, gcard: c.classList.contains('gcard'), roles: [...c.querySelectorAll('.grole')].map(x => x.textContent).join('|'),
          chips: [...c.querySelectorAll('.gchip')].map(x => x.textContent + (x.classList.contains('upd') ? '*' : '') + (x.classList.contains('all') ? '~' : '')).join('|'), sub: c.querySelector('header span').textContent, btn: c.querySelector('footer button').textContent };
        hcClose(); td.remove(); return r; });
      check(who.text === '3 groups' && who.open && who.gcard && who.roles === 'Required|Available|Uninstall|Excluded|Filter|Notifications' && who.chips === 'SG-A|zz-who-update*|[All users]~|SG-No' && /3 groups · 1 excluded · filter: Corp laptops/.test(who.sub) && who.btn === 'Edit groups',
        `${label}: Who gets it - a card with the groups by role (its update group marked), the filter and the notifications`, JSON.stringify(who));
      // 2.66.0: a group in the card shows its members (read once, kept); [All users] isn't a button; a second click folds it.
      const mem = await page.evaluate(async () => {
        const was = api; let calls = 0;
        api = (path, body) => { if (path !== '/api/group-get') return was(path, body); calls++;
          return Promise.resolve(body.name === 'SG-A' ? { ok: true, found: true, members: [{ id: '1', name: 'PC-1', type: 'Device' }, { id: '2', name: 'Ann', upn: 'ann@x.test', type: 'User' }] } : { ok: true, found: false }); };
        try {
          const td = whoCell({ name: 'ZZ Mem', groups: ['SG-A', 'SG-Gone', '[All users]'], required: 2, available: 1, uninstall: 0, requiredFor: ['SG-A', 'SG-Gone'], availableFor: ['[All users]'], uninstallFor: [], excludeFor: [] });
          document.body.append(td); const b = td.querySelector('.whocell');
          whoCard(b, { name: 'ZZ Mem', requiredFor: ['SG-A', 'SG-Gone'], availableFor: ['[All users]'], uninstallFor: [], excludeFor: [] });
          const c = document.getElementById('cmpCard'), chip = t => [...c.querySelectorAll('.gchip')].find(x => x.textContent === t);
          const r = { allBtn: chip('[All users]').tagName, note: c.querySelector('footer .note').textContent };
          chip('SG-A').click(); await new Promise(res => setTimeout(res, 30));
          r.head = c.querySelector('.gmhead span').textContent; r.rows = [...c.querySelectorAll('.gmlist li')].map(li => li.textContent).join('|'); r.dev = !!c.querySelector('.gmlist li button.linkbtn'); r.open = [...c.querySelectorAll('.gmhead .linkbtn')].map(x => x.textContent).join('|');
          chip('SG-Gone').click(); await new Promise(res => setTimeout(res, 30));
          r.gone = c.querySelector('.gmhead span').textContent; r.oneOpen = [...c.querySelectorAll('.gchip[aria-expanded="true"]')].map(x => x.textContent).join('|');
          chip('SG-Gone').click(); r.folded = c.querySelector('.gmembers').hidden;
          chip('SG-A').click(); await new Promise(res => setTimeout(res, 30)); r.calls = calls; r.stillOpen = !c.hidden;
          hcClose(); td.remove(); return r;
        } finally { api = was; groupMembersCache.clear(); }
      });
      check(mem.allBtn === 'SPAN' && /Click a group for its members/.test(mem.note) && mem.head === '2 members (1 device, 1 user)' && mem.rows === 'PC-1Device×|AnnUser · ann@x.test×' && mem.dev && mem.open === 'Add members...|Open in Groups...'
        && /no group with this name/.test(mem.gone) && mem.oneOpen === 'SG-Gone' && mem.folded && mem.calls === 2 && mem.stillOpen,
        `${label}: a group in the assignments card shows its members (devices linked, read once and kept), a missing one says so, Open in Groups...`, JSON.stringify(mem));
      // 2.80.50: Add members... from the card - the Groups page's search, what else the group delivers said first, a word
      // where the member's kind and the app's install don't match; × takes one out (asked); none of it for a dynamic group.
      const am = await page.evaluate(async () => {
        const was = api, wasJob = runJob, wasRun = runDialog, wasAsk = ask; let job = null, dyn = false;
        api = (path, body) => {
          if (path === '/api/group-get') return Promise.resolve({ ok: true, found: true, id: 'g1', dynamic: dyn, members: [{ id: '1', name: 'PC-1', type: 'Device' }],
            uses: [{ app: 'ZZ Mem', role: 'Required' }, { app: 'ZZ Other', role: 'Available' }, { app: 'ZZ Third', role: 'Excluded' }] });
          if (path === '/api/directory-search') return Promise.resolve({ ok: true, hits: [{ id: '1', name: 'PC-1', type: 'Device' }, { id: 'u9', name: 'Bob', upn: 'bob@x.test', type: 'User' }] });
          return was(path, body); };
        runJob = (body, cb) => { job = body; cb(true); return Promise.resolve(true); }; runDialog = () => {}; ask = () => Promise.resolve(true);
        const r = {};
        try {
          const open = async () => { const td = whoCell({ name: 'ZZ Mem', groups: ['SG-A'], required: 1, available: 0, uninstall: 0, requiredFor: ['SG-A'], availableFor: [], uninstallFor: [], excludeFor: [] });
            document.body.append(td); whoCard(td.querySelector('.whocell'), { name: 'ZZ Mem', requiredFor: ['SG-A'], availableFor: [], uninstallFor: [], excludeFor: [] });
            const c = document.getElementById('cmpCard'); c.querySelector('.gchip').click(); await new Promise(res => setTimeout(res, 30)); return [c, td]; };
          let [c, td] = await open();
          const add = c.querySelector('[data-addmembers]'); r.addOn = !!add && !add.disabled; r.x = c.querySelectorAll('.gmlist .gmx').length;
          add.click(); r.dlg = $('dlgAddMembers').open; r.title = $('amTitle').textContent; r.also = $('amAlso').textContent; r.cardGone = c.hidden || !document.body.contains(add);
          $('amFind').value = 'Bo'; await amFindNow();
          const hits = [...document.querySelectorAll('#amHits li')]; r.pcState = hits[0].getAttribute('aria-disabled'); hits[1].click();
          r.list = $('amAdd').textContent; r.btn = $('btnAmGo').textContent; r.btnOn = !$('btnAmGo').disabled;
          $('btnAmGo').click(); r.job = job; r.closed = !$('dlgAddMembers').open;
          td.remove();
          // The × on a member: asked, then RemoveMember for that member of that group.
          [c, td] = await open(); job = null; c.querySelector('.gmlist .gmx').click(); await new Promise(res => setTimeout(res, 30)); r.rm = job; hcClose(); td.remove();
          // A dynamic group: no Add members (greyed, saying why), no ×.
          groupMembersCache.clear(); dyn = true; [c, td] = await open();
          const add2 = c.querySelector('[data-addmembers]'); r.dynOff = !!add2 && add2.disabled && /rule/.test(add2.title); r.dynX = c.querySelectorAll('.gmlist .gmx').length; hcClose(); td.remove();
        } finally { api = was; runJob = wasJob; runDialog = wasRun; ask = wasAsk; groupMembersCache.clear(); }
        return r; });
      check(am.addOn && am.x === 1 && am.dlg && am.title === 'Add to SG-A' && /They also get: ZZ Other \(Available\)/.test(am.also) && /Kept from them \(excluded\): ZZ Third/.test(am.also) && !/ZZ Mem/.test(am.also)
        && am.pcState === 'true' && /Bob/.test(am.list) && /installs for the device - for a user/.test(am.list) && am.btn === 'Add 1 user' && am.btnOn
        && am.job && am.job.mode === 'Save' && am.job.name === 'SG-A' && am.job.keepDescription && am.job.memberIds.join() === 'u9' && am.closed
        && am.rm && am.rm.mode === 'RemoveMember' && am.rm.groupId === 'g1' && am.rm.memberId === '1' && am.dynOff && am.dynX === 0,
        `${label}: Add members... in the assignments card - one search, the group's other apps said first, a hint for a user on a device install; × removes one; neither for a dynamic group`, JSON.stringify(am));
      // 2.67.0: groups that reach nobody - the row's count marked when all of them are; the card marks each; Home's health line.
      const reach = await page.evaluate(() => {
        const was = groupReach;
        groupReach = { missing: new Set(['sg-gone']), empty: new Set(['sg-empty']) };
        try {
          const all = whoCell({ name: 'ZZ R1', requiredFor: ['SG-Gone'], availableFor: ['SG-Empty'], uninstallFor: [], excludeFor: [] }).querySelector('.whocell');
          const some = whoCell({ name: 'ZZ R2', requiredFor: ['SG-Gone', 'SG-Fine'], availableFor: [], uninstallFor: [], excludeFor: [] }).querySelector('.whocell');
          const everyone = whoCell({ name: 'ZZ R3', requiredFor: ['SG-Gone'], availableFor: ['[All users]'], uninstallFor: [], excludeFor: [] }).querySelector('.whocell');
          document.body.append(some.closest('td'));
          whoCard(some, { name: 'ZZ R2', requiredFor: ['SG-Gone', 'SG-Fine'], availableFor: [], uninstallFor: [], excludeFor: [] });
          const marks = [...document.querySelectorAll('#cmpCard .gchip')].map(x => x.textContent + ':' + (x.classList.contains('gmissing') ? 'missing' : x.classList.contains('gempty') ? 'empty' : '')).join('|');
          hcClose(); some.closest('td').remove();
          renderHomeHealth({ connected: true, scheduled: true, nightlyAt: new Date().toISOString(), nightlyFailed: 0, certNotAfter: '', certLevel: '', throttled: 3, groupsMissing: -1, groupsEmpty: -1 });
          const hl = [...document.querySelectorAll('#homeHealth .hl')].map(x => x.className.replace('hl ', '') + '=' + x.textContent).join('|');
          return { all: all.classList.contains('nobody') && /reach nobody/.test(all.getAttribute('aria-label')), some: some.classList.contains('nobody'), everyone: everyone.classList.contains('nobody'), marks, hl };
        } finally { groupReach = was; }
      });
      check(reach.all && !reach.some && !reach.everyone && reach.marks === 'SG-Gone:missing|SG-Fine:' && /ok=Nightly run: .* - fine/.test(reach.hl) && /warn=Intune throttling: 3× in 24 hours/.test(reach.hl) && /warn=Groups: 1 not in Entra ID, 1 empty/.test(reach.hl),
        `${label}: an app whose groups are all missing or empty is marked as reaching nobody (not with one fine group or [All users]); the card marks the groups; Home's health line`, JSON.stringify(reach));
      // The compare card after it is the compare card again (one card, two kinds).
      await page.click('#checkBody .difs'); await page.click('#cmpCard button');
      check(await page.evaluate(() => document.getElementById('dlgCompare').open && document.getElementById('cmpCard').hidden), `${label}: Open full compare opens Compare`);
      await page.keyboard.press('Escape');
      // 2.38.6: one problem, one row - an Unknown assignments finding that the app's Groups finding already shows is
      // folded into it; one with something the Groups row can't show (a filter) stays.
      await page.evaluate(`findings = [
        { area: 'Groups', app: 'ZZ Portal', catalogName: 'ZZ Portal', problem: '1 assignment list(s) differ: Required for', actions: ['Pull', 'PushGroups'],
          data: { Diffs: [{ Field: 'Required for', Local: '', Remote: '[All devices]' }] } },
        { area: 'Unknown assignments', app: 'ZZ Portal', catalogName: 'ZZ Portal', problem: '1 unknown', catalog: '(not in the catalog)', intune: '[required] [All devices]', actions: ['PushGroups', 'Pull'] },
        { area: 'Groups', app: 'ZZ Filtered', catalogName: 'ZZ Filtered', problem: '1 differ', actions: ['Pull'], data: { Diffs: [{ Field: 'Required for', Local: '', Remote: 'SG-A' }] } },
        { area: 'Unknown assignments', app: 'ZZ Filtered', catalogName: 'ZZ Filtered', problem: '1 unknown', catalog: '(not in the catalog)', intune: '[required] SG-A (filter: Laptops)', actions: ['Pull'] }];
        renderChecks();`);
      const rows = await page.$$eval('#checkBody tr', r => r.map(x => x.children[1].textContent + ':' + x.children[2].textContent));
      check(rows.join('|') === 'Groups:ZZ Portal|Groups:ZZ Filtered|Unknown assignments:ZZ Filtered', `${label}: an Unknown assignments finding the Groups row already shows is one row`, rows.join('|'));
      check(/^3 /.test(await page.textContent('#checkCount')), `${label}: the count leaves the folded finding out`, await page.textContent('#checkCount'));
      // 2.38.8: the last audit's saved rows (shown while checks run) carry only their text - they fold too.
      await page.evaluate(`findings = [
        { area: 'Groups', app: 'ZZ Saved', catalogName: 'ZZ Saved', cached: true, problem: '2 differ: Required for - catalog: (none) | Intune: [All devices]; Available for - catalog: SG-A | Intune: SG-A, SG-B', actions: ['Pull'] },
        { area: 'Unknown assignments', app: 'ZZ Saved', catalogName: 'ZZ Saved', cached: true, problem: '2 unknown: [required] [All devices], [available] SG-B', actions: ['Pull'] },
        { area: 'Groups', app: 'ZZ Saved2', catalogName: 'ZZ Saved2', cached: true, problem: '1 differ: Required for - catalog: (none) | Intune: SG-C', actions: ['Pull'] },
        { area: 'Unknown assignments', app: 'ZZ Saved2', catalogName: 'ZZ Saved2', cached: true, problem: '1 unknown: [required] SG-D', actions: ['Pull'] }];
        renderChecks();`);
      const savedRows = await page.$$eval('#checkBody tr', r => r.map(x => x.children[1].textContent + ':' + x.children[2].textContent));
      check(savedRows.join('|') === 'Groups:ZZ Saved|Groups:ZZ Saved2|Unknown assignments:ZZ Saved2', `${label}: the last audit's saved rows fold the same way`, savedRows.join('|'));
      await page.evaluate('findings = []; renderChecks();');
      // 2.38.8: Changes to send - pointing at the stage shows what changed since the last send (answered here by hand).
      await page.click('#tabApps');
      await page.evaluate(`window.__api = api; api = (path, body) => path === '/api/unsent-diff' ? Promise.resolve({ ok: true, name: 'ZZ Unsent', fromHistory: false,
        rows: [{ part: 'settings', field: 'Description', sent: 'A file archiver', now: 'A file archiver with a high compression ratio' }] }) : window.__api(path, body);
        apps.push({ name: 'ZZ Unsent', hasAppId: true, unsent: 'settings', groups: ['SG-A'], version: '1.0' }); renderApps();`);
      // 2.38.37: Send settings while another is being sent lines it up instead of refusing it.
      const queued = await page.evaluate(async () => { const was = jobRunning, la = loadApps; loadApps = () => {}; jobRunning = true; sendSettingsNow(['ZZ Q1']); sendSettingsNow(['ZZ Q2']); sendSettingsNow(['ZZ Q2']);
        const q = sendQueue.map(x => x.name).join(',');
        // 2.38.39: each send its own window, side by side - the newest on the left (the stack runs right to left).
        const cards = [...document.querySelectorAll('#sendStack .sendcard')].map(c => c.querySelector('.sapp').textContent + ':' + c.querySelector('.sstate').textContent);
        const r = [...document.querySelectorAll('#sendStack .sendcard')].map(c => c.getBoundingClientRect().left);
        sendQueue.length = 0; jobRunning = was; await new Promise(r => setTimeout(r, 1200)); loadApps = la; document.getElementById('sendStack').remove();
        return { q, cards: cards.join('|'), newestLeft: r.length === 2 && r[1] < r[0] }; });
      check(queued.q === 'ZZ Q1,ZZ Q2', `${label}: Send settings clicked again while one runs is queued (once per app), not refused`, JSON.stringify(queued));
      check(queued.cards === 'ZZ Q1:Waiting|ZZ Q2:Waiting' && (size.width < 1001 || queued.newestLeft), `${label}: each queued send has its own window, the newest left of the others (one column below 1000 px)`, JSON.stringify(queued));
      // 2.38.94: Build clicked while another build runs is queued - each built once, in order, the list reloaded once at
      // the end; the running build's window keeps its log (a second action used to empty it and put its own title over it).
      const builds = await page.evaluate(async () => {
        const rj = runJob, la = loadApps, calls = [];
        let loads = 0;
        loadApps = async () => { loads++; };
        runJob = async (body, done) => { calls.push(body.names.join('+')); jobRunning = true; await new Promise(r => setTimeout(r, 150)); jobRunning = false; done(true, null, { failed: 0 }); return true; };
        queueBuild(['ZZ B1']);
        await new Promise(r => setTimeout(r, 20));
        logAppend(document.getElementById('runLog'), 'first build log\n');
        queueBuild(['ZZ B2']); queueBuild(['ZZ B2']);
        runDialog('Other', 'something else');
        const keptLog = document.getElementById('runLog').textContent.includes('first build log') && document.getElementById('runTitle').textContent === 'Package';
        const followUps = [];
        queueBuild(['ZZ B3'], ok => followUps.push(`B3:${ok}:${loads}`));
        for (let i = 0; i < 40 && (buildLoopRunning || calls.length < 3); i++) await new Promise(r => setTimeout(r, 100));
        runJob = rj; loadApps = la; document.getElementById('dlgRun').close();
        return { calls: calls.join(','), loads, keptLog, followUps: followUps.join(',') };
      });
      check(builds.calls === 'ZZ B1,ZZ B2,ZZ B3' && builds.loads === 1 && builds.keptLog && builds.followUps === 'B3:true:1', `${label}: Build clicked while one runs is queued (once per app), built in order, the list reloaded once - the running build's window kept`, JSON.stringify(builds));
      // 2.38.96: two Builds clicked while another action runs make one loop, not two - the second woke to an empty queue,
      // emptied the log and said "Packaged: ." for nothing.
      const waited = await page.evaluate(async () => {
        const rj = runJob, la = loadApps, tst = toast, calls = [], toasts = [];
        let loads = 0;
        loadApps = async () => { loads++; };
        toast = (m) => toasts.push(m);
        runJob = async (body, done) => { calls.push(body.names.join('+')); jobRunning = true; await new Promise(r => setTimeout(r, 100)); jobRunning = false; done(true, null, { failed: 0 }); return true; };
        jobRunning = true;
        queueBuild(['ZZ W1']); queueBuild(['ZZ W2']);
        await new Promise(r => setTimeout(r, 300));
        jobRunning = false;
        for (let i = 0; i < 40 && (buildLoopRunning || calls.length < 2); i++) await new Promise(r => setTimeout(r, 100));
        await new Promise(r => setTimeout(r, 1500));
        runJob = rj; loadApps = la; toast = tst; document.getElementById('dlgRun').close();
        return { calls: calls.join(','), loads, empty: toasts.some(m => /Packaged: \.$|Built: \.$/.test(m)) };
      });
      check(waited.calls === 'ZZ W1,ZZ W2' && waited.loads === 1 && !waited.empty, `${label}: Builds clicked while another action runs wait in one queue - built once each, the list reloaded once`, JSON.stringify(waited));
      // 2.38.98: Update scripts shows what changes first - removed red, added green, unchanged runs said - and Cancel
      // changes nothing.
      await page.evaluate(() => { window.__sdCalls = []; window.__apiSd = api; api = (path, body) => { if (path === '/api/starter-diff') return Promise.resolve({ ok: true, name: body.name, files: [
        { file: 'Install.ps1', added: 1, removed: 1, same: false, missing: false, rows: [{ op: '~', text: '6 unchanged lines' }, { op: ' ', text: 'keep', old: 7, new: 7 }, { op: '-', text: "Remove-Item 'old'", old: 8 }, { op: '+', text: "Remove-Item 'new'", new: 8 }] },
        { file: 'Uninstall.ps1', added: 0, removed: 0, same: true, missing: false, rows: [] }, { file: 'Detection script', added: 0, removed: 0, same: true, missing: false, rows: [] }] });
        if (path === '/api/starter-update') window.__sdCalls.push(body.name); return window.__apiSd(path, body); };
        updateStarterScripts({ name: 'ZZ Starter', starterEdited: false }); });
      await page.waitForSelector('#dlgStarterDiff[open] .sddiff .dl.add', { timeout: 10000 }).catch(() => {});
      const sd = await page.evaluate(() => ({ add: document.querySelectorAll('#dlgStarterDiff .dl.add').length, del: document.querySelectorAll('#dlgStarterDiff .dl.del').length,
        gap: !!document.querySelector('#dlgStarterDiff .dl.gap'), files: document.querySelectorAll('#dlgStarterDiff .sdfile').length, open: [...document.querySelectorAll('#dlgStarterDiff .sdfile')].map(d => d.open).join(',') }));
      await unnamed('Update scripts (its changes)'); await a11y('Update scripts (its changes)');
      await page.click('#dlgStarterDiff [data-close]');
      await page.waitForTimeout(300);
      const sdCalls = await page.evaluate(() => { api = window.__apiSd; return window.__sdCalls.length; });
      check(sd.add === 1 && sd.del === 1 && sd.gap && sd.files === 3 && sd.open === 'true,false,false' && sdCalls === 0, `${label}: Update scripts shows each script's changes first (unchanged ones closed); Cancel changes nothing`, JSON.stringify({ sd, sdCalls }));
      // 2.38.99: devices with an older version - tick some for a test; the button counts them; a group of only some
      // keeps its own devices ticked (fixed) and leaves the others unticked.
      await page.evaluate(() => { window.__apiOl = api; api = (path, body) => path === '/api/older-devices' ? Promise.resolve({ ok: true, app: 'ZZ Old', current: '2.0', complete: true, group: 'zz-old-update', linked: true, only: true, assigned: true, deployed: true, versionDetection: true,
        devices: [{ name: 'PC-A', user: 'a@x', version: '1.0', entraId: 'e1e1e1e1-0000-4000-8000-000000000001', inGroup: true }, { name: 'PC-B', user: 'b@x', version: '1.0', entraId: 'e1e1e1e1-0000-4000-8000-000000000002', inGroup: false },
          { name: 'PC-C', user: 'c@x', version: '1.1', entraId: 'e1e1e1e1-0000-4000-8000-000000000003', inGroup: false }, { name: 'PC-D', user: '', version: '1.1', entraId: '', inGroup: false }] }) : window.__apiOl(path, body); openOlder('ZZ Old'); });
      await page.waitForSelector('#dlgOlder[open] #olRows .olpick', { timeout: 10000 }).catch(() => {});
      const olA = await page.evaluate(() => ({ ticked: [...document.querySelectorAll('#olRows .olpick')].map(c => (c.checked ? 'x' : '-') + (c.disabled ? 'd' : '')).join(','), btn: document.getElementById('btnOlderGo').textContent, all: document.getElementById('olAll').indeterminate, keep: document.getElementById('olKeep').textContent }));
      await page.check('#olRows tr:nth-child(2) .olpick');
      const olB = await page.evaluate(() => document.getElementById('btnOlderGo').textContent);
      await page.check('#olAll');
      const olC = await page.evaluate(() => ({ btn: document.getElementById('btnOlderGo').textContent, keep: document.getElementById('olKeep').textContent }));
      // 2.38.100: the column heads sort - version as a version (1.10 after 1.9), again to turn it round; ticks stay.
      await page.uncheck('#olRows tr:nth-child(3) .olpick');
      await page.click('#dlgOlder th[data-olsort="name"] .thsort'); await page.click('#dlgOlder th[data-olsort="name"] .thsort');
      const olSort = await page.evaluate(() => ({ names: [...document.querySelectorAll('#olRows tr')].map(r => r.children[1].firstChild.textContent).join(','), sort: document.querySelector('#dlgOlder th[data-olsort="name"]').getAttribute('aria-sort'),
        c: [...document.querySelectorAll('#olRows tr')].find(r => r.children[1].textContent.startsWith('PC-C')).querySelector('.olpick').checked, remove: document.getElementById('btnOlderRemove').hidden }));
      await unnamed('Devices with an older version'); await a11y('Devices with an older version');
      await page.evaluate(() => { api = (path, body) => path === '/api/older-devices' ? Promise.resolve({ ok: true, app: 'ZZ Old', current: '2.0', complete: true, group: 'zz-old-update', linked: true, only: false, assigned: true, deployed: true, versionDetection: true, devices: [] }) : window.__apiOl(path, body); openOlder('ZZ Old'); });
      await page.waitForFunction(() => !document.getElementById('btnOlderRemove').hidden, null, { timeout: 5000 }).catch(() => {});
      const olEmpty = await page.evaluate(() => ({ remove: !document.getElementById('btnOlderRemove').hidden, note: document.getElementById('olNotes').textContent }));
      check(olSort.names === 'PC-D,PC-C,PC-B,PC-A' && olSort.sort === 'descending' && olSort.c === false && olSort.remove && olEmpty.remove && /isn't needed for it any more/.test(olEmpty.note), `${label}: devices with an older version - sorted by a column head (again turns it round), ticks kept; Remove the group only once every device is up to date`, JSON.stringify({ olSort, olEmpty }));
      // 2.38.100: a group the app is Required for already can take the devices - it says what that means, and they stay in it.
      await page.evaluate(() => { api = (path, body) => path === '/api/older-devices' ? Promise.resolve({ ok: true, app: 'ZZ Old', current: '2.0', complete: true, group: 'zz-old-update', suggestion: 'zz-old-update', requiredFor: ['SG-ZZ-Standard'], linked: false, only: false, assigned: false, deployed: true, versionDetection: true,
        devices: [{ name: 'PC-A', user: 'a@x', version: '1.0', entraId: 'e1e1e1e1-0000-4000-8000-000000000001', inGroup: false }] }) : window.__apiOl(path, body); openOlder('ZZ Old'); });
      await page.waitForSelector('#olPicks:not([hidden]) .chip', { timeout: 5000 }).catch(() => {});
      const olOwn = await page.evaluate(() => ({ chips: document.querySelectorAll('#olPicks .chip').length, shared: !document.getElementById('olShared').hidden, assign: document.getElementById('olAssign').disabled }));
      await page.click('#olPicks .chip:nth-of-type(2)');
      const olStd = await page.evaluate(() => ({ group: document.getElementById('olGroup').value, shared: !document.getElementById('olShared').hidden, stay: !document.getElementById('olStayRow').hidden && document.getElementById('olStay').checked, assign: document.getElementById('olAssign').disabled, keep: document.getElementById('olKeep').textContent }));
      check(olOwn.chips === 2 && !olOwn.shared && !olOwn.assign && olStd.group === 'SG-ZZ-Standard' && olStd.shared && olStd.stay && olStd.assign && /stay in this group/.test(olStd.keep), `${label}: devices with an older version - a group the app is Required for can take them: it says every app of it goes to them, they stay in it, no assignment needed`, JSON.stringify({ olOwn, olStd }));
      await page.evaluate(() => { api = window.__apiOl; document.getElementById('dlgOlder').close(); });
      check(olA.ticked === 'xd,-,-,-d' && olA.btn === 'Update the group' && olA.all && /Only the ticked devices/.test(olA.keep) && olB === 'Put 1 device in the group' && olC.btn === 'Put 2 devices in the group' && /kept current/.test(olC.keep), `${label}: devices with an older version - tick some for a test, the button counts them; all puts the group back to every device`, JSON.stringify({ olA, olB, olC }));
      // 2.38.101: Updates > By device - choose a device (2.38.102: from a list), its catalog apps with an older version, a
      // group per app (a group the app is Required for says what it means), and the button counts the groups.
      await page.evaluate(() => { window.__apiDv = api; api = (path, body) => path === '/api/device-find' ? Promise.resolve({ ok: true, devices: [{ id: 'd1', name: 'PC-0042', user: 'n@x', lastSync: '2026-11-30T08:00:00Z' }, { id: 'd2', name: 'PC-0043', user: '', lastSync: '' }] })
        : path === '/api/device-apps' ? Promise.resolve({ ok: true, device: { id: 'd1', name: 'PC-0042', user: 'n@x', lastSync: '2026-11-30T08:00:00Z', entraId: 'e1e1e1e1-0000-4000-8000-000000000046' },
          older: [{ app: 'ZZ Headset Tool', version: '6.27.3702', current: '8.5.32302', deployed: true, group: 'zz-headset-tool-update', suggestion: 'zz-headset-tool-update', linked: false, only: false, stay: false, requiredFor: ['SG-ZZ-Standard'] },
            { app: 'ZZ Media Player', version: '3.0.16', current: '3.0.24', deployed: true, group: 'zz-media-player-update', suggestion: 'zz-media-player-update', linked: true, only: false, stay: false, requiredFor: [] }],
          current: [{ app: 'ZZ Archiver', version: '26.06', current: '26.06' }] }) : window.__apiDv(path, body); openDevice(); });
      await page.waitForFunction(() => document.querySelectorAll('#dvPick option').length === 3, null, { timeout: 5000 }).catch(() => {});
      const dvList = await page.evaluate(() => [...document.querySelectorAll('#dvPick option')].map(o => o.textContent).join('|'));
      await page.selectOption('#dvPick', 'd1');
      await page.waitForSelector('#dvRows .dvpick', { timeout: 5000 }).catch(() => {});
      const dvA = await page.evaluate(() => ({ rows: document.querySelectorAll('#dvRows .dvpick').length, btn: document.getElementById('btnDeviceGo').textContent, cur: document.getElementById('dvCurrentSum').textContent }));
      await page.selectOption('#dvRows tr:first-child .dvgroup', 'SG-ZZ-Standard');
      const dvB = await page.evaluate(() => document.getElementById('dvNotes').textContent);
      await page.uncheck('#dvRows tr:nth-child(2) .dvpick');
      const dvC = await page.evaluate(() => document.getElementById('btnDeviceGo').textContent);
      await unnamed('Apps on a device'); await a11y('Apps on a device');
      await page.evaluate(() => { api = window.__apiDv; document.getElementById('dlgDevice').close(); });
      check(/^Choose a device \(2\)\|PC-0042 - n@x - last sync .+\|PC-0043$/.test(dvList) && dvA.rows === 2 && dvA.btn === 'Put PC-0042 in 2 groups' && /Up to date \(1\)/.test(dvA.cur) && /Required for already - PC-0042 gets every other app/.test(dvB) && dvC === 'Put PC-0042 in 1 group', `${label}: by device - chosen from a list, its apps with an older version, a group each (a shared one says what it means), the button counts them`, JSON.stringify({ dvList, dvA, dvB, dvC }));
      // 2.68.0: the device page - Intune says Installed while the inventory still lists the older version: "Inventory behind", and the count follows.
      const behind = await page.evaluate(() => {
        const row = (app, inv) => el('tr', {}, el('td', { text: app }), el('td'), el('td'), el('td'), el('td', { class: 'devinv' }, el('span', { class: 'pill fixw warn', text: inv })), el('td', { class: 'devstate', 'data-app': app }, el('span', { class: 'muted', text: '…' })));
        $('devApps').replaceChildren(row('ZZ A', 'Older'), row('ZZ B', 'Older'), row('ZZ C', 'Up to date'));
        devStatesShow({ ok: true, states: { 'ZZ A': { state: 'Installed', lastSeen: '' }, 'ZZ B': { state: 'Failed', error: '0x80070643' }, 'ZZ C': { state: 'Installed' } } }, new Set(['ZZ A', 'ZZ B', 'ZZ C']));
        const r = { pills: [...document.querySelectorAll('#devApps td.devinv .pill')].map(p => p.textContent).join('|'), count: $('devAppCount').textContent, title: document.querySelector('#devApps td.devinv .pill').title };
        $('devApps').replaceChildren(); $('devAppCount').textContent = ''; return r; });
      check(behind.pills === 'Inventory behind|Older|Up to date' && behind.count === '(3 - 1 inventory behind, 1 older)' && /detection rule found it/.test(behind.title),
        `${label}: device page - installed by Intune but older in the inventory says the inventory is behind; a failed one stays Older`, JSON.stringify(behind));
      // 2.80.9: an app the inventory doesn't list at all (a Store app, a script) but Intune reports installed - Not listed, not "behind".
      const notListed = await page.evaluate(() => {
        const row = (app, inv) => el('tr', {}, el('td', { text: app }), el('td'), el('td'), el('td'), el('td', { class: 'devinv' }, el('span', { class: 'pill fixw err', text: inv })), el('td', { class: 'devstate', 'data-app': app }, el('span', { class: 'muted', text: '…' })));
        $('devApps').replaceChildren(row('ZZ Store', 'Not found'), row('ZZ Old', 'Older'), row('ZZ Gone', 'Not found'));
        devStatesShow({ ok: true, states: { 'ZZ Store': { state: 'Installed' }, 'ZZ Old': { state: 'Installed' }, 'ZZ Gone': { state: 'Failed', error: '0x1' } } }, new Set(['ZZ Store', 'ZZ Old', 'ZZ Gone']));
        const r = [...document.querySelectorAll('#devApps td.devinv .pill')].map(p => p.textContent).join('|');
        $('devApps').replaceChildren(); $('devAppCount').textContent = ''; return r; });
      check(notListed === 'Not listed|Inventory behind|Not found', `${label}: device page - installed but not in the inventory at all is Not listed; an older one in it is behind; a failed one stays Not found`, notListed);
      // 2.80.20: while Intune is read, no part of the device page is empty - and each is busy; after 5 s the time so far.
      const loading = await page.evaluate(async () => {
        const keep = api; let release; api = (path) => path === '/api/device-apps' ? new Promise(r => { release = r; }) : keep(path);
        const realNow = Date.now;
        try {
          openDevicePage('00000000-0000-0000-0000-00000000aaaa');
          await new Promise(r => setTimeout(r, 50));
          const parts = ['devGroups', 'devApps', 'devOther'].map(id => ({ id, filled: $(id).children.length > 0, busy: $(id).getAttribute('aria-busy') === 'true' || $(id).closest('[aria-busy]') !== null }));
          const t0 = realNow(); Date.now = () => realNow() + 7000;
          await new Promise(r => setTimeout(r, 1200));
          const slow = [...document.querySelectorAll('.slownote')].map(n => n.textContent);
          Date.now = realNow;
          release({ ok: false, error: 'stopped by the test' });
          await new Promise(r => setTimeout(r, 100));
          const after = { busy: document.querySelectorAll('#devApps[aria-busy], #devOther[aria-busy]').length, notes: document.querySelectorAll('.slownote').length };
          return { parts, slow, after, waited: realNow() - t0 };
        } finally { Date.now = realNow; api = keep; }
      });
      check(loading.parts.every(p => p.filled) && loading.parts.filter(p => p.id !== 'devGroups').every(p => p.busy) && loading.slow.length >= 1 && /Still reading from Intune - a large one takes a while \(\d+ s\)/.test(loading.slow[0]) && loading.after.busy === 0 && loading.after.notes === 0,
        `${label}: device page while Intune is read - no part empty, busy for screen readers, after 5 s the time so far; all gone once it answers`, JSON.stringify(loading));
      // 2.80.20: Try again on all devices - any app with a package in Intune; not a Store app, Microsoft 365 or one Microsoft made in Intune.
      const retryable = await page.evaluate(() => [
        canRetryApp({ hasAppId: true, wingetId: 'Vendor.Tool' }), canRetryApp({ hasAppId: true, wingetId: '' }), canRetryApp({ hasAppId: false, wingetId: 'Vendor.Tool' }),
        canRetryApp({ hasAppId: true, wingetId: '9NBLGGH4NNS1' }), canRetryApp({ hasAppId: true, office: { channel: 'x' } }), canRetryApp({ hasAppId: true, wingetId: '', msHint: 'x' })].join(','));
      check(retryable === 'true,true,false,false,false,false', `${label}: Try again on all devices - for apps with a package in Intune only`, retryable);
      // 2.80.26: all software on a device (filtered, the catalog app linked); stuck devices; the device list's health marks;
      // the software on all devices (by name, its versions, chips).
      const inv = await page.evaluate(async () => {
        devSw = [{ name: 'ZZ Alpha', version: '1.0', publisher: 'A Corp', app: 'ZZ Alpha' }, { name: 'ZZ Beta', version: '2.0', publisher: 'B Corp', app: '' }];
        $('devSwFilter').value = ''; drawDevSoftware();
        // 2.80.36: the catalog app left out (it is in Catalog apps above) until its chip is clicked.
        const hidden = [$('devSoftware').querySelectorAll('tr').length, $('devSwCount').textContent].join('|');
        devSwCat = true; drawDevSoftware();
        const all = $('devSoftware').querySelectorAll('tr').length, count = $('devSwCount').textContent, link = !!$('devSoftware').querySelector('button.linkbtn');
        $('devSwFilter').value = 'b corp'; drawDevSoftware();
        const one = [...$('devSoftware').querySelectorAll('tr')].map(r => r.cells[0].textContent).join('|'), count2 = $('devSwCount').textContent;
        $('devSwFilter').value = ''; devSw = []; devSwCat = false; drawDevSoftware();
        const now = Date.now(), iso = ms => new Date(ms).toISOString();
        const app = { sentAt: { g: iso(now - 3 * 864e5) } };
        const stuck = [
          isStuck({ state: 'Waiting for report', waiting: true, lastSync: iso(now - 3600e3) }, app),
          isStuck({ state: 'Waiting for report', waiting: true, lastSync: iso(now - 3600e3) }, { sentAt: { g: iso(now - 3600e3 * 2) } }),
          isStuck({ state: 'Install Pending', lastSeen: iso(now - 2 * 864e5), lastSync: iso(now - 3600e3) }, app),
          isStuck({ state: 'Install Pending', lastSeen: iso(now - 7200e3), lastSync: iso(now - 3600e3) }, app),
          isStuck({ state: 'Failed', lastSeen: iso(now - 2 * 864e5), lastSync: iso(now - 3600e3) }, app),
          isStuck({ state: 'Waiting for report', waiting: true }, app),
          isStuck({ state: 'Waiting for report', waiting: true, lastSync: iso(now - 3600e3), enrolled: iso(now - 5 * 3600e3) }, app)].join(',');
        const script = resetAppScript('11111111-2222-3333-4444-555555555555');
        devChips([{ osVersion: '10.0.26200.1' }, { osVersion: '10.0.26200.2' }, { osVersion: '10.0.26300.1' }]);
        const most = devNewestBuild; devOnly = ''; devChips(devAll || []);
        devChips([{ osVersion: '10.0.26200.7000' }, { osVersion: '10.0.26200.7462' }]);
        const behind = [devBehind({ osVersion: '10.0.26200.7000' }), devBehind({ osVersion: '10.0.26200.7462' }), devBehind({ osVersion: '10.0.22631.1' })].join(',');
        const behindMark = devMarks({ osVersion: '10.0.26200.7000' }).map(m => m.textContent).join('|');
        devChips(devAll || []);
        devNewestBuild = 26200;
        const marks = devMarks({ freeGB: 8, totalGB: 256, osVersion: '10.0.22631.4460', compliance: 'noncompliant' }).map(m => m.textContent).join('|');
        const none = devMarks({ freeGB: 120, totalGB: 256, osVersion: '10.0.26200.100', compliance: 'compliant' }).length;
        const keep = api;
        api = path => path === '/api/software' ? Promise.resolve({ ok: true, at: new Date().toISOString(), wingetRead: true, items: [
          { name: 'ZZ Tool', publisher: 'ZZ Corp', devices: 4, versions: [{ id: 'sw-1', version: '1.0', devices: 3 }, { id: 'sw-2', version: '2.0', devices: 1 }], app: '' },
          { name: 'ZZ Linked', publisher: 'V', devices: 8, versions: [{ id: 'sw-3', version: '1.0', devices: 8 }], app: 'ZZ Linked' }] })
          : path === '/api/software-devices' ? Promise.resolve({ ok: true, devices: [{ id: 'd9', name: 'PC-9', user: 'n@x', lastSync: '' }] }) : keep(path);
        try {
          swAll = null; swOnly = ''; swOpen = '';
          await openSoftware(true);
          const rows = $('swRows').querySelectorAll('tr.swrow').length, chips = [...$('swChips').children].map(c => c.textContent).join('|'), shown = !$('swDetail').hidden;
          [...$('swRows').querySelectorAll('tr.swrow')].find(r => r.textContent.startsWith('ZZ Tool')).click();
          const vers = $('swRows').querySelectorAll('.swver').length;
          const ownPkg = [...$('swRows').querySelectorAll('.swact button')].some(b => b.textContent === 'Add as own package...');
          $('swRows').querySelector('.swver button').click(); await new Promise(r => setTimeout(r, 50));
          const devs = [...$('swRows').querySelectorAll('.swdevs .chip')].map(c => c.textContent).join('|');
          swOnly = 'catalog'; drawSoftware(); const cat = $('swRows').querySelectorAll('tr.swrow').length;
          // 2.80.32: sorted by a header's click - most devices first until then; again the other way.
          swOnly = ''; swOpen = ''; swSort = 'devices'; swDesc = true; drawSoftware();
          const order = () => [...$('swRows').querySelectorAll('tr.swrow td:first-child')].map(t => t.textContent).join(',');
          const head = k => document.querySelector(`.swtable th[data-swsort="${k}"] button`);
          const sorts = [order()];
          head('name').click(); sorts.push(order() + '/' + document.querySelector('.swtable th[data-swsort="name"]').getAttribute('aria-sort'));
          head('name').click(); sorts.push(order());
          head('devices').click(); sorts.push(order());
          head('devices').click(); sorts.push(order());
          // 2.80.32: Windows' own packages left out until shown; a suggestion links with one click (its request named).
          const linkCalls = [];
          const keep2 = api;
          api = (path, body) => { if (path === '/api/software-link') { linkCalls.push(JSON.stringify(body)); return Promise.resolve({ ok: true, name: body.name, app: body.app }); } return keep2(path, body); };
          swAll = [...swAll, { name: 'Microsoft.UI.Xaml.2.8', publisher: 'CN=Microsoft Corporation', devices: 50, versions: [{ id: 'sw-9', version: '8.2', devices: 50 }], app: '', windows: true },
            { name: 'ZZ Tool Pro Edition 9', publisher: 'ZZ Corp', devices: 2, versions: [{ id: 'sw-8', version: '9', devices: 2 }], app: '', suggest: 'ZZ Linked' }];
          swSort = 'name'; swDesc = false; drawSoftware();
          const winHidden = !order().includes('Microsoft.UI.Xaml'), winChip = ($('swChips').querySelector('.swwin') || {}).textContent || '';
          $('swChips').querySelector('.swwin').click(); const winShown = order().includes('Microsoft.UI.Xaml');
          const sugText = [...$('swRows').querySelectorAll('.swsug')].map(s => s.textContent).join('|');
          swOpen = 'ZZ Tool Pro Edition 9'; drawSoftware();
          const linkBtn = [...$('swRows').querySelectorAll('.swact button')].find(b => b.textContent === 'Link to ZZ Linked');
          if (linkBtn) linkBtn.click(); await new Promise(r => setTimeout(r, 30));
          api = keep2; swShowWin = false; swOpen = '';
          sorts.push(`${winHidden}/${winChip}/${winShown}/${sugText}/${linkCalls.join(';')}`);
          showView('devices'); $('devEmpty').hidden = false;
          return { behind, behindMark, most, hidden, all, count, link, one, count2, stuck, scriptOk: script.includes("$AppId = '11111111-2222-3333-4444-555555555555'") && script.includes('Restart-Service -Name IntuneManagementExtension'), marks, none, rows, chips, shown, vers, devs, cat, ownPkg, sorts: sorts.join(' | ') };
        } finally { api = keep; }
      });
      check(inv.hidden === '1|(1)' && inv.all === 2 && inv.count === '(2)' && inv.link && inv.one === 'ZZ Beta' && inv.count2 === '(1 of 2)', `${label}: device page - all software on it, filtered, the catalog app linked`, JSON.stringify(inv));
      check(inv.stuck === 'true,false,true,false,false,false,false' && inv.scriptOk, `${label}: a device that checked in a day after its last state (or after the send) and didn't move is stuck - not a failed one, not a fresh one; the reset script names the app`, inv.stuck);
      check(inv.behind === 'true,false,false' && inv.behindMark === 'Updates behind' && inv.marks === '8 GB free|Build 22631|Not compliant' && inv.none === 0 && inv.most === 26200, `${label}: device list - little free space, an older Windows build, behind on updates (2.80.27), not compliant marked; a healthy one not`, `${inv.marks} / ${inv.behind}`);
      check(inv.shown && inv.rows === 2 && /^All 2\|In the catalog 1\|Not in the catalog 1\|Outdated 0\|Not in winget 1\|Several versions 1$/.test(inv.chips) && inv.ownPkg && inv.sorts === 'ZZ Linked,ZZ Tool | ZZ Linked,ZZ Tool/ascending | ZZ Tool,ZZ Linked | ZZ Linked,ZZ Tool | ZZ Tool,ZZ Linked | true/Windows\' own packages 1/true/looks like ZZ Linked?/{"name":"ZZ Tool Pro Edition 9","app":"ZZ Linked"}' && inv.vers === 2 && inv.devs === 'PC-9' && inv.cat === 1, `${label}: software on all devices - by name, its versions and their devices, chips by catalog and versions; not in winget either offers an own package (2.80.28); sorted by its headers (2.80.32)`, JSON.stringify(inv));
      // 2.80.35: known vulnerabilities of every program - the Risk column, the Vulnerable filter, sorted by risk, the NVD's ids in the panel.
      const riskUi = await page.evaluate(async () => {
        const keepAll = swAll, cv = (max, devs, ver) => ({ product: 'zz:tool', checked: true, max, devices: devs, versions: max ? { [ver]: { count: 1, max, ids: ['CVE-2026-0001'], items: [{ id: 'CVE-2026-0001', score: max, severity: 'CRITICAL', text: 'A flaw' }] } } : {} });
        swAll = [{ name: 'ZZ Safe', publisher: 'A', devices: 9, versions: [{ id: 'r1', version: '2.0', devices: 9 }], app: '', cve: cv(0, 0) },
          { name: 'ZZ Hole', publisher: 'B', devices: 2, versions: [{ id: 'r2', version: '1.0', devices: 2 }], app: '', cve: cv(9.8, 2, '1.0') },
          { name: 'ZZ Unknown', publisher: 'C', devices: 5, versions: [{ id: 'r3', version: '1.0', devices: 5 }], app: '', cve: { product: '', checked: false, max: 0, devices: 0, versions: {} } }];
        try {
          swOnly = ''; swOpen = ''; swSort = 'devices'; swDesc = true; drawSoftware();
          const rowsText = () => [...$('swRows').querySelectorAll('tr.swrow')].map(r => r.children[0].textContent + '=' + r.querySelector('td:nth-child(' + (1 + [...document.querySelectorAll('.swtable thead th')].findIndex(t => t.dataset.swsort === 'risk')) + ')').textContent).join(',');
          const before = rowsText();
          const chip = [...$('swChips').children].find(c => c.textContent.startsWith('Vulnerable'));
          const chipText = chip ? chip.textContent : '';
          if (chip) chip.click();
          const vuln = [...$('swRows').querySelectorAll('tr.swrow td:first-child')].map(t => t.textContent).join(',');
          swOnly = ''; document.querySelector('.swtable th[data-swsort="risk"] button').click();
          const byRisk = [...$('swRows').querySelectorAll('tr.swrow td:first-child')].map(t => t.textContent).join(',');
          swOpen = 'ZZ Hole'; drawSoftware();
          const cves = [...$('swRows').querySelectorAll('.swcve')].map(a => a.getAttribute('href')).join(',');
          const change = [...$('swRows').querySelectorAll('button')].some(b => b.textContent === 'Change...');
          swOpen = 'ZZ Unknown'; drawSoftware();
          const set = [...$('swRows').querySelectorAll('button')].some(b => b.textContent === 'Set...');
          // 2.80.35: a certificate subject as publisher - its organisation, a Store ID said as one; a path as version is no version.
          const pubs = [swPub('CN=Adobe Systems Incorporated, OU=Adobe Systems, O=Adobe Systems Incorporated, L=San Jose').textContent, swPub('CN=83564403-0B26-46B8-9D84-040F43691D31').textContent, swPub('CN=Contoso').textContent, swPub('Realtek Semiconductor Corp.').textContent, swPub('CN="Foo, Inc", O="Foo, Inc"').textContent].join('|');
          const vers = [swVer('C:\\Program Files (x86)\\InforClient\\PROD77').textContent, swVer('14.50.35719.0').textContent, swVer('').textContent].join('|');
          // 2.80.35: a device's software - Windows' own packages left out until their chip is clicked.
          const keepSw = devSw; devSw = [{ name: 'ZZ App', version: '1', publisher: 'Z', app: '' }, { name: 'WindowsWorkload.SemanticText.1', version: '1', publisher: 'Microsoft', app: '', windows: true }]; devSwWin = false;
          drawDevSoftware(); const winRows = [$('devSoftware').querySelectorAll('tr').length, $('devSwWin').textContent];
          $('devSwWin').querySelector('button').click(); winRows.push($('devSoftware').querySelectorAll('tr').length);
          devSw = keepSw; devSwWin = false; drawDevSoftware();
          // 2.80.39: what a group is for - Groups' "By kind" filter.
          const kinds = [{ name: 'zz-tool-update', uses: [] }, { name: 'SG-ZZ-Test', uses: [] }, { name: 'zz-remove-it', uses: [{ app: 'Remove ZZ Tool', role: 'Required' }] }, { name: 'plain', uses: [] }].map(g => [...groupKinds(g)].join('+')).join('|');
          // 2.80.41: Groups > Favourites lists every favourite, also one no app uses yet.
          const keepFavs = favs, keepShow = $('groupShow').value, keepQ = $('groupSearch').value; favs = ['ZZ-Fav-Unused']; $('groupShow').value = 'fav'; $('groupSearch').value = '';
          const favRows = visibleGroups().map(g => g.name).join('|');
          // Sweep 2.80.43: a pilot group no catalog app has is listed under Pilot and ring groups too.
          const keepPilot = pilotGroupsKnown; pilotGroupsKnown = ['ZZ-Pilot-Only']; $('groupShow').value = 'kind:pilot';
          const pilotRows = visibleGroups().map(g => g.name).filter(n => n === 'ZZ-Pilot-Only').join('|'); pilotGroupsKnown = keepPilot;
          favs = keepFavs; $('groupShow').value = keepShow; $('groupSearch').value = keepQ;
          return { before, chipText, vuln, byRisk, cves, change, set, pubs, vers, winRows: winRows.join('|'), kinds, favRows, pilotRows };
        } finally { swAll = keepAll; swOpen = ''; swOnly = ''; }
      });
      check(riskUi.before.includes('ZZ Hole=CVSS 9.8') && riskUi.before.includes('ZZ Safe=none known') && /(^|,)ZZ Unknown=-(,|$)/.test(riskUi.before) && riskUi.chipText === 'Vulnerable 1' && riskUi.vuln === 'ZZ Hole' && riskUi.byRisk.startsWith('ZZ Hole,') &&
        riskUi.cves === 'https://nvd.nist.gov/vuln/detail/CVE-2026-0001' && riskUi.change && riskUi.set && riskUi.pubs === 'Adobe Systems Incorporated|Store publisher|Contoso|Realtek Semiconductor Corp.|Foo, Inc' && riskUi.vers === '(no version)|14.50.35719.0|-' && riskUi.winRows === "1|Windows' own packages 1|2" && riskUi.kinds === 'update|test|removal|' && riskUi.favRows === 'ZZ-Fav-Unused' && riskUi.pilotRows === 'ZZ-Pilot-Only', `${label}: software (2.80.35) - the Risk column, the Vulnerable filter, sorted by risk, the NVD's ids and the product to change in the panel`, JSON.stringify(riskUi));
      // 2.80.34: devices chosen for an app (taken off or a program removed on these only) - each ticked to start, one
      // unticked is left out, Cancel gives nothing; the flow asks first and says a device that gets it through another group.
      const chooseUi = await page.evaluate(async () => {
        const devs = [{ id: 'd1', name: 'PC-A', user: 'a@x', version: '1.0' }, { id: 'd2', name: 'PC-B', version: '1.0' }, { id: 'd3', name: 'PC-C' }];
        const p1 = chooseDevices({ title: 'Pick', text: 't', devices: devs, ok: 'Go' });
        await new Promise(r => setTimeout(r, 30));
        const dlg = document.querySelector('dialog.devchoose'), boxes = [...dlg.querySelectorAll('input[type=checkbox]')];
        const allTicked = boxes.every(b => b.checked), count1 = dlg.querySelector('.devchcount').textContent;
        boxes[1].click();
        const count2 = dlg.querySelector('.devchcount').textContent;
        [...dlg.querySelectorAll('button')].find(b => b.textContent === 'Go').click();
        const picked = await p1;
        const p2 = chooseDevices({ title: 'Pick', text: 't', devices: devs });
        await new Promise(r => setTimeout(r, 30));
        [...document.querySelector('dialog.devchoose').querySelectorAll('button')].find(b => b.textContent === 'Cancel').click();
        const cancelled = await p2;
        const keepApi = api, keepAsk = ask, keepConn = devConnected; let asked = '';
        devConnected = () => true;
        api = (path, body) => path === '/api/target-devices' ? Promise.resolve({ ok: true, app: 'ZZ App', role: body.role, group: 'zz-app-uninstall', already: false, inIntune: true, devices: [{ id: 'd1', name: 'PC-A', entraId: 'e1' }], noEntra: [], removeFrom: 'zz-app-install', removeIds: ['e1'], conflicts: [{ device: 'PC-A', groups: ['SG-Sales'] }], everyone: [] }) : keepApi(path, body);
        ask = async t => { asked = t; return false; };
        try { await targetDevices('ZZ App', 'uninstallFor', ['d1']); } finally { api = keepApi; ask = keepAsk; devConnected = keepConn; }
        return { allTicked, count1, count2, picked: (picked || []).join(','), cancelled, left: !document.querySelector('dialog.devchoose'), asked: asked.split('\n\n')[0], said: /taken out of zz-app-install/.test(asked) && /PC-A gets it through SG-Sales/.test(asked) && /goes into zz-app-uninstall, which becomes an Uninstall group/.test(asked) };
      });
      check(chooseUi.allTicked && chooseUi.count1 === '3 of 3 chosen' && chooseUi.count2 === '2 of 3 chosen' && chooseUi.picked === 'd1,d3' && chooseUi.cancelled === null && chooseUi.left && chooseUi.asked === 'Uninstall ZZ App on PC-A?' && chooseUi.said, `${label}: devices chosen for an uninstall - all ticked, one left out, Cancel gives nothing; the step asks first, says the group, the install group it leaves and a Required group that keeps it (2.80.34)`, JSON.stringify(chooseUi));
      // 2.80.30: Help the user... - the steps; the code typed (spaces and dashes taken out) goes into a message copied for
      // the user; Remote Help opens the device in Intune; a code that isn't 6 letters and digits copies nothing.
      const help = await page.evaluate(async () => {
        const keepAsk = ask, clip = navigator.clipboard, wo = window.open;
        let asked = '', copied = '', opened = '';
        try {
          Object.defineProperty(navigator, 'clipboard', { value: { writeText: async t => { copied = t; } }, configurable: true });
          ask = async t => { asked = t; return 'ab-c 123'; };
          await devHelp({ name: 'PC-9', user: 'n@x', id: 'd9', osVersion: '10.0.26200.7462' });
          const first = copied;
          window.open = u => { opened = u; };
          ask = async () => 'alt'; await devHelp({ name: 'PC-9', id: 'd9' });
          ask = async () => '12'; copied = ''; await devHelp({ name: 'PC-9', id: 'd9' });
          return { title: asked.split('\n\n')[0], facts: /Primary user: n@x - Windows 10\.0\.26200\.7462/.test(asked), first, opened, bad: copied };
        } finally { ask = keepAsk; window.open = wo; Object.defineProperty(navigator, 'clipboard', { value: clip, configurable: true }); }
      });
      check(help.title === 'Help the user of PC-9' && help.facts && /ABC123/.test(help.first) && /(Ctrl \+ Windows key \+ Q|Strg \+ Windows-Taste \+ Q)/.test(help.first) && help.opened.includes('mdmDeviceId/d9') && help.bad === '', `${label}: a device's page - Help the user... walks through Quick Assist, copies the message with the code, opens Remote Help in Intune; a wrong code copies nothing (2.80.30)`, JSON.stringify(help));
      // 2.80.74: Retry now - asks first, then a platform script for that device and app; Copy script copies the reset script
      // as before; without a device ID only the copy.
      const rnow = await page.evaluate(async () => {
        const keep = api, keepAsk = ask, clip = navigator.clipboard, sent = []; let asked = '', copied = '', answer = true;
        Object.defineProperty(navigator, 'clipboard', { value: { writeText: async t => { copied = t; } }, configurable: true });
        api = (path, body) => { sent.push(path + ':' + JSON.stringify(body)); return path === '/api/device-retry' ? Promise.resolve({ ok: true, synced: true }) : keep(path, body); };
        ask = async t => { asked = t; return answer; };
        const a = { name: 'ZZ App', appId: 'aaaaaaaa-0000-4000-8000-0000000000aa' };
        try {
          await retryNow(a, { device: 'PC-R', deviceId: 'abab0000-0000-4000-8000-000000000007' });
          const first = sent.slice(); answer = 'alt'; await retryNow(a, { device: 'PC-R', deviceId: 'abab0000-0000-4000-8000-000000000007' });
          const copiedOnAlt = copied; copied = ''; answer = false; await retryNow(a, { device: 'PC-R', deviceId: 'abab0000-0000-4000-8000-000000000007' });
          const cancelled = sent.length === first.length && !copied; asked = ''; await retryNow(a, { device: 'PC-X' });
          return { title: asked === '' , first: first.join('|'), copiedOnAlt: /Restart-Service -Name IntuneManagementExtension/.test(copiedOnAlt), cancelled, noIdCopied: /aaaaaaaa-0000-4000-8000-0000000000aa/.test(copied) };
        } finally { api = keep; ask = keepAsk; Object.defineProperty(navigator, 'clipboard', { value: clip, configurable: true }); }
      });
      check(rnow.first === '/api/device-retry:{"id":"abab0000-0000-4000-8000-000000000007","appId":"aaaaaaaa-0000-4000-8000-0000000000aa","app":"ZZ App"}' && rnow.copiedOnAlt && rnow.cancelled && rnow.title && rnow.noIdCopied, `${label}: Retry now - a platform script for that device and app after asking; Copy script copies; cancelled sends nothing; no device ID only copies`, JSON.stringify(rnow));
      // 2.77.0: the device page's Sync now - asks this device by its Intune ID, once; the next device has it again.
      const dsync = await page.evaluate(async () => {
        const keep = api, sent = [];
        api = (path, body) => { sent.push(path + ':' + (body && body.id)); return path === '/api/device-sync' ? Promise.resolve({ ok: true })
          : path === '/api/device-apps' ? Promise.resolve({ ok: true, device: { id: body.id, name: 'PC-' + body.id, os: 'Windows', entraId: '' }, groupsRead: false, assigned: [], other: [] }) : keep(path, body); };
        try {
          await openDevicePage('m1'); const before = !$('btnDevSync').disabled;
          $('btnDevSync').click(); await new Promise(r => setTimeout(r, 50));
          const after = $('btnDevSync').disabled;
          await openDevicePage('m1'); const again = $('btnDevSync').disabled;
          await openDevicePage('m2'); const other = !$('btnDevSync').disabled;
          return { before, after, again, other, sent: sent.filter(x => x.startsWith('/api/device-sync')).join('|') };
        } finally { api = keep; $('devDetail').hidden = true; $('devEmpty').hidden = false; }
      });
      check(dsync.before && dsync.after && dsync.again && dsync.other && dsync.sent === '/api/device-sync:m1', `${label}: device page - Sync now asks this device by its ID once, the next device can be asked`, JSON.stringify(dsync));
      // 2.80.12: the device's error summary on its head - waiting, then ready with a dot; a click shows it in a window.
      const dsum = await page.evaluate(async () => {
        const keep = api; let state = 'pending';
        api = (path, body) => path === '/api/device-summary' ? Promise.resolve(state === 'pending' ? { ok: true, state, at: '2026-12-15T19:00:00Z' } : { ok: true, state: 'ready', at: '2026-12-15T19:30:00Z', text: 'PC: PC-m5\nFailed installs Intune knows of: 1\n  ZZ App: 0x87D1041C' })
          : path === '/api/device-apps' ? Promise.resolve({ ok: true, device: { id: body.id, name: 'PC-' + body.id, os: 'Windows', entraId: '' }, groupsRead: false, assigned: [], other: [] }) : keep(path, body);
        try {
          await openDevicePage('m5'); await new Promise(r => setTimeout(r, 80));
          const a = { text: $('btnDevSummary').textContent, dot: $('btnDevSummary').classList.contains('hasdot') };
          state = 'ready'; await openDevicePage('m5'); await new Promise(r => setTimeout(r, 80));
          const b = { text: $('btnDevSummary').textContent, dot: $('btnDevSummary').classList.contains('hasdot') };
          $('btnDevSummary').click(); await new Promise(r => setTimeout(r, 50));
          const shown = $('dlgDevSummary').open, txt = $('devSumText').textContent; $('btnDevSumClose').click();
          return { a, b, shown, txt, full: $('devFullLogs').getAttribute('href'), section: !!document.getElementById('devSummary') };
        } finally { api = keep; $('devDetail').hidden = true; $('devEmpty').hidden = false; }
      }).catch(e => ({ error: String(e) }));
      check(dsum.a && dsum.a.text === 'Error summary (waiting)' && !dsum.a.dot && /^Error summary · /.test(dsum.b.text) && dsum.b.dot && dsum.shown && /ZZ App: 0x87D1041C/.test(dsum.txt) && /mdmDeviceId\/m5$/.test(dsum.full || '') && !dsum.section, `${label}: device page - error summary on its head: waiting, then ready with a dot; a click shows it in a window`, JSON.stringify(dsum));
      // 2.80.2: the member search's results follow the list to add - removed from it, a hit says Add again.
      const mre = await page.evaluate(() => {
        const keep = sgAdd; sgAdd = new Map();
        try {
          memberDrop('std').show({ hits: [{ id: 'zz-d1', type: 'Device', name: 'ZZ-PC1', os: 'Windows' }] }, h => sgAdd.has(h.id) ? 'Added' : '', h => { sgAdd.set(h.id, h); sgRenderAdd(); });
          const btn = () => document.querySelector('#stdHits li button').textContent;
          document.querySelector('#stdHits li').click(); const a = btn();
          document.querySelector('#stdAdd li button').click(); const b = btn();
          document.querySelector('#stdHits li').click(); const c = btn() + ':' + sgAdd.size;
          return { a, b, c };
        } finally { sgAdd = keep; sgRenderAdd(); memberDrop('std').close(); }
      }).catch(e => ({ error: String(e) }));
      check(mre.a === 'Added' && mre.b === 'Add' && mre.c === 'Added:1', `${label}: member search - a hit added and removed again says Add again, and can be added`, JSON.stringify(mre));
      // 2.80.4: the bell's device lines (logs collected, checked in) open the device's page; the kind is ok.
      const bdev = await page.evaluate(() => {
        const t = x => { const n = bellText({ text: x, kind: 'ok' }, () => {}); return n.tagName + ':' + (n.title || ''); };
        const keep = bellItems.slice(); bellItems.length = 0;
        bellTake({ Time: '18:00:00', Text: '[OK] Error summary of PC-ZZ-1 is ready - its device page (Devices) shows it.', Level: 'ok' });
        bellTake({ Time: '18:00:01', Text: '[OK] PC-ZZ-2 checked in with Intune after the sync.', Level: 'ok' });
        const kinds = bellItems.map(x => x.kind).join(','); bellItems.length = 0; bellItems.push(...keep); bellBadge();
        return { a: t('Error summary of PC-ZZ-1 is ready - its device page (Devices) shows it.'), b: t('PC-ZZ-2 checked in with Intune after the sync.'), c: t('The device checked in with Intune after the sync.'), kinds };
      }).catch(e => ({ error: String(e) }));
      check(bdev.a === "BUTTON:Open PC-ZZ-1's page" && bdev.b === "BUTTON:Open PC-ZZ-2's page" && bdev.c.startsWith('SPAN') && bdev.kinds === 'ok,ok', `${label}: bell - an error summary ready and a device checked in are notifications that open the device's page`, JSON.stringify(bdev));
      // Sweep 2.78.0: a delivery to switch goes with a full send in Send all waiting (Send settings never switched it), and
      // the list's Changes to send view has it.
      const dsw = await page.evaluate(() => {
        const keep = apps.slice();
        const base = { hasAppId: true, managed: true, wingetId: 'Zz.Deliv', unsent: '', requiredFor: [], availableFor: [] };
        apps.length = 0; apps.push({ ...keep[0], ...base, name: 'ZZ Deliv', delivery: 'package', deliverySent: '' }, { ...keep[0], ...base, name: 'ZZ Same', delivery: 'package', deliverySent: 'package', unsent: 'settings' });
        try { const p = pendingSends(); return { deploy: p.deploy.join(','), settings: p.settings.join(','), view: apps.filter(filters.unsent).map(a => a.name).join(',') }; }
        finally { apps.length = 0; apps.push(...keep); }
      }).catch(e => ({ error: String(e) }));
      check(dsw.deploy === 'ZZ Deliv' && dsw.settings === 'ZZ Same' && dsw.view === 'ZZ Deliv,ZZ Same', `${label}: Send all waiting sends a delivery switch in full; the Changes to send view lists it`, JSON.stringify(dsw));
      // 2.71.0: logs - a heading or a rule after a time is shaped too, "Error:" lines are failures, the card's last line has no rules.
      const lg = await page.evaluate(async () => {
        const card = el('div', { class: 'sendcard' }, el('pre', { class: 'log' }), el('span', { class: 'slast' }));
        document.body.append(card); const pre = card.querySelector('pre');
        logAppend(pre, '12:00:01 === Packaging ===\n12:00:02 ----------\n12:00:03 Error: Input folder not found\n=== Done ===\n');
        const lastA = card.querySelector('.slast').textContent;
        logAppend(pre, '\n---- Build package ----\n');
        const lastB = card.querySelector('.slast').textContent;
        await new Promise(r => requestAnimationFrame(() => requestAnimationFrame(r)));
        const lines = [...pre.querySelectorAll('.ln')].filter(x => !x.classList.contains('lblank')).map(x => (x.classList.contains('lhead') ? 'H:' : x.classList.contains('lgone') ? 'X:' : x.classList.contains('lerr') ? 'E:' : '') + (x.classList.contains('lgone') ? x.textContent : (() => { const c = x.cloneNode(true); c.querySelectorAll('.lx').forEach(n => n.remove()); return c.textContent; })()).trim()).join('|');
        const copy = pre.textContent.includes('=== Packaging ===');
        card.remove(); return { lines, lastA, lastB, copy };
      });
      check(lg.lines === 'H:12:00:01 Packaging|X:12:00:02 ----------|E:12:00:03 Error: Input folder not found|H:Done|H:Build package' && lg.lastA === 'Done' && lg.lastB === 'Build package' && lg.copy,
        `${label}: logs - headings and rules after a time shaped too, Error lines red, the card's last line without rules; Copy keeps the text as written`, JSON.stringify(lg));
      // 2.80.15: an error line's time stands where the others' do - its highlight put it 4px left.
      const la = await page.evaluate(async () => {
        const card = el('div', { class: 'sendcard', style: 'position:fixed;left:0;top:0;width:420px' }, el('pre', { class: 'log' }));
        document.body.append(card); const pre = card.querySelector('pre');
        logAppend(pre, '12:00:01 Uploading...\n12:00:09 [FAILED] Intune said 509 - commitFileFailed. Intune is busy - try again in a few minutes.\n12:00:10 [OK] Done\n');
        await new Promise(r => requestAnimationFrame(() => requestAnimationFrame(r)));
        const xs = [...pre.querySelectorAll('.ln > .lts')].map(t => Math.round(t.getBoundingClientRect().left));
        // The wrapped part of the long line starts under the text, not under the time.
        const err = pre.querySelector('.ln.lerr'), tx = err && err.querySelector('.lts');
        card.remove(); return { xs, err: !!err, time: tx ? tx.textContent : '' };
      });
      check(la.err && la.xs.length === 3 && Math.max(...la.xs) - Math.min(...la.xs) <= 1, `${label}: logs - an error line's time lines up with the others'`, JSON.stringify(la));
      // 2.74.0: an action's log goes to the corner card - the inline one stays hidden; a result's log (Checks) isn't moved.
      const rc = await page.evaluate(() => {
        // Nothing else running meanwhile (a step of this test run would put the card's title off for later).
        const was = { j: jobRunning, b: buildLoopRunning, f: runFlowNow }; jobRunning = false; buildLoopRunning = false; runFlowNow = null; runHead = null;
        if ($('dlgRun').open) $('dlgRun').close();
        $('groupLog').hidden = false;
        const o = toRunCard({ log: 'groupLog', startText: 'Updating ZZ Group...' }), c = toRunCard({ log: 'checkLog', startText: 'Checking' });
        const r = { log: o.log, inlineHidden: $('groupLog').hidden, title: $('runTitle').textContent, open: $('dlgRun').open, check: c.log };
        runHead = null; $('dlgRun').close(); jobRunning = was.j; buildLoopRunning = was.b; runFlowNow = was.f; return r; });
      check(rc.log === 'runLog' && rc.inlineHidden && rc.title === 'Updating ZZ Group' && rc.open && rc.check === 'checkLog', `${label}: an action's log goes to the corner card with its title; Checks keeps its own`, JSON.stringify(rc));
      // On the Apps list (2.80.38: Software is a view of its own now - the steps above may have left it open).
      await page.evaluate(() => showView('apps'));
      const unsentPill = page.locator('#grid tr', { hasText: 'ZZ Unsent' }).locator('button.pillbtn');
      check(await unsentPill.count() === 1 && /Changes to send/.test(await unsentPill.textContent()), `${label}: Changes to send is a pill that opens the changes`);
      await unsentPill.hover();
      await page.waitForSelector('#cmpCard:not([hidden])', { timeout: 3000 }).catch(() => { });
      const uc = await page.evaluate(() => { const c = document.getElementById('cmpCard'); return c && !c.hidden ? { rows: c.querySelectorAll('tbody tr').length, head: [...c.querySelectorAll('th')].map(t => t.textContent).join('|'), marks: c.querySelectorAll('mark.add').length, btns: [...c.querySelectorAll('footer button')].map(b => b.textContent).join('|') } : null; });
      check(uc && uc.rows === 1 && uc.head === 'Field|Catalog now|Intune has (last sent)' && uc.marks === 1 && uc.btns === 'Send settings|Edit', `${label}: hovering Changes to send shows the last-sent value next to the catalog's`, JSON.stringify(uc));
      // 2.80.52: its groups waiting - Intune asked first. Intune has them already: the note is put right, the pill goes,
      // nothing is sent. Intune has something else than both: the card says it was changed outside, with Read from Intune.
      const uv = await page.evaluate(async () => {
        const was = api, wasPull = openPull, wasLoad = loadApps, wasDc = devConnected; let pulled = null, loads = 0, mode = 'outside', verified = 0;
        api = (p, b) => {
          if (p === '/api/unsent-diff') return Promise.resolve({ ok: true, rows: [{ part: 'groups', field: 'Required for', now: '', sent: 'SG-Old' }] });
          if (p === '/api/groups-verify') { verified++; return Promise.resolve(mode === 'outside' ? { ok: true, apps: [{ name: 'ZZ V', same: false, outside: true, toAdd: [], toRemove: ['[required] SG-Other'] }], healed: [] } : { ok: true, apps: [{ name: 'ZZ V', same: true }], healed: ['ZZ V'] }); }
          return was(p, b); };
        openPull = n => { pulled = n; }; loadApps = async () => { loads++; }; devConnected = () => true;
        const r = {};
        try {
          const a = { name: 'ZZ V', hasAppId: true, unsent: 'groups' };
          let pill = unsentPill(a, { cls: 'warn', label: 'Changes to send', why: 'Changed since it was last sent from here: its groups.' }); document.body.append(pill);
          pill.click(); await new Promise(z => setTimeout(z, 80));
          const c = document.getElementById('cmpCard'); r.open = !c.hidden; r.text = c.textContent;
          const rb = c.querySelector('[data-pull]'); r.pullBtn = !!rb; if (rb) rb.click(); r.pulled = pulled; hcClose(); pill.remove();
          mode = 'same'; pill = unsentPill(a, { cls: 'warn', label: 'Changes to send', why: 'x.' }); document.body.append(pill);
          pill.click(); await new Promise(z => setTimeout(z, 80)); r.healedOpen = !document.getElementById('cmpCard').hidden && hcFor === pill; r.loads = loads; r.verified = verified; hcClose(); pill.remove();
        } finally { api = was; openPull = wasPull; loadApps = wasLoad; devConnected = wasDc; }
        return r; });
      check(uv.open && /changed outside this app/.test(uv.text) && /remove \[required\] SG-Other/.test(uv.text) && uv.pullBtn && uv.pulled && uv.pulled[0] === 'ZZ V' && !uv.healedOpen && uv.loads === 1 && uv.verified === 2,
        `${label}: Changes to send asks Intune first - groups it has already are noted as sent (no card, no send); changed outside the app says so, with Read from Intune`, JSON.stringify(uv));
      // 2.80.52: the ⚠ beside a group says why (no members / not in Entra ID), and a group read with members loses it at once.
      const rs = await page.evaluate(async () => {
        const was = api, wasReach = groupReach, wasRender = renderApps;
        groupReach = { missing: new Set(), empty: new Set(['sg-r']), dup: new Set() }; renderApps = () => {};
        api = (p, b) => p === '/api/group-get' ? Promise.resolve({ ok: true, found: true, id: 'g', members: [{ id: '1', name: 'PC-1', type: 'Device' }], uses: [] }) : was(p, b);
        try {
          const td = whoCell({ name: 'ZZ R', groups: ['SG-R'], required: 1, available: 0, uninstall: 0, requiredFor: ['SG-R'], availableFor: [], uninstallFor: [], excludeFor: [] }); document.body.append(td);
          whoCard(td.querySelector('.whocell'), { name: 'ZZ R', requiredFor: ['SG-R'], availableFor: [], uninstallFor: [], excludeFor: [] });
          const chip = document.querySelector('#cmpCard .gchip'), why = chip.getAttribute('data-why'), after = getComputedStyle(chip, '::after').content;
          chip.click(); await new Promise(z => setTimeout(z, 40));
          const r = { why, after, still: groupReach.empty.has('sg-r') }; hcClose(); td.remove(); return r;
        } finally { api = was; groupReach = wasReach; renderApps = wasRender; groupMembersCache.clear(); } });
      check(rs.why === 'no members' && /no members/.test(rs.after) && !rs.still, `${label}: a marked group says why beside the ⚠, and its read with members clears the mark`, JSON.stringify(rs));
      await a11y('Changes to send card');
      await page.mouse.move(2, 2); await page.waitForTimeout(400);
      await page.evaluate(`api = window.__api; apps = apps.filter(a => a.name !== 'ZZ Unsent'); renderApps();`);
      await page.click('#tabApps'); await page.evaluate(() => showView('checks'));   // 2.80.45: no segment - the filter, Home and Run checks lead there

      // Groups and Platform scripts: empty, explained.
      await page.click('#tabGroups');
      // 2.32.0: not connected and no group in the catalog - one message and a way to set it up, no controls.
      await page.waitForSelector('#btnGroupsSetup:not([hidden])');
      check(!(await page.isVisible('#groupSearch')) && /needs the connection/.test(await page.textContent('#groupEmpty')), `${label}: Groups without a connection says so once, with a way to set it up`);
      await noOverflow('Groups'); await unnamed('Groups'); await a11y('Groups'); await shot('groups');
      await page.click('#tabDevices'); await page.click('#segScripts');
      await page.waitForFunction(() => !/Reading/.test(document.getElementById('scriptNote').textContent));
      check(await page.isVisible('#setupBanner') && !(await page.getAttribute('#scriptNote', 'class')).includes('warntext'), `${label}: Platform scripts - the banner says it isn't connected, the page's note isn't a warning`);
      await noOverflow('Platform scripts'); await unnamed('Platform scripts'); await a11y('Platform scripts'); await shot('scripts');

      // Settings: diagnostics, prerequisites, the guide.
      await page.click('#tabSettings');
      await page.click('#stab-connection');
      await page.click('#guideReg summary');
      await noOverflow('Settings'); await unnamed('Settings'); await a11y('Settings'); await shot('settings');
      for (const sec of ['defaults', 'updates', 'reports', 'security', 'packaging']) {
        await page.click(`#stab-${sec}`);
        if (sec === 'defaults') check(await page.isVisible('#dWinget') && await page.isVisible('#profRows') && await page.isVisible('#sec-defaults #rpStdName') && await page.isVisible('#sec-defaults #rpOlderName'), `${label}: Settings > Apps & defaults has the default values, the profiles and every group name (2.80.39)`);
        if (sec === 'updates') {
          check(await page.isVisible('#pilotGroupsChips') && await page.isVisible('#rpDays') && await page.isVisible('#rpAutoRaise') && !(await page.isVisible('#rpFastHours')), `${label}: Settings > Updates has the pilot groups and the release rule; the fast track is under Advanced`);
          await page.click('#rpAdvanced > summary');
          check(await page.isVisible('#rpFastHours') && await page.isVisible('#releaseRingsRows'), `${label}: Advanced opens the fast track and the release rings`);
          await page.click('#rpAdvanced > summary');
          // 2.80.47: the nightly run is part of Releases - no section of its own; a link to it lands here.
          check(!(await page.$('#stab-automation')), `${label}: Settings has no Nightly run section of its own - it is part of Releases`);
          await page.evaluate(() => showSettings('automation'));
          check(await page.getAttribute('#stab-updates', 'aria-selected') === 'true', `${label}: a link to the nightly run opens Releases`);
        }
        if (sec === 'updates') {
          // The nightly run's list (no run yet on a fresh test machine), and alerts.
          await page.waitForFunction(() => /No run yet|run is going|plan only/i.test(document.getElementById('runList').textContent));
          check(await page.isVisible('#btnRunPlan') && await page.isVisible('#rpDrift') && !(await page.isVisible('#alLevel')), `${label}: Settings > Releases has the nightly run and its jobs, the alerts are on their own tab`);
        }
        // 2.80.36: Reports & alerts, Security - each with its own Save; an option that needs another greyed out while it is off.
        if (sec === 'reports') check(await page.isVisible('#btnMonthly') && await page.isVisible('#rpMonthly') && await page.isVisible('#alLevel'), `${label}: Settings > Reports & alerts has the reports and the alerts`);
        if (sec === 'security') {
          const sc = await page.evaluate(() => { const c = document.getElementById('rpCve'), was = c.checked; c.checked = false; c.dispatchEvent(new Event('change', { bubbles: true }));
            const off = document.getElementById('rpNvdKey').disabled; c.checked = true; c.dispatchEvent(new Event('change', { bubbles: true })); const on = !document.getElementById('rpNvdKey').disabled;
            c.checked = was; c.dispatchEvent(new Event('change', { bubbles: true })); return { off, on }; });
          check(await page.isVisible('#rpCve') && await page.isVisible('#btnNvdTest') && (await page.isVisible('#secFound') || (await page.evaluate(() => document.getElementById('secFoundCard').hidden && !document.getElementById('rpCve').checked))) && sc.off && sc.on, `${label}: Settings > Security has the lookup, the NVD key (greyed out while the lookup is off), its test and what was found`, JSON.stringify(sc));
        }
        if (sec === 'packaging') {
          // 2.38.60: the shared package and the packages folders each a part of their own, each said either way.
          await page.waitForFunction(() => document.getElementById('pkgOrphans').textContent.trim() !== '', null, { timeout: 8000 }).catch(() => {});
          const pk = await page.evaluate(() => ({ heads: [...document.querySelectorAll('#sec-packaging h3')].map(h => h.textContent), orph: document.getElementById('pkgOrphans').textContent, shared: document.getElementById('pkgShared').textContent }));
          check(pk.heads.join('|') === 'Shared Winget package|Packages folders' && pk.orph && pk.shared.includes('init.intunewin') && await page.isVisible('#rpBackup'), `${label}: Settings > Storage - the shared package and the packages folders in parts of their own, the backup`, JSON.stringify(pk));
          await shot('settings-packaging');
        }
        check(await page.isVisible(`#sec-${sec}`) && !(await page.isVisible('#sec-connection')), `${label}: Settings > ${sec} shows only its own cards`);
        await noOverflow(`Settings ${sec}`); await unnamed(`Settings ${sec}`); await a11y(`Settings ${sec}`);
      }
      // 2.80.43: every tick box shown in Settings has a gap before its words (a whole-width label once made them touch).
      {
        const gaps = await page.evaluate(async () => {
          const bad = [];
          for (const sec of [...document.querySelectorAll('.setsec')].map(x => x.dataset.sec)) {
            showSettings(sec); await new Promise(r => setTimeout(r, 50));
            for (const box of document.querySelectorAll(`#sec-${sec} label.chk > input[type=checkbox], #sec-${sec} label.chk > input[type=radio]`)) {
              if (!box.offsetParent) continue;
              const t = [...box.parentElement.childNodes].find(n => n.nodeType === 3 && n.textContent.trim() || n.nodeType === 1 && n !== box && n.textContent.trim());
              if (!t) continue;
              const r = document.createRange(); r.selectNodeContents(t); const tr = r.getBoundingClientRect(), br = box.getBoundingClientRect();
              if (tr.width && Math.abs(tr.top - br.top) < 20 && tr.left - br.right < 4) bad.push(`${sec}: ${(box.id || t.textContent.trim().slice(0, 30))} (${Math.round(tr.left - br.right)} px)`);
            }
          }
          return bad;
        });
        check(!gaps.length, `${label}: every tick box in Settings has a gap before its words`, gaps.join(' | '));
      }
      await page.click('#stab-diagnostics');
      await page.click('#btnDiag');
      await page.waitForSelector('#diagLog .h');
      check((await page.textContent('#diagLog')).includes('Skipped'), `${label}: Diagnostics skips Intune without a connection`);
      await noOverflow('Settings diagnostics'); await unnamed('Settings diagnostics'); await a11y('Settings diagnostics');
      // 2.38.34: Settings > About - the version, where it runs, the folders (desktop), updates and the project's pages.
      // 2.80.40: About is part of Help & diagnostics (its own tab is gone).
      check(!(await page.$('#stab-about')) && await page.isVisible('#aboutFacts'), `${label}: Help & diagnostics has About too`);
      await page.waitForFunction(() => /Version/.test(document.getElementById('aboutFacts').textContent));
      const about = await page.evaluate(() => ({ facts: document.getElementById('aboutFacts').textContent, folders: document.querySelectorAll('#aboutFolders dt').length, links: document.querySelectorAll('[data-about]').length }));
      check(/\d+\.\d+\.\d+/.test(about.facts) && /PowerShell/.test(about.facts) && /Server \(Docker container\)/.test(about.facts) && about.links === 5, `${label}: Settings > About shows the version, that it runs as the server, PowerShell and the project links`, JSON.stringify(about));
      await noOverflow('Settings about'); await unnamed('Settings about'); await a11y('Settings about'); await shot('settings-about');
      await page.click('#stab-connection');

      if (size.width === 1440) {
        // Certificates on this machine (none on Linux - the dialog says so).
        // In the certificate menu beside the thumbprint.
        await page.click('#btnCertMenu'); await page.waitForSelector('#certMenu:not([hidden])');
        // 2.80.50: one list - Choose one... and Delete one... were two windows; Use and Delete on each row.
        await page.click('#btnPickCertMenu');
        await page.waitForSelector('#dlgCertsLocal[open]');
        await page.waitForFunction(() => !/Reading/.test(document.getElementById('certsLocalRows').textContent));
        check(await page.evaluate(() => !document.getElementById('dlgPickCert') && !document.getElementById('btnCertsLocal') && document.querySelectorAll('#certMenu button').length === 5 && !document.getElementById('btnCertFolder')
          && [...document.querySelectorAll('#certsLocalRows tr')].every(tr => tr.querySelector('td[colspan]') || (tr.querySelector('[data-cert-use]') && tr.querySelector('.danger')))),
          `${label}: the certificates are one list with Use and Delete on each row; the menu has one entry for it`);
        await unnamed('the certificates dialog'); await a11y('the certificates dialog');
        await page.keyboard.press('Escape');
        // 2.38.10: export with its private key - a password of 12+ characters, typed twice; the server says why it can't.
        const thumbWas = await page.inputValue('#fThumb');
        await page.fill('#fThumb', 'AB'.repeat(20));
        await page.click('#btnCertMenu'); await page.waitForSelector('#certMenu:not([hidden])');
        await page.click('#btnPfxExport');
        await page.waitForSelector('#dlgPfxExport[open]');
        await a11y('the .pfx export dialog');
        await page.fill('#pfxExPw', 'short'); await page.fill('#pfxExPw2', 'short'); await page.click('#btnPfxExGo');
        check(/at least 12/.test(await page.textContent('#pfxExError')), `${label}: .pfx export refuses a short password`);
        await page.fill('#pfxExPw', 'a-long-enough-pw'); await page.fill('#pfxExPw2', 'a-long-enough-px'); await page.click('#btnPfxExGo');
        check(/differ/.test(await page.textContent('#pfxExError')), `${label}: .pfx export wants the password twice the same`);
        await page.fill('#pfxExPw2', 'a-long-enough-pw'); await page.click('#btnPfxExGo');
        await page.waitForFunction(() => /No certificate|Only the connection/.test(document.getElementById('pfxExError').textContent));
        check(await page.evaluate(() => document.getElementById('dlgPfxExport').open && !document.getElementById('pfxExPw').value), `${label}: .pfx export says why it can't (not the connection's certificate) and clears the passwords`);
        await page.keyboard.press('Escape');
        await page.fill('#fThumb', thumbWas);

        // An app added through the editor, then Batch edit and Add groups on it.
        await page.click('#tabApps');
        await page.evaluate(() => localStorage.setItem('addLastSrc', 'installer'));   // as after adding an installer
        await page.click('#btnAddApp');
        await page.waitForSelector('#dlgAdd[open]');
        check(await page.isVisible('#aiDrop') && await page.textContent('#btnAddGo') === 'Add installer', `${label}: Add apps opens on the kind added last time`);
        await page.evaluate(() => localStorage.removeItem('addLastSrc'));
        await page.click('#btnAddBlank');
        await page.waitForSelector('#dlgApp[open]');
        await page.fill('#aName', testApp);
        await page.fill('#aWinget', 'Vendor.ZZUiTest');
        await page.click('#btnFindWinget');
        await page.waitForSelector('#dlgWinget[open]');
        await page.fill('#wgQuery', 'zz-ui-test');
        await page.click('#btnWgSearch');
        await page.waitForFunction(() => !/Asking winget/.test(document.getElementById('wgNote').textContent));
        await unnamed('the Winget search'); await a11y('the Winget search');
        await page.keyboard.press('Escape');
        check(await page.isVisible('#dlgApp[open]'), `${label}: closing the Winget search goes back to the editor`);
        check(await page.isChecked('#aManaged'), `${label}: a new Winget app has managed updates by default`);
        // 2.38.67: a Winget app has one control for it - Updates > Install with (no managed tick box beside it; on App since 2.80.55).
        await page.click('.edtab[data-i="0"]');
        await page.waitForSelector('#aMethodRow:not([hidden])', { timeout: 10000 });
        check(await page.evaluate(() => document.getElementById('aManagedRow').hidden && document.getElementById('aMethod').value === 'Managed' && !!document.getElementById('aVerRow').offsetParent), `${label}: Updates holds the version and one choice for how versions come (no managed tick box beside it)`);
        await page.selectOption('#aMethod', 'Winget');   // this one stays unmanaged: Release is checked below to be off, and to say why
        await page.waitForFunction(() => !document.getElementById('aManaged').checked, null, { timeout: 10000 });
        // Groups are chips: typed and Enter adds one, x takes it off again; return codes are rows.
        await page.click('.edtab[data-i="2"]');
        // A comma adds what's typed as it is (Enter takes a highlighted suggestion instead - when one comes up in time
        // depends on the machine, which made this step flaky); then wait for the chip, not a fixed time.
        await page.click('#gAvailableChips'); await page.keyboard.type('SG-ZZ-Chip'); await page.keyboard.press(',');
        await page.waitForSelector('#gAvailableBox .chip.tag .x', { timeout: 8000 }).catch(() => {});
        const chipAdded = (await page.inputValue('#gAvailable')).split('\n').includes('SG-ZZ-Chip');
        await page.click('#gAvailableBox .chip.tag .x');
        check(chipAdded && !(await page.inputValue('#gAvailable')).includes('SG-ZZ-Chip'), `${label}: a group is added as a chip and removed with its x`, await page.inputValue('#gAvailable'));
        // 2.59.0: a Winget app has its install, detection and requirements on one tab (Install & detection) - the rule made
        // for winget and the requirements as lines with Change; Change brings the requirements' fields.
        await page.click('.edtab[data-i="4"]');
        check(await page.evaluate(() => document.querySelector('.edtab[data-i="5"]').hidden && !document.querySelector('.edtab[data-i="6"]').hidden && document.querySelector('.edtab[data-i="4"]').textContent === 'Install & detection'
          && !document.getElementById('xType').offsetParent && /Made for winget/.test(document.querySelector('[data-sum="det"]').textContent) && !document.getElementById('xTime').offsetParent), `${label}: a Winget app's install and detection (made for winget) on one tab, the requirements on their own (2.80.55)`);
        await page.click('.edtab[data-i="6"]');
        check(await page.evaluate(() => !!document.getElementById('xTime').offsetParent && !!document.getElementById('xCodesRows').offsetParent), `${label}: the Requirements tab shows the requirements' fields`);
        await page.click('#xCodesRows > button');
        await page.fill('#xCodesRows .coderow:last-of-type input', '1707');
        check((await page.inputValue('#xCodes')).split('\n').includes('1707 = success'), `${label}: a return code is added as a row`, await page.inputValue('#xCodes'));
        await page.click('#btnSaveApp');
        await page.waitForSelector(`#gridBody tr[data-name="${testApp}"]`);
        check(!(await page.isVisible('#dlgApp[open]')), `${label}: the new app is saved and listed`);

        // 2.35.0: adding warns about a name already in the catalog; Add and send ends on a summary of what's ready.
        await page.click('#btnAddApp'); await page.waitForSelector('#dlgAdd[open]');
        await page.click('#atab-script');
        await page.waitForFunction(() => document.getElementById('asTemplate').options.length > 0);
        await page.fill('#asName', testApp);
        await page.waitForFunction(() => [...document.querySelectorAll('.namewarn')].some(x => x.offsetParent && /already an app called .* in the catalog/i.test(x.textContent)), null, { timeout: 5000 }).catch(() => {});
        check(await page.evaluate(() => [...document.querySelectorAll('.namewarn')].some(x => x.offsetParent && /already an app called .* in the catalog/i.test(x.textContent))), `${label}: Add apps warns that an app of that name is already in the catalog`);
        const sendApp = `ZZ UI Send ${label.replace(/\W+/g, '')} ${Date.now() % 100000}`;
        await page.fill('#asName', sendApp);
        // Not connected here: Add and send is there beside Add, off, and says why.
        check(await page.isVisible('#btnAddSend') && await page.isDisabled('#btnAddSend') && /connection/i.test(await page.getAttribute('#btnAddSend', 'title')), `${label}: Add and send is beside Add - off without a connection, saying so`);
        await page.click('#btnAddGo'); await page.waitForSelector(`#gridBody tr[data-name="${sendApp}"]`, { timeout: 20000 }).catch(() => {});
        check(await page.isVisible(`#gridBody tr[data-name="${sendApp}"]`), `${label}: a script app is added with Add`);
        // 2.36.0: the rest of Add and send - the summary, then Send - with Intune's answers stood in for here (sending
        // needs a connection and an upload to Intune): only the ready app is sent, with its groups; a warning shows, not blocks.
        await page.evaluate(([ready, notReady]) => {
          window.__realApi = api; window.__calls = [];
          api = async (path, body = {}) => {
            if (path === '/api/deploy-plan') return { ok: true, note: '', circular: [], apps: [
              { name: ready, ready: true, update: false, reason: '', deps: [], warnings: ['The App version is 1.0, the installer is 1.1.'] },
              { name: notReady, ready: false, update: false, reason: "No package (.intunewin) yet - build it with More > Package.", deps: [], warnings: [] }] };
            if (path === '/api/deploy-start') { window.__calls.push(body); return { ok: false, error: 'stood in for: not sent' }; }
            return window.__realApi(path, body);
          };
        }, [sendApp, testApp]);
        await page.evaluate(([a, b]) => showAddSummary([a, b]), [sendApp, testApp]);
        await page.waitForSelector('#dlgAddDone[open]', { timeout: 10000 }).catch(() => {});
        const sum = await page.evaluate(() => ({ text: document.getElementById('adDoneRows').textContent, send: document.getElementById('adDoneSend').textContent, off: document.getElementById('adDoneSend').disabled,
          buttons: [...document.querySelectorAll('#adDoneRows button')].map(b => b.textContent) }));
        check(/Ready - check/.test(sum.text) && /installer is 1\.1/.test(sum.text) && sum.buttons.includes('Build') && sum.send === 'Send the 1 ready' && !sum.off, `${label}: the summary - ready with a warning, Build for the one without a package, Send the 1 ready`, JSON.stringify(sum));
        await a11y('the Add and send summary'); await unnamed('the Add and send summary');
        await page.click('#adDoneSend');
        await page.waitForFunction(() => window.__calls.length > 0, null, { timeout: 15000 }).catch(() => {});
        const sent = await page.evaluate(() => window.__calls);
        check(sent.length === 1 && sent[0].name === sendApp && sent[0].sendGroups === true, `${label}: Send sends only the ready app, with its groups`, JSON.stringify(sent));
        // 2.64.0: the send runs as the corner card (not the Send dialog) - its app's step failed, the dialog never opened.
        await page.waitForFunction(() => document.querySelector('#runSteps li.failed'), null, { timeout: 15000 }).catch(() => {});
        const card = await page.evaluate(() => ({ dlg: document.getElementById('dlgDeploy').open, steps: [...document.querySelectorAll('#runSteps li')].map(l => l.className + ':' + l.textContent) }));
        check(!card.dlg && card.steps.length === 1 && /failed/.test(card.steps[0]), `${label}: Add and send runs as the corner card, a step per app`, JSON.stringify(card));
        await page.evaluate(() => { api = window.__realApi; });
        await page.waitForFunction(() => !runFlowNow, null, { timeout: 10000 }).catch(() => {});
        await page.evaluate(() => document.getElementById('dlgRun').close());
        // 2.64.1: Stop after this one - the running step ends, the rest is not run; an action started meanwhile waits for the flow.
        const stopRes = await page.evaluate(async () => {
          let release; const gate = new Promise(r => { release = r; }); const ran = [];
          const steps = ['A', 'B', 'C'].map(n => ({ label: n, keepGoing: true, run: async () => { ran.push(n); if (n === 'A') await gate; return { ok: true }; } }));
          const flow = runFlow('Stop test', steps, { stoppable: true });
          await new Promise(r => setTimeout(r, 300));
          const shown = !document.getElementById('btnRunStop').hidden;
          document.getElementById('btnRunStop').click();
          // A job started now (not a step of the flow) waits until the flow is over.
          let jobStartedDuring = null; const realApi = api;
          api = async (path, body) => { if (path === '/api/x-wait-test') { jobStartedDuring = !!runFlowNow; return { ok: false, error: 'stood in' }; } return realApi(path, body); };
          const waiting = runJob({}, null, { path: '/api/x-wait-test', wait: true, waitNote: false });
          await new Promise(r => setTimeout(r, 300));
          release(); await flow; await waiting; api = realApi;
          const states = [...document.querySelectorAll('#runSteps li')].map(l => l.className);
          document.getElementById('dlgRun').close();
          return { shown, ran, states, jobStartedDuring, chipHidden: document.getElementById('jobChip').hidden };
        });
        check(stopRes.shown && stopRes.ran.join() === 'A' && stopRes.states.join() === 'done,notrun,notrun' && stopRes.jobStartedDuring === false && stopRes.chipHidden, `${label}: Stop after this one ends the flow after the running step; an action started meanwhile waits for the flow; Working... goes once it is over`, JSON.stringify(stopRes));
        // 2.37.0: Updates > Get new installers - every watched app with a newer version on winget, fetched one after another
        // (winget and the download stood in for here), each with its next step.
        await page.evaluate(n => {
          window.__realApi = api; window.__fetched = [];
          api = async (path, body = {}) => {
            if (path === '/api/checks-winget') return { ok: true, areas: [], names: [], findings: [] };
            if (path === '/api/watch-fetch') { window.__fetched.push(body.name); return { ok: true, version: '9.9', file: 'Install.ps1', managed: false }; }
            const r = await window.__realApi(path, body);
            if (path === '/api/catalog' && r.ok) for (const a of r.apps) if (a.name === n) Object.assign(a, { watchWinget: 'ZZ.Watched', wingetVersion: '9.9', newerOnWinget: true });
            return r;
          };
        }, sendApp);
        await page.evaluate(() => document.getElementById('btnUpdWatched').click());
        await page.waitForSelector('#dlgWatched[open]', { timeout: 10000 }).catch(() => {});
        check(await page.evaluate(n => [...document.querySelectorAll('#wtRows tr')].some(r => r.textContent.includes(n) && /→ 9\.9/.test(r.textContent)), sendApp), `${label}: Get new installers lists each watched app with a newer version on winget`);
        await a11y('Get new installers'); await unnamed('Get new installers');
        await page.click('#wtGo');
        await page.waitForFunction(() => /9\.9 in its folder/.test(document.getElementById('wtRows').textContent), null, { timeout: 10000 }).catch(() => {});
        check(await page.evaluate(n => window.__fetched.includes(n) && [...document.querySelectorAll('#wtRows button')].some(b => b.textContent === 'Open'), sendApp), `${label}: ... gets each, then offers its next step`);
        await page.evaluate(() => { api = window.__realApi; document.getElementById('dlgWatched').close(); });
        await page.waitForFunction(() => !document.getElementById('dlgRun')?.open, null, { timeout: 20000 }).catch(() => {});
        // 2.38.56: Working... goes to where the running step writes - the Checks page with its log open, not the empty tray.
        const chipGo = await page.evaluate(() => {
          const was = jobLogId, chip = document.getElementById('jobChip'); jobLogId = 'checkLog'; chip.hidden = false;
          chip.click();
          // 2.48.3: the log is open everywhere - the chip only brings its page up.
          const r = document.body.dataset.view === 'checks' && !document.getElementById('dlgRun').open;
          jobLogId = was; chip.hidden = true; showView('apps'); return r;
        });
        check(chipGo, `${label}: Working... shows the running step's own log (Checks), not the empty run tray`);
        // 2.38.62: Reload starts from nothing ticked.
        await page.evaluate(n => { selected.clear(); selected.add(n); renderApps(); updateActions(); }, testApp);
        const hadTick = await page.evaluate(() => selected.size);
        await page.click('#btnAppsReload');
        await page.waitForFunction(() => !document.getElementById('btnAppsReload').disabled, null, { timeout: 15000 }).catch(() => {});
        check(hadTick === 1 && await page.evaluate(() => selected.size === 0 && !document.querySelector('#gridBody input:checked')), `${label}: Reload unticks the ticked apps`, String(hadTick));
        // Duplicate app: a copy to start from, under a new name.
        await page.evaluate(n => { selected.clear(); selected.add(n); renderApps(); updateActions(); }, testApp);
        await page.evaluate(n => api('/api/app-duplicate', { name: n, newName: n + ' (2)' }).then(() => loadApps()), testApp);
        check(await page.isVisible(`#gridBody tr[data-name="${testApp} (2)"]`), `${label}: Duplicate app makes a copy under a new name`);
        await page.evaluate(([a, b]) => Promise.all([api('/api/app-remove', { name: a + ' (2)' }), api('/api/app-remove', { name: b })]).then(() => loadApps()), [testApp, sendApp]);
        // 2.80.79: no side panel - a click on an app opens its page; Ctrl+click selects (the checkboxes too), nothing opens.
        {
          await page.evaluate(() => { selected.clear(); renderApps(); });
          await page.evaluate(n => document.querySelector(`#gridBody tr[data-name="${n}"]`).dispatchEvent(new MouseEvent('click', { bubbles: true })), testApp);
          await page.waitForFunction(() => !document.getElementById('viewApp').hidden, null, { timeout: 10000 }).catch(() => {});
          const opened = await page.evaluate(n => !$('viewApp').hidden && apName === n && !document.getElementById('appPanel'), testApp);
          await page.evaluate(() => { showView('apps'); selected.clear(); renderApps(); }); await page.waitForTimeout(300);
          await page.evaluate(n => document.querySelector(`#gridBody tr[data-name="${n}"]`).dispatchEvent(new MouseEvent('click', { bubbles: true, ctrlKey: true })), testApp); await page.waitForTimeout(300);
          const ctrl = await page.evaluate(n => $('viewApp').hidden && selected.size === 1 && selected.has(n), testApp);
          await page.evaluate(() => { selected.clear(); renderApps(); });
          check(opened && ctrl, `${label}: a click on an app opens its page (no side panel); Ctrl+click only selects it`, JSON.stringify({ opened, ctrl }));
        }
        // 2.80.41: Add apps > More sources - the other ways in, listed; the add button off there. The panel shows
        // the app's own Checks findings with their way to Checks.
        {
          const am = await page.evaluate(async n => { openAdd(); showAddSrc('more'); const r = { items: document.querySelectorAll('#amList li').length, shown: !$('asec-more').hidden, addOff: $('btnAddGo').disabled };
            $('dlgAdd').close();
            const keep = findings; findings = [{ app: n, area: 'Assignments', problem: 'Required for - catalog: A | Intune: B' }]; openAppPage(n, 'overview');
            await new Promise(res => setTimeout(res, 1500));
            r.panel = !!document.querySelector('#apBody .pchecks') && /Checks found 1 thing/.test(document.querySelector('#apBody .pchecks').textContent);
            findings = keep; showView('apps'); return r; }, testApp);
          check(am.items === 3 && am.shown && am.addOff && am.panel, `${label}: Add apps lists the other ways in (Intune, devices, suggestions); an app's page shows its own Checks findings`, JSON.stringify(am));
        }
        // 2.80.44: Home's Needs attention - the rows' main buttons one width (the test before only looked at dialogs).
      {
        const hw = await page.evaluate(async () => { showView('home');
          // Until its rows are there (CI's slower run had none after 1.5 s), at most 10 s.
          for (let i = 0; i < 50 && [...document.querySelectorAll('#homeList li.att')].filter(li => li.offsetParent && li.querySelector(':scope > .btn, :scope > .attacts > .btn')).length < 2; i++) await new Promise(r => setTimeout(r, 200));
          await new Promise(r => setTimeout(r, 300)); await new Promise(r => requestAnimationFrame(() => requestAnimationFrame(r)));
          const rows = [...document.querySelectorAll('#homeList li.att')].filter(li => li.offsetParent);
          const btns = rows.flatMap(li => [...li.querySelectorAll(':scope > .btn, :scope > .attacts > .btn')].filter(b => !b.matches('.ackbtn, .iconbtn') && b.offsetParent));
          return { rows: rows.filter(li => li.querySelector(':scope > .btn, :scope > .attacts > .btn')).length, w: btns.map(b => Math.round(b.getBoundingClientRect().width)) }; });
        // Not passed by finding none (review): rows with buttons there, so at least two buttons to compare.
        check(hw.rows >= 2 && hw.w.length >= 2 && Math.max(...hw.w) - Math.min(...hw.w) <= 1, `${label}: Home's Needs attention buttons are one width`, JSON.stringify(hw));
        await page.evaluate(() => showView('apps'));
      }
      // 2.80.46: Update scripts for several apps - one dialog, ‹ › and the arrow keys from one to the next, a tick each,
      // Update all puts in the ticked ones (and only those).
      {
        const sd = await page.evaluate(async () => {
          const sleep = ms => new Promise(res => setTimeout(res, ms));
          const keepApps = apps, realApi = api, realLoad = loadApps, put = [], read = [];
          apps = [...apps, ...['ZZ S1', 'ZZ S2', 'ZZ S3'].map(n => ({ name: n, starterUpdate: true, starterEdited: false, hasAppId: false, groups: [] }))];
          api = async (u, b) => u === '/api/starter-diff' ? (read.push(b.name), { ok: true, files: [{ file: 'Install.ps1', same: false, added: 1, removed: 0, rows: [{ op: '+', new: 1, text: `# ${b.name}` }] }] })
            : u === '/api/starter-update' ? (put.push(b.name), { ok: true }) : realApi(u, b);
          loadApps = async () => {};
          const r = {};
          try {
            const run = updateStarterScriptsAll(['ZZ S1', 'ZZ S2', 'ZZ S3']); await sleep(300);
            r.first = document.querySelector('#sdNav .sdwhere').textContent; r.go = $('sdGo').textContent;
            $('dlgStarterDiff').dispatchEvent(new KeyboardEvent('keydown', { key: 'ArrowRight', bubbles: true })); await sleep(200);
            r.second = document.querySelector('#sdNav .sdwhere').textContent; r.diff = $('sdFiles').textContent.includes('# ZZ S2');
            $('sdKeep').click(); await sleep(50); r.goAfter = $('sdGo').textContent;
            document.querySelector('#sdNav button[aria-label="Previous app"]').click(); await sleep(150); r.back = document.querySelector('#sdNav .sdwhere').textContent;
            $('sdGo').click(); await run; r.put = put.join('|'); r.read = read.join('|'); r.navGone = !$('sdNav') && $('sdGo').textContent === 'Update scripts';
          } finally { api = realApi; loadApps = realLoad; apps = keepApps; renderApps(); }
          return r;
        });
        check(/^1 of 3: ZZ S1/.test(sd.first) && sd.go === 'Update all (3)' && /^2 of 3: ZZ S2/.test(sd.second) && sd.diff && sd.goAfter === 'Update 2 of 3' && /^1 of 3/.test(sd.back) && sd.put === 'ZZ S1|ZZ S3' && sd.read === 'ZZ S1|ZZ S2' && sd.navGone,
          `${label}: Update scripts for several apps - one dialog, the arrows go from one to the next, the ticked ones are put in together`, JSON.stringify(sd));
      }
      // 2.80.87: Home's Update them for removal apps - the new script put in, then only those in Intune are built and sent, once asked.
      {
        const ru = await page.evaluate(async () => {
          const sleep = ms => new Promise(res => setTimeout(res, ms));
          const realApi = api, realLoad = loadApps, realBuild = buildSendNamed, sent = [], calls = [];
          api = async (u, b) => u === '/api/removal-update' ? (calls.push(u), { ok: true, apps: [{ name: 'Remove ZZ A', hasAppId: true }, { name: 'Remove ZZ B', hasAppId: false }] }) : realApi(u, b);
          loadApps = async () => {}; buildSendNamed = n => sent.push(n);
          try {
            const run = updateRemovalScripts(); await sleep(300);
            const dlg = document.querySelector('dialog[open]'); const text = dlg ? dlg.textContent : '';
            const before = sent.length; [...dlg.querySelectorAll('button')].find(x => x.textContent === 'Build and send').click(); await run;
            return { text, before, sent: sent.join('|'), calls: calls.length };
          } finally { api = realApi; loadApps = realLoad; buildSendNamed = realBuild; }
        });
        check(ru.calls === 1 && ru.before === 0 && ru.sent === 'Remove ZZ A' && /Remove ZZ A, Remove ZZ B/.test(ru.text), `${label}: removal apps' new script (2.80.87) - put in, those in Intune sent once asked`, JSON.stringify(ru));
      }
      // 2.80.47: the editor's detection script in the code editor's colours (still typed in); a set-up app's Overview
      // says its rollout round, and Apply again on all PCs asks, raises the round (the server) and builds and sends it.
      {
        const dc = await page.evaluate(async () => {
          const sleep = ms => new Promise(res => setTimeout(res, ms));
          // 2.80.53: a plain field again, as the install and uninstall commands - its colours are in the code editor.
          const ta = $('xScript');
          ta.value = "$exe = 'C:\\x.exe'\nif (Test-Path -LiteralPath $exe) { exit 0 }";
          const r = { plain: !ta.closest('.hlbox') && !document.querySelector('pre.hl:not(#seHl)') && getComputedStyle(ta).color !== 'rgba(0, 0, 0, 0)', same: getComputedStyle(ta).fontFamily === getComputedStyle($('mInstallCommand')).fontFamily };
          const keepApps = apps, realApi = api, realBs = buildSendNamed, calls = [];
          apps = [...apps, { name: 'ZZ Setup', hasAppId: true, rolloutRound: 2, groups: [], requiredFor: [], availableFor: [], uninstallFor: [], excludeFor: [] }];
          api = async (u, b) => { if (u === '/api/setup-reapply') { calls.push(u + ':' + b.name); return { ok: true, round: 3 }; } if (u === '/api/app-get') return { ok: true, app: {} }; return realApi(u, b); };
          buildSendNamed = n => calls.push('build:' + n);
          try {
            openAppPage('ZZ Setup', 'overview'); await sleep(1200);
            const row = [...document.querySelectorAll('#apBody .kv')].find(k => /Rollout/.test(k.querySelector('.k')?.textContent || ''));
            r.round = row ? /Round 2/.test(row.textContent) : false;
            const btn = row && [...row.querySelectorAll('button')].find(b => /Apply again on all PCs/.test(b.textContent));
            if (btn) { btn.click(); await sleep(200); r.ask = /round 3/.test($('dlgAsk').textContent); $('askOk').click(); await sleep(300); }
            r.calls = calls.join('|');
          } finally { api = realApi; buildSendNamed = realBs; apps = keepApps; selected.clear(); showView('apps'); renderApps(); }
          return r;
        });
        check(dc.plain && dc.same && dc.round && dc.ask && dc.calls === '/api/setup-reapply:ZZ Setup|build:ZZ Setup',
          `${label}: the detection script in colour; a set-up app's rollout round, and Apply again on all PCs raises it and builds and sends`, JSON.stringify(dc));
      }
      // Review of 2.80.47: an app whose updates aren't managed (any more) keeps Roll back and Delete old versions in its
      // Versions - they were More menu entries whatever its managed updates.
      {
        const rv2 = await page.evaluate(async () => {
          const sleep = ms => new Promise(res => setTimeout(res, ms));
          const keepApps = apps, realApi = api;
          apps = [...apps, { name: 'ZZ Old', hasAppId: true, managed: false, wingetId: 'ZZ.Old', previousVersions: ['1.0', '1.5'], groups: [], requiredFor: [], availableFor: [], uninstallFor: [], excludeFor: [] }];
          api = async (u, b) => u === '/api/release-info' ? { ok: true, managed: false } : u === '/api/app-get' ? { ok: true, app: {} } : realApi(u, b);
          try {
            openVersionsTab('ZZ Old'); await sleep(1500);
            return [...document.querySelectorAll('#apBody .vrollout button')].map(b => b.textContent).join('|');
          } finally { api = realApi; apps = keepApps; selected.clear(); showView('apps'); renderApps(); }
        });
        check(/Roll back/.test(rv2) && /Delete old versions/.test(rv2) && /Turn on managed updates/.test(rv2), `${label}: an app without managed updates keeps Roll back and Delete old versions in its Versions`, rv2);
      }
      // 2.80.48: Send settings only with a package changed and not sent yet asks first - with its package (built and sent)
      // or the settings only; an unchanged package asks as before. After a save, the toast's button says Build and send now
      // when the package goes along.
      {
        const sp = await page.evaluate(async () => {
          const sleep = ms => new Promise(res => setTimeout(res, ms));
          const keepApps = apps, realQ = queueSend, realSwp = sendWithPackage, realApi = api, realLoad = loadApps, calls = [];
          apps = [...apps, { name: 'ZZ Pkg', hasAppId: true, wingetId: '', packageStale: true, unsent: 'settings', groups: [] }, { name: 'ZZ Plain', hasAppId: true, wingetId: '', groups: [] }];
          queueSend = (kind, names) => calls.push(kind + ':' + names.join(','));
          sendWithPackage = n => calls.push('pkg:' + n);
          const answer = async (pick) => { await sleep(150); const t = $('askTitle').textContent, alt = !$('askAlt').hidden ? $('askAlt').textContent : ''; (pick === 'alt' ? $('askAlt') : $('askOk')).click(); return { t, alt }; };
          const r = {};
          try {
            let a = answer('ok'); await pushSettings(['ZZ Pkg', 'ZZ Plain']); r.withPkg = await a; r.callsOk = calls.splice(0).join('|');
            a = answer('alt'); await pushSettings(['ZZ Pkg']); r.alt = await a; await sleep(100); r.secondAsk = !!document.querySelector('#dlgAsk[open]'); r.callsAlt = calls.splice(0).join('|');
            a = answer('ok'); await pushSettings(['ZZ Plain']); r.plain = await a; r.callsPlain = calls.splice(0).join('|');
            // The toast after a save.
            api = async (u, b) => u === '/api/app-save' ? { ok: true, name: 'ZZ Pkg' } : realApi(u, b);
            loadApps = async () => {};
            openEditor(keepApps[0].name); await sleep(600);
            await saveAppForm({}); await sleep(200);
            r.toast = $('toast').textContent;
          } finally { queueSend = realQ; sendWithPackage = realSwp; api = realApi; loadApps = realLoad; apps = keepApps; if ($('dlgApp').open) $('dlgApp').close(); renderApps(); }
          return r;
        });
        check(/with its package/i.test(sp.withPkg.t) && sp.withPkg.alt === 'Settings only' && sp.callsOk === 'pkg:ZZ Pkg|settings:ZZ Plain'
          && sp.callsAlt === 'settings:ZZ Pkg' && !sp.secondAsk && !/package/i.test(sp.plain.t) && sp.callsPlain === 'settings:ZZ Plain' && /Build and send now/.test(sp.toast),
          `${label}: Send settings only asks first when the package changed (with it, or settings only); otherwise as before; the save toast says Build and send now`, JSON.stringify(sp));
      }
      // 2.80.48: Send all reviews what goes, app by app (as Update scripts): the arrows go from one to the next, the catalog
      // on the left and what Intune has on the right, a new package said; the ticked ones are sent.
      {
        const sr = await page.evaluate(async () => {
          const sleep = ms => new Promise(res => setTimeout(res, ms));
          const keepApps = apps, realApi = api, realFlow = runFlow, flows = [];
          apps = [...apps, { name: 'ZZ S A', hasAppId: true, wingetId: 'ZZ.A', unsent: 'settings', groups: [] }, { name: 'ZZ S B', hasAppId: true, wingetId: 'ZZ.B', unsent: 'groups', groups: [] }, { name: 'ZZ S C', hasAppId: true, wingetId: 'ZZ.C', unsent: 'settings', groups: [] }];
          api = async (u, b) => u === '/api/unsent-diff' ? { ok: true, rows: [{ field: 'Developer', sent: '', now: 'Maker of ' + b.name }] } : realApi(u, b);
          runFlow = (title, steps) => flows.push(title + ':' + steps.length);
          const r = {};
          try {
            const run = sendAllPending(['ZZ S A', 'ZZ S B', 'ZZ S C']); await sleep(300);
            // 2.80.49: the arrows side by side before the name - in the same place for every app - each arrow in its button's middle.
            const spots = () => ['srPrev', 'srNext'].map(id => { const b = $(id).getBoundingClientRect(), g = $(id).querySelector('svg').getBoundingClientRect(); return { x: Math.round(b.x), off: Math.max(Math.abs((g.x + g.width / 2) - (b.x + b.width / 2)), Math.abs((g.y + g.height / 2) - (b.y + b.height / 2))) }; });
            r.spots1 = spots();
            r.where = $('srWhere').textContent; r.head = [...document.querySelectorAll('#srBody th')].map(t => t.textContent).join('|'); r.cell = (document.querySelector('#srBody tbody td:nth-child(2)') || {}).textContent; r.go = $('srGo').textContent;
            $('dlgSendReview').dispatchEvent(new KeyboardEvent('keydown', { key: 'ArrowRight', bubbles: true })); await sleep(200);
            r.second = $('srWhere').textContent; r.spots2 = spots(); $('srKeep').click(); await sleep(50); r.goAfter = $('srGo').textContent;
            $('srGo').click(); await run; r.flows = flows.join('|');
            // Closed (Esc, Cancel): nothing is sent.
            const run2 = sendAllPending(['ZZ S A']); await sleep(300); r.one = $('srGo').textContent; $('dlgSendReview').close(); await run2; r.cancelled = flows.length === 1;
          } finally { api = realApi; runFlow = realFlow; apps = keepApps; renderApps(); }
          return r;
        });
        check(/^1 of 3: ZZ S A/.test(sr.where) && sr.head === 'Field|Catalog now|Intune has (last sent)' && sr.cell === 'Maker of ZZ S A' && sr.go === 'Send all (3)' && /^2 of 3: ZZ S B/.test(sr.second) && sr.goAfter === 'Send 2 of 3' && sr.flows === 'Send all waiting: 2 apps:1' && sr.one === 'Send' && sr.cancelled
          && sr.spots1 && JSON.stringify(sr.spots1.map(x => x.x)) === JSON.stringify(sr.spots2.map(x => x.x)) && sr.spots1.every(x => x.off <= 1),
          `${label}: Send all reviews what goes app by app - the catalog left, Intune right, the arrows (in one place, centred), a tick each; the ticked ones are sent`, JSON.stringify(sr));
      }
      // Review of 2.80.44: the panel's group boxes (the shared chip component, saved at once) - ids of their own, Backspace
      // doesn't take a group off, saves one after the other, a failed save puts the box back.
      {
        const pg = await page.evaluate(async n => {
          openAppPage(n, 'overview');
          await new Promise(r => setTimeout(r, 1500));
          const boxes = [...document.querySelectorAll('#apBody .gedit')];
          const ids = [...document.querySelectorAll('[id]')].map(e => e.id), dup = [...new Set(ids.filter((x, i) => ids.indexOf(x) !== i))];
          const r = { boxes: boxes.length, dup };
          const box = boxes[0]; if (!box) return r;
          const inp = box.querySelector('input.chipinput'), ta = box.querySelector('textarea'), before = ta.value;
          const realApi = api, realLoad = loadApps, calls = [];
          api = async (u, b) => { if (u === '/api/app-quick') { calls.push((b.add ? '+' : '-') + (b.add || b.remove)); await new Promise(res => setTimeout(res, 120)); return b.add === 'ZZ Fail' ? { ok: false, error: 'test failure' } : { ok: true }; } return realApi(u, b); };
          loadApps = async () => {};
          try {
            inp.value = ''; inp.dispatchEvent(new KeyboardEvent('keydown', { key: 'Backspace', bubbles: true, cancelable: true }));
            r.bsKept = ta.value === before;
            inp._addChip('ZZ One'); inp._addChip('ZZ Two');
            await new Promise(res => setTimeout(res, 600));
            [...box.querySelectorAll('.chip')].find(c => c.textContent.includes('ZZ One')).querySelector('button.x').click();
            await new Promise(res => setTimeout(res, 400));
            inp._addChip('ZZ Fail');
            await new Promise(res => setTimeout(res, 500));
            r.calls = calls.join(',');
            r.reverted = !ta.value.includes('ZZ Fail') && ta.value.includes('ZZ Two') && !ta.value.includes('ZZ One');
          } finally { api = realApi; loadApps = realLoad; }
          await loadApps(); return r;
        }, testApp);
        await page.evaluate(() => showView('apps'));
        check(pg.boxes >= 1 && !pg.dup.length && pg.bsKept && pg.calls === '+ZZ One,+ZZ Two,-ZZ One,+ZZ Fail' && pg.reverted, `${label}: the panel's group boxes - unique ids, no Backspace removal, saves in order, a failed save puts the box back`, JSON.stringify(pg));
      }
      // 2.80.42: one word for one thing - the names the pages and steps have now, not older ones (in the page and the
        // scripts' texts; comments left out).
        {
          const words = await page.evaluate(async () => {
            const files = ['index.html', ...[...document.scripts].map(x => x.getAttribute('src')).filter(Boolean)];
            const old = [/(?<!\/\^)\bPush(ed|ing)? (to Intune|settings|their groups|the apps)\b/i, /\bUpdates page\b/, /Settings (>|&gt;) (Updates|Automation|About|Diagnostics)\b/, /Packaging (&|&amp;) folders/, /\bBy device\.\.\./, /\bRecent changes\b(?! \(with Undo\))/];
            const hits = [];
            for (const f of files) {
              let t = await (await fetch(f)).text();
              t = t.replace(/<!--[\s\S]*?-->/g, '').replace(/\/\*[\s\S]*?\*\//g, '').split('\n').map(l => l.replace(/(^|[^:'"`\\])\/\/.*$/, '$1')).join('\n');
              for (const re of old) { const m = re.exec(t); if (m) hits.push(`${f}: "${m[0]}"`); }
            }
            return hits;
          });
          check(!words.length, `${label}: the texts use today's names (Releases, Send, Help & diagnostics ...) - no older ones`, words.join(' | '));
        }
        // 2.80.42: every dialog the same way round - at its foot Cancel / Close before the main step, the main step (blue) last,
        // a step that deletes, retires or withdraws red.
        {
          const order = await page.evaluate(() => {
            const bad = [];
            for (const d of document.querySelectorAll('dialog')) {
              const acts = [...d.querySelectorAll('.actions')].pop(); if (!acts) continue;
              const bs = [...acts.querySelectorAll(':scope > .btn')];
              const pi = bs.findIndex(b => b.classList.contains('primary'));
              const ci = bs.findIndex(b => b.hasAttribute('data-close') || /^(Cancel|Close)$/.test(b.textContent.trim()));
              if (pi >= 0 && pi !== bs.length - 1) bad.push(`${d.id}: the main step isn't last`);
              if (pi >= 0 && ci > pi) bad.push(`${d.id}: Cancel/Close after the main step`);
              for (const b of d.querySelectorAll('.btn')) if (/^(Delete|Retire|Withdraw)\b/.test(b.textContent.trim()) && !b.classList.contains('danger') && !b.classList.contains('dangerous')) bad.push(`${d.id}: "${b.textContent.trim()}" isn't red`);
            }
            return bad;
          });
          check(!order.length, `${label}: every dialog has Cancel/Close first, the main step last, and deleting steps in red`, order.join(' | '));
        }
        // Sweep 2.80.41: Releases read - its rings kept (a comment once swallowed the line that keeps them).
        {
          const rr = await page.evaluate(async () => {
            const keep = api, kr = updRows, kg = updRingGroups, kn = updRings, kt = updLoadedAt;
            api = (path, body) => path === '/api/updates-overview' ? Promise.resolve({ ok: true, rows: [], rings: [{ name: 'Pilot', groups: ['SG-Pilot'] }, { name: 'Ring 1', groups: ['SG-R1'] }], summary: { managed: 0, inPilot: 0, ready: 0, held: 0, available: 0, onCurrentPercent: null, devices: 0, olderDevices: 0 }, connected: false, at: '' }) : keep(path, body);
            try { updLoadedAt = 0; await loadUpdates(true); return { rings: (updRings || []).join('|'), groups: updRingGroups.flat().join('|') }; }
            finally { api = keep; updRows = kr; updRingGroups = kg; updRings = kn; updLoadedAt = kt; }
          });
          check(rr.rings === 'Pilot|Ring 1' && rr.groups === 'SG-Pilot|SG-R1', `${label}: Releases keeps its release rings when it is read`, JSON.stringify(rr));
        }
        // 2.80.41: one width per button group in a dialog - the row buttons of Reports, Remove and More sources, and the
        // buttons at a dialog's foot (Add apps).
        {
          const eq = await page.evaluate(async n => {
            const frame = () => new Promise(r => requestAnimationFrame(() => requestAnimationFrame(r)));
            const widths = sel => [...document.querySelectorAll(sel)].filter(b => b.offsetParent !== null).map(b => Math.round(b.getBoundingClientRect().width));
            const same = w => w.length > 1 && Math.max(...w) - Math.min(...w) <= 1;
            // Settled (CI): a font that comes in after the dialog opened grows a button, and the group is measured again -
            // up to 1.5 s for that; a group that stays uneven still fails.
            const settled = async sel => { let w = widths(sel); for (let i = 0; i < 30 && !same(w); i++) { await frame(); await new Promise(r => setTimeout(r, 30)); w = widths(sel); } return w; };
            openReports(); await frame(); const rep = await settled('#reportsList li > .btn'); $('dlgReports').close();
            openRemoveWizard(n); await frame(); const rem = await settled('#chList li > .btn'); $('dlgChoose').close();
            openAdd(); await frame(); const foot = await settled('#dlgAdd .actions > .btn'); showAddSrc('more'); await frame(); const more = await settled('#amList li > .btn'); $('dlgAdd').close();
            return { rep, rem, more, foot, ok: [rep, rem, more, foot].every(same) };
          }, testApp);
          check(eq.ok, `${label}: the buttons of one group in a dialog are one width (Reports, Remove, More sources, Add apps' foot)`, JSON.stringify(eq));
        }
        // 2.80.40: Remove - every way to remove an app in one dialog; uninstall on chosen devices needs it in Intune.
        // 2.80.50: for several apps too - the only entry in the menu (Retire and the three others are gone from it).
        {
          const rw = await page.evaluate(async n => { const m = 'ZZ Remove Two'; await api('/api/app-save', { originalName: '', app: { appName: m, wingetId: '', appId: '', requiredFor: [], availableFor: [], uninstallFor: [], excludeFor: [] } }); await loadApps(); openRemoveWizard(n); const d = $('dlgChoose'), items = [...d.querySelectorAll('#chList li')];
            const r = { open: d.open, n: items.length, firstOff: items[0].querySelector('button').disabled, lastOn: !items[items.length - 1].querySelector('button').disabled, title: $('chTitle').textContent };
            d.close();
            openRemoveWizard([n, m]); const off = k => d.querySelector(`[data-choice="${k}"]`).disabled;
            r.many = { title: $('chTitle').textContent, uninstall: off('uninstall'), retire: off('retire'), remove: !off('remove'), deleteall: !off('deleteall'), why: d.querySelector('[data-choice="retire"]').title };
            d.close();
            selected.clear(); selected.add(n); openMenu(10, 10, false, false, true); const mb = document.querySelector('#appMenu [data-act="removewiz"]'); r.menuOn = !!mb && !mb.hidden && !mb.disabled;
            r.gone = ['retire', 'delete', 'deleteall', 'remove'].filter(k => document.querySelector(`#appMenu [data-act="${k}"]`));
            selected.add(m); openMenu(10, 10); const mb2 = document.querySelector('#appMenu [data-act="removewiz"]'); r.menuMany = !!mb2 && !mb2.hidden && !mb2.disabled; closeMenu(); selected.clear(); selected.add(n); await api('/api/app-remove', { name: m }); await loadApps(); return r; }, testApp);
          check(rw.open && rw.n === 5 && rw.firstOff && rw.lastOn && rw.menuOn && rw.menuMany && !rw.gone.length && /2 apps/.test(rw.many.title) && rw.many.uninstall && rw.many.retire && /One app at a time/.test(rw.many.why) && rw.many.remove && rw.many.deleteall, `${label}: Remove lists every way to remove an app; uninstalling on chosen devices waits until it is in Intune; the menu has only Remove..., for several apps too (one-app ways greyed with the reason)`, JSON.stringify(rw));
          await a11y('the Remove dialog').catch(() => {});
        }
        // 2.80.50: Send to Intune... - what is missing, the changes waiting, or everything / settings / assignments again;
        // the four send entries of the menu are one. An app not in Intune: only what sends it all is on.
        {
          const sc = await page.evaluate(n => { openSendChoice([n]); const d = $('dlgChoose'), on = k => { const b = d.querySelector(`[data-choice="${k}"]`); return b ? !b.disabled : null; };
            const r = { open: d.open, makeready: on('makeready'), changes: on('changes'), deploy: on('deploy'), settings: on('pushsettings'), groups: on('pushgroups'), why: (d.querySelector('[data-choice="pushsettings"]') || {}).title };
            d.close(); selected.clear(); selected.add(n); openMenu(10, 10, false, false, true);
            r.menu = !!document.querySelector('#appMenu [data-act="send"]') && !['deploy', 'pushsettings', 'pushgroups', 'makeready'].some(k => document.querySelector(`#appMenu [data-act="${k}"]`)); closeMenu(); return r; }, testApp);
          check(sc.open && sc.makeready && sc.changes === false && sc.deploy && sc.settings === false && sc.groups === false && /isn't in Intune yet/.test(sc.why || '') && sc.menu,
            `${label}: Send to Intune... is one entry with every way to send; for an app not in Intune only what sends it all is on, and says why`, JSON.stringify(sc));
          await a11y('Send to Intune...').catch(() => {});
          // Whole catalog: Export... and Import... (CSV or library), Fill in details from winget for the selection or all,
          // Every app at a glance; Catalog changes, Undo, Replace in all apps and the four file entries are gone from it.
          const cm = await page.evaluate(() => { const keys = [...document.querySelectorAll('#catalogMenu [data-cact]')].map(b => b.dataset.cact);
            const r = { keys }; catActions.export(); r.exp = [...document.querySelectorAll('#chList [data-choice]')].map(b => b.dataset.choice); $('dlgChoose').close();
            catActions.import(); r.imp = [...document.querySelectorAll('#chList [data-choice]')].map(b => b.dataset.choice); $('dlgChoose').close();
            const w = apps.find(a => a.wingetId && !isStoreId(a.wingetId)); r.w = !!w;
            if (w) { selected.clear(); selected.add(w.name); catActions.fillall(); r.fill = [...document.querySelectorAll('#chList [data-choice]')].map(b => b.dataset.choice); $('dlgChoose').close(); selected.clear(); }
            return r; });
          check(cm.keys.join() === 'tenantsetup,matrix,suggest,export,import,wingetcheck,fillall,retired,reload' && cm.exp.join() === 'csv,library' && cm.imp.join() === 'csv,library' && (!cm.w || cm.fill.join() === 'selected,all'),
            `${label}: Whole catalog is shorter - Export... and Import... choose CSV or library, Fill in details asks selected or all`, JSON.stringify(cm));
          // Every app at a glance: the grid and the install status are tabs of one another.
          const gl = await page.evaluate(async () => { await openMatrix(); const r = { mx: $('dlgMatrix').open, tabs: document.querySelectorAll('#dlgMatrix [data-glance], #dlgOverview [data-glance]').length, any: apps.some(a => a.hasAppId) && !!(state && state.configured), focus: document.activeElement && document.activeElement.id, ti: [...document.querySelectorAll('#dlgMatrix [data-glance]')].map(b => b.tabIndex).join() };
            document.querySelector('#dlgMatrix [data-glance="overview"]').click(); for (let i = 0; i < 50 && r.any && !$('dlgOverview').open; i++) await new Promise(z => setTimeout(z, 100));
            r.ov = $('dlgOverview').open; r.mxAfter = $('dlgMatrix').open;
            if (r.ov) { document.querySelector('#dlgOverview [data-glance="matrix"]').click(); for (let i = 0; i < 50 && !$('dlgMatrix').open; i++) await new Promise(z => setTimeout(z, 100)); r.back = $('dlgMatrix').open && !$('dlgOverview').open; }
            $('dlgMatrix').close(); $('dlgOverview').close();
            // Sweep 2.80.50: the grid failing to load leaves the install status open, not no window at all.
            if (r.any) { await openOverview(); const real = window.api; window.api = async (u, b) => u === '/api/assignment-matrix' ? { ok: false, error: 'test' } : real(u, b);
              try { document.querySelector('#dlgOverview [data-glance="matrix"]').click(); await new Promise(z => setTimeout(z, 400)); r.kept = $('dlgOverview').open; } finally { window.api = real; $('dlgOverview').close(); } }
            return r; });
          check(gl.mx && gl.tabs === 4 && gl.focus === 'mxApps' && gl.ti === '0,-1' && (gl.any ? gl.ov && !gl.mxAfter && gl.back && gl.kept : !gl.ov && gl.mxAfter), `${label}: Every app at a glance - Assignments and Install status are tabs; one goes to the other`, JSON.stringify(gl));
          // History of an app: every app's changes (with Undo) are in Activity - one click from there.
          const hl = await page.evaluate(async () => { $('dlgHistory').showModal(); $('btnHistAll').click(); await new Promise(z => setTimeout(z, 300)); const r = { hist: $('dlgHistory').open, act: $('dlgRecent').open }; $('dlgRecent').close(); return r; });
          check(!hl.hist && hl.act, `${label}: History goes on to every app's changes in Activity`, JSON.stringify(hl));
          // Sweep 2.80.50: the certificate list says when it can't be read (it stayed at "Reading..."); the palette's
          // catalog steps that need the connection say so without it.
          const ce = await page.evaluate(async () => { const real = window.api; window.api = async (u, b) => u === '/api/certs-all' ? { ok: false, error: 'Store not readable' } : real(u, b);
            try { $('dlgCertsLocal').showModal(); await loadCertsLocal(); return $('certsLocalRows').textContent; } finally { window.api = real; $('dlgCertsLocal').close(); } });
          const pg = await page.evaluate(() => { const was = state.configured; state.configured = false; try { catActions.overview(); catActions.tenantsetup(); return { ov: $('dlgOverview').open, ts: $('dlgTenantSetup').open }; } finally { state.configured = was; } });
          check(/Store not readable/.test(ce) && !/Reading/.test(ce) && !pg.ov && !pg.ts, `${label}: the certificate list shows why it couldn't be read; Install status and tenant set-up from the palette need the connection`, JSON.stringify({ ce, pg }));
        }
        // 2.80.39: on an app's page the editor fills the page; closed, it is its usual size again (elsewhere too).
        {
          const ed = await page.evaluate(async n => { openAppPage(n); await editOnPage(n); const d = $('dlgApp'), on = d.open && d.classList.contains('maxed');
            d.close(); await new Promise(r => setTimeout(r, 100)); const after = d.classList.contains('maxed'); showView('apps'); return { on, after }; }, testApp);
          check(ed.on && !ed.after, `${label}: the editor fills an app's page and is its usual size again once closed`, JSON.stringify(ed));
        }
        // 2.33.0: an app with no installer (one taken over from Intune) gets it uploaded right in the editor -
        // into its packages folder, the commands and detection rule filled in.
        const lobApp = `ZZ UI Installer ${label.replace(/\W+/g, '')}`, fakeSetup = join(tmpdir(), `zz-ui-setup-${Date.now()}.exe`);
        writeFileSync(fakeSetup, Buffer.concat([Buffer.from('MZ fake setup - Nullsoft Install System v3.09 '), Buffer.alloc(4000, 120)]));
        await page.evaluate(n => api('/api/app-save', { originalName: '', app: { appName: n, wingetId: '', appId: '', requiredFor: [], availableFor: [], uninstallFor: [], excludeFor: [] } }).then(() => loadApps()), lobApp);
        await page.evaluate(n => openEditor(n), lobApp); await page.waitForSelector('#dlgApp[open] #btnAppInstaller');
        await page.setInputFiles('#aInstallerFile', fakeSetup);
        await page.waitForSelector('#dlgPkgUp[open]', { timeout: 20000 }); await page.click('#puGo');
        await page.waitForFunction(() => /zz-ui-setup-\d+\.exe" \/S/.test(document.getElementById('mInstallCommand').value) && document.getElementById('xType').value === 'Script', null, { timeout: 20000 });
        check(true, `${label}: an installer uploaded in the editor fills in the commands and the detection rule`);
        await page.keyboard.press('Escape'); await page.waitForFunction(() => !document.getElementById('dlgApp').open);
        // 2.36.0: an own package watches winget for new versions - the field is there for it (not for a Winget app).
        await page.evaluate(n => openEditor(n), lobApp); await page.waitForSelector('#dlgApp[open]');
        check(await page.evaluate(() => !document.getElementById('aWatchRow').hidden && document.getElementById('aWingetRow').hidden && document.querySelector('.srcpick [data-src="own"]').getAttribute('aria-checked') === 'true'), `${label}: an own package can watch a winget package for new versions - and shows no Winget ID field (Installs from: its own installer)`);
        await page.keyboard.press('Escape'); await page.waitForFunction(() => !document.getElementById('dlgApp').open);
        await page.keyboard.press('Escape');
        await page.evaluate(n => api('/api/app-remove', { name: n }).then(() => loadApps()), lobApp); rmSync(fakeSetup, { force: true });
        // 2.38.21: Installs from > Microsoft 365 - its settings card, saved and shown as Microsoft 365 Apps in the list.
        const o365App = `ZZ UI Office ${label.replace(/\W+/g, '')}`;
        await page.evaluate(n => api('/api/app-save', { originalName: '', app: { appName: n, wingetId: '', appId: '', requiredFor: ['SG-ZZ-Office'], availableFor: [], uninstallFor: [], excludeFor: [] } }).then(() => loadApps()), o365App);
        await page.evaluate(n => openEditor(n), o365App); await page.waitForSelector('#dlgApp[open]');
        await page.click('.srcpick [data-src="office"]');
        check(await page.evaluate(() => !document.getElementById('aOfficeBox').hidden && document.getElementById('aWingetRow').hidden && document.getElementById('oChannel').value === 'monthlyEnterprise' && document.querySelector('[data-oapp="word"]').checked && !document.querySelector('[data-oapp="lync"]').checked), `${label}: Installs from Microsoft 365 shows its settings, with the defaults`);
        await unnamed('the Microsoft 365 settings'); await a11y('the Microsoft 365 settings');
        check(await page.evaluate(() => !!document.querySelector('#appMenu [data-act="send"], [role="menu"] [data-act="send"]')), `${label}: the app menu has Send to Intune (2.38.22)`);
        check(await page.evaluate(() => document.querySelector('.edtab[data-i="4"]').hidden && document.querySelector('.edtab[data-i="5"]').hidden && document.querySelector('.edtab[data-i="6"]').hidden && document.querySelector('.edtab[data-i="1"]').hidden && getComputedStyle(document.getElementById('mAppVersion').closest('label')).display === 'none'), `${label}: Microsoft 365 Apps - no Install, Detection or Requirements tab and no App version (2.38.22)`); await page.$eval('#aOfficeBox', e => e.scrollIntoView({ block: 'center' })); await shot('editor-office');
        await page.selectOption('#oChannel', 'current'); await page.uncheck('[data-oapp="teams"]');
        await page.click('#btnSaveApp'); await page.waitForFunction(() => !document.getElementById('dlgApp').open, null, { timeout: 15000 });
        // The dialog closes before the list is read again - wait for the row as it is now.
        await page.waitForFunction(n => { const a = apps.find(x => x.name === n); return !!(a && a.office); }, o365App, { timeout: 15000 }).catch(() => {});
        const o365Row = await page.evaluate(n => { const a = apps.find(x => x.name === n); return a && { office: a.office, text: a.officeText, src: document.querySelector(`#gridBody tr[data-name="${n}"] td.src`)?.textContent }; }, o365App);
        check(!!(o365Row && o365Row.office && o365Row.office.channel === 'current' && o365Row.office.excluded.includes('teams') && o365Row.src === 'Microsoft 365 Apps'), `${label}: Microsoft 365 Apps saved with its settings and shown as such in the list`, JSON.stringify(o365Row));
        await page.evaluate(n => api('/api/app-remove', { name: n }).then(() => loadApps()), o365App);
        // 2.38.24: Add apps > Microsoft 365 - the tab and its usual settings, ready to add.
        await page.evaluate(() => openAdd('office')); await page.waitForSelector('#dlgAdd[open] #asec-office:not([hidden])');
        check(await page.evaluate(() => document.getElementById('aoChannel').value === 'monthlyEnterprise' && document.querySelector('[data-aoapp="word"]').checked && !document.querySelector('[data-aoprod="visio"]').checked && !document.querySelector('[data-aoapp="visio"]') && !document.getElementById('btnAddGo').disabled), `${label}: Add apps > Microsoft 365 starts with the usual settings, ready to add`);
        await unnamed('Add apps > Microsoft 365'); await a11y('Add apps > Microsoft 365'); await shot('add-office');
        await page.keyboard.press('Escape'); await page.waitForFunction(() => !document.getElementById('dlgAdd').open);
        // 2.34.0: a whole folder for an app - reviewed (the setup file in a subfolder suggested), all of it in its
        // packages folder, listed file by file; a file deleted from the list.
        const folderApp = `ZZ UI Folder ${label.replace(/\W+/g, '')}`, dir = mkdtempSync(join(tmpdir(), 'zz-ui-folder-'));
        mkdirSync(join(dir, 'Setup')); writeFileSync(join(dir, 'Setup', 'zz-folder-setup.exe'), Buffer.concat([Buffer.from('MZ fake setup - Nullsoft Install System v3.09 '), Buffer.alloc(4000, 120)]));
        writeFileSync(join(dir, 'Setup', 'config.xml'), '<cfg/>'); writeFileSync(join(dir, 'readme.txt'), 'hi');
        await page.evaluate(n => api('/api/app-save', { originalName: '', app: { appName: n, wingetId: '', appId: '', requiredFor: [], availableFor: [], uninstallFor: [], excludeFor: [] } }).then(() => loadApps()), folderApp);
        await page.evaluate(n => openEditor(n), folderApp); await page.waitForSelector('#dlgApp[open] #btnAppFolder');
        await page.setInputFiles('#aInstallerFolder', dir);
        await page.waitForSelector('#dlgPkgUp[open]', { timeout: 20000 });
        check(await page.inputValue('#puSetup') === 'Setup\\zz-folder-setup.exe' && /3 files/.test(await page.textContent('#puFacts')), `${label}: a folder upload is reviewed - its files counted, the setup file in its subfolder suggested`, await page.textContent('#puFacts'));
        await unnamed('the folder upload review'); await a11y('the folder upload review');
        await page.click('#puGo');
        await page.waitForFunction(() => /Setup\\zz-folder-setup\.exe" \/S/.test(document.getElementById('mInstallCommand').value), null, { timeout: 20000 });
        await page.waitForSelector('#aPkgInfo .pkgfiles'); await page.click('#aPkgInfo .pkgfiles summary');
        // 2.62.3: folders as folders - Setup\ is a line of its own; opened, its files are under it (their full path in the title).
        const dirShown = await page.$$eval('#aPkgInfo .pkgfiles .pfdirbtn', els => els.map(e => e.textContent));
        for (let i = 0; i < 5; i++) { const closed = await page.$('#aPkgInfo .pkgfiles .pfdirbtn[aria-expanded="false"]'); if (!closed) break; await closed.click(); await page.waitForTimeout(150); }
        const listed = await page.$$eval('#aPkgInfo .pkgfiles .pfpath', els => els.map(e => e.getAttribute('title') || e.textContent));
        check(dirShown.some(t => /Setup\\$/.test(t)) && ['readme.txt', 'Setup\\config.xml', 'Setup\\zz-folder-setup.exe'].every(f => listed.includes(f)), `${label}: the folder's files are in its packages folder, listed - its folder a line to open`, `${dirShown.join(', ')} | ${listed.join(', ')}`);
        await page.click('#aPkgInfo .pkgfiles button[aria-label="Delete readme.txt"]'); await page.click('#askOk');
        await page.waitForFunction(() => ![...document.querySelectorAll('#aPkgInfo .pkgfiles .pfpath')].some(e => e.textContent === 'readme.txt'), null, { timeout: 10000 });
        check(true, `${label}: a file is deleted from the packages folder in the list`);
        await page.keyboard.press('Escape'); await page.waitForFunction(() => !document.getElementById('dlgApp').open);
        await page.evaluate(n => api('/api/app-remove', { name: n }).then(() => loadApps()), folderApp); rmSync(dir, { recursive: true, force: true });
        await page.evaluate(n => { selected.clear(); selected.add(n); renderApps(); updateActions(); }, testApp);
        // Without groups (the chip above was taken off again) its stage says so: "Ready - no groups" (no button - Who gets it is in the editor).
        check(/Ready to send|Ready - no groups|Ready - no assignments|Draft/.test(await page.textContent(`#gridBody tr[data-name="${testApp}"]`)) && (await page.isVisible('#btnNext') || await page.isEnabled('#btnDeploy')), `${label}: a new app shows its stage and the next step (in the row and on the toolbar)`, await page.textContent(`#gridBody tr[data-name="${testApp}"]`));
        await noOverflow('Apps with an app selected'); await unnamed('Apps with an app selected'); await a11y('Apps with an app selected');
        await page.click('#btnMore');
        // 2.80.47: the release steps are one entry, Versions and release... - off for an app not in Intune yet, saying why.
        const relTip = await page.getAttribute('[data-act="versions"]', 'title');
        check(await page.isDisabled('[data-act="versions"]') && /isn't in Intune yet/i.test(relTip || '') && !(await page.$('#appMenu [data-act="release"], #appMenu [data-act="promote"], #appMenu [data-act="syncring"]')), `${label}: Versions and release is off for an app not in Intune yet, and says why; the six release entries are gone from the menu`, relTip);
        // 2.61.0: a short menu - the less used and what can't be done now behind More actions, which then lists them all.
        const short = await page.evaluate(() => ({ tucked: [...document.querySelectorAll('#appMenu button[data-more], #appMenu button[data-act]:disabled')].filter(b => b.dataset.act !== 'catalog' && !menuAlways.includes(b.dataset.act)).every(b => b.hidden), always: menuAlways.every(k => { const b = document.querySelector(`#appMenu button[data-act="${k}"]`); return b && !b.hidden; }),
          more: !document.querySelector('#appMenu [data-act="moreacts"]').hidden, icons: document.querySelectorAll('#appMenu button:not([hidden]) svg.mico').length }));
        await page.click('#appMenu [data-act="moreacts"]'); await page.waitForTimeout(200);
        const full = await page.evaluate(() => ({ open: !document.getElementById('appMenu').hidden, shown: [...document.querySelectorAll('#appMenu button[data-more]')].filter(b => !b.hidden).length, focus: !!(document.activeElement && document.activeElement.hasAttribute('data-more')) }));
        check(short.tucked && short.always && short.more && short.icons > 3 && full.open && full.shown >= 2 && full.focus, `${label}: the menu is short, with icons; Remove... always there; More actions lists the rest`, JSON.stringify({ short, full }));
        // 2.37.0: what can never apply to a Winget app isn't listed (an own installer's actions); what can be, is. 2.48.2: Release only for apps with managed updates.
        // 2.80.47: the release steps are one entry (Versions and release...) - the six entries are gone.
        check(await page.evaluate(() => { const v = a => { const b = document.querySelector(`#appMenu [data-act="${a}"]`); return !!b && !b.hidden; };
          return !v('watchfetch') && !v('package') && !document.querySelector('#appMenu [data-act="promote"], #appMenu [data-act="release"]') && v('takeversion') && !document.querySelector('#appMenu [data-act="filldetails"]') && !!document.querySelector('#catalogMenu [data-cact="fillall"]'); }),
          `${label}: the menu leaves out what can't apply to a Winget app; Fill in details from winget is one entry (Whole catalog)`);
        await page.keyboard.press('Escape');
        // 2.38.0: Escape gives focus back to what opened the menu; the arrow keys skip what it hides.
        check(await page.evaluate(() => document.getElementById('appMenu').hidden && document.activeElement && document.activeElement.id === 'btnMore'), `${label}: Escape on the More menu puts focus back on More`);
        await page.evaluate(n => { selected.clear(); selected.add(n); renderApps(); updateActions(); }, testApp);
        await page.click('#btnMore');
        await menuPick('batchedit');
        await page.waitForSelector('#dlgBatch[open]');
        await unnamed('Batch edit'); await a11y('Batch edit'); await shot('batch');
        check(!(await page.isVisible('#bOwner')) && await page.isVisible('#bAddField'), `${label}: Batch edit starts with + Add a field, not every field`);
        await page.selectOption('#bAddField', 'owner');
        check(await page.isVisible('#bOwner') && await page.isChecked('[data-bf="owner"]'), `${label}: + Add a field shows that field, ticked`);
        await page.fill('#bOwner', 'ZZ Owner');
        check(await page.isChecked('[data-bf="owner"]'), `${label}: typing in a Batch edit field ticks it`);
        await page.uncheck('#bPush');
        await page.click('#btnBatchGo');
        await page.waitForSelector('#batchPreview:not([hidden])');
        check((await page.textContent('#batchPreview')).includes('ZZ Owner'), `${label}: Batch edit shows what changes before applying`, await page.textContent('#batchPreview'));
        await a11y('the Batch edit preview');
        await page.click('#btnBatchGo');
        await page.waitForFunction(() => !document.getElementById('dlgBatch').open);
        // 2.54.0: applied, the dialog is gone and the toast offers Undo - the Undo it offers undoes only that change.
        check(await page.evaluate(() => [...document.querySelectorAll('#toast button')].some(b => b.textContent === 'Undo')), `${label}: Batch edit closes and its toast offers Undo`, await page.textContent('#toast'));
        { const u = await page.evaluate(async () => {
            const realAsk = window.ask, realApi = window.api; let asked = 0, undone = 0;
            window.ask = async () => { asked++; return false; };
            window.api = async (path, body) => { if (path === '/api/undo-last') { undone++; return { ok: false, error: 'stub' }; } return realApi(path, body); };
            try {
              await undoLast('Some older change|2000-01-01 00:00'); const staleAsked = asked, staleUndone = undone;
              const act = undoAction(); await act.run(); return { staleAsked, staleUndone, asked, undone };
            } finally { window.ask = realAsk; window.api = realApi; } });
          check(u.staleAsked === 1 && u.staleUndone === 0 && u.asked === 1 && u.undone === 1, `${label}: Undo from an older toast asks first (a newer change would be undone); the toast's own Undo goes straight on`, JSON.stringify(u)); }
        // Ctrl+Enter: the selected row's next step - Enter alone still opens the editor.
        await page.evaluate(n => { selected.clear(); selected.add(n); renderApps(); updateActions(); }, testApp);
        { const r = await page.evaluate(async () => {
            const real = window.stageOf; let ran = 0;
            window.stageOf = a => ({ ...real(a), next: { label: 'Stub', run: () => { ran++; } } });
            try { document.activeElement && document.activeElement.blur && document.activeElement.blur();
              document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', ctrlKey: true, bubbles: true, cancelable: true }));
              await new Promise(r => setTimeout(r, 100));
              return { ran, editor: document.getElementById('dlgApp').open };
            } finally { window.stageOf = real; } });
          check(r.ran === 1 && !r.editor, `${label}: Ctrl+Enter runs the selected app's next step, without opening the editor`, JSON.stringify(r)); }
        // Bring up to date from a device's page: that device is read at once and stays chosen when the list arrives.
        { const r = await page.evaluate(async () => {
            const realApi = window.api, calls = [];
            let free; const gate = new Promise(res => { free = res; });
            window.api = async (path, body) => {
              calls.push(path + (body && body.id ? ':' + body.id : ''));
              if (path === '/api/device-find') { await gate; return { ok: true, devices: [{ id: 'dev-other', name: 'OTHER-PC' }], truncated: true }; }
              if (path === '/api/device-apps') return { ok: false, error: 'stub' };
              return realApi(path, body); };
            try {
              const opened = openDevice({ id: 'dev-zz', name: 'ZZ-PC' });
              await new Promise(r => setTimeout(r, 50));
              const before = calls.slice(); free(); await opened;
              const pick = document.getElementById('dvPick');
              return { before, value: pick.value, has: [...pick.options].some(o => o.value === 'dev-zz'), other: [...pick.options].some(o => o.value === 'dev-other') };
            } finally { window.api = realApi; document.getElementById('dlgDevice').close(); } });
          check(r.before.includes('/api/device-apps:dev-zz') && r.value === 'dev-zz' && r.has && r.other, `${label}: Bring up to date reads the device at once, before the list of devices, and keeps it chosen`, JSON.stringify(r)); }

        await page.evaluate(n => { selected.clear(); selected.add(n); renderApps(); updateActions(); }, testApp);
        await page.click('#btnMore');
        await menuPick('groups');
        // 2.80.50: Groups... - the five group entries are one; Add groups is its first way.
        await page.waitForSelector('#dlgChoose[open]');
        check(await page.evaluate(() => ['addgroups', 'removegroups', 'stdgroups', 'removestd', 'replacegroup', 'replaceall'].every(k => document.querySelector(`#chList [data-choice="${k}"]`))
          && !['addgroups', 'stdgroups', 'removestd', 'removegroups', 'replacegroup'].some(k => document.querySelector(`#appMenu [data-act="${k}"]`))), `${label}: Groups... lists every way to change the apps' groups; the menu has one entry for them`);
        await unnamed('Groups...'); await a11y('Groups...');
        await page.click('#chList [data-choice="addgroups"]');
        await page.waitForSelector('#dlgGroupsBatch[open]');
        await unnamed('Add groups'); await a11y('Add groups');
        // 2.38.56: other groups as chips, with the group picker's suggestions (favourites, the catalog's, Entra ID's).
        check(await page.evaluate(() => document.getElementById('gbxrequiredForChips')?.getAttribute('aria-controls') === 'gpList'), `${label}: Add groups suggests group names as they are typed`);
        await page.fill('#gbxrequiredForChips', 'SG-ZZ-UI');
        await page.uncheck('#gbPush');
        await page.click('#btnGbGo');
        await page.waitForFunction(() => !document.getElementById('dlgGroupsBatch').open);

        await page.evaluate(n => openEditor(n), testApp);
        await page.waitForSelector('#dlgApp[open]');
        await page.waitForFunction(() => document.getElementById('aName').value !== '');
        check(await page.inputValue('#mOwner') === 'ZZ Owner', `${label}: Batch edit saved the owner`, await page.inputValue('#mOwner'));
        check((await page.inputValue('#gRequired')).split('\n').includes('SG-ZZ-UI'), `${label}: Add groups saved the group`, await page.inputValue('#gRequired'));
        // Blocks (2.26): the winget commands as locked and editable blocks; an option added there lands in the command.
        await page.click('.edtab[data-i="4"]');
        await page.waitForSelector('#instBlocks:not([hidden]) .brec', { timeout: 8000 });
        // 2.77.3: Delivery is on the same part as the commands - it was on Details.
        check(await page.evaluate(() => { const d = document.getElementById('edDelivery'); const on4 = !d.classList.contains('offpage'); document.querySelector('.edtab[data-i="3"]').click(); const off3 = d.classList.contains('offpage'); document.querySelector('.edtab[data-i="4"]').click(); return on4 && off3; }), `${label}: the editor's Delivery shows with the commands (Install & detection), not on Details`);
        check(await page.evaluate(() => document.getElementById('mInstallCommand').readOnly && document.querySelectorAll('#instBlocks .blk.lock').length >= 1 && document.querySelectorAll('#instBlocks .blk').length >= 3), `${label}: the commands show as blocks, the text read-only`);
        // 2.38.73: the fixed parts show (greyed), under Install and Uninstall headings; the raw commands stay folded.
        // 2.80.55: the plumbing every Winget app has the same (PowerShell, Find winget) named once under the rows - and whole
        // in the raw commands.
        check(await page.evaluate(() => !document.getElementById('instRaw').open && [...document.querySelectorAll('#instBlocks .blk.lock')].every(b => !!b.offsetParent)
          && ![...document.querySelectorAll('#instBlocks .blab')].some(l => /PowerShell|Find winget/.test(l.textContent)) && /PowerShell, Find winget/.test((document.querySelector('#instBlocks .bfixed') || {}).textContent || '')
          && /sysnative|powershell/i.test(document.getElementById('mInstallCommand').value)
          && [...document.querySelectorAll('#instBlocks .bsec')].map(h => h.textContent).join(',') === 'Install,Uninstall'), `${label}: the commands' parts show under Install and Uninstall, the fixed steps named once; the raw commands are folded`);
        await unnamed('the blocks'); await shot('blocks');
        await page.selectOption('#instBlocks select.badd', '--override');
        await page.fill('#instBlocks input[aria-label="--override value"]', '/S');
        await page.press('#instBlocks input[aria-label="--override value"]', 'Tab');
        await page.waitForFunction(() => /--override '\/S'/.test(document.getElementById('mInstallCommand').value), null, { timeout: 8000 });
        check(true, `${label}: an option added as a block is written into the install command`);
        await page.click('#instBlocks .bx[aria-label="Remove --override"]');
        await page.waitForFunction(() => !/--override/.test(document.getElementById('mInstallCommand').value), null, { timeout: 8000 });
        // 2.29.3: a linked part is changed in its row - it writes into its own field (Install for), the command follows.
        await page.selectOption('#instBlocks select[data-bid="context"]', 'User');
        await page.waitForFunction(() => document.getElementById('xContext').value === 'User' && !/--scope machine/.test(document.getElementById('mInstallCommand').value), null, { timeout: 8000 });
        check(true, `${label}: Install for is changed in its row - the field and the command follow`);
        await page.selectOption('#instBlocks select[data-bid="context"]', 'System');
        await page.waitForFunction(() => document.getElementById('xContext').value === 'System' && /--scope machine/.test(document.getElementById('mInstallCommand').value), null, { timeout: 8000 });
        // 2.32.1: a new Winget ID in its row writes the generated commands again for it (they were for the old one).
        await page.fill('#instBlocks input[data-bid="wingetId"]', 'Vendor.ZZUiTestTwo'); await page.press('#instBlocks input[data-bid="wingetId"]', 'Tab');
        await page.waitForFunction(() => /--id 'Vendor\.ZZUiTestTwo'/.test(document.getElementById('mInstallCommand').value) && /--id 'Vendor\.ZZUiTestTwo'/.test(document.getElementById('mUninstallCommand').value), null, { timeout: 8000 });
        check(await page.inputValue('#aWinget') === 'Vendor.ZZUiTestTwo', `${label}: a new Winget ID in its row - the field and both commands follow`);
        await page.fill('#instBlocks input[data-bid="wingetId"]', 'Vendor.ZZUiTest'); await page.press('#instBlocks input[data-bid="wingetId"]', 'Tab');
        await page.waitForFunction(() => /--id 'Vendor\.ZZUiTest'/.test(document.getElementById('mInstallCommand').value), null, { timeout: 8000 });
        await page.keyboard.press('Escape');
        // Written back from the blocks, the commands are in today's form - the editor asks before it drops that.
        if (await page.isVisible('#dlgAsk[open]').catch(() => false) || await page.waitForSelector('#dlgAsk[open]', { timeout: 1500 }).then(() => true, () => false)) await page.click('#askOk');
        await page.waitForFunction(() => !document.getElementById('dlgApp').open);

        // Undo the last bulk change (Add groups): the group is gone again, the owner from Batch edit stays.
        // Recent changes: the dot says a bulk change can be undone; the panel lists it and takes it back.
        await page.waitForSelector('#recentDot:not([hidden])');
        // 2.80.40: the dot is on the bell now; its list offers the Undo and All activity (the clock button is gone).
        check(!(await page.isVisible('#btnRecent')) && await page.evaluate(() => !!document.querySelector('#btnBell #recentDot')), `${label}: the bell carries the undo dot - no clock button on the Apps page`);
        await page.click('#btnBell'); await page.waitForSelector('#bellMenu:not([hidden]) .bellundo');
        check(/Add groups/.test(await page.textContent('#bellMenu .bellundo')), `${label}: the bell's list offers the last bulk change's Undo`, await page.textContent('#bellMenu .bellundo'));
        await page.click('#bellMenu .bellfoot button');
        await page.click('#acttab-changes');
        await page.waitForSelector('#recentUndo:not([hidden])');
        check(/Add groups/.test(await page.textContent('#recentUndo')), `${label}: Recent changes names the last bulk change`, await page.textContent('#recentUndo'));
        check(/SG-ZZ-UI/.test(await page.textContent('#recentList')) || (await page.locator('#recentList > li').count()) > 0, `${label}: Recent changes lists the changes`);
        await a11y('Recent changes');
        // 2.80.38: Activity - the same dialog has the notifications and this session's log as tabs; back to the changes.
        await page.click('#acttab-log');
        const actLog = await page.evaluate(() => ({ shown: !document.getElementById('actLog').hidden, lines: document.getElementById('actLogText').textContent.split('\n').filter(Boolean).length, changesHidden: document.getElementById('actChanges').hidden }));
        await page.click('#acttab-notif');
        const actNotif = await page.evaluate(() => !document.getElementById('actNotif').hidden && document.getElementById('actNotifList').children.length > 0);
        await a11y('Activity, Notifications');
        await page.click('#acttab-changes');
        check(actLog.shown && actLog.lines > 0 && actLog.changesHidden && actNotif && !(await page.isHidden('#recentUndo')), `${label}: Activity - notifications, catalog changes and the log as tabs of one dialog`, JSON.stringify({ actLog, actNotif }));
        await page.click('#recentUndo .btn');
        await page.waitForSelector('#dlgAsk[open]');
        await page.click('#askOk');
        await page.waitForSelector('#recentDot', { state: 'hidden' });
        // 2.80.44: the bell's Undo lasts 15 minutes after the change - then only Activity > Catalog changes has it.
        const undoAge = await page.evaluate(async () => {
          const keep = undoInfo, at = m => new Date(Date.now() - m * 60000).toISOString();
          undoInfo = { label: 'Add groups', count: 1, time: '', at: at(2) }; undoMark(); const fresh = !$('recentDot').hidden;
          undoInfo = { label: 'Add groups', count: 1, time: '', at: at(16) }; undoMark(); const old = !$('recentDot').hidden;
          undoInfo = keep; undoMark(); return { fresh, old };
        });
        check(undoAge.fresh && !undoAge.old, `${label}: the bell offers the last bulk change's Undo for 15 minutes, then no more`, JSON.stringify(undoAge));
        await page.keyboard.press('Escape');
        await page.waitForFunction(() => !document.getElementById('dlgRecent').open);
        await page.evaluate(n => openEditor(n), testApp);
        await page.waitForSelector('#dlgApp[open]');
        await page.waitForFunction(() => document.getElementById('aName').value !== '');
        check(!(await page.inputValue('#gRequired')).split('\n').includes('SG-ZZ-UI') && await page.inputValue('#mOwner') === 'ZZ Owner', `${label}: Undo took Add groups back and kept Batch edit`, await page.inputValue('#gRequired'));
        // 2.38.67: Remove from catalog is under the footer's More menu.
        await page.click('#btnAppMore'); await page.click('#btnRemoveApp');
        await page.waitForSelector('#dlgAsk[open]');
        check(await page.evaluate(() => document.activeElement.id === 'askCancel' && document.getElementById('askOk').classList.contains('dangerous')),
          `${label}: removing asks in the app's own dialog, red button, Cancel focused`);
        await unnamed('the question dialog'); await a11y('the question dialog');
        await page.click('#askOk');
        await page.waitForSelector(`#gridBody tr[data-name="${testApp}"]`, { state: 'detached' });
        check(!(await page.isVisible(`#gridBody tr[data-name="${testApp}"]`)), `${label}: the app is removed again`);
      }

      check(errors.length === 0, `${label}: no errors in the page and no failed requests`, errors.join(' | '));
      await ctx.close();
    }
  }
} finally {
  await browser.close();
  // The page's own Quit isn't reachable without a window; the server stops with its process.
  server.kill();
  await new Promise(r => setTimeout(r, 1500));   // let the server let go of its files
  for (const d of leftovers) { try { rmSync(d, { recursive: true, force: true }); } catch (e) { console.log(`Note: could not remove ${d}: ${e.message}`); } }
}

console.log('');
if (failures.length === 0) { console.log(`PASSED: ${passed} check(s).`); process.exit(0); }
console.log(`FAILED: ${failures.length} of ${passed + failures.length}.`);
process.exit(1);
