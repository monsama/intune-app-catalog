// Intune App Catalog - web interface: the Catalog menu's tools and managed-update actions -
// replacing a group, CSV, winget's newest versions, setting up a tenant, install status of
// every app, release / promote / withdraw / roll back, apps worth adding. Loaded after apps.js.
'use strict';

// ---------------------------------------------------------------- replace a group (catalog only)
let replaceNames = [];
function openReplace({ names = [], old = '' }) {
  if (wcResume('dlgReplace')) return;
  replaceNames = names;
  const pool = names.length ? apps.filter(a => names.includes(a.name)) : apps;
  const used = [...new Set(pool.flatMap(a => a.groups || []))].sort((a, b) => a.localeCompare(b));
  if (!used.length) { toast('None of these apps is assigned to a group.', true); return; }
  $('rpTitle').textContent = names.length ? `Replace a group on ${names.length} app${names.length === 1 ? '' : 's'}` : 'Replace a group';
  $('rpText').textContent = 'Every assignment to the old group - Required, Available, Uninstall and Excluded - names the new one instead, in the catalog. Entra ID isn\'t touched (Rename on the Groups page renames a group there). Send assignments sends it to Intune.';
  $('rpOld').replaceChildren(...used.map(g => el('option', { value: g, text: g })));
  if (old && used.some(g => g.toLowerCase() === old.toLowerCase())) $('rpOld').value = used.find(g => g.toLowerCase() === old.toLowerCase());
  const known = [...new Set(apps.flatMap(a => a.groups || []).concat((prefs && prefs.favoriteGroups) || []))].sort();
  $('rpKnown').replaceChildren(...known.map(g => el('option', { value: g })));
  $('rpNew').value = ''; $('rpErr').hidden = true;
  const count = () => { const o = $('rpOld').value.toLowerCase(); const n = pool.filter(a => (a.groups || []).some(g => g.toLowerCase() === o)).length; $('rpCount').textContent = `${n} app${n === 1 ? '' : 's'} use it.`; };
  $('rpOld').onchange = count; count();
  $('dlgReplace').showModal(); $('rpNew').focus();
}
$('rpNew').addEventListener('keydown', e => { if (e.key === 'Enter') { e.preventDefault(); $('btnReplaceGo').click(); } });
$('btnReplaceGo').addEventListener('click', async () => {
  const oldName = $('rpOld').value, newName = $('rpNew').value.trim();
  if (!newName) { $('rpErr').textContent = 'Type the new group name.'; $('rpErr').hidden = false; return; }
  const r = await api('/api/replace-group', { old: oldName, new: newName, names: replaceNames });
  if (!r.ok) { $('rpErr').textContent = r.error; $('rpErr').hidden = false; return; }
  $('dlgReplace').close();
  toast(`Replaced ${oldName} with ${newName} on ${nWord(r.changed.length, 'app')} in the catalog.`);
  await loadApps();
  if (groupsLoaded) { await loadGroups(); if (group && group.name.toLowerCase() === oldName.toLowerCase()) openGroup(newName); }
  if (r.deployed.length && await ask(`Send assignments for the ${nWord(r.deployed.length, 'deployed app')} now?\n\n${r.deployed.join('\n')}`, { ok: 'Send assignments', danger: false })) openPushGroups(r.deployed);
});

// ---------------------------------------------------------------- CSV export and import
async function exportCsv() {
  const r = await api('/api/csv-export');
  if (!r.ok) { toast(r.error, true); return; }
  // A byte-order mark, so Excel reads the file as UTF-8 (umlauts, accents).
  const url = URL.createObjectURL(new Blob(['﻿' + r.text], { type: 'text/csv;charset=utf-8' }));
  const a = el('a', { href: url, download: `intune-app-catalog-${new Date().toISOString().slice(0, 10)}.csv` });
  document.body.append(a); a.click(); a.remove();
  setTimeout(() => URL.revokeObjectURL(url), 10000);
  toast(`Exported ${nWord(r.count, 'app')} to your Downloads folder. Edit in Excel, save as CSV, then More > Whole catalog > Import from CSV.`);
}
let csvText = '', csvChanges = [];
function openCsvImport() {
  if (wcResume('dlgCsv')) return;
  csvText = ''; csvChanges = [];
  $('csvFile').value = ''; $('csvName').textContent = '';
  $('csvPreview').hidden = true; $('csvErr').hidden = true; $('csvNote').textContent = ''; $('csvLog').hidden = true; $('csvLog').textContent = ''; $('csvPushRow').hidden = true;
  $('btnCsvGo').disabled = true; $('btnCsvGo').textContent = 'Apply'; $('btnCsvClose').textContent = 'Cancel'; $('btnCsvClose').hidden = false;
  $('dlgCsv').showModal();
}
$('csvFile').addEventListener('change', async () => {
  const f = $('csvFile').files[0];
  $('csvErr').hidden = true; $('btnCsvGo').disabled = true; $('csvPreview').hidden = true;
  if (!f) return;
  if (f.size > 5 * 1024 * 1024) { $('csvErr').textContent = 'The file is too large for a catalog (over 5 MB).'; $('csvErr').hidden = false; return; }
  // UTF-8 (what Export writes); a file Excel re-saved in its default "CSV" (Windows-1252) is read as that instead of turning umlauts into �.
  const buf = await f.arrayBuffer();
  try { csvText = new TextDecoder('utf-8', { fatal: true }).decode(buf); } catch (e) { csvText = new TextDecoder('windows-1252').decode(buf); }
  $('csvName').textContent = 'Reading...';
  const r = await api('/api/csv-import', { text: csvText, preview: true });
  $('csvName').textContent = '';
  if (!r.ok) { $('csvErr').textContent = r.error; $('csvErr').hidden = false; return; }
  csvChanges = r.changes;
  const notes = [];
  $('csvNote').textContent = '';
  if (r.errors.length) notes.push('Fix these rows first: ' + r.errors.join('; '));
  if (r.notFound.length) notes.push(`Not in the catalog, skipped: ${r.notFound.join(', ')}.`);
  for (const w of r.warnings || []) notes.push(w);
  if (r.ignoredColumns.length) notes.push(`Columns that aren't read: ${r.ignoredColumns.join(', ')}.`);
  previewTable($('csvPreview'), r.changes, 'Nothing differs from the catalog.');
  $('csvNote').textContent = notes.filter(n => !n.startsWith('Fix')).join(' ');
  if (r.errors.length) { $('csvErr').textContent = notes[0]; $('csvErr').hidden = false; }
  const n = new Set(r.changes.map(c => c.app)).size;
  $('btnCsvGo').disabled = !r.changes.length || r.errors.length > 0;
  $('btnCsvGo').textContent = r.changes.length ? `Apply ${r.changes.length} change${r.changes.length === 1 ? '' : 's'} to ${n} app${n === 1 ? '' : 's'}` : 'Apply';
  const deployedTouched = r.apps.filter(a => apps.some(x => x.name === a && x.hasAppId));
  $('csvPushRow').hidden = !deployedTouched.length;
});
$('btnCsvGo').addEventListener('click', async () => {
  if ($('btnCsvGo').textContent === 'Done') { $('dlgCsv').close(); return; }
  $('btnCsvGo').disabled = true;
  const r = await api('/api/csv-import', { text: csvText });
  // A failed apply can be tried again (2.38.12 - Apply stayed off until the file was chosen again).
  if (!r.ok) { $('csvErr').textContent = r.error; $('csvErr').hidden = false; $('btnCsvGo').disabled = false; return; }
  toast(`Imported ${nWord(r.changes.length, 'change')} on ${nWord(r.apps.length, 'app')}. Undo takes it back.`);
  $('btnCsvClose').textContent = 'Close';
  await loadApps();
  if (groupsLoaded) loadGroups();
  const groupFields = ['requiredFor', 'availableFor', 'uninstallFor', 'excludeFor'];
  const meta = r.deployed.filter(a => r.changes.some(c => c.app === a && !groupFields.includes(c.field)));
  const grp = r.deployed.filter(a => r.changes.some(c => c.app === a && groupFields.includes(c.field)));
  if ($('csvPush').checked && meta.length) {
    $('csvLog').hidden = false;
    const done = await runEach(meta, name => ({ name, metadataOnly: true }), { path: '/api/deploy-start', log: 'csvLog', startText: 'Sending settings for ' });
    toast(`Settings sent for ${done.length} of ${nWord(meta.length, 'app')}.`, done.length < meta.length);
  }
  keepWidth($('btnCsvGo')); $('btnCsvGo').textContent = 'Done'; $('btnCsvGo').disabled = false; $('btnCsvClose').hidden = true;
  if (grp.length && await ask(`Send assignments for the ${nWord(grp.length, 'deployed app')} whose groups changed?\n\n${grp.join('\n')}`, { ok: 'Send assignments', danger: false })) { $('dlgCsv').close(); openPushGroups(grp); }
});

