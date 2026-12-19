import { useCallback, useEffect, useRef, useState, type MouseEvent as ReactMouseEvent } from 'react'
import { t } from '../i18n'
import { fetchNui, useNuiEvent } from '../hooks/useNui'
import { useNow } from '../hooks/useNow'
import type { Result } from '../types'
import { ItemIcon } from './RuinIcons'

// Modo Ruína: HUD (dinheiro, nível, zona, atalhos, vida) e o painel (inventário em grelha, saque, mercado,
// classificação, perfil e os NPCs das bases). O Lua (client/ruin.lua) manda o estado; cada ação passa pelo servidor.

export type RuinKind = 'weapon' | 'ammo' | 'heal' | 'armour' | 'vehicle' | 'junk'
export type NpcRole = 'shop' | 'guns' | 'garage' | 'stash' | 'medic' | 'travel'
export interface RuinItem {
  id: string; count: number; label: string; kind: RuinKind; weight: number; icon?: string; vclass?: string
  sell: number; shop?: NpcRole; level?: number; heal?: number; armour?: number; ammo?: string
}
export interface RuinShopItem { id: string; label: string; kind: RuinKind; price: number; pack: number; level: number; weight: number; icon?: string; vclass?: string; shop: NpcRole }
export interface HotZone { id: string; label: string; endsIn: number }
export interface RuinState {
  money: number; xp: number; level: number; levelXp: number; nextXp?: number
  bag: RuinItem[]; pocket: RuinItem[]; stash: RuinItem[]
  bagWeight: number; pocketWeight: number; stashWeight: number; bagCap: number; pocketCap: number; stashCap: number
  zone: 'safe' | 'hot' | 'wild'; zoneLabel?: string; base?: string; combat: number
  kills: number; deaths: number; zkills: number; hotKills: number
  shortcuts: string[]; vehicle?: string; dead: boolean; hot?: HotZone
  medicPrice: number; travelPrice: number
}
export interface RuinContainer { id: number; kind: 'bag' | 'airdrop' | 'corpse'; label?: string; items: RuinItem[] }
interface Offer { id: number; item: string; label: string; kind: RuinKind; icon?: string; vclass?: string; weight: number; qty: number; price: number; seller: string; mine: boolean }
interface TopRow { rank: number; name: string; level: number; xp: number; kills: number; deaths: number; zkills: number; hotKills: number; me: boolean }
interface BaseInfo { id: string; label: string }
type Tab = 'inventory' | 'loot' | 'market' | 'top' | 'profile'
type Place = 'bag' | 'pocket' | 'stash' | 'container'
interface PanelOpen { state: RuinState; shop?: RuinShopItem[]; container?: RuinContainer; tab?: Tab; npc?: NpcRole }
interface FeedEntry { key: number; text: string; kind: string }
interface Killed { name: string; hp: number; armour: number }
type RuinResult = Result & { state?: RuinState; container?: RuinContainer; offers?: Offer[]; players?: TopRow[]; fee?: number }

const SLOTS = [0, 1, 2, 3, 4]
const arr = <T,>(v: unknown): T[] => (Array.isArray(v) ? (v as T[]) : [])
const fixState = (s: RuinState): RuinState => {
  const sc = arr<string>(s.shortcuts)
  return { ...s, bag: arr(s.bag), pocket: arr(s.pocket), stash: arr(s.stash), shortcuts: SLOTS.map(i => (typeof sc[i] === 'string' ? sc[i] : '')) }
}
const fixContainer = (c?: RuinContainer) => (c ? { ...c, items: arr<RuinItem>(c.items) } : undefined)
const money = (n: number) => `${Math.round(n).toLocaleString('pt-PT')} $`
const kg = (n: number) => `${n.toFixed(1)} kg`
const num = (n: number) => Math.round(n).toLocaleString('pt-PT')

let feedKey = 0

