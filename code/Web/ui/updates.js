// Intune App Catalog - web interface: the Updates page (apps with managed updates).
// Loaded after core.js and apps.js (the release actions live there); app.js starts the page.
'use strict';

// Reading the counts asks Intune, so a tab switch reuses them for a minute (Reload always asks).
// A load asked for while one is running isn't dropped: it runs once that one ends.
let updSortKey = 'name', updSortDesc = false, updRingGroups = [], updRings = null, updRows = [], updLoading = false, updAgain = false, updLoadedAt = 0, updFilter = '', renderUpdTiles = () => {};
async function loadUpdates(force) {
  if (updLoading) { updAgain = updAgain || force !== false; return; }
  if (!force && updLoadedAt && Date.now() - updLoadedAt < 60000) return;
  updLoading = true;
  $('updNote').textContent = 'Reading Intune\'s install counts...';
  // The placeholder rows under the real header, with its number of columns - the columns don't jump when the rows come.
  if (!updRows.length) skeleton($('updBody'), $('updGrid').tHead.rows[0].cells.length, 4);
  $('updNote').title = '';
  // Slow (2.38.116): Intune throttling - said, so it doesn't look stuck.
  const slow = setTimeout(() => { if (updLoading) $('updNote').textContent = 'Intune answers slowly right now (it may be throttling requests) - still reading...'; }, 20000);
  try {
    const r = await api('/api/updates-overview');
    if (!r.ok) { $('updNote').textContent = r.error; if (!updRows.length) { $('updBody').replaceChildren(); $('updTiles').replaceChildren(); $('updTiles').closest('.updsbar').hidden = true; } return; }
    // 2.80.41: the Apps list shows older versions from it - drawn again once they are read.
    updRows = r.rows; updLoadedAt = Date.now(); updRings = (r.rings || []).map(x => x.name); updRingGroups = (r.rings || []).map(x => x.groups || []); if (typeof renderApps === 'function') renderApps(); refreshPilotGroups().then(() => { renderUpdates(); });
    const rings = (r.rings || []).length > 1 ? ` Release rings: ${r.rings.map(x => x.name).join(' > ')} > everyone.` : '';
    // 2.57.0: a short line - when the counts were read, and winget if it was never asked; the whole sentence is its tooltip.
    const watchesWinget = typeof apps !== 'undefined' && apps.some(a => a.wingetId || a.watchWinget);
    $('updNote').title = `${r.summary.managed} app${r.summary.managed === 1 ? '' : 's'} with managed updates${r.rows.length > r.summary.managed ? `, ${r.rows.length - r.summary.managed} in Intune without` : ''}.${r.connected ? ` Counts read at ${r.at}.` : state && state.configured ? ' No counts from Intune right now.' : ''}${watchesWinget ? wingetAtText(r.wingetAt) : ''}${rings}${r.note ? ' ' + r.note : ''}`;
    $('updNote').textContent = [r.connected ? `Read ${r.at}` : state && state.configured ? 'No counts from Intune right now' : '', watchesWinget && !r.wingetAt ? 'winget not checked yet' : '', r.note || ''].filter(Boolean).join(' · ');
    $('updNote').classList.toggle('live', !!r.connected);
    const s = r.summary;
    // 2.57.0: the numbers as one row of chips, as on the Apps page (they were five big tiles above another row of chips):
    // one with something in it filters the table to it (again: all); a zero is quiet and can't be pressed.
    const chip = (n, label, cls, title, key) => {
      const zero = String(n) === '0' || n === '-', on = key && !zero, pressed = on && updFilter === key;
      return el(on ? 'button' : 'span', { class: 'wchip ' + (zero ? 'zero' : cls || '') + (on ? '' : ' static'), title: (title ? title + '\n' : '') + (on ? (pressed ? 'Click: show every app again' : 'Click: show only these apps') : ''),
        ...(on ? { type: 'button', 'aria-pressed': String(pressed), onclick: () => { updFilter = pressed ? '' : key; renderUpdTiles(); renderUpdates(); if (typeof renderApps === 'function') renderApps(); } } : {}) },
        el('b', { text: String(n) }), el('span', { text: label }));
    };
    renderUpdTiles = () => $('updTiles').replaceChildren(
      // 2.47.0: every app in Intune is listed - this one filters to those with managed updates.
      chip(s.managed, 'with managed updates', '', `${s.managed} of the ${s.listed ?? s.managed} apps listed below. Every app in Intune is listed - its devices, and older versions on devices (Intune's inventory).`, 'managedonly'),
      chip(s.inPilot, 'in release', s.held ? 'warn' : s.ready ? 'info' : '', s.inPilot ? `${s.ready} ready, ${s.held} on hold` : '', 'pilot'),
      chip(s.available, 'newer available', s.available ? 'info' : '', 'A newer version to release - not counting apps that have a version in release', 'available'),
      chip(s.onCurrentPercent === null ? '-' : s.onCurrentPercent + ' %', 'on current', s.onCurrentPercent === null ? '' : s.onCurrentPercent < 90 ? 'warn' : 'ok', s.onCurrentPercent === null ? 'No counts from Intune' : `Of ${s.devices} devices, on the version their app is pinned to`, s.onCurrentPercent !== null && s.onCurrentPercent < 100 ? 'failed' : ''),
      r.inventory ? chip(s.olderDevices, 'older on devices', s.olderDevices ? 'warn' : 'ok', 'Catalog apps installed in an older version, from Intune\'s inventory of apps on devices (also versions installed by hand). Counted per app: a device with three apps in an older version counts three times.', 'older')
        : chip('-', 'older on devices', '', 'Intune\'s app inventory couldn\'t be read - DeviceManagementManagedDevices.Read.All shows it'));
    renderUpdTiles();
    $('updEmpty').hidden = r.rows.length > 0;
    // No app with managed updates: the message says it - no zero tiles, no empty column headers above it.
    $('updTiles').closest('.updsbar').hidden = !r.rows.length; $('updGrid').tHead.hidden = !r.rows.length;
    renderUpdates();
    loadTrend(s.onCurrentPercent === null ? null : { percent: s.onCurrentPercent, devices: s.devices });
  } finally {
    clearTimeout(slow);
    updLoading = false;
    if (updAgain) { updAgain = false; loadUpdates(true); }
  }
}
// The tiles' and chips' filter (2.80.44: also the Apps list's in Releases mode - updMatch by an app's name).
function updMatchFn() {
  return { hold: x => !!x.pilot && x.pilot.action === 'hold', ready: x => !!x.pilot && ['promote', 'advance'].includes(x.pilot.action), managedonly: x => !!x.managed, pilot: x => !!x.pilot, available: x => !!x.available && !x.pilot, older: x => !!x.older, failed: x => !!x.managed && x.onCurrentPercent !== null && x.onCurrentPercent < 100 }[updFilter] || (() => true);
}
function updMatch(name) { if (!updFilter) return true; const x = updRows.find(r => r.name === name); return !!x && updMatchFn()(x); }
function renderUpdates() {
  const pillFor = { promote: ['ok', 'ready'], advance: ['ok', 'ready for next ring'], wait: ['muted', 'waiting'], hold: ['warn', 'on hold'] };
  // 2.43.0: what there is to do first - on hold, ready, in release, a newer version, failures - then the rest by name.
  const rank = x => x.pilot ? (x.pilot.action === 'hold' ? 0 : ['promote', 'advance'].includes(x.pilot.action) ? 1 : 2) : x.available ? 3 : x.failed ? 4 : 5;
  const match = updMatchFn();
  // Sorted by a header (2.48.2) - by name unless another is chosen; what to do first is on the tiles and Home.
  const typeOf = x => x.refKind === 'office' ? 'Microsoft 365 Apps' : x.refKind === 'store' ? 'Store' : x.kind === 'winget' ? 'Winget' : 'Custom installer';
  const sv = x => ({ name: x.name, type: typeOf(x), managed: x.managed ? 0 : 1, current: x.current || '', devices: x.installed === null ? -1 : x.installed, failed: x.failed || 0,
    release: x.pilot ? rank(x) : 9, available: x.available || '', older: x.older ? Number(x.older.devices) || 0 : 0, superseded: (x.previous || []).length }[updSortKey]);
  const rows = updRows.filter(match).sort((a, b) => { const va = sv(a), vb = sv(b); const c = typeof va === 'number' ? va - vb : String(va).localeCompare(String(vb), undefined, { numeric: true }); return (updSortDesc ? -c : c) || a.name.localeCompare(b.name); });
  for (const th of document.querySelectorAll('#updGrid th[data-usort]')) { th.classList.toggle('sorted', th.dataset.usort === updSortKey); th.classList.toggle('desc', th.dataset.usort === updSortKey && updSortDesc); th.setAttribute('aria-sort', th.dataset.usort === updSortKey ? (updSortDesc ? 'descending' : 'ascending') : 'none'); }
  const label = { hold: 'with a release on hold', ready: 'with a release ready for the next step', managedonly: 'with managed updates', pilot: 'in release', available: 'with a newer version', older: 'with devices on an older version', failed: 'not on every device yet' }[updFilter];
  // Views the tiles don't split (2.50.0): a release on hold, a release ready - each with its count; pressed again: all.
  const vc = [['hold', 'Release on hold', x => !!x.pilot && x.pilot.action === 'hold'], ['ready', 'Release ready', x => !!x.pilot && ['promote', 'advance'].includes(x.pilot.action)]]
    .map(([k, t, f]) => [k, t, updRows.filter(f).length]).filter(([k, , n]) => n || updFilter === k);
  // 2.57.1: as the numbers beside them - the number first, coloured, then the words.
  $('updChips').replaceChildren(...vc.map(([k, t, n]) => el('button', { type: 'button', class: 'wchip ' + (k === 'hold' ? 'warn' : 'ok'), 'aria-pressed': String(updFilter === k), title: `${t}: ${n} - click to show only these apps`, onclick: () => { updFilter = updFilter === k ? '' : k; renderUpdTiles(); renderUpdates(); if (typeof renderApps === 'function') renderApps(); } },
    el('b', { text: String(n) }), el('span', { text: t.charAt(0).toLowerCase() + t.slice(1) }))));
  $('updFilterBar').hidden = !updFilter;
  if (updFilter) $('updFilterText').textContent = `${nWord(rows.length, 'app')} ${label}.`;
  // The page's More items only when they can do something (sweep 2.48.1) - not a toast that says there was nothing.
  $('btnUpdWatched').classList.toggle('gone', !apps.some(a => !a.wingetId && a.watchWinget));
  setEnabled($('btnUpdExport'), updRows.some(x => x.managed), 'No app has managed updates yet - the report is about their pinned versions.');
  setEnabled($('btnUpdDownloads'), updRows.some(x => x.managed && x.kind === 'winget'), 'No winget app has managed updates - there is no pinned version to check.');
  const bulk = bulkCandidates();
  $('btnUpdReleaseAll').hidden = !bulk.release.length; $('btnUpdReleaseAll').textContent = `Release all (${bulk.release.length})...`;
  $('btnUpdPromoteAll').hidden = !bulk.promote.length; $('btnUpdPromoteAll').textContent = `Promote ready (${bulk.promote.length})...`;
  $('updBody').replaceChildren(...rows.map(x => {
    // Icons, all in view (2.49.1): one line per row; the step's name and what it does on pointing.
    const btn = (text, title, fn, icon) => stepButton({ label: text, title, run: fn, icon });
    const acts = [];
    const p = x.pilot;
    if (p) {
      // The same rule as the Apps list and the app's page (releaseSteps): See why first when on hold or failing.
      const rs = releaseSteps(x.name, p, { hold: p.action === 'hold', failed: !!x.failed });
      if (rs.main === rs.why) acts.push(stepButton(rs.why));
      if (rs.forward.icon === 'nextring') acts.push(stepButton(rs.forward));
      acts.push(btn('Promote...', promoteText(p.version, x.current), () => promoteRelease(x.name), 'promote'), btn('Withdraw...', withdrawText(p.version, x.current), () => withdrawRelease(x.name), 'withdraw'));
    }
    else if (x.deployed && !x.managed) {
      // Without managed updates (2.47.0): nothing is released from here - a newer installer is sent; managed updates can be turned on.
      if (x.available) acts.push(btn(`Send ${x.available}...`, `The installer in its folder is ${x.available} - send it to Intune`, () => openDeploy([x.name]), 'send'));
      // Only where Intune can update them (sweep 2.48.1): its detection must compare the version - else old installs count as installed.
      if (x.older && x.refKind === 'package' && !x.detectionProblem) acts.push(btn('Bring up to date...', `${x.older.devices} install${x.older.devices === 1 ? '' : 's'} older than ${x.reference} on devices (Intune's inventory) - put those devices in a group that gets it`, () => openOlder(x.name), 'older'));
      // Only where it can work (2.47.2): a package whose detection doesn't compare a version can't tell releases apart.
      if (x.refKind === 'winget' || (x.refKind === 'package' && !x.detectionProblem)) acts.push(btn('Turn on managed updates...', `Install exactly one version; new ones go out only when you release them - ${releaseRoute()}`, () => updManagedOn(x.name, x.refKind), 'managed'));
    }
    else if (x.deployed) {
      // Nobody gets it (2.43.0): raised in place - said on the button.
      // Only when there is a newer version (2.47.2) - no "Update..." with nothing to update to.
      if (x.inPlace) { if (x.available) acts.push(btn(`Update to ${x.available}...`, 'Nobody gets it yet: the app in Intune is raised to the new version - no pilot needed', () => openRelease(x.name), 'update')); }
      // Only with something to release (2.48.1), and the tooltip says where it goes: the pilot groups first, or everyone at once.
      // The same test as Release all (sweep 2.48.1): no button that opens a dialog with Release greyed out.
      else if (x.available && !x.detectionProblem && !x.noGroups) acts.push(btn(`Release ${x.available}...`, (x.gate ? `Held back: ${x.gate}. ` : x.blocked ? `${x.available} was withdrawn or rolled back before - this releases it again. ` : '') + releaseWhereText(x), () => openRelease(x.name), 'release'));
      else if (x.available && x.noGroups && !x.inPlace && !x.noOwnGroups) acts.push(btn('Assignments...', `${x.available} is there, but it has no groups a release could go to - choose them first`, () => whoGetsItStep({ name: x.name }).run(), 'assign'));
      if (x.older) acts.push(btn('Bring up to date...', `${x.older.devices} device${x.older.devices === 1 ? '' : 's'} with an older version (Intune's inventory) - put them in a group that gets ${x.current}`, () => openOlder(x.name), 'older'));
      if (x.previous.length) acts.push(btn('Roll back...', `Back to ${x.previous[x.previous.length - 1]}`, () => rollbackRelease(x.name), 'rollback'));
    }
    else acts.push(btn('Send to Intune...', 'Create it in Intune first - then its versions are released here', () => openDeploy([x.name]), 'send'));
    const verdict = p && pillFor[p.action];
    const total = x.installed === null ? null : x.installed + x.failed + x.pending + x.notInstalled;
    // Nobody to give it to (2.43.0): the next step is who gets it - a button, not "0 of 0".
    // Labels and buttons in their own columns (2.48.2): the count here, its next step with the other actions.
    if (x.deployed && x.noOwnGroups && !total) acts.unshift(btn('Assignments...', 'Choose its groups (the editor, Assignments)', () => whoGetsItStep({ name: x.name }).run(), 'assign'));
    const devices = x.deployed && x.noOwnGroups && !total ? el('span', { class: 'muted', text: '-', title: 'No assignments yet - nobody gets it' })
      : x.installed === null || !total ? el('span', { class: 'muted', text: x.deployed ? '-' : 'not in Intune yet', title: x.deployed ? 'No device reported it yet' : '' })
      : el('span', { title: `${x.installed} installed, ${x.failed} failed, ${x.pending} pending, ${x.notInstalled} not installed` }, `${x.installed}`, el('span', { class: 'muted', text: ` of ${x.installed + x.failed + x.pending + x.notInstalled}` }));
    // On hold or failing in its release (2.50.0): why comes first - not a step further.
    // The main step (2.50.0): the first step forward, with its name - never Roll back or Withdraw.
    const main = acts.find(b => ['why', 'release', 'nextring', 'promote', 'send', 'assign', 'update', 'managed'].includes(b.dataset.step));
    if (main) main.classList.add('primary');
    const where = p ? releaseTimeline(p.ring, p.fastTrack, updRings) : '';
    // The row opens the app's page (2.43.0) - at its top since 2.50.0, Versions is one scroll or click down.
    return el('tr', { class: 'rowlink', title: `${x.name}: open its page`, onclick: e => { if (e.target.closest('button, a, input, summary')) return; openAppPage(x.name, 'overview'); } },
      el('td', { class: 'name' }, el('button', { type: 'button', class: 'linkbtn strong', text: x.name, title: `Open ${x.name}'s page`, onclick: () => openAppPage(x.name, 'overview') }),
        // Its second line (2.50.0): what kind of app, and whether its updates are managed - the columns for them are hidden on smaller windows.
        // 2.58.0: sent as a package, and a hint when many devices are past its pinned version - in this line, which
        // shortens to fit (a note column widened the table).
        el('div', { class: 'why' }, typeOf(x),
          x.delivery === 'package' ? el('span', { class: 'delivpkg', text: ' · as a package', title: 'Its installer is in its Intune package (downloaded here and checked against winget\'s SHA256) - the devices don\'t run winget for it.' }) : '',
          selfUpdHint(x) ? el('span', { class: 'selfupd', text: ' · updates itself?', title: `${x.newerDevices} devices have a newer version than ${x.current} (Intune's inventory) - the app probably updates itself.\n\nEither let it: its editor, Updates: "It updates itself" (a pinned version gains little then - winget drops old versions fast). Or stop its own updater with a policy, so only releases from here update it.` }) : '',
          ` · ${x.managed ? 'managed updates' : 'updates not managed'}`)),
      el('td', { class: 'muted', text: typeOf(x) }),
      el('td', { class: x.managed ? '' : 'muted', text: x.managed ? 'On' : 'Off' }),
      el('td', { class: 'num', title: x.managed ? '' : ({ winget: `It installs winget's newest${x.reference ? ` - ${x.reference} now` : ''}`, office: 'Microsoft updates it on its channel', store: 'The Microsoft Store updates it', noversion: 'No version in the catalog - it installs the newest when it installs', watch: `It fetches the newest from its vendor - winget (${x.watch || 'its package'}) has ${x.reference || '?'}; older devices get it`, package: 'The version in Intune' }[x.refKind] || '') },
        !x.managed && (x.refKind === 'winget' || x.refKind === 'watch') ? `newest${x.reference ? ' · ' + x.reference : ''}` : !x.managed && ['office', 'store', 'noversion'].includes(x.refKind) ? el('span', { class: 'muted', text: { office: 'channel', store: 'Store', noversion: 'newest' }[x.refKind] }) : x.current || '-', x.download && x.download.status === 'ok' ? el('span', { class: 'dlok', text: '✓', title: `Can still be downloaded (checked ${x.download.at})`, 'aria-label': 'Download checked' }) : ''),
      el('td', {}, devices),
      el('td', { class: 'num' }, x.failed ? el('button', { type: 'button', class: 'linkbtn errtext', text: String(x.failed), title: 'Why? Every device\'s state, and the errors explained', onclick: () => openStatus(x.name) }) : el('span', { class: 'muted', text: '-' })),
      el('td', {}, p ? [el('span', { class: 'mono', text: p.version }), ' ', where, ' ', verdict ? el('span', { class: 'pill ' + verdict[0], text: verdict[1], title: p.reason }) : el('span', { class: 'muted', text: '(no counts yet)' }), el('div', { class: 'why', text: p.reason || `since ${p.at}`, title: p.reason || '' })] : el('span', { class: 'muted', text: '-' })),
      el('td', {}, x.available ? el('span', { class: 'pill info', text: x.available }) : el('span', { class: 'muted', text: '-' }), x.gate ? el('div', { class: 'why', text: `Test tenant: ${x.gate}`, title: `Test tenant: ${x.gate}` }) : ''),
      el('td', {}, x.older ? el('span', { title: x.older.versions.map(v => `${v.version}: ${v.devices}`).join('\n') }, el('button', { type: 'button', class: 'linkbtn', text: `${x.older.devices} device${x.older.devices === 1 ? '' : 's'}`, title: 'Which devices - and put them in a group that gets the current version', onclick: () => openOlder(x.name) }), el('div', { class: 'why', text: x.older.versions.slice(0, 3).map(v => `${v.version} (${v.devices})`).join(', ') + (x.older.versions.length > 3 ? ', ...' : '') })) : el('span', { class: 'muted', text: '-' })),
      el('td', { text: x.previous.length ? x.previous.join(', ') : '-', title: x.previous.join(', ') }),
      el('td', { class: 'notes' }, ...updNotes(x)),
      el('td', { class: 'act' }, el('div', { class: 'fixes' }, ...acts)));
  }));
  relaxSoon($('updGrid'));
}

