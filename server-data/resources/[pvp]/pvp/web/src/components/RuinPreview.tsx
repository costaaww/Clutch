// Pré-visualização dos ecrãs da Ruína no browser: npm run dev e abrir http://localhost:5173/?ruina
// Só existe em modo de desenvolvimento (o App.tsx só a carrega com import.meta.env.DEV). Faz de Lua: envia os dados e
// responde às ações, sem abrir o jogo. Os menus (squad, crew, teleporte) são do ox_lib e as lojas e o banco do
// ox_inventory: esses só se veem no jogo.
import { createRoot } from 'react-dom/client'
import { emitNui } from '../hooks/useNui'
import { setRuinMock, type MarketRow, type MyOfferRow, type OfferRow, type RuinItem, type StaffData } from './Ruin'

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
const INFO: Record<string, { label: string; type: RuinItem['type']; weight: number; price: number }> = {}
WEAPONS.forEach(([name, label, price, weight]) => { INFO[name] = { label, type: 'weapon', weight, price } })
const OTHERS: [string, string, RuinItem['type'], number][] = [
  ['armour', 'Colete', 'consumivel', 1000], ['bandage', 'Ligadura', 'consumivel', 100], ['medkit', 'Kit médico', 'consumivel', 500],
  ['clip', 'Carregador', 'consumivel', 250], ['energetico', 'Energético', 'consumivel', 200], ['at_flashlight', 'Lanterna', 'acessorio', 1000],
  ['at_suppressor_light', 'Silenciador de pistola', 'acessorio', 1000], ['at_grip', 'Punho', 'acessorio', 1000], ['at_compensator', 'Compensador', 'acessorio', 1000],
  ['at_scope_macro', 'Mira macro', 'acessorio', 1000], ['at_clip_extended_rifle', 'Carregador alargado (espingarda)', 'acessorio', 1000],
]
OTHERS.forEach(([name, label, type, price]) => { INFO[name] = { label, type, weight: 0.1, price } })

const item = (name: string, count: number): RuinItem => ({ name, count, label: INFO[name].label, type: INFO[name].type, weight: INFO[name].weight })

const MAX = { inventory: 50 }
let bank = 15250
const inv = {
  inventory: [item('weapon_pistol50', 2), item('weapon_carbinerifle_mk2', 1), item('weapon_smg', 1), item('weapon_revolver', 1), item('clip', 12), item('bandage', 5)],
}
const stash = [item('weapon_assaultrifle', 2), item('weapon_microsmg', 1), item('armour', 3), item('weapon_mg', 1)]

const MARKET = ['weapon_pistol50', 'weapon_carbinerifle_mk2', 'weapon_heavysniper', 'weapon_combatmg', 'weapon_revolver_mk2', 'weapon_smg',
  'weapon_rpg', 'weapon_specialcarbine', 'weapon_microsmg']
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
  { offerId: ++offerId, item: 'weapon_mg', label: 'MG', type: 'arma', price: 9000, sold: false },
]
// ------------------------------------------------------------------ "Lua" simulado

