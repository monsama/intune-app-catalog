// Intune App Catalog - web interface: the Apps list, the app editor and its deploy settings, Deploy, Send assignments, Batch edit and the More menu.
// Loaded after core.js (shared helpers and state); app.js starts the page.
'use strict';

// ---------------------------------------------------------------- apps
let apps = [], sortKey = 'name', sortDesc = false, lastClicked = null;
const selected = new Set();
let visible = [];

// What each status means and what to do about it, for the pill's tooltip.
const statusHelp = {
  'Deployed': 'In Intune - this tenant has an app with its App ID.',
  'Not in this tenant': 'The catalog has an App ID, but the tenant you are connected to has no such app - the catalog was copied from another tenant, or the app was deleted in Intune. Clear the App ID (banner above, or More > Clear App ID) and Send it to Intune here.',
  'Has App ID': 'The catalog has an App ID - not yet checked against Intune (no connection, or Intune could not be read).',
  'No App ID': 'Not in Intune yet, and no settings of its own: Send to Intune uses the default values. If it is already in Intune, Checks offers to link it.',
  'Metadata saved - ready to deploy': 'Not in Intune yet. Its own settings are saved - Send to Intune creates it with them.',
  'Package missing': 'Its .intunewin isn\'t in the packages folder - More > Package builds it, or Settings > Storage for Winget apps.',
  'Custom package': 'Has a Winget ID but deploys its own .intunewin instead of the shared Winget package.',
};
// A list to pick apps from (dependencies): the chosen ones as chips on top
// (x removes one), a filter, one app per row. The checkboxes keep their
// data attribute, so whoever reads the choice doesn't change.
function appPicker(box, names, chosen, attr, emptyText, label = 'Installed first:') {
  const chips = el('div', { class: 'depchips', 'aria-live': 'polite' });
  const filter = el('input', { type: 'search', class: 'depfilter', placeholder: `Filter ${names.length} apps`, 'aria-label': 'Filter the apps' });
  const rows = names.map(n => {
    const cb = el('input', { type: 'checkbox', [attr]: n, checked: chosen.has(n) });
    return { n, li: el('li', {}, el('label', {}, cb, el('span', { text: n }))), cb };
  });
  const showChips = () => {
    const on = rows.filter(r => r.cb.checked);
    chips.replaceChildren(...(on.length ? [el('span', { class: 'deplabel', text: label }), ...on.map(r => el('span', { class: 'depchip' }, r.n,
      el('button', { type: 'button', 'aria-label': `Remove ${r.n}`, title: `Remove ${r.n}`, text: '×', onclick: () => { r.cb.checked = false; r.cb.dispatchEvent(new Event('change', { bubbles: true })); } })))]
      : [el('span', { class: 'muted', text: emptyText })]));
  };
  for (const r of rows) r.cb.addEventListener('change', showChips);
  filter.addEventListener('input', () => { const q = filter.value.trim().toLowerCase(); for (const r of rows) r.li.hidden = !!q && !r.n.toLowerCase().includes(q); });
  if (!names.length) { box.replaceChildren(el('span', { class: 'muted', text: 'No other apps in the catalog.' })); return; }
  box.replaceChildren(chips, filter, el('ul', { class: 'deprows' }, rows.map(r => r.li)));
  showChips();
}

// App icons: fetched once per icon (iconTag changes when the icon does), shown in the list.
const iconCache = new Map();
let iconsWanted = new Set(), iconTimer = null;
// No icon (yet): the app's first letter on a colour of its own - a placeholder that reads as an icon, not as a checkbox.
function iconLetter(name) {
  const t = String(name || '?').trim(), letter = (t.match(/[A-Za-z0-9]/) || ['?'])[0].toUpperCase();
  let h = 0; for (const ch of t) h = (h * 31 + ch.charCodeAt(0)) % 360;
  // Through the style object: the page's Content-Security-Policy refuses inline style attributes.
  const n = el('span', { class: 'appicon none', 'aria-hidden': 'true', text: letter }); n.style.setProperty('--h', h); return n;
}
function iconFor(a) {
  if (!a.hasIcon) return iconLetter(a.name);
  const c = iconCache.get(a.name);
  if (c && c.tag === a.iconTag) return el('img', { class: 'appicon', src: c.url, alt: '' });
  iconsWanted.add(a.name); clearTimeout(iconTimer); iconTimer = setTimeout(loadIcons, 50);
  return iconLetter(a.name);
}
async function loadIcons() {
  const names = [...iconsWanted]; iconsWanted = new Set();
  if (!names.length) return;
  const r = await api('/api/app-icons', { names });
  if (!r.ok) return;
  for (const n of names) { const a = apps.find(x => x.name === n); if (a && r.icons[n]) iconCache.set(n, { tag: a.iconTag, url: r.icons[n] }); }
  for (const tr of $('gridBody').children) {
    const c = iconCache.get(tr.dataset.name), span = tr.firstChild && tr.firstChild.firstChild;
    if (c && span && span.classList && span.classList.contains('none')) span.replaceWith(el('img', { class: 'appicon', src: c.url, alt: '' }));
  }
}

// The ids of the apps in the connected tenant (lower case), or null while not known.
let intuneIds = null, intuneApps = null, intuneAt = '';
function tenantState(a) {
  if (!a.hasAppId) return '';
  if (!intuneIds) return 'unchecked';
  return intuneIds.has(String(a.appId).toLowerCase()) ? 'present' : 'missing';
}
async function loadIntuneIds(force) {
  if (!state || !state.configured) { intuneIds = null; renderApps(); return; }
  const r = await api('/api/intune-apps', { force: !!force });
  intuneIds = r.ok ? new Set((r.ids || []).map(x => String(x).toLowerCase())) : null;
  intuneApps = r.ok ? (r.apps || []) : null; intuneAt = r.ok ? r.at : '';
  renderApps();
}
// An MSI line-of-business app in Intune - by the type Intune has now (the live list), else by the catalog's label.
const isLobMsi = a => !!a.appId && ((intuneApps || []).some(x => x.id === String(a.appId).toLowerCase() && x.type === 'windowsMobileMSI') || /line-of-business/.test(a.type || ''));
// Intune's app types, short for the list (the full name is the cell's tooltip).
const shortType = t => ({ 'Windows app (Win32)': 'Win32', 'Windows MSI line-of-business app': 'MSI (line-of-business)', 'Microsoft Store app (new)': 'Store', 'Microsoft 365 Apps (Windows 10 and later)': 'Microsoft 365' })[t] || t || '';
// What the server's status words are shown as - the same meaning, in the words the rest of the page uses.
const statusLabel = { 'No App ID': 'Not in Intune yet', 'Metadata saved - ready to deploy': 'Not in Intune yet - own settings', 'Custom package': 'Winget ID + custom package' };
function statusPill(row) {
  if (row.retiringSince) return el('span', { class: 'pill err', text: 'Retiring', title: `Being uninstalled from its groups since ${row.retiringSince} - More > Remove... > Retire shows how far, and finishes it.` });
  const s = row.status || '';
  const t = tenantState(row);
  if (t === 'missing') return el('span', { class: 'pill warn', text: 'Not in this tenant' + (s ? '; ' + s.split('; ').map(p => statusLabel[p] || p).join('; ') : ''), title: statusHelp['Not in this tenant'] });
  if (!s && t === 'unchecked') return el('span', { class: 'pill muted', text: 'Has App ID', title: statusHelp['Has App ID'] });
  if (!s) return el('span', { class: 'pill ok', text: 'In Intune', title: statusHelp.Deployed });
  const parts = s.split('; ');
  const plain = parts.every(p => p === 'No App ID' || p === 'Metadata saved - ready to deploy' || p === 'Custom package');
  const cls = !plain ? 'warn' : parts.includes('No App ID') ? 'muted' : 'info';
  return el('span', { class: 'pill ' + cls, text: parts.map(p => statusLabel[p] || p).join('; '), title: parts.map(p => statusHelp[p]).filter(Boolean).join('\n') });
}
function auditPill(text, row) {
  if (!text) return '';
  if (row && tenantState(row) === 'missing') return el('span', { class: 'pill muted', text: 'Other tenant', title: `${text} - from the tenant this App ID belongs to, not the one connected now.` });
  if (/issue|Check failed/.test(text)) return el('span', { class: 'pill warn', text, title: 'The last time Checks read this app in detail, the catalog and Intune differed - Checks shows what and offers the fix.' });
  if (/^OK/.test(text)) return el('span', { class: 'pill ok', text, title: 'The last detailed check found the catalog and Intune the same.' });
  return el('span', { class: 'pill muted', text, title: 'Checks with "read every deployed app in detail" compares this app field by field.' });
}
function needsAttention(a) {
  // Not being deployed yet isn't a problem in itself ("No App ID"); a stale App ID, a missing package or an audit finding is.
  return tenantState(a) === 'missing' || (a.status && !a.status.split('; ').every(p => ['No App ID', 'Metadata saved - ready to deploy', 'Custom package'].includes(p))) || (tenantState(a) !== 'missing' && /issue|Check failed/.test(a.audit || ''));
}
const filters = {
  all: () => true,
  attention: needsAttention,
  deployed: a => tenantState(a) === 'present' || tenantState(a) === 'unchecked',
  notdeployed: a => !a.hasAppId,
  nogroups: a => !(a.groups || []).length,
  notintenant: a => tenantState(a) === 'missing',
  pkgmissing: a => a.packageMissing,
  pkgstale: a => !!a.packageStale && !a.packageMissing,
  pkgsend: a => !!a.packageToSend || !!a.packageReplace,
  // As the Source column says (sweep 2.79.0): a Store app isn't a Winget app, Microsoft 365 and Microsoft's own apps no custom package.
  winget: a => !!a.wingetId && !isStoreId(a.wingetId),
  custom: a => !a.wingetId && !a.office && !a.msHint,
  // Only where a newer version is something to do (2.45.2): an app with managed updates, or an own package watching
  // winget - without managed updates a Winget app installs winget's newest version anyway.
  // 2.80.47: also what Releases' counts call newer (one filter, not "Newer version to release" beside it).
  newer: a => (!!a.newerOnWinget && (!!a.managed || !a.wingetId)) || relRowIs(a, 'available'),
  // 2.42.0: what Updates has to do - a newer version to release, or a pilot to promote.
  // Only apps with managed updates (2.42.1) - the ones Updates lists; a newer winget version of another app is not its work.
  updtodo: a => !!a.managed && (!!a.newerOnWinget || !!a.pilotVersion),
  managed: a => !!a.managed,
  // With Releases' counts too (2.80.45: its tile "in release" is this filter).
  pilot: a => !!a.pilotVersion || relRowIs(a, 'pilot'),
  // 2.49.1: the views most work starts with.
  unsent: a => !!a.hasAppId && (!!a.unsent || (typeof deliveryToSend === 'function' && deliveryToSend(a))),
  failedinst: a => !!(instCounts && instCounts[a.name] && instCounts[a.name].failed),
  // 2.80.45: Checks is a filter of the list - the apps Checks found something on (the Checks page keeps the run and the fixes).
  findings: a => typeof shownFindings === 'function' && shownFindings().some(f => (f.catalogName || f.app) === a.name),
  // 2.80.45: Releases' tiles are filters of the list (one filter, not a second set of tiles' own) - by the counts Intune gave.
  'rel:older': a => relRowIs(a, 'older'), 'rel:failed': a => relRowIs(a, 'failed'),
  'rel:hold': a => relRowIs(a, 'hold'), 'rel:ready': a => relRowIs(a, 'ready'),
};
function relRowIs(a, k) { const x = typeof updRows !== 'undefined' ? updRows.find(r => r.name === a.name) : null; return !!x && typeof updMatchFn === 'function' && updMatchFn(k)(x); }
// A tile pressed is the filter that shows its apps; the filter chosen shows its tile pressed. Tiles with the same meaning as
// a filter there was already use it (managed updates, in release).
const relFilterOf = { managedonly: 'managed', pilot: 'pilot', available: 'newer', older: 'rel:older', failed: 'rel:failed', hold: 'rel:hold', ready: 'rel:ready' };
Object.defineProperty(window, 'updFilter', { configurable: true,
  get() { const v = $('filter').value; return Object.keys(relFilterOf).find(k => relFilterOf[k] === v) || ''; },
  set(k) { if (/^view:/.test($('filter').value)) $('search').value = '';   // a saved view's search goes with it
    $('filter').value = k && relFilterOf[k] ? relFilterOf[k] : 'all'; if (typeof showIntuneOnly !== 'undefined') showIntuneOnly = false; if (typeof updateViewButtons === 'function') updateViewButtons(); } });
// Views as chips above the list (2.49.1): one click instead of the Show list - each with how many apps it has now.
// All / in Intune / not in Intune yet are the where-bar's; the names are the Show list's.
// In pilot and Managed updates stay in the Show list and on Releases (2.80.37: one more chip left no room in the row).
const listViews = ['attention', 'unsent', 'nogroups', 'failedinst', 'updtodo', 'findings'];
function renderViewChips() {
  const box = $('viewChips'); if (!box) return;
  const cur = showIntuneOnly ? '' : $('filter').value;
  box.replaceChildren(...listViews.map(k => {
    const opt = $('filter').querySelector(`option[value="${k}"]`), f = filters[k]; if (!opt || !f) return '';
    const n = apps.filter(a => { try { return f(a); } catch (e) { return false; } }).length;
    if (k !== cur && !n) return '';
    // Pressed again: back to all apps. 2.57.1: as the counts beside them - the number first, in the colour of what it
    // means (work to do, a problem), then the words.
    const tone = n ? ({ attention: 'warn', unsent: 'info', nogroups: 'warn', failedinst: 'err', updtodo: 'info', findings: 'warn' }[k] || '') : 'zero';
    const t = opt.textContent;
    return el('button', { type: 'button', class: 'wchip ' + tone, 'aria-pressed': String(k === cur), title: `${t}: ${n} - click to show only these apps${k === cur ? ' (again: all apps)' : ''}`, onclick: () => { $('filter').value = k === cur ? 'all' : k; showIntuneOnly = false; $('filter').dispatchEvent(new Event('change')); } },
      el('b', { text: String(n) }), el('span', { text: t.charAt(0).toLowerCase() + t.slice(1) }));
  }));
}
// Installed (2.39.0): devices that have it, failed and pending - a bar and the numbers, from Intune (read at most every
// 10 minutes, after the list is drawn). Click: the app's install status, device by device.
let instCounts = null, instAt = '', instLoading = false, instErr = '', instErrAt = 0;
async function loadInstallCounts(force) {
  if (instLoading || !(typeof state !== 'undefined' && state && (state.configured || state.testMode))) return;
  if ($('grid').classList.contains('hide-8')) return;
  // Not read last time (no permission, throttled): asked again after 5 minutes, not on every reload of the list.
  if (!force && instErr && Date.now() - instErrAt < 5 * 60000) return;
  instLoading = true;
  try {
    const r = await api('/api/install-overview', { cached: !force });
    if (r.ok) { instCounts = Object.fromEntries((r.rows || []).map(x => [x.name, x])); instAt = r.at || ''; instErr = ''; }
    else { instCounts = {}; instErr = r.error || 'not read'; instErrAt = Date.now(); }
    renderApps();
  } finally { instLoading = false; }
}
// 2.67.0: the catalog's groups that aren't in Entra ID or have no members - an app whose groups are all such reaches
// nobody, and its row says so. Read after the list (the server keeps it 10 minutes); not connected: nothing said.
let groupReach = null, reachLoading = null, reachAt = 0, reachFresh = false;
// The read in flight is shared (sweep 2.72.0: Home's health line waited on a read that had returned at once).
function loadGroupReach(force) {
  if (reachLoading) return reachLoading;
  if (!(typeof state !== 'undefined' && state && state.configured)) return Promise.resolve();
  if (!force && reachAt && Date.now() - reachAt < 10 * 60000) return Promise.resolve();
  reachLoading = (async () => { try {
    const r = await api('/api/group-reach', { fresh: !!force || reachFresh }); reachFresh = false;
    reachAt = Date.now();
    groupReach = r.ok && r.checked ? { missing: new Set((r.missing || []).map(x => x.toLowerCase())), empty: new Set((r.empty || []).map(x => x.toLowerCase())), dup: new Set((r.duplicates || []).map(x => x.toLowerCase())) } : null;
    renderApps();
  } finally { reachLoading = null; } })();
  return reachLoading;
}
// A group made, renamed or its members changed (sweep 2.72.0): the marks and the members read again, not up to 10 minutes later.
// 2.80.52: read again a moment later at once - the marks waited for the next reload of the list, and an empty group
// given its members on the Groups page still showed ⚠ in the list.
let reachSoon = 0;
function groupsChanged() { reachAt = 0; reachFresh = true; groupMembersCache.clear(); clearTimeout(reachSoon); reachSoon = setTimeout(() => loadGroupReach(true), 1500); }
// What a group's own read found (its members, now) puts its mark right at once - the marks are read every 10 minutes,
// and a member added outside this app showed the group as empty until then.
function reachSeen(name, r) {
  if (!groupReach || !r || !r.ok) return;
  const k = String(name).toLowerCase(), was = groupReachOf(name);
  if (r.found && (r.members || []).length) { groupReach.missing.delete(k); groupReach.empty.delete(k); }
  else if (r.found) { groupReach.missing.delete(k); groupReach.empty.add(k); }
  if (groupReachOf(name) !== was) renderApps();
}
// 'missing' / 'empty' for a group the last read found so, else ''.
function groupReachOf(g) { if (!groupReach) return ''; const k = String(g).toLowerCase(); return groupReach.missing.has(k) ? 'missing' : groupReach.empty.has(k) ? 'empty' : ''; }
// Nobody gets it through its groups: every Required, Available and Uninstall group is missing or empty (none of Intune's own).
function reachesNobody(a) {
  const gs = [...(a.requiredFor || []), ...(a.availableFor || []), ...(a.uninstallFor || [])];
  return !!groupReach && gs.length > 0 && gs.every(g => !/^\[All (users|devices)\]$/i.test(g) && groupReachOf(g));
}
// One way to say install counts everywhere (2.53.0): "61 of 66" - the devices that have it of those that should -
// with failures after it; the long form also says pending. (The list said "61 · 4 failed", Updates "61 of 66".)
function installTotal(c) { return c.installed + c.failed + c.pending + c.notInstalled; }
function installWords(c, long) {
  return el('span', { class: 'insttext' }, el('span', { text: `${c.installed} of ${installTotal(c)}${long ? ' installed' : ''}` }),
    c.failed ? el('span', { class: 'err', text: ` · ${c.failed} failed` }) : '', long && c.pending ? el('span', { class: 'muted', text: ` · ${c.pending} pending` }) : '');
}
function installCell(a) {
  const c = instCounts && instCounts[a.name];
  if (!a.hasAppId) return el('td', { class: 'instcol muted', text: '' });
  const status = e => { e.stopPropagation(); if (typeof openStatus === 'function') openStatus(a.name); };
  const seg = (v, cls, all) => { if (!all || !v) return ''; const s = el('span', { class: cls }); s.style.flex = `${v} 1 0`; s.style.minWidth = '3px'; return s; };
  // A dependency (2.79.4): the PCs it went to with the apps that need it - said so.
  const via = c && c.viaDependency && (a.neededBy || []).length ? (typeof ownGets === 'function' && ownGets(a).length ? `By its groups and as a dependency of ${a.neededBy.join(', ')}: ` : `As a dependency of ${a.neededBy.join(', ')}: `) : '';
  const tip = c ? `${via}${c.installed} installed, ${c.failed} failed, ${c.pending} pending, ${c.notInstalled} not installed${instAt ? ` (read ${instAt})` : ''} - click for the devices` : '';
  // 2.80.79: every device that has it, by Intune's inventory (also installed by hand or by an older package) - the bar
  // current against older, "older" opening Bring up to date; Intune's own count (the devices it is assigned to) below.
  const u = typeof updRows !== 'undefined' && updRows.length ? updRows.find(x => x.name === a.name) : null;
  const older = u && u.older ? Number(u.older.devices) || 0 : 0, current = u ? (Number(u.currentDevices) || 0) + (Number(u.newerDevices) || 0) : 0;
  if (u && (older || current)) {
    const inv = older + current, oh = older ? olderHint(a) : '';
    const invTip = `${inv} devices have it by Intune's inventory (refreshed about once a week and after a restart - also installed by hand or by an older package): ${current} on ${u.current || 'the current version'} or newer${older ? `, ${older} older` : ''}.`;
    return el('td', { class: 'instcol invcol' },
      el('span', { class: 'invline', title: invTip }, el('span', { class: 'ovbar mini' }, seg(current, 'ok', inv), seg(older, 'warn', inv)),
        el('span', { class: 'insttext' }, el('span', { text: `${inv} on devices` }), older ? ' · ' : '', older ? (oh || el('span', { class: 'warn', text: `${older} older` })) : '')),
      c ? el('button', { type: 'button', class: 'linkbtn instsub', title: tip, 'aria-label': `${a.name} in Intune: ${tip}`, onclick: status }, 'Intune: ', installWords(c, true))
        : el('span', { class: 'instsub', text: instCounts ? 'Intune: no counts' : 'Intune: reading...' }));
  }
  if (!c) return el('td', { class: 'instcol muted', text: instCounts ? '-' : '…', title: instErr ? `Not read from Intune: ${instErr}` : instCounts ? 'Intune had no counts for it' : 'Reading from Intune...' });
  const all = c.installed + c.failed + c.pending + c.notInstalled;
  const b = el('button', { type: 'button', class: 'instbtn', title: tip, 'aria-label': `${a.name}: ${tip}`, onclick: status },
    el('span', { class: 'ovbar mini' }, seg(c.installed, 'ok', all), seg(c.failed, 'err', all), seg(c.pending, 'info', all), seg(c.notInstalled, 'none', all)),
    installWords(c));
  return el('td', { class: 'instcol' }, b);
}
// Assignments (2.38.113): "4 groups" opens a card with the groups by role, the filter and the notifications.
function whoCell(a) {
  // The groups that get it - not the excluded ones (2.38.115: they counted, and an app with only an exclusion said "1 group").
  const n = (a.requiredFor || []).length + (a.availableFor || []).length + (a.uninstallFor || []).length;
  // A dependency (2.38.133): it goes with the apps that need it - not "nobody", which the stage contradicted.
  if (!n && (a.neededBy || []).length) return el('td', { class: 'muted', text: `with ${a.neededBy.length === 1 ? a.neededBy[0] : nWord(a.neededBy.length, 'app')}`, title: `Installed with ${a.neededBy.join(' · ')} - a dependency needs no group of its own` });
  if (!n) return el('td', { class: 'muted', text: '-', title: 'No assignments yet - nobody gets it' });
  const nobody = reachesNobody(a);
  const b = el('span', { class: 'whocell' + (nobody ? ' nobody' : ''), tabindex: '0', role: 'button', 'aria-haspopup': 'dialog', 'aria-expanded': 'false', 'aria-label': `${a.name}: ${n} group${n === 1 ? '' : 's'}${nobody ? ' - they reach nobody' : ''} - show its assignments`, text: `${n} group${n === 1 ? '' : 's'}`,
    title: nobody ? 'Reaches nobody: its groups are empty or not in Entra ID' : '' });
  b.addEventListener('keydown', e => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); b.click(); } });
  return el('td', {}, hoverCardOn(b, still => { if (still()) whoCard(b, a); }));
}
let whoCardApp = '', whoCardPerUser = false;
function whoCard(b, a) {
  whoCardApp = a.name; whoCardPerUser = !!a.perUser;
  const all = g => /^\[All (users|devices)\]$/i.test(g);
  // 2.66.0: a group is a button - its members show below, in the card (read when clicked, kept a few minutes).
  const box = el('div', { class: 'gmembers', hidden: true, 'aria-live': 'polite' });
  const chipBtns = [];
  const chips = list => list.length ? el('span', { class: 'gchips' }, ...list.map(g => {
    const upd = a.updGroup && g.toLowerCase() === a.updGroup.toLowerCase();
    if (all(g)) return el('span', { class: 'gchip all', text: g, title: /users/i.test(g) ? 'Every user' : 'Every device' });
    const reach = groupReachOf(g), dup = !!groupReach && !!groupReach.dup && groupReach.dup.has(String(g).toLowerCase());
    // 2.80.52: why it is marked, in a word beside the ⚠ - not only on hover.
    const c = el('button', { type: 'button', class: 'gchip' + (upd ? ' upd' : '') + (reach ? ' g' + reach : '') + (dup ? ' gdup' : ''), text: g, 'aria-expanded': 'false', 'data-why': reach === 'missing' ? 'not in Entra ID' : reach === 'empty' ? 'no members' : null,
      title: g + '\n' + (upd ? 'Its update group: devices with an older version, kept current by the nightly run. ' : '') + (reach === 'missing' ? 'Not in Entra ID - reaches nobody. ' : reach === 'empty' ? 'No members - reaches nobody. ' : '') + (dup ? 'Two or more groups in Entra ID have this name - which one Intune uses is not clear; rename one. ' : '') + 'Show its members',
      onclick: e => { e.stopPropagation(); showGroupMembers(g, c, box, chipBtns); } });
    chipBtns.push(c); return c;
  })) : el('span', { class: 'gmeta', text: '-' });
  const row = (label, cls, node) => [el('span', { class: 'grole ' + cls, text: label }), node];
  const req = a.requiredFor || [], av = a.availableFor || [], un = a.uninstallFor || [], ex = a.excludeFor || [];
  const filter = a.assignmentFilter ? `${a.assignmentFilter} (${a.assignmentFilterMode === 'exclude' ? 'these don\'t get it' : 'only these get it'})` : '';
  const parts = [nWord(req.length + av.length + un.length, 'group'), ex.length ? `${ex.length} excluded` : '', filter ? `filter: ${a.assignmentFilter}` : ''].filter(Boolean);
  hcOpenBody(b, { cls: 'gcard', title: `${a.name} - assignments`, sub: parts.join(' · '),
    body: el('div', { class: 'groles' }, ...row('Required', 'req', chips(req)), ...row('Available', 'av', chips(av)), ...row('Uninstall', 'un', chips(un)), ...row('Excluded', 'ex', chips(ex)),
      ...(filter ? row('Filter', '', el('span', { class: 'gmeta', text: filter })) : []),
      ...(a.notif ? row('Notifications', '', el('span', { class: 'gmeta', text: `${notifWord(a.notif)} ${a.notifOwn ? '(the app\'s own)' : '(from Settings)'}` })) : []), box),
    note: (a.updGroup && [...req, ...av].some(g => g.toLowerCase() === a.updGroup.toLowerCase()) ? 'Dashed: its update group · ' : '') + 'Click a group for its members · Esc closes',
    buttons: [el('button', { type: 'button', class: 'btn small', text: 'Edit groups', onclick: async () => { hcClose(); await openEditor(a.name); const g = $('gRequired'); if (!g) return; if (typeof edPageFor === 'function') edPageFor(g);
      const box = $('gRequiredChips'), t = (g.hidden && box && (box.querySelector('input') || box)) || g; t.scrollIntoView({ block: 'center' }); t.focus(); } })] });
}
// A group's members in the assignments card (2.66.0): read from Entra ID when clicked, kept 3 minutes - hovering
// along the column reads nothing.
const groupMembersCache = new Map();
let groupMembersSeq = 0;
// The members box changed: the card placed again (sweep 2.72.0 - it grew past the window's bottom).
function boxSet(box, ...kids) { box.replaceChildren(...kids); if (typeof hcPlace === 'function') hcPlace(); }
async function showGroupMembers(name, chip, box, chipBtns) {
  if (chip.getAttribute('aria-expanded') === 'true') { chip.setAttribute('aria-expanded', 'false'); box.hidden = true; boxSet(box, ); return; }
  for (const c of chipBtns) c.setAttribute('aria-expanded', 'false');
  chip.setAttribute('aria-expanded', 'true'); box.hidden = false;
  const openIt = el('button', { type: 'button', class: 'linkbtn', text: 'Open in Groups...', title: `${name} on the Groups page: all its members, add or remove them`, onclick: e => { e.stopPropagation(); hcClose(); showView('groups'); openGroup(name); } });
  // 2.80.50: Add members... right here (its own window - a hover card closes too easily to type in); off for a group
  // whose members come from a rule or from on-premises AD, saying why.
  const addIt = gr => { const why = gr.dynamic ? 'Its members come from a rule (a dynamic group) - Entra ID adds them itself.' : gr.synced ? 'Synced from on-premises Active Directory - add members there.' : '';
    return el('button', { type: 'button', class: 'linkbtn', text: 'Add members...', 'data-addmembers': '', disabled: why ? true : null, title: why || `Add users, devices or groups to ${name} - they get every app assigned to it`,
      onclick: e => { e.stopPropagation(); hcClose(); openAddMembers(name, gr, whoCardApp, whoCardPerUser); } }); };
  const head = (text, cls, gr) => el('div', { class: 'gmhead' }, el('b', { text: name }), el('span', { class: cls || 'gmeta', text }), gr ? addIt(gr) : '', openIt);
  const seq = ++groupMembersSeq;
  let hit = groupMembersCache.get(name.toLowerCase());
  if (!hit || Date.now() - hit.at > 180000) {
    boxSet(box, head('Reading its members...'));
    const r = await api('/api/group-get', { name });
    if (seq !== groupMembersSeq || chip.getAttribute('aria-expanded') !== 'true') return;
    hit = { at: Date.now(), r }; if (r.ok && r.found) groupMembersCache.set(name.toLowerCase(), hit); else groupMembersCache.delete(name.toLowerCase());
  }
  const r = hit.r;
  reachSeen(name, r);
  if (!r.ok) { boxSet(box, head(`Couldn't be read: ${r.error}`, 'gmeta warn')); return; }
  if (!r.found) { boxSet(box, head(r.pending ? 'Just created - Entra ID is still copying it; try again in a moment.' : "Entra ID has no group with this name - it reaches nobody.", 'gmeta warn')); return; }
  const m = r.members || [];
  if (!m.length) { boxSet(box, head('No members - the app reaches nobody through it.', 'gmeta warn', r)); return; }
  const by = t => m.filter(x => x.type === t).length;
  const parts = [['Device', 'device'], ['User', 'user'], ['Group', 'group']].map(([t, w]) => by(t) ? nWord(by(t), w) : '').filter(Boolean);
  const other = m.length - by('Device') - by('User') - by('Group');
  if (other) parts.push(`${other} other`);
  const shown = m.slice(0, 50);
  const fixed = r.dynamic || r.synced;
  boxSet(box, head(`${nWord(m.length, 'member')}${parts.length > 1 ? ` (${parts.join(', ')})` : ''}`, '', r),
    el('ul', { class: 'gmlist' }, ...shown.map(x => el('li', {}, x.type === 'Device' ? deviceLink(x.name) : el('span', { text: x.name || x.upn || x.id }),
      el('span', { class: 'gmend' }, el('span', { class: 'gmeta', text: x.type === 'User' && x.upn && x.upn !== x.name ? `${x.type} · ${x.upn}` : x.type }),
        // 2.80.50: take one out of the group here (asked first) - not for a group Entra ID fills itself.
        fixed ? '' : el('button', { type: 'button', class: 'btn small gmx', text: '×', 'aria-label': `Remove ${x.name || x.id} from ${name}`, title: `Remove ${x.name || x.id} from ${name} - every app assigned to the group stops applying to it`,
          onclick: e => { e.stopPropagation(); removeGroupMemberHere(name, r.id, x, () => { groupMembersCache.delete(name.toLowerCase()); chip.setAttribute('aria-expanded', 'false'); showGroupMembers(name, chip, box, chipBtns); }); } }))))),
    m.length > shown.length ? el('div', { class: 'gmeta', text: `and ${m.length - shown.length} more - Open in Groups... shows them all` }) : '');
}
// 2.80.50: Add members from an app's assignments card - the Groups page's search (users, devices and groups in one
// list), what else the group delivers said first (every app assigned to it, not only this one), and a word where the
// kind of member and the app's install don't match (a user for a device install, a device for a per-user one).
const amAdd = new Map();
let amGroup = null, amSeq = 0;
function openAddMembers(name, gr, appName, perUser) {
  amGroup = { name, id: gr.id, have: new Set((gr.members || []).map(m => m.id)), app: appName, perUser: !!perUser };
  amAdd.clear(); $('amFind').value = '';
  $('amTitle').textContent = `Add to ${name}`;
  const others = (gr.uses || []).filter(u => u.app !== appName);
  const roleWord = { required: 'Required', available: 'Available', uninstall: 'Uninstall', exclude: 'Excluded', requiredFor: 'Required', availableFor: 'Available', uninstallFor: 'Uninstall', excludeFor: 'Excluded' };
  $('amSub').textContent = others.length ? 'Members of this group get every app assigned to it - not only this one.' : appName ? `Members of this group get ${appName}.` : 'Members of this group get the apps assigned to it.';
  $('amAlso').hidden = !others.length;
  // By what it does to them: installed (Required, Available), uninstalled, or kept from them (Excluded).
  const of = k => others.filter(u => (roleWord[u.role] || u.role) === k), gets = [...of('Required'), ...of('Available')], un = of('Uninstall'), ex = of('Excluded');
  if (others.length) $('amAlso').replaceChildren(...[gets.length ? [el('b', { text: 'They also get: ' }), gets.map(u => `${u.app} (${roleWord[u.role] || u.role})`).join(' · ')] : [],
    un.length ? [gets.length ? el('br') : '', el('b', { text: 'Uninstalled from them: ' }), un.map(u => u.app).join(' · ')] : [],
    ex.length ? [gets.length || un.length ? el('br') : '', el('b', { text: 'Kept from them (excluded): ' }), ex.map(u => u.app).join(' · ')] : []].flat());
  amRender(); $('dlgAddMembers').showModal(); $('amFind').focus();
}
function amHint(h) {
  const g = amGroup; if (!g || !g.app) return '';
  if (h.type === 'User' && !g.perUser) return `${g.app} installs for the device - for a user, it goes to every device they are enrolled on.`;
  if (h.type === 'Device' && g.perUser) return `${g.app} installs for the signed-in user - on this device, for whoever signs in.`;
  return '';
}
function amRender() {
  $('amCount').textContent = amAdd.size ? `(${amAdd.size})` : '';
  $('amAdd').replaceChildren(...(amAdd.size ? [...amAdd.values()].map(m => {
    const hint = amHint(m);
    return el('li', {}, el('span', { class: 'n', text: m.name + (m.upn ? ` (${m.upn})` : '') }), el('span', { class: 'muted', text: m.type }),
      el('button', { type: 'button', class: 'btn small', text: 'Remove', onclick: () => { amAdd.delete(m.id); amRender(); } }), hint ? el('span', { class: 'muted amhint', text: hint }) : '');
  }) : [el('li', { class: 'muted', text: 'Nobody yet - search above and Add.' })]));
  const kinds = [...amAdd.values()].map(m => m.type), one = kinds.length === 1 ? kinds[0].toLowerCase() : '';
  $('btnAmGo').textContent = !amAdd.size ? 'Add' : one ? `Add 1 ${one}` : `Add ${amAdd.size}`;
  setEnabled($('btnAmGo'), amAdd.size > 0, 'Search and pick who to add first.');
  if (memberDrops.am) memberDrops.am.refresh();
}
async function amFindNow() {
  const q = $('amFind').value.trim(), seq = ++amSeq;
  if (q.length < 2) { memberDrop('am').note('Type at least 2 letters.'); return; }
  memberDrop('am').note('Searching...');
  const r = await api('/api/directory-search', { q });
  if (seq !== amSeq || !amGroup) return;
  if (!r.ok) { memberDrop('am').note(r.error); return; }
  memberDrop('am').show(r, h => amGroup.have.has(h.id) || h.id === amGroup.id ? 'Member' : amAdd.has(h.id) ? 'Added' : '', h => { amAdd.set(h.id, h); amRender(); });
}
let amTimer = 0;
$('amFind').addEventListener('input', () => { clearTimeout(amTimer); if ($('amFind').value.trim().length < 2) { amSeq++; memberDrop('am').close(); return; } amTimer = setTimeout(amFindNow, 350); });
$('amFind').addEventListener('keydown', e => { if (e.key === 'Enter') { e.preventDefault(); clearTimeout(amTimer); amFindNow(); } });
$('btnAmGo').addEventListener('click', () => {
  if (!amGroup || !amAdd.size) return;
  const g = amGroup, ids = [...amAdd.keys()], n = amAdd.size;
  $('dlgAddMembers').close();
  runDialog(`Add members: ${g.name}`, [...amAdd.values()].map(m => m.name).join(', '));
  runJob({ mode: 'Save', name: g.name, keepDescription: true, memberIds: ids }, ok => {
    groupMembersCache.delete(g.name.toLowerCase());
    toast(ok ? `Added ${nWord(n, 'member')} to ${g.name} - they get its apps at their next sync.` : `Not added to ${g.name} - the log says why.`, !ok);
    if (ok && typeof groupsLoaded !== 'undefined' && groupsLoaded && typeof loadGroups === 'function') loadGroups();
  }, { path: '/api/group-job', log: 'runLog', startText: `Adding ${nWord(n, 'member')} to ${g.name}...` });
});
async function removeGroupMemberHere(name, groupId, m, after) {
  if (!(await ask(`Remove ${m.name || m.id} from ${name}?\n\nEvery app assigned to this group stops applying to it - what is installed stays installed.`, { ok: 'Remove', danger: true }))) return;
  runDialog(`Remove member: ${name}`, m.name || m.id);
  runJob({ mode: 'RemoveMember', name, groupId, memberId: m.id }, ok => { toast(ok ? `${m.name || m.id} removed from ${name}.` : `Not removed - the log says why.`, !ok); if (ok) after(); },
    { path: '/api/group-job', log: 'runLog', startText: `Removing ${m.name || m.id}...` });
}
// What the device shows for a Required install (2.38.109), in words.
const notifWord = v => ({ showAll: 'Show all', showReboot: 'Only restarts', hideAll: 'Hide all' })[v] || 'Show all';
// When its package, settings and groups were last sent to Intune from here (2.38.106): the latest in the list, all three
// on hover. Sends before 2.38.106 weren't timed - those say "-" until the next one.
const sentParts = a => a.sentAt ? [['Package', a.sentAt.p], ['Settings', a.sentAt.s], ['Groups', a.sentAt.g]].filter(x => x[1]) : [];
const sentLatest = a => sentParts(a).sort((x, y) => (x[1] < y[1] ? 1 : -1))[0];
function sentCell(a) {
  if (!a.appId) return el('td', { class: 'sentcol', title: 'Not in Intune yet' });
  // Compact (2.38.111): package, settings and groups each as an icon with its time - the latest stands out.
  const last = sentLatest(a), s = a.sentAt || {};
  const short = v => { const d = new Date(v); if (isNaN(d)) return ''; const p = n => String(n).padStart(2, '0'), now = new Date();
    if (d.toDateString() === now.toDateString()) return `${p(d.getHours())}:${p(d.getMinutes())}`;
    // Another year: month and year (2.38.112) - as wide as the others, the day is in the tooltip.
    return d.getFullYear() === now.getFullYear() ? `${d.getDate()} ${d.toLocaleString('en', { month: 'short' })}` : `${d.toLocaleString('en', { month: 'short' })} ${d.getFullYear()}`; };
  const item = (key, label, what, icon) => { const v = s[key];
    return el('span', { class: 'sentitem' + (v ? '' : ' none') + (last && last[0] === label ? ' latest' : ''), title: v ? `${what}: ${fmtWhen(v)}` : `${what}: not recorded yet`, 'aria-label': v ? `${what} ${fmtWhen(v)}` : `${what}: not recorded yet` },
      sentIcon(icon), v ? short(v) : '-'); };
  return el('td', { class: 'sentcol' }, el('span', { class: 'sentitems' },
    item('p', 'Package', 'Package uploaded', 'package'), item('s', 'Settings', 'Settings sent', 'settings'), item('g', 'Groups', 'Groups sent', 'groups')));
}
// Small line icons for the Sent to Intune column (2.38.111).
function sentIcon(kind) {
  const paths = { package: ['M3 7.5 12 3l9 4.5v9L12 21l-9-4.5z', 'M3 7.5 12 12l9-4.5', 'M12 12v9'],
    settings: ['M4 6h10', 'M18 6h2', 'M4 12h4', 'M12 12h8', 'M4 18h12', 'M20 18h0', 'M16 4v4', 'M10 10v4', 'M18 16v4'],
    groups: ['M9 11a3 3 0 1 0 0-6 3 3 0 0 0 0 6z', 'M3 20a6 6 0 0 1 12 0', 'M16 5a3 3 0 0 1 0 6', 'M18 14a6 6 0 0 1 3 6'] }[kind] || [];
  const svg = document.createElementNS('http://www.w3.org/2000/svg', 'svg');
  for (const [k, v] of Object.entries({ viewBox: '0 0 24 24', width: '13', height: '13', fill: 'none', stroke: 'currentColor', 'stroke-width': '1.9', 'stroke-linecap': 'round', 'stroke-linejoin': 'round', 'aria-hidden': 'true' })) svg.setAttribute(k, v);
  for (const d of paths) { const p = document.createElementNS('http://www.w3.org/2000/svg', 'path'); p.setAttribute('d', d); svg.append(p); }
  return svg;
}
function sortValue(a, k) {
  if (k === 'sent') { const l = sentLatest(a); return l ? l[1] : ''; }
  // 2.80.44: Releases' columns - what needs a step first (on hold, ready, in release, a newer version), then devices behind.
  if (k === 'rollout' || k === 'older') { const u = typeof updRows !== 'undefined' ? updRows.find(x => x.name === a.name) : null; if (!u) return -1;
    if (k === 'older') return u.older ? Number(u.older.devices) || 0 : 0;
    return u.pilot ? (u.pilot.action === 'hold' ? 5 : ['promote', 'advance'].includes(u.pilot.action) ? 4 : 3) : u.available ? 2 : u.managed ? 1 : 0; }
  if (k === 'groups') return a.required * 10000 + a.available * 100 + a.uninstall;
  // Installed (2.39.0): failed first when sorted down, then by how many have it.
  if (k === 'installed') { const c = instCounts && instCounts[a.name]; return c ? c.failed * 100000 + c.installed : -1; }
  // The stage column sorts by stage (the order an app goes through), not by its status text.
  if (k === 'status') { const order = ['busy', 'tenant', 'scripts', 'look', 'rebuild', 'pkgsend', 'unsent', 'draft', 'msapp', 'retire', 'ready', 'pilot', 'everyone']; const i = order.indexOf(stageOf(a).key); return `${i < 0 ? 9 : i} ${(a.name || '').toLowerCase()}`; }   // 2.80.86: apart - stage 12's 7-Zip was read as 127
  return String(a[k] || '').toLowerCase();
}
// The search box: words match names and Winget IDs; group:text (or group:"two words") the apps assigned to a group whose name contains it.
function parseSearch(raw) {
  const groupRe = /(?:^|\s)group:("([^"]*)"?|\S*)/ig;
  const groups = [...raw.matchAll(groupRe)].map(m => (m[2] !== undefined ? m[2] : m[1]).toLowerCase()).filter(Boolean);
  return { text: raw.replace(groupRe, ' ').trim().toLowerCase(), groups };
}
function renderApps() {
  // 2.80.86: a version being typed in the list stays - the list is drawn once it is saved or left (an answer that arrived
  // meanwhile redrew it, and what was typed was gone).
  const typing = document.activeElement;
  if (typing && typing.classList.contains('vinput') && !typing.dataset.done && $('gridBody').contains(typing)) return;
  renderViewChips();
  if (typeof updSegCount === 'function') updSegCount();
  const { text: q, groups: gq } = parseSearch($('search').value);
  const f = currentFilter();
  // "only in Intune": just those apps - not the catalog's with them added below.
  // 2.80.44: Releases is this list too - the apps in Intune, narrowed by its tiles (what to release, what is on hold ...).
  const rel = $('grid').classList.contains('relmode'), relOk = a => !rel || !!a.hasAppId;
  // "Only in Intune" doesn't apply in Releases mode (review): its list was empty there, with no way back.
  const onlyIntune = !rel && typeof showIntuneOnly !== 'undefined' && showIntuneOnly;
  const list = onlyIntune ? [] : apps.filter(a => relOk(a) && f(a) && (!q || (a.name + ' ' + a.wingetId).toLowerCase().includes(q))
    && gq.every(g => (a.groups || []).some(x => x.toLowerCase().includes(g))));
  list.sort((x, y) => {
    const a = sortValue(x, sortKey), b = sortValue(y, sortKey);
    const c = typeof a === 'number' ? a - b : a.localeCompare(b, undefined, { numeric: true });
    return sortDesc ? -c : c;
  });
  visible = list.map(a => a.name);
  for (const n of [...selected]) if (!apps.some(a => a.name === n)) selected.delete(n);
  const body = $('gridBody');
  body.replaceChildren(...[...list.map(a => {
    // The App ID only on the name (2.38.114) - on the row it showed over every cell, the groups' card too.
    const tr = el('tr', { 'data-name': a.name, class: selected.has(a.name) ? 'sel' : '' },
      el('td', { class: 'name', title: a.appId ? 'App ID ' + a.appId : 'Not in Intune yet' }, el('input', { type: 'checkbox', class: 'rowpick', 'aria-label': `Select ${a.name}`, title: 'Select - several at once (Shift: a range)', checked: selected.has(a.name),
        onclick: e => { e.stopPropagation(); pickRow(a.name, e.target.checked, e.shiftKey); }, ondblclick: e => e.stopPropagation() }), iconFor(a), el('span', { class: 'nm', text: a.name, title: a.name.length > 40 ? a.name : null })),
      el('td', { class: 'mono src', text: a.office && !a.wingetId ? 'Microsoft 365 Apps' : a.msHint && !a.wingetId ? 'Microsoft (Intune)' : !a.wingetId ? 'custom installer' : isStoreId(a.wingetId) ? `${a.wingetId} (Store)` : a.wingetId,
        title: a.office && !a.wingetId ? `Intune's own Microsoft 365 Apps - ${a.officeText}` : !a.wingetId ? 'Custom installer (Packages folder)' + (a.type ? ` - ${a.type} in Intune` : '') : isStoreId(a.wingetId) ? 'A Microsoft Store app - Intune\'s own Store type: no package, the Store installs and updates it' : `winget package ${a.wingetId}` }),
      el('td', { class: 'num' }, el('span', { class: 'vcell' }, ...versionCell(a), olderHint(a)), versionEditBtn(a)),
      whoCell(a),
      el('td', { class: 'stagecol' }, stageCell(a)),
      el('td', { class: 'mono appidcol', text: a.appId ? a.appId.slice(0, 8) + '…' : '', title: a.appId || 'Not in Intune yet' }),
      sentCell(a), installCell(a), el('td', { class: 'relcol' }, rolloutCell(a)), el('td', { class: 'nextcol' }, nextStepCell(a)));
    // 2.80.79: a click opens the app's page (there is no side panel); Ctrl or Shift selects, as the checkboxes do.
    tr.addEventListener('click', e => { if (e.target.closest('button, a, input, select, label, .chip, [contenteditable]')) return; selectRow(a.name, e); if (!e.ctrlKey && !e.metaKey && !e.shiftKey) openAppPage(a.name, 'overview'); });
    return tr;
  }), ...(typeof intuneOnlyRows === 'function' && !rel ? intuneOnlyRows(q) : []),
    // 2.39.0: a search or filter that matches nothing says so - with the way back.
    // Releases mode (2.80.44): nothing in Intune yet, or nothing its tile chose - said as Releases said it.
    ...(rel && !list.length ? [el('tr', { class: 'nomatch' }, el('td', { colspan: '10', class: 'muted' }, !apps.some(x => x.hasAppId) ? 'No app is in Intune yet - send one first; its releases show here then. Managed updates (the editor, Updates) release new versions to the pilot groups first.'
      : updFilter ? 'No app in Intune matches this view. ' : 'No app in Intune matches the search and filter. ', apps.some(x => x.hasAppId) ? el('button', { type: 'button', class: 'btn small', text: 'Show all', onclick: () => {
        // Every way back at once (review): the tile, the search and the filter.
        $('search').value = ''; $('filter').value = 'all'; $('filter').dispatchEvent(new Event('change')); $('search').dispatchEvent(new Event('input')); renderApps(); } }) : ''))]
    : !list.length && apps.length && !onlyIntune ? [el('tr', { class: 'nomatch' }, el('td', { colspan: '10', class: 'muted' }, 'No app matches the search and filter. ',
      el('button', { type: 'button', class: 'btn small', text: 'Show all apps', onclick: () => { $('search').value = ''; $('filter').value = 'all'; $('filter').dispatchEvent(new Event('change')); $('search').dispatchEvent(new Event('input')); renderApps(); } })))] : [])]);
  if (typeof renderWhere === 'function') renderWhere();
  renderFindHint();
  $('count').textContent = onlyIntune ? `${intuneOnly().win.length} only in Intune` : list.length === apps.length ? `${apps.length} app${apps.length === 1 ? '' : 's'}` : `${list.length} of ${apps.length} app${apps.length === 1 ? '' : 's'}`;
  for (const th of document.querySelectorAll('#grid th[data-sort]')) {
    th.classList.toggle('sorted', th.dataset.sort === sortKey);
    th.classList.toggle('desc', th.dataset.sort === sortKey && sortDesc);
  }
  syncSel(); updateActions();
  // "only in Intune" shows its rows also with an empty catalog (adding them is how a new catalog starts).
  $('emptyState').hidden = apps.length > 0 || onlyIntune;
  $('grid').hidden = apps.length === 0 && !onlyIntune;  updateTenantBanner();
  relaxSoon($('grid'));
}
function selectRow(name, e) {
  if (e.shiftKey && lastClicked && visible.includes(lastClicked)) {
    const [i, j] = [visible.indexOf(lastClicked), visible.indexOf(name)].sort((x, y) => x - y);
    if (!e.ctrlKey && !e.metaKey) selected.clear();
    for (const n of visible.slice(i, j + 1)) selected.add(n);
  } else if (e.ctrlKey || e.metaKey) {
    if (selected.has(name)) selected.delete(name); else selected.add(name);
    lastClicked = name;
  } else {
    selected.clear(); selected.add(name); lastClicked = name;
  }
  syncSel();
  updateActions();
}
// The selection drawn: the rows, their checkboxes, and the header's (all, none, or some: a dash).
function syncSel() {
  for (const r of $('gridBody').children) { const on = selected.has(r.dataset.name); r.classList.toggle('sel', on); const cb = r.querySelector('input.rowpick'); if (cb) cb.checked = on; }
  const all = $('pickAll'); if (!all) return;
  const n = visible.filter(x => selected.has(x)).length;
  all.checked = n > 0 && n === visible.length; all.indeterminate = n > 0 && n < visible.length;
}
// A row's checkbox: that app in or out, the others stay (Shift: the range from the last one picked).
function pickRow(name, on, range) {
  if (range && lastClicked && visible.includes(lastClicked)) {
    const [i, j] = [visible.indexOf(lastClicked), visible.indexOf(name)].sort((x, y) => x - y);
    for (const n of visible.slice(i, j + 1)) { if (on) selected.add(n); else selected.delete(n); }
  } else { if (on) selected.add(name); else selected.delete(name); }
  lastClicked = name;
  syncSel(); updateActions();
}
function updateActions() {
  if (typeof updatePanel === 'function') updatePanel();
  const n = selected.size;
  const notInIntune = [...selected].filter(s => !(apps.find(a => a.name === s) || {}).hasAppId);
  setEnabled($('btnEditApp'), n === 1, n === 0 ? 'Select an app first.' : 'Select exactly one app to edit.');
  setEnabled($('btnDeploy'), n > 0, 'Select one or more apps first.');
  setEnabled($('btnPush'), n > 0 && notInIntune.length === 0, n === 0 ? 'Select one or more apps first.' : `Only apps already in Intune - send ${notInIntune.length === 1 ? notInIntune[0] : notInIntune.length + ' of the selected apps'} to Intune first.`);
  // 2.80.38: "Send changes" when every selected app only has changes waiting - just those go (sendSelected).
  const changesOnly = n > 0 && typeof sendSelectedPlan === 'function' && !!sendSelectedPlan([...selected]);
  $('btnDeploy').textContent = (changesOnly ? 'Send changes' : 'Send to Intune') + (n > 1 ? ` (${n})` : '');
  $('btnDeploy').title = changesOnly ? 'Only what changed since the last send - settings, assignments, a new package - for the selected apps (More > Send to Intune... > Everything sends it all again)' : 'Create or update the selected apps in Intune - package, settings and assignments';
  $('btnPush').textContent = n > 1 ? `Send assignments (${n})` : 'Send assignments';
}