// What to know about an app, as quiet notes in their own column (2.48.2) - not beside its name.
// 2.58.0: many devices past its pinned version (at least 3, and a tenth of its devices) - it probably updates itself.
function selfUpdHint(x) { return x.managed && x.kind === 'winget' && !x.updatesItself && x.newerDevices >= 3 && (!x.installed || x.newerDevices >= 0.1 * (x.installed + (x.failed || 0) + (x.pending || 0))); }
function updNotes(x) {
  const n = [];
  // Detection without a version (2.47.2): Intune can't tell its versions apart - no managed updates, no version reports.
  if (x.detectionProblem) n.push(el('span', { class: 'pill quiet', text: 'detects no version', title: `${x.detectionProblem}\n\nIntune only sees that it is there, not which version - so it can't have managed updates and devices on an older version stay "installed". Give it a detection rule that compares the version (editor, Detection) to change that.` }));
  if (x.download && ['gone', 'notinwinget'].includes(x.download.status)) n.push(el('span', { class: 'pill quiet errq', text: x.download.latestOnly ? 'download gone (latest only)' : 'download gone', title: `${x.download.text}\n(checked ${x.download.at})` }));
  if (x.ownRule) n.push(el('span', { class: 'pill quiet', text: 'own release rule', title: 'It has a release rule of its own (editor, Updates)' }));
  if (x.autoRelease) n.push(el('span', { class: 'pill quiet', text: 'released automatically', title: 'The nightly run releases new versions of it by itself' }));
  // Two lines at most (2.50.0): the rest in one "+N" whose tooltip lists them.
  if (n.length > 2) n.splice(1, n.length, el('span', { class: 'pill quiet', text: `+${n.length - 1} more`, title: n.slice(1).map(x => x.textContent + ': ' + x.title).join('\n\n') }));
  return n.length ? n : [el('span', { class: 'muted', text: '-' })];
}
// The next release ring: the release keeps its groups and gets the next ring's too.
async function advanceRelease(name, p) {
  // The next ring's groups by name (2.45.4).
  const ri = await api('/api/release-info', { name }), next = ri.ok && (ri.rings || [])[p.ring + 1];
  if (!(await ask(`Give ${name} ${p.version} to the next release ring?\n\nNow: ${p.ringName} (ring ${p.ring + 1} of ${p.ringCount}). ${p.reason || ''}\n\nThe next ring's groups${next ? ` (${next.name}: ${(next.groups || []).join(', ') || 'none'})` : ''} get it Required, as an update of the current version; the rule's days count again from now.`, { ok: 'Next ring', danger: false }))) return;
  runDialog(`${name} ${p.version}: next ring`, '');
  const a = await releaseStep({ name, flow: 'advance' }, '/api/release-flow', 'runLog', 'Assigning it to the next ring\'s groups...');
  const r = a.after || {};
  if (!r.flowDone) { toast(`Giving it to the next ring failed - nothing else changed. ${a.error || ''}`, true); loadApps(); return; }
  toast(r.ok ? `${name} ${r.version} is in ${r.ringName} now.` : r.error, !r.ok);
  loadApps(); if (updLoadedAt) loadUpdates(true);   // 2.80.44: Releases' data feeds the Apps list too - read again once it was read
}

