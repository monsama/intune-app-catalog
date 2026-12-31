// Intune App Catalog - web interface: the Groups page.
// Loaded after core.js (shared helpers and state); app.js starts the page.
'use strict';

// ---------------------------------------------------------------- groups
// groups: the catalog's groups; entra: name (lower case) -> id for those Entra ID has, or null while unknown.
// gSel: the names selected in the list (several with Ctrl/Shift); group: the one open on the right.
let groups = [], groupsLoaded = false, group = null, toAdd = new Map();
let entra = null, entraNote = '', gSel = new Set(), gLast = null, favs = [];
const ROLES = { requiredFor: 'Required', availableFor: 'Available', uninstallFor: 'Uninstall', excludeFor: 'Excluded' };
const roleField = role => Object.keys(ROLES).find(k => ROLES[k] === role);
const lc = s => String(s).toLowerCase();
const isFav = name => favs.some(f => lc(f) === lc(name));
// In Entra ID? true / false, or null when not known yet. Both lists count: the catalog's groups that were found, and
// the "All groups in Entra ID" search - a group the catalog doesn't use is in Entra ID too (2.38.8: two such groups
// selected offered "Create 1" and "Delete 1...").
// 2.38.12: the search's hits only count in that view (left over, they'd outlive a delete); there, a group the catalog
// doesn't use is unknown rather than missing.
const inEntra = name => {
  const k = lc(name);
  if (entraMode()) return (entraHits || []).some(h => lc(h.name) === k) || (entra && entra.has(k)) ? true : null;
  return entra ? entra.has(k) : null;
};
async function loadGroups() {
  groupsLoaded = true;
  const r = await api('/api/groups');
  if (!r.ok) { toast(r.error, true); return; }
  groups = r.groups || [];
  favs = r.favorites || [];
  const keep = new Set(groups.map(g => lc(g.name)));
  for (const n of [...gSel]) if (!keep.has(lc(n))) gSel.delete(n);
  // Nothing in the catalog names a group yet: start on all of Entra ID's groups instead of an empty list.
  if (!groups.length && !$('groupShow').value) $('groupShow').value = 'entra';
  if (entraMode()) searchEntraGroups();
  // Not connected and no group in the catalog: nothing here can work yet - one message instead of controls.
  const noconn = !!(state && !state.configured && !state.testMode) && !groups.length;
  $('viewGroups').classList.toggle('noconn', noconn);
  $('groupEmpty').querySelector('h2').textContent = noconn ? 'Groups needs the connection' : 'Pick a group';
  $('groupEmptyText').textContent = noconn ? 'Searching, creating and deleting groups goes through Entra ID. Set up the connection first - the groups your apps use then show here, with whether Entra ID has them.' : groupEmptyDefault;
  $('btnGroupsSetup').hidden = !noconn;
  renderGroupList();
  loadGroupsStatus();
}
async function loadGroupsStatus() {
  if (!entraMode()) $('groupStatusNote').textContent = 'Checking Entra ID...';
  const r = await api('/api/groups-status');
  entra = null;
  if (r.ok && r.state === 'ok') {
    entra = new Map((r.found || []).map(f => [lc(f.name), f.id]));
    const missing = groups.filter(g => !entra.has(lc(g.name))).length;
    entraNote = missing ? `${missing} of ${groups.length} not in Entra ID` : groups.length ? 'All in Entra ID' : '';
  } else entraNote = r.ok && r.state === 'none' ? '' : 'Entra ID not checked: ' + (r.error || r.state || '');
  if (!entraMode()) { $('groupStatusNote').textContent = entraNote; $('groupStatusNote').title = entraNote; }
  renderGroupList();
}
// "All groups in Entra ID": what the server found for the search text (name contains it; * is a wildcard).
let entraHits = null, entraInfo = '', entraErr = '', entraSeq = 0, entraTimer = 0;
const entraMode = () => $('groupShow').value === 'entra';
async function searchEntraGroups(fresh) {
  const seq = ++entraSeq, q = $('groupSearch').value.trim();
  $('groupStatusNote').textContent = 'Searching Entra ID...';
  const r = await api('/api/group-search', { q, fresh: !!fresh });
  if (seq !== entraSeq || !entraMode()) return;
  if (!r.ok) { entraHits = []; entraInfo = r.error; entraErr = r.error; $('groupStatusNote').textContent = ''; /* the list says it */ renderGroupList(); return; }
  entraHits = r.groups;
  entraErr = ''; entraInfo = `${r.matches} of ${nWord(r.total, 'group')}${r.matches > r.groups.length ? ` - first ${r.groups.length} shown, type more to narrow` : ''} - read ${r.at}`;
  $('groupStatusNote').textContent = entraInfo; $('groupStatusNote').title = entraInfo;
  renderGroupList();
}
function showEntraSearch() {
  if (!entraMode()) { $('groupShow').value = 'entra'; entraHits = null; }
  renderGroupList(); searchEntraGroups();
}
// 2.80.39: what a catalog group is for - its app's standard group, an update group (Settings' name pattern), a pilot or
// ring group, a test group, a "Remove ..." app's group. A group can be more than one.
function groupKinds(g) {
  const n = lc(g.name), k = new Set();
  if ((typeof apps !== 'undefined' ? apps : []).some(a => (a.stdAssigned || []).some(s => lc(s.name || s) === n))) k.add('standard');
  const pat = (typeof prefs !== 'undefined' && prefs && prefs.releasePolicy && prefs.releasePolicy.OlderGroupName) || '{app}-update';
  const re = new RegExp('^' + lc(pat).split('{app}').map(x => x.replace(/[.+?^${}()|[\]\\*]/g, '\\$&')).join('.+') + '$');
  if (re.test(n)) k.add('update');
  const pf = typeof prefs !== 'undefined' && prefs ? prefs : null;
  const rings = [...(pilotGroupsKnown || []), ...((pf && pf.pilotGroups) || []), ...((pf && pf.releaseRings) || []).flatMap(r => r.groups || []), ...((typeof updRingGroups !== 'undefined' && updRingGroups) || []).flat()];
  if (rings.some(p => lc(p) === n)) k.add('pilot');
  if (/(^|[-_. ])test([-_. ]|$)/.test(n)) k.add('test');
  if ((g.uses || []).some(u => /^Remove /.test(u.app || ''))) k.add('removal');
  return k;
}
function visibleGroups() {
  if (entraMode()) return (entraHits || []).map(h => ({ name: h.name, apps: h.apps, uses: [], kind: h.kind, entraId: h.id }));
  const q = lc($('groupSearch').value.trim()), show = $('groupShow').value;
  const re = q.includes('*') ? new RegExp('^' + q.split('*').map(x => x.replace(/[.+?^${}()|[\]\\]/g, '\\$&')).join('.*') + '$') : null;
  // 2.80.8: the empty ones (Home's health line opens this) - from the check Apps and Home read.
  if (show === 'empty') return groups.filter(g => (!q || (re ? re.test(lc(g.name)) : lc(g.name).includes(q))) && typeof groupReach !== 'undefined' && groupReach && groupReach.empty.has(lc(g.name)));
  // 2.80.41: the favourites - every one, also those no app uses yet (so they can be taken off here too).
  if (show === 'fav') return favs.filter(f => !q || (re ? re.test(lc(f)) : lc(f).includes(q))).map(f => groups.find(g => lc(g.name) === lc(f)) || { name: f, uses: [], apps: [] }).sort((p, q2) => p.name.localeCompare(q2.name));
  // Pilot and ring groups (sweep 2.80.43): every one set in Settings > Releases, also when no catalog app has it (a pilot
  // group is given to a release, not to the app - it wasn't listed at all).
  if (show === 'kind:pilot') {
    const pf = typeof prefs !== 'undefined' && prefs ? prefs : null;
    const names = [...new Set([...(pilotGroupsKnown || []), ...((pf && pf.pilotGroups) || []), ...((pf && pf.releaseRings) || []).flatMap(r => r.groups || []), ...((typeof updRingGroups !== 'undefined' && updRingGroups) || []).flat()].filter(Boolean).map(n => String(n)))];
    const rows = names.map(n => groups.find(g => lc(g.name) === lc(n)) || { name: n, uses: [], apps: [] });
    return rows.filter(g => !q || (re ? re.test(lc(g.name)) : lc(g.name).includes(q))).sort((p, q2) => p.name.localeCompare(q2.name));
  }
  if (show.startsWith('kind:')) return groups.filter(g => (!q || (re ? re.test(lc(g.name)) : lc(g.name).includes(q))) && groupKinds(g).has(show.slice(5)));
  return groups.filter(g => (!q || (re ? re.test(lc(g.name)) : lc(g.name).includes(q))) && (!show || !entra || (show === 'missing') === !entra.has(lc(g.name))));
}
function renderGroupList() {
  const rows = visibleGroups();
  const open = group ? lc(group.name) : '';
  const isSel = n => [...gSel].some(x => lc(x) === lc(n));
  $('groupList').replaceChildren(...(rows.length ? rows.map(g => {
    const st = g.entraId ? true : inEntra(g.name);
    const dot = el('span', { class: 'gdot ' + (st === null ? 'unknown' : st ? 'ok' : 'warn'), title: st === null ? 'Entra ID not checked' : st ? 'In Entra ID' : 'Not in Entra ID' });
    const roles = {}; for (const u of g.uses) roles[u.role] = (roles[u.role] || 0) + 1;
    const li = el('li', { role: 'option', 'data-g': g.name, class: lc(g.name) === open ? 'open' : '', 'aria-selected': String(isSel(g.name)),
      title: `${g.name}\n${st === null ? '' : st ? 'In Entra ID' : 'Not in Entra ID'}\n${Object.entries(roles).map(([r, n]) => `${r}: ${n}`).join(', ')}` },
      dot, el('span', { class: 'sr', text: st === null ? '' : st ? 'In Entra ID: ' : 'Not in Entra ID: ' }), el('span', { class: 'n', text: g.name }), isFav(g.name) ? el('span', { class: 'fav', title: 'A favourite - offered first wherever a group is chosen', text: '★' }) : '', el('span', { class: 'c', text: g.kind ? (g.apps ? `${g.kind} · ${g.apps} app${g.apps === 1 ? '' : 's'}` : g.kind) : g.apps === 1 ? '1 app' : g.apps + ' apps' }));
    li.addEventListener('click', e => clickGroup(g.name, e));
    li.addEventListener('contextmenu', e => { e.preventDefault(); if (!isSel(g.name)) { gSel = new Set([g.name]); gLast = g.name; renderGroupList(); } openGroupMenu(e.clientX, e.clientY); });
    return li;
  }) : entraMode() ? [el('li', { class: 'muted', role: 'option', 'aria-disabled': 'true', 'aria-selected': 'false', text: entraHits === null ? 'Searching Entra ID...' : entraErr ? entraErr : 'No group in Entra ID matches. New group creates one.' })]
    : [(() => {
      // Nothing in the catalog matches: the same text searched in all of Entra ID is one click away.
      const q = $('groupSearch').value.trim();
      const li = el('li', { class: 'muted nomatch', role: 'option', 'aria-selected': 'false' },
        groups.length ? (q ? 'No group the catalog uses matches. ' : '') : 'No app is assigned to a group yet. ',
        el('button', { type: 'button', class: 'linkbtn', text: q ? `Search Entra ID for "${q}"` : 'Show all groups in Entra ID', onclick: showEntraSearch }));
      return li;
    })()]));
  renderGroupSelBar();
}
function clickGroup(name, e) {
  const rows = visibleGroups().map(g => g.name);
  if (e && e.shiftKey && gLast && rows.includes(gLast)) {
    const [a, b] = [rows.indexOf(gLast), rows.indexOf(name)].sort((x, y) => x - y);
    if (!(e.ctrlKey || e.metaKey)) gSel.clear();
    for (const n of rows.slice(a, b + 1)) gSel.add(n);
    renderGroupList(); return;
  }
  if (e && (e.ctrlKey || e.metaKey)) {
    const hit = [...gSel].find(x => lc(x) === lc(name));
    if (hit) gSel.delete(hit); else gSel.add(name);
    gLast = name; renderGroupList(); return;
  }
  gSel = new Set([name]); gLast = name;
  openGroup(name);
}
function renderGroupSelBar() {
  const sel = [...gSel];
  $('groupSelBar').hidden = sel.length < 2;
  if (sel.length < 2) return;
  $('groupSelCount').textContent = `${sel.length} selected`;
  const missing = sel.filter(n => inEntra(n) === false);
  const found = sel.filter(n => inEntra(n) === true);
  setEnabled($('btnGroupSelCreate'), missing.length > 0, entra ? 'Every selected group is in Entra ID already.' : 'Entra ID not checked - connect first.');
  $('btnGroupSelCreate').textContent = missing.length ? `Create ${missing.length}` : 'Create';
  setEnabled($('btnGroupSelDelete'), found.length > 0, entra || entraMode() ? 'None of the selected groups is in Entra ID.' : 'Entra ID not checked yet - connect first.');
  $('btnGroupSelDelete').textContent = found.length ? `Delete ${found.length}...` : 'Delete...';
}
$('groupSearch').addEventListener('input', () => {
  if (entraMode()) { clearTimeout(entraTimer); entraTimer = setTimeout(searchEntraGroups, 300); } else renderGroupList();
});
$('groupShow').addEventListener('change', () => {
  gSel = group ? new Set([group.name]) : new Set();
  if (entraMode()) showEntraSearch(); else { entraSeq++; $('groupStatusNote').textContent = entraNote; renderGroupList(); }
});
$('groupSearch').addEventListener('keydown', e => { if (e.key === 'Enter') { e.preventDefault(); $('btnGroupOpen').click(); } });
// Search Entra ID: the list switches to all of Entra ID's groups matching the text.
$('btnGroupOpen').addEventListener('click', () => { clearTimeout(entraTimer); showEntraSearch(); });
$('btnGroupsReload').addEventListener('click', () => { if (entraMode()) searchEntraGroups(true); else loadGroups(); if (group) openGroup(group.name); });
$('btnGroupNew').addEventListener('click', async () => {
  const n = ((await askText('Name of the new security group\n\nNext shows it here first: add members and a description, then Create group creates it in Entra ID.', '', 'Next')) || '').trim();
  if (n) openGroup(n);
});
$('btnGroupSelClear').addEventListener('click', () => { gSel = group ? new Set([group.name]) : new Set(); renderGroupList(); });
$('btnGroupSelCreate').addEventListener('click', () => createGroups([...gSel].filter(n => inEntra(n) === false)));
$('btnGroupSelDelete').addEventListener('click', () => deleteGroups([...gSel].filter(n => inEntra(n) === true)));

// The list by keyboard: arrows move (Shift extends), Ctrl+A selects all, Delete deletes, Escape clears, the menu key opens the menu.
$('groupList').addEventListener('keydown', e => {
  const rows = visibleGroups().map(g => g.name);
  if (!rows.length) return;
  const cur = rows.findIndex(n => gLast && lc(n) === lc(gLast));
  const go = i => { const n = rows[Math.max(0, Math.min(rows.length - 1, i))]; if (e.shiftKey) { gSel.add(n); gLast = n; renderGroupList(); } else clickGroup(n); scrollGroupIntoView(n); };
  if (e.key === 'ArrowDown') { e.preventDefault(); go(cur + 1); }
  else if (e.key === 'ArrowUp') { e.preventDefault(); go(cur < 0 ? 0 : cur - 1); }
  else if (e.key === 'Home') { e.preventDefault(); go(0); }
  else if (e.key === 'End') { e.preventDefault(); go(rows.length - 1); }
  else if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 'a') { e.preventDefault(); gSel = new Set(rows); renderGroupList(); }
  else if (e.key === 'Delete' && gSel.size) { e.preventDefault(); deleteGroups([...gSel].filter(n => inEntra(n) === true)); }
  else if (e.key === 'Escape' && gSel.size > 1) { e.preventDefault(); $('btnGroupSelClear').click(); }
  else if (e.key === 'ContextMenu' || (e.shiftKey && e.key === 'F10')) {
    e.preventDefault();
    const li = document.querySelector(`#groupList li[aria-selected="true"]`) || $('groupList').firstElementChild;
    const r = li.getBoundingClientRect(); openGroupMenu(r.left + 20, r.bottom);
  }
});
function scrollGroupIntoView(n) { const li = [...document.querySelectorAll('#groupList li[data-g]')].find(x => lc(x.dataset.g) === lc(n)); if (li) li.scrollIntoView({ block: 'nearest' }); }

// ---------------------------------------------------------------- the group menu (right-click)
const gMenu = $('groupMenu');
function openGroupMenu(x, y) {
  const sel = [...gSel], one = sel.length === 1 ? sel[0] : null;
  const missing = sel.filter(n => inEntra(n) === false);
  const found = sel.filter(n => inEntra(n) === true);
  const used = sel.filter(n => groups.some(g => lc(g.name) === lc(n)));
  const b = act => gMenu.querySelector(`[data-gact=${act}]`);
  setEnabled(b('open'), !!one, 'Select exactly one group.');
  const allFav = sel.length && sel.every(isFav);
  b('fav').textContent = allFav ? (sel.length > 1 ? 'Remove from favourites' : 'Remove from favourites') : (sel.length > 1 ? `Add ${sel.length} to favourites` : 'Add to favourites');
  b('fav').dataset.mode = allFav ? 'remove' : 'add';
  b('copy').textContent = sel.length > 1 ? `Copy ${sel.length} names` : 'Copy name';
  setEnabled(b('assign'), !!one, 'Select exactly one group.');
  setEnabled(b('create'), missing.length > 0, entra ? (sel.length > 1 ? 'Every selected group is in Entra ID already.' : 'This group is in Entra ID already.') : 'Entra ID not checked - connect first.');
  b('create').textContent = missing.length > 1 ? `Create ${missing.length} in Entra ID` : 'Create in Entra ID';
  setEnabled(b('rename'), !!one && inEntra(one) !== false, one ? 'This group isn\'t in Entra ID - use Replace in all apps instead.' : 'Select exactly one group.');
  setEnabled(b('replace'), !!one && used.length > 0, one ? 'No app in the catalog uses this group.' : 'Select exactly one group.');
  setEnabled(b('unassign'), used.length > 0, 'No app in the catalog uses these groups.');
  b('unassign').textContent = used.length > 1 ? `Remove ${used.length} groups from all apps...` : 'Remove from all apps...';
  setEnabled(b('delete'), found.length > 0, sel.length > 1 ? 'None of the selected groups is in Entra ID.' : 'This group isn\'t in Entra ID.');
  b('delete').textContent = found.length > 1 ? `Delete ${found.length} from Entra ID...` : 'Delete from Entra ID...';
  gMenu.hidden = false;
  const r = gMenu.getBoundingClientRect();
  gMenu.style.left = Math.min(x, innerWidth - r.width - 8) + 'px';
  gMenu.style.top = Math.min(y, innerHeight - r.height - 8) + 'px';
  const first = gMenu.querySelector('button:not(:disabled)'); if (first) first.focus();
}
document.addEventListener('click', e => { if (!gMenu.contains(e.target)) gMenu.hidden = true; });
document.addEventListener('keydown', e => { if (e.key === 'Escape' && !gMenu.hidden) { gMenu.hidden = true; $('groupList').focus(); } });
gMenu.addEventListener('click', async e => {
  const b = e.target.closest('button'); if (!b || b.disabled) return;
  gMenu.hidden = true;
  const sel = [...gSel];
  switch (b.dataset.gact) {
    case 'open': openGroup(sel[0]); break;
    case 'copy': try { await navigator.clipboard.writeText(sel.join('\n')); toast(sel.length > 1 ? `Copied ${sel.length} names.` : 'Copied ' + sel[0]); } catch (err) { toast('Could not copy.', true); } break;
    case 'assign': if (!group || lc(group.name) !== lc(sel[0])) await openGroup(sel[0]); openAssign(); break;
    case 'create': createGroups(sel.filter(n => inEntra(n) === false)); break;
    case 'rename': if (!group || lc(group.name) !== lc(sel[0])) await openGroup(sel[0]); $('btnGroupRename').click(); break;
    case 'replace': openReplace({ old: sel[0] }); break;
    case 'fav': {
      const next = b.dataset.mode === 'remove' ? favs.filter(f => !sel.some(n => lc(n) === lc(f))) : favs.concat(sel.filter(n => !isFav(n)));
      const r = await api('/api/prefs-save', { favoriteGroups: next });
      if (!r.ok) { toast(r.error, true); break; }
      favs = next; loadPrefs(); renderGroupList();
      toast(b.dataset.mode === 'remove' ? 'Removed from the favourites.' : 'Added to the favourites - offered first wherever a group is chosen.');
      break;
    }
    case 'unassign': unassignGroups(sel.filter(n => groups.some(g => lc(g.name) === lc(n)))); break;
    case 'delete': deleteGroups(sel.filter(n => inEntra(n) === true)); break;
  }
});

