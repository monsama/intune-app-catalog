// Intune App Catalog - web interface: shared helpers, liveness, theme, views and state.
// Talks only to the local server it was loaded from (/api/*, JSON POST, with
// the token from the URL's #fragment). No inline script: the page's CSP
// allows script from these files only.
// The page's script is split per page (apps, checks, groups, scripts,
// settings); index.html loads them in order and app.js, last, starts it.
'use strict';

const $ = id => document.getElementById(id);
// The app's own question dialog, in place of the browser's confirm() and
// prompt() - those carry the page's address as their title, look like an
// error, and the browser may start suppressing them. The first paragraph of
// the text is the heading. The button says what happens (taken from the
// question's first word unless -ok is given); a destructive question gets a
// red button, and Cancel has the focus.
// -alt (2.79.3): a third choice between Cancel and OK ("Discard" beside "Save") - answered as 'alt'.
// check (2.80.8): a box to tick in the dialog - { label, title, checked }; its state is written back to check.checked.
function ask(text, { ok = '', danger = null, input = null, alt = '', check = null } = {}) {
  const [head, ...rest] = String(text).split('\n\n');
  const first = (head.match(/^\w+/) || [''])[0];
  const verb = first === 'Permanently' ? 'Delete' : first;
  // ...or its button deletes, retires or withdraws (2.80.42: an OK labelled Delete wasn't red when the question began otherwise).
  const isDanger = danger === null ? /^(Delete|Permanently|Remove)$/.test(first) || /^(Delete|Retire|Withdraw)\b/.test(ok) : danger;
  const dlg = $('dlgAsk'), okBtn = $('askOk'), field = $('askInput');
  $('askTitle').textContent = head;
  $('askText').textContent = rest.join('\n\n');
  $('askText').hidden = rest.length === 0;
  okBtn.textContent = ok || (/^(Remove|Delete|Clear|Add|Send|Rename|Create)$/.test(verb) ? verb : 'OK');
  okBtn.classList.toggle('dangerous', isDanger);
  field.hidden = input === null;
  const altBtn = $('askAlt'); if (altBtn) { altBtn.hidden = !alt; altBtn.textContent = alt || ''; }
  field.value = input === null ? '' : input;
  const chkRow = $('askCheckRow'), chk = $('askCheck');
  if (chkRow) { chkRow.hidden = !check; if (check) { chk.checked = !!check.checked; $('askCheckText').textContent = check.label || ''; chkRow.title = check.title || ''; } }
  return new Promise(resolve => {
    const done = v => { if (check && chk) check.checked = chk.checked; dlg.removeEventListener('close', onClose); okBtn.onclick = null; $('askCancel').onclick = null; if (altBtn) altBtn.onclick = null; field.onkeydown = null; if (dlg.open) dlg.close(); resolve(v); };
    // A close that arrives while the dialog is open again belongs to the question before (2.80.48: two questions in a row -
    // the first one's close, queued, answered the second with Cancel).
    const onClose = () => { if (dlg.open) return; done(input === null ? false : null); };
    dlg.addEventListener('close', onClose);
    okBtn.onclick = () => done(input === null ? true : field.value);
    $('askCancel').onclick = () => done(input === null ? false : null);
    if (altBtn && alt) altBtn.onclick = () => done('alt');
    field.onkeydown = e => { if (e.key === 'Enter') { e.preventDefault(); okBtn.click(); } };
    dlg.showModal();
    (input !== null ? field : isDanger ? $('askCancel') : okBtn).focus();
    if (input !== null) field.select();
  });
}
// Asks for a line of text: the text, or null when cancelled.
const askText = (text, value = '', ok = '') => ask(text, { input: value, ok, danger: false });

// Buy me a coffee: in the person's own browser, not the app window.
$('btnCoffee').addEventListener('click', async () => { const r = await api('/api/open', { target: 'coffee' }); if (!r.ok) toast(r.error || 'Could not open the browser.', true); });

// Opens one of the app's folders in Explorer and says so - or why not.
async function openFolder(target) {
  const r = await api('/api/open', { target });
  toast(r.ok ? (r.path ? `Opened ${r.path} in Explorer.` : 'Opened.') : (r.error || 'Could not open the folder.'), !r.ok);
}

// Enables or disables a button; disabled, its tooltip says why first, then
// what it does. The usual tooltip is kept in data-tip.
function setEnabled(b, on, why) {
  if (b.dataset.tip === undefined) b.dataset.tip = b.title || '';
  b.disabled = !on;
  b.title = on || !why ? b.dataset.tip : why + (b.dataset.tip ? '\n' + b.dataset.tip : '');
}
const TOKEN = (() => {
  let t = '';
  try {
    const m = /[#&]t=([0-9a-f]{32})/.exec(location.hash || '');
    if (m) { t = m[1]; sessionStorage.setItem('iacTok', t); history.replaceState(null, '', location.pathname + location.search); }
    else t = sessionStorage.getItem('iacTok') || '';
  } catch (e) { /* storage blocked: the token only lives for this page */ }
  return t;
})();

// The server version (the container) has a sign-in; the desktop app's page gets its token from the app window.
let SERVER = false, signingOut = false;
function goSignIn(why) {
  if (signingOut) return; signingOut = true;
  try { sessionStorage.removeItem('iacTok'); } catch (e) { }
  location.replace('login.html' + (why ? '?why=' + encodeURIComponent(why) : ''));
}
(async () => {
  try {
    const h = await (await fetch('/api/hello', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: '{}' })).json();
    if (!h || !h.server) return;
    SERVER = true; document.documentElement.classList.add('servermode');
    // The status bar may have said "This PC" already - the state can come back before this answer.
    { const vm = document.getElementById('verMode'); if (vm && vm.textContent) vm.textContent = ' · Server'; }
    if (!TOKEN) { goSignIn(''); return; }
    // Sign out: top right, next to coffee and theme.
    const b = document.createElement('button');
    b.className = 'btn ghost iconbtn'; b.id = 'btnSignOut'; b.title = 'Sign out'; b.setAttribute('aria-label', 'Sign out');
    b.innerHTML = '<svg viewBox="0 0 24 24" width="18" height="18" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M9 21H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h4"/><path d="M16 17l5-5-5-5"/><path d="M21 12H9"/></svg>';
    b.addEventListener('click', async () => { await api('/api/logout'); goSignIn('signedout'); });
    api('/api/signin-settings').then(r => { if (r && r.ok && r.signedInAs) b.title = `Sign out ${r.signedInAs}${r.upn ? ` (${r.upn})` : ''}`; });
    const bar = document.getElementById('pageBtns'); if (bar) bar.append(b);
    // Words for the server: "this machine" is the server here (data-server-text/-title/-placeholder/-empty).
    for (const [attr, set] of [['serverText', (n, v) => { n.textContent = v; }], ['serverTitle', (n, v) => { n.title = v; }], ['serverPlaceholder', (n, v) => { n.placeholder = v; }], ['serverEmpty', (n, v) => { n.dataset.empty = v; }]])
      for (const n of document.querySelectorAll(`[data-${attr.replace(/[A-Z]/g, c => '-' + c.toLowerCase())}]`)) set(n, n.dataset[attr]);
    // What a Windows PC does comes as a download here (PC helpers).
    // Anything drawn before this answer came (the setup guide, from /api/state) is drawn again for the server.
    if (typeof renderSetupSteps === 'function') renderSetupSteps();
  } catch (e) { /* the desktop app, or no answer: nothing to do here */ }
})();

// A file an answer brought (base64) saved by the browser - the PC helper scripts, a .cer.
function saveB64File(r, type = 'application/octet-stream') {
  const bin = atob(r.file), bytes = new Uint8Array(bin.length); for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
  const a = document.createElement('a'); a.href = URL.createObjectURL(new Blob([bytes], { type })); a.download = r.name;
  document.body.append(a); a.click(); setTimeout(() => { URL.revokeObjectURL(a.href); a.remove(); }, 1000);
}

async function api(path, body = {}) {
  try {
    const r = await fetch(path, { method: 'POST', headers: { 'Content-Type': 'application/json', 'X-ICA-Session': TOKEN }, body: JSON.stringify({ ...body, token: TOKEN }) });
    const j = await r.json();
    // The server version: a page to open comes back as its address - this browser opens it.
    if (path === '/api/open' && j && j.ok && j.url) window.open(j.url, '_blank', 'noopener');
    // A change to groups (2.72.0): the Apps list's reach marks and the members kept are read again.
    if (j && j.ok && /^\/api\/(group-job|batch-groups|replace-group)$/.test(path) && typeof groupsChanged === 'function') groupsChanged();
    // The server version: the session ended (taken over by a sign-in elsewhere, idle, signed out) - back to sign-in.
    if (j && j.error === 'bad token') { if (j.reason) { goSignIn(j.reason); return j; } if (SERVER) { goSignIn(''); return j; } showDead(); }
    // "deployed": the apps an answer offers to push to. One whose App ID the
    // connected tenant doesn't have (a copied catalog) would only fail there.
    if (j && Array.isArray(j.deployed) && typeof tenantState === 'function') j.deployed = j.deployed.filter(n => { const a = apps.find(x => x.name === n); return !a || tenantState(a) !== 'missing'; });
    return j;
  } catch (e) {
    return { ok: false, error: 'The app\'s server did not answer (' + e.message + ').' };
  }
}

