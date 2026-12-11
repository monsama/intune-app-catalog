// Intune App Catalog - web interface: minimize, maximize and close in every dialog's top right corner, as in the
// other NOBS apps. A minimized dialog keeps what was typed in it and waits as a chip at the bottom right (its name
// restores it, x closes it); maximized it fills the window. A dialog moves by its title, and a double-click on the
// title maximizes it. Close goes through the dialog's own "cancel" (unsaved changes, a running step), as Escape does.
'use strict';

const wcNo = new Set(['dlgAsk', 'dlgPalette', 'dlgRun']);
const wcSvg = p => `<svg viewBox="0 0 24 24" width="12" height="12" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${p}</svg>`;
const wcIcon = { min: wcSvg('<path d="M5 12h14"/>'), max: wcSvg('<rect x="4.5" y="4.5" width="15" height="15" rx="1"/>'), restore: wcSvg('<rect x="8" y="4" width="12" height="12" rx="1"/><path d="M4 8v12h12"/>'), close: wcSvg('<path d="M6 6l12 12M18 6L6 18"/>') };
const wcTitle = d => { const h = d.querySelector('h2'); return (h && h.textContent.trim()) || d.getAttribute('aria-label') || 'Dialog'; };

// Closing "like Escape": the dialog's cancel handlers may say no (unsaved changes, a step still running).
function wcClose(d) {
  if (d.classList.contains('minimized')) wcRestore(d);
  const ev = new Event('cancel', { cancelable: true });
  if (d.dispatchEvent(ev)) d.close();
}
function wcMax(d, on = !d.classList.contains('maxed')) {
  d.classList.toggle('maxed', on);
  if (on) wcUnplace(d);
  const b = d.querySelector('.wctl .wc-max'); if (!b) return;
  b.title = on ? 'Restore' : 'Maximize'; b.setAttribute('aria-label', b.title); b.innerHTML = on ? wcIcon.restore : wcIcon.max;
}
// Minimized = closed but kept: the page works while it waits. Its "close" isn't passed on, so nothing tidies up after it.
function wcMinimize(d) { d.classList.add('minimized'); d.close(); wcTray(); }
function wcRestore(d) { d.classList.remove('minimized'); if (!d.open) d.showModal(); wcTray(); d.dispatchEvent(new Event('wcrestore')); }
// Opening a dialog that waits minimized brings it back as it was - never refilled over what's in it (a half-edited app,
// a deploy still running). The opener stops when this says true.
function wcResume(id) {
  const d = document.getElementById(id);
  if (!d || !d.classList.contains('minimized')) return false;
  wcRestore(d);
  toast(`${wcTitle(d)} was minimized - here it is, as you left it. Close it to open it for something else.`);
  return true;
}
window.addEventListener('close', e => { if (e.target instanceof HTMLDialogElement && e.target.classList.contains('minimized')) e.stopImmediatePropagation(); }, true);
// A minimized dialog the app opens again (its button, Ctrl+K) is simply restored.
const wcShow = HTMLDialogElement.prototype.showModal;
// Modal dialogs in the order they were opened - the last one is on top (the page order says nothing about that).
const wcStack = [];
HTMLDialogElement.prototype.showModal = function () { const was = this.classList.contains('minimized'); this.classList.remove('minimized'); if (!this.open) { wcShow.call(this); const i = wcStack.indexOf(this); if (i >= 0) wcStack.splice(i, 1); wcStack.push(this); } if (was) wcTray(); else wcTrayTop();
  // Sweep 2.64.0: the toast, the send cards and the run card go into this dialog now that it is on top - placed before, they
  // went into the one under it, behind this one's backdrop.
  if (typeof placeToast === 'function' && !$('toast').hidden) placeToast(); if (typeof placeSendStack === 'function') placeSendStack(); if (typeof placeRunCard === 'function') placeRunCard(); };
