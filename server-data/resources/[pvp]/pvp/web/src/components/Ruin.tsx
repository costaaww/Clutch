// Modo Ruína: os ecrãs, abas, fluxos e teclas do modo, com as cores, as letras e o
// logótipo do Clutch. O Lua (client/ruin.lua) abre e alimenta cada ecrã e mostra os avisos com as notificações nativas do
// GTA; aqui só se desenha e se pedem as ações (o servidor valida tudo). O inventário, o stash e as malas são do
// ox_inventory (tem a sua própria interface).
import { useCallback, useEffect, useMemo, useRef, useState, type ReactNode } from 'react'
import { fetchNui, isBrowser, useNuiEvent } from '../hooks/useNui'
import { t } from '../i18n'

export type RuinItem = { name: string; label: string; count: number; type: 'weapon' | 'consumivel' | 'droga' | 'acessorio'; weight: number; order?: number }
export type RuinPage = 'mercado' | 'crew' | 'perfil'
export type RuinScreen = 'shop' | 'teleport' | 'squad' | 'chat' | 'staff'
export type MarketRow = { item: string; label: string; type: string; offers: number }
export type OfferRow = { offerId: number; item: string; sellerName: string; price: number }
export type MyOfferRow = { offerId: number; item: string; label: string; type: string; price: number; sold: boolean }
export type SquadPlayer = { id: number; pid?: number; rank: string; name: string; online: boolean; me?: boolean }
/** Painel da squad (J): a squad é o grupo do lobby (sem fogo amigo, com blips no mapa). */
export type SquadInfo = {
  name: string
  owner?: string // nome do dono, para traduzir "Squad de {0}"
  members: number
  max: number
  leader: boolean
  players: SquadPlayer[]
  candidates: { id: number; pid?: number; name: string }[]
  invites: { partyId: number; from: string }[]
}
/** Membro de uma crew, pelo ID permanente. role: 0 Membro, 1 Sub-Líder, 2 Líder. */
export type CrewMember = { pid: number; name: string; role: number; rank: string; status: 'ruin' | 'lobby' | 'offline'; me?: boolean }
/** Aba Crew (sem name = sem crew; role: -1 Recruta, 0 Membro, 1 Sub-Líder, 2 Líder). As crews ficam gravadas; na mesma crew há fogo amigo e não há blips. */
export type Crew = {
  name?: string
  role: number
  members: number
  max: number
  players: CrewMember[]
  candidates: { pid: number; name: string }[]
  invites: { crewId: number; name: string; from: string }[]
  stats?: { kills: number; deaths: number; monthKills: number; monthDeaths: number }
}
export type Profile = { money: number; kills: number; deaths: number; kd: string }
export type ShopItem = { name: string; label: string; price: number; coin?: 'money' | 'coins'; max?: number }
export type Shop = { type: string; items: ShopItem[] }
export type Place = { id: string; label: string; x: number; y: number }
export type Progress = { text: string; time: number; key: number }
/** Um colega da squad no HUD: id = o ID do jogador; sem vida/colete quando está longe (o jogo não o tem por perto). */
export type SquadMate = { id: number; name: string; health?: number; armour?: number }
/** Mensagem do chat da Ruína (tecla T): vai para todos os jogadores da Ruína. */
export type ChatMsg = { key: number; id?: number; pid?: number; name: string; text: string; staff?: boolean }
/** Mapa do teleporte feito no Lua com o terreno do próprio jogo: uma letra por célula ('.' água, '0'–'z' terra pela
 *  altura). Linhas = x a descer (leste → oeste); colunas = y a descer (norte → sul), como os pinos. */
export type RuinMap = { minX: number; maxX: number; minY: number; maxY: number; rows: string[] }
export type StaffPlayer = { id: number; pid: number; name: string; zone: string; money: number; dead: boolean; hidden: boolean }
export type StaffItem = { name: string; label: string; type: string }
export type StaffData = { players: StaffPlayer[]; items: StaffItem[]; noclip: boolean; spectating?: number }
export type StaffView = { pid: number; name: string; money: number; kills: number; deaths: number; inventory: RuinItem[]; bank: number; stash: RuinItem[] }
type Links = { discord?: string; tebex?: string }

// ------------------------------------------------------------------ ligação ao Lua

/** No browser (npm run dev com ?ruina) as ações vão para a simulação de RuinPreview.tsx em vez do Lua. */
type Mock = (event: string, data: Record<string, unknown>) => unknown
let mock: Mock | null = null
export function setRuinMock(handler: Mock) { mock = handler }