// "1 app", "3 apps" (2.38.34: instead of "app(s)").
// An app's groups by name, for a question before something is done with them (2.45.4): "Required: A, B; Available: C".
function appGroupsText(a) {
  const own = x => (x || []).filter(g => g && (!a.testGroup || String(g).toLowerCase() !== String(a.testGroup).toLowerCase()));
  const r = own(a.requiredFor), v = own(a.availableFor);
  return [r.length ? `Required: ${r.join(', ')}` : '', v.length ? `Available: ${v.join(', ')}` : ''].filter(Boolean).join('; ') || 'none';
}
// The pilot groups by name, for the same kind of question (2.45.4).
async function pilotGroupsText() {
  const g = await refreshPilotGroups();
  return g.length ? `the pilot groups (${g.join(', ')})` : 'all its assigned groups at once - there are no pilot groups';
}
// The pilot groups kept at hand (sweep 2.48.1): tooltips say where a release goes - pilot first, or everyone at once - without a request each.
let pilotGroupsKnown = null;
async function refreshPilotGroups() {
  const r = await api('/api/prefs');
  if (r && r.ok !== false) pilotGroupsKnown = (r.pilotGroups || []).filter(Boolean);
  return pilotGroupsKnown || [];
}
// Promote and Withdraw in one wording on every page (sweep 2.48.1).
function withdrawText(v, cur) { return `Delete ${v || 'the version in pilot'} from Intune - pilot devices keep it, everyone else stays on ${cur || 'the current version'}`; }
function releaseRoute() {
  const g = pilotGroupsKnown;
  return g === null ? 'to the pilot groups first' : g.length ? `to the pilot group${g.length === 1 ? '' : 's'} first (${g.join(', ')})` : 'to all its assigned groups at once (no pilot groups are set)';
}
function nWord(n, w) { const k = Number(n); return `${n} ${w}${k === 1 ? '' : 's'}`; }
function el(tag, attrs = {}, ...kids) {
  const n = document.createElement(tag);
  // No browser autofill or password suggestions in the app's own fields.
  // ... and no spelling correction or capitalisation: IDs, group names and commands must stay exactly as typed.
  if (tag === 'input' || tag === 'textarea') {
    for (const [k, v] of [['autocomplete', 'off'], ['spellcheck', 'false'], ['autocorrect', 'off'], ['autocapitalize', 'off']]) if (!(k in attrs)) n.setAttribute(k, v);
  }
  for (const [k, v] of Object.entries(attrs)) {
    if (k === 'class') n.className = v;
    else if (k === 'text') n.textContent = v;
    else if (k.startsWith('on')) n.addEventListener(k.slice(2), v);
    // Set through the DOM (2.80.68): the server's page allows no style attribute (style-src 'self') - the Uninstalls
    // bars and Software's version width were dropped there.
    else if (k === 'style') { if (v) n.style.cssText = v; }
    else if (v !== false && v != null) n.setAttribute(k, v === true ? '' : v);
  }
  for (const k of kids.flat()) if (k != null) n.append(k.nodeType ? k : document.createTextNode(String(k)));
  return n;
}

// The Activity box: everything that happens - the server's own log lines,
// each Entra action's output, and every message the page shows - in one place.
let activityFresh = true;
function activity(text) {
  const log = $('jobLog');
  if (!log) return;
  if (activityFresh) { log.textContent = ''; activityFresh = false; }
  const add = text.endsWith('\n') ? text : text + '\n';
  // A page left open for days: the newest ~2000 lines are kept.
  if (log.textContent.length + add.length > 300000) { const t = log.textContent + add, cut = t.indexOf('\n', t.length - 200000); log.textContent = '...\n' + t.slice(cut + 1); }
  else logAppend(log, add);
  log.scrollTop = log.scrollHeight;
}
// Adds text at the end of a log (2.38.71): as a new text node, so the lines already shaped stay and only the new ones
// are shaped (setting textContent again rebuilt the whole log on every line - slow once it is long).
function logAppend(pre, text) {
  pre.append(document.createTextNode(text));
  // A card in the corner shows the log's last line under it (2.55.0) - what is happening now, without opening the log.
  const card = pre.closest('.sendcard'), last = card && card.querySelector('.slast');
  // Without its time, rules or the rule around a heading (2.71.0: "=== Packaging ===" showed as written).
  if (last) {
    const l = String(text).split('\n').map(x => x.trim().replace(/^\d{1,2}:\d{2}(:\d{2})?\s+/, '')).filter(x => x && !LOG_RULE.test(x)).pop();
    if (l) { const h = LOG_HEAD.exec(l); last.textContent = h ? h[3] : l; }
  }
}
const stamp = () => new Date().toTimeString().slice(0, 8);

// 2.38.8: every log colours its lines - failures red, warnings amber, OK green - whoever writes to it (they all set
// textContent; this follows). A failure also opens a folded log, so it is never hidden.
// 2.38.70: and reads like the rest of the app - "=== Step ===" is a heading, rules of = and - go, [OK] / [WARN] /
// [ERROR] are marks, times are grey, blank lines don't pile up. The text itself is never changed: what the step wrote
// stays in the log (hidden, not removed), so code that appends to it and Copy get it as written.
// "Error: ..." and "Failed to ..." too (2.71.0) - the scripts say it in words, with a colour the page never got.
const logKind = l => /\[(FAILED|ERROR)\]|-> FAILED\b|^\s*(ERROR|FAILED)\b[:\s]|^\s*(Error|Failed)\b[:\s]|\bException\b/.test(l) ? 'lerr'
  : /\[(WARN|WARNING|!)\]/.test(l) ? 'lwarn' : /\[OK\]|^\s*\[\+\]|^PASSED\b/.test(l) ? 'lok' : '';