/** Estado da Ruína guardado no App (sobrevive à troca entre lobby e jogo). */
export function useRuin() {
  const [state, setState] = useState<RuinState | null>(null)
  const [shop, setShop] = useState<RuinShopItem[]>([])
  const [bases, setBases] = useState<BaseInfo[]>([])
  const [panel, setPanel] = useState<PanelOpen | null>(null)
  const [vitals, setVitals] = useState({ hp: 100, armour: 0 })
  const [feed, setFeed] = useState<FeedEntry[]>([])
  const [event, setEvent] = useState<{ text: string; key: number } | null>(null)
  const [combatEnds, setCombatEnds] = useState(0)
  const [protectEnds, setProtectEnds] = useState(0)
  const [deadUntil, setDeadUntil] = useState(0)
  const [killed, setKilled] = useState<Killed | null>(null)
  const [hot, setHot] = useState<{ id: string; label: string; endsAt: number } | null>(null)
  const [weapon, setWeapon] = useState('')

  const addFeed = useCallback((text: string, kind: string) => {
    const key = ++feedKey
    setFeed(list => [...list.slice(-5), { key, text, kind }])
    setTimeout(() => setFeed(list => list.filter(e => e.key !== key)), 6500)
  }, [])
  const takeHot = (h?: HotZone | null) => { if (h && h.id) setHot({ id: h.id, label: h.label, endsAt: Date.now() + (h.endsIn || 0) * 1000 }) }

  useNuiEvent<{ state: RuinState; shop: RuinShopItem[]; hot?: HotZone; bases?: BaseInfo[] }>('ruin:start', d => {
    setState(fixState(d.state)); setShop(arr(d.shop)); setBases(arr(d.bases)); setFeed([]); setEvent(null); setDeadUntil(0); setCombatEnds(0); setKilled(null)
    takeHot(d.hot ?? d.state.hot)
  })
  useNuiEvent('ruin:stop', () => { setState(null); setPanel(null); setFeed([]); setEvent(null); setDeadUntil(0); setKilled(null); setHot(null) })
  useNuiEvent<RuinState>('ruin:state', s => {
    const fixed = fixState(s)
    setState(fixed)
    setPanel(p => (p ? { ...p, state: fixed } : p))
    if (s.combat > 0) setCombatEnds(Date.now() + s.combat * 1000)
    if (s.hot) takeHot(s.hot)
  })
  useNuiEvent<{ zone: RuinState['zone']; label?: string; base?: string; protect?: number }>('ruin:zone', z => {
    setState(s => (s ? { ...s, zone: z.zone, zoneLabel: z.label, base: z.base } : s))
    setProtectEnds(z.protect ? Date.now() + z.protect * 1000 : 0)
  })
  useNuiEvent<HotZone>('ruin:hot', h => takeHot(h))
  useNuiEvent<number>('ruin:combat', sec => setCombatEnds(Date.now() + sec * 1000))
  useNuiEvent<{ hp: number; armour: number }>('ruin:vitals', setVitals)
  useNuiEvent<string>('ruin:weapon', w => setWeapon(typeof w === 'string' ? w : ''))
  useNuiEvent<{ text: string; kind: string }>('ruin:feed', f => addFeed(f.text, f.kind))
  useNuiEvent<{ text: string }>('ruin:event', e => setEvent({ text: e.text, key: Date.now() }))
  useNuiEvent<{ seconds: number } | false>('ruin:dead', d => {
    setDeadUntil(d ? Date.now() + d.seconds * 1000 : 0)
    if (d) setCombatEnds(0); else setKilled(null)
  })
  useNuiEvent<Killed | false>('ruin:killed', k => setKilled(k || null))
  useNuiEvent<PanelOpen | false>('ruin:panel', d => {
    if (!d) return setPanel(null)
    if (Array.isArray(d.shop)) setShop(d.shop)
    setPanel({ ...d, state: fixState(d.state), container: fixContainer(d.container) })
  })

  useEffect(() => {
    if (!event) return
    const id = setTimeout(() => setEvent(null), 7000)
    return () => clearTimeout(id)
  }, [event])

  // Fim do combate: aviso no feed.
  useEffect(() => {
    const ms = combatEnds - Date.now()
    if (!combatEnds || ms <= 0) return
    const id = setTimeout(() => addFeed(t('Já não estás em combate.'), 'safe'), ms + 150)
    return () => clearTimeout(id)
  }, [combatEnds, addFeed])

  return { state, shop, bases, panel, setPanel, vitals, feed, event, combatEnds, protectEnds, deadUntil, killed, hot, weapon }
}

export type RuinView = ReturnType<typeof useRuin>

// ------------------------------------------------------------------ HUD

const ZONE_TEXT: Record<RuinState['zone'], string> = { safe: 'Zona segura', hot: 'Zona quente', wild: 'Terra de ninguém' }

const itemCount = (s: RuinState, id: string) => (s.bag.find(i => i.id === id)?.count ?? 0) + (s.pocket.find(i => i.id === id)?.count ?? 0)
const itemInfo = (s: RuinState, id: string) => s.bag.find(i => i.id === id) ?? s.pocket.find(i => i.id === id) ?? s.stash.find(i => i.id === id)

function XpBar({ s }: { s: RuinState }) {
  const span = s.nextXp ? s.nextXp - s.levelXp : 1
  const pct = s.nextXp ? Math.min(100, Math.max(0, ((s.xp - s.levelXp) * 100) / span)) : 100
  return (
    <div className="rh-level">
      <span className="rh-lv">{s.level}</span>
      <div className="rh-level-mid">
        <span className="rh-xpbar"><i style={{ width: `${pct}%` }} /></span>
        <small className="mono">{num(s.xp - s.levelXp)} / {s.nextXp ? num(span) : '—'} XP</small>
      </div>
      <span className="rh-lv next">{s.nextXp ? s.level + 1 : 'MÁX'}</span>
    </div>
  )
}

function Hotbar({ s, weapon, compact }: { s: RuinState; weapon?: string; compact?: boolean }) {
  return (
    <div className={`rh-hotbar ${compact ? 'compact' : ''}`}>
      {SLOTS.map(i => {
        const id = s.shortcuts[i]
        const it = id ? itemInfo(s, id) : undefined
        const n = id ? itemCount(s, id) : 0
        return (
          <div key={i} className={`rh-slot ${id && n === 0 ? 'empty-item' : ''} ${id && weapon === id ? 'active' : ''}`}>
            <b className="rh-slot-key">{i + 1}</b>
            {it && <ItemIcon item={it} size="sm" />}
            {it && n > 1 && <span className="rh-slot-count mono">{num(n)}</span>}
          </div>
        )
      })}
    </div>
  )
}

