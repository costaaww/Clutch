// Pré-visualização dos ecrãs da Ruína no browser: npm run dev e abrir http://localhost:5173/?ruina
// Só existe em modo de desenvolvimento (o App.tsx só a carrega com import.meta.env.DEV). Faz de Lua: envia os dados e
// responde às ações, sem abrir o jogo. Os avisos (feed, ajuda, textos 3D) são natives do GTA no Lua e não passam pela
// NUI: aqui só aparecem na consola do browser.
import { createRoot } from 'react-dom/client'
import { emitNui } from '../hooks/useNui'
import { setRuinMock, type Crew, type CrewMember, type SquadInfo, type MarketRow, type MyOfferRow, type OfferRow, type Place, type RuinItem, type ShopItem, type StaffData } from './Ruin'

// ------------------------------------------------------------------ dados de exemplo

const WEAPONS: [string, string, number, number][] = [
  ['weapon_pistol', 'Pistol', 100, 1], ['weapon_pistol_mk2', 'Pistol MK II', 200, 1], ['weapon_pistol50', 'Pistol .50', 600, 1],
  ['weapon_revolver', 'Revolver', 1250, 1], ['weapon_revolver_mk2', 'Revolver MK II', 1500, 1], ['weapon_minismg', 'Mini SMG', 2000, 2],
  ['weapon_microsmg', 'Micro SMG', 2100, 2], ['weapon_tecpistol', 'Tec Pistol', 2100, 2], ['weapon_combatpdw', 'Combat PDW', 2500, 2],
  ['weapon_smg', 'SMG', 2550, 2], ['weapon_smg_mk2', 'SMG MK II', 2625, 2], ['weapon_assaultsmg', 'Assault SMG', 2625, 2],
  ['weapon_compactrifle', 'Compact Rifle', 3500, 3], ['weapon_assaultrifle', 'Assault Rifle', 3500, 3], ['weapon_advancedrifle', 'Advanced Rifle', 4500, 3],
  ['weapon_gusenberg', 'Gusenberg Sweeper', 4500, 3], ['weapon_carbinerifle', 'Carbine Rifle', 4500, 3], ['weapon_bullpuprifle', 'Bullpup Rifle', 4900, 3],
  ['weapon_specialcarbine', 'Special Carbine', 4900, 3], ['weapon_carbinerifle_mk2', 'Carbine MK II', 5250, 3], ['weapon_specialcarbine_mk2', 'Special Carbine MK II', 5250, 3],
  ['weapon_bullpuprifle_mk2', 'Bullpup Rifle MK II', 5500, 3], ['weapon_heavyrifle', 'Heavy Rifle', 6250, 3], ['weapon_tacticalrifle', 'Tactical Rifle', 7500, 3],
  ['weapon_mg', 'MG', 8000, 4], ['weapon_combatmg', 'M60', 10000, 4], ['weapon_combatmg_mk2', 'M60 MK II', 11500, 4],
  ['weapon_musket', 'Musket', 50000, 4], ['weapon_rpg', 'RPG', 60000, 5], ['weapon_marksmanrifle', 'Marksman Rifle', 80000, 4],
  ['weapon_hominglauncher', 'Homing Launcher', 85000, 5], ['weapon_marksmanrifle_mk2', 'Marksman Rifle MK II', 100000, 4],
  ['weapon_heavysniper', 'AWP', 250000, 4], ['weapon_heavysniper_mk2', 'AWP MK II', 300000, 4],
]
const VEHICLES: [string, string, number][] = [
  ['club', 'Club', 1000], ['issi6', 'Issi', 1250], ['brioso', 'Brioso', 1500], ['revolter', 'Revolter', 2500], ['dominator4', 'Dominator', 2500],
  ['brutus', 'Brutus', 2500], ['deathbike', 'Deathbike', 2000], ['zr380', 'ZR380', 5000], ['insurgent2', 'Insurgent', 70000], ['dukes2', 'Duke', 50000],
  ['baller6', 'Baller', 75000], ['vigilante', 'Vigilante', 75000], ['scarab', 'Scarab', 100000], ['nightshark', 'Nightshark', 90000],
  ['maverick', 'Maverick', 50000], ['buzzard2', 'Buzzard', 75000], ['thruster', 'Thruster', 75000], ['oppressor', 'Oppressor', 150000],
  ['deluxo', 'Deluxo', 150000], ['oppressor2', 'Oppressor MK II', 250000],
]
const INFO: Record<string, { label: string; type: 'weapon' | 'vehicle'; weight: number; price: number }> = {}
WEAPONS.forEach(([name, label, price, weight]) => { INFO[name] = { label, type: 'weapon', weight, price } })
VEHICLES.forEach(([name, label, price]) => { INFO[name] = { label, type: 'vehicle', weight: 5, price } })