const logSeen = new WeakMap();
const LOG_RULE = /^\s*([=\-*#_~])\1{3,}\s*$/;
const LOG_HEAD = /^(\s*)(={2,}|-{3,})\s+(.+?)(\s+\2)?\s*$/;
const LOG_TIME = /^(\d{2}:\d{2}:\d{2}|\d{4}-\d{2}-\d{2}[ T]\d{2}:\d{2}(?::\d{2})?)(\s+)/;
// [SKIPPED] and [-] too (2.71.0): the group script's own marks were left in brackets.
const LOG_TAG = /^(\s*)\[(OK|WARN|WARNING|ERROR|FAILED|INFO|SKIPPED|\+|-|!)\]\s?/;
function logLine(line, prevBlank) {
  // Each line its own block; its line break kept in the text but not drawn (a block with a drawn break is two lines).
  const nl = line.endsWith('\n'), body = nl ? line.slice(0, -1) : line;
  const br = () => nl ? el('span', { class: 'lnl', text: '\n' }) : '';
  // Hidden marks stay in the text (Copy), not in what a screen reader reads - the mark's icon says it once (2.38.71).
  const hide = t => el('span', { class: 'lx', 'aria-hidden': 'true', text: t });
  if (!body.trim()) return el('span', { class: 'ln lblank' + (prevBlank ? ' lgone' : '') }, body, br());
  // After a time too (2.71.0): Activity and a step's script output put the time first - "12:00:01 === Packaging ==="
  // and "12:00:01 ----" were drawn as written, rules and all.
  const t0 = LOG_TIME.exec(body), lead = t0 ? t0[0] : '', after = body.slice(lead.length);
  if (LOG_RULE.test(after)) return el('span', { class: 'ln lgone', text: line });
  const h = LOG_HEAD.exec(after);
  // The exact text around the heading is hidden (2.38.71: a fixed "=== " dropped extra spaces, a tab, trailing blanks).
  if (h) { const at = after.indexOf(h[3], h[1].length + h[2].length);
    return el('span', { class: 'ln lhead' }, t0 ? el('span', { class: 'lts', text: t0[1] }) : '', t0 ? t0[2] : '', hide(after.slice(0, at)), h[3], at + h[3].length < after.length ? hide(after.slice(at + h[3].length)) : '', br()); }
  const kind = logKind(after), parts = [];
  let rest = body;
  const t = LOG_TIME.exec(rest);
  if (t) { parts.push(el('span', { class: 'lts', text: t[1] }), t[2]); rest = rest.slice(t[0].length); }
  const afterTime = rest;
  const g = LOG_TAG.exec(rest);
  if (g) {
    const k = /OK|\+/.test(g[2]) ? 'ok' : /WARN|!|SKIPPED/.test(g[2]) ? 'warn' : /ERROR|FAILED/.test(g[2]) ? 'err' : 'info';
    parts.push(g[1], el('span', { class: 'ltag t-' + k }, hide(g[0].slice(g[1].length))));
    rest = rest.slice(g[0].length);
  }
  parts.push(rest, br());
  // Graph's own request lines ([GRAPH] GET /... 200 in 9 ms) are detail: grey, unless one failed.
  // After its time too (2.38.71: a timed line's [GRAPH] wasn't seen, so Graph's lines stayed bright).
  const graph = /^\s*\[GRAPH\]/.test(afterTime) && kind !== 'lerr';
  return el('span', { class: 'ln' + (kind ? ' ' + kind : '') + (graph ? ' ldetail' : '') }, ...parts);
}
function colourLog(pre) {
  const text = pre.textContent, seen = logSeen.get(pre);
  if (seen && seen.text === text) return;
  // A log with markup of its own (Diagnostics' headings and verdicts) is left as it is - only plain text is shaped.
  if ([...pre.children].some(c => !c.classList.contains('ln'))) { logSeen.set(pre, { text }); return; }
  // Emptied (2.38.71): no blank line left in it, so the box hides again (.log:empty) until the next step writes.
  if (!text) { if (pre.firstChild) pre.replaceChildren(); pre.classList.remove('hasfail'); logSeen.set(pre, { text }); return; }
  const atEnd = pre.scrollHeight - pre.scrollTop - pre.clientHeight < 24;
  if (text.length > 400000) { logSeen.set(pre, { text }); return; }
  // Only text added at the end (logAppend) - the lines shaped before are still there: shape just the new ones (from
  // the last line, when that one wasn't finished). Anything else (textContent set) is shaped from the start.
  let from = 0, prevBlank = true, failed = false;
  const grew = seen && seen.text && seen.last && seen.last.parentNode === pre && pre.childElementCount === seen.count && text.startsWith(seen.text);
  if (grew) {
    while (pre.lastChild && pre.lastChild.nodeType !== 1) pre.lastChild.remove();
    if (seen.partial) seen.last.remove();
    from = seen.cut; prevBlank = seen.blankAtCut; failed = pre.classList.contains('hasfail');
  }
  const frag = document.createDocumentFragment(), lines = text.slice(from).split(/(?<=\n)/);
  let cut = from, blankAtCut = prevBlank, last = null;
  for (const line of lines) {
    if (!line) continue;
    if (line.endsWith('\n')) { cut += line.length; }
    else blankAtCut = prevBlank;
    const span = logLine(line, prevBlank);
    if (span.classList.contains('lerr')) failed = true;
    prevBlank = span.classList.contains('lblank') || (span.classList.contains('lgone') && prevBlank);
    if (line.endsWith('\n')) blankAtCut = prevBlank;
    frag.append(span); last = span;
  }
  if (grew) pre.append(frag); else pre.replaceChildren(frag);
  logSeen.set(pre, { text, cut, blankAtCut, partial: !text.endsWith('\n'), last: last || pre.lastElementChild, count: pre.childElementCount });
  pre.classList.toggle('hasfail', failed);
  if (failed) { const d = pre.closest('details'); if (d && !d.open) d.open = true; }
  if (atEnd) pre.scrollTop = pre.scrollHeight;
}
// Copy (2.38.70): the log as the step wrote it, rules and brackets included - for a ticket, or for whoever helps.
function logCopyFor(pre) {
  // The diagnostics report too (2.38.122): it is what gets sent when asking for help.
  if (pre._copy) return;
  pre._copy = true;
  const wrap = el('div', { class: 'logwrap' });
  pre.before(wrap); wrap.append(pre);
  wrap.append(el('button', { type: 'button', class: 'logcopy', text: 'Copy', title: 'Copy the whole log', onclick: async () => {
    try { await navigator.clipboard.writeText(pre.textContent); toast('Log copied.'); } catch (e) { toast('The log could not be copied - select it and press Ctrl+C.', true); }
  } }));
}
{
  const pending = new Set(); let scheduled = false;
  // One frame for whatever changed since the last - a step writes two logs at once (its own and Activity). The whole
  // page is watched: a log made later (a send's card) is shaped too.
  const mo = new MutationObserver(recs => {
    for (const r of recs) {
      const t = r.target.nodeType === 3 ? r.target.parentElement : r.target;
      const pre = t && t.closest && t.closest('pre.log'); if (pre) pending.add(pre);
      for (const n of r.addedNodes || []) if (n.nodeType === 1) { if (n.matches('pre.log')) pending.add(n); for (const p of n.querySelectorAll ? n.querySelectorAll('pre.log') : []) pending.add(p); }
    }
    if (pending.size && !scheduled) { scheduled = true; requestAnimationFrame(() => { scheduled = false; const list = [...pending]; pending.clear(); for (const p of list) { logCopyFor(p); colourLog(p); } }); }
  });
  mo.observe(document.body, { childList: true, characterData: true, subtree: true });
  for (const pre of document.querySelectorAll('pre.log')) { logCopyFor(pre); colourLog(pre); }
}

let toastTimer = null;
// -actions: the next steps as buttons in the message, e.g. [{ label: 'Send to Intune', run: () => ... }] - it then stays longer.
// A Microsoft Store product ID (winget's msstore source) - sent to Intune as its own Store app type.
const isStoreId = id => /^(9[0-9A-Z]{11}|XP[0-9A-Z]{12})$/.test(String(id || ''));
// A message shows above everything: inside the dialog on top when one is open (a modal dialog dims and blurs the
// rest of the page, and makes it unclickable - the message, and its Undo, would be under it), else on the page.
function placeToast() {
  const t = $('toast'); if (!t) return;
  const top = (typeof wcStack !== 'undefined' ? wcStack : []).filter(d => d.open && d.matches(':modal') && !d.classList.contains('minimized')).pop()
    || [...document.querySelectorAll('dialog[open]')].filter(d => d.matches(':modal') && !d.classList.contains('minimized')).pop();
  const host = top || document.body;
  if (t.parentElement !== host) host.append(t);
  // Its spot again (sweep 2.80.68): a dialog opened while it shows - it lay over the dialog's buttons; closed - it kept the dialog's spot.
  if (!t.hidden && typeof toastSpot === 'function') toastSpot(t);
}
window.addEventListener('close', () => setTimeout(placeToast, 0), true);
// A dialog opened while a toast shows: the toast moves into it (else it sits blurred under the backdrop).
const _showModal = HTMLDialogElement.prototype.showModal;
// ...and again once its opening animation is over (sweep 2.80.68): measured while it grows in, the spot can be wrong.
HTMLDialogElement.prototype.showModal = function () { _showModal.call(this); if (!$('toast').hidden) { placeToast(); this.addEventListener('animationend', () => { if (!$('toast').hidden) placeToast(); }, { once: true }); } };
// 2.80.67: messages always at the bottom - with a dialog open at the bottom left, beside it (its buttons are on the
// right); only when the dialog is so wide that it would lie over its buttons there, at the top (as all were before).
function toastSpot(t) {
  t.classList.remove('tleft', 'ttop');
  const d = t.closest('dialog'); if (!d) return;
  t.classList.add('tleft');
  const tr = t.getBoundingClientRect(), acts = [...d.querySelectorAll('.actions button, .actions .btn, .wctl button')].filter(x => x.offsetParent).map(x => x.getBoundingClientRect()).filter(r => r.width && r.height);
  if (acts.some(r => r.left < tr.right && r.right > tr.left && r.top < tr.bottom && r.bottom > tr.top)) { t.classList.remove('tleft'); t.classList.add('ttop'); }
}
function toast(msg, isErr, actions) {
  activity(`${stamp()} ${isErr ? '[FAILED] ' : ''}${msg}`);
  const t = $('toast');
  // A plain note doesn't push an error off the screen while it is still showing (2.38.41) - the note is in Activity.
  if (!isErr && !(actions || []).filter(Boolean).length && !t.hidden && t.classList.contains('err')) return;
  placeToast();
  const acts = (actions || []).filter(Boolean);
  // A close button: an error toast (20 s since 2.38.125 - 8 s went before it could be read) mustn't sit over the buttons you need now.
  t.replaceChildren(el('span', { text: msg }), ...acts.map(a => el('button', { class: 'btn small', text: a.label, onclick: () => { t.hidden = true; a.run(); } })),
    el('button', { type: 'button', class: 'tclose', text: '×', 'aria-label': 'Close the message', title: 'Close', onclick: () => { t.hidden = true; clearTimeout(toastTimer); } }));
  t.className = 'toast' + (isErr ? ' err' : '') + (acts.length ? ' withacts' : ''); t.hidden = false;
  toastSpot(t);
  clearTimeout(toastTimer); toastTimer = setTimeout(() => { t.hidden = true; }, acts.length ? 12000 : isErr ? 20000 : 4000);
}

// ---------------------------------------------------------------- liveness
let pingFails = 0;
// The server version (2.38.43): no script to start again - the container restarts (an update) and comes back, so the
// note says that and goes by itself once the server answers again. The desktop app's server is gone for good.
function showDead() {
  $('deadNote').textContent = SERVER ? 'The server can\'t be reached right now - trying again (it may be restarting after an update).' : 'The app\'s server has stopped. Start IntuneDeployment.ps1 -Web again.';
  $('deadNote').hidden = false;
}
setInterval(async () => {
  const r = await api('/api/ping');
  if (r && r.ok) { pingFails = 0; if (!$('deadNote').hidden) $('deadNote').hidden = true; }
  else if (++pingFails >= 2) showDead();
}, 5000);

let logNext = 0;
async function pollServerLog() {
  const r = await api('/api/log', { from: logNext });
  if (r && r.ok) {
    for (const l of r.lines || []) { activity(`${l.Time} ${l.Text}`); bellTake(l); }
    logNext = r.next;
  }
}
setInterval(pollServerLog, 2000);

// ---------------------------------------------------------------- notifications (2.39.0)
// What's worth knowing without watching the log: what failed or needs a look, and releases (released, promoted,
// withdrawn, rolled back) - from the server's log, also the nightly run's. A count on the bell for what wasn't seen yet
// (kept in this browser); the list opens under it.
let bellItems = [], bellSeen = new Set(), bellCleared = new Set(), bellRecentTimer = 0;
try { bellCleared = new Set(JSON.parse(localStorage.getItem('bellCleared') || '[]')); } catch (e) { bellCleared = new Set(); }
try { bellSeen = new Set(JSON.parse(localStorage.getItem('bellSeen') || '[]')); } catch (e) { bellSeen = new Set(); }
const bellKey = l => `${l.Time}|${l.Text}`.slice(0, 200);
function bellTake(l) {
  const t = String(l.Text || ''), lvl = String(l.Level || '');
  const kind = lvl === 'error' || /\[FAILED\]|\[ERROR\]/.test(t) ? 'err' : lvl === 'warn' || /\[WARN\]/.test(t) ? 'warn'
    // Done, not "not released" (2.40.1: the nightly run's hold reasons counted as releases, every night).
    : (lvl === 'ok' || /^\s*\[OK\]/.test(t)) && /\b(released|promoted|withdrawn|rolled back|assigned to|error summary of .+ is ready|checked in with Intune after)\b/i.test(t) && !/\bnot (released|promoted)|on hold|would\b/i.test(t) ? 'ok' : '';
  if (!kind) return;
  // Cleared (2.48.2): what came before stays away - also when the log is read again.
  if (bellCleared.has(bellKey(l))) return;
  bellItems.unshift({ key: bellKey(l), time: l.Time, text: t.replace(/^\s*\[(OK|INFO|WARN|FAILED|ERROR)\]\s*/, ''), kind });
  if (bellItems.length > 60) bellItems.length = 60;
  bellBadge();
  if (typeof renderHomeRecent === 'function' && !bellRecentTimer) bellRecentTimer = setTimeout(() => { bellRecentTimer = 0; renderHomeRecent(); }, 300);
}
function bellBadge() {
  const n = bellItems.filter(x => !bellSeen.has(x.key)).length;
  $('bellCount').hidden = !n; $('bellCount').textContent = n > 9 ? '9+' : String(n);
  $('btnBell').setAttribute('aria-label', n ? `Notifications - ${n} new` : 'Notifications');
}
function bellMarkRead() {
  for (const x of bellItems) bellSeen.add(x.key);
  try { localStorage.setItem('bellSeen', JSON.stringify([...bellSeen].slice(-300))); } catch (e) { }
  bellBadge();
}
// A notification about a catalog app (2.54.0) opens that app's page - its devices when something failed, its activity
// else - not a text to go and search the app with. The longest app name in the text, so "Foo Pro" isn't taken as "Foo".
function bellText(x, close) {
  const t = String(x.text || ''), list = (typeof apps !== 'undefined' && apps) || [];
  // A device's logs or check-in (2.80.4): opens its device page.
  const dev = /^Error summary of (.+?) is ready\b/.exec(t) || /^(?!The device )(?![^:]*: all \d+ devices)(.+?) checked in with Intune after\b/.exec(t) || /^(?!The device )(.+?) hasn't checked in with Intune\b/.exec(t);
  if (dev && typeof openDeviceByName === 'function') return el('button', { type: 'button', class: 'linkbtn bt', text: t, title: `Open ${dev[1]}'s page`, onclick: () => { close(); openDeviceByName(dev[1]); } });
  const hit = list.filter(a => a.name && t.includes(a.name)).sort((p, q) => q.name.length - p.name.length)[0];
  if (!hit || typeof openAppPage !== 'function') return el('span', { class: 'bt', text: t });
  return el('button', { type: 'button', class: 'linkbtn bt', text: t, title: `Open ${hit.name}'s page`, onclick: () => { close(); openAppPage(hit.name, x.kind === 'err' ? 'devices' : 'activity'); } });
}
{
  // Its own panel (not .menu: that styles every button in it as a menu row), right after the bell in the tab order.
  const menu = el('div', { class: 'bellmenu', id: 'bellMenu', role: 'dialog', 'aria-label': 'Notifications', tabindex: '-1', hidden: true });
  $('btnBell').after(menu);
  const close = () => { menu.hidden = true; $('btnBell').setAttribute('aria-expanded', 'false'); };
  const render = () => {
    const fresh = new Set(bellItems.filter(x => !bellSeen.has(x.key)).map(x => x.key));
    menu.replaceChildren(el('div', { class: 'bellhead' }, el('b', { text: 'Notifications' }), el('span', { class: 'spacer' }),
        el('button', { type: 'button', class: 'btn small', text: 'Mark all read', title: 'Take the count off the bell - the list stays', disabled: !fresh.size || null, onclick: () => { bellMarkRead(); render(); } }),
        el('button', { type: 'button', class: 'btn small', text: 'Clear', disabled: !bellItems.length || null, title: 'Remove these from the list for good (in this browser) - new ones still come in; the log keeps them', onclick: () => { bellMarkRead(); for (const x of bellItems) bellCleared.add(x.key); try { localStorage.setItem('bellCleared', JSON.stringify([...bellCleared].slice(-300))); } catch (e) { } bellItems = []; bellBadge(); render(); } })),
      ...(bellItems.length ? bellItems.map(x => el('div', { class: 'bellitem' + (fresh.has(x.key) ? ' new' : '') },
          el('span', { class: 'dot ' + x.kind, 'aria-hidden': 'true' }), bellText(x, close), el('span', { class: 'muted small', text: x.time })))
        : [el('p', { class: 'muted', text: (bellCleared.size ? 'Nothing new' : 'Nothing yet') + ' - what fails, and releases, promotions and withdrawals, show here.' })]),
      // 2.80.40: the last bulk change, undoable from here (the Apps page's clock button did that before).
      typeof undoFresh === 'function' && undoFresh() ? el('div', { class: 'bellundo' }, el('span', { text: `Last bulk change: ${undoInfo.label} - ${undoInfo.count} app${undoInfo.count === 1 ? '' : 's'}, ${undoInfo.time}` }),
        el('button', { type: 'button', class: 'btn small', text: 'Undo...', title: 'Put back each app file as it was before this change - files changed since are left alone', onclick: () => { close(); undoLast(); } })) : '',
      // 2.80.38: everything in one place - the notifications, the catalog's changes with Undo, the log.
      el('div', { class: 'bellfoot' }, el('button', { type: 'button', class: 'linkbtn', text: 'All activity...', title: 'Notifications, the catalog\'s changes (with Undo) and the log, in one window', onclick: () => { close(); bellMarkRead(); openActivity('notif'); } })));
  };
  $('btnBell').addEventListener('click', e => {
    e.stopPropagation();
    if (!menu.hidden) { close(); bellMarkRead(); return; }
    render();
    const r = $('btnBell').getBoundingClientRect();
    menu.style.setProperty('top', (r.bottom + 6) + 'px'); menu.style.setProperty('right', Math.max(8, innerWidth - r.right) + 'px');
    menu.hidden = false; $('btnBell').setAttribute('aria-expanded', 'true');
    (menu.querySelector('button:not([disabled])') || menu).focus();
  });
  document.addEventListener('pointerdown', e => { if (!menu.hidden && !menu.contains(e.target) && !$('btnBell').contains(e.target)) { close(); bellMarkRead(); } });
  document.addEventListener('keydown', e => { if (e.key === 'Escape' && !menu.hidden) { e.preventDefault(); close(); bellMarkRead(); $('btnBell').focus(); } });
}

// ---------------------------------------------------------------- theme
// Light, dark, or automatic - following Windows (and changing with it while the app is open).
const themeDark = matchMedia('(prefers-color-scheme: dark)');
const themeIcons = {
  auto: '<path d="M12 3a9 9 0 1 0 0 18z" fill="currentColor"/><circle cx="12" cy="12" r="9"/>',
  light: '<circle cx="12" cy="12" r="4"/><path d="M12 2v2M12 20v2M4.9 4.9l1.4 1.4M17.7 17.7l1.4 1.4M2 12h2M20 12h2M4.9 19.1l1.4-1.4M17.7 6.3l1.4-1.4"/>',
  dark: '<path d="M20 14.5A8 8 0 0 1 9.5 4a8 8 0 1 0 10.5 10.5z"/>',
};
const themeNames = { auto: 'Automatic (follows the system)', light: 'Light', dark: 'Dark' };
let themePref = 'auto';
function applyTheme(pref) {
  themePref = ['light', 'dark'].includes(pref) ? pref : 'auto';
  document.documentElement.dataset.theme = themePref === 'auto' ? (themeDark.matches ? 'dark' : 'light') : themePref;
  const b = $('btnTheme');
  b.innerHTML = `<svg viewBox="0 0 24 24" width="18" height="18" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${themeIcons[themePref]}</svg>`;
  b.setAttribute('aria-label', `Theme: ${themeNames[themePref]}`);
  b.title = `Theme: ${themeNames[themePref]} - click for ${themeNames[{ auto: 'light', light: 'dark', dark: 'auto' }[themePref]].toLowerCase()}`;
}
(function initTheme() {
  let t = null;
  try { t = localStorage.getItem('theme'); } catch (e) { }
  applyTheme(t || 'auto');
})();
themeDark.addEventListener('change', () => { if (themePref === 'auto') applyTheme('auto'); });
$('btnTheme').addEventListener('click', () => {
  const t = { auto: 'light', light: 'dark', dark: 'auto' }[themePref];
  applyTheme(t); try { localStorage.setItem('theme', t); } catch (e) { }
});

// ---------------------------------------------------------------- the bar between a list and its details (2.55.1)
// One behaviour for every movable divider (Groups, Devices, the Apps side panel): drag it, or the arrow keys (Shift:
// bigger steps), Home and End; double-click goes back to the page's default. Each page keeps its own width in this
// browser. edge: the side the resized box is on - 'left' (a list) or 'right' (a side panel).
function makeSplitter({ bar, side, edge = 'left', prop, key, min = 220, room = 532 }) {
  const split = bar.parentElement;
  const max = () => Math.max(min, Math.round(split.clientWidth - room));
  const now = () => Math.round(side().getBoundingClientRect().width);
  const aria = () => { bar.setAttribute('aria-valuemin', String(min)); bar.setAttribute('aria-valuemax', String(max())); bar.setAttribute('aria-valuenow', String(now())); };
  const setW = (w, keep) => {
    w = Math.round(Math.min(max(), Math.max(min, w)));
    split.style.setProperty(prop, w + 'px'); aria();
    if (keep) { try { localStorage.setItem(key, String(w)); } catch (e) { /* private window: not kept */ } }
  };
  let saved = 0; try { saved = parseInt(localStorage.getItem(key) || '', 10) || 0; } catch (e) { saved = 0; }
  if (saved) split.style.setProperty(prop, Math.max(min, saved) + 'px');
  aria(); window.addEventListener('resize', aria); bar.addEventListener('focus', aria);
  const at = ev => { const r = split.getBoundingClientRect(); return edge === 'left' ? ev.clientX - r.left - 6 : r.right - ev.clientX - 6; };
  bar.addEventListener('pointerdown', e => {
    if (e.button !== 0) return;
    e.preventDefault(); bar.setPointerCapture(e.pointerId); bar.classList.add('dragging');
    const move = ev => setW(at(ev), false);
    const up = ev => { bar.releasePointerCapture(ev.pointerId); bar.classList.remove('dragging'); bar.removeEventListener('pointermove', move); bar.removeEventListener('pointerup', up); bar.removeEventListener('pointercancel', up); setW(at(ev), true); };
    bar.addEventListener('pointermove', move); bar.addEventListener('pointerup', up); bar.addEventListener('pointercancel', up);
  });
  bar.addEventListener('keydown', e => {
    // The arrow points where the bar goes: right widens a list on the left and narrows a panel on the right.
    if (e.key === 'ArrowLeft' || e.key === 'ArrowRight') { e.preventDefault(); const grow = (e.key === 'ArrowRight') === (edge === 'left'); setW(now() + (grow ? 1 : -1) * (e.shiftKey ? 64 : 16), true); }
    else if (e.key === 'Home') { e.preventDefault(); setW(edge === 'left' ? min : max(), true); }
    else if (e.key === 'End') { e.preventDefault(); setW(edge === 'left' ? max() : min, true); }
  });
  bar.addEventListener('dblclick', () => { split.style.removeProperty(prop); try { localStorage.removeItem(key); } catch (e) { /* not kept */ } aria(); });
}

// ---------------------------------------------------------------- views
// Coffee and theme sit top right in the page bar, on every page and at every width (the bar stays at the top).
function placePageBtns() {
  const bar = document.querySelector('.pagebar');
  if ($('pageBtns').parentElement !== bar) bar.append($('pageBtns'));
}
addEventListener('resize', () => placePageBtns());
// All apps | Updates (2.42.0) - the count of apps with something to do on the Updates side.
function updSegCount() {
  const n = (typeof apps !== 'undefined' ? apps : []).filter(a => filters.updtodo(a)).length;
  if (n) $('segUpdates').dataset.count = String(n); else delete $('segUpdates').dataset.count;
  $('segUpdates').title = `Managed updates: what version everyone has, what is in pilot, and what's new${n ? ` - ${n} app${n === 1 ? '' : 's'} with a newer version or in pilot` : ''}`;
}
// 2.80.38: the views under one menu entry - Apps | Releases | Software | Checks, and Devices | Platform scripts.
// Checks stays a page of Apps (2.80.45: reached from the list's filter "Checks found something", Home and Run checks - no segment of its own).
const segGroups = { apps: ['apps', 'updates', 'uninstalls', 'software', 'checks'], devices: ['devices', 'scripts'] };
const segParent = v => Object.keys(segGroups).find(k => segGroups[k].includes(v)) || v;
for (const b of document.querySelectorAll('.appseg .segbtn')) b.addEventListener('click', () => showView(b.dataset.seg));
for (const seg of document.querySelectorAll('.appseg')) seg.addEventListener('keydown', e => {
  if (!['ArrowLeft', 'ArrowRight', 'Home', 'End'].includes(e.key)) return;
  e.preventDefault();
  const bs = [...seg.querySelectorAll('.segbtn')], i = bs.findIndex(b => b.getAttribute('aria-selected') === 'true');
  const to = e.key === 'Home' ? bs[0] : e.key === 'End' ? bs[bs.length - 1] : bs[(i + (e.key === 'ArrowRight' ? 1 : bs.length - 1)) % bs.length];
  showView(to.dataset.seg); to.focus();
});
// Back and forward (2.47.0): the pages and an app's page are steps in the browser's history - the mouse's back and
// forward buttons (and Alt+Left/Right) move between them. A step taken by going back or forward isn't added again.
let navFromHistory = false, navCurrent = null, navRestoring = false;
// Each step carries its place (n) - so a step taken while a dialog is open can be undone exactly, back or forward.
function navPush(st) {
  if (navFromHistory) return;
  const cur = history.state;
  if (cur && cur.view === st.view && (cur.app || '') === (st.app || '')) { if ((cur.tab || '') !== (st.tab || '')) history.replaceState({ ...st, n: cur.n || 0 }, ''); navCurrent = history.state; return; }
  if (!cur || cur.n === undefined) history.replaceState({ ...st, n: 0 }, ''); else history.pushState({ ...st, n: (navCurrent ? navCurrent.n : cur.n) + 1 }, '');
  navCurrent = history.state;
}
addEventListener('popstate', e => {
  const st = e.state; if (!st || !st.view) return;
  // The step that undid a step taken with a dialog open: nothing more to do.
  if (navRestoring) { navRestoring = false; return; }
  // A dialog open: back (or forward) closes it (as Escape would - it may ask first), and the page stays where it is.
  // The top modal window (sweep 2.79.0), not the last in the page: History under the editor's page order closed the
  // editor, and the corner card (not modal) took Back from an app's page.
  const open = (typeof wcStack !== 'undefined' ? wcStack : []).filter(d => d.open && d.matches(':modal') && !d.classList.contains('minimized')).pop()
    || [...document.querySelectorAll('dialog[open]')].filter(d => d.matches(':modal')).pop();
  if (open) {
    if (navCurrent && typeof st.n === 'number' && typeof navCurrent.n === 'number' && st.n !== navCurrent.n) { navRestoring = true; history.go(navCurrent.n - st.n); }
    const c = new Event('cancel', { cancelable: true }); open.dispatchEvent(c); if (!c.defaultPrevented) open.close();
    return;
  }
  navFromHistory = true;
  try { if (st.view === 'app' && st.app && typeof openAppPage === 'function' && apps.some(a => a.name === st.app)) openAppPage(st.app, st.tab); else showView(st.view === 'app' ? 'apps' : st.view); }
  finally { navFromHistory = false; navCurrent = history.state; }
});
// The mouse's own back and forward buttons, where the window doesn't turn them into history steps by itself.
// Only when the browser didn't take the step itself (sweep 2.48.1): one that does and still sends the click would go two steps.
let navPopAt = 0;
addEventListener('popstate', () => { navPopAt = Date.now(); });
addEventListener('mouseup', e => {
  if (e.button !== 3 && e.button !== 4) return;
  e.preventDefault();
  const at = Date.now(), back = e.button === 3;
  setTimeout(() => { if (navPopAt < at - 300) { if (back) history.back(); else history.forward(); } }, 150);
});
function showView(v) {
  // Only the pages there are (a view saved by another version, or a typo, would leave a blank page - and be saved).
  if (![...document.querySelectorAll('.tab[data-view]')].some(b => b.dataset.view === v)) v = 'home';
  if (v === 'checks') { delete $('tabChecks').dataset.count; delete $('tabApps').dataset.checks; $('tabApps').title = 'Apps'; }
  // Checks opened any other way than for one app (2.38.32): every app's findings - the one-app filter stayed and hid the rest.
  if (v === 'checks' && !window.keepCheckApp && typeof checkApp !== 'undefined' && checkApp) { checkApp = ''; if (typeof renderChecks === 'function') renderChecks(); }
  document.body.dataset.view = v;   // Home says "not connected" in Getting started - the banner is for the other pages
  // Views of Apps and of Devices (2.42.0, 2.80.38): their menu entry stays selected, the bar above switches between them.
  const tabView = segParent(v);
  for (const b of document.querySelectorAll('.tab')) b.setAttribute('aria-selected', String(b.dataset.view === tabView));
  $('appSeg').hidden = tabView !== 'apps'; $('devSeg').hidden = tabView !== 'devices';
  for (const b of document.querySelectorAll('.appseg .segbtn')) { const on = b.dataset.seg === v; b.setAttribute('aria-selected', String(on)); b.tabIndex = on ? 0 : -1; }
  // A page of the group without a segment (Checks, 2.80.45): its first segment is still reached by Tab.
  for (const seg of document.querySelectorAll('.appseg')) if (!seg.querySelector('.segbtn[tabindex="0"]')) { const f = seg.querySelector('.segbtn'); if (f) f.tabIndex = 0; }
  const tabLabel = document.querySelector(`.tab[data-view="${tabView}"] .tl`);
  if (tabLabel) $('pageTitle').textContent = tabLabel.textContent;
  // Coffee and theme sit at the end of the page's own toolbar, on one line with its buttons (the page bar when it has none).
  placePageBtns(v);
  $('viewApp').hidden = true;   // an app's page (2.40.0) - left for any page
  $('viewHome').hidden = v !== 'home';
  if (v === 'home') loadHome();
  // 2.80.44: Releases is the Apps list in its Releases mode - the same table, its columns for releases, Releases' tiles
  // and steps above it (its own table is gone from view).
  const relWas = $('grid').classList.contains('relmode');
  $('viewApps').hidden = v !== 'apps' && v !== 'updates';
  $('viewApps').classList.toggle('relmode', v === 'updates'); $('grid').classList.toggle('relmode', v === 'updates');
  // Its counts asked for first (review): the Rollout column says "…" while they come, not "-".
  if (v === 'updates') loadUpdates(false);
  // Sorted by a Releases column, the list goes back to by name outside it (those columns are hidden there).
  if (relWas && v !== 'updates' && typeof sortKey !== 'undefined' && ['rollout', 'older'].includes(sortKey)) { sortKey = 'name'; sortDesc = false; }
  // A Releases tile's filter stays in Releases (review 2.80.45): the plain list shows no tile pressed.
  if (relWas && v !== 'updates' && /^rel:/.test($('filter').value)) { $('filter').value = 'all'; if (typeof updateViewButtons === 'function') updateViewButtons(); }
  // Its tiles pressed as the filter is now (set by code meanwhile, the counts not read again).
  if (v === 'updates' && typeof updRows !== 'undefined' && updRows.length && typeof renderUpdTiles === 'function') { renderUpdTiles(); renderUpdates(); }
  if (relWas !== (v === 'updates') && typeof renderApps === 'function' && typeof apps !== 'undefined') renderApps();
  $('viewChecks').hidden = v !== 'checks';
  $('viewUpdates').hidden = true;
  $('viewScripts').hidden = v !== 'scripts';
  $('viewGroups').hidden = v !== 'groups';
  $('viewDevices').hidden = v !== 'devices';
  $('viewSoftware').hidden = v !== 'software';
  $('viewUninstalls').hidden = v !== 'uninstalls';
  if (v === 'uninstalls' && typeof openUninstalls === 'function') openUninstalls(false);
  if (v === 'software' && typeof openSoftware === 'function') openSoftware(false);
  if (v === 'devices' && typeof devShown === 'function') devShown();
  // Shown as "needs the connection" before: look again - it may have been set up since.
  if (v === 'groups' && (!groupsLoaded || $('viewGroups').classList.contains('noconn'))) loadGroups();
  if (v === 'scripts' && !scriptsLoaded) loadScripts();
  $('viewSettings').hidden = v !== 'settings';
  if (v === 'settings') showSettings();
  try { localStorage.setItem('view', v); } catch (e) { }
  navPush({ view: v });
}
// Settings' sections (2.80.36): Connection, Apps & defaults, Releases (with the nightly run, 2.80.47), Reports & alerts, Security, Storage,
// Diagnostics, About. -sec: one of them, or the last one shown.
let settingsSec = (() => { try { return localStorage.getItem('settingsSec') || 'connection'; } catch (e) { return 'connection'; } })();
function showSettings(sec) {
  if (sec) settingsSec = sec;
  // About is part of Help & diagnostics (2.80.40) - a link or a saved place that names it lands there.
  if (settingsSec === 'about') settingsSec = 'diagnostics';
  // The nightly run is part of Releases (2.80.47) - a link or a saved place that names it lands there, at its card.
  const toNightly = settingsSec === 'automation';
  if (toNightly) { settingsSec = 'updates'; requestAnimationFrame(() => { const c = $('runSchedule') && $('runSchedule').closest('.card'); if (c) c.scrollIntoView({ block: 'start' }); }); }
  if (!$('sec-' + settingsSec)) settingsSec = 'connection';
  if (!$('viewSettings').hidden || sec) showViewOnly('settings');
  for (const b of document.querySelectorAll('.subtab[data-sec]')) { const on = b.dataset.sec === settingsSec; b.setAttribute('aria-selected', String(on)); b.tabIndex = on ? 0 : -1; }
  for (const p of document.querySelectorAll('.setsec')) p.hidden = p.dataset.sec !== settingsSec;
  if (settingsSec === 'updates' && typeof loadUpdateRuns === 'function') loadUpdateRuns();
  if (settingsSec === 'connection' && typeof loadSignIn === 'function') loadSignIn();
  if (settingsSec === 'diagnostics' && typeof loadAbout === 'function') loadAbout();
  if (settingsSec === 'security' && typeof loadSecurity === 'function') loadSecurity();
  if (typeof syncNeeds === 'function') syncNeeds();
  try { localStorage.setItem('settingsSec', settingsSec); } catch (e) { }
}
// Switches to the Settings tab without going through showView again.
function showViewOnly(v) { if ($('viewSettings').hidden) showView(v); }
for (const b of document.querySelectorAll('.subtab[data-sec]')) b.addEventListener('click', () => showSettings(b.dataset.sec));
document.querySelector('.subtabs').addEventListener('keydown', e => {
  if (e.key !== 'ArrowRight' && e.key !== 'ArrowLeft') return;
  const tabs = [...document.querySelectorAll('.subtab[data-sec]')], i = tabs.findIndex(t => t.dataset.sec === settingsSec);
  const next = tabs[(i + (e.key === 'ArrowRight' ? 1 : tabs.length - 1)) % tabs.length];
  showSettings(next.dataset.sec); next.focus();
});
for (const b of document.querySelectorAll('.tab')) b.addEventListener('click', () => showView(b.dataset.view));
// Already on Settings: the banner's button would only scroll - it hides there.
new MutationObserver(() => { const b = $('bannerSettings'); if (b) b.hidden = !$('viewSettings').hidden; }).observe($('viewSettings'), { attributes: true, attributeFilter: ['hidden'] });
$('bannerSettings').addEventListener('click', () => { showSettings('connection'); $('guideReg').open = true; $('guideCard').scrollIntoView({ block: 'start' }); });

// ---------------------------------------------------------------- state
let state = null;
// The badge at the top says whether the connection really works: one small
// read from Intune when the app opens and after Save; Test connection sets it too.
function setBadge(state, text, detail) {
  const b = $('connBadge');
  b.className = 'conn ' + state; b.textContent = text;
  b.title = (detail ? detail + '\n' : '') + 'Click for Settings > Connection.';
  b.setAttribute('aria-label', text + (detail ? ' - ' + detail : ''));
}
async function checkConnection() {
  setBadge('busy', 'Checking connection...', 'Reading one app from Intune with the saved settings.');
  const r = await api('/api/connection-status');
  if (!r.ok) setBadge('error', 'Connection problem', r.error || '');
  else setBadge(r.state === 'none' ? 'none' : r.state, r.text, r.detail);
  // The setup guide folds once it is connected (2.57.0).
  if (typeof renderSetupSteps === 'function') renderSetupSteps();
}
$('connBadge').addEventListener('click', () => {
  // Not set up yet: the setup guide, step by step; set up: the connection fields and Test connection.
  if (state && !state.configured && !state.testMode) { showSettings('connection'); $('guideReg').open = true; $('guideCard').scrollIntoView({ block: 'start' }); return; }
  showSettings('connection'); $('fTenant').closest('.card').scrollIntoView({ block: 'start' }); $('btnTest').focus();
});

async function loadState() {
  const r = await api('/api/state');
  if (!r.ok) { toast(r.error || 'Could not read the app state.', true); return; }
  state = r;
  $('ver').textContent = 'v' + r.version;
  $('verMode').textContent = SERVER ? ' · Server' : ' · This PC';
  document.title = 'Intune App Catalog ' + r.version;
  // 2.80.14: What's new - once after an update (the version this browser saw last), a link to its changelog section.
  try {
    const seen = localStorage.getItem('ica.seenVersion');
    if (seen !== r.version) {
      localStorage.setItem('ica.seenVersion', r.version);
      if (seen) toast(`Updated to ${r.version} (from ${seen}).`, false, [{ label: "What's new", run: async () => { const o = await api('/api/open', { target: 'changelog', version: r.version }); if (!o.ok) toast(o.error || 'Could not open the changelog.', true); } }]);
    }
  } catch (e) { }
  if (r.testMode) setBadge('warn', 'TEST MODE', 'Graph answers come from a test file, not from a tenant. Started with INTUNE_CATALOG_TEST_GRAPH set - restart the app without it.');
  else if (!r.configured) setBadge('none', 'Not connected - set up', 'Nothing is read from or sent to Intune until the connection is set up - click for the setup guide.');
  else checkConnection();
  // 2.38.67: one banner on every page that needs the connection (not Home - Getting started says it - nor Settings,
  // where it is set up) instead of each page saying it in its own way.
  $('setupBanner').hidden = !!(r.testMode || r.configured);
  $('testBanner').hidden = !r.testMode;
  // Connection fields changed and not saved yet (a new certificate chosen, then an old one deleted): kept - only
  // whether they still differ from what's saved is worked out again.
  if ($('dirtyNote').hidden) { setFields(r.settings); setCertStatus(r.cert); } else updateDirty();
}

// Tooltips for icon buttons (2.50.0): the name and what it does - at once on keyboard focus, after a moment on
// pointing (the browser's own title came late, and never on focus). One element for the page, text only.
let itipEl = null, itipFor = null, itipTimer = 0;
function itipHide() { clearTimeout(itipTimer); if (itipFor) itipFor.removeAttribute('aria-describedby'); itipFor = null; if (itipEl) itipEl.hidden = true; }
function itipShow(b) {
  if (!b.isConnected || !b.dataset.itip) return;
  if (!itipEl) { itipEl = el('div', { class: 'itip', id: 'itip', role: 'tooltip', hidden: true }); document.body.append(itipEl); }
  itipEl.replaceChildren(el('strong', { text: b.dataset.itip }), b.dataset.itipmore ? el('span', { id: 'itipmore', text: b.dataset.itipmore }) : '');
  itipEl.hidden = false; itipFor = b;
  // Its name is the button's own label already (2.50.0): only what it does is read as its description.
  if (b.dataset.itipmore) b.setAttribute('aria-describedby', 'itipmore');
  const r = b.getBoundingClientRect(), t = itipEl.getBoundingClientRect();
  const above = r.top - t.height - 8 >= 8;
  itipEl.style.left = Math.max(8, Math.min(r.left + r.width / 2 - t.width / 2, innerWidth - t.width - 8)) + 'px';
  itipEl.style.top = (above ? r.top - t.height - 8 : r.bottom + 8) + 'px';
}
document.addEventListener('pointerover', e => {
  const b = e.target.closest && e.target.closest('[data-itip]');
  if (b === itipFor) return;
  itipHide(); if (b && e.pointerType !== 'touch') itipTimer = setTimeout(() => itipShow(b), 350);
});
document.addEventListener('focusin', e => { const b = e.target.closest && e.target.closest('[data-itip]'); itipHide(); if (b && b.matches(':focus-visible')) itipShow(b); });
document.addEventListener('focusout', () => itipHide());
document.addEventListener('keydown', e => { if (e.key === 'Escape' && itipFor) itipHide(); }, true);
document.addEventListener('click', () => itipHide(), true);
addEventListener('scroll', () => itipHide(), true);
// A button whose text changes (to "Done") keeps the width it had (2.38.129): the footer beside it doesn't shift.
function keepWidth(b) { if (b && !b.classList.contains('keepw')) { b.style.setProperty('--keepw', Math.ceil(b.getBoundingClientRect().width) + 'px'); b.classList.add('keepw'); } }

// ---------------------------------------------------------------- loading placeholders
// Grey shimmering rows in a table body (or list) while its content is read - the layout doesn't jump when it arrives.
// A part waiting for Intune (2.80.20): busy for screen readers (aria-busy), and after 5 seconds a line under it with the
// time so far - Intune can take half a minute for a device's inventory, and placeholders alone looked like a page that
// hangs. done() (returned) takes both off; a part whose placeholders are replaced ends by itself (skeleton below).
function readingFrom(target, what = 'Intune') {
  if (!target) return () => {};
  // Read again before the last read ended (another device, a group opened anew): the earlier one ends here.
  if (target._readingDone) target._readingDone();
  const host = target.closest('.tablewrap') || target.closest('table') || target;
  target.setAttribute('aria-busy', 'true');
  const t0 = Date.now(); let note = null, over = false;
  const done = () => { if (over) return; over = true; clearInterval(tick); target.removeAttribute('aria-busy'); if (note) note.remove(); if (target._readingDone === done) target._readingDone = null; };
  const tick = setInterval(() => {
    if (!target.isConnected) { done(); return; }
    const sec = Math.round((Date.now() - t0) / 1000); if (sec < 5) return;
    if (!note) { note = el('p', { class: 'muted small slownote', role: 'status' }); host.after(note); }
    note.textContent = `Still reading from ${what} - a large one takes a while (${sec} s).`;
  }, 1000);
  target._readingDone = done;
  return done;
}

function skeleton(target, cols = 4, rows = 5) {
  if (!target) return;
  // Busy until the placeholders are replaced (2.80.20) - every part shown with them, without a call at each place.
  const done = readingFrom(target);
  const mo = new MutationObserver(() => { if (!target.querySelector('.skel')) { mo.disconnect(); done(); } });
  setTimeout(() => mo.observe(target, { childList: true }), 0);
  const bar = i => el('span', { class: 'sk w' + (i % 4) });
  if (target.tagName === 'TBODY') target.replaceChildren(...Array.from({ length: rows }, (_, r) => el('tr', { class: 'skel', 'aria-hidden': 'true' }, ...Array.from({ length: cols }, (_, c) => el('td', {}, bar(r + c))))));
  else target.replaceChildren(...Array.from({ length: rows }, (_, r) => el('li', { class: 'skel', 'aria-hidden': 'true' }, bar(r), el('span', { class: 'sk w3' }))));
}

// The tile row while it loads (2.38.15): placeholder tiles take its place from the start, so the page below doesn't
// drop by a tile's height when the numbers come in.
function tileSkeleton(target, n = 3) {
  if (!target || target.children.length) return;
  target.hidden = false;
  target.replaceChildren(...Array.from({ length: n }, () => el('div', { class: 'stat skel', 'aria-hidden': 'true' }, el('span', { class: 'n', text: '–' }), el('span', { class: 'l' }, el('span', { class: 'sk w2' })))));
}

// One date format everywhere: 2026-11-15 14:52 (24 hours); "Today 14:52" / "Yesterday 14:52" for the last two days.
function fmtWhen(v) {
  const d = v instanceof Date ? v : new Date(v); if (isNaN(d)) return String(v || '');
  const p = n => String(n).padStart(2, '0'), hm = `${p(d.getHours())}:${p(d.getMinutes())}`, day = x => x.toDateString();
  if (day(d) === day(new Date())) return `Today ${hm}`;
  if (day(d) === day(new Date(Date.now() - 864e5))) return `Yesterday ${hm}`;
  return `${d.getFullYear()}-${p(d.getMonth() + 1)}-${p(d.getDate())} ${hm}`;
}

// 2.80.31: text cut with "..." gets the room its table has to spare. The stylesheet caps names, second lines and note
// pills (in parts of the window) so a table stays inside its box on any window - on a wide one that cut them with space
// left over. After a table is drawn, and when its box changes size, each cut one is let out (the shortest first) as long
// as the table still fits its box and the page doesn't scroll sideways. Rows stay one line: only the caps move.
const relaxBoxes = new WeakSet();
function relaxCuts(table) {
  if (!table || !table.isConnected || !table.offsetParent) return;
  const box = table.closest('.tablewrap'); if (!box) return;
  table._relaxAt = Date.now();
  for (const e of table.querySelectorAll('[data-relaxed]')) { e.style.maxWidth = ''; delete e.dataset.relaxed; }
  const fits = () => box.scrollWidth <= box.clientWidth + 1 && document.documentElement.scrollWidth <= innerWidth + 1;
  if (!fits()) return;
  // Sweep 2.80.32: by column, not one by one - every cut text of one kind in one column let out together (the cap is
  // the same for all of them), so a list of hundreds of rows takes a few layouts, not hundreds.
  // A table shares its room out anew with each column let out - one that got nothing may fit after the others: twice.
  for (let pass = 0; pass < 2; pass++) {
  let moved = false;
  const groups = new Map();
  for (const e of table.querySelectorAll('tbody *')) {
    if (e.scrollWidth <= e.clientWidth + 1 || !e.offsetParent || getComputedStyle(e).textOverflow !== 'ellipsis' || !e.textContent.trim()) continue;
    const td = e.closest('td'), k = `${td ? td.cellIndex : -1}|${e.tagName}|${e.className}`;
    if (!groups.has(k)) groups.set(k, []);
    groups.get(k).push(e);
  }
  const need = els => Math.max(...els.map(e => e.scrollWidth - e.clientWidth));
  for (const els of [...groups.values()].sort((x, y) => need(x) - need(y))) {
    const was = Math.max(...els.map(e => e.clientWidth)), full = Math.max(...els.map(e => e.scrollWidth));
    const set = v => { for (const e of els) { e.style.maxWidth = v; if (v) e.dataset.relaxed = '1'; else delete e.dataset.relaxed; } };
    const before = els.map(e => e.style.maxWidth);
    const back = () => els.forEach((e, i) => { e.style.maxWidth = before[i]; if (before[i]) e.dataset.relaxed = '1'; else delete e.dataset.relaxed; });
    set('none');
    // A fixed width (a pill of one size) doesn't grow - left as it was.
    if (Math.max(...els.map(e => e.clientWidth)) <= was) { back(); continue; }
    if (fits()) { moved = true; continue; }
    // Not all of it: as much as the box has room for (a few halving steps).
    let lo = was, hi = full;
    for (let i = 0; i < 6 && hi - lo > 4; i++) { const mid = Math.floor((lo + hi) / 2); set(mid + 'px'); if (fits()) lo = mid; else hi = mid; }
    if (lo > was + 4) { set(lo + 'px'); moved = true; } else back();
    if (!fits()) back();
  }
  if (!moved) break;
  }
}
// The side panel shown, hidden or resized (sweep 2.80.68): the Apps list's texts let out for its width before go back at once and
// are measured again - on a slower machine the list kept them and ran 324px past its box with the panel open.
function relaxOnPanel() {
  const p = document.getElementById('appPanel'); if (!p || p._relaxWatch) return; p._relaxWatch = true;
  const reset = () => { const g = document.getElementById('grid'); if (!g) return; for (const e of g.querySelectorAll('[data-relaxed]')) { e.style.maxWidth = ''; delete e.dataset.relaxed; } relaxSoon(g); };
  if (typeof MutationObserver === 'function') new MutationObserver(reset).observe(p, { attributes: true, attributeFilter: ['hidden'] });
  if (typeof ResizeObserver === 'function') new ResizeObserver(reset).observe(p);
}
function relaxSoon(table) {
  if (!table) return;
  if (table.id === 'grid') relaxOnPanel();
  // The drawing it follows also wakes the watcher below - that one waits, this one runs (sweep 2.80.32: twice per draw).
  table._relaxAt = Date.now(); clearTimeout(table._relaxT);
  requestAnimationFrame(() => relaxCuts(table));
  const box = table.closest('.tablewrap');
  if (box && !relaxBoxes.has(box)) {
    relaxBoxes.add(box);
    // Again when its box changes size (the window, a side panel) or its cells change after drawing (counts read later).
    // Within 300 ms of a relax: put off to after them, not dropped (sweep 2.80.68: the side panel opening right after a
    // click's redraw kept the texts let out for the wide list - it ran 324px past its box on a slower machine).
    const again = () => { const since = Date.now() - (table._relaxAt || 0); clearTimeout(table._relaxT); table._relaxT = setTimeout(() => relaxCuts(table), since < 300 ? 320 - since : 120); };
    if (typeof ResizeObserver === 'function') new ResizeObserver(again).observe(box);
    if (typeof MutationObserver === 'function') new MutationObserver(again).observe(table, { childList: true, subtree: true, characterData: true });
    // A column shown or hidden (View options, 2.80.47): the room it frees goes to the cut texts - its class changes, not its size.
    // Not held back by a drawing just before (the watcher's 300 ms): the class changes once, its relax always follows.
    if (typeof MutationObserver === 'function') new MutationObserver(() => { clearTimeout(table._relaxT); table._relaxT = setTimeout(() => relaxCuts(table), 120); }).observe(table, { attributes: true, attributeFilter: ['class'] });
  }
}

// 2.80.41: buttons of one group in a dialog are one width - a list's row buttons (Reports, Remove, More sources) and the
// row of buttons at a dialog's foot. Measured when the dialog opens (and when a list is drawn again); never wider than
// 240 px, and only where every button of the group is shown - one that wraps or is hidden leaves the group as it is.
// A set of buttons one width (2.80.44: Home's Needs attention - their main buttons line up, one under the other).
// A button that grows after it was measured (its font came in later, its label changed) has the group measured again -
// CI's slower font load left one 2 px wider than the rest (2.80.44).
const eqWatch = typeof ResizeObserver === 'function' ? new ResizeObserver(es => {
  const redo = new Set();
  for (const e of es) { const b = e.target, m = parseFloat(b.style.minWidth) || 0; if (b._eqRedo && m && Math.ceil(b.getBoundingClientRect().width) > m + 0.5) redo.add(b._eqRedo); }
  if (redo.size) requestAnimationFrame(() => { for (const f of redo) f(); });
}) : null;
const eqWatchAll = (bs, redo) => { for (const b of bs) { b._eqRedo = redo; if (eqWatch) eqWatch.observe(b); } };
// A field's placeholder is read in full (2.80.46): a field narrower than its hint gets the hint's width - never more than
// the room it is in. Fields added later (dialogs, lists drawn again) too.
const phCanvas = document.createElement('canvas').getContext('2d');
function fitPlaceholder(i) {
  if (!i.placeholder || i._phFit === i.placeholder) return; i._phFit = i.placeholder;
  const cs = getComputedStyle(i); phCanvas.font = `${cs.fontStyle} ${cs.fontWeight} ${cs.fontSize} ${cs.fontFamily}`;
  const need = Math.ceil(phCanvas.measureText(i.placeholder).width + (parseFloat(cs.paddingLeft) || 0) + (parseFloat(cs.paddingRight) || 0) + (parseFloat(cs.borderLeftWidth) || 0) + (parseFloat(cs.borderRightWidth) || 0) + (i.type === 'search' ? 22 : 4));
  i.style.minWidth = `min(${need}px, 100%)`;
}
function fitPlaceholders(root) { for (const i of (root || document).querySelectorAll('input[placeholder], textarea[placeholder]')) fitPlaceholder(i); }
let phSoon = 0;
new MutationObserver(list => { if (phSoon) return;
  // Not for the colours under a script field (each key redraws them - review 2.80.47).
  if (list.every(m => { const t = m.target.nodeType === 1 ? m.target : m.target.parentElement; return t && t.closest && t.closest('pre.hl'); })) return;
  phSoon = requestAnimationFrame(() => { phSoon = 0; fitPlaceholders(); }); }).observe(document.documentElement, { subtree: true, childList: true, attributes: true, attributeFilter: ['placeholder'] });
if (document.fonts && document.fonts.ready) document.fonts.ready.then(() => { for (const i of document.querySelectorAll('input[placeholder], textarea[placeholder]')) i._phFit = ''; fitPlaceholders(); });
// A back or forth button with an arrow drawn in its middle (2.80.49): a text "‹" sat on the font's baseline, low.
function navArrowBtn(dir, label, title, onclick, disabled) {
  const b = el('button', { type: 'button', class: 'btn small navbtn', 'aria-label': label, title: title || label, disabled: disabled || null, onclick });
  b.innerHTML = `<svg class="navarrow" viewBox="0 0 16 16" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="${dir < 0 ? 'M10 3.5 5.5 8l4.5 4.5' : 'M6 3.5 10.5 8 6 12.5'}"/></svg>`;
  return b;
}
// 2.80.50: one window that lists the ways to do a thing (Remove, Groups, Send to Intune), each with what it does and its
// button - greyed with the reason where it can't apply. A click closes it and runs that way. items: { title, text, label,
// run, off (why not), danger } or { head } for a heading between them.
function openChoices({ title, sub, items }) {
  const d = $('dlgChoose');
  $('chTitle').textContent = title; $('chSub').textContent = sub || ''; $('chSub').hidden = !sub;
  $('chList').replaceChildren(...items.filter(Boolean).map(x => x.head ? el('li', { class: 'chhead', text: x.head })
    : el('li', {}, el('div', { class: 'reptext' }, el('b', { text: x.title }), el('span', { class: 'muted', text: x.text }), x.off ? el('span', { class: 'muted small', text: x.off }) : ''),
      el('button', { type: 'button', class: 'btn small' + (x.danger ? ' danger' : ''), text: x.label, disabled: x.off ? true : null, title: x.off || '', 'data-choice': x.key || null, onclick: () => { d.close(); x.run(); } }))));
  d.showModal();
  const first = d.querySelector('#chList button:not(:disabled)'); if (first) first.focus();
}
function equalizeGroup(bs, cap = 240) {
  const all = bs;
  bs = bs.filter(b => b.offsetParent !== null);
  for (const b of bs) b.style.minWidth = '';
  if (bs.length < 2) return;
  const w = Math.max(...bs.map(b => Math.ceil(b.getBoundingClientRect().width)));
  if (w <= cap) { for (const b of bs) b.style.minWidth = w + 'px'; eqWatchAll(bs, () => equalizeGroup(all, cap)); }
}
if (document.fonts && document.fonts.ready) document.fonts.ready.then(() => { for (const d of document.querySelectorAll('dialog[open]')) equalizeButtons(d); });
function equalizeButtons(root) {
  if (!root) return;
  const groups = [...root.querySelectorAll('.replist, .actions, .toolbar.tight')];
  for (const g of groups) {
    const bs = g.classList.contains('replist') ? [...g.querySelectorAll(':scope > li > .btn')] : [...g.querySelectorAll(':scope > .btn')];
    const shown = bs.filter(b => b.offsetParent !== null && !b.classList.contains('iconbtn'));
    for (const b of bs) b.style.minWidth = '';
    if (shown.length < 2) continue;
    const w = Math.max(...shown.map(b => Math.ceil(b.getBoundingClientRect().width)));
    if (w > 240) continue;
    for (const b of shown) b.style.minWidth = w + 'px';
    eqWatchAll(shown, () => equalizeButtons(root));
  }
}
// Settings too (2.80.46): its section's button rows one width each - again when a button shows or goes (Grant consent...).
let eqSetSoon = 0;
new MutationObserver(() => { if (eqSetSoon || $('viewSettings').hidden) return; eqSetSoon = requestAnimationFrame(() => { eqSetSoon = 0; const sec = document.querySelector('#viewSettings .setsec:not([hidden])'); if (sec) equalizeButtons(sec); }); })
  .observe($('viewSettings'), { subtree: true, childList: true, attributes: true, attributeFilter: ['hidden', 'class'] });
new MutationObserver(list => { for (const m of list) if (m.target.tagName === 'DIALOG' && m.target.open) requestAnimationFrame(() => equalizeButtons(m.target)); })
  .observe(document.body, { subtree: true, attributes: true, attributeFilter: ['open'] });
