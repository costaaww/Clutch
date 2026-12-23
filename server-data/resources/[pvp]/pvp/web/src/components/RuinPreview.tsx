// Pré-visualização dos ecrãs da Ruína no browser: npm run dev e abrir http://localhost:5173/?ruina
// Só existe em modo de desenvolvimento (o App.tsx só a carrega com import.meta.env.DEV). Faz de Lua: envia os dados e
// responde às ações, sem abrir o jogo. Os menus, as lojas, o banco e o marketplace são do
// ox_inventory e o chat é o do FiveM: esses só se veem no jogo.
import { createRoot } from 'react-dom/client'
import { emitNui } from '../hooks/useNui'
import { setRuinMock, type StaffData } from './Ruin'

// ------------------------------------------------------------------ dados de exemplo

const ITEMS: [string, string, string][] = [
  ['weapon_pistol50', 'Pistol .50', 'weapon'], ['weapon_smg', 'SMG', 'weapon'], ['weapon_carbinerifle_mk2', 'Carbine MK II', 'weapon'],
  ['clip', 'Carregador', 'consumivel'], ['medkit', 'Kit médico', 'consumivel'], ['at_grip', 'Punho', 'acessorio'],
]

// ------------------------------------------------------------------ "Lua" simulado

const send = (action: string, data?: unknown) => emitNui(action, data)
function handle(event: string, data: Record<string, unknown>) {
  switch (event) {
    case 'ruin:close':
      send('ruin:close')
      break
    case 'ruin:staff:action': {
      const target = STAFF.players.find(p => p.pid === Number(data.pid))
      if (!target) return { ok: false, error: 'Esse jogador não está na Ruína.' }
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
  items: ITEMS.map(([name, label, type]) => ({ name, label, type })),
}
// ------------------------------------------------------------------ barra para trocar de ecrã

const BUTTONS: [string, () => void][] = [
  ['Squad', () => {
    squadOn = !squadOn
    send('ruin:squad', squadOn ? { players: SQUAD } : false)
  }],
  ['HUD', () => { send('ruin:stats', { health: 72, armour: 45, streak: 3 }) }],
  ['Dominação', () => send('ruin:dom', Math.random() < .5 ? { kind: 'crew', name: 'Stab City', leader: 'Lobos', percent: 42 } : { kind: 'solo', name: 'Banco', leader: 'Nox', left: 30000 })],
  ['Guerra', () => send('ruin:dom', { kind: 'war', name: 'Stab City', leader: 'Lobos', percent: 42, left: 754000 })],
  ['Zona', () => send('ruin:zone', { kind: Math.random() < .5 ? 'red' : 'blue', name: 'Praça', left: 754000, kills: 3, place: 2, leader: { name: 'Nox', pid: 12, kills: 7 } })],
  ['Kill', () => send('ruin:kill', { killer: 'Nox', victim: 'Miguel', weapon: 'weapon_carbinerifle_mk2', head: Math.random() < .5 })],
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
  // ?ruina=staff abre logo esse ecrã (para as capturas)
  const first = new URLSearchParams(window.location.search).get('ruina')
  setTimeout(() => {
    const run = BUTTONS.find(([label]) => label.toLowerCase().startsWith(first ?? '-'))
    if (run) run[1]()
  }, 50)
}