const item = (name: string, count: number): RuinItem => ({ name, count, label: INFO[name].label, type: INFO[name].type, weight: INFO[name].weight })

const MAX = { inventory: 40, protected: 25 }
let cash = 15250
const inv = {
  inventory: [item('weapon_pistol50', 2), item('weapon_carbinerifle_mk2', 1), item('weapon_smg', 1), item('weapon_revolver', 1), item('club', 1), item('deluxo', 1)],
  protected: [item('weapon_heavysniper', 1), item('weapon_pistol_mk2', 3)],
}
const stash = [item('weapon_assaultrifle', 2), item('weapon_microsmg', 1), item('brioso', 1), item('weapon_mg', 1)]

const MARKET = ['weapon_pistol50', 'weapon_carbinerifle_mk2', 'weapon_heavysniper', 'weapon_combatmg', 'weapon_revolver_mk2', 'weapon_smg',
  'deluxo', 'oppressor', 'club', 'revolter', 'buzzard2', 'weapon_rpg', 'weapon_specialcarbine', 'weapon_microsmg']
const SELLERS = ['Kira', 'Vasco', 'Duarte', 'Miguel', 'Leo', 'Bruna']
let offerId = 100
const offers: Record<string, OfferRow[]> = {}
MARKET.forEach((name, i) => {
  offers[name] = Array.from({ length: (i * 7) % 5 }, (_, k) => ({
    offerId: ++offerId, item: name, sellerName: SELLERS[(i + k) % SELLERS.length], price: Math.round(INFO[name].price * (1.2 + k * 0.35)),
  }))
})
const myOffers: MyOfferRow[] = [
  { offerId: ++offerId, item: 'weapon_assaultsmg', label: 'Assault SMG', type: 'arma', price: 3200, sold: true },
  { offerId: ++offerId, item: 'zr380', label: 'ZR380', type: 'carro', price: 9000, sold: false },
]
const squadInfo: SquadInfo = {
  name: 'Squad de Nox', owner: 'Nox', members: 3, max: 4, leader: true,
  players: [
    { id: 1, pid: 12, rank: 'Dono', name: 'Nox', online: true, me: true },
    { id: 2, pid: 31, rank: 'Membro', name: 'Kira', online: true },
    { id: 3, pid: 47, rank: 'Membro', name: 'Vasco', online: false },
  ],
  candidates: [{ id: 7, pid: 58, name: 'Duarte' }, { id: 9, pid: 63, name: 'Miguel' }],
  invites: [{ partyId: 55, from: 'Duarte' }],
}
// Crew (aba Crew): o Nox é o líder. O botão "Sem crew" mostra o ecrã de criar com um convite.
const RANKS = ['Membro', 'Sub-Líder', 'Líder']
const CREW_PLAYERS: CrewMember[] = [
  { pid: 12, name: 'Nox', role: 2, rank: 'Líder', status: 'ruin', me: true },
  { pid: 31, name: 'Kira', role: 1, rank: 'Sub-Líder', status: 'ruin' },
  { pid: 47, name: 'Vasco', role: 0, rank: 'Membro', status: 'lobby' },
  { pid: 52, name: 'Rita', role: 0, rank: 'Membro', status: 'offline' },
]
const CREW_CANDIDATES = [{ pid: 58, name: 'Duarte' }, { pid: 63, name: 'Miguel' }]
let crew: Crew = { name: 'Lobos', role: 2, members: 4, max: 15, players: CREW_PLAYERS, candidates: CREW_CANDIDATES, invites: [] }
const noCrew = (): Crew => ({ role: -1, members: 0, max: 15, players: [], candidates: [], invites: [{ crewId: 3, name: 'Os Corvos', from: 'Duarte' }] })
function setCrew(players: CrewMember[], name = crew.name ?? 'Lobos') {
  const me = players.find(p => p.me)
  crew = { name, role: me?.role ?? -1, members: players.length, max: 15, players, candidates: CREW_CANDIDATES, invites: [] }
  send('ruin:crew', crew)
}
const PLACES: Place[] = [
  { id: 'main', label: 'MAIN', x: -1267.03, y: -3013.16 }, { id: 'motel', label: 'MOTEL', x: 328.65, y: -201.69 },
  { id: 'sandy', label: 'SANDY SHORES', x: 346.01, y: 3407.62 }, { id: 'litoral', label: 'LITORAL', x: -2538.63, y: 2325.87 },
  { id: 'paleto', label: 'PALETO', x: -690.7, y: 5773.32 }, { id: 'campos', label: 'CAMPOS', x: 1976.17, y: 5176.24 },
  { id: 'praia', label: 'PRAIA', x: -1533.57, y: -422.89 }, { id: 'hookies', label: 'HOOKIES', x: -2198.16, y: 4257.13 },
  { id: 'arena', label: 'ARENA', x: -230.69, y: -1997.49 }, { id: 'teatro', label: 'TEATRO', x: 226.4, y: 1172.19 },
  { id: 'ikea', label: 'IKEA', x: 2749.19, y: 3472.26 }, { id: 'petroleo', label: 'PETRÓLEO', x: 1449.05, y: -2617.79 },
  { id: 'estrada', label: 'ESTRADA', x: 2422.98, y: -212.26 }, { id: 'ilha1', label: 'CAYO PERICO 1', x: 4897.91, y: -5464.66 },
  { id: 'ilha2', label: 'CAYO PERICO 2', x: 5173.93, y: -4986.5 },
]

