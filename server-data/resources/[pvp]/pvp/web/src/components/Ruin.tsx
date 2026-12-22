// Modo Ruína: o HUD por cima do jogo, o chat (T) e o menu da staff (F9), com as cores e as letras do Clutch. O marketplace
// está em RuinMarket.tsx. O inventário, os stashes, as lojas e o banco são ecrãs do ox_inventory e os menus (squad, crew,
// teleporte, NPCs) são do ox_lib. O Lua (client/ruin.lua) abre e alimenta cada ecrã; aqui só se desenha e se pedem as
// ações (o servidor valida tudo).
import { useCallback, useEffect, useMemo, useRef, useState } from 'react'
import { fetchNui, isBrowser, useNuiEvent } from '../hooks/useNui'
import { t } from '../i18n'
import { MarketScreen } from './RuinMarket'

export type RuinItem = { name: string; label: string; count: number; type: 'weapon' | 'consumivel' | 'droga' | 'acessorio'; weight: number; order?: number }
export type RuinScreen = 'market' | 'chat' | 'staff'
/** price: a oferta mais barata. */
export type MarketRow = { item: string; label: string; type: string; offers: number; price?: number }
export type OfferRow = { offerId: number; item: string; sellerName: string; price: number }
export type MyOfferRow = { offerId: number; item: string; label: string; type: string; price: number; sold: boolean }
/** Tudo o que o marketplace mostra. sellable: o que tenho no inventário e se pode anunciar; safe: estou numa safe zone. */
export type Market = { items: MarketRow[]; mine: MyOfferRow[]; sellable: RuinItem[]; bank: number; safe: boolean }
export type Progress = { text: string; time: number; key: number }
/** Um colega da squad no HUD: id = o ID do jogador; sem vida/colete quando está longe (o jogo não o tem por perto). */
export type SquadMate = { id: number; name: string; health?: number; armour?: number }
/** Mensagem do chat da Ruína (tecla T): vai para todos os jogadores da Ruína. */
export type ChatMsg = { key: number; id?: number; pid?: number; name: string; text: string; staff?: boolean }
export type StaffPlayer = { id: number; pid: number; name: string; zone: string; money: number; dead: boolean; hidden: boolean }
export type StaffItem = { name: string; label: string; type: string }
export type StaffData = { players: StaffPlayer[]; items: StaffItem[]; noclip: boolean; spectating?: number }
export type StaffView = { pid: number; name: string; money: number; kills: number; deaths: number; inventory: RuinItem[]; bank: number; stash: RuinItem[] }

// ------------------------------------------------------------------ ligação ao Lua

/** No browser (npm run dev com ?ruina) as ações vão para a simulação de RuinPreview.tsx em vez do Lua. */
type Mock = (event: string, data: Record<string, unknown>) => unknown
let mock: Mock | null = null
export function setRuinMock(handler: Mock) { mock = handler }

export function call(event: string, data: Record<string, unknown> = {}) {
  return fetchNui(event, data, isBrowser && mock ? mock(event, data) : undefined)
}

/** Imagem de um item (em web/public/ruin/items). */
const IMAGE_ALIAS: Record<string, string> = {
  at_suppressor_light: 'at_suppressor', at_suppressor_heavy: 'at_suppressor', at_clip_extended_pistol: 'at_clip_extended',
  at_clip_extended_smg: 'at_clip_extended', at_clip_extended_rifle: 'at_clip_extended', at_clip_extended_mg: 'at_clip_extended', at_compensator: 'at_muzzle_flat', at_scope_macro: 'at_scope_small', clip: 'clip9', medkit: 'medikit',
}
export const itemImage = (name: string) => {
  const key = name.toLowerCase()
  return `./ruin/items/${IMAGE_ALIAS[key] ?? key}.webp`
}
export const onImageError = (e: { currentTarget: HTMLImageElement }) => {
  if (!e.currentTarget.src.endsWith('/default.webp')) e.currentTarget.src = './ruin/items/default.webp'
}

/** 1500000 → "1 500 000". */
export const points = (n: number) => String(Math.floor(n)).replace(/\B(?=(\d{3})+(?!\d))/g, ' ')
/** 5000 → "$5 000". */
export const money = (n: number) => `$${points(n)}`

// ------------------------------------------------------------------ estado

const CHAT_KEEP = 60 // mensagens guardadas no chat da Ruína

