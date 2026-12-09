// Intune App Catalog - layout test with realistic data (2.49.0).
// The pages with 25 apps, long group names, releases in pilot and failed installs - at 2000, 1440 and 1000 pixels, light
// and dark. Every layout fault found by eye so far came only with data like this: a table wider than its page (buttons
// off-screen), a card wider than its column, a page that scrolls sideways. No server and no tenant: the UI is served
// from disk and every /api/ call answered from layout/data.cjs.
//
//   node code/tests/ui/Layout.Tests.mjs [--shots <folder>]
import { createRequire } from 'node:module';
import { mkdirSync } from 'node:fs';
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
  { name: 'updates', view: 'updates', fit: { updGrid: [2000, 1440] } },
  { name: 'home', view: 'home' },
  { name: 'groups', view: 'groups', fit: { '*': [2000, 1440] }, run: p => p.evaluate(() => openGroup('intune-appgroup-win-device-standard')) },
  { name: 'devices', view: 'devices', fit: { '*': [2000, 1440] }, run: p => p.evaluate(() => { devSearch(); openDevicePage('d1'); }) },
  { name: 'apppage', view: 'apps', fit: { '*': [2000, 1440, 1000] }, run: p => p.evaluate(() => openAppPage('Mozilla Firefox', 'overview')) },
];

const browser = await chromium.launch();
try {
  for (const dark of [false, true]) {
    for (const w of [2000, 1440, 1000]) {
      for (const pg of pages) {
        const label = `${pg.name} ${w}px${dark ? ' dark' : ''}`;
        const { page, errors, ctx } = await h.open({ browser, view: pg.view, viewport: { width: w, height: 900 }, dark });
        try {
          if (pg.run) { await pg.run(page); await page.waitForTimeout(800); }
          const m = await page.evaluate(() => ({
            page: document.documentElement.scrollWidth - innerWidth,
            tables: [...document.querySelectorAll('.tablewrap')].filter(x => x.offsetParent).map(x => ({ id: (x.querySelector('table') || {}).id || '', over: x.scrollWidth - x.clientWidth })),
            // A column squeezed to nothing (2.49.0: the group's details were 30px wide on a 1000px window).
            squeezed: [...document.querySelectorAll('.gsplit > *, .devsplit > *, .pfacts > *, .homegrid > *')].filter(x => x.offsetParent && !/splitter/.test(x.className) && x.getBoundingClientRect().width > 0 && x.getBoundingClientRect().width < 160 && x.offsetWidth < x.scrollWidth + 160 && getComputedStyle(x).display !== 'none' && (x.textContent || '').trim().length > 0).map(x => (x.id || x.className) + ':' + Math.round(x.getBoundingClientRect().width)),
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
          check(!errors.length, `${label}: no script errors`, errors.join(' | '));
          if (shots) await page.screenshot({ path: join(shots, `${pg.name}-${w}${dark ? '-dark' : ''}.png`) });
        } finally { await ctx.close(); }
      }
    }
  }
} finally { await browser.close(); }
console.log(failed ? `FAILED: ${failed} of ${failed + passed}.` : `PASSED: ${passed} check(s).`);
process.exit(failed ? 1 : 0);