// When winget was last asked (2.38.119) - by Check winget or the nightly run: today as a time, else with its day.
function wingetAtText(iso) {
  const d = iso ? new Date(iso) : null;
  if (!d || isNaN(d)) return ' Winget not checked yet - "Check winget for new versions" asks it.';
  // 24-hour, as the counts' time beside it (the server's HH:mm).
  const t = `${String(d.getHours()).padStart(2, '0')}:${String(d.getMinutes()).padStart(2, '0')}`;
  return ` Winget last checked at ${d.toDateString() === new Date().toDateString() ? t : d.toLocaleDateString() + ' ' + t}.`;
}
// ---- the trend: one line, the share of devices on the current version per day (the nightly runs' reports)
let trendPoints = [];
async function loadTrend(now) {
  const r = await api('/api/updates-trend');
  trendPoints = r.ok ? r.points : [];
  // Today as it is now (2.51.2): the nightly runs' points end last night - the tile above is live, and the chart ended
  // somewhere else. The live value is the last point, marked "now".
  if (now && trendPoints.length) { const d = new Date(), today = `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
    trendPoints = trendPoints.filter(p => p.day !== today).concat([{ day: `${today} (now)`, percent: now.percent, devices: now.devices }]); }
  $('updTrend').hidden = trendPoints.length < 2;
  if (trendPoints.length < 2) return;
  // Nothing moved (2.43.0): one line instead of a flat chart - the chart is a click away.
  const ps = trendPoints.map(p => p.percent), flat = Math.max(...ps) === Math.min(...ps);
  $('updTrend').classList.toggle('flat', flat && !trendShown);
  $('updTrendFlat').hidden = !flat || trendShown;
  if (flat) $('updTrendFlatText').textContent = `Steady at ${ps[0]} % for the last ${trendPoints.length} days.`;
  $('updTrendTable').tBodies[0].replaceChildren(...trendPoints.slice().reverse().map(p => el('tr', {}, el('td', { text: p.day }), el('td', { class: 'num', text: p.percent + ' %' }), el('td', { class: 'num', text: String(p.devices) }))));
  drawTrend();
}
// 2.38.118: drawn at the plot's real width; while the page is hidden (no width yet) it waits for the resize below,
// and the SVG is never stretched past the size it was drawn at (that scaled the text and the height up).
let trendDrawnAt = 0, trendShown = false;
$('btnTrendShow').addEventListener('click', () => { trendShown = true; $('updTrend').classList.remove('flat'); $('updTrendFlat').hidden = true; trendDrawnAt = 0; drawTrend(); });
function drawTrend() {
  const plot = $('updTrendPlot');
  // Hidden: drawn when it shows again - at any width (new points may have come meanwhile).
  if (!plot.clientWidth) { trendDrawnAt = 0; return; }
  trendDrawnAt = plot.clientWidth;
  const w = Math.max(plot.clientWidth, 280), h = 160, m = { l: 40, r: 12, t: 10, b: 24 };
  const n = trendPoints.length, x = i => m.l + (n === 1 ? 0 : i * (w - m.l - m.r) / (n - 1)), y = v => m.t + (100 - v) * (h - m.t - m.b) / 100;
  const ns = 'http://www.w3.org/2000/svg', mk = (t, a) => { const e = document.createElementNS(ns, t); for (const [k, v] of Object.entries(a)) e.setAttribute(k, v); return e; };
  const svg = mk('svg', { viewBox: `0 0 ${w} ${h}`, width: w, height: h, role: 'img', 'aria-label': `Devices on the current version: ${trendPoints[0].percent} % on ${trendPoints[0].day}, ${trendPoints[n - 1].percent} % on ${trendPoints[n - 1].day}` });
  for (const v of [0, 50, 100]) {
    svg.append(mk('line', { x1: m.l, x2: w - m.r, y1: y(v), y2: y(v), class: 'grid' }));
    const t = mk('text', { x: m.l - 6, y: y(v) + 4, 'text-anchor': 'end', class: 'axis' }); t.textContent = v + ' %'; svg.append(t);
  }
  for (const i of [0, n - 1]) { const t = mk('text', { x: x(i), y: h - 6, 'text-anchor': i ? 'end' : 'start', class: 'axis' }); t.textContent = trendPoints[i].day; svg.append(t); }
  svg.append(mk('path', { d: trendPoints.map((p, i) => `${i ? 'L' : 'M'}${x(i).toFixed(1)},${y(p.percent).toFixed(1)}`).join(''), class: 'line' }));
  const last = trendPoints[n - 1];
  svg.append(mk('circle', { cx: x(n - 1), cy: y(last.percent), r: 4, class: 'dot' }));
  const cross = mk('line', { y1: m.t, y2: h - m.b, class: 'cross', visibility: 'hidden' }), hot = mk('circle', { r: 5, class: 'dot', visibility: 'hidden' });
  svg.append(cross, hot);
  const tip = el('div', { class: 'charttip', hidden: true });
  const hit = mk('rect', { x: m.l, y: 0, width: w - m.l - m.r, height: h, fill: 'transparent' });
  hit.addEventListener('mousemove', e => {
    const box = svg.getBoundingClientRect(), px = (e.clientX - box.left) * w / box.width;
    const i = Math.max(0, Math.min(n - 1, Math.round((px - m.l) * (n - 1) / (w - m.l - m.r)))), p = trendPoints[i];
    for (const [el2, k] of [[cross, 'x1'], [cross, 'x2']]) el2.setAttribute(k, x(i));
    hot.setAttribute('cx', x(i)); hot.setAttribute('cy', y(p.percent)); cross.setAttribute('visibility', 'visible'); hot.setAttribute('visibility', 'visible');
    tip.textContent = `${p.day}: ${p.percent} % of ${p.devices} devices`; tip.hidden = false;
    tip.style.left = Math.min(x(i) * box.width / w, box.width - 180) + 'px'; tip.style.top = '0px';
  });
  hit.addEventListener('mouseleave', () => { cross.setAttribute('visibility', 'hidden'); hot.setAttribute('visibility', 'hidden'); tip.hidden = true; });
  svg.append(hit);
  plot.replaceChildren(svg, tip);
}
new ResizeObserver(() => { const pw = $('updTrendPlot').clientWidth; if (pw && pw !== trendDrawnAt && trendPoints.length > 1) drawTrend(); }).observe($('updTrendPlot'));

$('btnUpdReload').addEventListener('click', () => loadUpdates(true));
$('btnUpdWinget').addEventListener('click', async () => {
  const b = $('btnUpdWinget'); b.disabled = true;
  toast('Asking winget for the newest versions - about a second per app...');
  try {
    const r = await api('/api/checks-winget', {});
    if (!r.ok) { toast(r.error, true); return; }
    await loadApps(); await loadUpdates(true);
    toast('winget versions updated.');
  } finally { b.disabled = false; }
});
// 2.37.0: every own package with a newer installer on winget at once - fetched one after another, then each one's next step.
let wtList = [], wtRunning = false;
$('btnUpdWatched').addEventListener('click', async () => {
  const b = $('btnUpdWatched'); b.disabled = true;
  try {
    // The list as it is now (another window may have just set an app to watch winget), then winget.
    await loadApps();
    if (!apps.some(a => !a.wingetId && a.watchWinget)) { toast('No app with a custom installer watches a winget package yet - the editor: Winget package to watch.'); return; }
    toast('Asking winget for the newest versions...');
    const r = await api('/api/checks-winget', {});
    if (!r.ok) { toast(r.error, true); return; }
    await loadApps();
    wtList = apps.filter(a => !a.wingetId && a.watchWinget && a.newerOnWinget && !a.pilotVersion);
    if (!wtList.length) { toast('No watched app has a newer version on winget.'); return; }
    $('wtRows').replaceChildren(...wtList.map(a => el('tr', { 'data-name': a.name }, el('td', { text: a.name }),
      el('td', { text: `${a.version || '-'} → ${a.wingetVersion}` }), el('td', {}, el('span', { class: 'pill fixw muted', text: 'Waiting' })))));
    $('wtGo').hidden = false; $('wtGo').disabled = false; $('wtGo').textContent = wtList.length === 1 ? 'Get it' : `Get all ${wtList.length}`;
    $('dlgWatched').showModal();
  } finally { b.disabled = false; }
});
$('wtClose').addEventListener('click', () => { if (!wtRunning) $('dlgWatched').close(); });
// Escape doesn't close it halfway: the downloads go on, and what came of each would be out of sight.
$('dlgWatched').addEventListener('cancel', e => { if (wtRunning) e.preventDefault(); });
$('wtGo').addEventListener('click', async () => {
  if (wtRunning) return;
  wtRunning = true; $('wtGo').disabled = true; $('wtClose').disabled = true;
  let got = 0;
  try {
    for (const a of wtList) {
      const cell = $('wtRows').querySelector(`tr[data-name="${CSS.escape(a.name)}"] td:last-child`);
      cell.replaceChildren(el('span', { class: 'pill fixw info', text: 'Downloading...' }));
      const r = await api('/api/watch-fetch', { name: a.name });
      if (!r.ok) { cell.replaceChildren(el('span', { class: 'pill fixw err', text: 'Failed' }), el('span', { class: 'why', text: r.error })); continue; }
      got++;
      // The next step: a managed app releases it to pilot; any other is packaged and sent with its App version set.
      cell.replaceChildren(el('span', { class: 'pill fixw ok', text: `${r.version} in its folder`, title: `${r.version} in its folder` }), ' ',
        r.managed ? el('button', { type: 'button', class: 'btn small', text: 'Release...', title: `Release ${r.version} ${releaseRoute()}`, onclick: () => { $('dlgWatched').close(); openRelease(a.name); } })
          : el('button', { type: 'button', class: 'btn small', text: 'Open', title: `Set the App version to ${r.version}, then build the package and send it`, onclick: () => { $('dlgWatched').close(); openEditor(a.name); } }));
    }
  // Done: only Close is left (2.38.0) - a greyed-out "Done" beside it said nothing.
  } finally { wtRunning = false; $('wtClose').disabled = false; $('wtGo').hidden = true; $('wtClose').focus(); }
  toast(`${got} of ${wtList.length} new installer${wtList.length === 1 ? '' : 's'} in their folders${got ? ' - release or send each from the list' : ''}.`, got < wtList.length);
  await loadApps(); loadUpdates(true);
});
$('btnUpdDownloads').addEventListener('click', async () => {
  const b = $('btnUpdDownloads'); b.disabled = true;
  toast('Checking each pinned version\'s download - a few seconds per app...');
  try {
    const r = await api('/api/download-checks', {});
    if (!r.ok) { toast(r.error, true); return; }
    await loadUpdates(true);
    toast(r.bad ? `${nWord(r.bad, 'app')} can't be installed on new devices any more - see the red marks.` : `All ${r.rows.length} pinned version(s) can still be downloaded.`, !!r.bad);
  } finally { b.disabled = false; }
});
$('btnUpdExport').addEventListener('click', () => {
  // A compliance report of the pinned versions: the apps with managed updates (sweep 2.47.0 - the others have none).
  exportUpdatesCsv(updRows.filter(x => x.managed));
});
function exportUpdatesCsv(updRows) {
  if (!updRows.length) { toast('Nothing to export.', true); return; }
  const q = v => { const t = v === null || v === undefined ? '' : String(v); return /^[=+\-@\t\r]/.test(t) ? `"'${t.replace(/"/g, '""')}"` : `"${t.replace(/"/g, '""')}"`; };
  // A compliance report: per app whether it meets the bar (90 % of devices on the pinned version, and that version still downloadable), then a totals row.
  const verdict = x => x.onCurrentPercent === null || x.onCurrentPercent === undefined ? 'no counts'
    : x.download && ['gone', 'notinwinget'].includes(x.download.status) ? 'not compliant (download gone)'
    : x.onCurrentPercent >= 90 ? 'compliant' : 'not compliant';
  const head = ['App', 'Kind', 'Compliance', 'Pinned version', 'Installed', 'Failed', 'Pending', 'Not installed', 'On pinned (%)', 'Download check', 'Release version', 'Released', 'Ring', 'Fast track', 'Release installed', 'Release failed', 'Release rule', 'Why', 'Available', 'Devices on older versions', 'Superseded'];
  const sum = k => updRows.reduce((n, x) => n + (Number(x[k]) || 0), 0), tried = sum('installed') + sum('failed') + sum('pending') + sum('notInstalled');
  const lines = [head.map(q).join(';'), ...updRows.map(x => { const p = x.pilot; return [x.name, x.kind, verdict(x), x.current, x.installed, x.failed, x.pending, x.notInstalled, x.onCurrentPercent,
    x.download ? `${x.download.status} (${x.download.at})` : '', p && p.version, p && p.at, p && p.ringName, p && (p.fastTrack ? 'yes' : 'no'), p && p.installed, p && p.failed, p && p.action, p && p.reason, x.available, x.older && x.older.devices, x.previous.join(' | ')].map(q).join(';'); }),
    [`All ${updRows.length} apps`, '', `${updRows.filter(x => verdict(x) === 'compliant').length} compliant`, '', sum('installed'), sum('failed'), sum('pending'), sum('notInstalled'), tried ? Math.round(1000 * sum('installed') / tried) / 10 : '',
      '', '', '', '', '', '', '', '', '', '', updRows.reduce((n, x) => n + (x.older ? Number(x.older.devices) || 0 : 0), 0), ''].map(q).join(';')];
  const url = URL.createObjectURL(new Blob(['﻿' + lines.join('\r\n') + '\r\n'], { type: 'text/csv;charset=utf-8' }));
  const a = el('a', { href: url, download: `compliance-${new Date().toISOString().slice(0, 10)}.csv` });
  document.body.append(a); a.click(); a.remove(); setTimeout(() => URL.revokeObjectURL(url), 10000);
  toast(`Compliance report for ${nWord(updRows.length, 'app')} saved to your Downloads folder.`);
}
// After a release action's dialogs close, the page shows the new state.
for (const d of ['dlgRun', 'dlgRelease']) $(d).addEventListener('close', () => { if (updLoadedAt) setTimeout(() => loadUpdates(true), 300); });