const NO_MARKET: Market = { items: [], mine: [], sellable: [], bank: 0, safe: false }
const list = <T,>(v: T[] | undefined): T[] => (Array.isArray(v) ? v : []) // uma lista vazia do Lua chega como {}

export function useRuin() {
  const [state, setState] = useState<{ staff: boolean } | null>(null) // não nulo enquanto está no modo
  const [screen, setScreen] = useState<RuinScreen | null>(null)
  const [market, setMarket] = useState<Market>(NO_MARKET)
  const [offers, setOffers] = useState<{ item: string; items: OfferRow[] } | null>(null)
  const [progress, setProgress] = useState<Progress | null>(null)
  const [squad, setSquad] = useState<SquadMate[]>([])
  const [chat, setChat] = useState<ChatMsg[]>([])
  const [staff, setStaff] = useState<StaffData | null>(null)
  const [staffView, setStaffView] = useState<StaffView | null>(null)
  const [spectating, setSpectating] = useState<string | null>(null) // a staff está a ver este jogador
  const [stats, setStats] = useState<Stats | null>(null)
  const [kills, setKills] = useState<Kill[]>([])
  const killKey = useRef(0)
  const [zone, setZone] = useState<Zone | null>(null)
  const [dom, setDom] = useState<Domination | null>(null)
  const progressKey = useRef(0)
  const chatKey = useRef(0)
  useNuiEvent<{ staff?: boolean }>('ruin:start', data => setState({ staff: data?.staff === true }))
  useNuiEvent('ruin:stop', () => {
    setState(null); setScreen(null); setOffers(null)
    setStats(null); setKills([]); setZone(null); setDom(null)
    setProgress(null); setSquad([]); setChat([]); setStaff(null); setStaffView(null); setSpectating(null)
  })
  useNuiEvent('ruin:close', () => { setScreen(null); setOffers(null) })
  useNuiEvent<Partial<Market>>('ruin:market', data => setMarket({
    items: list(data?.items), mine: list(data?.mine), sellable: list(data?.sellable), bank: Number(data?.bank) || 0, safe: data?.safe === true,
  }))
  useNuiEvent('ruin:marketOpen', () => { setOffers(null); setScreen('market') })
  useNuiEvent<{ item: string; items: OfferRow[] }>('ruin:offers', data => setOffers(data ? { item: data.item, items: list(data.items) } : null))
  useNuiEvent<{ players?: SquadMate[] } | false>('ruin:squad', data =>
    setSquad(data && Array.isArray(data.players) ? data.players.filter(m => m && typeof m.name === 'string') : []))
  useNuiEvent<Stats>('ruin:stats', data => setStats(data ?? null))
  useNuiEvent<(Omit<Zone, 'ends'> & { left: number }) | false>('ruin:zone', data =>
    setZone(data ? { ...data, ends: Date.now() + (Number(data.left) || 0) } : null))
  useNuiEvent<(Omit<Domination, 'next'> & { left?: number }) | false>('ruin:dom', data =>
    setDom(data ? { ...data, next: data.left ? Date.now() + data.left : undefined } : null))
  useNuiEvent<Omit<Kill, 'key'>>('ruin:kill', data => {
    if (!data || typeof data.killer !== 'string' || typeof data.victim !== 'string') return
    const key = ++killKey.current
    setKills(list => [...list.slice(-4), { ...data, key }])
    window.setTimeout(() => setKills(list => list.filter(k => k.key !== key)), 7000)
  })
  useNuiEvent('ruin:chatOpen', () => setScreen('chat'))
  useNuiEvent<ChatMsg>('ruin:chat', data => {
    if (!data || typeof data.text !== 'string' || typeof data.name !== 'string') return
    const msg = { ...data, key: ++chatKey.current }
    setChat(list => [...list.slice(-(CHAT_KEEP - 1)), msg])
  })
  useNuiEvent('ruin:staffOpen', () => { setStaffView(null); setScreen('staff') })
  useNuiEvent<StaffData>('ruin:staff', data =>
    setStaff(data && Array.isArray(data.players) ? { ...data, items: Array.isArray(data.items) ? data.items : [] } : null))
  useNuiEvent<StaffView>('ruin:staffView', data => setStaffView(data ?? null))
  useNuiEvent<{ name?: string } | false>('ruin:staffSpectate', data => setSpectating(data ? data.name ?? '' : null))
  useNuiEvent<{ text: string; time: number } | false>('ruin:progress', data => {
    if (!data) { setProgress(null); return }
    const key = ++progressKey.current
    const time = Math.max(100, Number(data.time) || 0)
    setProgress({ text: data.text, time, key })
    // A barra sai sozinha pouco depois de encher, mesmo que o fim não chegue do Lua.
    window.setTimeout(() => setProgress(p => (p && p.key === key ? null : p)), time + 400)
  })

  const close = useCallback(() => { call('ruin:close') }, [])

  return {
    state, screen, market, offers, stats, kills, zone, dom, progress, squad, chat, staff, staffView, spectating, close,
  }
}
export type RuinView = ReturnType<typeof useRuin>