// ---------------------------------------------------------------- export and import of apps (2.38.65)
// Export: the server writes the .zip in the background, the page fetches it in pieces of 4 MB - straight to a file
// where the browser can (Chrome, Edge: the user picks where first), else collected and saved as a download.
let lxNames = [], lxId = '', lxRun = 0;
const lxFileName = names => {
  const d = new Date().toISOString().slice(0, 10);
  return names.length === 1 ? `${names[0].replace(/[^A-Za-z0-9._-]+/g, '-').replace(/^[-.]+|[-.]+$/g, '') || 'app'}-${d}.zip` : `intune-app-catalog-library-${d}.zip`;
};
const fromB64 = t => { const s = atob(t), a = new Uint8Array(s.length); for (let i = 0; i < s.length; i++) a[i] = s.charCodeAt(i); return a; };
function openLibExport(names) {
  if (wcResume('dlgLibExport')) return;
  const pool = names.length ? apps.filter(a => names.includes(a.name)) : apps;
  if (!pool.length) { toast('The catalog is empty - nothing to export.', true); return; }
  lxNames = pool.map(a => a.name);
  if (!names.length) lxNames = [];
  $('lxTitle').textContent = names.length ? `Export ${nWord(pool.length, 'app')}` : 'Export library';
  const own = pool.filter(a => !a.wingetId && !(a.office && !a.wingetId)).length;
  $('lxSummary').textContent = names.length && pool.length <= 5
    ? `${pool.map(a => a.name).join(', ')}${own ? ` - ${own === pool.length ? 'with' : `${own} of them custom packages, with`} the files in their packages folder` : ''}.`
    : `${nWord(pool.length, 'app')}${own ? `, ${own} of them custom packages - the files in their packages folders come along` : ''}.`;
  $('lxProgress').hidden = true; $('lxBar').style.width = '0'; $('lxNote').textContent = ''; $('lxErr').hidden = true;
  $('btnLxGo').textContent = 'Export'; $('btnLxGo').disabled = false; $('btnLxClose').textContent = 'Cancel'; $('btnLxClose').hidden = false;
  $('dlgLibExport').showModal();
}
// An export is let go on the server once - and only the one this run started (2.38.66: a stopped run let go of the next one).
const lxDone = id => { if (!id) return; api('/api/library-export-done', { exportId: id }); if (lxId === id) lxId = ''; };
$('dlgLibExport').addEventListener('close', () => { lxRun++; lxDone(lxId); });
$('btnLxGo').addEventListener('click', async () => {
  if ($('btnLxGo').textContent === 'Done') { $('dlgLibExport').close(); return; }
  const run = ++lxRun, fileName = lxFileName(lxNames);
  let sink = null;
  if (window.showSaveFilePicker) {
    try {
      const h = await window.showSaveFilePicker({ suggestedName: fileName, types: [{ description: 'Intune App Catalog export', accept: { 'application/zip': ['.zip'] } }] });
      sink = await h.createWritable();
    } catch (e) { if (e && e.name === 'AbortError') return; sink = null; }
  }
  const say = (t, f) => { $('lxNote').textContent = t; if (f != null) $('lxBar').style.width = `${Math.round(100 * Math.min(1, f))}%`; };
  let myId = '';
  const fail = async msg => {
    if (sink) { try { await sink.abort(); } catch (e) { /* nothing written to keep */ } }
    lxDone(myId);
    if (run !== lxRun) return;
    $('lxErr').textContent = msg; $('lxErr').hidden = false; $('btnLxGo').disabled = false;
  };
  $('lxErr').hidden = true; $('btnLxGo').disabled = true; $('lxProgress').hidden = false; say('Starting...', 0);
  const st = await api('/api/library-export', { names: lxNames });
  if (!st.ok) return fail(st.error);
  myId = lxId = st.exportId;
  if (run !== lxRun) return fail('Stopped.');
  // Without a file to write to, the browser holds the whole .zip in memory until it is saved - asked first when that is a lot.
  if (!sink && st.bytes > 1024 * 1024 * 1024 && !(await ask(`The .zip will be about ${fmtMB(st.bytes)}. This browser keeps all of it in memory until it is saved, which can fail for a file this big.\n\nChrome or Edge write it straight to a file instead. Export here anyway?`, { ok: 'Export', danger: false }))) return fail('Stopped - export in Chrome or Edge, or select fewer apps (More > Export).');
  let s;
  for (;;) {
    if (run !== lxRun) return fail('Stopped.');
    s = await api('/api/library-export-status', { exportId: st.exportId });
    if (!s.ok) return fail(s.error);
    if (s.done) break;
    say(s.total ? `Writing the .zip - ${Math.round(100 * s.written / s.total)} % of ${fmtMB(s.total)}` : 'Writing the .zip...', s.total ? 0.5 * s.written / s.total : 0);
    await new Promise(r => setTimeout(r, 1000));
  }
  const parts = [];
  for (let off = 0; off < s.size;) {
    if (run !== lxRun) return fail('Stopped.');
    const c = await api('/api/library-export-chunk', { exportId: st.exportId, offset: off });
    if (!c.ok) return fail(c.error);
    const bin = fromB64(c.data);
    if (!bin.length) return fail('The .zip ended early - export again.');
    try { if (sink) await sink.write(bin); else parts.push(bin); } catch (e) { return fail(`The file couldn't be written: ${e.message}`); }
    off += bin.length;
    say(`Saving ${fileName} - ${Math.round(100 * off / s.size)} % of ${fmtMB(s.size)}`, 0.5 + 0.5 * off / s.size);
  }
  try {
    if (sink) await sink.close();
    else {
      const url = URL.createObjectURL(new Blob(parts, { type: 'application/zip' }));
      const a = el('a', { href: url, download: fileName });
      document.body.append(a); a.click(); a.remove();
      setTimeout(() => URL.revokeObjectURL(url), 60000);
    }
  } catch (e) { return fail(`The file couldn't be saved: ${e.message}`); }
  lxDone(myId);
  say('', 1); $('lxProgress').hidden = true;
  $('lxSummary').textContent = `${fileName} saved (${fmtMB(s.size)}): ${nWord(st.apps, 'app')}, ${nWord(st.files, 'package file')}.${(st.skipped || []).length ? ` Left out (links): ${st.skipped.length}.` : ''}`;
  keepWidth($('btnLxGo')); $('btnLxGo').textContent = 'Done'; $('btnLxGo').disabled = false; $('btnLxClose').hidden = true;
  toast(`Exported ${nWord(st.apps, 'app')} to ${fileName}. On the other instance: More > Whole catalog > Import library.`);
});