// ---------------------------------------------------------------- actions on several groups
// Creates each missing group in Entra ID (as a security group, no members), one step each, in the Run dialog.
async function createGroups(names, onDone) {
  if (!names.length) return;
  if (!(await ask(`Create ${names.length === 1 ? `"${names[0]}"` : names.length + ' groups'} in Entra ID?\n\n${names.length > 1 ? names.join('\n') + '\n\n' : ''}Each becomes an empty security group with exactly this name. Add members on the Groups page; send the apps' groups to Intune once they are deployed.`, { ok: 'Create' }))) return;
  runDialog('Create groups in Entra ID', names.join(', '));
  const done = await runEach(names, name => ({ mode: 'Save', name, description: '', memberIds: [] }), { path: '/api/group-job', log: 'runLog', startText: 'Creating ' });
  toast(`Created ${done.length} of ${nWord(names.length, 'group')} in Entra ID.`, done.length < names.length);
  if (onDone) onDone(done);
  if (groupsLoaded) { await loadGroups(); if (group && done.some(n => lc(n) === lc(group.name))) reopenGroup(group.name); }
}
async function deleteGroups(names) {
  if (!names.length) return;
  const uses = names.reduce((n, x) => n + ((groups.find(g => lc(g.name) === lc(x)) || { apps: 0 }).apps), 0);
  if (!(await ask(`Delete ${names.length === 1 ? `the group "${names[0]}"` : names.length + ' groups'} from Entra ID?\n\n${names.length > 1 ? names.join('\n') + '\n\n' : ''}${uses ? `Catalog apps name ${names.length === 1 ? 'it' : 'them'} ${nWord(uses, 'time')} - those assignments stop reaching anyone, and the catalog keeps naming groups that are gone (Remove from all apps takes them off).` : 'No app in the catalog uses them.'} This can't be undone here.`))) return;
  runDialog('Delete groups from Entra ID', names.join(', '));
  runJob({ mode: 'DeleteMany', names }, ok => {
    toast(ok ? `Deleted ${nWord(names.length, 'group')}.` : 'Not every group was deleted - see the log.', !ok);
    if (group && names.some(n => lc(n) === lc(group.name))) openGroup(group.name);
    loadGroups();
  }, { path: '/api/group-job', log: 'runLog', startText: `Deleting ${nWord(names.length, 'group')}...`, wait: true });
}
// Takes groups off every catalog app that names them, in every role. Entra ID and Intune don't change.
async function unassignGroups(names) {
  if (!names.length) return;
  const users = [...new Set(groups.filter(g => names.some(n => lc(n) === lc(g.name))).flatMap(g => g.uses.map(u => u.app)))];
  if (!(await ask(`Remove ${names.length === 1 ? `"${names[0]}"` : names.length + ' groups'} from ${nWord(users.length, 'app')} in the catalog?\n\n${names.length > 1 ? names.join('\n') + '\n\n' : ''}Every assignment to ${names.length === 1 ? 'it' : 'them'} goes: Required, Available, Uninstall and Excluded. Entra ID keeps the group${names.length === 1 ? '' : 's'}; Intune changes when you send assignments. Each app's file is backed up first.`))) return;
  const roles = {}; for (const k of Object.keys(ROLES)) roles[k] = names;
  const r = await api('/api/batch-groups', { mode: 'remove', names: users, roles });
  if (!r.ok) { toast(r.error, true); return; }
  toast(`Removed from ${nWord(r.changed.length, 'app')} in the catalog.${r.deployed.length ? ` ${r.deployed.length} of them are in Intune - send their assignments.` : ''}`);
  gSel.clear(); loadApps(); await loadGroups();
  if (group) reopenGroup(group.name);
  if (r.deployed.length && await ask(`Send assignments for the ${nWord(r.deployed.length, 'deployed app')} now?\n\n${r.deployed.join('\n')}`, { ok: 'Send assignments', danger: false })) openPushGroups(r.deployed);
}

// ---------------------------------------------------------------- one group
function setGroupBusy(on) {
  for (const id of ['btnGroupRename', 'btnGroupDelete', 'btnGroupSave', 'btnGroupDescSave', 'btnGroupFind', 'btnGroupCreate']) {
    const needsGroup = !['btnGroupSave', 'btnGroupDescSave', 'btnGroupFind', 'btnGroupCreate'].includes(id);
    setEnabled($(id), !on && !(needsGroup && !(group && group.found)), on ? 'Working...' : 'This group doesn\'t exist in Entra ID yet - Create it first.');
  }
}
let pendingTries = 0;
// keepLog (2.38.131): opened again after a job - its log stays, to read what happened.
// expect (2.38.131): { add, remove } member ids a job just changed - read again until Entra ID shows them (it lags a few seconds).
let memberTries = 0;
// 2.80.86: a description being typed stays when the group is read again.
let gDescEdited = false;
$('gDesc').addEventListener('input', () => { gDescEdited = true; });
// The open group read again after something was changed (2.80.86) - what is picked in To add and typed in the description stays
// (a member removed, an app unassigned or a save finishing emptied both), and never another group than the one open now.
// saved: what a finished save put in - only that leaves To add.
function reopenGroup(name, expect, saved) {
  if (!group || lc(group.name) !== lc(name)) return;
  if (saved) {
    for (const id of saved.add) toAdd.delete(id);
    if ($('gDesc').value === saved.description) gDescEdited = false;
    if (!toAdd.size) { findSeq++; $('gFind').value = ''; memberDrop('g').close(); }
    renderAdd();
  }
  pendingTries = 0; memberTries = 0;
  return openGroup(group.name, true, true, expect);
}
async function openGroup(name, again, keepLog, expect) {
  if (!again) { pendingTries = 0; memberTries = 0; }
  // Read again (just created, a change Entra ID hasn't shown yet): the search and To add stay as they are.
  if (!again) { findSeq++; $('gFind').value = ''; memberDrop('g').close(); }
  $('groupEmpty').hidden = true; $('groupDetail').hidden = false; if (!again && !keepLog) $('groupLog').hidden = true;
  group = { name, found: false, uses: [] }; if (!again) { toAdd = new Map(); gDescEdited = false; renderAdd(); }
  if (![...gSel].some(x => lc(x) === lc(name))) { gSel = new Set([name]); gLast = name; }
  renderGroupList();
  $('gName').textContent = name; $('gState').className = 'pill muted'; $('gState').textContent = 'Reading...';
  $('gNote').textContent = ''; $('gMissing').hidden = true; if (!gDescEdited) $('gDesc').value = ''; skeleton($('gMembers'), 4, 3); $('gCount').textContent = '';
  const local = groups.find(g => lc(g.name) === lc(name));
  renderUses(local ? local.uses : []);
  setGroupBusy(true);
  const r = await api('/api/group-get', { name });
  if (typeof reachSeen === 'function') reachSeen(name, r);
  if (!group || group.name !== name) return;
  if (!r.ok) {
    // Not connected: not checked, not an error - the banner says why (2.38.67).
    const off = !!(state && !state.configured && !state.testMode);
    $('gState').className = off ? 'pill muted' : 'pill err'; $('gState').textContent = off ? 'Not checked' : 'Not read';
    setGroupBusy(false);
    // The members table says why it is empty (2.38.67: only its headings showed).
    $('gMembers').replaceChildren(el('tr', {}, el('td', { class: 'muted', colspan: '4', text: off ? 'Members are read from Entra ID once the connection is set up.' : `Members couldn't be read: ${r.error}` })));
    $('gNote').textContent = off ? '' : r.error; setEnabled($('btnGroupSave'), false, r.error); setEnabled($('btnGroupDescSave'), false, r.error); setEnabled($('btnGroupCreate'), false, r.error); return;
  }
  // Created a moment ago and Entra ID is still copying it: say so and look again shortly, instead of "Not in Entra ID".
  if (!r.found && r.pending && pendingTries < 10) {
    pendingTries++;
    $('gState').className = 'pill info'; $('gState').textContent = 'Just created';
    $('gNote').textContent = 'Entra ID is still copying the new group to all its servers - this usually takes a few seconds. Looking again...'; $('gNote').hidden = false;
    setTimeout(() => { if (group && group.name === name) openGroup(name, true, true, expect); }, 3000);
    return;
  }
  group = r;
  if (entra) { if (r.found) entra.set(lc(name), r.id); else entra.delete(lc(name)); renderGroupList(); }
  $('gState').className = 'pill ' + (r.found ? 'ok' : 'warn');
  $('gState').textContent = r.found ? 'In Entra ID' : 'Not in Entra ID';
  $('gNote').textContent = !r.found ? ''
    : r.duplicates > 1 ? `${r.duplicates} groups have this exact name - this shows the first. Intune can't tell them apart by name; rename the others in Entra ID.` : `Object ID ${r.id}`;
  $('gNote').hidden = !$('gNote').textContent;
  $('gMissing').hidden = r.found;
  $('gMissingText').textContent = r.uses.length
    ? `Entra ID has no group with this exact name, so ${r.uses.length === 1 ? 'the assignment below reaches' : `the ${r.uses.length} assignments below reach`} nobody. Create it as a security group - add members on the right first if you like.`
    : 'Entra ID has no group with this exact name. Create it as a security group - add members on the right first if you like.';
  if (!gDescEdited) $('gDesc').value = r.description || '';
  $('gCount').textContent = r.found ? `(${r.members.length})` : '';
  $('gMembers').replaceChildren(...(r.members.length ? r.members.map(m => el('tr', {}, el('td', {}, m.type === 'Device' ? deviceLink(m.name) : m.name), el('td', { text: m.type }), el('td', { class: 'chg', text: m.upn }),
    el('td', {}, (() => { const b = el('button', { class: 'btn small danger', text: 'Remove', 'aria-label': `Remove ${m.name}`, title: `Remove ${m.name} from this group in Entra ID (asked first)` }); b.addEventListener('click', () => removeMember(m)); return b; })())))
    : [el('tr', {}, el('td', { class: 'muted', colspan: '4' }, r.found ? 'No members yet - its apps reach nobody. ' : 'Not created yet. People you add below become members when it is created. ',
        // 2.39.0: the empty state's next step, not only words.
        el('button', { type: 'button', class: 'btn small', text: 'Find people or devices', onclick: () => $('gFind').focus() })))]));
  renderUses(r.uses);
  saveLabel();
  $('btnGroupSave').hidden = !toAdd.size;
  setGroupBusy(false);
  if (expect && r.found) {
    const ids = new Set(r.members.map(m => m.id));
    const waiting = (expect.add || []).filter(id => !ids.has(id)).length + (expect.remove || []).filter(id => ids.has(id)).length;
    if (waiting && memberTries < 6) {
      memberTries++;
      $('gNote').textContent = `Entra ID is still taking in the change (${nWord(waiting, 'member')}) - looking again in a few seconds...`; $('gNote').hidden = false;
      setTimeout(() => { if (group && group.name === name && !toAdd.size) openGroup(name, true, true, expect); }, 4000);
    }
    else if (waiting) { $('gNote').textContent = 'Entra ID doesn\'t show every change yet - Reload in a minute.'; $('gNote').hidden = false; }
  }
}

// The catalog apps assigned to the open group: a table with each app's assignment, whether it is in the tenant, and Remove.
function renderUses(uses) {
  group.uses = uses;
  const q = lc($('gUsesFilter').value.trim());
  const count = {}; for (const u of uses) count[u.role] = (count[u.role] || 0) + 1;
  $('gAppsCount').textContent = uses.length ? `(${new Set(uses.map(u => u.app)).size})` : '';
  // 2.80.56: the roles' counts only when there are two or more - one alone ("Required 17") repeated the table's column.
  const used = Object.values(ROLES).filter(r => count[r]);
  $('gRoles').replaceChildren(...(used.length > 1 ? used : []).map(r => el('span', { class: 'pill ' + (r === 'Excluded' || r === 'Uninstall' ? 'muted' : 'info'), text: `${r} ${count[r]}` })));
  $('gRoles').hidden = used.length < 2;
  $('gUsesFilter').hidden = uses.length < 8;
  const rows = uses.filter(u => !q || lc(u.app).includes(q));
  const tenant = u => {
    const a = typeof apps !== 'undefined' ? apps.find(x => x.name === u.app) : null;
    const t = a ? tenantState(a) : '';
    return t === 'present' ? el('span', { class: 'pill fixw ok', text: 'In Intune' }) : t === 'missing' ? el('span', { class: 'pill fixw warn', text: 'Not in this tenant' })
      : t === 'unchecked' ? el('span', { class: 'pill fixw muted', text: 'Has App ID' }) : el('span', { class: 'muted', text: 'Not in Intune yet' });
  };
  $('gUses').replaceChildren(...(rows.length ? rows.map(u => {
    const open = el('button', { class: 'linkbtn', text: u.app, title: `Open ${u.app}'s page` }); open.addEventListener('click', () => openAppPage(u.app, 'overview'));
    const rm = el('button', { class: 'btn small ghost', text: 'Unassign', title: `Take this group off ${u.app}'s ${u.role} list in the catalog (Send assignments applies it in Intune)` }); rm.addEventListener('click', () => unassignOne(u));
    // Not in Intune yet (2.38.130): sent from here - its package built first when it needs one, then its groups with it.
    const a = typeof apps !== 'undefined' ? apps.find(x => x.name === u.app) : null;
    const send = a && !a.hasAppId ? el('button', { class: 'btn small', text: 'Send to Intune...', title: `Create ${u.app} in Intune, with its groups - its package is built first when it needs one`, onclick: () => openDeploy([u.app]) }) : '';
    return el('tr', {}, el('td', {}, open), el('td', {}, el('span', { class: 'pill fixw ' + (u.role === 'Excluded' || u.role === 'Uninstall' ? 'muted' : 'info'), text: u.role })), el('td', {}, tenant(u)), el('td', { class: 'act' }, send, send ? ' ' : '', rm));
  }) : [el('tr', {}, el('td', { class: 'muted', colspan: '4', text: uses.length ? 'No app matches the filter.' : 'No app in the catalog is assigned to this group. Assign apps... adds some.' }))]));
  const deployed = [...new Set(uses.map(u => apps.find(x => x.name === u.app)).filter(a => a && tenantState(a) === 'present').map(a => a.name))];
  $('gPushNote').textContent = !uses.length ? '' : deployed.length ? `Changes here are in the catalog; ${deployed.length} of these apps are in Intune.` : 'Changes here are in the catalog. None of these apps is in Intune yet - they get the group when deployed.';
  setEnabled($('btnGroupPush'), deployed.length > 0, 'None of these apps is deployed to this tenant.');
  $('btnGroupPush').onclick = () => openPushGroups(deployed);
  $('btnGroupPush').hidden = !uses.length;
}
$('gUsesFilter').addEventListener('input', () => group && renderUses(group.uses || []));
async function unassignOne(u) {
  const name = group.name, field = roleField(u.role);
  if (!(await ask(`Remove ${name} from ${u.app}?\n\nOnly its ${u.role} assignment in the catalog changes. Intune changes when you send assignments.`))) return;
  const r = await api('/api/batch-groups', { mode: 'remove', names: [u.app], roles: { [field]: [name] } });
  if (!r.ok) { toast(r.error, true); return; }
  toast(r.deployed.length ? `Unassigned. ${u.app} is in Intune - send its groups to apply it there.` : 'Unassigned in the catalog.', false, r.deployed.length ? [{ label: 'Send assignments', run: () => openPushGroups([u.app]) }] : []);
  loadApps(); await loadGroups(); reopenGroup(name);
}
// Assign apps (2.80.63): the same dialog as the Apps list's Add groups - this group ticked as Required (or another
// role), the apps chosen in it; its own dialog before, one role at a time.
function openAssign() {
  if (!group) return;
  openGroupsBatch('add', [], { group: group.name, uses: group.uses || [] });
}
$('btnGroupAssign').addEventListener('click', openAssign);
$('btnGroupCopy').addEventListener('click', async () => { try { await navigator.clipboard.writeText(group.name); toast('Copied ' + group.name); } catch (e) { toast('Could not copy.', true); } });
$('btnGroupCreate').addEventListener('click', () => $('btnGroupSave').click());
// The save button says what it will do: create, add N members, or save the description.
function saveLabel() {
  if (!group) return;
  const n = toAdd.size, m = `${n} member${n === 1 ? '' : 's'}`;
  $('btnGroupSave').textContent = !group.found ? (n ? `Create group with ${m}` : 'Create group') : `Add ${m} and save`;
  // The description has its own Save beside it: this one is for the members to add (or a group to create).
  $('btnGroupSave').hidden = !n;
}
$('gDesc').addEventListener('input', saveLabel);
function renderAdd() {
  saveLabel();
  $('gAddCount').textContent = toAdd.size ? `(${toAdd.size})` : '';
  $('gAdd').replaceChildren(...(toAdd.size ? [...toAdd.values()].map(m => {
    const b = el('button', { class: 'btn small', text: 'Remove' }); b.addEventListener('click', () => { toAdd.delete(m.id); renderAdd(); });
    return el('li', {}, el('span', { class: 'n', text: m.name + (m.upn ? ` (${m.upn})` : '') }), el('span', { class: 'muted', text: m.type }), b);
  }) : [el('li', { class: 'muted', text: 'Nobody yet - search above and Add.' })]));
  if (memberDrops.g) memberDrops.g.refresh();
}
let findSeq = 0;
// The member search's results (2.38.132): a list that drops down under the search, over the page - it moved what's below
// before. One row per hit: its kind, its name, and what tells it apart - a user's sign-in name; a device's system, its
// primary user in Intune and when it was last seen; a group. Click (or Enter) adds it; ↓/↑ move, Escape closes.
const memberDrops = {};
function memberDrop(p) {
  if (memberDrops[p]) return memberDrops[p];
  const input = $(p + 'Find'), drop = $(p + 'Drop'), list = $(p + 'Hits'), noteEl = $(p + 'FindNote');
  // Placed over the page (2.38.133): in a scrolling panel it was cut off, or made the panel scroll. In a dialog it takes
  // its room in the dialog instead (CSS) - fixed there, the dialog's own scrolling cut it off.
  const inDialog = !!drop.closest('dialog');
  if (!inDialog) drop.classList.add('fixed');
  const place = () => {
    if (inDialog || drop.hidden) return;
    const r = drop.parentElement.getBoundingClientRect(), below = window.innerHeight - r.bottom - 16, up = below < 220 && r.top - 16 > below;
    const h = Math.max(140, Math.min(380, up ? r.top - 16 : below));
    drop.style.setProperty('left', r.left + 'px'); drop.style.setProperty('width', r.width + 'px'); drop.style.setProperty('max-height', h + 'px');
    drop.style.setProperty('top', up ? 'auto' : (r.bottom + 4) + 'px'); drop.style.setProperty('bottom', up ? (window.innerHeight - r.top + 4) + 'px' : 'auto');
  };
  window.addEventListener('resize', place);
  document.addEventListener('scroll', e => { if (!drop.hidden && !drop.contains(e.target)) place(); }, true);
  const open = on => { drop.hidden = !on; input.setAttribute('aria-expanded', String(on)); place(); };
  const rows = () => [...list.querySelectorAll('li:not(.done)')];
  const sub = h => {
    if (h.type === 'User') return [h.upn || 'User'];
    if (h.type === 'Device') {
      // intune null (2.38.133): Intune couldn't be read - nothing said about it, rather than "Not in Intune".
      const user = h.user || h.userUpn ? el('span', {}, 'Primary user ', el('b', { text: h.user || h.userUpn }), h.user && h.userUpn ? ` (${h.userUpn})` : '') : h.intune == null ? '' : (h.intune ? 'No primary user in Intune' : 'Not in Intune');
      return [h.os || 'Device', ...(user ? [' · ', user] : []), ...(h.seen ? [' · ', `last seen ${fmtWhen(h.seen)}`] : [])];
    }
    return ['Group - its members become members'];
  };
  // What a row says is asked again when the list to add changes (2.80.2): removed from it, a hit could be added again -
  // it still said "Added" until the next search.
  let stateOf = null;
  const paint = (li, b, h) => {
    const st = stateOf ? stateOf(h) : '';
    li.classList.toggle('done', !!st); li.setAttribute('aria-disabled', String(!!st));
    li.title = st ? `${h.name}: ${st.toLowerCase()} already` : `Add ${h.name}`;
    b.textContent = st || 'Add'; b.disabled = !!st;
  };
  const api_ = {
    refresh() { for (const li of list.children) if (li._hit) paint(li, li._btn, li._hit); },
    note(t) { noteEl.textContent = t; if (t === 'Searching...' && !list.children.length) list.replaceChildren(); open(true); },
    close() { list.replaceChildren(); noteEl.textContent = ''; open(false); },
    show(r, state, add) {
      noteEl.textContent = (r.hits.length ? `${r.hits.length} found${r.hits.length >= 25 ? ' - type more to narrow it down' : ''}.` : 'Nothing found - a user is found by the start of their name, first or last name, sign-in name or mail; a device by the start of its name.') + ((r.notes || []).length ? ' ' + r.notes.join(' ') : '');
      stateOf = state;
      list.replaceChildren(...r.hits.map(h => {
        const st = state(h);
        // The row is the option (click, Enter); its button only shows it - hidden from screen readers (no control in a control).
        const b = el('button', { type: 'button', class: 'btn small', text: st || 'Add', tabindex: '-1', 'aria-hidden': 'true' }); b.disabled = !!st;
        // A user's own device (2.79.3) sits under the user, set in a little.
        const li = el('li', { class: [st ? 'done' : '', h.ofUser ? 'ofuser' : ''].filter(Boolean).join(' '), role: 'option', tabindex: '-1', 'aria-disabled': String(!!st), title: st ? `${h.name}: ${st.toLowerCase()} already` : `Add ${h.name}` },
          el('span', { class: 'pill fixw mtype ' + (h.type === 'User' ? 'info' : h.type === 'Device' ? 'ok' : 'muted'), text: h.type }),
          el('span', { class: 'mmain' }, el('span', { class: 'mname', text: h.name }), el('span', { class: 'msub' }, ...sub(h))), b);
        li._hit = h; li._btn = b;
        const pick = () => { if (li.classList.contains('done')) return; add(h); paint(li, b, h); };
        li.addEventListener('click', pick);
        li.addEventListener('keydown', e => {
          const all = rows(), i = all.indexOf(li);
          if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); pick(); (all[i + 1] || input).focus(); }
          else if (e.key === 'ArrowDown') { e.preventDefault(); (all[i + 1] || li).focus(); }
          else if (e.key === 'ArrowUp') { e.preventDefault(); (all[i - 1] || input).focus(); }
          else if (e.key === 'Escape') { e.preventDefault(); e.stopPropagation(); open(false); input.focus(); }
        });
        return li;
      }));
      open(true);
    },
  };
  input.addEventListener('keydown', e => {
    if (e.key === 'ArrowDown' && !drop.hidden) { const f = rows()[0]; if (f) { e.preventDefault(); f.focus(); } }
    else if (e.key === 'Escape' && !drop.hidden) { e.preventDefault(); e.stopPropagation(); open(false); }
  });
  input.addEventListener('focus', () => { if (list.children.length || noteEl.textContent) open(true); });
  // Tabbing out of the search and its list closes it (2.38.133).
  drop.parentElement.addEventListener('focusout', e => { if (!drop.parentElement.contains(e.relatedTarget)) open(false); });
  // A click anywhere else closes it (what was found stays: focus on the search shows it again).
  document.addEventListener('pointerdown', e => { if (!drop.hidden && !drop.parentElement.contains(e.target)) open(false); });
  return (memberDrops[p] = api_);
}
async function findMembers() {
  const q = $('gFind').value.trim(), seq = ++findSeq, forGroup = group && group.name;
  if (q.length < 2) { memberDrop('g').note('Type at least 2 letters.'); return; }
  memberDrop('g').note('Searching...');
  const r = await api('/api/directory-search', { q });
  // Another search, or another group opened meanwhile: this answer belongs to neither.
  if (seq !== findSeq || !group || group.name !== forGroup) return;
  if (!r.ok) { memberDrop('g').note(r.error); return; }
  const have = new Set((group.members || []).map(m => m.id));
  memberDrop('g').show(r, h => have.has(h.id) || (group.id && h.id === group.id) ? 'Member' : toAdd.has(h.id) ? 'Added' : '', h => { toAdd.set(h.id, h); renderAdd(); });
}
$('btnGroupFind').addEventListener('click', findMembers);
$('gFind').addEventListener('keydown', e => { if (e.key === 'Enter') { e.preventDefault(); clearTimeout(findTimer); findMembers(); } });
// Searched while typing (2.38.131) - a moment after the last key, from 2 letters; Search and Enter still search at once.
let findTimer = 0;
const liveFind = (input, run, clear) => input.addEventListener('input', () => {
  clearTimeout(findTimer);
  if (input.value.trim().length < 2) { clear(); return; }
  findTimer = setTimeout(run, 350);
});
liveFind($('gFind'), findMembers, () => { findSeq++; memberDrop('g').close(); });

