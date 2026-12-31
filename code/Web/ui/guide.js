// Build and send (2.55.0): one card with both steps - the build, then the send.
function buildAndSend(name) { return buildAndSendFlow(name); }
// No group gets it (2.38.130): the next step is choosing who - the editor at Assignments; sending would change nothing.
// 2.38.131: the app's own groups in one go - made in Entra ID and added to it (Settings: Name of standard groups).
// Assignments (2.40.1): its Required and Available groups - not its test group while a test runs (one PC isn't "who").
// One colour per install state (2.40.1: the same state had different colours on the app page and the Devices page).
function stateClass(state, waiting) { const s = String(state || ''); return /^installed/i.test(s) ? 'ok' : /fail|error/i.test(s) ? 'err' : waiting || /not applicable|not installed|not reported|waiting|not sent/i.test(s) ? 'muted' : 'info'; }
function ownGets(a) { const t = String(a.testGroup || '').toLowerCase(); return [...(a.requiredFor || []), ...(a.availableFor || [])].filter(g => !t || String(g).toLowerCase() !== t); }
// 2.39.0: everything it still needs in one go - its standard groups, then Send to Intune with them.
const makeReadyStep = a => ({ icon: 'prepare', label: 'Prepare deployment...', title: 'Adds its standard groups (install, uninstall), then sends it to Intune - you confirm first', run: () => makeReady([a.name]) });
const stdGroupsStep = a => ({ icon: 'stdgroups', label: 'Standard groups...', title: 'Make its own groups (install, uninstall, available) and add them to it', run: () => openStdGroups([a.name], false) });
const whoGetsItStep = a => ({ icon: 'assign', label: 'Assignments...', title: 'Choose its groups (the editor, Assignments) - then send them', run: async () => { await openEditor(a.name); const t = document.querySelector('.edtab[data-i="2"]'); if (t) t.click(); } });
const buildSendStep = a => ({ icon: 'buildsend', label: 'Build and send to Intune', title: 'Build the package, then send it to Intune', run: () => buildAndSend(a.name) });
// Intune App Catalog - web interface: finding the way. Each app's stage and next step, the
// side panel, "Ready to deploy?" in the editor, getting started, the "?" explanations, the
// release timeline, and the job tray. Loaded last but one (before app.js starts the page).
'use strict';

// ---------------------------------------------------------------- an app's stage and its next step
const onApp = (a, act) => { selected.clear(); selected.add(a.name); lastClicked = a.name; renderApps(); menuAction(act); };
async function takeVersionFor(a) {
  // Only this app is asked about (not every app), and the toast says which version it pinned - the side panel's Version lists the others.
  toast(`Asking winget for ${a.name}'s versions...`);
  const w = await api('/api/winget-versions', { id: a.wingetId });
  if (!w.ok || !w.versions.length) { toast(w.error || 'winget had no version for it.', true); return; }
  const r = await api('/api/app-quick', { name: a.name, field: 'appVersion', value: w.versions[0] });
  await loadApps();
  toast(r.ok ? `${a.name} is pinned to ${w.versions[0]} (winget's newest). Another version: pick it under Version in the side panel.` : r.error, !r.ok,
    r.ok ? [{ label: 'Send to Intune', run: () => openDeploy([a.name]) }] : []);
}
const isWauApp = a => /^\s*(Romanitho\.)?winget[\s\-_.]*auto[\s\-_]*update\s*$/i.test(a.name || '') || /^Romanitho\.Winget-AutoUpdate$/i.test(a.wingetId || '');
// How the app gets new versions, in words - the same for the stage, the panel and the editor.
function updatesText(a, managed) {
  if (managed) return pilotGroupsKnown && !pilotGroupsKnown.length ? 'managed - released to everyone at once' : 'managed - pilot first';
  if (a.msHint && !a.wingetId) return 'Microsoft keeps it updated (created in Intune)';
  if (a.office && !a.wingetId) return 'Microsoft keeps it updated on its update channel';
  if (a.wingetId && isStoreId(a.wingetId)) return 'the Microsoft Store keeps it updated';
  if (!a.wingetId) return 'a custom installer - the version you package';
  return "winget's newest at install time, not updated afterwards";
}
// Its delivery changed and Intune still has the other (2.76.0) - the stage, Send all waiting and the list's view agree.
function deliveryToSend(a) { return !!(a.managed && a.hasAppId && !a.pilotVersion && (a.delivery || '') !== (a.deliverySent || '')); }
function stageOf(a) {
  // Microsoft 365 Apps (2.38.21): no installer, command or detection of its own - like a Store app.
  const own = !a.wingetId && !a.office;
  // Another admin (or another window) is changing it right now: no next step until that's done.
  if (a.busy) return { key: 'busy', label: 'Being changed', cls: 'warn', why: `Being changed right now by ${a.busy}. The list shows the result once it's done (Reload).` };
  if (tenantState(a) === 'missing') return { key: 'tenant', label: 'Other tenant', cls: 'warn', why: 'Its App ID belongs to another tenant - copied catalog?', next: { label: 'Clear App ID', title: 'Forget the link, so Send to Intune creates it in this tenant', run: () => onApp(a, 'clearid') } };
  if (isWauApp(a)) return { key: 'retire', label: 'Retire', cls: 'muted', why: a.hasAppId ? 'Winget-AutoUpdate - replaced by managed updates. Retire it to take it off the devices.' : 'Winget-AutoUpdate - replaced by managed updates. It isn\'t in Intune from this catalog: remove it from the catalog.', next: a.hasAppId ? { label: 'Retire...', title: 'Uninstall it from its groups\' devices, then delete it from Intune', run: () => onApp(a, 'retire') } : null };
  // Nothing to do here for it (it's added in Intune itself) - no "next step" button that only opens the editor again.
  if (a.msHint && !a.hasAppId) return { key: 'msapp', label: 'Microsoft app', cls: 'muted', why: a.msHint };
  // A starter set script app with newer scripts in this version (2.38.79): one click puts them in, Send to Intune sends them.
  if (a.starterUpdate) return { key: 'scripts', label: 'Newer scripts', cls: a.starterEdited ? 'warn' : 'info', why: `This version of the app ships newer scripts for ${a.name}${a.starterEdited ? ' - its scripts were changed here since it was added, and updating replaces those changes' : ''}. Update scripts puts them in (the old ones go to Backups); Send to Intune then builds and sends it.`, next: { label: 'Update scripts', title: 'Put in the scripts this version ships - App ID, groups, settings and its other files stay', run: () => updateStarterScripts(a) } };
  if (/issue|Check failed/.test(a.audit || '')) return { key: 'look', label: 'Needs a look', cls: 'warn', why: 'Intune differs from the catalog (last check).', next: { label: 'Checks', title: 'See what differs and fix it', run: () => showChecksFor(a.name) } };
  if (own && !a.hasAppId && !a.hasInstall) return { key: 'draft', label: 'Draft', cls: 'muted', why: 'It needs an install command (editor: Install).', next: { label: 'Edit', title: 'Set its install command', run: () => openEditor(a.name) } };
  if (own && !a.hasAppId && !a.hasDetection) return { key: 'draft', label: 'Draft', cls: 'muted', why: 'It needs a detection rule - Send to Intune refuses a custom package without one.', next: { label: 'Edit', title: 'Set its detection rule (Detection)', run: () => openEditor(a.name) } };
  if (own && a.packageMissing) return { key: 'draft', label: 'Draft', cls: 'muted', why: 'Its installer isn\'t packaged yet - Build it now, or Send to Intune builds it (2.38.76).', next: { label: 'Build', title: 'Build the .intunewin from its packages folder', run: () => onApp(a, 'package') }, also: buildSendStep(a) };
  // Built, but a file in its packages folder changed since (2.38.53): Intune gets the old package until it is built again.
  if (own && a.packageStale && !a.packageMissing) return { key: 'rebuild', label: 'Rebuild package', cls: 'warn', why: `Files in its packages folder changed after its package was built (${fmtWhen(a.packageBuilt)})${(a.packageChanges || []).length ? ` - ${a.packageChanges.join('; ')}` : ''} - ${a.hasAppId ? 'Intune still has the old one' : 'the package still holds the old ones'}.`, also: buildSendStep(a), next: { label: 'Build', title: 'Build the .intunewin again from its packages folder', run: () => onApp(a, 'package') } };
  if (needsAttention(a)) return { key: 'look', label: 'Needs a look', cls: 'warn', why: (a.status || '').split('; ').map(p => statusLabel[p] || p).join('; '), next: { label: 'Edit', title: 'Open it in the editor', run: () => openEditor(a.name) } };
  // A package built from other files than the one in Intune (2.38.54): Send to Intune uploads it - a rebuild of the
  // same files isn't one (the server compares what they were built from).
  // Managed updates (2.38.64): a send doesn't upload it - Replace package does (same version, other files).
  if (own && a.hasAppId && a.packageReplace) return { key: 'pkgsend', label: 'New package to send', cls: 'warn', why: `Its package was built again from changed files${a.packageBuilt ? ` (${fmtWhen(a.packageBuilt)})` : ''} - Intune still has the old one. Managed updates: a send doesn't upload it; Replace package does (same version). A new version goes through Release new version.`,
    next: { label: 'Replace package', title: 'Upload the package under the app as it is in Intune', run: () => replacePackageNow(a.name) } };
  if (own && a.hasAppId && a.packageToSend) return { key: 'pkgsend', label: 'New package to send', cls: 'warn', why: `Its package was built again from changed files${a.packageBuilt ? ` (${fmtWhen(a.packageBuilt)})` : ''} - Intune still installs the old one. Send to Intune uploads it.`,
    next: { label: 'Send to Intune', title: 'Send it to Intune with the new package', run: () => onApp(a, 'deploy') } };
  // Its delivery changed and Intune still has the other (2.76.0): Send to Intune puts it in Intune that way.
  if (deliveryToSend(a))
    return { key: 'unsent', label: 'Changes to send', cls: 'warn', why: `Its delivery changed to ${a.delivery === 'package' ? 'a package' : 'winget on the device'} - Intune still has ${a.deliverySent === 'package' ? 'the package' : 'winget'}. Send to Intune puts it there that way (the same version, under the app as it is).`,
      next: { label: 'Send to Intune', title: 'Send it to Intune as it is delivered now', run: () => openDeploy([a.name]) } };
  // Changed in the catalog since it was last sent: the send it needs is the next step.
  if (a.hasAppId && a.unsent) {
    const s = a.unsent.split(','), what = s.map(x => x === 'settings' ? 'its settings' : 'its groups').join(' and ');
    return { key: 'unsent', label: 'Changes to send', cls: 'warn', why: `Changed in the catalog since it was last sent from here: ${what}.`,
      next: s.includes('settings') && s.includes('groups') ? { icon: 'send', label: 'Send changes', title: 'Send its settings and its groups to Intune (no package upload)', run: () => sendChangesNow([a.name]) }
        : s.includes('settings') ? { label: 'Send settings', title: 'Send its settings to Intune (no package upload, groups untouched)', run: () => sendSettingsNow([a.name]) }
        : { label: 'Send assignments', title: 'Send its assignments to Intune', run: () => sendGroupsNow([a.name]) } };
  }
  if (!a.hasAppId) {
    if (a.managed && !own && !a.version) return { key: 'draft', label: 'Draft', cls: 'muted', why: 'Managed updates: it needs the version to start from.', next: { label: 'Pin newest', title: "Pin winget's newest version (another one: Version in the side panel)", run: () => takeVersionFor(a) } };
    // A dependency of other apps (2.38.132): it needs no group - Intune installs it with them. Sent on its own, or with them.
    const deps = a.neededBy || [], depWho = deps.length === 1 ? deps[0] : `${deps.length} apps`;
    if (deps.length && !ownGets(a).length) return { key: 'ready', label: 'Ready - dependency', cls: 'info', why: `${deps.join(', ')} depend${deps.length === 1 ? 's' : ''} on it - it needs no group: Intune installs it with ${deps.length === 1 ? 'that app' : 'them'}. Not in Intune yet (sending ${depWho} sends it first).`, next: { label: 'Send to Intune', title: 'Create it in Intune - no group needed, it goes with the apps that depend on it', run: () => openDeploy([a.name]) } };
    // As the editor's "Ready to send?" list: no group yet means Intune would have it for nobody.
    if (!ownGets(a).length) return { key: 'ready', label: 'Ready - no assignments', cls: 'warn', why: 'Everything else is set - but no group gets it yet, so in Intune nobody would have it. Assignments are in the editor.', next: whoGetsItStep(a), also: makeReadyStep(a) };   // 2.38.25: no Groups... button in the list - Assignments are set in the editor or the side panel
    return { key: 'ready', label: 'Ready to send', cls: 'info', why: 'Everything is set - not in Intune yet.', next: { label: 'Send to Intune', title: 'Create it in Intune', run: () => openDeploy([a.name]) } };
  }
  if (a.pilotVersion) {
    // The same main step as on Updates and Home (2.53.0): failed installs first - See why - then the ring or Promote.
    const steps = releaseSteps(a.name, { version: a.pilotVersion, ring: a.pilotRing || 0, ringCount: 1 + ((prefs && prefs.releaseRings) || []).length, fastTrack: !!a.pilotFast }, { failed: !!(instCounts && instCounts[a.name] && instCounts[a.name].failed) });
    // As on Updates: a ring still to go is the next step; everyone only after the last ring (or on the fast track).
    const rings = 1 + ((prefs && prefs.releaseRings) || []).length, next = !a.pilotFast && (a.pilotRing || 0) < rings - 1;
    const p = { version: a.pilotVersion, ring: a.pilotRing || 0, ringCount: rings, ringName: (a.pilotRing || 0) === 0 ? 'Pilot' : ((((prefs && prefs.releaseRings) || [])[(a.pilotRing || 0) - 1] || {}).name || `Ring ${(a.pilotRing || 0) + 1}`) };
    return { key: 'pilot', label: 'In pilot', cls: 'warn', why: `${a.pilotVersion} is with ${p.ringName === 'Pilot' ? 'the pilot groups' : p.ringName}; everyone else has ${a.version || 'the current version'}.`,
      next: steps.main, also: steps.main.icon === 'why' ? steps.forward : null };
  }
  // An own package watching winget (2.36.0): the new installer is fetched first, then released.
  // In Intune (2.38.28): said as what it is for the devices - released (and which version), deployed, an update waiting,
  // or in Intune for nobody - not "Everyone" for an app no group gets.
  // Assignments: Required and Available - an Uninstall or Excluded group alone gives it to nobody (2.38.31).
  const gets = ownGets(a);
  // A dependency (2.38.132): in Intune for the apps that need it - fine without groups.
  if (!gets.length && (a.neededBy || []).length) return { key: 'everyone', label: 'In Intune - dependency', cls: 'ok', why: `In Intune for ${a.neededBy.join(', ')} - Intune installs it with ${a.neededBy.length === 1 ? 'that app' : 'them'}; it needs no group of its own.` };
  if (!gets.length) return { key: 'everyone', label: 'In Intune - no assignments', cls: 'warn', why: 'It is in Intune, but no group gets it - no device has it from there. Set its assignments in the editor or the side panel.', next: whoGetsItStep(a), also: makeReadyStep(a) };
  const gw = gets.length === 1 ? gets[0] : `${gets.length} groups`;
  if (a.managed && a.newerOnWinget && !a.wingetId && a.watchWinget) return { key: 'everyone', label: 'Update available', cls: 'info', why: `${gw} ${a.version ? `have ${a.version}` : 'have it'}; winget (${a.watchWinget}) has ${a.wingetVersion}.`, next: { label: 'Get new installer...', title: `Download ${a.wingetVersion} into its folder, then release it`, run: () => fetchWatched(a.name) } };
  if (a.managed && a.newerOnWinget) return { key: 'everyone', label: 'Update available', cls: 'info', why: `${gw} ${a.version ? `have ${a.version}` : 'have it'}; winget has ${a.wingetVersion} - release it ${releaseRoute()}.`, next: { label: 'Release...', title: `Release ${a.wingetVersion} ${releaseRoute()}`, run: () => openRelease(a.name) } };
  // 2.38.66: one word for both - "Released" (managed updates) and "Deployed" (the others) meant the same: in Intune, the
  // groups have it. How new versions come is in the tooltip.
  return { key: 'everyone', label: 'In Intune', cls: 'ok',
    why: a.managed ? `In Intune for ${gw}: ${a.version || 'its version'} on every ring; new versions go ${releaseRoute()}.` : `In Intune for ${gw} - ${updatesText(a, false)}.` };
}
function stageCell(a) {
  const s = stageOf(a);
  // Changes to send (2.38.8): pointing at it shows what changed since the last send, field by field.
  const pill = s.key === 'unsent'
    ? unsentPill(a, s)
    : el('span', { class: 'pill ' + s.cls, text: s.label, title: [s.label, s.why, a.status ? 'Status: ' + a.status : ''].filter(Boolean).join('\n') });
  return pill;
}
// Its next step in a column of its own (2.48.2): the stage is a label, the buttons line up at the right in one size.
// Next steps as icons in the list (2.49.1): every row one line high; the step's name and what it does on pointing.
// Static icon shapes only - nothing from the catalog goes into them.
// 2.62.1: a version in the pick lists, said as what picking it does - it pins it.
function verOptText(v, newest) { return newest ? `${v} - pin this version (winget's newest now)` : `${v} - pin this version`; }
const stepIcons = {
  assign: '<circle cx="9" cy="8" r="3.5"/><path d="M2.5 20a6.5 6.5 0 0 1 13 0"/><path d="M16 4.5a3.5 3.5 0 0 1 0 7"/><path d="M18 14a6 6 0 0 1 3.5 6"/>',
  stdgroups: '<circle cx="9" cy="8" r="3.5"/><path d="M2.5 20a6.5 6.5 0 0 1 13 0"/><path d="M19 8v6M16 11h6"/>',
  prepare: '<path d="M5 12h14"/><path d="M13 6l6 6-6 6"/><path d="M5 5v14"/>',
  sendgroups: '<path d="M22 2 11 13"/><path d="M22 2 15 22l-4-9-9-4z"/><circle cx="6" cy="19" r="2"/>',
  send: '<path d="M22 2 11 13"/><path d="M22 2 15 22l-4-9-9-4z"/>',
  buildsend: '<path d="M14.7 6.3a4 4 0 0 0 5 5L22 14l-8 8-2.3-2.3a4 4 0 0 0-5-5L4 12l8-8z"/><path d="M2 22l4-4M2 18v4h4"/>',
  build: '<path d="M14.7 6.3a4 4 0 0 0 5 5L22 14l-8 8-2.3-2.3a4 4 0 0 0-5-5L4 12l8-8z"/>',
  replace: '<path d="M4 8h14l-4-4"/><path d="M20 16H6l4 4"/>',
  older: '<rect x="3" y="4" width="18" height="12" rx="1"/><path d="M8 20h8M12 16v4"/><path d="M12 7v6M9.5 9.5 12 7l2.5 2.5"/>',
  update: '<circle cx="12" cy="12" r="9"/><path d="M12 16V8"/><path d="M8.5 11.5 12 8l3.5 3.5"/>',
  withdraw: '<circle cx="12" cy="12" r="9"/><path d="M8 12h8"/>',
  rollback: '<path d="M3 12a9 9 0 1 0 3-6.7"/><path d="M3 3v6h6"/><path d="M12 8v4l3 2"/>',
  add: '<path d="M12 5v14M5 12h14"/>',
  managed: '<rect x="5" y="11" width="14" height="10" rx="1"/><path d="M8 11V7a4 4 0 0 1 8 0v4"/>',
  release: '<path d="M12 17V4"/><path d="M6 10l6-6 6 6"/><path d="M4 21h16"/>',
  promote: '<circle cx="12" cy="12" r="9"/><path d="M8 12l3 3 5-6"/>',
  nextring: '<path d="M6 17l5-5-5-5"/><path d="M13 17l5-5-5-5"/>',
  installer: '<path d="M12 3v12"/><path d="M6 11l6 6 6-6"/><path d="M4 21h16"/>',
  pin: '<path d="M12 17v5"/><path d="M8 3h8l-1 6 3 3H6l3-3z"/>',
  edit: '<path d="M4 20h4L19 9l-4-4L4 16z"/>',
  checks: '<path d="M12 3l8 3v6c0 5-3.5 8-8 9-4.5-1-8-4-8-9V6z"/><path d="M9 12l2 2 4-4"/>',
  clearid: '<circle cx="12" cy="12" r="9"/><path d="M9 9l6 6M15 9l-6 6"/>',
  scripts: '<path d="M14 3H6v18h12V7z"/><path d="M14 3v4h4"/><path d="M10 13l-2 2 2 2M14 13l2 2-2 2"/>',
  retire: '<rect x="3" y="4" width="18" height="5" rx="1"/><path d="M5 9v11h14V9"/><path d="M10 13h4"/>',
  why: '<circle cx="11" cy="11" r="7"/><path d="M20 20l-4-4"/><path d="M11 8v3.5M11 14h.01"/>',
  go: '<path d="M5 12h14"/><path d="M13 6l6 6-6 6"/>',
  // 2.61.0: for the More menu.
  info: '<circle cx="12" cy="12" r="9"/><path d="M12 11v5M12 8h.01"/>',
  copy: '<rect x="9" y="9" width="11" height="11" rx="1.5"/><path d="M5 15V5a1 1 0 0 1 1-1h10"/>',
  device: '<rect x="4" y="5" width="16" height="11" rx="1"/><path d="M2 19h20"/>',
  trash: '<path d="M4 7h16"/><path d="M9 7V4h6v3"/><path d="M6 7l1 13h10l1-13"/>',
  userminus: '<circle cx="9" cy="8" r="3.5"/><path d="M2.5 20a6.5 6.5 0 0 1 13 0"/><path d="M16 11h6"/>',
  stdminus: '<circle cx="9" cy="8" r="3.5"/><path d="M2.5 20a6.5 6.5 0 0 1 13 0"/><path d="M16 11h6"/><path d="M16 4.5h6"/>',
  refresh: '<path d="M20 11a8 8 0 0 0-14.5-4.5L4 8"/><path d="M4 3v5h5"/><path d="M4 13a8 8 0 0 0 14.5 4.5L20 16"/><path d="M20 21v-5h-5"/>',
  export: '<path d="M12 15V3"/><path d="M7 8l5-5 5 5"/><path d="M5 21h14"/>',
  download: '<path d="M12 3v12"/><path d="M7 10l5 5 5-5"/><path d="M5 21h14"/>',
  external: '<path d="M14 4h6v6"/><path d="M20 4l-9 9"/><path d="M18 14v5a1 1 0 0 1-1 1H5a1 1 0 0 1-1-1V7a1 1 0 0 1 1-1h5"/>',
  more: '<circle cx="6" cy="12" r="1"/><circle cx="12" cy="12" r="1"/><circle cx="18" cy="12" r="1"/>',
};
// A step without its own icon key gets one by its label.
const stepIconFor = [
  [/^Assignments/, 'assign'],
  [/^Standard groups/, 'stdgroups'],
  [/^Prepare deployment/, 'prepare'],
  [/^Send assignments/, 'sendgroups'],
  [/^Send/, 'send'],
  [/^Build and send/, 'buildsend'],
  [/^Build/, 'build'],
  [/^Replace package/, 'replace'],
  [/^Update older/, 'older'],
  [/^Update to|^Update\.\.\./, 'update'],
  [/^Withdraw/, 'withdraw'],
  [/^Roll back/, 'rollback'],
  [/^Add to catalog/, 'add'],
  [/^Turn on managed/, 'managed'],
  [/^Release/, 'release'],
  [/^Promote/, 'promote'],
  [/^Next ring/, 'nextring'],
  [/^Get new installer/, 'installer'],
  [/^Pin/, 'pin'],
  [/^Edit/, 'edit'],
  [/^Checks/, 'checks'],
  [/^Clear App ID/, 'clearid'],
  [/^Update scripts/, 'scripts'],
  [/^Retire/, 'retire'],
];
// Reached by Tab like every other button (2.49.2) - the list's arrow keys leave a focused button alone.
// Its name and what it does in a tooltip on pointing and on focus (2.50.0); on a narrow screen the name beside the icon.
// The main step is filled (2.50.0) - the others quiet next to it.
// A release's steps (2.53.0), one rule for Apps, Updates and an app's page: the main one is See why when it is on hold
// or devices failed it, else the next ring while there is one, else Promote. -forward: the step on (ring or Promote).
function releaseSteps(name, p, o) {
  const ringLeft = !p.fastTrack && p.ring < p.ringCount - 1;
  const forward = ringLeft ? { icon: 'nextring', label: 'Next ring...', title: 'Give it to the next release ring too', run: () => advanceRelease(name, p) }
    : { icon: 'promote', label: 'Promote...', title: 'Give it to everyone (shows how the pilot went first)', run: () => promoteRelease(name) };
  const why = { icon: 'why', label: 'See why...', title: 'Every device\'s state, and the errors explained', run: () => openStatus(name) };
  return { main: o && (o.hold || o.failed) ? why : forward, forward, why };
}
function stepButton(step, extra) {
  const key = (step.icon && stepIcons[step.icon] ? step.icon : '') || (stepIconFor.find(([re]) => re.test(step.label)) || [null, 'go'])[1];
  const name = step.label.replace(/\.\.\.$/, '');
  const b = el('button', { type: 'button', class: 'btn small iconbtn next' + (extra ? ' ' + extra : ''), 'aria-label': name, 'data-itip': name, 'data-itipmore': step.title || '', 'data-step': key,
    onclick: e => { e.stopPropagation(); step.run(); }, ondblclick: e => e.stopPropagation() });
  b.innerHTML = `<svg viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${stepIcons[key]}</svg>`;
  b.append(el('span', { class: 'iblabel', text: name, 'aria-hidden': 'true' }));
  return b;
}
// 2.64.2: the standard groups on every app's row - add them, or take them off once it has them - quiet until the row is
// pointed at, so the next step (when there is one) stays what catches the eye.
function stdGroupsQuick(a) {
  if (a.msHint || (typeof isWauApp === 'function' && isWauApp(a)) || (a.neededBy || []).length && !ownGets(a).length) return '';
  return (a.stdAssigned || []).length
    ? stepButton({ icon: 'stdminus', label: 'Remove standard groups...', title: `Take ${a.name}'s standard groups off it (${a.stdAssigned.map(x => x.name).join(', ')}) - and delete them in Entra ID when nothing else uses them`, run: () => openRemoveStdGroups([a.name]) }, 'quiet')
    : stepButton({ icon: 'stdgroups', label: 'Standard groups...', title: `Give ${a.name} its own groups - install, uninstall, available - named as in Settings`, run: () => openStdGroups([a.name], false) }, 'quiet');
}
// 2.80.61: every row the same five places for its steps - Send, Build, Release, Groups, Check - each one there when it
// can be done (coloured), greyed when not; the steps moved from row to row (and named ones mixed in), the eye searched.
// Only two looks: possible or not. A step of no place (a rare one) takes the last free place.
const stepSlots = [['send', ['send', 'sendgroups', 'buildsend', 'prepare'], 'Send to Intune'], ['build', ['build', 'replace', 'installer', 'scripts'], 'Build the package'],
  ['release', ['release', 'promote', 'nextring', 'update', 'older', 'rollback', 'withdraw', 'managed', 'pin'], 'Release or promote a version'],
  ['stdgroups', ['assign', 'stdgroups', 'stdminus'], 'Groups'], ['why', ['why', 'checks', 'edit', 'clearid', 'retire', 'go', 'info'], 'See why']];
function nextStepCell(a) {
  const s = stageOf(a);
  const steps = [s.next, s.also].filter(Boolean).map(x => ({ step: x, extra: 'on' }));
  if (!s.next) { const q = stdGroupsQuick(a); if (q) steps.push({ node: q }); }
  const keyOf = x => x.node ? x.node.dataset.step : ((x.step.icon && stepIcons[x.step.icon] ? x.step.icon : '') || (stepIconFor.find(([re]) => re.test(x.step.label)) || [null, 'go'])[1]);
  const placed = stepSlots.map(() => null), rest = [];
  for (const x of steps) { const k = keyOf(x), i = stepSlots.findIndex(([, keys]) => keys.includes(k)); if (i >= 0 && !placed[i]) placed[i] = x; else rest.push(x); }
  for (const x of rest) { const i = placed.lastIndexOf(null); if (i >= 0) placed[i] = x; }
  return el('span', { class: 'stage slots' }, ...placed.map((x, i) => {
    if (x) { const b = x.node || stepButton(x.step, x.extra); b.classList.remove('primary', 'also', 'quiet'); b.classList.add('on'); return b; }
    const [icon, , name] = stepSlots[i];
    const g = el('button', { type: 'button', class: 'btn small iconbtn next off', disabled: true, 'aria-label': `${name} - not now`, 'data-itip': name, 'data-itipmore': 'Not for this app now', 'data-step': icon, tabindex: '-1' });
    g.innerHTML = `<svg viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${stepIcons[icon]}</svg>`;
    return g;
  }));
}