// 2.32.0: the two occasional actions in one menu; Reload as an icon.
// 2.80.37: Names on devices and By device too - the toolbar keeps the main steps.
$('btnUpdReports').addEventListener('click', () => openReports());
foldIntoMenu(['btnUpdNames', 'btnUpdDevice', 'btnUpdWatched', 'btnUpdDownloads', 'btnUpdReports', 'btnUpdExport'], { id: 'btnUpdMore', title: 'Names on devices, bring a device up to date, get new installers, check downloads, reports, compliance report' });
reloadIcon('btnUpdReload');

$('btnUpdOpenApps').addEventListener('click', () => showView('apps'));

// Devices with an older version (2.38.84): which ones, and a group for them that the app is assigned to - kept current
// by the nightly run (Start-WebOlderGroup, Update-WebOlderGroups).
let olderData = null;
// keepLog (2.46.1): read again after an action - its log stays, so what happened can be read; a fresh open clears it.
async function openOlder(name, keepLog) {
  olderData = null; olderSort = { key: '', dir: 1 };
  // Nothing of the last time shown while reading - or when it can't be read (2.38.85: a failed read showed "0 devices").
  $('olTitle').textContent = `Bring up to date: ${name}`;   // 2.80.39: one name for both directions (an app's devices, a device's apps)
  $('olSub').textContent = 'Reading Intune\'s inventory...';
  $('olRows').replaceChildren(el('tr', {}, el('td', { colspan: 6, class: 'muted', text: 'Reading Intune\'s inventory...' })));
  $('olNotes').hidden = true; if (!keepLog) { $('olLog').hidden = true; $('olLog').textContent = ''; }
  document.querySelector('#dlgOlder .olgroup').hidden = true;
  $('btnOlderGo').disabled = true; $('btnOlderCsv').disabled = true; $('btnOlderGo').textContent = 'Put them in the group';
  if (!$('dlgOlder').open) $('dlgOlder').showModal();
  const r = await api('/api/older-devices', { name });
  if (!r.ok) { $('olSub').textContent = `The devices couldn't be read: ${r.error}`; $('olRows').replaceChildren(el('tr', {}, el('td', { colspan: 6, class: 'muted', text: '-' }))); return; }
  olderData = r;
  const devs = r.devices || [];
  const inEntra = devs.filter(d => d.entraId && !d.installed).length;
  const inst = devs.filter(d => d.installed).length;
  $('olSub').textContent = `${nWord(devs.length, 'device')} report${devs.length === 1 ? 's' : ''} a version older than ${r.current} in Intune's inventory - installed through Intune or by hand.` +
    (inst ? ` ${inst} of them ${inst === 1 ? 'has' : 'have'} ${r.current} installed already, by Intune's install status - the inventory just hasn't caught up.` : '') +
    ((n => devs.length && inEntra < devs.length ? ` ${inEntra} can be put in a group${n ? ` (${n} ${n === 1 ? 'isn\'t' : 'aren\'t'} in Entra ID)` : ''}.` : '')(devs.filter(d => !d.entraId).length));
  document.querySelector('#dlgOlder .olgroup').hidden = false;
  olderRows(null);
  $('olGroup').value = r.group;
  // A group the app is Required for already (2.38.100): its devices can go there instead of a group of their own.
  // Its own group: the one kept for it (2.38.103: also one named before the naming in Settings changed), else the suggestion.
  const own = olderOwn(r);
  const picks = [...new Set([own, ...(r.requiredFor || [])].filter(Boolean))];
  $('olPicks').replaceChildren(...(picks.length > 1 ? ['Use: ', ...picks.map(g => el('button', { type: 'button', class: 'chip', text: g === own ? `${g} (a group of its own)` : g,
    title: g === own ? 'A group just for the devices with an older version' : `${name} is Required for this group already`, onclick: () => { $('olGroup').value = g; olderGroupChanged(); olderCount(); } }))] : []));
  $('olPicks').hidden = picks.length < 2;
  $('olStay').checked = r.linked ? !!r.stay : true;
  $('olAssign').checked = true;
  olderGroupChanged();
  const notes = [];
  if (r.note) notes.push(r.note);
  if (!r.versionDetection) notes.push(`${name} has no managed updates: its detection may only check that it is installed - then Intune sees the old version as installed and doesn't update it.`);
  if (!r.deployed) notes.push(`${name} isn't in Intune yet - send it first; the group takes effect then.`);
  if (r.linked) notes.push(`${r.group} is kept current for ${name} - this brings it up to date now.`);
  if (r.linked && !r.complete) notes.push('The inventory couldn\'t be read completely - nothing is taken out of the group this time.');
  $('olNotes').replaceChildren(...notes.map(t => el('li', { text: t }))); $('olNotes').hidden = !notes.length;
  $('btnOlderCsv').disabled = !devs.length;
  // Every device up to date (2.38.100): the group can go - kept by default, the next version can use it again.
  $('btnOlderRemove').hidden = !(r.linked && !devs.length && r.complete);
  $('btnOlderRemove').textContent = r.stay ? 'Stop keeping it current' : 'Remove the group';
  $('btnOlderRemove').classList.toggle('danger', !r.stay);
  $('btnOlderRemove').title = r.stay ? 'Every device is up to date: the nightly run no longer adds devices to this group for the app - the group stays' : 'Every device is up to date: take the group off the app, send its groups and delete the group in Entra ID';
  if (r.linked && !devs.length && r.complete) notes.push(`Every device has ${r.current} - ${r.group} isn't needed for it any more. Keep it for the next version (the nightly run fills it again by itself), or remove it.`);
  $('olNotes').replaceChildren(...notes.map(t => el('li', { text: t }))); $('olNotes').hidden = !notes.length;
  olderCount();
}
// What the group chosen means (2.38.100): one the app is Required for already needs no assignment - and is shared, so
// every app it gets goes to these devices too, and they stay in it once up to date (unless unticked).
// The app's own update group: the one kept for it - unless that is a shared one (stay) - else the name suggested.
const olderOwn = r => (r.linked && !r.stay ? r.group : r.suggestion) || '';
// A group is shared when the app is Required for it and it isn't the app's own update group (2.38.103: a group kept for
// the app under an older name counted as shared - its devices then stayed in it for good).
const olderShared = (r, g) => (r.requiredFor || []).some(x => x.toLowerCase() === g) && (g !== String(olderOwn(r)).toLowerCase() || (r.linked && r.stay && g === String(r.group).toLowerCase()));
function olderGroupChanged() {
  const r = olderData; if (!r) return;
  const g = $('olGroup').value.trim().toLowerCase(), name = r.app;
  const assigned = (r.requiredFor || []).some(x => x.toLowerCase() === g);
  const shared = olderShared(r, g);
  // Ticked again only when it was greyed out (an assigned group) - an untick by hand stays while the name is typed.
  if (assigned || $('olAssign').disabled) $('olAssign').checked = true;
  $('olAssign').disabled = assigned;
  $('olAssignText').textContent = assigned ? `${name} is assigned to this group as Required already`
    : r.deployed ? `Assign ${name} to this group as Required, and send the groups` : `Assign ${name} to this group as Required (sent with the app - it isn't in Intune yet)`;
  $('olShared').hidden = !shared; $('olStayRow').hidden = !shared;
  $('olShared').textContent = shared ? `${$('olGroup').value.trim()} is a group ${name} is Required for already. The devices get every other app assigned to it too - use it only if they belong in it.` : '';
  for (const b of document.querySelectorAll('#olPicks .chip')) b.setAttribute('aria-pressed', String(b.textContent.split(' (')[0].toLowerCase() === g));
}
$('olGroup').addEventListener('input', () => { olderGroupChanged(); olderCount(); });
$('olStay').addEventListener('change', olderCount);
// The button says how many go in, and the note what the nightly run does with the group then (2.38.99).
function olderCount() {
  const r = olderData; if (!r) return;
  const boxes = [...document.querySelectorAll('#olRows .olpick')].filter(c => c.dataset.id);
  const picked = boxes.filter(c => c.checked), fresh = picked.filter(c => !c.disabled), all = boxes.length > 0 && picked.length === boxes.length;
  $('olAll').checked = all; $('olAll').indeterminate = picked.length > 0 && !all; $('olAll').disabled = !boxes.length;
  $('btnOlderGo').textContent = fresh.length ? `Put ${nWord(fresh.length, 'device')} in the group` : r.linked ? 'Update the group' : 'Put them in the group';
  $('btnOlderGo').disabled = !picked.length && !r.linked;
  $('olKeep').textContent = !$('olStayRow').hidden && $('olStay').checked ? 'The devices stay in this group once they are up to date - it is a group they belong in. The nightly run adds devices that report an older version later on.'
    : all || !boxes.length
    ? 'The group is kept current: the nightly run adds devices that report an older version and takes out the ones that are up to date. Users and devices added to it by hand stay.'
    : `Only the ticked devices go in - for a test. The nightly run takes out the ones that are up to date, but adds no others; ${nWord(boxes.length - picked.length, 'device')} stay out. To add them later, open this again and tick them (or all - then new ones are added by themselves too).`;
}
$('olAll').addEventListener('change', () => { for (const c of document.querySelectorAll('#olRows .olpick')) if (!c.disabled) c.checked = $('olAll').checked; olderCount(); });
// The rows (2.38.100: sorted by the column clicked - again to turn it round). Ticks are kept across a sort.
let olderSort = { key: '', dir: 1 };
const olderKeys = { name: d => (d.name || '').toLowerCase(), user: d => (d.user || '').toLowerCase(), lastSync: d => d.lastSync || '', entra: d => (d.entraId ? 1 : 0) };
function olderRows(keep) {
  const r = olderData; if (!r) return;
  const was = keep || new Map([...document.querySelectorAll('#olRows .olpick')].filter(c => c.dataset.id).map(c => [c.dataset.id, c.checked]));
  const devs = [...(r.devices || [])];
  const k = olderSort.key;
  if (k) devs.sort((a, b) => olderSort.dir * (k === 'version' ? cmpVersion(a.version, b.version) : (x => x < 0 ? -1 : x > 0 ? 1 : 0)(olderKeys[k](a) < olderKeys[k](b) ? -1 : olderKeys[k](a) > olderKeys[k](b) ? 1 : 0)));
  for (const th of document.querySelectorAll('#dlgOlder th[data-olsort]')) th.setAttribute('aria-sort', th.dataset.olsort === k ? (olderSort.dir > 0 ? 'ascending' : 'descending') : 'none');
  // Some or all (2.38.99): ticked devices go in. Those already in the group stay there (ticked, fixed); a group of
  // only some starts with none of the others ticked - tick them to add them later.
  const tick = d => { const c = el('input', { type: 'checkbox', class: 'olpick', 'aria-label': `Put ${d.name || 'this device'} in the group` });
    // Installed already (2.38.110): Intune says the current version is on it - only the inventory is behind. Not put in.
    c.dataset.id = d.installed ? '' : d.entraId || ''; c.checked = !d.installed && !!d.entraId && (d.inGroup || (was.size && was.has(d.entraId) ? was.get(d.entraId) : !r.only)); c.disabled = !d.entraId || !!d.inGroup || !!d.installed;
    c.title = d.installed ? 'Intune says the current version is installed - its inventory shows it within about a day' : !d.entraId ? 'Not in Entra ID - a group can\'t hold it' : d.inGroup ? 'In the group already' : 'Put it in the group';
    c.addEventListener('change', olderCount); return c; };
  $('olRows').replaceChildren(...(devs.length ? devs.map(d => el('tr', {},
    el('td', { class: 'sel' }, tick(d)),
    el('td', {}, d.id ? el('button', { type: 'button', class: 'linkbtn', text: d.name || '(no name)', title: `Every catalog app with an older version on ${d.name || 'it'} - its own Bring up to date`, onclick: () => { $('dlgOlder').close(); openDevice({ id: d.id, name: d.name }); } }) : (d.name || '(no name)'), d.installed ? el('span', { class: 'pill ok ingroup', text: 'installed - inventory behind', title: `Intune's install status says ${r.current} is installed; its inventory (refreshed about once a day) still lists ${d.version}.${d.inGroup ? ' The nightly run takes it out of the group.' : ''}` }) : d.inGroup ? el('span', { class: 'pill info ingroup', text: 'in the group' }) : ''), el('td', { text: d.user || '-' }), el('td', { class: 'mono', text: d.version }),
    el('td', { text: d.lastSync ? fmtWhen(d.lastSync) : '-' }),
    el('td', {}, d.entraId ? el('span', { class: 'pill ok', text: 'yes' }) : el('span', { class: 'pill warn', text: 'no', title: 'Not in Entra ID (or it couldn\'t be read) - a group can\'t hold it' }))))
    : [el('tr', {}, el('td', { colspan: 6, class: 'muted', text: 'No device reports an older version any more.' }))]));
}
// Versions as numbers, part by part (10.2 after 9.5), else as text.
function cmpVersion(a, b) {
  const pa = String(a || '').split(/[.\-]/), pb = String(b || '').split(/[.\-]/);
  for (let i = 0; i < Math.max(pa.length, pb.length); i++) {
    const x = pa[i] ?? '', y = pb[i] ?? '', nx = /^\d+$/.test(x), ny = /^\d+$/.test(y);
    const c = nx && ny ? Number(x) - Number(y) : x.localeCompare(y);
    if (c) return c < 0 ? -1 : 1;
  }
  return 0;
}
for (const th of document.querySelectorAll('#dlgOlder th[data-olsort]')) th.querySelector('button').addEventListener('click', () => {
  olderSort = olderSort.key === th.dataset.olsort ? { key: th.dataset.olsort, dir: -olderSort.dir } : { key: th.dataset.olsort, dir: 1 };
  olderRows(null); olderCount();
});
// Remove the group (2.38.100): taken off the app (the server), the app's groups sent so Intune drops it, then the group
// deleted in Entra ID - asked first.
$('btnOlderRemove').addEventListener('click', async () => {
  const r = olderData; if (!r) return;
  if (!(await ask(r.stay ? `Stop keeping ${r.group} current for ${r.app}?\n\nEvery device has ${r.current}. The devices belong in ${r.group}, so it stays - on ${r.app} and in Entra ID. The nightly run no longer adds devices to it for ${r.app}.`
    : `Remove ${r.group}?\n\nEvery device has ${r.current}. The group is taken off ${r.app}${r.deployed ? ', its groups are sent to Intune,' : ''} and the group is deleted in Entra ID - unless another app uses it; then it stays. The nightly run no longer keeps a group for ${r.app} - put devices in one again here when a newer version comes.`, { ok: r.stay ? 'Stop keeping it current' : 'Remove the group', danger: !r.stay }))) return;
  $('btnOlderRemove').disabled = true; $('btnOlderGo').disabled = true;
  $('olLog').hidden = false; $('olLog').textContent = '';
  const x = await api('/api/older-group-remove', { name: r.app });
  if (!x.ok) { toast(x.error, true); $('btnOlderRemove').disabled = false; olderCount(); return; }
  // A shared group (2.38.103) is only no longer kept current - it stays on the app and in Entra ID.
  if (x.kept) { toast(`${x.group} stays - ${x.kept}. The nightly run no longer keeps it current for ${x.app}.`); $('btnOlderRemove').disabled = false; if ($('dlgOlder').open) openOlder(r.app); return; }
  const step = (body, path, text) => new Promise(res => runJob(body, ok => res(!!ok), { path, log: 'olLog', startText: text, wait: true, waitNote: false }).then(s => { if (!s) res(false); }));
  const sent = x.deployed ? await step({ names: [x.app], mode: 'Apply' }, '/api/push-start', `Sending ${x.app}'s groups...`) : true;
  const gone = sent && x.inEntra ? await step({ mode: 'Delete', name: x.group }, '/api/group-job', `Deleting ${x.group}...`) : x.inEntra ? false : true;
  toast(sent && gone ? `${x.group} is removed - ${x.app} no longer has it.` : !sent ? `${x.group} is taken off ${x.app}, but sending its groups failed - Send assignments from the app, then delete the group (Groups).` : `${x.group} is taken off ${x.app}, but deleting it in Entra ID failed - delete it on the Groups page.`, !(sent && gone));
  $('btnOlderRemove').disabled = false;
  if ($('dlgOlder').open) openOlder(r.app, true);
  if (typeof loadApps === 'function') loadApps();
});
$('btnOlderGo').addEventListener('click', () => olderGo(false));
function olderGo(confirmExisting) {
  const r = olderData; if (!r) return;
  const group = $('olGroup').value.trim(), assign = $('olAssign').checked && !$('olAssign').disabled;
  $('olLog').hidden = false; $('olLog').textContent = '';
  // A group of that name already in Entra ID (2.38.85): asked first - only what this adds is ever taken out of it.
  const onStartError = s => { if (!s.confirm) return false; ask(s.error, { ok: 'Use it', danger: false }).then(yes => { if (yes) olderGo(true); }); return true; };
  // One at a time (2.38.96): off while it waits or runs - a second click queued a second job and a second send.
  $('btnOlderGo').disabled = true;
  const onWait = () => {};   // said by the toast runJob shows (2.74.0: the log moved to the corner card)
  // The devices ticked (2.38.99) - all of them puts the group back to "every device with an older version".
  const ids = [...document.querySelectorAll('#olRows .olpick')].filter(c => c.checked && c.dataset.id).map(c => c.dataset.id);
  // Shared group (2.38.100): stay unless unticked; a group of its own: taken out once up to date.
  const stay = !$('olStayRow').hidden && $('olStay').checked;
  runJob({ name: r.app, group, assign, confirmExisting, ids, stay }, ok => {
    if (!ok) { $('btnOlderGo').disabled = false; return; }
    // One message (2.38.96), and the dialog read again only if it is still open - not opened again over other work.
    const done = sentOk => {
      toast(sentOk === false ? `${group}: the devices with an older version of ${r.app} are in it, but sending ${r.app}'s groups failed - Send assignments from the app.` : `${group}: the devices with an older version of ${r.app} are in it${assign ? ` - ${r.app} is Required for it` : ''}.`, sentOk === false);
      if ($('dlgOlder').open) openOlder(r.app, true); else $('btnOlderGo').disabled = false;
      if (typeof loadApps === 'function') loadApps();
    };
    if (assign && r.deployed) runJob({ names: [r.app], mode: 'Apply' }, ok2 => done(!!ok2), { path: '/api/push-start', log: 'olLog', startText: `Sending ${r.app}'s groups...`, wait: true, waitNote: false });
    else done();
  }, { path: '/api/older-group', log: 'olLog', startText: `Putting the devices in ${group}...`, onStartError: s => { $('btnOlderGo').disabled = false; return onStartError(s); }, wait: true, onWait });
}
$('btnOlderCsv').addEventListener('click', () => {
  const r = olderData; if (!r) return;
  // A cell starting with = + - @ is read as a formula by Excel - a device or user name could carry one.
  const q = v => { let t = String(v == null ? '' : v); if (/^[=+\-@\t\r]/.test(t)) t = `'${t}`; return `"${t.replace(/"/g, '""')}"`; };
  const lines = [['Device', 'User', 'Version', 'Last sync', 'Operating system', 'In Entra ID'].map(q).join(';'),
    ...r.devices.map(d => [d.name, d.user, d.version, d.lastSync, d.os, d.entraId ? 'yes' : 'no'].map(q).join(';'))];
  const url = URL.createObjectURL(new Blob(['\ufeff' + lines.join('\r\n') + '\r\n'], { type: 'text/csv;charset=utf-8' }));
  const a = el('a', { href: url, download: `${r.app} - older versions.csv` });
  document.body.append(a); a.click(); a.remove(); setTimeout(() => URL.revokeObjectURL(url), 10000);
  toast(`${nWord(r.devices.length, 'device')} saved to your Downloads folder.`);
});