export type Stats = { health: number; armour: number; streak: number }
/** Zona vermelha ou azul onde estou. ends = Date.now() em que mudam de sítio. */
export type Zone = { kind: 'red' | 'blue'; name: string; ends: number; kills: number; place: number; leader?: { name: string; pid?: number; kills: number } }
/** Dominação onde estou. percent: só na de crews; next = Date.now() do próximo prémio (só para quem domina a solo). */
export type Domination = { kind: 'crew' | 'solo'; name: string; leader?: string; percent?: number; next?: number }
export type Kill = { key: number; killer: string; victim: string; weapon?: string; head?: boolean }

// ------------------------------------------------------------------ HUD (por cima do jogo)

/** Vida e colete, killfeed, squad, chat e barra de progresso. Os avisos são as notificações do Clutch (App.tsx). */
export function RuinHud({ view }: { view: RuinView }) {
  return (
    <div className="rx-overlay">
      {view.squad.length > 0 && <SquadHud squad={view.squad} />}
      {view.stats && !view.screen && <StatHud stats={view.stats} />}
      {(view.zone || view.dom) && (
        <div className="rx-zones">
          {view.zone && <ZoneHud zone={view.zone} />}
          {view.dom && <DomHud dom={view.dom} />}
        </div>
      )}
      <KillFeed kills={view.kills} />
      <ChatFeed messages={view.chat} open={view.screen === 'chat'} />
      {view.spectating !== null && (
        <div className="rx-spec">{t('A ver {0}', view.spectating)} <kbd>Backspace</kbd> {t('para sair')}</div>
      )}
      {view.progress && <ProgressBar key={view.progress.key} progress={view.progress} />}
    </div>
  )
}

const pct = (v?: number) => Math.max(0, Math.min(100, Number(v) || 0))

/** A minha vida, o colete e as mortes seguidas. */
function StatHud({ stats }: { stats: Stats }) {
  const hp = pct(stats.health)
  const armour = pct(stats.armour)
  return (
    <div className="rx-stats">
      {stats.streak > 0 && <div className="rx-streak">{t('{0} seguidas', stats.streak)}</div>}
      <div className={`rx-stat armour ${armour > 0 ? '' : 'none'}`}>
        <svg viewBox="0 0 24 24"><path d="M12 2 4 5v6c0 5.2 3.4 9.4 8 11 4.6-1.6 8-5.8 8-11V5l-8-3z" /></svg>
        <div><i style={{ width: `${armour}%` }} /></div>
        <b>{Math.round(armour)}</b>
      </div>
      <div className={`rx-stat hp ${hp <= 25 ? 'low' : hp <= 50 ? 'mid' : ''}`}>
        <svg viewBox="0 0 24 24"><path d="M12 21S3 14.8 3 8.6C3 5.500 5.400 3.500 7.900 3.500c1.700 0 3.200.9 4.100 2.400.9-1.500 2.400-2.400 4.100-2.400C18.600 3.500 21 5.500 21 8.600 21 14.800 12 21 12 21z" /></svg>
        <div><i style={{ width: `${hp}%` }} /></div>
        <b>{Math.round(hp)}</b>
      </div>
    </div>
  )
}

function useNow() {
  const [now, setNow] = useState(() => Date.now())
  useEffect(() => {
    const id = window.setInterval(() => setNow(Date.now()), 500)
    return () => window.clearInterval(id)
  }, [])
  return now
}

function DomHud({ dom }: { dom: Domination }) {
  const now = useNow()
  return (
    <div className="rx-zone dom">
      <div className="rx-zone-head">
        <b>{t('Dominação')}: {dom.name}</b>
        <span>{dom.kind === 'crew' ? `${pct(dom.percent)}%` : dom.next ? `${Math.max(0, Math.round((dom.next - now) / 1000))}s` : ''}</span>
      </div>
      {dom.kind === 'crew' && <div className="rx-zone-bar"><i style={{ width: `${pct(dom.percent)}%` }} /></div>}
      <div className="rx-zone-row"><span>{t('Líder')}</span><b>{dom.leader ?? t('Ninguém')}</b></div>
    </div>
  )
}