export function RuinHud({ view }: { view: RuinView }) {
  const { state, vitals, feed, event, combatEnds, protectEnds, deadUntil, killed, hot, weapon, panel } = view
  const now = useNow(true, 250)
  if (!state) return null
  const combat = Math.max(0, Math.ceil((combatEnds - now) / 1000))
  const protect = Math.max(0, Math.ceil((protectEnds - now) / 1000))
  const respawn = Math.max(0, Math.ceil((deadUntil - now) / 1000))
  const hotMin = hot ? Math.max(0, Math.ceil((hot.endsAt - now) / 60000)) : 0

  return (
    <div className={`ruin-hud ${panel ? 'under-panel' : ''} ${deadUntil > 0 ? 'is-dead' : ''}`}>
      <div className="rh-top-left">
        <div className="rh-brand">{t('Ruína')}</div>
        <div className={`rh-zone ${state.zone}`}>
          <span className="rh-zone-dot" />
          <span>{t(ZONE_TEXT[state.zone])}</span>
          {state.zoneLabel && <b>{t(state.zoneLabel)}</b>}
        </div>
        {combat > 0 && <div className="rh-pill danger">{t('Em combate')} <span className="mono">{combat}s</span></div>}
        {protect > 0 && <div className="rh-pill ok">{t('Protegido')} <span className="mono">{protect}s</span></div>}
        {hot && (
          <div className="rh-hotinfo">
            <span className="rh-hot-dot" />{t('Zona quente')}: <b>{t(hot.label)}</b>
            <span className="muted mono">{t('muda em {0} min', hotMin)}</span>
          </div>
        )}
      </div>

      <div className="rh-top-center"><XpBar s={state} /></div>

      <div className="rh-top-right">
        <div className="rh-money mono">{money(state.money)}</div>
        {state.vehicle && <div className="rh-vehicle">{t('Veículo')}: <b>{t(state.vehicle)}</b> <kbd>K</kbd></div>}
      </div>

      <div className="rh-feed">
        {feed.map(f => <div key={f.key} className={`rh-feed-row ${f.kind}`}>{f.text}</div>)}
      </div>

      {event && <div className="rh-event" key={event.key}><small>{t('Evento')}</small>{event.text}</div>}

      <div className="rh-bottom">
        <div className="rh-vitals">
          <div className="rh-bar armour"><i style={{ width: `${Math.min(100, vitals.armour)}%` }} /></div>
          <div className="rh-bar hp"><i style={{ width: `${vitals.hp}%` }} /></div>
        </div>
        <Hotbar s={state} weapon={weapon} />
      </div>

      <div className="rh-keys">
        <span><kbd>TAB</kbd> {t('Inventário')}</span>
        <span><kbd>E</kbd> {t('Interagir')}</span>
        <span><kbd>F1</kbd> {t('Curar')}</span>
        <span><kbd>F2</kbd> {t('Colete')}</span>
      </div>

      {deadUntil > 0 && (
        <div className="rh-dead">
          <h2>{t('Morreste')}</h2>
          {killed && (
            <div className="rh-killer">
              <small>{t('Abatido por')}</small>
              <b>{killed.name}</b>
              <div className="rh-killer-bars">
                <span className="rh-bar hp"><i style={{ width: `${killed.hp}%` }} /></span>
                <span className="rh-bar armour"><i style={{ width: `${Math.min(100, killed.armour)}%` }} /></span>
              </div>
              <small className="mono muted">{t('Ficou com {0}% de vida e {1} de colete', killed.hp, killed.armour)}</small>
            </div>
          )}
          <p>{respawn > 0 ? t('A renascer na base mais perto em {0} s', respawn) : t('A renascer…')}</p>
        </div>
      )}
    </div>
  )
}

// ------------------------------------------------------------------ painel

const NPC_TITLE: Record<NpcRole, string> = { shop: 'Loja', guns: 'Armeiro', garage: 'Garagem', stash: 'Cofre', medic: 'Médico', travel: 'Viagens' }
const NPC_TEXT: Record<NpcRole, string> = {
  shop: 'Munições, ligaduras, kits médicos e coletes. Também compra o que trazes da rua.',
  guns: 'As armas abrem com o teu nível. As melhores só aparecem nas caixas do céu.',
  garage: 'Os veículos ficam na mochila: usa-os para os tirar e K para os guardar.',
  stash: 'O cofre nunca se perde. Arrasta itens entre a mochila e o cofre.',
  medic: 'Trata os ferimentos todos de uma vez.',
  travel: 'Viagem rápida para outra base.',
}
const KIND_FILTERS: { id: 'all' | RuinKind; label: string }[] = [
  { id: 'all', label: 'Tudo' }, { id: 'weapon', label: 'Armas' }, { id: 'ammo', label: 'Munições' }, { id: 'heal', label: 'Saúde' },
  { id: 'armour', label: 'Coletes' }, { id: 'vehicle', label: 'Veículos' }, { id: 'junk', label: 'Materiais' },
]
const USABLE: RuinKind[] = ['heal', 'armour', 'vehicle']

interface DragState { item: RuinItem; from: Place | 'slot'; slot?: number; x: number; y: number; sx: number; sy: number; active: boolean }
type Run = (event: string, data?: object) => Promise<Result>

function Weight({ value, cap }: { value: number; cap: number }) {
  const pct = Math.min(100, (value * 100) / Math.max(1, cap))
  return (
    <div className="rp-weight">
      <span className={`rp-weight-bar ${pct > 90 ? 'full' : ''}`}><i style={{ width: `${pct}%` }} /></span>
      <span className="mono">{kg(value)} / {kg(cap)}</span>
    </div>
  )
}