// ------------------------------------------------------------------ "Lua" simulado

const weightOf = (list: RuinItem[]) => list.reduce((sum, it) => sum + it.weight * it.count, 0)
const marketRows = (): MarketRow[] => MARKET.map(name => ({
  item: name, label: INFO[name].label, type: INFO[name].type === 'weapon' ? 'arma' : 'carro', offers: offers[name].length,
}))

function take(list: RuinItem[], name: string, count: number) {
  const it = list.find(i => i.name === name)
  if (!it || it.count < count) return false
  it.count -= count
  if (it.count <= 0) list.splice(list.indexOf(it), 1)
  return true
}
function give(list: RuinItem[], name: string, count: number) {
  const it = list.find(i => i.name === name)
  if (it) it.count += count
  else list.push(item(name, count))
}
const fits = (list: RuinItem[], max: number, name: string, count: number) => weightOf(list) + INFO[name].weight * count <= max
let shopType = 'weapons'
const send = (action: string, data?: unknown) => emitNui(action, data)
const sendMine = () => send('ruin:myOffers', { items: [...myOffers], sellable: structuredClone(inv.inventory) })
function sendPage(page: string) {
  if (page === 'mercado') { send('ruin:market', { items: marketRows() }); sendMine() }
  if (page === 'crew') send('ruin:crew', crew)
  if (page === 'perfil') send('ruin:profile', { money: cash, kills: 37, deaths: 12, kd: '3.08' })
}
function shopItems(type: string): ShopItem[] {
  const list = type === 'weapons' ? WEAPONS.map(w => w[0]) : VEHICLES.map(v => v[0])
  return list.map(name => ({ name, label: INFO[name].label, price: INFO[name].price }))
}
function sellItems(type: string): ShopItem[] {
  return inv.inventory.filter(i => (type === 'weapons') === (i.type === 'weapon'))
    .map(i => ({ name: i.name, label: i.label, price: Math.floor(INFO[i.name].price / 2), count: i.count }))
}