function groupJob(body, title, onOk) {
  $('groupLog').hidden = false; $('groupLog').textContent = '';
  return runJob(body, (ok, res, after) => { if (ok) onOk(after); }, { path: '/api/group-job', log: 'groupLog', startText: title });
}
function saveGroup() {
  if (!group) return;
  const name = group.name;
  const add = [...toAdd.keys()], description = $('gDesc').value;
  groupJob({ mode: 'Save', name, description, memberIds: add }, `${group.found ? 'Updating' : 'Creating'} ${name}...`,
    () => { toast(`${name} is ready.`); loadGroups(); if (entraMode()) searchEntraGroups(true); reopenGroup(name, { add }, { add, description }); });
}
$('btnGroupSave').addEventListener('click', saveGroup);
async function removeMember(m) {
  if (!(await ask(`Remove ${m.name} from ${group.name}?\n\nApps assigned to this group stop applying to it.`))) return;
  const name = group.name;
  groupJob({ mode: 'RemoveMember', name, groupId: group.id, memberId: m.id }, `Removing ${m.name}...`, () => { toast('Removed.'); reopenGroup(name, { remove: [m.id] }); });
}
$('btnGroupRename').addEventListener('click', async () => {
  if (!group || !group.found) return;
  const old = group.name;
  const nn = ((await askText(`New name for "${old}"\n\nEntra ID renames the group (same group, same members), then every app in the catalog that names it follows.`, old, 'Rename')) || '').trim();
  if (!nn || nn === old) return;
  groupJob({ mode: 'Rename', name: old, groupId: group.id, newName: nn }, `Renaming ${old}...`, after => {
    const n = after && after.updated ? after.updated.length : 0;
    toast(`Renamed to ${nn}; ${nWord(n, 'app')} in the catalog updated.`); $('groupSearch').value = ''; loadGroups(); loadApps(); if (group && lc(group.name) === lc(old)) openGroup(nn, false, true);
  });
});
$('btnGroupDelete').addEventListener('click', () => { if (group && group.found) deleteGroups([group.name]); });
// The description's own Save: the same save as the button under To add (description and members together).
$('btnGroupDescSave').addEventListener('click', saveGroup);

// 2.32.0: Reload as an icon next to the search; the selection hint lives in the list's tooltip.
{
  $('btnGroupOpen').after($('btnGroupsReload')); reloadIcon('btnGroupsReload');
  $('groupList').title = 'Ctrl+click or Shift+click selects several; right-click for actions.';
  const p = $('groupEmpty').querySelector('p'); p.id = 'groupEmptyText';
  p.after(el('button', { type: 'button', class: 'btn primary', id: 'btnGroupsSetup', hidden: true, text: 'Set up the connection', onclick: () => $('connBadge').click() }));
}
const groupEmptyDefault = $('groupEmptyText').textContent;