// Import: the .zip is uploaded in pieces (as an installer is), then shown app by app before anything is added.
let liUpload = '', liRows = [], liRun = 0, liBusy = false;
function liReset() {
  if (liUpload) api('/api/upload-cancel', { uploadId: liUpload });
  liUpload = ''; liRows = [];
  $('liPreview').hidden = true; $('liPreview').replaceChildren(); $('liModeRow').hidden = true; $('liProgress').hidden = true; $('liBar').style.width = '0';
  $('liErr').hidden = true; $('liNote').textContent = '';
  $('btnLiGo').disabled = true; $('btnLiGo').textContent = 'Import'; $('btnLiClose').textContent = 'Cancel'; $('btnLiClose').hidden = false;
  document.querySelector('input[name=liMode][value=other]').checked = true;
}
function openLibImport() {
  if (wcResume('dlgLibImport')) return;
  liRun++; liReset(); $('liFile').value = '';
  $('dlgLibImport').showModal();
}
// While the import runs the dialog stays (2.38.66): closing it deleted the .zip the server was still unpacking.
$('dlgLibImport').addEventListener('cancel', e => { if (liBusy) { e.preventDefault(); toast('The import is still running - wait for it to finish.', true); } });
$('dlgLibImport').addEventListener('close', () => { liRun++; if (liUpload && !liBusy) { api('/api/upload-cancel', { uploadId: liUpload }); liUpload = ''; } });
const liChosen = () => [...$('liPreview').querySelectorAll('select[data-app]')].map(s => ({ name: s.dataset.app, action: s.value }));
function liCount() {
  const n = liChosen().filter(x => x.action !== 'skip').length;
  $('btnLiGo').disabled = !n;
  $('btnLiGo').textContent = n ? `Import ${nWord(n, 'app')}` : 'Import';
}
function liRender(pv) {
  const kb = n => n ? `, ${fmtMB(n)}` : '';
  const row = a => {
    let pick;
    if (a.state === 'blocked') pick = el('span', { class: 'muted', text: 'Not possible' });
    else pick = el('select', { 'data-app': a.name, 'aria-label': `Import ${a.name}`, onchange: liCount },
      ...(a.state === 'exists' ? [['skip', 'Skip'], ['replace', 'Replace']] : [['add', 'Add'], ['skip', 'Skip']]).map(([v, t]) => el('option', { value: v, text: t })));
    // What it would do on devices, before it is added (2.38.66): its groups, its install command, the Intune app it updates.
    const roles = [['Required', a.required], ['Available', a.available], ['Uninstall', a.uninstallFor]].filter(([, g]) => (g || []).length).map(([k, g]) => `${k}: ${g.join(', ')}`);
    const facts = [roles.join(' · '), a.appId ? `App ID ${a.appId} (kept only for the same tenant)` : '', a.autoRelease ? 'automatic release (turned off on import)' : ''].filter(Boolean).join(' · ');
    return el('tr', {},
      el('td', { class: 'name' }, el('span', { text: a.name }), a.why ? el('span', { class: 'why', text: a.why }) : '',
        facts ? el('span', { class: 'why', text: facts }) : '',
        // What runs as SYSTEM on devices, whole (2.52.0) - its commands and detection script; a winget app's own ones are replaced.
        a.regenerated ? el('span', { class: 'why warntext', text: 'Its commands aren\'t winget\'s own - the generated ones are used instead.' }) : '',
        (a.install || a.uninstall || a.detectScript) && !a.regenerated ? el('details', { class: 'licmds' }, el('summary', { class: 'why', text: 'What it runs on devices' }),
          a.install ? el('pre', { class: 'mono small', text: 'Install: ' + a.install }) : '', a.uninstall ? el('pre', { class: 'mono small', text: 'Uninstall: ' + a.uninstall }) : '',
          a.detectScript ? el('pre', { class: 'mono small', text: 'Detection script:\n' + a.detectScript }) : '') : ''),
      el('td', { text: a.kind }),
      el('td', { text: a.files ? `${nWord(a.files, 'file')}${kb(a.bytes)}` : '-' }),
      el('td', { class: 'state', text: a.state === 'exists' ? 'In the catalog' : a.state === 'new' ? 'New' : '' }),
      el('td', {}, pick));
  };
  $('liPreview').replaceChildren(el('div', { class: 'tablewrap short' }, el('table', { class: 'plan' },
    el('thead', {}, el('tr', {}, ...['App', 'Kind', 'Package files', 'Here', 'Import'].map(t => el('th', { text: t })))),
    el('tbody', {}, ...pv.apps.map(row)))));
  $('liPreview').hidden = false;
  $('liModeRow').hidden = !pv.apps.some(a => a.hasAppId);
  const when = pv.exportedAt ? new Date(pv.exportedAt).toLocaleString() : '';
  const ex = pv.apps.filter(a => a.state === 'exists').length, bl = pv.apps.filter(a => a.state === 'blocked').length;
  $('liNote').textContent = `${nWord(pv.apps.length, 'app')} in the export${when ? ` of ${when}` : ''}${pv.appVersion ? ` (version ${pv.appVersion})` : ''}.`
    + (ex ? ` ${ex} ${ex === 1 ? 'is' : 'are'} in this catalog already - Replace takes the export's settings and files${pv.apps.some(a => a.state === 'exists' && a.hasAppId) ? ', the link to Intune here stays' : ''}.` : '')
    + (bl ? ` ${bl} can't be imported - see why under ${bl === 1 ? 'its' : 'their'} name.` : '');
  liCount();
}
$('liFile').addEventListener('change', async () => {
  const f = $('liFile').files[0], run = ++liRun;
  liReset();
  if (!f) return;
  const err = t => { if (run !== liRun) return; $('liErr').textContent = t; $('liErr').hidden = false; $('liProgress').hidden = true; };
  if (!/\.zip$/i.test(f.name)) return err('Choose the .zip that Export library or More > Export made.');
  const say = (t, frac) => { if (run !== liRun) return; $('liProgressText').textContent = t; if (frac != null) $('liBar').style.width = `${Math.round(100 * frac)}%`; };
  $('liProgress').hidden = false; say(`Uploading ${f.name}...`, 0);
  const st = await api('/api/upload-start', { fileName: f.name, size: f.size, purpose: 'library' });
  if (!st.ok) return err(st.error);
  if (run !== liRun) { api('/api/upload-cancel', { uploadId: st.uploadId }); return; }
  liUpload = st.uploadId;
  for (let off = 0; off < f.size; off += PIECE) {
    if (run !== liRun) return;
    const r = await api('/api/upload-chunk', { uploadId: st.uploadId, offset: off, data: b64(await f.slice(off, off + PIECE).arrayBuffer()) });
    if (!r.ok) return err(r.error);
    say(`Uploading ${f.name} - ${Math.round(100 * r.received / f.size)} % of ${fmtMB(f.size)}`, r.received / f.size);
  }
  const fin = await api('/api/upload-finish', { uploadId: st.uploadId });
  if (!fin.ok) return err(fin.error);
  say(`Reading ${f.name}...`, 1);
  const pv = await api('/api/library-import-preview', { uploadId: st.uploadId });
  if (run !== liRun) return;
  $('liProgress').hidden = true;
  if (!pv.ok) return err(pv.error);
  liRows = pv.apps;
  if (!liRows.length) return err('The export holds no apps.');
  liRender(pv);
});
$('btnLiGo').addEventListener('click', async () => {
  if ($('btnLiGo').textContent === 'Done') { $('dlgLibImport').close(); return; }
  const chosen = liChosen().filter(x => x.action !== 'skip');
  if (!chosen.length || !liUpload) return;
  const replace = chosen.filter(x => x.action === 'replace');
  if (replace.length && !(await ask(`Replace ${nWord(replace.length, 'app')} in the catalog with the export's?\n\n${replace.map(x => x.name).join('\n')}\n\nTheir file and packages folder go to Backups first.`, { ok: 'Replace' }))) return;
  const mode = document.querySelector('input[name=liMode]:checked').value, run = liRun;
  $('btnLiGo').disabled = true; $('liErr').hidden = true;
  $('liProgress').hidden = false; $('liProgressText').textContent = `Importing ${nWord(chosen.length, 'app')} - unpacking big packages takes a while...`; $('liBar').style.width = '100%';
  liBusy = true; $('liFile').disabled = true; $('btnLiClose').disabled = true;
  let r;
  try { r = await api('/api/library-import', { uploadId: liUpload, mode, apps: chosen }); }
  finally { liBusy = false; $('liFile').disabled = false; $('btnLiClose').disabled = false; }
  if (run !== liRun) { loadApps(); return; }
  $('liProgress').hidden = true;
  if (!r.ok) { $('liErr').textContent = r.error; $('liErr').hidden = false; $('btnLiGo').disabled = false; return; }
  const lines = [];
  if (r.added.length) lines.push(`Added: ${r.added.join(', ')}.`);
  if (r.replaced.length) lines.push(`Replaced: ${r.replaced.join(', ')}.`);
  if (r.skipped.length) lines.push(`Not imported: ${r.skipped.map(x => `${x.name} (${x.why})`).join('; ')}`);
  for (const w of r.warnings || []) lines.push(w);
  const own = [...r.added, ...r.replaced].filter(n => { const x = liRows.find(a => a.name === n); return x && x.files; });
  if (own.length) lines.push(`Build the package of ${own.length === 1 ? own[0] : `the ${own.length} apps with package files`} before you send ${own.length === 1 ? 'it' : 'them'} (More > Build package).`);
  $('liNote').textContent = lines.join(' ');
  if (r.skipped.length) { $('liErr').textContent = `${nWord(r.skipped.length, 'app')} not imported - see above.`; $('liErr').hidden = false; }
  $('liPreview').hidden = true; $('liModeRow').hidden = true;
  keepWidth($('btnLiGo')); $('btnLiGo').textContent = 'Done'; $('btnLiGo').disabled = false; $('btnLiClose').hidden = true;
  toast(`Imported ${nWord(r.added.length + r.replaced.length, 'app')} into the catalog. Send to Intune sends them.`, !!r.skipped.length);
  await loadApps();
  if (typeof groupsLoaded !== 'undefined' && groupsLoaded) loadGroups();
});