function handle(event: string, data: Record<string, unknown>) {
  const name = String(data.item ?? '')
  const count = Math.max(1, Number(data.count) || 1)
  switch (event) {
    case 'ruin:close':
      send('ruin:close')
      break
    case 'ruin:page':
      sendPage(String(data.page))
      break
    case 'ruin:chat:send': {
      send('ruin:close')
      const text = String(data.text ?? '').trim()
      if (text) send('ruin:chat', { id: 1, pid: 12, name: 'Nox', text, staff: true })
      break
    }
    case 'ruin:staff:action': {
      const target = STAFF.players.find(p => p.pid === Number(data.pid))
      if (!target) return { ok: false, error: 'Esse jogador não está na Ruína.' }
      if (data.action === 'inventory') {
        send('ruin:staffView', { pid: target.pid, name: target.name, money: target.money, kills: 9, deaths: 4,
          inventory: inv.inventory, bank: 50000, stash })
        return { ok: true }
      }
      if (data.action === 'points') {
        target.money = Math.max(0, target.money + Number(data.value))
        send('ruin:staff', { ...STAFF, players: [...STAFF.players] })
        return { ok: true, message: `${target.name} tem agora $${target.money}.` }
      }
      return { ok: true, message: `${String(data.action)}: ${target.name}` }
    }
    case 'ruin:staff:noclip':
      STAFF.noclip = !STAFF.noclip
      send('ruin:staff', { ...STAFF })
      break
    case 'ruin:market:select':
      send('ruin:offers', { item: name, items: offers[name] ?? [] })
      break
    case 'ruin:market:buy': {
      const list = offers[name] ?? []
      const offer = list.find(o => o.offerId === Number(data.offerId))
      if (!offer) return feed('~r~Essa oferta já não existe')
      if (cash < offer.price) return feed('~r~Não tens dinheiro para comprar isso')
      if (!fits(inv.inventory, MAX.inventory, name, 1)) return feed('~r~Não tens espaço suficiente')
      cash -= offer.price
      list.splice(list.indexOf(offer), 1)
      give(inv.inventory, name, 1)
      sendPage('mercado')
      feed('~g~Compra realizada')
      break
    }
    case 'ruin:market:publish': {
      if (!take(inv.inventory, name, count)) return feed('~r~Não tens esse item')
      for (let i = 0; i < count; i++) {
        myOffers.push({ offerId: ++offerId, item: name, label: INFO[name].label, type: INFO[name].type === 'weapon' ? 'arma' : 'carro', price: Number(data.price) || 1, sold: false })
      }
      sendPage('mercado')
      feed('~g~Item anunciado')
      break
    }
    case 'ruin:market:claim':
    case 'ruin:market:delete': {
      const offer = myOffers.find(o => o.offerId === Number(data.offerId))
      if (!offer) break
      myOffers.splice(myOffers.indexOf(offer), 1)
      if (event === 'ruin:market:claim') { cash += offer.price; feed('~g~Dinheiro resgatado') }
      else { give(inv.inventory, offer.item, 1); feed('~g~Oferta apagada') }
      sendMine()
      break
    }
    case 'ruin:squad:invite': feed('~g~Convite enviado'); break
    case 'ruin:squad:leave': feed('~r~Saíste da squad'); break
    case 'ruin:squad:kick': feed('~r~Jogador expulso da squad'); break
    case 'ruin:squad:owner': feed('~g~Passaste a líder da squad'); break
    case 'ruin:squad:respond': feed(data.accept ? '~g~Entraste na squad' : 'Convite recusado'); break
    case 'ruin:crew:create': {
      const crewName = String(data.name ?? '').trim()
      if (crewName.length < 3) { feed('~r~O nome da crew tem de ter entre 3 e 20 caracteres.'); return { ok: false } }
      setCrew([{ pid: 12, name: 'Nox', role: 2, rank: 'Líder', status: 'ruin', me: true }], crewName)
      feed(`~g~Criaste a crew ${crewName}.`)
      return { ok: true }
    }
    case 'ruin:crew:invite': feed('~g~Convite enviado a Duarte.'); break
    case 'ruin:crew:respond':
      if (data.accept) setCrew(CREW_PLAYERS.map(p => ({ ...p, me: p.pid === 47 })), 'Os Corvos')
      else { crew = { ...crew, invites: [] }; send('ruin:crew', crew) }
      feed(data.accept ? '~g~Entraste na crew Os Corvos.' : 'Convite recusado')
      break
    case 'ruin:crew:leave': crew = noCrew(); send('ruin:crew', crew); feed('Saíste da crew.'); break
    case 'ruin:crew:kick': setCrew(crew.players.filter(p => p.pid !== Number(data.pid))); feed('Expulsaste um membro.'); break
    case 'ruin:crew:rank': {
      const role = Number(data.role)
      setCrew(crew.players.map(p => (p.pid === Number(data.pid) ? { ...p, role, rank: RANKS[role] } : p)))
      break
    }
    case 'ruin:crew:owner':
      setCrew(crew.players.map(p => (p.pid === Number(data.pid) ? { ...p, role: 2, rank: 'Líder' } : p.me ? { ...p, role: 1, rank: 'Sub-Líder' } : p)))
      break
    case 'ruin:shop:sellList':
      send('ruin:shopSell', { items: sellItems(String(data.type)) })
      break
    case 'ruin:shop:buy': {
      const price = INFO[name].price * count
      if (cash < price) return feed('~r~Não tens dinheiro para isso')
      if (!fits(inv.inventory, MAX.inventory, name, count)) return feed('~r~Não tens espaço suficiente')
      cash -= price
      give(inv.inventory, name, count)
      feed('~g~Compra feita com sucesso')
      break
    }
    case 'ruin:shop:sell': {
      if (!take(inv.inventory, name, count)) return feed('~r~Algo de errado aconteceu')
      cash += Math.floor(INFO[name].price / 2) * count
      send('ruin:shopSell', { items: sellItems(shopType) })
      feed('~g~Venda feita com sucesso')
      break
    }
    case 'ruin:teleport:go': {
      const place = PLACES.find(p => p.id === data.id)
      send('ruin:close')
      if (place) feed(`Foste para ~b~${place.label}`)
      break
    }
  }
  return undefined
}

