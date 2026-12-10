// Intune App Catalog - layout tests (2.57.0): boxes that touch. Every visible field, button, chip, pill, card and table
// keeps at least -min- px from the next one - joined groups (button groups, the number rows, tabs) and table cells
// aside, and only what is really seen (not scrolled away, not under a header, not in a closed dialog).
window.__gapProbe = (min = 4) => {
  const SEL = 'input:not([type=checkbox]):not([type=radio]):not([type=hidden]), select, textarea, button.btn, .chip, .pill, .wchip, .card, .panel, .tablewrap, .apppanel, .gcard, .hcard, .banner';
  const JOINED = '.btngroup, .where, .segmented, .seg, [role=tablist], .tabs, .stabs, .aptabs';
  const fixedUp = e => { for (let x = e; x && x !== document.body; x = x.parentElement) { const p = getComputedStyle(x).position; if (p === 'fixed' || p === 'absolute' || p === 'sticky') return true; if (x.tagName === 'DIALOG' && !x.open) return true; } return false; };
  const els = [...document.querySelectorAll(SEL)].filter(e => { if (!e.offsetParent && getComputedStyle(e).position !== 'fixed') return false; const r = e.getBoundingClientRect(); if (!(r.width > 4 && r.height > 4 && r.bottom > 0 && r.top < innerHeight) || fixedUp(e) || e.closest('table')) return false;
    // Inside what its scrolling box shows - not scrolled away under a header.
    for (let x = e.parentElement; x && x !== document.body; x = x.parentElement) { const o = getComputedStyle(x); if (/(auto|scroll|hidden)/.test(o.overflowY + o.overflowX)) { const c = x.getBoundingClientRect(); if (r.top < c.top - 1 || r.bottom > c.bottom + 1 || r.left < c.left - 1 || r.right > c.right + 1) return false; } }
    // Seen, not under a sticky header or a scrolled-away part: the element at its middle is it, or inside it.
    const at = document.elementFromPoint(Math.min(innerWidth - 1, r.left + r.width / 2), Math.min(innerHeight - 1, r.top + r.height / 2)); return !!at && (at === e || e.contains(at) || at.contains(e)); });
  const boxes = els.map(e => [e, e.getBoundingClientRect()]);
  const name = e => (e.id ? '#' + e.id : e.tagName.toLowerCase()) + '.' + [...e.classList].slice(0, 2).join('.') + ' "' + (e.textContent || e.placeholder || '').trim().slice(0, 18) + '"';
  const bad = [];
  for (let i = 0; i < boxes.length; i++) for (let j = i + 1; j < boxes.length; j++) {
    const [a, ra] = boxes[i], [b, rb] = boxes[j];
    if (a.contains(b) || b.contains(a)) continue;
    const ja = a.closest(JOINED); if (ja && ja === b.closest(JOINED)) continue;
    const dx = Math.max(rb.left - ra.right, ra.left - rb.right), dy = Math.max(rb.top - ra.bottom, ra.top - rb.bottom);
    if (dx < min && dy < min) bad.push(`${Math.round(Math.max(dx, dy))}px ${name(a)} / ${name(b)}`);
  }
  return bad;
};