// ---------------------------------------------------------------- winget: newest versions
async function checkWingetVersions() {
  const n = apps.filter(a => a.wingetId).length;
  toast(`Asking winget about ${nWord(n, 'app')} - about a second each...`);
  const r = await api('/api/checks-winget', {});
  if (!r.ok) { toast(r.error, true); return; }
  await loadApps();
  const newer = apps.filter(filters.newer).length;
  toast(newer ? `winget offers a newer version for ${nWord(newer, 'app')} - showing them.` : 'No app with managed updates has a newer version on winget - the others install the newest by themselves.');
  if (newer) { $('filter').value = 'newer'; renderApps(); updateViewButtons(); }
}

// ---------------------------------------------------------------- set up this tenant
let tsData = null;
async function openTenantSetup() {
  if (wcResume('dlgTenantSetup')) return;
  if (!$('dlgTenantSetup').open) $('dlgTenantSetup').showModal();
  $('tsSteps').replaceChildren(el('li', { class: 'muted', text: 'Reading the tenant...' }));
  const r = await api('/api/tenant-setup');
  if (!r.ok) { $('tsSteps').replaceChildren(el('li', { class: 'formerror', text: r.error })); return; }
  tsData = r;
  const list = names => names.length ? el('details', {}, el('summary', { text: names.length > 1 ? `the ${names.length} apps` : names[0] }), el('p', { class: 'muted', text: names.join(', ') })) : '';
  const glist = names => names.length ? el('details', {}, el('summary', { text: `the ${names.length} group${names.length === 1 ? '' : 's'}` }), el('p', { class: 'muted', text: names.join(', ') })) : '';
  // state: 'todo', 'done', 'unknown' (couldn't be checked) or 'check' (always worth running, never "done").
  const step = (n, title, state, doneText, text, more, buttons) => {
    const isNext = n === firstTodo;
    return el('li', { class: 'ts ' + (state === 'todo' ? (isNext ? 'next' : 'todo') : state) },
      el('span', { class: 'tsmark', 'aria-hidden': 'true', text: state === 'done' ? '✓' : state === 'unknown' ? '?' : String(n) }),
      el('div', { class: 'tsbody' }, el('h3', {}, title, el('span', { class: 'sr', text: { todo: ' - to do', done: ' - done', unknown: ' - not checked', check: '' }[state] })),
        el('p', { class: 'sub', text: state === 'done' ? doneText : text }), state === 'done' ? '' : more),
      el('div', { class: 'tsact' }, ...(state === 'done' ? [] : buttons.map((b, k) => el('button', { class: 'btn' + (isNext && k === 0 ? ' primary' : ''), text: b[0], title: b[1], onclick: b[2] })))));
  };
  const ready = r.notDeployed.filter(n => !r.notReady.some(x => x.name === n));
  const states = [r.stale.length ? 'todo' : 'done', r.groupsNote ? 'unknown' : r.missingGroups.length ? 'todo' : 'done', r.notDeployed.length ? 'todo' : 'done', r.pushGroups.length ? 'check' : 'done'];
  const firstTodo = states.findIndex(x => x === 'todo') + 1;
  const reasons = r.notReady.length ? el('details', {}, el('summary', { text: `${r.notReady.length} not ready yet - why` }), el('ul', { class: 'tsreasons' }, ...r.notReady.map(x => el('li', {}, el('b', { text: x.name }), ' - ' + x.reason)))) : '';
  $('tsText').textContent = firstTodo ? `${r.apps} apps in the catalog. What the connected tenant still needs, in order - each step asks or previews before it changes anything.` : `The ${r.apps} apps are set up in this tenant${r.pushGroups.length ? ' - send groups any time to check the assignments' : ''}.`;
  $('tsSteps').replaceChildren(
    step(1, 'Clear App IDs from another tenant', states[0], 'No App ID points at an app this tenant doesn\'t have.',
      `${r.stale.length} app${r.stale.length === 1 ? ' has an App ID' : 's have App IDs'} this tenant doesn't know. Clearing them (catalog only, Undo works) lets them be deployed here; supersedence pointing at the old tenant's apps goes with them.`, list(r.stale),
      [[`Clear ${r.stale.length} App ID${r.stale.length === 1 ? '' : 's'}`, 'Clear these App IDs in the catalog - Intune isn\'t touched', async () => {
        if (!(await ask(`Clear ${r.stale.length} App ID(s) in the catalog?\n\nThey point at apps this tenant doesn't have. Settings, groups and packages stay. Undo takes it back.`, { ok: 'Clear App IDs', danger: false }))) return;
        const x = await api('/api/clear-appids', { names: r.stale }); toast(x.ok ? `Cleared ${x.cleared.length} App ID(s).` : x.error, !x.ok); await loadApps(); openTenantSetup();
      }]]),
    step(2, 'Create the groups in Entra ID', states[1], 'Every group the catalog assigns to exists in Entra ID.',
      r.groupsNote ? `Not checked - ${r.groupsNote}` : `${r.missingGroups.length} group${r.missingGroups.length === 1 ? '' : 's'} the apps are assigned to ${r.missingGroups.length === 1 ? "doesn't" : "don't"} exist yet. They are created empty - add members (or nested groups) on the Groups page afterwards, or the assignments still reach nobody.`, glist(r.missingGroups),
      r.groupsNote ? [['Check again', 'Read Entra ID again', () => openTenantSetup()]] : [
        [`Create ${r.missingGroups.length} group${r.missingGroups.length === 1 ? '' : 's'}`, 'Create them as empty security groups', () => createGroups(r.missingGroups, () => openTenantSetup())],
        ['Open Groups', 'The Groups page, showing the groups Entra ID doesn\'t have - to create them one by one and add members', () => { $('dlgTenantSetup').close(); showView('groups'); $('groupShow').value = 'missing'; if (groupsLoaded) renderGroupList(); }]]),
    step(3, 'Send the apps to Intune', states[2], 'Every app in the catalog is in Intune.',
      `${r.notDeployed.length} app${r.notDeployed.length === 1 ? ' isn\'t' : 's aren\'t'} in Intune yet - ${ready.length} ready to send${r.notReady.length ? `, ${r.notReady.length} not ready` : ''}. Send to Intune runs them in dependency order.${r.sharedMissing ? ' The shared Winget package isn\'t built yet: Settings > Storage builds it - every Winget app needs it.' : ''}`,
      el('div', {}, list(r.notDeployed), reasons),
      [[`Send ${ready.length} app${ready.length === 1 ? '' : 's'}...`, 'Opens Send to Intune for the apps that are ready - nothing starts until you confirm there', () => openDeploy(ready.length ? ready : r.notDeployed)],
        ...(r.sharedMissing ? [['Open Packaging', 'Settings > Storage: download the packaging tool and build the shared Winget package', () => { $('dlgTenantSetup').close(); showSettings('packaging'); }]] : [])]),
    step(4, 'Send the groups', states[3], 'No app in Intune has groups to send.',
      `${r.pushGroups.length} deployed app${r.pushGroups.length === 1 ? ' has' : 's have'} groups in the catalog. Sending an app sends them already (Settings > Apps & defaults); Send assignments compares the catalog with Intune and shows what would change - "nothing to change" means it's done.`, list(r.pushGroups),
      [['Send assignments...', 'Compare the catalog\'s groups with Intune, then apply', () => openPushGroups(r.pushGroups)]]));
}
$('btnTsRefresh').addEventListener('click', openTenantSetup);
$('btnTenantSetup').addEventListener('click', openTenantSetup);
for (const d of ['dlgDeploy', 'dlgPush', 'dlgRun']) $(d).addEventListener('close', () => { if ($('dlgTenantSetup').open) openTenantSetup(); });
// Restored from minimized: its steps are read again (they may have changed meanwhile).
$('dlgTenantSetup').addEventListener('wcrestore', () => openTenantSetup());