window.addEventListener('close', e => { const i = wcStack.indexOf(e.target); if (i >= 0) wcStack.splice(i, 1); }, true);
// The chips stay usable while another dialog is open: an open modal dialog makes the rest of the page inert, so the
// tray goes into the topmost one (and back to the page when none is open).
function wcTrayTop() {
  const t = document.getElementById('dlgTray'); if (!t) return;
  const top = wcStack.filter(d => d.open && d.matches(':modal')).pop();
  const host = top || document.body;
  if (t.parentElement !== host) host.append(t);
}
window.addEventListener('close', () => setTimeout(wcTrayTop, 0), true);

function wcTray() {
  let tray = document.getElementById('dlgTray');
  const mins = [...document.querySelectorAll('dialog.minimized')];
  if (!mins.length) { if (tray) tray.remove(); return; }
  if (!tray) { tray = el('div', { id: 'dlgTray', role: 'group', 'aria-label': 'Minimized windows' }); document.body.appendChild(tray); }
  tray.replaceChildren(...mins.map(d => el('span', { class: 'tray-chip' },
    el('button', { type: 'button', class: 'tray-open', text: wcTitle(d), title: `${wcTitle(d)}: restore`, onclick: () => wcRestore(d) }),
    el('button', { type: 'button', class: 'tray-x', text: '×', title: 'Close', 'aria-label': `Close ${wcTitle(d)}`, onclick: () => wcClose(d) }))));
  wcTrayTop();
}

// Moved by position (left/top), not a transform: a transform would make the dialog the frame of everything fixed inside it (the tray).
function wcPlace(d, left, top) { Object.assign(d.style, { margin: '0', left: left + 'px', top: top + 'px', right: 'auto', bottom: 'auto' }); }
function wcUnplace(d) { for (const k of ['margin', 'left', 'top', 'right', 'bottom', 'transform']) d.style[k] = ''; }
function wcMovable(d, head) {
  head.classList.add('movable');
  head.addEventListener('pointerdown', e => {
    if (e.button !== 0 || d.classList.contains('maxed') || e.target.closest('button, input, select, textarea, a, .wctl') || matchMedia('(max-width: 760px)').matches) return;
    e.preventDefault();
    const r0 = d.getBoundingClientRect(), sx = e.clientX, sy = e.clientY;
    head.setPointerCapture(e.pointerId);
    // Pinned to a place only once it is really moved (2.54.1): a click on the title left it fixed there, and it no longer
    // stayed in the middle when the window got smaller.
    let moved = false;
    const move = ev => {
      if (!moved && Math.abs(ev.clientX - sx) + Math.abs(ev.clientY - sy) < 4) return;
      moved = true;
      // The title stays reachable: its top inside the window, some of it across.
      let l = r0.left + ev.clientX - sx, t = r0.top + ev.clientY - sy;
      l = Math.min(Math.max(l, 140 - r0.width), innerWidth - 140); t = Math.min(Math.max(t, 0), innerHeight - 48);
      wcPlace(d, l, t);
    };
    const up = () => { head.removeEventListener('pointermove', move); head.removeEventListener('pointerup', up); head.removeEventListener('pointercancel', up); };
    head.addEventListener('pointermove', move); head.addEventListener('pointerup', up); head.addEventListener('pointercancel', up);
  });
  // Only where Maximize is offered (2.38.71): a small dialog maximized by a double-click had no way shown back.
  head.addEventListener('dblclick', e => { const mx = d.querySelector(':scope > .wctl .wc-max'); if (mx && !mx.hidden && !e.target.closest('button, input, select, textarea, a, .wctl')) wcMax(d); });
  // Each opening starts in the middle again, at its normal size.
  d.addEventListener('close', () => { if (!d.classList.contains('minimized')) { wcUnplace(d); wcMax(d, false); } });
}