// ---------------------------------------------------------------- app editor
const lines = id => $(id).value.split(/\r?\n/).map(x => x.trim()).filter(Boolean);
const metaIds = { description: 'mDescription', publisher: 'mPublisher', appVersion: 'mAppVersion', owner: 'mOwner', developer: 'mDeveloper',
  informationUrl: 'mInformationUrl', privacyUrl: 'mPrivacyUrl', installCommand: 'mInstallCommand', uninstallCommand: 'mUninstallCommand',
  notes: 'mNotes' };
let editingName = '';
function fillEditor(a) {
  $('aName').value = a.appName || ''; $('aWinget').value = a.wingetId || ''; $('aAppId').value = a.appId || ''; editorIntuneType = a.intuneAppType || '';
  $('gRequired').value = (a.requiredFor || []).join('\n'); $('gAvailable').value = (a.availableFor || []).join('\n');
  $('gUninstall').value = (a.uninstallFor || []).join('\n'); $('gExclude').value = (a.excludeFor || []).join('\n');
  $('aFilter').value = a.assignmentFilter || ''; $('aFilterMode').value = a.assignmentFilterMode === 'exclude' ? 'exclude' : 'include'; $('filterNote').textContent = '';
  $('aFilterFold').open = !!a.assignmentFilter; if (typeof filterSummary === 'function') filterSummary();
  // Notifications on the device (2.38.109): the app's own, else Settings' - the option says which that is.
  $('aNotif').value = ['showAll', 'showReboot', 'hideAll'].includes(a.notifications) ? a.notifications : '';
  $('aNotifDefault').textContent = `As in Settings (${notifWord(typeof prefs !== 'undefined' && prefs && prefs.releasePolicy ? prefs.releasePolicy.Notifications : '')})`;
  for (const [k, id] of Object.entries(metaIds)) $(id).value = (a.metadata && a.metadata[k]) || '';
  $('metaNote').textContent = a.hasMetadata ? '' : '(not set yet - the defaults are used when it is deployed)';
  fillDeploy(a.deploy);
  // 2.80.19: Intune can't change Install for on an app it has - said where it is chosen (a send with another one is refused).
  $('xContext').title = a.appId ? `${a.name || 'This app'} is in Intune: Intune can't change Install for on it - a send with another one is refused.${a.managedUpdates ? ' Its next release (a new app in Intune) takes it.' : ' Remove it from Intune and send it as a new app to change it.'}` : '';
  setEditorIcon(a.icon || null, 'keep');
  $('aManaged').checked = !!a.managedUpdates;
  $('aSelfUpd').checked = !!a.updatesItself; editorSelfKnown = !!a.updatesItself;
  const own = a.releaseRule || {};
  $('arDays').value = own.days ?? ''; $('arFailed').value = own.maxFailedPercent ?? ''; $('arMin').value = own.minInstalled ?? ''; $('arDetected').value = a.detectedName || ''; $('arAuto').checked = !!a.autoRelease; $('arUrl').value = a.downloadUrl || ''; $('aWatch').value = a.watchWinget || '';
  const pol = (prefs && prefs.releasePolicy) || {};
  $('arDays').placeholder = pol.Days ?? 3; $('arFailed').placeholder = pol.MaxFailedPercent ?? 5; $('arMin').placeholder = pol.MinInstalled ?? 1;
  ruleFoldReset();
  const rel = a.releases || [], pilot = rel.find(r => r.state === 'pilot'), prev = rel.filter(r => r.state === 'previous');
  $('aManagedNote').textContent = [pilot ? `- ${pilot.version} in pilot` : '', prev.length ? `- superseded: ${prev.map(r => r.version).join(', ')}` : ''].filter(Boolean).join(' ');
  showManagedState(); refreshMethod();
  // The commands as blocks (blocks.js) - for every kind of app.
  if (window.refreshBlocks) refreshBlocks(true);
  if (typeof edDeliveryShow === 'function') edDeliveryShow();
  $('appError').hidden = true;
  if (typeof updateReady === 'function') setTimeout(updateReady, 0);
}