function unsentPill(a, s) {
  // Reachable by Tab (2.38.12) - the card is the only place that says what changed.
  const b = el('button', { type: 'button', class: 'pill pillbtn ' + s.cls, text: s.label, 'aria-haspopup': 'dialog', 'aria-expanded': 'false', 'aria-controls': 'cmpCard',
    'aria-label': `${s.label} - show what changed since the last send` });
  return hoverCardOn(b, async still => {
    const parts = a.unsent.split(',');
    // 2.80.52: its groups waiting - Intune asked first. Has it the catalog's groups already (taken off or changed in the
    // Intune portal, a note lost), that is what was sent: the note is put right, nothing is sent, and the pill goes.
    // Something else than both the catalog and the last send from here: changed in Intune - said in the card.
    const [r, v] = await Promise.all([api('/api/unsent-diff', { name: a.name }), parts.includes('groups') && devConnected() ? api('/api/groups-verify', { names: [a.name] }) : Promise.resolve(null)]);
    if (!still()) return;
    const ver = v && v.ok ? (v.apps || []).find(x => x.name === a.name) : null;
    if (v && v.ok && (v.healed || []).includes(a.name)) {
      toast(`${a.name}: Intune has these groups already - noted as sent, nothing to send.`);
      await loadApps(); if (!parts.includes('settings')) return;
    }
    if (!r.ok) { toast(r.error, true); return; }
    // The catalog on the left (2.80.48), as in Checks' compare - what you edit, then what Intune has.
    const healedNow = v && v.ok && (v.healed || []).includes(a.name);
    const rows = r.rows.filter(x => !(healedNow && /^(Required|Available|Uninstall|Excluded|Assignment filter|Filter mode|Notifications)/i.test(String(x.field))));
    const outside = ver && ver.outside ? ` Intune's assignments were changed outside this app since: a send would ${[(ver.toAdd || []).length ? `add ${ver.toAdd.join(', ')}` : '', (ver.toRemove || []).length ? `remove ${ver.toRemove.join(', ')}` : ''].filter(Boolean).join(' and ')} - Read from Intune takes Intune's instead.` : '';
    hcOpen(b, { title: `${a.name} - changes to send`, sub: `${s.why}${ver && !healedNow ? ' Intune was asked just now.' : ''}${outside}`, left: 'Catalog now', right: 'Intune has (last sent)', newLeft: true,
      rows: rows.map(x => ({ field: x.field, left: x.now, right: x.sent })),
      empty: 'Only the order or spacing changed - nothing a person would see.',
      note: r.fromHistory ? 'From the change history - it was last sent by an earlier version · Esc closes' : 'Long values are shortened here · Esc closes',
      buttons: [
        ...(parts.includes('settings') ? [el('button', { type: 'button', class: 'btn small primary', text: 'Send settings', onclick: () => { hcClose(); sendSettingsNow([a.name]); } })] : []),
        ...(parts.includes('groups') && !healedNow ? [el('button', { type: 'button', class: 'btn small' + (parts.includes('settings') ? '' : ' primary'), text: 'Send assignments', onclick: () => { hcClose(); sendGroupsNow([a.name]); } })] : []),
        ...(ver && ver.outside ? [el('button', { type: 'button', class: 'btn small', text: 'Read from Intune...', 'data-pull': '', onclick: () => { hcClose(); openPull([a.name]); } })] : []),
        el('button', { type: 'button', class: 'btn small', text: 'Edit', onclick: () => { hcClose(); openEditor(a.name); } })] });
  });
}

// ---------------------------------------------------------------- the toolbar's next step
// 2.80.79: no side panel - a click on an app opens its page (the panel's Overview is the page's Overview tab).
function updatePanel() { $('btnNext').hidden = true; }
let panelRefocus = '';
// into (2.40.0): the app page's Overview tab - the same content, without the panel's head.
async function fillPanel(a, into) {
  const seq = 0, p = into, s = stageOf(a);
  const r = await api('/api/app-get', { name: a.name });
  if (into && !into.isConnected) return;   // the app's page moved on meanwhile
  const app = r.ok ? r.app : {};
  const fact = (k, v) => v ? el('div', { class: 'kv' }, el('span', { class: 'k', text: k }), el('span', { text: v })) : '';
  // Quick edits right here: a group added or taken off, the version - saved at once (the editor isn't needed).
  const quick = async (body, refocus) => { const x = await api('/api/app-quick', { name: a.name, ...body }); if (!x.ok) { toast(x.error, true); return false; }
    // A script app's marker follows the version: its package has to be built again before it's sent.
    if ((x.scripts || []).length) toast(`Saved. ${x.scripts.join(', ')} now ${x.scripts.length === 1 ? 'writes' : 'write'} the new version - build the package again before sending it.`, false, [{ label: 'Build', run: () => onApp(a, 'package') }, { label: 'Build and send', run: () => buildAndSend(a.name) }]); else toast('Saved.'); panelRefocus = refocus || ''; if (into && document.activeElement && into.contains(document.activeElement)) document.activeElement.blur(); await loadApps(); return true; };
  // 2.80.44: one way to edit an app's groups everywhere - the editor's and Add apps' group boxes (chipify: chips with x,
  // "Add...", the same group suggestions), here saved at once: what was added and taken off since the box was drawn.
  const groups = (k, field, list, always) => {
    if (!(list || []).length && !always) return '';
    const ta = el('textarea', { rows: '1', 'aria-label': `${k} groups` }); ta.value = (list || []).join('\n');
    const wrap = el('span', { class: 'gedit assignbox' }, ta);
    chipify(ta, { noBackspace: true });
    // Saved one after the other (review): two quick changes didn't wait for each other, so the second could diff against
    // a list the first hadn't saved yet. A save that fails reloads the apps - the box shows what the catalog has.
    let had = [...(list || [])], chain = Promise.resolve();
    ta.addEventListener('change', () => { chain = chain.then(async () => {
      const now = ta.value.split('\n').map(x => x.trim()).filter(Boolean), same = (p, q) => p.toLowerCase() === q.toLowerCase();
      const add = now.filter(x => !had.some(h => same(h, x))), off = had.filter(h => !now.some(x => same(h, x)));
      let ok = true;
      for (const g of off) { if (!(await quick({ field, remove: g }, `${k} groups: add a group`))) { ok = false; break; } had = had.filter(h => !same(h, g)); }
      if (ok) for (const g of add) { if (!(await quick({ field, add: g }, `${k} groups: add a group`))) { ok = false; break; } had.push(g); }
      if (!ok) { ta.value = had.join('\n'); if (typeof loadApps === 'function') loadApps(); }
    }).catch(() => {}); });
    return el('div', { class: 'kv' }, el('span', { class: 'k', text: k }), wrap);
  };
  const btn = (text, title, run, primary) => el('button', { class: 'btn small' + (primary ? ' primary' : ''), text, title, onclick: run });
  const iconAct = (icon, label, run) => { const b = el('button', { type: 'button', class: 'btn small ghost iconbtn', 'aria-label': label, title: label, onclick: run }); b.innerHTML = `<svg viewBox="0 0 24 24" width="15" height="15" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${stepIcons[icon]}</svg>`; return b; };
  const pilot = (app.releases || []).find(x => x.state === 'pilot');
  const msOnly = !!(a.msHint && !a.wingetId), noVersion = msOnly || !!(a.office && !a.wingetId) || !!(a.wingetId && isStoreId(a.wingetId));
  const groupsHere = !(msOnly && !a.hasAppId), assignFirst = s.next && /^Assignments/.test(s.next.label) && groupsHere;
  const pnext = assignFirst ? (s.also || null) : s.next, palso = assignFirst ? null : s.also;
  p.replaceChildren(
    into ? '' : el('div', { class: 'phead' }, iconFor(a), el('h2', { text: a.name }),
      el('button', { class: 'btn small', text: 'App page', 'aria-label': `${a.name}: app page`, title: 'Its overview, settings, devices, versions, activity and test', onclick: () => openAppPage(a.name) }),
      el('button', { class: 'btn small ghost iconbtn pclose', text: '×', 'aria-label': 'Close this panel', title: 'Close this panel', onclick: () => { selected.clear(); renderApps(); } })),
    // 2.69.0: all fine and nothing to do - no box saying so; the facts below say where it stands.
    s.cls === 'ok' && !pnext ? '' : into ? (s.why ? el('p', { class: 'muted', text: s.why }) : '') : el('div', { class: 'pstage' }, el('span', { class: 'pstagehead ' + s.cls }, el('span', { class: 'pdot', 'aria-hidden': 'true' }), el('span', { text: s.label })), s.why ? el('span', { class: 'pstagewhy', text: s.why }) : ''),
    // 2.61.0: Assignments... isn't offered here when the panel's own Assignments (+ Add) are right below - the other step leads.
    // 2.71.0: no "Next step:" label - the words above say what to do, the buttons are the step.
    pnext ? el('div', { class: 'pnext' }, btn(pnext.label, pnext.title, pnext.run, true), palso ? btn(palso.label, palso.title, palso.run) : '') : '',
    // 2.33.0: it replaced an MSI line-of-business app as Win32 - that one is still in Intune until it is retired.
    a.lobToRetire ? el('div', { class: 'plob' }, el('span', { text: 'The MSI line-of-business app this one replaces is still in Intune. Once this Win32 app has its groups, retire it: devices keep the software - this app finds it by the same MSI product code.' }),
      btn('Retire the MSI app...', 'Delete the old MSI line-of-business app from Intune', () => retireLobApp(a.name))) : '',
    // An MSI line-of-business app in Intune, not moved yet: what to do.
    !a.lobToRetire && a.hasAppId && isLobMsi(a) ? el('div', { class: 'plob' }, el('span', { text: "In Intune it is an MSI line-of-business app - it can't be updated as Win32, and Intune never gives the .msi back. Upload the .msi in the editor (App), Package it, then Send to Intune creates it as a Win32 app with its groups." })) : '',
    app.managedUpdates ? releaseTimeline(pilot ? pilot.ring : (a.hasAppId ? 99 : -1), !!(pilot && pilot.fastTrack), null, pilot ? pilot.version : a.version) : '',
    // 2.80.41: what the last Checks found for this app, here - its fixes are one click away (Checks lists every app's).
    (() => { const mine = typeof shownFindings === 'function' ? shownFindings().filter(f => (f.catalogName || f.app) === a.name) : [];
      if (!mine.length) return '';
      return el('div', { class: 'pchecks' }, el('b', { text: `Checks found ${nWord(mine.length, 'thing')} to look at` }),
        el('ul', {}, ...mine.slice(0, 4).map(f => el('li', { text: `${f.area ? f.area + ': ' : ''}${String(f.problem || f.intune || '').slice(0, 160)}` }))),
        btn('Fix in Checks...', 'Every finding for this app, with its fixes', () => showChecksFor(a.name))); })(),
    el('div', { class: 'pfacts' },
      // No version to pick for an app Microsoft or the Store keeps up to date - the row isn't shown at all.
      noVersion ? '' : (() => {
        const base = a.version ? (a.managed ? `${a.version} (pinned)` : a.version) : a.wingetId && !isStoreId(a.wingetId) ? (a.managed ? 'not pinned yet' : 'newest') : '(none)';
        const text = [base, a.pilotVersion ? `pilot ${a.pilotVersion}` : '', a.newerOnWinget ? `winget has ${a.wingetVersion}` : '', (a.previousVersions || []).length ? `kept: ${a.previousVersions.join(', ')}` : ''].filter(Boolean).join(' - ');
        // A Winget app without settings of its own gets them (the defaults) with the version picked.
        const canEdit = (app.hasMetadata || (a.wingetId && !isStoreId(a.wingetId))) && !(app.managedUpdates && a.hasAppId);
        const extra = [a.pilotVersion ? `pilot ${a.pilotVersion}` : '', (a.previousVersions || []).length ? `kept: ${a.previousVersions.join(', ')}` : ''].filter(Boolean).join(' · ');
        if (!canEdit) return el('div', { class: 'kv' }, el('span', { class: 'k', text: 'Version' }), el('span', {}, [base, extra].filter(Boolean).join(' · ')));
        // One steady field: the version as it is now; opening it lists winget's versions (asked the first time) - nothing moves.
        const sel = el('select', { class: 'pver', 'aria-label': 'App version', title: 'Pick the App version - winget\'s versions, newest first' }, el('option', { value: '', text: base }));
        let loaded = false;
        const load = async () => {
          if (loaded) return; loaded = true;
          const opts = [];
          if (a.wingetId && !isStoreId(a.wingetId)) {
            const wait = el('option', { value: '', disabled: true, text: 'Asking winget...' }); sel.append(wait);
            const r = await api('/api/winget-versions', { id: a.wingetId });
            wait.remove();
            if (r.ok) r.versions.slice(0, 40).forEach((v, i) => { if (v !== a.version) opts.push([v, verOptText(v, i === 0)]); });
            else opts.push(['', `winget: ${r.error}`]);
          }
          for (const v of (a.previousVersions || [])) if (v !== a.version && !opts.some(o => o[0] === v)) opts.push([v, `${v} · kept from an earlier release`]);
          // 2.62.1: back to winget's newest at install time - only for an app without managed updates (they always pin).
          if (a.version && !a.managed) opts.unshift(['__none', 'newest - not pinned (winget\'s newest when it installs)']);
          sel.append(...opts.map(([v, t]) => el('option', { value: v, text: t, disabled: !v })), el('option', { value: '__other', text: 'Other - type it...' }));
        };
        sel.addEventListener('pointerdown', load); sel.addEventListener('focus', load); sel.addEventListener('keydown', load);
        sel.addEventListener('change', async () => {
          const v = sel.value;
          if (v === '__other') { const inp = el('input', { class: 'pver', value: a.version || '', 'aria-label': 'App version', placeholder: 'e.g. 24.09' });
            inp.addEventListener('keydown', async e => { if (e.key === 'Enter') { e.preventDefault(); const t = inp.value.trim(); if (t && t !== a.version) await quick({ field: 'appVersion', value: t }, 'App version'); else { sel.value = ''; inp.replaceWith(sel); } } else if (e.key === 'Escape') { e.preventDefault(); e.stopPropagation(); inp.replaceWith(sel); sel.value = ''; sel.focus(); } });
            inp.addEventListener('blur', () => setTimeout(() => { if (inp.isConnected) { sel.value = ''; inp.replaceWith(sel); } }, 150));
            sel.replaceWith(inp); inp.focus(); inp.select(); return; }
          if (v === '__none') { sel.disabled = true; if (!(await quick({ field: 'appVersion', value: '' }, 'App version'))) { sel.disabled = false; sel.value = ''; } return; }
          if (v) { sel.disabled = true; if (!(await quick({ field: 'appVersion', value: v }, 'App version'))) { sel.disabled = false; sel.value = ''; } }
        });
        // 2.62.1: what the choice means, in words - pinned stays at that version; newest follows winget.
        const means = !a.wingetId || isStoreId(a.wingetId) || a.managed ? '' : a.version ? `Pinned: devices install exactly ${a.version} - if winget drops it, installs fail. "newest - not pinned" follows winget.` : 'Not pinned: devices install winget\'s newest when they install.';
        return el('div', { class: 'kv' }, el('span', { class: 'k', text: 'Version' }), el('span', { class: 'pverwrap' }, sel, extra ? el('span', { class: 'muted pverx', text: extra }) : '', means ? el('span', { class: 'muted pverx', text: means }) : ''));
      })(),
      // 2.39.0: on its devices (the list's Installed), and which apps need it - one place for the app at a glance.
      (() => { const c = typeof instCounts !== 'undefined' && instCounts && instCounts[a.name]; if (!c) return '';
        return el('div', { class: 'kv' }, el('span', { class: 'k', text: 'Devices' }), el('span', {}, el('button', { type: 'button', class: 'linkbtn', title: `Its install status, device by device${instAt ? ` - these counts read at ${instAt}; the Devices part reads them again` : ''}`, onclick: () => into ? apJump('devices') : openStatus(a.name) }, installWords(c, true)), instAt ? el('span', { class: 'muted small', text: ` (read ${instAt})` }) : '')); })(),
      (a.neededBy || []).length ? fact('Needed by', a.neededBy.join(', ')) : '',
      // On the app's page (2.57.0): where it installs from and how it updates are in its Settings part right below.
      into ? '' : fact('Source', a.office && !a.wingetId ? `Microsoft 365 Apps: ${a.officeText}` : a.msHint && !a.wingetId ? 'Microsoft (created in Intune)' : a.wingetId && isStoreId(a.wingetId) ? `Microsoft Store: ${a.wingetId}` : a.wingetId ? `winget: ${a.wingetId}` : 'a custom installer (Packages folder)'),
      into ? '' : fact('Updates', updatesText(a, app.managedUpdates || a.managed)),
      // 2.58.0: how a Winget app with managed updates reaches the devices - winget there, or its installer in the package.
      a.managed && a.wingetId && !isStoreId(a.wingetId) ? el('div', { class: 'kv' }, el('span', { class: 'k', text: 'Delivery' }),
        el('span', {}, a.delivery === 'package' ? 'As a package - its installer in it' : 'winget on the device',
          a.hasAppId && a.delivery !== a.deliverySent ? el('span', { class: 'muted', text: ` (Intune: ${a.deliverySent === 'package' ? 'as a package' : 'winget'} ${a.pilotVersion ? 'until the next release' : 'until it is sent'})` }) : '',
          ' ', el('button', { type: 'button', class: 'linkbtn', text: 'Change...', title: 'winget on the device, or the installer winget names downloaded here, checked against its SHA256 and put into its Intune package', onclick: () => changeDelivery(a) }), scopeNote(a))) : '',
      // Whether its installer is packaged, and when (2.38.53) - only for an app that installs from its own package.
      fact('Package', !a.wingetId && !a.office && !a.msHint ? (a.packageMissing ? 'not built yet' : a.packageBuilt ? `built ${fmtWhen(a.packageBuilt)}${a.packageStale ? ' - files changed since, build it again' : a.packageToSend ? ' - newer than the one in Intune, send it' : a.packageReplace ? ' - newer than the one in Intune: More > Replace package' : ''}` : '') : ''),
      // What the device shows for a Required install (2.38.109).
      // Only when it has its own (2.61.0) - Settings' choice for every app isn't news on each one.
      fact('Notifications', a.notif && a.notifOwn ? notifWord(a.notif) : ''),
      // When its package, settings and groups were last sent from here (2.38.106).
      fact('Sent to Intune', a.hasAppId && typeof sentParts === 'function' ? (sentParts(a).map(([k, v]) => `${k} ${fmtWhen(v)}`).join(' - ') || 'not recorded yet') : ''),
      // 2.80.47: a set-up app runs once per PC and round - Apply again on all PCs is the next round (built and sent).
      a.rolloutRound > 0 ? el('div', { class: 'kv' }, el('span', { class: 'k', text: 'Rollout' }), el('span', {},
        `Round ${a.rolloutRound} - once per PC; newer scripts don't run it again. `,
        btn('Apply again on all PCs...', 'Run it once more on every PC: the next rollout round, built and sent', () => applySetupAgain(a)))) : '',
      // The App ID in full, with Copy and Open in Intune - the app's page in the Intune admin center.
      a.hasAppId && a.appId ? el('div', { class: 'kv' }, el('span', { class: 'k', text: 'In Intune' }), el('span', { class: 'pappid' },
        el('span', { text: a.type || 'yes' }), el('code', { class: 'appid', text: a.appId, title: 'The Intune App ID' }),
        // 2.61.0: two small icons beside the ID instead of two buttons under it.
        el('span', { class: 'idacts' }, iconAct('copy', 'Copy the App ID', async () => { try { await navigator.clipboard.writeText(a.appId); toast('App ID copied.'); } catch (e) { toast('Could not copy - select the ID and copy it by hand.', true); } }),
          iconAct('external', "Open in Intune - this app's page in the Intune admin center", async () => { const r = await api('/api/open', { target: 'intune-app', name: a.name }); if (!r.ok) toast(r.error, true); }))))
        : fact('In Intune', a.hasAppId ? (a.type || 'yes') : 'not yet'),
      // A Microsoft app that isn't in Intune from here has nothing to send its groups to: no group fields until it is.
      ...(msOnly && !a.hasAppId ? [] : [groups('Required', 'requiredFor', app.requiredFor, true), groups('Available', 'availableFor', app.availableFor, true), groups('Uninstall', 'uninstallFor', app.uninstallFor), groups('Excluded', 'excludeFor', app.excludeFor),
        // Its standard groups (2.55.0) - added (only the missing ones) whatever groups it has, or taken off; its other groups stay.
        el('div', { class: 'kv' }, el('span', { class: 'k', text: 'Standard groups' }), el('span', { class: 'sgacts' },
          (a.stdAssigned || []).length >= 3 ? el('button', { class: 'btn small', text: 'Add...', disabled: true, title: 'It has all its standard groups' })
            : btn('Add...', 'Its own groups by Settings\' pattern - only the ones it doesn\'t have yet; its other groups stay', () => openStdGroups([a.name], false)),
          (a.stdAssigned || []).length ? btn('Remove...', `Take its standard groups off (${a.stdAssigned.map(x => x.name).join(', ')}) - its other groups stay; optionally deleted in Entra ID`, () => openRemoveStdGroups([a.name])) : ''))]),
      fact('Last check', a.audit)),
    into ? '' : el('div', { class: 'pacts' }, btn('Edit', 'Open it in the editor', () => openEditor(a.name)),
      a.hasAppId ? btn('Devices', 'Every device\'s install state - the Devices tab of its page', () => openStatus(a.name)) : '',
      // Opened right here (the same click reaching the page would close the menu again at once).
      btn('More ▾', 'Every action for this app', e => { e.stopPropagation(); const r = e.currentTarget.getBoundingClientRect(); openMenu(r.left, r.bottom + 4); })));
  panelSections(p, s, !!into);
  // 2.80.37: the side panel with the app page's parts as tabs - Overview (all of the above), Rollout, Devices, Versions,
  // Activity - so one app is looked at in one place; App page still opens them all at once.
  if (!into) panelTabs(p, a);
  // 2.80.28: on the app's page, one look before it is sent or released (read after the rest - it may ask the network).
  if (into) { const facts = p.querySelector(':scope > .pfacts'); if (facts) { const ck = el('section', { class: 'psec pcheck', 'aria-busy': 'true' }, el('h3', { text: 'Before sending' }), el('p', { class: 'muted', text: 'Checking...' })); facts.append(ck); fillAppCheck(a, ck, r.ok ? r.uninstallPassword : null); } }
  if (into) apOverviewTidy(p, a, s);
  p.hidden = false;
  if (panelRefocus) { const t = [...p.querySelectorAll('[aria-label]')].find(x => x.getAttribute('aria-label') === panelRefocus); panelRefocus = ''; if (t) t.focus(); }
}

// 2.80.58: the app's page - one status card (what is going on, where its release stands, the check), three tiles (its
// version, its devices, who gets it - the pilot groups too), and Intune's details as one line at the foot. The side panel
// keeps its own layout; nothing is dropped, only moved: the facts are the same elements, put elsewhere.
function apOverviewTidy(p, a, s) {
  const kOf = kv => { const k = kv && kv.querySelector && kv.querySelector(':scope > .k'); return k ? k.textContent.trim() : ''; };
  let card = p.querySelector(':scope > .pcard');
  if (!card) {
    card = el('div', { class: 'pcard ' + (s.cls || 'ok') }, el('div', { class: 'pctext' }, el('p', { text: s.why || s.label || 'Nothing to do.' })));
    const head = p.querySelector(':scope > .phead'); if (head) head.after(card); else p.prepend(card);
  }
  card.classList.add('apstatus');
  const line = el('div', { class: 'apsline' });
  const rel = p.querySelector(':scope > .prelease');
  if (rel) { const ol = rel.querySelector('ol'); if (ol) line.append(ol); rel.remove(); }
  const facts = p.querySelector(':scope > .pfacts');
  const ck = facts && facts.querySelector(':scope > .pcheck');
  if (ck) { ck.classList.add('apck'); line.append(ck); }
  if (line.children.length) { const txt = card.querySelector(':scope > .pctext'); (txt || card).append(line); }
  if (!facts) return;
  // 2.80.83: the Devices tile and Intune's line under the tiles are gone - its install counts (and what needs it) are rows
  // of the status card, when it was last checked is in its Check row, the App ID is in Settings.
  const extra = [];
  if (ck) ck._extra = extra;
  const secs = [...facts.querySelectorAll(':scope > .psec')];
  for (const sec of secs) {
    const h = sec.querySelector(':scope > h3');
    if (h && h.textContent === 'In Intune') {
      for (const kv of [...sec.children]) {
        const k = kOf(kv);
        if (k === 'Devices' || k === 'Needed by') extra.push([k, [...kv.children].filter(c => !c.classList.contains('k'))]);
        if (k === 'Last check' && ck) ck._audit = (kv.querySelector(':scope > :not(.k)') || kv).textContent.trim();
      }
      if (a.hasAppId && !extra.some(x => x[0] === 'Devices')) extra.push(['Devices', [el('button', { type: 'button', class: 'linkbtn', text: 'Show its devices', onclick: () => apJump('devices') })]]);
      sec.remove(); continue;
    }
    if (h && h.textContent === 'Assignments' && a.pilotVersion) {
      // Its pilot release is an app of its own in Intune, Required for the ring groups up to its ring.
      const rings = [(prefs && prefs.pilotGroups) || [], ...((prefs && prefs.releaseRings) || []).map(r => r.groups || [])];
      const gs = [...new Set(rings.slice(0, (+a.pilotRing || 0) + 1).flat())];
      const row = el('div', { class: 'kv appilot' }, el('span', { class: 'k', text: `Pilot ${a.pilotVersion}` }),
        // 2.80.83: in a box like the groups above it - read only (the pilot groups are Settings' Releases).
        el('span', { class: 'assignbox' }, gs.length ? el('span', { class: 'chipbox ro pilotbox', title: 'The pilot groups (Settings > Releases) - they get the pilot release, an app of its own in Intune' }, ...gs.map(g => el('span', { class: 'chip tag pilot', title: `${g} - gets ${a.pilotVersion} (Required), an app of its own in Intune that replaces this version` }, el('span', { class: 't', text: g })))) : el('span', { class: 'muted', text: 'no pilot groups set (Settings > Releases)' }),
          el('span', { class: 'muted small', text: ' - its own app in Intune, replaces this version' })));
      const req = [...sec.children].find(kv => kOf(kv) === 'Required');
      if (req) req.after(row); else sec.append(row);
    }
  }
  if (ck && ck._redraw) ck._redraw();
}