// ------------------------------------------------------------------ avisos

// HUD da squad (no jogo vem do Lua 4x por segundo; o Vasco está longe, por isso não tem vida nem colete).
const SQUAD = [
  { id: 12, name: 'Nox', health: 100, armour: 100 },
  { id: 31, name: 'Kira', health: 64, armour: 20 },
  { id: 47, name: 'Vasco' },
]
let squadOn = true

// Menu da staff (F9): no jogo vem do servidor (server/ruin_staff.lua).
const STAFF: StaffData = {
  noclip: false,
  players: [
    { id: 1, pid: 12, name: 'Nox', zone: 'MAIN', money: 15250, dead: false, hidden: false },
    { id: 2, pid: 31, name: 'Kira', zone: 'Mundo', money: 48200, dead: false, hidden: false },
    { id: 4, pid: 47, name: 'Vasco', zone: 'MOTEL', money: 3100, dead: true, hidden: false },
    { id: 7, pid: 58, name: 'Duarte', zone: 'PALETO', money: 920, dead: false, hidden: false },
  ],
  items: [...WEAPONS.map(w => ({ name: w[0], label: w[1], type: 'weapon' })), ...VEHICLES.map(v => ({ name: v[0], label: v[1], type: 'vehicle' }))],
}
const CHAT = [
  { id: 2, pid: 31, name: 'Kira', text: 'alguém para farmar?' },
  { id: 7, pid: 58, name: 'Duarte', text: 'vendo Deluxo no mercado, barato' },
  { id: 1, pid: 12, name: 'Nox', text: 'cuidado no IKEA, está lá uma squad de 4', staff: true },
]