// Managed updates need a Winget ID; while one is ticked, the install commands and detection follow the App version.
// Installs from (2.38.20): Winget, its own installer or the Microsoft Store - the Winget ID field only where it means
// something (an own installer has none), named for what goes in it.
let editorSrc = 'own', editorSelfKnown = false, editorIntuneType = '', editorSrcAtOpen = '';
// What an app in Intune can become in place (2.38.73): its Intune type is fixed - a Windows app (Win32) stays one (Winget
// or its own installer), a Store app stays a Store app, Microsoft 365 Apps stays that. Without an App ID: anything.
function srcAllowed() {
  if (!$('aAppId').value.trim()) return null;
  const t = editorIntuneType, at = editorSrcAtOpen;
  // An MSI line-of-business app: Send to Intune makes a new Win32 app from it (WebDeploy) - Winget or Custom installer.
  const kind = /365|office/i.test(t) ? 'office' : /store/i.test(t) ? 'store' : /win32|line-of-business/i.test(t) ? 'win32' : t ? 'other'
    : at === 'office' ? 'office' : at === 'store' ? 'store' : 'win32';
  const ok = kind === 'win32' ? ['winget', 'own'] : kind === 'other' ? [at || editorSrc] : [kind];
  // What it is now is always offered (review 2.38.74): a Microsoft app with no ID (Company Portal) is 'own' while Intune
  // has it as a Store app - the chosen button was hidden and nothing showed as chosen.
  for (const s of [at, editorSrc]) if (s && !ok.includes(s)) ok.push(s);
  return ok;
}
// Intune's app type (Graph's @odata.type) in the words the server uses (Get-FriendlyIntuneAppType) - for an app linked here.
const intuneTypeWords = t => ({ win32LobApp: 'Windows app (Win32)', win32CatalogApp: 'Windows app (Win32)', winGetApp: 'Microsoft Store app (new)',
  officeSuiteApp: 'Microsoft 365 Apps (Windows 10 and later)', windowsMobileMSI: 'Windows MSI line-of-business app', windowsMicrosoftEdgeApp: 'Microsoft Edge, version 77 and later',
  windowsStoreApp: 'Microsoft Store app (legacy)', windowsUniversalAppX: 'Microsoft Store app (legacy)' })[String(t || '').replace(/^#?microsoft\.graph\./, '')] || '';
function linkedIntuneType(id) {
  const x = (typeof intuneApps !== 'undefined' && intuneApps || []).find(a => String(a.id).toLowerCase() === String(id || '').trim().toLowerCase());
  return x ? intuneTypeWords(x.type) : '';
}
const srcNames = { winget: 'a Winget app', own: 'an app with a custom installer', store: 'a Microsoft Store app', office: 'Microsoft 365 Apps' };
function srcLockedWhy(src) {
  const ok = srcAllowed(); if (!ok || ok.includes(src)) return '';
  return `It is ${editorIntuneType ? `a ${editorIntuneType}` : srcNames[editorSrcAtOpen] || 'another kind of app'} in Intune - it can't become ${srcNames[src]} in place. To make it one, unlink its App ID first (App ID: Change... > Unlink) - Send to Intune then creates a new app.`;
}
function srcFromField() { const v = $('aWinget').value.trim(); return !v ? null : isStoreId(v) ? 'store' : 'winget'; }
// Microsoft 365 Apps (2.38.21): Intune's own Office app - its settings as the server keeps them (Get-OfficeDefaultSettings, -AppKeys, -Channels).
const officeChannels = [['monthlyEnterprise', 'Monthly Enterprise Channel - once a month (recommended)'], ['current', 'Current Channel - new features as they come'],
  ['deferred', 'Semi-Annual Enterprise Channel - twice a year'], ['firstReleaseCurrent', 'Current Channel (Preview)'], ['firstReleaseDeferred', 'Semi-Annual Enterprise Channel (Preview)']];
const officeApps = [['word', 'Word'], ['excel', 'Excel'], ['powerPoint', 'PowerPoint'], ['outlook', 'Outlook'], ['oneNote', 'OneNote'], ['teams', 'Teams'], ['oneDrive', 'OneDrive'],
  ['access', 'Access'], ['publisher', 'Publisher (retired)'], ['groove', 'OneDrive for Business (Groove, old)'], ['lync', 'Skype for Business (retired)'],
  ['infoPath', 'InfoPath (retired)'], ['sharePointDesigner', 'SharePoint Designer (retired)'], ['bing', 'Bing search in the browser']];
const officeDefaults = () => ({ channel: 'monthlyEnterprise', architecture: 'x64', locales: [], excluded: ['bing', 'groove', 'infoPath', 'lync', 'publisher', 'sharePointDesigner'], products: [], sharedActivation: false, removeOlder: true, suite: 'enterprise' })
// 2.79.7: Apps for business has no Access - its box off and locked while it is chosen.
function officeSuiteLock(suiteSel, attr, switched) {
  const biz = $(suiteSel).value === 'business'; const c = document.querySelector(`[${attr}="access"]`); if (!c) return;
  // Back to enterprise by hand (2.80.1): Access as it was before business took it - a mistaken pick lost it for good.
  if (biz) { if (switched && !c.disabled) c.dataset.wasOn = c.checked ? '1' : ''; c.checked = false; }
  else if (switched && c.disabled) c.checked = c.dataset.wasOn !== '';
  c.disabled = biz; c.closest('label').title = biz ? 'Not part of Microsoft 365 Apps for business' : '';
  if (typeof updateAddButton === 'function' && attr === 'data-aoapp') updateAddButton();
};
// Visio and Project (2.38.81): products of their own, each with its own licence - not apps of the suite (Get-OfficeProducts).
const officeProducts = [['visio', 'Visio'], ['project', 'Project']];
$('oChannel').replaceChildren(...officeChannels.map(([v, t]) => el('option', { value: v, text: t })));
// The old and retired ones in a group of their own, closed (2.44.0) - the grid holds what people actually choose.
const officeOld = ['publisher', 'groove', 'lync', 'infoPath', 'sharePointDesigner'];
const officeChk = ([k, t]) => el('label', { class: 'chk' }, el('input', { type: 'checkbox', 'data-oapp': k }), t);
$('oApps').replaceChildren(...officeApps.filter(([k]) => !officeOld.includes(k)).map(officeChk),
  el('details', { class: 'oldapps' }, el('summary', { text: `Old and retired apps (${officeOld.length})` }), el('div', { class: 'ochecks' }, ...officeApps.filter(([k]) => officeOld.includes(k)).map(officeChk))));
$('oProducts').replaceChildren(...officeProducts.map(([k, t]) => el('label', { class: 'chk' }, el('input', { type: 'checkbox', 'data-oprod': k }), t)));
function fillOffice(o) {
  const s = { ...officeDefaults(), ...(o || {}) };
  $('oChannel').value = s.channel; $('oArch').value = s.architecture === 'x86' ? 'x86' : 'x64'; $('oSuite').value = s.suite === 'business' ? 'business' : 'enterprise';
  $('oLocales').value = (s.locales || []).join(', ');
  for (const c of document.querySelectorAll('[data-oapp]')) c.checked = !(s.excluded || []).includes(c.dataset.oapp);
  // A retired app that is installed is never out of sight (sweep 2.44.0): its group opens.
  { const d = $('oApps').querySelector('details.oldapps'); if (d) d.open = officeOld.some(k => { const c = document.querySelector(`#oApps [data-oapp="${k}"]`); return c && c.checked; }); }
  for (const c of document.querySelectorAll('[data-oprod]')) c.checked = (s.products || []).includes(c.dataset.oprod);
  $('oShared').checked = !!s.sharedActivation; $('oRemoveOlder').checked = s.removeOlder !== false;
  officeSuiteLock('oSuite', 'data-oapp');
}
$('oSuite').addEventListener('change', () => officeSuiteLock('oSuite', 'data-oapp', true));
// Linked to Intune's own Microsoft 365 Apps but without its settings here (2.38.23): they are read from Intune, so the
// next send keeps the tenant's channel, languages and apps instead of overwriting them with the defaults.
async function officeFromIntune() {
  const row = apps.find(a => a.name === editingName);
  if (!row || !row.hasAppId || row.office) return;
  const mine = editorOpened, r = await api('/api/office-from-intune', { name: editingName });
  if (mine !== editorOpened) return;
  if (editorSrc !== 'office') return;
  if (r.ok && r.found) { fillOffice(r.office); toast(`${editingName}'s Microsoft 365 settings were read from Intune - change what you need, then Save.`); }
  else if (r.ok && r.type) toast(`${editingName} is a ${r.type} in Intune - it can't become Microsoft 365 Apps in place. Clear its App ID to create Microsoft 365 Apps as a new app.`, true);
  else if (!r.ok) toast(`Its settings couldn't be read from Intune (${r.error}) - the usual ones are shown; check them before you send.`, true);
}
// Extra languages as Office knows them (de-de, fr-fr, sr-latn-rs) - what isn't one is said, not dropped (2.38.31).
const badLocales = text => String(text || '').split(/[\s,;]+/).map(x => x.trim()).filter(Boolean).filter(x => !/^[a-z]{2,3}(-[a-z0-9]{2,8}){1,2}$/i.test(x));
const localeHelp = bad => `Not a language Office knows: ${bad.join(', ')} - use language and region, e.g. de-de, fr-ch, it-it.`;
function readOffice() {
  return { channel: $('oChannel').value, architecture: $('oArch').value, locales: $('oLocales').value.split(/[\s,;]+/).map(x => x.trim().toLowerCase()).filter(Boolean),
    excluded: [...document.querySelectorAll('[data-oapp]')].filter(c => !c.checked).map(c => c.dataset.oapp),
    products: [...document.querySelectorAll('[data-oprod]')].filter(c => c.checked).map(c => c.dataset.oprod), sharedActivation: $('oShared').checked, removeOlder: $('oRemoveOlder').checked, suite: $('oSuite').value };
}
function showSrc() {
  for (const b of document.querySelectorAll('.srcpick [data-src]')) {
    b.setAttribute('aria-checked', String(b.dataset.src === editorSrc));
    // Not offered where Intune can't change the app's type in place (2.38.73): an app in Intune as a Windows app shows
    // Winget and Its own installer only - Microsoft 365 and the Store were offered and then refused.
    b.hidden = !!srcLockedWhy(b.dataset.src);
  }
  // The pill's rounded ends on the first and last choice shown.
  const shownSrc = [...document.querySelectorAll('.srcpick [data-src]')].filter(b => !b.hidden);
  shownSrc.forEach((b, i) => { b.classList.toggle('sfirst', i === 0); b.classList.toggle('slast', i === shownSrc.length - 1); });
  const office = editorSrc === 'office';
  $('aWingetRow').hidden = editorSrc === 'own' || office;
  // Microsoft 365: its settings instead of managed updates, a release rule and a package - Microsoft updates it on its channel.
  $('aOfficeBox').hidden = !office;
  // A Store app neither (2.38.23) - the Store updates it.
  // A Winget app (2.38.67): "Install with" below says it (managed updates is one of its choices) - not a tick box too.
  $('aManaged').parentElement.hidden = office || editorSrc === 'store' || editorSrc === 'winget';
  if (office || editorSrc === 'store') $('aManaged').checked = false;
  // Microsoft's app: its publisher, when nothing is set yet.
  if (office && !$('mPublisher').value.trim()) { $('mPublisher').value = 'Microsoft'; if (!$('mDeveloper').value.trim()) $('mDeveloper').value = 'Microsoft'; }
  if (office) { $('aManaged').checked = false; $('aRuleBox').hidden = true; $('aPkgInfo').hidden = true; $('aWatchRow').hidden = true; if ($('aMethodRow')) $('aMethodRow').hidden = true; }
  if (window.edSrcChanged) edSrcChanged();
  $('aWingetLbl').textContent = editorSrc === 'store' ? 'Store product ID' : 'Winget ID';
  $('aWinget').placeholder = editorSrc === 'store' ? 'e.g. 9WZDNCRFJ3PZ' : 'e.g. 7zip.7zip';
  // The installer upload follows the choice (2.38.73: Winget with no ID yet still showed it after Its own installer).
  try { showPkgInfo(); } catch (e) { /* not set up yet, on load */ }
}
for (const b of document.querySelectorAll('.srcpick [data-src]')) b.addEventListener('click', () => {
  const was = editorSrc, now = b.dataset.src, f = srcFromField();
  const why = srcLockedWhy(now); if (why) { toast(why, true); return; }
  if (was !== now) srcSwap(was, now);
  editorSrc = now;
  // What doesn't fit the new choice goes (an own installer has no ID; a Winget ID isn't a Store ID).
  if (f && f !== now) { $('aWinget').value = ''; $('aWinget').dispatchEvent(new Event('input', { bubbles: true })); }
  // Its Winget (or Store) ID back, when this choice had one before (2.38.73).
  const back = srcStash[now];
  if (back && back.id && !$('aWinget').value.trim() && (isStoreId(back.id) ? 'store' : 'winget') === now) { $('aWinget').value = back.id; $('aWinget').dispatchEvent(new Event('input', { bubbles: true })); }
  showManagedState();
  // Managed updates, turned off by a Store or Microsoft 365 choice, come back with Winget or its own installer (2.38.73).
  if ((now === 'winget' || now === 'own') && srcStash.managed) { srcStash.managed = false; $('aManaged').checked = true; showManagedState(); }
  // Folded as it fits now - once the Winget ID is back (review 2.38.74: folded before, a restored winget rule showed open).
  if (was !== now && window.edFoldsReset) edFoldsReset(); if (now === 'office') { if (was !== now) { $('oChannel').focus(); officeFromIntune(); } } else if (now !== 'own' && was !== now) $('aWinget').focus();
  if (typeof updateReady === 'function') updateReady();
});
// 2.38.73: each "Installs from" keeps its own commands. Going from Winget to its own installer left the winget commands
// (and the detection made for winget) in an app that has no Winget ID any more; going back left setup.exe in a Winget
// app. They are put aside per choice and come back with it - a choice never used before starts empty (a Winget app's
// commands and detection are then made from its ID when it is sent).
let srcStash = {};
function srcSwap(was, now) {
  const set = (id, v) => { if ($(id).value !== v) { $(id).value = v; $(id).dispatchEvent(new Event('input', { bubbles: true })); } };
  const madeForWinget = $('xType').value === 'Script' && /\$AppToDetect = '/.test($('xScript').value);
  if ((now === 'store' || now === 'office') && $('aManaged').checked) srcStash.managed = true;
  srcStash[was] = { id: $('aWinget').value.trim(), install: $('mInstallCommand').value, uninstall: $('mUninstallCommand').value, wingetScript: madeForWinget ? $('xScript').value : '' };
  const back = srcStash[now] || { install: '', uninstall: '', wingetScript: '' };
  set('mInstallCommand', back.install); set('mUninstallCommand', back.uninstall);
  // The detection made for winget leaves with Winget, and comes back with it; a rule of its own stays.
  if (madeForWinget && now !== 'winget') { $('xType').value = ''; $('xScript').value = ''; }
  if (now === 'winget' && back.wingetScript && !$('xType').value) { $('xType').value = 'Script'; $('xScript').value = back.wingetScript; }
  showDetFields();
  deployTouched = true;
}
function showManagedState() {
  const f = srcFromField(); if (f) editorSrc = f; else if (!['winget', 'store', 'office'].includes(editorSrc)) editorSrc = 'own';
  showSrc();
  if (editorSrc === 'office') return;
  const has = !!$('aWinget').value.trim();
  appVerPick.hide(!has || isStoreId($('aWinget').value.trim()));
  $('aRuleBox').hidden = !$('aManaged').checked;
  // Updates itself (2.38.40): the other way to keep a Winget app current - offered while managed updates are off.
  const storeId = has && isStoreId($('aWinget').value.trim());
  // A Winget app says it under Install with (2.38.67) - the tick box itself is no longer shown.
  $('aSelfRow').hidden = true;
  $('aSelfHint').hidden = !(has && !storeId && $('aManaged').checked && editorSelfKnown);
  $('arAutoRow').hidden = has; $('arUrlRow').hidden = has;
  // "Winget package to watch" is for an app with its own installer - not beside a Winget ID box (2.38.61: a new Winget app showed both).
  $('aWatchRow').hidden = has || editorSrc !== 'own';
  $('aManaged').parentElement.title = has ? 'Install a fixed version (the App version) and release new versions ' + releaseRoute() + ' - Settings > Releases'
    : 'Release new versions of this package ' + releaseRoute() + '. Needs a detection rule that compares a version (MSI, or file/registry by version) - a release updates it to the new version.';
}
$('aWinget').addEventListener('input', showManagedState);
// The release rule as one line (2.31.0) - most apps follow Settings' rule; Change brings the fields out.
$('aRuleBox').querySelector('legend').after(el('div', { class: 'foldsum', id: 'arSum' }, el('span', { class: 'fstext' }),
  el('button', { type: 'button', class: 'btn', text: 'Change', 'aria-label': 'Change the release rule', onclick: () => { $('aRuleBox').classList.remove('folded'); $('arDays').focus(); } })));
function ruleSummary() {
  const v = id => $(id).value.trim() || $(id).placeholder, own = ['arDays', 'arFailed', 'arMin'].some(id => $(id).value.trim()), min = +v('arMin');
  const parts = [`${own ? "This app's own rule" : 'The rule from Settings'}: ${v('arDays')} days per ring, at most ${v('arFailed')} % failed, at least ${min} device${min === 1 ? '' : 's'}`];
  if (!$('aWinget').value.trim() && $('arAuto').checked) parts.push('releases a newer installer by itself');
  if ($('arDetected').value.trim()) parts.push(`on devices as "${$('arDetected').value.trim()}"`);
  $('arSum').querySelector('.fstext').textContent = parts.join(' · ');
}
function ruleFoldReset() { $('aRuleBox').classList.add('folded'); ruleSummary(); }
for (const id of ['arDays', 'arFailed', 'arMin', 'arUrl', 'arDetected', 'aWinget']) $(id).addEventListener('input', ruleSummary);
$('arAuto').addEventListener('change', ruleSummary);
// A field of the rule asked for (a required one left empty, a "go to the field" link): the rule comes out.
$('aRuleBox').addEventListener('invalid', () => $('aRuleBox').classList.remove('folded'), true);
$('aManaged').addEventListener('change', showManagedState);

// ---------------------------------------------------------------- Install with (Winget apps)
// Which form the commands are, and in plain words which version devices get.
let methodSeq = 0, methodTimer = null, editorInstaller = null, editorWingetOffers = '';
// An own-package app: which installer (and version) Package builds and Deploy uploads, next to the App version.
function showPkgInfo() {
  const box = $('aPkgInfo'), v = $('mAppVersion').value.trim(), i = editorInstaller, row = apps.find(a => a.name === editingName);
  // Not for Microsoft's own apps (nothing to package) - and only for an app with a name already saved.
  box.hidden = !!$('aWinget').value.trim() || !editingName || !!(row && row.msHint) || editorSrc !== 'own';
  if (box.hidden) return;
  // A script app runs powershell.exe -File <script>.ps1 - the .exe in it is PowerShell, not an installer (2.38.67).
  const script = /-File\s+\S*\.ps1\b/i.test($('mInstallCommand').value) || (/\.ps1\b/i.test($('mInstallCommand').value) && !/\.(msi|exe)\b/i.test($('mInstallCommand').value));
  // Managed and in Intune: a new installer is taken (2.38.42 - Release new version then sends it, pilot first) - only
  // not while a version is in pilot, which uses the folder.
  const managedLocked = !!(row && row.managed && row.appId && row.pilotVersion && i && i.found);
  // Upload: an installer or a .zip of its folder, or the folder itself (2.34.0) - works on the server too; drop it here as well.
  const acts = managedLocked ? el('span', { class: 'pkgacts muted', text: `${row && row.pilotVersion} is in pilot - promote or withdraw it before uploading a new installer.` })
    : el('span', { class: 'pkgacts' },
      el('button', { type: 'button', class: 'btn small' + (i && i.found ? '' : ' primary'), id: 'btnAppInstaller', text: i && i.found ? 'Upload another...' : 'Upload an installer or .zip...', title: 'An .msi or .exe, or a .zip of its folder - it goes into the app\'s packages folder', onclick: () => $('aInstallerFile').click() }),
      el('button', { type: 'button', class: 'btn small', id: 'btnAppFolder', text: 'Upload a folder...', title: 'A whole folder - the installer with its other files (transforms, config files); all of it goes into the package', onclick: () => $('aInstallerFolder').click() }),
      '');
  let text;
  // 2.62.3: a script app says so even with an .exe among its files (an MCPR folder for the clean-up) - that isn't its installer.
  if (script || !i || !i.found) {
    const lob = row && isLobMsi(row) ? "In Intune this is an MSI line-of-business app: Intune can't turn it into Win32 and never gives the .msi back - Send to Intune creates it as a Win32 app with its groups, then you retire the MSI app. " : '';
    text = script ? 'A script app - Package builds the files in its packages folder into the .intunewin that Send to Intune uploads.'
      : lob + 'No installer yet - upload the .msi or .exe (or its whole folder, or a .zip of it): what is still empty (the commands, the detection rule, the version) is filled in from it; Package then builds the .intunewin that Send to Intune uploads.';
  } else {
    const iv = i.version || '(no version in the file)';
    text = `Installer: ${i.file}, version ${iv} - Package builds its folder into the .intunewin that Send to Intune uploads. App version: ${v || '(none)'}.` +
      (i.version && v && i.version !== v ? ` They differ - a release of the new installer sets the App version (its Versions: Release), or correct it on Details.` : '');
  }
  box.replaceChildren(el('span', { text }), acts, pkgFilesView());
}
// The files in its packages folder (what goes into the package): each one's size, which is the setup file, delete one.
let pkgFiles = null, pkgFilesAll = false, pkgFilesFilter = '', pkgOpenDirs = new Set();
async function loadPkgFiles() {
  const name = editingName; pkgFiles = null; pkgFilesAll = false; pkgFilesFilter = ''; pkgOpenDirs = new Set();
  if (!name || $('aWinget').value.trim()) { showPkgInfo(); return; }
  const r = await api('/api/package-files', { name });
  if (editingName !== name) return;
  pkgFiles = r.ok ? r : null; showPkgInfo();
}
function pkgFilesView() {
  const r = pkgFiles; if (!r || !(r.files || []).length) return '';
  const setup = (editorInstaller && editorInstaller.found ? editorInstaller.file : '') || r.setupFile || '';
  // 2.38.74: when each file last changed - and what changed after the package was built (it isn't in Intune's package
  // until Build package), and names only capitals tell apart (Windows sees one file).
  const builtAt = r.package && r.package.modified ? Date.parse(r.package.modified) : 0;
  const lower = new Map(); for (const f of r.files) { const k = f.path.toLowerCase(); lower.set(k, (lower.get(k) || 0) + 1); }
  const newer = f => builtAt && f.modified && Date.parse(f.modified) > builtAt + 2000;
  // The setup file marked once (2.38.85): its exact name, else the one that differs only in capitals.
  const setupPath = (r.files.find(f => f.path === setup) || r.files.find(f => setup && f.path.toLowerCase() === setup.toLowerCase()) || {}).path;
  const changedN = r.files.filter(newer).length;
  // 2.62.3: a script app runs its script - a tool's .exe in a folder of it (MCPR) isn't offered as its setup file.
  const scriptApp = /-File\s+\S*\.ps1\b/i.test($('mInstallCommand').value);
  // The folder part of a path quieter than the file's name.
  const pathElFull = p => { const i = Math.max(p.lastIndexOf('\\'), p.lastIndexOf('/')); return el('span', { class: 'pfpath mono', title: p }, i >= 0 ? el('span', { class: 'pfdir', text: p.slice(0, i + 1) }) : '', el('span', { class: 'pfname', text: p.slice(i + 1) })); };
  // 2.62.3: in the folder view a file shows its own name, indented under its folder; filtered, its whole path.
  const pathEl = (p, depth) => { if (depth == null) return pathElFull(p); const i = Math.max(p.lastIndexOf('\\'), p.lastIndexOf('/')); const n = el('span', { class: 'pfpath mono', title: p }, el('span', { class: 'pfleaf', text: p.slice(i + 1) })); n.style.paddingLeft = `${depth * 18 + 18}px`; return n; };
  const row = (f, depth) => el('li', { class: newer(f) ? 'pfnew' : '' }, pathEl(f.path, depth),
    lower.get(f.path.toLowerCase()) > 1 ? el('span', { class: 'pill warn', text: 'Same name', title: 'Another file here has this name in other capitals - on Windows they are one file, and the package holds only one of them. Delete the one the commands don\'t run.' })
      : newer(f) ? el('span', { class: 'pill info', text: 'Not built yet', title: 'Changed after the package was built - Build package (and Send or Replace package) takes it into Intune' }) : el('span'),
    el('span', { class: 'muted', text: fmtMB(f.size) }),
    el('span', { class: 'muted pfwhen', text: f.modified ? fmtWhen(f.modified) : '', title: f.modified ? `Last changed ${new Date(f.modified).toLocaleString()}` : '' }),
    f.path === setupPath ? el('span', { class: 'pill ok', text: 'Setup', title: 'The setup file Package uses' })
      // Not the uninstall script (2.38.0): it was offered as a setup file too.
      : /\.(msi|exe|ps1)$/i.test(f.path) && !/(^|[\\/])uninstall\.ps1$/i.test(f.path) && !(scriptApp && /[\\/]/.test(f.path)) ? el('button', { type: 'button', class: 'linkish', text: 'Use as setup', title: 'Package uses this file as the setup file', onclick: () => setPkgSetup(f.path) }) : el('span'),
    // 2.38.17: scripts and the text files a setup reads (directly in the folder) open in the code editor.
    !/[\\/]/.test(f.path) && /\.(ps1|cfg|ini|xml|txt|cmd|bat|inf|iss|json|reg|config)$/i.test(f.path) && f.size <= 262144
      ? el('button', { type: 'button', class: 'linkish', text: 'Open', title: `Show and edit ${f.path} in the code editor`, onclick: () => openScriptEditor({ name: editingName, file: f.path }) }) : el('span'),
    el('button', { type: 'button', class: 'bx', text: '×', title: `Delete ${f.path} from the packages folder`, 'aria-label': `Delete ${f.path}`, onclick: () => deletePkgFile(f.path) }));
  const f = pkgFilesFilter.trim().toLowerCase(), list = f ? r.files.filter(x => x.path.toLowerCase().includes(f)) : r.files;
  // 2.62.3: folders as folders - each one a line to open, with its files, size and a delete for the whole folder.
  const tree = { path: '', dirs: new Map(), files: [] };
  for (const x of r.files) {
    const parts = x.path.split(/[\\/]/); let n = tree;
    for (const part of parts.slice(0, -1)) { if (!n.dirs.has(part)) n.dirs.set(part, { name: part, path: (n.path ? n.path + '\\' : '') + part, dirs: new Map(), files: [] }); n = n.dirs.get(part); }
    n.files.push(x);
  }
  const stats = n => { let c = n.files.length, sz = n.files.reduce((a, x) => a + (x.size || 0), 0), nw = n.files.some(newer); for (const d of n.dirs.values()) { const t = stats(d); c += t.c; sz += t.sz; nw = nw || t.nw; } return { c, sz, nw }; };
  const dirRow = (dd, depth) => {
    const t = stats(dd), open = pkgOpenDirs.has(dd.path);
    const b = el('button', { type: 'button', class: 'pfdirbtn mono', 'aria-expanded': String(open), title: open ? `Close ${dd.path}` : `Open ${dd.path}`,
      onclick: () => { if (open) pkgOpenDirs.delete(dd.path); else pkgOpenDirs.add(dd.path); showPkgInfo(); } }, el('span', { class: 'pfcaret', text: open ? '▾' : '▸' }), el('span', { class: 'pfleaf', text: dd.name + '\\' }));
    b.style.paddingLeft = `${depth * 18}px`;
    return el('li', { class: 'pfdirrow' }, b,
      t.nw ? el('span', { class: 'pill info', text: 'Not built yet', title: 'Files in it changed after the package was built' }) : el('span'),
      el('span', { class: 'muted', text: fmtMB(t.sz) }), el('span', { class: 'muted pfwhen', text: `${t.c} file${t.c === 1 ? '' : 's'}` }), el('span'), el('span'),
      el('button', { type: 'button', class: 'bx', text: '×', title: `Delete the folder ${dd.path} (${t.c} files) from the packages folder`, 'aria-label': `Delete the folder ${dd.path}`, onclick: () => deletePkgFolder(dd.path, t.c) }));
  };
  const byName = (a, b) => a.name.localeCompare(b.name, undefined, { sensitivity: 'base' });
  const nodeRows = (n, depth) => [...[...n.dirs.values()].sort(byName).flatMap(dd => [dirRow(dd, depth), ...(pkgOpenDirs.has(dd.path) ? nodeRows(dd, depth + 1) : [])]), ...n.files.map(x => row(x, depth))];
  const treeRows = f ? null : nodeRows(tree, 0);
  const shown = f ? list : (pkgFilesAll ? treeRows : treeRows.slice(0, 100)), total = f ? list.length : treeRows.length;
  const d = el('details', { class: 'pkgfiles' }, el('summary', { text: `Files in its packages folder - ${r.files.length}, ${fmtMB(r.total)}${r.package ? ` · package built ${fmtWhen(r.package.modified)}` : ' · no package built yet'}${changedN ? ` · ${changedN} changed after` : ''}` }),
    el('ul', {}, el('li', { class: 'pfhead', 'aria-hidden': 'true' }, el('span', { text: 'Name' }), el('span'), el('span', { text: 'Size' }), el('span', { text: 'Changed' }), el('span'), el('span'), el('span')),
      ...(f ? shown.map(x => row(x)) : shown)), shown.length < total ? el('p', { class: 'muted' }, `${total - shown.length} more lines - `,
        el('button', { type: 'button', class: 'linkish', text: 'show all', onclick: () => { pkgFilesAll = true; showPkgInfo(); } })) : '');
  // 2.62.3: many files (a tool's folder): a filter by name, and all of them on request instead of "... and 200 more".
  if (r.files.length > 40) {
    const q = el('input', { type: 'search', class: 'pkgfilter', placeholder: 'Filter files...', value: pkgFilesFilter, 'aria-label': 'Filter the files by name',
      oninput: () => { pkgFilesFilter = q.value; const pos = q.selectionStart; showPkgInfo(); const n = document.querySelector('.pkgfiles .pkgfilter'); if (n) { n.focus(); try { n.setSelectionRange(pos, pos); } catch (e) { } } } });
    d.querySelector('summary').after(q);
  }
  d.open = !!pkgFilesOpen; d.addEventListener('toggle', () => { pkgFilesOpen = d.open; });
  return d;
}
let pkgFilesOpen = false;
async function refreshPkg(name) {
  const g = await api('/api/app-get', { name });
  if (g.ok && editingName === name) editorInstaller = g.installer || null;
  await loadPkgFiles();
}
async function deletePkgFile(path) {
  const name = editingName;
  if (!(await ask(`Delete ${path} from the packages folder?\n\nIt is left out of the next package. Backups don't keep package files - this can't be undone.`, { ok: 'Delete', danger: true }))) return;
  const r = await api('/api/package-file-delete', { name, path });
  if (!r.ok) { toast(r.error, true); return; }
  toast(`${path} deleted.`); refreshPkg(name);
}
async function deletePkgFolder(path, n) {
  const name = editingName;
  if (!(await ask(`Delete the folder ${path} with its ${n} file${n === 1 ? '' : 's'} from the packages folder?\n\nThey are left out of the next package. Backups don't keep package files - this can't be undone.`, { ok: 'Delete folder', danger: true }))) return;
  const r = await api('/api/package-file-delete', { name, path, folder: true });
  if (!r.ok) { toast(r.error, true); return; }
  pkgOpenDirs.delete(path); toast(`${path}\\ deleted (${r.deleted} files).`); refreshPkg(name);
}
async function setPkgSetup(path) {
  const name = editingName, r = await api('/api/package-setup', { name, path });
  if (!r.ok) { toast(r.error, true); return; }
  toast(`${path} is the setup file now - Package builds with it; check the install command on Install.`); refreshPkg(name);
}
// An installer, a .zip or a folder for the app open in the editor (2.33.0, folders 2.34.0): uploaded, then the
// review - its files, the setup file, replace or add to what is there - then into its packages folder.
const installerFile = el('input', { type: 'file', id: 'aInstallerFile', multiple: true, hidden: true, 'aria-label': 'Installer, .zip or files to upload' });
const installerFolder = el('input', { type: 'file', id: 'aInstallerFolder', webkitdirectory: true, multiple: true, hidden: true, 'aria-label': 'Folder to upload' });
document.body.append(installerFile, installerFolder);
installerFile.addEventListener('change', () => { const p = pickFromFiles([...installerFile.files]); installerFile.value = ''; if (p) editorUpload(p); });
installerFolder.addEventListener('change', () => { const p = pickFromFolderInput(installerFolder); installerFolder.value = ''; if (p) editorUpload(p); });
for (const ev of ['dragenter', 'dragover']) $('aPkgInfo').addEventListener(ev, e => { if ([...(e.dataTransfer.items || [])].some(i => i.kind === 'file')) { e.preventDefault(); e.stopPropagation(); $('aPkgInfo').classList.add('over'); } });
for (const ev of ['dragleave', 'drop']) $('aPkgInfo').addEventListener(ev, () => $('aPkgInfo').classList.remove('over'));
$('aPkgInfo').addEventListener('drop', async e => { e.preventDefault(); e.stopPropagation(); const p = await pickFromDrop(e.dataTransfer); if (p) editorUpload(p); });
async function editorUpload(pick) {
  const name = editingName, box = $('aPkgInfo');
  if (!name) return;
  // 2.38.19: an app that has its package already takes any file (login.xml, a .cfg next to the setup) - it goes in as a
  // file of the folder, never as a new installer; the setup file stays as it is.
  if (pick && pick.file && !/\.(msi|exe|zip)$/i.test(pick.file.name)) pick = { folderName: pick.file.name.replace(/\.[^.]+$/, ''), files: [{ file: pick.file, path: pick.file.name }], extraOnly: true };
  if (!isPickable(pick)) { toast('Choose an .msi or .exe installer, a .zip of its folder, the folder itself - or several files at once.', true); return; }
  if (editorState() !== editorSnapshot) { toast('Save your changes first - the upload fills in what the saved app still lacks.', true); return; }
  const say = t => { for (const b of box.querySelectorAll('button')) b.disabled = true; box.firstChild.textContent = t; };
  const f = await uploadPick(pick, say);
  if (!$('dlgApp').open || editingName !== name) { if (f.uploadId) api('/api/upload-cancel', { uploadId: f.uploadId }); return; }
  if (!f.ok) { toast(f.error, true); showPkgInfo(); return; }
  const have = (pkgFiles && pkgFiles.files.length) || 0;
  const choice = await pkgUploadReview(f, have);
  if (!choice) { api('/api/upload-cancel', { uploadId: f.uploadId }); showPkgInfo(); return; }
  const r = await api('/api/app-installer', { name, uploadId: f.uploadId, mode: choice.mode, ...(choice.subfolder != null ? { subfolder: choice.subfolder } : {}) });
  if (!r.ok) { toast(r.error, true); api('/api/upload-cancel', { uploadId: f.uploadId }); showPkgInfo(); return; }
  if (!$('dlgApp').open || editingName !== name) return;
  const what = `${f.folder ? `${nWord(r.files, 'file')} from ${r.fileName}` : r.fileName} in its packages folder${r.filled.length ? ' - filled in ' + r.filled.join(', ') : ''}.`;
  // Managed and in Intune (2.38.42): the new installer goes out as a release - pilot first - not by Package and Send.
  if (r.release) toast(`${what} Release new version builds and sends it.`, false, [{ label: 'Release new version', run: () => { $('dlgApp').close(); openRelease(name); } }]);
  // In Intune (2.80.25): built and sent in one go offered first - built only, the new installer waited for a send.
  else if ((apps.find(x => x.name === name) || {}).hasAppId) toast(`${what} Build and send puts it in Intune.`, false, [{ label: 'Build and send', run: () => { $('dlgApp').close(); buildSendNamed(name); } }, { label: 'Package only', run: () => { $('dlgApp').close(); buildAdded(name); } }]);
  else toast(`${what} Package builds it next.`, false, [{ label: 'Package now', run: () => { $('dlgApp').close(); buildAdded(name); } }]);
  await loadApps(); $('dlgApp').close(); openEditor(name);
}
// The review of an upload for an app: what came, which file is the setup file (a folder), replace or add (files there already).
function pkgUploadReview(f, have) {
  return new Promise(resolve => {
    const dlg = $('dlgPkgUp');
    $('puFacts').textContent = f.folder ? `${f.fileName}: ${f.fileCount} file${f.fileCount === 1 ? '' : 's'}, ${fmtMB(f.size)} - all of them go into its packages folder and into its package.` : `${f.fileName}, ${fmtMB(f.size)}.`;
    // Files added next to the setup (no installer among them): no setup file to choose - the one there stays.
    $('puSetupRow').hidden = !f.folder || !(f.candidates || []).length;
    const fill = x => {
      if (f.folder) { $('puSetup').replaceChildren(el('option', { value: '', text: '(none - I write the commands)' }), ...(x.candidates || []).map(c => el('option', { value: c, text: c }))); $('puSetup').value = x.setup || ''; }
      const extra = f.folder && !(x.candidates || []).length && have > 0;
      $('puWill').textContent = extra ? 'They go next to what is there - the setup file, the commands and the detection rule stay as they are.'
        : x.installCommand ? `Install command (when it has none yet): ${x.installCommand}` : 'No install command is proposed - write it in the editor (Install).';
      $('puNotes').replaceChildren(...(extra ? [] : (x.notes || [])).map(n => el('li', { text: n })));
    };
    fill(f);
    $('puSetup').onchange = async () => { const r = await api('/api/upload-setup', { uploadId: f.uploadId, setup: $('puSetup').value }); if (r.ok) fill(r); else toast(r.error, true); };
    $('puModeRow').hidden = !have;
    // 2.62.3: a .zip or a folder - straight into the packages folder, or into a folder of its own (a script app's
    // tool, an MCPR folder, goes beside its scripts). A script app starts with its own folder, any other app straight in.
    const script = /-File\s+\S*\.ps1\b/i.test($('mInstallCommand').value);
    $('puWhereRow').hidden = !f.folder;
    $('puSub').value = f.folderName || '';
    $('puWhereSub').checked = !!(f.folder && script && f.folderName); $('puWhereRoot').checked = !$('puWhereSub').checked;
    $('puSub').oninput = () => { $('puWhereSub').checked = true; };
    $('puReplaceText').textContent = `Replace the ${have} file${have === 1 ? '' : 's'} there`;
    $('puAdd').checked = true;
    const done = v => { dlg.onclose = null; if (dlg.open) dlg.close(); resolve(v); };
    $('puGo').onclick = () => {
      const sub = f.folder && $('puWhereSub').checked ? $('puSub').value.trim() : '';
      if (f.folder && $('puWhereSub').checked && !sub) { toast('Name the folder - or put the files straight into the packages folder.', true); $('puSub').focus(); return; }
      done({ mode: have ? ($('puReplace').checked ? 'replace' : 'add') : '', subfolder: f.folder ? sub : null });
    };
    $('puCancel').onclick = () => done(null);
    dlg.onclose = () => done(null);
    dlg.showModal(); $('puGo').focus();
  });
}
const methodBody = extra => ({ wingetId: $('aWinget').value.trim(), context: $('xContext').value, version: $('mAppVersion').value.trim(), install: $('mInstallCommand').value, uninstall: $('mUninstallCommand').value, ...extra });
function methodText(m, pinned) {
  const v = $('mAppVersion').value.trim(), w = editorWingetOffers, now = w ? ` Winget has ${w} now (last check).` : '';
  if (m === 'Managed') return !v ? "Installs the App version with winget - but there's no App version yet: set the App version below before sending it."
    : `Installs exactly ${pinned || v} (the App version), with winget. Newer versions reach devices only when you release them, ${releaseRoute()}.` + (w && w !== v ? ` Winget has ${w} now - release it on Updates.` : '');
  if (m === 'WAU') return "Still installs through Winget-AutoUpdate, which this catalog no longer uses. Choose Managed updates (or the winget command) - Home switches all such apps at once.";
  if (m === 'Winget') return 'Installs whatever version winget has at that moment - nothing is pinned. Nothing updates it afterwards.' + now;
  if (m === 'Self') return "Installs winget's newest - the app then keeps itself up to date on the devices (browsers, meeting apps). Nothing is pinned, nothing is released here." + now;
  return 'The install command was edited by hand, so it is left as it is - check it for which version it installs. Choosing a method here replaces it.';
}
async function refreshMethod() {
  showPkgInfo();
  const id = $('aWinget').value.trim(), row = $('aMethodRow');
  // Store apps (12-character IDs) are Intune's own Store type - no commands.
  row.hidden = !id || /^[0-9A-Z]{12}$/.test(id);
  if (row.hidden) return;
  const seq = ++methodSeq, r = await api('/api/winget-commands', methodBody());
  if (seq !== methodSeq || !r.ok) return;
  // No commands yet (a Winget app not sent yet - they are made when it is sent): the method it will get, not "edited by hand" (2.38.67).
  let m = r.current || ($('mInstallCommand').value.trim() ? 'Custom' : 'Winget');
  // Managed ticked: Save pins the commands to the App version, whatever they are now.
  if ($('aManaged').checked) m = 'Managed'; else if (m === 'Managed') m = 'Custom';
  // Updates itself (2.38.67): one of the choices here, not a tick box of its own beside them.
  if (m === 'Winget' && $('aSelfUpd').checked) m = 'Self';
  $('aMethod').value = m;
  // What the hidden managed-updates line said (a version in pilot, superseded ones) - under the choice now (2.38.67).
  const rel = $('aManagedNote').textContent.replace(/^- /, '').replace(/ - /g, '; ');
  $('aMethodInfo').textContent = methodText(m, r.pinned) + (m === 'Managed' && rel ? ` Now: ${rel}.` : '');
  if (r.current === 'Managed' || r.current === 'Winget') genFor = { id, method: r.current };
}
// The Winget ID the commands were generated for (and how): a new ID writes them again for it - unless they were
// edited by hand since, then they stay as typed (and the blocks show them as the app's own).
let genFor = null;
$('dlgApp').addEventListener('close', () => { genFor = null; });
$('aWinget').addEventListener('change', async () => {
  const id = $('aWinget').value.trim(), g = genFor;
  if (!g || !id || id === g.id || isStoreId(id)) return;
  const was = await api('/api/winget-commands', methodBody({ wingetId: g.id }));
  if (!was.ok || was.current !== g.method || $('aWinget').value.trim() !== id) return;
  const r = await api('/api/winget-commands', methodBody({ method: g.method }));
  if (!r.ok || $('aWinget').value.trim() !== id) return;
  for (const [f, v] of [['mInstallCommand', r.install], ['mUninstallCommand', r.uninstall]]) { $(f).value = v; $(f).dispatchEvent(new Event('input', { bubbles: true })); }
  // Generated for this ID now (2.38.3) - at once, not only when the refresh 300 ms later says so: a second change in
  // between (back to the first ID) found "the same ID" and left the commands on the one in between.
  genFor = { ...g, id };
  refreshMethod();
});
const methodSoon = () => { clearTimeout(methodTimer); methodTimer = setTimeout(refreshMethod, 300); };
for (const id of ['aWinget', 'mAppVersion', 'mInstallCommand', 'mUninstallCommand']) $(id).addEventListener('input', methodSoon);
$('xContext').addEventListener('change', methodSoon);
$('aManaged').addEventListener('change', methodSoon);
$('aMethod').addEventListener('change', () => applyMethod());
// Install for decides --scope machine: generated commands are written again for it (own ones are left as typed).
$('xContext').addEventListener('change', () => { if (!$('aMethodRow').hidden && ['Managed', 'Winget', 'Self'].includes($('aMethod').value)) applyMethod(); });
async function applyMethod() {
  // "Updates itself" installs with the winget command too - and says the app keeps itself current.
  const choice = $('aMethod').value, m = choice === 'Self' ? 'Winget' : choice, before = await api('/api/winget-commands', methodBody());
  if (before.ok && !before.current && $('mInstallCommand').value.trim() && !(await ask('Replace the install and uninstall commands?\n\nThey were edited by hand - choosing a method writes the generated ones instead.', { ok: 'Replace' }))) { refreshMethod(); return; }
  // The extra winget options in the commands stay (the server reads them back from the install command).
  const r = await api('/api/winget-commands', methodBody({ method: m }));
  if (!r.ok) { toast(r.error, true); refreshMethod(); return; }
  $('aManaged').checked = m === 'Managed'; $('aSelfUpd').checked = choice === 'Self'; methodTouched = true; showManagedState();
  for (const [id, v] of [['mInstallCommand', r.install], ['mUninstallCommand', r.uninstall]]) { $(id).value = v; $(id).dispatchEvent(new Event('input', { bubbles: true })); }
  refreshMethod();
}

// ---------------------------------------------------------------- unsaved changes (editor)
// Escape or Cancel with changes asks first; saving or removing closes it without asking.
let editorSnapshot = '';
const editorState = () => [...$('appForm').querySelectorAll('input, textarea, select')].filter(e => e.id !== 'aMethod' && !e.closest('.blockbar')).map(e => e.type === 'checkbox' ? e.checked : e.value).join('\u0001') + '\u0001' + iconChange +
  // A block typed in but not written into the commands yet counts as a change too.
  '\u0001' + [...document.querySelectorAll('#dlgApp .blockbar input')].filter(i => i.value !== i.defaultValue).length + '\u0001' + editorSrc;
async function closeEditorAsking() {
  if (editorState() !== editorSnapshot && !(await ask(`Discard your changes to ${editingName || 'the new app'}?\n\nNothing you changed in this dialog is saved.`, { ok: 'Discard', danger: true }))) return;
  $('dlgApp').close();
}
$('dlgApp').addEventListener('cancel', e => { e.preventDefault(); if (!$('dlgAsk').open) closeEditorAsking(); });
$('btnAppCancel').addEventListener('click', closeEditorAsking);
// From the editor to the app's page (2.51.2) - asked first when something here isn't saved.
$('btnEdAppPage').addEventListener('click', async () => {
  const n = editingName; if (!n) return;
  if (editorState() !== editorSnapshot && !(await ask(`Discard your changes to ${n}?\n\nNothing you changed in this dialog is saved.`, { ok: 'Discard', danger: true }))) return;
  $('dlgApp').close(); openAppPage(n, 'overview');
});

// ---------------------------------------------------------------- the app's icon (editor)
let editorIcon = null, iconChange = 'keep';
function setEditorIcon(icon, change) {
  editorIcon = icon; iconChange = change;
  $('aIcon').hidden = !icon; $('aIconNone').hidden = !!icon;
  if (icon) $('aIcon').src = `data:${icon.type};base64,${icon.value}`; else $('aIcon').removeAttribute('src');
  setEnabled($('btnIconRemove'), !!icon, 'This app has no icon in the catalog.');
  if (window.edMarkTabs) edMarkTabs();
  setEnabled($('btnIconIntune'), !!editingName && !!$('aAppId').value.trim() && !!(state && state.configured), !editingName ? 'Save the app first.' : 'Only for an app that is in Intune (with an App ID) and a connection.');
}
// A picked image: anything larger than 512 px is scaled down (PNG), so the file stays small; at most 750 KB.
function readIconFile(f) {
  return new Promise((resolve, reject) => {
    if (!/^image\/(png|jpeg)$/.test(f.type)) { reject(new Error('Choose a PNG or JPEG image.')); return; }
    const reader = new FileReader();
    reader.onerror = () => reject(new Error('The file could not be read.'));
    reader.onload = () => {
      const img = new Image();
      img.onerror = () => reject(new Error('That is not an image the browser can read.'));
      img.onload = () => {
        let url = reader.result, type = f.type;
        if (img.width > 512 || img.height > 512) {
          const k = 512 / Math.max(img.width, img.height), c = document.createElement('canvas');
          c.width = Math.round(img.width * k); c.height = Math.round(img.height * k);
          c.getContext('2d').drawImage(img, 0, 0, c.width, c.height);
          url = c.toDataURL('image/png'); type = 'image/png';
        }
        const value = url.slice(url.indexOf(',') + 1);
        if (value.length * 3 / 4 > 750000) { reject(new Error('The image is larger than 750 KB - use a smaller one.')); return; }
        resolve({ type, value });
      };
      img.src = reader.result;
    };
    reader.readAsDataURL(f);
  });
}
$('btnIconPick').addEventListener('click', () => $('aIconFile').click());
$('aIconFile').addEventListener('change', async () => {
  const f = $('aIconFile').files[0]; $('aIconFile').value = '';
  if (!f) return;
  try { setEditorIcon(await readIconFile(f), 'set'); } catch (e) { toast(e.message, true); }
});
$('btnIconIntune').addEventListener('click', async () => {
  const mine = editorOpened, r = await api('/api/app-icon-intune', { name: editingName });
  if (mine !== editorOpened) return;
  if (!r.ok) { toast(r.error, true); return; }
  setEditorIcon(r.icon, 'set'); toast('Took the icon from Intune - Save keeps it.');
});
$('btnIconRemove').addEventListener('click', () => setEditorIcon(null, 'remove'));
// One button for the icon (2.80.55): the icon itself (or ? for none) with a menu - Choose image..., from Intune, find
// one, remove - a real menu: what can't be done yet says why right in it (a drop-down hid that in a tooltip).
{
  const b = foldIntoMenu(['btnIconPick', 'btnIconIntune', 'btnIconFind', 'btnIconRemove'], { id: 'aIconMore', cls: 'iconpick', left: true, text: 'Change \u25BE', title: 'Choose an image, take the icon from Intune, find one, or remove it' });
  if (b) { b.prepend($('aIcon'), $('aIconNone')); b.setAttribute('aria-label', 'Icon - change it'); }
}

// ---------------------------------------------------------------- supersedence (editor, Deploy settings)
let editorIntuneApps = [];
function supRow(s = { appId: '', name: '', type: 'update' }) {
  const known = editorIntuneApps.some(a => a.appId.toLowerCase() === (s.appId || '').toLowerCase());
  const sel = el('select', { 'aria-label': 'The app this one supersedes', 'data-sup': '' },
    el('option', { value: '', text: 'Choose an app...' }),
    ...editorIntuneApps.map(a => el('option', { value: a.appId, text: a.name })),
    s.appId && !known ? el('option', { value: s.appId, text: `${s.name || s.appId} (${intuneIds && !intuneIds.has(s.appId.toLowerCase()) ? 'not in this tenant' : 'by App ID'})` }) : '',
    el('option', { value: '__other', text: 'Another app in Intune - type its App ID...' }));
  sel.value = s.appId ? (known ? editorIntuneApps.find(a => a.appId.toLowerCase() === s.appId.toLowerCase()).appId : s.appId) : '';
  const other = el('input', { placeholder: 'App ID (GUID) from Intune', 'aria-label': 'App ID of the superseded app', class: 'mono', hidden: true, 'data-supid': '' });
  sel.addEventListener('change', () => { other.hidden = sel.value !== '__other'; if (!other.hidden) other.focus(); });
  const type = el('select', { 'aria-label': 'What happens to the old app', 'data-suptype': '', title: 'Update: devices with the old app get this one. Replace: the old app is uninstalled first.' },
    el('option', { value: 'update', text: 'Update it' }), el('option', { value: 'replace', text: 'Replace it (uninstall the old one)' }));
  type.value = s.type === 'replace' ? 'replace' : 'update';
  const rm = el('button', { type: 'button', class: 'btn small', text: 'Remove', title: 'This app no longer supersedes it' });
  const row = el('div', { class: 'suprow' }, sel, other, type, rm);
  row.dataset.name = s.name || '';
  rm.addEventListener('click', () => { row.remove(); deployTouched = true; showSupState(); });
  return row;
}
function showSupState() {
  const on = $('xSupSet').checked;
  $('xSup').hidden = !on;
  setEnabled($('btnSupAdd'), on && $('xSup').children.length < 10, on ? 'Intune allows at most 10.' : 'Tick "Set supersedence from the catalog" first.');
  if (on && !$('xSup').children.length) $('xSup').replaceChildren(el('p', { class: 'muted', text: 'Supersedes nothing - saving clears what Intune has. Add an app, or untick to leave Intune\'s alone.' }));
}
$('xSupSet').addEventListener('change', showSupState);
$('btnSupAdd').addEventListener('click', () => {
  const p = $('xSup').querySelector('p'); if (p) p.remove();
  const r = supRow(); $('xSup').append(r); r.querySelector('select').focus(); deployTouched = true; showSupState();
});
function readSupersedence() {
  return [...$('xSup').querySelectorAll('.suprow')].map(r => {
    const sel = r.querySelector('[data-sup]'), id = sel.value === '__other' ? r.querySelector('[data-supid]').value.trim() : sel.value;
    const name = sel.value === '__other' ? '' : (editorIntuneApps.find(a => a.appId === sel.value) || {}).name || r.dataset.name;
    return { appId: id, name, type: r.querySelector('[data-suptype]').value };
  }).filter(s => s.appId);
}
let editingVersion = '';
// 2.80.86: counted up each time the editor is opened - an answer asked for before belongs to another app (or a form since left).
let editorOpened = 0;
async function openEditor(name) {
  // A minimised editor comes back as it was (2.38.23: its "Installs from" too - reset first, Microsoft 365 was lost on Save).
  if (wcResume('dlgApp')) return;
  const mine = ++editorOpened;
  appVerPick.reset(); editorSrc = name ? 'own' : 'winget';   // a new app starts on Winget (most are)
  srcStash = {};
  editingName = name || ''; editingVersion = '';
  $('btnStdGroupsOff').hidden = !((apps.find(x => x.name === name) || {}).stdAssigned || []).length;   // 2.80.41
  // 2.59.0: an app in Intune - what is changed here usually goes there too: Save and send is the main button (Save still
  // saves only, and Ctrl+S too); a new app or one not sent yet keeps Save.
  { const inIntune = !!(name && (apps.find(a => a.name === name) || {}).hasAppId);
    $('btnSaveSendApp').classList.toggle('primary', inIntune); $('btnSaveApp').classList.toggle('primary', !inIntune);
    // 2.80.55: the main one last, as in every dialog - Cancel, Save, Save and send (a new app: Cancel, Save and send, Save).
    const main = inIntune ? $('btnSaveSendApp') : $('btnSaveApp'); (inIntune ? $('btnSaveApp') : $('btnSaveSendApp')).after(main); }
  if (name) {
    const r = await api('/api/app-get', { name });
    if (mine !== editorOpened) return;
    if (!r.ok) { toast(r.error, true); return; }
    editorApps = r.appNames || []; editorMinOs = r.minOsChoices || []; editorIntuneApps = r.intuneApps || [];
    editingVersion = r.version || '';
    editorInstaller = r.installer || null; editorWingetOffers = r.wingetOffers || '';
    setTimeout(loadPkgFiles, 0);
    if (r.app.office && !r.app.wingetId) editorSrc = 'office';
    fillOffice(r.app.office);
    fillEditor(r.app);
    $('knownGroups').textContent = r.knownGroups.length ? 'Groups used in this catalog: ' + r.knownGroups.join(', ') : '';
    $('appTitle').textContent = 'Edit ' + name;
    $('btnEdAppPage').hidden = false;
  } else {
    editorInstaller = null; editorWingetOffers = ''; fillOffice(null);
    editorApps = apps.map(a => a.name); editorMinOs = (prefs && prefs.minOsChoices) || [];
    editorIntuneApps = apps.filter(a => a.hasAppId).map(a => ({ name: a.name, appId: a.appId }));
    // A new app starts with the default profile's groups (Settings > Apps & defaults).
    const dp = defaultProfile();
    fillEditor({ ...(dp ? { requiredFor: dp.required, availableFor: dp.available, excludeFor: dp.exclude } : {}), hasMetadata: false, managedUpdates: !!(prefs && prefs.defaults && prefs.defaults.wingetInstallMethod === 'Managed'), deploy: prefs && prefs.defaults ? { ...prefs.defaults, detection: { type: '' }, dependencies: prefs.defaults.defaultDependencyAppNames || [] } : null });
    $('knownGroups').textContent = '';
    $('appTitle').textContent = 'Add an app';
    $('btnEdAppPage').hidden = true;
  }
  $('btnRemoveApp').hidden = !name;
  $('btnAppHistory').hidden = !name;
  $('btnAppMore').hidden = !name;
  // What it is when opened: an app in Intune keeps its kind (srcAllowed).
  editorSrcAtOpen = editorSrc; showSrc();
  $('dlgApp').showModal();
  if (typeof fillBtnSync === 'function') fillBtnSync();
  editorSnapshot = editorState();
  if (window.edBaseline) edBaseline();
  $('aName').focus();
}
// Assignment filters: the tenant's, loaded once when the box is first used.
let filtersLoaded = false;
$('aFilter').addEventListener('focus', async () => {
  if (filtersLoaded) return; filtersLoaded = true;
  const r = await api('/api/filters');
  const list = (r.ok && r.filters) || [];
  $('filterList').replaceChildren(...list.map(f => el('option', { value: f.name, text: `${f.platform === 'windows10AndLater' ? 'Windows' : f.platform}${f.rule ? ' - ' + f.rule.slice(0, 80) : ''}` })));
  if (r.note) $('filterNote').textContent = r.note; else if (!list.length) $('filterNote').textContent = 'No assignment filters in Intune yet (Tenant administration > Filters).';
});
$('btnAddApp').addEventListener('click', () => openAdd());
$('btnEditApp').addEventListener('click', () => { if (selected.size === 1) openEditor([...selected][0]); });
$('appForm').addEventListener('submit', e => { e.preventDefault(); saveAppForm(); });
// Save and send (2.54.0): the form's own checks first, as Save.
$('btnSaveSendApp').addEventListener('click', () => { if ($('appForm').reportValidity()) saveAppForm({ send: true }); });
// The editor's save (2.38.131: also from Standard groups) - the saved name, or '' when it wasn't saved. quiet: no "Intune still has..." toast.
// The save just made, undone: the newest kept copy is the app as it was before it.
async function undoAppSave(name) {
  const b = await api('/api/app-backups', { name });
  // Only the newest copy, the one this save kept (made in the last minutes) - never an older one: that would undo an
  // earlier save too (2.39.0 sweep).
  const last = b.ok ? (b.backups || [])[0] : null;
  if (!last || !last.verified || Date.now() - new Date(last.at).getTime() > 15 * 60000) { toast('No copy of it from before this save was kept - History in the editor has what there is.', true); return; }
  const before = (apps.find(x => x.name === name) || {}).version || '';
  const x = await api('/api/app-restore', { name, id: last.id });
  if (!x.ok) { toast(x.error, true); return; }
  await loadApps();
  // Its version back: a script app's package scripts follow it too (the restore puts back only the catalog's file).
  const now = apps.find(y => y.name === (x.name || name));
  if (now && !now.wingetId && now.version && now.version !== before) {
    const q = await api('/api/app-quick', { name: now.name, field: 'appVersion', value: now.version });
    if (q.ok && (q.scripts || []).length) { toast(`${name}: the save was undone - ${q.scripts.join(', ')} ${q.scripts.length === 1 ? 'writes' : 'write'} ${now.version} again; build the package before sending.`); await loadApps(); return; }
  }
  toast(`${name}: the save was undone.`);
}
async function saveAppForm(opts = {}) {
  // A block still being typed in (Save clicked, Ctrl+S) is written into the commands first.
  if (window.blocksFlush) await blocksFlush();
  if (typeof chipsFlush === 'function') chipsFlush($('dlgApp'));
  const app = {
    appName: $('aName').value, wingetId: $('aWinget').value, appId: $('aAppId').value,
    requiredFor: lines('gRequired'), availableFor: lines('gAvailable'), uninstallFor: lines('gUninstall'), excludeFor: lines('gExclude'),
    assignmentFilter: $('aFilter').value.trim(), assignmentFilterMode: $('aFilterMode').value, notifications: $('aNotif').value,
    metadata: Object.fromEntries(Object.entries(metaIds).map(([k, id]) => [k, $(id).value])),
  };
  if (deployTouched) app.deploy = readDeploy();
  app.iconChange = iconChange; if (iconChange === 'set') app.icon = editorIcon;
  app.managedUpdates = $('aManaged').checked;
  // Also when Managed was picked (2.38.71): "updates itself" is then off - else turning managed off later brought it back.
  if ($('aWinget').value.trim() && !isStoreId($('aWinget').value.trim()) && (!$('aManaged').checked || methodTouched)) app.updatesItself = $('aSelfUpd').checked;
  app.releaseRule = { days: $('arDays').value.trim(), maxFailedPercent: $('arFailed').value.trim(), minInstalled: $('arMin').value.trim() };
  app.detectedName = $('arDetected').value.trim();
  app.autoRelease = $('arAuto').checked && !$('aWinget').value.trim(); app.downloadUrl = $('arUrl').value.trim();
  app.watchWinget = $('aWatch').value.trim();
  // Microsoft 365 Apps (2.38.21): its settings - false takes them away (another source was chosen).
  app.office = editorSrc === 'office' && !app.wingetId.trim() ? readOffice() : false;
  if (app.office && badLocales($('oLocales').value).length) { const p = $('appError'); p.textContent = localeHelp(badLocales($('oLocales').value)); p.hidden = false; $('oLocales').focus(); return ''; }
  if (app.office) { app.managedUpdates = false; app.autoRelease = false; }
  const savedFrom = editingName;
  const r = await api('/api/app-save', { originalName: editingName, version: editingVersion, app });
  if (!r.ok) {
    const p = $('appError'); p.textContent = r.error; p.hidden = false;
    // What it is about may be folded away: the release rule (the download address), or a part of Install & detection.
    if (/download address/i.test(r.error)) { $('aRuleBox').classList.remove('folded'); edPageFor($('arUrl')); $('arUrl').focus(); }
    else if (window.edRevealFor) edRevealFor(r.error);
    return '';
  }
  $('dlgApp').close();
  // 2.80.25: a dependency added to an app in Intune reaches only devices that install the app from now on - those that
  // have it already don't get it (Intune installs a dependency along with the app, never afterwards). Said once, with how.
  if ((r.addedDeps || []).length) setTimeout(() => toast(`${r.addedDeps.join(', ')}: devices that already have ${r.name} don't get ${r.addedDeps.length === 1 ? 'it' : 'them'} - Intune installs a dependency only along with the app. To reach them, assign ${r.addedDeps.length === 1 ? 'it' : 'them'} to ${r.name}'s groups too.`, false, [{ label: `Open ${r.addedDeps[0]}`, run: () => openAppPage(r.addedDeps[0], 'overview') }]), 1500);
  // Renamed with its page open (2.40.0 sweep): the page follows the new name.
  if (typeof apName !== 'undefined' && savedFrom && apName === savedFrom && r.name !== savedFrom) apName = r.name;
  selected.clear(); selected.add(r.name); lastClicked = r.name;
  await loadApps();
  // Saved in the catalog only: when Intune now has something older, say so - with the send it takes.
  const row = apps.find(x => x.name === r.name);
  // Undo (2.39.0): an app that was there before (not renamed) - the copy kept before this save is put back.
  const undo = savedFrom && savedFrom === r.name ? [{ label: 'Undo', run: () => undoAppSave(r.name) }] : [];
  // Save and send (2.54.0): what it has waiting goes to Intune at once - settings and groups alike.
  // 2.62.3: files in its packages folder changed since its package was built - Save and send builds it and sends it all.
  // 2.79.4: its dependencies not in Intune yet - Send to Intune sends them first (packages built), then this app's settings.
  if (row && row.hasAppId && opts.withDeps) { openDeploy([r.name]); toast(`${r.name} saved - Send to Intune sends what it depends on first, then its settings.`, false, undo); }
  else if (row && row.hasAppId && opts.send && typeof needsPackage === 'function' && needsPackage(row)) { sendWithPackage(r.name); toast(`${r.name} saved - building its package and sending it to Intune.`, false, undo); }
  else if (row && row.hasAppId && row.unsent && opts.send) { sendChangesNow([r.name]); toast(`${r.name} saved - sending its ${row.unsent.split(',').join(' and ')} to Intune.`, false, undo); }
  // Nothing known as waiting (2.73.1): what Intune has isn't known here (never sent from here, or before this was kept) -
  // Save and send sends its settings all the same; before, it only saved, and said nothing about it.
  else if (row && row.hasAppId && opts.send) { sendSettingsNow([r.name]); toast(`${r.name} saved - sending its settings to Intune.`, false, undo); }
  else if (row && row.hasAppId && row.unsent && !opts.quiet) {
    const s = row.unsent.split(',');
    // Both kinds waiting: both sent (2.54.0: only the settings were offered, and the groups stayed unsent).
    // 2.80.48: its package goes along when it changed (sendChangesNow does that) - the button says so.
    const pkg = s.includes('settings') && typeof needsPackage === 'function' && needsPackage(row);
    const words = s.map(x => x === 'groups' ? 'assignments' : x === 'settings' && pkg ? 'settings, package' : x);
    toast(`${r.name} saved in the catalog - Intune still has the old ${words.join(' and ')}.`, false,
      [{ label: pkg ? 'Build and send now' : s.length > 1 ? 'Send changes now' : s.includes('settings') ? 'Send settings now' : 'Send assignments now', run: () => sendChangesNow([r.name]) }, ...undo]);
  }
  // Not in Intune yet (2.80.2): Save and send goes on to Send to Intune at once - its plan (the package built, what it
  // depends on sent first) shown to send with one more click; it only offered the button before.
  else if (opts.send && row && !row.hasAppId) { openDeploy([r.name]); toast(`${r.name} saved - Send to Intune creates it (and what it depends on first).`, false, undo); }
  else if (!opts.quiet && undo.length) toast(`${r.name} saved.`, false, undo);
  return r.name;
}
const fieldLabel = { appName: 'name', appId: 'App ID', wingetId: 'Winget ID', requiredFor: 'Required', availableFor: 'Available', uninstallFor: 'Uninstall', excludeFor: 'Excluded', settings: 'Intune details or deploy settings',
  assignmentFilter: 'Assignment filter', assignmentFilterMode: 'Filter mode', notifications: 'Notifications', retiringSince: 'Retiring', managedUpdates: 'Managed updates' };
$('btnAppHistory').addEventListener('click', async () => {
  const name = editingName;
  const r = await api('/api/app-backups', { name });
  if (!r.ok) { toast(r.error, true); return; }
  $('histTitle').textContent = `History of ${name}`;
  loadChanges(name);
  $('histNote').textContent = r.backups.length ? '' : 'No earlier version kept yet - one is kept the next time this app is saved.';
  $('histRows').replaceChildren(...r.backups.map(b => el('tr', {},
    el('td', {}, backupWhen(b), b.verified ? '' : el('span', { class: 'pill muted', text: 'not verified', title: "Not recorded by the catalog (from before 2.23, or put in the Backups folder by hand) - it can be compared, but isn't restored" })),
    el('td', { text: b.changed.length ? b.changed.map(c => fieldLabel[c] || c).join(', ') : 'nothing - same as now' }),
    el('td', { class: 'act' }, el('button', { class: 'btn small', text: 'Compare', title: 'What the save at that time changed, and that version next to now', onclick: () => compareVersion(name, b) }), ' ', el('button', { class: 'btn small', text: 'Restore', title: !b.verified ? "Not verified - this copy isn't one the catalog recorded, so it isn't restored" : b.changed.length ? 'Put this version back as the app\'s file' : 'Same as the app is now - nothing to restore', disabled: !b.verified || !b.changed.length || null, onclick: async () => {
      if (!(await ask(`Restore ${name} as it was on ${backupWhen(b)}?\n\nOnly the catalog changes - Send to Intune sends it there. The current version is kept as a copy, so this can be undone the same way.`, { ok: 'Restore', danger: false }))) return;
      const x = await api('/api/app-restore', { name, id: b.id });
      if (!x.ok) { toast(x.error, true); return; }
      toast(`${name} restored to ${backupWhen(b)}.`);
      $('dlgHistory').close(); $('dlgApp').close(); await loadApps(); openEditor(x.name);
    } })))));
  $('histCompare').hidden = true;
  $('dlgHistory').showModal();
});
// The change history: one line per change, newest first.
const histField = f => f.startsWith('metadata.') ? (({ description: 'Description', publisher: 'Publisher', appVersion: 'App version', owner: 'Owner', developer: 'Developer', informationUrl: 'Information URL', privacyUrl: 'Privacy URL',
  installCommand: 'Install command', uninstallCommand: 'Uninstall command', notes: 'Notes', detectionRule: 'Detection rule', returnCodes: 'Return codes', dependencies: 'Dependencies', supersedes: 'Supersedence', isFeatured: 'Featured' })[f.slice(9)] || f.slice(9))
  : (f === 'appName' ? 'Name' : fieldLabel[f] || ({ assignmentFilter: 'Assignment filter', assignmentFilterMode: 'Filter mode', notifications: 'Notifications on the device', managedUpdates: 'Managed updates', releases: 'Releases', releaseRule: 'Release rule', icon: 'Icon', autoRelease: 'Release by itself', downloadUrl: 'Download URL', retiringSince: 'Retiring since' })[f] || f);
// A backup's time in the viewer's time (the server sends it with its offset), and which copy of that second it is.
const backupWhen = b => (b.at ? fmtWhen(b.at) : b.when) + (b.seq > 1 ? ` (${b.seq})` : '');
async function loadChanges(name) {
  skeleton($('histChanges'), 1, 3); $('histChangesNote').textContent = '';
  const r = await api('/api/app-history', { name });
  if (!r.ok) { $('histChangesNote').textContent = r.error; $('histChanges').replaceChildren(); return; }
  $('histChangesNote').textContent = r.entries.length ? '' : 'Nothing recorded yet - changes are recorded from this version of the app on.';
  // The same rows as Recent changes (2.38.67): when, where from, what - opened for its fields, Undo inside.
  $('histChanges').replaceChildren(...r.entries.map((e, n) => {
    const what = e.text || [...new Set(e.changes.map(c => histField(c.field)))].slice(0, 4).join(', ') || 'Changed';
    const undo = e.canUndo ? el('button', { class: 'btn small ghost', text: 'Undo', title: 'Put the fields this change changed back - only those not changed again since', onclick: async ev => {
      ev.preventDefault();   // in the row's summary (2.38.71): Undo doesn't fold the row too
      if (!(await ask(`Undo this change to ${name}?\n\n${e.changes.filter(c => c.revertable).map(c => `${histField(c.field)}: back to ${c.before || '(empty)'}`).join('\n')}\n\nOnly the catalog changes - Send to Intune sends it there.`, { ok: 'Undo' }))) return;
      const x = await api('/api/history-undo', { name, id: e.id });
      if (!x.ok) { toast(x.error, true); return; }
      toast(`Undone: ${x.undone.map(histField).join(', ')}${x.skipped.length ? ` - left alone: ${x.skipped.join('; ')}` : ''}`);
      $('dlgHistory').close(); $('dlgApp').close(); await loadApps(); openEditor(name);
    } }) : '';
    const head = el('summary', {}, el('span', { class: 'rwhen', text: fmtWhen(e.at) }), el('span', { class: 'rsrc', text: e.source }),
      el('span', { class: 'rwhat' }, what, e.kind === 'intune' ? el('span', { class: 'qmark info', text: 'Intune' }) : ''),
      el('span', { class: 'rapps muted' }, e.app !== name ? `as ${e.app} ` : '', undo));
    const body = el('div', { class: 'rbody' }, el('div', { class: 'ritem' },
      e.changes.length ? el('ul', { class: 'rchanges' }, ...e.changes.map(c => el('li', {}, el('span', { class: 'f', text: histField(c.field) }),
        el('span', { class: 'v' }, el('span', { class: 'b', text: c.before || '(empty)' }), el('span', { class: 'arr', text: '→', 'aria-label': 'to' }), el('span', { class: 'a', text: c.after || '(empty)' }))))) : ''));
    return el('li', {}, el('details', { open: n < 3 }, head, body));
  }));
}
async function compareVersion(name, b) {
  const r = await api('/api/app-compare', { name, id: b.id });
  if (!r.ok) { toast(r.error, true); return; }
  const rows = list => list.map(c => ({ app: '', field: c.field, old: c.old, new: c.new }));
  $('histCmpTitle').textContent = `What the save on ${r.at ? fmtWhen(r.at) : r.when} changed`;
  previewTable($('histSave'), rows(r.thatSave), 'Nothing - that save left the file as it was.', { ...fieldNames, appName: 'Name', appId: 'App ID', wingetId: 'Winget ID', icon: 'Icon', supersedes: 'Supersedence', detectionRule: 'Detection rule', appVersion: 'App version', isFeatured: 'Featured' });
  previewTable($('histNow'), rows(r.versusNow).map(x => ({ ...x })), 'The same as now.', { ...fieldNames, appName: 'Name', appId: 'App ID', wingetId: 'Winget ID', icon: 'Icon', supersedes: 'Supersedence', detectionRule: 'Detection rule', appVersion: 'App version', isFeatured: 'Featured' });
  for (const th of $('histNow').querySelectorAll('th')) { if (th.textContent === 'Now') th.textContent = 'That version'; else if (th.textContent === 'New') th.textContent = 'Now'; }
  for (const th of $('histSave').querySelectorAll('th')) { if (th.textContent === 'Now') th.textContent = 'Before'; else if (th.textContent === 'New') th.textContent = 'After'; }
  $('histCompare').hidden = false;
  $('histCompare').scrollIntoView({ block: 'nearest' });
}
// Back to the editor's More after History (2.38.67) - the menu item that opened it is hidden again, focus was lost.
// 2.80.50: the catalog's changes of every app (Catalog changes and Undo last bulk change left the More menu) - Activity.
$('btnHistAll').addEventListener('click', () => { $('dlgHistory').close(); openActivity('changes'); });
$('dlgHistory').addEventListener('close', () => { if ($('dlgApp').open && !$('btnAppMore').hidden) $('btnAppMore').focus(); });
$('btnRemoveApp').addEventListener('click', async () => {
  if (!(await ask(`Remove "${editingName}" from the catalog?\n\nOnly the catalog changes - nothing in Intune. A copy of its file goes to the Backups folder${(apps.find(a => a.name === editingName) || {}).wingetId ? '' : ', and so does its packages folder'}.`))) { $('btnAppMore').focus(); return; }
  const r = await api('/api/app-remove', { name: editingName });
  if (!r.ok) { toast(r.error, true); return; }
  $('dlgApp').close(); selected.delete(editingName); await loadApps();
});

// The newest read wins (sweep 2.64.4): reads run side by side on the server, and an older answer arriving last put back
// what was already sent ("Changes to send" after the send, Send all waiting listing apps sent already).
let appsSeq = 0;
async function loadApps() {
  if (pilotGroupsKnown === null) refreshPilotGroups();
  const seq = ++appsSeq;
  const r = await api('/api/catalog');
  if (seq !== appsSeq) return;
  if (!r.ok) { toast(r.error || 'Could not read the catalog.', true); return; }
  apps = r.apps || [];
  updateViewButtons();   // Save view... only when there's a search or filter to keep
  $('emptyPath').textContent = r.path || '';
  if (r.failed && r.failed.length) toast(`${nWord(r.failed.length, 'file')} in the catalog could not be read: ${r.failed.join(', ')}`, true);
  renderApps();
  loadIntuneIds(false);
  loadInstallCounts(false);
  loadGroupReach(false);
  loadUndo();
  if (typeof appPageRefresh === 'function') appPageRefresh();
  // Every change re-reads the catalog: Home follows it.
  if (typeof refreshHomeSoon === 'function') refreshHomeSoon();
}

// ---------------------------------------------------------------- saved views (this window's own storage)
function savedViews() { try { return JSON.parse(localStorage.getItem('savedViews') || '[]'); } catch (e) { return []; } }
function storeViews(v) { try { localStorage.setItem('savedViews', JSON.stringify(v)); } catch (e) { toast('Views can\'t be kept in this window.', true); } }
function renderViewOptions() {
  const v = savedViews();
  $('savedViews').replaceChildren(...v.map(x => el('option', { value: 'view:' + x.name, text: x.name })));
  $('savedViews').hidden = !v.length;
}
const activeView = () => { const v = $('filter').value; return v.startsWith('view:') ? savedViews().find(x => 'view:' + x.name === v) || null : null; };
function currentFilter() {
  const sv = activeView(), k = { 'rel:available': 'newer' }[sv ? sv.filter : $('filter').value] || (sv ? sv.filter : $('filter').value);   // a view saved with the filter merged in 2.80.47
  // Releases' filters need Intune's counts (review 2.80.45): read once when one is chosen before Releases was opened.
  if (/^rel:|^newer$/.test(k) && typeof updLoadedAt !== 'undefined' && !updLoadedAt && !updLoading && typeof loadUpdates === 'function') loadUpdates(false);
  return filters[k] || filters.all;
}
function updateViewButtons() {
  const sv = activeView();
  $('btnDeleteView').hidden = !sv;
  $('btnSaveView').hidden = !!sv || ($('filter').value === 'all' && !$('search').value.trim());
}
$('btnSaveView').addEventListener('click', async () => {
  const sel = $('filter').selectedOptions[0];
  const suggest = [sel && sel.value !== 'all' ? sel.textContent : '', $('search').value.trim()].filter(Boolean).join(', ');
  const name = ((await askText('Name of this view\n\nIt keeps the search and the filter, and appears under Saved views in the list.', suggest, 'Save')) || '').trim();
  if (!name) return;
  const v = savedViews().filter(x => x.name !== name);
  v.push({ name, filter: $('filter').value, search: $('search').value.trim() });
  v.sort((a, b) => a.name.localeCompare(b.name));
  storeViews(v); renderViewOptions(); $('filter').value = 'view:' + name; updateViewButtons();
  toast(`Saved the view "${name}".`);
});
$('btnDeleteView').addEventListener('click', async () => {
  const sv = activeView(); if (!sv) return;
  if (!(await ask(`Delete the view "${sv.name}"?\n\nOnly the saved view goes - no app changes.`))) return;
  storeViews(savedViews().filter(x => x.name !== sv.name)); renderViewOptions();
  $('filter').value = 'all'; $('search').value = ''; renderApps(); updateViewButtons();
});
renderViewOptions();

// ---------------------------------------------------------------- undo the last bulk change
let undoInfo = null;
async function loadUndo() {
  const r = await api('/api/undo-info');
  undoInfo = r.ok ? r.undo : null;
  undoMark();
}
// 2.80.44: the bell offers the last bulk change's Undo for 15 minutes after it (its own message offered it at once);
// later it is in Activity > Catalog changes, without a time limit.
const UNDO_BELL_MS = 15 * 60000;
let undoMarkTimer = 0;
function undoFresh() { if (!undoInfo) return false; const t = Date.parse(undoInfo.at || ''); return isNaN(t) || Date.now() - t < UNDO_BELL_MS; }
function undoMark() {
  const on = undoFresh();
  $('recentDot').hidden = !on; $('btnBell').classList.toggle('canundo', on);
  clearTimeout(undoMarkTimer);
  if (on && undoInfo && undoInfo.at) undoMarkTimer = setTimeout(undoMark, Math.max(1000, UNDO_BELL_MS - (Date.now() - Date.parse(undoInfo.at)) + 500));
}
// The Undo of a change's own message (2.54.0): it remembers which change that was - undone without a question then,
// and asked first when another bulk change came after it (Undo takes back the last one).
function undoAction() { const mine = loadUndo().then(() => undoInfo ? undoInfo.label + '|' + undoInfo.time : ''); return { label: 'Undo', run: async () => undoLast(await mine) }; }
async function undoLast(direct) {
  await loadUndo();
  if (!undoInfo) { toast('There is no bulk change to undo.', true); return; }
  const u = undoInfo, list = u.apps.slice(0, 15).join('\n') + (u.apps.length > 15 ? `\n... and ${u.apps.length - 15} more` : '');
  if (!(direct && direct === u.label + '|' + u.time) && !(await ask(`Undo "${u.label}" (${u.time})?\n\nThese ${nWord(u.count, 'app file')} get back what they had before:\n${list}\n\nA file changed since (an editor save, a deploy's App ID) is left alone. Intune isn't touched - if you already sent them, send them again afterwards.`, { ok: 'Undo', danger: false }))) return;
  const r = await api('/api/undo-last');
  if (!r.ok) { toast(r.error, true); return; }
  toast(`Undid "${r.label}": ${nWord(r.restored.length, 'app')} restored.${r.skipped.length ? ' Left alone: ' + r.skipped.join(', ') + '.' : ''}`, r.skipped.length > 0);
  await loadApps();
  if (groupsLoaded) loadGroups();
  if ($('dlgRecent').open && actTab === 'changes') openRecent();
}

// ---------------------------------------------------------------- Recent changes: the catalog's history, with Undo
let recentData = null;
const recentOpen = new Set();   // the entries opened - kept open when the list is read again (after an Undo)
const rFieldName = { appName: 'Name', wingetId: 'Winget ID', appId: 'App ID', requiredFor: 'Required', availableFor: 'Available', uninstallFor: 'Uninstall', excludeFor: 'Excluded', managedUpdates: 'Managed updates', releases: 'Releases',
  'metadata.appVersion': 'App version', 'metadata.installCommand': 'Install command', 'metadata.uninstallCommand': 'Uninstall command', 'metadata.detectionRule': 'Detection rule', 'metadata.dependencies': 'Dependencies', 'metadata.description': 'Description', 'metadata.owner': 'Owner', 'metadata.publisher': 'Publisher' };
// Sentence case, as everywhere else ("Return codes", not "Return Codes" - 2.38.40); the editor's own names first.
const rField = f => { if (rFieldName[f]) return rFieldName[f]; const h = histField(f); if (h && h !== f && h !== f.replace(/^metadata\./, '')) return h;
  const t = f.replace(/^metadata\./, '').replace(/([a-z0-9])([A-Z])/g, '$1 $2').toLowerCase(); return t.charAt(0).toUpperCase() + t.slice(1); };
// Return codes as a change people can read (2.38.40): what was added and taken away, not two lines of JSON.
function rCodesChange(before, after) {
  const parse = t => { try { const v = JSON.parse(t || '[]'); return Array.isArray(v) ? v.map(x => `${x.returnCode} ${x.type}`) : null; } catch { return null; } };
  const b = parse(before), a = parse(after); if (!b || !a) return null;
  const added = a.filter(x => !b.includes(x)), gone = b.filter(x => !a.includes(x));
  return `${b.length} → ${a.length} codes${added.length ? ` · added: ${added.join(', ')}` : ''}${gone.length ? ` · removed: ${gone.join(', ')}` : ''}`;
}
function whenText(iso) {
  const d = new Date(iso); if (isNaN(d)) return iso;
  return fmtWhen(d);
}
// 2.80.38: Activity - one dialog for the bell's notifications, the catalog's changes and the log; opened at a part.
let actTab = 'changes';
function actShow(k) {
  actTab = k;
  for (const b of document.querySelectorAll('[data-act-tab]')) { const on = b.dataset.actTab === k; b.setAttribute('aria-selected', String(on)); b.tabIndex = on ? 0 : -1; }
  $('actNotif').hidden = k !== 'notif'; $('actChanges').hidden = k !== 'changes'; $('actLog').hidden = k !== 'log';
  if (k === 'notif') actRenderNotif();
  if (k === 'log') actRenderLog();
  if (k === 'changes' && !recentData) openRecent();
}
function actRenderNotif() {
  const close = () => $('dlgRecent').close();
  const fresh = new Set(bellItems.filter(x => !bellSeen.has(x.key)).map(x => x.key));
  $('actNotifNote').textContent = bellItems.length ? `${nWord(bellItems.length, 'notification')}${fresh.size ? `, ${fresh.size} new` : ''}` : '';
  setEnabled($('btnActNotifRead'), fresh.size > 0, 'Nothing new.');
  $('actNotifList').replaceChildren(...(bellItems.length ? bellItems.map(x => el('div', { class: 'bellitem' + (fresh.has(x.key) ? ' new' : '') },
    el('span', { class: 'dot ' + x.kind, 'aria-hidden': 'true' }), bellText(x, close), el('span', { class: 'muted small', text: x.time })))
    : [el('p', { class: 'muted', text: 'Nothing yet - what fails, and releases, promotions and withdrawals, show here.' })]));
}
function actRenderLog() {
  const q = $('actLogFilter').value.trim().toLowerCase();
  const lines = ($('jobLog').textContent || '').split('\n'), shown = q ? lines.filter(l => l.toLowerCase().includes(q)) : lines;
  $('actLogText').textContent = shown.join('\n');
  $('actLogNote').textContent = q ? `${shown.length} of ${lines.length} lines` : `${lines.length} lines - this session`;
  $('actLogText').scrollTop = $('actLogText').scrollHeight;
}
function openActivity(tab) {
  if (!$('dlgRecent').open) { if (wcResume('dlgRecent')) { actShow(tab || actTab); return; } $('recentFilter').value = ''; $('actLogFilter').value = ''; recentData = null; $('dlgRecent').showModal(); }
  actShow(tab || 'changes');
}
for (const b of document.querySelectorAll('[data-act-tab]')) b.addEventListener('click', () => actShow(b.dataset.actTab));
document.querySelector('.acttabs').addEventListener('keydown', e => {
  if (!['ArrowRight', 'ArrowLeft', 'Home', 'End'].includes(e.key)) return;
  e.preventDefault();
  const bs = [...document.querySelectorAll('[data-act-tab]')], i = bs.findIndex(b => b.dataset.actTab === actTab);
  const to = e.key === 'Home' ? bs[0] : e.key === 'End' ? bs[bs.length - 1] : bs[(i + (e.key === 'ArrowRight' ? 1 : bs.length - 1)) % bs.length];
  actShow(to.dataset.actTab); to.focus();
});
$('actLogFilter').addEventListener('input', actRenderLog);
$('btnActNotifRead').addEventListener('click', () => { bellMarkRead(); actRenderNotif(); });
async function openRecent() {
  if (!$('dlgRecent').open) { if (wcResume('dlgRecent')) return; $('recentFilter').value = ''; }
  // The Catalog changes tab shown - set here, not through actShow (it would read the history a second time).
  if (actTab !== 'changes') { actTab = 'changes'; for (const b of document.querySelectorAll('[data-act-tab]')) { const on = b.dataset.actTab === 'changes'; b.setAttribute('aria-selected', String(on)); b.tabIndex = on ? 0 : -1; } $('actNotif').hidden = true; $('actLog').hidden = true; $('actChanges').hidden = false; }
  $('recentNote').textContent = 'Reading...';
  if (!$('dlgRecent').open) $('dlgRecent').showModal();
  const r = await api('/api/catalog-history', { limit: 300 });
  if (!r.ok) { $('recentNote').textContent = r.error; return; }
  recentData = r; renderRecent();
}
function renderRecent() {
  const r = recentData; if (!r) return;
  const u = r.undo, box = $('recentUndo');
  box.hidden = !u;
  if (u) box.replaceChildren(el('div', {}, el('b', { text: `Last bulk change: ${u.label}` }), el('span', { class: 'muted', text: ` - ${u.count} app${u.count === 1 ? '' : 's'}, ${u.time}` })),
    el('button', { class: 'btn small', text: 'Undo it', title: 'Put back each app file as it was before this change - files changed since are left alone', onclick: undoLast }));
  const q = $('recentFilter').value.trim().toLowerCase();
  const groups = r.groups.filter(g => !q || [g.source, g.text, ...g.items.flatMap(i => [i.app, ...i.changes.map(c => rField(c.field))])].join(' ').toLowerCase().includes(q));
  $('recentNote').textContent = groups.length ? `${groups.length} change${groups.length === 1 ? '' : 's'}${q ? ' match' : ''}` : '';
  const undoOne = async (i) => {
    if (!(await ask(`Undo this change to ${i.app}?\n\n${i.changes.filter(c => c.revertable).map(c => `${rField(c.field)}: back to ${c.before || '(empty)'}`).join('\n')}\n\nFields changed again since are left alone. Intune isn't touched.`, { ok: 'Undo' }))) return;
    const x = await api('/api/history-undo', { name: i.app, id: i.id });
    toast(x.ok ? `${i.app}: undone (${x.undone.map(rField).join(', ')}).${x.skipped.length ? ' Left alone: ' + x.skipped.join('; ') : ''}` : x.error, !x.ok);
    if (x.ok) { await loadApps(); openRecent(); }
  };
  const change = c => { const codes = /returnCodes$/i.test(c.field) ? rCodesChange(c.before, c.after) : null;
    return el('li', {}, el('span', { class: 'f', text: rField(c.field) }), codes ? el('span', { class: 'v' }, el('span', { class: 'a', text: codes })) : el('span', { class: 'v' }, el('span', { class: 'b', text: c.before || '(empty)' }), el('span', { class: 'arr', text: '→', 'aria-label': 'to' }), el('span', { class: 'a', text: c.after || '(empty)' }))); };
  // The app's name over its changes - unless the group's line already names that one app.
  const item = (i, named) => el('div', { class: 'ritem' }, el('div', { class: 'rapp' }, named ? '' : el('b', { text: i.app }),
      i.canUndo ? el('button', { class: 'btn small ghost', text: 'Undo', title: 'Put these fields back as they were', onclick: () => undoOne(i) }) : ''),
    i.changes.length ? el('ul', { class: 'rchanges' }, ...i.changes.slice(0, 12).map(change), i.changes.length > 12 ? el('li', { class: 'muted', text: `... ${i.changes.length - 12} more` }) : '') : '');
  $('recentList').replaceChildren(...(groups.length ? groups.map(g => {
    const apps = [...new Set(g.items.map(i => i.app))];
    // "Send settings" as on the buttons (older entries say Push), without the app's name the next column shows anyway.
    let what = (g.text || '').replace(/^Push settings\b/, 'Send settings');
    if (apps.length === 1 && what.endsWith(' ' + apps[0])) what = what.slice(0, -apps[0].length - 1);
    what = what || [...new Set(g.items.flatMap(i => i.changes.map(c => rField(c.field))))].slice(0, 4).join(', ') || 'Changed';
    const head = el('summary', {}, el('span', { class: 'rwhen', text: whenText(g.at) }), el('span', { class: 'rsrc', text: g.by ? `${g.source} · ${g.by}` : g.source, title: g.by ? `By ${g.by}, from ${g.source}` : g.source }),
      // The Intune mark on the line itself (2.38.40) - it was only inside the opened ones, so most sends lacked it.
      el('span', { class: 'rwhat' }, what, g.items.some(i => i.kind === 'intune') ? el('span', { class: 'qmark info', text: 'Intune' }) : ''),
      el('span', { class: 'rapps muted', text: apps.length === 1 ? apps[0] : `${apps.length} apps: ${apps.slice(0, 3).join(', ')}${apps.length > 3 ? ', ...' : ''}` }));
    const key = g.items[0] && g.items[0].id;
    const d = el('details', { open: recentOpen.has(key) || (!recentOpen.size && g.count === 1 && groups.indexOf(g) < 3) }, head, el('div', { class: 'rbody' }, ...g.items.map(i => item(i, apps.length === 1))));
    d.addEventListener('toggle', () => { if (d.open) recentOpen.add(key); else recentOpen.delete(key); });
    return el('li', {}, d);
  }) : [el('li', { class: 'muted rempty', text: q ? 'No change matches.' : 'No changes yet.' })]));
}
$('recentFilter').addEventListener('input', renderRecent);
$('btnRecent').addEventListener('click', () => openActivity('changes'));
// 2.80.40: the clock button is gone from the Apps toolbar - the bell has it all: its dot says a bulk change can be undone,
// its list offers the Undo and "All activity..." (Catalog changes with Undo, as the clock opened).
$('btnBell').append($('recentDot')); $('btnRecent').hidden = true; $('btnRecent').classList.add('gone');

// ---------------------------------------------------------------- the Catalog menu (the whole catalog)
const catMenu = $('catalogMenu');
// Buttons folded into one "More" menu (2.32.0): the buttons stay (their handlers, enabled state and titles are the
// truth) - hidden; the menu's items click them. The menu button goes where the first of them was.
function foldIntoMenu(ids, opts = {}) {
  const btns = ids.map(id => $(id)).filter(Boolean); if (!btns.length) return null;
  const menu = el('div', { class: 'menu', role: 'menu' }); menu.hidden = true; document.body.append(menu);
  const more = el('button', { type: 'button', class: 'btn' + (opts.cls ? ' ' + opts.cls : ''), id: opts.id || null, 'aria-haspopup': 'menu', 'aria-expanded': 'false', text: opts.text || 'More \u25BE', title: opts.title || btns.map(b => b.textContent.trim()).join(', ') });
  const close = () => { menu.hidden = true; more.setAttribute('aria-expanded', 'false'); };
  more.addEventListener('click', e => {
    e.stopPropagation();
    if (!menu.hidden) { close(); return; }
    // An item that can't be used right now says why under its name (its button's title - setEnabled puts the reason there).
    menu.replaceChildren(...btns.filter(b => !b.classList.contains('gone')).map(b => el('button', { role: 'menuitem', title: b.title, disabled: b.disabled, onclick: () => { close(); b.click(); } },
      // The reason only (2.80.55): setEnabled puts it before the button's own tip - both showed, saying it twice.
      el('span', { text: b.textContent.trim() }), b.disabled && b.title ? el('small', { class: 'why', text: b.title.split('\n')[0] }) : '')));
    // In the dialog it belongs to (2.38.67): a modal dialog covers the page, and a menu left there could not be clicked.
    const host = more.closest('dialog') || document.body; if (menu.parentElement !== host) host.append(menu);
    const r = more.getBoundingClientRect(); placeMenu(menu, opts.left ? r.left : r.right, r.bottom + 4, !opts.left); more.setAttribute('aria-expanded', 'true');
  });
  menu.addEventListener('keydown', e => {
    // Not on to the dialog it sits in (2.38.71): Escape closes the menu, not the editor.
    if (e.key === 'Escape') { e.preventDefault(); e.stopPropagation(); close(); more.focus(); return; }
    menuStep(e, menu);
  });
  document.addEventListener('click', e => { if (!menu.hidden && !menu.contains(e.target)) close(); });
  btns[0].before(more); for (const b of btns) b.hidden = true;
  return more;
}
// A small menu under -anchor (2.37.0): [text, title, run] each; closes on a choice, Escape or a click elsewhere.
function popMenu(anchor, items) {
  // Its button again: closes it.
  const open = document.querySelector('.menu.pop');
  if (open) { open.remove(); anchor.setAttribute('aria-expanded', 'false'); if (open.__anchor === anchor) return; }
  const menu = el('div', { class: 'menu pop', role: 'menu' }); menu.__anchor = anchor;
  anchor.setAttribute('aria-haspopup', 'menu'); anchor.setAttribute('aria-expanded', 'true');
  // Focus goes back to the button only after Escape or a choice - a click elsewhere keeps it where it went (2.38.0).
  const close = back => { if (!menu.isConnected) return; menu.remove(); anchor.setAttribute('aria-expanded', 'false'); document.removeEventListener('click', away, true); if (back) anchor.focus(); };
  const away = e => { if (!menu.contains(e.target) && e.target !== anchor) close(false); };
  menu.append(...items.map(([text, title, run]) => el('button', { role: 'menuitem', type: 'button', title, text, onclick: () => { close(true); run(); } })));
  menu.addEventListener('keydown', e => {
    if (e.key === 'Escape') { e.stopPropagation(); close(true); return; }
    menuStep(e, menu);
  });
  // Tab out of it: it closes (Escape couldn't reach it any more).
  menu.addEventListener('focusout', e => { if (!menu.contains(e.relatedTarget) && e.relatedTarget) close(false); });
  document.body.append(menu);
  const r = anchor.getBoundingClientRect(); placeMenu(menu, r.left, r.bottom + 4);
  setTimeout(() => document.addEventListener('click', away, true), 0);
  menu.querySelector('button').focus();
}
// A text Reload button as the round icon the Apps page has.
function reloadIcon(id) {
  const b = $(id); if (!b) return;
  b.classList.add('iconbtn'); b.setAttribute('aria-label', 'Reload');
  b.innerHTML = '<svg viewBox="0 0 24 24" width="17" height="17" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M20 11a8 8 0 1 0-2.3 5.7"/><path d="M20 4v7h-7"/></svg>';
}
// -right (2.38.66): x is the right edge the menu ends at (its button's) - lined up with it, whatever the menu's width.
function placeMenu(m, x, y, right = false) {
  m.hidden = false;
  const r = m.getBoundingClientRect();
  if (right) x -= r.width;
  m.style.left = Math.max(8, Math.min(x, innerWidth - r.width - 8)) + 'px';
  m.style.top = Math.max(8, Math.min(y, innerHeight - r.height - 8)) + 'px';
  const first = m.querySelector('button:not(:disabled):not([hidden])'); if (first) first.focus();
}
// Arrow keys move between a menu's items, Home and End to the first and last (2.38.0) - only items that are shown
// and can be used (the More menu hides what can't apply). True when it handled the key.
function menuStep(e, m) {
  if (!['ArrowDown', 'ArrowUp', 'Home', 'End'].includes(e.key)) return false;
  const items = [...m.querySelectorAll('button:not(:disabled)')].filter(b => !b.hidden && b.offsetParent !== null), i = items.indexOf(document.activeElement);
  if (!items.length) return false;   // a menu of checkboxes and radios (Columns): the keys are theirs
  e.preventDefault();
  const to = e.key === 'Home' ? 0 : e.key === 'End' ? items.length - 1 : (i + (e.key === 'ArrowDown' ? 1 : items.length - 1)) % items.length;
  items[to].focus();
  return true;
}
for (const m of document.querySelectorAll('.menu')) m.addEventListener('keydown', e => menuStep(e, m));
// 2.56.0: no button of its own - More opens it when no app is selected, and "Whole catalog" at the end of More's
// list does when apps are (Back returns to their actions).
function openCatalogMenu(back) {
  closeMenu();
  for (const n of catMenu.querySelectorAll('.catback')) n.hidden = !back;
  setEnabled(catMenu.querySelector('[data-cact=export]'), apps.length > 0, 'The catalog is empty.');
  setEnabled(catMenu.querySelector('[data-cact=fillall]'), apps.some(a => a.wingetId && !isStoreId(a.wingetId)), 'No app in the catalog has a Winget ID.');
  const conn = !!(state && state.configured);
  setEnabled(catMenu.querySelector('[data-cact=tenantsetup]'), conn && apps.length > 0, conn ? 'The catalog is empty.' : 'Set up the connection in Settings first.');
  setEnabled(catMenu.querySelector('[data-cact=wingetcheck]'), apps.some(a => a.wingetId || a.watchWinget), 'No app in the catalog has a Winget ID or watches a winget package.');
  const r = $('btnMore').getBoundingClientRect();
  placeMenu(catMenu, r.right, r.bottom + 4, true);
  $('btnMore').setAttribute('aria-expanded', 'true');
}
document.addEventListener('click', e => { if (!catMenu.contains(e.target) && !catMenu.hidden) { catMenu.hidden = true; $('btnMore').setAttribute('aria-expanded', 'false'); } });
document.addEventListener('keydown', e => { if (e.key === 'Escape' && !catMenu.hidden) { catMenu.hidden = true; $('btnMore').setAttribute('aria-expanded', 'false'); $('btnMore').focus(); } });
// The whole catalog's actions, by key - the menu and the command palette run the same.
// 2.80.50: Export... and Import... (CSV or library, four entries before), Fill in details from winget (the selected apps
// or all - two entries), Every app at a glance (the groups grid and the install status, two windows with tabs now);
// Catalog changes and Undo are in Activity (the bell), Replace a group in all apps under Groups and More > Groups.
const catActions = {
  export: () => openChoices({ title: 'Export', sub: 'What should the file hold?', items: [
    { key: 'csv', title: 'The catalog as a CSV', text: 'Every app as one row - open it in Excel, change cells, and import it again here.', label: 'Download', run: () => exportCsv(), off: apps.length ? '' : 'The catalog is empty.' },
    { key: 'library', title: 'A library (.zip)', text: 'Apps with their settings, groups, icon and package files - to import on another instance. You choose the apps next.', label: 'Choose apps...', run: () => openLibExport(selected.size ? [...selected] : []), off: apps.length ? '' : 'The catalog is empty.' }] }),
  import: () => openChoices({ title: 'Import', sub: 'Every change is shown first - nothing changes before you say so.', items: [
    { key: 'csv', title: 'A CSV edited in Excel', text: 'Made by Export > The catalog as a CSV. Rows are matched by the app name; only cells that differ change.', label: 'Choose file...', run: () => openCsvImport() },
    { key: 'library', title: 'A library (.zip)', text: 'Made by Export > A library on this or another instance. Apps already in the catalog are skipped unless you choose Replace.', label: 'Choose file...', run: () => openLibImport() }] }),
  fillall: () => {
    const sel = [...selected].map(n => apps.find(a => a.name === n)).filter(a => a && a.wingetId && !isStoreId(a.wingetId));
    if (!sel.length) { fillDetails([]); return; }
    openChoices({ title: 'Fill in details from winget', sub: 'Publisher, description, links, developer and owner - only where they are still empty. Never the App version.', items: [
      { key: 'selected', title: sel.length === 1 ? sel[0].name : `The ${nWord(sel.length, 'selected Winget app')}`, text: sel.length === 1 ? 'Only this app.' : sel.map(a => a.name).slice(0, 6).join(', ') + (sel.length > 6 ? ', ...' : ''), label: 'Fill in', run: () => fillDetails(sel.map(a => a.name)) },
      { key: 'all', title: 'Every Winget app', text: 'The whole catalog.', label: 'Fill in...', run: () => fillDetails([]) }] });
  },
  // The palette runs these too (sweep 2.80.50): what needs the connection or an app in Intune says so, as the menu greys it.
  tenantsetup: () => !(state && state.configured) ? toast('Set up the connection in Settings first.', true) : !apps.length ? toast('The catalog is empty.', true) : openTenantSetup(),
  overview: () => !(state && state.configured) ? toast('Set up the connection in Settings first.', true) : !apps.some(a => a.hasAppId) ? toast('No app in the catalog is in Intune yet.', true) : openOverview(),
  replaceall: () => apps.some(a => (a.groups || []).length) ? openReplace({}) : toast('No app is assigned to a group.', true), retired: () => openRetired(), suggest: () => openSuggest(), matrix: () => openMatrix(), wingetcheck: () => checkWingetVersions(),
  recent: () => openActivity('changes'), undo: () => undoLast(),
  reload: () => { loadApps(); loadState(); } };
catMenu.addEventListener('click', e => {
  const b = e.target.closest('button'); if (!b || b.disabled) return;
  catMenu.hidden = true; $('btnMore').setAttribute('aria-expanded', 'false');
  if (b.id === 'catBack') { setTimeout(() => { const r = $('btnMore').getBoundingClientRect(); const right = r.left > innerWidth / 2; openMenu(right ? r.right : r.left, r.bottom + 4, right, true); }, 0); return; }
  catActions[b.dataset.cact]();
});
// 2.80.40: Remove - one entry for every way to get rid of an app; each option runs its own step (menuAction), and the
// new one: uninstall on chosen devices (its uninstall standard group).
// 2.80.50: Remove... for one app or several - the only way in the menu (Retire, the Deletes and Remove from catalog were
// entries of their own as well). Each way says what it does; what doesn't apply is greyed with the reason.
function openRemoveWizard(names) {
  names = (Array.isArray(names) ? names : [names]).filter(n => apps.some(a => a.name === n)); if (!names.length) return;
  const list = names.map(n => apps.find(a => a.name === n)), one = list.length === 1 ? list[0] : null, many = list.length > 1;
  const inIntune = list.filter(a => a.hasAppId), label = one ? one.name : nWord(list.length, 'app');
  const go = act => () => { selected.clear(); for (const n of names) selected.add(n); renderApps(); menuAction(act); };
  const notIn = !inIntune.length ? (one ? 'It isn\'t in Intune.' : 'None of them is in Intune.') : '';
  const oneOnly = many ? 'One app at a time - select only that one.' : '';
  openChoices({ title: `Remove ${label}`, sub: 'What should happen? Each step says what it does before it starts.', items: [
    { key: 'uninstall', title: 'Uninstall on some devices', text: 'Choose the devices that have it: they go into its uninstall group, and Intune runs its uninstall command there. It stays in the catalog and on the other devices.', label: 'Choose devices...',
      run: () => { selected.clear(); selected.add(one.name); renderApps(); uninstallOnSomeDevices(one.name); }, off: oneOnly || notIn || (one.msHint && !one.wingetId ? 'Microsoft\'s own app - remove it through its groups in Intune.' : '') },
    { key: 'retire', title: 'Retire', text: one && one.retiringSince ? 'Being retired - see how far it got, and finish it once its devices report it gone.' : 'Uninstall it from every device its groups reach, wait until they report it gone, then delete it from Intune and archive it.',
      label: one && one.retiringSince ? 'Continue...' : 'Retire...', run: go('retire'), off: oneOnly || (one.retiringSince ? '' : notIn), danger: true },
    { key: 'delete', title: 'Delete from Intune', text: `The app${many ? 's' : ''} in Intune go${many ? '' : 'es'}; devices keep what is installed. The catalog keeps ${many ? 'them' : 'it'}.`, label: 'Delete...', run: go('delete'), off: notIn, danger: true },
    { key: 'deleteall', title: 'Delete from Intune and the catalog', text: `Both go${many ? ' - for those not in Intune, only the catalog' : ''}; devices keep what is installed. A version in pilot must be withdrawn or promoted first.`, label: 'Delete both...', run: go('deleteall'), danger: true },
    { key: 'remove', title: 'Remove from the catalog', text: 'Only the catalog forgets it - Intune and the devices keep it.', label: 'Remove...', run: go('remove'), danger: true }] });
}
// 2.80.50: Groups... - add, remove, the standard groups, replace one: five entries of the menu were one each.
async function openGroupsChoice(names) {
  const list = names.map(n => apps.find(a => a.name === n)).filter(Boolean); if (!list.length) return;
  if (!prefs) await loadPrefs();
  const label = list.length === 1 ? list[0].name : nWord(list.length, 'app'), them = list.length === 1 ? 'it' : 'them';
  openChoices({ title: `Groups of ${label}`, sub: 'Only the catalog changes - Send to Intune sends the assignments.', items: [
    { key: 'addgroups', title: 'Add groups', text: `Groups as Required, Available, Uninstall or Excluded - added to ${list.length === 1 ? 'its' : 'each one\'s'} groups.`, label: 'Add...', run: () => openGroupsBatch('add', names) },
    { key: 'removegroups', title: 'Remove groups', text: `Take groups off ${them} - Entra ID keeps them.`, label: 'Remove...', run: () => openGroupsBatch('remove', names), off: list.some(a => (a.groups || []).length) ? '' : 'Not assigned to any group.' },
    { key: 'stdgroups', title: 'Standard groups', text: `${list.length === 1 ? 'Its' : 'Each app\'s'} own groups - install, uninstall, available - named as in Settings; made in Entra ID when they aren't there.`, label: 'Add...', run: () => openStdGroups(names, false) },
    { key: 'removestd', title: 'Remove standard groups', text: `Take ${list.length === 1 ? 'its' : 'their'} own standard groups off - the other groups stay; optionally deleted in Entra ID.`, label: 'Remove...', run: () => openRemoveStdGroups(names), off: list.some(a => (a.stdAssigned || []).length) ? '' : (list.length === 1 ? 'It has none of its standard groups.' : 'None of them has its standard groups.') },
    { key: 'replacegroup', title: 'Replace a group', text: `Swap one group for another on ${list.length === 1 ? 'this app' : 'these apps'}, in every role.`, label: 'Replace...', run: () => openReplace({ names }), off: list.some(a => (a.groups || []).length) ? '' : 'Not assigned to any group.' },
    { key: 'replaceall', title: 'Replace a group in every app', text: 'The same, for the whole catalog - every app that names the group.', label: 'Replace...', run: () => openReplace({}), off: apps.some(a => (a.groups || []).length) ? '' : 'No app is assigned to a group.' }] });
}
// 2.80.50: Send to Intune... - what is waiting (reviewed app by app), everything again, or only the settings or the
// assignments: Prepare deployment, Send to Intune, Send settings only and Send assignments only were four entries.
function openSendChoice(names) {
  const list = names.map(n => apps.find(a => a.name === n)).filter(Boolean); if (!list.length) return;
  const label = list.length === 1 ? list[0].name : nWord(list.length, 'app'), ids = list.filter(a => a.hasAppId), them = list.length === 1 ? 'it' : 'them';
  const prep = list.filter(needsPreparing), waiting = pendingSends(names);
  const noId = ids.length ? '' : (list.length === 1 ? 'It isn\'t in Intune yet - What is missing sends it.' : 'None of them is in Intune yet - What is missing sends them.');
  const ms = ids.length && ids.every(a => a.msHint && !a.wingetId) ? 'Microsoft\'s own apps in Intune have no settings to send from here.' : '';
  openChoices({ title: `Send ${label} to Intune`, sub: 'Each way shows what goes before it starts.', items: [
    { key: 'makeready', title: 'What is missing', text: 'What each app still needs, in one go: its standard groups when it has none, then Send to Intune for those not there yet (packages built first), and the settings and assignments Intune doesn\'t have.',
      label: 'Prepare...', run: () => makeReady(names), off: prep.length ? '' : `Nothing missing - ${list.length === 1 ? 'it is' : 'they are'} in Intune with ${list.length === 1 ? 'its' : 'their'} assignments and settings.` },
    { key: 'changes', title: 'Changes to send', text: 'What changed since the last send - settings, assignments, a new package - shown app by app before it goes.',
      label: 'Review...', run: () => sendAllPending(names), off: waiting.names.length ? '' : 'Nothing is waiting - Intune has what the catalog has.' },
    { head: 'Send again' },
    { key: 'deploy', title: 'Everything', text: `Create ${them} in Intune or update ${them} - settings, package and groups.`, label: 'Send...', run: () => openDeploy(names) },
    { key: 'pushsettings', title: 'Settings only', text: 'The catalog\'s settings - name, commands, detection, requirements - without uploading a package.', label: 'Send...', run: () => pushSettings(ids.map(a => a.name)), off: noId || ms },
    { key: 'pushgroups', title: 'Assignments only', text: 'Intune gets exactly the catalog\'s groups - not the settings or the package.', label: 'Send...', run: () => openPushGroups(names), off: noId }] });
}
// The devices Intune reports it installed on (its install status) - choose, then into its uninstall standard group.
async function uninstallOnSomeDevices(name) {
  const r = await api('/api/install-status', { name });
  if (!r.ok) { toast(r.error, true); return; }
  const seen = new Map();
  for (const x of r.rows || []) if (x.deviceId && /^installed/i.test(String(x.state || '')) && !seen.has(x.deviceId)) seen.set(x.deviceId, { id: x.deviceId, name: x.device || x.deviceId, user: x.user || '', version: x.version || '' });
  const devs = [...seen.values()].sort((p, q) => String(p.name).localeCompare(String(q.name)));
  if (!devs.length) { toast(`Intune reports ${name} installed on no device right now.`, true); return; }
  const ids = await chooseDevices({ title: `Uninstall ${name} on which devices?`, text: `The devices Intune reports it installed on - untick the ones that keep it. They go into ${name}'s uninstall group; its own uninstall command runs there.`, devices: devs, ok: 'Next' });
  if (ids && ids.length) targetDevices(name, 'uninstallFor', ids);
}
// 2.80.39: Reports - every report and export in one list; each item runs what its own button did.
function openReports() {
  const d = $('dlgReports');
  const item = (title, text, label, run, off) => el('li', {}, el('div', { class: 'reptext' }, el('b', { text: title }), el('span', { class: 'muted', text }), off ? el('span', { class: 'muted small', text: off }) : ''),
    el('button', { type: 'button', class: 'btn small', text: label, disabled: off || null, title: off || '', onclick: async () => { d.close(); await run(); } }));
  $('reportsList').replaceChildren(
    item('Last month', `Released, promoted, withdrawn and held; devices on the current version - as HTML, kept on the server.`, 'Create', () => $('btnMonthly').click()),
    item('This week', 'What needs a look: new versions waiting, failed installs, changes not sent, pinned versions gone from winget.', 'Create', () => $('btnWeekly').click()),
    item('Compliance (CSV)', 'Per app with managed updates: the pinned version, how many devices have it, whether it meets the bar, the release and its ring.', 'Download',
      async () => { if (typeof loadUpdates === 'function') { await loadUpdates(false); for (let i = 0; i < 150 && updLoading; i++) await new Promise(r => setTimeout(r, 200)); } exportUpdatesCsv((updRows || []).filter(x => x.managed)); }),
    item('Install status of every app', 'Installed, failed and pending per app, from Intune.', 'Open', () => openOverview(), !apps.some(a => a.hasAppId) ? 'No app is in Intune yet.' : ''),
    item('The catalog (CSV)', 'Every app as one row - to read in Excel, or change and import again (More > Whole catalog > Import).', 'Download', () => exportCsv(), !apps.length ? 'The catalog is empty.' : ''));
  d.showModal();
}
// Apps whose App ID the connected tenant doesn't know: a banner says so, with one button for all of them.
function updateTenantBanner() {
  const missing = apps.filter(a => tenantState(a) === 'missing');
  $('tenantBanner').hidden = missing.length === 0;
  $('tenantBannerText').textContent = missing.length === apps.filter(a => a.hasAppId).length && missing.length > 1
    ? `None of the ${missing.length} App IDs in this catalog exist in the tenant you're connected to - was the catalog copied from another tenant?`
    : `${missing.length} app${missing.length === 1 ? ' has an App ID' : 's have App IDs'} this tenant doesn't know - copied from another tenant, or deleted in Intune.`;
}
$('btnTenantShow').addEventListener('click', () => { $('filter').value = 'notintenant'; renderApps(); });
// Only the Apps list sorts by its headers (2.38.16: a click on a Checks header set the sort to nothing).
for (const th of document.querySelectorAll('#grid th[data-sort]')) th.addEventListener('click', () => {
  if (sortKey === th.dataset.sort) sortDesc = !sortDesc; else { sortKey = th.dataset.sort; sortDesc = false; }
  renderApps();
});
let searchTimer = null;
$('search').addEventListener('input', () => { clearTimeout(searchTimer); searchTimer = setTimeout(renderApps, 120); });
// The filter "Checks found something" (2.80.45): how many, and the way to the Checks page (all findings, the fixes, the run).
function renderFindHint() {
  const on = $('filter').value === 'findings' && !$('grid').classList.contains('relmode'), box = $('findHint'); if (!box) return;
  box.hidden = !on; if (!on) return;
  const n = typeof shownFindings === 'function' ? shownFindings().length : 0;
  $('findHintText').textContent = n ? `Checks found ${nWord(n, 'thing')} to look at - the apps they are about are listed; each app's panel shows its own.` : 'Checks found nothing to look at (or hasn\'t run yet).';
}
$('btnFindOpen').addEventListener('click', () => showView('checks'));
$('btnFindRun').addEventListener('click', () => { showView('checks'); $('btnRunChecks').click(); });
$('filter').addEventListener('change', () => {
  showIntuneOnly = false;
  const sv = activeView();
  if (sv) $('search').value = sv.search || '';
  renderApps(); updateViewButtons();
  // Releases' tiles show the filter chosen here pressed.
  if (typeof renderUpdTiles === 'function' && typeof updRows !== 'undefined' && updRows.length) { renderUpdTiles(); renderUpdates(); }
});
$('search').addEventListener('input', updateViewButtons);
document.addEventListener('keydown', e => {
  if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 'f' && !$('viewApps').hidden && !document.querySelector('dialog[open]:not(#dlgRun):not(.minimized)')) { e.preventDefault(); $('search').focus(); }
  // Reload starts from nothing selected (2.38.62), like the button.
  if (e.key === 'F5') { e.preventDefault(); selected.clear(); lastClicked = null; appReloadAsked = true; loadApps(); loadState(); if ($('grid').classList.contains('relmode') && typeof loadUpdates === 'function') loadUpdates(true); }
  // Ctrl+S in the app editor saves it (the form's own submit, with its checks).
  // Only when the editor is the dialog on top - not under a question, the history or the code editor.
  if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 's' && $('dlgApp').open && wcStack.filter(d => d.open && !d.classList.contains('minimized')).pop() === $('dlgApp')) { e.preventDefault(); if (e.shiftKey) $('btnSaveSendApp').click(); else $('appForm').requestSubmit(); return; }
  listKeys(e);
});
// The Apps list by keyboard - only while nothing else has the keys: no
// dialog or menu open, and no field focused (typing is never taken over).
function listKeys(e) {
  if ($('viewApps').hidden || document.querySelector('dialog[open]:not(#dlgRun)') || document.querySelector('.menu:not([hidden])')) return;
  // ... nor a button, link or summary - Enter and Delete there mean that control, not the list.
  if (e.target.closest && e.target.closest('input, textarea, select, [contenteditable], button, a, summary, .menu, .banner')) return;
  if (!visible.length) return;
  const ctrl = e.ctrlKey || e.metaKey;
  const show = n => { const r = [...$('gridBody').children].find(t => t.dataset.name === n); if (r) r.scrollIntoView({ block: 'nearest' }); };
  const select = (n, extend) => {
    if (!extend) selected.clear();
    if (extend && lastClicked && visible.includes(lastClicked)) {
      const anchor = visible.indexOf(lastClicked), to = visible.indexOf(n);
      selected.clear();
      for (const x of visible.slice(Math.min(anchor, to), Math.max(anchor, to) + 1)) selected.add(x);
    } else { selected.add(n); lastClicked = n; }
    syncSel();
    updateActions(); show(n); cursor = n;
  };
  const at = visible.indexOf(cursor && visible.includes(cursor) ? cursor : (lastClicked && visible.includes(lastClicked) ? lastClicked : visible[0]));
  if (e.key === 'ArrowDown' || e.key === 'ArrowUp') {
    e.preventDefault();
    const next = selected.size === 0 ? 0 : Math.max(0, Math.min(visible.length - 1, at + (e.key === 'ArrowDown' ? 1 : -1)));
    select(visible[next], e.shiftKey);
  }
  else if (e.key === 'Home' || e.key === 'End') { e.preventDefault(); select(visible[e.key === 'Home' ? 0 : visible.length - 1], e.shiftKey); }
  else if (ctrl && e.key.toLowerCase() === 'a') {
    e.preventDefault(); selected.clear(); for (const n of visible) selected.add(n);
    syncSel(); updateActions();
  }
  // Ctrl+Enter (2.54.0): the row's next step - the same as its step button, without the mouse.
  else if (e.key === 'Enter' && (e.ctrlKey || e.metaKey) && selected.size === 1) { e.preventDefault(); const a = apps.find(x => x.name === [...selected][0]), s = a && stageOf(a); if (s && s.next) s.next.run(); else toast(`${a ? a.name : 'This app'}: no next step right now.`); }
  else if (e.key === 'Enter' && selected.size === 1) { e.preventDefault(); openEditor([...selected][0]); }
  else if (e.key === 'Delete' && selected.size === 1) { e.preventDefault(); menuAction('remove'); }
}
let cursor = null;