let panelTab = (() => { try { return localStorage.getItem('panelTab') || 'overview'; } catch (e) { return 'overview'; } })();
// 2.80.45: Rollout and Versions are one tab - where its release stands, then every version in Intune.
const panelTabList = [['overview', 'Overview'], ['devices', 'Devices'], ['versions', 'Versions'], ['activity', 'Activity']];
function panelTabs(p, a) {
  const head = p.querySelector(':scope > .phead');
  const ov = el('div', { class: 'ptabov', role: 'tabpanel', 'aria-label': 'Overview' }, ...[...p.children].filter(c => c !== head));
  // The list read again draws the panel again (sweep 2.80.38): the tab open for this app keeps what it read - not read anew
  // (and its filter and chips reset) on every refresh. Reload or another app reads it again.
  // ...but only while the app itself is unchanged (sweep 2.80.41: after a promote or an undo the tab showed the old state).
  const stamp = [a.version, a.pilotVersion, (a.previousVersions || []).length, a.unsent, a.hasAppId].join('|');
  const kept = p._ptab && p._ptab.app === a.name && p._ptab.tab === panelTab && p._ptab.stamp === stamp && panelTab !== 'overview' && Date.now() - p._ptab.at < 120000 ? p._ptab.body : null;
  const body = kept || el('div', { class: 'ptabbody', role: 'tabpanel' });
  const nav = el('div', { class: 'ptabs', role: 'tablist', 'aria-label': `${a.name}: parts` });
  const show = k => {
    if (k === 'rollout') k = 'versions';   // a tab saved before 2.80.45
    if (!panelTabList.some(t => t[0] === k)) k = 'overview';
    panelTab = k; try { localStorage.setItem('panelTab', k); } catch (e) { }
    for (const b of nav.children) { const on = b.dataset.ptab === k; b.setAttribute('aria-selected', String(on)); b.tabIndex = on ? 0 : -1; }
    ov.hidden = k !== 'overview'; body.hidden = k === 'overview';
    if (k === 'overview') return;
    if (reuse) { reuse = false; return; }
    p._ptab = { app: a.name, tab: k, body, at: Date.now(), stamp };
    body.setAttribute('aria-label', panelTabList.find(t => t[0] === k)[1]);
    body.replaceChildren(el('p', { class: 'muted', text: 'Reading...' }));
    const done = readingFrom(body);
    const run = apRenderPart(a, apSeq, body, k);
    Promise.resolve(run).catch(e => { if (body.isConnected) body.replaceChildren(el('p', { class: 'formerror', text: `It couldn't be shown: ${(e && e.message) || e}` })); }).finally(done);
  };
  nav.append(...panelTabList.filter(([k]) => k !== 'devices' || a.hasAppId).map(([k, t]) => el('button', { type: 'button', role: 'tab', class: 'ptab', 'data-ptab': k, text: t, onclick: () => show(k) })));
  nav.addEventListener('keydown', e => {
    if (!['ArrowRight', 'ArrowLeft', 'Home', 'End'].includes(e.key)) return;
    e.preventDefault();
    const tabs = [...nav.children], i = tabs.findIndex(b => b.getAttribute('aria-selected') === 'true');
    const next = e.key === 'Home' ? tabs[0] : e.key === 'End' ? tabs[tabs.length - 1] : tabs[(i + (e.key === 'ArrowRight' ? 1 : tabs.length - 1)) % tabs.length]; show(next.dataset.ptab); next.focus();
  });
  let reuse = !!kept;
  p.replaceChildren(...(head ? [head] : []), nav, ov, body);
  const want = panelTab === 'rollout' ? 'versions' : panelTab;
  show(nav.querySelector(`[data-ptab="${want}"]`) ? want : 'overview');
}
// 2.80.37: the panel's Rollout - where its release stands (pilot, rings, everyone), the counts of the version in release,
// what is newer, what went wrong before, and its steps: release, next ring, promote, withdraw, roll back.
async function panelRollout(a, box) {
  const r = await api('/api/release-info', { name: a.name });
  if (!box.isConnected) return;
  if (!r.ok) { box.replaceChildren(el('p', { class: 'formerror', text: r.error })); return; }
  const btn = (text, title, run, primary) => el('button', { type: 'button', class: 'btn small' + (primary ? ' primary' : ''), text, title, onclick: run });
  const kv = (k, ...v) => el('div', { class: 'kv' }, el('span', { class: 'k', text: k }), el('span', {}, ...v));
  // 2.80.47 (review): what the More menu offered whatever its managed updates - its earlier versions rolled back or
  // deleted, its ring's devices synced - offered here in every case (before, only once a version was pinned).
  const extra = () => [
    a.pilotVersion && typeof syncRingNow === 'function' ? btn('Sync its ring', 'Ask the devices of its release ring to check in with Intune now - you see how it goes in minutes, not hours', () => syncRingNow(a.name)) : '',
    a.hasAppId && !a.pilotVersion && (a.previousVersions || []).length ? btn('Roll back...', `Back to ${a.previousVersions[a.previousVersions.length - 1]}`, () => rollbackRelease(a.name)) : '',
    ((a.previousVersions || []).length > 1 || (a.rolledBackVersions || []).length) && typeof cleanupOldVersions === 'function' ? btn('Delete old versions...', 'Delete superseded versions from Intune, keeping the newest one for rollback', () => cleanupOldVersions(a)) : ''].filter(Boolean);
  if (!r.managed) {
    const can = !!a.hasAppId && ((a.wingetId && !isStoreId(a.wingetId)) || (!a.wingetId && !a.office && !a.msHint));
    box.replaceChildren(el('p', { class: 'muted', text: !a.hasAppId ? 'Not in Intune yet - send it first; then its versions can be released to the pilot groups and rings first.'
        : a.office || (a.wingetId && isStoreId(a.wingetId)) || a.msHint ? 'Microsoft or the Store updates it - there are no versions to release from here.'
        // 2.80.67: one clause - what managed updates do is the button's tooltip.
        : `Not managed - ${updatesText(a, false)}.` }),
      can || extra().length ? el('div', { class: 'pacts' }, can ? btn('Turn on managed updates...', 'Pin one version; new ones go out only when you release them - to the pilot groups first, then the rings, then everyone', () => updManagedOn(a.name, a.wingetId ? 'winget' : 'package'), true) : '', ...extra()) : '');
    return;
  }
  // Managed, but not in Intune yet (or no version pinned): nothing is rolled out - what comes first is said.
  if (!a.hasAppId || !r.current) {
    box.replaceChildren(el('p', { class: 'muted', text: !r.current ? 'Managed updates, but no version is pinned yet - pin one first (Overview); new versions then go to the pilot groups first, then the rings, then everyone.'
        : `Not in Intune yet - send it first. ${r.current} then goes to its groups; later versions are released to the pilot groups first, then the rings, then everyone.` }),
      el('div', { class: 'pacts' }, a.hasAppId ? '' : btn('Send to Intune...', 'Create it in Intune with its settings and groups', () => openDeploy([a.name]), !!r.current), ...extra()));
    return;
  }
  const p = r.pilot, st = r.pilotStatus && r.pilotStatus.ok ? r.pilotStatus : null;
  const verdict = st ? ({ promote: ['ok', 'Ready'], advance: ['ok', 'Ready for the next ring'], wait: ['muted', 'Waiting'], hold: ['warn', 'On hold'] }[st.action] || ['muted', st.action]) : null;
  const c = st && st.counts ? st.counts : null;
  const newer = !p && r.latest && r.current && cmpVersion(r.current, r.latest) < 0 ? r.latest : !p && r.installer && r.installer.version && r.current && cmpVersion(r.current, r.installer.version) < 0 ? r.installer.version : '';
  const acts = [];
  if (p) {
    const rs = releaseSteps(a.name, { ...p, ringCount: st ? st.ringCount : (r.rings || []).length + 1 }, { hold: st && st.action === 'hold', failed: !!(c && c.failed) });
    if (rs.main === rs.why) acts.push(btn('See why...', rs.why.title, rs.why.run, true));
    acts.push(btn(rs.forward.label, rs.forward.title, rs.forward.run, rs.main !== rs.why), btn('Withdraw...', withdrawText(p.version, r.current), () => withdrawRelease(a.name)));
  }
  else if (newer && a.hasAppId) acts.push(btn(`Release ${newer}...`, releaseWhereText({ available: newer }), () => openRelease(a.name), true));
  // A custom package whose new installer's version isn't known here (review 2.80.47): Release asks for it, as the menu did.
  else if (!p && a.hasAppId && !a.wingetId && !a.office && !a.msHint) acts.push(btn('Release new version...', releaseWhereText({ available: 'a new version' }), () => openRelease(a.name)));
  if (!p && (r.previous || []).length) acts.push(btn('Roll back...', `Back to ${r.previous[r.previous.length - 1].version}`, () => rollbackRelease(a.name)));
  // 2.80.47: the steps that were only in the More menu - its ring's devices asked to check in, the old versions deleted
  // (Roll back is above, from Intune's own list).
  for (const b of extra()) if (!/^Roll back/.test(b.textContent)) acts.push(b);
  box.replaceChildren(
    releaseTimeline(p ? p.ring : (a.hasAppId ? 99 : -1), !!(p && p.fastTrack), null, p ? p.version : r.current),
    el('div', { class: 'pfacts' },
      kv('Everyone has', el('span', { class: 'mono', text: r.current || '-' })),
      p ? kv('In release', el('span', { class: 'mono', text: p.version }), ` - ${st && st.ringName ? st.ringName : 'pilot'}${p.at ? `, since ${fmtWhen(p.at)}` : ''}`) : '',
      verdict ? kv('Status', el('span', { class: 'pill ' + verdict[0], text: verdict[1] }), st.reason ? el('span', { class: 'why', text: st.reason }) : '') : '',
      c ? kv('Its devices', `${c.installed || 0} installed`, c.failed ? el('span', { class: 'errtext', text: ` · ${c.failed} failed` }) : '', c.pending ? ` · ${c.pending} pending` : '') : '',
      newer ? kv('Newer', el('span', { class: 'pill info', text: newer }), r.latest === newer ? ' on winget' : ' in its folder') : '',
      (r.previous || []).length ? kv('Earlier releases', r.previous.map(x => x.version).join(', ')) : ''),
    (r.preflight || []).length ? el('ul', { class: 'pprefl' }, ...r.preflight.map(t => el('li', { class: 'warntext', text: t }))) : '',
    acts.length ? el('div', { class: 'pacts' }, ...acts) : el('p', { class: 'muted', text: p ? '' : 'Nothing to release - everyone has the newest version known here.' }));
}

// ---------------------------------------------------------------- the release timeline: Pilot > rings > Everyone
// The side panel in blocks (2.40.2): its stage and next step as one card in the stage's colour, then its facts under
// three small headings - the version, Intune, who gets it - instead of one long list.
// 2.80.28: an app's check before it is sent or released - detection, silent install, restart, install scope,
// dependencies, what went wrong with its package here before, and the known vulnerabilities of its version (NVD).
async function fillAppCheck(a, box, pw) {
  const r = await api('/api/app-check', { name: a.name });
  if (!box.isConnected) return;
  box.removeAttribute('aria-busy');
  const head = el('h3', { text: 'Before sending' });
  // Sweep 2.80.83: the check couldn't run - its Devices row still shows (it was a tile of its own).
  const exRow = ([k, v]) => el('div', { class: 'ckrow' }, el('span', { class: 'k', text: k }), el('div', { class: 'v' }, ...[].concat(v)), el('div', { class: 'act' }));
  if (!r.ok) { box.replaceChildren(head, el('p', { class: 'muted', text: r.error }), (box._extra || []).length ? el('div', { class: 'ckrows' }, ...box._extra.map(exRow)) : ''); box._redraw = () => fillAppCheck(a, box, pw); return; }
  const word = { ok: ['ok', 'Looks fine'], warn: ['warn', 'Worth a look'], err: ['err', 'Problem'] }[r.level] || ['ok', 'Looks fine'];
  const fixBtn = i => i.fix === 'edit' ? el('button', { type: 'button', class: 'linkbtn', text: 'Edit...', onclick: () => openEditor(a.name) })
    : i.fix === 'delivery' && typeof changeDelivery === 'function' ? el('button', { type: 'button', class: 'linkbtn', text: 'Change delivery...', onclick: () => changeDelivery(a) }) : '';
  const items = (r.items || []).filter(i => i.fix !== 'cve').map(i => el('li', { class: 'ckitem ' + i.level }, el('span', { class: 'pill fixw ' + (i.level === 'info' ? 'info' : i.level), text: i.level === 'err' ? 'Problem' : i.level === 'warn' ? 'Look' : 'Note' }), el('span', { class: 'cktext', text: i.text }), ' ', fixBtn(i)));
  const cv = r.cves;
  let cve = '';
  const setProduct = async () => {
      const v = await ask(`NVD product for ${a.name}\n\nHow the National Vulnerability Database names it - vendor:product, as in its CPE names (cpe:2.3:a:vendor:product:...). For example google:chrome, mozilla:firefox, 7-zip:7-zip, notepad-plus-plus:notepad\\+\\+.\n\nEmpty: the one its winget ID gives.`, { ok: 'Save', input: cv ? cv.product : '', danger: false });
      if (v === null || v === undefined || v === false) return;
      const q = await api('/api/app-quick', { name: a.name, field: 'cpe', value: v.trim() });
      if (!q.ok) { toast(q.error, true); return; }
      toast(q.cpe ? `Vulnerabilities of ${a.name} are looked up as ${q.cpe} now.` : `${a.name} has no NVD product now.`); fillAppCheck(a, box, pw);
  };
  // 2.80.83: the card's rows - a label column (Check, Uninstall password, Vulnerabilities), each in plain words, the long
  // list of known vulnerabilities folded away under its summary.
  // 2.80.83: a table like Settings' - label | what it is | its button at the right edge.
  const row = (k, v, act, more) => { const r = el('div', { class: 'ckrow' }, el('span', { class: 'k', text: k }), el('div', { class: 'v' }, ...[].concat(v)), el('div', { class: 'act' }, ...[].concat(act || []))); if (more) r.append(more); return r; };
  const rows = [row('Check', [pline(el('span', { class: 'pill ' + word[0], text: word[1] }), (r.checked || []).length ? el('span', { class: 'muted', text: `Checked: ${r.checked.join(', ')}.` }) : '',   // 2.80.56: not "Checked: ." when the answer names none
    box._audit ? el('span', { class: 'muted', text: ` Last check in Intune: ${box._audit}.` }) : ''),
    items.length ? el('ul', { class: 'cklist' }, ...items) : ''])];
  // 2.80.83: the former Devices tile - its install counts, what needs it.
  for (const [k, v] of (box._extra || [])) rows.push(row(k, v));
  if (pw && pw.needs) { const [v, act] = pwStep(a, pw, true); rows.push(row('Uninstall password', v, act)); }
  // Sweep 2.80.32: an own package without one - set it here (no other place does).
  if (!cv && r.cveSettable) rows.push(row('Vulnerabilities', el('span', { class: 'muted', text: 'not looked up - it has no NVD product' }),
    el('button', { type: 'button', class: 'btn small', text: 'Set product...', title: 'How the NVD names this app (vendor:product)', onclick: setProduct })));
  if (cv) {
    const lookNow = async e => {
      const b = e.currentTarget; b.disabled = true; b.textContent = 'Asking the NVD...';
      const q = await api('/api/app-cve-now', { name: a.name });
      if (!q.ok) { toast(q.error, true); b.disabled = false; b.textContent = 'Look up now'; return; }
      fillAppCheck(a, box, pw);
    };
    const state = !cv.checked ? (r.cveOn ? 'not looked up yet - the nightly run does it' : 'not looked up - Settings > Security turns it on for every night')
      : cv.error && !cv.count ? `the NVD couldn't be asked: ${cv.error}`
      : cv.nvdEmpty ? `the NVD lists nothing under ${cv.product} - if that isn't how it names this app, set its product`
      : cv.count ? `${cv.count} known in ${cv.version || 'its version'} - highest CVSS ${cv.max}`
      : `none known in ${cv.version || 'its version'}`;
    const list = (cv.items || []).length ? el('ul', { class: 'cvelist' }, ...cv.items.map(c => el('li', {}, el('a', { href: `https://nvd.nist.gov/vuln/detail/${encodeURIComponent(c.id)}`, target: '_blank', rel: 'noopener', text: c.id }),
      el('span', { class: 'pill ' + (c.score >= 7 ? 'err' : c.score >= 4 ? 'warn' : 'info'), text: `CVSS ${c.score}` }), el('span', { class: 'muted', text: ' ' + (c.text || '') })))) : '';
    const product = el('div', { class: 'ckprod' }, el('span', { class: 'muted', text: 'Looked up as ' }), el('code', { text: cv.product }), ' ',
      el('button', { type: 'button', class: 'linkbtn', text: 'Change...', title: 'How the NVD names this app (vendor:product)', onclick: setProduct }), ' ',
      el('button', { type: 'button', class: 'linkbtn', text: 'Look up now', title: 'Ask the NVD now (services.nvd.nist.gov)', onclick: lookNow }));
    const when = cv.checked && cv.at ? el('span', { class: 'muted', text: ` (${fmtWhen(cv.at)})` }) : '';
    const head = cv.count ? pline(el('span', { class: 'pill ' + (cv.max >= 7 ? 'err' : 'warn'), text: state }), when) : [el('span', { class: 'muted', text: state }), when];
    // The list folded away under the row (its button at the right edge), with how it is looked up.
    const more = el('div', { class: 'ckmore', hidden: true }, list, product);
    const n = (cv.items || []).length;
    const show = el('button', { type: 'button', class: 'btn small', 'aria-expanded': 'false', text: n ? `Show ${n === 1 ? 'it' : `all ${n}`}` : 'Details', onclick: () => {
      more.hidden = !more.hidden; show.setAttribute('aria-expanded', String(!more.hidden)); show.textContent = more.hidden ? (n ? `Show ${n === 1 ? 'it' : `all ${n}`}` : 'Details') : 'Hide'; } });
    rows.push(row('Vulnerabilities', head, show, more));
  }
  box.replaceChildren(head, el('div', { class: 'ckrows' }, ...rows));
  box._redraw = () => fillAppCheck(a, box, pw);
}
// 2.80.83: where an app that needs an uninstall password (Remove Cortex XDR) stands - and the one next step: set it, build
// the package with it, send that package. The same words in the status card and in Settings.
function pwStage(a, pw) {
  if (!pw.set) return { cls: 'err', word: 'Not set', text: 'every device fails until it is set' };
  if (!a.packageBuilt || a.packageStale) return { cls: 'warn', word: 'Not in the package', text: 'set - build the package so it goes in', step: 'build' };
  if (a.packageToSend || !a.hasAppId) return { cls: 'warn', word: 'Not sent', text: 'in the package - Intune has the one without it', step: 'send' };
  return { cls: 'ok', word: 'Set', text: 'in the package Intune has' };
}
// 2.80.85: a label and the text beside it on one line - centred by their boxes, not by the font (inline, the text sat up to
// 3 px above the label's middle with Windows' font).
const pline = (pill, ...text) => el('span', { class: 'pline' }, pill, el('span', { class: 'pltxt' }, ' ', ...text));
function pwStep(a, pw, inCard) {
  const st = pwStage(a, pw);
  const v = el('span', { class: 'pwstep' }), act = el('span', { class: 'pwact' });
  const draw = () => {
    v.replaceChildren(pline(el('span', { class: 'pill ' + st.cls, text: st.word }), el('span', { class: 'muted', text: st.text })));
    act.replaceChildren(
      el('button', { type: 'button', class: pw.set ? 'btn small' : 'btn small primary', text: pw.set ? 'Change...' : 'Set password...', onclick: () => { act.replaceChildren(); v.replaceChildren(pwEditor(a, pw, draw)); } }),
      // In the card its Build / Send are the card's own buttons at the right - not twice.
      !inCard && st.step === 'build' && typeof buildAdded === 'function' ? el('button', { type: 'button', class: 'btn small primary', text: 'Build package', onclick: async () => { if (await buildAdded(a.name)) { apRefreshPart('overview'); apRefreshPart('settings'); } } }) : '',
      !inCard && st.step === 'send' && a.hasAppId ? el('button', { type: 'button', class: 'btn small primary', text: 'Send to Intune', onclick: () => openDeploy([a.name]) }) : '');
  };
  draw();
  return [v, act];
}
// Typed right where it is asked for (2.80.83, was a dialog): hidden, sent once, never shown again.
function pwEditor(a, pw, cancel) {
  const inp = el('input', { type: 'password', class: 'pwinput', autocomplete: 'new-password', spellcheck: 'false', 'aria-label': `Uninstall password for ${a.name}`, placeholder: 'Uninstall password' });
  const err = el('span', { class: 'formerror' });
  const save = async (body, msg) => {
    const r = await api('/api/app-uninstall-password', { name: a.name, ...body });
    inp.value = '';
    if (!r.ok) { err.textContent = r.error; return; }
    toast(msg); apRefreshPart('overview'); apRefreshPart('settings');
  };
  const f = el('form', { class: 'pwedit', onsubmit: e => { e.preventDefault(); save({ password: inp.value }, `${a.name}: its uninstall password is set - build the package next.`); } },
    inp, el('button', { type: 'submit', class: 'btn small primary', text: 'Save' }), el('button', { type: 'button', class: 'btn small', text: 'Cancel', onclick: cancel }),
    pw.set ? el('button', { type: 'button', class: 'linkbtn', text: 'Remove', title: 'Take it out of its packages folder - every device fails until one is set', onclick: () => save({ clear: true }, `${a.name}: its uninstall password is taken out.`) }) : '',
    el('span', { class: 'muted small pwhint', text: 'The one of the Agent Settings profile the devices have in Cortex XDR. It goes into its package only (not its scripts, not the detection rule) and is never shown again.' }), err);
  setTimeout(() => inp.focus(), 0);
  return f;
}
function panelSections(p, s, into) {
  const card = el('div', { class: 'pcard ' + (s.cls || 'muted') });
  // On the app's page (2.57.0): its words in one box beside the round mark - centred on it whether they take one line
  // or several (the mark spanned two grid rows, so one line sat above its middle).
  const words = into ? el('div', { class: 'pctext' }) : null;
  for (const n of [...p.children]) if (n.classList && (n.classList.contains('pstage') || n.classList.contains('pnext') || (into && n.tagName === 'P'))) {
    if (words && !n.classList.contains('pnext')) { if (!words.isConnected) card.append(words); words.append(n); } else card.append(n);
  }
  // The release timeline (2.71.0) stays outside the card - it says where a release is, not what to do.
  if (card.children.length) { const head = p.querySelector(':scope > .phead'); if (head) head.after(card); else p.prepend(card); }
  const facts = p.querySelector(':scope > .pfacts'); if (!facts) return;
  const where = { Version: 0, Updates: 0, Delivery: 0, Source: 0, Package: 0, Notifications: 0, 'In Intune': 1, Devices: 1, 'Sent to Intune': 1, 'Needed by': 1, 'Last check': 1, Required: 2, Available: 2, Uninstall: 2, Excluded: 2, 'Standard groups': 2 };
  const secs = ['Version', 'In Intune', 'Assignments'].map(t => el('section', { class: 'psec' }, el('h3', { text: t })));
  const rest = [];
  for (const kv of [...facts.children]) {
    const k = kv.querySelector && kv.querySelector(':scope > .k');
    const i = k ? where[k.textContent.trim()] : undefined;
    if (i === undefined) rest.push(kv); else secs[i].append(kv);
  }
  facts.replaceChildren(...secs.filter(x => x.children.length > 1), ...rest);
}
// -version (2.71.0, the side panel): said in words under the stages - which version is where, and what comes next.
function releaseTimeline(current, fast, rings, version) {
  const names = rings || ['Pilot', ...((prefs && prefs.releaseRings) || []).map(r => r.name)];
  // No pilot groups set and nothing in a ring now (sweep 2.48.1): a release goes to everyone at once - no Pilot stage to show.
  const noPilot = !rings && Array.isArray(pilotGroupsKnown) && !pilotGroupsKnown.length && !((prefs && prefs.releaseRings) || []).length && (current < 0 || current >= 99);
  const all = noPilot ? ['Everyone'] : fast ? ['Pilot (fast track)', 'Everyone'] : [...names, 'Everyone'];
  // Clamped (sweep 2.72.0): a ring removed in Settings while a release was in it - the server does the same.
  const at = Math.min(noPilot ? (current >= 99 ? 0 : -1) : current >= 99 ? all.length - 1 : fast && current >= 0 ? 0 : current, all.length - 1);
  // One stage only (2.71.0: no pilot groups, no rings) - "Everyone" on its own said nothing; no timeline then.
  if (all.length < 2) return '';
  const ol = el('ol', { class: 'timeline', 'aria-label': 'Release stages' }, ...all.map((n, i) => el('li', { class: i < at ? 'done' : i === at ? 'now' : '', 'aria-current': i === at ? 'step' : null, text: n,
    title: i < at ? `${n}: has it` : i === at ? `${n}: here now` : `${n}: next` })));
  if (version === undefined) return ol;
  const v = version ? `Version ${version}` : 'The current version', last = all.length - 1;
  const words = at < 0 ? 'Not released yet - a new version starts with the first stage.'
    : at === last ? `${v} is with everyone.`
    : `${v} is with ${at === 0 && /^Pilot/.test(all[0]) ? 'the pilot groups' : all[at]} - ${all.slice(at + 1).map(n => n === 'Everyone' ? 'everyone' : n).join(', then ')} next${fast ? ' (fast track)' : ''}.`;
  return el('div', { class: 'prelease' }, el('h3', { text: 'Release' }), ol, el('p', { class: 'muted', text: words }));
}