export function RuinPanel({ view, run }: { view: RuinView; run: Run }) {
  const { panel, setPanel, shop, bases, weapon } = view
  const [tab, setTab] = useState<Tab>(panel?.tab ?? 'inventory')
  const [busy, setBusy] = useState(false)
  const [selected, setSelected] = useState<{ place: Place; id: string } | null>(null)
  const [drag, setDrag] = useState<DragState | null>(null)
  const dragRef = useRef<DragState | null>(null)
  const hoverRef = useRef<{ place: Place; id: string } | null>(null)
  const [offers, setOffers] = useState<Offer[] | null>(null)
  const [fee, setFee] = useState(0.05)
  const [top, setTop] = useState<TopRow[] | null>(null)

  const s = panel?.state
  const container = panel?.container
  const npc = panel?.npc

  const act = async (event: string, data: object = {}) => {
    if (busy) return undefined
    setBusy(true)
    const res = (await run(event, data)) as RuinResult
    setBusy(false)
    if (res?.state || event === 'ruin:loot') {
      setPanel(p => (p ? {
        ...p,
        state: res.state ? fixState(res.state) : p.state,
        container: event === 'ruin:loot' ? fixContainer(res.container) : p.container,
      } : p))
    }
    if (res && Array.isArray(res.offers)) setOffers(res.offers)
    return res
  }
  const actRef = useRef(act)
  actRef.current = act

  // Abas: a pedida pelo Lua (saque) ou o inventário.
  useEffect(() => { setTab(panel?.tab ?? 'inventory'); setSelected(null) }, [panel?.tab, panel?.container?.id, panel?.npc])
  useEffect(() => {
    if (tab === 'market' && !npc) {
      run('ruin:market').then(r => { const res = r as RuinResult; if (Array.isArray(res.offers)) setOffers(res.offers); if (res.fee) setFee(res.fee) })
    }
    if (tab === 'top' && !npc) run('ruin:top').then(r => { const res = r as RuinResult; setTop(arr(res.players)) })
  }, [tab, npc, run])

  // Teclas: ESC/TAB/I fecham; 1–5 com o rato em cima de um item põem-no nesse atalho.
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      const typing = (e.target as HTMLElement | null)?.tagName === 'INPUT'
      if (e.key === 'Escape' || (!typing && (e.key === 'Tab' || e.key === 'i' || e.key === 'I'))) {
        e.preventDefault()
        fetchNui('ruin:close')
        return
      }
      if (!typing && /^[1-5]$/.test(e.key)) {
        const h = hoverRef.current
        if (h && (h.place === 'bag' || h.place === 'pocket')) actRef.current('ruin:shortcut', { slot: Number(e.key), item: h.id })
      }
    }
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  }, [])

  // Arrastar (com o rato, sem o drag-and-drop do browser, que falha no CEF).
  const onDrop = (d: DragState, target: string | null) => {
    if (d.from === 'slot') {
      if (target?.startsWith('slot:')) {
        const to = Number(target.slice(5))
        if (to !== d.slot) act('ruin:shortcut', { slot: to, fromSlot: d.slot })
      } else if (!target || !target.startsWith('slot')) act('ruin:shortcut', { slot: d.slot, item: '' })
      return
    }
    if (!target) return
    if (target.startsWith('slot:')) {
      if (d.from === 'bag' || d.from === 'pocket') act('ruin:shortcut', { slot: Number(target.slice(5)), item: d.item.id })
      return
    }
    if (d.from === 'container') {
      if (target === 'bag' && container) act('ruin:loot', { container: container.id, item: d.item.id, count: d.item.count })
      return
    }
    if (target === 'sell' && npc && d.item.sell > 0) { act('ruin:sell', { item: d.item.id, from: d.from, count: d.item.count }); return }
    if (target !== d.from && (target === 'bag' || target === 'pocket' || target === 'stash')) act('ruin:move', { item: d.item.id, from: d.from, to: target, count: d.item.count })
  }
  const onDropRef = useRef(onDrop)
  onDropRef.current = onDrop

  useEffect(() => {
    const move = (e: MouseEvent) => {
      const d = dragRef.current
      if (!d) return
      const active = d.active || Math.abs(e.clientX - d.sx) + Math.abs(e.clientY - d.sy) > 5
      const next = { ...d, x: e.clientX, y: e.clientY, active }
      dragRef.current = next
      if (active) setDrag(next)
    }
    const up = (e: MouseEvent) => {
      const d = dragRef.current
      dragRef.current = null
      setDrag(null)
      if (!d || !d.active) return
      const el = document.elementFromPoint(e.clientX, e.clientY) as HTMLElement | null
      onDropRef.current(d, el?.closest('[data-drop]')?.getAttribute('data-drop') ?? null)
    }
    window.addEventListener('mousemove', move)
    window.addEventListener('mouseup', up)
    return () => { window.removeEventListener('mousemove', move); window.removeEventListener('mouseup', up) }
  }, [])

  if (!panel || !s) return null
  const safe = s.zone === 'safe'
  const startDrag = (e: ReactMouseEvent, item: RuinItem, from: Place | 'slot', slot?: number) => {
    if (e.button !== 0) return
    dragRef.current = { item, from, slot, x: e.clientX, y: e.clientY, sx: e.clientX, sy: e.clientY, active: false }
  }

  const listOf = (place: Place): RuinItem[] => place === 'container' ? (container?.items ?? []) : s[place]
  const sel = selected ? listOf(selected.place).find(i => i.id === selected.id) : undefined
  const slotOf = (id: string) => s.shortcuts.indexOf(id)

  // Ação rápida (duplo clique): usar, tirar do saque ou trazer do cofre.
  const quick = (item: RuinItem, place: Place) => {
    if (place === 'container' && container) act('ruin:loot', { container: container.id, item: item.id, count: item.count })
    else if (place === 'stash') act('ruin:move', { item: item.id, from: 'stash', to: 'bag', count: item.count })
    else if (USABLE.includes(item.kind)) act('ruin:use', { item: item.id })
  }

  const Grid = ({ place, items, title, sub, weight, cap, min = 12, extra }: {
    place: Place; items: RuinItem[]; title: string; sub?: string; weight?: number; cap?: number; min?: number; extra?: JSX.Element
  }) => {
    const empty = Math.max(0, min - items.length)
    return (
      <section className={`rp-grid-box drop-${place}`} data-drop={place}>
        <header className="rp-grid-head">
          <h3>{t(title)} {sub && <span className="rp-sub">{t(sub)}</span>}</h3>
          {extra}
          {weight !== undefined && cap !== undefined && <Weight value={weight} cap={cap} />}
        </header>
        <div className="rp-grid">
          {items.map(item => {
            const slot = place === 'bag' || place === 'pocket' ? slotOf(item.id) : -1
            const isSel = selected?.place === place && selected.id === item.id
            return (
              <div
                key={item.id}
                className={`rp-tile k-${item.kind} ${isSel ? 'sel' : ''} ${drag?.active && drag.item.id === item.id && drag.from === place ? 'dragging' : ''}`}
                onMouseDown={e => { startDrag(e, item, place); setSelected({ place, id: item.id }) }}
                onDoubleClick={() => quick(item, place)}
                onMouseEnter={() => { hoverRef.current = { place, id: item.id } }}
                onMouseLeave={() => { if (hoverRef.current?.id === item.id) hoverRef.current = null }}
              >
                <ItemIcon item={item} />
                {item.count > 1 && <span className="rp-tile-count mono">{num(item.count)}</span>}
                {slot >= 0 && <span className="rp-tile-key">{slot + 1}</span>}
                <span className="rp-tile-name">{t(item.label)}</span>
              </div>
            )
          })}
          {Array.from({ length: empty }, (_, i) => <div key={`e${i}`} className="rp-tile empty" />)}
        </div>
      </section>
    )
  }

  // Painel da direita: o item escolhido e o que se pode fazer com ele.
  const Detail = () => {
    if (!sel || !selected) {
      return (
        <aside className="rp-detail">
          <div className="rp-detail-empty">
            <p>{t('Escolhe um item para ver o que podes fazer com ele.')}</p>
            <ul>
              <li>{t('Arrasta entre a mochila e o contentor protegido.')}</li>
              <li>{t('Arrasta para os atalhos em baixo, ou passa o rato e carrega 1–5.')}</li>
              <li>{t('Duplo clique para usar.')}</li>
            </ul>
          </div>
        </aside>
      )
    }
    const place = selected.place
    const it = sel
    const buttons: { label: string; onClick: () => void; kind?: 'primary' | 'danger' }[] = []
    const both = (label: string, fn: (n: number) => void, kind?: 'primary' | 'danger') => {
      buttons.push({ label: it.count > 1 ? `${label} 1` : label, onClick: () => fn(1), kind })
      if (it.count > 1) buttons.push({ label: `${label} ${t('tudo')}`, onClick: () => fn(it.count), kind })
    }
    if (place === 'container' && container) both(t('Tirar'), n => act('ruin:loot', { container: container.id, item: it.id, count: n }), 'primary')
    if ((place === 'bag' || place === 'pocket') && USABLE.includes(it.kind)) buttons.push({ label: t('Usar'), onClick: () => act('ruin:use', { item: it.id }), kind: 'primary' })
    if (place === 'bag') both(t('→ Contentor'), n => act('ruin:move', { item: it.id, from: 'bag', to: 'pocket', count: n }))
    if (place === 'pocket') both(t('→ Mochila'), n => act('ruin:move', { item: it.id, from: 'pocket', to: 'bag', count: n }))
    if (npc === 'stash' && (place === 'bag' || place === 'pocket')) both(t('→ Cofre'), n => act('ruin:move', { item: it.id, from: place, to: 'stash', count: n }))
    if (place === 'stash') {
      both(t('→ Mochila'), n => act('ruin:move', { item: it.id, from: 'stash', to: 'bag', count: n }), 'primary')
      both(t('→ Contentor'), n => act('ruin:move', { item: it.id, from: 'stash', to: 'pocket', count: n }))
    }
    if (npc && npc !== 'stash' && it.shop === npc && it.sell > 0 && place !== 'container') {
      both(`${t('Vender')} (${money(it.sell)})`, n => act('ruin:sell', { item: it.id, from: place, count: n }), 'danger')
    }
    if (place === 'bag' || place === 'pocket') both(t('Largar'), n => act('ruin:drop', { item: it.id, from: place, count: n }), 'danger')
    const slot = slotOf(it.id)
    return (
      <aside className="rp-detail">
        <div className="rp-detail-icon"><ItemIcon item={it} size="lg" /></div>
        <h3 className="rp-detail-name">{t(it.label)}</h3>
        <div className="rp-detail-meta">
          <span>×{num(it.count)}</span>
          <span>{kg(it.weight * it.count)}</span>
          {it.sell > 0 && <span>{t('vale')} {money(it.sell)}</span>}
        </div>
        {it.kind === 'weapon' && it.ammo ? <p className="muted small">{t('Munições na mochila e no contentor: {0}', num(itemCount(s, `ammo_${it.ammo}`)))}</p> : null}
        {it.heal ? <p className="muted small">{t('Cura {0}% da vida.', it.heal)}</p> : null}
        {it.armour ? <p className="muted small">{t('Dá {0} de colete.', it.armour)}</p> : null}
        <div className="rp-detail-actions">
          {buttons.map(b => <button key={b.label} className={`rp-btn ${b.kind ?? ''}`} disabled={busy} onClick={b.onClick}>{b.label}</button>)}
        </div>
        {(place === 'bag' || place === 'pocket') && (
          <div className="rp-detail-slots">
            <small>{t('Atalho')}</small>
            <div>
              {SLOTS.map(i => (
                <button key={i} className={`rp-key ${slot === i ? 'on' : ''}`} onClick={() => act('ruin:shortcut', { slot: i + 1, item: slot === i ? '' : it.id })}>{i + 1}</button>
              ))}
            </div>
          </div>
        )}
      </aside>
    )
  }

  const tabs: { id: Tab; label: string; show: boolean }[] = [
    { id: 'inventory', label: 'Inventário', show: true },
    { id: 'loot', label: container?.kind === 'airdrop' ? 'Caixa do céu' : container?.kind === 'corpse' ? 'Corpo' : 'Saque', show: !!container },
    { id: 'market', label: 'Mercado', show: true },
    { id: 'top', label: 'Classificação', show: true },
    { id: 'profile', label: 'Perfil', show: true },
  ]
  const current: Tab = tabs.find(x => x.id === tab && x.show) ? tab : 'inventory'
  const containerTitle = container?.kind === 'airdrop' ? 'Caixa do céu' : container?.kind === 'corpse' ? 'Zombie' : t('Mochila de {0}', container?.label ?? '?')

  let body: JSX.Element
  if (npc === 'shop' || npc === 'guns' || npc === 'garage') {
    const catalog = shop.filter(i => i.shop === npc)
    const sellable = [...s.bag.map(i => ({ i, from: 'bag' as Place })), ...s.pocket.map(i => ({ i, from: 'pocket' as Place }))].filter(x => x.i.shop === npc && x.i.sell > 0)
    body = (
      <div className="rp-npc-shop">
        <section className="rp-catalog">
          <h3>{t('Comprar')} <span className="rp-sub">{t(NPC_TEXT[npc])}</span></h3>
          <div className="rp-cards">
            {catalog.map(item => {
              const locked = s.level < item.level
              return (
                <div key={item.id} className={`rp-card ${locked ? 'locked' : ''}`}>
                  <ItemIcon item={item} />
                  <b>{t(item.label)}{item.pack > 1 ? ` ×${item.pack}` : ''}</b>
                  <span className="muted small">{locked ? t('Nível {0}', item.level) : kg(item.weight)}</span>
                  <button className="rp-btn primary" disabled={busy || locked || s.money < item.price} onClick={() => act('ruin:buy', { item: item.id })}>{money(item.price)}</button>
                </div>
              )
            })}
          </div>
        </section>
        <section className="rp-sell" data-drop="sell">
          <h3>{t('Vender')} <span className="rp-sub">{t('arrasta para aqui ou carrega no preço')}</span></h3>
          {sellable.length === 0 && <p className="muted small">{t('Não tens nada que esta loja compre.')}</p>}
          {sellable.map(({ i, from }) => (
            <div key={`${from}:${i.id}`} className="rp-row">
              <ItemIcon item={i} size="sm" />
              <span className="rp-row-name">{t(i.label)} <small className="muted mono">×{num(i.count)}</small></span>
              <button className="rp-btn danger" disabled={busy} onClick={() => act('ruin:sell', { item: i.id, from, count: 1 })}>{money(i.sell)}</button>
              {i.count > 1 && <button className="rp-btn danger" disabled={busy} onClick={() => act('ruin:sell', { item: i.id, from, count: i.count })}>{t('Tudo')} {money(i.sell * i.count)}</button>}
            </div>
          ))}
          {npc === 'garage' && s.vehicle && (
            <div className="rp-vehicle-out">
              <span>{t('Veículo cá fora')}: <b>{t(s.vehicle)}</b></span>
              <button className="rp-btn" disabled={busy} onClick={() => act('ruin:storeVehicle')}>{t('Guardar')}</button>
            </div>
          )}
        </section>
      </div>
    )
  } else if (npc === 'stash') {
    body = (
      <div className="rp-inv">
        <div className="rp-col">
          <Grid place="bag" items={s.bag} title="Mochila" weight={s.bagWeight} cap={s.bagCap} min={12} />
          <Grid place="pocket" items={s.pocket} title="Contentor protegido" weight={s.pocketWeight} cap={s.pocketCap} min={4} />
        </div>
        <div className="rp-col">
          <Grid place="stash" items={s.stash} title="Cofre" sub="nunca se perde" weight={s.stashWeight} cap={s.stashCap} min={20} />
        </div>
        <Detail />
      </div>
    )
  } else if (npc === 'medic') {
    body = (
      <div className="rp-center-card">
        <h3>{t('Tratamento')}</h3>
        <p className="muted">{t(NPC_TEXT.medic)}</p>
        <div className="rp-vitals-big"><span className="rh-bar hp"><i style={{ width: `${view.vitals.hp}%` }} /></span><b className="mono">{view.vitals.hp}%</b></div>
        <button className="rp-btn primary wide" disabled={busy || view.vitals.hp >= 100 || s.money < s.medicPrice} onClick={() => act('ruin:heal')}>
          {view.vitals.hp >= 100 ? t('Não estás ferido') : `${t('Tratar')} · ${money(s.medicPrice)}`}
        </button>
      </div>
    )
  } else if (npc === 'travel') {
    body = (
      <div className="rp-travel">
        <p className="muted">{t(NPC_TEXT.travel)} {t('Custa {0} e não dá para viajar em combate.', money(s.travelPrice))}</p>
        <div className="rp-travel-list">
          {bases.map(b => (
            <div key={b.id} className={`rp-travel-card ${b.id === s.base ? 'here' : ''}`}>
              <small>{b.id === s.base ? t('Estás aqui') : t('Base')}</small>
              <b>{t(b.label)}</b>
              <button className="rp-btn primary" disabled={busy || b.id === s.base || s.money < s.travelPrice} onClick={() => act('ruin:travel', { base: b.id })}>{t('Viajar')} · {money(s.travelPrice)}</button>
            </div>
          ))}
        </div>
      </div>
    )
  } else if (current === 'loot' && container) {
    body = (
      <div className="rp-inv">
        <div className="rp-col">
          <Grid place="container" items={container.items} title={containerTitle} min={8}
            extra={container.items.length > 0 ? <button className="rp-btn primary" disabled={busy} onClick={() => act('ruin:loot', { container: container.id })}>{t('Tirar tudo')}</button> : undefined} />
          <Grid place="bag" items={s.bag} title="Mochila" weight={s.bagWeight} cap={s.bagCap} min={16} />
        </div>
        <Detail />
      </div>
    )
  } else if (current === 'market') {
    body = <MarketView s={s} offers={offers} fee={fee} busy={busy} act={act} />
  } else if (current === 'top') {
    body = <TopView rows={top} />
  } else if (current === 'profile') {
    body = <ProfileView s={s} />
  } else {
    body = (
      <div className="rp-inv">
        <div className="rp-col">
          <Grid place="bag" items={s.bag} title="Mochila" sub={safe ? undefined : 'perde-se se morreres aqui'} weight={s.bagWeight} cap={s.bagCap} min={24} />
          <Grid place="pocket" items={s.pocket} title="Contentor protegido" sub="fica sempre contigo" weight={s.pocketWeight} cap={s.pocketCap} min={8} />
        </div>
        <Detail />
      </div>
    )
  }

  return (
    <div className="rp-wrap">
      <div className={`rp ${npc ? `npc npc-${npc}` : ''}`}>
        <header className="rp-head">
          <div className="rp-brand">
            <b>{npc ? t(NPC_TITLE[npc]) : t('Ruína')}</b>
            <small>{t(ZONE_TEXT[s.zone])}{s.zoneLabel ? ` · ${t(s.zoneLabel)}` : ''}</small>
          </div>
          {!npc && (
            <nav className="rp-tabs">
              {tabs.filter(x => x.show).map(x => (
                <button key={x.id} className={x.id === current ? 'active' : ''} onClick={() => setTab(x.id)}>{t(x.label)}</button>
              ))}
            </nav>
          )}
          <div className="rp-stats">
            <span className="rp-money mono">{money(s.money)}</span>
            <span className="rp-lv">{t('Nv')} {s.level}</span>
            <button className="rp-close" onClick={() => fetchNui('ruin:close')}><kbd>ESC</kbd></button>
          </div>
        </header>

        <div className={`rp-body ${busy ? 'busy' : ''}`}>{body}</div>

        <footer className="rp-foot">
          <div className="rp-hotbar">
            {SLOTS.map(i => {
              const id = s.shortcuts[i]
              const it = id ? itemInfo(s, id) : undefined
              const n = id ? itemCount(s, id) : 0
              return (
                <div key={i} className={`rp-slot ${id && weapon === id ? 'active' : ''} ${id && n === 0 ? 'missing' : ''}`} data-drop={`slot:${i + 1}`}
                  onMouseDown={e => { if (it) startDrag(e, it, 'slot', i + 1) }}>
                  <b>{i + 1}</b>
                  {it ? <ItemIcon item={it} size="sm" /> : <span className="rp-slot-empty">{t('vazio')}</span>}
                  {it && n > 1 && <span className="rp-slot-count mono">{num(n)}</span>}
                </div>
              )
            })}
          </div>
          <span className="muted small rp-foot-hint">{t('Arrasta um item para um atalho (ou passa o rato e carrega 1–5). Arrasta um atalho para fora para o limpar.')}</span>
          <button className="rp-btn danger" onClick={() => act('ruin:leave')}>{t('Voltar ao lobby')}</button>
        </footer>
      </div>
      {drag?.active && (
        <div className="rp-ghost" style={{ left: drag.x, top: drag.y }}>
          <ItemIcon item={drag.item} />
          {drag.item.count > 1 && <span className="mono">{num(drag.item.count)}</span>}
        </div>
      )}
    </div>
  )
}