// ---------------------------------------------------------------- By device (2.38.101)
// One device's catalog apps with an older version (Intune's inventory of apps on it): tick some, choose each one's
// group - its update group (made for the devices chosen) or a group the app is Required for already - and put the
// device in them, one app after another.
let deviceData = null;
// The devices to choose from (2.38.102: a list, not a search) - every Windows device in Intune, by name.
let deviceRun = 0, devicePreset = null;
// dev (2.54.0): from a device's page - that device read at once, not a list to wait for and pick it from again.
async function openDevice(dev) {
  devicePreset = dev && dev.id ? dev : null;
  // A run still finishing from before (2.38.115) leaves this dialog alone.
  deviceRun++;
  deviceData = null;
  { const cb = document.querySelector('#dlgDevice [data-close]'); if (cb) cb.hidden = false; }
  $('dvBody').hidden = true; $('dvLog').hidden = true; $('dvLog').textContent = '';
  $('dvTitle').textContent = 'Bring a device up to date'; $('btnDeviceGo').disabled = true; $('btnDeviceGo').textContent = 'Put it in the groups'; delete $('btnDeviceGo').dataset.done;
  $('dvSub').textContent = 'Choose a device: its catalog apps with an older version, from Intune\'s inventory - then put it in their groups.';
  $('dvPick').replaceChildren(el('option', { value: '', text: 'Reading the devices...' })); $('dvPick').disabled = true;
  if (!$('dlgDevice').open) $('dlgDevice').showModal();
  $('dvFilter').value = ''; $('dvFilter').disabled = true; deviceList = [];
  if (devicePreset) { $('dvPick').replaceChildren(el('option', { value: devicePreset.id, text: devicePreset.name || devicePreset.id })); $('dvPick').value = devicePreset.id; loadDevice(devicePreset.id); }
  const r = await api('/api/device-find', {});
  if (!r.ok && devicePreset) { $('dvPick').disabled = false; return; }
  if (!r.ok) { $('dvPick').replaceChildren(el('option', { value: '', text: 'The devices couldn\'t be read' })); $('dvSub').textContent = r.error; return; }
  deviceList = r.devices; deviceMore = !!r.truncated;
  deviceOptions();
  $('dvFilter').disabled = !r.devices.length; $('dvPick').disabled = !r.devices.length; (r.devices.length > 30 ? $('dvFilter') : $('dvPick')).focus();
}
// The list, narrowed by what is typed in Filter (any part of the name or user) - the device chosen stays in it.
let deviceList = [], deviceMore = false;
function deviceOptions() {
  const f = $('dvFilter').value.trim().toLowerCase(), cur = $('dvPick').value;
  const shown = deviceList.filter(d => !f || d.id === cur || `${d.name} ${d.user || ''}`.toLowerCase().includes(f));
  // The device opened from its page stays, even past the first ones of a long list.
  if (devicePreset && cur === devicePreset.id && !shown.some(d => d.id === cur)) shown.unshift({ id: devicePreset.id, name: devicePreset.name || devicePreset.id });
  const head = !deviceList.length ? 'No Windows device in Intune' : f ? `${nWord(shown.length, 'device')} match - choose one` : `Choose a device (${deviceList.length}${deviceMore ? ', the first ones - filter to find others' : ''})`;
  $('dvPick').replaceChildren(el('option', { value: '', text: head }),
    ...shown.map(d => el('option', { value: d.id, text: `${d.name}${d.user ? ` - ${d.user}` : ''}${d.lastSync ? ` - last sync ${fmtWhen(d.lastSync)}` : ''}` })));
  $('dvPick').value = shown.some(d => d.id === cur) ? cur : '';
}
$('dvFilter').addEventListener('input', deviceOptions);
$('btnUpdDevice').addEventListener('click', openDevice);
$('dvPick').addEventListener('change', () => { if ($('dvPick').value) loadDevice($('dvPick').value); else { $('dvBody').hidden = true; deviceData = null; $('btnDeviceGo').disabled = true; } });
async function loadDevice(id) {
  // Nothing of the device before while this one is read (2.38.103) - its title, notes and button went on showing.
  deviceData = null; $('btnDeviceGo').disabled = true; $('btnDeviceGo').textContent = 'Put it in the groups'; delete $('btnDeviceGo').dataset.done;
  { const cb = document.querySelector('#dlgDevice [data-close]'); if (cb) cb.hidden = false; }
  $('dvTitle').textContent = 'Bring a device up to date'; $('dvNotes').hidden = true; $('dvCurrentBox').hidden = true; $('dvAll').checked = false; $('dvAll').indeterminate = false;
  $('dvBody').hidden = false;
  $('dvRows').replaceChildren(el('tr', {}, el('td', { colspan: 5, class: 'muted', text: 'Reading its apps from Intune\'s inventory...' })));
  const r = await api('/api/device-apps', { id });
  // Another device chosen meanwhile: its answer counts, not this one.
  if ($('dvPick').value !== id) return;
  if (!r.ok) { $('dvRows').replaceChildren(el('tr', {}, el('td', { colspan: 5, class: 'muted', text: `Its apps couldn't be read: ${r.error}` }))); return; }
  deviceData = r;
  const d = r.device;
  $('dvTitle').textContent = `Bring up to date: ${d.name}`;
  $('dvSub').textContent = `${d.user || 'No user'}${d.lastSync ? ` - last sync ${fmtWhen(d.lastSync)}` : ''}. ${nWord(r.older.length, 'catalog app')} with an older version in Intune's inventory${r.older.length ? ' - tick the ones to update and choose their group' : ''}.`;
  const groupPick = x => {
    // Its own update group first (the one kept for it, else the name suggested), then the groups it is Required for.
    const own = olderOwn(x), opts = [...new Set([own, ...(x.requiredFor || [])].filter(Boolean))];
    const sel = el('select', { class: 'dvgroup', 'aria-label': `Group for ${x.app}` }, ...opts.map(g => el('option', { value: g, text: g === own ? `${g} (its update group)` : g })));
    sel.addEventListener('change', deviceCount); return sel;
  };
  $('dvRows').replaceChildren(...(r.older.length ? r.older.map(x => { const c = el('input', { type: 'checkbox', class: 'dvpick', 'aria-label': `Update ${x.app}` }); c.checked = !!d.entraId; c.disabled = !d.entraId; c.dataset.app = x.app; c.addEventListener('change', deviceCount);
    return el('tr', {}, el('td', { class: 'sel' }, c), el('td', {}, el('button', { type: 'button', class: 'linkbtn', text: x.app, title: `Every device with an older ${x.app} - its own Bring up to date`, onclick: () => { $('dlgDevice').close(); openOlder(x.app); } })), el('td', { class: 'mono', text: x.version }), el('td', { class: 'mono', text: x.current }), el('td', {}, groupPick(x))); })
    : [el('tr', {}, el('td', { colspan: 5, class: 'muted', text: 'Every catalog app on it is up to date.' }))]));
  $('dvCurrentSum').textContent = `Up to date (${r.current.length})`;
  $('dvCurrent').replaceChildren(...r.current.map(x => el('li', {}, `${x.app} `, el('span', { class: 'muted mono', text: x.version }))));
  $('dvCurrentBox').hidden = !r.current.length;
  deviceCount();
}
// What the choice means: a group the app is Required for already is shared - the device gets every app of it, and stays.
function deviceCount() {
  const r = deviceData; if (!r) return;
  const rows = [...document.querySelectorAll('#dvRows tr')].filter(tr => tr.querySelector('.dvpick'));
  const picked = rows.filter(tr => tr.querySelector('.dvpick').checked);
  const shared = picked.filter(tr => { const x = r.older.find(o => o.app === tr.querySelector('.dvpick').dataset.app);
    return x && olderShared(x, tr.querySelector('.dvgroup').value.toLowerCase()); }).map(tr => tr.querySelector('.dvgroup').value);
  const notes = [];
  if (!r.device.entraId) notes.push(`${r.device.name} isn't in Entra ID (or it couldn't be read) - a group can't hold it.`);
  if (shared.length) notes.push(`${[...new Set(shared)].join(', ')}: ${shared.length === 1 ? 'a group' : 'groups'} the app is Required for already - ${r.device.name} gets every other app assigned to ${shared.length === 1 ? 'it' : 'them'} too, and stays in ${shared.length === 1 ? 'it' : 'them'}.`);
  if (picked.length) notes.push(`Once ${r.device.name} has the new version, the nightly run takes it out of an update group again. An update group made here holds only the devices put in it.`);
  $('dvNotes').replaceChildren(...notes.map(t => el('li', { text: t }))); $('dvNotes').hidden = !notes.length;
  $('dvAll').checked = rows.length > 0 && picked.length === rows.length; $('dvAll').indeterminate = picked.length > 0 && picked.length < rows.length; $('dvAll').disabled = !rows.length || !r.device.entraId;
  const groups = new Set(picked.map(tr => tr.querySelector('.dvgroup').value.toLowerCase())).size;
  $('btnDeviceGo').textContent = picked.length ? `Put ${r.device.name} in ${nWord(groups, 'group')}` : 'Put it in the groups';
  $('btnDeviceGo').disabled = !picked.length;
}
$('dvAll').addEventListener('change', () => { for (const c of document.querySelectorAll('#dvRows .dvpick')) if (!c.disabled) c.checked = $('dvAll').checked; deviceCount(); });
$('btnDeviceGo').addEventListener('click', async () => {
  // Done (2.38.104): once the run is through, the button closes the dialog - it no longer offers the same run again.
  if ($('btnDeviceGo').dataset.done) { $('dlgDevice').close(); return; }
  const r = deviceData; if (!r || !r.device.entraId) return;
  const jobs = [...document.querySelectorAll('#dvRows tr')].filter(tr => tr.querySelector('.dvpick')?.checked).map(tr => {
    const x = r.older.find(o => o.app === tr.querySelector('.dvpick').dataset.app), group = tr.querySelector('.dvgroup').value;
    const assigned = (x.requiredFor || []).some(q => q.toLowerCase() === group.toLowerCase());
    return { x, group, assign: !assigned, stay: olderShared(x, group.toLowerCase()) };
  });
  if (!jobs.length) return;
  const run = deviceRun;
  // Nothing to change while it runs (2.38.103): another device chosen meanwhile was read over by the old one at the end.
  const lock = on => { for (const c of [$('dvPick'), $('dvFilter'), $('dvAll'), ...document.querySelectorAll('#dvRows .dvpick, #dvRows .dvgroup')]) c.disabled = on; };
  $('btnDeviceGo').disabled = true; lock(true); $('dvLog').hidden = false; $('dvLog').textContent = '';
  const step = (body, path, text) => new Promise(res => runJob(body, ok => res(!!ok), { path, log: 'dvLog', startText: text, wait: true, waitNote: false }).then(s => { if (!s) res(false); }));
  // A group of that name in Entra ID already, not the app's yet (2.38.103): asked first, as in the older-version dialog.
  // Why an app wasn't done (2.38.117): in the log under the table and on its row - a refusal never got into the log.
  const why = {}, upToDate = [];
  const stepAsk = (body, text) => new Promise(res => runJob(body, (ok, info) => {
    const s = info && info.refused;
    const say = t => { why[body.name] = t; logAppend($('runLog'), `${body.name}: ${t}\n`); };
    if (!ok && s && s.confirm) ask(s.error, { ok: 'Use it', danger: false }).then(yes => { if (yes) step({ ...body, confirmExisting: true }, '/api/older-group', text).then(res); else { say('Not done - you chose not to use the existing group.'); res(false); } });
    // A refusal never reached the log; a job that ran wrote its own failure there already (said on the row only).
    // Installed already (2.38.121): not a failure - shown as up to date.
    else if (!ok && s && s.upToDate) { upToDate.push(body.name); logAppend($('runLog'), `${body.name}: ${s.error}\n`); res(false); }
    else { if (!ok && info && info.error) { if (s) say(info.error); else why[body.name] = info.error; } res(!!ok); }
  }, { path: '/api/older-group', log: 'dvLog', startText: text, wait: true, waitNote: false, onStartError: s2 => !!s2.confirm }));
  const done = [], failed = [], toSend = [];
  for (const j of jobs) {
    // The device added to the group (made when it isn't there), its mode as it is; the group Required for the app first when it isn't.
    const ok = await stepAsk({ name: j.x.app, group: j.group, addIds: [r.device.entraId], deviceId: r.device.id, assign: j.assign, stay: j.stay }, `${j.x.app}: putting ${r.device.name} in ${j.group}...`);
    if (!ok) { if (!upToDate.includes(j.x.app)) failed.push(j.x.app); } else if (j.assign && j.x.deployed) toSend.push(j.x.app); else done.push(j.x.app);
  }
  // The groups of every app that got a new one - sent together at the end (2.38.107). One by one, each send made Intune
  // notify the device: it checked in again and again within minutes, Intune answered 429 (too many requests) and the
  // device's agent gave up on those apps with 0x87D30065 - not retried for 24 hours.
  if (toSend.length) {
    const sent = await step({ names: toSend, mode: 'Apply' }, '/api/push-start', `Sending the groups of ${toSend.length === 1 ? toSend[0] : nWord(toSend.length, 'app')}...`);
    // One send stops at the first app that fails - the ones before it went (2.38.115: not all said to have failed).
    for (const a of toSend) (sent ? done : failed).push(sent ? a : `${a} (in its group - sending the groups stopped, maybe before it: the log says which went; Send assignments from the app)`);
  }
  // The dialog was closed (and maybe opened again) meanwhile: only the message - its rows are another run's now.
  if (run !== deviceRun || !$('dlgDevice').open) { toast(failed.length ? `${r.device.name}: not done for ${failed.join('; ')}.` : `${r.device.name} is in the groups of ${done.join(', ')}.`, failed.length > 0); if (typeof loadApps === 'function') loadApps(); return; }
  const curText = upToDate.length ? ` Up to date already: ${upToDate.join(', ')}.` : '';
  toast(failed.length ? `${r.device.name}: not done for ${failed.join('; ')} - see the log.${done.length ? ` Done: ${done.join(', ')}.` : ''}${curText}`
    : done.length ? `${r.device.name} is in the groups of ${done.join(', ')} - it updates at its next check-in.${curText}` : `${r.device.name}:${curText}`, failed.length > 0);
  // Each row says how it went; the list stays as it is (the inventory shows the new version only after the update).
  for (const tr of document.querySelectorAll('#dvRows tr')) {
    const c = tr.querySelector('.dvpick'); if (!c || !c.checked) continue;
    const app = c.dataset.app, ok = done.includes(app), cell = tr.querySelector('td:last-child');
    // In its group but the groups not sent (2.38.115): said as that, not as not done.
    const half = !ok && toSend.includes(app) && !failed.includes(app), cur = !ok && upToDate.includes(app);
    const text = ok ? `In ${tr.querySelector('.dvgroup').value}` : cur ? 'Up to date already' : half ? `In ${tr.querySelector('.dvgroup').value} - groups not sent` : 'Not done - see the log in the corner card';
    // One width for all (2.38.121): the whole text on hover when it doesn't fit.
    cell.replaceChildren(el('span', { class: `pill fixw dvresult ${ok ? 'ok' : cur ? 'muted' : half ? 'warn' : 'err'}`, title: why[app] ? `${text}: ${why[app]}` : text, text }));
  }
  $('dvPick').disabled = false; $('dvFilter').disabled = false;
  // Done closes - Close beside it did the same; the apps not ticked: choose the device again to update them.
  const closeBtn = document.querySelector('#dlgDevice [data-close]'); if (closeBtn) closeBtn.hidden = true;
  if ([...document.querySelectorAll('#dvRows .dvpick')].some(x => !x.checked)) $('dvSub').textContent += ' To update its other apps, choose the device again.';
  const b = $('btnDeviceGo'); keepWidth(b); b.textContent = 'Done'; b.dataset.done = '1'; b.disabled = false; b.focus();
  if (typeof loadApps === 'function') loadApps();
});