// ---------------------------------------------------------------- editor: deploy settings
let editorApps = [], editorMinOs = [], deployTouched = false, methodTouched = false;
function showDetFields() {
  const t = $('xType').value;
  for (const d of document.querySelectorAll('[data-det]')) d.hidden = !d.dataset.det.split(' ').includes(t);
  if (window.refreshDetectionBlocks) refreshDetectionBlocks();
}
$('xType').addEventListener('change', showDetFields);
function fillDeploy(d) {
  deployTouched = false; methodTouched = false;
  $('deploySec').open = false;
  if (!d) d = { detection: { type: '' }, architecture: ['x64'], installContext: 'System', minOSKey: 'W10_22H2', installTimeMinutes: 60, deviceRestartBehavior: 'basedOnReturnCode', returnCodes: [], dependencies: [] };
  const x = d.detection || { type: '' };
  $('xType').value = x.type || ''; $('xScript').value = x.script || ''; $('xProductCode').value = x.productCode || '';
  setTimeout(() => { if (typeof checkProductCodes === 'function') checkProductCodes(); if (typeof checkSelfSoon === 'function') checkSelfSoon(); }, 0);
  $('xPath').value = x.path || ''; $('xName').value = x.name || ''; $('xKey').value = x.keyPath || ''; $('xValueName').value = x.valueName || '';
  $('xOperator').value = x.operator || 'notConfigured'; $('xValue').value = x.value || ''; $('x32').checked = !!x.check32Bit;
  $('xFileType').value = x.type === 'File' ? (x.detectionType || 'exists') : 'exists';
  $('xRegType').value = x.type === 'Registry' ? (x.detectionType || 'exists') : 'exists';
  showDetFields();
  for (const c of document.querySelectorAll('[data-xarch]')) c.checked = (d.architecture || []).includes(c.dataset.xarch);
  $('xContext').value = d.installContext === 'User' ? 'User' : 'System';
  $('xMinOs').replaceChildren(...editorMinOs.map(o => el('option', { value: o.value, text: o.label || o.value })));
  if (d.minOSKey && ![...$('xMinOs').options].some(o => o.value === d.minOSKey)) $('xMinOs').append(el('option', { value: d.minOSKey, text: d.minOSKey }));
  $('xMinOs').value = d.minOSKey || 'W10_22H2';
  $('xTime').value = d.installTimeMinutes ?? 60; $('xRestart').value = d.deviceRestartBehavior || 'basedOnReturnCode';
  $('xDisk').value = d.minDiskSpaceMB ?? 0; $('xMem').value = d.minMemoryMB ?? 0; $('xCpus').value = d.minProcessors ?? 0; $('xSpeed').value = d.minCpuSpeedMHz ?? 0;
  $('xUninstall').checked = !!d.allowAvailableUninstall;
  $('xCodes').value = (d.returnCodes || []).map(c => `${c.returnCode} = ${c.type}`).join('\n');
  const deps = new Set(d.dependencies || []);
  appPicker($('xDeps'), editorApps, deps, 'data-dep', 'None - this app installs on its own.');
  depsNote();
  $('xSupSet').checked = !!d.supersedesSet;
  $('xSup').replaceChildren(...(d.supersedes || []).map(s => supRow(s)));
  showSupState();
  if (window.edFoldsReset) edFoldsReset();
}
// The chain (2.39.0): what the ticked apps need in turn, and which apps need this one - each with whether Intune has it.
// From the list's "needed by" (every app knows who depends on it), so the whole catalog's links show without a read.
function depsTree(ticked) {
  const box = $('xDepsTree'), me = editingName || $('aName').value.trim();
  const needs = n => apps.filter(a => (a.neededBy || []).includes(n)).map(a => a.name);
  const tag = n => { const a = apps.find(x => x.name === n); return el('span', { class: 'pill ' + (a && a.hasAppId ? 'ok' : 'warn'), text: a && a.hasAppId ? 'in Intune' : 'not in Intune' }); };
  const seen = new Set([me]);
  const branch = (n, depth) => {
    const li = el('li', {}, el('span', { class: 'dn', text: n }), ' ', tag(n));
    const kids = depth < 4 ? needs(n).filter(k => !seen.has(k)) : [];
    for (const k of kids) seen.add(k);
    if (kids.length) li.append(el('ul', {}, ...kids.map(k => branch(k, depth + 1))));
    return li;
  };
  for (const t of ticked) seen.add(t);
  const down = ticked.map(t => branch(t, 1));
  const up = me ? apps.filter(a => a.name !== me && (apps.find(x => x.name === me) || {}).neededBy?.includes(a.name)).map(a => a.name) : [];
  box.replaceChildren(
    ...(down.length ? [el('div', { class: 'muted small', text: 'What gets installed before it (and what that needs in turn):' }), el('ul', {}, ...down)] : []),
    ...(up.length ? [el('div', { class: 'muted small', text: `Needed by: ${up.join(', ')} - Intune installs this app with ${up.length === 1 ? 'it' : 'them'}.` })] : []));
  box.hidden = !down.length && !up.length;
}
// A dependency not in Intune yet (2.38.132), said where it is ticked: Intune links only apps it has.
function depsNote() {
  const on = [...document.querySelectorAll('#xDeps [data-dep]:checked')].map(c => c.dataset.dep);
  const missing = on.filter(n => { const a = apps.find(x => x.name === n); return a && !a.hasAppId; });
  depsTree(on);
  const p = $('xDepsNote');
  p.hidden = !missing.length;
  if (!missing.length) return;
  const list = missing.join(', '), one = missing.length === 1;
  // 2.79.4: in Intune already - a button does it: saved, then Send to Intune with the dependencies first (built if needed).
  if ($('aAppId').value.trim()) p.replaceChildren(`${list} ${one ? "isn't" : "aren't"} in Intune yet - Intune links a dependency only once it has it. `,
    el('button', { type: 'button', class: 'linkbtn', text: `Save and send ${one ? 'it' : 'them'} first...`, title: `Save this app, then Send to Intune: ${list} first (${one ? 'its package' : 'their packages'} built if needed), then this app's settings`,
      onclick: () => { if ($('appForm').reportValidity()) saveAppForm({ withDeps: true }); } }));
  else p.textContent = `${list} ${one ? "isn't" : "aren't"} in Intune yet - Send to Intune sends ${one ? 'it' : 'them'} first, with this app.`;
}
$('xDeps').addEventListener('change', e => { if (e.target.matches('[data-dep]')) depsNote(); });
$('deploySec').addEventListener('input', () => { deployTouched = true; });
$('deploySec').addEventListener('change', () => { deployTouched = true; });
function readDeploy() {
  const t = $('xType').value;
  return {
    detection: { type: t, script: $('xScript').value, productCode: $('xProductCode').value, operator: $('xOperator').value, value: $('xValue').value,
      path: $('xPath').value, name: $('xName').value, keyPath: $('xKey').value, valueName: $('xValueName').value, check32Bit: $('x32').checked,
      detectionType: t === 'File' ? $('xFileType').value : t === 'Registry' ? $('xRegType').value : '' },
    architecture: [...document.querySelectorAll('[data-xarch]')].filter(c => c.checked).map(c => c.dataset.xarch),
    installContext: $('xContext').value, minOSKey: $('xMinOs').value, installTimeMinutes: $('xTime').value.trim(), deviceRestartBehavior: $('xRestart').value,
    minDiskSpaceMB: $('xDisk').value.trim(), minMemoryMB: $('xMem').value.trim(), minProcessors: $('xCpus').value.trim(), minCpuSpeedMHz: $('xSpeed').value.trim(),
    allowAvailableUninstall: $('xUninstall').checked,
    returnCodes: lines('xCodes').map(l => { const m = /^(-?\d+)\s*[=:]\s*(\w+)$/.exec(l); return m ? { returnCode: m[1], type: m[2] } : { returnCode: l, type: '' }; }),
    dependencies: [...document.querySelectorAll('[data-dep]')].filter(c => c.checked).map(c => c.dataset.dep),
    supersedesSet: $('xSupSet').checked, supersedes: readSupersedence(),
  };
}

