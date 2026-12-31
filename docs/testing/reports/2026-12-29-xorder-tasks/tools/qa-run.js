window.qaRun = async (name, lang) => {
  if (!window.xorderCheck) await new Promise((ok, no) => { const s = document.createElement('script'); s.src = 'http://127.0.0.1:8399/check.js'; s.onload = ok; s.onerror = no; document.head.append(s) })
  await document.fonts.ready
  for (let i = 0; i < 20 && document.querySelector('[aria-busy=true],[class*=skeleton]'); i++) await new Promise(r => setTimeout(r, 200))
  // The pane is hidden, so animations and lazy photos stand still: end them.
  document.querySelectorAll('img[loading=lazy]').forEach(i => { i.loading = 'eager' })
  await Promise.race([Promise.all([...document.images].map(i => i.decode().catch(() => 0))), new Promise(r => setTimeout(r, 2500))])
  document.getAnimations().forEach(a => { try { a.finish() } catch {} })
  await new Promise(r => setTimeout(r, 150))
  const r = xorderCheck({ lang })
  const saved = await fetch('http://127.0.0.1:8399/' + name, { method: 'POST', body: JSON.stringify(r) }).then(x => x.text())
  return JSON.stringify({ name, saved, path: location.pathname, w: r.width, lang: r.direction.lang, dir: r.direction.dir, busy: r.loaded.busy, ctl: r.loaded.controls, scroll: r.pageScroll.extraPx, causes: r.pageScroll.causes.length, clipped: r.clipped.map(x => x.el.slice(0, 40)).slice(0, 4), small: r.small.count, wrong: r.direction.wrong, ovl: r.direction.overlays.length, other: r.direction.blocksWithOtherDirection.length, rev: r.numbers.reversed.slice(0, 4), uniso: r.numbers.unisolatedCount || 0, overlap: r.overlap.length })
}
// Language only in this tab: other agents share this browser's saved choice.
window.qaKeepLocale = () => { if (window.__kept) return; window.__kept = 1; const o = Storage.prototype.setItem; Storage.prototype.setItem = function (k, v) { if (k !== 'locale') return o.call(this, k, v) } }
window.qaGo = async (path) => { history.pushState({}, '', path); dispatchEvent(new PopStateEvent('popstate', { state: {} })); await new Promise(r => setTimeout(r, 1800)) }
window.qaTour = async (prefix, lang, w, routes) => { const out = []; for (const [n, p] of routes) { await qaGo(p); const r = JSON.parse(await qaRun(prefix + '-' + n + '-' + lang + '-' + w, lang)); out.push([n, r.path === p ? '' : 'AT ' + r.path, r.saved, r.lang + '/' + r.dir, 'busy' + r.busy, 'sc' + r.scroll, 'cl' + r.clipped.length, 'sm' + r.small, 'rev' + r.rev.length, 'un' + r.uniso, 'ov' + r.overlap, 'od' + r.other].join(' ')) } return out.join('\n') }
window.R = Object.fromEntries([['home', '/admin'], ['orders', '/admin/orders'], ['pos-orders', '/admin/pos-orders'], ['tables', '/admin/tables'], ['items', '/admin/items'], ['categories', '/admin/categories'], ['customers', '/admin/customers'], ['reviews', '/admin/reviews'], ['insights', '/admin/insights'], ['staff', '/admin/team/users'], ['roles', '/admin/team/roles'], ['branches', '/admin/settings/branches'], ['devices', '/admin/settings/devices'], ['taxes', '/admin/settings/taxes'], ['settings', '/admin/settings']])
window.A = Object.fromEntries([['home', '/'], ['insights', '/insights'], ['restaurants', '/restaurants'], ['restaurant-new', '/restaurants/create'], ['restaurant-1', '/restaurants/1'], ['users', '/users'], ['plans', '/plans'], ['licences', '/pos/licences'], ['leads', '/leads'], ['audit', '/audit-logs'], ['settings-hero', '/settings/hero']])
window.qaT = async (set, lang, w, names) => {
  qaKeepLocale()
  if (document.documentElement.lang !== lang) { const b = [...document.querySelectorAll('button,a')].find(x => x.checkVisibility() && /^(English|EN|العربية|ع|عربي)$/i.test((x.innerText || '').trim())); if (b) { b.click(); await new Promise(r => setTimeout(r, 400)) } }
  return qaTour(set === R ? 'web' : 'admin', lang, w, names.split(' ').map(n => [n, set[n]]))
}