// ------------------------------------------------------------------ mercado

function MarketView({ s, offers, fee, busy, act }: { s: RuinState; offers: Offer[] | null; fee: number; busy: boolean; act: (e: string, d?: object) => Promise<RuinResult | undefined> }) {
  const [filter, setFilter] = useState<'all' | RuinKind>('all')
  const [query, setQuery] = useState('')
  const [sellId, setSellId] = useState('')
  const [qty, setQty] = useState('1')
  const [price, setPrice] = useState('')
  const [buyQty, setBuyQty] = useState<Record<number, string>>({})

  const q = query.trim().toLowerCase()
  const list = (offers ?? []).filter(o => !o.mine && (filter === 'all' || o.kind === filter) && (!q || t(o.label).toLowerCase().includes(q)))
  const mine = (offers ?? []).filter(o => o.mine)
  const sellItem = s.stash.find(i => i.id === sellId)
  const n = Math.max(1, Math.min(sellItem?.count ?? 1, Math.floor(Number(qty) || 1)))
  const p = Math.max(0, Math.floor(Number(price) || 0))

  return (
    <div className="rp-market">
      <section className="rp-market-list">
        <div className="rp-market-tools">
          <div className="rp-chips">
            {KIND_FILTERS.map(f => <button key={f.id} className={filter === f.id ? 'on' : ''} onClick={() => setFilter(f.id)}>{t(f.label)}</button>)}
          </div>
          <input className="rp-input" placeholder={t('Procurar…')} value={query} onChange={e => setQuery(e.target.value)} />
        </div>
        <div className="rp-table">
          <div className="rp-tr head"><span /><span>{t('Item')}</span><span>{t('Qtd.')}</span><span>{t('Preço/un.')}</span><span>{t('Vendedor')}</span><span /></div>
          {offers === null && <p className="muted small rp-pad">{t('A carregar…')}</p>}
          {offers !== null && list.length === 0 && <p className="muted small rp-pad">{t('Ainda não há ofertas aqui.')}</p>}
          {list.map(o => {
            const want = Math.max(1, Math.min(o.qty, Math.floor(Number(buyQty[o.id] ?? '1') || 1)))
            return (
              <div key={o.id} className="rp-tr">
                <ItemIcon item={{ id: o.item, kind: o.kind, icon: o.icon, vclass: o.vclass }} size="sm" />
                <b>{t(o.label)}</b>
                <span className="mono">{num(o.qty)}</span>
                <span className="mono">{money(o.price)}</span>
                <span className="muted">{o.seller}</span>
                <span className="rp-buy">
                  {o.qty > 1 && <input className="rp-input tiny" value={buyQty[o.id] ?? '1'} onChange={e => setBuyQty(b => ({ ...b, [o.id]: e.target.value.replace(/\D/g, '') }))} />}
                  <button className="rp-btn primary" disabled={busy || s.money < o.price * want} onClick={() => act('ruin:market:buy', { id: o.id, count: want })}>{t('Comprar')} {money(o.price * want)}</button>
                </span>
              </div>
            )
          })}
        </div>
      </section>
      <aside className="rp-market-side">
        <h3>{t('Vender do cofre')}</h3>
        <p className="muted small">{t('O mercado usa o cofre: o que vendes sai de lá e o que compras vai para lá. Taxa de {0}%.', Math.round(fee * 100))}</p>
        <div className="rp-mini-grid">
          {s.stash.length === 0 && <p className="muted small">{t('O cofre está vazio.')}</p>}
          {s.stash.map(i => (
            <button key={i.id} className={`rp-mini ${sellId === i.id ? 'on' : ''}`} onClick={() => { setSellId(i.id); setQty(String(i.count)) }} title={t(i.label)}>
              <ItemIcon item={i} size="sm" />
              <span className="mono">{num(i.count)}</span>
            </button>
          ))}
        </div>
        {sellItem && (
          <div className="rp-sell-form">
            <b>{t(sellItem.label)}</b>
            <label>{t('Quantidade')}<input className="rp-input" value={qty} onChange={e => setQty(e.target.value.replace(/\D/g, ''))} /></label>
            <label>{t('Preço por unidade ($)')}<input className="rp-input" value={price} onChange={e => setPrice(e.target.value.replace(/\D/g, ''))} /></label>
            <small className="muted">{t('Recebes {0}', money(Math.max(0, n * p - Math.floor(n * p * fee))))}</small>
            <button className="rp-btn primary wide" disabled={busy || p < 1} onClick={async () => { const r = await act('ruin:market:sell', { item: sellItem.id, count: n, price: p }); if (r?.ok) { setSellId(''); setPrice('') } }}>{t('Publicar oferta')}</button>
          </div>
        )}
        <h3 className="rp-mine-title">{t('As minhas ofertas')}</h3>
        {mine.length === 0 && <p className="muted small">{t('Não tens ofertas.')}</p>}
        {mine.map(o => (
          <div key={o.id} className="rp-row">
            <ItemIcon item={{ id: o.item, kind: o.kind, icon: o.icon, vclass: o.vclass }} size="sm" />
            <span className="rp-row-name">{t(o.label)} <small className="muted mono">×{num(o.qty)} · {money(o.price)}</small></span>
            <button className="rp-btn" disabled={busy} onClick={() => act('ruin:market:cancel', { id: o.id })}>{t('Retirar')}</button>
          </div>
        ))}
      </aside>
    </div>
  )
}