// 2.43.0: several at once - every newer version released (or raised in place, where nobody gets it), every ready pilot promoted.
function bulkCandidates() {
  return {
    // Not a version withdrawn or rolled back before, nor one the test tenant holds back - those go by hand (sweep 2.43.0).
    // Own packages too (2.45.0): their package is built from the installer in its folder first, then released.
    release: updRows.filter(x => x.managed && x.deployed && !x.pilot && x.available && !x.blocked && !x.gate && !x.detectionProblem && (x.kind === 'winget' ? (x.inPlace || !x.noGroups) : !x.noGroups)),
    promote: updRows.filter(x => x.pilot && x.pilot.action === 'promote'),
  };
}
// only (2.54.0): Retry failed in the toast - the ones that failed, if they still can go.
async function updReleaseAll(only) {
  const list = bulkCandidates().release.filter(x => !Array.isArray(only) || only.includes(x.name)); if (!list.length) { if (Array.isArray(only)) toast('None of them can be released now - Releases shows why.', true); return; }
  const ri = await api('/api/release-info', { name: list[0].name }), pilots = (ri.ok && ri.pilotGroups) || [];
  const lines = list.map(x => `- ${x.name}: ${x.current} -> ${x.available}${x.inPlace ? ' (nobody gets it: raised in place)' : x.kind === 'package' ? ' (its package is built first)' : ''}`).join('\n');
  if (!(await ask(`Release ${nWord(list.length, 'new version')}?\n\n${lines}\n\nEach goes ${pilots.length ? `to the pilot groups (${pilots.join(', ')})` : 'to its own groups at once (there are no pilot groups)'} as its own app in Intune - one after another, in one log. An own package is built from the installer in its folder first.`, { ok: 'Release all', danger: false }))) return;
  // One card (2.55.0): each app a step - one failing doesn't stop the others; Try again releases the failed ones again.
  const steps = list.map(x => ({ label: `${x.name} ${x.available}`, keepGoing: true, run: async () => {
    const r = await releaseOneUpdate(x);
    return r.ok ? { ok: true, text: x.inPlace ? 'Raised in place' : 'Released' } : { ok: false, error: r.error || 'The log says why.' };
  } }));
  // A failed release can be in Intune already, made but not assigned (2.54.0): Release again isn't the step for it -
  // Promote or Withdraw is (Releases > Release ready). After the first run and after each Try again.
  const after = async (ok, ran) => {
    await loadApps(); await loadUpdates(true);
    const failedNames = list.filter((x, i) => ran[i] && ran[i].state === 'failed').map(x => x.name);
    const stuck = failedNames.filter(n => (apps.find(a => a.name === n) || {}).pilotVersion);
    if (stuck.length) toast(`${stuck.join(', ')} ${stuck.length === 1 ? 'is' : 'are'} in Intune but not given out - Promote or Withdraw ${stuck.length === 1 ? 'it' : 'them'}.`, true,
      stuck.length === 1 ? [{ label: `Promote ${stuck[0]}`, run: () => promoteRelease(stuck[0]) }] : [{ label: 'Show them', run: () => { updFilter = 'pilot'; showView('updates'); renderUpdTiles(); renderUpdates(); if (typeof renderApps === 'function') renderApps(); } }]);
  };
  await runFlow(`Release ${nWord(list.length, 'new version')}`, steps, { done: after });
}
// One newer version released (Release all) - as the Release dialog does it. { ok, error }.
async function releaseOneUpdate(x) {
  if (x.kind === 'package') {
    // As the Release dialog does: the version its detection checks, the package built, then the release with its product code.
    const info = await api('/api/release-info', { name: x.name });
    const inst = (info.ok && info.installer) || {};
    const why = !info.ok ? info.error : info.detectionProblem ? `its detection rule can't tell versions apart: ${info.detectionProblem}` : !inst.found ? `no installer in ${inst.folder || 'its folder'}` : inst.version !== x.available ? `the installer in its folder is ${inst.version || 'of no version'}, not ${x.available} - Reload Updates` : '';
    if (why) { logAppend($('runLog'), `[FAILED] ${x.name}: not released - ${why}\n`); return { ok: false, error: `Not released - ${why}` }; }
    // Its scripts must check the new version before the package is built (sweep 2.48.1) - else the release detects the old one.
    const mv = await api('/api/marker-version', { name: x.name, version: x.available });
    if (!mv.ok) { logAppend($('runLog'), `[FAILED] ${x.name}: not released - its scripts couldn't be set to ${x.available}: ${mv.error}\n`); return { ok: false, error: `Its scripts couldn't be set to ${x.available}: ${mv.error}` }; }
    const built = await releaseStep({ names: [x.name] }, '/api/package-start', 'runLog', `${x.name}: building its package for ${x.available}...`, { flow: true });
    if (!built.ok) return { ok: false, error: "Its package didn't build - the log says why." };
    const r = await releaseStep({ name: x.name, version: x.available, productCode: inst.productCode || '', fastTrack: false }, '/api/release-start', 'runLog', `${x.name}: releasing ${x.available}...`, { flow: true });
    return { ok: r.ok && !(r.after || {}).nextError && (!r.after || r.after.flowDone !== false), error: (r.after || {}).nextError || r.error };
  }
  if (x.inPlace) {
    const q = await api('/api/app-quick', { name: x.name, field: 'appVersion', value: x.available });
    if (!q.ok) return { ok: false, error: q.error };
    const r = await releaseStep({ name: x.name, metadataOnly: true }, '/api/deploy-start', 'runLog', `${x.name}: raising it to ${x.available}...`, { flow: true });
    return { ok: r.ok, error: r.error };
  }
  const r = await releaseStep({ name: x.name, version: x.available, productCode: '', fastTrack: false }, '/api/release-start', 'runLog', `${x.name}: releasing ${x.available}...`, { flow: true });
  // Made and given out - a release made but not assigned counts as failed (it needs Promote or Withdraw).
  return { ok: r.ok && !(r.after || {}).nextError && (!r.after || r.after.flowDone !== false), error: (r.after || {}).nextError || r.error };
}
async function updPromoteAll(only) {
  const list = bulkCandidates().promote.filter(x => !Array.isArray(only) || only.includes(x.name)); if (!list.length) { if (Array.isArray(only)) toast('None of them can be promoted now - Releases shows why.', true); return; }
  if (!(await ask(`Promote ${nWord(list.length, 'release')} the rule says ${list.length === 1 ? 'is' : 'are'} ready?\n\n${list.map(x => { const ap = apps.find(y => y.name === x.name); return `- ${x.name} ${x.pilot.version}: ${x.pilot.reason}${ap ? `\n    to ${appGroupsText(ap)}` : ''}`; }).join('\n')}\n\nEach gets the catalog's groups and becomes the current version; the old one's assignments come off.`, { ok: 'Promote all', danger: false }))) return;
  // One card (2.55.0): each app a step - one failing doesn't stop the others; Try again promotes the failed ones again.
  await runFlow(`Promote ${nWord(list.length, 'release')}`, list.map(x => ({ label: `${x.name} ${x.pilot.version}`, keepGoing: true, run: async () => {
    const p = await releaseStep({ name: x.name, flow: 'promote' }, '/api/release-flow', 'runLog', `${x.name}: promoting ${x.pilot.version}...`, { flow: true });
    const ok = (p.after || {}).flowDone && (p.after || {}).ok !== false;
    return ok ? { ok: true, text: 'Everyone gets it' } : { ok: false, error: (p.after || {}).error || p.error || 'The log says why.' };
  } })), { done: () => { loadApps(); return loadUpdates(true); } });
}
$('btnUpdReleaseAll').addEventListener('click', updReleaseAll);

