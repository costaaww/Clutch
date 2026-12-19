import { useEffect, useState } from 'react'
import { t } from '../i18n'
import { fetchNui, useNuiEvent } from '../hooks/useNui'
import { useNow } from '../hooks/useNow'
import type { Result } from '../types'

// Modo Ruína: HUD (dinheiro, nível, zona, combate, vida) e painel da mochila/loja/cofre/saque.
// O Lua (client/ruin.lua) manda o estado; cada ação passa pelo servidor (server/ruin.lua).

export interface RuinItem { id: string; count: number; label: string; kind: string; weight: number; icon?: string; sell: number }
export interface RuinShopItem { id: string; label: string; kind: string; price: number; pack: number; level: number; weight: number; icon?: string }
export interface RuinState {
  money: number; xp: number; level: number; levelXp: number; nextXp?: number
  bag: RuinItem[]; pocket: RuinItem[]; stash?: RuinItem[]
  bagWeight: number; pocketWeight: number; stashWeight: number; bagCap: number; pocketCap: number; stashCap: number
  zone: 'safe' | 'hot' | 'wild'; zoneLabel?: string; combat: number
  kills: number; deaths: number; zkills: number; vehicle?: string; dead: boolean
}
export interface RuinContainer { id: number; kind: 'bag' | 'airdrop'; label?: string; items: RuinItem[] }
interface PanelOpen { state: RuinState; shop?: RuinShopItem[]; container?: RuinContainer; tab?: Tab }
interface FeedEntry { key: number; text: string; kind: string }
type Tab = 'bag' | 'shop' | 'stash' | 'loot' | 'profile'
type RuinResult = Result & { state?: RuinState; container?: RuinContainer }

const arr = <T,>(v: T[] | undefined | unknown): T[] => (Array.isArray(v) ? (v as T[]) : [])
const fixState = (s: RuinState): RuinState => ({ ...s, bag: arr(s.bag), pocket: arr(s.pocket), stash: s.stash ? arr(s.stash) : undefined })
const money = (n: number) => `${Math.round(n).toLocaleString('pt-PT')} $`
const kg = (n: number) => `${n.toFixed(1)} kg`

let feedKey = 0

/** Estado da Ruína guardado no App (sobrevive à troca entre lobby e jogo). */
export function useRuin() {
  const [state, setState] = useState<RuinState | null>(null)
  const [shop, setShop] = useState<RuinShopItem[]>([])
  const [panel, setPanel] = useState<PanelOpen | null>(null)
  const [vitals, setVitals] = useState({ hp: 100, armour: 0 })
  const [feed, setFeed] = useState<FeedEntry[]>([])
  const [event, setEvent] = useState<{ text: string; key: number } | null>(null)
  const [combatEnds, setCombatEnds] = useState(0)
  const [protectEnds, setProtectEnds] = useState(0)
  const [deadUntil, setDeadUntil] = useState(0)

  useNuiEvent<{ state: RuinState; shop: RuinShopItem[] }>('ruin:start', d => {
    setState(fixState(d.state)); setShop(arr(d.shop)); setFeed([]); setEvent(null); setDeadUntil(0); setCombatEnds(0)
  })
  useNuiEvent('ruin:stop', () => { setState(null); setPanel(null); setFeed([]); setEvent(null); setDeadUntil(0) })
  useNuiEvent<RuinState>('ruin:state', s => {
    const fixed = fixState(s)
    setState(fixed)
    setPanel(p => (p ? { ...p, state: fixed } : p))
    if (s.combat > 0) setCombatEnds(Date.now() + s.combat * 1000)
  })
  useNuiEvent<{ zone: RuinState['zone']; label?: string; protect?: number }>('ruin:zone', z => {
    setState(s => (s ? { ...s, zone: z.zone, zoneLabel: z.label } : s))
    setProtectEnds(z.protect ? Date.now() + z.protect * 1000 : 0)
  })
  useNuiEvent<number>('ruin:combat', sec => setCombatEnds(Date.now() + sec * 1000))
  useNuiEvent<{ hp: number; armour: number }>('ruin:vitals', setVitals)
  useNuiEvent<{ text: string; kind: string }>('ruin:feed', f => {
    const key = ++feedKey
    setFeed(list => [...list.slice(-4), { key, text: f.text, kind: f.kind }])
    setTimeout(() => setFeed(list => list.filter(e => e.key !== key)), 6000)
  })
  useNuiEvent<{ text: string }>('ruin:event', e => setEvent({ text: e.text, key: Date.now() }))
  useNuiEvent<{ seconds: number } | false>('ruin:dead', d => setDeadUntil(d ? Date.now() + d.seconds * 1000 : 0))
  useNuiEvent<PanelOpen | false>('ruin:panel', d => {
    if (!d) return setPanel(null)
    if (Array.isArray(d.shop)) setShop(d.shop)
    setPanel({ ...d, state: fixState(d.state), container: d.container ? { ...d.container, items: arr(d.container.items) } : undefined })
  })

  useEffect(() => {
    if (!event) return
    const id = setTimeout(() => setEvent(null), 7000)
    return () => clearTimeout(id)
  }, [event])

  return { state, shop, panel, setPanel, vitals, feed, event, combatEnds, protectEnds, deadUntil }
}