const weightOf = (list: RuinItem[]) => list.reduce((sum, it) => sum + it.weight * it.count, 0)
const marketRows = (): MarketRow[] => MARKET.map(name => ({
  item: name, label: INFO[name].label, type: INFO[name].type === 'weapon' ? 'arma' : 'carro', offers: offers[name].length,
  price: offers[name].length ? Math.min(...offers[name].map(o => o.price)) : undefined,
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
const send = (action: string, data?: unknown) => emitNui(action, data)
const sendMarket = () => send('ruin:market', {
  items: marketRows(), mine: [...myOffers], sellable: structuredClone(inv.inventory.filter(i => i.type === 'weapon')), bank, safe: true,
})
const OK = { ok: true }

function handle(event: string, data: Record<string, unknown>) {
  const name = String(data.item ?? '')
  const count = Math.max(1, Number(data.count) || 1)
  switch (event) {
    case 'ruin:close':
      send('ruin:close')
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
      if (bank < offer.price) return feed('~r~Não tens esse dinheiro no banco.')
      if (!fits(inv.inventory, MAX.inventory, name, 1)) return feed('~r~Não tens espaço suficiente')
      bank -= offer.price
      list.splice(list.indexOf(offer), 1)
      give(inv.inventory, name, 1)
      sendMarket()
      send('ruin:offers', { item: name, items: [...list] })
      feed('~g~Compra realizada')
      return OK
    }
    case 'ruin:market:publish': {
      if (!take(inv.inventory, name, count)) return feed('~r~Não tens esse item')
      for (let i = 0; i < count; i++) {
        myOffers.push({ offerId: ++offerId, item: name, label: INFO[name].label, type: INFO[name].type === 'weapon' ? 'arma' : 'carro', price: Number(data.price) || 1, sold: false })
      }
      sendMarket()
      feed('~g~Item anunciado')
      return OK
    }
    case 'ruin:market:claim':
    case 'ruin:market:delete': {
      const offer = myOffers.find(o => o.offerId === Number(data.offerId))
      if (!offer) break
      myOffers.splice(myOffers.indexOf(offer), 1)
      if (event === 'ruin:market:claim') { bank += offer.price; feed('~g~Dinheiro resgatado para o banco') }
      else { give(inv.inventory, offer.item, 1); feed('~g~Oferta apagada') }
      sendMarket()
      return OK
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
  items: [...WEAPONS.map(w => ({ name: w[0], label: w[1], type: 'weapon' })), ...OTHERS.map(o => ({ name: o[0], label: o[1], type: o[2] }))],
}
const CHAT = [
  { id: 2, pid: 31, name: 'Kira', text: 'alguém para farmar?' },
  { id: 7, pid: 58, name: 'Duarte', text: 'vendo Deluxo no mercado, barato' },
  { id: 1, pid: 12, name: 'Nox', text: 'cuidado no IKEA, está lá uma squad de 4', staff: true },
]

/** Notificação do Clutch, como no jogo. ~g~ = correu bem, ~r~ = erro. */
function feed(text: string) {
  const type = text.startsWith('~g~') ? 'success' : text.startsWith('~r~') ? 'error' : 'info'
  send('notify', { type, text: text.replace(/~[a-zA-Z_]+~/g, '') })
}

// ------------------------------------------------------------------ barra para trocar de ecrã

function openMarket() {
  sendMarket()
  send('ruin:marketOpen')
}

const BUTTONS: [string, () => void][] = [
  ['Marketplace', openMarket],
  ['Squad', () => {
    squadOn = !squadOn
    send('ruin:squad', squadOn ? { players: SQUAD } : false)
  }],
  ['HUD', () => { send('ruin:stats', { health: 72, armour: 45, streak: 3 }) }],
  ['Dominação', () => send('ruin:dom', Math.random() < .5 ? { kind: 'crew', name: 'Stab City', leader: 'Lobos', percent: 42 } : { kind: 'solo', name: 'Banco', leader: 'Nox', left: 30000 })],
  ['Zona', () => send('ruin:zone', { kind: Math.random() < .5 ? 'red' : 'blue', name: 'Praça', left: 754000, kills: 3, place: 2, leader: { name: 'Nox', pid: 12, kills: 7 } })],
  ['Kill', () => send('ruin:kill', { killer: 'Nox', victim: 'Miguel', weapon: 'weapon_carbinerifle_mk2', head: Math.random() < .5 })],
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

  send('ruin:start', { staff: true })
  send('ruin:squad', { players: SQUAD })
  // ?ruina=marketplace | chat | staff abre logo esse ecrã (para as capturas)
  const first = new URLSearchParams(window.location.search).get('ruina')
  setTimeout(() => {
    const run = BUTTONS.find(([label]) => label.toLowerCase().startsWith(first ?? '-'))
    if (first === 'chat') CHAT.forEach(m => send('ruin:chat', m))
    if (run) run[1]()
    else openMarket()
  }, 50)
}