function ZoneHud({ zone }: { zone: Zone }) {
  const now = useNow()
  const left = Math.max(0, Math.round((zone.ends - now) / 1000))
  return (
    <div className={`rx-zone ${zone.kind}`}>
      <div className="rx-zone-head"><b>{t(zone.kind === 'red' ? 'Zona vermelha' : 'Zona azul')}</b><span>{Math.floor(left / 60)}:{String(left % 60).padStart(2, '0')}</span></div>
      <div className="rx-zone-row"><span>{t('Líder')}</span><b>{zone.leader ? `${zone.leader.name} #${zone.leader.pid ?? '?'}` : t('Ninguém')}</b><em>{zone.leader?.kills ?? 0}</em></div>
      <div className="rx-zone-row"><span>{t('Tu')}</span><b>{zone.place > 0 ? `${zone.place}º` : '–'}</b><em>{zone.kills}</em></div>
    </div>
  )
}

function KillFeed({ kills }: { kills: Kill[] }) {
  return (
    <div className="rx-kills">
      {kills.map(k => (
        <div key={k.key} className="rx-kill">
          <b>{k.killer}</b>
          {k.weapon ? <img src={itemImage(k.weapon)} onError={onImageError} alt="" draggable={false} /> : <em>×</em>}
          {k.head && <small>HS</small>}
          <span>{k.victim}</span>
        </div>
      ))}
    </div>
  )
}

/** A squad (menu J): um cartão por jogador com NOME #ID, a vida e o colete. Fica à
 *  esquerda, abaixo da ajuda do GTA (canto de cima), para não a tapar. */
function SquadHud({ squad }: { squad: SquadMate[] }) {
  return (
    <div className="rx-squad">
      {squad.map(m => {
        const away = m.health === undefined
        return (
          <div key={m.id} className={`rx-squad-card${away ? ' away' : ''}${!away && pct(m.health) <= 0 ? ' dead' : ''}`}>
            <div className="rx-squad-name">{m.name}<small>#{m.id}</small></div>
            <div className="rx-squad-bar hp" title={t('Vida')}><i style={{ width: `${away ? 0 : pct(m.health)}%` }} /></div>
            <div className="rx-squad-bar armour" title={t('Colete')}><i style={{ width: `${away ? 0 : pct(m.armour)}%` }} /></div>
          </div>
        )
      })}
    </div>
  )
}

function ProgressBar({ progress }: { progress: Progress }) {
  const [done, setDone] = useState(false)
  useEffect(() => {
    const id = requestAnimationFrame(() => setDone(true))
    return () => cancelAnimationFrame(id)
  }, [])
  return (
    <div className="rx-progress">
      <div className="rx-progress-fill" style={{ width: done ? '100%' : '0%', transitionDuration: `${progress.time}ms` }} />
      <div className="rx-progress-text">{progress.text}</div>
    </div>
  )
}

export function RuinPanel({ view }: { view: RuinView }) {
  const { screen } = view
  // ESC fecha qualquer ecrã.
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape') view.close()
    }
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  }, [view])

  if (screen === 'chat') return null // o chat desenha-se no HUD (ChatFeed), por cima do jogo e sem rato
  if (screen === 'market') return <MarketScreen view={view} />
  if (screen === 'staff') return <StaffPanel view={view} />
  return null
}

function ItemImage({ name }: { name: string }) {
  return <img src={itemImage(name)} onError={onImageError} alt="" draggable={false} />
}

// ------------------------------------------------------------------ chat (T, só na Ruína)

const CHAT_SHOW = 10000 // ms que as mensagens ficam à vista depois da última, com o chat fechado