// ---------------------------------------------------------------- install status of every app
let ovRows = [];
async function openOverview() {
  if (wcResume('dlgOverview')) return;
  if (!$('dlgOverview').open) $('dlgOverview').showModal();
  skeleton($('ovRows'), 8, 5);
  const r = await api('/api/install-overview');
  if (!r.ok) { $('ovRows').replaceChildren(el('tr', {}, el('td', { colspan: 8, class: 'formerror', text: r.error }))); return; }
  ovRows = r.rows.sort((a, b) => b.failed - a.failed || b.pending - a.pending || a.name.localeCompare(b.name));
  const tot = k => ovRows.reduce((n, x) => n + x[k], 0);
  $('ovNote').textContent = `${ovRows.length} deployed apps, read at ${r.at}: ${tot('installed')} installed, ${tot('failed')} failed, ${tot('pending')} pending (devices).${r.note ? ' ' + r.note : ''}`;
  renderOverview();
}
function renderOverview() {
  const q = $('ovFilter').value.trim().toLowerCase(), failedOnly = $('ovFailedOnly').checked;
  const rows = ovRows.filter(x => (!q || x.name.toLowerCase().includes(q)) && (!failedOnly || x.failed > 0));
  $('ovCount').textContent = `${rows.length} of ${ovRows.length}`;
  const num = (v, cls) => el('td', { class: 'num' + (v && cls ? ' ' + cls : ''), text: String(v) });
  $('ovRows').replaceChildren(...(rows.length ? rows.map(x => {
    const all = x.installed + x.failed + x.pending + x.notInstalled;
    // Widths through the DOM: the page's CSP refuses style attributes.
    const seg = (v, cls) => { if (!all || !v) return ''; const s = el('span', { class: cls }); s.style.flex = `${v} 1 0`; s.style.minWidth = '3px'; return s; };
    return el('tr', {}, el('td', { class: 'name', text: x.name }),
      ...(x.known ? [num(x.installed, 'ok'), num(x.failed, 'err'), num(x.pending, 'info'), num(x.notInstalled), num(x.notApplicable)]
        : [el('td', { colspan: 5, class: 'muted', text: 'Intune had no counts for this app.' })]),
      el('td', {}, x.known && all ? el('span', { class: 'ovbar', title: `${x.installed} installed, ${x.failed} failed, ${x.pending} pending, ${x.notInstalled} not installed` }, seg(x.installed, 'ok'), seg(x.failed, 'err'), seg(x.pending, 'info'), seg(x.notInstalled, 'none')) : ''),
      el('td', { class: 'act' }, el('button', { class: 'btn small', text: 'Devices...', title: 'Every device\'s state for this app', onclick: () => openStatus(x.name) })));
  }) : [el('tr', {}, el('td', { colspan: 8, class: 'muted', text: ovRows.length ? 'No app matches.' : 'No deployed app.' }))]));
}
$('ovFilter').addEventListener('input', renderOverview);
$('ovFailedOnly').addEventListener('change', renderOverview);
$('btnOvRefresh').addEventListener('click', openOverview);