// ---------------------------------------------------------------- deploy
let deployPlan = [], deployNote = '';
const sendingNow = new Set();
$('btnDeploy').addEventListener('click', () => sendSelected([...selected]));
function sendSummary(s, name) {
  // What Intune gets (2.48.3): a link that opens it in a card on hover or click - the row stays one line.
  // Laid out in parts (2.53.1): the facts, the commands as code, the groups as chips by role.
  const fact = (k, v) => v ? el('div', { class: 'ssfact' }, el('span', { class: 'k', text: k }), el('span', { class: 'v', text: v })) : '';
  const cmd = (k, v) => v ? el('div', { class: 'sscmd' }, el('span', { class: 'k', text: k }), el('code', { text: v })) : '';
  const chips = (k, l) => l && l.length ? el('div', { class: 'ssgroups' }, el('span', { class: 'k', text: k }), el('span', { class: 'v' }, ...l.map(g => el('span', { class: 'chip static', text: g })))) : '';
  const part = (title, ...kids) => { const k = kids.filter(Boolean); return k.length ? el('section', { class: 'sspart' }, el('h4', { text: title }), ...k) : ''; };
  const nobody = !(s.required || []).length && !(s.available || []).length;
  const b = el('button', { type: 'button', class: 'linkbtn sendsumbtn', text: 'What Intune gets', 'aria-haspopup': 'dialog', 'aria-expanded': 'false' });
  return hoverCardOn(b, () => hcOpenBody(b, { title: name || 'This app', sub: 'what Intune gets', cls: 'sendsumcard',
    body: el('div', { class: 'sendsum' },
      part('App', fact('Version', s.version), fact('Publisher', s.publisher), fact('Detection', s.detection)),
      part('Commands', cmd('Install', s.install), cmd('Uninstall', s.uninstall)),
      part('Assignments', chips('Required', s.required), chips('Available', s.available), chips('Uninstall', s.uninstallFor),
        nobody ? el('p', { class: 'muted small', text: 'No group gets it - in Intune for nobody until one does (or another app depends on it).' }) : ''),
      part('Dependencies', chips('Installed first', s.dependencies))),
    note: 'Click to keep it open · Esc closes' }));
}
// A delivery to switch to when Send is clicked (2.76.0: Send as package... switched first - a Cancel left the catalog on
// package and Intune on winget, the hint gone). Cancel changes nothing now.
let deployDelivery = null;
async function openDeploy(names, opts = {}) {
  // Whether it opened (2.40.1): Test on a device says it was sent only when it was.
  if (wcResume('dlgDeploy')) return false;
  deployDelivery = opts.delivery ? { names: [...names], delivery: opts.delivery } : null;
  // A send of the same app waiting or running in the corner card (sweep 2.64.0): not a second one beside it.
  const busy = names.filter(n => sendingNow.has(n));
  if (busy.length) { toast(`${busy.join(', ')} ${busy.length === 1 ? 'is' : 'are'} being sent already - see the card at the bottom right.`, true); return false; }
  // "Send their groups too" starts ticked each time (sweep 2.64.0: unticked once, Add and send's sends left groups out).
  $('dpGroups').checked = true;
  $('btnDeployClose').textContent = 'Cancel';
  const r = await api('/api/deploy-plan', { names });
  if (!r.ok) { toast(r.error, true); return false; }
  deployPlan = r.apps;
  $('deployRows').replaceChildren(...deployPlan.map(a => el('tr', { 'data-name': a.name },
    el('td', { text: a.name }), el('td', {}, el('span', { text: a.replacesLob ? 'Create as Win32' : a.update ? 'Send settings' : 'Create' }), a.replacesLob ? el('span', { class: 'why', text: a.note }) : '',
      // 2.38.76: its package is built first - none yet, or older than its files.
      a.build ? el('span', { class: 'why', text: 'Builds its package first (none yet, or its files changed since).' }) : '',
      // 2.38.132: a dependency not in Intune yet comes along, sent first - the app needs it there.
      a.neededBy ? el('span', { class: 'why', text: `Sent first - ${a.neededBy} depends on it and it isn't in Intune yet.` }) : '',
      // 2.39.0: a new app - what Intune gets, folded, before it is sent.
      !a.update && a.ready && a.summary ? el('div', {}, sendSummary(a.summary, a.name)) : ''),
    el('td', {}, a.ready ? el('span', { class: 'pill fixw ok', text: 'Ready' }) : el('span', { class: 'pill fixw warn', text: 'Not ready', title: a.reason }), a.ready ? '' : el('span', { class: 'why', text: a.reason }),
      // 2.36.0: what doesn't fit together in its package - it can be sent, but likely isn't what was meant.
      ...(a.ready ? (a.warnings || []).map(w => el('span', { class: 'why pkgwarn', text: '⚠ ' + w })) : [])))));
  if (r.circular && r.circular.length) toast('These depend on each other in a circle: ' + r.circular.join(', '), true);
  $('deployLog').textContent = r.note ? r.note + '\n' : ''; deployNote = r.note || '';
  const n = deployPlan.filter(a => a.ready).length;
  $('btnDeployGo').textContent = n === 1 ? 'Send 1 app' : `Send ${n} apps`; $('btnDeployGo').title = 'Create or update the ready apps in Intune, in this order';
  $('btnDeployGo').disabled = n === 0;
  // From Add and send's summary: the send starts at once (the summary was the review) - straight into the corner card.
  if (opts.autostart && n) { sendPlanAsFlow(deployPlan.filter(a => a.ready).map(a => a.name), $('dpGroups').checked); return true; }
  $('dlgDeploy').showModal();
  // The send is what's here to do - not the folded log, which a dialog's first stop would otherwise be.
  (n ? $('btnDeployGo') : $('btnDeployClose')).focus();
  return true;
}
// Send to Intune as a step of a flow (2.55.0): the plan, then each ready app in its order - its package built first when
// needed, its groups after (as the Send dialog's "and their groups"); an app whose dependency failed is skipped.
// sent (2.55.0): the step's own record - Try again doesn't send an app again that went the first time.
async function flowSendToIntune(ctx, names, sent = new Set()) {
  names = names.filter(n => !sent.has(n));
  if (!names.length) return { ok: true, text: 'Nothing left to send' };
  const plan = await api('/api/deploy-plan', { names });
  if (!plan.ok) return { ok: false, error: plan.error };
  const bad = [], done = [], failed = new Set(plan.apps.filter(a => !a.ready).map(a => a.name));
  for (const a of plan.apps) {
    if (!a.ready) { bad.push(`${a.name}: ${a.reason}`); continue; }
    const blocker = (a.deps || []).find(d => failed.has(d));
    if (blocker) { failed.add(a.name); bad.push(`${a.name}: skipped - it needs ${blocker}, which wasn't sent`); continue; }
    // What doesn't fit together in its package (the Send dialog shows it before): said in the log, not blocking.
    for (const w of a.warnings || []) logAppend($(ctx.log), `⚠ ${a.name}: ${w}\n`);
    if (a.build) {
      ctx.note(`${a.name}: building its package...`);
      const b = await ctx.job('/api/package-start', { names: [a.name] }, `Building ${a.name}'s package...`);
      if (!b.ok) { failed.add(a.name); bad.push(`${a.name}: its package didn't build`); continue; }
    }
    ctx.note(`${a.name}: sending...`);
    const d = await ctx.job('/api/deploy-start', { name: a.name, sendGroups: true }, `Deploying ${a.name}...`);
    if (!d.ok) { failed.add(a.name); bad.push(`${a.name}: ${d.result.error || 'see the log'}`); continue; }
    if (d.after && d.after.pushGroups) {
      ctx.note(`${a.name}: sending its groups...`);
      const g = await ctx.job('/api/push-start', { names: [a.name], mode: 'AfterDeploy' }, `Sending ${a.name}'s groups...`);
      if (!g.ok) { bad.push(`${a.name}: sent, its assignments failed`); continue; }
    }
    done.push(a.name); sent.add(a.name);
  }
  return bad.length ? { ok: false, error: bad.join(' · ') } : { ok: true, text: done.length === 1 ? `${done[0]} sent` : `${nWord(done.length, 'app')} sent` };
}
// 2.64.0: the send runs as the card in the bottom right corner, as every other running action (Send settings, Build and
// send, releases) - the dialog is the plan to look at, then it closes and the page stays free. A step per app in the
// plan's order (its package built first when needed, its groups after when asked); one failing doesn't stop the others,
// except the apps that depend on it; Try again sends only the ones that didn't go.
function sendPlanAsFlow(names, groups) {
  const plan = Object.fromEntries(deployPlan.map(a => [a.name, { ...a }]));
  const failed = new Set();
  const steps = names.map(name => ({ label: name, keepGoing: true, run: async ctx => {
    // Being sent again on Try again too (sweep 2.64.4: the first run's end had taken it off, and a second send got through).
    sendingNow.add(name);
    const p = plan[name] || {};
    const blocker = (p.deps || []).find(d => failed.has(d) || (plan[d] && !plan[d].ready));
    if (blocker) { failed.add(name); return { ok: false, error: `Skipped - it needs ${blocker}, which wasn't sent.` }; }
    if (p.build) {
      ctx.note('Building its package...');
      const b = await ctx.job('/api/package-start', { names: [name] }, `Building ${name}'s package...`);
      if (!b.ok) { failed.add(name); return { ok: false, error: 'Its package didn\'t build - the log says why.' }; }
      p.build = false;
    }
    for (const w of p.warnings || []) logAppend($(ctx.log), `⚠ ${name}: ${w}\n`);
    // Sent already, its groups failed (sweep 2.64.0): Try again sends only the groups - not the app a second time.
    let pushGroups = p.sentPushGroups;
    if (!p.sent) {
      ctx.note('Sending...');
      const d = await ctx.job('/api/deploy-start', { name, sendGroups: groups }, `Deploying ${name}...`);
      if (!d.ok) { failed.add(name); return { ok: false, error: d.result.error || 'see the log' }; }
      p.sent = true; pushGroups = p.sentPushGroups = !!(d.after && d.after.pushGroups);
    }
    failed.delete(name);
    if (pushGroups) {
      ctx.note('Sending its groups...');
      const g = await ctx.job('/api/push-start', { names: [name], mode: 'AfterDeploy' }, `Sending ${name}'s groups...`);
      if (!g.ok) return { ok: false, error: 'Sent - its assignments failed: Try again sends them.' };
      return { ok: true, text: p.update ? 'Settings and assignments sent' : 'Created, assignments sent' };
    }
    return { ok: true, text: p.update ? 'Settings sent' : 'Created' };
  } }));
  // Not ready ones (sweep 2.64.0: Add and send's autostart never showed the dialog that lists them): said, with why.
  const notReady = deployPlan.filter(a => !a.ready);
  if (notReady.length) toast(`Not sent - not ready: ${notReady.map(a => `${a.name} (${a.reason})`).join('; ')}`, true);
  for (const n of names) sendingNow.add(n);
  runFlow(`Send to Intune: ${names.length === 1 ? names[0] : nWord(names.length, 'app')}`, steps, { done: () => { for (const n of names) sendingNow.delete(n); loadApps(); }, text: deployNote || '', stoppable: true });
}
$('btnDeployGo').addEventListener('click', async () => {
  const names = deployPlan.filter(a => a.ready).map(a => a.name), groups = $('dpGroups').checked;
  if (!names.length) return;
  // One click (sweep 2.79.0): a second while the delivery was switched sent every app twice.
  const go = $('btnDeployGo'); if (go.dataset.going) return; go.dataset.going = '1';
  try {
    // Switched to the delivery asked for only now, as it is sent (2.76.0) - refused: said, nothing sent.
    if (deployDelivery) {
      for (const n of deployDelivery.names.filter(x => names.includes(x))) {
        const r = await api('/api/app-delivery', { name: n, delivery: deployDelivery.delivery }); if (typeof deliveryTaken === 'function') deliveryTaken(n, r);
        if (!r.ok) { toast(r.error, true); return; }
      }
      deployDelivery = null; await loadApps();
    }
  } finally { delete go.dataset.going; }
  if (!$('dlgDeploy').open) return;
  $('dlgDeploy').close();
  sendPlanAsFlow(names, groups);
});

