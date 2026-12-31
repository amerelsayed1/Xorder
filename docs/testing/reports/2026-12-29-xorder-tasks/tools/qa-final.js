// Phase 2: walks every route in the page and records layout, currency, console errors and failed requests.
(() => {
if (window.qaF) return
const S = 'http://127.0.0.1:8399/', z = t => new Promise(r => setTimeout(r, t))
const log = window.__log = { con: [], net: [], req: [], open: 0 }
for (const k of ['error', 'warn']) { const o = console[k]; console[k] = function (...a) { log.con.push(k + ': ' + a.map(x => x?.message || String(x)).join(' ').slice(0, 220)); o.apply(this, a) } }
addEventListener('error', e => log.con.push('uncaught: ' + e.message)); addEventListener('unhandledrejection', e => log.con.push('rejected: ' + (e.reason?.message || e.reason)))
const xo = XMLHttpRequest.prototype.open, xs = XMLHttpRequest.prototype.send
XMLHttpRequest.prototype.open = function (m, u) { this.__u = m + ' ' + String(u).replace(/^https?:\/\/[^/]+/, ''); return xo.apply(this, arguments) }
XMLHttpRequest.prototype.send = function () { log.open++; log.req.push(this.__u); this.addEventListener('loadend', () => { log.open--; if (this.status === 0 || this.status >= 400) log.net.push(this.status + ' ' + this.__u) }); return xs.apply(this, arguments) }
const f0 = window.fetch; window.fetch = async (...a) => { const u = String(a[0]?.url || a[0]); if (u.startsWith(S)) return f0(...a); log.open++; try { const r = await f0(...a); if (r.status >= 400) log.net.push(r.status + ' ' + u); return r } catch (e) { log.net.push('0 ' + u); throw e } finally { log.open-- } }
const vis = el => el.checkVisibility({ checkOpacity: true, checkVisibilityCSS: true })
function words(lang) {
  const out = { wrongCurrency: [], badText: [], currencySide: [], money: 0 }, w = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT), rg = document.createRange()
  for (let n = w.nextNode(); n; n = w.nextNode()) {
    const p = n.parentElement, t = n.data; if (!p || !t.trim() || /SCRIPT|STYLE|NOSCRIPT|TEXTAREA/.test(p.tagName) || !vis(p)) continue
    if (lang === 'ar' ? /\bEGP\b|\bLE\b/.test(t) : /ج\.\s?م/.test(t)) out.wrongCurrency.push(p.tagName + '.' + p.className + ': ' + p.innerText.slice(0, 60))
    if (/\bundefined\b|\bNaN\b|\[object|\bnull\b/.test(t) || /^\s*[a-z_]+(\.[a-z_0-9]+)+\s*$/.test(t)) out.badText.push(t.trim().slice(0, 80))
    const c = t.indexOf('ج.م')
    if (c >= 0) { out.money++; const box = p.closest('bdi,span,td,div,strong,p') || p, h = p.innerText.length > 3 ? p : box
      const m = t.match(/\d[\d,.]*\d|\d/); if (m) { rg.setStart(n, c); rg.setEnd(n, c + 3); const a = rg.getBoundingClientRect(); rg.setStart(n, m.index); rg.setEnd(n, m.index + m[0].length); const b = rg.getBoundingClientRect()
        if (Math.abs(a.top - b.top) < 6 && t.indexOf(m[0]) < c && a.left > b.left) out.currencySide.push(h.innerText.slice(0, 40)) } }
  }
  return out
}
// A control whose middle is on screen but answered by something else is covered.
function covered() {
  const out = []
  for (const el of document.querySelectorAll('button,a[href],input:not([type=hidden]),select,textarea')) {
    if (!vis(el) || el.closest('[aria-hidden=true],[inert]')) continue
    const r = el.getBoundingClientRect(), x = r.left + r.width / 2, y = r.top + r.height / 2
    if (r.width < 4 || x < 0 || y < 0 || x > innerWidth || y > innerHeight) continue
    const h = document.elementFromPoint(x, y); if (!h || el.contains(h) || h.contains(el) || h.closest('label')?.contains(el) || el.labels?.[0]?.contains(h)) continue
    let q = el.parentElement, off = false; for (; q && q !== document.body; q = q.parentElement) { const s = getComputedStyle(q); if (/auto|scroll|hidden/.test(s.overflowX + s.overflowY)) { const b = q.getBoundingClientRect(); if (x < b.left || x > b.right || y < b.top || y > b.bottom) off = true } }
    // A sticky bar over a page that still scrolls is normal.
    if (h.closest('.action-bar,.save-bar,.form-actions,.set-form-actions,header,[class*=sticky]') && document.documentElement.scrollHeight > innerHeight + 5) continue
    if (!off) out.push((el.getAttribute('aria-label') || el.innerText || el.name || el.tagName).slice(0, 30) + ' <- ' + h.tagName + '.' + String(h.className).slice(0, 40))
  }
  return out
}
const idle = async () => { let q = 0; for (let i = 0; i < 60 && q < 3; i++) { await z(100); q = log.open === 0 && !document.querySelector('[aria-busy=true],[class*=skeleton]') ? q + 1 : 0 } return q >= 3 }
window.qaLang = async lang => {
  if (!window.__kept) { window.__kept = 1; const o = Storage.prototype.setItem; Storage.prototype.setItem = function (k, v) { if (k !== 'locale') return o.call(this, k, v) } }
  if (document.documentElement.lang === lang) return
  const b = [...document.querySelectorAll('button,a')].find(x => vis(x) && /^(English|EN|العربية|ع|عربي)$/i.test((x.innerText || '').trim())); if (!b) throw new Error('no language button'); b.click(); await z(500); await idle(); if (document.documentElement.lang !== lang) throw new Error('language did not change')
}
window.qaMeasure = async (name, lang) => {
  if (!window.xorderCheck) await new Promise((k, n) => { const s = document.createElement('script'); s.src = S + 'check.js'; s.onload = k; s.onerror = n; document.head.append(s) })
  await document.fonts.ready; document.getAnimations().forEach(a => { try { a.finish() } catch {} })
  const r = xorderCheck({ lang }); r.words = words(lang); r.covered = covered(); r.slides = [...document.querySelectorAll('main *')].filter(e => vis(e) && /auto|scroll/.test(getComputedStyle(e).overflowX) && e.scrollWidth > e.clientWidth + 2).map(e => e.tagName + '.' + String(e.className).slice(0, 40) + ' ' + e.clientWidth + '/' + e.scrollWidth); r.console = log.con.splice(0); r.failed = log.net.splice(0); { const q = log.req.splice(0); r.requests = q.length; r.twice = [...new Set(q.filter((x, i) => q.indexOf(x) !== i))] } r.blank = (document.querySelector('main') || document.body).innerText.trim().length < 15; r.title = document.querySelector('h1,h2')?.innerText || ''
  r.saved = await f0(S + name, { method: 'POST', body: JSON.stringify(r) }).then(x => x.text()); return r
}
const brief = (n, r, extra) => { const a = [n, r.loaded.controls + 'c', 's' + r.small.count]; const add = (k, v) => v && (Array.isArray(v) ? v.length : 1) && a.push(k + ':' + JSON.stringify(v).slice(0, 420))
  add('SCROLL', r.pageScroll.scrolls && r.pageScroll); add('CUT', r.clipped.map(x => x.el.slice(0, 50) + '|' + (x.by + '').slice(0, 30) + '|' + x.cutPx)); add('DIR', r.direction.wrong); add('OVDIR', r.direction.overlays.filter(o => !o.ok)); add('REV', r.numbers.reversed); add('OVERLAP', r.overlap); add('COVERED', r.covered); add('SLIDE', r.slides); add('CUR', r.words.wrongCurrency); add('SIDE', r.words.currencySide); add('BAD', r.words.badText); add('TWICE', r.twice); add('BLANK', r.blank); add('CON', r.console); add('NET', r.failed); add('!', extra); return a.join(' ') }
window.qaBrief = brief
window.qaF = async (prefix, lang, routes) => {
  const w = innerWidth, out = []; if (location.pathname.includes('/print/')) { history.pushState({}, '', routes[0][1]); dispatchEvent(new PopStateEvent('popstate', { state: {} })); await z(900); await idle() } await qaLang(lang)
  for (const [n, p] of routes) { log.con.length = log.net.length = log.req.length = 0; history.pushState({}, '', p); dispatchEvent(new PopStateEvent('popstate', { state: {} })); await z(350); const ok = await idle(); await z(150)
    const r = await qaMeasure(prefix + '-' + n + '-' + lang + '-' + w, lang); out.push(brief(n, r, [ok ? '' : 'never idle', location.pathname === p.split('?')[0] ? '' : 'AT ' + location.pathname].filter(Boolean).join(' '))) }
  return out.join('\n')
}
window.qaAs = async u => { const t = await f0(S + 'token?u=' + u).then(r => r.text()); if (!t) throw new Error('no token'); localStorage.setItem('xorder_token', t); return 'token set for ' + u }
// Role check: opens each link as a real page load, in a frame, and says where it lands.
window.qaRole = async (routes, w = 1440) => { const res = {}, list = [...routes]
  const one = async () => { for (let it = list.shift(); it; it = list.shift()) { const [n, p] = it, f = document.createElement('iframe'); f.style.cssText = `position:fixed;left:0;top:0;width:${w}px;height:900px;opacity:.01;pointer-events:none`; f.src = p; document.body.append(f)
    await new Promise(r => { f.onload = r }); let last = '', same = 0; for (let i = 0; i < 40 && same < 4; i++) { await z(250); const t = f.contentDocument.body.innerText; same = t === last && t.trim() ? same + 1 : 0; last = t }
    const d = f.contentDocument, m = d.querySelector('main') || d.body, at = f.contentWindow.location.pathname
    const bad = f.contentWindow.performance.getEntriesByType('resource').filter(e => e.responseStatus >= 400).map(e => e.responseStatus + ' ' + new URL(e.name).pathname)
    const b = [...m.querySelectorAll('button:not([disabled]),a.btn')].filter(e => e.checkVisibility()).map(e => (e.innerText || e.getAttribute('aria-label') || '?').trim().slice(0, 14))
    res[n] = [n, at === p ? '=' : '-> ' + at, '"' + [...m.querySelectorAll('h1,h2')].map(h => h.innerText).slice(0, 2).join(' / ').slice(0, 60) + '"', 'btn' + b.length + ':' + [...new Set(b)].slice(0, 5), bad.length ? 'NET ' + [...new Set(bad)] : '', m.innerText.trim() ? '' : 'BLANK'].join(' '); f.remove() } }
  await Promise.all([one(), one(), one(), one()]); return routes.map(r => res[r[0]]).join('\n') }
// Opens a dialog, sends it empty when asked, then presses Escape. Says what happened at each step.
const DLG = 'dialog[open],[role=dialog],[role=alertdialog],.p-dialog,.sheet,.modal'
const tops = () => [...document.querySelectorAll(DLG)].filter(vis).filter(e => e.getBoundingClientRect().width > 100)
window.qaDlg = async (label, open, send) => { const out = [label]; const b = typeof open === 'function' ? open() : [...document.querySelectorAll('main button,main a,button')].filter(vis).find(x => (x.innerText || x.getAttribute('aria-label') || '').trim().startsWith(open) || x.getAttribute('aria-label') === open)
  if (!b) return label + ' NO OPENER'; b.focus(); b.click(); await z(700); document.getAnimations().forEach(a => { try { a.finish() } catch {} }); let d = tops().pop(); if (!d) return label + ' NO DIALOG'
  const box = d.getBoundingClientRect(), r = xorderCheck({}); out.push('role=' + (d.getAttribute('role') || d.tagName), 'named=' + !!(d.getAttribute('aria-label') || d.getAttribute('aria-labelledby')), 'focusIn=' + d.contains(document.activeElement), Math.round(box.left) + '..' + Math.round(box.right) + '/' + Math.round(box.bottom))
  const cut = r.clipped.filter(c => c.by !== 'its own box').map(c => c.el); if (cut.length) out.push('CUT ' + JSON.stringify(cut).slice(0, 200)); if (r.pageScroll.scrolls) out.push('SCROLL'); const ov = r.overlap.length; if (ov) out.push('OVERLAP ' + JSON.stringify(r.overlap).slice(0, 200)); const wd = words(document.documentElement.lang); if (wd.wrongCurrency.length) out.push('CUR ' + wd.wrongCurrency); if (wd.badText.length) out.push('BAD ' + wd.badText)
  if (send) { const before = new Set([...document.querySelectorAll('body *')].filter(e => !e.children.length && vis(e)).map(e => e.innerText)); log.net.length = 0
    const s = [...d.querySelectorAll('button')].filter(vis).filter(x => typeof send === 'string' ? x.innerText.trim().startsWith(send) : /accent|primary/.test(x.className) || x.type === 'submit').pop(); if (!s) out.push('no send button'); else if (s.disabled) out.push('send button disabled'); else { s.click(); await z(1100); await idle(); const now = [...new Set([...document.querySelectorAll('body *')].filter(e => !e.children.length && vis(e)).map(e => e.innerText))].filter(t => t && !before.has(t)).slice(0, 5); const inv = [...(tops().pop() || document).querySelectorAll('input:invalid,select:invalid,textarea:invalid')].map(e => e.validationMessage).slice(0, 2); out.push('after empty send: ' + JSON.stringify(now).slice(0, 260) + (inv.length ? ' native:' + inv : '') + (log.net.length ? ' NET ' + log.net : '') + (tops().length ? '' : ' (CLOSED!)')) } }
  const n = tops().length; if (n) { (document.activeElement || d).dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', code: 'Escape', bubbles: true, cancelable: true })); await z(500); document.getAnimations().forEach(a => { try { a.finish() } catch {} }); await z(200); const c = tops().length < n; out.push('Escape ' + (c ? 'closes' : 'stays')); if (!c) { const x = [...d.querySelectorAll('button')].filter(vis).find(q => /close|إغلاق|cancel|إلغاء/i.test((q.getAttribute('aria-label') || '') + q.innerText)); x?.click(); await z(700); document.getAnimations().forEach(a => { try { a.finish() } catch {} }); await z(200); out.push(tops().length < n ? 'close button ok' : 'CANNOT CLOSE') } out.push('focusBack=' + (document.activeElement === b)) }
  return out.join(' | ') }
window.qaGo2 = async p => { history.pushState({}, '', p); dispatchEvent(new PopStateEvent('popstate', { state: {} })); await z(400); await idle(); if (!window.xorderCheck) await qaMeasure('zz', document.documentElement.lang) }
window.qaMenu = () => [...document.querySelectorAll('nav a, aside a')].map(a => a.innerText.trim().replace(/\s+/g, ' ')).filter(Boolean).join(' | ')
const P = '/admin/'
window.RW = [['home', '/admin'], ...['insights','shifts/1','orders','pos-orders','tables','items','items/create','items/1/edit','categories','extras','menu-popup','customers','customers/3','reviews','reports/products','reports/areas','inventory/stock','inventory/stock/4','inventory/items','purchasing/suppliers','purchasing/suppliers/4','purchasing/orders','purchasing/orders/new','purchasing/orders/7/edit','purchasing/orders/6','purchasing/invoices','purchasing/invoices/new','purchasing/invoices/2/edit','purchasing/invoices/1','purchasing/payments','purchasing/payments/new','purchasing/payments/1','team/users','team/users/create','team/users/4/edit','team/roles','team/roles/create','team/roles/3/edit','team/waiter-shifts','settings','settings/password','settings/branches','settings/branches/create','settings/branches/2/edit','settings/dining-areas','settings/qr-codes','settings/counter-qr','settings/devices','settings/taxes','settings/payment-methods','settings/receipt','settings/units','print/qr'].map(p => [p.replace(/\//g, '_'), P + p])]
window.RA = [['home', '/'], ...['insights','restaurants','restaurants/create','restaurants/1','restaurants/1/edit','users','users/create','users/3/edit','plans','plans/create','plans/4/edit','pos/licences','pos/licences/new','pos/licences/offline','pos/licences/create','pos/licences/1','pos/licences/2','leads','audit-logs','settings/seo','settings/hero','settings/whatsapp','settings/highlights','settings/features','settings/industries','settings/demo','settings/faq','settings/lead-cta','no-such-page'].map(p => [p.replace(/\//g, '_'), '/' + p])]
})()

// ---- guest order tests (phase 4): lose, block or slow down the order request ----
window.gOrder = () => {
  window.z = t => new Promise(r => setTimeout(r, t));
  window.vis = s => [...document.querySelectorAll(s)].filter(e => e.checkVisibility());
  window.fin = () => document.getAnimations().forEach(a => { try { a.finish() } catch {} });
  window.mode = 'normal'; window.sent = [];
  const P = XMLHttpRequest.prototype, o = P.open, s = P.send, h = P.setRequestHeader;
  P.open = function (m, u, ...a) { this._m = m; this._u = new URL(u, location.href).href; this._h = {}; return o.call(this, m, u, ...a) };
  P.setRequestHeader = function (k, v) { if (this._h) this._h[k] = v; return h.call(this, k, v) };
  P.send = function (b) {
    const x = this; if (x._m?.toUpperCase() !== 'POST' || !/\/orders$/.test(x._u)) return s.call(x, b);
    let key = ''; try { key = JSON.parse(b).client_key } catch {} sent.push(mode + ' ' + String(key).slice(0, 8));
    if (mode === 'slow') return void setTimeout(() => s.call(x, b), 4000);
    if (mode === 'dead' || mode === 'lost') {
      const H = { ...x._h }; if (mode === 'lost') fetch(x._u, { method: 'POST', headers: H, body: b, credentials: 'include' });
      o.call(x, 'POST', 'http://127.0.0.1:9/x'); for (const k in H) h.call(x, k, H[k]); return s.call(x, b);
    }
    return s.call(x, b);
  };
  window.setv = (e, v) => { Object.getOwnPropertyDescriptor(e.tagName === 'TEXTAREA' ? HTMLTextAreaElement.prototype : HTMLInputElement.prototype, 'value').set.call(e, v); e.dispatchEvent(new Event('input', { bubbles: true })); e.dispatchEvent(new Event('change', { bubbles: true })) };
  window.fill = () => { for (const e of vis('input,textarea')) { if (/01x/.test(e.placeholder)) setv(e, '01005559911'); if (/اسمك|your name/i.test(e.placeholder)) setv(e, 'QA H guest') } };
  window.dlg = () => vis('.simple-dialog').map(e => { const r = e.getBoundingClientRect(); return e.innerText.replace(/\s+/g, ' ') + ' [' + Math.round(r.left) + '-' + Math.round(r.right) + ' of ' + innerWidth + ', inside ' + (r.top >= 0 && r.bottom <= innerHeight && e.scrollWidth <= e.clientWidth) + ']' });
  window.badge = () => 'basket ' + document.querySelector('header button').innerText.trim();
  window.say = async L => { [...document.querySelectorAll('header button')].find(b => b.innerText.trim() === (L === 'en' ? 'EN' : 'ع'))?.click(); await z(900) };
  window.toForm = async n => { for (let i = 0; i < n; i++) { vis('button[aria-label*="محمرة"],button[aria-label*="Muhammara"]').find(b => /إضافة|add/i.test(b.getAttribute('aria-label')))?.click(); await z(500); vis('.modal-add')[0]?.click(); await z(500) } document.querySelector('header button').click(); await z(800); vis('button').pop().click(); await z(900); fin() };
  window.press = re => { const b = vis('button').reverse().find(b => re.test(b.innerText)); b?.click(); return b ? 'ok' : 'NO BUTTON ' + re };
};
