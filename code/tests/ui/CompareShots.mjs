// Intune App Catalog - visual regression check (2.45.0).
// Compares two folders of screenshots made by WebUi.Tests.mjs --shots <folder>: one from before a change (main, the
// last release), one from after. Each pair is compared pixel by pixel in Chromium (no extra packages); a page that
// changed more than the threshold is listed, and with --diff <folder> a picture of it is written - the changed pixels
// in red over a faded copy of the new screenshot.
//
//   node code/tests/ui/CompareShots.mjs <before> <after> [--diff <folder>] [--threshold 0.5]
//
// Exit code 0: nothing changed beyond the threshold; 1: something did (the list says what); 2: wrong arguments.
import { chromium } from 'playwright';
import { readdirSync, readFileSync, writeFileSync, mkdirSync, existsSync } from 'node:fs';
import { join, resolve } from 'node:path';

const args = process.argv.slice(2);
const opt = name => { const i = args.indexOf(name); return i >= 0 ? args.splice(i, 2)[1] : null; };
const diffDir = opt('--diff');
const threshold = Number(opt('--threshold') ?? '0.5');   // percent of the pixels
const [before, after] = args.map(a => resolve(a));
if (!before || !after || !existsSync(before) || !existsSync(after) || !(threshold >= 0)) {
  console.error('Usage: node CompareShots.mjs <before-folder> <after-folder> [--diff <folder>] [--threshold <percent>]');
  process.exit(2);
}
if (diffDir) mkdirSync(diffDir, { recursive: true });

const pngs = dir => new Set(readdirSync(dir).filter(f => f.toLowerCase().endsWith('.png')));
const a = pngs(before), b = pngs(after);
const both = [...a].filter(f => b.has(f)).sort();
const gone = [...a].filter(f => !b.has(f)).sort(), added = [...b].filter(f => !a.has(f)).sort();

const browser = await chromium.launch();
const page = await browser.newPage();
const changed = [];
for (const f of both) {
  const r = await page.evaluate(async ([x, y, wantDiff]) => {
    const load = src => new Promise((ok, bad) => { const i = new Image(); i.onload = () => ok(i); i.onerror = bad; i.src = src; });
    const [i1, i2] = await Promise.all([load(x), load(y)]);
    if (i1.width !== i2.width || i1.height !== i2.height) return { size: `${i1.width}x${i1.height} -> ${i2.width}x${i2.height}`, percent: 100 };
    const w = i1.width, h = i1.height, c = new OffscreenCanvas(w, h), g = c.getContext('2d');
    g.drawImage(i1, 0, 0); const d1 = g.getImageData(0, 0, w, h).data;
    g.clearRect(0, 0, w, h); g.drawImage(i2, 0, 0); const d2 = g.getImageData(0, 0, w, h).data;
    const out = wantDiff ? g.getImageData(0, 0, w, h) : null;
    let n = 0;
    for (let p = 0; p < d1.length; p += 4) {
      // A small tolerance per channel: anti-aliasing and font smoothing differ by a few levels between runs.
      const diff = Math.abs(d1[p] - d2[p]) + Math.abs(d1[p + 1] - d2[p + 1]) + Math.abs(d1[p + 2] - d2[p + 2]);
      if (diff > 24) { n++; if (out) { out.data[p] = 230; out.data[p + 1] = 30; out.data[p + 2] = 30; out.data[p + 3] = 255; } }
      else if (out) { out.data[p + 3] = 70; }
    }
    let png = null;
    if (out && n) { g.putImageData(out, 0, 0); const blob = await c.convertToBlob({ type: 'image/png' }); const u = new Uint8Array(await blob.arrayBuffer()); let bin = ''; for (let k = 0; k < u.length; k += 0x8000) bin += String.fromCharCode(...u.subarray(k, k + 0x8000)); png = btoa(bin); }
    return { percent: Math.round(10000 * n / (w * h)) / 100, png };
  }, [`data:image/png;base64,${readFileSync(join(before, f)).toString('base64')}`, `data:image/png;base64,${readFileSync(join(after, f)).toString('base64')}`, !!diffDir]);
  if (r.percent > threshold) {
    changed.push({ f, ...r });
    if (diffDir && r.png) writeFileSync(join(diffDir, f.replace(/\.png$/i, '-diff.png')), Buffer.from(r.png, 'base64'));
  }
}
await browser.close();

for (const c of changed) console.log(`CHANGED: ${c.f} - ${c.size ? `size ${c.size}` : `${c.percent} % of the pixels`}`);
for (const f of gone) console.log(`GONE: ${f} (only in ${before})`);
for (const f of added) console.log(`NEW: ${f} (only in ${after})`);
console.log(`${both.length} compared, ${changed.length} changed beyond ${threshold} %, ${gone.length} gone, ${added.length} new.`);
process.exit(changed.length || gone.length ? 1 : 0);