$('btnUpdPromoteAll').addEventListener('click', updPromoteAll);
$('btnUpdFilterAll').addEventListener('click', () => { updFilter = ''; renderUpdTiles(); renderUpdates(); if (typeof renderApps === 'function') renderApps(); });


// 2.47.0: managed updates on for one app from the Releases list - asked first, as from the Apps page.
// Where a release goes (2.48.1): the first ring's groups, or - with none - its own groups, everyone at once.
function releaseWhereText(x) {
  const g = pilotGroupsKnown || [], rings = updRingGroups.length;
  if (pilotGroupsKnown && !g.length) return `Release ${x.available} to all its assigned groups at once - no pilot groups are set (Settings > Releases)`;
  const first = `Release ${x.available} to the pilot group${g.length === 1 ? '' : 's'} first${g.length ? ` (${g.join(', ')})` : ''}`;
  return first + (rings > 1 ? ', then ring by ring' : '') + ' - Promote then gives it to all its assigned groups';
}
async function updManagedOn(name, refKind) {
  const pilotsText = await pilotGroupsText();
  if (!(await ask(`Managed updates on for ${name}?\n\nIt then installs exactly its App version, and new versions go to ${pilotsText} first.${refKind === 'winget' ? ' It takes winget\'s current version as its version.' : ' New versions come from the installer in its folder.'}`, { ok: 'Turn on', danger: false }))) return;
  const r = await api('/api/managed-updates', { names: [name], on: true });
  toast(r.ok ? (r.changed.length ? `Managed updates on for ${name}.` : `Managed updates not turned on - ${r.skipped.join('; ') || 'nothing to change'}.`) : r.error, !r.ok || !r.changed.length);
  loadApps(); loadUpdates(true);
}
// Sorting by a header (2.48.2): click again for the other way round; by name until another is chosen.
document.querySelector('#updGrid thead').addEventListener('click', e => {
  const th = e.target.closest('th[data-usort]'); if (!th) return;
  if (updSortKey === th.dataset.usort) updSortDesc = !updSortDesc; else { updSortKey = th.dataset.usort; updSortDesc = false; }
  renderUpdates();
});
for (const th of document.querySelectorAll('#updGrid th[data-usort]')) { th.tabIndex = 0; th.addEventListener('keydown', e => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); th.click(); } }); }

// 2.80.44: Releases' head (its steps, its tiles and chips, the filter line, the trend) moves above the Apps list - shown
// there in Releases mode; its own table stays hidden (its data and steps are the Apps list's now).
{
  const head = el('div', { id: 'relHead', class: 'relhead' });
  // Outside the list-and-panel grid (review): inside it, they took the panel's column when the panel was open.
  const where = document.querySelector('#viewApps .appsplit') || document.querySelector('#viewApps .tablewrap');
  for (const n of [document.querySelector('#viewUpdates > .toolbar'), document.querySelector('#viewUpdates > .updsbar'), $('updFilterBar')]) if (n) head.append(n);
  if (where) where.before(head);
  const trend = $('updTrend'); if (trend && where) where.after(trend);
}