// ---------------------------------------------------------------- send groups
let pushNames = [];
$('btnPush').addEventListener('click', () => openPushGroups([...selected]));
async function openPushGroups(names) {
  if (wcResume('dlgPush')) return;
  const mine = pushNames = [...names];
  $('pushRows').replaceChildren(el('tr', {}, el('td', { colspan: 3, class: 'muted', text: 'Reading the current assignments in Intune...' })));
  $('pushLog').textContent = '';
  $('btnPushGo').disabled = true;
  $('btnPushClose').hidden = false;
  $('dlgPush').showModal();
  await runJob({ names: mine, mode: 'Preview' }, (ok, result) => {
    if (pushNames !== mine) return;   // 2.80.86: opened for other apps meanwhile - not this preview's rows under their Apply
    if (!ok) { $('pushRows').replaceChildren(el('tr', {}, el('td', { colspan: 3, class: 'muted', text: 'Preview failed - see the log below.' }))); return; }
    const data = (result && result.data) || [];
    let changes = 0;
    $('pushRows').replaceChildren(...data.map(d => {
      // Notifications that change (2.38.109) count as a change, shown with what gets added.
      const add = [...(d.ToAdd || []), ...(d.Settings || [])], rem = d.ToRemove || [];
      changes += add.length + rem.length;
      return el('tr', {}, el('td', { text: d.AppName }),
        el('td', { class: 'chg add' }, add.length ? add.join('\n') : el('span', { class: 'muted', text: '-' })),
        el('td', { class: 'chg rem' }, rem.length ? rem.join('\n') : el('span', { class: 'muted', text: '-' })));
    }));
    $('btnPushGo').disabled = changes === 0;
    $('btnPushGo').textContent = changes === 0 ? 'Nothing to change' : 'Apply';
  }, { path: '/api/push-start', log: 'pushLog', startText: 'Comparing with Intune...', wait: true, waitNote: false });
}
$('btnPushGo').addEventListener('click', async () => {
  // Done (after it worked) closes - it used to run Apply again.
  if ($('btnPushGo').textContent === 'Done') { $('btnPushGo').closest('dialog').close(); return; }
  $('btnPushGo').disabled = true;
  await runJob({ names: pushNames, mode: 'Apply' }, ok => {
    toast(ok ? 'Assignments sent to Intune.' : 'Send assignments failed - see the log.', !ok);
    // Failed or refused (sweep 2.79.0): Apply again - it stayed greyed out (disabled before the job, restored so).
    if (!ok) { const b = $('btnPushGo'); delete b.dataset.jobWas; setTimeout(() => { b.disabled = false; }, 0); }
    if (ok) { const done = () => { const b = $('btnPushGo'); keepWidth(b); b.textContent = 'Done'; delete b.dataset.jobWas; b.disabled = false; }; done(); setTimeout(done, 0); $('btnPushClose').hidden = true; $('btnPushGo').focus(); loadApps(); if (typeof checksRefresh === 'function') checksRefresh(pushNames); }
  }, { path: '/api/push-start', log: 'pushLog', startText: 'Applying...' });
});

// ---------------------------------------------------------------- batch edit, add/remove groups
// 2.44.0: Batch edit shows only the fields being changed - "+ Add a field" adds one, unticking it takes it away again.
function batchFieldsShown() {
  for (const box of document.querySelectorAll('#dlgBatch .bfield')) { const c = box.querySelector('[data-bf]'); box.hidden = !(c && c.checked); }
  for (const sec of document.querySelectorAll('#dlgBatch .formgrid > section')) sec.hidden = !sec.querySelector('.bfield:not([hidden])');
  const groups = [...document.querySelectorAll('#dlgBatch .formgrid > section')].map(sec => {
    const left = [...sec.querySelectorAll('.bfield')].map(b => b.querySelector('[data-bf]')).filter(c => c && !c.checked);
    return left.length ? el('optgroup', { label: (sec.querySelector('h3') || {}).textContent || 'Fields' }, ...left.map(c => el('option', { value: c.dataset.bf, text: c.closest('label').textContent.trim() }))) : null;
  }).filter(Boolean);
  $('bAddField').replaceChildren(el('option', { value: '', text: groups.length ? '+ Add a field to change...' : 'Every field is added' }), ...groups);
  $('bAddField').disabled = !groups.length;
  $('bAddNote').hidden = !!document.querySelector('#dlgBatch [data-bf]:checked');
}
$('bAddField').addEventListener('change', () => {
  const c = document.querySelector(`#dlgBatch [data-bf="${CSS.escape($('bAddField').value)}"]`); if (!c) return;
  c.checked = true; batchFieldsShown();
  const box = c.closest('.bfield'), f = box.querySelector('input:not([data-bf]), select, textarea');
  box.scrollIntoView({ block: 'nearest' }); (f || c).focus();
});
for (const c of document.querySelectorAll('#dlgBatch [data-bf]')) c.addEventListener('change', () => { if (!c.checked) { batchFieldsShown(); $('bAddField').focus(); } });
function openBatch(names) {
  if (wcResume('dlgBatch')) return;
  batchNames = names;
  $('batchTitle').textContent = `Batch edit - ${nWord(names.length, 'app')}`;
  $('batchText').textContent = `Change ${names.join(', ')} - add the fields to change below.`;
  for (const c of document.querySelectorAll('[data-bf]')) c.checked = false;
  batchFieldsShown();
  $('bDepMode').value = 'add';
  $('bMinOs').replaceChildren(...((prefs && prefs.minOsChoices) || [{ value: 'W10_22H2', label: 'Windows 10 22H2' }]).map(o => el('option', { value: o.value, text: o.label || o.value })));
  $('bMinOs').value = 'W10_22H2';
  appPicker($('bDeps'), apps.map(a => a.name).filter(n => !names.includes(n)), new Set(), 'data-bdep', 'None - tick the apps to install first.');
  $('batchErr').hidden = true; $('batchLog').hidden = true; $('batchLog').textContent = '';
  $('btnBatchGo').disabled = false;
  batchReset();
  $('dlgBatch').showModal();
}
// The first click on the button shows what would change; any change to the form goes back to that.
let batchPreviewed = false;
function batchReset() {
  batchPreviewed = false;
  $('batchPreview').hidden = true; $('batchPreview').replaceChildren();
  $('btnBatchGo').textContent = 'Preview changes';
}
$('dlgBatch').addEventListener('input', e => { if (!e.target.closest('#batchPreview') && e.target.id !== 'bPush') batchReset(); });
$('dlgBatch').addEventListener('change', e => { if (!e.target.closest('#batchPreview') && e.target.id !== 'bPush') batchReset(); });
// Field names as the editor shows them, for the previews.
const fieldNames = { requiredFor: 'Required', availableFor: 'Available', uninstallFor: 'Uninstall', excludeFor: 'Excluded', dependencies: 'Dependencies',
  description: 'Description', publisher: 'Publisher', owner: 'Owner', developer: 'Developer', notes: 'Notes', informationUrl: 'Information URL', privacyUrl: 'Privacy URL',
  architecture: 'Architecture', minOSKey: 'Minimum OS', installContext: 'Install for', installTimeMinutes: 'Install time (min)', deviceRestartBehavior: 'Restart',
  installCommand: 'Install command', uninstallCommand: 'Uninstall command', minDiskSpaceMB: 'Min. disk space (MB)', minMemoryMB: 'Min. memory (MB)', minProcessors: 'Min. CPUs',
  minCpuSpeedMHz: 'Min. CPU speed (MHz)', allowAvailableUninstall: 'Uninstall from Company Portal', isFeatured: 'Featured in Company Portal', returnCodes: 'Return codes' };
// A preview table: the old and new value of each field that changes, per app.
function previewTable(box, changes, empty, labels = fieldNames) {
  if (!changes.length) { box.replaceChildren(el('p', { class: 'muted', text: empty })); box.hidden = false; return; }
  let last = '';
  const shown = changes.slice(0, 400), withApp = changes.some(c => c.app);
  box.replaceChildren(el('div', { class: 'tablewrap short' }, el('table', { class: 'plan' },
    el('thead', {}, el('tr', {}, withApp ? el('th', { text: 'App' }) : '', el('th', { text: 'Field' }), el('th', { text: 'Now' }), el('th', { text: 'New' }))),
    el('tbody', {}, ...shown.map(c => { const first = withApp && c.app !== last; last = c.app; return el('tr', { class: first ? 'first' : '' },
      withApp ? el('td', { class: 'name', text: first ? c.app : '' }) : '', el('td', { text: labels[c.field] || c.field }),
      el('td', { class: 'chg rem', text: c.old || '(empty)' }), el('td', { class: 'chg add', text: c.new || '(empty)' })); })))),
    changes.length > shown.length ? el('p', { class: 'muted', text: `... and ${changes.length - shown.length} more changes.` }) : '');
  box.hidden = false;
  box.scrollIntoView({ block: 'nearest' });
}
let batchNames = [];
for (const box of document.querySelectorAll('.bfield')) box.addEventListener('input', e => { if (!e.target.matches('[data-bf], .depfilter')) { const c = box.querySelector('[data-bf]'); if (c) c.checked = true; } });
function readBatch() {
  const v = {
    architecture: () => [...document.querySelectorAll('[data-barch]')].filter(c => c.checked).map(c => c.dataset.barch),
    minOSKey: () => $('bMinOs').value, installContext: () => $('bContext').value, installTimeMinutes: () => $('bTime').value.trim(),
    minDiskSpaceMB: () => $('bDisk').value.trim(), minMemoryMB: () => $('bMem').value.trim(), minProcessors: () => $('bCpus').value.trim(), minCpuSpeedMHz: () => $('bSpeed').value.trim(),
    deviceRestartBehavior: () => $('bRestart').value, allowAvailableUninstall: () => $('bUninstall').value === '1', isFeatured: () => $('bFeatured').value === '1',
    publisher: () => $('bPublisher').value, owner: () => $('bOwner').value, developer: () => $('bDeveloper').value,
    informationUrl: () => $('bInfoUrl').value, privacyUrl: () => $('bPrivacyUrl').value, notes: () => $('bNotes').value,
    returnCodes: () => lines('bCodes').map(l => { const m = /^(-?\d+)\s*[=:]\s*(\w+)$/.exec(l); return m ? { returnCode: m[1], type: m[2] } : { returnCode: l, type: '' }; }),
    dependencies: () => [...document.querySelectorAll('[data-bdep]')].filter(c => c.checked).map(c => c.dataset.bdep),
  };
  const changes = {};
  for (const c of document.querySelectorAll('[data-bf]')) if (c.checked) changes[c.dataset.bf] = v[c.dataset.bf]();
  if ('dependencies' in changes) changes.dependenciesMode = $('bDepMode').value;
  return changes;
}
$('btnBatchGo').addEventListener('click', async () => {
  $('batchErr').hidden = true;
  if (!batchPreviewed) {
    const p = await api('/api/batch-edit', { names: batchNames, changes: readBatch(), preview: true });
    if (!p.ok) { $('batchErr').textContent = p.error; $('batchErr').hidden = false; return; }
    previewTable($('batchPreview'), p.changes, 'Nothing would change - every selected app already has these values.');
    const apps = new Set(p.changes.map(c => c.app)).size;
    if (!p.changes.length) return;
    batchPreviewed = true;
    $('btnBatchGo').textContent = `Apply ${p.changes.length} change${p.changes.length === 1 ? '' : 's'} to ${apps} app${apps === 1 ? '' : 's'}`;
    return;
  }
  const r = await api('/api/batch-edit', { names: batchNames, changes: readBatch() });
  if (!r.ok) { $('batchErr').textContent = r.error; $('batchErr').hidden = false; return; }
  batchReset();
  loadApps();
  const msg = `Changed ${nWord(r.changed.length, 'app')} in the catalog.` + (r.kept.length ? ` Install commands edited by hand were kept on ${r.kept.join(', ')}.` : '');
  // The dialog closes (2.54.0: it stayed open with only Cancel while it sent) - the sends go on in their own cards; Undo.
  $('dlgBatch').close();
  const push = $('bPush').checked && r.deployed.length;
  toast(msg + (push ? ` Sending the settings of ${nWord(r.deployed.length, 'app')} to Intune.` : ''), false, [undoAction()]);
  if (push) sendSettingsNow(r.deployed);
});

let gbMode = 'add', gbNames = [], gbGroup = '';
// opts.group (2.80.63): from a group's page - the apps chosen here, the group ticked in its role (Assign apps).
function openGroupsBatch(mode, names, opts = {}) {
  if (wcResume('dlgGroupsBatch')) return;
  gbMode = mode; gbNames = names; gbGroup = opts.group || '';
  const sel = names.map(n => apps.find(a => a.name === n)).filter(Boolean);
  $('gbTitle').textContent = gbGroup ? `Assign apps to ${gbGroup}` : mode === 'add' ? 'Add groups' : 'Remove groups';
  $('gbText').textContent = (mode === 'add' ? 'Adds these groups to ' : 'Removes these groups from ') + `${names.length > 5 ? nWord(names.length, 'app') : names.join(', ')} - in the catalog. Send assignments sends them to Intune.`
    // Said once (2.38.67), not under each of the four roles.
    + (mode === 'add' && !((prefs && prefs.favoriteGroups) || []).length ? ' Type a group name in a role - favourite groups (Settings) show here as ticks.' : '');
  const roles = [['requiredFor', 'Required'], ['availableFor', 'Available'], ['uninstallFor', 'Uninstall'], ['excludeFor', 'Excluded']];
  const favs = (prefs && prefs.favoriteGroups) || [];
  $('gbRoles').replaceChildren(...roles.map(([field, label]) => {
    const choices = gbGroup ? [gbGroup] : mode === 'add' ? favs : [...new Set(sel.flatMap(a => a[field] || []))].sort();
    return el('fieldset', { class: 'gbrole' }, el('legend', { text: label }),
      ...(choices.length ? choices.map(g => el('label', { class: 'chk' }, el('input', { type: 'checkbox', 'data-gbr': field, value: g, checked: !!gbGroup && field === 'requiredFor' }), g)) : mode === 'add' ? [] : [el('span', { class: 'muted', text: 'None of these apps has one.' })]),
      mode === 'add' ? el('input', { id: 'gbx' + field, 'data-gbx': field, 'aria-label': { requiredFor: 'Required for', availableFor: 'Available for', uninstallFor: 'Uninstall for', excludeFor: 'Excluded' }[field], spellcheck: 'false' }) : null);
  }));
  // Other groups as chips, with the group picker's suggestions - favourites, the catalog's and Entra ID's groups (2.38.56):
  // a plain text box before, so a name had to be typed exactly.
  for (const t of document.querySelectorAll('#gbRoles [data-gbx]')) chipify(t);
  // The apps, from a group: every app, those that have the group already said so (it was left out, one role at a time).
  $('gbAppsBox').hidden = !gbGroup;
  if (gbGroup) {
    const has = new Map(); for (const u of (opts.uses || [])) has.set(u.app, [...(has.get(u.app) || []), u.role]);
    $('gbText').textContent = `${gbGroup}: tick its assignment below and the apps that get it - in the catalog. Send assignments sends them to Intune.`;
    appPicker($('gbPick'), apps.map(a => a.name).sort((a, b) => a.localeCompare(b)), new Set(), 'data-gba', 'None ticked yet.', 'Assigning:');
    for (const cb of document.querySelectorAll('#gbPick [data-gba]')) { const r = has.get(cb.dataset.gba); if (r) cb.parentElement.append(el('span', { class: 'muted small', text: ` - has it: ${r.join(', ')}` })); }
  }
  $('gbErr').hidden = true; $('gbLog').hidden = true; $('gbLog').textContent = ''; $('btnGbGo').disabled = false;
  $('dlgGroupsBatch').showModal();
}
$('btnGbGo').addEventListener('click', async () => {
  const roles = {};
  for (const c of document.querySelectorAll('[data-gbr]:checked')) (roles[c.dataset.gbr] = roles[c.dataset.gbr] || []).push(c.value);
  // A name typed but not yet turned into a chip counts too.
  for (const t of document.querySelectorAll('#gbRoles [data-gbx]')) {
    const typed = $(t.id + 'Chips'), extra = typed && typed.value.trim() ? [typed.value.trim()] : [];
    for (const g of [...t.value.split(/\n|, /).map(x => x.trim()).filter(Boolean), ...extra]) (roles[t.dataset.gbx] = roles[t.dataset.gbx] || []).push(g);
  }
  const names = gbGroup ? [...document.querySelectorAll('#gbPick [data-gba]')].filter(c => c.checked).map(c => c.dataset.gba) : gbNames;
  if (gbGroup && !names.length) { $('gbErr').textContent = 'Tick at least one app.'; $('gbErr').hidden = false; return; }
  if (!Object.keys(roles).length) { $('gbErr').textContent = 'Tick or type a group in one of the assignments.'; $('gbErr').hidden = false; return; }
  const r = await api('/api/batch-groups', { mode: gbMode, names, roles });
  if (!r.ok) { $('gbErr').textContent = r.error; $('gbErr').hidden = false; return; }
  loadApps();
  $('dlgGroupsBatch').close();
  toast(`${nWord(r.changed.length, 'app')} changed in the catalog.`, false, [undoAction()]);
  if (gbGroup && typeof loadGroups === 'function') { const g = gbGroup; loadGroups().then(() => { if (typeof openGroup === 'function' && group && group.name === g) reopenGroup(g); }); }
  if ($('gbPush').checked && r.deployed.length) openPushGroups(r.deployed);
});

