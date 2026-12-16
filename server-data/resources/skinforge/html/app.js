const $ = id => document.getElementById(id), res = window.GetParentResourceName ? GetParentResourceName() : null
const post = (n, d = {}) => res && fetch(`https://${res}/${n}`, { method: 'POST', body: JSON.stringify(d) }).catch(() => {})
const T = {
  pt: { title: 'Vestuário de armas', skins: 'Skins', find: 'Procurar arma', def: 'Usar arma original', equip: 'Equipar', on: 'Equipada', lock: 'Bloqueada', all: n => `Usar ${n} em todas`, turn: 'Rodar', close: 'Fechar (Esc)', none: 'Nenhuma arma encontrada', held: 'na mão',
    r: { Common: 'Comum', Uncommon: 'Incomum', Rare: 'Rara', Epic: 'Épica', Legendary: 'Lendária' },
    c: { Pistols: 'Pistolas', SMGs: 'Submetralhadoras', Shotguns: 'Caçadeiras', Rifles: 'Espingardas de assalto', 'Machine guns': 'Metralhadoras', Snipers: 'Snipers', Launchers: 'Lança-granadas' } },
  en: { title: 'Weapon wardrobe', skins: 'Skins', find: 'Find a gun', def: 'Use original gun', equip: 'Equip', on: 'Equipped', lock: 'Locked', all: n => `Use ${n} on every gun`, turn: 'Spin', close: 'Close (Esc)', none: 'No gun found', held: 'carried', r: {}, c: {} }
}
const LOCK = '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M7 10V7a5 5 0 0 1 10 0v3h1a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2v-8a2 2 0 0 1 2-2h1Zm2 0h6V7a3 3 0 0 0-6 0v3Z"/></svg>'
let D, t, gun, theme, spin = false
const key = w => w.replace('WEAPON_', '').toLowerCase(), rn = r => t.r[r] || r
const locked = (w, th) => D.access && D.access[`${w}:${th}`] === false
const color = th => D.rarity[D.themes[th].rarity].color

function list() {
  const f = $('q').value.trim().toLowerCase(), box = $('list'), out = []
  let last
  for (const g of D.guns) {
    if (f && !g.label.toLowerCase().includes(f)) continue
    if (g.class !== last) { const h = document.createElement('h3'); h.textContent = t.c[g.class] || g.class; out.push(h); last = g.class }
    const b = document.createElement('button'); b.type = 'button'; b.textContent = g.label; b.setAttribute('aria-current', g === gun)
    const on = D.equipped[g.weapon]
    if (on) { const i = document.createElement('i'); i.style.setProperty('--c', color(on)); i.title = D.themes[on].label; b.append(i) }
    b.onclick = () => pick(g); out.push(b)
  }
  if (!out.length) { const h = document.createElement('h3'); h.textContent = t.none; out.push(h) }
  box.replaceChildren(...out)
}
function cards() {
  $('cards').replaceChildren(...gun.skins.map(s => {
    const b = document.createElement('button'), th = D.themes[s.t]; b.type = 'button'; b.className = 'card' + (locked(gun.weapon, s.t) ? ' lock' : '')
    b.style.setProperty('--c', color(s.t)); b.setAttribute('aria-current', s.t === theme)
    const i = new Image(); i.src = `icons/${key(gun.weapon)}_${s.t}.webp`; i.alt = ''; i.draggable = false
    const n = document.createElement('b'), r = document.createElement('span'); n.textContent = th.label; r.textContent = rn(th.rarity); b.append(i, n, r)
    if (D.equipped[gun.weapon] === s.t) { const e = document.createElement('em'); e.textContent = t.on; b.append(e) }
    if (locked(gun.weapon, s.t)) b.insertAdjacentHTML('beforeend', LOCK)
    b.onclick = () => show(s.t); b.ondblclick = equip
    return b
  }))
}
function foot() {
  const th = D.themes[theme], on = D.equipped[gun.weapon] === theme, l = locked(gun.weapon, theme)
  document.documentElement.style.setProperty('--r', color(theme))
  $('gun').textContent = gun.label; $('name').textContent = th.label; $('rar').textContent = rn(th.rarity)
  $('equip').textContent = l ? t.lock : on ? t.on : t.equip; $('equip').disabled = l || on
  $('all').textContent = t.all(th.label); $('default').disabled = !D.equipped[gun.weapon]
}
const draw = () => { list(); cards(); foot() }
function show(th) { theme = th; cards(); foot(); post('show', { weapon: gun.weapon, theme }); window.onShow && window.onShow(key(gun.weapon), theme) }
function pick(g) { gun = g; const s = D.equipped[g.weapon]; list(); $('cards').scrollTop = 0; show(s && g.skins.some(x => x.t === s) ? s : (g.skins.find(x => x.t === theme) || g.skins[g.skins.length - 1]).t) }
const equip = () => { if (!$('equip').disabled) post('equip', { weapon: gun.weapon, theme }) }
const obj = x => Array.isArray(x) || !x ? {} : x // an empty Lua table arrives as []

function open(m) {
  D = { ...m, equipped: obj(m.equipped), access: obj(m.access) }; t = T[m.locale] || T.en; document.documentElement.lang = m.locale
  $('t-title').textContent = t.title; $('t-skins').textContent = t.skins; $('q').placeholder = t.find; $('q').setAttribute('aria-label', t.find); $('q').value = ''
  $('default').textContent = t.def; $('turn').textContent = t.turn; $('close').textContent = t.close; $('app').hidden = false
  pick(D.guns.find(g => g.weapon === m.current) || gun && D.guns.find(g => g.weapon === gun.weapon) || D.guns[0])
  document.querySelector('#list [aria-current=true]')?.scrollIntoView({ block: 'center' }); post('turn', { on: spin })
}
addEventListener('message', ({ data: m }) => {
  if (!m || !m.type) return
  if (m.type === 'open') open(m)
  else if (m.type === 'close') $('app').hidden = true
  else if (!D || $('app').hidden) return
  else if (m.type === 'equipped') { D.equipped = obj(m.equipped); draw() }
  else if (m.type === 'access') { D.access = obj(m.access); draw() }
})
$('q').oninput = list
$('equip').onclick = equip
$('all').onclick = () => post('equipAll', { theme })
$('default').onclick = () => post('equip', { weapon: gun.weapon, theme: false })
$('close').onclick = () => post('close')
$('turn').onclick = () => { spin = !spin; $('turn').setAttribute('aria-pressed', spin); post('turn', { on: spin }) }
let dx = 0, dy = 0, drag = false
$('stage').onpointerdown = e => { drag = true; $('stage').setPointerCapture(e.pointerId) }
$('stage').onpointermove = e => { if (drag) { dx += e.movementX; dy += e.movementY } }
$('stage').onpointerup = () => { drag = false }
$('stage').onwheel = e => post('zoom', { d: e.deltaY })
setInterval(() => { if (dx || dy) { post('rotate', { x: dx, y: dy }); dx = dy = 0 } }, 25)
addEventListener('keydown', e => {
  if ($('app').hidden) return
  if (e.key === 'Escape') return post('close')
  const n = e.key === 'ArrowDown' ? 1 : e.key === 'ArrowUp' ? -1 : 0
  if (n) { const i = D.guns.indexOf(gun); pick(D.guns[(i + n + D.guns.length) % D.guns.length]); document.querySelector('#list [aria-current=true]')?.scrollIntoView({ block: 'nearest' }); e.preventDefault() }
})