// The browser window made smaller or larger (2.54.1): a moved window stays inside it - and one that fills most of it
// goes back to the middle, as it was before it was moved.
addEventListener('resize', () => {
  for (const d of document.querySelectorAll('dialog[open].haswctl')) {
    if (!d.style.left || d.classList.contains('maxed')) continue;
    const r = d.getBoundingClientRect();
    if (r.width > innerWidth - 80 || r.height > innerHeight - 40) { wcUnplace(d); continue; }
    wcPlace(d, Math.min(Math.max(r.left, 0), innerWidth - r.width), Math.min(Math.max(r.top, 0), innerHeight - r.height));
  }
});
// Minimize, maximize and close, and moving by the title - for every dialog, also one made later (wcSetup).
function wcSetup(d) {
  if (wcNo.has(d.id) || d.classList.contains('haswctl')) return;
  const strip = el('span', { class: 'wctl' });
  strip.innerHTML = `<button type="button" class="wc-min" title="Minimize" aria-label="Minimize">${wcIcon.min}</button><button type="button" class="wc-max" title="Maximize" aria-label="Maximize">${wcIcon.max}</button><button type="button" class="wc-close" title="Close (Esc)" aria-label="Close">${wcIcon.close}</button>`;
  strip.querySelector('.wc-min').addEventListener('click', () => wcMinimize(d));
  strip.querySelector('.wc-max').addEventListener('click', () => wcMax(d));
  // A small dialog has nothing to gain from filling the window (2.38.67) - only the wide ones offer Maximize.
  if (!d.classList.contains('wide') && !d.classList.contains('addapps')) strip.querySelector('.wc-max').hidden = true;
  strip.querySelector('.wc-close').addEventListener('click', () => wcClose(d));
  // Last in the dialog: opening it focuses its first field, not Minimize.
  d.classList.add('haswctl'); d.append(strip);
  // A long dialog scrolls (the editor with a section open): the buttons stay in its top right corner, in sight.
  d.addEventListener('scroll', () => { strip.style.top = (10 + d.scrollTop) + 'px'; }, { passive: true });
  d.addEventListener('close', () => { strip.style.top = ''; });
  const head = d.querySelector('.addhead, .trayhead') || d.querySelector('h2');
  if (head) { head.classList.add('wtitle'); wcMovable(d, head); }
  wcBody(d);
}
// 2.38.80: a window scrolls its middle only - between its title and its buttons, as the app editor does (2.38.75).
// Its scrollbar sits inside the window, under its close button; the title and the buttons stay in view. The editor
// (its own), Add apps (its sections scroll), the command palette and the job tray are left as they are.
function wcBody(d) {
  if (d.id === 'dlgApp' || d.matches('.addapps, .palette, .tray, .haswbody')) return;
  const others = [...d.children].filter(c => !c.matches('.wctl, .sendstack, #dlgTray'));
  const host = others.length === 1 && others[0].tagName === 'FORM' ? others[0] : d;
  const kids = [...host.children].filter(c => !c.matches('.wctl, .sendstack, #dlgTray'));
  const first = kids[0] && kids[0].matches('h2, .addhead, .trayhead') ? kids[0] : null;
  const last = kids.length > 1 && kids[kids.length - 1].matches('.actions') ? kids[kids.length - 1] : null;
  const mid = kids.filter(c => c !== first && c !== last);
  if (!mid.length) return;
  const body = el('div', { class: 'wbody' });
  mid[0].before(body); body.append(...mid);
  d.classList.add('haswbody');
  // Opening it focuses its first field, as before - not the scrolling middle (Chrome makes a scroller focusable, and
  // the browser gave it the focus with a frame around it).
  new MutationObserver(() => { if (!d.open) return; queueMicrotask(() => {
    // The scrolling middle, or a scrollable box in it (a table's wrapper) that the browser picked first.
    const at = document.activeElement;
    if (at !== body && !(body.contains(at) && !at.matches('input, select, textarea, button, a[href]'))) return;
    const vis = e => !e.disabled && e.offsetParent;
    // A field first, then whatever else takes the focus (a scrollable table only as the last choice).
    const t = [...body.querySelectorAll('input:not([type=hidden]):not([type=checkbox]):not([type=radio]), select, textarea')].find(vis)
      || [...body.querySelectorAll('input, button, a[href], [tabindex]:not([tabindex="-1"])')].find(vis)
      || [...d.querySelectorAll('.actions button')].find(e => !e.disabled && e.offsetParent);
    if (t) t.focus({ preventScroll: true });
  }); }).observe(d, { attributes: true, attributeFilter: ['open'] });
}
for (const d of document.querySelectorAll('dialog')) wcSetup(d);
window.wcSetup = wcSetup;