// ---------------------------------------------------------------- managed updates: release, promote, withdraw
let relName = '', relInfo = null, relInPlace = false;
async function openRelease(name, opts = {}) {
  if (wcResume('dlgRelease')) return;
  const r = await api('/api/release-info', { name });
  if (!r.ok) { toast(r.error, true); return; }
  relName = name; relInfo = r;
  const pkg = r.kind === 'package', inst = r.installer || {};
  $('relTitle').textContent = `Release a new version of ${name}`;
  // Said for the way it goes (2.38.41): to the pilot groups first, or - with none - to everyone at once.
  const noPilotText = !r.pilotGroups.length, nextVer = (pkg ? inst.version : r.latest) || 'new version';
  const where = noPilotText
    ? `The new version becomes its own app in Intune ("${name} ${nextVer}") that updates devices which have ${r.current || 'the current one'}, and gets the app's groups right away - there are no pilot groups to try it on first.`
    : `The new version becomes its own app in Intune ("${name} ${nextVer} (pilot)") that updates devices which have ${r.current || 'the current one'}, assigned Required to the pilot groups only. Promote gives it to everyone; Withdraw takes it back.`;
  $('relText').textContent = `Now: ${r.current || '(no version)'} for everyone.${pkg ? (inst.found ? ` The installer in its folder is ${inst.file}${inst.version ? ', version ' + inst.version : ''}.` : ` Put the new installer in ${inst.folder} first.`) : (r.latest ? ` winget offers ${r.latest}.` : ' More > Whole catalog > Check winget for new versions finds the newest.')} ${where}${pkg ? ' Its detection rule is set to the new version' + (inst.productCode ? ' and the MSI\'s product code' : '') + '.' : ''}`;
  const suggest = pkg ? inst.version : r.latest;
  $('relVersion').value = suggest && suggest !== r.current ? suggest : '';
  $('relBuildRow').hidden = !pkg; $('relFolder').textContent = pkg ? `(${inst.folder})` : '';
  $('relProblem').textContent = r.detectionProblem || ''; $('relProblem').hidden = !r.detectionProblem;
  // Checked before it goes out (2.73.0): the name detection looks for, the product code, the uninstall - said, not refused.
  $('relPreflight').replaceChildren(...(r.preflight || []).map(t => el('li', { text: t }))); $('relPreflight').hidden = !(r.preflight || []).length;
  // No pilot groups (2.38.40): the release goes to everyone straight away - the app's own groups - instead of not at all.
  const noPilot = !r.pilotGroups.length;
  $('relGroups').textContent = noPilot ? 'No pilot groups - it goes to everyone at once. To try new versions on a few devices first, choose pilot groups in Settings > Releases.' : `Pilot groups: ${r.pilotGroups.join(', ')}.${(r.rings || []).length > 1 ? ` Then ${r.rings.slice(1).map(x => x.name).join(', then ')}, then everyone.` : ''}`;
  $('relFast').checked = !!opts.fast && !!r.pilotGroups.length; $('relFastNote').textContent = `(pilot for ${r.fastTrackHours || 4} hours, then everyone)`;
  $('relFast').closest('label').hidden = noPilot;
  $('relErr').hidden = true; $('relLog').hidden = true; $('relLog').textContent = '';
  // Nobody gets it (2.41.1): a winget app is simply raised to the new version - the same app in Intune, nothing superseded.
  relInPlace = !!r.inPlace;
  $('btnRelGo').disabled = !!r.detectionProblem || (!!r.noGroups && !relInPlace);
  // Nowhere to go (2.38.125): said before anything is made in Intune.
  if (relInPlace) {
    $('relText').textContent = `Now: ${r.current || '(no version)'} in Intune.${r.latest ? ` winget offers ${r.latest}.` : ''} It has no groups${(r.pilotGroups || []).length ? '' : ' and there are no pilot groups'}, so nobody gets it from this app yet: it is simply raised to the new version - the same app in Intune, its version, install command and detection updated. Nothing new is made, nothing superseded.`;
    $('relGroups').textContent = r.noGroupsWhy && /depend/i.test(r.noGroupsWhy) ? 'Apps that depend on it keep pointing to it, and install the new version from now on.' : 'Give it groups later (Assignments...) - from then on new versions go through a release.';
    $('relFast').closest('label').hidden = true;
    $('btnRelGo').textContent = 'Update to new version'; $('btnRelGo').title = 'Set the new version and send it to the app in Intune';
  } else {
  if (r.noGroups) { $('relErr').textContent = r.noGroupsWhy || `${name} has no Required or Available groups, and there are no pilot groups - the new version would go to nobody. Add its groups (the editor's Assignments) or pilot groups (Settings > Releases) first.`; $('relErr').hidden = false; } 
  $('btnRelGo').textContent = noPilot ? 'Release to everyone' : 'Release to pilot';
  }
  if (!relInPlace) $('btnRelGo').title = noPilot ? 'Create the new version in Intune, superseding the current one, and give it the app\'s groups' : 'Create the new version in Intune, superseding the current one, and assign it to the pilot groups';
  $('btnRelClose').textContent = 'Cancel'; $('btnRelClose').hidden = false;
  $('dlgRelease').showModal(); $('relVersion').focus();
  // Winget apps: Pick... beside the version lists winget's versions (newest first); a package's version comes from its installer.
  relVerPick.reset(); relVerPick.hide(pkg);
}
// Runs one release step as a job and resolves with its outcome .
function releaseStep(body, path, log, startText, opts = {}) {
  return new Promise(resolve => {
    // A step of a flow (2.55.0): no "waits" toast for each, and never another action's title. Said by the flow's step
    // itself (2.64.1) - a Promote clicked while another flow ran counted as that flow's step and went in between.
    const inFlow = !!opts.flow;
    runJob(body, (ok, result, after) => resolve({ ok, error: result && result.error, after }), { path, log, startText, wait: true, waitNote: !inFlow, flow: inFlow }).then(started => { if (!started) resolve({ ok: false, error: 'another action was still running' }); });
  });
}
$('btnRelGo').addEventListener('click', async () => {
  if ($('btnRelGo').textContent === 'Done') { $('btnRelGo').closest('dialog').close(); return; }
  const version = $('relVersion').value.trim(), name = relName;
  if (!version) { $('relErr').textContent = 'Type the version to release.'; $('relErr').hidden = false; return; }
  $('relErr').hidden = true; $('relLog').hidden = false; $('btnRelGo').disabled = true;
  if (relInPlace) {
    // The version in the catalog, then its settings sent to the app in Intune (the send card shows how it goes).
    const q = await api('/api/app-quick', { name, field: 'appVersion', value: version });
    if (!q.ok) { $('relErr').textContent = q.error; $('relErr').hidden = false; $('relLog').hidden = true; $('btnRelGo').disabled = false; return; }
    $('btnRelGo').closest('dialog').close();
    toast(`${name}: ${version} - sending it to Intune.`);
    sendSettingsNow([name]); loadApps(); return;
  }
  if (relInfo && relInfo.kind === 'package' && $('relBuild').checked) {
    // A script or PSADT app's scripts write the version its detection checks - brought to this version before the build.
    const mv = await api('/api/marker-version', { name, version });
    if (!mv.ok) { $('relErr').textContent = `Its scripts couldn't be set to ${version}: ${mv.error}`; $('relErr').hidden = false; $('btnRelGo').disabled = false; return; }
    const built = await releaseStep({ names: [name] }, '/api/package-start', 'relLog', `Building ${name}'s package...`);
    if (!built.ok) { $('relErr').textContent = built.error || 'Building the package failed - see the log.'; $('relErr').hidden = false; $('btnRelGo').disabled = false; return; }
  }
  const productCode = relInfo && relInfo.kind === 'package' && relInfo.installer ? relInfo.installer.productCode || '' : '';
  // One action on the server (2.38.42): the new app, then the pilot groups - or, with none, the app's groups and the
  // old version's taken off. A reload in between no longer leaves it half done; the log shows each step.
  const noPilot = relInfo && !relInfo.pilotGroups.length;
  const made = await releaseStep({ name, version, productCode, fastTrack: $('relFast').checked }, '/api/release-start', 'relLog', `Creating ${name} ${version} in Intune${noPilot ? ', then giving it to everyone' : ', then assigning it to the pilot groups'}...`);
  const a = made.after || {};
  const created = made.ok || !!a.flow || !!a.nextError || !!a.chainedSteps;
  if (!created) { $('relErr').textContent = made.error || 'The release failed - see the log.'; $('relErr').hidden = false; $('btnRelGo').disabled = false; loadApps(); return; }
  $('btnRelClose').textContent = 'Close'; $('btnRelClose').hidden = true; keepWidth($('btnRelGo')); $('btnRelGo').textContent = 'Done'; $('btnRelGo').disabled = false;
  const fine = made.ok && !a.nextError && a.flowDone;
  // What went wrong stays in the dialog too (2.38.125) - the red message went after 8 seconds, before it could be read.
  if (!fine) { $('relErr').textContent = `${name} ${version} is in Intune, but ${noPilot ? "giving it the app's groups" : 'assigning it to pilot'} failed: ${a.nextError || made.error || 'see the log in the corner card'} - use Promote to try again, or Withdraw.`; $('relErr').hidden = false; }
  if (noPilot) toast(fine ? `${name} ${version} is released to everyone.${a.retireFailed ? ' The old version still has its assignments - remove them in Intune.' : ''}` : `${name} ${version} is in Intune, but giving it the app's groups failed - use Promote to try again, or Withdraw. ${a.nextError || made.error || ''}`, !fine || !!a.retireFailed);
  else toast(fine ? `${name} ${version} is released to the pilot groups.` : `${name} ${version} is in Intune, but assigning it to pilot failed - Release again isn't needed: the nightly run assigns it, or use Promote or Withdraw. ${a.nextError || made.error || ''}`, !fine);
  loadApps(); if (updLoadedAt) loadUpdates(true);   // 2.80.44: Releases' data feeds the Apps list too - read again once it was read
});
async function promoteRelease(name) {
  const a = apps.find(x => x.name === name);
  // Nothing in pilot (any more - a reload since): said, not "Promote ... null" (2.38.69).
  if (!a || !a.pilotVersion) { toast(`No version of ${name} is in pilot - Reload shows what is.`, true); return; }
  const info = await api('/api/release-info', { name });
  const st = info.ok && info.pilotStatus;
  // The pilot's install counts in the question (2.54.0) - not a look elsewhere before deciding.
  const pc = st && st.ok && st.counts, counts = pc ? `Pilot devices: ${pc.installed} installed${pc.failed ? `, ${pc.failed} failed` : ''}${pc.pending ? `, ${pc.pending} pending` : ''}${pc.notInstalled ? `, ${pc.notInstalled} not installed` : ''}.\n` : st && !st.ok ? `The pilot's install counts couldn't be read: ${st.error || 'see the log'}.\n\n` : '';
  const verdict = counts + (st && st.ok ? `Pilot: ${st.reason}${st.action === 'promote' ? ' The release rule says it is ready.' : st.action === 'advance' ? ' The release rule says it is ready for the next ring - promoting now skips the remaining rings.' : st.action === 'hold' ? ' The release rule says: hold.' : ' The release rule says: wait.'}\n\n` : '');
  if (!(await ask(`Promote ${name} ${a.pilotVersion} to everyone?\n\n${verdict}The version in pilot gets the catalog's groups (${appGroupsText(a)}) and becomes the current one (named "${name}" in Intune); ${a.version || 'the current version'} loses its assignments and is kept in Intune as superseded. Devices that have it are updated to ${a.pilotVersion}.\n\nCheck its install status on the pilot devices first (its page, Devices tab).`, { ok: 'Promote', danger: false }))) return;
  runDialog(`Promote ${name} ${a.pilotVersion}`, 'Assigning the new release to the catalog\'s groups, then taking them off the old one.');
  const p = await releaseStep({ name, flow: 'promote' }, '/api/release-flow', 'runLog', `Promoting ${name} ${a.pilotVersion}...`);
  const r = p.after || {};
  if (!r.flowDone) { toast(`Promoting failed - nothing else was changed. ${p.error || ''}`, true); loadApps(); return; }
  toast(r.ok !== false ? `${name} ${r.version} is the current release for everyone.${r.retireFailed ? ' The old release still has its assignments - remove them in Intune.' : ''}${(r.notes || []).length ? ' ' + r.notes.join(' ') : ''}` : r.error, r.ok === false || !!r.retireFailed);
  loadApps(); if (updLoadedAt) loadUpdates(true);   // 2.80.44: Releases' data feeds the Apps list too - read again once it was read
}
async function withdrawRelease(name) {
  const a = apps.find(x => x.name === name);
  // 2.73.0: said first when the pilot's MSI has another product code than the rule detects.
  const wr = await api('/api/msi-flow-risk', { name, flow: 'withdraw' });
  if (!(await ask(`Withdraw ${name} ${a.pilotVersion}?\n\n${wr.risk ? '⚠ ' + wr.risk + '\n\n' : ''}Its app is deleted from Intune. Pilot devices that installed it keep ${a.pilotVersion} (an uninstall isn't sent); everyone else stays on ${a.version || 'the current version'}.`, { ok: 'Withdraw', danger: true }))) return;
  runDialog(`Withdraw ${name} ${a.pilotVersion}`, '');
  const w = await releaseStep({ name, flow: 'withdraw' }, '/api/release-flow', 'runLog', 'Taking it off the pilot groups, then deleting it...');
  const r = w.after || {};
  if (!r.flowDone) { toast(`Withdrawing failed. ${w.error || ''}`, true); loadApps(); return; }
  toast(r.ok ? (r.deleted ? `${name} ${a.pilotVersion} withdrawn and deleted from Intune.` : `${name} ${a.pilotVersion} withdrawn, but not deleted from Intune: ${r.error}`) : r.error, !r.ok || !r.deleted);
  loadApps(); if (updLoadedAt) loadUpdates(true);   // 2.80.44: Releases' data feeds the Apps list too - read again once it was read
}