function call(event: string, data: Record<string, unknown> = {}) {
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
const onImageError = (e: { currentTarget: HTMLImageElement }) => {
  if (!e.currentTarget.src.endsWith('/default.webp')) e.currentTarget.src = './ruin/items/default.webp'
}

/** 1500000 → "1 500 000". */
export const points = (n: number) => String(Math.floor(n)).replace(/\B(?=(\d{3})+(?!\d))/g, ' ')
/** 5000 → "$5 000". */
export const money = (n: number) => `$${points(n)}`

function openUrl(url?: string) {
  if (!url) return
  if (!isBrowser) (window.invokeNative as (native: string, arg: string) => void)('openUrl', url)
  else window.open(url, '_blank')
}

// ------------------------------------------------------------------ estado

const CHAT_KEEP = 60 // mensagens guardadas no chat da Ruína

function validMap(m: RuinMap | null | undefined): RuinMap | null {
  if (!m || !Array.isArray(m.rows) || !m.rows.length || typeof m.rows[0] !== 'string') return null
  const nums = [m.minX, m.maxX, m.minY, m.maxY]
  if (!nums.every(n => typeof n === 'number' && Number.isFinite(n)) || m.maxX <= m.minX || m.maxY <= m.minY) return null
  return m
}

export function useRuin() {
  const [state, setState] = useState<{ links: Links; staff: boolean } | null>(null) // não nulo enquanto está no modo
  const [screen, setScreen] = useState<RuinScreen | null>(null)
  const [market, setMarket] = useState<MarketRow[]>([])
  const [offers, setOffers] = useState<{ item: string; items: OfferRow[] } | null>(null)
  const [myOffers, setMyOffers] = useState<MyOfferRow[]>([])
  const [sellable, setSellable] = useState<RuinItem[]>([]) // o que tenho no inventário e se pode anunciar
  const [crew, setCrew] = useState<Crew | null>(null)
  const [squadInfo, setSquadInfo] = useState<SquadInfo | null>(null)
  const [profile, setProfile] = useState<Profile | null>(null)
  const [shop, setShop] = useState<Shop | null>(null)
  const [places, setPlaces] = useState<Place[]>([])
  const [map, setMap] = useState<RuinMap | null>(null) // fica entre entradas: o terreno não muda
  const [progress, setProgress] = useState<Progress | null>(null)
  const [squad, setSquad] = useState<SquadMate[]>([])
  const [chat, setChat] = useState<ChatMsg[]>([])
  const [staff, setStaff] = useState<StaffData | null>(null)
  const [staffView, setStaffView] = useState<StaffView | null>(null)
  const [spectating, setSpectating] = useState<string | null>(null) // a staff está a ver este jogador
  const [startTab, setStartTab] = useState<SquadTab>('squad') // aba com que o painel abre (os NPCs abrem-no na deles)
  const [stats, setStats] = useState<Stats | null>(null)
  const [kills, setKills] = useState<Kill[]>([])
  const killKey = useRef(0)
  const [zone, setZone] = useState<Zone | null>(null)
  const [dom, setDom] = useState<Domination | null>(null)
  const progressKey = useRef(0)
  const chatKey = useRef(0)
  useNuiEvent<{ links?: Links; staff?: boolean }>('ruin:start', data => setState({ links: data?.links ?? {}, staff: data?.staff === true }))
  useNuiEvent('ruin:stop', () => {
    setState(null); setScreen(null); setOffers(null); setShop(null)
    setStats(null); setKills([]); setZone(null); setDom(null)
    setProgress(null); setSquad([]); setChat([]); setStaff(null); setStaffView(null); setSpectating(null)
  })
  useNuiEvent('ruin:close', () => { setScreen(null); setOffers(null) })
  useNuiEvent<{ items: MarketRow[] }>('ruin:market', data => setMarket(Array.isArray(data?.items) ? data.items : []))
  useNuiEvent<{ item: string; items: OfferRow[] }>('ruin:offers', data => setOffers(data && Array.isArray(data.items) ? data : null))
  useNuiEvent<{ items: MyOfferRow[]; sellable?: RuinItem[] }>('ruin:myOffers', data => {
    setMyOffers(Array.isArray(data?.items) ? data.items : [])
    setSellable(Array.isArray(data?.sellable) ? data.sellable : [])
  })
  useNuiEvent<Crew>('ruin:crew', data => setCrew(data ? {
    ...data,
    role: typeof data.role === 'number' ? data.role : -1,
    players: Array.isArray(data.players) ? data.players : [],
    candidates: Array.isArray(data.candidates) ? data.candidates : [],
    invites: Array.isArray(data.invites) ? data.invites : [],
  } : null))
  useNuiEvent<SquadInfo>('ruin:squadInfo', data => setSquadInfo(data ?? null))
  useNuiEvent<Profile>('ruin:profile', data => setProfile(data ?? null))
  useNuiEvent<{ type: string; items: ShopItem[] }>('ruin:shop', data => {
    setShop({ type: data.type, items: Array.isArray(data.items) ? data.items : [] })
    setScreen('shop')
  })
  useNuiEvent<{ locations: Place[] }>('ruin:teleport', data => { setPlaces(Array.isArray(data?.locations) ? data.locations : []); setScreen('teleport') })
  useNuiEvent<RuinMap>('ruin:map', data => setMap(validMap(data)))
  useNuiEvent<{ players?: SquadMate[] } | false>('ruin:squad', data =>
    setSquad(data && Array.isArray(data.players) ? data.players.filter(m => m && typeof m.name === 'string') : []))
  useNuiEvent<{ page?: SquadTab }>('ruin:squadOpen', data => { setStartTab(data?.page ?? 'squad'); setScreen('squad') })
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

  const setPage = useCallback((p: RuinPage) => {
    setOffers(null)
    call('ruin:page', { page: p }) // o Lua envia os dados desta aba (mercado, crew, perfil)
  }, [])
  const close = useCallback(() => { call('ruin:close') }, [])

  return {
    state, screen, setPage, market, offers, setOffers, myOffers, sellable, crew, squadInfo,
    stats, kills, zone, dom, profile, shop, places, map, progress, squad, chat, staff, staffView, spectating, startTab, close,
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

/** Vida e colete, killfeed, squad, chat e barra de progresso. Os avisos são os do GTA (feed, ajuda, textos 3D) e vêm do Lua. */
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
  return (
    <div className="rx-stats">
      <div className="rx-stat hp"><i style={{ width: `${pct(stats.health)}%` }} /><span>{Math.round(pct(stats.health))}</span></div>
      <div className="rx-stat armour"><i style={{ width: `${pct(stats.armour)}%` }} /><span>{Math.round(pct(stats.armour))}</span></div>
      {stats.streak > 0 && <div className="rx-streak">{t('{0} seguidas', stats.streak)}</div>}
    </div>
  )
}

/** Date.now(), atualizado duas vezes por segundo (contagens decrescentes). */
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
  // ESC fecha qualquer ecrã. TAB fecha a loja e o teleporte.
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape' || (e.key === 'Tab' && (screen === 'shop' || screen === 'teleport'))) view.close()
    }
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  }, [screen, view])

  // Ao escrever (pesquisa, preço) o jogo deixa de receber as teclas.
  useEffect(() => {
    const typing = (e: FocusEvent) => {
      const el = e.target as HTMLElement | null
      call('ruin:typing', { typing: e.type === 'focusin' && !!el?.matches('input, textarea') })
    }
    document.addEventListener('focusin', typing)
    document.addEventListener('focusout', typing)
    return () => {
      document.removeEventListener('focusin', typing)
      document.removeEventListener('focusout', typing)
    }
  }, [])

  if (screen === 'chat') return null // o chat desenha-se no HUD (ChatFeed), por cima do jogo e sem rato
  if (screen === 'squad') return <SquadPanel view={view} />
  if (screen === 'staff') return <StaffPanel view={view} />
  if (screen === 'shop' && view.shop) return <ShopScreen view={view} shop={view.shop} />
  if (screen === 'teleport') return <TeleportScreen view={view} />
  return null
}