// ---------------------------------------------------------------- "Ready to deploy?" in the editor
function updateReady() {
  if (!$('dlgApp').open && !$('readyList')) return;
  // Installs from winget or the Store but no ID yet (2.38.34): it asks for the ID, not for an installer and commands.
  const wid = $('aWinget').value.trim(), needsId = !wid && ['winget', 'store'].includes(editorSrc), own = !wid && !needsId, row = apps.find(a => a.name === editingName);
  const groups = ['gRequired', 'gAvailable'].some(id => $(id).value.trim());
  const det = $('xType').value;
  const store = !own && isStoreId(wid), office = own && editorSrc === 'office', ms = own && !office && row && row.msHint;
  const items = office ? [
    [!!$('aName').value.trim(), 'A name', 'aName'],
    [true, 'Microsoft 365 Apps - Microsoft installs and updates it; no commands or detection', null],
    [[...document.querySelectorAll('[data-oapp]')].some(c => c.checked), 'At least one app installed', 'oChannel'],
    [groups, groups ? 'Groups that get it' : 'Groups that get it - none yet, so nobody gets it', 'gRequired'],
  ] : ms ? [
    [!!$('aName').value.trim(), 'A name', 'aName'],
    // Microsoft's own apps (2.38.22): what to do, as a one-click step - not a "Missing:" line that only says why.
    /company\s*portal/i.test($('aName').value) ? [false, row.hasAppId
      ? `Its Store ID 9WZDNCRFJ3PZ - then the catalog knows it as the Microsoft Store app. Nothing changes on devices; Send to Intune ${/Store app \(new\)/.test(row.type || '') ? 'updates its details in Intune' : `says what to do, as it is a ${row.type || 'different app type'} in Intune now`}.`
      : 'Its Store ID 9WZDNCRFJ3PZ - Company Portal is sent as a Microsoft Store app', null,
      { label: 'Use Store ID 9WZDNCRFJ3PZ', run: () => { editorSrc = 'store'; $('aWinget').value = '9WZDNCRFJ3PZ'; $('aWinget').dispatchEvent(new Event('input', { bubbles: true })); } }]
      : /^(microsoft\s+)?(365|office)\b|^microsoft 365 apps/i.test($('aName').value.trim()) ? [false, 'Its Microsoft 365 settings - sent as Intune\'s own Microsoft 365 Apps', null,
      { label: 'Install from Microsoft 365', run: () => { const b = document.querySelector('.srcpick [data-src="office"]'); if (b) b.click(); } }]
      : [true, `In Intune as ${row.type || 'its own app type'} - nothing to package`, null],
    ...(row.hasAppId ? [[groups, groups ? 'Groups that get it' : 'Groups that get it - none yet, so nobody gets it', 'gRequired']] : []),
  ] : store ? [
    [!!$('aName').value.trim(), 'A name', 'aName'],
    [true, `Microsoft Store app (${wid}) - the Store installs and updates it; no commands or detection`, null],
    [groups, groups ? 'Groups that get it' : 'Groups that get it - none yet, so nobody gets it', 'gRequired'],
  ] : needsId ? [
    [!!$('aName').value.trim(), 'A name', 'aName'],
    [false, editorSrc === 'store' ? 'Its Store product ID' : 'Its Winget ID', 'aWinget'],
    [groups, groups ? 'Groups that get it' : 'Groups that get it - none yet, so nobody gets it', 'gRequired'],
  ] : [
    [!!$('aName').value.trim(), 'A name', 'aName'],
    own ? (() => {
      // The command naming another installer than the one in its packages folder (an MSI file block changed):
      // the package has the old one - not "packaged" until that file is there and packaged again.
      // By file name - the installer may sit in a subfolder (Setup\\setup.exe, uploaded with its folder).
      const named = ($('mInstallCommand').value.match(/([^\s"'\\/]+\.(?:msi|exe))\b/i) || [])[1], have = editorInstaller && editorInstaller.file && String(editorInstaller.file).split(/[\\/]/).pop();
      if (named && have && named.toLowerCase() !== String(have).toLowerCase() && !/^(msiexec|cmd|powershell)\.exe$/i.test(named))
        return [false, `The command installs ${named}, the packages folder has ${have} - put ${named} there, then Build package`, 'mInstallCommand'];
      const built = !!(row && !row.packageMissing && !row.packageStale);
      // Its installer there is enough (2.38.76): Send to Intune builds the package when there is none or it is older.
      const packed = built || !!(editorInstaller && editorInstaller.found);
      // Its installer is there but not (or no longer) packaged: Build package right in the list (2.38.69).
      const build = !packed && editingName && editorInstaller ? { label: 'Build package', run: () => {
        readyPopShow(false);
        queueBuild([editingName], () => updateReady());
      } } : null;
      const text = built ? 'Its installer is packaged' : packed ? (row && row.packageStale ? 'Its installer - files changed since the build: Send to Intune builds it again' : 'Its installer - Send to Intune builds the package')
        : 'Its installer (upload it)';
      return [packed, text, packed ? null : (editingName ? 'btnAppInstaller' : null), packed ? null : build];
    })()
      : [true, `Installs from winget (${wid})`, 'aWinget'],
    own ? [!!$('mInstallCommand').value.trim(), 'An install command', 'mInstallCommand'] : [true, 'Install command - made for winget', null],
    own ? [!!det, det ? 'A detection rule' : 'A detection rule (Detection)', 'xType'] : [true, 'Detection - made for winget', null],
    // Detection and uninstall naming different MSI product codes (one updated, the other not): Install & detection says more.
    own && $('xPcNote') && !$('xPcNote').hidden ? [false, 'Detection and uninstall use different product codes', 'xProductCode'] : null,
    $('aManaged').checked ? [!!$('mAppVersion').value.trim(), 'A version (managed updates install exactly it)', 'mAppVersion'] : null,
    [groups, groups ? 'Groups that get it' : 'Groups that get it - none yet, so nobody gets it', 'gRequired'],
  ].filter(Boolean);
  const done = items.filter(i => i[0]).length;
  $('readyBox').querySelector('h3').textContent = done === items.length ? 'Ready to send to Intune' : `Ready to send? ${done} of ${items.length}`;
  // The footer's chip (2.38.67): on every part of the editor - what is still missing, the list a click away.
  const first = items.find(i => !i[0]);
  $('readyChip').textContent = done === items.length ? '✓ Ready to send' : `${done} of ${items.length} · Still needs: ${String(first[1]).replace(/ \(.*$/, '').replace(/ - .*$/, '').replace(/^./, c => c.toLowerCase())}`;
  $('readyChip').classList.toggle('allok', done === items.length);
  $('readyBox').classList.toggle('allok', done === items.length);
  $('readyList').replaceChildren(...items.map(([ok, text, field, act]) => el('li', { class: ok ? 'ok' : 'todo' },
    el('span', { class: 'mark', 'aria-hidden': 'true', text: ok ? '✓' : '!' }),
    act && !ok ? el('span', {}, text, ' ', el('button', { type: 'button', class: 'btn small', text: act.label, onclick: () => { act.run(); updateReady(); } }))
    : field && !ok ? el('button', { type: 'button', class: 'linkish', text, title: 'Go to the field', onclick: () => { readyPopShow(false); const f = $(field); edPageFor(f); const d = f.closest('details'); if (d) d.open = true; ((f.hidden && $(field + 'Chips')) || f).focus(); } }) : el('span', { text }))));
}
// The list behind the chip: opened and closed by it, closed by Escape, a click elsewhere or going to a field.
function readyPopShow(on) { $('readyPop').hidden = !on; $('readyChip').setAttribute('aria-expanded', String(on)); if (on) $('readyPop').style.left = $('readyChip').offsetLeft + 'px'; }
$('readyChip').addEventListener('click', e => { e.stopPropagation(); readyPopShow($('readyPop').hidden); });
$('dlgApp').addEventListener('click', e => { if (!$('readyPop').hidden && !e.target.closest('#readyPop, #readyChip')) readyPopShow(false); });
$('dlgApp').addEventListener('keydown', e => { if (e.key === 'Escape' && !$('readyPop').hidden) { e.preventDefault(); e.stopPropagation(); readyPopShow(false); $('readyChip').focus(); } }, true);
$('dlgApp').addEventListener('close', () => readyPopShow(false));
// More (2.38.67): History and Remove from catalog - out of the footer's first row, the removal no longer beside Cancel.
// The menu sits in the dialog itself, not the footer: the footer's blur makes it the frame of anything fixed inside it.
$('dlgApp').append($('appEdMenu'));
$('btnAppMore').addEventListener('click', e => {
  e.stopPropagation();
  const m = $('appEdMenu'), open = m.hidden;
  if (!open) { m.hidden = true; $('btnAppMore').setAttribute('aria-expanded', 'false'); return; }
  m.hidden = false;
  // Above the button (it sits at the bottom of the window) - placeMenu keeps it on screen and focuses its first item.
  const r = $('btnAppMore').getBoundingClientRect();
  placeMenu(m, r.left, r.top - m.offsetHeight - 4);
  $('btnAppMore').setAttribute('aria-expanded', 'true');
});
$('appEdMenu').addEventListener('click', () => { $('appEdMenu').hidden = true; $('btnAppMore').setAttribute('aria-expanded', 'false'); });
$('dlgApp').addEventListener('click', e => { if (!$('appEdMenu').hidden && !e.target.closest('#appEdMenu, #btnAppMore')) { $('appEdMenu').hidden = true; $('btnAppMore').setAttribute('aria-expanded', 'false'); } });
$('appEdMenu').addEventListener('keydown', e => { if (e.key === 'Escape') { e.preventDefault(); e.stopPropagation(); $('appEdMenu').hidden = true; $('btnAppMore').setAttribute('aria-expanded', 'false'); $('btnAppMore').focus(); } });
// The assignment filter folded into one line (2.38.67) - open when one is set.
function filterSummary() { const f = $('aFilter').value.trim(); $('aFilterSum').textContent = f ? `- ${f} (${$('aFilterMode').value === 'exclude' ? 'excluded' : 'included'})` : '- none'; }
$('aFilter').addEventListener('input', filterSummary); $('aFilterMode').addEventListener('change', filterSummary);
$('appForm').addEventListener('input', () => updateReady());
// The error of a refused save goes once something is changed (2.38.67: it stayed until the next save).
$('appForm').addEventListener('input', () => { $('appError').hidden = true; });
$('appForm').addEventListener('change', () => updateReady());

// ---------------------------------------------------------------- the "?" explanations
const glossary = {
  managed: 'Managed updates: the app installs one fixed version. A new version goes to the pilot groups first (a new Intune app that updates the old one), and to everyone once it works there - nothing changes on devices without you, or the nightly run, saying so.',
  detection: 'The detection rule is how Intune tells the app is installed: an MSI product code, a file or registry value (by version, best), or a script. Without one Intune can\'t report or update the app.',
  assignments: 'Required: installed by itself on these groups\' devices. Available: offered in the Company Portal to install. Uninstall: removed from these devices. Excluded: never gets it, whatever the other lists say.',
  rings: 'Release rings: groups a new version reaches one after another - the pilot groups, then each ring, then everyone - each after the release rule says the last one went well.',
  fasttrack: 'Fast track: for a security fix. The new version is judged after a few hours instead of days, skips the rings and goes to everyone once the pilot devices are fine.',
  supersedence: 'Supersedence: this app replaces older Intune apps - as an update (devices that have the old one get this one) or by uninstalling the old one first.',
};
const helpPop = el('div', { class: 'helppop', role: 'note', hidden: true });
document.body.append(helpPop);
let helpFor = null;
document.addEventListener('click', e => {
  const b = e.target.closest('button.help');
  if (!b) { if (!e.target.closest('.helppop')) { helpPop.hidden = true; if (helpFor) helpFor.setAttribute('aria-expanded', 'false'); helpFor = null; } return; }
  e.preventDefault(); e.stopPropagation();
  if (helpFor === b) { helpPop.hidden = true; b.setAttribute('aria-expanded', 'false'); helpFor = null; return; }
  const dlg = b.closest('dialog[open]');
  const host = (dlg && b.closest('.wbody, .edbody, .asec')) || dlg || document.body;
  if (helpPop.parentElement !== host) host.append(helpPop);
  helpPop.textContent = glossary[b.dataset.help] || '';
  const r = b.getBoundingClientRect(), hr = host === document.body ? { left: 0, top: 0 } : host.getBoundingClientRect();
  helpPop.style.left = Math.max(8, Math.min(r.left - hr.left, (host === document.body ? innerWidth : hr.width) - 340)) + (host === document.body ? scrollX : host.scrollLeft) + 'px';
  helpPop.style.top = (r.bottom - hr.top + 6 + (host === document.body ? scrollY : host.scrollTop)) + 'px';
  helpPop.hidden = false; if (helpFor) helpFor.setAttribute('aria-expanded', 'false'); helpFor = b; b.setAttribute('aria-expanded', 'true');
}, true);
// preventDefault too (sweep 2.79.0): Escape on a help in the editor closed the editor as well.
document.addEventListener('keydown', e => { if (e.key === 'Escape' && !helpPop.hidden) { e.preventDefault(); helpPop.hidden = true; if (helpFor) { helpFor.setAttribute('aria-expanded', 'false'); helpFor.focus(); } helpFor = null; e.stopPropagation(); } }, true);
for (const b of document.querySelectorAll('button.help')) b.setAttribute('aria-expanded', 'false');

// ---------------------------------------------------------------- the job tray: a card like the sends (2.55.0)
// The run window is the same kind of card as a send's: its state (Waiting, Running, Done, Failed) as a mark, a word
// and the bar; the log folded under its last line, open when it failed; Done folds it and it goes by itself, a failure
// stays until it is closed. Actions of several steps (runFlow) show them as a list on it.
let runCardFail = false, runCardJobs = 0, runCardTimer = 0, runFlowNow = null, runCardStart = 0;
// 2.80.15: how a card ended in one line - a failure's reason (the log's last error line), else how long it took and what
// it said last.
function cardTook(ms) { const s = Math.max(1, Math.round(ms / 1000)); return s < 60 ? `${s} s` : `${Math.floor(s / 60)} min${s % 60 ? ` ${s % 60} s` : ''}`; }
function cardReason(pre) {
  let lines = String(pre && pre.textContent || '').split('\n').map(x => x.trim().replace(/^\d{1,2}:\d{2}(:\d{2})?\s+/, '')).filter(Boolean);
  // Only this action's own part (sweep 2.80.15): after the last step's or Try again's rule - an earlier one's error isn't its reason.
  const mark = lines.map(x => /^(-{4}|={4}) .+ (-{4}|={4})$/.test(x)).lastIndexOf(true);
  if (mark >= 0) lines = lines.slice(mark + 1);
  const l = lines.filter(x => /^\[(ERROR|FAILED)\]|^Error:/.test(x)).pop();
  return l ? l.replace(/^\[(ERROR|FAILED)\]\s*|^Error:\s*/, '') : '';
}
// The state as the card's one button (2.80.15): Running · Hide while it runs, ✓ Done / ✕ Failed close it - one width.
function cardButton(b, cls, text, liveWord, liveAct) {
  const live = cls === 'sending' || cls === 'waiting', stopped = cls === 'sent' && text === 'Stopped';
  b.textContent = live ? (liveAct ? `${liveWord} · ${liveAct}` : liveWord) : cls === 'failed' ? `✕ ${text || 'Failed'}` : stopped ? text : `✓ ${text || 'Done'}`;
  b.classList.toggle('stopped', stopped);
}
function runCardSet(cls, text) {
  const d = $('dlgRun');
  // Its time counted from when it started running (sweep 2.80.15: an action that waited for another counted that one's too).
  const wasLive = d.classList.contains('sending') || d.classList.contains('waiting');
  if ((cls === 'sending' || cls === 'waiting') && (!wasLive || !d.open)) runCardStart = Date.now();
  for (const k of ['waiting', 'sending', 'sent', 'failed', 'folded']) d.classList.remove(k);
  d.classList.add(cls);
  $('runMark').textContent = sendIcon[cls] || '';
  // Read out only (2.80.15): the button shows the state.
  $('runState').textContent = text || '';
  $('runLogBox').open = cls === 'failed';
  const live = cls === 'sending' || cls === 'waiting';
  const b = $('btnRunHide');
  cardButton(b, cls, text, cls === 'waiting' ? 'Waiting' : 'Running', 'Hide');
  b.title = live ? 'Hide (keeps running) - Working... at the top shows it again' : 'Close';
  b.setAttribute('aria-label', live ? `${text || 'Running'} - hide (keeps running)` : `${text || (cls === 'failed' ? 'Failed' : 'Done')} - close`);
  const res = $('runResult');
  const last = $('runLast').textContent.trim().replace(/^\[[A-Z+!]+\]\s*/, '');
  res.textContent = live ? '' : cls === 'failed' ? cardReason($('runLog')) : `Took ${cardTook(Date.now() - (runCardStart || Date.now()))}${last ? ' · ' + last : ''}`;
  res.hidden = !res.textContent;
  clearTimeout(runCardTimer);
  // Done: folded after a moment, gone a while later - not while the pointer or focus is on it (as a send's card).
  if (cls === 'sent') {
    const later = () => { runCardTimer = setTimeout(() => { if (!d.open || !d.classList.contains('sent')) return; if (d.matches(':hover, :focus-within')) later(); else d.close(); }, 20000); };
    setTimeout(() => { if (d.open && d.classList.contains('sent') && !d.matches(':hover, :focus-within')) d.classList.add('folded'); }, 4000);
    later();
  }
}
// The window opened for an action (runDialog): Running, its log empty, no steps.
function runCardOpen(title, text, keepLog) {
  $('runTitle').textContent = title; $('runText').textContent = text || '';
  // Try again (keepLog): the log of what failed stays above the new attempt.
  if (keepLog) logAppend($('runLog'), '\n==== Try again ====\n'); else { $('runLog').textContent = ''; $('runLast').textContent = ''; }
  if (!runFlowNow) { $('runSteps').hidden = true; $('runSteps').replaceChildren(); $('btnRunRetry').hidden = true; }
  runCardFail = false; runCardStart = Date.now(); runCardSet('sending', 'Running...');
  const d = $('dlgRun');
  if (!d.open) d.show();
  placeRunCard();
}
// The card is never modal (sweep 2.64.0: opened modal over the editor it blocked the whole page; opened plainly under a
// modal dialog it sat blurred behind its backdrop): it goes into the topmost modal dialog, as the toast and the send
// cards do, and back to the page when that closes.
function placeRunCard() {
  const d = $('dlgRun'); if (!d) return;
  const top = (typeof wcStack !== 'undefined' ? wcStack : []).filter(x => x !== d && x.open && x.matches(':modal') && !x.classList.contains('minimized')).pop()
    || [...document.querySelectorAll('dialog[open]')].filter(x => x !== d && x.matches(':modal') && !x.classList.contains('minimized')).pop();
  const host = top || document.body;
  if (d.parentElement !== host) host.append(d);
}
window.addEventListener('close', e => { if (e.target !== $('dlgRun')) setTimeout(placeRunCard, 0); }, true);
// Its steps follow the jobs writing to it (followJob): one failed - Failed; all ended and no other started for a moment
// (the next app of a batch, the step after) - Done. A flow says so itself, at its end.
function runCardJob(phase, ok) {
  if (phase === 'start') { runCardJobs++; if (!$('dlgRun').classList.contains('sending')) { runCardStart = Date.now(); runCardSet('sending', 'Running...'); } return; }
  if (!ok) runCardFail = true;
  const seen = runCardJobs;
  // Another step still running (a send, the next app): looked at again later - not given up on, which left it Running.
  const look = () => {
    if (runFlowNow || seen !== runCardJobs || !$('dlgRun').classList.contains('sending')) return;
    if (jobRunning || buildLoopRunning) { setTimeout(look, 1500); return; }
    runCardSet(runCardFail ? 'failed' : 'sent', runCardFail ? 'Failed' : 'Done');
  };
  setTimeout(look, 1500);
}
$('btnRunHide').addEventListener('click', () => $('dlgRun').close());

// A send as a step of a flow (2.55.0): settings, assignments or the package, app after app, in the flow's card - not a
// card of its own beside it. Names read when it runs (a step before may have taken some out).
function flowSendStep(kind, names) {
  const k = sendKinds[kind], sent = new Set();
  return { label: k.title, run: async ctx => {
    if (!names.length) return { ok: true, text: 'Nothing to send' };
    const failed = [];
    // Try again sends only the ones that weren't sent (2.55.0).
    for (const n of names) { if (sent.has(n)) continue; ctx.note(`${n}...`); const r = await ctx.job(k.path, k.body(n), k.start + n + '...'); if (r.ok) sent.add(n); else failed.push(n); }
    return failed.length ? { ok: false, error: `Not sent: ${failed.join(', ')} - the log says why.` } : { ok: true, text: names.length === 1 ? names[0] : nWord(names.length, 'app') };
  } };
}
// An action of several steps (2.55.0) - Prepare deployment, Save and send, Build and send, Release all...: one card with
// its steps as a list (waiting, running, done, failed, not run), one log, Try again from the step that failed. Each
// step: { label, run: async ctx => ({ ok, text, error }), keepGoing } - keepGoing: the next ones run even when it
// failed (one app of a batch). ctx.job(path, body, startText) runs one server step into the card's log.
async function runFlow(title, steps, opts = {}) {
  // The card is one action's at a time (2.55.0): a flow waits for another flow, a step running and the builds - said once.
  // And for the send cards (sweep 2.64.4): one started between their steps showed "Sending..." while it waited behind the flow.
  const busy = () => runFlowNow || jobRunning || buildLoopRunning || sendLoopRunning;
  if (busy()) toast(`${title} waits for the action running now, then starts by itself.`);
  while (busy()) await new Promise(r => setTimeout(r, 500));
  const flow = runFlowNow = { title, steps: steps.map(x => ({ ...x, state: 'waiting', text: '' })) };
  const render = () => {
    $('runSteps').hidden = false;
    $('runSteps').replaceChildren(...flow.steps.map(x => el('li', { class: x.state },
      el('span', { class: 'stm', 'aria-hidden': 'true', text: { done: '✓', failed: '!', notrun: '–' }[x.state] || '' }),
      el('span', { text: x.label }), x.text ? el('span', { class: 'std', text: x.text }) : '')));
    const k = flow.steps.filter(x => ['done', 'failed', 'notrun'].includes(x.state)).length;
    $('runTitle').textContent = flow.steps.length > 1 && flow.running ? `${title} (${Math.min(k + 1, flow.steps.length)} of ${flow.steps.length})` : title;
  };
  const ctx = step => ({
    log: 'runLog',
    note: text => { step.text = text; render(); },
    job: (path, body, startText) => new Promise(res => runJob(body, (ok, result, after) => res({ ok, result: result || {}, after: after || {} }),
      { path, log: 'runLog', startText, wait: true, waitNote: false, flow: true }).then(started => { if (!started) res({ ok: false, result: { error: 'It could not start - see Activity.' }, after: {} }); })),
  });
  // Try again (retry): the steps that failed or didn't run, the done ones kept.
  // A flow can never stay marked as running (sweep 2.64.0) - an error outside its steps' own try left every later action waiting.
  const go = async retry => { try { return await goSteps(retry); } finally { flow.running = false; if (runFlowNow === flow) runFlowNow = null; if (typeof refreshJobChip === 'function') refreshJobChip(); } };
  const goSteps = async retry => {
    flow.running = true; runFlowNow = flow;
    runCardOpen(title, opts.text || '', retry);
    $('btnRunRetry').hidden = true;
    let stopped = false;
    // Stop after this one (2.64.1, opts.stoppable - Send to Intune's "Stop after this app"): the running step ends, the rest waits.
    flow.stop = false;
    const stopBtn = $('btnRunStop');
    stopBtn.hidden = !(opts.stoppable && flow.steps.filter(x => !(retry && x.state === 'done')).length > 1); stopBtn.disabled = false;
    stopBtn.onclick = () => { flow.stop = true; stopBtn.disabled = true; toast(`${title}: stopping after the step running now.`); };
    for (let i = 0; i < flow.steps.length; i++) {
      const x = flow.steps[i];
      if (retry && x.state === 'done') continue;
      if (flow.stop) { x.state = 'notrun'; x.text = 'Not run - stopped. Try again runs it.'; continue; }
      if (stopped) { x.state = 'notrun'; x.text = 'Not run - a step before it failed.'; continue; }
      x.state = 'running'; x.text = ''; render();
      logAppend($('runLog'), `\n---- ${x.label} ----\n`);
      let r;
      try { r = await x.run(ctx(x)) || { ok: true }; } catch (e) { r = { ok: false, error: String(e && e.message || e) }; }
      x.state = r.ok ? 'done' : 'failed'; x.text = r.ok ? (r.text || '') : (r.error || 'It failed - the log says why.');
      if (!r.ok && !x.keepGoing) stopped = true;
      render();
    }
    flow.running = false; stopBtn.hidden = true; render();
    // Stopped (sweep 2.65.5): the steps not run are not failures - the card says Stopped, not Failed.
    const failed = flow.steps.filter(x => x.state === 'failed');
    const skipped = flow.stop && !failed.length ? flow.steps.filter(x => x.state === 'notrun') : [];
    runCardSet(failed.length ? 'failed' : 'sent', failed.length ? 'Failed' : skipped.length ? 'Stopped' : 'Done');
    $('btnRunRetry').hidden = !failed.length;
    // Try again waits as a first start does (sweep 2.64.0) - for a step running now, a build, another flow.
    $('btnRunRetry').onclick = async () => {
      if (runFlowNow) return;
      if (jobRunning || buildLoopRunning) { toast(`${title}: Try again waits for the action running now, then starts by itself.`); $('btnRunRetry').hidden = true; }
      while (runFlowNow || jobRunning || buildLoopRunning || sendLoopRunning) await new Promise(r => setTimeout(r, 500));
      go(true);
    };
    // Hidden meanwhile: said how it went, with the way back to it.
    // Failed while hidden (sweep 2.64.0): the card comes back - its log and Try again were only reachable from a toast
    // that went in 12 seconds.
    if (failed.length && !$('dlgRun').open) { $('dlgRun').show(); placeRunCard(); }
    if (!$('dlgRun').open) toast(failed.length ? `${title}: ${failed.map(x => x.label).join(', ')} failed.` : skipped.length ? `${title}: stopped - ${skipped.length} not run.` : `${title}: done.`, !!failed.length, [{ label: 'Show', run: () => { if (!$('dlgRun').open) $('dlgRun').show(); placeRunCard(); } }]);
    runFlowNow = null; if (typeof refreshJobChip === 'function') refreshJobChip();
    if (opts.done) { try { await opts.done(failed.length === 0, flow.steps); } catch (e) { /* a follow-up failing doesn't undo the steps */ } }
    return failed.length === 0;
  };
  return go(false);
}
// Working... (2.38.56): to where the running step shows its log - its page (Checks), with the log opened, or its
// dialog (restored when minimized); the run tray only for a step that writes there.
$('jobChip').addEventListener('click', () => {
  const log = jobLogId ? $(jobLogId) : null, dlg = log && log.closest('dialog'), view = log && log.closest('section.view');
  // Its dialog, also when it was hidden while the step runs (Send's Hide closes it) - not the empty run tray (2.38.61).
  if (dlg && dlg.id !== 'dlgRun') { if (!dlg.open) dlg.showModal(); else if (dlg.classList.contains('minimized')) wcRestore(dlg); log.scrollIntoView({ block: 'nearest' }); return; }
  if (view) {
    showView(view.id.replace(/^view/, '').toLowerCase());
    const box = log.closest('details'); if (box) box.open = true;
    log.scrollIntoView({ block: 'nearest' }); return;
  }
  if (!$('dlgRun').open) $('dlgRun').show();
  placeRunCard();
});
$('dlgRun').addEventListener('keydown', e => { if (e.key === 'Escape') { e.preventDefault(); e.stopPropagation(); $('dlgRun').close(); } });

// ---------------------------------------------------------------- getting started (Home)
function renderSetup(steps) {
  const left = (steps || []).filter(s => !s.done), go = { 'settings:connection': () => showSettings('connection'), 'settings:packaging': () => showSettings('packaging'), 'settings:updates': () => showSettings('updates'),
    'settings:automation': () => showSettings('automation'), 'settings:permissions': checkPermissionsNow, // The first apps (2.54.0): straight to the recommended ones - not the winget search, two tabs away from them.
    add: () => { if (openAdd('list') && !apps.length) $('btnAlStarter').click(); }, 'apps:notdeployed': () => { showView('apps'); $('filter').value = 'notdeployed'; renderApps(); updateViewButtons(); } };
  // Put away by hand (2.48.2): it stays away in this browser - Ctrl+K "Show Getting started" brings it back.
  let off = false; try { off = localStorage.getItem('setupHidden') === '1'; } catch (e) { }
  $('homeSetup').hidden = !steps || !left.length || off;
  if (!steps || !left.length || off) return;
  if (!$('btnSetupHide')) $('setupTitle').after(el('button', { type: 'button', class: 'btn small ghost', id: 'btnSetupHide', text: 'Hide', title: 'Hide Getting started in this browser - Show on Home, or Ctrl+K "Show Getting started", brings it back', onclick: () => { try { localStorage.setItem('setupHidden', '1'); } catch (e) { } $('homeSetup').hidden = true; toast('Getting started is hidden - Show on Home brings it back.'); renderHome(); } }));
  const done = steps.length - left.length;
  $('setupTitle').textContent = `Getting started - ${done} of ${steps.length} done`;
  $('setupBar').style.width = Math.round(100 * done / steps.length) + '%';
  const first = steps.findIndex(s => !s.done);
  // Every step in its place, 1 to the last: the done ones ticked and short (their title), the open ones in full with
  // their button - the next one marked.
  $('setupList').replaceChildren(...steps.map((s, i) => s.done
    ? el('li', { class: 'done', title: s.text }, el('span', { class: 'mark', 'aria-hidden': 'true', text: '✓' }),
      el('div', { class: 'body' }, el('b', { text: s.title }), el('span', { class: 'sr', text: ' - done' })), '')
    : el('li', { class: i === first ? 'now' : '' },
      el('span', { class: 'mark', 'aria-hidden': 'true', text: String(i + 1) }),
      el('div', { class: 'body', title: s.tip || '' }, el('b', { text: s.title }), el('span', { class: 'muted', text: s.text })),
      go[s.go] ? el('button', { class: 'btn small' + (i === first ? ' primary' : ''), text: s.button || 'Open', onclick: go[s.go] }) : '')));
  $('setupDone').replaceChildren();
}

// ---------------------------------------------------------------- the catalog and Intune, side by side
// The catalog is the source of truth: everything in Intune should be in it, and the strip says
// what isn't - apps only in the catalog (not deployed yet) and only in Intune (made in the
// portal: add them to the catalog, or delete them there).
const windowsTypes = /^(win32LobApp|winGetApp|windowsMicrosoftEdgeApp|officeSuiteApp|windowsMobileMSI|windowsUniversalAppX|windowsStoreApp|microsoftStoreForBusinessApp|windowsWebApp|webApp|windowsAppX|win32CatalogApp)$/;
const typeName = t => ({ win32LobApp: 'Win32', winGetApp: 'Store', windowsMicrosoftEdgeApp: 'Edge', officeSuiteApp: 'Microsoft 365', windowsMobileMSI: 'MSI (LOB)', windowsUniversalAppX: 'AppX', windowsStoreApp: 'Store (old)', microsoftStoreForBusinessApp: 'Store for Business', windowsWebApp: 'Web link', webApp: 'Web link', win32CatalogApp: 'Win32 (catalog)' })[t] || t;
let showIntuneOnly = false;
function intuneOnly() {
  if (!intuneApps) return { win: [], other: 0 };
  const known = new Set(apps.flatMap(a => [String(a.appId || '').toLowerCase(), ...(a.releaseIds || [])]).filter(Boolean));
  const rest = intuneApps.filter(x => !known.has(String(x.id).toLowerCase()));
  return { win: rest.filter(x => windowsTypes.test(x.type || '')), other: rest.filter(x => !windowsTypes.test(x.type || '')).length };
}
function intuneOnlyRows(q) {
  if (!showIntuneOnly) return [];
  return intuneOnly().win.filter(x => !q || x.name.toLowerCase().includes(q)).sort((a, b) => a.name.localeCompare(b.name)).map(x => el('tr', { class: 'ghost', title: `In Intune only (App ID ${x.id}) - not managed by the catalog` },
    el('td', { class: 'name', text: x.name }), el('td', { class: 'mono src', text: typeName(x.type) }), el('td', {}), el('td', { class: 'muted', text: '-' }),
    // Every column of the grid (sweep 2.48.5) - the label in Stage, its button in the next-step column, as for catalog apps.
    el('td', { class: 'stagecol' }, el('span', { class: 'pill muted', text: 'Only in Intune' })), el('td', { class: 'mono appidcol', text: x.id ? String(x.id).slice(0, 8) + '…' : '', title: x.id || '' }), el('td'), el('td', { class: 'instcol' }), el('td', { class: 'relcol' }), el('td', { class: 'relcol' }),
    el('td', { class: 'nextcol' }, el('span', { class: 'stage' }, stepButton({ label: 'Add to catalog', title: 'Read its settings and groups from Intune into the catalog', run: () => addFromIntune([{ appId: x.id, app: x.name }]) })))));
}
function renderWhere() {
  const bar = $('whereBar');
  if (!apps.length && !intuneApps) { bar.hidden = true; return; }
  const inCat = apps.length, deployed = apps.filter(a => a.hasAppId && tenantState(a) !== 'missing').length, notDeployed = apps.filter(a => !a.hasAppId).length;
  const io = intuneOnly(), f = $('filter').value;
  const waiting = pendingSends().names.length;
  // 2.64.0: beside the views, its own box (in the counts' row it pushed the views onto a second line).
  $('sendAllBox').replaceChildren(waiting ? el('button', { type: 'button', class: 'btn sendall', title: 'Send every app\'s changed settings, assignments and new packages to Intune - one card, a step per kind', onclick: sendAllPending, text: `Send all waiting (${waiting})` }) : '');
  const chip = (n, label, cls, pressed, title, onclick) => el('button', { type: 'button', class: 'wchip ' + (cls || ''), 'aria-pressed': String(!!pressed), title, onclick }, el('b', { text: String(n) }), el('span', { text: label }));
  bar.replaceChildren(
    chip(inCat, 'in the catalog', '', f === 'all' && !showIntuneOnly, 'Every app the catalog manages - click to show them all', () => { $('filter').value = 'all'; showIntuneOnly = false; renderApps(); updateViewButtons(); }),
    intuneApps ? chip(deployed, 'of them in Intune', '', f === 'deployed', 'Catalog apps that are in this tenant', () => { $('filter').value = 'deployed'; showIntuneOnly = false; renderApps(); updateViewButtons(); }) : '',
    chip(notDeployed, 'not in Intune yet', notDeployed ? 'info' : '', f === 'notdeployed', 'Not in Intune yet - select them and Send to Intune', () => { $('filter').value = 'notdeployed'; showIntuneOnly = false; renderApps(); updateViewButtons(); }),
    intuneApps ? chip(io.win.length, 'only in Intune', io.win.length ? 'warn' : '', showIntuneOnly, 'Windows apps in Intune that the catalog doesn\'t manage (made in the portal) - add them to the catalog, or delete them in Intune', () => { showIntuneOnly = !showIntuneOnly; if (showIntuneOnly) { selected.clear(); updatePanel(); } renderApps(); updateViewButtons(); }) : '');
  // 2.56.0: one row above the list - the counts and the views (Needs a look, Changes to send...) beside them (they were
  // two rows that both filter the list); when Intune was read is in the toolbar, after how many apps the list shows.
  const note = $('whereNote');
  note.className = 'wnote' + (intuneApps ? ' live' : '');
  // Short, so the row stays one row: the time; the sentence is its tooltip.
  note.textContent = intuneApps ? `Read ${intuneAt}` : (state && state.configured ? 'Reading Intune...' : '');
  note.title = intuneApps ? `Intune read at ${intuneAt}${io.other ? ` - ${nWord(io.other, 'app')} for other platforms not counted` : ''}.` : '';
  bar.hidden = false;
}


// ---------------------------------------------------------------- the editor's parts, as pages
// A tab bar at the top of the editor; each tab shows its part only. Everything stays in one form,
// so Save still saves every part - a required field on another page brings that page up.
(function editorPages() {
  const form = $('appForm'), dlg = $('dlgApp'), dsec = $('deploySec');
  const [left, right] = form.querySelectorAll(':scope > .formgrid > section');
  const [dLeft, dRight] = dsec.querySelectorAll(':scope > .formgrid > section');
  // 2.38.67: five parts - what the app is, how its versions reach devices, who gets it, what Intune shows, how it installs.
  // 2.38.73: and a sixth - when and in which order (requirements, dependencies, supersedence), out of Install & detection.
  const names = ['App', 'Updates', 'Assignments', 'Details', 'Install', 'Detection', 'Requirements'];
  const pageOf = new Map();
  // 2.59.0: a Winget app's install, detection and requirements on one tab - all made for winget, shown as short lines with
  // Change; an own package keeps them apart (its commands and rule are what it is about).
  let merged = false;
  // 2.80.55: only the detection joins it - the requirements and dependencies keep their own part (Install & detection was
  // the one page that scrolled, Requirements cut off at its foot).
  const pageIs = c => { const p = pageOf.get(c); return merged && p === 5 ? 4 : p; };
  // Install & detection holds all of how it installs: the commands, the detection rule, the requirements, then the
  // dependencies and supersedence (moved under the requirements - one column, in the order they are looked at).
  const depStart = [...dLeft.children].find(c => c.tagName === 'H3' && /Dependencies/.test(c.textContent));
  for (let c = depStart, n; c; c = n) { n = c.nextElementSibling; dRight.append(c); }
  // Folded parts: what most apps never change shows as one line with Change - the fields come out when asked for.
  const folds = { det: [], req: [], dep: [] };
  const foldHead = (sec, test, g) => {
    let on = false;
    for (const c of [...sec.children]) {
      // Folded back by the heading's Collapse (2.60.0) - Change opened it, nothing to look up stays in the way.
      if (c.tagName === 'H3' && test(c) && g !== 'det') c.append(' ', el('button', { type: 'button', class: 'linkbtn foldhide', 'data-g': g, text: 'Collapse', 'aria-label': `Collapse ${c.firstChild.textContent.trim().toLowerCase()}`,
        onclick: () => { foldSummaries(); grid.classList.add('f-' + g); const b = grid.querySelector(`[data-sum="${g}"] button`); if (b) b.focus(); } }));
      if (c.tagName === 'H3' && test(c)) { on = true; c.after(el('div', { class: 'foldsum', 'data-sum': g }, el('span', { class: 'fstext' }),
        el('button', { type: 'button', class: 'btn small', text: g === 'det' ? 'Set a rule of its own' : 'Change', 'aria-label': g === 'det' ? 'Set a detection rule of its own' : `Change ${c.firstChild.textContent.trim().toLowerCase()}`, onclick: () => unfold(g, true) }))); continue; }
      if (c.tagName === 'H3' && on && g !== 'dep') break;
      if (on) { c.dataset.fold = g; folds[g].push(c); }
    }
  };
  foldHead(dLeft, c => /Detection rule/.test(c.textContent), 'det');
  foldHead(dRight, c => /Requirements/.test(c.textContent), 'req');
  foldHead(dRight, c => /Dependencies/.test(c.textContent), 'dep');
  const grid = dsec.querySelector(':scope > .formgrid');
  let detOwn = false;   // "Set a rule of its own" (or a rule chosen): detection stays out until the editor closes
  function unfold(g, focus) {
    if (g === 'det' && focus) detOwn = true;
    if (!grid.classList.contains('f-' + g)) return;
    grid.classList.remove('f-' + g);
    if (focus) { const f = folds[g].map(c => c.matches('input, select, textarea') ? c : c.querySelector('input:not([type=search]), select, textarea')).find(Boolean); if (f) f.focus(); }
  }
  const optText = id => { const s = $(id); return s.selectedOptions[0] ? s.selectedOptions[0].textContent : s.value; };
  function foldSummaries() {
    const id = $('aWinget').value.trim();
    grid.querySelector('[data-sum="det"] .fstext').textContent = !id && typeof editorSrc !== 'undefined' && editorSrc === 'office' ? 'Microsoft 365 Apps - Intune detects it itself.'
      : typeof isStoreId === 'function' && isStoreId(id) ? 'A Store app - Intune detects it itself.' : `Made for winget - installed when winget lists ${id}.`;
    const arch = [...document.querySelectorAll('[data-xarch]')].filter(c => c.checked).map(c => c.dataset.xarch);
    const n = v => +($(v).value || 0), codes = $('xCodes').value.split('\n').filter(l => l.trim()).length;
    const req = [`${optText('xMinOs')} or newer`, arch.length ? arch.join(', ') : 'no architecture', $('xContext').value === 'User' ? 'for the signed-in user' : 'for the device',
      `${$('xTime').value || 60} min`, `restart: ${optText('xRestart').toLowerCase()}`];
    if (n('xDisk') || n('xMem') || n('xCpus') || n('xSpeed')) req.push('hardware minimums');
    if (codes) req.push(`${codes} return code${codes === 1 ? '' : 's'}`);
    if ($('xUninstall').checked) req.push('uninstall in Company Portal');
    grid.querySelector('[data-sum="req"] .fstext').textContent = req.join(' · ');
    const deps = document.querySelectorAll('#xDeps [data-dep]:checked').length, sup = $('xSup').querySelectorAll('.suprow').length;
    grid.querySelector('[data-sum="dep"] .fstext').textContent = [deps ? `${deps} app${deps === 1 ? '' : 's'} installed first` : 'Installs on its own',
      $('xSupSet').checked ? (sup ? `replaces ${sup} older app${sup === 1 ? '' : 's'}` : 'replaces nothing') : 'supersedence as Intune has it'].join(' · ');
  }
  // On opening an app: folded again; detection only for a winget app whose rule is made for it.
  // A save refused for something in a folded part (the server says what): that part comes out, on its page.
  window.edRevealFor = msg => {
    const m = String(msg || ''), hit = [[/supersed|depend/i, 'dep'], [/detection|product code|registry|file detection/i, 'det'],
      [/install time|architecture|return code|disk|memory|processor|cpu|operating system|minimum os|restart/i, 'req']].find(([re]) => re.test(m));
    if (hit) { unfold(hit[1]); setPage(hit[1] === 'det' ? (merged ? 4 : 5) : 6); }
  };
  // A Microsoft Store app (2.38.3): no commands and no detection of its own - the Store does both; the fields went
  // on showing (empty, or a rule made for winget) while "Ready to send?" said it needs none.
  const storeState = () => {
    const st = (typeof isStoreId === 'function' && isStoreId($('aWinget').value.trim())) || (typeof editorSrc !== 'undefined' && (editorSrc === 'store' || editorSrc === 'office') && !$('aWinget').value.trim()), was = $('dlgApp').classList.contains('is-store');
    $('dlgApp').classList.toggle('is-store', st);
    if (st !== was) { try { setPage(cur); } catch (e) { } }   // the page's sections follow (not before the editor is set up)
    // Store, Microsoft 365 and Microsoft's own apps in Intune (2.38.22): no Install & detection tab - no commands, detection,
    // requirements or dependencies are sent for them. Details stay: the description, publisher and links go to Intune.
    try {
      const row = typeof editingName !== 'undefined' && editingName ? apps.find(a => a.name === editingName) : null;
      // By Intune's own app type only (2.38.23): an app named like Office but packaged by hand (an Office Deployment Tool
      // package without its detection yet) needs this tab to get its commands and detection.
      const special = st || !!(!$('aWinget').value.trim() && row && row.msHint && row.hasAppId);
      merged = !special && !!$('aWinget').value.trim();
      bar.children[4].hidden = special; bar.children[5].hidden = special || merged; bar.children[6].hidden = special;
      bar.children[1].hidden = true;
      bar.children[4].textContent = merged ? 'Install & detection' : 'Install';
      if (merged && cur === 5) setPage(4); else if (merged && cur === 4) setPage(4);
      // Microsoft 365 and Store apps: Microsoft or the Store updates them - no Updates part either (2.38.67; on App since 2.80.55).
      $('dlgApp').classList.toggle('is-special', special);
      if ((special && cur >= 4) || cur === 1) setPage(0);
    } catch (e) { }
    return st;
  };
  window.edFoldsReset = () => {
    const id = $('aWinget').value.trim();
    detOwn = false;
    const store = storeState();
    // A rule made for winget (its script names the Winget ID) folds away like none at all (2.38.67): nothing to set there.
    const madeForWinget = !!id && $('xType').value === 'Script' && $('xScript').value.includes(`$AppToDetect = '${id}'`);
    grid.classList.toggle('f-det', (!!id || store) && (store || !$('xType').value || madeForWinget));
    grid.classList.add('f-req', 'f-dep');
    foldSummaries();
  };
  form.addEventListener('input', foldSummaries); form.addEventListener('change', foldSummaries);
  // Installs from changed (2.38.21): Microsoft 365 folds the commands and detection away like a Store app; another choice brings them back.
  window.edSrcChanged = () => { const st = storeState(); if (st) grid.classList.add('f-det'); else if (!$('aWinget').value.trim()) unfold('det'); foldSummaries(); };
  // A rule set, or the winget ID cleared: the detection fields are what is needed.
  $('xType').addEventListener('change', () => { if ($('xType').value) { detOwn = true; unfold('det'); } });
  // A winget ID typed in (a new app): its detection is made for winget - folded, unless a rule of its own was asked for.
  $('aWinget').addEventListener('input', () => { const store = storeState(); if (!$('aWinget').value.trim()) unfold('det'); else if (store || (!detOwn && !$('xType').value)) grid.classList.add('f-det'); });
  const assign = (section, start, switches) => { let p = start; for (const c of section.children) { const sw = switches.find(([test]) => test(c)); if (sw) p = sw[1]; pageOf.set(c, p); } };
  // 2.80.55: App and Updates one part - Updates held two fields, and both pages stood two thirds empty. Its part keeps its
  // heading (Version and updates) and is gone for a Store or Microsoft 365 app (nothing of it applies), as its tab was.
  assign(left, 0, [[c => c.id === 'aUpdHead', 1], [c => c.matches('h3.withtool'), 2]]);
  for (const [c, p] of pageOf) if (p === 1) { c.classList.add('updpart'); pageOf.set(c, 0); }
  assign(right, 3, []);
  // 2.38.76: the detection rule its own part, after the commands (Install); requirements and dependencies after it.
  for (const c of dLeft.children) pageOf.set(c, 5);
  // Requirements and dependencies: their own part (2.38.73).
  for (const c of dRight.children) pageOf.set(c, 6);
  // The install and uninstall commands belong with the detection rule.
  pageOf.set($('instRaw'), 4);
  pageOf.set($('instBlocks'), 4);
  // 2.77.3: Delivery with them - it sat in Details (its place in the form), not under the commands as meant.
  pageOf.set($('edDelivery'), 4);
  let cur = 0;
  const bar = el('nav', { class: 'edtabs', 'aria-label': 'Parts of the app' }, ...names.map((name, i) => el('button', { type: 'button', class: 'edtab', 'data-i': i, text: name, onclick: () => {
    setPage(i);
    const sel = 'input:not([type=checkbox]):not([hidden]), select, textarea:not([hidden]), .chipinput';
    // The first field that shows on the page (2.38.67: a hidden row's - Install with on an own app - took it, focus stayed on the tab).
    const field = [...pageOf].filter(([c]) => pageIs(c) === i && !c.matches('.ready, h3') && !c.hidden).flatMap(([c]) => [...c.querySelectorAll(sel)]).find(x => x.offsetParent);
    // Only while the tab still has the focus - a field clicked right after keeps it (typing went to the wrong field).
    const tab = document.activeElement;
    if (field) setTimeout(() => { if (document.activeElement === tab || document.activeElement === document.body) field.focus({ preventScroll: true }); }, 30);
  } })));
  // The part shown is in sight in the tab row (2.54.1): in a narrow window the row scrolls, and Requirements was past its edge.
  const tabInView = () => { const b = bar.children[cur]; if (!b || bar.scrollWidth <= bar.clientWidth) return;
    const l = b.getBoundingClientRect().left - bar.getBoundingClientRect().left + bar.scrollLeft, r = l + b.offsetWidth;
    if (l < bar.scrollLeft) bar.scrollLeft = Math.max(0, l - 24); else if (r > bar.scrollLeft + bar.clientWidth) bar.scrollLeft = r - bar.clientWidth + 24; };
  addEventListener('resize', () => { if ($('dlgApp').open) tabInView(); });
  const mark = i => { [...bar.children].forEach((b, k) => b.setAttribute('aria-current', k === i ? 'true' : 'false')); requestAnimationFrame(tabInView); };
  function setPage(i) {
    cur = i;
    for (const [c] of pageOf) c.classList.toggle('offpage', pageIs(c) !== i);
    for (const s of [left, right, dLeft, dRight]) {
      // A Store app's command parts are hidden: a section holding only them is empty, so it goes too (2.38.3).
      const shownHere = c => pageIs(c) === i && !($('dlgApp').classList.contains('is-store') && (c.id === 'instRaw' || c.id === 'instBlocks'));
      s.classList.toggle('offpage', ![...s.children].some(shownHere));
      [...s.children].forEach(c => c.classList.remove('pgfirst'));
      const first = [...s.children].find(c => pageIs(c) === i); if (first) first.classList.add('pgfirst');
    }
    dsec.classList.toggle('offpage', i < (merged ? 4 : 5));
    form.dataset.pg = String(i);
    form.dataset.merged = merged ? '1' : '';
    if (i >= (merged ? 4 : 5)) dsec.open = true;
    // Its own part (2.38.73): the requirements and dependencies show as fields at once - no line with Change to open first.
    if (i === 6) { unfold('req'); unfold('dep'); }
    mark(i); dlg.scrollTop = 0; const eb = form.querySelector(':scope > .edbody'); if (eb) eb.scrollTop = 0;
  }
  // The page a field is on, brought up - for "go to the field" links and a required field left empty.
  window.edPageFor = elm => { let n = elm; while (n && !pageOf.has(n)) n = n.parentElement; if (n && pageIs(n) !== cur) setPage(pageIs(n)); const f = elm && elm.closest('[data-fold]'); if (f) unfold(f.dataset.fold); };
  form.addEventListener('invalid', e => { edPageFor(e.target); for (let d = e.target.closest('details'); d && form.contains(d); d = d.parentElement.closest('details')) d.open = true; }, true);
  form.insertBefore(bar, form.querySelector('.formgrid'));
  // 2.38.75: only the parts scroll, between the tabs and the buttons - not the whole window: the scrollbar sits inside
  // it, under the close button, and the title, tabs and buttons stay where they are.
  const edBody = el('div', { class: 'edbody' });
  bar.after(edBody);
  for (let n = edBody.nextSibling; n && !(n.nodeType === 1 && n.matches('.actions.split'));) { const next = n.nextSibling; edBody.append(n); n = next; }
  // 2.80.55: a dot on the tab of a part with a change not saved yet - red where a required field is empty. A change was
  // somewhere behind one of up to six tabs, and Cancel only said "your changes".
  let base = new Map();
  const fieldsOf = () => [...form.querySelectorAll('input, textarea, select')].filter(e => e.id !== 'aMethod' && e.type !== 'file' && e.type !== 'search' && !e.closest('.blockbar'));
  const valOf = e => e.type === 'checkbox' || e.type === 'radio' ? e.checked : e.value;
  const pageOfField = e => { let n = e; while (n && !pageOf.has(n)) n = n.parentElement; return n ? pageIs(n) : -1; };
  function markTabs() {
    if (!dlg.open) return;
    const changed = new Set(), bad = new Set();
    for (const e of fieldsOf()) {
      const p = pageOfField(e); if (p < 0) continue;
      if (base.has(e) && base.get(e) !== valOf(e)) changed.add(p);
      if (e.willValidate && !e.checkValidity()) bad.add(p);
    }
    if (typeof iconChange !== 'undefined' && iconChange !== 'keep') changed.add(0);
    [...bar.children].forEach((b, i) => {
      b.classList.toggle('dirty', changed.has(i) && !bad.has(i)); b.classList.toggle('bad', bad.has(i));
      b.title = bad.has(i) ? 'A required field here is empty' : changed.has(i) ? 'Changed here - not saved yet' : '';
    });
  }
  window.edMarkTabs = markTabs;
  // 2.80.55: the fields most apps leave empty folded - More details (Details) and Hardware minimums (Requirements). Open on
  // opening an app that has one set; the folded line says what is set.
  function extraFolds(atOpen) {
    const more = [['mOwner', 'owner'], ['mDeveloper', 'developer'], ['mPrivacyUrl', 'privacy URL'], ['mNotes', 'notes']].filter(([id]) => $(id).value.trim()).map(x => x[1]);
    $('mMoreSum').textContent = more.length ? `- ${more.join(', ')}` : '- owner, developer, privacy URL, notes: none set';
    const hw = [['xDisk', 'disk', ' MB'], ['xMem', 'memory', ' MB'], ['xCpus', 'CPUs', ''], ['xSpeed', 'CPU speed', ' MHz']].filter(([id]) => +($(id).value || 0) > 0).map(([id, n, u]) => `${n} ${$(id).value}${u}`);
    $('xHwSum').textContent = hw.length ? `- ${hw.join(', ')}` : '- none';
    if (atOpen) { $('mMoreFold').open = more.length > 0; $('xHwFold').open = hw.length > 0; }
  }
  window.edBaseline = () => { extraFolds(true); base = new Map(fieldsOf().map(e => [e, valOf(e)])); markTabs(); };
  form.addEventListener('input', () => extraFolds(false)); form.addEventListener('change', () => extraFolds(false));
  const markSoon = (() => { let t = 0; return () => { clearTimeout(t); t = setTimeout(markTabs, 120); }; })();
  form.addEventListener('input', markSoon); form.addEventListener('change', markSoon);
  // A chip list set by the app (Standard groups, a profile) says so with its own event - caught on its way down.
  form.addEventListener('chipsset', markSoon, true);
  dlg.addEventListener('close', () => setPage(0));
  setPage(0);
})();



// Sending what changed since the last send (Changes to send): its settings, or its groups - then the list is read again.
// One queue for Send settings / Send assignments (2.38.37): a click while one is still being sent lines the app up behind it
// instead of being refused - they go one after the other, each as its own step. Each send has its own small window
// (2.38.39), side by side in the corner - the newest left of the others: waiting, sending (with its log), sent or failed.
const sendQueue = [];
let sendLoopRunning = false, sendSeq = 0;
const sendKinds = {
  settings: { title: 'Send settings', path: '/api/deploy-start', body: name => ({ name, metadataOnly: true }), start: 'Sending settings for ', what: 'Settings' },
  groups: { title: 'Send assignments', path: '/api/push-start', body: name => ({ names: [name], mode: 'AfterDeploy' }), start: 'Sending groups for ', what: 'Groups' },
  // 2.38.64: the built package under the app as it is in Intune (also with managed updates) - same version, other files.
  package: { title: 'Replace package', path: '/api/package-replace', body: name => ({ name }), start: 'Uploading the package of ', what: 'Package' },
};
function sendStack() {
  let s = $('sendStack');
  if (!s) { s = el('div', { id: 'sendStack', class: 'sendstack', role: 'region', 'aria-label': 'Sends to Intune' }); document.body.append(s); }
  placeSendStack();
  return s;
}
// Inside the topmost open dialog (2.38.41): an open dialog makes the page behind it inert, so the windows sat blurred
// under its backdrop - their logs unreadable, Close not pressable (as the minimized-window tray does).
function placeSendStack() {
  const s = $('sendStack'); if (!s) return;
  // The topmost modal dialog (sweep 2.48.5: the last in the page's order isn't always the one on top) - as placeToast does.
  const top = (typeof wcStack !== 'undefined' ? wcStack : []).filter(d => d.open && d.matches(':modal') && !d.classList.contains('minimized') && !d.classList.contains('tray')).pop()
    || [...document.querySelectorAll('dialog[open]')].filter(d => d.matches(':modal') && !d.classList.contains('tray')).pop();
  const host = top || document.body;
  if (s.parentElement !== host) host.append(s);
  // Above the dialog's footer (2.38.71): its buttons along the bottom (Save, Cancel, the ready chip) stay free.
  s.style.bottom = '';
  if (top) {
    const r = top.getBoundingClientRect();
    const foot = [...top.querySelectorAll('button, .readychip')].filter(b => b.offsetParent && !s.contains(b) && !b.closest('.wctl, .menu')).map(b => b.getBoundingClientRect()).filter(b => b.height && r.bottom - b.bottom < 48);
    const edge = foot.length ? Math.min(...foot.map(b => b.top)) : r.bottom;
    s.style.bottom = Math.max(16, Math.round(innerHeight - edge + 10)) + 'px';
  }
}
window.addEventListener('resize', () => placeSendStack());
window.addEventListener('close', () => setTimeout(placeSendStack, 0), true);
{ const sm = HTMLDialogElement.prototype.showModal; HTMLDialogElement.prototype.showModal = function () { sm.call(this); placeSendStack(); }; }
// 2.38.69: each send as a card like the dialogs - a status mark, what and for which app, a thin bar while it runs, the
// log folded away (open when it failed, with Try again). A sent card folds to one line and goes by itself; at most
// three cards are open, the rest waits as "+N waiting".
const sendIcon = { waiting: '', sending: '', sent: '✓', failed: '!' };
function sendCard(kind, name, after) {
  const id = 'sendLog' + (++sendSeq);
  const mark = el('span', { class: 'smark', 'aria-hidden': 'true' });
  const state = el('span', { class: 'sstate sr', text: 'Waiting' });
  // Waiting, it takes it out of the queue (2.38.41); sending, it can't be closed; done, it closes the card. 2.80.15: the
  // state is the button - Waiting · Remove, Sending..., ✓ Sent, ✕ Failed.
  const close = el('button', { type: 'button', class: 'sbtn', 'aria-label': 'Waiting - take it out of the queue', title: 'Take it out of the queue - it is not sent', text: 'Waiting · Remove' });
  const result = el('p', { class: 'sresult', hidden: true });
  let started = 0;
  const log = el('pre', { class: 'log', id, tabindex: '0', role: 'log' });
  const logBox = el('details', { class: 'slog', hidden: true }, el('summary', { text: 'Log' }), log);
  const retry = el('button', { type: 'button', class: 'btn small', text: 'Try again', hidden: true, title: 'Send it again' });
  const card = el('section', { class: 'sendcard waiting', 'aria-label': `${sendKinds[kind].title}: ${name}` },
    el('div', { class: 'shead' }, mark, el('div', { class: 'stitle' }, el('h2', { text: sendKinds[kind].title }), el('span', { class: 'sapp', text: name, title: name })), state, close),
    el('div', { class: 'sbar', 'aria-hidden': 'true' }, el('span')), el('p', { class: 'slast', 'aria-hidden': 'true' }), result, el('div', { class: 'sfoot' }, logBox, retry));
  close.addEventListener('click', () => { const i = sendQueue.findIndex(q => q.card && q.card.id === id); if (i >= 0) sendQueue.splice(i, 1); card.remove(); tidySendStack(); });
  // Try again keeps the follow-up (2.38.71): a retry started from Checks still drops the finding once it is sent.
  retry.addEventListener('click', () => { card.remove(); tidySendStack(); queueSend(kind, [name], after); });
  // Sent: it goes by itself 20 s later - not while the pointer or focus is on it, but once they leave (2.38.41).
  let autoClose = null;
  const later = () => { clearTimeout(autoClose); autoClose = setTimeout(() => { if (!card.isConnected) return; if (card.matches(':hover, :focus-within')) later(); else { card.remove(); tidySendStack(); } }, 20000); };
  // Newest on the left: the stack runs right to left.
  sendStack().append(card);
  const set = (cls, text, done) => {
    card.className = 'sendcard ' + cls; state.textContent = text; mark.textContent = sendIcon[cls] || '';
    if (cls === 'sending' && !started) started = Date.now();
    cardButton(close, cls, text, cls === 'waiting' ? 'Waiting' : text || 'Sending...', cls === 'waiting' ? 'Remove' : '');
    const last = card.querySelector('.slast').textContent.trim().replace(/^\[[A-Z+!]+\]\s*/, '');
    result.textContent = cls === 'failed' ? cardReason(log) : cls === 'sent' ? `Took ${cardTook(Date.now() - (started || Date.now()))}${last ? ' · ' + last : ''}` : '';
    result.hidden = !result.textContent;
    if (cls !== 'waiting') logBox.hidden = false;
    logBox.open = cls === 'failed';
    retry.hidden = cls !== 'failed';
    close.disabled = !done && cls !== 'waiting'; close.title = done ? 'Close' : cls === 'waiting' ? 'Take it out of the queue - it is not sent' : 'It closes once it is sent'; close.setAttribute('aria-label', done ? `${text} - close` : cls === 'waiting' ? 'Waiting - take it out of the queue' : `${text} - it closes once it is sent`);
    // Sent: folded to one line after a moment, gone a while later; failed stays until closed, so the log can be read.
    if (cls === 'sent') { setTimeout(() => { if (card.isConnected && !card.matches(':hover, :focus-within')) card.classList.add('folded'); }, 4000); later(); }
    tidySendStack();
  };
  tidySendStack();
  return { id, set };
}
// At most three cards in view: what runs, then the newest sent, then the waiting ones - the others as one chip. A failed
// card is never hidden (2.38.71): its log and Try again must stay reachable, as the "Not sent" toast says.
function tidySendStack() {
  const s = $('sendStack'); if (!s) return;
  const cards = [...s.querySelectorAll('.sendcard')];
  const state = c => ['sending', 'failed', 'sent'].find(k => c.classList.contains(k)) || 'waiting';
  const rank = { sending: 0, failed: 1, sent: 2, waiting: 3 };
  // Cards are appended oldest first: among the sent ones the newest (later in the list) comes first.
  const order = cards.map((c, i) => ({ c, i })).sort((a, b) => rank[state(a.c)] - rank[state(b.c)] || (state(a.c) === 'sent' ? b.i - a.i : a.i - b.i));
  const shown = new Set(cards.filter(c => state(c) === 'failed'));
  for (const { c } of order) if (shown.size < 3 || state(c) === 'failed') shown.add(c);
  const hiddenBy = { waiting: 0, sent: 0, sending: 0 };
  for (const c of cards) { c.hidden = !shown.has(c); if (c.hidden) hiddenBy[state(c)]++; }
  const parts = [hiddenBy.waiting && `+${hiddenBy.waiting} waiting`, hiddenBy.sending && `+${hiddenBy.sending} sending`, hiddenBy.sent && `+${hiddenBy.sent} sent`].filter(Boolean);
  let chip = s.querySelector('.smore');
  if (parts.length) { if (!chip) { chip = el('div', { class: 'smore', role: 'status' }); s.prepend(chip); } chip.textContent = parts.join(' · '); }
  else if (chip) chip.remove();
}
// -after(doneNames): called once the queue has sent these names (Checks drops their findings and checks them again).
function queueSend(kind, names, after) {
  const fresh = names.filter(n => !sendQueue.some(q => q.kind === kind && q.name === n));
  for (const n of fresh) sendQueue.push({ kind, name: n, after, card: sendCard(kind, n, after) });
  if (!sendLoopRunning) runSendQueue();
}
async function runSendQueue() {
  sendLoopRunning = true;
  // Failed by kind and name (2.38.71): a Try again that succeeds while this loop still runs takes it off the list again.
  const failed = new Map(), afters = new Map();
  try {
    while (sendQueue.length) {
      // Another action (a deploy, a check) still running: wait for it rather than give up.
      // Not between a flow's steps either (sweep 2.64.0) - one action at a time.
      while (jobRunning || runFlowNow) await new Promise(r => setTimeout(r, 1000));
      const q = sendQueue.shift(); if (!q) break;
      const k = sendKinds[q.kind];
      q.card.set('sending', 'Sending...', false);
      // Replace package (2.38.76): the package is built first when there is none or its files changed since.
      let ok = true;
      if (q.kind === 'package') {
        const plan = await api('/api/deploy-plan', { names: [q.name] });
        const mine = plan.ok && plan.apps ? plan.apps.find(x => x.name === q.name) : null;
        if (mine && mine.build) {
          q.card.set('sending', 'Building...', false);
          ok = (await runEach([q.name], n => ({ names: [n] }), { path: '/api/package-start', log: q.card.id, startText: 'Building the package of ' })).length > 0;
          if (ok) q.card.set('sending', 'Sending...', false);
        }
      }
      ok = ok && (await runEach([q.name], k.body, { path: k.path, log: q.card.id, startText: k.start })).length > 0;
      q.card.set(ok ? 'sent' : 'failed', ok ? 'Sent' : 'Failed', true);
      const key = q.kind + '\n' + q.name;
      if (ok) failed.delete(key); else failed.set(key, q.name);
      if (q.after) { if (!afters.has(q.after)) afters.set(q.after, []); if (ok) afters.get(q.after).push(q.name); }
    }
  } finally { sendLoopRunning = false; }
  for (const [fn, names] of afters) { try { fn(names); } catch (e) { /* a page's follow-up failing doesn't undo the sends */ } }
  if (failed.size) toast(`Not sent: ${[...new Set(failed.values())].join(', ')} - its window has the log.`, true);
  loadApps();
}
// 2.64.2: settings only would leave Intune's package behind - an own package whose files changed (Update scripts, an edited
// Install.ps1) and its new detection sent without them: the old installer writes the old version, the new detection looks
// for the new one, and every install fails as "not detected" (0x87D1041C). Such an app goes with its package: built and
// sent (Build and send), or - managed updates - its package replaced (same version) along with the settings.
const needsPackage = a => !!(a && a.hasAppId && !a.wingetId && !a.office && (a.packageStale || a.packageToSend || a.packageReplace));
// One app with its package (sweep 2.64.4): without managed updates, built and sent (Send to Intune uploads it); with them -
// a send never uploads there - built when stale, the package replaced, and only then its settings and groups, in one card
// whose steps stop at the first that fails: the new detection never goes without the installer it belongs to.
// -after (2.80.48): called with [name] once it went through (Checks drops its finding then).
function sendWithPackage(name, after) {
  const a = apps.find(x => x.name === name); if (!a) return;
  if (!a.managed) { buildAndSendFlow(name, after); return; }
  const steps = [];
  if (a.packageStale) steps.push({ label: 'Build package', run: async ctx => { const r = await ctx.job('/api/package-start', { names: [name] }, `Building ${name}'s package...`); return r.ok ? { ok: true, text: 'Built' } : { ok: false, error: (r.result && r.result.error) || "It didn't build - the log says why." }; } });
  steps.push(flowSendStep('package', [name]), flowSendStep('settings', [name]));
  if ((a.unsent || '').split(',').includes('groups')) steps.push(flowSendStep('groups', [name]));
  runFlow(`Send with its package: ${name}`, steps, { done: async ok => { await loadApps(); if (ok && after) after([name]); } });
}
function sendSettingsNow(names) {
  const withPkg = names.filter(n => needsPackage(apps.find(a => a.name === n)));
  const plain = names.filter(n => !withPkg.includes(n));
  for (const n of withPkg) sendWithPackage(n);
  if (withPkg.length) toast(`${withPkg.join(', ')}: ${withPkg.length === 1 ? 'its' : 'their'} package changed too - sent with ${withPkg.length === 1 ? 'it' : 'them'}, so the installer and its detection match.`);
  if (plain.length) queueSend('settings', plain);
}
function sendGroupsNow(names) { queueSend('groups', names); }
// Everything an app has waiting (2.54.0): its settings and its groups, as its "Changes to send" says - one click.
// Both waiting (2.55.0): one card with the two steps - not two cards side by side.
function sendChangesNow(names) {
  const s = new Set(), g = new Set();
  for (const n of names) { const a = apps.find(x => x.name === n); const u = (a && a.unsent ? a.unsent.split(',') : ['settings']); if (u.includes('settings')) s.add(n); if (u.includes('groups')) g.add(n); }
  // A changed package goes along (2.64.2): those apps through sendSettingsNow, which sends their package too.
  // Their groups go with that flow too (sweep 2.65.5) - not a second time on a card of their own.
  if ([...s].some(n => needsPackage(apps.find(a => a.name === n)))) { const rest = [...g].filter(n => !(s.has(n) && needsPackage(apps.find(a => a.name === n)))); sendSettingsNow([...s]); if (rest.length) sendGroupsNow(rest); return; }
  if (s.size && g.size) { runFlow(`Send changes: ${names.length === 1 ? names[0] : nWord(names.length, 'app')}`, [flowSendStep('settings', [...s]), flowSendStep('groups', [...g])], { done: () => loadApps() }); return; }
  if (s.size) sendSettingsNow([...s]); if (g.size) sendGroupsNow([...g]);
}
// Everything waiting to go to Intune (2.64.0), for every app at once: what each app's stage says it needs - its changed
// settings and groups (Changes to send), its new package (New package to send, Rebuild package - built first), the same
// version's package replaced (managed updates). One card, a step per kind; one app failing doesn't stop the others.
function pendingSends(only) {
  const out = { settings: [], groups: [], deploy: [], replace: [] };
  for (const a of apps) {
    if (only && !only.includes(a.name)) continue;
    if (!a.hasAppId || a.busy || tenantState(a) === 'missing') continue;
    const k = stageOf(a).key;
    const unsent = () => { const u = (a.unsent || '').split(',').filter(Boolean); if (u.includes('settings')) out.settings.push(a.name); if (u.includes('groups')) out.groups.push(a.name); };
    // Its delivery to switch (sweep 2.78.0): only a send with its content does it - Send settings kept Intune's, and the
    // stage stayed for good. Its changed settings and groups go with that send.
    if (k === 'unsent' && deliveryToSend(a)) out.deploy.push(a.name);
    else if (k === 'unsent') { if (!a.unsent) out.settings.push(a.name); else unsent(); }
    // A package to replace (managed) and changed settings or groups too: both (sweep 2.64.0).
    else if (k === 'pkgsend' && a.packageReplace) { out.replace.push(a.name); unsent(); }
    else if (k === 'pkgsend' || (k === 'rebuild' && !a.managed)) out.deploy.push(a.name);
  }
  out.names = [...new Set([...out.settings, ...out.groups, ...out.deploy, ...out.replace])];
  return out;
}
// 2.80.48: what goes, app by app, before it does - as Update scripts shows its changes: ‹ › (or the arrow keys) from one
// app to the next, what Intune has against the catalog now, a new package said, and a tick each; Send sends the ticked.
// Resolves the names to send ([] when cancelled).
function reviewSends(p) {
  return new Promise(resolve => {
    // By name - not settings first, then assignments, then packages.
    const dlg = $('dlgSendReview'), list = [...p.names].sort((x, y) => x.localeCompare(y)), keep = new Set(list), diffs = new Map();
    let i = 0, answer = null;
    const what = n => [p.deploy.includes(n) ? 'a new package (built first when needed), with its settings and assignments' : '', p.replace.includes(n) ? 'its package replaced (same version)' : '',
      p.settings.includes(n) ? 'settings' : '', p.groups.includes(n) ? 'assignments' : ''].filter(Boolean).join(', ');
    const label = () => { $('srGo').textContent = list.length === 1 ? 'Send' : keep.size === list.length ? `Send all (${keep.size})` : `Send ${keep.size} of ${list.length}`; setEnabled($('srGo'), keep.size > 0, 'No app ticked - tick "Send this one" on those to send'); };
    const show = async k => {
      i = (k + list.length) % list.length; const n = list[i];
      $('srWhere').textContent = `${i + 1} of ${list.length}: ${n}`; $('srKeep').checked = keep.has(n);
      $('srText').textContent = `What goes to Intune for ${n}: ${what(n)}.`;
      if (!diffs.has(n)) { $('srBody').replaceChildren(el('p', { class: 'muted', text: 'Reading...' })); diffs.set(n, p.settings.includes(n) || p.groups.includes(n) ? api('/api/unsent-diff', { name: n }) : Promise.resolve({ ok: true, rows: [] })); }
      const r = await diffs.get(n); if (list[i] !== n) return;
      const rows = r.ok ? r.rows || [] : [];
      $('srBody').replaceChildren(
        !r.ok ? el('p', { class: 'formerror', text: r.error }) : rows.length ? el('div', { class: 'tablewrap' }, el('table', { class: 'grid compact' },
          el('thead', {}, el('tr', {}, el('th', { text: 'Field' }), el('th', { text: 'Catalog now' }), el('th', { text: 'Intune has (last sent)' }))),
          el('tbody', {}, ...rows.map(x => el('tr', {}, el('td', { text: x.field }), el('td', { class: 'wrapany', text: x.now == null || x.now === '' ? '-' : String(x.now) }), el('td', { class: 'wrapany', text: x.sent == null || x.sent === '' ? '-' : String(x.sent) }))))))
          : el('p', { class: 'muted', text: p.deploy.includes(n) || p.replace.includes(n) ? 'Its package changed - the files in its package folder; its settings go with it.'
            : !(apps.find(a => a.name === n) || {}).unsent ? 'What Intune has isn\'t known here (not sent from here yet) - the catalog\'s settings go as they are.' : 'Only the order or spacing changed - nothing a person would see.' }),
        r.fromHistory ? el('p', { class: 'muted small', text: 'From the change history - it was last sent by an earlier version.' }) : '');
    };
    $('srPrev').onclick = () => show(i - 1); $('srNext').onclick = () => show(i + 1);
    $('srKeep').onchange = () => { if ($('srKeep').checked) keep.add(list[i]); else keep.delete(list[i]); label(); };
    $('srNav').hidden = list.length < 2;
    const keys = e => { if ((e.key === 'ArrowLeft' || e.key === 'ArrowRight') && !e.target.closest('input[type="text"], textarea, .tablewrap')) { e.preventDefault(); show(i + (e.key === 'ArrowRight' ? 1 : -1)); } };
    dlg.addEventListener('keydown', keys);
    $('srTitle').textContent = list.length === 1 ? `Send ${list[0]} to Intune` : `Send ${list.length} apps to Intune`;
    $('srGo').onclick = () => { answer = list.filter(n => keep.has(n)); dlg.close(); };
    dlg.addEventListener('close', () => { dlg.removeEventListener('keydown', keys); resolve(answer || []); }, { once: true });
    label(); dlg.showModal(); show(0).then(() => $('srGo').focus());
  });
}
async function sendAllPending(only) {
  let p = pendingSends(Array.isArray(only) ? only : null);
  if (!p.names.length) { toast('Nothing is waiting to be sent - Intune has what the catalog has.'); return; }
  // 2.80.52: the groups waiting asked of Intune first - what it has already isn't offered to send (its note put right).
  if (p.groups.length && devConnected()) {
    const v = await api('/api/groups-verify', { names: p.groups });
    if (v.ok && (v.healed || []).length) {
      toast(`Intune has the groups of ${v.healed.length === 1 ? v.healed[0] : nWord(v.healed.length, 'app')} already - noted as sent, not sent again.`);
      await loadApps(); p = pendingSends(Array.isArray(only) ? only : null);
      if (!p.names.length) return;
    }
  }
  const chosen = await reviewSends(p);
  if (!chosen.length) return;
  // Read again (the dialog may have been open a while; a send meanwhile changed what waits).
  p = pendingSends(chosen);
  if (!p.names.length) { toast('Nothing is waiting to be sent any more - Intune has what the catalog has.'); return; }
  const steps = [];
  if (p.deploy.length) steps.push({ label: 'Send new packages', keepGoing: true, run: (sentTo => ctx => flowSendToIntune(ctx, p.deploy, sentTo))(new Set()) });
  if (p.replace.length) steps.push({ ...flowSendStep('package', p.replace), keepGoing: true });
  if (p.settings.length) steps.push({ ...flowSendStep('settings', p.settings), keepGoing: true });
  if (p.groups.length) steps.push({ ...flowSendStep('groups', p.groups), keepGoing: true });
  runFlow(`Send all waiting: ${nWord(p.names.length, 'app')}`, steps, { done: () => loadApps() });
}
// Build and send (2.55.0): the package built, then sent - two steps of one card.
// Built and sent, always (sweep 2.72.0): new scripts need a new package even where none was built here yet (another PC,
// a cleared folder) - sendSettingsNow sent only the settings then, and Intune kept the old scripts with the new detection.
// 2.80.38: the toolbar's one Send for the selected apps - when each of them is in Intune and has something waiting, only
// what changed goes (settings, assignments, a new package - as Send all does); otherwise Send to Intune as before.
function sendSelectedPlan(names) {
  const list = names.map(n => apps.find(a => a.name === n)).filter(Boolean);
  if (!list.length || list.some(a => !a.hasAppId)) return null;
  const p = pendingSends(names);
  return p.names.length === list.length ? p : null;
}
function sendSelected(names) { if (sendSelectedPlan(names)) sendAllPending(names); else openDeploy(names); }
// 2.80.47: a set-up app's next rollout round - it runs once more on every PC (the PC and new users; the users already
// there only with $OverwriteUsers in its script). Built and sent at once when it is in Intune.
async function applySetupAgain(a) {
  if (!(await ask(`Apply ${a.name} again on all PCs?\n\nIt runs once per PC - newer scripts don't run it again. This is round ${a.rolloutRound + 1}: every PC runs it once more when it gets it - the PC's part and new users; the users already on a PC keep what they changed, unless its script says $OverwriteUsers = $true.${a.hasAppId ? '\n\nIts package is built and sent to Intune now.' : ''}`, { ok: 'Apply again' }))) return;
  const r = await api('/api/setup-reapply', { name: a.name });
  if (!r.ok) { toast(r.error, true); return; }
  await loadApps();
  if (a.hasAppId) { buildSendNamed(a.name); toast(`${a.name}: round ${r.round} - built and sent now; every PC runs it once more when it gets it.`); }
  else toast(`${a.name}: round ${r.round} - Send to Intune sends it.`);
}
function buildSendNamed(name) {
  const a = apps.find(x => x.name === name); if (!a) return;
  if (a.managed) { a.packageStale = true; sendWithPackage(name); } else buildAndSendFlow(name);
}
function buildAndSendFlow(name, after) {
  return runFlow(`Build and send: ${name}`, [
    { label: 'Build package', run: async ctx => { const r = await ctx.job('/api/package-start', { names: [name] }, `Building ${name}'s package...`); return r.ok ? { ok: true, text: 'Built' } : { ok: false, error: (r.result && r.result.error) || "It didn't build - the log says why." }; } },
    { label: 'Send to Intune', run: (sentTo => ctx => flowSendToIntune(ctx, [name], sentTo))(new Set()) }], { done: async ok => { await loadApps(); if (ok && after) after([name]); } });
}
async function replacePackageNow(name) {
  const a = apps.find(x => x.name === name); if (!a) return;
  if (!(await ask(`Upload ${name}'s package to Intune, under the app it is now?\n\nIt replaces the package Intune has - for the same version (its files changed: a script, a setting, the installer rebuilt - or the last upload didn't finish). Devices that have it already keep what they have; every install from now on gets the new package.${a.managed ? '\n\nA new version goes through Release new version instead - pilot groups first.' : ''}`, { ok: 'Replace package', danger: false }))) return;
  queueSend('package', [name]);
}

// Retire the MSI line-of-business app a Win32 app replaced (2.33.0): asked first, checked again on the server.
async function retireLobApp(name) {
  const a = apps.find(x => x.name === name); if (!a || !a.lobToRetire) return;
  if (!(await ask(`Delete the old MSI line-of-business app from Intune?\n\n${a.lobToRetire}\n\nIts assignments go with it. Devices keep the software: the Win32 app "${name}" finds it by the same MSI product code, so nothing is uninstalled. Make sure the Win32 app has its groups first.`, { ok: 'Delete the MSI app', danger: true }))) return;
  const r = await api('/api/lob-retire', { name });
  if (!r.ok) { toast(r.error, true); return; }
  toast(r.gone ? 'The MSI app was already gone from Intune.' : 'The MSI line-of-business app is deleted from Intune - the Win32 app replaces it.');
  await loadApps();
}

// A starter set script app's scripts as this version ships them (2.38.79) - asked first; changed scripts are said so.
// What Update scripts changes, file by file, before it is taken (2.38.98): removed lines red, added green, with the
// unchanged lines around them - the rest said as "N unchanged lines".
function starterDiffFile(f) {
  const rows = f.rows.map(r => r.op === '~' ? el('div', { class: 'dl gap' }, el('span', { class: 'ln', text: '' }), el('span', { class: 'mk', text: '' }), el('span', { text: `… ${r.text}` }))
    : el('div', { class: 'dl' + (r.op === '+' ? ' add' : r.op === '-' ? ' del' : '') },
      el('span', { class: 'ln', text: String(r.op === '+' ? r.new : r.old || '') }), el('span', { class: 'mk', text: r.op === ' ' ? '' : r.op }), el('span', { text: r.text })));
  const count = f.same ? el('span', { class: 'sdcount', text: 'no change' })
    : el('span', { class: 'sdcount' }, el('span', { class: 'add', text: `+${f.added}` }), ' ', el('span', { class: 'del', text: `-${f.removed}` }), f.missing ? ' (not there now)' : '');
  const d = el('details', { class: 'sdfile' }, el('summary', {}, f.file, count), f.same ? '' : el('div', { class: 'sddiff', role: 'region', 'aria-label': `Changes in ${f.file}`, tabindex: '0' }, ...rows));
  d.open = !f.same;
  return d;
}
function askStarterUpdate(a, edited) {
  return new Promise(async resolve => {
    const r = await api('/api/starter-diff', { name: a.name });
    if (!r.ok) { toast(r.error, true); resolve(false); return; }
    const dlg = $('dlgStarterDiff');
    $('sdTitle').textContent = `Update ${a.name}'s scripts`;
    $('sdText').textContent = `What changes against the scripts this version of the app ships. Install.ps1, Uninstall.ps1 and the detection rule are replaced - the old ones go to the Backups folder. Its App ID, groups, settings and other files (a wallpaper, a tool) stay.${edited} Send to Intune then builds the package and sends it.`;
    $('sdFiles').replaceChildren(...r.files.map(starterDiffFile));
    let answer = false;
    $('sdGo').onclick = () => { answer = true; dlg.close(); };
    dlg.addEventListener('close', () => resolve(answer), { once: true });
    dlg.showModal(); $('sdGo').focus();
  });
}
// quiet (2.54.3): one of several from Home - true when its scripts were put in, and one toast at the end for all.
async function updateStarterScripts(a, quiet) {
  const edited = a.starterEdited === true ? ' Its scripts were changed here since it was added - those changes are replaced.' : a.starterEdited === null ? ' If you changed its scripts here, those changes are replaced.' : '';
  if (!(await askStarterUpdate(a, edited))) return false;
  const r = await api('/api/starter-update', { name: a.name });
  if (!r.ok) { toast(r.error, true); return false; }
  if (quiet) return true;
  await loadApps();
  // Built and sent in one go from its own page too (2.80.24), as from Home - a step left out (the package not built and
  // replaced) put the new detection in Intune with the old scripts in its package.
  if (a.hasAppId && await ask(`${a.name}: the newer scripts are in.\n\nBuild its package and send it to Intune now (package and settings)?`, { ok: 'Build and send' })) { buildSendNamed(a.name); return true; }
  toast(`${a.name}: the newer scripts are in${a.hasAppId ? ' - Send to Intune builds and sends them.' : '.'}`, false, a.hasAppId ? [{ label: 'Send to Intune', run: () => openDeploy([a.name]) }] : []);
  return true;
}
// Several at once (2.80.46): one dialog - ‹ › (or the arrow keys) go from one app's changes to the next, each with a tick
// "Update this one"; Update all puts in every ticked one. The changes are read when an app is first shown.
function askStarterUpdateMany(list) {
  return new Promise(resolve => {
    const dlg = $('dlgStarterDiff'), keep = new Set(list.map(a => a.name)), diffs = new Map();
    let i = 0, answer = null;
    const prev = navArrowBtn(-1, 'Previous app', 'Previous app (←)'), next = navArrowBtn(1, 'Next app', 'Next app (→)');
    const where = el('span', { class: 'sdwhere', role: 'status' });
    const tick = el('input', { type: 'checkbox', id: 'sdKeep' });
    // Both arrows side by side, before the name (2.80.49): they stay where they are, however long the app's name.
    const nav = el('div', { class: 'sdnav', id: 'sdNav' }, el('span', { class: 'sdarrows' }, prev, next), where, el('label', { class: 'chk inline', for: 'sdKeep' }, tick, 'Update this one'));
    const label = () => { $('sdGo').textContent = keep.size === list.length ? `Update all (${keep.size})` : `Update ${keep.size} of ${list.length}`; setEnabled($('sdGo'), keep.size > 0, 'No app ticked - tick "Update this one" on those to update'); };
    const show = async k => {
      i = (k + list.length) % list.length; const a = list[i];
      $('sdTitle').textContent = `Update scripts - ${list.length} apps`;
      where.textContent = `${i + 1} of ${list.length}: ${a.name}`; tick.checked = keep.has(a.name);
      const edited = a.starterEdited === true ? ' Its scripts were changed here since it was added - those changes are replaced.' : a.starterEdited === null ? ' If you changed its scripts here, those changes are replaced.' : '';
      $('sdText').textContent = `What changes for ${a.name} against the scripts this version of the app ships. Install.ps1, Uninstall.ps1 and the detection rule are replaced - the old ones go to the Backups folder.${edited}`;
      if (!diffs.has(a.name)) { $('sdFiles').replaceChildren(el('p', { class: 'muted', text: 'Reading...' })); diffs.set(a.name, await api('/api/starter-diff', { name: a.name })); if (list[i] !== a) return; }
      const r = diffs.get(a.name);
      $('sdFiles').replaceChildren(...(r.ok ? r.files.map(starterDiffFile) : [el('p', { class: 'formerror', text: r.error })]));
    };
    prev.onclick = () => show(i - 1); next.onclick = () => show(i + 1);
    tick.onchange = () => { if (tick.checked) keep.add(list[i].name); else keep.delete(list[i].name); label(); };
    const keys = e => { if ((e.key === 'ArrowLeft' || e.key === 'ArrowRight') && !e.target.closest('.sddiff, input[type="text"], textarea')) { e.preventDefault(); show(i + (e.key === 'ArrowRight' ? 1 : -1)); } };
    dlg.addEventListener('keydown', keys);
    $('sdText').after(nav);
    $('sdGo').onclick = () => { answer = list.filter(a => keep.has(a.name)); dlg.close(); };
    dlg.addEventListener('close', () => { dlg.removeEventListener('keydown', keys); nav.remove(); $('sdGo').textContent = 'Update scripts'; setEnabled($('sdGo'), true); resolve(answer || []); }, { once: true });
    label(); dlg.showModal(); show(0).then(() => $('sdGo').focus());
  });
}
// Several from Home (2.54.3): their changes in one dialog (2.80.46), put in together - then one Send to Intune for them.
async function updateStarterScriptsAll(names) {
  const list = names.map(n => apps.find(x => x.name === n)).filter(a => a && a.starterUpdate);
  if (!list.length) return;
  if (list.length === 1) { await updateStarterScripts(list[0]); return; }
  const chosen = await askStarterUpdateMany(list), done = [];
  for (const a of chosen) { const r = await api('/api/starter-update', { name: a.name }); if (r.ok) done.push(a.name); else toast(`${a.name}: ${r.error}`, true); }
  await loadApps(); if (typeof loadHome === 'function') loadHome();
  if (!done.length) return;
  const sendable = done.filter(n => (apps.find(x => x.name === n) || {}).hasAppId);
  // Built and sent in one go (2.67.0): their package changed with the scripts - each goes with it, on the corner card.
  if (sendable.length && await ask(`Newer scripts put in: ${done.join(', ')}.\n\nBuild their packages and send ${sendable.length === 1 ? 'it' : `the ${sendable.length}`} to Intune now?`, { ok: 'Build and send' })) { for (const n of sendable) buildSendNamed(n); return; }
  toast(`Newer scripts put in: ${done.join(', ')}.${sendable.length ? ' Send to Intune builds and sends them.' : ''}`, false, sendable.length ? [{ label: 'Send to Intune', run: () => openDeploy(sendable) }] : []);
}

// 2.80.87: the removal apps' new script (Home) - the old ones go to Backups; those in Intune are built and sent after.
async function updateRemovalScripts() {
  const r = await api('/api/removal-update', {});
  if (!r.ok) { toast(r.error, true); return; }
  await loadApps(); if (typeof loadHome === 'function') loadHome();
  const names = r.apps.map(a => a.name), send = r.apps.filter(a => a.hasAppId).map(a => a.name);
  if (!names.length) { toast('Nothing left to update.'); return; }
  if (send.length && await ask(`The new script is in: ${names.join(', ')}.\n\nIntune still has the old one. Build ${send.length === 1 ? 'the package' : 'their packages'} and send ${send.length === 1 ? 'it' : `the ${send.length}`} now?`, { ok: 'Build and send' })) { for (const n of send) buildSendNamed(n); return; }
  toast(`The new script is in: ${names.join(', ')}.${send.length ? ' Intune still has the old one - Send to Intune builds and sends it.' : ''}`, false, send.length ? [{ label: 'Send to Intune', run: () => openDeploy(send) }] : []);
}

// ---------------------------------------------------------------- one app's page (2.40.0)
// Everything about one app on one page: Overview (the side panel's facts and quick edits), Devices (Intune's install
// state on each), Versions (releases and the catalog's earlier versions) and Test (its test group and how the install
// went there). Edit, Test on a device, Make ready and More in its head.
let apName = '', apTab = 'overview', apSeq = 0, apFrom = null;
// The devices asked to sync from an app's Devices tab (2.72.0) - this page's session.
const apSynced = new Set();
// Intune's detail for a device's state in a column of its own (2.48.4) - its empty codes ("E0", "Detail 0") left out.
// Nor the error code once more in Intune's own form (2.51.2: "N2147024881" for 0x8007000F) - the Error column has it.
// An install state Intune hasn't reported again for long (2.54.5): days since, when a state other than Installed is older
// than 14 days - or than the device's last sync by 3 days (the device checks in, the app's state isn't renewed).
// Stuck (2.80.26): the device checked in more than a day after its last state for this app (or after the app's groups
// were sent, when it never reported), and the app is still pending or waiting - its Intune agent kept a broken state
// (seen: "Desired state must be set prior to setting enforcement state"); a sync doesn't change it. A restart may; the
// reset script (copied here) clears the app's state on the device and the agent starts over.
function isStuck(x, a) {
  const sync = Date.parse(String(x.lastSync || '')); if (isNaN(sync)) return false;
  if (/fail|error|^installed|not applicable/i.test(String(x.state || ''))) return false;
  if (x.waiting || !x.lastSeen) {
    const sent = Date.parse(String((a && a.sentAt && (a.sentAt.g || a.sentAt.s)) || '')); if (isNaN(sent)) return false;
    // From the later of the send and the device joining Intune - one set up this morning is new, not stuck.
    const enr = Date.parse(String(x.enrolled || '')); const from = isNaN(enr) ? sent : Math.max(sent, enr);
    return sync - from > 864e5;
  }
  const seen = Date.parse(String(x.lastSeen).replace(' ', 'T'));
  return /pend|progress|wait/i.test(String(x.state || '')) && !isNaN(seen) && sync - seen > 864e5;
}
// 2.80.36: the reset that worked on a stuck PC (Dec 2026) - every Win32 app's state at the agent, not only this app's: the
// agent also keeps when it last looked at an app under a hashed name the app's ID isn't in, so an app-only reset could
// leave it waiting. Installed apps are only detected again, not installed again. Then the agent's log for this app.
function resetAppScript(appId) {
  return [
    "# Intune: try the apps again on this PC now - not in 24 hours. Run in PowerShell as administrator.",
    "# Clears the Intune agent's saved state of every Win32 app (its result, its 24-hour wait, when it last looked):",
    "# installed apps are only detected again, not installed again; missing or failed ones are installed again.",
    `$AppId = '${appId}'`,
    "if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { Write-Host 'Run it as administrator.' -ForegroundColor Red; return }",
    "$w = 'HKLM:\\SOFTWARE\\Microsoft\\IntuneManagementExtension\\Win32Apps'",
    "foreach ($k in @(Get-ChildItem -LiteralPath $w -ErrorAction SilentlyContinue | Where-Object { $_.PSChildName -match '^[0-9a-f-]{36}$' })) { Remove-Item -LiteralPath $k.PSPath -Recurse -Force; \"Cleared $($k.PSChildName)\" }",
    "Restart-Service -Name IntuneManagementExtension -Force",
    "'Done - the agent takes the apps up again within a few minutes. To follow this app (wait 5 minutes):'",
    "\"Select-String -Path 'C:\\ProgramData\\Microsoft\\IntuneManagementExtension\\Logs\\AppWorkload*.log' -Pattern '$AppId' | Select-Object -Last 25\""
  ].join('\r\n');
}
// 2.80.74: Retry now as a platform script - a temporary one for that device (removed when it ran); Copy script for running
// it on the PC yourself, as before.
async function retryNow(a, x) {
  if (!a || !a.appId) { toast('It has no App ID - it isn\'t in Intune.', true); return; }
  const dev = x.device || 'the device';
  const go = x.deviceId ? await ask(`Retry ${a.name} on ${dev}?\n\nA temporary platform script clears ${a.name}'s saved state on ${dev} (its result and Intune's 24-hour wait) and restarts the Intune agent a minute later - it then tries ${a.name} again within minutes. It runs at the device's next check-in (usually within an hour; at once after a restart). The script, its group and the one-time task on the PC are removed when done; the bell says when it ran.\n\nFix the cause first - the error says what it is.`, { ok: 'Retry on the device', alt: 'Copy script' }) : 'alt';
  if (go === 'alt') { copyResetScript(a); return; }
  if (!go) return;
  const r = await api('/api/device-retry', { id: x.deviceId, appId: a.appId, app: a.name });
  toast(r.ok ? `${dev}: ${a.name} is tried again at its next check-in${r.synced ? ' (asked to check in now too)' : ''} - the bell says when the script ran.` : r.error, !r.ok);
}
async function copyResetScript(a) {
  if (!a || !a.appId) { toast('It has no App ID - it isn\'t in Intune.', true); return; }
  try { await navigator.clipboard.writeText(resetAppScript(a.appId)); toast(`Reset script copied - run it on the PC in PowerShell as administrator; ${a.name} is tried again within minutes.`); }
  catch (e) { toast('It couldn\'t be copied - the browser refused the clipboard.', true); }
}
function staleDays(seen, synced) {
  const t = Date.parse(String(seen || '').replace(' ', 'T')); if (isNaN(t)) return 0;
  const days = Math.floor((Date.now() - t) / 864e5), s = Date.parse(String(synced || ''));
  return (!isNaN(s) && s - t > 3 * 864e5) || days > 14 ? days : 0;
}
function staleMark(state, seen, synced) {
  if (/^installed/i.test(String(state || ''))) return '';
  const d = staleDays(seen, synced); if (!d) return '';
  return el('span', { class: 'stale', text: 'Old', title: `Reported ${d} days ago and not since${synced ? ` - the device last synced ${fmtWhen(synced)}` : ''}. Intune keeps the last state it got: it may no longer be true. A sync on the device (Company Portal > Sync) or a new install attempt renews it.` });
}
// 2.80.67: an error's meaning in one short clause - its first sentence, up to the first dash or colon.
function apShortMeaning(m) { const t = String(m || '').split(/(?<=\.)\s|\s-\s|:\s/)[0].replace(/\.$/, '').trim(); return t.length > 90 ? t.slice(0, 88).replace(/\s+\S*$/, '') + '...' : t; }
function apDetail(d) { const t = String(d || '').trim(); return !t || /^(E?0+|Detail 0+|0x0+|N?-?\d{6,})$/i.test(t) ? '' : t; }
function openAppPage(name, tab) {
  const a = apps.find(x => x.name === name); if (!a) { toast(`${name} isn't in the catalog.`, true); return; }
  // Where it was opened from (2.48.2): Back goes there - Updates, Home, a device - not always to the Apps list.
  // ...also after the browser's own Back/Forward (sweep 2.49.0): the app's step keeps where it came from.
  const from = history.state && history.state.view !== 'app' ? history.state : (history.state && history.state.view === 'app' && history.state.app === name && history.state.from) || null;
  // The Apps list underneath isn't a step of its own (sweep 2.47.0): Back from the app's page goes where it was opened from.
  if ($('viewApps').hidden) { const was = navFromHistory; navFromHistory = true; try { showView('apps'); } finally { navFromHistory = was; } }
  apName = name; apTab = tab === 'rollout' ? 'versions' : tab || 'overview';
  apFrom = from && navCurrent && navCurrent.n !== undefined ? from : null;
  const fromName = apFrom ? ({ home: 'Home', apps: 'Apps', updates: 'Releases', software: 'Software', groups: 'Groups', checks: 'Checks', settings: 'Settings', devices: 'Devices', scripts: 'Platform scripts' }[apFrom.view] || 'Back') : 'Apps';
  $('btnApBack').textContent = '← ' + fromName; $('btnApBack').title = !apFrom ? 'Back to the list of apps' : fromName === 'Back' ? 'Back to the previous page' : `Back to ${fromName}`;
  selected.clear(); selected.add(name); lastClicked = name;
  $('viewApps').hidden = true; $('viewApp').hidden = false;
  $('pageTitle').textContent = name; $('appSeg').hidden = true;
  navPush({ view: 'app', app: name, tab: apTab, from: apFrom ? { view: apFrom.view } : null });   // an app's page is neither All apps nor Updates (2.42.0)
  apRender();
  $('btnApBack').focus();
}
// An app's page, Versions (2.46.0): what Intune's inventory says is on devices - every version, how many devices have
// it, and how it compares with the version they should have (where one is known). A count lists its devices.
async function apInventory(a, box, seq) {
  const r = await api('/api/app-inventory', { name: a.name, fresh: apFresh });
  if (seq !== apSeq || !box.isConnected) return;
  if (!r.ok) { box.replaceChildren(el('p', { class: 'muted', text: r.error })); return; }
  const stateWord = { current: ['ok', 'current'], older: ['warn', 'older'], newer: ['info', 'newer'] };
  // 2.64.1: said as what it is - the name to look for on devices; the app's own name stays (it was "Change...", read as a rename).
  const nameSaved = n => toast(`Devices are searched for "${n || a.name}" now - ${a.name} keeps its name in the catalog and in Intune.${a.hasAppId ? ' Send its settings so its detection looks for that name too.' : ''}`, false, a.hasAppId ? [{ label: 'Send settings', run: () => sendSettingsNow([a.name]) }] : []);
  const rename = el('button', { type: 'button', class: 'linkbtn', text: 'Enter another name...', title: 'Type the name Windows lists the app under on devices (Intune: Apps > Monitor > Discovered apps). Only where to look changes - not the app\'s name.', onclick: async () => {
    const v = await ask(`Name on devices for ${a.name}\n\nThe name Windows lists it under, as Intune's inventory shows it (Apps > Monitor > Discovered apps). "Example App" also finds "Example App 15" or "Example App 15.6 (x64)", not "Example App Host".\n\n${a.name} keeps its own name in the catalog and in Intune. Empty: look for the catalog's name.`, { ok: 'Save', input: r.name, danger: false });
    if (v === null || v === undefined || v === false) return;
    const q = await api('/api/app-quick', { name: a.name, field: 'detectedName', value: String(v) });
    if (!q.ok) { toast(q.error, true); return; }
    nameSaved(String(v).trim()); await loadApps(); if (apName === a.name) apRefreshPart('versions');
  } });
  // 2.63.3: found under the name winget's manifest gives Windows' list - read now, kept with one click.
  const useName = r.manifestName ? el('button', { type: 'button', class: 'btn small', text: 'Always look for this name', title: `From now on, look for "${r.manifestName}" on devices - Releases and its detection too. ${a.name} keeps its own name.`, onclick: async () => {
    const q = await api('/api/app-quick', { name: a.name, field: 'detectedName', value: r.manifestName });
    if (!q.ok) { toast(q.error, true); return; }
    nameSaved(r.manifestName); await loadApps(); if (apName === a.name) apRefreshPart('versions');
  } }) : '';
  const head = r.manifestName
    ? el('div', { class: 'invname' }, el('p', { class: 'muted' }, `On devices, Windows lists it as `, el('strong', { text: r.manifestName }), ` (winget's manifest says so) - not as "${a.name}". The versions below are read under that name.`), el('div', { class: 'invnameacts' }, useName, rename))
    : el('p', { class: 'muted' }, `Looked for on devices as "${r.name}"${r.nameIsOwn ? '' : ' (the catalog\'s name)'}. `, rename);
  if (!r.rows.length) {
    box.replaceChildren(head, el('p', { text: `Intune's inventory has no app named "${r.name}" on any device${r.truncated ? ' in the part it read' : ''}.` }),
      r.others.length ? el('p', { class: 'muted small', text: `Names starting the same way: ${r.others.map(o => `${o.name} (${o.devices})`).join(', ')} - if one of them is this app, Enter another name... and type it.` }) : '',
      // Names that look like it (2.49.0) - one click makes it the app's name on devices.
      (r.suggestions || []).length ? el('div', { class: 'invsuggest' }, el('span', { class: 'muted', text: 'Is it one of these? ' }), ...r.suggestions.map(sg => el('button', { type: 'button', class: 'btn small', text: `${sg.name} (${sg.devices})`, title: `Look for "${sg.name}" on devices from now on - ${a.name} keeps its own name`, onclick: async () => {
        const q = await api('/api/app-quick', { name: a.name, field: 'detectedName', value: sg.name });
        if (!q.ok) { toast(q.error, true); return; }
        nameSaved(sg.name); await loadApps(); if (apName === a.name) apRefreshPart('versions');
      } }))) : '');
    return;
  }
  const older = r.rows.filter(x => x.state === 'older').reduce((n, x) => n + x.devices, 0);
  // Found N times - a device listed under two names or with two versions counts twice (sweep 2.46.0: not "N devices").
  const found = `Found ${r.devices} time${r.devices === 1 ? '' : 's'} on devices`;
  const noRef = { office: 'Microsoft updates it on its channel', store: 'the Microsoft Store updates it', winget: 'winget\'s newest isn\'t known yet (Check winget for new versions)', noversion: 'it has no version in the catalog (a script that installs the newest, for one)' }[r.kind] || 'no version is known';
  const sumText = r.reference ? `${found}; ${older ? `${older} on an older version than ${r.reference}` : `all on ${r.reference} or newer`} (${r.referenceWhat}).` : `${found}. No version to compare with - ${noRef}: the versions as they are.`;
  const list = el('div', { class: 'apinvdevs' });
  let listSeq = 0;
  const devBtn = x => el('button', { type: 'button', class: 'linkbtn', text: String(x.devices), title: `The devices with ${x.version}`, onclick: async () => {
    const mine = ++listSeq;
    list.replaceChildren(el('p', { class: 'muted', text: `Reading the devices with ${x.version}...` }));
    const d = await api('/api/app-inventory-devices', { name: a.name, version: x.version });
    // Another count clicked meanwhile, or the page left: that answer counts, not this one (sweep 2.46.0).
    if (mine !== listSeq || !list.isConnected) return;
    if (!d.ok) { list.replaceChildren(el('p', { class: 'muted', text: d.error })); return; }
    list.replaceChildren(el('h4', { text: `${x.version}: ${d.devices.length}${d.truncated ? '+' : ''} device${d.devices.length === 1 ? '' : 's'}` }),
      el('div', { class: 'tablewrap' }, el('table', { class: 'plan' }, el('thead', {}, el('tr', {}, ...['Device', 'User', 'Last sync'].map(h => el('th', { text: h })))),
        el('tbody', {}, ...d.devices.map(v => el('tr', {}, el('td', {}, el('button', { type: 'button', class: 'linkbtn', text: v.name || '(no name)', title: 'Its page on Devices', onclick: () => { showView('devices'); openDevicePage(v.id); } })), el('td', { text: v.user || '-' }), el('td', { text: v.lastSync ? fmtWhen(v.lastSync) : '-' })))))));
  } });
  box.replaceChildren(head, el('p', { text: sumText }),
    r.installerWaiting ? el('p', { class: 'muted small', text: `The installer in its folder is ${r.installerWaiting} - newer than the catalog's ${r.reference}, not sent yet (Release new version or Send to Intune).` }) : '',
    el('div', { class: 'tablewrap' }, el('table', { class: 'plan apinvtable' }, el('thead', {}, el('tr', {}, ...['Version', 'Found', ''].map(h => el('th', { text: h })))),
      el('tbody', {}, ...r.rows.map(x => el('tr', {}, el('td', { class: 'mono', text: x.version, title: x.names.join(', ') }), el('td', { class: 'num' }, devBtn(x)),
        el('td', {}, stateWord[x.state] ? el('span', { class: 'pill ' + stateWord[x.state][0], text: stateWord[x.state][1] }) : '')))))),
    r.others.length ? el('p', { class: 'muted small', text: `Not counted - other products named the same way: ${r.others.map(o => `${o.name} (${o.devices})`).join(', ')}.` }) : '',
    r.truncated ? el('p', { class: 'muted small', text: 'The inventory has more entries than were read - the counts are of those read.' }) : '',
    list);
}
function apHead(a) {
  $('apIcon').replaceChildren(iconFor(a)); $('apTitle').textContent = a.name;
  const s = stageOf(a);
  $('apStage').replaceChildren(el('span', { class: 'pill ' + s.cls, text: s.label, title: s.why || '' }));
  setEnabled($('btnApTest'), !(a.msHint && !a.wingetId), "Microsoft's own app in Intune - test it through its groups there.");
  // Make ready only when something is missing (2.40.1: it was there for an app that was done, and said so in a toast).
  $('btnApReady').hidden = !needsPreparing(a);
  $('btnApLang').hidden = !a.languageApp;
  $('btnApLangAdd').hidden = true;   // 2.80.40: in the Language menu
  apMark(apTab);
  document.title = `${a.name} - Intune App Catalog`;
}
// One page (2.49.1): the overview, the devices, the versions and the test one under the other - the bar above jumps
// to a part instead of hiding the others.
// 2.80.38: Rollout too - the same parts as the side panel's tabs, with Settings and Test besides.
// 2.80.45: Rollout is the top of Versions (one part, as in the side panel).
const apParts = [['overview', ''], ['settings', 'Settings'], ['devices', 'Devices'], ['versions', 'Versions'], ['activity', 'Activity'], ['test', 'Test']];
async function apRender() {
  const a = apps.find(x => x.name === apName); if (!a) { showView('apps'); return; }
  apHead(a);
  const seq = ++apSeq, body = $('apBody');
  // 2.80.83: one part at a time - the bar above is real tabs (it was one long page where the bar jumped: the Overview's
  // tiles, then Settings, Devices, Versions... under it again). A part is read the first time its tab is opened.
  const secs = apParts.map(([k, t]) => {
    const box = el('div', { class: 'apsecbody' });
    return [k, el('section', { class: 'apsec', id: 'apsec-' + k, role: 'tabpanel', 'aria-label': t || 'Overview', hidden: k !== apTab }, box), box];
  });
  body.replaceChildren(...secs.map(x => x[1]));
  body.scrollTop = 0;
  apTestTab(a, seq);
  const cur = secs.find(x => x[0] === apTab) || secs[0];
  if (cur[1].hidden) { apTab = cur[0]; cur[1].hidden = false; apMark(apTab); }
  const runs = [apLoadPart(a, seq, cur[2], cur[0])];
  await Promise.all(runs);
}
// One part read (again): an error shows in the part instead of "Reading..." staying.
function apLoadPart(a, seq, box, k) {
  box.dataset.read = '1';
  if (!box.firstChild) box.replaceChildren(el('p', { class: 'muted', text: 'Reading...' }));
  // Busy while it reads (2.80.20) - with the time so far once Intune is slow.
  const done = readingFrom(box);
  return apRenderPart(a, seq, box, k).finally(done).catch(e => { if (seq === apSeq && box.isConnected) box.replaceChildren(el('p', { class: 'formerror', text: `It couldn't be shown: ${(e && e.message) || e}` })); });
}
function apRefreshPart(k) {
  const a = apps.find(x => x.name === apName), box = document.querySelector(`#apsec-${k} .apsecbody`);
  if (a && box && box.dataset.read) apLoadPart(a, apSeq, box, k);
}
async function apRenderPart(a, seq, body, tab) {
  if (tab === 'overview') { const box = el('div', { class: 'apppanel apoverview' }); body.replaceChildren(box); await fillPanel(a, box); return; }
  // Versions (2.80.45): where its release stands (the former Rollout) on top, then its versions in Intune.
  if (tab === 'rollout') tab = 'versions';
  if (tab === 'versions' && !body._vlist) {
    const ro = el('div', { class: 'vrollout' }), vl = el('div', { class: 'vlist' }); vl._vlist = true;
    body.replaceChildren(ro, vl);
    await Promise.all([panelRollout(a, ro), apRenderPart(a, seq, vl, 'versions')]); return;
  }
  if (tab === 'devices') {
    if (!a.hasAppId) { body.replaceChildren(el('div', { class: 'empty' }, el('h2', { text: 'Not in Intune yet' }), el('p', { text: 'Once it is sent, every device that gets it shows here - installed, failed (with the error explained), pending.' }), el('button', { class: 'btn primary', text: 'Prepare deployment...', onclick: () => makeReady([a.name]) }))); return; }
    const r = await api('/api/install-status', { name: a.name, fresh: apFresh });
    if (seq !== apSeq) return;
    if (!r.ok) { body.replaceChildren(el('p', { class: 'formerror', text: r.error })); return; }
    const filter = el('input', { type: 'search', class: 'apfilter', placeholder: 'Filter by device, user or state', 'aria-label': 'Filter the devices', autocomplete: 'off' });
    const tbody = el('tbody');
    // Failed first, then pending, then the rest by name (2.49.1) - and a chip per state with its count.
    const kindOf = x => /fail|error/i.test(x.state) ? 'failed' : /pend|wait|progress/i.test(x.state) ? 'pending' : /^installed/i.test(x.state) ? 'installed' : 'other';
    const rank = { failed: 0, pending: 1, other: 2, installed: 3 };
    r.rows.sort((p, q) => rank[kindOf(p)] - rank[kindOf(q)] || String(p.device || '').localeCompare(String(q.device || '')));
    let only = '', limit = 100, way = '';
    const startFailed = apStartFailed; apStartFailed = false;
    const counts = { failed: 0, pending: 0, installed: 0, other: 0 }; for (const x of r.rows) counts[kindOf(x)]++;
    if (startFailed && counts.failed) only = 'failed';
    const chips = el('div', { class: 'apchips', role: 'group', 'aria-label': 'Show devices by state' }, ...[['', 'All', r.rows.length], ['failed', 'Failed', counts.failed], ['pending', 'Pending', counts.pending], ['installed', 'Installed', counts.installed], ['other', 'Other', counts.other]]
      .filter(([k, , n]) => !k || n).map(([k, t, n]) => { const b = el('button', { type: 'button', class: 'chip', 'aria-pressed': String(k === only), text: `${t} ${n}`, onclick: () => { only = k; limit = 100; for (const c of chips.children) c.setAttribute('aria-pressed', String(c === b)); draw(); } }); return b; }));
    // 2.79.4: a dependency - its PCs with the app that needs it, or by its own groups.
    const nb = r.neededBy || [];
    const nDep = r.rows.filter(x => (x.withApps || []).length).length;
    // 2.80.84: the app it came with in a column of its own - only when a device has one (it stays while the list is filtered).
    const heads = ['Device', ...(nDep ? ['Came with'] : []), 'State', 'User', 'Error', 'Version', 'Reported', 'Last sync'];
    // Only both ways (groups of its own as well) - a dependency with no group came only with the app.
    const wayChips = nb.length && ownGets(a).length ? el('div', { class: 'apchips', role: 'group', 'aria-label': 'Show devices by how it came' }, ...[['', 'Any way'], ['dep', `With ${nb.join(', ')} ${nDep}`], ['group', `By its groups ${r.rows.length - nDep}`]]
      .map(([k, t]) => { const b = el('button', { type: 'button', class: 'chip', 'aria-pressed': String(k === way), text: t, onclick: () => { way = k; limit = 100; for (const c of b.parentElement.children) c.setAttribute('aria-pressed', String(c === b)); draw(); } }); return b; })) : '';
    // 2.80.67: the errors the box explains - their rows show the code only.
    const boxed = new Set((r.topErrors || []).map(e => String(e.hex || '').toLowerCase()));
    const draw = () => {
      const q = filter.value.trim().toLowerCase();
      // 2.79.4: a dependency's PCs by the way it came - with an app that needs it, or by its own groups.
      const viaOk = x => !way || (way === 'dep' ? (x.withApps || []).length > 0 : !(x.withApps || []).length);
      const all = r.rows.filter(x => (!only || kindOf(x) === only) && viaOk(x) && (!q || [x.device, x.user, x.state, x.error, ...(x.withApps || [])].join(' ').toLowerCase().includes(q)));
      // The first 100 (2.50.0) - a large tenant's thousands of rows would make the page slow; the rest one click away.
      const rows = all.slice(0, limit);
      more.hidden = all.length <= limit; more.textContent = `Show all ${all.length} devices`;
      tbody.replaceChildren(...(rows.length ? rows.map(x => { const cls = stateClass(x.state, x.waiting);
        // A failed one (2.67.0): Sync beside it - the device checks in and reports now. 2.80.17: a failed install isn't tried
        // again by it - Intune waits 24 hours after a failure (Try again on all devices skips that).
        // Asked once, said so while the list is redrawn (sweep 2.72.0: a filter keystroke brought Sync back).
        const asked = apSynced.has(x.deviceId);
        const sync = kindOf(x) === 'failed' && x.deviceId ? el('button', { type: 'button', class: 'btn small apsync', text: asked ? 'Asked' : 'Sync', disabled: asked || null, 'aria-label': `Sync ${x.device || 'this device'}`, title: `Ask ${x.device || 'this device'} to check in with Intune and report its state now - a failed install is tried again once Intune's 24-hour wait since the failure is over (or right away if the app changed: Try again on all devices)`,
          onclick: async e => { const btn = e.currentTarget; btn.disabled = true; const s = await api('/api/device-sync', { id: x.deviceId, name: x.device || '' }); if (s.ok) apSynced.add(x.deviceId);
            toast(s.ok ? `${x.device || 'The device'} asked to check in now - it reports its state within minutes. A failed install is tried again once Intune's 24-hour wait since the failure is over (Try again on all devices skips it).` : s.error, !s.ok); btn.textContent = s.ok ? 'Asked' : 'Sync'; btn.disabled = s.ok; } }) : '';
        const withTag = (x.withApps || []).length ? el('span', { class: 'pill info withapp', text: x.withApps.join(', '), title: `This PC has ${x.withApps.join(', ')}, which ${x.withApps.length === 1 ? 'needs' : 'need'} it - it most likely came with ${x.withApps.length === 1 ? 'that app' : 'them'} (Intune reports no reason per device)` }) : '';
        return el('tr', {}, el('td', { class: 'wrapany' }, x.device ? deviceLink(x.device) : '-'), ...(nDep ? [el('td', {}, withTag)] : []), el('td', {}, el('span', { class: 'pill fixw ' + cls, text: x.state, title: apDetail(x.detail) || null }), sync, isStuck(x, a) ? el('button', { type: 'button', class: 'btn small stuckbtn', text: 'Stuck?...', title: `${x.device || 'This device'} checked in after its last state here and it didn't change - Intune's agent there may keep a broken state (a sync doesn't change it). Restart the PC; if it stays, run the reset script there - click to copy it.`, onclick: () => copyResetScript(a) })
          // 2.80.36: a failed one - tried again on that PC now, not in 24 hours (the same reset, copied).
          : /fail|error/i.test(String(x.state || '')) && a.appId ? el('button', { type: 'button', class: 'btn small retryhere', text: 'Retry now...', title: `Intune tries a failed install again only after 24 hours. A temporary platform script clears its state on ${x.device || 'the PC'} at its next check-in, and the agent tries again within minutes. Fix the cause first (the error says what it is).`, onclick: () => retryNow(a, x) }) : ''), el('td', { class: 'wrapany', text: x.user || '' }),
          // 2.80.67: an error the box above explains - its code only (the meaning on hover); others with their meaning.
          el('td', { class: 'errcol' }, x.error ? el('span', { class: 'mono', text: x.error, title: [x.meaning, x.fix].filter(Boolean).join('\n\n') || null }) : '', x.meaning && !boxed.has(String(x.error || '').split(' ')[0].toLowerCase()) ? el('span', { class: 'why', text: x.meaning, title: [x.meaning, x.fix].filter(Boolean).join('\n\n') }) : ''), el('td', { class: 'mono', text: x.version || '' }), el('td', { class: 'nowrap' }, el('div', { class: 'whenline' }, x.lastSeen ? fmtWhen(x.lastSeen) : '', staleMark(x.state, x.lastSeen))),
          // 2.80.7: its last sync with Intune - after Sync now (and Refresh), whether it checked in yet.
          el('td', { class: 'nowrap', title: x.lastSync ? 'When the device last checked in with Intune' : 'Not read for this device' }, x.lastSync ? fmtWhen(x.lastSync) : '')); })
        : [el('tr', {}, el('td', { colspan: heads.length, class: 'muted', text: r.rows.length ? 'No device matches the filter.' : 'No device reported it yet, and none of its groups has members - nobody gets it.' }))]));
    };
    const more = el('button', { type: 'button', class: 'btn small', hidden: true, onclick: () => { limit = Infinity; draw(); } });
    filter.addEventListener('input', () => { limit = 100; draw(); }); draw();
    // Refresh (2.80.7): Intune's report read again now - waiting for a sync, F5 was the only way.
    const refresh = el('button', { type: 'button', class: 'btn small', text: 'Refresh', title: 'Read the install status from Intune again now (not the copy of the last minutes) - after a sync, devices report within minutes', onclick: async e => {
      e.currentTarget.disabled = true; apFresh = true;
      // In the side panel (sweep 2.80.38): its own Devices tab read again - not the app page's parts.
      if (!body.closest('#apBody')) { try { await apRenderPart(a, apSeq, body, 'devices'); } finally { apFresh = false; } return; }
      try { await Promise.all(['devices', 'overview'].map(k => { const b = document.querySelector(`#apsec-${k} .apsecbody`); return b && b.dataset.read ? apLoadPart(a, apSeq, b, k) : null; })); } finally { apFresh = false; }
    } });
    // Try again on all devices (2.80.20) - beside Refresh, for any app with a package in Intune.
    const retryAll = canRetryApp(a) ? el('button', { type: 'button', class: 'btn small', text: 'Try again on all devices...', title: "Its package uploaded again: devices where it failed or got stuck (waiting for a report) try it at their next check-in, without Intune's 24-hour wait after a failure. Devices that have it only check it again.", onclick: () => retryApp(a, '') }) : '';
    // 2.80.67: one box for what needs attention - a line per cause (the errors, the devices that look stuck), "How to fix"
    // folded, one script (the retry and the reset are one), Try again on all. The summary is the chips' tooltip.
    const nStuck = r.rows.filter(x => isStuck(x, a)).length, errs = r.topErrors || [];
    const nNeed = new Set(r.rows.filter(x => kindOf(x) === 'failed' || isStuck(x, a)).map(x => x.device || x.deviceId)).size;
    chips.title = statusSummaryText(r);
    const fixes = errs.filter(e => e.fix);
    const box = errs.length || nStuck ? [el('div', { class: 'errsum apattn' },
      el('h3', { text: `${nWord(Math.max(nNeed, 1), 'device')} need${Math.max(nNeed, 1) === 1 ? 's' : ''} attention` }),
      ...errs.map(e => el('div', { class: 'apline' }, el('span', { class: 'aplt' }, el('strong', { text: `${e.count} × ` }), el('span', { class: 'mono', text: e.hex }), ` ${apShortMeaning(e.meaning)}`), ...errFixes(a, e).filter(b => !/try again on all/i.test(b.textContent)))),
      nStuck ? el('div', { class: 'apline' }, el('span', { class: 'aplt' }, el('strong', { text: `${nWord(nStuck, 'device')} ` }), 'no progress for over a day - restart it first.')) : '',
      fixes.length || nStuck ? el('details', { class: 'apfix' }, el('summary', { text: 'How to fix' }), ...fixes.map(e => el('p', {}, el('span', { class: 'mono', text: e.hex }), ` ${e.meaning || ''} `, el('span', { class: 'muted', text: e.fix }))),
        nStuck ? el('p', { text: `No progress for over a day: Intune's agent there keeps a broken state - a sync or Try again doesn't change that. Restart the PC first; if it stays, run the fix script on it (as administrator).` }) : '') : '',
      el('div', { class: 'apline apfoot2' }, el('span', { class: 'aplt muted' }, 'Intune tries again by itself after 24 hours.'),
        a.appId ? el('button', { type: 'button', class: 'btn small errfix', text: 'Copy fix script', title: 'Run it on the PC in PowerShell as administrator - the agent tries the apps again within minutes (and a stuck one starts over)', onclick: () => copyResetScript(a) }) : '',
        retryAll ? (retryAll.classList.add('primary'), retryAll.textContent = 'Try again on all...', retryAll) : ''))] : [];
    body.replaceChildren(...box,
      el('div', { class: 'apfilterrow' }, chips, wayChips, filter, el('span', { class: 'spacer' }), box.length ? '' : retryAll, refresh), el('div', { class: 'tablewrap' }, el('table', { class: 'plan apdevs' }, el('thead', {}, el('tr', {}, ...heads.map(h => el('th', { class: h === 'Error' ? 'errcol' : null, text: h })))), tbody)), el('div', { class: 'actions' }, more));
    return;
  }
  if (tab === 'versions') {
    const g = await api('/api/app-get', { name: a.name });
    if (seq !== apSeq) return;
    const rel = (g.ok && g.app.releases) || [];
    const stateWord = { pilot: 'In pilot', current: 'Everyone', superseded: 'Superseded', rolledback: 'Rolled back', withdrawn: 'Withdrawn' };
    const inv = el('div', { class: 'apinv' }, el('p', { class: 'muted', text: 'Reading Intune\'s inventory of apps on devices...' }));
    body.replaceChildren(
      el('h3', { text: 'On devices (Intune\'s inventory)' }), inv,
      el('h3', { text: 'In Intune' }),
      rel.length ? el('div', { class: 'tablewrap' }, el('table', { class: 'plan' }, el('thead', {}, el('tr', {}, el('th', { text: 'Version' }), el('th', { text: 'State' }), el('th', { text: 'Since' }))),
        el('tbody', {}, ...[...rel].reverse().map(x => el('tr', {}, el('td', { class: 'mono', text: x.version }), el('td', {}, el('span', { class: 'pill ' + (x.state === 'pilot' ? 'warn' : x.state === 'current' ? 'ok' : 'muted'), text: stateWord[x.state] || x.state })), el('td', { text: x.at ? fmtWhen(x.at) : '' }))))))
        : el('p', { class: 'muted small', text: a.managed ? 'No release made from here yet.' : 'Releases are for apps with managed updates - this one is updated by sending it again.' }));
    await apInventory(a, inv, seq);
    return;
  }
  if (tab === 'settings') {
    // How it installs and who gets it (2.51.2) - the editor's main settings at a glance; each pencil opens the editor there.
    const g = await api('/api/app-get', { name: a.name });
    if (seq !== apSeq) return;
    if (!g.ok) { body.replaceChildren(el('p', { class: 'formerror', text: g.error })); return; }
    const x = g.app, m = x.metadata || {}, d = x.deploy || {};
    const det = d.detection || {}, store = x.wingetId && isStoreId(x.wingetId);
    // In the words the Overview and the editor use (2.52.0) - not raw keys and codes.
    const detText = { Script: 'Script', Msi: `MSI product code ${det.productCode || ''}`, File: `File ${[det.path, det.name].filter(Boolean).join('\\')}`, Registry: `Registry ${det.keyPath || ''}${det.valueName ? ' > ' + det.valueName : ''}` }[det.type]
      || (store ? 'The Store\'s own' : x.wingetId ? 'installed when winget lists it' : x.office ? 'Microsoft 365 Apps\' own' : 'None yet');
    const codeWord = { success: 'Success', softReboot: 'Success - restart later', hardReboot: 'Success - restart now', retry: 'Retry', failed: 'Failed' };
    const osLabel = k => ((prefs && prefs.minOsChoices) || []).find(o => o.value === k)?.label || k;
    const src = store ? `Microsoft Store: ${x.wingetId}` : x.wingetId ? `winget: ${x.wingetId}` : x.office ? 'Microsoft 365 Apps' : 'Custom installer (Packages folder)';
    const made = store ? 'made by Intune (Store app)' : 'made when it is sent';
    // 2.80.58: in plain words, five rows - a Winget app's generated commands (long PowerShell lines) say what they do; an
    // own command shows as it is. Every detail is in the editor (the pencil) and in the row's tooltip.
    const winCmd = c => !!(x.wingetId && !store && /winget|DesktopAppInstaller/i.test(c || '') && (c || '').includes(x.wingetId));
    const cmdText = (c, verb) => !c ? (x.wingetId ? `winget ${verb} - ${made}` : '-') : winCmd(c) ? `winget ${verb} - made from its Winget ID` : c;
    const codes = (d.returnCodes || []).map(r => `${r.returnCode} ${codeWord[r.type] || r.type}`);
    const ver = [m.appVersion ? (a.managed ? `pinned ${m.appVersion}` : m.appVersion) : (x.wingetId && !store ? 'newest' : ''), store ? 'the Store updates it' : a.managed ? 'managed updates' : 'updates not managed'].filter(Boolean).join(' - ');
    const rows = [
      ['Installs', [src, ver, `for ${(d.installContext || 'System') === 'User' ? 'the signed-in user (User)' : 'the device (System)'}`].filter(Boolean).join(' · '), 'src'],
      ['Commands', `${cmdText(m.installCommand, 'install')} · ${cmdText(m.uninstallCommand, 'uninstall').replace(/^winget uninstall - made from its Winget ID$/, 'uninstall the same way')}`, 'install', !winCmd(m.installCommand) && !!m.installCommand,
        [m.installCommand, m.uninstallCommand].filter(Boolean).join('\n\n')],
      ['Detection rule', detText, 'detection'],
      ['Requirements', [[(d.architecture || []).join(', '), d.minOSKey ? osLabel(d.minOSKey) : ''].filter(Boolean).join(' - ') || 'none', codes.length ? nWord(codes.length, 'return code') : 'Intune\'s return codes'].join(' · '), 'requirements', false, codes.join(', ')],
      ['Dependencies', (d.dependencies || []).join(', ') || 'none', 'dependencies'],
    ];
    // 2.80.67: the commands only when they are its own - winget's are made from its Winget ID (said in Installs).
    if (x.wingetId && !store && (!m.installCommand || winCmd(m.installCommand)) && (!m.uninstallCommand || winCmd(m.uninstallCommand))) rows.splice(1, 1);
    const facts = el('div', { class: 'apfacts' }, ...rows.map(([k, v, at, mono, tip]) => el('div', { class: 'apfact' },
      el('span', { class: 'k muted', text: k }), el('span', { class: 'v' + (mono ? ' mono' : ''), text: v, title: tip || v }),
      stepButton({ label: `Edit ${k.toLowerCase()}`, title: 'Opens the editor here', icon: 'edit', run: () => editAt(a.name, at) }))));
    // 2.80.83: its uninstall password (Remove Cortex XDR) - part of its package, so here with how it installs; typed in the row.
    if (g.uninstallPassword && g.uninstallPassword.needs) facts.children[0].after(el('div', { class: 'apfact appw' }, el('span', { class: 'k muted', text: 'Uninstall password' }), ...pwStep(a, g.uninstallPassword)));
    // 2.80.83: where it is in Intune (was a line under the Overview's tiles) - its App ID with Copy and Open in Intune.
    if (a.hasAppId && a.appId) {
      const ic = (icon, label, run) => { const b = el('button', { type: 'button', class: 'btn small ghost iconbtn', 'aria-label': label, title: label, onclick: run }); b.innerHTML = `<svg viewBox="0 0 24 24" width="15" height="15" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${stepIcons[icon]}</svg>`; return b; };
      const sent = typeof sentParts === 'function' ? sentParts(a).map(([k, v]) => `${k} ${fmtWhen(v)}`).join(' - ') : '';
      facts.append(el('div', { class: 'apfact apintune' }, el('span', { class: 'k muted', text: 'In Intune' }),
        el('span', { class: 'v', title: sent ? `Sent to Intune: ${sent}` : '' }, `${a.type || 'yes'} `, el('code', { class: 'appid', text: a.appId, title: 'The Intune App ID' })),
        el('span', { class: 'idacts' }, ic('copy', 'Copy the App ID', async () => { try { await navigator.clipboard.writeText(a.appId); toast('App ID copied.'); } catch (e) { toast('Could not copy - select the ID and copy it by hand.', true); } }),
          ic('external', "Open in Intune - this app's page in the Intune admin center", async () => { const r = await api('/api/open', { target: 'intune-app', name: a.name }); if (!r.ok) toast(r.error, true); }))));
    }
    body.replaceChildren(facts);
    return;
  }
  if (tab === 'activity') {
    // Who changed what, and what was sent to Intune and when (2.49.1) - the app's own history, newest first.
    const r = await api('/api/app-history', { name: a.name });
    if (seq !== apSeq) return;
    if (!r.ok) { body.replaceChildren(el('p', { class: 'formerror', text: r.error })); return; }
    // Catalog or Intune only (2.50.0), and Undo in the row for a catalog change that can still be undone.
    const entries = r.entries || [];
    let only = '', alimit = 25;
    const amore = el('button', { type: 'button', class: 'btn small', hidden: true, onclick: () => { alimit = Infinity; draw(); } });
    const tbody = el('tbody'), table = el('div', { class: 'tablewrap' }, el('table', { class: 'plan apact' }, el('thead', {}, el('tr', {}, ...['When', 'Who / where', 'What'].map(h => el('th', { text: h })), el('th', {}, el('span', { class: 'sr', text: 'Undo' })))), tbody));
    const none = el('p', { class: 'muted', text: 'Nothing recorded yet.' });
    const undo = e => el('button', { type: 'button', class: 'btn small ghost', text: 'Undo', title: 'Put the fields this change changed back - only those not changed again since', onclick: async () => {
      if (!(await ask(`Undo this change to ${a.name}?\n\n${(e.changes || []).filter(c => c.revertable).map(c => `${histField(c.field)}: back to ${c.before || '(empty)'}`).join('\n')}\n\nOnly the catalog changes - Send to Intune sends it there.`, { ok: 'Undo' }))) return;
      const x = await api('/api/history-undo', { name: a.name, id: e.id });
      if (!x.ok) { toast(x.error, true); return; }
      // The catalog differs from Intune now (2.50.0): sending it is one click in the toast.
      const now = apps.find(z => z.name === a.name) || a;
      toast(`Undone: ${x.undone.map(histField).join(', ')}${x.skipped.length ? ` - left alone: ${x.skipped.join('; ')}` : ''}`, false, now.hasAppId ? [{ label: 'Send to Intune', run: () => openDeploy([a.name]) }] : []);
      await loadApps(); apRefreshPart('activity'); apRefreshPart('overview');
    } });
    const draw = () => {
      const hit = entries.filter(e => !only || (only === 'intune') === (e.kind === 'intune')), rows = hit.slice(0, alimit);
      amore.hidden = hit.length <= alimit; amore.textContent = `Show all ${hit.length}`;
      tbody.replaceChildren(...rows.map(e => el('tr', {}, el('td', { class: 'nowrap', text: fmtWhen(e.at) }), el('td', { text: e.source || '' }),
        el('td', {}, pline(e.kind === 'intune' ? el('span', { class: 'pill info fixw', text: 'Intune' }) : el('span', { class: 'pill muted fixw', text: 'Catalog' }),
          e.text || [...new Set((e.changes || []).map(c => histField(c.field)))].slice(0, 5).join(', ') || 'Changed')),
        el('td', { class: 'nowrap' }, e.canUndo ? undo(e) : ''))));
      if (!rows.length) tbody.replaceChildren(el('tr', {}, el('td', { colspan: 4, class: 'muted', text: 'Nothing of this kind recorded yet.' })));
    };
    const n = { '': entries.length, catalog: entries.filter(e => e.kind !== 'intune').length, intune: entries.filter(e => e.kind === 'intune').length };
    const chips = el('div', { class: 'apchips', role: 'group', 'aria-label': 'Show changes by kind' }, ...[['', 'All'], ['catalog', 'Catalog'], ['intune', 'Intune']].map(([k, t]) => {
      const b = el('button', { type: 'button', class: 'chip', 'aria-pressed': String(k === only), text: `${t} ${n[k]}`, onclick: () => { only = k; alimit = 25; for (const c of chips.children) c.setAttribute('aria-pressed', String(c === b)); draw(); } }); return b; }));
    draw();
    body.replaceChildren(...(entries.length ? [el('div', { class: 'apfilterrow' }, chips), table] : [none]),
      el('div', { class: 'actions' }, amore, el('button', { class: 'btn', text: 'History and restore...', title: 'Every change field by field - compare an earlier version, undo a change or put it back (the editor\'s History)', onclick: async () => { await openEditor(a.name); $('btnAppHistory').click(); } }),
        el('span', { class: 'muted small', text: 'earlier saved versions are there too' })));
    return;
  }
  if (tab === 'test') {
    const sg = await api('/api/standard-groups', { apps: [a.name] });
    if (seq !== apSeq) return;
    const group = sg.ok ? sg.apps[0].testFor : '';
    const assigned = (a.requiredFor || []).some(x => x.toLowerCase() === group.toLowerCase());
    // 2.80.67: one line - the whole of it in the tooltip.
    const head = [el('p', { title: `Through Intune, exactly as everyone will get it: the PC goes into ${group || 'its test group'}, which becomes a Required group of the app, and Intune installs it there at the next check-in.` }, 'Test on one PC first - it goes into ', el('span', { class: 'gchip', text: group || 'its test group' }), '.'),
      el('div', { class: 'actions' }, el('button', { class: 'btn primary', text: 'Test on a device...', disabled: (a.msHint && !a.wingetId) || null, title: a.msHint && !a.wingetId ? "Microsoft's own app in Intune - test it through its groups there." : '', onclick: () => testOnDevice(a.name) }),
        assigned ? el('button', { class: 'btn', text: 'End the test...', title: `Take ${group} off the app - the PCs in it keep what is installed`, onclick: async () => {
          if (!(await ask(`End the test of ${a.name}?\n\n${group} is taken off its Required groups${a.hasAppId ? ' and its groups are sent to Intune' : ''}. The PCs in it keep what was installed; the group stays in Entra ID.`, { ok: 'End the test' }))) return;
          const x = await api('/api/batch-groups', { mode: 'remove', names: [a.name], roles: { requiredFor: [group] } });
          if (!x.ok) { toast(x.error, true); return; }
          if (a.hasAppId) sendGroupsNow([a.name]);
          await loadApps(); toast(`The test of ${a.name} is ended.`);
        } }) : '')];
    if (!assigned || !group) { body.replaceChildren(...head, el('p', { class: 'muted small', text: 'No test running.' })); return; }
    const [gd, st] = await Promise.all([api('/api/group-get', { name: group }), a.hasAppId ? api('/api/install-status', { name: a.name, fresh: apFresh }) : Promise.resolve({ ok: false })]);
    if (seq !== apSeq) return;
    const members = gd.ok && gd.found ? gd.members.filter(m => m.type === 'Device') : [];
    const byDev = new Map((st.ok ? st.rows : []).map(x => [String(x.device || '').toLowerCase(), x]));
    body.replaceChildren(...head, el('h3', { text: `PCs in ${group}` }),
      members.length ? el('div', { class: 'tablewrap' }, el('table', { class: 'plan' }, el('thead', {}, el('tr', {}, el('th', { text: 'Device' }), el('th', { text: 'State' }), el('th', { text: 'Error' }), el('th', { text: 'Reported' }))),
        el('tbody', {}, ...members.map(m => { const x = byDev.get(String(m.name).toLowerCase()); const s = x ? x.state : (a.hasAppId ? 'Waiting for report' : 'Not sent yet');
          const cls = stateClass(s, !x);
          return el('tr', {}, el('td', {}, deviceLink(m.name)), el('td', {}, el('span', { class: 'pill ' + cls, text: s })), el('td', {}, x && x.error ? el('span', { class: 'mono', text: x.error }) : '', x && x.meaning ? el('span', { class: 'why', text: x.meaning, title: x.fix || '' }) : ''), el('td', { text: x && x.lastSeen ? fmtWhen(x.lastSeen) : '' })); }))))
        : el('p', { class: 'muted', text: gd.ok ? (gd.found ? `No PC in ${group} yet.` : gd.pending ? `${group} was just made - Entra ID is still taking it in. Look again in a minute.` : `${group} isn't in Entra ID yet.`) : `Its members couldn't be read: ${gd.error}` }));
  }
}
// The bar marks the part in view - after a jump and while scrolling.
function apMark(tab) { for (const b of document.querySelectorAll('.aptab')) { if (b.dataset.tab === tab) b.setAttribute('aria-current', 'location'); else b.removeAttribute('aria-current'); } }
let apMarkTimer = 0, apQuietUntil = 0;
// Read from Intune again, past the server's one-minute cache (2.51.2) - on a reload of the page, not on every visit.
let apFresh = false, appReloadAsked = false, apStartFailed = false;
// Install errors that mean the detection rule doesn't match (2.54.0) - by code, not by words in the explanation.
const detectionErrors = new Set(['0x87D1041C']);
// 2.64.0: each kind of failure with the fix that fits it, one click away - grouped by error in "Why installs fail".
const hashErrors = new Set(['0x8A150011', '0x80070011']);   // winget: the vendor's file changed, its manifest not yet
const versionGoneErrors = new Set(['0x8A150017', '0x80070017', '0x8A150014']);   // winget has no manifest / package for the pinned version
const passingErrors = new Set(['0x87D30065', '0x87D30067', '0x80070652', '0x87D1B001', '0x80070BC2', '0x80072EE2', '0x80072EFD', '0x87D300C9', '0x8A15000F', '0x8A150008']);   // a download cut off, another install, a restart pending - tried again at check-in
// Try again on all devices (2.80.17; 2.80.20: for any app with a package in Intune, from its Devices part too; 2.80.25: one name): its package uploaded
// again (a winget app: the shared one) - Intune counts the app as changed, so devices where it failed or got stuck try it
// at their next check-in, not 24 hours after the failure; those that have it only check it. With -hex (one error of "Why
// installs fail"), the devices that failed with it are asked to check in now.
function canRetryApp(a) { return !!(a && a.hasAppId && !a.office && !(a.wingetId && isStoreId(a.wingetId)) && !(a.msHint && !a.wingetId)); }
async function retryApp(a, hex) {
  const who = hex ? `the devices where it failed or got stuck - those that failed with ${hex} asked to check in now` : 'the devices where it failed or got stuck (waiting for a report)';
  if (!(await ask(`Try ${a.name} again on ${who} - now, not 24 hours after a failure? Its package is uploaded again (the same version and settings): Intune counts the app as changed, so those devices install it at their next check-in${hex ? ' - they are asked to check in now' : ' (Sync on a device makes that now)'}. Devices that have it only check it again. It doesn't reach PCs that get it only as another app's dependency.`, { ok: 'Try again' }))) return;
  const steps = [{ label: 'Upload its package again', run: async ctx => { const r = await ctx.job('/api/package-retry', { name: a.name }, `Uploading ${a.name}'s package again...`); return r.ok ? { ok: true, text: 'Uploaded' } : { ok: false, error: (r.result && r.result.error) || r.error || "It wasn't uploaded - the log says why." }; } }];
  if (hex) steps.push({ label: 'Ask the devices to check in', keepGoing: true, run: async () => { const r = await api('/api/sync-failed', { name: a.name, error: hex }); return r.ok ? { ok: true, text: nWord(r.synced, 'device') } : { ok: false, error: `${r.error} - they try it at their next check-in by themselves (within about 8 hours).` }; } });
  runFlow(`Try again on all devices: ${a.name}`, steps, { done: () => loadApps() });
}
function errFixes(a, e) {
  const hex = String(e.hex || '').toUpperCase().replace('0X', '0x'), out = [];
  const b = (text, title, run) => el('button', { type: 'button', class: 'btn small errfix', text, title, onclick: run });
  if (detectionErrors.has(hex)) out.push(b('Edit detection rule', 'Open the editor at its detection rule', () => editAt(a.name, 'detection')));
  if (versionGoneErrors.has(hex)) out.push(a.managed
    ? b('Release newest...', "winget no longer has the pinned version - release winget's newest on the fast track (pilot for a few hours, then everyone)", () => openRelease(a.name, { fast: true }))
    : b('Change version...', 'winget no longer has this version - set another one (or "newest - not pinned") and send its settings', () => editAt(a.name, 'updates')));
  // 2.65.3: not detected after installing a package of its own - often Intune's package older than its detection rule (new
  // scripts or a new detection sent without the package): built and put under the app, the same version.
  if (detectionErrors.has(hex) && !a.wingetId && !a.office && !a.msHint && a.hasAppId) out.push(b('Build and replace package', `Intune's package may be older than ${a.name}'s detection rule (its detection sent without the package) - build it from its folder and put it under the app in Intune, then the devices install it again`, () => runFlow(`Build and replace package: ${a.name}`, [
    { label: 'Build package', run: async ctx => { const r = await ctx.job('/api/package-start', { names: [a.name] }, `Building ${a.name}'s package...`); return r.ok ? { ok: true, text: 'Built' } : { ok: false, error: (r.result && r.result.error) || "It didn't build - the log says why." }; } },
    flowSendStep('package', [a.name])], { done: () => loadApps() })));
  // 2.65.3: winget's "installer hash mismatch" - passes once winget's manifest catches up; Chrome has a download app.
  if (hashErrors.has(hex) && a.wingetId === 'Google.Chrome') out.push(b("Use Google's Chrome...", "Google replaces Chrome's MSI at the same address before winget's manifest follows - Google Chrome from the recommended apps is downloaded from Google itself", () => { if (openAdd('list')) { const s = $('btnAlStarter'); if (s) s.click(); } }));
  if (passingErrors.has(hex) || versionGoneErrors.has(hex) || hashErrors.has(hex)) out.push(b('Sync the devices', 'Ask the devices that failed with this error to check in with Intune and report now - they try the install again once Intune\'s 24-hour wait since the failure is over (Try again on all devices skips it). Needs DeviceManagementManagedDevices.PrivilegedOperations.All', async ev => {
    const btn = ev.currentTarget; btn.disabled = true;
    try { const r = await api('/api/sync-failed', { name: a.name, error: e.hex }); toast(r.ok ? `${nWord(r.synced, 'device')} asked to check in now${r.failed ? ` (${r.failed} couldn't be asked)` : ''} - they report within minutes; the install is tried again once Intune's 24-hour wait since the failure is over.` : r.error, !r.ok); }
    finally { btn.disabled = false; }
  }));
  // 2.80.17: tried again now, not 24 hours after the failure - its package (a winget app: the shared one) uploaded again: Intune counts the app as
  // changed, and the devices that failed try it at their next check-in (asked now); those that have it only check it.
  // Not where the package build above does the same, nor for apps without a package of this catalog's.
  const ownPkg = detectionErrors.has(hex) && !a.wingetId && !a.office && !a.msHint && a.hasAppId;
  // One name for both (2.80.25): the same as beside Refresh - here it also asks the devices that failed with this error to check in.
  if (!ownPkg && canRetryApp(a)) out.push(b('Try again on all devices...', `Intune waits 24 hours after a failed install before it tries again (a Sync doesn't change that). Its package uploaded again makes the app changed in Intune - every device checks it at its next check-in, and the ones that failed with ${e.hex} are asked to check in now`, () => retryApp(a, e.hex)));
  return out;
}   // a jump's own scrolling doesn't re-mark the bar
$('apBody').addEventListener('scroll', () => {
  clearTimeout(apMarkTimer);
  // 2.80.83: tabs show one part - nothing to follow while scrolling.
  if (document.querySelectorAll('#apBody > .apsec:not([hidden])').length < 2) return;
  if (Date.now() < apQuietUntil) return;
  apMarkTimer = setTimeout(() => {
    const body = $('apBody'), top = body.getBoundingClientRect().top + 40;
    let cur = apParts[0][0];
    for (const [k] of apParts) { const s = $('apsec-' + k); if (s && s.getBoundingClientRect().top <= top) cur = k; }
    // At the end the last parts can't reach the top: the one jumped to stays marked while it is in view.
    if (body.scrollTop + body.clientHeight >= body.scrollHeight - 4) { const inView = [...body.querySelectorAll('.apsec')].filter(s => s.getBoundingClientRect().top < body.getBoundingClientRect().bottom).map(s => s.id.replace('apsec-', '')); cur = inView.includes(apTab) ? apTab : inView.pop() || cur; }
    if (cur !== apTab) { apTab = cur; apMark(cur); if (history.state && history.state.view === 'app') history.replaceState({ ...history.state, tab: cur }, ''); }
  }, 80);
}, { passive: true });
// The editor opened at one of its settings (2.51.2) - from the app page's Settings.
const editTargets = { src: '#appForm .srcpick', updates: '#aUpdHead', install: '#mInstallCommand', context: '#xContext', detection: '#xType', returncodes: '#xCodes', requirements: '#xMinOs', dependencies: '#xDeps', assign: '#aAssignHead' };
// 2.80.39: on an app's page the editor fills the page - editing is part of the page, not a box over it; closed, the
// page is there again, and the editor opened from anywhere else is its usual size.
async function editOnPage(name) {
  await openEditor(name);
  const d = $('dlgApp');
  if (!$('viewApp').hidden && d.open && !d.classList.contains('maxed')) { wcMax(d, true); d.dataset.pageMax = '1'; }
}
$('dlgApp').addEventListener('close', () => { const d = $('dlgApp'); if (d.dataset.pageMax && !d.classList.contains('minimized')) { delete d.dataset.pageMax; wcMax(d, false); } });
async function editAt(name, at) {
  await editOnPage(name);
  // After the editor's own first focus (its name field) - else that took the focus back.
  await new Promise(r => setTimeout(r, 200));
  const t = document.querySelector(editTargets[at] || '#aName'); if (!t) return;
  // On the editor's tab that holds it (2.52.0: every pencil opened the first tab).
  if (typeof edPageFor === 'function') edPageFor(t);
  const sec = t.closest('details'); if (sec) sec.open = true;
  // Not shown for this kind of app (a winget app's commands are blocks): its part of the editor instead.
  const at2 = t.offsetParent ? t : (t.closest('section') || t.closest('details') || t);
  at2.scrollIntoView({ block: t.offsetParent ? 'center' : 'start' });
  if (t.offsetParent && /^(INPUT|SELECT|TEXTAREA)$/.test(t.tagName)) t.focus({ preventScroll: true });
}
function apJump(tab) {
  if (tab === 'rollout') tab = 'versions';   // a link from before 2.80.45
  apTab = tab; navPush({ view: 'app', app: apName, tab: apTab });
  apMark(tab);
  // 2.80.83: the tab's part alone - read the first time it is opened.
  for (const sec of document.querySelectorAll('#apBody > .apsec')) sec.hidden = sec.id !== 'apsec-' + tab;
  const box = document.querySelector(`#apsec-${tab} .apsecbody`), a = apps.find(x => x.name === apName);
  if (box && a && !box.dataset.read) apLoadPart(a, apSeq, box, tab);
  $('apBody').scrollTop = 0;
}
// 2.80.83: Test is a tab only while a test runs (or when asked for) - Test on a device... above starts one.
async function apTestTab(a, seq) {
  const t = $('aptab-test'); if (!t) return;
  t.hidden = apTab !== 'test';
  if (!t.hidden) return;
  const sg = await api('/api/standard-groups', { apps: [a.name] });
  if (seq !== apSeq || !sg.ok) return;
  const group = sg.apps[0].testFor;
  t.hidden = !(group && (a.requiredFor || []).some(x => x.toLowerCase() === group.toLowerCase()));
}
function appPageRefresh() {
  // Something being typed or picked on the page (a quick edit) isn't thrown away by a reload of the list.
  const f = document.activeElement; if (f && $('apBody').contains(f) && /^(INPUT|SELECT|TEXTAREA)$/.test(f.tagName)) return;
  if (!$('viewApp').hidden && apName) { if (!apps.some(a => a.name === apName)) { showView('apps'); return; } const a = apps.find(x => x.name === apName); apHead(a); // The parts already shown (2.52.0: Settings and Activity stayed as they were after an edit); Devices and Versions
    // read from Intune again only on a reload asked for (F5) - not after every save.
    const full = appReloadAsked; appReloadAsked = false; apFresh = full;
    for (const [k] of apParts) if (full || !['devices', 'versions'].includes(k)) apRefreshPart(k);
    // Where its release stands (top of Versions, 2.80.45) after every change - as the Rollout part was; the versions below on F5.
    if (!full) { const ro = document.querySelector('#apsec-versions .vrollout'); if (ro && ro.isConnected) panelRollout(a, ro); }
    setTimeout(() => { apFresh = false; }, 3000); } }
for (const b of document.querySelectorAll('.aptab')) b.addEventListener('click', () => { apJump(b.dataset.tab); });
function appPageBack() {
  // Opened from another page in this window: the browser's own step back restores it as it was (filter, scroll).
  if (apFrom && history.state && history.state.view === 'app' && history.state.n > 0) { history.back(); return; }
  const n = apName; showView('apps'); renderApps(); document.title = $('pageTitle').dataset.base || document.title.replace(/^.* - /, '');
  const row = document.querySelector(`#gridBody tr[data-name="${CSS.escape(n)}"] input.rowpick`); if (row) row.focus();
}
$('btnApBack').addEventListener('click', appPageBack);
// Windows language and region (2.51.0): another choice - its scripts are written again, then Send to Intune.
// 2.80.40: one Language button - its language changed, or another language app added (two buttons before).
async function apLangChange() {
  const a = apps.find(x => x.name === apName); if (!a) return;
  const r = await api('/api/package-list', { starter: true });
  if (!r.ok) { toast(r.error, true); return; }
  const pick = await pickOne({ title: `${a.name}: which language and region?`, text: 'The display language, formats, region and keyboard it sets on the PCs it is assigned to - for the welcome screen and new users. Its scripts are written again (the old ones go to Backups); Send to Intune then sends them.', placeholder: 'Search',
    source: q => (r.languagePresets || []).filter(p => !q || (p.label + ' ' + p.id).toLowerCase().includes(q.toLowerCase())).map(p => ({ value: p.id, label: p.label, sub: p.id === a.languagePreset ? 'chosen now' : p.id })) });
  if (!pick || pick.value === a.languagePreset) return;
  // Its scripts changed here (2.51.2): written again for the choice - said first, as Update scripts does.
  const d = await api('/api/starter-diff', { name: a.name });
  // Unknown choice (its lines were edited) counts as changed too.
  const changed = d.ok && (!a.languagePreset || d.files.some(f => !f.same));
  if (changed && !(await ask(`${a.name}'s scripts were changed here since they were written. For ${pick.label} they are written again - those changes are replaced (the old scripts go to Backups).`, { ok: 'Replace them' }))) return;
  const x = await api('/api/starter-language', { name: a.name, preset: pick.value });
  if (!x.ok) { toast(x.error, true); return; }
  await loadApps();
  toast(`${a.name}: ${pick.label} now.`, false, a.hasAppId ? [{ label: 'Send to Intune', run: () => openDeploy([a.name]) }] : []);
}
$('btnApLang').addEventListener('click', e => {
  e.stopPropagation();
  popMenu($('btnApLang'), [['Change its language...', 'The language and region this app sets on its PCs', apLangChange], ['Add another language...', 'A second language app - for another group of PCs', () => $('btnApLangAdd').click()]]);
});
// 2.80.17: another language for other PCs - its own app (one per language), added without groups: its editor opens for
// the device group, and the other language apps then exclude that group (Home says so while they don't).
$('btnApLangAdd').addEventListener('click', async () => {
  const a = apps.find(x => x.name === apName); if (!a) return;
  const r = await api('/api/package-list', { starter: true });
  if (!r.ok) { toast(r.error, true); return; }
  const have = new Set(apps.filter(x => x.languageApp).map(x => x.languagePreset));
  const pick = await pickOne({ title: 'Which language for other PCs?', text: 'Its own app, named after the language: assign it to the group of the PCs that get it, and exclude that group in the other language app - a PC in both keeps the language set first.', placeholder: 'Search',
    source: q => (r.languagePresets || []).filter(p => !have.has(p.id) && (!q || (p.label + ' ' + p.id).toLowerCase().includes(q.toLowerCase()))).map(p => ({ value: p.id, label: p.label, sub: p.id })) });
  if (!pick) return;
  const x = await api('/api/language-add', { preset: pick.value });
  if (!x.ok) { toast(x.error, true); return; }
  await loadApps();
  toast(`${x.name} added - choose its device group. Then exclude that group in ${(x.others || []).join(', ') || 'the other language app'}.`);
  openEditor(x.name);
});
// Escape on the page (no dialog or menu open): back to the list.
document.addEventListener('keydown', e => {
  if (e.key !== 'Escape' || $('viewApp').hidden || document.querySelector('dialog[open]') || !$('appMenu').hidden || e.defaultPrevented) return;
  // In a field with something typed (the Devices filter): Escape empties it, it doesn't leave the page.
  const t = e.target; if (t && /^(INPUT|TEXTAREA|SELECT)$/.test(t.tagName) && t.value) { if (t.type === 'search') { t.value = ''; t.dispatchEvent(new Event('input')); } return; }
  appPageBack();
});
$('btnApEdit').addEventListener('click', () => editOnPage(apName));
$('btnApTest').addEventListener('click', () => testOnDevice(apName));
$('btnApReady').addEventListener('click', () => makeReady([apName]));
$('btnApMore').addEventListener('click', e => { e.stopPropagation(); selected.clear(); selected.add(apName); const r = e.currentTarget.getBoundingClientRect(); openMenu(r.right, r.bottom + 4, true); });

// The bar between the apps list and the side panel (2.55.1): the panel's width, as the lists on Groups and Devices.
// The list keeps at least 560 px.


// ---------------------------------------------------------------- delivery: winget on the device, or as a package (2.58.0)
// Checked first (the server reads winget's manifest): one that can't go into a package says why and stays with winget.
let deliveryBusy = false;
// 2.75.0: winget can't install it for the whole device (its manifest gives no scope) - said under Delivery, with Send as
// package. Read after the panel is shown (winget's manifest, kept an hour); nothing when it's fine or already a package.
function scopeNote(a) {
  const box = el('div', { class: 'scopenote', role: 'status', hidden: true });
  if (a.delivery === 'package' || !a.managed) return box;
  api('/api/scope-check', { name: a.name }).then(r => {
    if (!box.isConnected || !r.ok || !r.problem) return;
    box.replaceChildren(el('span', { text: r.problem }), ' ', r.can ? el('button', { type: 'button', class: 'btn small', text: 'Send as package...', onclick: () => sendAsPackage(a.name) }) : '');
    box.hidden = false;
  });
  return box;
}
// Switched only when it is sent (2.76.0): Send to Intune opens with the switch waiting - Send makes it, Cancel leaves all
// as it was. Not in Intune yet: switched at once (nothing to send now; its first send goes as a package).
async function sendAsPackage(name) {
  const a = apps.find(x => x.name === name);
  if (a && a.hasAppId) {
    if (await openDeploy([name], { delivery: 'package' })) toast(`${name} goes as a package when you send it - Cancel changes nothing.`);
    return;
  }
  const r = await api('/api/app-delivery', { name, delivery: 'package' }); deliveryTaken(name, r);
  if (!r.ok) { toast(r.error, true); return; }
  await loadApps(); toast(`${name}: as a package - its first send puts it in Intune that way.`);
  if (typeof edDeliveryShow === 'function' && $('dlgApp').open) edDeliveryShow();
}
// The editor too (2.76.0): how a Winget app with managed updates reaches the devices - under its commands, where it
// was looked for; the same Change... and the same note as in the side panel. Changed at once (its own setting, not Save).
function edDeliveryShow() {
  const box = $('edDelivery'); if (!box) return;
  const a = apps.find(x => x.name === editingName);
  if (!a || !a.managed || !a.wingetId || isStoreId(a.wingetId)) { box.hidden = true; box.replaceChildren(); return; }
  box.replaceChildren(el('span', { class: 'k', text: 'Delivery' }),
    el('span', {}, a.delivery === 'package' ? 'As a package - its installer in it' : 'winget on the device',
      a.hasAppId && a.delivery !== a.deliverySent ? el('span', { class: 'muted', text: ` (Intune: ${a.deliverySent === 'package' ? 'as a package' : 'winget'} until it is sent)` }) : '',
      ' ', el('button', { type: 'button', class: 'linkbtn', text: 'Change...', title: 'winget on the device, or the installer winget names downloaded here, checked against its SHA256 and put into its Intune package', onclick: async () => { await changeDelivery(a); edDeliveryShow(); } })),
    scopeNote(a));
  box.hidden = false;
}
// The delivery is the app's own setting, saved at once (2.79.8): an editor open on that app takes the file's new version -
// else its Save was refused as "changed since you opened it".
function deliveryTaken(name, r) {
  if (!(r && r.ok)) return;
  // The row's delivery at once (2.79.8): the editor's Delivery line kept saying the old one until it was opened again.
  const row = apps.find(x => x.name === name); if (row) row.delivery = r.delivery === 'package' ? 'package' : 'winget';   // as the server's rows say it (2.80.1)
  if (typeof editingName !== 'undefined' && editingName === name && $('dlgApp').open) { if (r.version) editingVersion = r.version; if (typeof edDeliveryShow === 'function') edDeliveryShow(); }
}
async function changeDelivery(a) {
  // One at a time: the check reads winget's manifest, which can take a few seconds.
  if (deliveryBusy) return;
  deliveryBusy = true;
  try { await changeDeliveryNow(a); } finally { deliveryBusy = false; }
}
async function changeDeliveryNow(a) {
  if (a.delivery === 'package') {
    if (!(await ask(`Deliver ${a.name} with winget on the device again?\n\nThe devices run winget, which downloads the installer from the vendor - as before. ${a.hasAppId ? 'Send to Intune (or the next release) puts it in Intune that way; devices that have it keep it.' : ''}`, { ok: 'Back to winget' }))) return;
    const r = await api('/api/app-delivery', { name: a.name, delivery: 'winget' }); deliveryTaken(a.name, r);
    toast(r.ok ? `${a.name}: winget on the device. ${r.note}` : r.error, !r.ok); if (r.ok) loadApps();
    return;
  }
  toast(`Reading winget's manifest for ${a.name}...`);
  const c = await api('/api/delivery-check', { name: a.name });
  if (!c.ok) { toast(c.error, true); return; }
  if (!c.can) { await ask(`${a.name} stays with winget on the device.\n\n${c.reason}`, { ok: 'OK' }); return; }
  const kind = { msi: 'an .msi', wix: 'an .msi', inno: 'an Inno Setup installer', nullsoft: 'a Nullsoft installer', burn: 'a WiX bundle', exe: 'an .exe' }[c.type] || 'an installer';
  if (!(await ask(`Deliver ${a.name} as a package?\n\nIts installer for ${c.version} - ${c.file}, ${kind} - is downloaded here from the address winget's manifest gives, checked against the manifest's SHA256 and put into its Intune package. The devices install it from there, silently (${c.arguments}) - no winget, no download from the vendor.\n\nIt goes through the pilot like every release. ${a.hasAppId ? 'Send to Intune puts this version in Intune that way (the same version - devices that have it keep it), or the next release does.' : 'It goes to Intune that way when it is sent.'}\n\nBack to winget: here, any time.`, { ok: 'As a package' }))) return;
  const r = await api('/api/app-delivery', { name: a.name, delivery: 'package' }); deliveryTaken(a.name, r);
  toast(r.ok ? `${a.name}: as a package. ${r.note}` : r.error, !r.ok); if (r.ok) loadApps();
}