async function rollbackRelease(name) {
  const a = apps.find(x => x.name === name), back = (a.previousVersions || []).slice(-1)[0];
  const rr = await api('/api/msi-flow-risk', { name, flow: 'rollback' });
  if (!(await ask(`Roll ${name} back to ${back}?\n\n${rr.risk ? '⚠ ' + rr.risk + '\n\n' : ''}The catalog's groups (${appGroupsText(a)}) go back to ${back}, and ${a.version || 'the current version'} loses them (it stays in Intune as superseded). Devices that already have ${a.version || 'the newer version'} keep it - nothing is uninstalled; devices that don't have it yet get ${back}.`, { ok: 'Roll back', danger: false }))) return;
  runDialog(`Roll ${name} back to ${back}`, '');
  const rb = await releaseStep({ name, flow: 'rollback' }, '/api/release-flow', 'runLog', `Rolling ${name} back to ${back}...`);
  const r = rb.after || {};
  if (!r.flowDone) { toast(`Rolling back failed - nothing else was changed. ${rb.error || ''}`, true); loadApps(); return; }
  toast(r.ok !== false ? `${name} is back on ${r.version}.${r.retireFailed ? ' The newer release still has its assignments - remove them in Intune.' : ''}${(r.notes || []).length ? ' ' + r.notes.join(' ') : ''}` : r.error, r.ok === false || !!r.retireFailed);
  loadApps(); if (updLoadedAt) loadUpdates(true);   // 2.80.44: Releases' data feeds the Apps list too - read again once it was read
}