function SideBar({ links, children }: { links: Links; children: ReactNode }) {
  return (
    <div className="rx-side">
      <img className="rx-side-logo" src="./logo.webp" alt="Clutch PVP" draggable={false} />
      <div className="rx-side-buttons">{children}</div>
      <div className="rx-side-bottom">
        {links.discord && <button className="rx-side-icon" title="Discord" onClick={() => openUrl(links.discord)}><ChatIcon /></button>}
        {links.tebex && <button className="rx-side-icon" title={t('Loja')} onClick={() => openUrl(links.tebex)}><CartIcon /></button>}
      </div>
    </div>
  )
}

function SideButton({ active, onClick, children }: { active: boolean; onClick: () => void; children: ReactNode }) {
  return <button className={`rx-side-btn ${active ? 'active' : ''}`} onClick={onClick}><p>{children}</p></button>
}

function ItemImage({ name }: { name: string }) {
  return <img src={itemImage(name)} onError={onImageError} alt="" draggable={false} />
}

// ------------------------------------------------------------------ mercado

function MarketPage({ view }: { view: RuinView }) {
  const [mine, setMine] = useState(false)
  const [search, setSearch] = useState('')
  const [sell, setSell] = useState<RuinItem | null>(null)
  const [qty, setQty] = useState(1)
  const [price, setPrice] = useState(1)
  const { market, offers, myOffers, sellable } = view

  // Lista nova do servidor (UpdateMercadoItems): esconde a criação da oferta.
  useEffect(() => { setSell(null) }, [market])

  const rows = useMemo(() => [...market].sort((a, b) => b.offers - a.offers), [market])
  const q = search.trim().toLowerCase()
  const pickSell = (it: RuinItem) => { setSell(it); setQty(1); setPrice(1) }
  const clampQty = (n: number) => Math.max(1, Math.min(sell?.count ?? 1, Math.floor(n) || 1))

  return (
    <div className="rx-panel">
      {!mine ? (
        <>
          <div className="rx-options">
            <input className="rx-search" placeholder={t('Pesquisar...')} value={search} onChange={e => setSearch(e.target.value)} />
            <div className="rx-my-offers-btn" onClick={() => setMine(true)}>{t('Minhas ofertas')}</div>
          </div>
          <div className="rx-itemlist">
            <table className="rx-table rx-head"><thead><tr><th>{t('Nome')}</th><th>{t('Tipo')}</th><th>{t('Ofertas')}</th></tr></thead></table>
            <div className="rx-scroll">
              <table className="rx-table">
                <tbody>
                  {rows.filter(r => !q || r.label.toLowerCase().includes(q)).map(r => (
                    <tr key={r.item} className={`rx-row ${offers?.item === r.item ? 'selected' : ''}`} onClick={() => call('ruin:market:select', { item: r.item })}>
                      <td>{r.label}</td><td>{t(r.type)}</td><td>{r.offers}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          </div>
          <div className="rx-selected-img">
            {offers && <img src={itemImage(offers.item)} onError={onImageError} alt="" draggable={false} />}
          </div>
          <div className="rx-ofertas">
            {offers && (
              <table className="rx-table rx-head"><thead><tr><th>{t('Ações')}</th><th>{t('Vendedor')}</th><th>{t('Preço')}</th></tr></thead></table>
            )}
            <div className="rx-scroll">
              <table className="rx-table">
                <tbody>
                  {offers?.items.map(o => (
                    <tr key={o.offerId}>
                      <td>
                        <div className="rx-btn" title={t('Duplo clique para comprar')} onDoubleClick={() => { view.setOffers(null); call('ruin:market:buy', { offerId: o.offerId, item: o.item }) }}>
                          {t('Comprar')}
                        </div>
                      </td>
                      <td>{o.sellerName}</td>
                      <td>{money(o.price)}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          </div>
        </>
      ) : (
        <>
          <div className="rx-back rx-btn" onClick={() => { setMine(false); setSell(null) }}>{t('Voltar')}</div>
          <div className="rx-myitems">
            <div className="rx-title">{t('Inventário')}</div>
            <div className="rx-mgrid">
              {!sellable.length && <div className="rx-empty">{t('Não tens nada no inventário que se possa anunciar.')}</div>}
              {sellable.map(it => (
                <div key={it.name} className={`rx-mslot ${sell?.name === it.name ? 'selected' : ''}`} onClick={() => pickSell(it)}>
                  <div className="rx-item"><ItemImage name={it.name} /></div>
                  <div className="rx-item-name">{it.label} {it.count}x</div>
                </div>
              ))}
            </div>
          </div>
          <div className="rx-myoffers">
            <div className="rx-title">{t('Minhas ofertas')}</div>
            <div className="rx-myoffers-table">
              <table className="rx-table rx-head five"><thead><tr><th>{t('Nome')}</th><th>{t('Tipo')}</th><th>{t('Preço')}</th><th>{t('Vendido')}</th><th>{t('Ações')}</th></tr></thead></table>
              <div className="rx-scroll">
                <table className="rx-table five">
                  <tbody>
                    {myOffers.map(o => (
                      <tr key={o.offerId}>
                        <td>{o.label}</td><td>{t(o.type)}</td><td>{money(o.price)}</td><td>{o.sold ? t('Sim') : t('Não')}</td>
                        <td>
                          {o.sold
                            ? <div className="rx-btn" onClick={() => call('ruin:market:claim', { offerId: o.offerId })}>{t('Resgatar')}</div>
                            : <div className="rx-btn" onClick={() => call('ruin:market:delete', { offerId: o.offerId })}>{t('Apagar')}</div>}
                        </td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            </div>
          </div>
          <div className={`rx-create ${sell ? 'visible' : ''}`}>
            <div className="rx-create-img" style={sell ? { backgroundImage: `url(${itemImage(sell.name)})` } : undefined} />
            <div className="rx-create-details">
              <div className="rx-create-name">{sell?.label ?? ''}</div>
              <div className="rx-create-options">
                <label className="rx-input">
                  <span>{t('Quantidade')}</span>
                  <input type="number" min={1} max={sell?.count ?? 1} value={qty} onChange={e => setQty(clampQty(Number(e.target.value)))} />
                </label>
                <label className="rx-input">
                  <span>{t('Preço')}</span>
                  <input type="number" min={1} value={price} onChange={e => setPrice(Math.max(1, Math.floor(Number(e.target.value)) || 1))} />
                </label>
                <div className="rx-input">
                  <span>{t('Ações')}</span>
                  <button className="rx-publish" disabled={!sell} onClick={() => sell && call('ruin:market:publish', { item: sell.name, count: qty, price })}>{t('Publicar')}</button>
                </div>
              </div>
            </div>
          </div>
        </>
      )}
    </div>
  )
}

// ------------------------------------------------------------------ crew

/** Nome da squad no idioma do jogador ("Squad de Rafa"). */
function squadTitle(info: SquadInfo | null | undefined) {
  if (!info) return ''
  return typeof info.owner === 'string' ? t('Squad de {0}', info.owner) : info.name
}

const CREW_STATUS: Record<CrewMember['status'], [string, string]> = {
  ruin: ['Na Ruína', 'rx-on'], lobby: ['Lobby', 'rx-off'], offline: ['Offline', 'rx-muted'],
}

const CREW_RANKS = [{ role: 1, text: 'Passar a Sub-Líder' }, { role: 0, text: 'Passar a Membro' }, { role: -1, text: 'Passar a Recruta' }]

/** Aba Crew: sem crew, criar uma ou aceitar um convite; o líder e os sub-líderes convidam, expulsam e mudam o cargo de
 *  quem está abaixo deles; só o líder passa a liderança. */
function CrewPage({ crew }: { crew: Crew | null }) {
  const [menu, setMenu] = useState<'invite' | 'create' | null>(null)
  const [actionsFor, setActionsFor] = useState<number | null>(null)
  const [name, setName] = useState('')
  useEffect(() => {
    const off = () => { setActionsFor(null); setMenu(null) }
    window.addEventListener('click', off)
    return () => window.removeEventListener('click', off)
  }, [])

  const role = crew?.role ?? -1
  const inCrew = !!crew?.name
  const players = crew?.players ?? []
  const create = async () => {
    if (!name.trim()) return
    const res = await call('ruin:crew:create', { name }) as { ok?: boolean } | undefined
    if (res?.ok) { setName(''); setMenu(null) }
  }
  const act = (event: string, data: Record<string, unknown>) => { setActionsFor(null); call(event, data) }

  return (
    <div className="rx-panel">
      <div className="rx-crew-header">
        <div className="rx-crew-left">
          {inCrew ? role >= 1 && (
            <>
              <div className="rx-crew-btn accent" onClick={e => { e.stopPropagation(); setMenu(m => (m === 'invite' ? null : 'invite')) }}>{t('Convidar')}</div>
              {menu === 'invite' && (
                <div className="rx-dropdown left" onClick={e => e.stopPropagation()}>
                  {crew?.candidates.length
                    ? crew.candidates.map(c => (
                      <a key={c.pid} onClick={() => { setMenu(null); call('ruin:crew:invite', { pid: c.pid }) }}><UserPlusIcon /> {c.name}</a>
                    ))
                    : <span className="rx-dropdown-empty">{t('Ninguém na Ruína sem crew para convidar.')}</span>}
                </div>
              )}
            </>
          ) : (
            <>
              <div className="rx-crew-btn accent" onClick={e => { e.stopPropagation(); setMenu(m => (m === 'create' ? null : 'create')) }}>{t('Criar crew')}</div>
              {menu === 'create' && (
                <div className="rx-dropdown left" style={{ display: 'flex', alignItems: 'center', gap: 8, padding: 10 }} onClick={e => e.stopPropagation()}>
                  <input className="rx-search" style={{ width: 230 }} autoFocus maxLength={20} placeholder={t('Nome da crew')} value={name}
                    onChange={e => setName(e.target.value)} onKeyDown={e => { if (e.key === 'Enter') void create() }} />
                  <div className="rx-btn" onClick={() => void create()}>{t('Criar')}</div>
                </div>
              )}
            </>
          )}
        </div>
        {!!crew?.invites.length && (
          <div className="rx-crew-invites">
            {crew.invites.slice(0, 2).map(inv => (
              <div key={inv.crewId} className="rx-crew-invite" title={t('Convite de {0}', inv.from)}>
                <span>{t('Convite para a crew {0}', inv.name)}</span>
                <div className="rx-btn" onClick={() => call('ruin:crew:respond', { crewId: inv.crewId, accept: true })}>{t('Aceitar')}</div>
                <div className="rx-btn" onClick={() => call('ruin:crew:respond', { crewId: inv.crewId, accept: false })}>{t('Recusar')}</div>
              </div>
            ))}
          </div>
        )}
        <div className="rx-crew-right">
          {inCrew && <div className="rx-crew-btn danger" onClick={() => call('ruin:crew:leave')}>{t('Sair')}</div>}
        </div>
      </div>

      <div className="rx-crew-info">
        <div className="rx-crew-name">{inCrew ? crew?.name : t('Sem crew')}</div>
        {inCrew && crew?.stats && (
          <div className="rx-crew-stats">
            <span>{t('Este mês')}: <b>{t('{0} kills, {1} mortes', points(crew.stats.monthKills), points(crew.stats.monthDeaths))}</b></span>
            <span>{t('Total')}: <b>{t('{0} kills, {1} mortes', points(crew.stats.kills), points(crew.stats.deaths))}</b></span>
          </div>
        )}
        <div className="rx-crew-members">{inCrew && crew ? `${crew.members}/${crew.max}` : ''}<UsersIcon /></div>
      </div>

      <div className="rx-crew-list">
        <table className="rx-table rx-head four"><thead><tr><th>{t('Rank')}</th><th>{t('Nome')}</th><th>{t('Status')}</th><th>{t('Ações')}</th></tr></thead></table>
        <div className="rx-scroll">
          <table className="rx-table four">
            <tbody>
              {!inCrew && (
                <tr><td colSpan={4} className="rx-muted">{t('Ainda não tens crew. Cria uma ou aceita um convite.')}</td></tr>
              )}
              {players.map(p => {
                const kick = role >= 1 && !p.me && p.role < role
                const lead = role === 2 && !p.me
                const ranks = kick ? CREW_RANKS.filter(r => r.role < role && r.role !== p.role) : []
                const [status, cls] = CREW_STATUS[p.status] ?? CREW_STATUS.offline
                return (
                  <tr key={p.pid}>
                    <td>{t(p.rank)}</td>
                    <td>{p.name}</td>
                    <td className={cls}>{t(status)}</td>
                    <td className="rx-actions-cell">
                      {kick || lead ? (
                        <>
                          <div className="rx-btn" onClick={e => { e.stopPropagation(); setActionsFor(actionsFor === p.pid ? null : p.pid) }}>{t('Ações')}</div>
                          {actionsFor === p.pid && (
                            <div className="rx-dropdown inline" onClick={e => e.stopPropagation()}>
                              {ranks.map(r => <a key={r.role} onClick={() => act('ruin:crew:rank', { pid: p.pid, role: r.role })}><SwapIcon /> {t(r.text)}</a>)}
                              {lead && <a onClick={() => act('ruin:crew:owner', { pid: p.pid })}><CrownIcon /> {t('Passar a líder')}</a>}
                              {kick && <a onClick={() => act('ruin:crew:kick', { pid: p.pid })}><UserIcon /> {t('Expulsar')}</a>}
                            </div>
                          )}
                        </>
                      ) : <span className="rx-muted">-</span>}
                    </td>
                  </tr>
                )
              })}
            </tbody>
          </table>
        </div>
      </div>
    </div>
  )
}

// ------------------------------------------------------------------ perfil

function ProfilePage({ profile }: { profile: Profile | null }) {
  const boxes: [string, string][] = [
    ['Dinheiro', profile ? money(profile.money) : '$0'],
    ['Kills', profile ? points(profile.kills) : '0'],
    ['Deaths', profile ? points(profile.deaths) : '0'],
    ['KD', profile ? profile.kd : '0'],
  ]
  return (
    <div className="rx-full">
      <div className="rx-perfil">
        {boxes.map(([title, value]) => (
          <div key={title} className="rx-perfil-box">
            <div className="rx-perfil-title">{t(title)}</div>
            <div className="rx-perfil-count">{value}</div>
          </div>
        ))}
      </div>
    </div>
  )
}

// ------------------------------------------------------------------ loja (NPC das armas)

function ShopCard({ item, shop }: { item: ShopItem; shop: string }) {
  const max = item.max ?? 10
  const [qty, setQty] = useState(1)
  const set = (n: number) => setQty(Math.max(1, Math.min(max, Math.floor(n) || 1)))
  return (
    <div className="rx-card">
      <img className="rx-card-img" src={itemImage(item.name)} onError={onImageError} alt="" draggable={false} />
      <div className="rx-card-name">{item.label}</div>
      <div className="rx-card-price">{item.coin === 'coins' ? `${points(item.price * qty)} Coins` : money(item.price * qty)}</div>
      <div className="rx-card-controls">
        <button className="rx-card-ctl" onClick={() => set(qty - 1)}>-</button>
        <input type="number" min={1} max={max} value={qty} onChange={e => set(Number(e.target.value))} />
        <button className="rx-card-ctl" onClick={() => set(qty + 1)}>+</button>
      </div>
      <button className="rx-card-buy" onClick={() => call('ruin:shop:buy', { type: shop, item: item.name, count: qty })}>
        {t('Comprar')}
      </button>
    </div>
  )
}

function ShopScreen({ view, shop }: { view: RuinView; shop: Shop }) {
  const groups = [
    { id: 'item', title: 'Itens', items: shop.items.filter(i => !/^(weapon|at)_/.test(i.name)) },
    { id: 'weapon', title: 'Armas', items: shop.items.filter(i => i.name.startsWith('weapon_')) },
    { id: 'at', title: 'Acessórios', items: shop.items.filter(i => i.name.startsWith('at_')) },
  ].filter(g => g.items.length)
  const [tab, setTab] = useState(groups[0]?.id)
  const list = groups.find(g => g.id === tab)?.items ?? []
  return (
    <div className="rx" onContextMenu={e => e.preventDefault()}>
      <SideBar links={view.state?.links ?? {}}>
        {groups.map(g => <SideButton key={g.id} active={tab === g.id} onClick={() => setTab(g.id)}>{t(g.title)}</SideButton>)}
      </SideBar>
      <div className="rx-shop">
        <div className="rx-shop-scroll">
          {list.map(it => <ShopCard key={it.name} item={it} shop={shop.type} />)}
        </div>
      </div>
    </div>
  )
}

// ------------------------------------------------------------------ teleporte (NPC das viagens)

// Limites do mapa do GTA (coordenadas do mundo) para pôr os pontos no sítio certo enquanto o mapa desenhado não chega
// do Lua. O mapa fica deitado, com o norte para a esquerda (Paleto à esquerda, a
// cidade à direita).
const MAP = { minX: -3800, maxX: 4400, minY: -4200, maxY: 8200 }

// Cores do mapa (as do Clutch): água escura, terra do cinzento-escuro ao claro com a altura, costa mais clara.
const WATER: [number, number, number] = [9, 12, 17]
const LAND_LOW: [number, number, number] = [30, 36, 45]
const LAND_HIGH: [number, number, number] = [104, 113, 126]
const COAST: [number, number, number] = [128, 137, 150]
const LEVELS = '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz'

function levelOf(c: string | undefined) { return c === undefined || c === '.' ? -1 : Math.max(0, LEVELS.indexOf(c)) }

/** Desenha o mapa (1 píxel por célula; o CSS estica-o suave). Relevo: mais claro em cima, sombra a noroeste. */
function drawMap(canvas: HTMLCanvasElement, map: RuinMap) {
  const rows = map.rows.length
  const cols = map.rows[0].length
  canvas.width = cols
  canvas.height = rows
  const ctx = canvas.getContext('2d')
  if (!ctx) return
  const img = ctx.createImageData(cols, rows)
  const top = Math.max(1, ...map.rows.map(r => Math.max(...Array.from(r, levelOf))))
  for (let i = 0; i < rows; i++) {
    const row = map.rows[i]
    for (let j = 0; j < cols; j++) {
      const lv = levelOf(row[j])
      let c: [number, number, number]
      if (lv < 0) c = WATER
      else {
        const coast = levelOf(row[j - 1]) < 0 || levelOf(row[j + 1]) < 0 || levelOf(map.rows[i - 1]?.[j]) < 0 || levelOf(map.rows[i + 1]?.[j]) < 0
        if (coast) c = COAST
        else {
          const k = Math.sqrt(lv / top)
          const nw = levelOf(map.rows[i - 1]?.[j - 1])
          const shade = nw < 0 ? 0 : Math.max(-14, Math.min(14, (lv - nw) * 4))
          c = [0, 1, 2].map(n => Math.round(LAND_LOW[n] + (LAND_HIGH[n] - LAND_LOW[n]) * k + shade)) as [number, number, number]
        }
      }
      const o = (i * cols + j) * 4
      img.data[o] = c[0]; img.data[o + 1] = c[1]; img.data[o + 2] = c[2]; img.data[o + 3] = 255
    }
  }
  ctx.putImageData(img, 0, 0)
}

function MapCanvas({ map }: { map: RuinMap }) {
  const ref = useRef<HTMLCanvasElement>(null)
  useEffect(() => { if (ref.current) drawMap(ref.current, map) }, [map])
  return <canvas ref={ref} className="rx-tp-canvas" />
}

function TeleportScreen({ view }: { view: RuinView }) {
  const [hover, setHover] = useState<string | null>(null)
  const bounds = view.map ?? MAP
  const pos = (p: Place) => ({
    left: `${((bounds.maxY - p.y) / (bounds.maxY - bounds.minY)) * 100}%`,
    top: `${((bounds.maxX - p.x) / (bounds.maxX - bounds.minX)) * 100}%`,
  })
  const ratio = view.map ? `${view.map.rows[0].length} / ${view.map.rows.length}` : undefined
  return (
    <div className="rx rx-tp" onContextMenu={e => e.preventDefault()}>
      <div className="rx-tp-side">
        <img className="rx-tp-logo" src="./logo.webp" alt="Clutch PVP" draggable={false} />
        <h2>{t('Teleporte')}</h2>
        <p>{t('Escolhe para onde queres ir.')}</p>
        <div className="rx-tp-list">
          {view.places.map(p => (
            <button key={p.id} className={`rx-tp-item ${hover === p.id ? 'hover' : ''}`}
              onMouseEnter={() => setHover(p.id)} onMouseLeave={() => setHover(null)}
              onClick={() => call('ruin:teleport:go', { id: p.id })}>
              <PinIcon /> {p.label}
            </button>
          ))}
        </div>
        <button className="rx-tp-close" onClick={view.close}>{t('Fechar')} <kbd>ESC</kbd></button>
      </div>
      <div className="rx-tp-mapwrap">
        <div className={`rx-tp-map${view.map ? ' drawn' : ''}`} style={ratio ? { aspectRatio: ratio } : undefined}>
          {view.map ? <MapCanvas map={view.map} /> : <div className="rx-tp-grid" />}
          {!view.map && <div className="rx-tp-wait">{t('A desenhar o mapa...')}</div>}
          <div className="rx-tp-north">← N</div>
          {view.places.map(p => (
            <button key={p.id} className={`rx-tp-pin ${hover === p.id ? 'hover' : ''}`} style={pos(p)}
              onMouseEnter={() => setHover(p.id)} onMouseLeave={() => setHover(null)}
              onClick={() => call('ruin:teleport:go', { id: p.id })}>
              <span className="rx-tp-dot" />
              <span className="rx-tp-label">{p.label}</span>
            </button>
          ))}
        </div>
      </div>
    </div>
  )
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

// ------------------------------------------------------------------ painel da squad (J)

/** Membros com a vida e o colete, convites, convidar pelo ID ou da lista de quem está na Ruína, sair, e para o líder
 *  expulsar e passar a líder. Anda-se com ele aberto (como o inventário). */
type SquadTab = 'squad' | RuinPage

/** Painel J: abas Squad (grupo do lobby), Mercado, Crew (gravada) e Perfil. */
function SquadPanel({ view }: { view: RuinView }) {
  const info = view.squadInfo
  const [tab, setTabState] = useState<SquadTab>(view.startTab)
  const setTab = (next: SquadTab) => {
    setTabState(next)
    if (next !== 'squad') view.setPage(next)
  }
  const [pid, setPid] = useState('')
  const vitals = useMemo(() => new Map(view.squad.map(m => [m.id, m])), [view.squad])
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if ((e.key === 'j' || e.key === 'J') && !(e.target instanceof HTMLInputElement)) view.close()
    }
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  }, [view])

  const members = useMemo(() => [...(info?.players ?? [])].sort((a, b) =>
    (a.rank === 'Dono' ? 0 : 1) - (b.rank === 'Dono' ? 0 : 1) || Number(!!b.me) - Number(!!a.me) || a.name.localeCompare(b.name)), [info])
  const invite = () => {
    const n = Number(pid.replace('#', ''))
    if (Number.isInteger(n) && n > 0) call('ruin:squad:invite', { pid: n })
    setPid('')
  }
  const together = members.length > 1

  const tabs = (
    <div className="rx-sq-tabs">
      {(['squad', 'mercado', 'crew', 'perfil'] as SquadTab[]).map(k => (
        <button key={k} className={tab === k ? 'accent' : ''} onClick={() => setTab(k)}>
          {t(k === 'squad' ? 'Squad' : k === 'mercado' ? 'Mercado' : k === 'crew' ? 'Crew' : 'Perfil')}
        </button>
      ))}
    </div>
  )

  if (tab !== 'squad') {
    return (
      <div className={`rx-sq wide${tab === 'mercado' ? ' market' : ''}`} onContextMenu={e => e.preventDefault()}>
        {tabs}
        <div className="rx-sq-page">
          {tab === 'mercado' ? <MarketPage view={view} /> : tab === 'crew' ? <CrewPage crew={view.crew} /> : <ProfilePage profile={view.profile} />}
        </div>
        <div className="rx-sq-foot">
          <button onClick={view.close}>{t('Fechar')} <kbd>J</kbd></button>
        </div>
      </div>
    )
  }

  return (
    <div className="rx-sq" onContextMenu={e => e.preventDefault()}>
      {tabs}
      <div className="rx-sq-head">
        <div className="rx-sq-title">
          <small>{t('Squad')}</small>
          <strong>{together ? squadTitle(info) : t('Sem squad')}</strong>
        </div>
        <span className="rx-sq-count">{info ? `${Math.max(1, info.members)}/${info.max}` : ''}<UsersIcon /></span>
      </div>

      <div className="rx-sq-list">
        {members.map(p => {
          const v = p.pid !== undefined ? vitals.get(p.pid) : undefined
          const away = !p.online
          return (
            <div key={p.id} className={`rx-sq-member${away ? ' away' : ''}`}>
              <div className="rx-sq-name">
                {p.rank === 'Dono' && <span className="rx-sq-crown" title={t('Líder')}><CrownIcon /></span>}
                <span>{p.name}</span>
                {p.pid !== undefined && <small>#{p.pid}</small>}
                {p.me && <em>{t('tu')}</em>}
                <span className={`rx-sq-state ${away ? 'off' : 'on'}`}>{away ? t('Lobby') : t('Na Ruína')}</span>
              </div>
              {!away && v && v.health !== undefined && (
                <div className="rx-sq-bars">
                  <div className="rx-squad-bar hp"><i style={{ width: `${pct(v.health)}%` }} /></div>
                  <div className="rx-squad-bar armour"><i style={{ width: `${pct(v.armour)}%` }} /></div>
                </div>
              )}
              {info?.leader && !p.me && (
                <div className="rx-sq-actions">
                  <button onClick={() => call('ruin:squad:owner', { target: p.id })}><SwapIcon /> {t('Passar a líder')}</button>
                  <button className="danger" onClick={() => call('ruin:squad:kick', { target: p.id })}><UserIcon /> {t('Expulsar')}</button>
                </div>
              )}
            </div>
          )
        })}
        {!members.length && <div className="rx-sq-empty">{t('Estás sozinho. Convida alguém pelo ID.')}</div>}
      </div>

      {!!info?.invites.length && (
        <div className="rx-sq-invites">
          {info.invites.slice(0, 3).map(i => (
            <div key={i.partyId} className="rx-sq-invite">
              <span>{t('Convite de {0}', i.from)}</span>
              <button className="accent" onClick={() => call('ruin:squad:respond', { partyId: i.partyId, accept: true })}>{t('Aceitar')}</button>
              <button onClick={() => call('ruin:squad:respond', { partyId: i.partyId, accept: false })}>{t('Recusar')}</button>
            </div>
          ))}
        </div>
      )}

      <div className="rx-sq-add">
        <input placeholder={t('ID do jogador')} value={pid} inputMode="numeric"
          onChange={e => setPid(e.target.value.replace(/[^0-9#]/g, '').slice(0, 9))}
          onKeyDown={e => { if (e.key === 'Enter') invite() }} />
        <button className="accent" onClick={invite}><UserPlusIcon /> {t('Convidar')}</button>
      </div>
      {!!info?.candidates.length && (
        <div className="rx-sq-cands">
          {info.candidates.slice(0, 8).map(c => (
            <button key={c.id} onClick={() => call('ruin:squad:invite', { target: c.id })} title={t('Convidar')}>
              <UserPlusIcon /> {c.name}{c.pid !== undefined && <small>#{c.pid}</small>}
            </button>
          ))}
        </div>
      )}

      <div className="rx-sq-foot">
        {together && <button className="danger" onClick={() => call('ruin:squad:leave')}>{t('Sair da squad')}</button>}
        <button onClick={view.close}>{t('Fechar')} <kbd>J</kbd></button>
      </div>
    </div>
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

// ------------------------------------------------------------------ ícones

const svg = { width: 16, height: 16, viewBox: '0 0 24 24', fill: 'none', stroke: 'currentColor', strokeWidth: 2, strokeLinecap: 'round' as const, strokeLinejoin: 'round' as const }
function ChatIcon() { return <svg {...svg} width={26} height={26}><path d="M21 12a8 8 0 0 1-11.6 7.1L4 20l1-4.6A8 8 0 1 1 21 12z" /><path d="M9 11h.01M12 11h.01M15 11h.01" /></svg> }
function CartIcon() { return <svg {...svg} width={24} height={24}><path d="M3 4h2l2.4 11.2a1 1 0 0 0 1 .8h8.9a1 1 0 0 0 1-.8L20 8H6" /><circle cx="9" cy="20" r="1.4" /><circle cx="17" cy="20" r="1.4" /></svg> }
function UsersIcon() { return <svg {...svg} width={30} height={30}><circle cx="9" cy="8" r="3.5" /><path d="M2.5 20c.6-3.6 3.3-5.5 6.5-5.5s5.9 1.9 6.5 5.5" /><path d="M16 4.6a3.5 3.5 0 0 1 0 6.8M18.5 14.8c1.7.8 2.8 2.5 3.1 5.2" /></svg> }
function UserIcon() { return <svg {...svg}><circle cx="12" cy="8" r="4" /><path d="M4 21c.8-4.2 4-6.5 8-6.5s7.2 2.3 8 6.5" /></svg> }
function UserPlusIcon() { return <svg {...svg}><circle cx="10" cy="8" r="4" /><path d="M2.5 21c.8-4.2 3.8-6.5 7.5-6.5 1.4 0 2.7.3 3.8.9M19 14v6M16 17h6" /></svg> }
function SwapIcon() { return <svg {...svg}><path d="M4 8h14l-3-3M20 16H6l3 3" /></svg> }
function CrownIcon() { return <svg {...svg} width={14} height={14} fill="currentColor" stroke="none"><path d="M3 7l4.5 4L12 4l4.5 7L21 7l-2 12H5L3 7z" /></svg> }
function PinIcon() { return <svg {...svg}><path d="M12 22s7-6.1 7-12a7 7 0 1 0-14 0c0 5.9 7 12 7 12z" /><circle cx="12" cy="10" r="2.5" /></svg> }