// ------------------------------------------------------------------ classificação e perfil

function TopView({ rows }: { rows: TopRow[] | null }) {
  return (
    <div className="rp-top">
      <div className="rp-table">
        <div className="rp-tr top head"><span>#</span><span>{t('Sobrevivente')}</span><span>{t('Nível')}</span><span>{t('Jogadores')}</span><span>{t('Zombies')}</span><span>{t('Mortes')}</span><span>{t('Zona quente')}</span></div>
        {rows === null && <p className="muted small rp-pad">{t('A carregar…')}</p>}
        {rows?.map(r => (
          <div key={r.rank} className={`rp-tr top ${r.me ? 'me' : ''} ${r.rank <= 3 ? `podium p${r.rank}` : ''}`}>
            <span className="mono rp-rank">{r.rank}</span>
            <b>{r.name}</b>
            <span className="mono">{r.level}</span>
            <span className="mono">{num(r.kills)}</span>
            <span className="mono">{num(r.zkills)}</span>
            <span className="mono">{num(r.deaths)}</span>
            <span className="mono">{num(r.hotKills)}</span>
          </div>
        ))}
      </div>
    </div>
  )
}

function ProfileView({ s }: { s: RuinState }) {
  const kd = s.deaths > 0 ? (s.kills / s.deaths).toFixed(2) : String(s.kills)
  const stats: [string, string][] = [
    ['Nível', String(s.level)], ['Dinheiro', money(s.money)], ['Jogadores abatidos', num(s.kills)], ['Zombies', num(s.zkills)],
    ['Mortes', num(s.deaths)], ['K/D', kd], ['Abates na zona quente', num(s.hotKills)], ['Mochila', kg(s.bagCap)],
  ]
  return (
    <div className="rp-profile">
      <div className="rp-profile-head"><XpBar s={s} /></div>
      <div className="rp-stat-grid">
        {stats.map(([k, v]) => <div key={k} className="rp-stat"><small>{t(k)}</small><b className="mono">{v}</b></div>)}
      </div>
      <div className="rp-howto">
        <h3>{t('Como se joga')}</h3>
        <ul>
          <li>{t('Bases: sem dano, sem zombies e com NPCs (loja, armeiro, garagem, cofre, médico, viagens).')}</li>
          <li>{t('Fora das bases há PvP. Quem morre deixa a mochila no chão; o contentor protegido e o cofre ficam.')}</li>
          <li>{t('A zona quente muda de hora a hora: dinheiro e saque a dobrar e caixas do céu.')}</li>
          <li>{t('Zombies mortos: carrega E ao pé do corpo para o vasculhar.')}</li>
          <li>{t('Sair do jogo em combate conta como morrer.')}</li>
        </ul>
        <div className="rp-keys">
          <span><kbd>TAB</kbd> {t('Inventário')}</span><span><kbd>1–5</kbd> {t('Atalhos')}</span><span><kbd>E</kbd> {t('Interagir / vasculhar')}</span>
          <span><kbd>F1</kbd> {t('Curar')}</span><span><kbd>F2</kbd> {t('Colete')}</span><span><kbd>K</kbd> {t('Guardar veículo')}</span>
        </div>
      </div>
    </div>
  )
}