/** No jogo é uma notificação nativa do GTA (feed); aqui fica só na consola. */
function feed(text: string) {
  console.info('[Ruína] aviso do GTA:', text.replace(/~[a-zA-Z_]+~/g, ''))
}

// ------------------------------------------------------------------ barra para trocar de ecrã

function openSquad() {
  send('ruin:squadInfo', squadInfo)
  send('ruin:squadOpen')
}

const BUTTONS: [string, () => void][] = [
  ['Loja armas', () => { shopType = 'weapons'; send('ruin:shop', { type: 'weapons', items: shopItems('weapons') }) }],
  ['Teleporte', () => { send('ruin:teleport', { locations: PLACES }) }],
  ['Vida (F1)', () => {
    send('ruin:progress', { text: 'Vida...', time: 1200 })
    setTimeout(() => send('ruin:progress', false), 1250)
  }],
  ['Colete (F2)', () => {
    send('ruin:progress', { text: 'Colete...', time: 1200 })
    setTimeout(() => send('ruin:progress', false), 1250)
  }],
  ['Squad', () => {
    squadOn = !squadOn
    send('ruin:squad', squadOn ? { players: SQUAD } : false)
  }],
  ['Painel squad (J)', openSquad],
  ['Sem crew', () => { crew = noCrew(); send('ruin:crew', crew); openSquad() }],
  ['Chat (T)', () => { send('ruin:chatOpen') }],
  ['Mensagem', () => send('ruin:chat', CHAT[Math.floor(Math.random() * CHAT.length)])],
  ['Staff (F9)', () => { send('ruin:staff', STAFF); send('ruin:staffOpen') }],
  ['Spectate', () => {
    send('ruin:staffSpectate', { name: 'Kira' })
    setTimeout(() => send('ruin:staffSpectate', false), 5000)
  }],
  ['Fechar', () => handle('ruin:close', {})],
]

function Toolbar() {
  return (
    <div className="rxp-bar">
      <b>Ruína · pré-visualização</b>
      {BUTTONS.map(([label, run]) => <button key={label} onClick={run}>{label}</button>)}
    </div>
  )
}

const CSS = `
body.ruin-preview { background: radial-gradient(ellipse at 30% 65%, #46505f 0%, #222a36 40%, #0c1016 100%); }
.rxp-bar { position: fixed; top: 6px; left: 50%; transform: translateX(-50%); z-index: 1000; display: flex; flex-wrap: wrap; justify-content: center; align-items: center; gap: 4px; max-width: 74vw; padding: 5px 8px; background: rgba(0,0,0,.72); border: 1px solid rgba(255,255,255,.14); border-radius: 6px; font: 600 11px 'Segoe UI', sans-serif; color: #ece8e1; }
.rxp-bar b { margin-right: 6px; color: #ff4f5e; letter-spacing: .06em; text-transform: uppercase; }
.rxp-bar button { padding: 4px 8px; border-radius: 4px; background: rgba(255,255,255,.08); color: #ece8e1; font: inherit; }
.rxp-bar button:hover { background: rgba(255,79,94,.35); }
`

let started = false
/** Arranca a simulação (o App.tsx chama-a com ?ruina no endereço). */
export function startRuinPreview() {
  if (started) return
  started = true
  document.body.classList.add('ruin-preview')
  const style = document.createElement('style')
  style.textContent = CSS
  document.head.appendChild(style)
  setRuinMock(handle)
  const host = document.createElement('div')
  document.body.appendChild(host)
  createRoot(host).render(<Toolbar />)

  send('ruin:start', { links: { discord: 'https://discord.gg/', tebex: 'https://tebex.io/' }, staff: true })
  send('ruin:squad', { players: SQUAD })
  // ?ruina=squad | chat | staff | teleport abre logo esse ecrã (para as capturas)
  const first = new URLSearchParams(window.location.search).get('ruina')
  setTimeout(() => {
    const run = BUTTONS.find(([label]) => label.toLowerCase().startsWith(first ?? '-'))
    if (first === 'chat') CHAT.forEach(m => send('ruin:chat', m))
    if (run) run[1]()
    else openSquad()
  }, 50)
}