// An app's release steps, also in the panel's Versions (2.80.47): its ring's devices asked to check in now; the old
// superseded versions deleted from Intune (the newest kept for a rollback).
async function syncRingNow(name) {
  if (syncBusy.has(name)) return;
  syncBusy.add(name);
  toast(`Asking the devices of ${name}'s release ring to check in with Intune...`);
  const r = await api('/api/sync-devices', { name }).finally(() => syncBusy.delete(name));
  toast(r.ok ? `${nWord(r.synced, 'device')} asked to check in now${r.failed ? ` (${r.failed} couldn't be asked)` : ''} - their state shows in a few minutes.` : r.error, !r.ok);
}
async function cleanupOldVersions(one) {
  // Rolled-back releases go too (2.38.42) - the server deletes them, so the question names them.
  const prev = one.previousVersions || [], keep = prev.slice(-1)[0], del = [...prev.slice(0, -1), ...(one.rolledBackVersions || []).map(v => `${v} (rolled back)`)];
  if (!(await ask(`Delete ${nWord(del.length, 'old version')} of ${one.name} from Intune?\n\n${del.join(', ')}\n\nThey have no assignments; devices keep what they have installed.${keep ? ` ${keep} is kept so you can roll back.` : ''}`))) return;
  const r = await api('/api/release-cleanup', { name: one.name });
  toast(r.ok ? `Deleted ${r.removed.join(', ') || 'nothing'} from Intune${r.kept.length ? `; kept ${r.kept.join(', ')}` : ''}.${(r.failed || []).length ? ` Not deleted: ${r.failed.join(', ')}.` : ''}` : r.error, !r.ok || !!(r.failed || []).length); loadApps();
}
// The panel's Versions tab for one app (2.80.47: More > Versions and release...).
// 2.80.79: its page's Versions (there is no side panel any more).
function openVersionsTab(name) { openAppPage(name, 'versions'); }
// ---------------------------------------------------------------- more menu (also on right-click)
const menu = $('appMenu');
function oneSelected() { return selected.size === 1 ? apps.find(a => a.name === [...selected][0]) : null; }
// The menu's own icons (2.61.0): the ones the list's next steps use, by action.
// 2.80.40: Remove... lists every way, with what each does - 2.80.50: for several apps too; it is always there.
let menuAlways = ['removewiz'];
const menuIconKeys = { removewiz: 'trash', send: 'send', groups: 'assign', details: 'info', edit: 'edit', duplicate: 'copy', testdevice: 'device', status: 'device', makeready: 'prepare', deploy: 'send', pushsettings: 'send',
  pushgroups: 'sendgroups', package: 'build', replacepkg: 'replace', managed: 'managed', takeversion: 'pin', watchfetch: 'installer', release: 'release', promote: 'promote',
  withdraw: 'withdraw', syncring: 'refresh', rollback: 'rollback', cleanup: 'trash', versions: 'release', addgroups: 'assign', stdgroups: 'stdgroups', removestd: 'stdminus', removegroups: 'userminus',
  replacegroup: 'replace', pull: 'download', filldetails: 'edit', batchedit: 'edit', export: 'export', copyid: 'copy', clearid: 'clearid', retire: 'retire', delete: 'trash',
  deleteall: 'trash', remove: 'trash', moreacts: 'more', catalog: 'go' };
// A shorter menu (2.61.0): what is used less often, and what doesn't apply right now, behind More actions.
let menuArgs = null;
function openMenu(x, y, right = false, fromMore = false, all = false) {
  menuArgs = [x, y, right, fromMore];
  catMenu.hidden = true;
  menuOpener = document.activeElement && document.activeElement !== document.body ? document.activeElement : null;
  const one = oneSelected();
  const sel = [...selected].map(n => apps.find(a => a.name === n)).filter(Boolean);
  const any = sel.length > 0, anyId = sel.some(a => a.hasAppId);
  const enable = { removewiz: any, send: any, groups: any, edit: !!one, duplicate: !!one, export: any, deploy: any, pushgroups: anyId, package: !any || sel.some(a => !a.wingetId), pull: anyId, pushsettings: anyId, replacepkg: !!(one && one.hasAppId && !one.wingetId && !one.office && !one.msHint), status: !!(one && one.hasAppId), batchedit: any, addgroups: any, stdgroups: any, removestd: sel.some(a => (a.stdAssigned || []).length), details: !!one, testdevice: !!(one && !(one.msHint && !one.wingetId)), removegroups: any,
    replacegroup: sel.some(a => (a.groups || []).length), copyid: anyId, clearid: anyId, delete: anyId, remove: any, deleteall: any, retire: !!(one && (one.hasAppId || one.retiringSince)),
    takeversion: sel.some(a => a.wingetId && a.wingetVersion && a.newerOnWinget && !(a.managed && a.hasAppId)),
    watchfetch: !!(one && !one.wingetId && one.watchWinget && one.newerOnWinget),
    filldetails: sel.some(a => a.wingetId && !isStoreId(a.wingetId)),
    // 2.80.47: one entry for an app's release steps - the panel's Versions has them all (they were six entries here).
    versions: !!(one && one.hasAppId),
    release: !!(one && one.managed && one.hasAppId && !one.pilotVersion && (!one.wingetId || one.newerOnWinget)), promote: !!(one && one.pilotVersion), withdraw: !!(one && one.pilotVersion), syncring: !!(one && one.pilotVersion),
    managed: any, makeready: sel.some(needsPreparing),
    rollback: !!(one && (one.previousVersions || []).length && !one.pilotVersion), cleanup: !!(one && ((one.previousVersions || []).length > 1 || (one.rolledBackVersions || []).length)) };
  const why = {
    removewiz: 'Select one or more apps first.', send: 'Select one or more apps first.', groups: 'Select one or more apps first.',
    replacepkg: !one ? 'Select exactly one app.' : !one.hasAppId ? 'This app isn\'t in Intune yet - Send to Intune uploads its package.' : (one.wingetId || one.office) ? 'Only for an app with a custom package.' : 'Not for Microsoft\'s own apps in Intune.',
    edit: 'Select exactly one app.', duplicate: 'Select exactly one app.', export: 'Select one or more apps first - More > Whole catalog > Export exports all of them.', filldetails: 'Only for Winget apps - their details come from winget.', watchfetch: one && !one.wingetId && one.watchWinget ? 'winget had nothing newer at the last check (Check winget for new versions).' : one ? 'Only for a custom package that watches a winget package for new versions (the editor: Winget package to watch).' : 'Select exactly one app.', pushgroups: 'None of the selected apps is in Intune yet.',
    package: 'Winget apps use the shared package (Settings > Storage).', pull: 'Only for apps already in Intune (with an App ID).',
    pushsettings: 'Only for apps already in Intune (with an App ID).', status: one ? 'This app isn\'t in Intune yet.' : 'Select exactly one app that is in Intune.',
    deploy: 'Select one or more apps first.', batchedit: 'Select one or more apps first.', addgroups: 'Select one or more apps first.', stdgroups: 'Select one or more apps first.', removestd: any ? 'None of them has its standard groups.' : 'Select one or more apps first.', makeready: any ? 'Nothing missing - in Intune with its assignments and settings.' : 'Select one or more apps first.', details: 'Select exactly one app.', testdevice: one ? "Microsoft's own app in Intune - test it through its groups there." : 'Select exactly one app.', removegroups: 'Select one or more apps first.',
    replacegroup: any ? 'None of the selected apps is assigned to a group.' : 'Select one or more apps first.',
    copyid: 'None of the selected apps has an App ID.', clearid: 'None of the selected apps has an App ID.',
    delete: 'None of the selected apps is in Intune.', remove: 'Select one or more apps first.', deleteall: 'Select one or more apps first.',
    retire: one ? 'This app isn\'t in Intune - Remove from catalog is enough.' : 'Select exactly one app.',
    takeversion: sel.some(a => a.managed && a.hasAppId) ? 'Apps in Intune with managed updates get a new version through Release new version.' : apps.some(a => a.wingetVersion) ? 'winget offers nothing newer for the selected apps.' : 'Ask winget first: More > Whole catalog > Check winget for new versions.',
    release: one && one.managed && one.hasAppId && !one.pilotVersion ? 'winget offers nothing newer - Check winget for new versions first.' : !one ? 'Select exactly one app.' : !one.managed ? 'Turn managed updates on first (More > Turn on managed updates).' : !one.hasAppId ? 'Send it to Intune first - that is its first release.' : 'A version is in pilot already - promote or withdraw it first.',
    promote: one ? 'No version of this app is in pilot.' : 'Select exactly one app.', withdraw: one ? 'No version of this app is in pilot.' : 'Select exactly one app.', syncring: one ? 'No version of this app is in pilot.' : 'Select exactly one app.',
    managed: 'Select one or more apps first.',
    versions: !one ? 'Select exactly one app.' : 'It isn\'t in Intune yet - Send to Intune first; its releases follow.',
    rollback: !one ? 'Select exactly one app.' : one.pilotVersion ? 'A version is in pilot - promote or withdraw it first.' : 'No earlier release of this app is kept in Intune.',
    cleanup: !one ? 'Select exactly one app.' : 'Only one superseded version (or none) and nothing rolled back - it is kept for rollback.',
  };
  enable.catalog = true; enable.moreacts = true;
  for (const b of menu.querySelectorAll('button')) setEnabled(b, !!enable[b.dataset.act], why[b.dataset.act]);
  // 2.37.0: what can never apply to the selected apps isn't listed at all - greyed out with a reason stays only
  // what could be made to apply (send it first, select one). A section with nothing left loses its heading too.
  if (any) {
    const own = sel.some(a => !a.wingetId && !a.office && !a.msHint), winget = sel.some(a => a.wingetId && !isStoreId(a.wingetId));
    // Store and Microsoft 365 apps (2.38.23): Microsoft or the Store updates them - no managed updates or releases.
    const versioned = sel.some(a => !(a.wingetId && isStoreId(a.wingetId)) && !(a.office && !a.wingetId) && !(a.msHint && !a.wingetId));
    const never = {
      package: !own, replacepkg: !own || !anyId, filldetails: !winget, managed: !versioned,
      promote: !sel.some(a => a.pilotVersion), withdraw: !sel.some(a => a.pilotVersion), syncring: !sel.some(a => a.pilotVersion),
      rollback: !sel.some(a => (a.previousVersions || []).length), cleanup: !sel.some(a => (a.previousVersions || []).length > 1 || (a.rolledBackVersions || []).length),
      // Intune's own non-Win32 types (2.38.42): nothing to package or to send settings to; Microsoft 365 is one per catalog.
      pushsettings: sel.every(a => a.msHint && !a.wingetId) || !anyId, duplicate: sel.every(a => a.office && !a.wingetId),
      // 2.48.2: a shorter menu - what only works for apps in Intune isn't listed when none of them is, nor what the
      // selection has nothing for (no managed updates to release, no winget package watched, nothing left to prepare).
      pull: !anyId, pushgroups: !anyId, status: !anyId, copyid: !anyId, clearid: !anyId, delete: !anyId, retire: !sel.some(a => a.hasAppId || a.retiringSince),
      versions: !versioned || !anyId,
      release: !versioned || !sel.some(a => a.managed && a.hasAppId), watchfetch: !own || !sel.some(a => a.watchWinget),
      takeversion: !winget || !sel.some(a => a.wingetId && !(a.managed && a.hasAppId)), makeready: !sel.some(needsPreparing),
      // On an app's page (2.40.1): what its head has, and what is worded for several apps, isn't repeated here.
      ...(!$('viewApp').hidden ? { details: true, testdevice: true, batchedit: true, replacegroup: true, edit: true, makeready: true, status: true } : {}),
    };
    // 2.65.0: the way to take an app away is always there (2.80.50: Remove..., which lists them all).
    for (const k of menuAlways) never[k] = false;
    for (const b of menu.querySelectorAll('button[data-act]')) b.hidden = !!never[b.dataset.act];
  } else for (const b of menu.querySelectorAll('button[data-act]')) b.hidden = false;
  // Less used, or not possible now: behind More actions - which then lists everything, the greyed ones with their reason.
  let tucked = 0;
  for (const b of menu.querySelectorAll('button[data-act]')) {
    if (b.dataset.act === 'moreacts' || b.dataset.act === 'catalog') continue;
    if (!all && !b.hidden && !menuAlways.includes(b.dataset.act) && (b.hasAttribute('data-more') || b.disabled)) { b.hidden = true; tucked++; }
  }
  const moreBtn = menu.querySelector('[data-act=moreacts]');
  moreBtn.hidden = all || !tucked;
  moreBtn.textContent = `More actions (${tucked})...`;
  // Headings and rules follow what is left in their section.
  let head = null, rule = null, shown = 0;
  const settle = () => { if (head) head.hidden = !shown; if (rule) rule.hidden = !shown; };
  for (const n of [...menu.children]) {
    if (n.tagName === 'HR') { settle(); rule = n; head = null; shown = 0; }
    else if (n.classList.contains('mhead')) head = n;
    else if (n.tagName === 'BUTTON' && !n.hidden) shown++;
  }
  settle();
  // No rule before the first section that is shown.
  const firstShown = [...menu.children].find(n => !n.hidden); if (firstShown && firstShown.tagName === 'HR') firstShown.hidden = true;
  // The whole catalog's actions: from the More button only - not on a row's right-click menu.
  for (const n of menu.querySelectorAll('.catlink')) n.hidden = !fromMore;
  menu.querySelector('[data-act=package]').textContent = !any ? 'Package every app with a custom installer' : enable.package ? `Package ${sel.length > 1 ? 'the selected apps' : 'this app'} (build .intunewin)` : 'Package (Winget apps use the shared package)';
  const allManaged = sel.length && sel.every(a => a.managed);
  menu.querySelector('[data-act=managed]').textContent = allManaged ? 'Turn off managed updates...' : 'Turn on managed updates...';
  menu.querySelector('[data-act=managed]').dataset.on = allManaged ? '0' : '1';
  // Said for the way it goes (sweep 2.48.1): on and off differ, and packages qualify too.
  menu.querySelector('[data-act=managed]').title = allManaged ? "Back to installing the newest version - nothing is released through Updates any more (not while a version is in pilot)"
    : `Install exactly the App version; new versions go out only when you release them, ${releaseRoute()}. Own packages need a detection rule that compares the version`;
  const ids = sel.filter(a => a.hasAppId).length;
  menu.querySelector('[data-act=copyid]').textContent = ids > 1 ? `Copy ${ids} App IDs` : 'Copy App ID';
  menu.querySelector('[data-act=clearid]').textContent = ids > 1 ? `Clear ${ids} App IDs...` : 'Clear App ID...';
  catMenu.hidden = true;
  for (const b of menu.querySelectorAll('button[data-act]')) {
    const k = menuIconKeys[b.dataset.act];
    if (k && typeof stepIcons !== 'undefined' && stepIcons[k] && !(b.firstElementChild && b.firstElementChild.classList.contains('mico')))
      b.insertAdjacentHTML('afterbegin', `<svg class="mico" viewBox="0 0 24 24" width="15" height="15" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${stepIcons[k]}</svg>`);
  }
  placeMenu(menu, x, y, right);
}
// Escape gives focus back to what opened it (2.38.0) - the More button, the panel's More..., the row.
let menuOpener = null;
function closeMenu(back) { const was = !menu.hidden; menu.hidden = true; if (back && was && menuOpener && menuOpener.isConnected) menuOpener.focus(); }
// Lined up with the More button: from its left edge - or, in the right half of the window, ending at its right edge (2.38.66).
$('btnMore').addEventListener('click', e => {
  e.stopPropagation();
  // Open already (its list or the catalog's): the button closes it.
  if (!menu.hidden || !catMenu.hidden) { closeMenu(); catMenu.hidden = true; $('btnMore').setAttribute('aria-expanded', 'false'); return; }
  if (!selected.size) { openCatalogMenu(false); return; }
  const r = $('btnMore').getBoundingClientRect(); const right = r.left > innerWidth / 2; openMenu(right ? r.right : r.left, r.bottom + 4, right, true);
});
$('gridBody').addEventListener('contextmenu', e => {
  const tr = e.target.closest('tr'); if (!tr) return;
  e.preventDefault();
  if (!selected.has(tr.dataset.name)) selectRow(tr.dataset.name, {});
  openMenu(e.clientX, e.clientY);
});
document.addEventListener('click', e => { if (!menu.contains(e.target)) closeMenu(); });
document.addEventListener('keydown', e => { if (e.key === 'Escape') closeMenu(true); });

// Builds one after another (2.38.94): a Build clicked while another one (or any step) runs is queued - before, it was
// refused ("Another action is still running") and the list was reloaded after the first one alone. -names: the apps
// (none: every app with a custom installer); -after(ok): the caller's follow-up, run once the list is reloaded.
const buildQueue = []; let buildLoopRunning = false, buildNow = null;
// The progress window's title and text for the next step (2.38.96) - see runDialog and runJob.
let runHead = null;
const buildLabel = names => names.length ? names.join(', ') : 'every app with a custom installer';
function queueBuild(names, after) {
  const key = names.length ? [...names].sort().join('\n') : '*';
  if ((buildNow && buildNow.key === key) || buildQueue.some(q => q.key === key)) { toast(`${buildLabel(names)}: already building or queued.`); return; }
  buildQueue.push({ key, names, after });
  if (buildLoopRunning || jobRunning) toast(`${buildLabel(names)}: queued - it builds after ${buildNow ? `the build of ${buildLabel(buildNow.names)}` : 'the action running now'}${buildQueue.length > 1 ? ` and ${nWord(buildQueue.length - 1, 'other build')}` : ''}.`);
  if (!buildLoopRunning) runBuildQueue();
  else buildQueueText();
}
function buildQueueText() {
  if (!buildNow) return;
  const next = buildQueue.map(q => buildLabel(q.names));
  $('runText').textContent = `Building ${buildLabel(buildNow.names)}.${next.length ? ` Then: ${next.join('; ')}.` : ''}`;
}
async function runBuildQueue() {
  // Taken at once (2.38.96): a Build clicked while this one still waits joins it - set only after the wait, a second
  // loop started, woke up to an empty queue, emptied the first one's log and said "Packaged: ." for nothing.
  buildLoopRunning = true;
  // Another step (a send, a check) still running: the builds wait for it - its window stays as it is until then.
  // A flow holding the card (2.55.0) too - its log isn't wiped by a build clicked meanwhile.
  while (jobRunning || runFlowNow) await new Promise(r => setTimeout(r, 1000));
  runCardOpen('Package', '');
  const done = [], failed = [], afters = [];
  try {
    while (buildQueue.length) {
      buildNow = buildQueue.shift(); buildQueueText();
      const q = buildNow;
      const r = await new Promise(res => runJob({ names: q.names }, (ok, x, after) => res({ ok: ok && !(after && after.failed), part: ok && after && after.failed }),
        { path: '/api/package-start', log: 'runLog', startText: `Building ${buildLabel(q.names)}...`, wait: true }).then(started => { if (!started) res({ ok: false }); }));
      (r.ok ? done : failed).push(buildLabel(q.names));
      if (q.after) afters.push([q.after, r.ok]);
    }
  } finally { buildLoopRunning = false; buildNow = null; }
  if (!done.length && !failed.length) return;
  // Some failed (2.55.0): the card says Failed - a step that ran but left a package unbuilt reported it went.
  if (failed.length) runCardSet('failed', 'Failed');
  $('runText').textContent = failed.length ? `Built: ${done.join('; ') || 'none'}. Failed: ${failed.join('; ')} - the log says why.` : `Built: ${done.join('; ')}.`;
  toast(failed.length ? `Not built: ${failed.join('; ')} - see the log.${done.length ? ` Built: ${done.join('; ')}.` : ''}` : done.length === 1 ? `${done[0]}: packaged.` : `Packaged: ${done.join('; ')}.`, failed.length > 0);
  // The list once, after the last build.
  await loadApps();
  for (const [fn, ok] of afters) { try { fn(ok); } catch (e) { /* a follow-up failing doesn't undo the builds */ } }
}
function runDialog(title, text) {
  // A step still running keeps its window (2.38.94): a second action clicked meanwhile emptied its log and put its own
  // title over it - the window said the second one was running while the first went on. That one waits its turn.
  // Its title and text are put up when it really starts (runJob takes them from here: runHead) - with a line in the log
  // between the two, so a Retire that waited doesn't run under the window's "Package" (2.38.96).
  // A flow (2.55.0) holds the card too - a run clicked meanwhile waits its turn, not wiping the flow's log.
  if (jobRunning || buildLoopRunning || runFlowNow) { runHead = { title, text: text || '', deferred: true }; if (!$('dlgRun').open) $('dlgRun').show(); placeRunCard(); return; }
  runHead = { title, text: text || '', deferred: false };
  // 2.55.0: the card's title, text and state - Running, its log empty.
  // A card in the corner, not a modal: keep working while it runs (× hides it - Working... at the top brings it back).
  // Above a dialog that's open (the app editor, the code editor), it opens on top of it - otherwise it would be hidden under it.
  runCardOpen(title, text);
}
menu.addEventListener('click', e => {
  const b = e.target.closest('button'); if (!b || b.disabled) return;
  closeMenu();
  menuAction(b.dataset.act);
});
// Syncs going on, by app: a second click waits for the first (2.59.2).
const syncBusy = new Set();
// One More-menu action on the selected apps (also the Delete key: 'remove').
async function menuAction(act) {
  const names = [...selected], one = oneSelected(), sel = () => names.map(n => apps.find(a => a.name === n)).filter(Boolean);
  switch (act) {
    // After this click is done: the click going on to the page would close it again at once.
    case 'catalog': setTimeout(() => openCatalogMenu(true), 0); return;
    case 'removewiz': openRemoveWizard(names); return;
    case 'groups': openGroupsChoice(names); return;
    case 'send': openSendChoice(names); return;
    // 2.61.0: the whole list, where it was - focus on the first action it adds.
    case 'moreacts': {
      const op = menuOpener, [x, y, r, f] = menuArgs || [0, 0, false, false];
      setTimeout(() => { openMenu(x, y, r, f, true); menuOpener = op; const b = [...menu.querySelectorAll('button[data-act][data-more]')].find(n => !n.hidden && !n.disabled); if (b) b.focus(); }, 0);
      return;
    }
    // 2.58.0: the devices of its release ring asked to check in with Intune now.
    case 'syncring': if (one) await syncRingNow(one.name); return;
    case 'package':
      queueBuild(names);
      break;
    case 'deploy': openDeploy(names); break;
    case 'pull': openPull(names); break;
    case 'pushsettings': pushSettings(sel().filter(a => a.hasAppId).map(a => a.name)); break;
    case 'replacepkg': if (one) replacePackageNow(one.name); break;
    case 'batchedit': if (!prefs) await loadPrefs(); openBatch(names); break;
    case 'addgroups': if (!prefs) await loadPrefs(); openGroupsBatch('add', names); break;
    case 'stdgroups': openStdGroups(names, false); break;
    case 'removestd': openRemoveStdGroups(names); break;
    case 'makeready': makeReady(names); break;
    case 'details': openAppPage(names[0]); break;
    case 'testdevice': testOnDevice(names[0]); break;
    case 'removegroups': openGroupsBatch('remove', names); break;
    case 'status': openStatus(one.name); break;
    case 'retire': openRetire(one.name); break;
    case 'edit': (typeof editOnPage === 'function' ? editOnPage : openEditor)(one.name); break;
    case 'duplicate': duplicateApp(one.name); break;
    case 'export': openLibExport(names); break;
    case 'watchfetch': fetchWatched(one.name); break;
    case 'pushgroups': openPushGroups(names); break;
    case 'replacegroup': openReplace({ names }); break;
    // The panel's Versions tab: where its release stands and every step (2.80.47).
    case 'versions': openVersionsTab(one.name); break;
    case 'release': openRelease(one.name); break;
    case 'promote': promoteRelease(one.name); break;
    case 'withdraw': withdrawRelease(one.name); break;
    case 'rollback': rollbackRelease(one.name); break;
    case 'cleanup': if (one) await cleanupOldVersions(one); break;
    case 'managed': {
      const on = menu.querySelector('[data-act=managed]').dataset.on === '1', ws = sel().map(a => a.name);
      const pilotsText = on ? await pilotGroupsText() : '';
      // Only the catalog changes, and Undo takes it back (2.54.0): done at once - Undo is in its message, not a question first.
      const r = await api('/api/managed-updates', { names: ws, on });
      toast(r.ok ? `Managed updates ${on ? 'on' : 'off'} for ${nWord(r.changed.length, 'app')}${on ? ` - new versions go to ${pilotsText} first` : ''}.${r.skipped.length ? ' Skipped: ' + r.skipped.join(', ') : ''}` : r.error, !r.ok, r.ok ? [undoAction()] : []); loadApps();
      break;
    }
    case 'takeversion': {
      const take = sel().filter(a => a.wingetId && a.newerOnWinget);
      // Only the catalog changes, and Undo takes it back (2.54.0): done at once - Undo is in its message, not a question first.
      const r = await api('/api/winget-take-version', { names: take.map(a => a.name) });
      if (!r.ok) { toast(r.error, true); return; }
      // The send offered in the message (2.54.0), not a second question.
      toast(`App version updated on ${nWord(r.changed.length, 'app')}: ${take.map(a => `${a.name} ${a.wingetVersion}`).join(', ')}.${r.skipped.length ? ' Skipped: ' + r.skipped.join(', ') : ''}`, false,
        [r.deployed.length ? { label: `Send settings (${r.deployed.length})`, run: () => sendSettingsNow(r.deployed) } : null, undoAction()].filter(Boolean));
      await loadApps();
      break;
    }
    case 'copyid': {
      const ids = sel().filter(a => a.hasAppId).map(a => a.appId);
      try { await navigator.clipboard.writeText(ids.join('\n')); toast(ids.length > 1 ? `Copied ${ids.length} App IDs.` : 'Copied ' + ids[0]); } catch (err) { toast('Could not copy: ' + ids.join(', '), true); }
      break;
    }
    case 'clearid': {
      const ids = sel().filter(a => a.hasAppId).map(a => a.name);
      // Only the catalog changes, and Undo takes it back (2.54.0): done at once - Undo is in its message, not a question first.
      const r = await api('/api/clear-appids', { names: ids }); toast(r.ok ? `Cleared ${nWord(r.cleared.length, 'App ID')} in the catalog - Intune isn't touched.` : r.error, !r.ok, r.ok ? [undoAction()] : []); loadApps();
      break;
    }
    case 'delete': {
      const del = sel().filter(a => a.hasAppId).map(a => a.name);
      if (!(await ask(`Delete ${del.length === 1 ? `"${del[0]}"` : `these ${del.length} apps`} from Intune?\n\n${del.length > 1 ? del.join('\n') + '\n\n' : ''}Their assignments go with them - devices that have them keep them installed, but Intune stops managing them. The catalog entries stay, without an App ID.`))) return;
      runDialog('Delete from Intune', del.join(', '));
      const done = await runEach(del, name => ({ name }), { path: '/api/delete-intune', log: 'runLog', startText: 'Deleting ' });
      toast(`Deleted ${done.length} of ${nWord(del.length, 'app')} from Intune.`, done.length < del.length); loadApps();
      break;
    }
    // 2.38.66: both in one go - deleted from Intune first; only what is gone there (or never was) leaves the catalog.
    case 'deleteall': {
      const pool = sel();
      // Older versions still in Intune (managed updates) would be left there with nothing to find them by.
      // 2.48.2: its older versions (superseded, rolled back) are deleted with it - only a version in pilot stops it (withdraw or promote it first).
      const kept = pool.filter(a => a.hasAppId && a.pilotVersion);
      const old = pool.filter(a => a.hasAppId && !a.pilotVersion && ((a.previousVersions || []).length || (a.rolledBackVersions || []).length));
      const go = pool.filter(a => !kept.includes(a)), inIntune = go.filter(a => a.hasAppId).map(a => a.name), onlyHere = go.filter(a => !a.hasAppId).map(a => a.name);
      if (!go.length) { toast(`${kept.map(a => `${a.name} has ${a.pilotVersion} in pilot`).join(', ')} - withdraw or promote it first (its Versions: Withdraw), then delete.`, true); return; }
      const list = go.map(a => a.name);
      // 2.80.8: their standard groups can go too - only those in Entra ID that no other app and no release ring names.
      const sg = await api('/api/standard-groups-to-delete', { apps: list });
      const stdGroups = sg.ok ? (sg.groups || []) : [];
      const stdCheck = stdGroups.length ? { checked: false, label: `Also delete ${stdGroups.length === 1 ? 'its standard group' : `the ${stdGroups.length} standard groups`} from Entra ID: ${stdGroups.join(', ')}`, title: 'Only the groups named by your standard pattern that no other catalog app and no release ring uses - their members are lost with them.' } : null;
      if (!(await ask(`Delete ${list.length === 1 ? `"${list[0]}"` : `these ${list.length} apps`} from Intune and remove ${list.length === 1 ? 'it' : 'them'} from the catalog?\n\n${list.length > 1 ? list.slice(0, 15).join('\n') + (list.length > 15 ? `\n... and ${list.length - 15} more` : '') + '\n\n' : ''}`
        + `${inIntune.length ? `In Intune: ${nWord(inIntune.length, 'app')} and ${inIntune.length === 1 ? 'its' : 'their'} assignments are deleted - devices keep what is installed, but Intune stops managing it. ` : ''}`
        + 'The catalog files and packages folders go to the Backups folder.'
        + (old.length ? `\n\n${old.length === 1 ? 'Its' : 'Their'} older versions in Intune are deleted too: ${old.map(a => `${a.name} (${[...(a.previousVersions || []), ...(a.rolledBackVersions || [])].join(', ')})`).join('; ')}. - first, so should deleting the app itself fail, they are gone already.` : '')
        + (kept.length ? `\n\nNot included - a version in pilot (withdraw or promote it first): ${kept.map(a => `${a.name} ${a.pilotVersion}`).join(', ')}.` : ''), stdCheck ? { check: stdCheck } : {}))) return;
      let deleted = [];
      if (inIntune.length) {
        runDialog('Delete from Intune and catalog', inIntune.join(', '));
        // The older versions first: Intune won't delete an app another one supersedes. Not while another action runs
        // (sweep 2.49.0): a release or send on the same app could still be changing its versions.
        // Nor between a flow's steps or while builds are queued (sweep 2.64.4).
        while (jobRunning || runFlowNow || buildLoopRunning) await new Promise(r => setTimeout(r, 1000));
        const oldFailed = new Set();
        for (const a of old) {
          logAppend($('runLog'), `Deleting ${a.name}'s older versions...\n`);
          const c = await api('/api/release-cleanup', { name: a.name, all: true });
          if (!c.ok || (c.failed || []).length) { oldFailed.add(a.name); logAppend($('runLog'), `[FAILED] ${a.name}: its older versions weren't all deleted - ${c.ok ? c.failed.join(', ') : c.error}. It is left as it is.\n`); }
          else if ((c.removed || []).length) logAppend($('runLog'), `[OK] ${a.name}: deleted ${c.removed.join(', ')}\n`);
        }
        const toDelete = inIntune.filter(n => !oldFailed.has(n));
        if (toDelete.length) deleted = await runEach(toDelete, name => ({ name }), { path: '/api/delete-intune', log: 'runLog', startText: 'Deleting ' });
        else { runHead = null; if (!runFlowNow) runCardSet('failed', 'Failed'); }   // nothing started - the next action doesn't take this title; the card says it didn't go
      }
      const failed = inIntune.filter(n => !deleted.includes(n)).map(n => `${n}: kept in the catalog - deleting it in Intune (or saving that) failed, the log says which`);
      let gone = 0; const removedNames = [];
      for (const n of [...deleted, ...onlyHere]) { const r = await api('/api/app-remove', { name: n }); if (r.ok) { selected.delete(n); gone++; removedNames.push(n); } else failed.push(`${n}: ${r.error}`); }
      toast(failed.length ? `Done for ${nWord(gone, 'app')}. Not done: ${failed.join('; ')}` : `Deleted ${nWord(gone, 'app')} from Intune and the catalog.`, failed.length > 0); loadApps();
      // The standard groups, once the apps are gone - asked again which are free now (an app that stayed keeps its groups).
      if (stdCheck && stdCheck.checked && gone) {
        const again = await api('/api/standard-groups-to-delete', { apps: removedNames });
        const del = again.ok ? (again.groups || []).filter(g => stdGroups.some(x => x.toLowerCase() === g.toLowerCase())) : [];
        if (del.length) {
          runDialog('Delete standard groups from Entra ID', del.join(', '));
          runJob({ mode: 'DeleteMany', names: del }, ok => { toast(ok ? `Deleted ${nWord(del.length, 'standard group')} from Entra ID.` : 'Not every standard group was deleted - see the log.', !ok); if (typeof loadGroups === 'function' && typeof groupsLoaded !== 'undefined' && groupsLoaded) loadGroups(); }, { path: '/api/group-job', log: 'runLog', startText: `Deleting ${nWord(del.length, 'group')}...`, wait: true });
        }
      }
      break;
    }
    case 'remove': {
      if (!(await ask(`Remove ${names.length === 1 ? `"${names[0]}"` : `${names.length} apps`} from the catalog?\n\n${names.length > 1 ? names.slice(0, 15).join('\n') + (names.length > 15 ? `\n... and ${names.length - 15} more` : '') + '\n\n' : ''}Only the catalog changes - nothing in Intune. A copy of each file goes to the Backups folder (a custom installer's packages folder too).`))) return;
      const failed = [];
      for (const n of names) { const r = await api('/api/app-remove', { name: n }); if (r.ok) selected.delete(n); else failed.push(`${n}: ${r.error}`); }
      toast(failed.length ? 'Not removed: ' + failed.join('; ') : `Removed ${nWord(names.length, 'app')} from the catalog.`, failed.length > 0); loadApps();
      break;
    }
  }
}

// ---------------------------------------------------------------- pull from Intune
let pullPending = '';
// 2.38.8: each differing field is a choice between its two values - click the one to keep (Intune's is picked) -
// instead of a "Keep catalog" tick; the log folds away unless something failed.
function pullCount() {
  const rows = [...document.querySelectorAll('#pullReview tr[data-field]')];
  const fromIntune = rows.filter(r => r.dataset.pick === 'intune').length;
  $('btnPullApply').textContent = rows.length ? `Save to catalog (${fromIntune} from Intune, ${rows.length - fromIntune} kept)` : 'Save to catalog';
}
function pullPick(tr, side) {
  tr.dataset.pick = side;
  for (const td of tr.querySelectorAll('td.pick')) {
    const on = td.dataset.side === side;
    td.classList.toggle('on', on);
    td.querySelector('input').checked = on;
  }
  pullCount();
}
function openPull(names) {
  if (wcResume('dlgPull')) return;
  $('pullText').textContent = `Reading ${names.length === 1 ? names[0] : names.length + ' apps'} from Intune... Anything that matches (or the catalog has no value for) is taken at once; whatever differs is shown here to choose.`;
  $('pullReview').replaceChildren(); $('pullLog').textContent = ''; $('pullLogBox').open = false; $('btnPullApply').hidden = true; pullPending = '';
  $('dlgPull').showModal(); $('dlgPull').querySelector('[data-close]').focus();
  runJob({ names }, (ok, res, after) => {
    // 2.77.1: the log folded under the choices - opened when it failed or an app couldn't be read.
    if (!ok || !after) { $('pullText').textContent = 'Reading from Intune failed - the log says why.'; $('pullLogBox').open = true; return; }
    if (after.failed && after.failed.length) $('pullLogBox').open = true;
    const msg = [];
    if (after.applied && after.applied.length) msg.push(`Taken from Intune: ${after.applied.join(', ')}.`);
    // Applied at once (nothing to choose): Checks asks again about them.
    if (after.applied && after.applied.length && typeof checksRefresh === 'function') checksRefresh(after.applied);
    if (after.failed && after.failed.length) { msg.push(`Could not read: ${after.failed.join('; ')}.`); }
    const review = after.review || [];
    if (review.length) msg.push('These differ - click the value to keep for each (Intune’s is picked). Nothing in Intune changes.');
    else if (!msg.length) msg.push('The catalog already matches Intune - nothing to change.');
    $('pullText').textContent = msg.join(' ');
    pullPending = after.pending || '';
    let n = 0;
    $('pullReview').replaceChildren(...review.map(r => {
      const rows = r.diffs.map(d => {
        const group = `pull${n++}`;
        const cell = (side, value) => {
          const id = `${group}-${side}`;
          const td = el('td', { class: 'pick v', 'data-side': side },
            el('label', { for: id }, el('input', { type: 'radio', name: group, id, 'aria-label': `${d.field}: keep the ${side === 'intune' ? 'Intune' : 'catalog'} value` }), el('span', { text: value === '' || value === null || value === undefined ? '(empty)' : String(value) })));
          td.addEventListener('click', () => pullPick(tr, side));
          td.querySelector('input').addEventListener('change', () => pullPick(tr, side));
          return td;
        };
        // The field as the editor names it (2.38.67: the raw key - "installTimeMinutes" - was shown).
        const tr = el('tr', { 'data-field': d.field }, el('td', { class: 'f', text: fieldNames[d.field] || histField(d.field.includes('.') ? d.field : 'metadata.' + d.field).replace(/^metadata\./, '') }), cell('catalog', d.local), cell('intune', d.intune));
        pullPick(tr, 'intune');
        return tr;
      });
      const all = side => el('button', { type: 'button', class: 'btn small', text: side === 'intune' ? 'Take all from Intune' : 'Keep catalog values', onclick: () => rows.forEach(tr => pullPick(tr, side)) });
      return el('div', { class: 'pullapp', 'data-app': r.app },
        el('div', { class: 'pullhead' }, el('h3', { text: r.app }), rows.length > 1 ? el('span', { class: 'pullall' }, all('catalog'), all('intune')) : ''),
        el('table', {}, el('thead', {}, el('tr', {}, el('th', { text: 'Field' }), el('th', { text: 'Catalog' }), el('th', { text: 'Intune' }))), el('tbody', {}, ...rows)));
    }));
    $('btnPullApply').hidden = !pullPending;
    pullCount();
    // The first choice to make, else the way out - not the folded log.
    const firstPick = document.querySelector('#pullReview input:checked');
    (firstPick || (pullPending ? $('btnPullApply') : $('dlgPull').querySelector('[data-close]'))).focus();
    loadApps();
  }, { path: '/api/pull-start', log: 'pullLog', startText: 'Reading from Intune...', wait: true });
}
$('btnPullApply').addEventListener('click', async () => {
  const keep = {};
  for (const box of document.querySelectorAll('#pullReview .pullapp')) keep[box.dataset.app] = [...box.querySelectorAll('tr[data-pick="catalog"]')].map(tr => tr.dataset.field);
  const r = await api('/api/pull-apply', { pending: pullPending, keep });
  if (!r.ok) { toast(r.error, true); return; }
  // Changed since the review (2.38.42): left as they are - their values in the review may be older than the catalog's.
  const sk = r.skipped || [];
  $('dlgPull').close(); toast(sk.length ? `Saved to the catalog - except ${sk.join(', ')}: changed since this review, so left as they are. Pull ${sk.length === 1 ? 'it' : 'them'} again.` : 'Saved to the catalog.', !!sk.length); loadApps();
  if (typeof checksRefresh === 'function') checksRefresh(Object.keys(keep));
});

// ---------------------------------------------------------------- retiring an app
let retiring = '';
async function openRetire(name) {
  if (wcResume('dlgRetire')) return;
  retiring = name;
  $('retireTitle').textContent = `Retire ${name}`;
  $('retireGroups').textContent = ''; $('retireProgress').textContent = 'Reading...'; $('retireProgress').className = '';
  for (const id of ['btnRetireStart', 'btnRetireFinish', 'btnRetireRefresh']) $(id).hidden = true;
  if (!$('dlgRetire').open) $('dlgRetire').showModal();
  const r = await api('/api/retire-status', { name });
  if (retiring !== name) return;   // 2.80.86: opened for another app meanwhile
  if (!r.ok) { $('retireProgress').textContent = r.error; return; }
  const g = r.groups || [];
  if (!r.retiringSince) {
    $('retireGroups').textContent = g.length ? `Uninstalled from: ${g.join(', ')}.` : 'It has no groups - nothing to uninstall.';
    $('retireProgress').textContent = r.inIntune ? '' : 'It isn\'t in Intune.';
    $('btnRetireStart').hidden = !g.length || !r.inIntune; $('btnRetireFinish').hidden = !!g.length && r.inIntune;
    // What the server would refuse (a pilot, apps that depend on it) is said here (2.38.42), not after the confirm.
    setEnabled($('btnRetireStart'), !r.blocked, r.blocked);
    if (r.blocked && !$('btnRetireStart').hidden) $('retireProgress').textContent = r.blocked;
    return;
  }
  $('retireGroups').textContent = `Being retired since ${r.retiringSince} - uninstalled from: ${g.join(', ') || 'no groups'}.`;
  const p = r.progress;
  $('retireProgress').textContent = r.note || (p ? p.text : '');
  $('retireProgress').className = p && p.done ? 'ok' : '';
  $('btnRetireRefresh').hidden = false; $('btnRetireFinish').hidden = false;
}
$('btnRetireRefresh').addEventListener('click', () => openRetire(retiring));
$('btnRetireStart').addEventListener('click', async () => {
  const name = retiring;
  if (!(await ask(`Uninstall ${name} from every device of its groups?\n\n${$('retireGroups').textContent}\n\nIts groups in the catalog become Uninstall too. Nothing is deleted yet.`, { ok: 'Uninstall', danger: true }))) return;
  $('dlgRetire').close();
  runDialog(`Retire ${name}`, 'Its groups get it as Uninstall.');
  runJob({ name }, ok => { toast(ok ? `${name} is being uninstalled - finish the retirement once the devices report it gone (More > Remove... > Retire).` : `Retiring ${name} failed - nothing changed. See the log.`, !ok); uninstallsChanged(); loadApps(); },
    { path: '/api/retire-start', log: 'runLog', startText: 'Retiring...', wait: true });
});
$('btnRetireFinish').addEventListener('click', async () => {
  const name = retiring, a = apps.find(x => x.name === name);
  const still = /still have it/.test($('retireProgress').textContent);
  if (!(await ask(`Delete ${name} from Intune and remove it from the catalog?\n\n${still ? 'Some devices still have it - deleting it now leaves it on them, unmanaged.\n\n' : ''}A copy is archived (More > Whole catalog > Retired apps).`, { ok: 'Delete and archive', danger: true }))) return;
  $('dlgRetire').close();
  if (!a || !a.hasAppId) {
    const r = await api('/api/retire-finish', { name });
    toast(r.ok ? `${name} is retired and archived.` : r.error, !r.ok); uninstallsChanged(); loadApps(); return;
  }
  runDialog(`Finish retiring ${name}`, 'Deleting it from Intune, then archiving it.');
  runJob({ name }, ok => { toast(ok ? `${name} is retired: deleted from Intune and archived.` : `Deleting ${name} from Intune failed - it stays in the catalog. See the log.`, !ok); uninstallsChanged(); loadApps(); },
    { path: '/api/retire-finish', log: 'runLog', startText: 'Deleting...', wait: true });
});
// Retired apps (2.80.62): in Apps > Uninstalls, its "Retired" chip - where every app on its way out is (a dialog before).
async function openRetired() { unOnly = 'retired'; showView('uninstalls'); }
async function restoreRetired(x) {
  const y = await api('/api/retired-restore', { id: x.id });
  if (!y.ok) { toast(y.error, true); return; }
  toast(`${y.name} is back in the catalog - set its groups and send it to Intune to use it again.`); uninstallsChanged(); await loadApps(); openEditor(y.name);
}

// ---------------------------------------------------------------- install status
// The install status (2.40.1): the app's page, Devices tab - one place for "which devices have it" (it was a dialog too).
// From See why (2.54.0): its devices, the failed ones first shown - not every device to look through.
function openStatus(name) { apStartFailed = true; openAppPage(name, 'devices'); }
// What the report says, in a sentence: reported, waiting for their first report (and on the version before), notes.
function statusSummaryText(r) {
  const waitN = r.waiting || 0, reported = (r.rows || []).length - waitN;
  return (reported ? String(r.summary || '').replace(/\.?\s*$/, '.') : 'No device has reported yet.') + (r.truncated ? ' (Only the first rows are shown.)' : '')
    + (waitN ? ` ${waitN} more in its groups haven't reported yet${r.onPrevious ? ` (${r.onPrevious} of them ${r.onPrevious === 1 ? 'has' : 'have'} ${r.previousVersion}, the version before - updated when ${r.onPrevious === 1 ? 'it checks' : 'they check'} in)` : ''} - a Required one appears once its device checks in and tries the app (Company Portal > Sync speeds it up), an Available one once its user installs it from the Company Portal.` : '')
    + ((r.targetNotes || []).length ? ' ' + r.targetNotes.join(' ') : '');
}

// ---------------------------------------------------------------- the list's columns and row height (kept in this browser)
(function listLook() {
  const menu = $('listLook'), btn = $('btnListLook'), grid = $('grid');
  let look = { hidden: [], density: 'comfortable' };
  try { look = { ...look, ...JSON.parse(localStorage.getItem('listLook') || '{}') }; } catch (e) { }
  // 2.56.0: Sent to Intune is off unless asked for - the Stage column already says "Changes to send"; once, for lists
  // saved before (the column menu turns it back on, and that stays).
  if (!(look.v >= 2)) { if (!look.hidden.includes(7)) look.hidden = [...look.hidden, 7]; look.v = 2; }
  const apply = () => {
    for (const c of [2, 3, 4, 5, 7, 8]) grid.classList.toggle('hide-' + c, look.hidden.includes(c));
    // The App ID column is off unless asked for (a list saved before it existed doesn't get it all of a sudden).
    grid.classList.toggle('hide-6', !look.showAppId);
    const idBox = menu.querySelector('[data-col="6"]'); if (idBox) idBox.checked = !!look.showAppId;
    grid.classList.toggle('dense', look.density === 'compact');
    for (const i of menu.querySelectorAll('[data-col]')) if (i.dataset.col !== '6') i.checked = !look.hidden.includes(+i.dataset.col);
    for (const i of menu.querySelectorAll('[name=density]')) i.checked = i.value === look.density;
  };
  const save = () => { try { localStorage.setItem('listLook', JSON.stringify(look)); } catch (e) { } apply(); };
  menu.addEventListener('change', e => {
    const t = e.target;
    if (t.dataset.col === '6') { look.showAppId = t.checked; save(); return; }
    if (t.dataset.col) look.hidden = t.checked ? look.hidden.filter(c => c !== +t.dataset.col) : [...look.hidden, +t.dataset.col];
    if (t.name === 'density') look.density = t.value;
    save();
    // Installed turned on (2.39.0 sweep): read now - hidden, it wasn't read.
    if (t.dataset.col === '8' && t.checked && typeof loadInstallCounts === 'function') loadInstallCounts(false);
  });
  const close = () => { menu.hidden = true; btn.setAttribute('aria-expanded', 'false'); };
  btn.addEventListener('click', e => {
    e.stopPropagation();
    if (!menu.hidden) { close(); return; }
    const r = btn.getBoundingClientRect();
    menu.hidden = false; btn.setAttribute('aria-expanded', 'true');
    menu.style.left = Math.max(8, Math.min(r.left, innerWidth - menu.offsetWidth - 8)) + 'px'; menu.style.top = (r.bottom + 4) + 'px';
    const first = menu.querySelector('input'); if (first) first.focus();
  });
  menu.addEventListener('click', e => e.stopPropagation());
  document.addEventListener('click', close);
  menu.addEventListener('keydown', e => { if (e.key === 'Escape') { e.stopPropagation(); close(); btn.focus(); } });
  menu.addEventListener('focusout', e => { if (!menu.contains(e.relatedTarget) && e.relatedTarget !== btn) close(); });
  addEventListener('scroll', e => { if (!menu.hidden && !menu.contains(e.target)) close(); }, true);
  apply();
})();

// The Version column: one clear answer to "which version do devices get?".
// Managed (pinned): the fixed version with a lock - and an arrow when winget has a newer one to release.
// The winget command: "newest" - devices get whatever winget has (its version today in grey); nothing to release.
const lockSvg = '<svg viewBox="0 0 24 24" width="12" height="12" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="5" y="11" width="14" height="10" rx="2"/><path d="M8 11V7a4 4 0 0 1 8 0v4"/></svg>';
// The version changed in the list (2.39.0): a pencil beside it - not for managed apps in Intune (Release new version
// does that), Microsoft's own apps and Store apps (no version to set).
function versionEditBtn(a) {
  if ((a.managed && a.hasAppId && a.version) || (a.msHint && !a.wingetId) || (a.office && !a.wingetId) || (a.wingetId && isStoreId(a.wingetId))) return '';
  return el('button', { type: 'button', class: 'vedit', 'aria-label': `Change ${a.name}'s version`, title: 'Change the version here', text: '✎',
    onclick: e => { e.stopPropagation(); versionEditInline(e.currentTarget.closest('td'), a); }, ondblclick: e => e.stopPropagation() });
}
function versionEditInline(td, a) {
  const input = el('input', { class: 'vinput mono', value: a.version || '', 'aria-label': `${a.name}: App version`, maxlength: '64', spellcheck: 'false', autocomplete: 'off' });
  let busy = false;
  const finish = async (save, unpin) => {
    if (busy) return; busy = true;
    const v = input.value.trim();
    // 2.62.1: not pinned any more - winget's newest when it installs.
    if (save && unpin && a.version) {
      const r = await api('/api/app-quick', { name: a.name, field: 'appVersion', value: '' });
      if (!r.ok) { busy = false; toast(r.error, true); return; }
      toast(`${a.name}: not pinned - devices install winget's newest.${a.hasAppId ? ' Intune still has the pinned one - send its settings.' : ''}`, false, a.hasAppId ? [{ label: 'Send settings now', run: () => sendSettingsNow([a.name]) }] : []);
      await loadApps(); focusVedit(); return;
    }
    if (save && v && v !== (a.version || '')) {
      // The side panel's quick edit (the same rules: not for managed updates in Intune; a script app's marker follows).
      const r = await api('/api/app-quick', { name: a.name, field: 'appVersion', value: v });
      if (!r.ok) { busy = false; toast(r.error, true); input.focus(); return; }
      if ((r.scripts || []).length) toast(`${a.name}: version ${v}. ${r.scripts.join(', ')} now ${r.scripts.length === 1 ? 'writes' : 'write'} it - build the package again before sending.`, false, [{ label: 'Build and send', run: () => buildAndSend(a.name) }]);
      else toast(`${a.name}: version ${v}.${a.hasAppId ? ' Intune still has the old one - send its settings.' : ''}`, false, a.hasAppId ? [{ label: 'Send settings now', run: () => sendSettingsNow([a.name]) }] : []);
      await loadApps(); focusVedit(); return;
    }
    renderApps(); focusVedit();
  };
  // The field lets the list be drawn again only from here (renderApps waits for it); refused, it is typed in further.
  const done = async (save, unpin) => { const f = document.activeElement; if (f && f.classList.contains('vinput')) f.dataset.done = '1'; try { await finish(save, unpin); } finally { if (f && f.isConnected) delete f.dataset.done; } };
  const focusVedit = () => { const b = document.querySelector(`#gridBody tr[data-name="${CSS.escape(a.name)}"] .vedit`); if (b) b.focus(); };
  input.addEventListener('keydown', e => { e.stopPropagation(); if (e.key === 'Enter') { e.preventDefault(); done(true); } else if (e.key === 'Escape') { e.preventDefault(); done(false); } });
  input.addEventListener('click', e => e.stopPropagation()); input.addEventListener('dblclick', e => e.stopPropagation());
  input.addEventListener('blur', () => setTimeout(() => { if (input.isConnected) done(true); }, 150));
  // A winget app (2.40.2): a list to pick from, as in the side panel - winget's versions newest first, the ones kept from
  // earlier releases, and "Other" to type one. An app of its own: the field.
  if (a.wingetId && !isStoreId(a.wingetId)) {
    const sel = el('select', { class: 'vinput', 'aria-label': `${a.name}: App version` }, el('option', { value: '', text: a.version || 'newest' }), el('option', { value: '', disabled: true, text: 'Asking winget...' }));
    const back = () => { if (sel.isConnected) { sel.dataset.done = '1'; renderApps(); focusVedit(); } };
    sel.addEventListener('keydown', e => { e.stopPropagation(); if (e.key === 'Escape') { e.preventDefault(); back(); } });
    sel.addEventListener('click', e => e.stopPropagation()); sel.addEventListener('dblclick', e => e.stopPropagation());
    sel.addEventListener('blur', () => setTimeout(() => { if (sel.isConnected && document.activeElement !== sel) back(); }, 200));
    sel.addEventListener('change', () => {
      if (sel.value === '__other') { td.replaceChildren(input); input.focus(); input.select(); return; }
      if (sel.value === '__none') { input.value = ''; done(true, true); return; }
      if (sel.value) { input.value = sel.value; done(true); }
    });
    td.replaceChildren(sel); sel.focus();
    api('/api/winget-versions', { id: a.wingetId }).then(r => {
      if (!sel.isConnected) return;
      const opts = [];
      if (r.ok) r.versions.slice(0, 40).forEach((v, i) => { if (v !== a.version) opts.push([v, verOptText(v, i === 0)]); });
      else opts.push(['', `winget: ${r.error}`]);
      for (const v of (a.previousVersions || [])) if (v !== a.version && !opts.some(o => o[0] === v)) opts.push([v, `${v} · kept from an earlier release`]);
      // 2.62.1: back to winget's newest at install time (not for managed updates - they always pin).
      if (a.version && !a.managed) opts.unshift(['__none', 'newest - not pinned (winget\'s newest when it installs)']);
      sel.replaceChildren(el('option', { value: '', text: a.version || 'newest' }), ...opts.map(([v, t]) => el('option', { value: v, text: t, disabled: !v })), el('option', { value: '__other', text: 'Other - type it...' }));
    });
    return;
  }
  td.replaceChildren(input); input.focus(); input.select();
}
// 2.80.41: Releases' "devices on older versions" in the Apps list too - once Releases has read it (no extra reading here).
function olderHint(a, full) {
  const u = typeof updRows !== 'undefined' && updRows.length ? updRows.find(x => x.name === a.name) : null;
  if (full && !u) return el('span', { class: 'muted', text: '-' });
  if (!u || !u.older || !Number(u.older.devices)) return '';
  // Only where Releases offers it (sweep 2.80.41): a package whose detection doesn't compare versions can't be updated this way.
  // A starter app that watches a winget package (2.80.68: TeamViewer) too - its detection wants its scripts' minimum version.
  if (!u.deployed || !(u.managed || (u.refKind === 'package' && !u.detectionProblem) || u.refKind === 'watch')) return '';
  return el('button', { type: 'button', class: 'linkbtn olderhint', text: full ? nWord(Number(u.older.devices), 'device') : `${u.older.devices} older`, title: `${nWord(Number(u.older.devices), 'device')} with an older version (Intune's inventory) - Bring up to date`, onclick: e => { e.stopPropagation(); openOlder(a.name); } });
}
// 2.80.44: Releases in the Apps list - where an app's release stands: the version in release with its ring and verdict,
// "Everyone" once it is out, or why there is nothing to roll out (from Releases' data: read when Releases is opened).
function rolloutCell(a) {
  const u = typeof updRows !== 'undefined' && updRows.length ? updRows.find(x => x.name === a.name) : null;
  if (!a.hasAppId) return el('span', { class: 'muted', text: 'not in Intune' });
  if (!u) return el('span', { class: 'muted', text: typeof updLoading !== 'undefined' && updLoading ? '…' : '-' });
  const p = u.pilot;
  // The notes, most important first. What the old Releases table showed besides (review): the reason a release is on
  // hold or waiting, failed devices (why), the test tenant's gate, the versions it replaced, and its notes (detects no
  // version, download gone, own release rule, released automatically) - failed devices are the Installed column's.
  // One line of them under the release (every row two lines, as Releases' table had); one shows, the rest are one "+N".
  const notes = [];
  if (p && p.reason && ['hold', 'wait'].includes(p.action)) notes.push(el('span', { class: 'relnote why', text: p.reason, title: p.reason }));
  if (u.gate) notes.push(el('span', { class: 'relnote warntext', text: 'test tenant: ' + u.gate, title: `Held back by the test tenant: ${u.gate}` }));
  if (!p && u.managed && typeof selfUpdHint === 'function' && selfUpdHint(u)) notes.push(el('span', { class: 'relnote warntext', text: 'updates itself?', title: `${u.newerDevices} devices have a newer version than ${u.current} (Intune's inventory) - the app probably updates itself.` }));
  // Releases' notes (2.58.0) - sent as a package.
  if (!p && u.managed && u.delivery === 'package') notes.push(el('span', { class: 'relnote', text: 'as a package', title: 'Its installer is in its Intune package (downloaded here and checked against winget\'s SHA256) - the devices don\'t run winget for it.' }));
  if (typeof updNotes === 'function') for (const x of updNotes(u)) if (x.classList.contains('pill') && !/^\+\d+ more$/.test(x.textContent)) notes.push(el('span', { class: 'relnote', text: x.textContent, title: x.title }));
  if ((u.previous || []).length) notes.push(el('span', { class: 'relnote', text: 'replaces ' + u.previous[u.previous.length - 1] + (u.previous.length > 1 ? ` +${u.previous.length - 1}` : ''), title: 'Superseded versions (roll back goes to the last): ' + u.previous.join(', ') }));
  // No note (2.80.68): no empty second line - a lone line sat at the top of the row, the other columns in its middle.
  const line = !notes.length ? '' : el('span', { class: 'rl2' }, ...(notes.length > 2 ? [notes[0], el('span', { class: 'relnote more', text: `+${notes.length - 1} more`, title: notes.slice(1).map(x => x.textContent + ': ' + x.title).join('\n\n') })] : notes.length ? notes : [el('span', { class: 'relnote', text: '\u00a0' })]));
  const cell = (...first) => el('span', { class: 'rollcell' }, el('span', { class: 'rl1' }, ...first), line);
  if (p) {
    const verdict = { promote: ['ok', 'ready'], advance: ['ok', 'ready for next ring'], wait: ['muted', 'waiting'], hold: ['warn', 'on hold'] }[p.action];
    // Every stage in the ring line's tooltip - a narrow window shows only the one it is in.
    const tl = releaseTimeline(p.ring, p.fastTrack, typeof updRings !== 'undefined' ? updRings : null);
    if (tl && tl.children) for (const li of tl.children) li.title = [...tl.children].map(x => x.title).join('\n');
    return cell(el('span', { class: 'mono', text: p.version }), ' ', tl,
      verdict ? el('span', { class: 'pill ' + verdict[0], text: verdict[1], title: p.reason || '' }) : el('span', { class: 'muted', text: '(no counts yet)' }));
  }
  if (!u.managed) return cell(el('span', { class: 'muted', text: { winget: 'winget\'s newest', office: 'channel', store: 'Store', noversion: 'no version' }[u.refKind] || 'not managed', title: 'Updates aren\'t managed - turn them on to release versions to the pilot first' }));
  // 2.80.56: no release running - quiet words, not a green pill on every row (only a running release stands out).
  return cell(el('span', { class: 'muted', text: 'everyone', title: 'No release running - every group has the pinned version' }), u.available ? el('span', { class: 'pill info newer', text: '→ ' + u.available, title: `${u.available} is ready to release` }) : '');
}
function versionCell(a) {
  const pilot = a.pilotVersion ? el('span', { class: 'pill warn newer', text: 'pilot ' + a.pilotVersion, title: `${a.pilotVersion} is released to the pilot groups. Its Versions (side panel) - Promote gives it to everyone.` }) : '';
  if (a.msHint && !a.wingetId) return [el('span', { class: 'muted', text: '-', title: a.msHint })];
  if (a.office && !a.wingetId) return [el('span', { class: 'muted', text: 'Microsoft 365', title: 'Microsoft updates it on its update channel - no version to set.' })];
  if (a.wingetId && isStoreId(a.wingetId)) return [el('span', { class: 'muted', text: 'Store', title: 'The Microsoft Store installs and updates it - no version to set.' })];
  // An own package watching a winget package (2.36.0): an arrow when winget has a newer one - Get new installer fetches it.
  const watched = !a.wingetId && a.watchWinget && a.newerOnWinget && !pilot ? el('span', { class: 'pill info newer', text: '→ ' + a.wingetVersion, title: `winget (${a.watchWinget}) has ${a.wingetVersion} - More > Get new installer puts it in its folder, then release it.` }) : '';
  if (!a.wingetId) return a.version ? [el('span', { class: 'vpin', title: `Its package installs ${a.version} - a new installer goes out with Release new version (managed) or Package + Send.` }, a.version), pilot, watched]
    : [el('span', { class: 'muted', text: 'not set', title: 'No App version yet. The editor shows the installer version in its package folder (App), where it is set - or the side panel\'s Version field.' })];
  if (a.managed) {
    // Orange only when it matters (2.38.67): an app in Intune without its version - a new one says so in its Stage already.
    if (!a.version) return [el('span', { class: a.hasAppId ? 'vwarn' : 'muted', text: 'not pinned yet', title: a.hasAppId ? 'Managed updates, but no App version yet: Pin winget\'s newest version - until then it installs the newest.' : "Managed updates need the version to pin before it can be sent to Intune: Set version (winget's current one)." })];
    const lock = el('span', { class: 'vlock' }); lock.innerHTML = lockSvg;
    return [el('span', { class: 'vpin', title: `Pinned: devices install exactly ${a.version}. A new version reaches them only when it's released, ${releaseRoute()}.` }, lock, a.version), pilot,
      !pilot && a.newerOnWinget ? el('span', { class: 'pill info newer', text: '→ ' + a.wingetVersion, title: `winget offers ${a.wingetVersion} - ${a.hasAppId ? `Release new version sends it ${releaseRoute()}` : "Pin winget's newest version pins it instead"}.` }) : ''];
  }
  return [el('span', { class: 'vnewest', title: `Not pinned: devices get whatever winget has when they install${a.wingetVersion ? ` (${a.wingetVersion} at the last check)` : ''}. Turn managed updates on to pin a version and release new ones to the pilot groups first.` }, 'newest',
    a.wingetVersion ? el('span', { class: 'muted vnow', text: ` · ${a.wingetVersion}` }) : '')];
}

// A "Pick..." list beside a version field: winget's versions, newest first (asked when it's opened, per Winget ID).
// A dropdown of its own - a browser's suggestion list filters by what's typed, so a filled field would offer only itself.
function verPicker(selId, inputId, wingetId) {
  const sel = $(selId); let loadedFor = '';
  const load = async () => {
    const id = wingetId(); if (!id || isStoreId(id) || loadedFor === id) return;
    loadedFor = id; sel.replaceChildren(el('option', { value: '', text: 'Asking winget...' }));
    const r = await api('/api/winget-versions', { id });
    if (!r.ok) { loadedFor = ''; sel.replaceChildren(el('option', { value: '', text: 'Pick...' }), el('option', { value: '', disabled: true, text: `winget: ${r.error}` })); return; }
    sel.replaceChildren(el('option', { value: '', text: 'Pick...' }), ...r.versions.slice(0, 60).map((v, i) => el('option', { value: v, text: i === 0 ? `${v} - newest` : v })));
  };
  sel.addEventListener('pointerdown', load); sel.addEventListener('focus', load);
  sel.addEventListener('change', () => { if (sel.value) { const f = $(inputId); f.value = sel.value; f.dispatchEvent(new Event('input', { bubbles: true })); } sel.value = ''; });
  return { reset: () => { loadedFor = ''; sel.replaceChildren(el('option', { value: '', text: 'Pick...' })); }, hide: on => { sel.hidden = on; } };
}
const appVerPick = verPicker('mAppVersionPick', 'mAppVersion', () => $('aWinget').value.trim());
const relVerPick = verPicker('relVersionPick', 'relVersion', () => { const a = apps.find(x => x.name === relName); return a && relInfo && relInfo.kind !== 'package' ? a.wingetId : ''; });
$('aWinget').addEventListener('input', () => { appVerPick.reset(); appVerPick.hide(!$('aWinget').value.trim() || isStoreId($('aWinget').value.trim())); });

// Publisher, owner and developer: the names the catalog already uses, to pick (typing a new one still works).
let catValuesAt = 0;
async function fillCatalogValues() {
  if (Date.now() - catValuesAt < 30000) return; catValuesAt = Date.now();
  const r = await api('/api/catalog-values'); if (!r.ok) return;
  for (const [list, vals] of [['pubList', r.publisher], ['ownerList', r.owner], ['devList', r.developer]]) $(list).replaceChildren(...vals.map(v => el('option', { value: v })));
}
for (const id of ['mPublisher', 'mOwner', 'mDeveloper', 'bPublisher', 'bOwner', 'bDeveloper', 'aiPublisher', 'asPublisher', 'apVendor']) $(id).addEventListener('focus', fillCatalogValues);

// App ID: picked, not typed - a typo would link the app to the wrong Intune app (or none).
function fillAppLink() {
  const sel = $('aAppLink'), cur = $('aAppId').value.trim();
  const known = typeof intuneOnly === 'function' ? intuneOnly().win : [];
  sel.replaceChildren(el('option', { value: '', text: cur ? 'Change...' : 'Link...' }),
    ...(cur ? [el('option', { value: '__unlink', text: 'Unlink (Send to Intune then creates a new app)' })] : []),
    ...(known.length ? [el('optgroup', { label: 'Windows apps in Intune the catalog doesn\'t manage' }, ...known.slice().sort((x, y) => x.name.localeCompare(y.name)).map(x => el('option', { value: x.id, text: x.name })))] : []),
    el('option', { value: '__type', text: 'Type or paste an App ID...' }));
}
$('aAppLink').addEventListener('focus', fillAppLink);
$('aAppLink').addEventListener('pointerdown', fillAppLink);
$('aAppLink').addEventListener('change', () => {
  const v = $('aAppLink').value, f = $('aAppId');
  if (v === '__unlink') { f.value = ''; editorIntuneType = ''; }
  else if (v === '__type') { f.readOnly = false; f.focus(); f.select(); }
  // Linked to an app in Intune: its own type, as Intune has it (review 2.38.74: the list holds Store, Microsoft 365,
  // MSI and Edge apps too - each was taken for a Win32 app).
  else if (v) { f.value = v; editorIntuneType = linkedIntuneType(v); editorSrcAtOpen = editorSrc; }
  $('aAppLink').value = '';
  f.dispatchEvent(new Event('input', { bubbles: true }));
  showSrc();
});
$('aAppId').addEventListener('blur', () => { $('aAppId').readOnly = true; });
// A typed App ID: its type looked up the same way, then what it can be shown again.
$('aAppId').addEventListener('change', () => { editorIntuneType = linkedIntuneType($('aAppId').value); editorSrcAtOpen = editorSrc; showSrc(); });

// Restored from the tray (sweep 2.80.38): on the tab it was left on.
$('dlgRecent').addEventListener('wcrestore', () => { if (actTab === 'changes') openRecent(); else actShow(actTab); });

// The header's checkbox: every app in this view, or none.
(function pickAllBox() {
  const th = document.querySelector('#grid th[data-sort="name"]');
  const cb = el('input', { type: 'checkbox', id: 'pickAll', class: 'rowpick', 'aria-label': 'Select every app in this view', title: 'Select every app in this view, or none',
    onclick: e => { e.stopPropagation(); const on = e.target.checked; for (const n of visible) { if (on) selected.add(n); else selected.delete(n); } syncSel(); updateActions(); } });
  th.prepend(cb);
})();

// Reload: the catalog, and Intune's App IDs and install state, read again.
$('btnAppsReload').addEventListener('click', async () => {
  const b = $('btnAppsReload'); b.disabled = true; b.classList.add('spin');
  // A fresh start (2.38.62): the ticks go - an action afterwards mustn't hit apps ticked before the reload.
  selected.clear(); lastClicked = null; renderApps(); updateActions();
  // In Releases mode it reads Intune's counts too (2.80.45: one Reload in the toolbar).
  try { await Promise.all([loadApps(), loadIntuneIds(true), loadState(), ...($('grid').classList.contains('relmode') && typeof loadUpdates === 'function' ? [loadUpdates(true)] : [])]); toast('Read again.'); } finally { b.disabled = false; b.classList.remove('spin'); }
});

// Fill in details: the Intune fields still empty, from winget (and the owner from Settings) - the catalog only;
// for apps already in Intune, Changes to send then offers the send.
async function fillDetails(names) {
  const all = !names.length;
  if (all && !(await ask('Fill in the missing details of every Winget app?\n\nPublisher, description, information and privacy links and developer come from winget, the owner from Settings - only where a field is still empty. The App version is never changed. winget is asked once per app, which takes a moment.', { ok: 'Fill them in' }))) return;
  toast(`Asking winget about ${all ? 'every Winget app' : nWord(names.length, 'app')}...`);
  const r = await api('/api/fill-details', { names });
  if (!r.ok) { toast(r.error, true); return; }
  await loadApps();
  const n = r.filled.length, sent = r.filled.filter(f => (apps.find(a => a.name === f.name) || {}).hasAppId).map(f => f.name);
  const msg = n ? `Filled in ${n} of ${nWord(r.asked, 'app')}: ${r.filled.slice(0, 4).map(f => `${f.name} (${f.fields.join(', ')})`).join('; ')}${n > 4 ? '; ...' : ''}.` : `Nothing to fill in - the ${nWord(r.asked, 'app')} have their details already, or winget has none.`;
  const failed = r.failed.length ? ` Not asked or unknown to winget: ${r.failed.slice(0, 4).join('; ')}${r.failed.length > 4 ? '; ...' : ''}.` : '';
  // What winget's entries don't have - Home stops asking for it; it can still be typed in the editor.
  const lack = (r.lacking || []).length ? ` winget has no ${r.lacking.slice(0, 4).map(l => `${l.fields.join(', ')} for ${l.name}`).join('; ')}${r.lacking.length > 4 ? '; ...' : ''} - type ${r.lacking.length === 1 && r.lacking[0].fields.length === 1 ? 'it' : 'them'} in the editor if you want them.` : '';
  toast(msg + failed + lack + (sent.length ? ` ${sent.length} of them are in Intune - send their settings.` : ''), !!r.failed.length && !n,
    [n ? undoAction() : null, sent.length ? { label: 'Send settings', run: () => sendSettingsNow(sent) } : null]);
}

// The editor's Fill from winget: the empty Intune details filled from winget - into the form, saved with Save.
$('btnFillWinget').addEventListener('click', async () => {
  const b = $('btnFillWinget'), id = $('aWinget').value.trim();
  if (!id) return;
  const mine = editorOpened;
  b.disabled = true; const label = b.textContent; b.textContent = 'Asking winget...';
  try {
    const r = await api('/api/fill-preview', { id, name: $('aName').value.trim(), publisher: $('mPublisher').value, description: $('mDescription').value, informationUrl: $('mInformationUrl').value, privacyUrl: $('mPrivacyUrl').value, developer: $('mDeveloper').value, owner: $('mOwner').value });
    if (mine !== editorOpened) return;
    if (!r.ok) { toast(r.error, true); return; }
    const ids = { publisher: 'mPublisher', description: 'mDescription', informationUrl: 'mInformationUrl', privacyUrl: 'mPrivacyUrl', developer: 'mDeveloper', owner: 'mOwner' };
    const done = Object.entries(r.fill || {}).filter(([k]) => ids[k]).map(([k, v]) => { const f = $(ids[k]); f.value = v; f.dispatchEvent(new Event('input', { bubbles: true })); f.classList.add('justfilled'); setTimeout(() => f.classList.remove('justfilled'), 1600); return fieldLabelFor(k); });
    toast(done.length ? `Filled from winget: ${done.join(', ')} - Save keeps it.` : 'Nothing to fill - these fields have values already, or winget has none for them.');
  } finally { b.disabled = false; b.textContent = label; }
});
function fieldLabelFor(k) { return { publisher: 'publisher', description: 'description', informationUrl: 'information URL', privacyUrl: 'privacy URL', developer: 'developer', owner: 'owner' }[k] || k; }
// Shown for a Winget app only (the button needs an ID to ask winget about).
const fillBtnSync = () => { $('btnFillWinget').hidden = !$('aWinget').value.trim(); };
$('aWinget').addEventListener('input', fillBtnSync);
$('dlgApp').addEventListener('focusin', fillBtnSync);
// Batch edit brought back from the tray: a preview made before may be out of date (the apps changed meanwhile).
$('dlgBatch').addEventListener('wcrestore', () => { if (!$('batchPreview').hidden) batchReset(); });

// ---------------------------------------------------------------- product code: detection and uninstall
// An MSI app is found by its product code and removed by it. After an update (a new MSI) both must be the new one:
// detection on the old code says "not installed" for ever, an uninstall with the old one removes nothing. Not tied
// together silently (they can differ on purpose) - the editor says when they differ and offers either one.
const guidRx = /\{?[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}\}?/;
const normGuid = g => { const m = String(g || '').match(guidRx); return m ? '{' + m[0].replace(/[{}]/g, '').toUpperCase() + '}' : ''; };
function checkProductCodes() {
  const box = $('xPcNote'); if (!box) return;
  const det = $('xType').value === 'Msi' ? normGuid($('xProductCode').value) : '';
  const un = $('mUninstallCommand').value, inUn = /msiexec/i.test(un) ? normGuid(un) : '';
  const was = box.hidden;
  box.hidden = !(det && inUn && det !== inUn);
  // The checklist names it too (it is visible on every page of the editor).
  if (was !== box.hidden && typeof updateReady === 'function') setTimeout(updateReady, 0);
  if (box.hidden) return;
  $('xPcText').textContent = `The uninstall command removes ${inUn}, but detection looks for ${det}. After an MSI update both should be the new product code.`;
  $('btnPcToUninst').textContent = `Uninstall ${det}`; $('btnPcToUninst').title = `Put ${det} into the uninstall command too`;
  $('btnPcToDet').textContent = `Detect ${inUn}`; $('btnPcToDet').title = `Look for ${inUn} in the detection rule too`;
}
$('btnPcToUninst').addEventListener('click', () => {
  const f = $('mUninstallCommand'), det = normGuid($('xProductCode').value);
  f.value = f.value.replace(guidRx, det); f.dispatchEvent(new Event('input', { bubbles: true }));
  if (window.refreshBlocks) refreshBlocks();
  checkProductCodes();
});
$('btnPcToDet').addEventListener('click', () => {
  const f = $('xProductCode'); f.value = normGuid($('mUninstallCommand').value); f.dispatchEvent(new Event('input', { bubbles: true }));
  if (window.refreshDetectionBlocks) refreshDetectionBlocks();
  checkProductCodes();
});
// 2.68.0: an MSI product code changes with each version of most apps - an app that updates itself (M-Files, Zoom) then
// has a newer version with another code on a device, which isn't detected: Intune installs again and fails ("a newer
// version is installed"). Said under the rule - firmly when this catalog has seen the code change - with the way out.
let selfSeq = 0, selfTimer = 0;
async function checkSelfUpdating() {
  const box = $('xSelfNote'); if (!box) return;
  if ($('xType').value !== 'Msi' || !editingName) { box.hidden = true; return; }
  const seq = ++selfSeq;
  const r = await api('/api/msi-detection-advice', { name: editingName, code: normGuid($('xProductCode').value) });
  if (seq !== selfSeq || $('xType').value !== 'Msi') return;
  if (!r.ok) { box.hidden = true; return; }
  const n = (r.codes || []).length;
  box.classList.toggle('warn', n > 1);
  $('xSelfText').textContent = n > 1
    ? `This app has had ${n} product codes in this catalog - each version brings a new one. A PC with a newer version (one the app installed itself, as M-Files or Zoom do) has another code: it isn't detected, and Intune installs again and fails. Detecting by the name Windows lists ("${r.name}") and the version finds this version or newer, whatever its code.`
    : `If the app updates itself, a newer version usually has another product code - a PC with it isn't detected, and Intune installs again and fails. Detecting by the name Windows lists ("${r.name}") and the version finds this version or newer.`;
  box.hidden = false;
}
function checkSelfSoon() { clearTimeout(selfTimer); selfTimer = setTimeout(checkSelfUpdating, 300); }
$('xType').addEventListener('change', checkSelfSoon);
$('xProductCode').addEventListener('input', checkSelfSoon);
$('btnDetByName').addEventListener('click', async e => {
  const ver = ['greaterThanOrEqual', 'equal', 'greaterThan'].includes($('xOperator').value) ? $('xValue').value.trim() : '';
  // For the app it was asked for (sweep 2.72.0): another opened meanwhile doesn't get its script.
  const forApp = editingName, btn = e.currentTarget; btn.disabled = true;
  let r; try { r = await api('/api/msi-detection-advice', { name: forApp, code: normGuid($('xProductCode').value), make: true, version: ver }); } finally { btn.disabled = false; }
  if (editingName !== forApp) return;
  if (!r.ok) { toast(r.error, true); return; }
  $('xType').value = 'Script'; $('xScript').value = r.script; showDetFields();
  for (const id of ['xType', 'xScript']) $(id).dispatchEvent(new Event('input', { bubbles: true }));
  $('xType').dispatchEvent(new Event('change', { bubbles: true }));
  toast(`Detected by "${r.name}" ${ver ? `${ver} or newer` : 'in any version'} now - Save, then Send settings (no new package needed). The uninstall command still names one product code: it removes only that version.`);
});
$('appForm').addEventListener('input', checkProductCodes);
$('appForm').addEventListener('change', checkProductCodes);

// Duplicate an app (2.35.0): its settings and groups under a new name - not its App ID, releases or package files.
// Get new installer (2.36.0): winget's newest installer of the package it watches, SHA256-checked, into its folder - then the release.
async function fetchWatched(name) {
  toast(`Asking winget about ${name}'s newest installer...`);
  const c = await api('/api/watch-check', { name });
  if (!c.ok) { toast(c.error, true); return; }
  if (!c.newer) { toast(`winget's newest is ${c.latest} - ${c.folderVersion ? `the installer in the folder is ${c.folderVersion}` : `the app is ${c.current || 'on no version yet'}`}. Nothing newer to get.`); return; }
  if (!(await ask(`Get ${name}'s new installer?\n\nwinget has ${c.latest} (the app: ${c.current || 'no version'}${c.folderVersion ? `, its folder: ${c.folderVersion}` : ''}). It is downloaded from\n${c.url}\nand used only if it is an installer of the same type with the SHA256 winget gives${c.signerCheck ? ', signed by the same publisher as the one there' : " (its signature can't be checked here - Windows does that)"}${c.file ? ` - it replaces ${c.file}, so the commands still find it` : ''}.`, { ok: 'Get it' }))) return;
  toast(`Downloading ${c.latest}...`);
  const r = await api('/api/watch-fetch', { name });
  if (!r.ok) { toast(r.error, true); return; }
  await loadApps();
  if (r.managed) { toast(`${r.version} is in its folder (${r.file}) - release it ${releaseRoute()}.`); openRelease(name); }
  else toast(`${r.version} is in its folder (${r.file}). Set the App version to ${r.version} (the editor), then build the package and send it.`, false, [{ label: 'Open it', run: () => openEditor(name) }]);
}
async function duplicateApp(name) {
  let n = 2; while (apps.some(a => a.name.toLowerCase() === `${name} (${n})`.toLowerCase())) n++;
  const newName = await ask(`Duplicate ${name}\n\nA new app with its settings and groups (commands, detection, requirements, return codes, icon). Not its App ID, releases or package files - it is new to Intune. The name of the new app:`, { ok: 'Duplicate', input: `${name} (${n})`, danger: false });
  if (!newName) return;
  const r = await api('/api/app-duplicate', { name, newName: String(newName).trim() });
  if (!r.ok) { toast(r.error, true); return; }
  await loadApps(); selected.clear(); selected.add(r.name); renderApps(); updateViewButtons();
  toast(`${r.name} is a copy of ${name} - change what differs.`, false, [{ label: 'Open it', run: () => openEditor(r.name) }]);
  openEditor(r.name);
}

// ---------------------------------------------------------------- Apps > Uninstalls (2.80.60)
// Every uninstall in one place: a program taken off devices ("Remove ..." - its install is the removal, so its installed
// devices are the ones it is gone from), a catalog app with an Uninstall group (only those groups' members counted, read
// by the server), an app being retired. Each with how far it is and its next step.
let unItems = null, unOnly = '', unLoading = false, unRetired = null, unError = '', unRetiredError = '';
// 2.80.86: a retirement started, finished or an app restored - the list is read again (it kept the row from before).
function uninstallsChanged() { unItems = unRetired = null; if (!$('viewUninstalls').hidden) openUninstalls(); }
const isRemovalApp = a => /^Remove\s/i.test(a.name || '') && !a.wingetId && !a.office && !a.msHint;
function unRemovalItems() {
  return apps.filter(isRemovalApp).map(a => { const c = instCounts && instCounts[a.name];
    const p = c ? { total: (c.installed || 0) + (c.failed || 0) + (c.pending || 0) + (c.notInstalled || 0), removed: c.installed || 0, failed: c.failed || 0, pending: (c.pending || 0) + (c.notInstalled || 0) } : null;
    if (p) p.done = !!p.total && p.removed === p.total;
    return { name: a.name, kind: 'removal', groups: [...(a.requiredFor || [])], inIntune: !!a.hasAppId, progress: p, note: a.hasAppId ? '' : 'Not in Intune yet - send it to take the program off its devices.' }; });
}
async function openUninstalls(fresh) {
  const body = $('unRows');
  if (unLoading) return;
  if (!unItems || fresh) {
    unLoading = true; body.replaceChildren(el('tr', {}, el('td', { colspan: 5, class: 'muted', text: 'Reading the install status from Intune...' })));
    try { if (typeof loadInstallCounts === 'function' && !instCounts) await loadInstallCounts(false); const r = await api('/api/uninstalls', {}); unItems = r.ok ? r.items : null; unError = r.ok ? '' : r.error; }
    finally { unLoading = false; }
  }
  if (!unRetired || fresh) { const r = await api('/api/retired-list'); unRetired = r.ok ? r.apps : null; unRetiredError = r.ok ? '' : r.error; }
  drawUninstalls();
}
function drawUninstalls() {
  const all = [...unRemovalItems(), ...(unItems || [])];
  // Running (2.80.68): work left - an uninstall group with nobody in it isn't (it counted, and the tab said 3 for one).
  const left = x => x.progress && !x.progress.done && !x.progress.empty && x.progress.total > 0;
  const sum = k => all.reduce((n, x) => n + ((x.progress && x.progress[k]) || 0), 0);
  const kinds = { removal: ['info', 'Program off devices'], group: ['warn', 'Uninstall group'], retire: ['err', 'Retire'], retired: ['muted', 'Retired'] };
  const nRun = all.filter(x => !x.progress || left(x)).length;
  const views = [['', `All ${all.length}`], ['running', `${nRun} running`], ['done', `${all.filter(x => x.progress && x.progress.done).length} done`], ['failed', `${all.filter(x => x.progress && x.progress.failed).length} with failures`], ['retired', `${(unRetired || []).length} retired`]];
  $('unChips').replaceChildren(...views.map(([k, t]) => el('button', { type: 'button', class: 'chip', 'aria-pressed': String(unOnly === k), text: t, onclick: () => { unOnly = k; drawUninstalls(); } })));
  const n = nRun; $('segUninstallsN').textContent = n ? String(n) : ''; $('segUninstallsN').hidden = !n;
  // Retired (2.80.62): the apps retired already - archived, out of Intune; Restore brings one back (the Retired apps dialog before).
  const retiredRows = (unRetired || []).map(x => ({ kind: 'retired', name: x.name || x.id, id: x.id, since: x.retired, groups: [], progress: null, done: true }));
  const shown = unOnly === 'retired' ? retiredRows : all.filter(x => unOnly === 'running' ? !x.progress || left(x) : unOnly === 'done' ? x.progress && x.progress.done : unOnly === 'failed' ? x.progress && x.progress.failed : true);
  // A read that failed is said, not shown as none (2.80.86) - under the rows that are known, too.
  const unFailed = unOnly === 'retired' ? unRetiredError : unError;
  const bar = p => { const t = Math.max(1, p.total); return el('span', { class: 'unbar', 'aria-hidden': 'true' }, el('i', { style: `width:${Math.round(100 * p.removed / t)}%` }), el('b', { style: `left:${Math.round(100 * p.removed / t)}%;width:${Math.round(100 * p.failed / t)}%` })); };
  const step = x => {
    const b = (text, title, run, cls) => el('button', { type: 'button', class: 'btn small' + (cls ? ' ' + cls : ''), text, title, onclick: run });
    if (x.kind === 'retired') return b('Restore', 'Back in the catalog - not in Intune and without groups (its History shows them)', () => restoreRetired(x));
    if (x.kind === 'retire') return x.progress && x.progress.done ? b('Finish retire...', 'Every device reports it gone - delete it from Intune and archive it', () => openRetire(x.name), 'primary') : b('Retire...', 'How far it is, device by device', () => openRetire(x.name));
    if (x.progress && x.progress.failed) return b('See why...', 'The devices where the uninstall failed, with what Intune says', () => openStatus(x.name), 'primary');
    if (!x.inIntune) return b('Send to Intune...', 'Nothing is uninstalled until it is in Intune', () => openDeploy([x.name]));
    return b(x.kind === 'removal' ? 'Add devices...' : 'Groups...', x.kind === 'removal' ? 'Its group in the editor - the devices to take the program off' : 'Its uninstall groups in the editor', () => editAt(x.name, 'assign'));
  };
  $('unRows').replaceChildren(...(shown.length ? shown.map(x => el('tr', {},
    el('td', {}, x.kind === 'retired' ? el('span', { text: x.name }) : el('button', { type: 'button', class: 'linkish', text: x.name, title: 'Its page', onclick: () => openAppPage(x.name) }), el('span', { class: 'why', text: x.kind === 'retired' ? `retired ${x.since || ''} - archived, out of Intune` : x.kind === 'retire' ? `being retired since ${x.since || '?'}` : x.kind === 'removal' ? 'its own uninstaller, every version' : 'its uninstall command, on these groups' })),
    el('td', {}, el('span', { class: 'pill ' + kinds[x.kind][0], text: kinds[x.kind][1] })),
    el('td', {}, ...(x.groups.length ? x.groups.slice(0, 3).map(g => el('span', { class: 'gchip', text: g })) : [el('span', { class: 'muted', text: '-' })]), x.groups.length > 3 ? el('span', { class: 'muted', text: ` +${x.groups.length - 3}` }) : ''),
    el('td', { class: 'unprog' }, x.progress && x.progress.empty ? el('span', { class: 'muted', text: 'nobody in its uninstall group', title: 'Nothing to uninstall - add devices or users to its uninstall group (Groups...)' }) : x.progress ? [bar(x.progress), el('span', { text: `${x.progress.removed} of ${x.progress.total} removed` }), el('span', { class: 'muted', text: [x.progress.failed ? ` · ${x.progress.failed} failed` : '', x.progress.pending ? ` · ${x.progress.pending} pending` : '', x.progress.still ? ` · ${x.progress.still} still have it` : '', x.progress.done ? ' · done' : ''].join('') })] : el('span', { class: 'muted', text: x.note || (instErr ? `not read: ${instErr}` : 'not read yet') })),
    el('td', { class: 'unstep' }, step(x)))).concat(unFailed ? [el('tr', {}, el('td', { colspan: 5, class: 'formerror', text: `The others weren't read: ${unFailed} - Refresh tries again.` }))] : []) : [el('tr', {}, el('td', { colspan: 5 }, unFailed ? el('span', { class: 'formerror', text: `Not read: ${unFailed} - Refresh tries again.` }) : el('div', { class: 'empty' }, el('h2', { text: unOnly ? 'None of these' : 'No uninstalls' }), el('p', { class: 'muted', text: 'Take a program off devices from Devices > Software (Remove from devices), or an app off some devices from its More > Remove... > Uninstall on some devices.' }))))]));
}
$('btnUnRefresh').addEventListener('click', () => openUninstalls(true));