/** As mensagens por cima do jogo (somem 10 s depois da última) e, com o T, a caixa para escrever. */
function ChatFeed({ messages, open }: { messages: ChatMsg[]; open: boolean }) {
  const [visible, setVisible] = useState(false)
  const listRef = useRef<HTMLDivElement>(null)
  const last = messages.length ? messages[messages.length - 1].key : 0
  useEffect(() => {
    if (!last) return
    setVisible(true)
    const id = window.setTimeout(() => setVisible(false), CHAT_SHOW)
    return () => window.clearTimeout(id)
  }, [last])
  useEffect(() => {
    const el = listRef.current
    if (el) el.scrollTop = el.scrollHeight
  }, [last, open])
  if (!open && (!visible || !messages.length)) return null
  const shown = open ? messages : messages.slice(-8)
  return (
    <div className={`rx-chat${open ? ' open' : ''}`}>
      <div className="rx-chat-list" ref={listRef}>
        {shown.map(m => (
          <div key={m.key} className="rx-chat-msg">
            {m.staff && <span className="rx-chat-tag">STAFF</span>}
            <b>{m.name}{m.pid ? <small>#{m.pid}</small> : null}</b>
            <span>{m.text}</span>
          </div>
        ))}
      </div>
      {open && <ChatInput />}
    </div>
  )
}

function ChatInput() {
  const [text, setText] = useState('')
  const ref = useRef<HTMLInputElement>(null)
  const openedAt = useRef(Date.now())
  useEffect(() => {
    ref.current?.focus()
    const id = window.setTimeout(() => ref.current?.focus(), 60)
    return () => window.clearTimeout(id)
  }, [])
  return (
    <input
      ref={ref}
      className="rx-chat-input"
      maxLength={200}
      value={text}
      placeholder={t('Escreve uma mensagem... (Enter envia, ESC fecha)')}
      onChange={e => {
        const v = e.target.value
        if (Date.now() - openedAt.current < 150 && v.toLowerCase() === 't') return // a tecla que abriu o chat
        setText(v)
      }}
      onKeyDown={e => {
        if (e.key === 'Enter') { e.preventDefault(); call('ruin:chat:send', { text }); setText('') }
      }}
    />
  )
}

// ------------------------------------------------------------------ menu da staff (F9)

type StaffAction = 'goTo' | 'bring' | 'spectate' | 'heal' | 'revive' | 'points' | 'giveItem' | 'takeItem' | 'inventory' | 'lobby'
type StaffResult = { ok?: boolean; error?: string; message?: string }

function StaffPanel({ view }: { view: RuinView }) {
  const data = view.staff
  const players = useMemo(() => data?.players ?? [], [data])
  const [sel, setSel] = useState<number | null>(null)
  const [search, setSearch] = useState('')
  const [amount, setAmount] = useState(1000)
  const [item, setItem] = useState('')
  const [count, setCount] = useState(1)
  const [status, setStatus] = useState<{ ok: boolean; text: string } | null>(null)
  const [confirmLobby, setConfirmLobby] = useState(false)
  const selected = players.find(p => p.pid === sel) ?? null
  const items = data?.items ?? []
  useEffect(() => { if (!item && items.length) setItem(items[0].name) }, [items, item])
  useEffect(() => { setConfirmLobby(false) }, [sel])

  const q = search.trim().toLowerCase().replace('#', '')
  const list = players.filter(p => !q || p.name.toLowerCase().includes(q) || String(p.pid).startsWith(q))

  const act = (action: StaffAction, extra: Record<string, unknown> = {}) => {
    if (!selected) return
    call('ruin:staff:action', { action, pid: selected.pid, ...extra }).then(res => {
      const r = res as StaffResult | undefined
      if (r) setStatus({ ok: !!r.ok, text: r.ok ? r.message ?? t('Feito.') : r.error ?? t('Algo de errado aconteceu') })
    })
  }
  const inspected = view.staffView && selected && view.staffView.pid === selected.pid ? view.staffView : null

  return (
    <div className="rx rx-staff" onContextMenu={e => e.preventDefault()}>
      <div className="rx-staff-box">
        <div className="rx-staff-head">
          <div>
            <small>{t('Ruína')}</small>
            <h2>{t('Menu da staff')}</h2>
          </div>
          <div className="rx-staff-tools">
            <button className={data?.noclip ? 'on' : ''} onClick={() => call('ruin:staff:noclip')}>{t('Noclip')} {data?.noclip ? t('ligado') : t('desligado')}</button>
            <button onClick={() => call('ruin:staff:tpm')}>{t('Ir para o ponto do mapa')}</button>
            <button onClick={() => call('ruin:staff:refresh')}>{t('Atualizar')}</button>
            <button onClick={view.close}>{t('Fechar')} <kbd>ESC</kbd></button>
          </div>
        </div>

        <div className="rx-staff-body">
          <div className="rx-staff-list">
            <input className="rx-search" placeholder={t('Procurar por nome ou ID...')} value={search} onChange={e => setSearch(e.target.value)} />
            <div className="rx-staff-rows">
              <table className="rx-table">
                <thead><tr><th>ID</th><th>{t('Nome')}</th><th>{t('Zona')}</th><th>{t('Dinheiro')}</th></tr></thead>
                <tbody>
                  {list.map(p => (
                    <tr key={p.pid} className={`rx-row ${sel === p.pid ? 'selected' : ''}`} onClick={() => { setSel(p.pid); setStatus(null) }}>
                      <td>#{p.pid}</td>
                      <td>{p.name}{p.dead && <span className="rx-staff-flag dead">{t('morto')}</span>}{p.hidden && <span className="rx-staff-flag">{t('escondido')}</span>}</td>
                      <td>{t(p.zone)}</td>
                      <td>{money(p.money)}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
              {!list.length && <div className="rx-empty">{t('Ninguém na Ruína.')}</div>}
            </div>
          </div>

          <div className="rx-staff-side">
            {!selected ? (
              <div className="rx-empty">{t('Escolhe um jogador da lista.')}</div>
            ) : (
              <>
                <div className="rx-staff-who">
                  <strong>{selected.name}</strong> <small>#{selected.pid}</small>
                  <span>{t(selected.zone)} · {money(selected.money)}{selected.dead ? ` · ${t('morto')}` : ''}</span>
                </div>
                <div className="rx-staff-grid">
                  <button onClick={() => act('goTo')}>{t('Ir ter')}</button>
                  <button onClick={() => act('bring')}>{t('Trazer')}</button>
                  <button onClick={() => act('spectate')}>{t('Ver (spectate)')}</button>
                  <button onClick={() => act('heal')}>{t('Curar')}</button>
                  <button onClick={() => act('revive')} disabled={!selected.dead}>{t('Reviver')}</button>
                  <button onClick={() => act('inventory')}>{t('Ver inventário')}</button>
                </div>

                <div className="rx-staff-field">
                  <span>{t('Dinheiro')}</span>
                  <input type="number" min={1} value={amount} onChange={e => setAmount(Math.max(1, Math.floor(Number(e.target.value)) || 1))} />
                  <button className="ok" onClick={() => act('points', { value: amount })}>{t('Dar')}</button>
                  <button className="danger" onClick={() => act('points', { value: -amount })}>{t('Tirar')}</button>
                </div>
                <div className="rx-staff-field">
                  <span>{t('Item')}</span>
                  <select value={item} onChange={e => setItem(e.target.value)}>
                    {items.map(i => <option key={i.name} value={i.name}>{i.label} ({t(i.type === 'weapon' ? 'arma' : i.type)})</option>)}
                  </select>
                  <input type="number" min={1} max={1000} value={count} onChange={e => setCount(Math.max(1, Math.min(1000, Math.floor(Number(e.target.value)) || 1)))} />
                  <button className="ok" onClick={() => act('giveItem', { item, count })}>{t('Dar')}</button>
                  <button className="danger" onClick={() => act('takeItem', { item, count })}>{t('Tirar')}</button>
                </div>

                <div className="rx-staff-lobby">
                  {!confirmLobby
                    ? <button className="danger" onClick={() => setConfirmLobby(true)}>{t('Mandar para o lobby')}</button>
                    : (
                      <>
                        <span>{t('Tirar {0} da Ruína?', selected.name)}</span>
                        <button className="danger" onClick={() => { setConfirmLobby(false); act('lobby') }}>{t('Sim, mandar')}</button>
                        <button onClick={() => setConfirmLobby(false)}>{t('Cancelar')}</button>
                      </>
                    )}
                </div>

                {status && <div className={`rx-staff-status ${status.ok ? 'ok' : 'err'}`}>{status.text}</div>}

                {inspected && (
                  <div className="rx-staff-inv">
                    {([['Inventário', inspected.inventory], ['Stashes', inspected.stash]] as [string, RuinItem[]][]).map(([title, rows]) => (
                      <div key={title}>
                        <h4>{t(title)}</h4>
                        {rows.length ? rows.map(r => <div key={r.name} className="rx-staff-invrow"><ItemImage name={r.name} /><span>{r.label}</span><b>{r.count}x</b></div>)
                          : <div className="rx-muted">-</div>}
                      </div>
                    ))}
                    <div className="rx-staff-kd">{t('Banco')}: ${inspected.bank.toLocaleString('pt-PT')} · Kills {inspected.kills} · Deaths {inspected.deaths}</div>
                  </div>
                )}
              </>
            )}
          </div>
        </div>
      </div>
    </div>
  )
}