export type RuinView = ReturnType<typeof useRuin>

// ------------------------------------------------------------------ HUD

const ZONE_TEXT: Record<RuinState['zone'], string> = { safe: 'Zona segura', hot: 'Zona quente', wild: 'Terra de ninguém' }

export function RuinHud({ view }: { view: RuinView }) {
  const { state, vitals, feed, event, combatEnds, protectEnds, deadUntil } = view
  const now = useNow(true, 250)
  if (!state) return null
  const combat = Math.max(0, Math.ceil((combatEnds - now) / 1000))
  const protect = Math.max(0, Math.ceil((protectEnds - now) / 1000))
  const respawn = Math.max(0, Math.ceil((deadUntil - now) / 1000))
  const span = state.nextXp ? state.nextXp - state.levelXp : 1
  const xpPct = state.nextXp ? Math.min(100, Math.max(0, ((state.xp - state.levelXp) * 100) / span)) : 100

  return (
    <div className="ruin-hud">
      <div className="ruin-top-left">
        <div className="ruin-brand">{t('Ruína')}</div>
        <div className={`ruin-zone ${state.zone}`}>
          <span className="ruin-zone-dot" />
          <span>{t(ZONE_TEXT[state.zone])}</span>
          {state.zoneLabel && <b>{state.zoneLabel}</b>}
        </div>
        {combat > 0 && <div className="ruin-pill danger">{t('Em combate')} <span className="mono">{combat}s</span></div>}
        {protect > 0 && <div className="ruin-pill ok">{t('Protegido')} <span className="mono">{protect}s</span></div>}
      </div>

      <div className="ruin-top-right">
        <div className="ruin-money mono">{money(state.money)}</div>
        <div className="ruin-level">
          <span className="ruin-level-badge">{t('Nv')} {state.level}</span>
          <span className="ruin-xp"><i style={{ width: `${xpPct}%` }} /></span>
        </div>
      </div>

      <div className="ruin-feed">
        {feed.map(f => <div key={f.key} className={`ruin-feed-row ${f.kind}`}>{f.text}</div>)}
      </div>

      {event && <div className="ruin-event" key={event.key}><small>{t('Evento')}</small>{event.text}</div>}

      <div className="ruin-vitals">
        <div className="ruin-bar armour"><i style={{ width: `${Math.min(100, vitals.armour)}%` }} /></div>
        <div className="ruin-bar hp"><i style={{ width: `${vitals.hp}%` }} /></div>
      </div>

      <div className="ruin-hint"><kbd>I</kbd> {t(state.zone === 'safe' ? 'Mochila · Loja · Cofre' : 'Mochila')}</div>

      {deadUntil > 0 && (
        <div className="ruin-dead">
          <h2>{t('Morreste')}</h2>
          <p>{respawn > 0 ? t('A renascer na base mais perto em {0} s', respawn) : t('A renascer…')}</p>
        </div>
      )}
    </div>
  )
}

// ------------------------------------------------------------------ painel

function ItemIcon({ item }: { item: { kind: string; icon?: string; label: string } }) {
  const [broken, setBroken] = useState(false)
  if (item.icon && !broken) return <img className="ruin-icon" src={`./weapons/gta/${item.icon}.webp`} alt="" onError={() => setBroken(true)} />
  const glyph: Record<string, string> = { ammo: '•••', heal: '+', armour: '◆', vehicle: '⚿', junk: '⚙', weapon: '✦' }
  return <span className={`ruin-icon glyph ${item.kind}`}>{glyph[item.kind] ?? '?'}</span>
}

function Weight({ value, cap }: { value: number; cap: number }) {
  const pct = Math.min(100, (value * 100) / Math.max(1, cap))
  return (
    <div className="ruin-weight">
      <span className="mono">{kg(value)} / {kg(cap)}</span>
      <span className={`ruin-weight-bar ${pct > 90 ? 'full' : ''}`}><i style={{ width: `${pct}%` }} /></span>
    </div>
  )
}

interface Action { label: string; onClick: () => void; kind?: 'primary' | 'danger' }