// ---------------------------------------------------------------- apps worth adding (Intune's inventory)
async function openSuggest() {
  if (wcResume('dlgSuggest')) return;
  if (!$('dlgSuggest').open) $('dlgSuggest').showModal();
  $('sgRows').replaceChildren(el('tr', {}, el('td', { colspan: 4, class: 'muted', text: 'Reading the inventory of apps on devices...' })));
  const r = await api('/api/inventory-suggestions');
  if (!r.ok) {
    // A missing Graph permission is a message with its fix, not a row of the table (2.38.6).
    $('sgRows').replaceChildren(el('tr', {}, el('td', { colspan: 4 }, el('div', { class: 'permmiss' },
      el('span', { class: 'pill ' + (r.permission ? 'warn' : 'err'), text: r.permission ? 'Permission missing' : 'Problem' }),
      el('span', { text: r.permission ? `Reading the inventory needs ${r.permission} - the app registration doesn't have it yet. In Entra ID: Add required permissions... (Settings > Connection; on the server: Entra setup script...) adds it, with admin consent.` : r.error }),
      r.permission ? el('button', { class: 'btn small', text: 'Check permissions', onclick: () => { $('dlgSuggest').close(); checkPermissionsNow(); } }) : ''))));
    return;
  }
  $('sgNote').textContent = `${nWord(r.suggestions.length, 'app')} on at least three devices that the catalog doesn't have, from ${r.scanned} inventory entries${r.more ? ' (the first 20 pages)' : ''}. Parts of Windows and drivers are left out.`;
  $('sgRows').replaceChildren(...(r.suggestions.length ? r.suggestions.map(s => el('tr', {},
    el('td', { class: 'name', text: s.name }), el('td', { class: 'num', text: String(s.devices) }), el('td', { class: 'mono', text: s.versions.join(', ') }),
    el('td', { class: 'act' }, el('button', { class: 'btn small primary', text: 'Add and send...', title: `Find ${s.name} in winget, add it with the default settings and groups, and send it to Intune - asked first`, onclick: e => addAndSendSuggested(s.name, e.currentTarget) }), ' ', el('button', { class: 'btn small', text: 'Add...', title: `Add ${s.name} to the catalog - winget is searched for it, the editor shows the rest`, onclick: () => addSuggested(s.name) }))))
    : [el('tr', {}, el('td', { colspan: 4, class: 'muted', text: 'Nothing to suggest - every app on several devices is in the catalog.' }))]));
  // The first Add..., not the table, has the focus (2.38.67: a thick ring round the whole list).
  const firstAdd = $('sgRows').querySelector('button'); if (firstAdd) firstAdd.focus();
}
async function addSuggested(name) {
  $('dlgSuggest').close();
  await openEditor('');
  $('aName').value = name;
  $('btnFindWinget').click();
}
$('btnSgRefresh').addEventListener('click', openSuggest);
// 2.64.0: from the inventory to Intune in one go - winget's best match for the name on devices, added with the default
// settings (managed updates as Settings say) and the default groups, then sent; without groups, Prepare deployment gives
// it its standard groups first. Asked first, with the package found.
const sgNorm = t => String(t || '').toLowerCase().replace(/\(.*?\)|\b(x64|x86|64-bit|32-bit|version)\b|[\d.]+/g, ' ').replace(/[^a-z0-9+]+/g, ' ').trim();
async function addAndSendSuggested(name, btn) {
  if (btn) btn.disabled = true;
  try {
    const r = await api('/api/winget-search', { q: name.replace(/\(.*?\)/g, '').replace(/\s[\d.]+$/, '').trim() || name });
    if (!r.ok) { toast(r.error, true); return; }
    const want = sgNorm(name);
    const pick = r.rows.find(x => sgNorm(x.name) === want) || r.rows.find(x => want && (sgNorm(x.name).startsWith(want) || want.startsWith(sgNorm(x.name)))) || r.rows[0];
    if (!pick) { toast(`winget has nothing for "${name}" - Add... lets you search with other words.`, true); return; }
    const twin = apps.find(a => a.wingetId && a.wingetId.toLowerCase() === pick.id.toLowerCase());
    if (twin) { toast(`${pick.id} is in the catalog already, as ${twin.name}.`, true); return; }
    const managed = !!(prefs && prefs.defaults && prefs.defaults.wingetInstallMethod === 'Managed');
    if (!(await ask(`Add ${pick.name} and send it to Intune?\n\nwinget package: ${pick.id}${pick.version ? ` (newest ${pick.version})` : ''}${pick.publisher ? `, by ${pick.publisher}` : ''}\n${managed ? 'Managed updates: its version is pinned and new ones go through the pilot.' : "It installs winget's newest version."} ${defaultProfile() ? `It gets the groups of the default profile (${defaultProfile().name}).` : 'No default profile is set: Prepare deployment gives it its standard groups first.'}\n\nNot the right package? Cancel and use Add... to choose.`, { ok: 'Add and send', danger: false }))) return;
    const dp = defaultProfile();
    const add = await api('/api/add-winget', { items: [{ id: pick.id, name: pick.name, version: pick.version, publisher: pick.publisher || '' }], managed, requiredFor: dp ? dp.required : [], availableFor: dp ? dp.available : [], excludeFor: dp ? dp.exclude : [] });
    if (!add.ok) { toast(add.error, true); return; }
    const added = add.added || [];
    if (!added.length) { toast(`Not added: ${(add.skipped || []).join('; ') || 'see Activity'}.`, true); return; }
    await loadApps();
    if ($('dlgSuggest').open) $('dlgSuggest').close();
    const a = apps.find(x => x.name === added[0]);
    if (a && !ownGets(a).length) { makeReady(added); return; }
    runFlow(`Add and send: ${added[0]}`, [{ label: 'Send to Intune', run: (sentTo => ctx => flowSendToIntune(ctx, added, sentTo))(new Set()) }], { done: () => loadApps() });
  } finally { if (btn) btn.disabled = false; }
}

// 2.64.0: every winget app that devices list under another name than the catalog's - the name winget's manifest gives.
async function openInventoryNames() {
  if (!$('dlgInvNames').open) $('dlgInvNames').showModal();
  $('ndRows').replaceChildren(el('tr', {}, el('td', { colspan: 4, class: 'muted', text: 'Reading winget\'s manifests and Intune\'s inventory - a few seconds per app...' })));
  $('btnNdUse').disabled = true;
  const r = await api('/api/inventory-names');
  if (!r.ok) { $('ndRows').replaceChildren(el('tr', {}, el('td', { colspan: 4, text: r.error }))); return; }
  $('ndNote').textContent = r.found.length ? `${nWord(r.found.length, 'app')} of ${r.checked} winget apps ${r.found.length === 1 ? 'is' : 'are'} on devices under another name. Taking it lets Releases find their versions; send them afterwards - their detection looks for that name too.` : `All ${r.checked} winget apps are found under their own names (or winget's manifest names no other).`;
  $('ndRows').replaceChildren(...(r.found.length ? r.found.map(f => el('tr', {},
    el('td', {}, el('input', { type: 'checkbox', checked: true, 'data-app': f.app, 'data-name': f.name, 'aria-label': `Use "${f.name}" for ${f.app}` })),
    el('td', { class: 'name', text: f.app }), el('td', { text: f.name }), el('td', { class: 'num', text: String(f.devices) })))
    : [el('tr', {}, el('td', { colspan: 4, class: 'muted', text: 'Nothing to change.' }))]));
  $('btnNdUse').disabled = !r.found.length;
}
$('btnNdUse').addEventListener('click', async () => {
  const picks = [...$('ndRows').querySelectorAll('input:checked')].map(c => ({ app: c.dataset.app, name: c.dataset.name }));
  if (!picks.length) return;
  $('btnNdUse').disabled = true;
  const bad = [];
  for (const p of picks) { const q = await api('/api/app-quick', { name: p.app, field: 'detectedName', value: p.name }); if (!q.ok) bad.push(`${p.app}: ${q.error}`); }
  $('dlgInvNames').close(); await loadApps();
  const ok = picks.filter(p => !bad.some(b => b.startsWith(p.app + ':'))).map(p => p.app);
  toast(`${nWord(ok.length, 'app')} matched by their names on devices now.${bad.length ? ' Not changed: ' + bad.join('; ') : ''}`, !!bad.length,
    ok.length ? [{ label: 'Send settings', run: () => sendSettingsNow(ok) }] : []);
  if (typeof loadUpdates === 'function') loadUpdates();
});
$('btnUpdNames').addEventListener('click', openInventoryNames);

