// Intune App Catalog - layout test with realistic data (2.49.0).
// The pages with 25 apps, long group names, releases in pilot and failed installs - at 2000, 1440 and 1000 pixels, light
// and dark. Every layout fault found by eye so far came only with data like this: a table wider than its page (buttons
// off-screen), a card wider than its column, a page that scrolls sideways. No server and no tenant: the UI is served
// from disk and every /api/ call answered from layout/data.cjs.
//
//   node code/tests/ui/Layout.Tests.mjs [--shots <folder>]
import { createRequire } from 'node:module';
import { mkdirSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
const require = createRequire(import.meta.url);
const h = require('./layout/harness.cjs');
const { chromium } = require('playwright');

const args = process.argv.slice(2);
const shotsAt = args.indexOf('--shots');
const shots = shotsAt >= 0 ? args[shotsAt + 1] : null;
if (shots) mkdirSync(shots, { recursive: true });

let failed = 0, passed = 0;
const check = (ok, label, detail) => { if (ok) passed++; else { failed++; console.log(`FAIL: ${label}${detail ? ' ' + detail : ''}`); } };

// Each page: how to open it, and which of its tables must fit their box at which widths (a table may scroll inside its
// box on a small window - never the page).
const pages = [
  { name: 'apps', view: 'apps', fit: { grid: [2000, 1440, 1000] } },
  // 2.80.44: Releases is the Apps list in its Releases mode.
  { name: 'updates', view: 'updates', fit: { grid: [2000, 1440] } },
  { name: 'home', view: 'home' },
  { name: 'groups', view: 'groups', fit: { '*': [2000, 1440] }, run: p => p.evaluate(() => openGroup('intune-appgroup-win-device-standard')) },
  { name: 'devices', view: 'devices', fit: { '*': [2000, 1440] }, run: p => p.evaluate(() => { devSearch(); openDevicePage('d1'); }) },
  { name: 'apppage', view: 'apps', mobile: true, fit: { '*': [2000, 1440, 1000] }, run: p => p.evaluate(() => openAppPage('Mozilla Firefox', 'overview')) },
];

const browser = await chromium.launch();
try {
  for (const dark of [false, true]) {
    for (const w of [2000, 1440, 1000, 390]) {
      for (const pg of pages) {
        // A phone's width (2.50.0): the pages meant for it.
        if (w === 390 && !pg.mobile) continue;
        const label = `${pg.name} ${w}px${dark ? ' dark' : ''}`;
        const { page, errors, ctx } = await h.open({ browser, view: pg.view, viewport: { width: w, height: 900 }, dark });
        try {
          if (pg.run) { await pg.run(page); await page.waitForTimeout(800); }
          const m = await page.evaluate(() => ({
            page: document.documentElement.scrollWidth - innerWidth,
            tables: [...document.querySelectorAll('.tablewrap')].filter(x => x.offsetParent).map(x => ({ id: (x.querySelector('table') || {}).id || '', over: x.scrollWidth - x.clientWidth })),
            // A column squeezed to nothing (2.49.0: the group's details were 30px wide on a 1000px window).
            squeezed: [...document.querySelectorAll('.gsplit > *, .devsplit > *, .pfacts > *, .homegrid > *')].filter(x => x.offsetParent && !/splitter/.test(x.className) && x.getBoundingClientRect().width > 0 && x.getBoundingClientRect().width < 160 && x.offsetWidth < x.scrollWidth + 160 && getComputedStyle(x).display !== 'none' && (x.textContent || '').trim().length > 0).map(x => (x.id || x.className) + ':' + Math.round(x.getBoundingClientRect().width)),
            // 2.80.54: in a joined group (buttons 1 px over each other), the highlighted one is on top - its own border shows on
            // both sides, not its neighbour's. Releases' Release all (primary, first) had Promote's grey edge over its right side.
            joined: [...document.querySelectorAll('.btngroup > .btn.primary, .setabs > .setab[aria-pressed="true"], .srcpick button[aria-checked="true"], .where .wchip[aria-pressed="true"]')].filter(b => b.offsetParent && b.getBoundingClientRect().width).map(b => {
              const r = b.getBoundingClientRect(), y = (r.top + r.bottom) / 2, at = x => { const e = document.elementFromPoint(x, y); return !e || e === b || b.contains(e) || !e.closest('.btngroup, .setabs, .srcpick, .where'); };
              return { id: b.id || b.textContent.trim().slice(0, 20), ok: r.bottom < 0 || r.top > innerHeight || (at(r.left + 0.5) && at(r.right - 0.5)) };
            }).filter(x => !x.ok),
            // 2.80.7: label and value of a fact row on one line - the first line of text of each, its middle, within 3px.
            kvOff: (() => {
              // The first thing shown in it: a line of text, or a field (a select's text is no text node of its own). A
              // button by its text - its box is taller on some systems (Windows), its text where the eye reads it.
              const ctl = /^(SELECT|INPUT|TEXTAREA)$/;
              const line = n => {
                const w = document.createTreeWalker(n, NodeFilter.SHOW_TEXT | NodeFilter.SHOW_ELEMENT, { acceptNode: t => t.nodeType === 1 ? (ctl.test(t.tagName) && t.offsetParent ? NodeFilter.FILTER_ACCEPT : t.tagName === 'SELECT' ? NodeFilter.FILTER_REJECT : NodeFilter.FILTER_SKIP) : (t.textContent.trim() && t.parentElement.offsetParent && !t.parentElement.closest('select') ? NodeFilter.FILTER_ACCEPT : NodeFilter.FILTER_SKIP) });
                const t = w.nextNode(); if (!t) return null;
                let b; if (t.nodeType === 1) b = t.getBoundingClientRect(); else { const r = document.createRange(); r.selectNodeContents(t); b = r.getClientRects()[0]; }
                return b ? (b.top + b.bottom) / 2 : null;
              };
              return [...document.querySelectorAll('.kv')].filter(x => x.offsetParent && x.children.length >= 2).map(x => { const a = line(x.children[0]), b = line(x.children[1]); return a == null || b == null ? null : { k: x.children[0].textContent.trim(), off: Math.round(Math.abs(a - b) * 10) / 10 }; }).filter(x => x && x.off > 3);
            })(),
            // 2.80.31: text cut with "..." although there is room for all of it (Updates' second line was held to 10 % of
            // the window, a note pill to 22 characters, with the table far from its box's edge). Each cut one is let out
            // for a moment: when its table still fits its box and the page doesn't scroll sideways, it was cut for nothing.
            cut: (() => {
              const fits = () => document.documentElement.scrollWidth <= innerWidth + 1 && [...document.querySelectorAll('.tablewrap')].filter(x => x.offsetParent).every(x => x.scrollWidth <= x.clientWidth + 1);
              if (!fits()) return [];
              const out = [];
              for (const e of document.querySelectorAll('body *')) {
                if (!e.offsetParent || !e.textContent.trim()) continue;
                const cs = getComputedStyle(e);
                if (cs.textOverflow !== 'ellipsis' || cs.overflowX === 'visible' || e.scrollWidth <= e.clientWidth + 1) continue;
                const need = e.scrollWidth - e.clientWidth, keep = e.getAttribute('style');
                e.style.maxWidth = 'none'; e.style.overflow = 'visible'; e.style.textOverflow = 'clip';
                if (getComputedStyle(e).width !== 'auto' && /^\d/.test(e.style.width || '') === false && cs.display !== 'table-cell') e.style.width = 'auto';
                const ok = fits() && e.scrollWidth <= e.clientWidth + 1;
                if (keep === null) e.removeAttribute('style'); else e.setAttribute('style', keep);
                if (ok) out.push(`${e.tagName.toLowerCase()}${e.id ? '#' + e.id : ''}.${String(e.className).trim().split(/\s+/).join('.')} "${e.textContent.trim().slice(0, 40)}" (${need}px cut)`);
                if (out.length >= 8) break;
              }
              return out;
            })(),
            // A card or panel wider than its parent (the members' sign-in names did that).
            boxes: [...document.querySelectorAll('.hcard, .gcard, .card, .apppanel, .tablewrap')].filter(x => x.offsetParent && x.parentElement && x.getBoundingClientRect().right > x.parentElement.getBoundingClientRect().right + 2).map(x => x.className),
          }));
          check(m.page <= 1, `${label}: the page doesn't scroll sideways`, `(${m.page}px)`);
          const fit = pg.fit || {};
          for (const t of m.tables) {
            const widths = fit[t.id] || fit['*'];
            if (widths && widths.includes(w)) check(t.over <= 2, `${label}: table ${t.id || '(unnamed)'} fits its box`, `(${t.over}px too wide)`);
          }
          check(!m.squeezed.length, `${label}: no column squeezed to a sliver`, m.squeezed.join(', '));
          check(!m.boxes.length, `${label}: no card is wider than its column`, m.boxes.join(', '));
          check(!m.joined.length, `${label}: a highlighted button in a joined group shows its border on both sides`, JSON.stringify(m.joined));
          check(!m.kvOff.length, `${label}: every fact's label on the line of its value`, JSON.stringify(m.kvOff));
          check(!m.cut.length, `${label}: no text cut with "..." while its box has room for it (2.80.31)`, m.cut.join(', '));
          // 2.51.2: every next-step button an icon of one size - none with its name beside it (on a wide window).
          if ((pg.name === 'updates' || pg.name === 'apps') && w >= 1440) {
            const sz = await page.evaluate(() => [...document.querySelectorAll('#gridBody td.nextcol .btn.iconbtn.next')].filter(b => b.offsetParent && b.getClientRects().length).map(b => { const r = b.getBoundingClientRect(); return Math.round(r.width) + 'x' + Math.round(r.height); }));
            check(sz.length && new Set(sz).size === 1, `${label}: every next-step button one icon of one size (2.80.60: no names beside them again)`, [...new Set(sz)].join(', '));
          }
          // 2.50.0: every Updates row two lines high - the same height for all.
          if (pg.name === 'updates' && w >= 1440) {
            // Room to spare (2.50.0): CI's fonts run up to ~40px wider - the table's narrowest still leaves 6 % of its box.
            const room = await page.evaluate(() => { const t = $('grid'), box = t.closest('.tablewrap').clientWidth;
              // Without the room given to cut text (2.80.31: relaxCuts) - that adapts to the fonts it finds; the caps are what must leave room.
              for (const e of t.querySelectorAll('[data-relaxed]')) { e.style.maxWidth = ''; delete e.dataset.relaxed; }
              t.style.width = 'min-content'; const n = t.getBoundingClientRect().width; t.style.width = ''; return { box, n: Math.round(n) }; });
            check(room.n <= room.box * 0.94, `${label}: the Updates table has room to spare for wider fonts`, JSON.stringify(room));
            const hs = await page.evaluate(() => [...document.querySelectorAll('#gridBody tr[data-name]')].map(r => r.getBoundingClientRect().height));
            check(hs.length && Math.max(...hs) - Math.min(...hs) <= 1, `${label}: every Updates row the same height`, `(${Math.round(Math.min(...hs))}-${Math.round(Math.max(...hs))}px)`);
            // The tooltip of an icon: its name and what it does, on keyboard focus, inside the window.
            const tip = await page.evaluate(async () => { const b = document.querySelector('#gridBody td.nextcol button[data-itip]:not(:disabled)'); if (!b) return null; b.focus({ focusVisible: true });
              document.dispatchEvent(new FocusEvent('focusin', { bubbles: true })); itipShow(b); const t = $('itip'); const r = t.getBoundingClientRect();
              return { shown: !t.hidden, text: t.textContent.length, inside: r.left >= 0 && r.right <= innerWidth && r.top >= 0, described: b.getAttribute('aria-describedby') === 'itipmore' }; });
            check(tip && tip.shown && tip.text > 3 && tip.inside && tip.described, `${label}: an icon's tooltip shows its name, inside the window`, JSON.stringify(tip));
          }
          // 2.49.1: the Apps list's rows one line each - versions, labels and next steps don't make some rows taller.
          if (pg.name === 'apps' && w >= 1440) {
            const hs = await page.evaluate(() => [...document.querySelectorAll('#gridBody tr[data-name]')].map(r => r.getBoundingClientRect().height));
            check(hs.length && Math.max(...hs) <= Math.min(...hs) * 1.25, `${label}: every app row is one line high`, `(${Math.round(Math.min(...hs))}-${Math.round(Math.max(...hs))}px)`);
            // 2.49.2: the next-step icons are reached by Tab, and Enter on one is that step - not the list's keys.
            const kb = await page.evaluate(() => { const b = document.querySelector('#gridBody td.nextcol button:not(:disabled)'); if (!b) return null; b.focus();
              const before = selected.size; document.activeElement.dispatchEvent(new KeyboardEvent('keydown', { key: 'ArrowDown', bubbles: true }));
              return { tab: b.tabIndex, focused: document.activeElement === b, unchanged: selected.size === before, named: !!b.getAttribute('aria-label') }; });
            check(kb && kb.tab === 0 && kb.focused && kb.unchanged && kb.named, `${label}: next steps reachable by keyboard, with a name`, JSON.stringify(kb));
            // 2.53.0: one main step for a release on every page - an app in pilot with failed installs: See why, on Apps as on Updates.
            if (w === 1440 && !dark) {
              const ms = await page.evaluate(async () => {
                const inPilot = apps.filter(a => a.pilotVersion), out = [];
                for (const a of inPilot) { const s = stageOf(a); out.push({ name: a.name, apps: s.next && (s.next.icon || ''), failed: !!(instCounts && instCounts[a.name] && instCounts[a.name].failed) }); }
                return out; });
              check(ms.length && ms.every(m => (m.failed ? m.apps === 'why' : m.apps !== 'why')), `${label}: a release's main step is See why exactly when devices failed it`, JSON.stringify(ms));
            }
            // 2.80.79: a click on a row opens its page (no side panel); the editor, opened there, as before.
            if (!dark && w === 1440) {
              await page.evaluate(() => document.querySelector('#gridBody tr[data-name]').dispatchEvent(new MouseEvent('click', { bubbles: true }))); await page.waitForTimeout(400);
              const pg = await page.evaluate(() => !$('viewApp').hidden);
              await page.evaluate(() => { showView('apps'); openEditor(apps[0].name); }); await page.waitForTimeout(400);
              const op = await page.evaluate(() => !!document.querySelector('#dlgApp[open]'));
              check(pg && op, `${label}: a click on a row opens its page; the editor opens as before`);
              // 2.54.1: a click on its title doesn't pin it; moved and the window made smaller, it stays inside (or centred).
              const pos = async () => page.evaluate(() => { const r = document.getElementById('dlgApp').getBoundingClientRect(); return { l: Math.round(r.left), r: Math.round(innerWidth - r.right) }; });
              const tb = await (await page.$('#dlgApp .wtitle')).boundingBox();
              await page.mouse.click(tb.x + 40, tb.y + 5);
              await page.setViewportSize({ width: 1000, height: 800 }); await page.waitForTimeout(200);
              const c1 = await pos();
              await page.setViewportSize({ width: w, height: 900 }); await page.waitForTimeout(200);
              const tb2 = await (await page.$('#dlgApp .wtitle')).boundingBox();
              await page.mouse.move(tb2.x + 40, tb2.y + 5); await page.mouse.down(); await page.mouse.move(tb2.x + 240, tb2.y + 45, { steps: 4 }); await page.mouse.up();
              await page.setViewportSize({ width: 1000, height: 800 }); await page.waitForTimeout(200);
              const c2 = await pos();
              await page.setViewportSize({ width: w, height: 900 });
              check(Math.abs(c1.l - c1.r) <= 2 && c2.l >= 0 && c2.r >= 0, `${label}: the editor stays centred after a click on its title, and inside the window when moved and the window gets smaller`, JSON.stringify({ c1, c2 }));
            }
          }
          check(!errors.length, `${label}: no script errors`, errors.join(' | '));
          if (shots) await page.screenshot({ path: join(shots, `${pg.name}-${w}${dark ? '-dark' : ''}.png`) });
        } finally { await ctx.close(); }
      }
    }
  }
  // 2.49.1: the main dialogs with realistic content - inside the window, nothing scrolling sideways in them.
  const plan = names => ({ ok: true, apps: names.map((n, i) => ({ name: n, ready: i !== 2, reason: i === 2 ? 'It needs a detection rule - Send to Intune refuses a custom package without one.' : '', update: i % 2 === 1, build: i === 3,
    summary: { version: '1.2.3', publisher: 'Vendor', install: 'setup.exe /S', uninstall: 'uninstall.exe /S', detection: 'File exists', required: ['intune-appgroup-win-device-standard'], available: [] } })) });
  const dialogs = {
    editor: p => p.evaluate(() => openEditor('Mozilla Firefox')),
    send: p => p.evaluate(() => openDeploy(['Google Chrome', 'Zoom Workplace', 'Draft package without detection', 'Fabrikam Timesheet', 'Microsoft Visual C++ 2015-2022 Redistributable (x64) Extended Edition'])),
    add: p => p.evaluate(() => openAdd()),
    release: p => p.evaluate(() => openRelease('Google Chrome')),
  };
  for (const w of [2000, 1440, 1000]) for (const [name, run] of Object.entries(dialogs)) {
    const label = `dialog ${name} ${w}px`;
    const { page, errors, ctx } = await h.open({ browser, view: 'apps', viewport: { width: w, height: 900 }, answers: {
      '/api/deploy-plan': b => plan(b.names),
      '/api/release-info': { ok: true, kind: 'winget', current: '131.0.6778.86', latest: '131.0.6778.109', pilotGroups: ['intune-appgroup-win-device-pilot'], rings: [{ name: 'Pilot' }, { name: 'Ring 1' }], fastTrackHours: 4, installer: {} } } });
    try {
      await run(page); await page.waitForTimeout(900);
      const d = await page.evaluate(() => { const x = [...document.querySelectorAll('dialog[open]')].filter(e => e.matches(':modal')).pop(); if (!x) return null; const r = x.getBoundingClientRect();
        return { id: x.id, right: r.right - innerWidth, bottom: r.bottom - innerHeight, side: x.scrollWidth - x.clientWidth }; });
      check(!!d, `${label}: it opens`);
      if (d) { check(d.right <= 1 && d.bottom <= 1, `${label}: inside the window`, JSON.stringify(d)); check(d.side <= 2, `${label}: nothing in it scrolls sideways`, `(${d.side}px)`); }
      check(!errors.length, `${label}: no script errors`, errors.join(' | '));
      if (shots) await page.screenshot({ path: join(shots, `dialog-${name}-${w}.png`) });
    } finally { await ctx.close(); }
  }
  // 2.55.0: actions of several steps in one card - Prepare deployment from the Standard groups dialog to the send,
  // a failed step with Try again, and Remove standard groups with the groups deleted after the send.
  {
    const label = 'flows', calls = [];
    let deployFails = 1;
    const answers = {
      '/api/standard-groups': b => ({ ok: true, checked: true, exists: [], pattern: 'app-{name}-{role}', apps: (b.apps || []).map(n => ({ app: n, requiredFor: `std-${n}-install`, uninstallFor: `std-${n}-uninstall`, availableFor: `std-${n}-available` })) }),
      '/api/group-job': b => { calls.push('group:' + (b.mode || '') + ':' + (b.name || (b.names || []).join('+'))); return { ok: true, job: 'j' }; },
      '/api/batch-groups': b => { calls.push('batch:' + b.mode + ':' + Object.keys(b.roles || {}).sort().join('+')); return { ok: true, changed: b.names, deployed: [] }; },
      '/api/deploy-plan': b => ({ ok: true, apps: (b.names || []).map(n => ({ name: n, ready: true, build: false, deps: [], warnings: [] })) }),
      '/api/deploy-start': b => { calls.push('deploy:' + b.name); return deployFails-- > 0 ? { ok: false, error: 'Graph said no (test)' } : { ok: true, job: 'j' }; },
      '/api/push-start': b => { calls.push('push:' + (b.names || []).join('+')); return { ok: true, job: 'j' }; },
      '/api/job-poll': { ok: true, done: true, offset: 0, text: '', result: { success: true } },
      // Made by the app here (its description), with a member - and a second group made by hand, kept.
      '/api/group-get': b => ({ ok: true, found: true, description: /^std-/.test(b.name) ? `${b.name.replace(/^std-(.*)-install$/, '$1')} - Required` : 'Made by hand', members: [{ id: 'm1', name: 'PC-1', type: 'device' }] }) };
    const { page, errors, ctx } = await h.open({ browser, view: 'apps', viewport: { width: 1440, height: 900 }, answers });
    try {
      await page.waitForSelector('#gridBody tr[data-name]', { state: 'attached' });
      const name = await page.evaluate(() => { const a = apps[0]; a.requiredFor = []; a.availableFor = []; a.uninstallFor = []; a.neededBy = []; a.msHint = ''; a.hasAppId = false; a.unsent = ''; a.testGroup = ''; state.configured = true; return a.name; });
      // 2.80.61: Use other groups... - the app's Groups tab, for groups that are in Entra ID already; the dialog closes.
      await page.evaluate(n => { window.__editAt = []; const o = editAt; editAt = (x, at) => { window.__editAt.push(x + ':' + at); }; window.__editAtOrig = o; openStdGroups([n], false); }, name);
      await page.waitForSelector('#dlgStdGroups[open]'); await page.waitForTimeout(200);
      const shownOther = await page.evaluate(() => !document.getElementById('stdOtherRow').hidden && document.getElementById('stdOther').getBoundingClientRect().width > 0);
      await page.click('#stdOther'); await page.waitForTimeout(200);
      const other = await page.evaluate(() => { const r = { open: document.getElementById('dlgStdGroups').open, at: window.__editAt.join('|') }; editAt = window.__editAtOrig; return r; });
      check(shownOther && !other.open && other.at === name + ':assign', `${label}: Standard groups - Use other groups... opens the app's Groups tab`, JSON.stringify({ shownOther, other }));
      const flow = page.evaluate(n => makeReady([n]), name);
      await page.waitForSelector('#dlgStdGroups[open]');
      await page.click('#btnStdGo');
      await flow; await page.waitForTimeout(300);
      const first = await page.evaluate(() => ({ cls: document.getElementById('dlgRun').className, steps: [...document.querySelectorAll('#runSteps li')].map(li => li.className + ':' + li.children[1].textContent), retry: !document.getElementById('btnRunRetry').hidden }));
      check(/failed/.test(first.cls) && first.steps.join('|') === 'done:Standard groups|failed:Send to Intune' && first.retry && calls.includes('batch:add:requiredFor+uninstallFor'),
        `${label}: Prepare deployment runs its steps in one card - the groups made, the send failed, Try again offered`, JSON.stringify({ first, calls }));
      await page.click('#btnRunRetry'); await page.waitForTimeout(600);
      const again = await page.evaluate(() => ({ cls: document.getElementById('dlgRun').className, steps: [...document.querySelectorAll('#runSteps li')].map(li => li.className) }));
      check(/sent/.test(again.cls) && again.steps.join('|') === 'done|done' && calls.filter(c => c.startsWith('group:Save')).length === 2 && calls.filter(c => c.startsWith('deploy:')).length === 2,
        `${label}: Try again runs only the failed step - the groups aren't made twice`, JSON.stringify({ again, calls }));
      // Remove standard groups: taken off, sent, then deleted in Entra ID (asked first).
      calls.length = 0;
      await page.evaluate(n => { const a = apps.find(x => x.name === n); a.hasAppId = true; a.requiredFor = [`std-${n}-install`, 'other-group']; a.stdAssigned = [{ field: 'requiredFor', name: `std-${n}-install` }]; }, name);
      await page.evaluate(n => openRemoveStdGroups([n]), name);
      await page.waitForSelector('#dlgRmStd[open]'); await page.waitForTimeout(300);
      const dlg = await page.evaluate(() => ({ rows: document.querySelectorAll('#rsRows tr').length, members: document.querySelector('#rsRows td.rsent').textContent, send: document.getElementById('rsSend').checked }));
      await page.check('#rsDelete'); await page.click('#btnRsGo');
      await page.waitForSelector('#dlgAsk[open]'); await page.click('#askOk');
      await page.waitForTimeout(1200);
      const done = await page.evaluate(() => ({ cls: document.getElementById('dlgRun').className, steps: [...document.querySelectorAll('#runSteps li')].map(li => li.className + ':' + li.children[1].textContent) }));
      check(dlg.rows === 1 && /member/.test(dlg.members) && dlg.send && calls.join('|') === `batch:remove:requiredFor|push:${name}|group:DeleteMany:std-${name}-install` && /sent/.test(done.cls) && done.steps.length === 3,
        `${label}: Remove standard groups takes only its standard group off, sends the assignments, then deletes the group - in one card`, JSON.stringify({ dlg, calls, done }));
      check(!errors.length, `${label}: no script errors`, errors.join(' | '));
    } finally { await ctx.close(); }
  }
  // 2.54.5: the app page's tables use its width - no table at 720 px with the rest of the line empty.
  {
    const label = 'app page tables';
    const { page, errors, ctx } = await h.open({ browser, view: 'apps', viewport: { width: 1600, height: 900 } });
    try {
      await page.waitForSelector('#gridBody tr[data-name]', { state: 'attached' });
      // 2.80.83: one tab at a time - each tab with a table opened in turn.
      await page.evaluate(() => openAppPage(apps[0].name, 'devices')); await page.waitForTimeout(1500);
      const r = [];
      for (const t of ['devices', 'versions', 'activity']) {
        await page.click('#aptab-' + t); await page.waitForTimeout(1200);
        r.push(...await page.evaluate(() => [...document.querySelectorAll('#viewApp table.plan')].filter(t => t.offsetParent).map(t => { const w = t.closest('.tablewrap') || t.parentElement;
          return { cls: t.className, used: Math.round(100 * t.getBoundingClientRect().width / w.parentElement.getBoundingClientRect().width) }; })));
      }
      check(r.length >= 3 && r.every(x => x.used >= 95), `${label}: every table on the app page is as wide as the page`, JSON.stringify(r));
      check(!errors.length, `${label}: no script errors`, errors.join(' | '));
    } finally { await ctx.close(); }
  }
  // 2.54.5: a device's Intune column - an old failure marked "old", Failed devices and the why on lines of their own, at the start.
  {
    const label = 'device intune states';
    const { page, errors, ctx } = await h.open({ browser, view: 'devices', viewport: { width: 1440, height: 900 } });
    try {
      await page.waitForTimeout(600); await page.evaluate(() => openDevicePage('d1')); await page.waitForTimeout(1500);
      const r = await page.evaluate(() => {
        const tds = [...document.querySelectorAll('#devApps td.devstate')].filter(td => td.querySelector('.pill.err'));
        return tds.map(td => { const p = td.querySelector('.pill').getBoundingClientRect(), l = td.querySelector('.linkbtn'), w = td.querySelector('.why'), st = td.querySelector('.stale');
          return { old: !!st, oldSameLine: st ? Math.abs(st.getBoundingClientRect().top - p.top) < 6 : null, linkLeft: l ? Math.round(l.getBoundingClientRect().left - p.left) : null, linkBelow: l ? l.getBoundingClientRect().top >= p.bottom - 1 : null,
            whyWhole: w ? w.scrollWidth <= w.clientWidth + 1 : null, why: w ? w.textContent : '' }; });
      });
      const old = r.find(x => x.old), plain = r.find(x => !x.old);
      check(old && old.oldSameLine && /no error code/.test(old.why) && plain && r.every(x => x.linkLeft === 0 && x.linkBelow && x.whyWhole), `${label}: an old failure is marked "old" next to its state; Failed devices and the why below it, at its start, the why whole`, JSON.stringify(r));
      check(!errors.length, `${label}: no script errors`, errors.join(' | '));
    } finally { await ctx.close(); }
  }
  // 2.54.4: Prepare deployment asks with the Standard groups dialog - its groups ticked as chosen last, to untick or tick.
  {
    const label = 'prepare deployment', calls = [];
    const { page, errors, ctx } = await h.open({ browser, view: 'apps', viewport: { width: 1440, height: 900 }, answers: {
      '/api/standard-groups': b => { calls.push('std'); return { ok: true, checked: true, exists: [], pattern: 'app-{name}-{role}', apps: (b.apps || []).map(n => ({ app: n, requiredFor: `app-${n}-required`, uninstallFor: `app-${n}-uninstall`, availableFor: `app-${n}-available` })) }; },
      '/api/group-job': b => { calls.push('job:' + b.name); return { ok: true }; } } });
    try {
      const name = await page.evaluate(() => { const a = apps[0]; a.requiredFor = []; a.availableFor = []; a.neededBy = []; a.msHint = ''; a.hasAppId = false; a.testGroup = ''; return a.name; });
      const ticks = async () => page.evaluate(() => Object.fromEntries([...document.querySelectorAll('#stdRows [data-sg]')].map(c => [c.dataset.sg, c.checked])));
      const done = page.evaluate(n => makeReady([n]).then(() => 'ended'), name);
      await page.waitForSelector('#dlgStdGroups[open]');
      const first = { ticks: await ticks(), title: await page.textContent('#stdTitle'), go: await page.textContent('#btnStdGo'), push: await page.isHidden('#stdPushRow'), note: await page.textContent('#stdNote') };
      // Only Uninstall: refused - it would install nowhere.
      await page.evaluate(() => { for (const c of document.querySelectorAll('#stdRows [data-sg]')) c.checked = c.dataset.sg === 'uninstallFor'; });
      await page.click('#btnStdGo'); await page.waitForTimeout(150);
      const refused = { open: await page.evaluate(() => document.getElementById('dlgStdGroups').open), err: await page.textContent('#stdErr') };
      await page.evaluate(() => document.getElementById('dlgStdGroups').close());
      const ended = await Promise.race([done, new Promise(r => setTimeout(() => r('hung'), 2000))]);
      check(first.ticks.requiredFor && first.ticks.uninstallFor && !first.ticks.availableFor && /^Prepare deployment: /.test(first.title) && first.go === 'Continue' && first.push && /Then: Send to Intune/.test(first.note),
        `${label}: the Standard groups dialog is its question - Required and Uninstall ticked to start, what follows below, Continue`, JSON.stringify(first));
      check(refused.open && /Required or Available/.test(refused.err) && ended === 'ended' && !calls.some(c => c.startsWith('job:')) && !(await page.evaluate(() => document.getElementById('dlgDeploy') && document.getElementById('dlgDeploy').open)),
        `${label}: Uninstall alone is refused; closed, nothing is made or sent`, JSON.stringify({ refused, ended, calls }));
      // The choice made last is what it starts with next time.
      await page.evaluate(() => localStorage.setItem('ica.stdGroupRoles', JSON.stringify(['requiredFor', 'availableFor'])));
      page.evaluate(n => makeReady([n]), name).catch(() => {});
      await page.waitForSelector('#dlgStdGroups[open]');
      const second = await ticks();
      await page.evaluate(() => document.getElementById('dlgStdGroups').close());
      check(second.requiredFor && second.availableFor && !second.uninstallFor, `${label}: the standard groups ticked last are ticked next time`, JSON.stringify(second));
      check(!errors.length, `${label}: no script errors`, errors.join(' | '));
    } finally { await ctx.close(); }
  }
  // 2.54.1: the package script editor's Save button saves the script (it ran the Platform scripts page's save - nothing happened).
  {
    const label = 'script editor', saved = [];
    const script = "# test\n$SettingsVersion = '1'\nWrite-Output 'x'\n";
    const { page, errors, ctx } = await h.open({ browser, view: 'apps', viewport: { width: 1440, height: 900 }, answers: {
      '/api/package-script': { ok: true, text: script, hash: 'h1', files: ['Install.ps1', 'Uninstall.ps1'], folder: '/data/app-packages/X' },
      '/api/package-script-check': { ok: true, valid: true, errors: [] },
      '/api/package-script-save': b => { saved.push(b); return { ok: true, hash: 'h2' }; } } });
    try {
      await page.evaluate(() => openScriptEditor({ name: 'Mozilla Firefox', file: 'Install.ps1' }));
      await page.waitForSelector('#dlgCode[open]'); await page.waitForTimeout(300);
      // 2.80.54: the open file's tab shows its whole blue border - the next tab (joined 1 px over it) covered its right edge.
      const tabEdges = await page.evaluate(() => [...document.querySelectorAll('#seTabs .setab')].filter(b => b.getAttribute('aria-pressed') === 'true').map(b => {
        const r = b.getBoundingClientRect(), y = (r.top + r.bottom) / 2;
        return { t: b.textContent, left: document.elementFromPoint(r.left + 0.5, y) === b, right: document.elementFromPoint(r.right - 0.5, y) === b };
      }));
      check(tabEdges.length === 1 && tabEdges.every(x => x.left && x.right), `${label}: the open file's tab is on top of its neighbours - its blue border shows on both sides`, JSON.stringify(tabEdges));
      await page.evaluate(() => { const t = document.getElementById('seText'); t.value = t.value.replace("'1'", "'2'"); t.dispatchEvent(new Event('input')); });
      await page.waitForFunction(() => !document.getElementById('seSave').disabled, null, { timeout: 5000 }).catch(() => {});
      await page.click('#seSave'); await page.waitForTimeout(400);
      check(saved.length === 1 && saved[0].file === 'Install.ps1' && /SettingsVersion = '2'/.test(saved[0].text) && saved[0].hash === 'h1' && /^Saved/.test(await page.textContent('#seStatus')),
        `${label}: the Save button saves the script`, JSON.stringify({ saved: saved.length, status: await page.textContent('#seStatus') }));
      // 2.79.3: a footer's text sits on the buttons' middle line - every visible text and button in the dialog's action row.
      const mid = await page.evaluate(() => {
        const row = document.querySelector('#dlgCode .actions'), c = r => (r.top + r.bottom) / 2;
        const btn = c(document.getElementById('seSave').getBoundingClientRect());
        return [...row.querySelectorAll('span, button')].filter(x => x.offsetParent && x.textContent.trim()).map(x => ({ t: x.textContent.trim().slice(0, 20), off: Math.round(Math.abs(c(x.getBoundingClientRect()) - btn)) })).filter(x => x.off > 2);
      });
      check(!mid.length, `${label}: the hint and the buttons share one middle line`, JSON.stringify(mid));
      // 2.79.3: changed, then another file's tab: Save is offered beside Discard - and saves before moving on.
      await page.evaluate(() => { const t = document.getElementById('seText'); t.value = t.value.replace("'2'", "'3'"); t.dispatchEvent(new Event('input')); });
      await page.waitForTimeout(300);
      await page.evaluate(() => { const b = [...document.querySelectorAll('#seTabs .setab')].find(x => x.textContent === 'Uninstall.ps1'); b.click(); });
      await page.waitForSelector('#dlgAsk[open]', { timeout: 3000 }).catch(() => {});
      const askState = await page.evaluate(() => ({ ok: document.getElementById('askOk').textContent, alt: document.getElementById('askAlt').hidden ? '' : document.getElementById('askAlt').textContent }));
      await page.click('#askOk'); await page.waitForTimeout(600);
      check(askState.ok === 'Save' && askState.alt === 'Discard' && saved.length === 2 && /SettingsVersion = '3'/.test(saved[1].text), `${label}: switching files with changes offers Save (and Discard) - Save saves first`, JSON.stringify({ askState, saved: saved.length }));
      check(!errors.length, `${label}: no script errors`, errors.join(' | '));
    } finally { await ctx.close(); }
  }
  // 2.80.54: the detection rule as a tab beside the package's files - set apart (its own font, a dashed border), only
  // for the app open in the editor with a script rule edited as text; switching applies it and the editor stays open.
  for (const own of [true, false]) {
    const label = `detection tab${own ? '' : ' (generated rule)'}`;
    const files = { 'Install.ps1': "# install\n$SettingsVersion = '1'\nexit 0\n", 'Uninstall.ps1': '# uninstall\nexit 0\n' };
    const { page, errors, ctx } = await h.open({ browser, view: 'apps', viewport: { width: 1440, height: 900 }, answers: {
      '/api/detection-blocks': { ok: true, own, form: own ? 'none' : 'managed', blocks: own ? [] : [{ part: 'detection', kind: 'lock', label: 'Rule', text: 'Script: winget list' }] },
      '/api/package-script': b => files[b.file] ? { ok: true, text: files[b.file], hash: 'h', files: Object.keys(files), folder: '/data/app-packages/X' } : { ok: false, error: 'none' },
      '/api/package-script-check': { ok: true, valid: true, errors: [] } } });
    try {
      await page.evaluate(() => openEditor('Mozilla Firefox')); await page.waitForSelector('#dlgApp[open]'); await page.waitForTimeout(600);
      await page.evaluate(() => { $('xType').value = 'Script'; $('xType').dispatchEvent(new Event('change')); $('xScript').value = "if (Test-Path 'C:\\x.exe') { 'Installed' }"; refreshDetectionBlocks(); });
      await page.waitForTimeout(500);
      await page.evaluate(() => openScriptEditor({ name: 'Mozilla Firefox', file: 'Install.ps1' })); await page.waitForSelector('#dlgCode[open]'); await page.waitForTimeout(300);
      const tabs = () => page.evaluate(() => [...document.querySelectorAll('#seTabs .setab')].map(b => b.textContent + (b.getAttribute('aria-pressed') === 'true' ? '*' : '')).join('|'));
      const first = await tabs();
      if (!own) {
        check(first === 'Install.ps1*|Uninstall.ps1', `${label}: no tab while the rule is generated (shown read-only in the editor)`, first);
        check(!errors.length, `${label}: no script errors`, errors.join(' | '));
        continue;
      }
      const look = await page.evaluate(() => {
        const b = document.querySelector('#seTabs .setrule'), f = document.querySelector('#seTabs .setab:not(.setrule)'), prev = b.previousElementSibling;
        const cs = getComputedStyle(b), cf = getComputedStyle(f);
        return { font: cs.fontFamily !== cf.fontFamily, dashed: cs.borderTopStyle === 'dashed' && cf.borderTopStyle === 'solid', gap: Math.round(b.getBoundingClientRect().left - prev.getBoundingClientRect().right), round: getComputedStyle(prev).borderTopRightRadius !== '0px', title: b.title };
      });
      check(first === 'Install.ps1*|Uninstall.ps1|Detection rule' && look.font && look.dashed && look.gap >= 6 && look.round && /not a file/.test(look.title),
        `${label}: beside the files, set apart - its own font, a dashed border, a gap, the last file's corner round`, JSON.stringify({ first, look }));
      await page.click('#seTabs .setrule'); await page.waitForTimeout(400);
      const det = await page.evaluate(() => ({ title: $('seTitle').textContent, save: $('seSave').textContent, prev: $('sePrev').hidden, text: $('seText').value, edge: (() => { const b = document.querySelector('#seTabs .setrule'), r = b.getBoundingClientRect(), y = (r.top + r.bottom) / 2; return document.elementFromPoint(r.left + 0.5, y) === b && document.elementFromPoint(r.right - 0.5, y) === b; })() }));
      check(await tabs() === 'Install.ps1|Uninstall.ps1|Detection rule*' && det.title === 'Detection rule - Mozilla Firefox' && det.save === 'Apply' && det.prev && /x\.exe/.test(det.text) && det.edge,
        `${label}: the rule open - its script, Apply, the files still beside it`, JSON.stringify({ tabs: await tabs(), det }));
      // Typed in, then a file's tab: Apply or Discard asked; Apply puts it into the app and the file opens.
      await page.evaluate(() => { const t = $('seText'); t.value += "\n# checked"; t.dispatchEvent(new Event('input')); });
      await page.waitForFunction(() => !$('seSave').disabled, null, { timeout: 5000 }).catch(() => {});
      await page.evaluate(() => [...document.querySelectorAll('#seTabs .setab')].find(b => b.textContent === 'Uninstall.ps1').click());
      await page.waitForSelector('#dlgAsk[open]', { timeout: 3000 }).catch(() => {});
      const askOk = await page.evaluate(() => $('askOk').textContent);
      await page.click('#askOk'); await page.waitForTimeout(600);
      const after = await page.evaluate(() => ({ open: $('dlgCode').open, title: $('seTitle').textContent, applied: /# checked/.test($('xScript').value) }));
      check(askOk === 'Apply' && after.open && after.title === 'Uninstall.ps1 - Mozilla Firefox' && after.applied && await tabs() === 'Install.ps1|Uninstall.ps1*|Detection rule',
        `${label}: going on to a file applies the rule (asked first) and opens the file`, JSON.stringify({ askOk, after }));
      // The app editor closed: the tab goes (Apply has nowhere to write).
      await page.evaluate(() => { $('dlgCode').close(); $('dlgApp').close(); openScriptEditor({ name: 'Mozilla Firefox', file: 'Install.ps1' }); }); await page.waitForTimeout(400);
      check(await tabs() === 'Install.ps1*|Uninstall.ps1', `${label}: no tab without the app open in the editor`, await tabs());
      check(!errors.length, `${label}: no script errors`, errors.join(' | '));
    } finally { await ctx.close(); }
  }
  // 2.80.56: the other pages simplified - nothing cut with the side panel open, Send all waiting in the toolbar, Releases
  // quiet where nothing runs, the device's head and list, a group's lone role count, Settings' prerequisites beside Connection.
  {
    const label = 'simplified pages';
    const { page, errors, ctx } = await h.open({ browser, view: 'apps', viewport: { width: 1440, height: 900 }, answers: { '/api/app-check': { ok: true, findings: [], checked: [] } } });
    try {
      await page.waitForSelector('#gridBody tr[data-name]', { state: 'attached' }); await page.waitForTimeout(500);
      const tb = await page.evaluate(() => { const b = document.querySelector('#sendAllBox .sendall'); return { inBar: !!(b && b.closest('.toolbar')), primary: !!(b && b.classList.contains('primary')) }; });
      check(tb.inBar && !tb.primary, `${label}: Send all waiting is in the toolbar beside Send to Intune - not a second blue button`, JSON.stringify(tb));
      await page.evaluate(() => { selected.clear(); selected.add('Mozilla Firefox'); renderApps(); updatePanel(); }); await page.waitForTimeout(800);
      // 2.80.79: the stage whole; a long newer version may be cut (…) - its tooltip has all of it.
      const longV = await page.evaluate(() => [...document.querySelectorAll('#grid .vcell .pill.newer')].filter(p => p.offsetParent && p.scrollWidth > p.clientWidth + 1 && !(p.title || p.closest('[title]'))).map(p => p.textContent));
      check(!longV.length, `${label}: a long newer version cut short has a tooltip with all of it`, JSON.stringify(longV));
      const cut = await page.evaluate(() => [...document.querySelectorAll('#gridBody td.stagecol .pill')].filter(p => p.offsetParent && (p.scrollWidth > p.clientWidth + 1 || p.getBoundingClientRect().right > p.closest('td').getBoundingClientRect().right + 1)).map(p => p.textContent));
      check(!cut.length, `${label}: with an app selected a stage and a newer or pilot version show whole`, JSON.stringify(cut));
      // Releases: no green Everyone on every row; the column says Older.
      await page.evaluate(() => { selected.clear(); updatePanel(); showView('updates'); }); await page.waitForTimeout(900);
      const rel = await page.evaluate(() => ({ greens: [...document.querySelectorAll('#gridBody .rollcell .pill.ok')].filter(p => p.textContent === 'Everyone').length, quiet: [...document.querySelectorAll('#gridBody .rollcell .muted')].some(x => x.textContent === 'everyone'), older: ![...document.querySelectorAll('#grid th')].some(t => t.textContent.trim() === 'Older') && [...document.querySelectorAll('#grid th')].some(t => t.textContent.trim() === 'Installed') }));
      check(!rel.greens && rel.quiet && rel.older, `${label}: Releases says "everyone" quietly where no release runs; older versions are in Installed (2.80.79: no Older column)`, JSON.stringify(rel));
      // An app's check: no "Checked: ." when the answer names none.
      await page.evaluate(() => openAppPage('Mozilla Firefox', 'overview')); await page.waitForTimeout(1200);
      const ck = await page.evaluate(() => document.getElementById('apBody').textContent.includes('Checked: .'));
      check(!ck, `${label}: an app's check doesn't say "Checked: ." when it names nothing`);
      // A device: Help the user... in More; the group an app comes through under its role; short chip labels.
      await page.evaluate(() => { showView('devices'); devSearch(); openDevicePage('d1'); }); await page.waitForTimeout(1200);
      await page.click('#btnDevMore'); await page.waitForTimeout(200);
      const dev = await page.evaluate(() => ({ helpOut: !!$('btnDevHelp').offsetParent, inMenu: [...document.querySelectorAll('.menu:not([hidden]) [role=menuitem]')].some(b => /Help the user/.test(b.textContent)), sum: !!$('btnDevSummary').offsetParent,
        // 2.80.69: the group on the role's tooltip, written under it only where it isn't the usual one (a block then).
        via: (() => { const cells = [...document.querySelectorAll('#devApps td.devassign')], lines = cells.map(c => c.querySelector('.why')).filter(Boolean);
          return cells.length > 2 && cells.every(c => /^via /.test(c.querySelector('.pill').title)) && lines.length > 0 && lines.length < cells.length / 2 && lines.every(w => getComputedStyle(w).display === 'block') ? 'ok' : JSON.stringify({ cells: cells.length, lines: lines.length }); })(), chips: [...document.querySelectorAll('#devChips .chip')].map(c => c.firstChild.textContent.trim()) }));
      await page.keyboard.press('Escape');
      check(!dev.helpOut && dev.inMenu && dev.sum && dev.via === 'ok' && dev.chips.includes('Not synced 7+ days'), `${label}: a device's Help the user... is in More (Error summary stays out), its app's group on the role (under it where it isn't the usual one), short chip labels`, JSON.stringify(dev));
      // Groups: one role only - no lone "Required 17" over the table.
      await page.evaluate(() => { showView('groups'); openGroup('intune-appgroup-win-device-standard'); }); await page.waitForTimeout(900);
      const gr = await page.evaluate(() => { const roles = new Set([...document.querySelectorAll('#gUses tr td:nth-child(2)')].map(t => t.textContent.trim()).filter(Boolean)); return { roles: roles.size, chips: $('gRoles').hidden ? 0 : $('gRoles').children.length }; });
      check(gr.roles > 1 ? gr.chips === gr.roles : gr.chips === 0, `${label}: a group's role counts only when it has two or more roles`, JSON.stringify(gr));
      // 2.80.76: Settings is the server version's only - no Prerequisites card (the image has the modules), no desktop-only part.
      await page.evaluate(() => showView('settings')); await page.waitForTimeout(500);
      const st = await page.evaluate(() => ({ prereq: !!document.getElementById('btnPrereqCheck'), desk: document.querySelectorAll('.desktoponly, .serveronly').length, guide: !!$('guideCard') }));
      check(!st.prereq && !st.desk && st.guide, `${label}: Settings has the setup guide and nothing only the desktop app had`, JSON.stringify(st));
      check(!errors.length, `${label}: no script errors`, errors.join(' | '));
    } finally { await ctx.close(); }
  }
  // 2.80.57: Settings - the default hardware minimums one line, What it found only with the lookup on, the Activity log folded.
  {
    const label = 'settings folds';
    const { page, errors, ctx } = await h.open({ browser, view: 'settings', viewport: { width: 1440, height: 900 }, answers: { '/api/software': { ok: true, items: [] } } });
    try {
      await page.evaluate(() => document.getElementById('stab-defaults').click()); await page.waitForTimeout(400);
      const hw = await page.evaluate(() => ({ open: $('dHwFold').open, sum: $('dHwSum').textContent, disk: $('dDisk').checkVisibility(), time: $('dTime').checkVisibility() }));
      await page.evaluate(() => { $('dHwFold').open = true; $('dMem').value = '4096'; $('dMem').dispatchEvent(new Event('input', { bubbles: true })); }); await page.waitForTimeout(100);
      const hw2 = await page.evaluate(() => $('dHwSum').textContent);
      check(!hw.open && hw.sum === '- none' && !hw.disk && hw.time && /memory 4096 MB/.test(hw2), `${label}: Apps & defaults folds the hardware minimums (none set) into one line that says what is set`, JSON.stringify({ hw, hw2 }));
      await page.evaluate(() => document.getElementById('stab-security').click()); await page.waitForTimeout(600);
      const sec = await page.evaluate(() => ({ off: !$('rpCve').checked, hidden: $('secFoundCard').hidden }));
      await page.evaluate(() => { $('rpCve').checked = true; $('rpCve').dispatchEvent(new Event('change', { bubbles: true })); }); await page.waitForTimeout(100);
      const sec2 = await page.evaluate(() => !$('secFoundCard').hidden);
      check(sec.off && sec.hidden && sec2, `${label}: Security shows What it found only once the lookup is on`, JSON.stringify({ sec, sec2 }));
      await page.evaluate(() => document.getElementById('stab-diagnostics').click()); await page.waitForTimeout(300);
      const lg = await page.evaluate(() => ({ closed: !$('jobLogFold').open, head: !!$('jobLogFold').querySelector('summary h2') }));
      await page.evaluate(() => { $('jobLog').textContent += '\n10:00 Test connection: ok'; }); await page.waitForTimeout(100);
      const lg2 = await page.evaluate(() => $('jobLogFold').open);
      check(lg.closed && lg.head && lg2, `${label}: Help & diagnostics' Activity starts folded and opens when something is written to it`, JSON.stringify({ lg, lg2 }));
      check(!errors.length, `${label}: no script errors`, errors.join(' | '));
    } finally { await ctx.close(); }
  }
  // 2.80.58: the app's page - one status card (the release's stages and the check in it), three tiles (Version, Devices,
  // Assignments with the pilot's groups), Intune's details one line at the foot, Settings in five plain rows. The side panel
  // keeps its own layout.
  for (const dark of [false, true]) {
    const label = `app page${dark ? ' dark' : ''}`;
    const { page, errors, ctx } = await h.open({ browser, view: 'apps', viewport: { width: 1440, height: 900 }, dark, answers: { '/api/app-check': { ok: true, findings: [], checked: ['detection', 'restart'] } } });
    try {
      await page.waitForSelector('#gridBody tr[data-name]', { state: 'attached' }); await page.waitForTimeout(500);
      await page.evaluate(() => openAppPage('Mozilla Firefox', 'overview')); await page.waitForTimeout(1500);
      const ov = await page.evaluate(() => {
        const o = document.querySelector('.apoverview'), card = o.querySelector(':scope > .pcard.apstatus');
        const tiles = [...o.querySelectorAll(':scope > .pfacts > .psec')].map(x => x.querySelector('h3').textContent);
        const foot = [...o.querySelectorAll(':scope > .apfoot > .kv > .k')].map(x => x.textContent);
        const ckRows = [...o.querySelectorAll('.apck .ckrow > .k')].map(x => x.textContent);
        const devRow = [...o.querySelectorAll('.apck .ckrow')].find(x => x.querySelector('.k').textContent === 'Devices');
        const pil = o.querySelector('.appilot');
        const r = [...o.querySelectorAll(':scope > .pfacts > .psec')].map(x => x.getBoundingClientRect());
        return { card: !!card, ck: !!(card && card.querySelector('.apck')), tiles: tiles.join('|'), foot: foot.join('|'), pilot: pil ? pil.textContent : '', row: r.length === 2 && Math.max(...r.map(x => x.top)) - Math.min(...r.map(x => x.top)) < 2 && Math.abs(r[1].right - o.getBoundingClientRect().right) < 4,
          ckRows: ckRows.join('|'), devLink: !!(devRow && devRow.querySelector('.linkbtn')), devText: devRow ? devRow.textContent : '',
          noRelease: !o.querySelector(':scope > .prelease'), noInIntuneHead: ![...o.querySelectorAll('h3')].some(h => h.textContent === 'In Intune'),
          others: [...document.querySelectorAll('#apBody > .apsec:not([hidden])')].map(x => x.id).join('|') };
      });
      // 2.80.83: two tiles out to the right edge, the Devices tile a row of the status card, nothing at the foot, only the Overview shown.
      check(ov.card && ov.ck && ov.tiles === 'Version|Assignments' && ov.row && !ov.foot && /^Check\|Devices/.test(ov.ckRows) && ov.devLink && /installed/.test(ov.devText) && ov.noRelease && ov.noInIntuneHead && ov.others === 'apsec-overview',
        `${label}: one status card (Check, Devices rows), two tiles side by side to the right edge (Version, Assignments), no foot line - only the Overview on its tab (2.80.83)`, JSON.stringify(ov));
      await page.evaluate(() => { const b = [...document.querySelectorAll('.apck .ckrow')].find(x => x.querySelector('.k').textContent === 'Devices'); b.querySelector('.linkbtn').click(); }); await page.waitForTimeout(1200);
      const dv = await page.evaluate(() => ({ shown: [...document.querySelectorAll('#apBody > .apsec:not([hidden])')].map(x => x.id).join('|'), mark: (document.querySelector('.aptab[aria-current]') || {}).id, rows: document.querySelectorAll('#apsec-devices tbody tr').length }));
      check(dv.shown === 'apsec-devices' && dv.mark === 'aptab-devices' && dv.rows > 0, `${label}: the Devices row opens the Devices tab - it alone, read when opened (2.80.83)`, JSON.stringify(dv));
      await page.click('#aptab-settings'); await page.waitForTimeout(1200);
      check(/^Pilot 133\.0\.3/.test(ov.pilot) && /intune-appgroup-win-device-pilot/.test(ov.pilot) && /its own app in Intune/.test(ov.pilot), `${label}: an app in pilot shows its pilot release's groups beside its own`, ov.pilot);
      const st = await page.evaluate(() => [...document.querySelectorAll('#apsec-settings .apfact > .k')].map(x => x.textContent).join('|'));
      // 2.80.67: a Winget app's commands are winget's own - no row of their own (Installs says winget).
      check(st === 'Installs|Detection rule|Requirements|Dependencies|In Intune', `${label}: Settings in plain rows - a Winget app's generated commands without a row; In Intune last (2.80.83)`, st);
      const ii = await page.evaluate(() => { const r = document.querySelector('#apsec-settings .apfact.apintune'); return r ? { id: !!r.querySelector('code.appid'), btns: r.querySelectorAll('.idacts button[aria-label]').length, tip: r.querySelector('.v').title } : null; });
      check(ii && ii.id && ii.btns === 2 && /^Sent to Intune: /.test(ii.tip), `${label}: Settings' In Intune row - the App ID, Copy and Open in Intune, when each part was sent in its tooltip (2.80.83)`, JSON.stringify(ii));
      const tt = await page.evaluate(() => document.getElementById('aptab-test').hidden);
      check(tt, `${label}: no Test tab while no test runs (2.80.83)`, String(tt));
      check(!errors.length, `${label}: no script errors`, errors.join(' | '));
    } finally { await ctx.close(); }
  }
  // 2.80.59: one look - a state is a round badge with a dot (the list, Home, a device's apps), a group a quiet tag in the
  // code font, every part of an app's page a card.
  for (const dark of [false, true]) {
    const label = `one look${dark ? ' dark' : ''}`;
    const { page, errors, ctx } = await h.open({ browser, view: 'home', viewport: { width: 1440, height: 900 }, dark });
    try {
      await page.waitForTimeout(900);
      const badge = sel => page.evaluate(sel => [...document.querySelectorAll(sel)].filter(p => p.offsetParent).slice(0, 6).map(p => { const c = getComputedStyle(p), d = getComputedStyle(p, '::before'); return { r: Math.abs(parseFloat(c.borderTopLeftRadius) - 6) <= 1, dot: d.content !== 'none' && d.width === '6px' || (d.position === 'absolute' && parseFloat(d.width) <= 8), tint: c.backgroundColor !== 'rgba(0, 0, 0, 0)' }; }), sel);
      const home = await badge('#homeList .pill.fixw');
      await page.evaluate(() => showView('apps')); await page.waitForTimeout(900);
      const list = await badge('#gridBody td.stagecol .pill');
      const ver = await page.evaluate(() => { const p = [...document.querySelectorAll('#grid .vcell .pill.newer')].find(x => x.offsetParent); return p ? getComputedStyle(p, '::before').content : 'none'; });
      await page.evaluate(() => { showView('devices'); devSearch(); openDevicePage('d1'); }); await page.waitForTimeout(1200);
      const dev = await badge('#devApps .pill');
      const all = [...home, ...list, ...dev];
      check(all.length >= 6 && all.every(x => x.r && x.dot && x.tint) && (ver === 'none' || ver === 'normal'), `${label}: every state one badge - the buttons' corners (2.80.60: 6px), a dot and its colour (Home, the list, a device) - a version pill without a dot`, JSON.stringify({ home: home.length, list: list.length, dev: dev.length, bad: all.filter(x => !(x.r && x.dot && x.tint)).length, ver }));
      await page.evaluate(() => { showView('apps'); openAppPage('Mozilla Firefox', 'overview'); }); await page.waitForTimeout(1500);
      // 2.80.83: one part per tab - each tab's part a card.
      const cards = [];
      for (const t of ['settings', 'devices', 'versions', 'activity']) { await page.click('#aptab-' + t); await page.waitForTimeout(600); cards.push(...await page.evaluate(() => [...document.querySelectorAll('.apbody .apsec:not([hidden])')].map(d => { const c = getComputedStyle(d); return parseFloat(c.borderTopLeftRadius) <= 3 && c.borderTopStyle === 'solid' && c.backgroundColor !== 'rgba(0, 0, 0, 0)'; }))); }
      const tag = await page.evaluate(() => { const t = document.querySelector('.apoverview .chip.tag .t'); const mono = getComputedStyle(document.documentElement).getPropertyValue('--mono').trim(); return { font: t ? getComputedStyle(t).fontFamily : '', mono, same: !!t && getComputedStyle(t).fontFamily.replace(/["']/g, '') === mono.replace(/["']/g, '') }; });
      check(cards.length >= 3 && cards.every(Boolean) && tag.same,
        `${label}: every part of an app's page a card; a group a tag in the code font`, JSON.stringify({ cards, tag }));
      check(!errors.length, `${label}: no script errors`, errors.join(' | '));
    } finally { await ctx.close(); }
  }
  // 2.80.60: Apps > Uninstalls - every uninstall in one place: a program taken off devices (its counts from the list), an
  // app with an uninstall group and an app being retired (from the server), each with its progress and next step.
  for (const dark of [false, true]) {
    const label = `uninstalls${dark ? ' dark' : ''}`;
    const { page, errors, ctx } = await h.open({ browser, view: 'apps', viewport: { width: 1440, height: 900 }, dark, answers: {
      '/api/uninstalls': { ok: true, connected: true, items: [
        { name: 'Zoom Workplace', kind: 'group', groups: ['zoom-workplace-uninstall'], inIntune: true, progress: { total: 3, removed: 2, failed: 1, still: 0, pending: 0, done: false }, note: '' },
        { name: 'Fabrikam Timesheet', kind: 'retire', since: '2026-12-01', groups: ['g1', 'g2'], progress: { total: 101, removed: 101, failed: 0, still: 0, other: 0, done: true }, note: '' },
        // 2.80.68: an uninstall group with nobody in it - nothing to do, not running.
        { name: 'Contoso Printer', kind: 'group', groups: ['contoso-printer-uninstall'], inIntune: true, progress: { total: 0, removed: 0, failed: 0, still: 0, pending: 0, done: false, empty: true }, note: '' }] },
      // 2.80.62: the apps retired already - the Retired chip (the Retired apps dialog before), Restore on each.
      '/api/retired-list': { ok: true, apps: [{ id: 'r1', name: 'Contoso Legacy Viewer', retired: '2026-11-03' }] },
      '/api/retired-restore': b => ({ ok: b.id === 'r1', name: 'Contoso Legacy Viewer', error: 'no' }) } });
    try {
      await page.waitForSelector('#gridBody tr[data-name]', { state: 'attached' }); await page.waitForTimeout(500);
      await page.evaluate(() => { apps.push({ name: 'Remove 7-Zip', hasAppId: true, requiredFor: ['sg-remove-7-zip'], groups: [] }); instCounts = { ...(instCounts || {}), 'Remove 7-Zip': { installed: 4, failed: 0, pending: 1, notInstalled: 0 } }; });
      await page.click('#segUninstalls'); await page.waitForTimeout(900);
      const u = await page.evaluate(() => ({ shown: !$('viewUninstalls').hidden, rows: [...document.querySelectorAll('#unRows tr')].map(r => [...r.children].map(c => c.textContent.trim()).join(' | ')), n: $('segUninstallsN').textContent,
        steps: [...document.querySelectorAll('#unRows .unstep button')].map(b => b.textContent), fits: (() => { const b = document.querySelector('#viewUninstalls .tablewrap'); return b.scrollWidth <= b.clientWidth + 1; })() }));
      const r7 = u.rows.find(r => r.startsWith('Remove 7-Zip')) || '', rz = u.rows.find(r => r.startsWith('Zoom')) || '', rf = u.rows.find(r => r.startsWith('Fabrikam')) || '';
      check(u.shown && /Program off devices/.test(r7) && /4 of 5 removed/.test(r7) && /1 pending/.test(r7) && /Uninstall group/.test(rz) && /2 of 3 removed/.test(rz) && /1 failed/.test(rz) && /Retire/.test(rf) && /101 of 101 removed/.test(rf) && /done/.test(rf),
        `${label}: a program taken off devices, an app with an uninstall group and one being retired - each with how far it is`, JSON.stringify(u.rows));
      // 2.80.68: an empty group says so (not "0 of 0 removed") and isn't counted; the bars show (set through the DOM - the
      // page allows no style attribute).
      const ex = await page.evaluate(() => { const r = [...document.querySelectorAll('#unRows tr')].find(t => t.textContent.startsWith('Contoso Printer'));
        const zoom = [...document.querySelectorAll('#unRows tr')].find(t => t.textContent.startsWith('Zoom')); const i = zoom && zoom.querySelector('.unbar i');
        return { empty: r ? r.querySelector('.unprog').textContent : '', bar: i ? Math.round(i.getBoundingClientRect().width) : -1, chips: [...document.querySelectorAll('#unChips .chip')].map(c => c.textContent).join('|') }; });
      check(ex.empty === 'nobody in its uninstall group' && ex.bar > 40 && /^All 4\|2 running/.test(ex.chips), `${label}: an uninstall group with nobody in it says so and isn't running; the progress bars show`, JSON.stringify(ex));
      check(u.steps.includes('Add devices...') && u.steps.includes('See why...') && u.steps.includes('Finish retire...') && u.n === '2' && u.fits, `${label}: each its next step (Add devices, See why, Finish retire); the segment counts the running ones; the table fits`, JSON.stringify(u));
      // Retired: its chip, the app with its date and Restore; nothing counted as running. More > Retired apps opens it here.
      const rt = await page.evaluate(async () => { showView('apps'); await openRetired(); await new Promise(r => setTimeout(r, 600));
        const chip = [...document.querySelectorAll('#unChips .chip')].find(c => /retired/.test(c.textContent));
        return { shown: !$('viewUninstalls').hidden, chip: chip && chip.textContent, pressed: chip && chip.getAttribute('aria-pressed'), rows: [...document.querySelectorAll('#unRows tr')].map(r => r.textContent),
          steps: [...document.querySelectorAll('#unRows .unstep button')].map(b => b.textContent), n: $('segUninstallsN').textContent, dialog: !!document.getElementById('dlgRetired') }; });
      check(rt.shown && rt.chip === '1 retired' && rt.pressed === 'true' && rt.rows.length === 1 && /Contoso Legacy Viewer/.test(rt.rows[0]) && /2026-11-03/.test(rt.rows[0]) && rt.steps.join() === 'Restore' && rt.n === '2' && !rt.dialog,
        `${label}: Retired apps - a chip in Uninstalls (no dialog): each with its date and Restore; not counted as running`, JSON.stringify(rt));
      check(!errors.length, `${label}: no script errors`, errors.join(' | '));
    } finally { await ctx.close(); }
  }
  // 2.80.63: Software read once - left while Intune is read and back, it waits for that read (it started a second one).
  {
    const label = 'software read once'; let calls = 0;
    const { page, errors, ctx } = await h.open({ browser, view: 'apps', viewport: { width: 1440, height: 900 }, answers: {
      '/api/software': () => { calls++; return new Promise(res => setTimeout(() => res({ ok: true, at: new Date().toISOString(), items: [{ name: 'Contoso Notes', publisher: 'Contoso', devices: 3, versions: [{ id: 'c1', version: '1.0', devices: 3 }], app: '' }] }), 2500)); } } });
    try {
      await page.waitForSelector('#gridBody tr[data-name]', { state: 'attached' });
      await page.evaluate(() => showView('software')); await page.waitForTimeout(500);
      await page.evaluate(() => showView('apps')); await page.waitForTimeout(500);
      await page.evaluate(() => showView('software')); await page.waitForTimeout(3000);
      const sw = await page.evaluate(() => [...document.querySelectorAll('#swRows tr')].map(r => r.textContent).join(' | '));
      check(calls === 1 && /Contoso Notes/.test(sw), `${label}: left and back while it is read - one read, its rows shown`, JSON.stringify({ calls, sw }));
      check(!errors.length, `${label}: no script errors`, errors.join(' | '));
    } finally { await ctx.close(); }
  }
  // 2.80.85: a label with text beside it, on an app's page - level by their boxes: the same with a font whose text sits
  // higher (Windows' Segoe UI does; inline, the text was off by the font's measures).
  {
    const label = 'text beside a label';
    const { page, errors, ctx } = await h.open({ browser, view: 'apps', viewport: { width: 1440, height: 900 }, answers: { '/api/app-check': { ok: true, level: 'warn', items: [{ level: 'warn', text: 'A restart is asked for after each install.' }], checked: ['detection', 'restart', 'dependencies', 'known problems'], cveOn: true, cves: { product: 'mozilla:firefox', checked: true, at: '2026-12-30T02:00:00Z', count: 1, max: 9.8, version: '133.0', items: [{ id: 'CVE-2026-1', score: 9.8, text: 'x' }] } } } });
    try {
      await page.waitForSelector('#gridBody tr[data-name]', { state: 'attached' });
      for (const [tab, least] of [['overview', 3], ['activity', 3], ['devices', 1]]) {
        await page.evaluate(t => openAppPage('Mozilla Firefox', t), tab);
        await page.waitForSelector(`#apsec-${tab} .pline, #apsec-${tab} .whenline .stale`, { timeout: 8000 }).catch(() => {}); await page.waitForTimeout(500);
        for (const font of ['', 'DejaVu Sans', 'serif']) {
          const m = await page.evaluate(([t, f]) => {
            const s = new CSSStyleSheet(); if (f) s.replaceSync(`* { font-family: ${f === 'serif' ? f : `"${f}"`} !important; }`); document.adoptedStyleSheets = [s];
            const off = []; let n = 0;
            for (const p of document.querySelectorAll(`#apsec-${t} .pill, #apsec-${t} .stale`)) {
              if (!p.checkVisibility()) continue;
              for (const x of [p.previousSibling, p.nextSibling]) {
                if (!x || !x.textContent.trim() || (x.matches && x.matches('.pill, .btn, .stale'))) continue;
                const g = document.createRange(); g.selectNodeContents(x); const b = p.getBoundingClientRect(), q = [...g.getClientRects()].find(r => r.width && r.height && r.top < b.bottom && r.bottom > b.top);
                if (!q) continue; n++; const d = (q.top + q.bottom - b.top - b.bottom) / 2; if (Math.abs(d) > 1.25) off.push(`${p.textContent} / ${x.textContent.trim().slice(0, 20)}: ${d.toFixed(1)}`);
              }
            }
            document.adoptedStyleSheets = []; return { n, off };
          }, [tab, font]);
          check(m.n >= least && !m.off.length, `${label}: ${tab}, ${font || "the page's font"} (${m.n})`, m.off.join('; '));
        }
      }
      check(!errors.length, `${label}: no script errors`, errors.join(' | '));
    } finally { await ctx.close(); }
  }
  // 2.80.85: Software - winget's newer version in a column of its own, sorted by how many devices have an older one; the
  // rows level with their labels, an open row across the whole table.
  {
    const label = 'software, newer in winget';
    const item = (name, devices, vers, outdated, winget) => ({ name, publisher: 'Contoso', devices, versions: vers.map((v, i) => ({ id: name + i, version: v, devices: 1 })), app: '', outdated, winget: winget ? { id: 'C.' + name, version: winget } : null });
    const { page, errors, ctx } = await h.open({ browser, view: 'apps', viewport: { width: 1440, height: 900 }, answers: {
      '/api/software': { ok: true, wingetRead: true, at: new Date().toISOString(), items: [item('Alpha', 9, ['1.0', '2.0'], 2, '162.0.2'), item('Beta', 8, ['7.0'], 0, '7.0'), item('Gamma', 7, ['72.0.2'], 7, '162.0.2')] } } });
    try {
      await page.waitForSelector('#gridBody tr[data-name]', { state: 'attached' });
      await page.evaluate(() => showView('software')); await page.waitForSelector('#swRows tr.swrow'); await page.waitForTimeout(300);
      const m = await page.evaluate(() => {
        const at = [...document.querySelectorAll('.swtable thead th')].findIndex(t => t.dataset.swsort === 'winget');
        const rows = () => [...document.querySelectorAll('#swRows tr.swrow')], cells = i => rows().map(r => r.cells[i].textContent).join('|');
        const out = { head: document.querySelectorAll('.swtable thead th')[at].textContent, newer: cells(at), vers: cells(at - 1), n: rows()[0].cells.length === document.querySelectorAll('.swtable thead th').length };
        out.off = rows().flatMap(r => { const p = r.querySelector('td > .pill'); if (!p) return []; const b = p.getBoundingClientRect(), g = document.createRange(); return [...r.cells].filter(c => c.textContent).map(c => { g.selectNodeContents(c); const q = g.getBoundingClientRect(); return Math.abs((q.top + q.bottom - b.top - b.bottom) / 2); }).filter(d => d > 1.25); });
        document.querySelector('.swtable th[data-swsort="winget"] button').click(); out.sorted = cells(0);
        rows()[0].click(); out.span = document.querySelector('#swRows tr.swdetail td').colSpan === document.querySelectorAll('.swtable thead th').length;
        const w = document.querySelector('#viewSoftware .tablewrap'); out.over = w.scrollWidth - w.clientWidth;
        return out;
      });
      check(m.head === 'Newer in winget' && m.newer === '162.0.2||162.0.2' && m.vers === '2 versions|7.0|72.0.2' && m.n && !m.off.length && m.sorted === 'Gamma|Alpha|Beta' && m.span && m.over <= 0,
        `${label}: its own column, sorted by devices with an older one, level with the row's text`, JSON.stringify(m));
      check(!errors.length, `${label}: no script errors`, errors.join(' | '));
    } finally { await ctx.close(); }
  }
  // 2.80.63: the last read kept on disk - shown at once (stale), read anew behind it and swapped in.
  {
    const label = 'software kept'; const seen = [];
    const item = n => ({ name: n, publisher: 'Contoso', devices: 2, versions: [{ id: n, version: '1.0', devices: 2 }], app: '' });
    const { page, errors, ctx } = await h.open({ browser, view: 'apps', viewport: { width: 1440, height: 900 }, answers: {
      '/api/software': b => { seen.push(!!b.fresh); return b.fresh ? new Promise(res => setTimeout(() => res({ ok: true, at: new Date().toISOString(), items: [item('Contoso New')] }), 1500)) : { ok: true, stale: true, at: '2026-12-20T08:00:00Z', items: [item('Contoso Kept')] }; } } });
    try {
      await page.waitForSelector('#gridBody tr[data-name]', { state: 'attached' });
      await page.evaluate(() => showView('software')); await page.waitForTimeout(500);
      const first = await page.evaluate(() => ({ rows: $('swRows').textContent, note: $('swNote').textContent }));
      await page.waitForTimeout(1800);
      const then = await page.evaluate(() => ({ rows: $('swRows').textContent, note: $('swNote').textContent }));
      check(/Contoso Kept/.test(first.rows) && /reading it anew/.test(first.note) && /Contoso New/.test(then.rows) && !/Contoso Kept/.test(then.rows) && !/reading it anew/.test(then.note) && seen.join() === 'false,true',
        `${label}: the list from before at once, read anew behind it and swapped in`, JSON.stringify({ first, then, seen }));
      check(!errors.length, `${label}: no script errors`, errors.join(' | '));
    } finally { await ctx.close(); }
  }
  // 2.80.63: Assign apps from a group - the Apps list's Add groups dialog with the apps to choose (its own dialog before):
  // the group ticked as Required, the apps that have it said so; Assign sends those apps and that group, in its role.
  {
    const label = 'assign apps'; const calls = [];
    const { page, errors, ctx } = await h.open({ browser, view: 'groups', viewport: { width: 1440, height: 900 }, answers: {
      '/api/batch-groups': b => { calls.push(b); return { ok: true, changed: b.names, deployed: [] }; } } });
    try {
      await page.evaluate(() => openGroup('intune-appgroup-win-device-standard')); await page.waitForTimeout(900);
      await page.click('#btnGroupAssign'); await page.waitForSelector('#dlgGroupsBatch[open]'); await page.waitForTimeout(300);
      const d = await page.evaluate(() => ({ title: $('gbTitle').textContent, apps: document.querySelectorAll('#gbPick [data-gba]').length, box: !$('gbAppsBox').hidden,
        ticked: [...document.querySelectorAll('[data-gbr]:checked')].map(c => c.dataset.gbr + ':' + c.value), old: !!document.getElementById('dlgGroupAssign'),
        fits: (() => { const b = $('dlgGroupsBatch'); return b.scrollWidth <= b.clientWidth + 1; })() }));
      // Nothing ticked: said, nothing sent.
      await page.click('#btnGbGo'); await page.waitForTimeout(200);
      const none = await page.evaluate(() => ({ open: $('dlgGroupsBatch').open, err: $('gbErr').hidden ? '' : $('gbErr').textContent }));
      const pick = await page.evaluate(() => { const cb = document.querySelector('#gbPick [data-gba]'); cb.click(); return cb.dataset.gba; });
      await page.click('#btnGbGo'); await page.waitForTimeout(400);
      const sent = calls[0] || {};
      check(/^Assign apps to intune-appgroup-win-device-standard$/.test(d.title) && d.box && d.apps > 5 && d.ticked.join() === 'requiredFor:intune-appgroup-win-device-standard' && !d.old && d.fits
        && none.open && /Tick at least one app/.test(none.err) && calls.length === 1 && sent.mode === 'add' && (sent.names || []).join() === pick && JSON.stringify(sent.roles) === JSON.stringify({ requiredFor: ['intune-appgroup-win-device-standard'] }),
        `${label}: from a group - the Add groups dialog with its apps; the group ticked as Required; nothing ticked is said; Assign sends the ticked app`, JSON.stringify({ d, none, calls }));
      check(!errors.length, `${label}: no script errors`, errors.join(' | '));
    } finally { await ctx.close(); }
  }
  // 2.80.66: Names on devices - the dialogs' table (plan): it had the Apps list's grid, and its box took the focus when it
  // opened - the table's top line didn't show (a blue frame instead), Close wasn't focused.
  {
    const label = 'dialog tables';
    const { page, errors, ctx } = await h.open({ browser, view: 'apps', viewport: { width: 1600, height: 800 }, dark: true });
    try {
      await page.waitForTimeout(500);
      const d = await page.evaluate(() => ({ plan: !!document.querySelector('#dlgInvNames table.plan'), box: !!document.querySelector('#dlgInvNames .tablewrap[tabindex]') }));
      await page.evaluate(() => { $('ndRows').replaceChildren(el('tr', {}, el('td', { colspan: 4, text: 'Reading...' }))); $('dlgInvNames').showModal(); }); await page.waitForTimeout(300);
      const nd = await page.evaluate(() => { const w = document.querySelector('#dlgInvNames .tablewrap'), th = w.querySelector('th'); return { focus: document.activeElement && document.activeElement.textContent.trim(), gap: Math.round(th.getBoundingClientRect().top - w.getBoundingClientRect().top), sticky: getComputedStyle(th).position }; });
      check(d.plan && !d.box && nd.focus === 'Close' && nd.gap >= 1 && nd.sticky !== 'sticky', `${label}: Names on devices - the dialogs' table, not a focus stop of its own; it opens on Close, with its top line`, JSON.stringify({ d, nd }));
      check(!errors.length, `${label}: no script errors`, errors.join(' | '));
    } finally { await ctx.close(); }
  }
  // 2.80.67: the app page's Devices - one box for what needs attention (a line per error with its fix, the stuck devices),
  // How to fix folded, one fix script and Try again on all in it; an explained error's rows show its code only; no Details
  // column; the summary is the chips' tooltip.
  {
    const label = 'app devices box';
    const rows = [{ device: 'PC-A1', user: 'a@x.test', state: 'Failed', error: '0x87D1041C', meaning: 'The application was not detected after installation completed successfully. Check the detection rule.', fix: 'Edit the detection rule.', deviceId: 'd1', lastSeen: '2026-12-01T09:00:00Z', lastSync: new Date().toISOString(), version: '1.0', detail: 'Install failed' },
      { device: 'PC-A2', user: 'b@x.test', state: 'Failed', error: '0x80070643', meaning: 'Fatal error during installation.', deviceId: 'd2', version: '1.0' },
      { device: 'PC-A3', user: 'c@x.test', state: 'Installed', version: '1.0' }];
    const { page, errors, ctx } = await h.open({ browser, view: 'apps', viewport: { width: 1440, height: 900 }, answers: {
      '/api/install-status': { ok: true, rows, summary: '1 installed, 2 failed.', topErrors: [{ hex: '0x87D1041C', count: 1, meaning: rows[0].meaning, fix: rows[0].fix }] } } });
    try {
      await page.waitForSelector('#gridBody tr[data-name]', { state: 'attached' });
      await page.evaluate(() => openAppPage('Mozilla Firefox', 'devices')); await page.waitForTimeout(1800);
      const d = await page.evaluate(() => { const s = document.querySelector('#apsec-devices'); const box = s.querySelectorAll('.errsum');
        const cells = [...s.querySelectorAll('.apdevs tbody tr')].map(r => r.querySelector('td.errcol').textContent);
        return { boxes: box.length, head: box[0] && box[0].querySelector('h3').textContent, fold: !!s.querySelector('.apattn details.apfix:not([open])'), fixBtn: [...s.querySelectorAll('.apattn button')].map(b => b.textContent).filter(t => /fix script|Try again on all/.test(t)).join('|'),
          heads: [...s.querySelectorAll('.apdevs thead th')].map(t => t.textContent).join('|'), cells, summary: !!s.querySelector('.apstatrow'), tip: (s.querySelector('.apchips') || {}).title || '' }; });
      check(d.boxes === 1 && d.head === '2 devices need attention' && d.fold && d.fixBtn === 'Copy fix script|Try again on all...' && d.heads === 'Device|State|User|Error|Version|Reported|Last sync'
        && d.cells[0] === '0x87D1041C' && /Fatal error/.test(d.cells[1]) && !d.summary && /2 failed/.test(d.tip), `${label}: one box (a line per cause, How to fix folded, one fix script, Try again on all); an explained error is its code; no Details; the summary on the chips`, JSON.stringify(d));
      check(!errors.length, `${label}: no script errors`, errors.join(' | '));
    } finally { await ctx.close(); }
  }
  // 2.80.67: messages at the bottom - with a dialog open too (at the bottom left, beside it), never over its buttons.
  {
    const label = 'messages at the bottom';
    const { page, errors, ctx } = await h.open({ browser, view: 'apps', viewport: { width: 1440, height: 900 } });
    try {
      await page.waitForTimeout(500);
      const spot = () => page.evaluate(() => { const t = $('toast'), r = t.getBoundingClientRect(), d = t.closest('dialog');
        const over = d ? [...d.querySelectorAll('.actions button')].map(x => x.getBoundingClientRect()).some(a => a.left < r.right && a.right > r.left && a.top < r.bottom && a.bottom > r.top) : false;
        return { bottom: Math.round(innerHeight - r.bottom), centred: Math.abs((r.left + r.right) / 2 - innerWidth / 2) < 2, over, inDialog: !!d }; });
      await page.evaluate(() => toast('Firefox 133.0 is the current release for everyone.')); await page.waitForTimeout(200);
      const plain = await spot();
      await page.evaluate(() => { $('ndRows').replaceChildren(el('tr', {}, el('td', { colspan: 4, text: 'Reading...' }))); $('dlgInvNames').showModal(); toast('Firefox 133.0 is the current release for everyone.'); }); await page.waitForTimeout(200);
      const dlg = await spot();
      check(plain.bottom <= 30 && plain.centred && dlg.inDialog && dlg.bottom <= 30 && !dlg.over, `${label}: a message at the bottom - with a dialog open too, not over the dialog's buttons`, JSON.stringify({ plain, dlg }));
      // Sweep 2.80.68: a dialog opened while a message shows - placed again (it lay over the dialog's buttons), and back on
      // the page when it closes (not the dialog's spot).
      await page.evaluate(() => { $('dlgInvNames').close(); toast('Shown before the dialog.'); $('dlgInvNames').showModal(); }); await page.waitForTimeout(600);   // after its opening animation
      const later = await spot();
      await page.evaluate(() => $('dlgInvNames').close()); await page.waitForTimeout(200);
      const after = await spot();
      check(later.inDialog && later.bottom <= 30 && !later.over && !after.inDialog && after.centred && after.bottom <= 30, `${label}: a dialog opened while a message shows - placed again; closed - back in the middle of the page`, JSON.stringify({ later, after }));
      check(!errors.length, `${label}: no script errors`, errors.join(' | '));
    } finally { await ctx.close(); }
  }
  // 2.80.68: a rollout cell of one line ("everyone", "not managed") in the middle of its row, as the other columns - an
  // empty second line kept it at the top.
  {
    const label = 'rollout one line';
    const { page, errors, ctx } = await h.open({ browser, view: 'updates', viewport: { width: 1800, height: 900 } });
    try {
      await page.waitForSelector('#gridBody tr[data-name]', { state: 'attached' }); await page.waitForTimeout(1200);
      const r = await page.evaluate(() => [...document.querySelectorAll('#gridBody tr[data-name] .rollcell')].filter(c => !c.querySelector('.rl2')).slice(0, 6).map(c => {
        const row = c.closest('tr').getBoundingClientRect(), x = c.getBoundingClientRect(); return Math.round((x.top + x.bottom) / 2 - (row.top + row.bottom) / 2); }));
      check(r.length > 0 && r.every(d => Math.abs(d) <= 2), `${label}: a one-line rollout cell in the middle of its row`, JSON.stringify(r));
      check(!errors.length, `${label}: no script errors`, errors.join(' | '));
    } finally { await ctx.close(); }
  }
  // 2.80.69: less text - the Settings hints and the empty pages say it in a line, the rest on hover (nothing gone).
  {
    const label = 'short hints';
    const { page, errors, ctx } = await h.open({ browser, view: 'devices', viewport: { width: 1440, height: 900 } });
    try {
      await page.waitForTimeout(600);
      const r = await page.evaluate(() => {
        const ids = ['rpStdNameHint', 'favGroupsHint', 'pilotGroupsHint', 'alertHint'];
        const ps = [...ids.map(i => document.getElementById(i)), document.querySelector('#devEmpty p'), document.querySelector('#groupEmpty p')].filter(Boolean);
        return ps.map(p => ({ words: p.textContent.trim().split(/\s+/).length, tip: (p.title || '').split(/\s+/).length })); });
      check(r.length === 6 && r.every(x => x.words <= 16 && x.tip > x.words), `${label}: each hint one short line, the whole of it on hover`, JSON.stringify(r));
      check(!errors.length, `${label}: no script errors`, errors.join(' | '));
    } finally { await ctx.close(); }
  }
  // 2.80.80: the navigation collapsed to icons - its toggle (remembered, the table gets the room), and by itself under
  // 1400 px until someone chooses.
  {
    const label = 'navigation collapsed';
    const { page, errors, ctx } = await h.open({ browser, view: 'apps', viewport: { width: 1440, height: 900 } });
    try {
      await page.waitForSelector('#gridBody tr[data-name]', { state: 'attached' }); await page.waitForTimeout(500);
      const state = () => page.evaluate(() => ({ mini: document.documentElement.classList.contains('navmini'), side: Math.round(document.querySelector('.topbar').getBoundingClientRect().width),
        table: Math.round(document.querySelector('#grid').closest('.tablewrap').getBoundingClientRect().width), pressed: $('btnNavToggle').getAttribute('aria-pressed'),
        names: getComputedStyle(document.querySelector('#tabApps .tl') || document.querySelector('#tabApps')).position, tip: $('tabApps').title, kept: localStorage.getItem('navMini') }));
      const open1 = await state();
      await page.click('#btnNavToggle'); await page.waitForTimeout(400);
      const mini = await state();
      await page.reload(); await page.waitForTimeout(1200);
      const again = await state();
      await page.click('#btnNavToggle'); await page.waitForTimeout(400);
      const back = await state();
      await page.evaluate(() => localStorage.removeItem('navMini')); await page.setViewportSize({ width: 1300, height: 900 }); await page.waitForTimeout(400);
      const auto = await state();
      check(!open1.mini && mini.mini && mini.side < 90 && mini.table > open1.table + 100 && mini.pressed === 'true' && mini.names === 'absolute' && mini.tip === 'Apps' && mini.kept === '1'
        && again.mini && !back.mini && back.kept === '0' && auto.mini, `${label}: the toggle collapses it to icons (names as tooltips, the table wider), remembered; under 1400 px by itself`, JSON.stringify({ open1, mini, again, back, auto }));
      check(!errors.length, `${label}: no script errors`, errors.join(' | '));
    } finally { await ctx.close(); }
  }
  // 2.80.79: Installed - every device that has it by the inventory (current against older, older opening Bring up to date),
  // Intune's own count under it; without inventory numbers the Intune count as before.
  {
    const label = 'installed column';
    const { page, errors, ctx } = await h.open({ browser, view: 'apps', viewport: { width: 1440, height: 900 } });
    try {
      await page.waitForSelector('#gridBody tr[data-name]', { state: 'attached' }); await page.waitForTimeout(500);
      const ic = await page.evaluate(() => {
        const keepU = updRows, keepC = instCounts;
        try {
          updRows = [{ name: 'ZZ Inv', current: '26.4.96', currentDevices: 48, newerDevices: 0, older: { devices: 7 }, deployed: true, managed: true }];
          instCounts = { ...(instCounts || {}), 'ZZ Inv': { installed: 3, failed: 0, pending: 0, notInstalled: 0 }, 'ZZ Plain': { installed: 2, failed: 1, pending: 0, notInstalled: 0 } };
          const inv = installCell({ name: 'ZZ Inv', hasAppId: true, managed: true }), plain = installCell({ name: 'ZZ Plain', hasAppId: true });
          return { inv: inv.textContent, older: !!inv.querySelector('button.olderhint'), sub: !!inv.querySelector('.instsub'), plain: plain.textContent, plainInv: /on devices/.test(plain.textContent),
            cols: [...document.querySelectorAll('#grid thead th')].map(t => t.dataset.sort || '').join(',') };
        } finally { updRows = keepU; instCounts = keepC; }
      });
      check(/55 on devices/.test(ic.inv) && /7 older/.test(ic.inv) && ic.older && ic.sub && /Intune: 3 of 3 installed/.test(ic.inv) && !ic.plainInv && /2 of 3/.test(ic.plain) && !/older/.test(ic.cols), `${label}: every device by the inventory, older opening Bring up to date, Intune's count under it; no Older column of its own`, JSON.stringify(ic));
      check(!errors.length, `${label}: no script errors`, errors.join(' | '));
    } finally { await ctx.close(); }
  }
  // 2.80.72: one look on every page - measured: cards square (the app page's had 10px), section headings in the scale (the
  // device's and group's had the browser's 16.38px), filter chips one height, tag chips one size, buttons 12 or 13px, every
  // badge as bold.
  for (const dark of [false, true]) {
    const label = `one look audit${dark ? ' dark' : ''}`;
    const { page, errors, ctx } = await h.open({ browser, view: 'home', viewport: { width: 1500, height: 900 }, dark });
    try {
      await page.waitForTimeout(800);
      const probe = () => page.evaluate(() => {
        const vis = e => e.offsetParent && e.getBoundingClientRect().width > 0, px = v => Math.round(parseFloat(v) * 100) / 100;
        const r = { card: [], h3: [], fchip: [], tchip: [], btn: [], pillw: [] };
        for (const e of document.querySelectorAll('.card, .panel, .apsec, .gcard')) if (vis(e)) r.card.push(px(getComputedStyle(e).borderTopLeftRadius));
        for (const e of document.querySelectorAll('h3')) if (vis(e)) r.h3.push(px(getComputedStyle(e).fontSize));
        for (const e of document.querySelectorAll('.chip:not(.tag)')) if (vis(e)) r.fchip.push(Math.round(e.getBoundingClientRect().height));
        for (const e of document.querySelectorAll('.chip.tag')) if (vis(e)) r.tchip.push(Math.round(e.getBoundingClientRect().height) + '/' + getComputedStyle(e).fontSize);
        for (const e of document.querySelectorAll('button.btn')) if (vis(e) && e.textContent.trim() !== '×') r.btn.push(px(getComputedStyle(e).fontSize));
        for (const e of document.querySelectorAll('.pill')) if (vis(e)) r.pillw.push(getComputedStyle(e).fontWeight);
        return r; });
      const all = { card: [], h3: [], fchip: [], tchip: [], btn: [], pillw: [] };
      const take = async () => { const r = await probe(); for (const k of Object.keys(all)) all[k].push(...r[k]); };
      for (const v of ['home', 'apps', 'updates', 'uninstalls', 'software', 'groups', 'devices']) { await page.evaluate(v => showView(v), v); await page.waitForTimeout(700); await take(); }
      await page.evaluate(() => { showView('devices'); devSearch(); openDevicePage('d1'); }); await page.waitForTimeout(1100); await take();
      await page.evaluate(() => { showView('groups'); openGroup('intune-appgroup-win-device-standard'); }); await page.waitForTimeout(800); await take();
      await page.evaluate(() => openAppPage(apps[0].name, 'overview')); await page.waitForTimeout(1400); await take();
      for (const sct of ['connection', 'defaults', 'updates']) { await page.evaluate(sct => { showView('settings'); showSettings(sct); }, sct); await page.waitForTimeout(500); await take(); }
      const set = a => [...new Set(a)];
      const res = { card: set(all.card), h3: set(all.h3), fchip: set(all.fchip), tchip: set(all.tchip), btn: set(all.btn), pillw: set(all.pillw) };
      check(res.card.every(x => x <= 3) && res.h3.every(x => [11, 13, 14, 16].includes(x)) && res.fchip.length === 1 && res.tchip.length === 1 && res.btn.every(x => [12, 13].includes(x)) && res.pillw.length === 1,
        `${label}: cards square, headings in the scale, filter chips one height, tag chips one size, buttons 12/13px, badges one weight`, JSON.stringify(res));
      check(!errors.length, `${label}: no script errors`, errors.join(' | '));
    } finally { await ctx.close(); }
  }
  // 2.80.61: every row of the Apps list the same five places for its steps - possible ones coloured, the others greyed
  // and not focusable; on a narrower window only the possible ones.
  for (const w of [1800, 1440]) {
    const label = `step places ${w}px`;
    const { page, errors, ctx } = await h.open({ browser, view: 'apps', viewport: { width: w, height: 900 } });
    try {
      await page.waitForSelector('#gridBody tr[data-name]', { state: 'attached' }); await page.waitForTimeout(800);
      const sp = await page.evaluate(() => {
        const rows = [...document.querySelectorAll('#gridBody tr[data-name] td.nextcol .stage.slots')];
        const shown = st => [...st.children].filter(b => b.offsetParent);
        const lefts = i => [...new Set(rows.map(st => st.children[i]).filter(b => b && b.offsetParent).map(b => Math.round(b.getBoundingClientRect().left)))];
        return { rows: rows.length, counts: [...new Set(rows.map(st => shown(st).length))], places: [0, 1, 2, 3, 4].map(i => lefts(i).length), on: document.querySelectorAll('#gridBody .next.on').length,
          offFocus: [...document.querySelectorAll('#gridBody .next.off')].every(b => b.disabled && b.tabIndex === -1), primary: document.querySelectorAll('#gridBody td.nextcol .next.primary').length,
          looks: [...new Set([...document.querySelectorAll('#gridBody .next.on')].map(b => getComputedStyle(b).borderTopColor))].length, fits: (() => { const b = document.querySelector('#viewApps .tablewrap'); return b.scrollWidth <= b.clientWidth + 1; })() };
      });
      const ok = w >= 1600 ? sp.counts.length === 1 && sp.counts[0] === 5 && sp.places.every(n => n === 1) : !sp.counts.includes(5);
      check(sp.rows > 5 && ok && sp.on > 3 && sp.offFocus && sp.primary === 0 && sp.looks === 1 && sp.fits, `${label}: ${w >= 1600 ? 'five places in every row, each in its own column' : 'only the possible steps'} - possible ones one look, the others greyed and not focusable; the table fits`, JSON.stringify(sp));
      check(!errors.length, `${label}: no script errors`, errors.join(' | '));
    } finally { await ctx.close(); }
  }
  // 2.55.1: one scale for buttons, pills and headings on every page, light and dark - a new rule that sets its own
  // height or heading weight shows up here.
  for (const dark of [false, true]) {
    const label = `standards${dark ? ' dark' : ''}`;
    const { page, errors, ctx } = await h.open({ browser, view: 'apps', viewport: { width: 1440, height: 900 }, dark, answers: { '/api/software': { ok: true, connected: true, wingetRead: true, cveOn: false, items: [
      { name: 'Logi Options+', publisher: 'Logitech', devices: 2, versions: [{ id: 'l1', version: '1.0', devices: 1 }, { id: 'l2', version: '1.1', devices: 1 }], app: '', outdated: 2, winget: { id: 'Logitech.OptionsPlus', version: '3.10.1050079', lags: false } },
      { name: 'KeePass Password Safe 2.61', publisher: 'Dominik Reichl', devices: 2, versions: [{ id: 'k1', version: '2.61', devices: 2 }], app: '', suggest: 'KeePass' }] } } });
    try {
      await page.addScriptTag({ content: readFileSync(new URL('./layout/gaps.js', import.meta.url), 'utf8') });
      const probe = () => {
        const bad = [];
        const vis = e => e.offsetParent || getComputedStyle(e).position === 'fixed';
        const name = e => (e.id ? '#' + e.id : '') + '.' + [...e.classList].slice(0, 3).join('.') + ' "' + (e.textContent || '').trim().slice(0, 20) + '"';
        for (const b of document.querySelectorAll('button.btn')) {
          if (!vis(b)) continue;
          const hgt = Math.round(b.getBoundingClientRect().height);
          if (!(hgt === 34 || hgt === 26 || (hgt === 22 && b.closest('td')))) bad.push(`button ${hgt}px ${name(b)}`);
        }
        for (const p of document.querySelectorAll('.pill')) if (vis(p) && Math.round(p.getBoundingClientRect().height) !== 22) bad.push(`pill ${Math.round(p.getBoundingClientRect().height)}px ${name(p)}`);
        for (const x of document.querySelectorAll('h2')) if (vis(x) && !['16px', '18px'].includes(getComputedStyle(x).fontSize)) bad.push(`h2 ${getComputedStyle(x).fontSize} ${name(x)}`);
        for (const x of document.querySelectorAll('h1,h2,h3,h4')) if (vis(x) && getComputedStyle(x).fontWeight !== '600') bad.push(`${x.tagName} weight ${getComputedStyle(x).fontWeight} ${name(x)}`);
        // 2.57.0: the words in the middle of their pill, button or chip - not at its top (fixed-width pills had them there).
        for (const x of document.querySelectorAll('.pill, button.btn, .chip, .wchip')) {
          if (!vis(x) || !(x.textContent || '').trim()) continue;
          const box = x.getBoundingClientRect(); if (box.height < 12 || box.width < 12 || box.bottom < 0 || box.top > innerHeight) continue;
          const r = document.createRange(); r.selectNodeContents(x); const lines = [...r.getClientRects()].filter(q => q.height > 0 && q.width > 0); if (!lines.length) continue;
          const top = Math.min(...lines.map(q => q.top)), bottom = Math.max(...lines.map(q => q.bottom));
          if (bottom - top > box.height + 1) continue;   // words wrapped past the box: its height is measured elsewhere
          const off = ((top + bottom) / 2) - (box.top + box.height / 2);
          if (Math.abs(off) > 2) bad.push(`off-centre ${off.toFixed(1)}px ${name(x)}`);
        }
        // 2.80.61: a pill on the middle line of the words beside it (Software's "x in winget" sat lower than "2 versions") -
        // every visible pill with text next to it in the same box, its middle within 1px of theirs (1.5px here was 3 on Windows).
        for (const p of document.querySelectorAll('.pill')) {
          if (!vis(p) || !p.parentElement) continue;
          const pb = p.getBoundingClientRect(); if (pb.bottom < 0 || pb.top > innerHeight) continue;
          for (const sib of [p.previousSibling, p.nextSibling]) {
            if (!sib || (sib.nodeType === 1 && (sib.classList.contains('pill') || !sib.offsetParent || getComputedStyle(sib).display === 'block'))) continue;
            if (!(sib.textContent || '').trim()) continue;
            const r = document.createRange(); r.selectNodeContents(sib); const ls = [...r.getClientRects()].filter(q => q.height > 0 && q.width > 0);
            if (ls.length !== 1 || ls[0].bottom < pb.top || ls[0].top > pb.bottom) continue;   // wrapped, or on another line
            const off = (ls[0].top + ls[0].height / 2) - (pb.top + pb.height / 2);
            if (Math.abs(off) > 1) bad.push(`pill off its line ${off.toFixed(1)}px ${name(p)}`);
          }
        }
        // And nothing touching (gaps.js): a field and the chips under it had 0 px between them.
        if (window.__gapProbe) bad.push(...window.__gapProbe().map(x => 'touching ' + x));
        return bad;
      };
      const bad = [];
      for (const v of ['home', 'apps', 'updates', 'checks', 'groups', 'devices', 'settings']) {
        await page.evaluate(v => showView(v), v); await page.waitForTimeout(500);
        bad.push(...(await page.evaluate(probe)).map(x => v + ': ' + x));
      }
      await page.evaluate(() => openAppPage(apps[0].name, 'overview')); await page.waitForTimeout(900);
      bad.push(...(await page.evaluate(probe)).map(x => 'apppage: ' + x));
      await page.evaluate(() => showView('software')); await page.waitForTimeout(900);
      bad.push(...(await page.evaluate(probe)).map(x => 'software: ' + x));
      await page.evaluate(() => openAppPage('Mozilla Firefox', 'devices')); await page.waitForTimeout(1200);
      bad.push(...(await page.evaluate(probe)).map(x => 'app devices: ' + x));
      await page.evaluate(() => { showView('devices'); devSearch(); openDevicePage('d1'); }); await page.waitForTimeout(1200);
      bad.push(...(await page.evaluate(probe)).map(x => 'device: ' + x));
      await page.evaluate(() => { showView('groups'); openGroup('intune-appgroup-win-device-standard'); }); await page.waitForTimeout(900);
      bad.push(...(await page.evaluate(probe)).map(x => 'group: ' + x));
      await page.evaluate(() => openAppPage('Mozilla Firefox', 'overview')); await page.waitForTimeout(1200);
      bad.push(...(await page.evaluate(probe)).map(x => 'app page: ' + x));
      // 2.80.52: a long group name in the side panel's group box - the box stays inside the panel, its name breaks (it ran
      // past the panel's right edge, with no room to its border).
      const pw = await page.evaluate(() => {
        const box = document.querySelector('#apBody .chipbox'), p = box && box.closest('.apsec'); if (!box || !p) return { none: true };
        const long = 'intune-win-device-remove-preinstalled-vendor-apps-hp-install-with-a-longer-name';
        box.prepend(el('span', { class: 'chip tag', title: long }, el('span', { class: 't', text: long }), el('button', { type: 'button', class: 'x', text: '×' })));
        const pr = p.getBoundingClientRect(), pad = parseFloat(getComputedStyle(p).paddingRight) || 0;
        const out = [...p.querySelectorAll('.kv, .kv *')].filter(x => x.offsetParent && x.getBoundingClientRect().right > pr.right - pad + 1).map(x => x.className || x.tagName);
        const chip = box.querySelector('.chip.tag'); const r = { out: out.slice(0, 5), boxRight: Math.round(box.getBoundingClientRect().right), edge: Math.round(pr.right - pad), lines: chip.getBoundingClientRect().height > 30 };
        box.firstElementChild.remove(); return r; });
      check(!pw.none && !pw.out.length && pw.boxRight <= pw.edge && pw.lines, `${label}: a long group name stays inside its group box on the app page, broken onto lines - not past the card's edge`, JSON.stringify(pw));
      await page.evaluate(() => { showView('apps'); openEditor(apps[0].name); }); await page.waitForTimeout(700);
      bad.push(...(await page.evaluate(probe)).map(x => 'editor: ' + x));
      await page.evaluate(() => { document.getElementById('dlgApp').close(); openAdd(); }); await page.waitForTimeout(900);
      bad.push(...(await page.evaluate(probe)).map(x => 'add apps: ' + x));
      check(!bad.length, `${label}: buttons, pills and headings use the standard sizes`, bad.slice(0, 20).join(' | '));
      check(!errors.length, `${label}: no script errors`, errors.join(' | '));
    } finally { await ctx.close(); }
  }
  // 2.77.4: every drop-down on every page opens inside the window - Checks' Options ran off the right edge. Generic: each
  // <details> with a panel positioned over the page (absolute or fixed), and each menu a toolbar button opens.
  for (const w of [2000, 1440, 1000]) {
    for (const v of ['apps', 'home', 'updates', 'checks', 'groups', 'devices', 'scripts', 'settings']) {
      const label = `drop-downs ${v} ${w}px`;
      const { page, errors, ctx } = await h.open({ browser, view: v, viewport: { width: w, height: 900 } });
      try {
        await page.evaluate(x => { showView(x); document.querySelectorAll('.view.noconn').forEach(n => n.classList.remove('noconn')); }, v);
        await page.waitForTimeout(400);
        const out = await page.evaluate(async () => {
          const bad = [], seen = [];
          const view = document.querySelector('.view:not([hidden])');
          for (const d of [...view.querySelectorAll('details')].filter(n => n.offsetParent)) {
            const kids = () => [...d.children].filter(c => c.tagName !== 'SUMMARY' && /^(absolute|fixed)$/.test(getComputedStyle(c).position));
            const was = d.open; d.open = true; d.dispatchEvent(new Event('toggle'));
            await new Promise(r => requestAnimationFrame(() => requestAnimationFrame(r)));
            for (const c of kids()) {
              const r = c.getBoundingClientRect(), name = (d.querySelector('summary') || d).textContent.trim().slice(0, 30);
              seen.push(name);
              if (r.width && (r.left < 0 || r.right > innerWidth + 0.5 || r.bottom > innerHeight + 0.5)) bad.push(`${name}: ${Math.round(r.left)}..${Math.round(r.right)} of ${innerWidth}, bottom ${Math.round(r.bottom)}`);
            }
            d.open = was;
          }
          return { bad, seen };
        });
        check(!out.bad.length, `${label}: every drop-down opens inside the window`, out.bad.join('; '));
        if (v === 'checks') check(out.seen.some(x => /Options/.test(x)), `${label}: Checks' Options drop-down is among those checked`, out.seen.join(', '));
        check(!errors.length, `${label}: no script errors`, errors.join(' | '));
      } finally { await ctx.close(); }
    }
  }
  // 2.79.4: a dependency's devices - each PC that has the app needing it is marked, and with groups of its own as well
  // the list splits by the way it came.
  {
    const label = 'dependency devices';
    const row = (d, st, w) => ({ device: d, deviceId: '', user: d.toLowerCase() + '@x', state: st, detail: '', error: '', version: '1.0', lastSeen: '2026-12-15T09:00:00Z', withApps: w });
    const st = { ok: true, app: 'X', waiting: 0, onPrevious: 0, previousVersion: '', truncated: false, targetNotes: [], topErrors: [], neededBy: ['ZZ Parent'],
      rows: [row('PC-A', 'Installed', ['ZZ Parent']), row('PC-B', 'Installed', []), row('PC-C', 'Failed', ['ZZ Parent'])] };
    const { page, errors, ctx } = await h.open({ browser, view: 'apps', viewport: { width: 1440, height: 900 }, answers: { '/api/install-status': st } });
    try {
      const name = await page.evaluate(() => { const a = apps.find(x => x.hasAppId); a.requiredFor = ['SG-ZZ-Own']; a.neededBy = ['ZZ Parent']; return a.name; });
      await page.evaluate(n => openAppPage(n, 'devices'), name);
      await page.waitForSelector('.apdevs tbody tr', { timeout: 5000 }).catch(() => {});
      const r = await page.evaluate(() => ({ tags: [...document.querySelectorAll('.apdevs .withapp')].map(t => t.textContent), heads: [...document.querySelectorAll('.apdevs thead th')].map(t => t.textContent).join('|'), inCol: [...document.querySelectorAll('.apdevs .withapp')].every(t => t.closest('td').cellIndex === 1), chips: [...document.querySelectorAll('[aria-label="Show devices by how it came"] .chip')].map(c => c.textContent) }));
      await page.evaluate(() => [...document.querySelectorAll('[aria-label="Show devices by how it came"] .chip')][2].click());
      const groupOnly = await page.evaluate(() => [...document.querySelectorAll('.apdevs tbody tr td:first-child')].map(t => t.textContent.trim()));
      check(r.tags.join('|') === 'ZZ Parent|ZZ Parent' && r.heads === 'Device|Came with|State|User|Error|Version|Reported|Last sync' && r.inCol && r.chips.join('|') === 'Any way|With ZZ Parent 2|By its groups 1' && groupOnly.join('|') === 'PC-B',
        `${label}: the PCs with the app that needs it are marked, and the list splits by the way it came`, JSON.stringify({ r, groupOnly }));
      check(!errors.length, `${label}: no script errors`, errors.join(' | '));
    } finally { await ctx.close(); }
  }
  // 2.80.84: a table row with labels - every cell's first line of text level with the row's label (it was 2 px above it), on
  // the app page's Devices, Versions and Activity and a device's apps. Rows with a wrapped name too.
  {
    const w = ['ZZ Parent'], row = (d, st, withApps, error = '') => ({ device: d, deviceId: d, user: d.toLowerCase() + '@x', state: st, error, version: '1.0', lastSeen: '2026-12-15T09:00:00Z', lastSync: '2026-12-15T09:00:00Z', withApps });
    const st = { ok: true, app: 'X', waiting: 0, targetNotes: [], topErrors: [{ hex: '0x8007000F', count: 1, meaning: 'A drive was not found.', fix: 'x' }], neededBy: w,
      rows: [row('PC-A', 'Failed', w, '0x8007000F'), row('PC-B', 'Failed', [], '0x8007000F'), row('PC-C', 'Installed', w), row('PC-D', 'Installed', []), row('PC-E', 'Pending', w)] };
    const app = tab => p => p.evaluate(t => openAppPage('Mozilla Firefox', t), tab);
    await Promise.all([['Devices', 'apps', app('devices')], ['Versions', 'apps', app('versions')], ['Activity', 'apps', app('activity')], ['a device', 'devices', p => p.evaluate(() => { devSearch(); openDevicePage('d1'); })]].map(async ([name, view, run]) => {
      const label = `labels in a row, ${name}`;
      const { page, errors, ctx } = await h.open({ browser, view, viewport: { width: 1824, height: 900 }, answers: name === 'Devices' ? { '/api/install-status': st } : {} });
      try {
        await page.waitForTimeout(500); await run(page);
        await page.waitForFunction(() => [...document.querySelectorAll('table.plan td > .pill, table.plan td > .pline')].some(x => x.offsetParent), null, { timeout: 10000 }).catch(() => {});
        await page.waitForTimeout(500);
        const m = await page.evaluate(() => {
          // The first line of text in a cell, its middle.
          const mid = td => { const tw = document.createTreeWalker(td, NodeFilter.SHOW_TEXT); let t; while ((t = tw.nextNode())) { if (!t.data.trim()) continue; const g = document.createRange(); g.selectNodeContents(t); const q = g.getClientRects()[0]; if (q && q.height) return (q.top + q.bottom) / 2; } return null; };
          const off = []; let rows = 0;
          for (const tr of document.querySelectorAll('table.plan tbody tr')) {
            const pill = tr.querySelector(':scope > td > .pill, :scope > td > .pline > .pill'); if (!pill || !tr.offsetParent) continue;
            rows++; const r = pill.getBoundingClientRect(), c = (r.top + r.bottom) / 2;
            for (const td of tr.cells) { const y = mid(td); if (y !== null && Math.abs(y - c) > 1.25) off.push(`${tr.cells[0].textContent.trim().slice(0, 20)} / ${td.textContent.trim().slice(0, 20)}: ${(y - c).toFixed(1)}`); }
          }
          // Its buttons apart from the label and each other.
          const gaps = [...document.querySelectorAll('.apdevs td > .btn')].filter(b => b.offsetParent && b.previousElementSibling).map(b => Math.round(b.getBoundingClientRect().left - b.previousElementSibling.getBoundingClientRect().right));
          return { rows, off, gaps };
        });
        if (name === 'Devices') check(m.gaps.length === 4 && m.gaps.every(g => g === 6), `${label}: the label, Sync and Retry now... 6 px apart`, m.gaps.join(','));
        check(m.rows >= 2 && !m.off.length, `${label}: every cell's text is level with the row's label (${m.rows} rows)`, m.off.join('; '));
        check(!errors.length, `${label}: no script errors`, errors.join(' | '));
      } finally { await ctx.close(); }
    }));
  }
  // 2.80.84: the same in every table of the page and its dialogs - a row with a label put into each. Not the Apps list (its
  // own cells, measured above) and Recommended (no column of labels).
  {
    const label = 'labels in every table';
    const { page, errors, ctx } = await h.open({ browser, view: 'apps', viewport: { width: 1600, height: 900 } });
    try {
      await page.waitForTimeout(500);
      const m = await page.evaluate(() => {
        const mid = td => { const g = document.createRange(); g.selectNodeContents(td); const q = g.getBoundingClientRect(); return (q.top + q.bottom) / 2; };
        const off = []; let n = 0;
        for (const tb of document.querySelectorAll('tbody')) {
          if (['gridBody', 'alRows'].includes(tb.id)) continue;
          const d = tb.closest('dialog'), shown = d && !d.open, hid = [];
          for (let e = tb; e; e = e.parentElement) if (e.hidden) { e.hidden = false; hid.push(e); }
          if (shown) d.show();
          const tr = el('tr', {}, el('td', { text: 'Text' }), el('td', { class: tb.id === 'permRows' ? 'pstat' : null }, el('span', { class: 'pill ok', text: 'Label' })), el('td', { text: 'Text' }));
          tb.prepend(tr);
          const name = tb.id || tb.closest('table').id || tb.closest('table').className;
          if (!tr.offsetHeight) off.push(`${name}: not shown`);
          else { n++; const r = tr.querySelector('.pill').getBoundingClientRect(), c = (r.top + r.bottom) / 2; for (const i of [0, 2]) if (tr.cells[i].offsetWidth && Math.abs(mid(tr.cells[i]) - c) > 1.25) off.push(`${name}: ${(mid(tr.cells[i]) - c).toFixed(1)}`); }
          tr.remove(); if (shown) d.close(); for (const e of hid) e.hidden = true;
        }
        return { n, off };
      });
      check(m.n > 20 && !m.off.length, `${label}: the text is level with the label (${m.n} tables)`, m.off.join('; '));
      check(!errors.length, `${label}: no script errors`, errors.join(' | '));
    } finally { await ctx.close(); }
  }
  // 2.55.1: one movable bar between a list and its details - Groups, Devices and the Apps side panel behave the same:
  // the arrow keys and a drag move it, the width is kept after a reload, double-click puts the default back.
  for (const sp of [
    { name: 'groups', view: 'groups', bar: 'groupSplitter', box: '#viewGroups .panel.side', edge: 'left' },
    { name: 'devices', view: 'devices', bar: 'devSplitter', box: '#viewDevices .panel.side', edge: 'left' },
  ]) {
    const label = `splitter ${sp.name}`;
    const { page, errors, ctx } = await h.open({ browser, view: sp.view, viewport: { width: 1440, height: 900 } });
    try {
      const prep = async () => { await page.evaluate(v => { showView(v); document.querySelectorAll('.view.noconn').forEach(x => x.classList.remove('noconn')); }, sp.view); if (sp.run) await sp.run(page); await page.waitForTimeout(500); };
      await prep();
      const w = () => page.evaluate(s => Math.round(document.querySelector(s).getBoundingClientRect().width), sp.box);
      const shown = await page.evaluate(id => getComputedStyle(document.getElementById(id)).display !== 'none', sp.bar);
      check(shown, `${label}: the bar is there`);
      if (!shown) continue;
      const w0 = await w();
      await page.focus('#' + sp.bar); await page.keyboard.press('ArrowRight'); await page.keyboard.press('ArrowRight');
      const w1 = await w();
      const want = sp.edge === 'left' ? 32 : -32;
      check(w1 - w0 === want, `${label}: two presses of the right arrow move the bar right`, `${w0} -> ${w1}`);
      const r = await page.evaluate(id => { const b = document.getElementById(id).getBoundingClientRect(); return { x: b.left + b.width / 2, y: b.top + b.height / 2, w: Math.round(b.width) }; }, sp.bar);
      await page.mouse.move(r.x, r.y); await page.mouse.down(); await page.mouse.move(r.x + (sp.edge === 'left' ? 60 : -60), r.y, { steps: 4 }); await page.mouse.up();
      const w2 = await w();
      check(Math.abs((w2 - w1) - 60) <= 2, `${label}: dragging the bar 60 px makes the box 60 px wider`, `${w1} -> ${w2}`);
      check(r.w >= 12 && r.w <= 14, `${label}: the bar is the same width as on the other pages`, `${r.w}px`);
      await page.reload(); await page.waitForTimeout(600); await prep();
      const w3 = await w();
      check(Math.abs(w3 - w2) <= 1, `${label}: the width is kept after a reload`, `${w2} -> ${w3}`);
      await page.dispatchEvent('#' + sp.bar, 'dblclick'); await page.waitForTimeout(100);
      const w4 = await w();
      check(w4 === w0, `${label}: double-click puts the default width back`, `${w0} vs ${w4}`);
      check(!errors.length, `${label}: no script errors`, errors.join(' | '));
    } finally { await ctx.close(); }
  }
  // 2.56.0: a simpler GUI - one row above the apps list, one More menu, one button per Home row, Sent off by default.
  {
    const label = 'simpler';
    const { page, errors, ctx } = await h.open({ browser, view: 'apps', viewport: { width: 1440, height: 900 } });
    try {
      await page.waitForSelector('#gridBody tr[data-name]', { state: 'attached' }); await page.waitForTimeout(700);
      // With room to spare: the views' box doesn't wrap, and it ends before the row does (74 px were left with CI's wider
      // fonts, 133 px here). With every view showing a count it may go on a second line - flex wraps it, nothing is cut.
      const row = await page.evaluate(() => { const box = id => document.getElementById(id).getBoundingClientRect(), w = box('whereBar'), v = box('viewChips'), bar = document.querySelector('.appsbar').getBoundingClientRect(), chips = [...document.querySelectorAll('#viewChips .wchip')].map(c => Math.round(c.getBoundingClientRect().top));
        return { where: Math.round(w.top + w.height / 2), views: Math.round(v.top + v.height / 2), chipRows: new Set(chips).size, room: Math.round(bar.right - v.right), note: $('whereNote').textContent, noteInToolbar: !!$('whereNote').closest('.toolbar') }; });
      check(Math.abs(row.where - row.views) <= 4 && row.chipRows === 1 && row.room >= 24 && row.noteInToolbar && /^Read /.test(row.note), `${label}: the counts and the views are one row above the list, with room to spare; when Intune was read is in the toolbar`, JSON.stringify(row));
      // 2.57.1: the views look like the counts - one height for every one of them, the number first.
      const hs = await page.evaluate(() => ({ h: [...document.querySelectorAll('#whereBar .wchip, #viewChips .wchip')].map(x => Math.round(x.getBoundingClientRect().height)), first: [...document.querySelectorAll('#viewChips .wchip')].every(x => x.firstElementChild && x.firstElementChild.tagName === 'B' && /^\d+$/.test(x.firstElementChild.textContent)) }));
      check(hs.h.length > 5 && new Set(hs.h).size === 1 && hs.first, `${label}: the counts and the views are one height, each view with its number first`, JSON.stringify(hs));
      check(!(await page.$('#btnCatalog')), `${label}: no separate Catalog button`);
      check(await page.evaluate(() => $('grid').classList.contains('hide-7') && !document.querySelector('#listLook [data-col="7"]').checked), `${label}: Sent to Intune is off unless asked for`);
      // Nothing selected: More is the whole catalog's actions.
      await page.click('#btnMore'); await page.waitForTimeout(200);
      check(await page.isVisible('#catalogMenu') && !(await page.isVisible('#appMenu')) && !(await page.isVisible('#catBack')), `${label}: More with no app selected shows the whole catalog's actions`);
      await page.keyboard.press('Escape');
      check(await page.evaluate(() => $('catalogMenu').hidden && document.activeElement && document.activeElement.id === 'btnMore'), `${label}: Escape closes it and focus goes back to More`);
      // Apps selected: their actions, and Whole catalog at the end - with a way back.
      await page.evaluate(() => { selected.clear(); selected.add(apps[0].name); updatePanel(); renderApps(); }); await page.waitForTimeout(300);
      await page.click('#btnMore'); await page.waitForTimeout(200);
      check(await page.isVisible('#appMenu') && await page.isVisible('#appMenu [data-act="catalog"]'), `${label}: More with an app selected shows its actions and Whole catalog`);
      await page.click('#appMenu [data-act="catalog"]'); await page.waitForTimeout(200);
      check(await page.isVisible('#catalogMenu') && await page.isVisible('#catBack') && !(await page.isVisible('#appMenu')), `${label}: Whole catalog opens the catalog's actions, with Back`);
      await page.click('#catBack'); await page.waitForTimeout(200);
      check(await page.isVisible('#appMenu') && !(await page.isVisible('#catalogMenu')), `${label}: Back returns to the selected apps' actions`);
      await page.keyboard.press('Escape'); await page.waitForTimeout(100);
      check(!(await page.isVisible('#appMenu')) && !(await page.isVisible('#catalogMenu')), `${label}: Escape closes it`);
      // More again closes what it opened (the catalog's list - the apps' one is tall enough to cover the button).
      await page.evaluate(() => { selected.clear(); updatePanel(); renderApps(); }); await page.waitForTimeout(200);
      await page.click('#btnMore'); await page.waitForTimeout(150); await page.click('#btnMore'); await page.waitForTimeout(150);
      check(!(await page.isVisible('#catalogMenu')) && await page.getAttribute('#btnMore', 'aria-expanded') === 'false', `${label}: More again closes it`);
      // A row's right-click menu is about that row - no Whole catalog in it.
      await page.click('#gridBody tr[data-name] td.name', { button: 'right' }); await page.waitForTimeout(200);
      check(await page.isVisible('#appMenu') && !(await page.isVisible('#appMenu [data-act="catalog"]')), `${label}: the right-click menu has no Whole catalog`);
      await page.keyboard.press('Escape');
      // Home: one button per row, the rest and Put aside in its ⋯ menu.
      // All of them (2.80.28: Home shows the first three, the rest one click away).
      await page.evaluate(() => { showView('home'); homeShowAll = true; }); await page.waitForTimeout(900);
      await page.evaluate(() => renderHome());
      const rows = await page.evaluate(() => [...document.querySelectorAll('#homeList li.att:not(.aside)')].map(li => ({ t: li.querySelector('b') && li.querySelector('b').textContent, btns: li.querySelectorAll(':scope > .btn:not(.attmore), :scope .attacts .btn').length, more: !!li.querySelector('.attmore') })));
      check(rows.length > 3 && rows.every(r => r.btns <= 1 && r.more), `${label}: each Home row has one button and a ⋯ menu`, JSON.stringify(rows.filter(r => r.btns > 1 || !r.more)));
      await page.evaluate(() => { homeShowAll = false; try { localStorage.removeItem('homeShowAll'); } catch (e) { } renderHome(); });
      const first = rows[0].t;
      await page.click('#homeList li.att .attmore'); await page.waitForTimeout(200);
      const items = await page.evaluate(() => [...document.querySelectorAll('.menu.pop button')].map(b => b.textContent));
      check(items.includes('Put aside') && items.length >= 2, `${label}: the ⋯ menu has the row's other actions and Put aside`, JSON.stringify(items));
      await page.click('.menu.pop button:has-text("Put aside")'); await page.waitForTimeout(300);
      check(await page.evaluate(t => ![...document.querySelectorAll('#homeList li.att:not(.aside) b')].some(b => b.textContent === t), first), `${label}: Put aside takes the row off the list`);
      check(!errors.length, `${label}: no script errors`, errors.join(' | '));
    } finally { await ctx.close(); }
  }
  // 2.57.0: simpler again - Updates' numbers as one row of chips, no repeated facts on the app's page, the setup guide's
  // buttons once, one Run checks.
  {
    const label = 'simpler 2';
    const { page, errors, ctx } = await h.open({ browser, view: 'updates', viewport: { width: 1440, height: 900 } });
    try {
      await page.waitForFunction(() => document.querySelectorAll('#updTiles .wchip').length > 0, null, { timeout: 8000 }).catch(() => {});
      const u = await page.evaluate(() => { const box = id => document.getElementById(id).getBoundingClientRect(), t = box('updTiles'), c = box('updChips');
        return { chips: document.querySelectorAll('#updTiles .wchip').length, tiles: document.querySelectorAll('#updTiles .stat').length, oneRow: Math.abs((t.top + t.height / 2) - (c.top + c.height / 2)) <= 4,
          zeroIsButton: [...document.querySelectorAll('#updTiles .wchip.zero')].some(x => x.tagName === 'BUTTON'), note: $('updNote').textContent, noteTip: $('updNote').title.length }; });
      check(u.chips === 5 && !u.tiles && u.oneRow && !u.zeroIsButton && /^Read /.test(u.note) && u.noteTip > 40, `${label}: Updates - the numbers are one row of chips beside the views, the note is short with the whole sentence as its tooltip`, JSON.stringify(u));
      const all = await page.evaluate(() => document.querySelectorAll('#gridBody tr[data-name]').length);
      await page.click('#updTiles button.wchip:has-text("in release")'); await page.waitForTimeout(200);
      const f = await page.evaluate(() => ({ rows: document.querySelectorAll('#gridBody tr[data-name]').length, pressed: document.querySelector('#updTiles button.wchip[aria-pressed="true"]') && document.querySelector('#updTiles button.wchip[aria-pressed="true"]').textContent }));
      check(f.rows > 0 && f.rows < all && /in release/.test(f.pressed || ''), `${label}: Updates - a number chip filters the table to its apps`, JSON.stringify({ all, ...f }));
      await page.click('#updTiles button.wchip[aria-pressed="true"]'); await page.waitForTimeout(200);
      check(await page.evaluate(() => document.querySelectorAll('#gridBody tr[data-name]').length) === all, `${label}: Updates - pressed again, every app is back`);
      // The app's page: where it installs from and how it updates once - in its Settings part, not again in the overview.
      await page.evaluate(() => openAppPage('Mozilla Firefox', 'overview')); await page.waitForTimeout(1200);
      const ov = await page.evaluate(() => [...document.querySelectorAll('#apsec-overview .kv .k')].map(k => k.textContent));
      check(!ov.includes('Source') && !ov.includes('Updates') && ov.includes('Version'), `${label}: the app page's overview doesn't repeat Source and Updates`, JSON.stringify(ov));
      // The stage card's words centred on its round mark - one line, and two (a longer text).
      const mid = () => page.evaluate(() => { const c = document.querySelector('#apsec-overview .pcard'), t = c && c.querySelector('.pctext'); if (!t) return null;
        const cr = c.getBoundingClientRect(), tr = t.getBoundingClientRect(), cs = getComputedStyle(c), top = cr.top + parseFloat(cs.paddingTop) + parseFloat(cs.borderTopWidth), bottom = cr.bottom - parseFloat(cs.paddingBottom) - parseFloat(cs.borderBottomWidth);
        return { off: Math.round(((tr.top + tr.bottom) / 2 - (top + bottom) / 2) * 10) / 10, lines: Math.round(tr.height / 19) }; });
      const one = await mid();
      await page.evaluate(() => { const p = document.querySelector('#apsec-overview .pcard .pctext p'); if (p) p.textContent += ' ' + 'A longer explanation of what happens next, so the words take a second line in the card. '.repeat(3); });
      const two = await mid();
      check(one && two && Math.abs(one.off) <= 2 && Math.abs(two.off) <= 2 && two.lines > one.lines, `${label}: the stage card's words are centred on its mark, one line or more`, JSON.stringify({ one, two }));
      // Settings > Connection: connected - the guide is folded and says so; opened, only the step to do has buttons.
      await page.evaluate(() => showSettings('connection')); await page.waitForTimeout(600);
      const g = await page.evaluate(() => ({ open: $('guideReg').open, state: $('guideState').textContent, acts: document.querySelectorAll('#setupSteps .acts').length, current: document.querySelectorAll('#setupSteps .step.current').length }));
      check(!g.open && g.state === 'Connected' && g.acts === g.current && g.acts <= 1, `${label}: the setup guide is folded once connected, and only the step to do has buttons`, JSON.stringify(g));
      // Checks before its first run: one Run checks, no empty log box.
      await page.evaluate(() => showView('checks')); await page.waitForTimeout(400);
      const c = await page.evaluate(() => ({ runs: [...document.querySelectorAll('#viewChecks button')].filter(b => b.offsetParent && /^Run checks$/.test(b.textContent.trim())).length, log: !!$('checkLog').offsetParent }));
      check(c.runs === 1 && !c.log, `${label}: Checks before its first run - one Run checks, no empty log`, JSON.stringify(c));
      check(!errors.length, `${label}: no script errors`, errors.join(' | '));
    } finally { await ctx.close(); }
  }
  // 2.58.0: how a Winget app reaches the devices - its Delivery row, checked against winget's manifest before it changes;
  // the hint for an app many devices are past; syncing its ring's devices from the More menu.
  {
    const label = 'delivery', sets = [], syncs = [];
    const { page, errors, ctx } = await h.open({ browser, view: 'apps', viewport: { width: 1440, height: 900 }, answers: {
      '/api/delivery-check': b => b.name === 'Google Chrome' ? { ok: true, can: true, reason: '', version: '131.0.6778.86', type: 'wix', file: 'googlechromestandaloneenterprise64.msi', arguments: '/qn /norestart', delivery: 'winget', sent: 'winget' }
        : { ok: true, can: false, reason: 'It needs Microsoft.VCRedist.2015+.x64 installed first - it stays with winget.' },
      '/api/app-delivery': b => { sets.push(b); return { ok: true, delivery: b.delivery, note: 'Send to Intune puts it in Intune that way.' }; },
      '/api/sync-devices': b => { syncs.push(b); return { ok: true, synced: 4, failed: 0 }; } } });
    try {
      await page.waitForSelector('#gridBody tr[data-name]', { state: 'attached' }); await page.waitForTimeout(600);
      // 2.80.79: on the app's page (no side panel).
      const rowOf = async n => { await page.evaluate(n => { showView('apps'); selected.clear(); selected.add(n); openAppPage(n, 'overview'); }, n); await page.waitForTimeout(900);
        return page.evaluate(() => { const k = [...document.querySelectorAll('#apBody .kv .k')].find(x => x.textContent === 'Delivery'); return k ? k.parentElement.textContent : null; }); };
      const chrome = await rowOf('Google Chrome'), store = await rowOf('Company Portal');
      check(/winget on the device/.test(chrome || '') && /Change/.test(chrome || '') && store === null, `${label}: a Winget app with managed updates has a Delivery row; a Store app doesn't`, JSON.stringify({ chrome, store }));
      await rowOf('Google Chrome');
      await page.click('#apBody button.linkbtn:has-text("Change...")');
      await page.waitForSelector('#dlgAsk[open]');
      const askText = await page.textContent('#dlgAsk');
      check(/googlechromestandaloneenterprise64\.msi/.test(askText) && /SHA256/.test(askText) && /pilot/.test(askText) && /Back to winget/.test(askText), `${label}: before it changes, what goes into the package and how is said`, askText.slice(0, 200));
      await page.click('#askOk'); await page.waitForTimeout(300);
      check(sets.length === 1 && sets[0].name === 'Google Chrome' && sets[0].delivery === 'package', `${label}: confirmed, the app is set to be sent as a package`, JSON.stringify(sets));
      // One that can't be: says why, changes nothing.
      await rowOf('Microsoft Visual C++ 2015-2022 Redistributable (x64) Extended Edition');
      await page.click('#apBody button.linkbtn:has-text("Change...")');
      await page.waitForSelector('#dlgAsk[open]');
      const noText = await page.textContent('#dlgAsk');
      await page.click('#askOk'); await page.waitForTimeout(200);
      check(/stays with winget/.test(noText) && /VCRedist/.test(noText) && sets.length === 1, `${label}: one that can't go into a package says why, and nothing changes`, noText.slice(0, 160));
      // 2.80.47: More > Versions and release... opens the panel's Versions; Sync its ring is there for an app with a
      // version in pilot only (it was a More menu entry of its own).
      const syncIn = async n => { await page.evaluate(n => { showView('apps'); selected.clear(); selected.add(n); renderApps(); updateActions(); }, n); await page.waitForTimeout(300);
        await page.click('#btnMore'); await page.waitForTimeout(150); await page.click('#appMenu [data-act="versions"]');
        await page.waitForFunction(() => { const b = document.querySelector('#apBody .vrollout'); return b && !/Reading/.test(b.textContent) && b.textContent.trim().length > 20; }, null, { timeout: 15000 }).catch(() => {});
        return page.evaluate(() => ({ tab: !$('viewApp').hidden && apTab === 'versions' ? 'Versions' : '', sync: !![...document.querySelectorAll('#apBody .vrollout button')].find(b => b.textContent === 'Sync its ring') })); };
      // Its release as Intune says it (the layout data has no release info): managed, Firefox with a version in pilot.
      await page.evaluate(() => { window.__relApi = api; api = (u, b) => u === '/api/release-info' ? Promise.resolve(b.name === 'Mozilla Firefox'
        ? { ok: true, managed: true, current: '133.0', pilot: { version: '133.0.3', ring: 0, at: '2026-12-18' }, pilotStatus: { ok: true, action: 'wait', ringCount: 1, reason: 'x', counts: { installed: 3 } }, previous: [] }
        : { ok: true, managed: true, current: '131.0', previous: [] }) : window.__relApi(u, b); });
      const ffV = await syncIn('Mozilla Firefox');
      if (ffV.sync) { await page.click('#apBody .vrollout button:has-text("Sync its ring")'); await page.waitForTimeout(300); }
      const chV = await syncIn('Google Chrome');
      await page.evaluate(() => { api = window.__relApi; showView('apps'); });
      check(ffV.tab === 'Versions' && ffV.sync && !chV.sync && syncs.length === 1 && syncs[0].name === 'Mozilla Firefox', `${label}: More > Versions and release opens its page's Versions; Sync its ring there for an app with a version in pilot, and only there`, JSON.stringify({ ffV, chV, syncs }));
      // Updates: many devices past the pinned version - "updates itself?"; one sent as a package says so.
      await page.evaluate(() => showView('updates')); await page.waitForTimeout(1200);
      const notes = await page.evaluate(() => Object.fromEntries([...document.querySelectorAll('#gridBody tr[data-name]')].map(tr => [tr.dataset.name, [...tr.querySelectorAll('.relnote')].map(p => p.textContent + '|' + p.title).join(' ; ')])));
      const ch = Object.entries(notes).find(([k]) => k.startsWith('Google Chrome')), zip = Object.entries(notes).find(([k]) => k.startsWith('7-Zip')), ff = Object.entries(notes).find(([k]) => k.startsWith('Mozilla Firefox'));
      check(ch && /updates itself\?/.test(ch[1]) && /25 devices/.test(ch[1]) && zip && /as a package/.test(zip[1]) && ff && !/updates itself/.test(ff[1]), `${label}: Updates says when many devices are past the pinned version, and which apps go as a package`, JSON.stringify({ ch, zip, ff }));
      check(!errors.length, `${label}: no script errors`, errors.join(' | '));
    } finally { await ctx.close(); }
  }
  // 2.59.0: the editor - a Winget app's install, detection and requirements on one tab; an own package keeps three. An
  // app in Intune has Save and send as its main button, a new one Save.
  {
    const label = 'editor tabs';
    const { page, errors, ctx } = await h.open({ browser, view: 'apps', viewport: { width: 1440, height: 900 } });
    try {
      await page.waitForSelector('#gridBody tr[data-name]', { state: 'attached' }); await page.waitForTimeout(500);
      const tabsOf = async n => { await page.evaluate(n => openEditor(n), n); await page.waitForSelector('#dlgApp[open]'); await page.waitForTimeout(600);
        const t = await page.evaluate(() => ({ tabs: [...document.querySelectorAll('.edtab')].filter(b => !b.hidden).map(b => b.textContent), main: document.querySelector('#dlgApp .actions .btn.primary') && document.querySelector('#dlgApp .actions .btn.primary').textContent.trim() }));
        return t; };
      const ff = await tabsOf('Mozilla Firefox');
      await page.click('.edtab[data-i="4"]'); await page.waitForTimeout(300);
      const onOne = await page.evaluate(() => ['instBlocks', 'deploySec'].map(id => !!document.getElementById(id).offsetParent).concat([...document.querySelectorAll('#deploySec h3')].filter(h => h.offsetParent).map(h => h.textContent.trim().split(/\s/)[0])));
      // 2.80.55: the requirements, dependencies and supersedence on their own tab - Install & detection doesn't scroll.
      const fits4 = await page.evaluate(() => { const b = document.querySelector('#dlgApp .edbody') || document.getElementById('dlgApp'); return b.scrollHeight <= b.clientHeight + 1; });
      await page.click('.edtab[data-i="6"]'); await page.waitForTimeout(300);
      const onReq = await page.evaluate(() => [...document.querySelectorAll('#deploySec h3')].filter(h => h.offsetParent).map(h => h.textContent.trim().split(/\s/)[0]));
      // 2.60.0: Requirements opened by Change fold back by Collapse beside the heading.
      await page.click('.edtab[data-i="6"]'); await page.waitForTimeout(200);
      const coll = await page.evaluate(async () => {
        const wait = () => new Promise(r => setTimeout(r, 150)), shown = s => { const e = document.querySelector(s); return !!(e && e.offsetParent); };
        document.querySelector('#deploySec [data-sum="req"] button').click(); await wait();
        const open = shown('#xTime') && shown('#deploySec .foldhide[data-g="req"]') && !shown('#deploySec [data-sum="req"]');
        document.querySelector('#deploySec .foldhide[data-g="req"]').click(); await wait();
        return { open, closed: !shown('#xTime') && shown('#deploySec [data-sum="req"]') && !shown('#deploySec .foldhide[data-g="req"]') };
      });
      await page.evaluate(() => $('dlgApp').close()); await page.waitForTimeout(200);
      const own = await tabsOf('Fabrikam Timesheet');
      await page.evaluate(() => $('dlgApp').close()); await page.waitForTimeout(200);
      const fresh = await tabsOf('');
      await page.evaluate(() => $('dlgApp').close());
      check(ff.tabs.join('|') === 'App|Assignments|Details|Install & detection|Requirements' && own.tabs.join('|') === 'App|Assignments|Details|Install|Detection|Requirements', `${label}: App holds Updates; a Winget app has one Install & detection tab, an own package Install and Detection - both a Requirements tab`, JSON.stringify({ ff: ff.tabs, own: own.tabs }));
      check(onOne[0] && onOne[1] && onOne.includes('Detection') && !onOne.includes('Requirements') && fits4, `${label}: on that tab, the commands and the detection rule - it doesn't scroll`, JSON.stringify({ onOne, fits4 }));
      check(onReq.join('|') === 'Requirements|Dependencies|Supersedence', `${label}: Requirements holds the requirements, dependencies and supersedence`, JSON.stringify(onReq));
      check(coll.open && coll.closed, `${label}: Requirements open with Change and fold back with Collapse`, JSON.stringify(coll));
      check(ff.main === 'Save and send' && fresh.main === 'Save', `${label}: Save and send is the main button for an app in Intune, Save for a new one`, JSON.stringify({ ff: ff.main, fresh: fresh.main }));
      check(!errors.length, `${label}: no script errors`, errors.join(' | '));
    } finally { await ctx.close(); }
  }
  // 2.80.55: the app editor - Updates on App, a dot on a tab with changes, the footer's order, Ready to send a pill, whole
  // group names, the notifications' note under its field, one button for the icon.
  for (const dark of [false, true]) {
    const label = `app editor${dark ? ' dark' : ''}`;
    const { page, errors, ctx } = await h.open({ browser, view: 'apps', viewport: { width: 1440, height: 900 }, dark, answers: {
      '/api/install-blocks': { ok: true, own: false, form: 'winget', blocks: [
        { part: 'install', kind: 'lock', id: 'ps', label: 'PowerShell', text: '64-bit Windows PowerShell, no profile' },
        { part: 'install', kind: 'lock', id: 'find', label: 'Find winget', text: 'the newest App Installer, once it starts' },
        { part: 'install', kind: 'link', id: 'cmd', label: 'Install', text: 'winget install --id Google.Chrome -e --source winget --silent', link: 'aWinget' },
        { part: 'uninstall', kind: 'lock', id: 'uninstall', label: 'Uninstall', text: 'winget uninstall --id Google.Chrome -e --silent' }] } } });
    try {
      await page.waitForSelector('#gridBody tr[data-name]', { state: 'attached' }); await page.waitForTimeout(500);
      await page.evaluate(() => openEditor('Google Chrome')); await page.waitForSelector('#dlgApp[open]'); await page.waitForTimeout(800);
      const shown = id => page.evaluate(id => !!document.getElementById(id).offsetParent, id);
      const dots = () => page.evaluate(() => [...document.querySelectorAll('.edtab')].filter(b => !b.hidden).map(b => b.textContent + (b.classList.contains('bad') ? '!' : b.classList.contains('dirty') ? '*' : '')).join('|'));
      const app0 = { upd: await shown('aUpdHead'), ver: await shown('aVerRow'), name: await shown('aName'), fresh: await dots() };
      check(app0.upd && app0.ver && app0.name && app0.fresh === 'App|Assignments|Details|Install & detection|Requirements', `${label}: App holds its version and updates; no tab marked when nothing changed`, JSON.stringify(app0));
      // A change marks its tab; an empty required field marks it red; put back, the mark goes.
      await page.fill('#aName', 'Google Chrome X'); await page.waitForTimeout(300); const d1 = await dots();
      await page.fill('#aName', ''); await page.waitForTimeout(300); const d2 = await dots();
      await page.fill('#aName', 'Google Chrome'); await page.waitForTimeout(300); const d3 = await dots();
      await page.evaluate(() => { $('gAvailable').value = $('gAvailable').value + '\nSG-ZZ-New'; }); await page.waitForTimeout(300); const d4 = await dots();
      check(d1.startsWith('App*|') && d2.startsWith('App!|') && d3 === 'App|Assignments|Details|Install & detection|Requirements' && /Assignments\*/.test(d4),
        `${label}: a tab with a change not saved has a dot, red for an empty required field; a chip list set by the app marks its tab`, JSON.stringify({ d1, d2, d3, d4 }));
      const dot = await page.evaluate(() => { const b = [...document.querySelectorAll('.edtab')].find(x => x.classList.contains('dirty')); const a = getComputedStyle(b, '::after'); return { w: a.width, bg: a.backgroundColor, title: b.title }; });
      check(dot.w === '6px' && dot.bg !== 'rgba(0, 0, 0, 0)' && /not saved/.test(dot.title), `${label}: the dot shows and says what it means`, JSON.stringify(dot));
      // The footer: Cancel, Save, Save and send - the main one last; Ready to send a pill.
      const foot = await page.evaluate(() => {
        const btns = [...document.querySelectorAll('#dlgApp .actions > .btn')].filter(b => b.offsetParent && b.id !== 'btnAppMore').map(b => b.textContent.trim() + (b.classList.contains('primary') ? '*' : ''));
        const c = $('readyChip'), cs = getComputedStyle(c), more = $('btnAppMore').getBoundingClientRect();
        return { btns: btns.join('|'), pill: Math.abs(parseFloat(cs.borderTopLeftRadius) - 6) <= 1 && c.offsetHeight < more.height };
      });
      check(foot.btns === 'Cancel|Save|Save and send*' && foot.pill, `${label}: the footer reads Cancel, Save, Save and send (the main one last); Ready to send is a pill, lower than the buttons`, JSON.stringify(foot));
      // Assignments: a long group name whole; the notifications' note under its field.
      await page.click('.edtab[data-i="2"]'); await page.waitForTimeout(300);
      const asg = await page.evaluate(() => {
        const cut = [...document.querySelectorAll('.groups4 .chip.tag .t')].filter(t => t.offsetParent && t.scrollWidth > t.clientWidth + 1).map(t => t.textContent);
        const sel = $('aNotif').getBoundingClientRect(), note = document.querySelector('.notifrow .sub').getBoundingClientRect();
        return { cut, under: note.top >= sel.bottom - 1 && Math.abs(note.left - sel.left) < 2 };
      });
      check(!asg.cut.length && asg.under, `${label}: group names whole in Assignments; the notifications' note under its field`, JSON.stringify(asg));
      // The icon: one button - the icon (or ?) and Change, its menu with every way to set it.
      await page.click('.edtab[data-i="0"]'); await page.waitForTimeout(200);
      await page.click('#aIconMore'); await page.waitForTimeout(200);
      const ic = await page.evaluate(() => ({ inside: !!$('aIconMore').querySelector('#aIconNone, #aIcon'), loose: ['btnIconPick', 'btnIconIntune', 'btnIconFind', 'btnIconRemove'].filter(id => !!$(id).offsetParent),
        items: [...document.querySelectorAll('.menu:not([hidden]) [role=menuitem] > span:first-child')].map(x => x.textContent).join('|'),
        // Opens under the button, to its right - in the dialog (right-aligned it hung out past the dialog's left edge).
        under: (() => { const m = document.querySelector('.menu:not([hidden])'), b = $('aIconMore').getBoundingClientRect(), d = $('dlgApp').getBoundingClientRect(); const r = m.getBoundingClientRect(); return Math.abs(r.left - b.left) < 2 && r.left >= d.left; })() }));
      await page.keyboard.press('Escape');
      check(ic.inside && !ic.loose.length && ic.under && ic.items === 'Choose image...|From Intune|Find one|Remove', `${label}: one icon button with the icon in it; its menu holds Choose image, From Intune, Find one, Remove`, JSON.stringify(ic));
      // 2.80.55: App ID in Intune one quiet line; the icon menu's reason said once.
      const idl = await page.evaluate(() => { const l = document.querySelector('label.appidline'), r = l.getBoundingClientRect(), s = $('aAppLink').getBoundingClientRect(), t = l.querySelector('.lbl').getBoundingClientRect();
        return { h: Math.round(r.height), sameLine: Math.abs((t.top + t.bottom) / 2 - (s.top + s.bottom) / 2) < 3, selW: Math.round(s.width) }; });
      check(idl.h <= 34 && idl.sameLine && idl.selW < 240, `${label}: App ID in Intune is one line - its label, the ID and Link... beside each other`, JSON.stringify(idl));
      await page.click('#aIconMore'); await page.waitForTimeout(200);
      const why = await page.evaluate(() => [...document.querySelectorAll('.menu:not([hidden]) .why')].map(x => x.textContent));
      await page.keyboard.press('Escape');
      check(why.length === 1 && !/\n/.test(why[0]) && !/Intune keeps the one it has/.test(why[0]) && /no icon/.test(why[0]), `${label}: a greyed item in the icon menu says its reason once - not the button's own tip after it`, JSON.stringify(why));
      // Details: the rare fields under More details - closed while empty, the line says what is set; Requirements: hardware minimums the same.
      await page.click('.edtab[data-i="3"]'); await page.waitForTimeout(200);
      const det = await page.evaluate(() => { const any = ['mOwner', 'mDeveloper', 'mPrivacyUrl', 'mNotes'].some(id => $(id).value.trim()); return { any, open: $('mMoreFold').open, sum: $('mMoreSum').textContent, pub: !!$('mPublisher').offsetParent && !!$('mInformationUrl').offsetParent }; });
      await page.evaluate(() => { $('mMoreFold').open = false; $('mDeveloper').value = 'Google LLC'; $('mDeveloper').dispatchEvent(new Event('input', { bubbles: true })); }); await page.waitForTimeout(150);
      const det2 = await page.evaluate(() => ({ sum: $('mMoreSum').textContent, shown: $('mOwner').checkVisibility() }));
      check(det.pub && det.open === det.any && /developer/.test(det2.sum) && !det2.shown, `${label}: Details shows publisher and link; owner, developer, privacy URL and notes fold under More details - its line says which are set`, JSON.stringify({ det, det2 }));
      await page.click('.edtab[data-i="6"]'); await page.waitForTimeout(200);
      const hw = await page.evaluate(() => ({ open: $('xHwFold').open, sum: $('xHwSum').textContent, disk: $('xDisk').checkVisibility(), time: !!$('xTime').offsetParent }));
      check(!hw.open && hw.sum === '- none' && !hw.disk && hw.time, `${label}: Requirements folds the hardware minimums (none set) into one line`, JSON.stringify(hw));
      // Install & detection: the plumbing every app has named once under the rows, not a row each.
      await page.click('.edtab[data-i="4"]'); await page.waitForTimeout(400);
      const blk = await page.evaluate(() => ({ labs: [...document.querySelectorAll('#instBlocks .blab')].map(x => x.textContent).join('|'), fixed: (document.querySelector('#instBlocks .bfixed') || {}).textContent || '' }));
      check(!/PowerShell|Find winget/.test(blk.labs) && /Install/.test(blk.labs) && /Uninstall/.test(blk.labs) && /PowerShell, Find winget/.test(blk.fixed), `${label}: the install's fixed steps (PowerShell, Find winget) named once under the rows`, JSON.stringify(blk));
      // Assignments: one Fill groups menu - the standard groups and the profiles.
      await page.click('.edtab[data-i="2"]'); await page.waitForTimeout(200);
      await page.click('#btnFillGroups'); await page.waitForTimeout(200);
      const fg = await page.evaluate(() => ({ items: [...document.querySelectorAll('#fillGroupsMenu [role=menuitem] > span')].map(x => x.textContent).join('|'), head: (document.querySelector('#fillGroupsMenu .mhead') || {}).textContent, old: ['btnStdGroups', 'aProfile'].filter(id => !!$(id).offsetParent) }));
      await page.evaluate(() => [...document.querySelectorAll('#fillGroupsMenu [role=menuitem]')].find(b => b.textContent === 'Standard device').click()); await page.waitForTimeout(300);
      const got = await page.evaluate(() => ({ req: $('gRequired').value.split('\n').includes('intune-appgroup-win-device-standard'), av: $('gAvailable').value.split('\n').includes('All-Staff'), closed: $('fillGroupsMenu').hidden }));
      check(/^Standard groups\.\.\./.test(fg.items) && /Standard device/.test(fg.items) && fg.head === 'Assignment profiles' && !fg.old.length && got.req && got.av && got.closed,
        `${label}: Fill groups holds the standard groups and the profiles - a profile adds its groups`, JSON.stringify({ fg, got }));
      // A Store app: no Version and updates on App (its Updates tab was hidden).
      await page.evaluate(() => { $('dlgApp').close(); openEditor('Company Portal'); }); await page.waitForTimeout(800);
      check(!(await shown('aUpdHead')) && !(await shown('aVerRow')) && await shown('aName'), `${label}: a Store app's App part has no Version and updates`);
      check(!errors.length, `${label}: no script errors`, errors.join(' | '));
    } finally { await ctx.close(); }
  }
  // 2.80.46: nothing cut, nothing on two lines where the room is there - a field's hint read in full on every page and
  // Settings section; Settings' button rows one width each; Home's tiles and its "more" line on one line; the
  // assignments card with each group's name and its foot on one line.
  for (const w of [1440, 1000]) {
    const label = `room ${w}px`;
    const { page, errors, ctx } = await h.open({ browser, view: 'apps', viewport: { width: w, height: 900 } });
    try {
      await page.waitForSelector('#gridBody tr[data-name]', { state: 'attached' }); await page.waitForTimeout(800);
      const r = await page.evaluate(async () => {
        const sleep = ms => new Promise(res => setTimeout(res, ms));
        const c = document.createElement('canvas').getContext('2d');
        const vis = e => e.offsetParent && e.getClientRects().length;
        const cut = where => [...document.querySelectorAll('input[placeholder], textarea[placeholder]')].filter(vis).map(i => {
          const cs = getComputedStyle(i); c.font = `${cs.fontStyle} ${cs.fontWeight} ${cs.fontSize} ${cs.fontFamily}`;
          const need = c.measureText(i.placeholder).width, have = i.clientWidth - parseFloat(cs.paddingLeft) - parseFloat(cs.paddingRight);
          return need > have + 1 ? `${where} ${i.id || i.getAttribute('aria-label')}: "${i.placeholder}" ${Math.round(need)}>${Math.round(have)}` : ''; }).filter(Boolean);
        const hints = [], rows = [];
        for (const v of ['home', 'apps', 'updates', 'software', 'checks', 'groups', 'devices', 'scripts']) { showView(v); if (v === 'devices') { devSearch(); openDevicePage('d1'); } await sleep(v === 'software' ? 1500 : 700); hints.push(...cut(v)); }
        for (const sec of ['connection', 'defaults', 'updates', 'reports', 'security', 'packaging', 'diagnostics']) {
          showSettings(sec); await sleep(400); hints.push(...cut('settings:' + sec));
          for (const g of $('sec-' + sec).querySelectorAll('.actions, .toolbar.tight')) {
            const ws = [...g.children].filter(b => b.matches('.btn:not(.iconbtn)') && vis(b)).map(b => Math.round(b.getBoundingClientRect().width));
            if (ws.length > 1 && Math.max(...ws) <= 240 && Math.max(...ws) - Math.min(...ws) > 1) rows.push(`${sec}: ${ws.join(',')}`);
          }
        }
        showView('home'); await sleep(1200);
        const oneLine = e => { const rg = document.createRange(); rg.selectNodeContents(e); return new Set([...rg.getClientRects()].filter(x => x.width > 1).map(x => Math.round(x.top))).size <= 1; };
        const home = [...document.querySelectorAll('#homeStats .stat .l, #homeList li.homemore .linkbtn')].filter(vis).filter(e => !oneLine(e)).map(e => e.textContent.trim());
        showView('apps'); await sleep(300);
        return { hints, rows, home };
      });
      check(!r.hints.length, `${label}: every field's hint reads in full (pages and Settings)`, r.hints.join(' | '));
      check(!r.rows.length, `${label}: Settings' button rows are one width each`, r.rows.join(' | '));
      check(!r.home.length, `${label}: Home's tiles and its "more" line on one line`, r.home.join(' | '));
      // 2.80.47: a column hidden (View options) gives its room to the names it cut - at once, not on the next redraw.
      const freed = await page.evaluate(async () => {
        const cut = () => [...document.querySelectorAll('#gridBody td.name .nm')].filter(e => e.offsetParent && e.scrollWidth > e.clientWidth + 1).length;
        const b = document.querySelector('#listLook input[data-col="8"]'), th = document.querySelector('#grid thead th:nth-child(8)'); if (!b || !b.checked || !th || !th.offsetParent) return null;
        const before = cut(); b.click(); await new Promise(res => setTimeout(res, 900)); const after = cut(); b.click(); await new Promise(res => setTimeout(res, 300));
        return { before, after };
      });
      check(!freed || freed.before === 0 || freed.after < freed.before, `${label}: hiding a column gives its room to the names it cut`, JSON.stringify(freed));
      // The assignments card: the app with the longest group name, its update group dashed (the longer note).
      const name = await page.evaluate(() => { const a = apps.filter(x => (x.groups || []).length).sort((p, q) => Math.max(...q.groups.map(g => g.length)) - Math.max(...p.groups.map(g => g.length)))[0]; a.updGroup = a.groups[0]; renderApps(); return a.name; });
      const cell = page.locator(`#gridBody tr[data-name="${name}"] .whocell`); await cell.scrollIntoViewIfNeeded(); await cell.hover(); await page.waitForSelector('.hovercard.gcard:not([hidden])'); await page.waitForTimeout(300);
      const card = await page.evaluate(() => { const c = document.querySelector('.hovercard.gcard'), one = e => e.getBoundingClientRect().height < 30;
        const note = c.querySelector('footer .note'), btn = [...c.querySelectorAll('footer button')].find(b => b.textContent === 'Edit groups');
        return { chips: [...c.querySelectorAll('.gchip')].filter(x => !one(x) || x.scrollWidth > x.clientWidth + 1).map(x => x.textContent), foot: Math.abs(note.getBoundingClientRect().top - btn.getBoundingClientRect().top) < 12, noteCut: note.scrollWidth > note.clientWidth + 1, dashed: /Dashed/.test(note.textContent) }; });
      check(!card.chips.length && card.foot && !card.noteCut && card.dashed, `${label}: the assignments card - each group's name on one line, its note and Edit groups on one line`, JSON.stringify(card));
      check(!errors.length, `${label}: no script errors`, errors.join(' | '));
    } finally { await ctx.close(); }
  }
  // 2.80.86 (bug check): answers that arrive late, edits another save or redraw took away. Each: what a person does, and what must
  // still be there after it.
  {
    const sleep = ms => new Promise(r => setTimeout(r, ms));
    const appGet = b => (typeof h.D.appGet === 'function' ? h.D.appGet(b) : h.D.appGet);
    const late = (who, ms, v) => async b => { if ((b.name || (b.names || [])[0]) === who) await sleep(ms); return v(b); };
    const scene = async (label, opts, fn) => {
      const { page, errors, ctx } = await h.open({ browser, ...opts });
      try { await fn(page); check(!errors.length, `bug check, ${label}: no script errors`, errors.join(' | ')); }
      catch (e) { check(false, `bug check, ${label}`, String(e.message).slice(0, 300)); }
      finally { await ctx.close(); }
    };
    const closeAll = p => p.evaluate(() => { for (const d of document.querySelectorAll('dialog[open]')) d.close(); });

    let adds = [];
    await scene('add', { answers: {
      '/api/add-psadt': b => { adds.push(b); return { ok: true, name: 'Notepad++', folder: 'Packages/X', missing: [] }; },
      '/api/add-script': { ok: true, name: 'Notepad++', folder: 'f' },
      '/api/script-templates': b => ({ ok: true, templates: [{ id: 'installer', label: 'i', install: '# ' + b.name, uninstall: 'un ' + b.name }] }) } }, async p => {
      await p.evaluate(() => { openAdd('psadt'); $('apName').value = 'X'; $('apVersion').value = '1'; updateAddButton(); $('btnAddGo').click(); });
      await p.waitForTimeout(1000);
      check(adds.length === 1 && !(await p.evaluate(() => $('dlgAdd').open)), 'add: a PSADT app added closes the dialog - no second one from another click', String(adds.length));
      await closeAll(p);
      await p.evaluate(() => openAdd('script')); await p.waitForTimeout(300); await p.fill('#asName', 'First app'); await p.waitForTimeout(600);
      await p.fill('#asInstall', 'install First app; edited'); await p.evaluate(() => $('btnAddGo').click()); await p.waitForTimeout(700); await closeAll(p);
      await p.evaluate(() => openAdd('script')); await p.waitForTimeout(300); await p.fill('#asName', 'Second app'); await p.waitForTimeout(700);
      const two = await p.evaluate(() => [$('asInstall').value, $('asUninstall').value].join(' | '));
      check(two === '# Second app | un Second app', 'add: a second script app starts with its own scripts, not the first one\'s', two);
    });

    let pushes = 0, polls = 0; const pushed = [];
    await scene('groups preview', { answers: {
      '/api/push-start': b => { pushed.push(b); return { ok: true, job: 'j' + (++pushes) }; },
      '/api/job-poll': b => (b.job === 'j1' && ++polls < 5 ? { ok: true, text: '', offset: 0, done: false } : { ok: true, text: '', offset: 0, done: true, result: { success: true, data: [{ AppName: b.job === 'j1' ? 'Mozilla Firefox' : '7-Zip', ToAdd: ['G1'], ToRemove: [] }] } }) } }, async p => {
      await p.evaluate(() => { openPushGroups(['Mozilla Firefox']); }); await p.waitForTimeout(400);
      await p.evaluate(() => { $('dlgPush').close(); openPushGroups(['7-Zip']); }); await p.waitForTimeout(6500);
      const r = await p.evaluate(() => ({ rows: $('pushRows').textContent, open: $('dlgPush').open, go: !$('btnPushGo').disabled }));
      check(!(r.go && /Firefox/.test(r.rows)), 'send assignments: another app\'s comparison is never shown to be sent for this one', JSON.stringify(r));
    });

    await scene('retire', { answers: { '/api/retire-status': late('Mozilla Firefox', 1200, b => (b.name === 'Mozilla Firefox'
      ? { ok: true, groups: ['FF-group'], retiringSince: '2026-12-01', inIntune: true, progress: { done: true, text: 'Gone from all 40 devices' } } : { ok: true, groups: ['zip-group'], inIntune: true })) } }, async p => {
      await p.evaluate(() => { openRetire('Mozilla Firefox'); }); await p.waitForTimeout(200);
      await p.evaluate(() => { $('dlgRetire').close(); openRetire('7-Zip'); }); await p.waitForTimeout(1700);
      const r = await p.evaluate(() => [$('retireTitle').textContent, $('retireGroups').textContent, $('btnRetireFinish').hidden].join(' | '));
      check(/7-Zip/.test(r) && /zip-group/.test(r) && !/FF-group/.test(r) && /true$/.test(r), 'retire: another app\'s late answer doesn\'t offer Delete for this one', r);
    });

    await scene('editor', { answers: {
      '/api/app-get': late('Mozilla Firefox', 1200, b => ({ ...appGet(b), version: 'v-' + b.name, app: { ...appGet(b).app, name: b.name, wingetId: 'Id.' + b.name.length, metadata: { ...(appGet(b).app.metadata || {}), publisher: b.name === '7-Zip' ? 'Igor Pavlov' : '' } } })),
      '/api/fill-preview': async () => { await sleep(1200); return { ok: true, fill: { publisher: 'Mozilla', description: 'Firefox text' } }; } } }, async p => {
      await p.evaluate(() => { openEditor('Mozilla Firefox'); setTimeout(() => openEditor('7-Zip'), 150); }); await p.waitForTimeout(1900);
      const a = await p.evaluate(() => [$('appTitle').textContent, editingName, $('aName').value, editingVersion].join(' | '));
      check(a === 'Edit 7-Zip | 7-Zip | 7-Zip | v-7-Zip', 'editor: the app opened last stays, a slower answer for another doesn\'t replace it', a);
      await p.evaluate(() => { $('dlgApp').close(); return openEditor('Mozilla Firefox'); }); await p.evaluate(() => $('btnFillWinget').click()); await p.waitForTimeout(150);
      await p.evaluate(() => { $('dlgApp').close(); return openEditor('7-Zip'); }); await p.waitForTimeout(1600);
      const pub = await p.inputValue('#mPublisher');
      check(pub === 'Igor Pavlov', 'editor: winget\'s details asked for one app don\'t go into the next one', pub);
    });

    let un = 0;
    await scene('lists', { answers: { '/api/uninstalls': () => (++un === 1 ? { ok: false, error: 'Graph throttled' } : { ok: true, items: [{ name: '7-Zip', kind: 'group', groups: ['g'], inIntune: true, progress: { total: 5, removed: 1, failed: 0, pending: 4 } }] }), '/api/retired-list': { ok: true, apps: [] } } }, async p => {
      const order = await p.evaluate(() => { sortKey = 'status'; sortDesc = false; for (const a of apps.slice(0, 12)) if (!/^\d/.test(a.name)) a.name = `9${a.name}`; renderApps(); return visible.map(n => stageOf(apps.find(a => a.name === n)).key); });
      const seen = []; for (const k of order) if (seen[seen.length - 1] !== k) seen.push(k);
      check(seen.length === new Set(seen).size, 'apps sorted by stage: each stage in one block, also with a name that starts with a digit', order.join(','));
      const one = await p.evaluate(async () => { showView('uninstalls'); await new Promise(r => setTimeout(r, 600)); return $('unRows').textContent; });
      await p.evaluate(() => showView('home'));
      const two = await p.evaluate(async () => { showView('uninstalls'); await new Promise(r => setTimeout(r, 600)); return $('unRows').textContent; });
      check(/Not read: Graph throttled/.test(one) && !/No uninstalls/.test(one) && /1 of 5 removed/.test(two), 'uninstalls: a failed read says so and is tried again the next time', `${one.slice(0, 80)} // ${two.slice(0, 80)}`);
    });

    // Settings: what one card's save must not take from the others.
    const prefs = { ok: true, checks: { checkDriftOnStartup: true }, folders: [], defaults: { architecture: ['x64'], returnCodes: [] }, minOsChoices: [], favoriteGroups: [], profiles: [{ name: 'Std', required: ['g1'], available: [], exclude: [] }], pilotGroups: ['p'], releasePolicy: { CveCheck: false }, releaseRings: [], alerts: {} };
    const saves = []; let signedWith = 'password';
    await scene('settings', { view: 'settings', answers: {
      '/api/prefs': () => prefs, '/api/prefs-save': b => { saves.push(b); if (b.releasePolicy) Object.assign(prefs.releasePolicy, b.releasePolicy); return { ...prefs }; },
      '/api/settings-save': { ok: true, state: { ok: true, configured: true, settings: {}, cert: {} } },
      '/api/signin-settings': () => ({ ok: true, entra: true, groupName: 'SG-Admins', allowPassword: true, signedInWith: signedWith }), '/api/signin-save': { ok: true, entra: true, groupName: 'SG-New' } } }, async p => {
      // 2.80.87: signed in with Microsoft, the group and the password's tick are shown, not changed.
      const si = async () => { await p.evaluate(() => loadSignIn()); await p.waitForTimeout(100); return p.evaluate(() => [$('siGroup').disabled, $('siPassword').disabled, $('siAdminOnly').hidden].join()); };
      const siAdmin = await si(); signedWith = 'entra'; const siMemberNow = await si(); signedWith = 'password'; await si();
      check(siAdmin === 'false,false,true' && siMemberNow === 'true,true,false', 'settings, Sign-in: a member signed in with Microsoft sees the group and the password tick, and why they are locked', `${siAdmin} / ${siMemberNow}`);
      const dirty = () => p.evaluate(() => [...document.querySelectorAll('.card[data-dirty]')].map(x => x.id || x.querySelector('h2').textContent).join(','));
      await p.evaluate(() => showSettings('security')); await p.waitForTimeout(200);
      await p.check('#rpCve'); await p.fill('#rpNvdKey', 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee'); await p.click('#btnSaveSecurity'); await p.waitForTimeout(600);
      check(saves.length === 1 && saves[0].releasePolicy && saves[0].releasePolicy.CveCheck === true && await p.isChecked('#rpCve'), 'settings, Security: a new NVD key and the tick beside it are saved together', JSON.stringify(saves.map(s => Object.keys(s))));
      await p.evaluate(() => showSettings('updates')); await p.waitForTimeout(200);
      await p.evaluate(() => { for (const d of document.querySelectorAll('#sec-updates details')) d.open = true; });
      await p.uncheck('[data-rday="5"]'); await p.evaluate(() => showSettings('defaults')); await p.waitForTimeout(200);
      await p.evaluate(() => { showSettings(document.querySelector('#profRows').closest('.setsec').dataset.sec); }); await p.locator('#profRows input').first().fill('Renamed profile');
      await p.evaluate(() => loadPrefs()); await p.waitForTimeout(500);
      check(!(await p.isChecked('[data-rday="5"]')) && await p.locator('#profRows input').first().inputValue() === 'Renamed profile', 'settings: read again while cards have unsaved changes - a day unticked and a profile renamed stay', await dirty());
      await p.evaluate(() => { document.activeElement.blur(); for (const c of document.querySelectorAll('.card[data-dirty]')) markDirty(c, false); showSettings('connection'); }); await p.waitForTimeout(300);
      await p.fill('#fTenant', '11111111-2222-3333-4444-555555555555'); await p.click('#btnSave'); await p.waitForTimeout(500);
      await p.fill('#siGroup', 'SG-New'); await p.click('#btnSiSave'); await p.waitForTimeout(500);
      const left = await dirty(); check(left === '', 'settings: Connection and Sign-in saved are no longer "Unsaved changes"', left);
      await p.fill('#siGroup', 'SG-Typed'); await p.click('.subtab[data-sec="security"]'); await p.click('.subtab[data-sec="connection"]'); await p.waitForTimeout(400);
      check(await p.inputValue('#siGroup') === 'SG-Typed', 'settings: a sign-in group typed stays when the tab is changed');
    });

    await scene('dialogs', { view: 'devices', answers: {
      '/api/older-devices': async b => { if (b.name === 'Google Chrome') await sleep(1200); return { ok: true, app: b.name, current: '9', devices: [{ id: '1', name: 'PC-' + b.name, entraId: 'e1', version: '1', state: '' }], group: b.name + '-upd', requiredFor: [], versionDetection: true, deployed: true, complete: true }; },
      '/api/script-runstatus': async b => { if (b.id === 'A') await sleep(1000); return { ok: true, summary: 'summary of ' + b.id, rows: [] }; },
      '/api/group-check': async () => { await sleep(1000); return { ok: true, checked: true, missing: [] }; },
      '/api/device-apps': b => ({ ...h.D.devApps, device: { ...h.D.devApps.device, id: b.id, name: 'PC-' + b.id, entraId: 'entra-' + b.id } }) } }, async p => {
      await p.evaluate(() => { openOlder('Google Chrome'); }); await p.waitForTimeout(150); await p.evaluate(() => { $('dlgOlder').close(); openOlder('7-Zip'); }); await p.waitForTimeout(1500);
      const o = await p.evaluate(() => [olderData.app, $('olRows').textContent, $('olGroup').value].join(' | '));
      check(/^7-Zip \| PC-7-Zip/.test(o) && !/Chrome/.test(o), 'older devices: another app\'s late list doesn\'t replace this one\'s', o); await closeAll(p);
      await p.evaluate(() => { openScriptStatus({ id: 'A', displayName: 'Script A' }); }); await p.waitForTimeout(100);
      await p.evaluate(() => { $('dlgScriptStatus').close(); openScriptStatus({ id: 'B', displayName: 'Script B' }); }); await p.waitForTimeout(1300);
      const s = await p.textContent('#sStatusSummary'); check(s === 'summary of B', 'script status: the script opened last', s); await closeAll(p);
      await p.evaluate(() => { showView('scripts'); window.runJob = async (b, c) => { window.__cb = c; return true; }; openScript(null); });
      await p.fill('#sName', 'First'); await p.fill('#sContent', 'x'); await p.click('#btnScriptIntune'); await p.waitForTimeout(200);
      await p.evaluate(() => { $('dlgScript').close(); openScript(null); }); await p.fill('#sName', 'Second'); await p.evaluate(() => __cb(true, {})); await p.waitForTimeout(200);
      check(await p.evaluate(() => $('dlgScript').open && $('sName').value === 'Second'), 'scripts: one sent before that finishes doesn\'t close the one being written now'); await closeAll(p);
      await p.evaluate(() => { window.runJob = async b => { window.__job = b; return true; }; showView('devices'); devSearch(); openDevicePage('d1'); }); await p.waitForTimeout(900);
      await p.evaluate(() => $('btnDevGroup').click()); await p.waitForTimeout(400); await p.keyboard.type('SG-Test'); await p.waitForTimeout(500); await p.keyboard.press('Enter'); await p.waitForTimeout(150);
      await p.evaluate(() => openDevicePage('d2')); await p.waitForTimeout(1500);
      const j = await p.evaluate(() => JSON.stringify(window.__job || null)); check(/entra-d1/.test(j) && !/entra-d2/.test(j), 'device: put in a group - the device it was asked for, not the one opened meanwhile', j);
    });

    await scene('groups page', { view: 'groups', answers: { '/api/device-find': async b => { await sleep(150); return { ok: true, devices: h.D.devices.filter(d => !b.q || d.name.toLowerCase().includes(b.q.toLowerCase())) }; } } }, async p => {
      const G = h.D.G.filter(g => !g.startsWith('[')), last = h.D.devices[h.D.devices.length - 1];
      await p.evaluate(g => { window.runJob = async (b, c) => { window.__cb = c; return true; }; return openGroup(g); }, G[0]); await p.waitForTimeout(400);
      await p.evaluate(() => { toAdd.set('u1', { id: 'u1', name: 'Anna', type: 'User' }); renderAdd(); }); await p.fill('#gDesc', 'typed by me');
      await p.evaluate(() => { removeMember(group.members[0]); }); await p.waitForTimeout(200);
      await p.evaluate(() => { const d = [...document.querySelectorAll('dialog[open]')].pop(); d.querySelector('.danger, .primary').click(); }); await p.waitForTimeout(300);
      await p.evaluate(() => __cb(true, {}, {})); await p.waitForTimeout(500);
      const s = await p.evaluate(() => ({ add: [...toAdd.keys()].join(','), desc: $('gDesc').value }));
      check(s.add === 'u1' && s.desc === 'typed by me', 'groups: a member removed - who is still to be added and the description typed stay', JSON.stringify(s));
      await p.evaluate(() => { const src = async q => (await api('/api/device-find', { q })).devices.map(d => ({ value: d.id, label: d.name })); pickOne({ title: 't', delay: 300, source: src }).then(v => { window.__pick = v; }); });
      await p.waitForTimeout(500); await p.keyboard.type(last.name, { delay: 5 }); await p.keyboard.press('Enter'); await p.waitForTimeout(500);
      const k = await p.evaluate(() => JSON.stringify(window.__pick || null)); check(k === 'null' || k.includes(last.name), 'chooser: Enter before the search answered never takes a row of the list before it', k);
    });

    // A version typed in the list: a redraw (the check that runs every minute) leaves the field.
    await scene('version field', {}, async p => {
      const kept = await p.evaluate(async () => {
        const row = [...document.querySelectorAll('#gridBody tr[data-name]')].map(r => apps.find(a => a.name === r.dataset.name)).find(a => a && a.wingetId);
        const f = el('input', { class: 'vinput' }); document.querySelector(`#gridBody tr[data-name="${CSS.escape(row.name)}"] td`).append(f); f.value = '9.9'; f.focus();
        renderApps(); const a = document.activeElement === f && f.isConnected; f.dataset.done = '1'; renderApps(); return { a, drawn: !f.isConnected }; });
      check(kept.a && kept.drawn, 'apps: a version being typed stays when the list is drawn again, and the list is drawn once it is done', JSON.stringify(kept));
    });

    // 2.80.88: an app page's Versions - its buttons have room above, below and between them (they touched the heading below).
    await scene('versions buttons', { answers: { '/api/release-info': { ok: true, managed: false } } }, async p => {
      const r = await p.evaluate(async () => {
        const a = apps.find(x => x.wingetId && !/^(9|XP)/.test(x.wingetId)); a.hasAppId = true; a.pilotVersion = ''; a.previousVersions = ['1.0', '2.0'];
        openAppPage(a.name, 'versions'); await new Promise(res => setTimeout(res, 1500));
        const box = e => e.getBoundingClientRect(), row = document.querySelector('#apsec-versions .pacts'), b = [...row.querySelectorAll('button')].map(box);
        const text = box(row.previousElementSibling), next = box(document.querySelector('#apsec-versions .vlist h3'));
        return { n: b.length, above: b[0].top - text.bottom, below: next.top - b[0].bottom, between: Math.min(...b.slice(1).map((x, i) => x.left - b[i].right)) }; });
      check(r.n >= 2 && r.above >= 8 && r.below >= 16 && r.between >= 6, 'app page, Versions: room around its buttons', JSON.stringify(r));
      if (process.env.ICA_SHOT) await p.screenshot({ path: process.env.ICA_SHOT });
    });
  }
} finally { await browser.close(); }
console.log(failed ? `FAILED: ${failed} of ${failed + passed}.` : `PASSED: ${passed} check(s).`);
process.exit(failed ? 1 : 0);