function ItemRow({ item, actions }: { item: RuinItem; actions: Action[] }) {
  return (
    <div className="ruin-row">
      <ItemIcon item={item} />
      <span className="ruin-row-name">{t(item.label)}</span>
      <span className="ruin-row-count mono">×{item.count}</span>
      <span className="ruin-row-actions">
        {actions.map(a => <button key={a.label} className={`ruin-btn ${a.kind ?? ''}`} onClick={a.onClick}>{a.label}</button>)}
      </span>
    </div>
  )
}

const USABLE = ['heal', 'armour', 'vehicle']

export function RuinPanel({ view, run }: { view: RuinView; run: (event: string, data?: object) => Promise<Result> }) {
  const { panel, setPanel, shop } = view
  const [tab, setTab] = useState<Tab>(panel?.tab ?? 'bag')
  const [busy, setBusy] = useState(false)

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape' || e.key === 'i' || e.key === 'I') fetchNui('ruin:close')
    }
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  }, [])
  useEffect(() => { if (panel?.tab) setTab(panel.tab) }, [panel?.tab, panel?.container?.id])

  if (!panel) return null
  const s = panel.state
  const safe = s.zone === 'safe'
  const container = panel.container
  const tabs: { id: Tab; label: string; show: boolean }[] = [
    { id: 'bag', label: 'Mochila', show: true },
    { id: 'loot', label: container?.kind === 'airdrop' ? 'Caixa do céu' : 'Saque', show: !!container },
    { id: 'shop', label: 'Loja', show: safe },
    { id: 'stash', label: 'Cofre', show: safe },
    { id: 'profile', label: 'Perfil', show: true },
  ]
  const current = tabs.find(x => x.id === tab && x.show) ? tab : 'bag'

  const act = async (event: string, data: object = {}) => {
    if (busy) return
    setBusy(true)
    const res = (await run(event, data)) as RuinResult
    setBusy(false)
    if (res?.state || 'container' in (res ?? {})) {
      setPanel(p => (p ? {
        ...p,
        state: res.state ? fixState(res.state) : p.state,
        container: event === 'ruin:loot' ? (res.container ? { ...res.container, items: arr(res.container.items) } : undefined) : p.container,
      } : p))
    }
  }
  const move = (item: RuinItem, from: string, to: string, all = false) => act('ruin:move', { item: item.id, from, to, count: all ? item.count : 1 })
  const sell = (item: RuinItem, from: string, all = false) => act('ruin:sell', { item: item.id, from, count: all ? item.count : 1 })
  const stackActions = (item: RuinItem, label: string, fn: (all: boolean) => void, kind?: Action['kind']): Action[] =>
    item.count > 1 ? [{ label, onClick: () => fn(false), kind }, { label: `${label} ${t('tudo')}`, onClick: () => fn(true), kind }] : [{ label, onClick: () => fn(false), kind }]

  const bagActions = (item: RuinItem): Action[] => [
    ...(USABLE.includes(item.kind) ? [{ label: t('Usar'), onClick: () => act('ruin:use', { item: item.id }), kind: 'primary' as const }] : []),
    ...stackActions(item, t('→ Bolso'), all => move(item, 'bag', 'pocket', all)),
    ...(safe ? stackActions(item, t('→ Cofre'), all => move(item, 'bag', 'stash', all)) : []),
    ...(safe && item.sell > 0 ? [{ label: `${t('Vender')} ${money(item.sell)}`, onClick: () => sell(item, 'bag'), kind: 'danger' as const }] : []),
  ]

  return (
    <div className="ruin-panel-wrap">
      <div className="ruin-panel">
        <header className="ruin-panel-head">
          <div>
            <small>{t('Ruína')} · {t(ZONE_TEXT[s.zone])}{s.zoneLabel ? ` · ${s.zoneLabel}` : ''}</small>
            <h2>{t(tabs.find(x => x.id === current)?.label ?? 'Mochila')}</h2>
          </div>
          <div className="ruin-panel-stats">
            <span className="mono">{money(s.money)}</span>
            <span className="ruin-level-badge">{t('Nv')} {s.level}</span>
            <button className="ruin-close" onClick={() => fetchNui('ruin:close')}><kbd>ESC</kbd></button>
          </div>
        </header>

        <nav className="ruin-tabs">
          {tabs.filter(x => x.show).map(x => (
            <button key={x.id} className={x.id === current ? 'active' : ''} onClick={() => setTab(x.id)}>{t(x.label)}</button>
          ))}
        </nav>

        <div className={`ruin-panel-body ${busy ? 'busy' : ''}`}>
          {current === 'bag' && (
            <div className="ruin-cols">
              <section>
                <h3>{t('Mochila')} <span className="muted small">{t('perde-se ao morrer fora das bases')}</span></h3>
                <Weight value={s.bagWeight} cap={s.bagCap} />
                <div className="ruin-list">
                  {s.bag.length === 0 && <p className="muted small">{t('Vazia.')}</p>}
                  {s.bag.map(item => <ItemRow key={item.id} item={item} actions={bagActions(item)} />)}
                </div>
              </section>
              <section>
                <h3>{t('Bolso protegido')} <span className="muted small">{t('fica sempre')}</span></h3>
                <Weight value={s.pocketWeight} cap={s.pocketCap} />
                <div className="ruin-list">
                  {s.pocket.length === 0 && <p className="muted small">{t('Vazio.')}</p>}
                  {s.pocket.map(item => (
                    <ItemRow key={item.id} item={item} actions={[
                      ...(USABLE.includes(item.kind) && item.kind !== 'vehicle' ? [{ label: t('Usar'), onClick: () => act('ruin:use', { item: item.id }), kind: 'primary' as const }] : []),
                      ...stackActions(item, t('→ Mochila'), all => move(item, 'pocket', 'bag', all)),
                    ]} />
                  ))}
                </div>
                {s.vehicle && (
                  <div className="ruin-vehicle">
                    <span>{t('Veículo cá fora')}: <b>{t(s.vehicle)}</b></span>
                    <button className="ruin-btn" onClick={() => act('ruin:storeVehicle')}>{t('Guardar')}</button>
                  </div>
                )}
              </section>
            </div>
          )}

          {current === 'loot' && container && (
            <section>
              <h3>{container.kind === 'airdrop' ? t('Caixa do céu') : t('Mochila de {0}', container.label ?? '?')}</h3>
              <Weight value={s.bagWeight} cap={s.bagCap} />
              <div className="ruin-list">
                {container.items.length === 0 && <p className="muted small">{t('Vazia.')}</p>}
                {container.items.map(item => (
                  <ItemRow key={item.id} item={item} actions={[{ label: t('Tirar'), onClick: () => act('ruin:loot', { container: container.id, item: item.id }), kind: 'primary' }]} />
                ))}
              </div>
              {container.items.length > 0 && <button className="ruin-btn primary wide" onClick={() => act('ruin:loot', { container: container.id })}>{t('Tirar tudo')}</button>}
            </section>
          )}

          {current === 'shop' && (
            <div className="ruin-shop">
              {shop.map(item => {
                const locked = s.level < item.level
                return (
                  <div key={item.id} className={`ruin-shop-card ${locked ? 'locked' : ''}`}>
                    <ItemIcon item={item} />
                    <span className="ruin-row-name">{t(item.label)}{item.pack > 1 ? ` ×${item.pack}` : ''}</span>
                    <span className="muted small">{kg(item.weight)}{locked ? ` · ${t('nível {0}', item.level)}` : ''}</span>
                    <button className="ruin-btn primary" disabled={locked || s.money < item.price} onClick={() => act('ruin:buy', { item: item.id })}>{money(item.price)}</button>
                  </div>
                )
              })}
            </div>
          )}

          {current === 'stash' && (
            <section>
              <h3>{t('Cofre')} <span className="muted small">{t('só nas bases, nunca se perde')}</span></h3>
              <Weight value={s.stashWeight} cap={s.stashCap} />
              <div className="ruin-list">
                {(s.stash ?? []).length === 0 && <p className="muted small">{t('Vazio.')}</p>}
                {(s.stash ?? []).map(item => (
                  <ItemRow key={item.id} item={item} actions={[
                    ...stackActions(item, t('→ Mochila'), all => move(item, 'stash', 'bag', all), 'primary'),
                    ...(item.sell > 0 ? [{ label: `${t('Vender')} ${money(item.sell)}`, onClick: () => sell(item, 'stash'), kind: 'danger' as const }] : []),
                  ]} />
                ))}
              </div>
            </section>
          )}

          {current === 'profile' && (
            <div className="ruin-profile">
              <div><small>{t('Nível')}</small><b>{s.level}</b><span className="muted small mono">{s.xp} XP{s.nextXp ? ` / ${s.nextXp}` : ''}</span></div>
              <div><small>{t('Jogadores abatidos')}</small><b>{s.kills}</b></div>
              <div><small>{t('Zombies')}</small><b>{s.zkills}</b></div>
              <div><small>{t('Mortes')}</small><b>{s.deaths}</b></div>
              <p className="muted small">{t('Bases: sem dano e sem zombies. Fora delas há PvP e quem morre deixa a mochila no chão. Zonas quentes dão o dobro e recebem caixas do céu.')}</p>
            </div>
          )}
        </div>

        <footer className="ruin-panel-foot">
          <span className="muted small">{t('A mochila perde-se ao morrer fora das bases. O bolso e o cofre ficam sempre.')}</span>
          <button className="ruin-btn danger" onClick={() => act('ruin:leave')}>{t('Voltar ao lobby')}</button>
        </footer>
      </div>
    </div>
  )
}