// ---------------------------------------------------------------- standard groups (2.38.131)
// An app's own groups - install (Required), uninstall (Uninstall), available (Available) - named by Settings' pattern
// ("Name of standard groups"): made in Entra ID when they aren't there, then added to the app(s) in the catalog.
// From the editor (one app: its boxes are filled and it is saved) or the More menu (several apps).
const SG_ROLES = [['requiredFor', 'Required', true], ['uninstallFor', 'Uninstall', true], ['availableFor', 'Available', false]];
let sg = null, sgAdd = new Map(), sgSeq = 0;
// Which standard groups are ticked (2.54.4): the last choice, kept in this browser - Prepare deployment and Add apps'
// "standard groups" make the same ones, not always Required and Uninstall.
const SG_PREF_KEY = 'ica.stdGroupRoles';
function sgPref() {
  try { const v = JSON.parse(localStorage.getItem(SG_PREF_KEY) || 'null'); if (Array.isArray(v) && v.length && v.every(f => SG_ROLES.some(r => r[0] === f))) return v; } catch (e) { /* not kept */ }
  return SG_ROLES.filter(r => r[2]).map(r => r[0]);
}
function sgPrefSave(fields) { try { localStorage.setItem(SG_PREF_KEY, JSON.stringify(fields)); } catch (e) { /* private window: not kept */ } }
// opts.then (2.54.4): Prepare deployment's first step - the dialog is its question; then(apps that got an install group),
// or then(null) when closed without going on. opts.note: what follows (sent to Intune).
async function openStdGroups(names, fromEditor, opts = {}) {
  if (!names.length || !names[0]) { toast('Give the app a name first.', true); if (opts.then) opts.then(null); return; }
  const r = await api('/api/standard-groups', { apps: names });
  if (!r.ok) { toast(r.error, true); if (opts.then) opts.then(null); return; }
  if (sg && sg.then && !sg.went) { const t = sg.then; sg.then = null; t(null); }
  sg = { names, fromEditor, rows: r.apps, exists: new Set((r.exists || []).map(lc)), checked: r.checked, then: opts.then || null, went: false };
  sgAdd = new Map(); sgSeq++;
  const one = r.apps.length === 1;
  $('stdTitle').textContent = (sg.then ? 'Prepare deployment: ' : '') + (one ? `Standard groups for ${r.apps[0].app}` : `Standard groups for ${nWord(r.apps.length, 'app')}`);
  $('stdText').textContent = (one ? 'Its own groups, named as in Settings' : 'Each app gets its own groups, named as in Settings')
    + ` (${r.pattern}). Ticked groups are made in Entra ID as security groups when they aren't there yet, and added to ${one ? 'the app' : 'each app'}${fromEditor ? ' - the editor is saved with them' : ' in the catalog'}.`;
  $('stdRows').replaceChildren(...SG_ROLES.map(([field, label, on]) => {
    const all = r.apps.map(a => a[field]), there = all.filter(n => sg.exists.has(lc(n))).length;
    const state = !r.checked ? ['muted', 'Not checked'] : one ? (there ? ['ok', 'In Entra ID'] : ['info', 'New']) : [there === all.length ? 'ok' : 'info', there ? `${there} of ${all.length} there` : 'New'];
    // Already the app's (2.55.0): said, and not ticked - its other groups stay as they are; only the missing ones are added.
    const has = r.apps.filter(x => { const ap = apps.find(y => y.name === x.app); return ap && (ap[field] || []).some(g => lc(g) === lc(x[field])); }).length;
    const cb = el('input', { type: 'checkbox', 'data-sg': field, 'aria-label': `${label}: ${all[0]}` }); cb.checked = sgPref().includes(field) && has < r.apps.length; void on;
    if (has === r.apps.length) { cb.disabled = true; cb.title = one ? 'The app has it already' : 'Every app has it already'; }
    cb.addEventListener('change', sgMembersShown);
    return el('tr', {}, el('td', {}, cb), el('td', {}, el('span', { class: 'pill fixw ' + (field === 'uninstallFor' ? 'muted' : 'info'), text: label })),
      el('td', { class: 'mono', text: all[0] + (all.length > 1 ? `  (and ${all.length - 1} more like it)` : '') }),
      el('td', {}, has === r.apps.length ? el('span', { class: 'pill ok', text: one ? 'Assigned to it' : 'All have it' }) : el('span', { class: 'pill ' + state[0], text: state[1] }),
        has && has < r.apps.length ? el('span', { class: 'why', text: `${has} of ${r.apps.length} have it already` }) : ''));
  }));
  $('stdNote').textContent = [r.checked ? '' : (r.note ? `Entra ID couldn't be checked: ${r.note}` : 'Not connected - which groups exist is checked when they are made.'), opts.note || ''].filter(Boolean).join(' ');
  $('stdFind').value = ''; memberDrop('std').close(); sgRenderAdd();
  const inIntune = names.some(n => { const a = apps.find(x => x.name === n); return a && a.hasAppId; });
  // Prepare deployment sends them itself, after this step.
  $('stdOtherRow').hidden = names.length !== 1 || !!fromEditor;
  $('stdPushRow').hidden = !inIntune || !!sg.then; $('stdPush').checked = true;
  if (!$('btnStdGo').dataset.text) $('btnStdGo').dataset.text = $('btnStdGo').textContent;
  $('btnStdGo').textContent = sg.then ? 'Continue' : $('btnStdGo').dataset.text;
  $('stdErr').hidden = true; $('btnStdGo').disabled = false;
  sgMembersShown();
  $('dlgStdGroups').showModal();
}
function sgMembersShown() {
  const req = document.querySelector('#stdRows [data-sg="requiredFor"]');
  $('stdMembersBox').hidden = !(sg && sg.rows.length === 1 && req && req.checked);
}
function sgRenderAdd() {
  $('stdAdd').replaceChildren(...(sgAdd.size ? [...sgAdd.values()].map(m => {
    const b = el('button', { type: 'button', class: 'btn small', text: 'Remove', 'aria-label': `Remove ${m.name}` }); b.addEventListener('click', () => { sgAdd.delete(m.id); sgRenderAdd(); });
    return el('li', {}, el('span', { class: 'n', text: m.name + (m.upn ? ` (${m.upn})` : '') }), el('span', { class: 'muted', text: m.type }), b);
  }) : [el('li', { class: 'muted', text: 'Nobody yet - the group can also be filled later on the Groups page.' })]));
  if (memberDrops.std) memberDrops.std.refresh();
}
async function sgFind() {
  const q = $('stdFind').value.trim(), seq = ++sgSeq;
  if (q.length < 2) { memberDrop('std').note('Type at least 2 letters.'); return; }
  memberDrop('std').note('Searching...');
  const r = await api('/api/directory-search', { q });
  if (seq !== sgSeq) return;
  if (!r.ok) { memberDrop('std').note(r.error); return; }
  memberDrop('std').show(r, h => sgAdd.has(h.id) ? 'Added' : '', h => { sgAdd.set(h.id, h); sgRenderAdd(); });
}
$('btnStdFind').addEventListener('click', sgFind);
$('stdFind').addEventListener('keydown', e => { if (e.key === 'Enter') { e.preventDefault(); clearTimeout(findTimer); sgFind(); } });
liveFind($('stdFind'), sgFind, () => { sgSeq++; memberDrop('std').close(); });
$('btnStdGo').addEventListener('click', async () => {
  if (!sg) return;
  const fields = [...document.querySelectorAll('#stdRows [data-sg]:checked')].map(c => c.dataset.sg);
  if (!fields.length) { $('stdErr').textContent = document.querySelector('#stdRows [data-sg]:not(:disabled)') ? 'Tick at least one group.' : 'It has all its standard groups already - nothing to add.'; $('stdErr').hidden = false; return; }
  // Prepared for deployment, it must reach someone: Uninstall alone installs it nowhere.
  if (sg.then && !fields.some(f => f !== 'uninstallFor')) { $('stdErr').textContent = 'Tick Required or Available - with only Uninstall it is installed nowhere.'; $('stdErr').hidden = false; return; }
  sgPrefSave(fields);
  const then = sg.then; sg.went = true;
  $('btnStdGo').disabled = true;
  const { rows, fromEditor } = sg, members = $('stdMembersBox').hidden ? [] : [...sgAdd.keys()], push = !$('stdPushRow').hidden && $('stdPush').checked;
  const label = Object.fromEntries(SG_ROLES.map(([f, l]) => [f, l]));
  // Kept before the wait (2.38.133): the dialog may be opened again for another app, and the editor closed or opened on
  // another app while the groups are made - what it held then is what this is about.
  const exists = sg.exists, edName = fromEditor ? editingName : '';
  // What each group needs: made (with its members), members added to one that's there, or nothing.
  const jobs = new Map();
  for (const a of rows) for (const f of fields) {
    const n = a[f], there = exists.has(lc(n)), m = f === 'requiredFor' ? members : [];
    if (!there) jobs.set(n, { mode: 'Save', name: n, description: `${a.app} - ${label[f]}`, memberIds: m });
    else if (m.length) jobs.set(n, { mode: 'Save', name: n, keepDescription: true, memberIds: m });
  }
  $('dlgStdGroups').close();
  // Prepare deployment (2.55.0): the choice goes to its flow - made there, as its first step, in its card.
  if (then) { then({ jobs, rows, fields, exists }); return; }
  // From the app page, a list or the menu (2.55.0): the same card - the groups, then their assignments sent.
  if (!fromEditor) {
    const sendTo = rows.map(x => x.app).filter(n => (apps.find(a => a.name === n) || {}).hasAppId);
    const steps = [{ label: 'Standard groups', run: async ctx => {
      const r = await stdGroupsFlowStep(ctx, { jobs, rows, fields, exists });
      return r.failed.length ? { ok: false, error: `Not made or not added: ${r.failed.join(', ')} - the log says why.` } : { ok: true, text: `${nWord(r.made, 'group')} made, added to ${nWord(rows.length, 'app')}` };
    } }];
    if (push && sendTo.length) steps.push(flowSendStep('groups', sendTo));
    runFlow(rows.length === 1 ? `Standard groups: ${rows[0].app}` : `Standard groups: ${nWord(rows.length, 'app')}`, steps, { done: () => loadApps() });
    return;
  }
  let failed = [];
  if (jobs.size) {
    runDialog('Standard groups', [...jobs.keys()].join(', '));
    const done = await runEach([...jobs.keys()], n => jobs.get(n), { path: '/api/group-job', log: 'runLog', startText: 'Creating/updating ' });
    failed = [...jobs.keys()].filter(n => !done.includes(n) && !exists.has(lc(n)));
  }
  // A group that couldn't be made isn't added to the app - it would reach nobody.
  const pick = a => Object.fromEntries(fields.map(f => [f, failed.includes(a[f]) ? [] : [a[f]]]).filter(([, v]) => v.length));
  // Still the same editor: its boxes are filled and it is saved. Closed, or on another app meanwhile: the catalog's
  // record gets them (as for several apps) - the form held something else, or edits the user threw away.
  const sameEditor = fromEditor && $('dlgApp').open && editingName === edName;
  if (fromEditor && !sameEditor && edName) rows[0].app = edName;
  if (fromEditor && !sameEditor && !edName) {
    toast(`The groups are made - the editor was closed before the new app was saved, so add them to it there (Standard groups... again finds them).`, failed.length > 0);
  }
  else if (sameEditor) {
    const ids = { requiredFor: 'gRequired', availableFor: 'gAvailable', uninstallFor: 'gUninstall' };
    for (const [f, v] of Object.entries(pick(rows[0]))) {
      const have = lines(ids[f]);
      if (!have.some(h => lc(h) === lc(v[0]))) $(ids[f]).value = [...have, v[0]].join('\n');
    }
    const saved = await saveAppForm({ quiet: push });
    if (saved) {
      toast(failed.length ? `Saved - ${failed.join(', ')} couldn't be made, see the log.` : `${saved}'s standard groups are set.`, failed.length > 0);
      const a = apps.find(x => x.name === saved);
      if (push && a && a.hasAppId) sendGroupsNow([saved]);
    }
  }
  else {
    const deployed = [];
    let changed = 0;
    const got = [];
    for (const a of rows) {
      const roles = pick(a); if (!Object.keys(roles).length) continue;
      const r = await api('/api/batch-groups', { mode: 'add', names: [a.app], roles });
      if (!r.ok) { toast(`${a.app}: ${r.error}`, true); continue; }
      if (roles.requiredFor || roles.availableFor) got.push(a.app);
      changed += r.changed.length; deployed.push(...r.deployed);
    }
    await loadApps();
    toast(`Standard groups added to ${nWord(changed, 'app')} in the catalog.${failed.length ? ` ${failed.join(', ')} couldn't be made - see the log.` : ''}`, failed.length > 0);
    if (push && deployed.length) sendGroupsNow(deployed);
  }
  if (groupsLoaded) loadGroups();
});
$('btnStdGroups').addEventListener('click', () => openStdGroups([$('aName').value.trim()], true));
// 2.80.41: the editor can take them off too, as the side panel can (one way to handle an app's standard groups).
$('btnStdGroupsOff').addEventListener('click', () => {
  // In the editor (sweep 2.80.41): its standard groups taken out of the editor's own fields - saved with the editor's Save,
  // so the file isn't changed behind the open editor (its Save would refuse then, and edits made here be lost).
  const a = apps.find(x => x.name === editingName); const std = ((a && a.stdAssigned) || []).map(x => String(x.name || x).toLowerCase());
  if (!std.length) return;
  let n = 0;
  for (const id of ['gRequired', 'gAvailable', 'gUninstall']) { const box = $(id); const keep = box.value.split('\n').filter(l => { const off = std.includes(l.trim().toLowerCase()); if (off) n++; return !off; }); box.value = keep.join('\n'); box.dispatchEvent(new Event('input', { bubbles: true })); }
  toast(n ? `${nWord(n, 'standard group')} taken off here - Save keeps it (they stay in Entra ID; the side panel's Remove... can delete them).` : 'Its standard groups are not in these fields.');
});

// Closed without Continue: Prepare deployment stops there.
// 2.80.61: other groups than its own - existing ones, on the app's Groups tab (one app only).
$('stdOther').addEventListener('click', () => { const n = sg && sg.names.length === 1 ? sg.names[0] : ''; $('dlgStdGroups').close(); if (n) editAt(n, 'assign'); });
$('dlgStdGroups').addEventListener('close', () => { if (sg && sg.then && !sg.went) { const t = sg.then; sg.then = null; t(null); } });

// ---------------------------------------------------------------- the bar between list and group (2.38.132)
// The group's room (2.38.133): the list stops where the group would get narrower than 520 px.
makeSplitter({ bar: $('groupSplitter'), side: () => document.querySelector('#viewGroups .panel.side'), prop: '--gside', key: 'ica.groupListWidth', min: 220, room: 532 });

// ---------------------------------------------------------------- make ready (2.39.0)
// One step for what an app still needs to reach its devices: its standard groups when it has none (not a dependency -
// those go with the apps that need them), then Send to Intune (its package built first when needed, its groups with it)
// for apps not in Intune yet, or the settings / groups Intune doesn't have yet for the others. Said first, then done.
// Standard groups (install, uninstall) for apps with none (2.39.0: Make ready, and Add apps' "standard groups for them"):
// made in Entra ID when not there - no members - then added to each app in the catalog. The apps that got their Required
// group (2.39.0 sweep: a group that couldn't be made left the app without - it was sent all the same); null: not started.
// fields (2.54.4): the standard groups chosen last (Standard groups...) - not always Required and Uninstall.
async function applyStdGroups(names, fields = sgPref()) {
  const r = await api('/api/standard-groups', { apps: names });
  if (!r.ok) { toast(r.error, true); return null; }
  const got = [];
  const exists = new Set((r.exists || []).map(lc));
  const label = Object.fromEntries(SG_ROLES.map(([f, l]) => [f, l]));
  const make = r.apps.flatMap(a => fields.map(f => [a[f], a.app, label[f]])).filter(([n]) => n && !exists.has(lc(n)));
  let done = [];
  if (make.length) {
    runDialog('Standard groups', make.map(([n]) => n).join(', '));
    done = await runEach(make.map(([n]) => n), n => { const m = make.find(x => x[0] === n); return { mode: 'Save', name: n, description: `${m[1]} - ${m[2]}`, memberIds: [] }; }, { path: '/api/group-job', log: 'runLog', startText: 'Creating ' });
  }
  for (const a of r.apps) {
    const roles = {};
    for (const f of fields) if (a[f] && (exists.has(lc(a[f])) || done.includes(a[f]))) roles[f] = [a[f]];
    if (roles.requiredFor || roles.availableFor) got.push(a.app);
    if (Object.keys(roles).length) { const x = await api('/api/batch-groups', { mode: 'add', names: [a.app], roles }); if (!x.ok) { toast(`${a.app}: ${x.error}`, true); const i = got.indexOf(a.app); if (i >= 0) got.splice(i, 1); } }
  }
  await loadApps();
  if (groupsLoaded) loadGroups();
  return got;
}
// What Prepare deployment would do for an app (sweep 2.48.1) - the menu, the app page and the run itself use the same test.
function needsPreparing(a) { return !a.hasAppId || !!a.unsent || (!ownGets(a).length && !(a.neededBy || []).length && !a.msHint); }
async function makeReady(names) {
  const list = names.map(n => apps.find(a => a.name === n)).filter(Boolean);
  if (!list.length) return;
  const noGroups = list.filter(a => !ownGets(a).length && !(a.neededBy || []).length && !a.msHint);
  const toSend = list.filter(a => !a.hasAppId).map(a => a.name);
  const unsent = list.filter(a => a.hasAppId && a.unsent);
  const lines_ = [
    toSend.length ? `• Send to Intune: ${toSend.join(', ')} - packages built first where needed, with their groups` : '',
    unsent.length ? `• Send what Intune doesn't have yet: ${unsent.map(a => `${a.name} (${a.unsent.replace(',', ' and ')})`).join(', ')}` : ''].filter(Boolean);
  if (!noGroups.length && !lines_.length) { toast(`${names.length === 1 ? names[0] + ' is' : 'They are'} ready - nothing to do.`); return; }
  // One flow (2.55.0): its steps in one card - the standard groups, the settings and assignments Intune doesn't have
  // yet, Send to Intune for the apps not there. The Standard groups dialog (groups to tick) or the question is its review.
  let choice = null;
  if (noGroups.length) {
    const then = [lines_.length ? 'Then: ' + lines_.map(l => l.replace(/^• /, '')).join('; ') + '.' : '', noGroups.some(a => a.hasAppId) ? 'Their groups are sent to Intune for those already there.' : ''].filter(Boolean).join(' ');
    choice = await new Promise(resolve => openStdGroups(noGroups.map(a => a.name), false, { then: resolve, note: then }));
    if (!choice) return;
  }
  else if (!(await ask(`Prepare ${names.length === 1 ? names[0] : nWord(names.length, 'app')} for deployment?\n\n${lines_.join('\n')}`, { ok: 'Prepare deployment', danger: false }))) return;
  // A changed package goes with its settings (2.64.2) - Send to Intune builds and uploads it; settings alone left it behind.
  for (const a of unsent) if (needsPackage(a) && !a.managed && !toSend.includes(a.name)) toSend.push(a.name);
  // Managed updates (sweep 2.64.4): their package replaced first - the settings step follows it in this flow.
  const replace = unsent.filter(a => needsPackage(a) && a.managed).map(a => a.name);
  const sets = unsent.filter(a => a.unsent.includes('settings') && !(needsPackage(a) && !a.managed)).map(a => a.name);
  const grps = [...new Set([...unsent.filter(a => a.unsent.includes('groups')), ...noGroups.filter(a => a.hasAppId)].map(a => a.name))];
  const steps = [];
  if (choice) steps.push({ label: 'Standard groups', run: async ctx => {
    const r = await stdGroupsFlowStep(ctx, choice);
    // Without a group that installs it isn't sent - it would reach nobody.
    for (const a of noGroups) if (!r.got.includes(a.name)) { const i = toSend.indexOf(a.name); if (i >= 0) toSend.splice(i, 1); const j = grps.indexOf(a.name); if (j >= 0) grps.splice(j, 1); }
    return r.failed.length ? { ok: false, error: `Not made or not added: ${r.failed.join(', ')} - the log says why.` } : { ok: true, text: `${nWord(r.made, 'group')} made, added to ${nWord(r.got.length, 'app')}` };
  } });
  const rebuild = replace.filter(n => (apps.find(a => a.name === n) || {}).packageStale);
  if (rebuild.length) steps.push({ label: 'Build packages', run: async ctx => { const r = await ctx.job('/api/package-start', { names: rebuild }, `Building ${rebuild.join(', ')}...`); return r.ok ? { ok: true, text: rebuild.join(', ') } : { ok: false, error: (r.result && r.result.error) || "Not every package built - the log says why." }; } });
  if (replace.length) steps.push(flowSendStep('package', replace));
  if (sets.length) steps.push(flowSendStep('settings', sets));
  if (grps.length) steps.push(flowSendStep('groups', grps));
  const sentTo = new Set();
  if (toSend.length) steps.push({ label: 'Send to Intune', run: ctx => toSend.length ? flowSendToIntune(ctx, toSend, sentTo) : { ok: true, text: 'Nothing left to send - none got a group that installs it' } });
  await runFlow(`Prepare deployment: ${names.length === 1 ? names[0] : nWord(names.length, 'app')}`, steps, { done: () => loadApps() });
}
// Remove standard groups (2.55.0): an app's own standard groups (by Settings' pattern, exactly) taken off it - its other
// groups stay. Optionally the assignments sent and the groups deleted in Entra ID - only a group no other catalog app
// names, after Intune no longer uses it (removed from the apps, then sent, then deleted: no assignment left to a deleted group).
let rsOpenSeq = 0;
async function openRemoveStdGroups(names) {
  const list = names.map(n => apps.find(a => a.name === n)).filter(a => a && (a.stdAssigned || []).length);
  if (!list.length) { toast(names.length === 1 ? `${names[0]} has none of its standard groups.` : 'None of them has its standard groups.'); return; }
  const roleWord = { requiredFor: 'Required', availableFor: 'Available', uninstallFor: 'Uninstall' };
  // Every app naming the group in any role but the entries taken off here (2.55.0: another selected app too) - it stays
  // in Entra ID then. Worked out from what is ticked, when it is done.
  const usersOf = (g, removed) => apps.filter(a => ['requiredFor', 'availableFor', 'uninstallFor', 'excludeFor'].some(f => (a[f] || []).some(x => lc(x) === lc(g) && !removed.some(r => r.app === a.name && r.field === f && lc(r.name) === lc(g))))).map(a => a.name);
  const rows = list.flatMap(a => a.stdAssigned.map(x => ({ app: a.name, field: x.field, name: x.name, others: usersOf(x.name, [{ app: a.name, field: x.field, name: x.name }]) })));
  // What Entra ID says of each group (connected): found, its members, and whether this tool made it for this app - only
  // such a group is deleted (its description "<app> - <role>"), never one made by hand that happens to have the name.
  const info = new Map();
  const inIntune = list.some(a => a.hasAppId);
  let d = $('dlgRmStd');
  if (!d) {
    d = el('dialog', { id: 'dlgRmStd', class: 'wide', 'aria-labelledby': 'rsTitle' },
      el('h2', { id: 'rsTitle' }), el('p', { class: 'sub', id: 'rsText' }),
      el('div', { class: 'tablewrap' }, el('table', { class: 'plan' }, el('thead', {}, el('tr', {}, ...['', 'Group', 'Role', 'App', 'In Entra ID'].map(t => el('th', { text: t })))), el('tbody', { id: 'rsRows' }))),
      el('label', { class: 'chk', id: 'rsSendRow' }, el('input', { type: 'checkbox', id: 'rsSend' }), 'Then send the assignments to Intune (for the apps there)'),
      el('label', { class: 'chk', id: 'rsDeleteRow' }, el('input', { type: 'checkbox', id: 'rsDelete' }), 'Also delete these groups in Entra ID'),
      el('p', { class: 'why', id: 'rsDelNote' }), el('p', { class: 'err', id: 'rsErr', hidden: true }),
      el('div', { class: 'actions end' }, el('button', { type: 'button', class: 'btn', 'data-close': '', text: 'Cancel', onclick: () => d.close() }), el('button', { type: 'button', class: 'btn danger', id: 'btnRsGo', text: 'Remove' })));
    document.body.append(d);
    if (window.wcSetup) wcSetup(d);
  }
  $('rsTitle').textContent = list.length === 1 ? `Remove ${list[0].name}'s standard groups` : `Remove the standard groups of ${nWord(list.length, 'app')}`;
  $('rsText').textContent = "Its own standard groups (named as in Settings > Releases) are taken off - its other groups stay as they are. The catalog's change can be undone (the bell, or Activity > Catalog changes).";
  $('rsRows').replaceChildren(...rows.map((x, i) => el('tr', {},
    el('td', {}, (() => { const c = el('input', { type: 'checkbox', 'data-rs': String(i), 'aria-label': `${x.name} (${roleWord[x.field]}, ${x.app})` }); c.checked = true; c.addEventListener('change', rsNote); return c; })()),
    el('td', { class: 'mono wrapany', text: x.name }), el('td', {}, el('span', { class: 'pill fixw ' + (x.field === 'uninstallFor' ? 'muted' : 'info'), text: roleWord[x.field] })),
    el('td', { text: x.app }), el('td', { class: 'rsent', 'data-g': x.name }, el('span', { class: 'muted', text: canGraph() ? '...' : 'Not connected' })))));
  $('rsSendRow').hidden = !inIntune; $('rsSend').checked = inIntune;
  $('rsDelete').checked = false; $('rsDelete').disabled = !canGraph(); $('rsDelete').onchange = rsNote;
  $('rsDeleteRow').title = canGraph() ? '' : 'Connect to Intune first (Settings > Connection) - groups are deleted in Entra ID';
  $('rsErr').hidden = true; $('btnRsGo').disabled = false;
  function rsPicked() { return [...d.querySelectorAll('[data-rs]:checked')].map(c => rows[+c.dataset.rs]); }
  // Which ticked groups would be deleted, and why the others are kept.
  function rsPlan(picked) {
    const del = [], kept = [];
    for (const g of [...new Set(picked.map(x => x.name))]) {
      const users = usersOf(g, picked), gi = info.get(lc(g)), mine = picked.filter(x => lc(x.name) === lc(g));
      if (users.length) kept.push(`${g} (${users.join(', ')} still ${users.length === 1 ? 'names' : 'name'} it)`);
      else if (gi && gi.failed) kept.push(`${g} (couldn't be read from Entra ID - left as it is)`);
      else if (gi && gi.found === false) kept.push(`${g} (not in Entra ID - nothing to delete)`);
      else if (gi && !mine.some(x => String(gi.description || '') === `${x.app} - ${roleWord[x.field]}`)) kept.push(`${g} (not made by this app here - its description is "${gi.description || ''}")`);
      else del.push(g);
    }
    return { del, kept };
  }
  function rsNote() {
    const picked = rsPicked(), plan = rsPlan(picked), del = $('rsDelete').checked;
    $('rsDelNote').textContent = !del ? 'The groups stay in Entra ID - another app can use them, or you delete them later on the Groups page.'
      : `Deleting a group can't be undone - its members go with it.${plan.del.length ? ` Deleted: ${plan.del.join(', ')}.` : ' None of them would be deleted.'}${plan.kept.length ? ` Kept: ${plan.kept.join('; ')}.` : ''}`;
    $('btnRsGo').textContent = del && plan.del.length ? 'Remove and delete' : 'Remove';
    $('btnRsGo').classList.toggle('danger', del && plan.del.length > 0); $('btnRsGo').classList.toggle('primary', !(del && plan.del.length > 0));
  }
  rsNote();
  // Its members, so deleting one with members is a decision made seeing them (connected only).
  // This opening's answers only (sweep 2.64.4: a late answer from an earlier opening ran its own rows against this one's
  // ticks), and a group that couldn't be read counts as kept - "Still reading" never ended for it.
  const rsMine = ++rsOpenSeq;
  if (canGraph()) for (const g of [...new Set(rows.map(x => x.name))]) api('/api/group-get', { name: g }).then(r => {
    if (rsMine !== rsOpenSeq) return;
    info.set(lc(g), r.ok ? { found: r.found !== false, description: r.description || '', members: (r.members || []).length } : { failed: true, found: true, description: '', members: 0 });
    for (const td of d.querySelectorAll(`td.rsent[data-g="${CSS.escape(g)}"]`)) td.replaceChildren(!r.ok ? el('span', { class: 'muted', text: 'Not read', title: r.error || '' })
      : r.found === false ? el('span', { class: 'muted', text: 'Not there' }) : el('span', { class: 'pill ' + ((r.members || []).length ? 'warn' : 'muted'), text: (r.members || []).length ? nWord(r.members.length, 'member') : 'No members' }));
    rsNote();
  });
  $('btnRsGo').onclick = async () => {
    const picked = rsPicked();
    if (!picked.length) { $('rsErr').textContent = 'Tick at least one group.'; $('rsErr').hidden = false; return; }
    const send = !$('rsSendRow').hidden && $('rsSend').checked, del = $('rsDelete').checked && canGraph();
    const toDelete = del ? rsPlan(picked).del : [];
    // Deleted only once Intune no longer uses them: not with the send left out for an app in Intune.
    if (toDelete.length && !send && picked.some(x => (apps.find(a => a.name === x.app) || {}).hasAppId)) { $('rsErr').textContent = 'To delete the groups, send the assignments too - Intune still uses them until then.'; $('rsErr').hidden = false; return; }
    // Its members known before deleting (2.55.0): asked only once Entra ID said what each group is.
    if (toDelete.some(g => !info.has(lc(g)))) { $('rsErr').textContent = 'Still reading the groups from Entra ID - a moment.'; $('rsErr').hidden = false; return; }
    if (del && toDelete.length && !(await ask(`Delete ${nWord(toDelete.length, 'group')} in Entra ID after taking ${toDelete.length === 1 ? 'it' : 'them'} off?\n\n${toDelete.join('\n')}\n\nThis can't be undone - members go with ${toDelete.length === 1 ? 'it' : 'them'}.`, { ok: 'Delete them', danger: true }))) return;
    d.close();
    const appsOf = [...new Set(picked.map(x => x.app))], sendTo = appsOf.filter(n => (apps.find(a => a.name === n) || {}).hasAppId);
    const steps = [{ label: 'Remove from the apps', run: async () => {
      const failed = [];
      for (const n of appsOf) {
        const roles = {}; for (const x of picked.filter(y => y.app === n)) (roles[x.field] = roles[x.field] || []).push(x.name);
        const r = await api('/api/batch-groups', { mode: 'remove', names: [n], roles });
        if (!r.ok) failed.push(`${n} (${r.error})`);
      }
      await loadApps(); if (groupsLoaded) loadGroups();
      return failed.length ? { ok: false, error: `Not changed: ${failed.join(', ')}` } : { ok: true, text: `${nWord(picked.length, 'assignment')} taken off ${nWord(appsOf.length, 'app')}` };
    } }];
    if (send && sendTo.length) steps.push(flowSendStep('groups', sendTo));
    // Deleted only after Intune no longer uses them: not when the send was skipped for an app in Intune that had them.
    if (toDelete.length) steps.push({ label: 'Delete the groups in Entra ID', run: async ctx => {
      // Try again: a group gone already (deleted the first time) isn't deleted again - nor counted as failed.
      const left = [];
      for (const g of toDelete) { const r = await api('/api/group-get', { name: g }); if (!r.ok || r.found !== false) left.push(g); }
      if (!left.length) return { ok: true, text: 'Gone already' };
      const r = await ctx.job('/api/group-job', { mode: 'DeleteMany', names: left }, `Deleting ${nWord(left.length, 'group')}...`);
      if (groupsLoaded) loadGroups();
      return r.ok ? { ok: true, text: toDelete.join(', ') } : { ok: false, error: (r.result && r.result.error) || 'Not every group was deleted - the log says why.' };
    } });
    await runFlow(list.length === 1 ? `Remove standard groups: ${list[0].name}` : `Remove standard groups: ${nWord(appsOf.length, 'app')}`, steps);
  };
  d.showModal();
}
function canGraph() { return !!(typeof state !== 'undefined' && state && (state.configured || state.testMode)); }

// Standard groups as a step of a flow (2.55.0): made in Entra ID (or their members added), then added to each app in the
// catalog - a group that couldn't be made isn't added (it would reach nobody). { got: apps with a group that installs, failed, made }.
async function stdGroupsFlowStep(ctx, c) {
  const failed = []; let made = 0;
  for (const [n, body] of c.jobs) {
    ctx.note(`${n}...`);
    const r = await ctx.job('/api/group-job', body, `Creating/updating ${n}...`);
    if (r.ok) made += body.keepDescription ? 0 : 1; else failed.push(c.exists.has(lc(n)) ? `${n} (its members weren't added)` : n);
  }
  const got = [];
  for (const a of c.rows) {
    // Not added only when the group couldn't be made - one whose members weren't added is there all the same.
    const roles = Object.fromEntries(c.fields.map(f => [f, failed.includes(a[f]) ? [] : [a[f]]]).filter(([, v]) => v.length));
    if (!Object.keys(roles).length) continue;
    const r = await api('/api/batch-groups', { mode: 'add', names: [a.app], roles });
    if (!r.ok) { failed.push(`${a.app} (${r.error})`); continue; }
    if (roles.requiredFor || roles.availableFor) got.push(a.app);
  }
  await loadApps(); if (groupsLoaded) loadGroups();
  return { got, failed, made };
}

// ---------------------------------------------------------------- Devices (2.39.0)
// One PC: its user and last sync, the groups it is in, the catalog apps those groups give it and what Intune's inventory
// finds of them on it - and the other catalog apps found on it. Searched as you type; Put in a group adds it to one.
let devSeq = 0, devTimer = 0, devCur = null;
const devSynced = new Set();   // devices asked to sync (2.77.0)
function devConnected() { return !!(typeof state !== 'undefined' && state && (state.configured || state.testMode)); }
// Whether it is connected is asked when searching (2.39.0 sweep: opened as the first page after a reload, the state
// wasn't read yet, and the search stayed off).
function devShown() {
  // Known to be not connected: the page says so in its middle, with the way to set it up (as Groups does).
  const off = typeof state !== 'undefined' && state && !state.configured && !state.testMode;
  $('devEmpty').querySelector('h2').textContent = off ? 'Devices needs the connection' : 'Pick a device';
  const p = $('devEmpty').querySelector('p');
  // 2.80.69: one line - the rest on hover.
  p.textContent = off ? 'Devices, their groups and their apps are read from Intune and Entra ID - set up the connection first.' : 'Search for a PC on the left.';
  p.title = off ? '' : 'You see its user and last sync, the groups it is in, the catalog apps those groups give it - and what Intune\'s inventory finds of them on it: up to date, older, or not there.';
  let b = $('btnDevSetup'); if (!b) { b = el('button', { type: 'button', class: 'btn primary', id: 'btnDevSetup', text: 'Set up the connection', onclick: () => $('connBadge').click() }); p.after(b); }
  b.hidden = !off;
  if (!devCur && !off) $('devFind').focus();
  if (!off) { devAll = null; devSearch(); }
}
// Every Windows device listed at once (2.48.2) - the search narrows the list as you type, in the browser. Read once per
// visit of the page (at most 6000 - beyond that a search also asks Intune, for the ones not in the list).
let devAll = null, devAllMore = false, devAllLoading = null, devOnly = '';
// A device's name as a link to its page (2.50.0) - from an app's devices, its test, a group's members. Found by name
// in the device list (one read, kept), or the list narrowed to it when there are two of that name.
function deviceLink(name) {
  return el('button', { type: 'button', class: 'linkbtn', text: name, title: `Open ${name} on the Devices page`, onclick: e => { e.stopPropagation(); if (typeof hcClose === 'function') hcClose(); openDeviceByName(name); } });
}
// What one user gets (2.67.0): the catalog apps their groups (or [All users]) give them, by role - excluded ones said -
// and their devices, each opening here. Several users match: the list to pick from.
let usrSeq = 0;
async function openUserLookup(q) {
  if (q === undefined) { q = ((await askText('Which user?\n\nTheir sign-in name, or the start of their name.', '', 'Look up')) || '').trim(); if (!q) return; }
  showView('devices');
  const seq = ++usrSeq;
  $('devEmpty').hidden = true; $('devDetail').hidden = true; $('userDetail').hidden = false;
  $('usrName').textContent = q; $('usrMeta').textContent = 'Reading from Entra ID and Intune...'; $('usrPick').replaceChildren();
  skeleton($('usrApps'), 4, 3); for (const id of ['usrDevices', 'usrGroups']) $(id).replaceChildren(el('span', { class: 'muted', text: 'Reading...' })); for (const id of ['usrAppCount', 'usrDevCount', 'usrGroupCount']) $(id).textContent = '';
  const r = await api('/api/user-apps', { q });
  if (seq !== usrSeq) return;
  if (!r.ok) { $('usrMeta').textContent = r.error; for (const id of ['usrApps', 'usrDevices', 'usrGroups']) $(id).replaceChildren(); return; }
  if (r.users) {
    $('usrMeta').textContent = `${nWord(r.users.length, 'user')} match "${q}"${r.users.length >= 10 ? ' (the first 10 - type more of the name)' : ''} - pick one:`;
    for (const id of ['usrApps', 'usrDevices', 'usrGroups']) $(id).replaceChildren();
    $('usrPick').replaceChildren(el('ul', { class: 'usrpick' }, ...r.users.map(u => el('li', {}, el('button', { type: 'button', class: 'linkbtn', text: `${u.name} (${u.upn})`, onclick: () => openUserLookup(u.upn) })))));
    return;
  }
  $('usrName').textContent = r.user.name || r.user.upn; $('usrMeta').textContent = r.user.upn;
  const live = r.assigned.filter(x => !x.excludedBy.length);
  $('usrAppCount').textContent = `(${live.length}${live.length !== r.assigned.length ? `, ${r.assigned.length - live.length} excluded` : ''})`;
  $('usrApps').replaceChildren(...(r.assigned.length ? r.assigned.map(x => el('tr', { class: x.excludedBy.length ? 'muted' : '' },
    el('td', {}, el('button', { type: 'button', class: 'linkbtn', text: x.app, title: `Open ${x.app}`, onclick: () => openAppPage(x.app) })),
    el('td', {}, el('span', { class: 'pill ' + (x.role === 'Required' ? 'ok' : x.role === 'Uninstall' ? 'warn' : 'muted'), text: x.role }), x.excludedBy.length ? el('span', { class: 'why', text: `Excluded by ${x.excludedBy.join(', ')} - they don't get it` }) : ''),
    el('td', { class: 'wrapany', text: x.via.join(', ') }), el('td', { text: x.inIntune ? 'Yes' : 'Not sent yet' })))
    : [el('tr', {}, el('td', { colspan: 4, class: 'muted', text: 'None of their groups gets a catalog app.' }))]));
  $('usrDevCount').textContent = r.devicesRead ? `(${r.devices.length})` : '';
  $('usrDevices').replaceChildren(!r.devicesRead ? el('p', { class: 'muted', text: "Their devices couldn't be read from Intune." })
    : r.devices.length ? el('ul', { class: 'usrdevs' }, ...r.devices.map(d => el('li', {}, el('button', { type: 'button', class: 'linkbtn', text: d.name, title: `Open ${d.name} here`, onclick: () => openDevicePage(d.id) }), el('span', { class: 'muted', text: ` ${d.os}${d.lastSync ? ` · last sync ${fmtWhen(d.lastSync)}` : ''}` }))))
    : el('p', { class: 'muted', text: 'No device in Intune for them.' }));
  $('usrGroupCount').textContent = `(${r.groups.length})`;
  $('usrGroups').replaceChildren(...r.groups.map(g => el('button', { type: 'button', class: 'chip tag linkchip', text: g, title: `Open ${g} on the Groups page`, onclick: () => { showView('groups'); openGroup(g); } })));
}
$('btnUserLookup').addEventListener('click', () => openUserLookup());
$('btnUserAnother').addEventListener('click', () => openUserLookup());

async function openDeviceByName(name) {
  showView('devices'); $('devFind').value = name; devOnly = '';
  const all = await devLoadAll();
  const hits = (all || []).filter(d => String(d.name).toLowerCase() === String(name).toLowerCase());
  await devSearch();
  if (hits.length === 1) openDevicePage(hits[0].id);
}
// Views of the device list (2.50.0): not synced for a week, without a primary user - each with its count.
// 2.80.26: their health too - little free space, an older Windows build than most have, not compliant.
const devBuild = d => { const m = /^10\.0\.(\d+)/.exec(String(d.osVersion || '')); return m ? +m[1] : 0; };
const devLowDisk = d => d.totalGB > 0 && d.freeGB != null && (d.freeGB < 15 || d.freeGB / d.totalGB < 0.1);
let devNewestBuild = 0;
const devOldBuild = d => { const b = devBuild(d); return b > 0 && devNewestBuild > 0 && b < devNewestBuild; };
const devNoncompliant = d => /^(noncompliant|error|conflict)$/i.test(String(d.compliance || ''));
// 2.80.27: behind on Windows updates - its update level (the build's last number) older than the newest your devices on the
// same build have: they all get the same monthly update, so one left behind didn't install it.
const devRev = d => { const m = /^10\.0\.(\d+)\.(\d+)/.exec(String(d.osVersion || '')); return m ? { build: +m[1], rev: +m[2] } : null; };
let devNewestRev = {};
const devBehind = d => { const r = devRev(d); return !!(r && devNewestRev[r.build] && r.rev < devNewestRev[r.build]); };
// 2.80.56: short labels (the whole sentence on hover) - the two chips sat on two rows of the narrow list.
const devViews = [['stale', 'Not synced 7+ days', d => { const t = Date.parse(d.lastSync || ''); return !isNaN(t) && Date.now() - t > 7 * 864e5; }], ['nouser', 'No primary user', d => !d.user && !d.userName],
  ['lowdisk', 'Little free space', devLowDisk], ['oldbuild', 'Older Windows', devOldBuild], ['behind', 'Behind on updates', devBehind], ['noncompliant', 'Not compliant', devNoncompliant]];
function devChips(all) {
  // The build most devices have (2.80.26) - one test PC on a newer one doesn't make every other "older".
  const n = {}; for (const b of all.map(devBuild).filter(Boolean)) n[b] = (n[b] || 0) + 1;
  devNewestBuild = +(Object.entries(n).sort((p, q) => q[1] - p[1] || q[0] - p[0])[0] || [0])[0];
  // The update level most devices on a build have (sweep 2.80.32: the newest one - a pilot PC on next month's or the
  // optional preview update made every other device "behind"); a tie goes to the newer level.
  devNewestRev = {}; { const c = {}; for (const r of all.map(devRev).filter(Boolean)) { c[r.build] = c[r.build] || {}; c[r.build][r.rev] = (c[r.build][r.rev] || 0) + 1; }
    for (const b of Object.keys(c)) devNewestRev[b] = +Object.entries(c[b]).sort((p, q) => q[1] - p[1] || q[0] - p[0])[0][0]; }
  $('devChips').replaceChildren(...devViews.map(([k, t, f]) => [k, t, all.filter(f).length]).filter(([k, , n]) => n || devOnly === k)
    .map(([k, t, n]) => el('button', { type: 'button', class: 'chip', title: { stale: 'Devices that have not checked in with Intune for more than 7 days', nouser: 'Devices without a primary user' }[k] || null, 'aria-pressed': String(devOnly === k), onclick: () => { devOnly = devOnly === k ? '' : k; devSearch(); } }, t, ' ', el('span', { class: 'chipn', text: String(n) }))));
}
async function devLoadAll(fresh) {
  if (devAll && !fresh) return devAll;
  if (devAllLoading) return devAllLoading;
  $('devNote').textContent = 'Reading the devices from Intune...';
  devAllLoading = (async () => {
    const r = await api('/api/device-find', { query: '' });
    devAllLoading = null;
    if (!r.ok) { $('devNote').textContent = r.error; return null; }
    devAll = r.devices; devAllMore = !!r.truncated;
    return devAll;
  })();
  return devAllLoading;
}
// The marks beside a device's name (2.80.26) - what its health says, each with why.
function devMarks(d) {
  const m = [];
  if (devLowDisk(d)) m.push(el('span', { class: 'pill warn devmark', text: `${d.freeGB} GB free`, title: `Only ${d.freeGB} GB of ${d.totalGB} GB free - updates and installs fail when it runs out` }));
  if (devOldBuild(d)) m.push(el('span', { class: 'pill muted devmark', text: `Build ${devBuild(d)}`, title: `Windows ${d.osVersion} - older than the build most of your devices have (${devNewestBuild})` }));
  if (devBehind(d)) { const r = devRev(d); m.push(el('span', { class: 'pill warn devmark', text: 'Updates behind', title: `Windows ${d.osVersion} - most devices on build ${r.build} are at .${devNewestRev[r.build]}: this one didn't install the monthly update they have (a restart pending, Windows Update paused or failing)` })); }
  if (devNoncompliant(d)) m.push(el('span', { class: 'pill err devmark', text: 'Not compliant', title: "Intune's compliance policies say this device isn't compliant - the Intune admin center says which setting" }));
  return m;
}
function devRender(list, note) {
  $('devNote').textContent = note;
  $('devFound').replaceChildren(...list.slice(0, 500).map(d => {
    const li = el('li', { role: 'option', tabindex: '-1', 'aria-selected': String(!!devCur && devCur.id === d.id), class: devCur && devCur.id === d.id ? 'sel' : '' },
      el('span', { class: 'gn' }, el('span', { class: 'n', text: d.name }, ...devMarks(d)), el('span', { class: 'muted small', text: [d.userName || d.user, d.lastSync ? 'synced ' + fmtWhen(d.lastSync) : ''].filter(Boolean).join(' · '), title: d.user || '' })));
    const go = () => { for (const x of $('devFound').children) { x.classList.remove('sel'); x.setAttribute('aria-selected', 'false'); } li.classList.add('sel'); li.setAttribute('aria-selected', 'true'); openDevicePage(d.id); };
    li.addEventListener('click', go);
    li.addEventListener('keydown', e => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); go(); } else if (e.key === 'ArrowDown') { e.preventDefault(); (li.nextElementSibling || li).focus(); } else if (e.key === 'ArrowUp') { e.preventDefault(); (li.previousElementSibling || $('devFind')).focus(); } });
    return li;
  }));
}
async function devSearch() {
  const q = $('devFind').value.trim().toLowerCase(), seq = ++devSeq;
  // The connection not read yet (Devices opened first after a reload): asked again in a moment, not "not set up".
  if (typeof state === 'undefined' || !state) { setTimeout(() => { if (seq === devSeq) devSearch(); }, 400); return; }
  if (!devConnected()) { $('devNote').textContent = 'Devices are read from Intune once the connection is set up (Settings > Connection).'; return; }
  const all = await devLoadAll();
  if (seq !== devSeq) return;
  if (!all) { $('devFound').replaceChildren(); return; }
  // Name, sign-in name or user name - anywhere in it, not only its start.
  devChips(all);
  const view = (devViews.find(v => v[0] === devOnly) || [0, 0, () => true])[2];
  const hit = (!q ? all : all.filter(d => [d.name, d.user, d.userName].some(v => String(v || '').toLowerCase().includes(q)))).filter(view);
  const shown = Math.min(hit.length, 500);
  let note = !q ? (devAllMore ? `The first ${all.length} devices Intune lists - type to narrow the list (a search also asks Intune for the others).` : `${nWord(all.length, 'device')}${all.length > shown ? ` - the first ${shown} shown` : ''} - type to narrow the list.`)
    : hit.length ? `${hit.length} of ${all.length}${hit.length > shown ? ` - the first ${shown} shown, type more to narrow it down` : ''}.` : `No device name, user or sign-in name contains "${$('devFind').value.trim()}".`;
  // More devices than were read: Intune is asked too, for those not in the list.
  if (q && devAllMore && q.length >= 2 && /^[\w.\-@ ]+$/.test(q)) {
    const r = await api('/api/device-find', { query: $('devFind').value.trim() });
    if (seq !== devSeq) return;
    if (r.ok) { const have = new Set(hit.map(d => d.id)); for (const d of r.devices) if (!have.has(d.id)) hit.push(d); note = hit.length ? `${hit.length} of ${all.length} and more from Intune.` : note; }
  }
  devRender(hit, note);
}
$('devFind').addEventListener('input', () => { clearTimeout(devTimer); devTimer = setTimeout(devSearch, 350); });
$('devFind').addEventListener('keydown', e => {
  if (e.key === 'Enter') { e.preventDefault(); clearTimeout(devTimer); devSearch(); }
  else if (e.key === 'ArrowDown') { const f = $('devFound').firstElementChild; if (f) { e.preventDefault(); f.focus(); } }
});
// All software on the device (2.80.26): Intune's inventory as it is - the catalog app it is said beside it.
let devSw = [], devSwWin = false, devSwCat = false;
// 2.80.35: what a list shows for a publisher and a version. A Store / MSIX package's publisher is its certificate's
// subject (CN=..., O=..., L=...) - its organisation shown, else its name; a Store ID (a GUID) is said as one. The full
// text stays in the tooltip. A "version" Intune took from somewhere else (a folder path, a sentence) isn't shown as one.
function swPub(p) {
  p = String(p || '');
  if (!/^CN=/i.test(p)) return el('span', { text: p });
  const part = k => { const m = p.match(new RegExp(`(?:^|,\\s*)${k}=("([^"]*)"|[^,]*)`, 'i')); return m ? (m[2] !== undefined ? m[2] : m[1]).trim() : ''; };
  const o = part('O'), cn = part('CN');
  const text = o || (/^[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}$/i.test(cn) ? 'Store publisher' : cn) || p;
  return el('span', { text, title: p });
}
const swVerOk = v => !!v && v.length <= 40 && !/[\\/:]|\s{2,}/.test(v);
function swVer(v) { v = String(v || ''); return swVerOk(v) ? el('span', { class: 'mono', text: v }) : v ? el('span', { class: 'muted', text: '(no version)', title: `Intune reports "${v}" as its version` }) : el('span', { class: 'muted', text: '-' }); }
function drawDevSoftware() {
  const q = ($('devSwFilter').value || '').trim().toLowerCase();
  // 2.80.35: Windows' own packages left out until shown - as in Devices > Software.
  // 2.80.36: the catalog apps are in the table above - left out here until shown.
  const nWin = devSw.filter(x => x.windows).length, nCat = devSw.filter(x => x.app).length, base = devSw.filter(x => (devSwWin || !x.windows) && (devSwCat || !x.app));
  const rows = base.filter(x => !q || `${x.name} ${x.publisher} ${x.app}`.toLowerCase().includes(q));
  $('devSwCount').textContent = base.length ? `(${q ? `${rows.length} of ` : ''}${base.length})` : '';
  $('devSwWin').replaceChildren(...(nCat ? [el('button', { type: 'button', class: 'chip', 'aria-pressed': String(devSwCat), title: devSwCat ? 'Shown - click to leave them out again' : 'Left out: they are in Catalog apps above. Click to show them here too.', onclick: () => { devSwCat = !devSwCat; drawDevSoftware(); } }, 'Catalog apps', ' ', el('span', { class: 'chipn', text: String(nCat) }))] : []), ...(nWin ? [el('button', { type: 'button', class: 'chip', 'aria-pressed': String(devSwWin), title: devSwWin ? 'Shown - click to leave them out again' : 'Left out: frameworks, runtimes, AI workloads, language packs, codecs and the apps Windows comes with. Click to show them.', onclick: () => { devSwWin = !devSwWin; drawDevSoftware(); } }, "Windows' own packages", ' ', el('span', { class: 'chipn', text: String(nWin) }))] : []));
  $('devSoftware').replaceChildren(...(rows.length ? rows.map(x => el('tr', {}, el('td', { class: 'wrapany', text: x.name }), el('td', {}, swVer(x.version)), el('td', { class: 'wrapany muted' }, swPub(x.publisher)),
    el('td', {}, x.app ? el('button', { type: 'button', class: 'linkbtn', text: x.app, title: `Open ${x.app}'s page`, onclick: () => openAppPage(x.app, 'overview') }) : ''),
    // 2.80.34: off this device - a catalog app by its own uninstall (its uninstall group), another program by a "Remove ..." app.
    el('td', { class: 'devswact' }, !devCur || !devCur.id ? '' : x.app ? (!(apps.find(a => a.name === x.app) || {}).msHint ? el('button', { type: 'button', class: 'btn small', text: 'Uninstall...', title: `Take ${x.app} off ${devCur.name} - its uninstall command, through its uninstall group`, onclick: () => targetDevices(x.app, 'uninstallFor', [devCur.id]) }) : '')
      : !/^CN=/.test(x.publisher || '') ? el('button', { type: 'button', class: 'btn small', text: 'Uninstall...', title: `Take ${x.name} off ${devCur.name} - a "Remove ..." app runs its uninstaller there`, onclick: () => removeProgramFrom(x.name, x.publisher, [devCur.id]) }) : '')))
    : [el('tr', {}, el('td', { colspan: 5, class: 'muted', text: devSw.length ? 'Nothing matches the filter.' : 'Intune lists nothing on it yet - its inventory comes in after the device checks in.' }))]));
}
$('devSwFilter').addEventListener('input', drawDevSoftware);
// Software on all devices (2.80.26): each program by name, its versions and on how many devices - a version opens its devices.
let swAll = null, swOnly = '', swOpen = '', swWinget = false;
// 2.80.32: Windows' own packages (frameworks, runtimes, AI workloads, codecs, its own apps) left out until asked for.
let swShowWin = false;
const swHowText = { name: 'by its name on devices', link: 'linked here by hand', store: 'by its Store / MSIX package name', hint: 'by the name the nightly run found on devices', office: "by Microsoft 365 Apps' own names" };
async function swLink(x, app) {
  const r = await api('/api/software-link', { name: x.name, app });
  if (!r.ok) { toast(r.error, true); return; }
  toast(app ? `${x.name} counts as ${app} here now - its detection in Intune is unchanged.` : `${x.name} is no longer linked to ${x.app}.`);
  swAll = null; openSoftware(true);
}
// 2.80.32: sorted by a click on a column's header (again: the other way) - most devices first until then.
let swSort = 'devices', swDesc = true;
const swCmp = {
  name: (a, b) => a.name.localeCompare(b.name, undefined, { sensitivity: 'base', numeric: true }),
  publisher: (a, b) => (a.publisher || '\uffff').localeCompare(b.publisher || '\uffff', undefined, { sensitivity: 'base' }),
  devices: (a, b) => a.devices - b.devices,
  versions: (a, b) => a.versions.length - b.versions.length,
  winget: (a, b) => (a.outdated || 0) - (b.outdated || 0),
  risk: (a, b) => ((a.cve && a.cve.max) || 0) - ((b.cve && b.cve.max) || 0) || ((a.cve && a.cve.devices) || 0) - ((b.cve && b.cve.devices) || 0),
  app: (a, b) => (a.app || '\uffff').localeCompare(b.app || '\uffff', undefined, { sensitivity: 'base' }),
};
for (const th of document.querySelectorAll('.swtable th[data-swsort]')) th.querySelector('button').addEventListener('click', () => {
  const k = th.dataset.swsort;
  if (swSort === k) swDesc = !swDesc; else { swSort = k; swDesc = k === 'devices' || k === 'versions' || k === 'winget' || k === 'risk'; }
  drawSoftware();
});
let swPending = null, swSeq = 0;
async function openSoftware(fresh) {
  // 2.80.38: a view of Apps of its own (Apps | Releases | Software | Checks) - opened there first.
  if ($('viewSoftware').hidden) { if (fresh) swAll = null; showView('software'); return; }
  if (swAll && !fresh) { drawSoftware(); return; }
  skeleton($('swRows'), 5, 7);
  // 2.80.63: one read at a time - it goes on when you leave the page; coming back waits for that one (it started a
  // second read, and the wait from the start).
  if (!swPending || fresh) { const p = api('/api/software', { fresh: !!fresh, kept: !fresh }); swPending = p; p.finally(() => { if (swPending === p) swPending = null; }); }
  // Only the newest read draws (a slower one started before it - Refresh during a read - came after and drew its list over it).
  const mine = ++swSeq, r = await swPending;
  if (mine !== swSeq || $('viewSoftware').hidden) return;   // left meanwhile: the server keeps it (an hour) - back here it is there at once
  // Not connected (sweep 2.80.38): said as Devices says it, not as an error.
  if (!r.ok) { const off = !devConnected(); $('swRows').replaceChildren(el('tr', {}, el('td', { colspan: 7, class: off ? 'muted' : 'formerror', text: off ? 'The software on your devices is read from Intune once the connection is set up (Settings > Connection).' : r.error }))); return; }
  swAll = r.items || []; swWinget = !!r.wingetRead;
  $('swNote').textContent = `${nWord(swAll.length, 'program')} on your Windows devices${r.truncated ? ' (the first ones Intune listed - there are more)' : ''}, read ${r.at ? fmtWhen(r.at) : 'now'}${r.stale ? ' - reading it anew from Intune...' : ''}. Intune renews a device's inventory about once a week and after a restart - not live.`;
  drawSoftware();
  // 2.80.63: the last read kept on disk, shown at once - read anew behind it, the list swapped in when it is there.
  if (r.stale && !swPending) {
    const p = api('/api/software', { fresh: true }); swPending = p; p.finally(() => { if (swPending === p) swPending = null; });
    const n = await p;
    if (mine !== swSeq) return;
    if (!n.ok) { $('swNote').textContent = $('swNote').textContent.replace(' - reading it anew from Intune...', ` - Intune couldn't be read now: ${n.error}`); return; }
    swAll = null; if (!$('viewSoftware').hidden) { swAll = n.items || []; swWinget = !!n.wingetRead;
      $('swNote').textContent = `${nWord(swAll.length, 'program')} on your Windows devices${n.truncated ? ' (the first ones Intune listed - there are more)' : ''}, read ${n.at ? fmtWhen(n.at) : 'now'}. Intune renews a device's inventory about once a week and after a restart - not live.`; drawSoftware(); }
  }
}
function drawSoftware() {
  if (!swAll) return;
  const q = ($('swFilter').value || '').trim().toLowerCase();
  const all = swAll, nWin = all.filter(x => x.windows).length;
  const base = swShowWin ? all : all.filter(x => !x.windows);
  const views = [['', 'All', () => true], ['catalog', 'In the catalog', x => !!x.app], ['other', 'Not in the catalog', x => !x.app], ['outdated', 'Outdated', x => x.outdated > 0],
    // 2.80.28: in neither the catalog nor winget - the programs only an own package keeps current (when winget's index was read).
    ...(swWinget ? [['nowinget', 'Not in winget', x => !x.app && !x.winget]] : []),
    // 2.80.35: a known vulnerability (NVD) in a version on devices.
    ...(all.some(x => x.cve) ? [['vuln', 'Vulnerable', x => !!(x.cve && x.cve.max)]] : []), ['multi', 'Several versions', x => x.versions.length > 1]];
  if (swOnly === 'nowinget' && !swWinget) swOnly = '';
  $('swChips').replaceChildren(...views.map(([k, t, f]) => el('button', { type: 'button', class: 'chip', 'aria-pressed': String(swOnly === k), onclick: () => { swOnly = k; drawSoftware(); } }, t, ' ', el('span', { class: 'chipn', text: String(base.filter(f).length) }))),
    // 2.80.32: Windows' own packages - hidden until shown (they're half of the list on most PCs, and nothing to manage here).
    nWin ? el('button', { type: 'button', class: 'chip swwin', 'aria-pressed': String(swShowWin), title: swShowWin ? 'Shown - click to leave them out again' : 'Left out: frameworks, runtimes, AI workloads, language packs, codecs and the apps Windows comes with. Click to show them.', onclick: () => { swShowWin = !swShowWin; drawSoftware(); } }, "Windows' own packages", ' ', el('span', { class: 'chipn', text: String(nWin) })) : '');
  const f = (views.find(v => v[0] === swOnly) || views[0])[2];
  const cmp = swCmp[swSort] || swCmp.devices;
  // Ties by name, so the order is the same each time.
  const rows = base.filter(f).filter(x => !q || `${x.name} ${x.publisher} ${x.app}`.toLowerCase().includes(q))
    .sort((a, b) => (swDesc ? -cmp(a, b) : cmp(a, b)) || swCmp.name(a, b));
  for (const th of document.querySelectorAll('.swtable th[data-swsort]')) {
    const on = th.dataset.swsort === swSort;
    th.setAttribute('aria-sort', on ? (swDesc ? 'descending' : 'ascending') : 'none');
    th.classList.toggle('sorted', on); th.classList.toggle('desc', on && swDesc);
  }
  const out = [];
  for (const x of rows.slice(0, 1000)) {
    const open = swOpen === x.name;
    out.push(el('tr', { class: 'swrow' + (open ? ' open' : ''), tabindex: '0', title: 'Show its versions and the devices they are on', onclick: () => { swOpen = open ? '' : x.name; drawSoftware(); }, onkeydown: e => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); swOpen = open ? '' : x.name; drawSoftware(); } } },
      el('td', { class: 'wrapany', text: x.name }), el('td', { class: 'wrapany muted' }, swPub(x.publisher)), el('td', { text: String(x.devices) }),
      el('td', {}, x.versions.length === 1 ? swVer(x.versions[0].version) : el('span', { text: `${x.versions.length} versions` })),
      // 2.80.27: winget has a newer one - on how many devices it is older. 2.80.85: in a column of its own.
      el('td', {}, x.outdated > 0 ? el('span', { class: 'pill warn', text: x.winget.version, title: `winget has ${x.winget.version} (${x.winget.id}) - ${nWord(x.outdated, 'device')} on an older version. Add it to the catalog (managed updates) to keep it current.` }) : ''),
      el('td', {}, swRisk(x)),
      el('td', {}, x.app ? el('button', { type: 'button', class: 'linkbtn', text: x.app, title: `${x.app} - ${swHowText[x.how] || 'by its name'}`, onclick: e => { e.stopPropagation(); openAppPage(x.app, 'overview'); } })
        : x.suggest ? el('span', { class: 'muted swsug', text: `looks like ${x.suggest}?`, title: 'Open the row to link it' }) : '')));
    if (open) out.push(el('tr', { class: 'swdetail' }, el('td', { colspan: 7 }, swDetail(x))));
  }
  $('swRows').replaceChildren(...(out.length ? out : [el('tr', {}, el('td', { colspan: 7, class: 'muted', text: swAll.length ? 'Nothing matches.' : 'Intune lists no software yet.' }))]));
}
// Sweep 2.80.33: an open row - its versions (newest first, a bar for how many devices, which are older than winget's)
// beside a card with what is known about it and what can be done; with many versions, the first five and "Show all".
let swAllVers = false;
// 2.80.35: its known vulnerabilities - the highest CVSS of its versions on devices (red from 9, amber from 7).
const swCls = m => m >= 9 ? 'err' : m >= 7 ? 'warn' : 'info';
function swRisk(x) {
  const c = x.cve;
  // No NVD product known (2.80.65): said - an empty cell looked like a check that found nothing.
  if (!c || !c.product) return el('span', { class: 'muted', text: '-', title: 'Not checked: no NVD product known for it. Open the row - its Vulnerabilities, Set... - to name one (vendor:product).' });
  if (!c.checked) return el('span', { class: 'muted', text: 'not looked up', title: `NVD product ${c.product} - the nightly run looks it up (Settings > Security)` });
  if (!c.max) return el('span', { class: 'muted', text: 'none known', title: `NVD product ${c.product}` });
  return el('span', { class: `pill ${swCls(c.max)}`, text: `CVSS ${c.max}`, title: `Known vulnerabilities on ${nWord(c.devices, 'device')} (NVD, ${c.product})` });
}
// The NVD product it is looked up by (Change...), and its worst version's vulnerabilities linked to the NVD.
function swCveFacts(x) {
  const c = x.cve || {};
  const change = el('button', { type: 'button', class: 'linkbtn', text: c.product ? 'Change...' : 'Set...', title: 'How the NVD names this program (vendor:product) - or - for none', onclick: async e => {
    e.stopPropagation();
    const v = await ask(`NVD product for ${x.name}\n\nHow the National Vulnerability Database names it - vendor:product, as in its CPE names (cpe:2.3:a:vendor:product:...). - for none (not looked up); empty: the one guessed again.`, { ok: 'Save', input: c.product || '', danger: false });
    if (v === null || v === undefined || v === false) return;
    const r = await api('/api/software-cpe', { name: x.name, value: v.trim() });
    if (!r.ok) { toast(r.error, true); return; }
    toast(r.product && r.product !== '-' ? `${x.name} is looked up as ${r.product} - at the next nightly run.` : r.product === '-' ? `${x.name} isn't looked up any more.` : `${x.name}: the NVD product is guessed again.`);
    swAll = null; openSoftware(true);
  } });
  const worst = Object.entries(c.versions || {}).sort((p, q) => q[1].max - p[1].max)[0];
  const list = worst ? el('div', { class: 'swcves' }, ...worst[1].items.map(i => el('a', { href: `https://nvd.nist.gov/vuln/detail/${encodeURIComponent(i.id)}`, target: '_blank', rel: 'noopener', class: 'swcve', title: i.text || '' }, el('span', { class: `pill ${swCls(i.score)}`, text: String(i.score) }), ' ', i.id))) : '';
  const state = !c.product ? el('span', { class: 'muted', text: 'no NVD product - not looked up' })
    : !c.checked ? el('span', { class: 'muted', text: 'not looked up yet (the nightly run, Settings > Security)' })
    : !c.max ? el('span', { class: 'muted', text: 'none known in its versions' })
    : el('span', {}, el('span', { class: `pill ${swCls(c.max)}`, text: `CVSS up to ${c.max}` }), ` on ${nWord(c.devices, 'device')}`);
  return [el('span', { class: 'k', text: 'Vulnerabilities' }), el('span', { class: 'v' }, state, list),
    el('span', { class: 'k', text: 'NVD product' }), el('span', { class: 'v' }, c.product ? el('code', { text: c.product }) : el('span', { class: 'muted', text: 'none' }), ' ', change)];
}
function swDetail(x) {
  const wg = x.winget, maxDev = Math.max(1, ...x.versions.map(v => v.devices || 0));
  const vers = [...x.versions].sort((a, b) => cmpVersion(b.version, a.version));
  const newest = vers.length > 1 ? vers[0].version : '';
  const shown = swAllVers || vers.length <= 6 ? vers : vers.slice(0, 5);
  const rows = shown.map(v => {
    const list = el('div', { class: 'swdevs' });
    const btn = el('button', { type: 'button', class: 'btn small', text: 'Devices', 'aria-expanded': 'false', title: `The devices with ${v.version || 'this version'}`, onclick: async e => {
      e.stopPropagation();
      if (btn.getAttribute('aria-expanded') === 'true') { list.replaceChildren(); btn.setAttribute('aria-expanded', 'false'); return; }
      btn.disabled = true; list.replaceChildren(el('span', { class: 'muted', text: 'Reading...' }));
      const d = await api('/api/software-devices', { id: v.id }); btn.disabled = false; btn.setAttribute('aria-expanded', 'true');
      list.replaceChildren(...(!d.ok ? [el('span', { class: 'formerror', text: d.error })] : d.devices.length ? d.devices.map(dv => el('button', { type: 'button', class: 'chip linkchip', text: dv.name || dv.id, title: [dv.user, dv.lastSync ? 'synced ' + fmtWhen(dv.lastSync) : ''].filter(Boolean).join(' · '), onclick: ev => { ev.stopPropagation(); if (dv.id) { showView('devices'); openDevicePage(dv.id); } } })) : [el('span', { class: 'muted', text: 'Intune names no device for it now.' })]));
    } });
    const old = !!(wg && !wg.lags && v.version && cmpVersion(v.version, wg.version) < 0);
    const fill = el('span'); fill.style.width = `${Math.max(3, Math.round(100 * (v.devices || 0) / maxDev))}%`;
    return el('div', { class: 'swver' + (old ? ' old' : '') },
      el('span', { class: 'swvnum', title: v.version || '' }, swVer(v.version)),
      el('span', { class: 'swtag' }, (() => { const cv = x.cve && x.cve.versions && x.cve.versions[v.version];
        if (cv) return el('span', { class: `pill ${swCls(cv.max)}`, text: `${cv.count} CVE${cv.count === 1 ? '' : 's'} · ${cv.max}`, title: cv.ids.join(', ') + (cv.count > cv.ids.length ? ', ...' : '') });
        return v.version && v.version === newest ? el('span', { class: 'pill ok', text: 'newest here' }) : old ? el('span', { class: 'pill warn', text: 'older than winget' }) : ''; })()),
      el('span', { class: 'swbar', 'aria-hidden': 'true' }, fill),
      el('span', { class: 'swvcount', text: nWord(v.devices, 'device') }), btn, list);
  });
  const more = vers.length > shown.length || (swAllVers && vers.length > 6)
    ? el('button', { type: 'button', class: 'linkbtn swmore', text: swAllVers ? 'Show fewer versions' : `Show all ${vers.length} versions`, onclick: e => { e.stopPropagation(); swAllVers = !swAllVers; drawSoftware(); } }) : '';
  const fact = (k, ...v) => [el('span', { class: 'k', text: k }), el('span', { class: 'v' }, ...v)];
  const wgFact = !wg ? el('span', { class: 'muted', text: swWinget ? 'not found under this name' : 'not looked up' })
    : el('span', {}, el('code', { text: wg.id }), ' ', wg.lags ? el('span', { class: 'muted', text: `lists ${wg.version} - the devices are ahead of it (it updates itself)` })
      : x.outdated ? el('span', { class: 'pill warn', text: `${wg.version} - ${nWord(x.outdated, 'device')} older` }) : el('span', { class: 'muted', text: `${wg.version} - every device has it or newer` }));
  const acts = [];
  if (!x.app && x.suggest) acts.push(el('div', { class: 'swact' }, el('button', { type: 'button', class: 'btn small primary', text: `Link to ${x.suggest}`, title: `It looks like ${x.suggest} - count it as that app here (its detection in Intune stays as it is)`, onclick: e => { e.stopPropagation(); swLink(x, x.suggest); } })));
  // winget has it - into the catalog with managed updates, so the devices get its newer versions from now on.
  if (!x.app && wg) acts.push(el('div', { class: 'swact' }, el('button', { type: 'button', class: 'btn small' + (x.outdated && !x.suggest ? ' primary' : ''), text: 'Add to the catalog...', title: `winget's ${wg.id} (newest ${wg.version}) - added with managed updates: pinned, released through the rings`, onclick: async e => {
    e.stopPropagation();
    if (!(await ask(`Add ${wg.id} to the catalog with managed updates?\n\nwinget's newest is ${wg.version}${x.outdated ? ` - ${nWord(x.outdated, 'device')} have an older one` : ''}. It is added without groups: assign it (its Required groups) to keep those devices current. Nothing is sent yet.`, { ok: 'Add' }))) return;
    const r = await api('/api/add-winget', { items: [{ id: wg.id }], managed: true });
    const added = (r.added || [])[0];
    if (!r.ok || !added) { toast(r.error || ((r.skipped || [])[0]) || 'It wasn\'t added.', true); return; }
    await loadApps(); swAll = null;
    toast(`${added} added with managed updates - assign it to the devices' groups, then send it.`, false, [{ label: `Open ${added}`, run: () => openAppPage(added, 'overview') }]);
    openSoftware(true);
  } })));
  // Not in winget either - only an own package (its installer, uploaded) keeps it current.
  if (!x.app && !wg && swWinget) acts.push(el('div', { class: 'swact' }, el('button', { type: 'button', class: 'btn small', text: 'Add as own package...', title: 'winget doesn\'t have it (under this name) - add an app with its own installer (the vendor\'s .msi or .exe)', onclick: e => { e.stopPropagation(); if (typeof openAdd === 'function') openAdd('installer'); } })));
  // Which catalog app it is - linked by hand, or the link taken back; for this list only (its detection stays as it is).
  if (!x.app && apps.length) {
    const sel = el('select', { 'aria-label': `Catalog app ${x.name} is`, onclick: e => e.stopPropagation() }, el('option', { value: '', text: 'Belongs to a catalog app...' }), ...apps.filter(a => !a.retiringSince).map(a => a.name).sort((a, b) => a.localeCompare(b)).map(n => el('option', { value: n, text: n })));
    acts.push(el('div', { class: 'swact swlink' }, sel, el('button', { type: 'button', class: 'btn small', text: 'Link', title: 'Count it as the chosen catalog app here - its detection in Intune stays as it is', onclick: e => { e.stopPropagation(); if (!sel.value) { toast('Choose the catalog app first.', true); return; } swLink(x, sel.value); } })));
  }
  if (x.app && x.how === 'link') acts.push(el('div', { class: 'swact' }, el('button', { type: 'button', class: 'btn small', text: `Unlink from ${x.app}`, title: 'It was linked here by hand - take the link back', onclick: e => { e.stopPropagation(); swLink(x, ''); } })));
  if (x.app) acts.push(el('div', { class: 'swact' }, el('button', { type: 'button', class: 'btn small', text: `Open ${x.app}`, onclick: e => { e.stopPropagation(); openAppPage(x.app, 'overview'); } })));
  // Off the devices - an app of its own that runs its uninstaller (not for a catalog app, nor a Store / MSIX package).
  // Off the devices - all that have it, the ones chosen, or none yet (its editor then); a catalog app by its own uninstall.
  if (!x.app && !/^CN=/.test(x.publisher || '')) acts.push(el('div', { class: 'swact swdanger' }, el('button', { type: 'button', class: 'btn small danger', text: 'Uninstall from devices...', title: `A script app that takes ${x.name} off chosen devices - its own uninstaller, silently`, onclick: async e => {
    e.stopPropagation();
    const devs = await swDevicesOf(x); if (!devs) return;
    const ids = await chooseDevices({ title: `Remove ${x.name} from which devices?`, text: `The devices that have it - untick the ones that keep it. A script app "Remove ..." runs its uninstaller there, silently (every version, every entry Windows lists). Nothing happens before it is sent.`, devices: devs, ok: 'Continue' });
    if (ids === null) return;
    removeProgramFrom(x.name, x.publisher, ids);
  } })));
  if (x.app && !(apps.find(a => a.name === x.app) || {}).msHint) acts.push(el('div', { class: 'swact swdanger' }, el('button', { type: 'button', class: 'btn small danger', text: 'Uninstall from devices...', title: `Take ${x.app} off chosen devices - its uninstall command, through its uninstall group`, onclick: e => { e.stopPropagation(); uninstallCatalogApp(x.app, x); } })));
  return el('div', { class: 'swpanel' },
    // The bars start in one line: the version column as wide as its longest version (at most 24 characters).
    el('div', { class: 'swvers', style: `--swvw: ${Math.min(24, Math.max(8, ...shown.map(v => swVerOk(v.version) ? v.version.length : 12))) + 1}ch` }, el('h4', { text: `Versions (${vers.length})` }), ...rows, more),
    el('div', { class: 'swside' },
      el('div', { class: 'swfacts' }, ...fact('Publisher', x.publisher ? swPub(x.publisher) : '-'), ...fact('Devices', `${x.devices} in ${nWord(vers.length, 'version')}`),
        ...fact('Catalog', x.app ? el('span', {}, x.app, el('span', { class: 'muted', text: ` - ${swHowText[x.how] || 'by its name'}` })) : el('span', { class: 'muted', text: x.suggest ? `not in it - looks like ${x.suggest}` : 'not in it' })),
        ...fact('winget', wgFact), ...swCveFacts(x)),
      acts.length ? el('div', { class: 'swacts' }, ...acts) : ''));
}
$('btnSoftware').addEventListener('click', () => { if (!devConnected()) { toast('Devices are read from Intune once the connection is set up (Settings > Connection).', true); return; } openSoftware(false); });
$('btnSwRefresh').addEventListener('click', () => openSoftware(true));
$('swFilter').addEventListener('input', () => drawSoftware());
let devOpenSeq = 0;
async function openDevicePage(id) {
  const seq = ++devOpenSeq;
  $('devEmpty').hidden = true; $('devDetail').hidden = false; $('userDetail').hidden = true;
  setEnabled($('btnDevSync'), false, 'Reading the device...'); setEnabled($('btnDevHelp'), false, 'Reading the device...');
  setEnabled($('btnDevSummary'), false, 'Reading the device...'); $('btnDevSummary').textContent = 'Error summary...'; $('btnDevSummary').classList.remove('hasdot'); devSum = null;
  { const b = $('btnDevOlder'); devCur = null; b.textContent = 'Bring up to date...'; b.classList.remove('primary'); setEnabled(b, false, 'Reading the device...'); }
  $('devName').textContent = 'Reading...'; $('devMeta').textContent = ''; $('devGroups').replaceChildren(el('span', { class: 'muted', text: 'Reading...' })); skeleton($('devApps'), 4, 6); skeleton($('devOther'), 6, 1); skeleton($('devSoftware'), 4, 4); $('devSwCount').textContent = ''; devSw = [];
  const r = await api('/api/device-apps', { id });
  if (seq !== devOpenSeq) return;   // another device opened meanwhile
  if (!r.ok) { $('devName').textContent = 'Not read'; $('devMeta').textContent = r.error; $('devApps').replaceChildren(); $('devOther').replaceChildren(); $('devGroups').replaceChildren(); $('devSoftware').replaceChildren(); return; }
  devCur = r.device;
  const d = r.device;
  $('devName').textContent = d.name;
  // 2.45.0: what an update needs, on the button - its catalog apps with an older version (Intune's inventory), in one step.
  devOlder = { list: r.older || [], entra: !!d.entraId }; devOlderButton(new Set());
  // 2.80.27: its Windows version and free space too - what the device list marks.
  $('devMeta').textContent = [d.user ? `Primary user ${d.user}` : 'No primary user', d.osVersion ? `${d.os || 'Windows'} ${d.osVersion}` : d.os, d.totalGB ? `${d.freeGB} of ${d.totalGB} GB free` : '', d.lastSync ? `last sync ${fmtWhen(d.lastSync)}` : 'never synced'].filter(Boolean).join(' · ');
  setEnabled($('btnDevSummary'), !!d.id, 'Not an Intune device.'); if (d.id) loadDevSummary(d.id);
  // 2.80.6: all of its logs - Collect diagnostics on its page in the Intune admin center (Intune refuses it this app).
  { const a = $('devFullLogs'); a.classList.toggle('gone', !d.id);   // in the More menu (2.80.40) - left out there without an Intune ID
 if (d.id) a.href = `https://intune.microsoft.com/#view/Microsoft_Intune_Devices/DeviceSettingsMenuBlade/~/overview/mdmDeviceId/${encodeURIComponent(d.id)}`; }
  setEnabled($('btnDevHelp'), true, '');
  setEnabled($('btnDevSync'), !!d.id && !devSynced.has(d.id), devSynced.has(d.id) ? 'Asked already - it checks in within a few minutes; Reload shows its state then.' : 'Not an Intune device.');
  setEnabled($('btnDevGroup'), !!d.entraId, 'Its Entra ID object wasn\'t found - it can\'t be put in a group from here.');
  $('devGroupCount').textContent = r.groupsRead ? `(${(r.groups || []).length})` : '';
  $('devGroups').replaceChildren(...(!r.groupsRead ? [el('span', { class: 'muted', text: d.entraId ? 'Its groups couldn\'t be read (needs Device.Read.All or Directory.Read.All).' : 'Not in Entra ID - no groups.' })]
    : (r.groups || []).length ? r.groups.map(g => el('button', { type: 'button', class: 'chip tag linkchip', text: g, title: `Open ${g} on the Groups page`, onclick: () => { showView('groups'); openGroup(g); } }))
      : [el('span', { class: 'muted', text: 'In no group.' })]));
  const state_ = x => {
    if (x.role === 'Excluded') return ['muted', 'Excluded'];
    if (x.role === 'Uninstall') return x.found ? ['warn', 'Still there'] : ['ok', 'Removed'];
    if (!x.inIntune) return ['muted', 'Not in Intune yet'];
    if (!x.found) return [x.role === 'Required' ? 'err' : 'muted', x.role === 'Required' ? 'Not found' : 'Not installed'];
    return x.current && x.found.split(', ').some(v => cmpVersion(v, x.current) < 0) ? ['warn', 'Older'] : ['ok', 'Up to date'];
  };
  // What needs a look first (2.50.0): not found, still there, older - then the rest by name; the count of each above.
  const rank = x => { const c = state_(x)[0]; return c === 'err' ? 0 : c === 'warn' ? 1 : 2; };
  const rows = (r.assigned || []).slice().sort((p, q) => rank(p) - rank(q) || String(p.app).localeCompare(String(q.app)));
  const viaN = new Map(); for (const x of rows) { const k = (x.via || []).join(', '); viaN.set(k, (viaN.get(k) || 0) + 1); }
  const usualVia = rows.length > 2 ? [...viaN.entries()].sort((p, q) => q[1] - p[1])[0][0] : null;
  $('devApps').replaceChildren(...(rows.length ? rows.map(x => { const st = state_(x); return el('tr', {},
    el('td', {}, el('button', { type: 'button', class: 'linkbtn', text: x.app, title: `Open ${x.app}'s page`, onclick: () => openAppPage(x.app) })),
    // 2.80.69: the group it comes through on the role's tooltip - written under it only when it isn't the group most of
    // its apps come through (that line under every row was most of the page's text).
    el('td', { class: 'devassign' }, el('span', { class: 'pill ' + (x.role === 'Excluded' || x.role === 'Uninstall' ? 'muted' : 'info'), text: x.role, title: 'via ' + x.via.join(', ') }), x.via.join(', ') !== usualVia ? el('span', { class: 'why inl', text: 'via ' + x.via.join(', ') }) : ''),
    el('td', { class: 'mono', text: x.found || '-' }), el('td', { class: 'mono', text: x.current || '-' }),
    el('td', { class: 'devinv' }, el('span', { class: 'pill fixw ' + st[0], text: st[1] })),
    el('td', { class: 'devstate', 'data-app': x.app }, x.inIntune && x.role !== 'Excluded' ? el('span', { class: 'muted', text: '…' }) : el('span', { class: 'muted', text: '-' }))); })
    : [el('tr', {}, el('td', { colspan: 6, class: 'muted', text: r.groupsRead ? 'None of its groups has a catalog app - Put in a group... gives it one.' : 'Not known - its groups couldn\'t be read.' }))]));
  devAppCount();
  devStates(id, seq, rows.filter(x => x.inIntune && x.role !== 'Excluded').map(x => x.app));
  const mine = new Set(rows.map(x => x.app));
  const other = [...(r.older || []).map(x => ({ ...x, old: true })), ...(r.current || [])].filter(x => !mine.has(x.app));
  // 2.80.36: catalog apps on it that none of its groups gives - in the same table, below the assigned ones.
  $('devOther').replaceChildren(...other.map(x => el('tr', {}, el('td', {}, el('button', { type: 'button', class: 'linkbtn', text: x.app, title: `Open ${x.app}'s page`, onclick: () => openAppPage(x.app) })),
    el('td', { class: 'devassign' }, el('span', { class: 'pill muted', text: 'Not assigned', title: 'Found by Intune\'s inventory, but none of its groups gives it - installed by hand, or by an older assignment' })),
    el('td', { class: 'mono' + (x.old ? ' warntext' : ''), text: x.version, title: x.why ? `Older, but ${x.why}` : '' }), el('td', { class: 'mono', text: x.current || '-' }),
    el('td', {}, el('span', { class: 'pill fixw ' + (x.old ? 'warn' : 'ok'), text: x.old ? 'Older' : 'Up to date' })), el('td', {}, el('span', { class: 'muted', text: '-' })))));
  devSw = r.software || []; drawDevSoftware();
}
// Intune's own state of each of them on this device (2.40.0) - read after the table is drawn (one report each).
async function devStates(id, seq, names) {
  // 25 at a time (2.40.1: the server reads at most 25 - the rest stayed "…").
  const all = [...new Set(names)];
  for (let i = 0; i < all.length; i += 25) {
    const part = all.slice(i, i + 25);
    const r = await api('/api/device-app-states', { id, apps: part });
    if (seq !== devOpenSeq) return;
    devStatesShow(r, new Set(part));
  }
}
// Bring up to date: its catalog apps with an older version - not those Intune reports installed (sweep 2.72.0: the
// inventory is behind for them, and the button offered an update group for an app already up to date).
let devOlder = { list: [], entra: false };
function devOlderButton(behind) {
  const list = devOlder.list.filter(x => !behind.has(x.app)), n = list.length, b = $('btnDevOlder');
  b.textContent = n ? `Bring up to date (${n})...` : 'Up to date';
  b.classList.toggle('primary', !!n);
  setEnabled(b, n > 0 && devOlder.entra, !devOlder.entra ? 'Its Entra ID object wasn\'t found - it can\'t be put in a group from here.' : 'Every catalog app on it is on the current version (Intune\'s inventory, or Intune reports it installed).');
  if (n) b.title = `${nWord(n, 'catalog app')} with an older version on it: ${list.map(x => `${x.app} ${x.version}`).join(', ')} - put it in their update groups in one step`;
}
// The count above the table (2.50.0) - from what each row's Inventory says now.
function devAppCount() {
  const cnt = {}, pills = [...$('devApps').querySelectorAll('td.devinv .pill')];
  for (const p of pills) if (['Not found', 'Older', 'Still there', 'Inventory behind'].includes(p.textContent)) cnt[p.textContent] = (cnt[p.textContent] || 0) + 1;
  $('devAppCount').textContent = pills.length ? `(${pills.length}${Object.keys(cnt).length ? ' - ' + Object.entries(cnt).map(([t, n]) => `${n} ${t.toLowerCase()}`).join(', ') : ''})` : '';
}
function devStatesShow(r, part) {
  for (const td of $('devApps').querySelectorAll('td.devstate[data-app]')) {
    if (!part.has(td.dataset.app)) continue;
    const s = r.ok ? (r.states || {})[td.dataset.app] : null;
    // Intune says installed while the inventory still lists the old version or none (2.68.0): the inventory is behind -
    // Intune's state is its detection rule's answer at the last check-in, the inventory is renewed later (often a day).
    const inv = td.parentElement.querySelector('td.devinv .pill');
    if (s && /^installed/i.test(s.state) && inv && inv.textContent === 'Older') {
      inv.className = 'pill fixw muted'; inv.textContent = 'Inventory behind';
      inv.title = `Intune's inventory still lists the older version - Intune reports it installed (its detection rule found it${s.lastSeen ? ' ' + fmtWhen(s.lastSeen) : ''}). The inventory is renewed later, often within a day.`;
    }
    // Not listed at all (2.80.9): Store apps, scripts (a clean-up, a printer) and packages without their own entry in Apps
    // & Features never show in the inventory - not "behind", it won't catch up. Intune's state is what counts for them.
    else if (s && /^installed/i.test(s.state) && inv && inv.textContent === 'Not found') {
      inv.className = 'pill fixw muted'; inv.textContent = 'Not listed';
      inv.title = `Intune's inventory has no entry by this name - scripts (a clean-up, a printer) and packages without their own entry in Apps & Features never show there; Store apps show under their package name. Intune reports it installed (its detection rule found it${s.lastSeen ? ' ' + fmtWhen(s.lastSeen) : ''}).`;
    }
    if (!s) { if (td.textContent === '…') td.replaceChildren(el('span', { class: 'muted', text: 'Not read', title: r.ok ? 'Intune had nothing for it' : r.error })); continue; }
    const cls = stateClass(s.state);
    td.replaceChildren(el('span', { class: 'pill fixw ' + cls, text: s.state, title: [s.detail, s.lastSeen ? 'Reported ' + fmtWhen(s.lastSeen) : ''].filter(Boolean).join(' - ') }),
      // Not renewed since (2.54.5): an old Failed isn't today's state - said, with when it was.
      staleMark(s.state, s.lastSeen, devCur && devCur.lastSync),
      // Failed here (2.54.0): the app's failed devices and why, one click - on the state's line (2.54.5), the why below.
      cls === 'err' && apps.some(a => a.name === td.dataset.app) ? el('button', { type: 'button', class: 'linkbtn', text: 'Failed devices', title: `Open ${td.dataset.app}'s page at its failed devices`, onclick: () => openStatus(td.dataset.app) }) : '',
      // Intune's routine note (2.80.36: "Superseded applications are detected.") only in the tooltip - not on every row.
      s.detail && !s.error && !/superseded applications are detected/i.test(s.detail) ? el('span', { class: 'why', text: s.detail }) : '',
      // Its error short (2.80.69): the code and its meaning's first clause - the whole of it and the fix on hover.
      s.error ? el('span', { class: 'why', text: `${s.error}${s.meaning ? ' - ' + (typeof apShortMeaning === 'function' ? apShortMeaning(s.meaning) : s.meaning) : ''}`, title: [`${s.error}${s.meaning ? ' - ' + s.meaning : ''}`, s.fix].filter(Boolean).join('\n\n') }) : '');
  }
  devAppCount();
  devOlderButton(new Set([...$('devApps').querySelectorAll('td.devinv .pill')].filter(p => ['Inventory behind', 'Not listed'].includes(p.textContent)).map(p => p.closest('tr').querySelector('td.devstate').dataset.app)));
}
$('btnDevReload').addEventListener('click', () => { if (devCur) openDevicePage(devCur.id); });
// 2.80.5: the device's error summary - read on the PC by a temporary platform script (Intune refuses its diagnostics to this app).
let devSumSeq = 0;
// 2.80.12: its state on the button in the device's head - Error summary..., waiting, or ready with its time (a dot).
let devSum = null;
async function loadDevSummary(id) {
  if (!devCur || devCur.id !== id) return;
  const seq = ++devSumSeq, b = $('btnDevSummary');
  const r = await api('/api/device-summary', { id });
  if (seq !== devSumSeq || !devCur || devCur.id !== id) return;
  devSum = r.ok ? r : null;
  b.classList.remove('hasdot');
  if (!r.ok) { b.textContent = 'Error summary...'; return; }
  const when = r.at ? fmtWhen(r.at) : '';
  if (r.state === 'pending') { b.textContent = 'Error summary (waiting)'; b.title = `Asked ${when} - the PC runs the script at its next check-in (about every hour while it is awake). Faster: restart it, or Restart-Service IntuneManagementExtension on it. The bell says when it is there.`; return; }
  if (r.state === 'ready' || r.state === 'failed') { b.textContent = `Error summary · ${when}`; b.classList.add('hasdot'); b.title = r.state === 'failed' ? `The script failed on the PC (${when}) - open it to see why, or read again.` : `Read ${when} - open it.`; return; }
  b.textContent = 'Error summary...';
  b.title = r.state === 'timeout' ? `Asked, but the PC didn't run it within 24 hours (${when}) - it may be off. Ask again when it is on.` : 'Read this PC with a temporary platform script at its next check-in - changes nothing on it.';
}
async function devSummaryAsk(d) {
  const r = await api('/api/device-summary-start', { id: d.id, name: d.name });
  toast(r.ok ? `${d.name}: a temporary script reads it at its next check-in${r.synced ? ' (asked to check in now too)' : ''} - keep it awake; a restart has it run at once. The bell says when it is there.` : r.error, !r.ok);
  if (devCur && devCur.id === d.id) loadDevSummary(d.id);
}
$('btnDevSummary').addEventListener('click', async () => {
  if (!devCur) return;
  const d = devCur, r = devSum;
  if (r && (r.state === 'ready' || r.state === 'failed')) {
    $('devSumTitle').textContent = `Error summary - ${d.name}`;
    $('devSumWhen').textContent = `${r.state === 'failed' ? 'Failed' : 'Read'} ${r.at ? fmtWhen(r.at) : ''}`;
    $('devSumText').textContent = r.text || '';
    $('dlgDevSummary').showModal(); return;
  }
  if (r && r.state === 'pending') { toast(`${d.name}: asked already - waiting for the PC to run the script. Restart it (or Restart-Service IntuneManagementExtension) to have it run at once.`); return; }
  if (!(await ask(`Read ${d.name}'s error summary?\n\nA temporary platform script, in a temporary group with only this PC, reads it at its next check-in (usually within an hour) - restart pending, the apps Intune failed to install and when, the Intune Management Extension, Windows Installer's failures, this catalog's install logs and Office. It changes nothing on the PC; the script and the group are removed afterwards.`, { ok: 'Read it', danger: false }))) return;
  devSummaryAsk(d);
});
$('btnDevSumClose').addEventListener('click', () => $('dlgDevSummary').close());
$('btnDevSumCopy').addEventListener('click', () => { try { navigator.clipboard.writeText($('devSumText').textContent || ''); toast('Copied.'); } catch (e) { toast('Not copied.', true); } });
$('btnDevSumAgain').addEventListener('click', () => { $('dlgDevSummary').close(); if (devCur) devSummaryAsk(devCur); });
// 2.77.0: this device asked to check in with Intune now - once per device while the page is open (Reload shows it then).
// 2.80.30: help the PC's user with Quick Assist (Microsoft's, in Windows) - it can't be embedded or started from a page, so
// the steps: Ctrl + Windows + Q on your PC gives a code; the message for the user (with that code) is copied to send by
// Teams or mail. Remote Help (Intune Suite) is on the device's page in Intune.
const QUICK_ASSIST_ID = '9P7BP5VNWKX5';
function devHelpMessage(code, de) {
  return de
    ? `Hallo! Ich möchte dir an deinem PC helfen. Drück bitte Strg + Windows-Taste + Q (das öffnet Quick Assist), gib unter "Sicherheitscode vom Assistenten" diesen Code ein: ${code} - und erlaube mir dann, deinen Bildschirm zu sehen bzw. zu steuern.`
    : `Hi! I'd like to help you on your PC. Please press Ctrl + Windows key + Q (that opens Quick Assist), enter this code under "Security code from assistant": ${code} - then allow me to see or control your screen.`;
}
async function devHelp(d) {
  if (!d) return;
  const qa = (typeof apps !== 'undefined' && apps || []).some(x => String(x.wingetId || '').toUpperCase() === QUICK_ASSIST_ID);
  const facts = [d.user ? `Primary user: ${d.user}` : 'No primary user', d.osVersion ? `Windows ${d.osVersion}` : '', d.lastSync ? `last sync ${fmtWhen(d.lastSync)}` : ''].filter(Boolean).join(' - ');
  const v = await ask(`Help the user of ${d.name}\n\n1. On your PC press Ctrl + Windows key + Q - Quick Assist opens. Choose Help someone and sign in: it shows a code.\n2. Type the code here - a message for the user with it is copied, to send by Teams or mail. They enter it and allow you to look or take control.\n\n${facts}${qa ? '' : "\n\nQuick Assist isn't in the catalog: Windows 11 brings it, but Add apps > Recommended (Microsoft) puts it on every PC and keeps it current."}`,
    { input: '', ok: 'Copy message', danger: false, alt: d.id ? 'Remote Help in Intune' : '' });
  if (v === 'alt') { window.open(`https://intune.microsoft.com/#view/Microsoft_Intune_Devices/DeviceSettingsMenuBlade/~/overview/mdmDeviceId/${encodeURIComponent(d.id)}`, '_blank', 'noopener'); return; }
  if (v === null || v === undefined || v === false) return;
  const code = String(v).replace(/[\s-]/g, '').toUpperCase();
  if (!/^[A-Z0-9]{6}$/.test(code)) { toast('Quick Assist\'s code has 6 letters and digits - Help the user... again with it.', true); return; }
  const de = /^de\b/i.test((navigator.languages && navigator.languages[0]) || navigator.language || '');
  const text = devHelpMessage(code, de);
  try { await navigator.clipboard.writeText(text); toast(`Copied - send it to ${d.user || 'the user'} by Teams or mail.`); }
  catch (e) { await ask(`Copy this message\n\n${text}`, { ok: 'Done', danger: false }); }
}
$('btnDevHelp').addEventListener('click', () => devHelp(devCur));
$('btnDevSync').addEventListener('click', async () => {
  if (!devCur) return;
  const d = devCur, b = $('btnDevSync'); b.disabled = true;
  const r = await api('/api/device-sync', { id: d.id, name: d.name });
  if (r.ok) devSynced.add(d.id);
  toast(r.ok ? `${d.name} asked to check in now - Reload in a few minutes shows its state.` : r.error, !r.ok);
  if (devCur && devCur.id === d.id) setEnabled(b, !r.ok, 'Asked already - it checks in within a few minutes; Reload shows its state then.');
});
$('btnDevGroup').addEventListener('click', async () => {
  const d = devCur;   // 2.80.86: the device it was asked for - another one opened meanwhile was put in the group
  if (!d || !d.entraId) return;
  const known = [...new Set(apps.flatMap(a => [...(a.requiredFor || []), ...(a.availableFor || [])]))].filter(g => !/^\[All /.test(g)).sort();
  // A list (2.40.2): the groups the catalog's apps are assigned to - or the name typed, for any other group.
  const pickG = await pickOne({ title: `Put ${d.name} in which group?`, text: 'The groups your apps are assigned to - or type any other group\'s exact name.', placeholder: 'Search or type a group name',
    source: q => { const l = q.toLowerCase(); const hits = known.filter(g => !l || g.toLowerCase().includes(l)).map(g => ({ value: g, label: g, sub: `${apps.filter(a => [...(a.requiredFor || []), ...(a.availableFor || [])].includes(g)).length} app(s)` }));
      return q && !known.some(g => g.toLowerCase() === l) ? [{ value: q, label: `Use "${q}"`, sub: 'a group by this exact name - made if Entra ID has none (asked first)' }, ...hits] : hits; } });
  const g = pickG ? pickG.value.trim() : '';
  if (!g) return;
  // A name Entra ID doesn't have (2.39.0 sweep: a typo made a new group with just this device): asked first.
  const chk = await api('/api/group-check', { names: [g] });
  if (chk.ok && chk.checked && (chk.missing || []).length) {
    const near = chk.close && chk.close[g] ? `\n\nDid you mean ${chk.close[g]}?` : '';
    if (!(await ask(`Entra ID has no group named "${g}".${near}\n\nCreate it as a new security group with only ${d.name} in it?`, { ok: 'Create it', danger: false }))) return;
  }
  const name = d.name, id = d.id;
  runDialog(`Put ${name} in a group`, g);
  runJob({ mode: 'Save', name: g, keepDescription: true, memberIds: [d.entraId] }, ok => {
    if (ok) { toast(`${name} is in ${g}. Intune installs its apps at the next sync.`); setTimeout(() => { if (devCur && devCur.id === id) openDevicePage(id); }, 4000); }
  }, { path: '/api/group-job', log: 'runLog', startText: `Adding ${name} to ${g}...` });
});

// ---------------------------------------------------------------- an app for chosen devices only (2.80.34)
// Choose devices from a list - each ticked to start with; the ids chosen, or null when cancelled.
function chooseDevices({ title, text, devices, ok }) {
  return new Promise(resolve => {
    const boxes = devices.map(d => el('input', { type: 'checkbox', checked: true, 'aria-label': d.name || d.id }));
    const okBtn = el('button', { type: 'button', class: 'btn primary', text: ok || 'Continue' });
    const count = el('span', { class: 'muted devchcount' });
    const upd = () => { const n = boxes.filter(b => b.checked).length; count.textContent = `${n} of ${devices.length} chosen`; okBtn.disabled = !n; };
    const setAll = v => { boxes.forEach(b => { b.checked = v; }); upd(); };
    const dlg = el('dialog', { class: 'ask devchoose', 'aria-label': title },
      el('h2', { text: title }), el('p', { class: 'asktext', text }),
      el('div', { class: 'devchbar' }, el('button', { type: 'button', class: 'linkbtn', text: 'All', onclick: () => setAll(true) }), el('button', { type: 'button', class: 'linkbtn', text: 'None', onclick: () => setAll(false) }), count),
      el('ul', { class: 'devchlist' }, ...devices.map((d, i) => el('li', {}, el('label', {}, boxes[i], el('span', { class: 'devchname', text: d.name || d.id }), el('span', { class: 'muted', text: [d.user, d.version].filter(Boolean).join(' · ') }))))),
      el('div', { class: 'actions end' }, el('button', { type: 'button', class: 'btn', text: 'Cancel', onclick: () => done(null) }), okBtn));
    let finished = false;
    // The toast (and the send cards) may have moved into this dialog while it was on top - put back before it goes, or
    // they went with it and every later message failed.
    const done = v => { if (finished) return; finished = true; dlg.close(); for (const id of ['toast', 'sendStack', 'dlgRun']) { const n = document.getElementById(id); if (n && dlg.contains(n)) document.body.append(n); } dlg.remove(); if (typeof wcStack !== 'undefined') { const i = wcStack.indexOf(dlg); if (i >= 0) wcStack.splice(i, 1); } resolve(v); };
    okBtn.addEventListener('click', () => done(devices.filter((d, i) => boxes[i].checked).map(d => d.id)));
    boxes.forEach(b => b.addEventListener('change', upd));
    dlg.addEventListener('cancel', e => { e.preventDefault(); done(null); });
    document.body.append(dlg); upd(); dlg.showModal();
  });
}
// The devices that have a program (Devices > Software): every version's, each once.
async function swDevicesOf(x) {
  const seen = new Map();
  for (const v of x.versions) {
    const d = await api('/api/software-devices', { id: v.id });
    if (!d.ok) { toast(d.error, true); return null; }
    for (const dv of d.devices || []) if (!seen.has(dv.id)) seen.set(dv.id, { ...dv, version: v.version });
  }
  return [...seen.values()].sort((a, b) => String(a.name).localeCompare(String(b.name)));
}
// The app (a catalog app to take off, role uninstallFor - or a "Remove <program>" app, role requiredFor) for these devices
// only: they go into its standard group of that role, the group is assigned to it, and its groups are sent (the app with
// them when it isn't in Intune yet). Taken off: a device it would install again (Required wins in Intune) is said first,
// and taken out of the app's own install group.
async function targetDevices(appName, role, ids) {
  if (!devConnected()) { toast('Set up the connection first (Settings > Connection).', true); return; }
  const t = await api('/api/target-devices', { name: appName, role, deviceIds: ids });
  if (!t.ok) { toast(t.error, true); return; }
  if (!t.devices.length) { toast(`None of them has an Entra ID object - they can't be put in a group${t.noEntra.length ? ` (${t.noEntra.join(', ')})` : ''}.`, true); return; }
  const off = role === 'uninstallFor', n = nWord(t.devices.length, 'device');
  const lines = [
    `${n} ${t.devices.length === 1 ? 'goes' : 'go'} into ${t.group}, which ${t.already ? 'is already' : 'becomes'} ${off ? 'an Uninstall' : 'a Required'} group of ${appName}; then ${t.inIntune ? 'its groups are sent to Intune' : `${appName} is sent to Intune with its groups`}.`,
    off ? `Intune runs its uninstall command there at the next check-in (Company Portal > Sync speeds it up).` : `It takes the program off there at the next check-in.`,
    t.removeFrom ? `They are taken out of ${t.removeFrom} (its install group) - in Intune, Required wins over Uninstall.` : '',
    (t.conflicts || []).length ? `Careful: ${t.conflicts.map(c => `${c.device} gets it through ${c.groups.join(', ')}`).join('; ')} - Required wins over Uninstall in Intune: take them out of that group (or exclude them there), or it stays.` : '',
    (t.everyone || []).length ? `Careful: ${appName} is Required for ${t.everyone.join(' and ')} - an exclusion is needed there, or it stays installed.` : '',
    t.noEntra.length ? `Left out (no Entra ID object): ${t.noEntra.join(', ')}.` : '',
  ].filter(Boolean);
  if (!(await ask(`${off ? 'Uninstall' : 'Remove'} ${off ? appName : appName.replace(/^Remove /, '')} on ${t.devices.length === 1 ? t.devices[0].name : n}?\n\n${lines.join('\n\n')}`, { ok: off ? 'Uninstall there' : 'Remove there', danger: false }))) return;
  runDialog(`${appName}: ${n}`, t.group);
  const jobs = [{ mode: 'Save', name: t.group, keepDescription: true, memberIds: t.devices.map(d => d.entraId) }];
  if (t.removeFrom && (t.removeIds || []).length) jobs.push({ mode: 'Save', name: t.removeFrom, keepDescription: true, memberIds: [], removeIds: t.removeIds });
  const done = await runEach(jobs.map(j => j.name), g => jobs.find(j => j.name === g), { path: '/api/group-job', log: 'runLog', startText: 'Updating ' });
  if (done.length < jobs.length) { toast(`The group${jobs.length > 1 ? 's' : ''} couldn't all be updated - see the log; nothing was sent.`, true); return; }
  if (!t.already) {
    const r = await api('/api/batch-groups', { mode: 'add', names: [appName], roles: { [role]: [t.group] } });
    if (!r.ok) { toast(r.error, true); return; }
  }
  await loadApps();
  if (t.inIntune) sendGroupsNow([appName]);
  else { $('dpGroups').checked = true; if (!(await openDeploy([appName], { autostart: true }))) { toast(`The devices are in ${t.group}, but ${appName} wasn't sent - send it to Intune.`, true); return; } }
  toast(`${n} in ${t.group} - Intune ${off ? `uninstalls ${appName}` : 'removes the program'} there at the next check-in.`);
}
// A program not in the catalog off chosen devices: its "Remove <program>" app (made, or the one there), for them.
async function removeProgramFrom(name, publisher, devices) {
  const r = await api('/api/software-remove', { name, publisher: publisher || '' });
  if (!r.ok) { toast(r.error, true); return; }
  await loadApps();
  if (!devices || !devices.length) { toast(`${r.name} ${r.existing ? 'is there already' : 'added'} - assign it to the group of the devices ${name} should go from, then send it.`); openEditor(r.name); return; }
  await targetDevices(r.name, 'requiredFor', devices);
}
// A catalog app off chosen devices - the ones that have it to choose from.
async function uninstallCatalogApp(appName, x) {
  const devs = await swDevicesOf(x); if (!devs) return;
  if (!devs.length) { toast(`Intune names no device with ${x.name} now.`, true); return; }
  const ids = await chooseDevices({ title: `Uninstall ${appName} on which devices?`, text: `The devices that have it (${x.name}) - untick the ones that keep it. They go into ${appName}'s uninstall group; its own uninstall command runs there.`, devices: devs, ok: 'Continue' });
  if (ids && ids.length) targetDevices(appName, 'uninstallFor', ids);
}
// ---------------------------------------------------------------- Test on a device (2.40.0)
// A real install on one PC before anyone else gets it - through Intune, as everyone will get it: the PC goes into the
// app's test group (Settings' standard group name with "test"), that group is Required for the app, and its groups are
// sent (or the app is sent with them when it isn't in Intune yet). The app's Test tab and the Devices page show how it went.
async function testOnDevice(appName, deviceId) {
  const app0 = apps.find(x => x.name === appName);
  if (app0 && app0.msHint && !app0.wingetId) { toast("Microsoft's own app in Intune - test it through its groups there.", true); return; }
  if (!devConnected()) { toast('Set up the connection first (Settings > Connection).', true); return; }
  let id = deviceId;
  if (!id) {
    const pick = await pickOne({ title: `Test ${appName} on which PC?`, text: 'Intune\'s devices, searched as you type.', kind: 'Device', placeholder: 'The start of its name', delay: 300, source: pickDeviceSource });
    if (!pick) return;
    id = pick.value;
  }
  const t = await api('/api/test-device', { name: appName, deviceId: id });
  if (!t.ok) { toast(t.error, true); return; }
  // Sending its groups sends all of them (2.40.0 sweep): said plainly - other groups get it at the same time.
  const a0 = apps.find(x => x.name === appName) || {};
  const others = [...(a0.requiredFor || []), ...(a0.availableFor || [])].filter(g => g.toLowerCase() !== t.group.toLowerCase());
  const what = t.inIntune ? `its groups are sent to Intune` : `${appName} is sent to Intune (it isn't there yet), with its groups`;
  const warn = others.length ? `\n\nCareful: it has other groups too - ${others.join(', ')}. They are sent with it${t.inIntune ? '' : ' and get it at the same time'}. To test on this PC alone, take them off first (and add them back after the test).` : '';
  const unsentGroups = t.inIntune && (a0.unsent || '').includes('groups') ? '\n\nIts group changes not sent yet go to Intune with it.' : '';
  if (!(await ask(`Test ${appName} on ${t.device}?\n\n${t.device} goes into ${t.group}, which ${t.already ? 'is already' : 'becomes'} a Required group of ${appName}; then ${what}. Intune installs it there at the next check-in (Company Portal > Sync speeds it up).${warn}${unsentGroups}\n\nThe Test tab of the app shows how it went.`, { ok: others.length && !t.inIntune ? 'Send to all its groups' : 'Test it', danger: !!(others.length && !t.inIntune) }))) return;
  runDialog(`Test ${appName} on ${t.device}`, t.group);
  const added = await runEach([t.group], g => ({ mode: 'Save', name: g, keepDescription: true, memberIds: [t.entraId] }), { path: '/api/group-job', log: 'runLog', startText: `Adding ${t.device} to ` });
  if (!added.length) { toast(`${t.device} couldn't be put in ${t.group} - see the log.`, true); return; }
  if (!t.already) {
    const r = await api('/api/batch-groups', { mode: 'add', names: [appName], roles: { requiredFor: [t.group] } });
    if (!r.ok) { toast(r.error, true); return; }
  }
  await loadApps();
  if (t.inIntune) sendGroupsNow([appName]);
  else { $('dpGroups').checked = true; if (!(await openDeploy([appName], { autostart: true }))) { toast(`${t.device} is in ${t.group}, but ${appName} wasn't sent - send it to Intune (its test starts then).`, true); return; } }
  toast(`${t.device} is in ${t.group} - Intune installs ${appName} there at its next check-in.`, false, [{ label: 'Open the Test tab', run: () => openAppPage(appName, 'test') }]);
}
// 2.80.40: the device's page keeps its main steps in view (Bring up to date, Help the user, Sync now, Error summary);
// the rest in one More menu, Reload as the round icon the other pages have.
setTimeout(() => { // 2.80.56: Help the user... in More too - the head had six buttons. Error summary stays out: its button shows when one is
// waiting or ready (a dot), which a menu would hide.
foldIntoMenu(['btnDevTest', 'btnDevGroup', 'btnDevHelp', 'devFullLogs'], { id: 'btnDevMore', title: 'Test an app here, put it in a group, help the user, its logs in Intune' }); reloadIcon('btnDevReload'); }, 0);
$('btnDevTest').addEventListener('click', async () => {
  if (!devCur) return;
  const id = devCur.id;
  const it = await pickOne({ title: `Test which app on ${devCur.name}?`, text: 'It goes into that app\'s test group, which is Required for it - Intune installs the app there at its next check-in.', kind: 'App', placeholder: 'Search the catalog\'s apps', source: pickAppSource() });
  if (it) testOnDevice(it.value, id);
});

// The By device dialog for this device (2.40.1): its older versions put in their update groups - one place to start from.
$('btnDevOlder').addEventListener('click', async () => {
  if (!devCur) return;
  // This device at once (2.54.0) - not the list of every device read first, then it picked again.
  openDevice({ id: devCur.id, name: devCur.name });
});

// ---------------------------------------------------------------- pick one from a list (2.40.2)
// pickOne({ title, text, kind, source }) -> the chosen item, or null. source(q) gives the items for what is typed:
// [{ value, label, sub, disabled }] (or a promise of them, for a search in Intune). Arrows move, Enter picks, Escape cancels.
function pickOne(o) {
  return new Promise(resolve => {
    const d = $('dlgPick'), q = $('pickQuery'), list = $('pickList');
    $('pickTitle').textContent = o.title; $('pickText').textContent = o.text || ''; q.value = ''; q.placeholder = o.placeholder || 'Type to search';
    let seq = 0, timer = 0, done = false, drawing = false;
    const finish = v => { if (done) return; done = true; d.close(); resolve(v); };
    const draw = async () => {
      clearTimeout(timer); timer = 0;
      const my = ++seq;
      drawing = true;
      let items; try { items = await Promise.resolve(o.source(q.value.trim())); } finally { if (my === seq) drawing = false; }
      if (my !== seq || done) return;
      if (items && items.note !== undefined) { $('pickNote').textContent = items.note; }
      const rows = (items && items.items) || items || [];
      if (!(items && items.note !== undefined)) $('pickNote').textContent = rows.length ? '' : (q.value.trim() ? 'Nothing matches.' : '');
      list.replaceChildren(...rows.slice(0, 60).map((it, i) => {
        const li = el('li', { role: 'option', tabindex: '-1', class: it.disabled ? 'done' : '', 'aria-disabled': String(!!it.disabled), title: it.disabled || '' },
          o.kind ? el('span', { class: 'pill fixw mtype ' + (o.kind === 'Device' ? 'ok' : 'info'), text: o.kind }) : '',
          el('span', { class: 'mmain' }, el('span', { class: 'mname', text: it.label }), it.sub ? el('span', { class: 'msub', text: it.sub }) : ''), el('span'));
        const pick = () => { if (!it.disabled) finish(it); };
        li.addEventListener('click', pick);
        li.addEventListener('keydown', e => {
          const all = [...list.children], k = all.indexOf(li);
          if (e.key === 'Enter') { e.preventDefault(); pick(); }
          else if (e.key === 'ArrowDown') { e.preventDefault(); (all[k + 1] || li).focus(); }
          else if (e.key === 'ArrowUp') { e.preventDefault(); (all[k - 1] || q).focus(); }
        });
        return li;
      }));
    };
    q.oninput = () => { clearTimeout(timer); timer = setTimeout(draw, o.delay || 0); };
    q.onkeydown = e => {
      if (e.key === 'ArrowDown') { const f = list.querySelector('li:not(.done)'); if (f) { e.preventDefault(); f.focus(); } }
      else if (e.key === 'Enter') {
        e.preventDefault();
        // Typed on and not searched yet (2.80.86): the list is still the one before - its first row isn't what was typed.
        const first = () => { const f = list.querySelector('li:not(.done)'); if (f) f.click(); };
        if (timer) draw().then(() => { if (!timer) first(); }); else if (!drawing) first();
      }
    };
    d.addEventListener('close', () => finish(null), { once: true });
    list.replaceChildren(); $('pickNote').textContent = '';
    d.showModal(); q.focus(); draw();
  });
}
// The catalog's apps to pick from - name, and where each stands.
const pickAppSource = (only = () => true) => q => apps.filter(a => only(a) && (!q || a.name.toLowerCase().includes(q.toLowerCase()))).sort((x, y) => x.name.localeCompare(y.name))
  .map(a => ({ value: a.name, label: a.name, sub: [a.wingetId || (a.office ? 'Microsoft 365 Apps' : 'own installer'), a.hasAppId ? 'in Intune' : 'not in Intune yet'].join(' · '),
    disabled: a.msHint && !a.wingetId ? "Microsoft's own app in Intune - test it through its groups there" : '' }));
// Intune's devices whose name starts with what is typed.
const pickDeviceSource = async q => {
  if (q.length < 2) return { items: [], note: 'Type the start of its name or its user (2 letters or more).' };
  if (!/^[\w.\-@ ]+$/.test(q)) return { items: [], note: 'Search with letters, digits, dots, dashes, @ and spaces only.' };
  const r = await api('/api/device-find', { query: q });
  if (!r.ok) return { items: [], note: r.error };
  return { items: r.devices.map(d => ({ value: d.id, label: d.name, sub: [d.user, d.os, d.lastSync ? 'synced ' + fmtWhen(d.lastSync) : ''].filter(Boolean).join(' · ') })), note: r.devices.length ? (r.devices.length >= 20 ? '20 shown - type more to narrow it down.' : '') : 'No device in Intune starts with that, and no user of one (sign-in or display name, 3 letters or more).' };
};
