/*
 * XOrder layout check. Paste into the page (or load it) and call:
 *   xorderCheck({ lang: 'ar' })      // the language you expect; optional
 * Reads the page only: no clicks, no writes. Returns a plain object.
 *
 *  pageScroll  the page itself scrolls sideways, and which elements cause it
 *  clipped     controls cut by the screen edge or by a box that hides overflow
 *  small       controls under 44 x 44 (inline text links are counted apart)
 *  direction   wrong lang/dir on <html>, or an overlay with another direction
 *  numbers     phone, code, e-mail, URL, amount in Arabic text:
 *              reversed  = characters really drawn in the wrong order (defect)
 *              unisolated = drawn right today, but nothing protects it (risk)
 *  overlap     two controls drawn on top of each other
 */
(function (root) {
  const CONTROL = 'button,a[href],input:not([type=hidden]),select,textarea,summary,[role=button],[role=tab],[role=menuitem],[role=switch],[role=checkbox],[role=radio],[role=combobox]'
  const OVERLAY = 'dialog[open],[role=dialog],[role=alertdialog],[role=menu],[role=listbox],[role=tooltip],[popover]'
  const TOKEN = /[^\s@]+@[^\s@]+\.[a-z]{2,}|https?:\/\/\S+|\+?\d[\d\s().-]{6,}\d|[A-Za-z]{2,}\d*-\d[\w-]*|\d+(?:[.,:/-]\d+)+/g

  const cs = (el) => getComputedStyle(el)
  const visible = (el) => {
    const r = el.getBoundingClientRect()
    if (r.width < 2 || r.height < 2) return false
    return el.checkVisibility ? el.checkVisibility({ checkOpacity: true, checkVisibilityCSS: true }) : cs(el).visibility === 'visible'
  }
  const name = (el) => {
    const cls = typeof el.className === 'string' ? el.className.trim().split(/\s+/).slice(0, 3).join('.') : ''
    const text = (el.getAttribute('aria-label') || el.innerText || el.placeholder || el.name || '').trim().replace(/\s+/g, ' ').slice(0, 40)
    return el.tagName.toLowerCase() + (el.id ? '#' + el.id : '') + (cls ? '.' + cls : '') + (text ? ' "' + text + '"' : '')
  }
  const box = (r) => [Math.round(r.left), Math.round(r.top), Math.round(r.width), Math.round(r.height)]
  // The nearest ancestor that hides or scrolls sideways, body and html excluded.
  const holder = (el) => {
    for (let p = el.parentElement; p && p !== document.body && p !== document.documentElement; p = p.parentElement) {
      if (cs(p).overflowX !== 'visible') return p
      if (cs(p).position === 'fixed') return null
    }
    return null
  }
  const scrolls = (el) => /auto|scroll/.test(cs(el).overflowX)
  const pinned = (el) => { for (let p = el; p && p !== document.body; p = p.parentElement) if (/fixed|sticky/.test(cs(p).position)) return true; return false }
  // The page's own left and right edge, right also when it is scrolled sideways.
  const edges = () => { const r = document.documentElement.getBoundingClientRect(); return [r.left, r.right] }

  function pageScroll() {
    const d = document.documentElement
    const w = d.clientWidth
    const extra = Math.max(d.scrollWidth, document.body ? document.body.scrollWidth : 0) - w
    // overflow-x hidden on body/html hides the bar but still cuts the content
    const hidden = [d, document.body].some((e) => /hidden|clip/.test(cs(e).overflowX))
    const [L, R] = edges()
    const causes = []
    for (const el of document.body.querySelectorAll('*')) {
      const r = el.getBoundingClientRect()
      if (r.width < 2 || r.height < 2 || (r.right <= R + 1 && r.left >= L - 1)) continue
      if (!visible(el) || holder(el) || cs(el).position === 'fixed') continue
      if ([...el.children].some((c) => { const q = c.getBoundingClientRect(); return q.right > R + 1 || q.left < L - 1 })) continue
      causes.push({ el: name(el), box: box(r) })
    }
    return { scrolls: extra > 1, extraPx: Math.max(0, extra), overflowHiddenOnRoot: hidden, causes: causes.slice(0, 15) }
  }

  function clipped(controls) {
    const [L, R] = edges()
    const out = []
    for (const el of controls) {
      const r = el.getBoundingClientRect()
      // A bar that stays on screen (sticky footer, fixed bar) must be on screen whole.
      if (pinned(el) && r.top < innerHeight && r.bottom > innerHeight + 1) out.push({ el: name(el), box: box(r), by: 'bottom of the screen', cutPx: Math.round(r.bottom - innerHeight) })
      const h = holder(el)
      if (!h) {
        if ((r.right > R + 1 && r.left < R) || (r.left < L - 1 && r.right > L)) out.push({ el: name(el), box: box(r), by: 'screen edge' })
      } else if (!scrolls(h)) {
        const p = h.getBoundingClientRect()
        const cut = Math.max(r.right - p.right, p.left - r.left)
        if (cut > 1 && r.left < p.right && r.right > p.left) out.push({ el: name(el), box: box(r), by: name(h), cutPx: Math.round(cut) })
      }
      const s = cs(el)
      if (!/INPUT|SELECT|TEXTAREA/.test(el.tagName) && /hidden|clip/.test(s.overflowX) && el.scrollWidth > el.clientWidth + 1 && s.textOverflow !== 'ellipsis') {
        out.push({ el: name(el), box: box(r), by: 'its own box', cutPx: el.scrollWidth - el.clientWidth })
      }
    }
    return out
  }

  function target(el) {
    // A checkbox or radio is pressed through its label.
    const l = /^(checkbox|radio|file)$/.test(el.type || '') && ((el.labels && el.labels[0]) || el.closest('label'))
    return (l && visible(l) ? l : el).getBoundingClientRect()
  }

  function small(controls) {
    const items = []
    let inlineLinks = 0
    for (const el of controls) {
      const r = target(el)
      if (r.width >= 43.5 && r.height >= 43.5) continue
      if (el.tagName === 'A' && cs(el).display === 'inline') { inlineLinks++; continue }
      items.push({ el: name(el), w: Math.round(r.width), h: Math.round(r.height) })
    }
    return { count: items.length, inlineLinks, items: items.slice(0, 60) }
  }

  function direction(expected) {
    const d = document.documentElement
    const lang = (d.lang || '').slice(0, 2)
    const dir = cs(d).direction
    const want = expected || lang
    const wrong = []
    if (!d.lang) wrong.push('html has no lang')
    if (expected && lang !== expected) wrong.push('html lang is "' + d.lang + '", expected "' + expected + '"')
    if (want && dir !== (want === 'ar' ? 'rtl' : 'ltr')) wrong.push('html direction is ' + dir + ' for ' + want)
    const overlays = [...document.querySelectorAll(OVERLAY)].filter(visible).map((el) => ({ el: name(el), dir: cs(el).direction, ok: cs(el).direction === dir }))
    const blocks = [...document.querySelectorAll('[dir]')].filter((el) => el !== d && visible(el) && cs(el).direction !== dir && !/^(inline|contents)/.test(cs(el).display) && !/INPUT|TEXTAREA|BDI/.test(el.tagName))
    return { lang: d.lang, dir, wrong, overlays, blocksWithOtherDirection: blocks.slice(0, 20).map(name) }
  }

  function numbers() {
    const reversed = []
    const unisolated = []
    if (cs(document.documentElement).direction !== 'rtl') return { reversed, unisolated, note: 'page is LTR, not checked' }
    const walk = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT)
    const range = document.createRange()
    for (let n = walk.nextNode(); n; n = walk.nextNode()) {
      const el = n.parentElement
      if (!el || /SCRIPT|STYLE|NOSCRIPT|TEXTAREA/.test(el.tagName) || !visible(el)) continue
      for (const m of n.data.matchAll(TOKEN)) {
        const xs = []
        for (let i = m.index; i < m.index + m[0].length; i++) {
          if (/\s/.test(n.data[i])) continue
          range.setStart(n, i); range.setEnd(n, i + 1)
          const r = range.getBoundingClientRect()
          if (r.width) xs.push([Math.round(r.top), r.left])
        }
        // A plain amount or time (260.00, 1,250.50, 12:30) never reorders: only watch it, no warning.
        const plain = /^\d+(?:[.,:]\d+)*$/.test(m[0])
        const bad = xs.some((x, i) => i && x[0] === xs[i - 1][0] && x[1] < xs[i - 1][1] - 0.5)
        const row = { text: m[0].replace(/\d(?=\d{2})/g, '•'), in: name(el) }
        if (bad) reversed.push(row)
        // Browsers give every block "isolate", so only an inline box or an LTR one counts.
        else if (!plain && cs(el).direction !== 'ltr' && !(cs(el).display === 'inline' && /isolate|plaintext/.test(cs(el).unicodeBidi))) unisolated.push(row)
      }
    }
    return { reversed, unisolatedCount: unisolated.length, unisolated: unisolated.slice(0, 25) }
  }

  function overlap(controls) {
    const out = []
    const list = controls.map((el) => [el, el.getBoundingClientRect(), !!el.closest(OVERLAY)])
    for (let i = 0; i < list.length; i++) {
      for (let j = i + 1; j < list.length && out.length < 15; j++) {
        const [a, p, ao] = list[i]; const [b, q, bo] = list[j]
        if (ao !== bo || a.contains(b) || b.contains(a)) continue
        // One control fully inside another is the "whole card is a button" pattern.
        const inside = (m, n) => m.left >= n.left - 1 && m.right <= n.right + 1 && m.top >= n.top - 1 && m.bottom <= n.bottom + 1
        if (inside(p, q) || inside(q, p)) continue
        const x = Math.min(p.right, q.right) - Math.max(p.left, q.left)
        const y = Math.min(p.bottom, q.bottom) - Math.max(p.top, q.top)
        if (x > 4 && y > 4 && !pinned(a) && !pinned(b)) out.push({ a: name(a), b: name(b), px: [Math.round(x), Math.round(y)] })
      }
    }
    return out
  }

  root.xorderCheck = function (opts = {}) {
    const controls = [...document.querySelectorAll(CONTROL)].filter((el) => visible(el) && !el.closest('[aria-hidden=true],[inert]'))
    const text = (document.body.innerText || '').trim()
    return {
      url: location.origin + location.pathname, version: 3, at: new Date().toISOString(),
      width: document.documentElement.clientWidth, height: innerHeight,
      theme: document.documentElement.className.includes('dark') ? 'dark' : (document.documentElement.dataset.theme || 'light'),
      loaded: { controls: controls.length, textLength: text.length, busy: !!document.querySelector('[aria-busy=true],.skeleton,[class*=skeleton]') },
      pageScroll: pageScroll(), clipped: clipped(controls), small: small(controls),
      direction: direction(opts.lang), numbers: numbers(), overlap: overlap(controls),
    }
  }
})(typeof window === 'undefined' ? globalThis : window)
