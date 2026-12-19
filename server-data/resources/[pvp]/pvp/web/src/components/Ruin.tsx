// Modo Ruína: porte do modo extinction da LATINOS (os mesmos ecrãs, abas, fluxos e teclas) com as cores, as letras e o
// logótipo do Clutch. O Lua (client/ruin.lua) abre e alimenta cada ecrã e mostra os avisos com as notificações nativas do
// GTA; aqui só se desenha e se pedem as ações (o servidor valida tudo).
import { useCallback, useEffect, useMemo, useRef, useState, type MouseEvent as ReactMouseEvent, type ReactNode } from 'react'
import { fetchNui, isBrowser, useNuiEvent } from '../hooks/useNui'
import { t } from '../i18n'

export type RuinItem = { name: string; label: string; count: number; type: 'weapon' | 'vehicle'; weight: number; order?: number }
export type RuinInv = {
  inventory: RuinItem[]
  protected: RuinItem[]
  fast: string[] // nome do item em cada atalho (1–7), '' = vazio
  weight: number
  maxWeight: number
  protWeight: number
  protMax: number
}
export type RuinPage = 'inventory' | 'mercado' | 'crew' | 'perfil'
export type RuinScreen = 'main' | 'stash' | 'shop' | 'teleport' | 'squad' | 'chat' | 'staff'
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
/** Aba Crew (role -1 = sem crew). As crews ficam gravadas, até 15 membros; na mesma crew há fogo amigo e não há blips. */
export type Crew = {
  name?: string
  role: number
  members: number
  max: number
  players: CrewMember[]
  candidates: { pid: number; name: string }[]
  invites: { crewId: number; name: string; from: string }[]
}
export type Profile = { points: number; kills: number; deaths: number; kd: string }
export type ShopItem = { name: string; label: string; price: number; count?: number }
export type Shop = { type: string; items: ShopItem[]; sell: ShopItem[] | null }
export type Place = { id: string; label: string; x: number; y: number }
export type DeathCam = { name: string; health: number; armor: number; weapon: string; hits: number; damage: number; distance: number }
export type Progress = { text: string; time: number; key: number }
export type Other = { kind: 'stash' | 'bag'; id: number; items: RuinItem[] }
/** Um colega da squad no HUD: id = o ID do jogador; sem vida/colete quando está longe (o jogo não o tem por perto). */
export type SquadMate = { id: number; name: string; health?: number; armour?: number }
/** Mensagem do chat da Ruína (tecla T): vai para todos os jogadores da Ruína. */
export type ChatMsg = { key: number; id?: number; pid?: number; name: string; text: string; staff?: boolean }
/** Mapa do teleporte feito no Lua com o terreno do próprio jogo: uma letra por célula ('.' água, '0'–'z' terra pela
 *  altura). Linhas = x a descer (leste → oeste); colunas = y a descer (norte → sul), como os pinos. */
export type RuinMap = { minX: number; maxX: number; minY: number; maxY: number; rows: string[] }
export type StaffPlayer = { id: number; pid: number; name: string; zone: string; points: number; dead: boolean; hidden: boolean }
export type StaffItem = { name: string; label: string; type: string }
export type StaffData = { players: StaffPlayer[]; items: StaffItem[]; noclip: boolean; spectating?: number }
export type StaffView = { pid: number; name: string; points: number; kills: number; deaths: number; inventory: RuinItem[]; protected: RuinItem[]; stash: RuinItem[] }
type Links = { discord?: string; tebex?: string }

// ------------------------------------------------------------------ ligação ao Lua

/** No browser (npm run dev com ?ruina) as ações vão para a simulação de RuinPreview.tsx em vez do Lua. */
type Mock = (event: string, data: Record<string, unknown>) => unknown
let mock: Mock | null = null
export function setRuinMock(handler: Mock) { mock = handler }

function call(event: string, data: Record<string, unknown> = {}) {
  return fetchNui(event, data, isBrowser && mock ? mock(event, data) : undefined)
}

/** Imagem de um item (as dos itens do extinction da LATINOS, em web/public/ruin/items). */
const IMAGE_ALIAS: Record<string, string> = { oppressor2: 'oppressor' }
export const itemImage = (name: string) => {
  const key = name.toLowerCase()
  return `./ruin/items/${IMAGE_ALIAS[key] ?? key}.webp`
}
const onImageError = (e: { currentTarget: HTMLImageElement }) => {
  if (!e.currentTarget.src.endsWith('/default.webp')) e.currentTarget.src = './ruin/items/default.webp'
}

/** 1500000 → "1 500 000" (como na LATINOS). */
export const points = (n: number) => String(Math.floor(n)).replace(/\B(?=(\d{3})+(?!\d))/g, ' ')
const kg = (n: number) => String(Math.round(n * 10) / 10)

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

// ------------------------------------------------------------------ mover itens sem esperar pelo servidor

export type MoveAction = 'putProtected' | 'takeProtected' | 'putFast' | 'takeFast' | 'putStash' | 'takeStash' | 'takeBag'
type Move = { key: number; action: MoveAction; item: RuinItem; count: number; slot?: number; fromSlot?: number; otherId?: number }
type MoveResult = { ok?: boolean; inv?: RuinInv; other?: Other | null }
type Shown = { inv: RuinInv | null; other: Other | null }

const EPS = 1e-6
const sameOther = (a: Other | null | undefined, b: Other | null | undefined) => !!a && !!b && a.id === b.id && a.kind === b.kind

/** n unidades de item numa lista, na ordem do servidor (order de Ruin.Items). */
function addTo(list: RuinItem[], item: RuinItem, n: number): RuinItem[] {
  const i = list.findIndex(it => it.name === item.name)
  if (i >= 0) return list.map((it, j) => (j === i ? { ...it, count: it.count + n } : it))
  const added: RuinItem = { name: item.name, label: item.label, type: item.type, weight: item.weight, order: item.order, count: n }
  const at = item.order === undefined ? -1 : list.findIndex(it => (it.order ?? Infinity) > (item.order as number))
  return at < 0 ? [...list, added] : [...list.slice(0, at), added, ...list.slice(at)]
}

/** Tira n unidades; null se não houver tantas. */
function takeFrom(list: RuinItem[], name: string, n: number): RuinItem[] | null {
  const i = list.findIndex(it => it.name === name)
  if (i < 0 || list[i].count < n) return null
  return list[i].count === n ? list.filter((_, j) => j !== i) : list.map((it, j) => (j === i ? { ...it, count: it.count - n } : it))
}

/** Atalho cujo item saiu do inventário fica vazio (como o cleanSlots do servidor). */
function cleanFast(inv: RuinInv): RuinInv {
  const fast = inv.fast.map(name => (name && inv.inventory.some(it => it.name === name) ? name : ''))
  return { ...inv, fast }
}

/** O ecrã mostra já o resultado da jogada, com as mesmas regras do pvp:ruin:move; o servidor confirma a seguir e o
 *  inventário dele substitui este. Se a jogada não der aqui (sem espaço, item que já não está), fica tudo igual. */
function applyMove(shown: Shown, m: Move): Shown {
  const { inv, other } = shown
  if (!inv) return shown
  const name = m.item.name
  const n = m.count
  const w = m.item.weight * n
  const fast = [...inv.fast]
  if (m.fromSlot && (m.action === 'putFast' || m.action === 'takeFast' || m.action === 'putProtected')) fast[m.fromSlot - 1] = ''
  switch (m.action) {
    case 'putFast':
      if (!m.slot || !inv.inventory.some(it => it.name === name)) return shown
      fast[m.slot - 1] = name
      return { inv: { ...inv, fast }, other }
    case 'takeFast':
      return { inv: { ...inv, fast }, other }
    case 'putProtected': {
      const inventory = takeFrom(inv.inventory, name, n)
      if (!inventory || inv.protWeight + w > inv.protMax + EPS) return shown
      return { inv: cleanFast({ ...inv, inventory, protected: addTo(inv.protected, m.item, n), fast, weight: inv.weight - w, protWeight: inv.protWeight + w }), other }
    }
    case 'takeProtected': {
      const prot = takeFrom(inv.protected, name, n)
      if (!prot || inv.weight + w > inv.maxWeight + EPS) return shown
      return { inv: { ...inv, protected: prot, inventory: addTo(inv.inventory, m.item, n), weight: inv.weight + w, protWeight: inv.protWeight - w }, other }
    }
    case 'putStash': {
      if (!other || other.kind !== 'stash') return shown
      const inventory = takeFrom(inv.inventory, name, n)
      if (!inventory) return shown
      return { inv: cleanFast({ ...inv, inventory, weight: inv.weight - w }), other: { ...other, items: addTo(other.items, m.item, n) } }
    }
    case 'takeStash':
    case 'takeBag': {
      if (!other || other.kind !== (m.action === 'takeBag' ? 'bag' : 'stash')) return shown
      const items = takeFrom(other.items, name, n)
      if (!items || inv.weight + w > inv.maxWeight + EPS) return shown
      return { inv: { ...inv, inventory: addTo(inv.inventory, m.item, n), weight: inv.weight + w }, other: { ...other, items } }
    }
  }
  return shown
}

export function useRuin() {
  const [state, setState] = useState<{ links: Links; staff: boolean } | null>(null) // não nulo enquanto está no modo
  const [screen, setScreen] = useState<RuinScreen | null>(null)
  const [page, setPageState] = useState<RuinPage>('inventory')
  const [inv, setInv] = useState<RuinInv | null>(null)
  const [other, setOther] = useState<Other | null>(null)
  const [market, setMarket] = useState<MarketRow[]>([])
  const [offers, setOffers] = useState<{ item: string; items: OfferRow[] } | null>(null)
  const [myOffers, setMyOffers] = useState<MyOfferRow[]>([])
  const [crew, setCrew] = useState<Crew | null>(null)
  const [squadInfo, setSquadInfo] = useState<SquadInfo | null>(null)
  const [profile, setProfile] = useState<Profile | null>(null)
  const [shop, setShop] = useState<Shop | null>(null)
  const [places, setPlaces] = useState<Place[]>([])
  const [map, setMap] = useState<RuinMap | null>(null) // fica entre entradas: o terreno não muda
  const [death, setDeath] = useState<DeathCam | null>(null)
  const [progress, setProgress] = useState<Progress | null>(null)
  const [squad, setSquad] = useState<SquadMate[]>([])
  const [chat, setChat] = useState<ChatMsg[]>([])
  const [staff, setStaff] = useState<StaffData | null>(null)
  const [staffView, setStaffView] = useState<StaffView | null>(null)
  const [spectating, setSpectating] = useState<string | null>(null) // a staff está a ver este jogador
  const progressKey = useRef(0)
  const chatKey = useRef(0)
  // Jogadas no inventário: vão uma a uma para o servidor (pela ordem) e o ecrã mostra-as logo. Enquanto há jogadas
  // por confirmar, o inventário que chega do servidor fica guardado e só entra com a resposta de cada jogada.
  const [pending, setPending] = useState<Move[]>([])
  const queue = useRef<Move[]>([])
  const sending = useRef(false)
  const moveKey = useRef(0)
  const serverInv = useRef<RuinInv | null>(null)
  const serverOther = useRef<Other | null>(null)

  useNuiEvent<{ links?: Links; staff?: boolean }>('ruin:start', data => setState({ links: data?.links ?? {}, staff: data?.staff === true }))
  useNuiEvent('ruin:stop', () => {
    queue.current = []; serverInv.current = null; serverOther.current = null; setPending([])
    setState(null); setScreen(null); setInv(null); setOther(null); setOffers(null); setShop(null)
    setDeath(null); setProgress(null); setSquad([]); setChat([]); setStaff(null); setStaffView(null); setSpectating(null)
  })
  useNuiEvent<{ page?: RuinPage }>('ruin:open', data => {
    setPageState(data?.page ?? 'inventory')
    setOffers(null)
    setScreen('main')
  })
  useNuiEvent('ruin:close', () => { serverOther.current = null; setScreen(null); setOther(null); setOffers(null) })
  useNuiEvent<RuinInv>('ruin:inv', data => {
    serverInv.current = data
    if (!queue.current.length) setInv(data)
  })
  useNuiEvent<Other>('ruin:stash', data => { serverOther.current = data; setOther(data); setScreen('stash') })
  useNuiEvent<Other>('ruin:other', data => {
    if (!sameOther(serverOther.current, data)) return
    serverOther.current = data
    if (!queue.current.length) setOther(data)
  })
  useNuiEvent<{ items: MarketRow[] }>('ruin:market', data => setMarket(Array.isArray(data?.items) ? data.items : []))
  useNuiEvent<{ item: string; items: OfferRow[] }>('ruin:offers', data => setOffers(data && Array.isArray(data.items) ? data : null))
  useNuiEvent<{ items: MyOfferRow[] }>('ruin:myOffers', data => setMyOffers(Array.isArray(data?.items) ? data.items : []))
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
    setShop({ type: data.type, items: Array.isArray(data.items) ? data.items : [], sell: null })
    setScreen('shop')
  })
  useNuiEvent<{ items: ShopItem[] }>('ruin:shopSell', data => setShop(s => (s ? { ...s, sell: Array.isArray(data?.items) ? data.items : [] } : s)))
  useNuiEvent<{ locations: Place[] }>('ruin:teleport', data => { setPlaces(Array.isArray(data?.locations) ? data.locations : []); setScreen('teleport') })
  useNuiEvent<RuinMap>('ruin:map', data => setMap(validMap(data)))
  useNuiEvent<DeathCam | false>('ruin:deathcam', data => setDeath(data || null))
  useNuiEvent<{ players?: SquadMate[] } | false>('ruin:squad', data =>
    setSquad(data && Array.isArray(data.players) ? data.players.filter(m => m && typeof m.name === 'string') : []))
  useNuiEvent('ruin:squadOpen', () => setScreen('squad'))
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
    setPageState(p)
    setOffers(null)
    call('ruin:page', { page: p }) // o Lua envia os dados desta aba (mercado, crew, perfil), já guardados ao abrir
  }, [])
  const close = useCallback(() => { call('ruin:close') }, [])

  const pump = useCallback(async () => {
    if (sending.current) return
    sending.current = true
    while (queue.current.length) {
      const m = queue.current[0]
      const res = await call('ruin:move', {
        action: m.action, item: m.item.name, count: m.count, slot: m.slot ?? null, fromSlot: m.fromSlot ?? null, id: m.otherId ?? null,
      }) as MoveResult | undefined
      queue.current.shift()
      if (res && res.inv) serverInv.current = res.inv
      if (res && res.other && sameOther(serverOther.current, res.other)) serverOther.current = res.other
      const inv = serverInv.current
      const other = serverOther.current
      setInv(inv)
      setOther(o => (o && sameOther(o, other) ? other : o))
      setPending(queue.current.slice())
    }
    sending.current = false
  }, [])

  // slot: atalho de destino (putFast). fromSlot: atalho de onde o item foi arrastado (esse atalho fica vazio).
  const move = useCallback((action: MoveAction, item: RuinItem, count = 1, slot?: number, fromSlot?: number) => {
    queue.current.push({ key: ++moveKey.current, action, item, count, slot, fromSlot, otherId: serverOther.current?.id })
    setPending(queue.current.slice())
    void pump()
  }, [pump])

  const shown = useMemo(() => pending.reduce(applyMove, { inv, other }), [inv, other, pending])

  return {
    state, screen, page, setPage, inv: shown.inv, other: shown.other, move, market, offers, setOffers, myOffers, crew, squadInfo,
    profile, shop, places, map, death, progress, squad, chat, staff, staffView, spectating, close,
  }
}
export type RuinView = ReturnType<typeof useRuin>

// ------------------------------------------------------------------ HUD (por cima do jogo)

/** Squad, chat, barra de progresso (F1/F2) e ecrã de morte. Os avisos são os do GTA (feed, ajuda, textos 3D) e vêm do Lua. */
export function RuinHud({ view }: { view: RuinView }) {
  return (
    <div className="rx-overlay">
      {view.squad.length > 0 && <SquadHud squad={view.squad} />}
      <ChatFeed messages={view.chat} open={view.screen === 'chat'} />
      {view.spectating !== null && (
        <div className="rx-spec">{t('A ver {0}', view.spectating)} <kbd>Backspace</kbd> {t('para sair')}</div>
      )}
      {view.progress && <ProgressBar key={view.progress.key} progress={view.progress} />}
      {view.death && <DeathCard death={view.death} />}
    </div>
  )
}

const pct = (v?: number) => Math.max(0, Math.min(100, Number(v) || 0))

/** A squad (menu J), como o HUD de squad da LATINOS: um cartão por jogador com NOME #ID, a vida e o colete. Fica à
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

function DeathCard({ death }: { death: DeathCam }) {
  return (
    <div className="rx-death">
      <div className="rx-death-top">
        <div className="rx-death-logo"><ClutchMark /></div>
        <div className="rx-death-info">
          <div className="rx-death-killer">
            <small>{t('Morto por:')}</small>
            <strong>{death.name}</strong>
          </div>
          <div className="rx-death-hp">
            <span className="rx-death-bar health">{Math.round(death.health)}<HeartIcon /></span>
            <span className="rx-death-bar armor">{Math.round(death.armor)}<ShieldIcon /></span>
          </div>
        </div>
      </div>
      <div className="rx-death-bottom">
        {death.weapon} - {death.hits} {t('Tiro(s)')} - {Math.round(death.damage)} {t('Dano')} - {Math.round(death.distance * 100) / 100}m
      </div>
    </div>
  )
}

// ------------------------------------------------------------------ ecrãs (com o rato)

export function RuinPanel({ view }: { view: RuinView }) {
  const { screen } = view
  // ESC fecha qualquer ecrã. TAB fecha a loja e o teleporte (no inventário e no stash é o Lua que trata do TAB,
  // porque aí o jogo continua a receber as teclas: dá para andar com o inventário aberto, como na LATINOS).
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
  return <MainScreen view={view} />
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

type Zone = 'main' | 'second' | 'fast' | 'stash' | 'stashinv'
type Drag = { item: RuinItem; from: Zone; slot?: number; x0: number; y0: number; started: boolean; zoom: number }

/** O painel tem zoom (--ui-scale): as coordenadas do rato dividem-se por ele para o item arrastado seguir o cursor. */
function uiZoom() {
  const z = parseFloat(getComputedStyle(document.documentElement).getPropertyValue('--ui-scale'))
  return z > 0 ? z : 1
}

function ItemImage({ name }: { name: string }) {
  return <img src={itemImage(name)} onError={onImageError} alt="" draggable={false} />
}

function MainScreen({ view }: { view: RuinView }) {
  const { inv, other, page, screen, move } = view
  const links = view.state?.links ?? {}
  // Arrastar com o rato (como o jQuery UI draggable da LATINOS). A posição do item arrastado muda direto no DOM,
  // sem desenhar o ecrã outra vez a cada movimento do rato.
  const [dragging, setDragging] = useState<{ item: RuinItem; from: Zone; slot?: number } | null>(null)
  const dragRef = useRef<Drag | null>(null)
  const ghostRef = useRef<HTMLDivElement>(null)
  const mouse = useRef({ x: 0, y: 0 })
  const hover = useRef<RuinItem | null>(null)

  // Largar um item arrastado: as regras do inventory.js da LATINOS, mais duas: a mesma arma pode estar em vários
  // atalhos, e arrastar de um atalho para o contentor protegido guarda lá a arma.
  const drop = useCallback((d: Drag, target: string) => {
    const [zone, slotText] = target.split(':')
    const slot = Number(slotText) || undefined
    if (zone === 'main') {
      if (d.from === 'second') move('takeProtected', d.item, 1)
      else if (d.from === 'fast') move('takeFast', d.item, 1, undefined, d.slot)
    } else if (zone === 'second') {
      if (d.from === 'main') move('putProtected', d.item, 1)
      else if (d.from === 'fast') move('putProtected', d.item, 1, undefined, d.slot)
    } else if (zone === 'fast' && slot) {
      if (d.from === 'main') move('putFast', d.item, 1, slot)
      else if (d.from === 'fast' && d.slot !== slot) move('putFast', d.item, 1, slot, d.slot)
    } else if (zone === 'stash') {
      if (d.from === 'stashinv' && other?.kind === 'stash') move('putStash', d.item, 1)
    } else if (zone === 'stashinv') {
      if (d.from === 'stash') move(other?.kind === 'bag' ? 'takeBag' : 'takeStash', d.item, 1)
    }
  }, [move, other])

  useEffect(() => {
    const onMove = (e: MouseEvent) => {
      const d = dragRef.current
      if (!d) return
      mouse.current = { x: e.clientX, y: e.clientY }
      if (!d.started) {
        if (Math.abs(e.clientX - d.x0) + Math.abs(e.clientY - d.y0) <= 4) return
        d.started = true
        setDragging({ item: d.item, from: d.from, slot: d.slot })
      }
      const ghost = ghostRef.current
      if (ghost) {
        ghost.style.left = `${e.clientX / d.zoom}px`
        ghost.style.top = `${e.clientY / d.zoom}px`
      }
    }
    const onUp = (e: MouseEvent) => {
      const d = dragRef.current
      dragRef.current = null
      if (!d?.started) return
      setDragging(null)
      const el = document.elementFromPoint(e.clientX, e.clientY) as HTMLElement | null
      const target = el?.closest('[data-drop]')?.getAttribute('data-drop')
      if (target) drop(d, target)
    }
    window.addEventListener('mousemove', onMove)
    window.addEventListener('mouseup', onUp)
    return () => {
      window.removeEventListener('mousemove', onMove)
      window.removeEventListener('mouseup', onUp)
    }
  }, [drop])

  // Rato em cima de um item do inventário + tecla 1–7: põe-no nesse atalho.
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      const slot = Number(e.key)
      if (hover.current && slot >= 1 && slot <= 7 && !(e.target instanceof HTMLInputElement)) move('putFast', hover.current, 1, slot)
    }
    window.addEventListener('keyup', onKey)
    return () => window.removeEventListener('keyup', onKey)
  }, [move])

  const startDrag = (e: ReactMouseEvent, item: RuinItem, from: Zone, slot?: number) => {
    mouse.current = { x: e.clientX, y: e.clientY }
    dragRef.current = { item, from, slot, x0: e.clientX, y0: e.clientY, started: false, zoom: uiZoom() }
  }

  const onItemDown = (e: ReactMouseEvent, item: RuinItem, from: Zone) => {
    if (e.button === 0) return startDrag(e, item, from)
    if (e.button !== 2) return
    // Botão direito: 1 unidade; com Shift 5; com Ctrl tudo.
    const count = e.ctrlKey ? item.count : e.shiftKey ? Math.min(5, item.count) : 1
    if (from === 'second') move('takeProtected', item, count)
    else if (from === 'main') move('putProtected', item, count)
    else if (from === 'stash') move(other?.kind === 'bag' ? 'takeBag' : 'takeStash', item, count)
    else if (from === 'stashinv' && other?.kind === 'stash') move('putStash', item, count)
  }

  // Pelo nome: as listas mudam enquanto se arrasta (jogadas confirmadas pelo servidor) e o objeto do item muda com elas.
  const isDragged = (item: RuinItem, from: Zone, slot?: number) =>
    dragging?.item.name === item.name && dragging.from === from && (from !== 'fast' || dragging.slot === slot)

  const slot = (item: RuinItem, from: Zone, index: number, className = 'rx-slot') => (
    <div key={`${from}-${item.name}-${index}`} className={className}>
      <div
        className={`rx-item ${isDragged(item, from) ? 'dragging' : ''}`}
        onMouseDown={e => onItemDown(e, item, from)}
        onMouseEnter={() => { if (from === 'main') hover.current = item }}
        onMouseLeave={() => { if (hover.current === item) hover.current = null }}
      >
        <ItemImage name={item.name} />
      </div>
      <div className="rx-item-name">{item.label} {item.count}x</div>
    </div>
  )

  const fastItem = (i: number) => {
    const name = inv?.fast[i - 1]
    return name ? inv?.inventory.find(it => it.name === name) ?? null : null
  }

  const setPage = (p: RuinPage) => view.setPage(p)
  const isStash = screen === 'stash' && other
  const z = dragging ? dragRef.current?.zoom ?? uiZoom() : 1

  return (
    <div className="rx" onContextMenu={e => e.preventDefault()}>
      <SideBar links={links}>
        <SideButton active={!isStash && page === 'inventory'} onClick={() => setPage('inventory')}>{t('Inventário')}</SideButton>
        <SideButton active={!isStash && page === 'mercado'} onClick={() => setPage('mercado')}>{t('Mercado')}</SideButton>
        <SideButton active={!isStash && page === 'crew'} onClick={() => setPage('crew')}>{t('Crew')}</SideButton>
        <SideButton active={!isStash && page === 'perfil'} onClick={() => setPage('perfil')}>{t('Perfil')}</SideButton>
      </SideBar>

      {isStash ? (
        <div className="rx-stash">
          <div className="rx-stash-col left">
            <div className="rx-title">{t('Inventário')}</div>
            <div className="rx-weight line">{inv ? `${kg(inv.weight)} kg / ${kg(inv.maxWeight)} kg` : ''}</div>
            <div className="rx-stash-grid" data-drop="stashinv">
              {inv?.inventory.map((it, i) => slot(it, 'stashinv', i, 'rx-slot-stash'))}
            </div>
          </div>
          <div className="rx-stash-col right">
            <div className="rx-title">{other.kind === 'bag' ? `${t('Bag - ID:')} ${other.id}` : t('Stash')}</div>
            <div className="rx-weight line" />
            <div className="rx-stash-grid" data-drop="stash">
              {other.items.map((it, i) => slot(it, 'stash', i, 'rx-slot-stash'))}
            </div>
          </div>
        </div>
      ) : page === 'inventory' ? (
        <div className="rx-full">
          <div className="rx-inv1">
            <div className="rx-title">{t('Inventário')}</div>
            <div className="rx-weight">{inv ? `${kg(inv.weight)} kg / ${kg(inv.maxWeight)} kg` : '0 kg / 40 kg'}</div>
            <div className="rx-grid" data-drop="main">{inv?.inventory.map((it, i) => slot(it, 'main', i))}</div>
          </div>
          <div className="rx-inv2">
            <div className="rx-title">{t('Contentor protegido')}</div>
            <div className="rx-weight">{inv ? `${kg(inv.protWeight)} kg / ${kg(inv.protMax)} kg` : '0 kg / 25 kg'}</div>
            <div className="rx-grid" data-drop="second">{inv?.protected.map((it, i) => slot(it, 'second', i))}</div>
          </div>
          <div className="rx-fast">
            {[1, 2, 3, 4, 5, 6, 7].map(i => {
              const it = fastItem(i)
              return (
                <div key={i} className="rx-slot" data-drop={`fast:${i}`}>
                  {it && (
                    <div className={`rx-item ${isDragged(it, 'fast', i) ? 'dragging' : ''}`}
                      onMouseDown={e => { if (e.button === 0) startDrag(e, it, 'fast', i) }}>
                      <ItemImage name={it.name} />
                    </div>
                  )}
                  <div className="rx-item-name">{t('Slot')} {i}</div>
                </div>
              )
            })}
          </div>
        </div>
      ) : page === 'mercado' ? (
        <MarketPage view={view} />
      ) : page === 'crew' ? (
        <CrewPage crew={view.crew} />
      ) : (
        <ProfilePage profile={view.profile} />
      )}

      {dragging && (
        <div ref={ghostRef} className="rx-ghost" style={{ left: mouse.current.x / z, top: mouse.current.y / z }}>
          <ItemImage name={dragging.item.name} />
        </div>
      )}
    </div>
  )
}

// ------------------------------------------------------------------ mercado

function MarketPage({ view }: { view: RuinView }) {
  const [mine, setMine] = useState(false)
  const [search, setSearch] = useState('')
  const [sell, setSell] = useState<RuinItem | null>(null)
  const [qty, setQty] = useState(1)
  const [price, setPrice] = useState(1)
  const { market, offers, myOffers, inv } = view

  // Lista nova do servidor (UpdateMercadoItems): esconde a criação da oferta, como na LATINOS.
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
                      <td>{points(o.price)}</td>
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
              {inv?.inventory.map(it => (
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
                        <td>{o.label}</td><td>{t(o.type)}</td><td>{points(o.price)}</td><td>{o.sold ? t('Sim') : t('Não')}</td>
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

/** Aba Crew: sem crew, criar uma ou aceitar um convite; o líder e os sub-líderes convidam e expulsam (quem tem cargo
 *  abaixo do seu); o líder muda os cargos e passa a liderança. */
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
  const inCrew = role >= 0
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
                              {lead && p.role === 0 && <a onClick={() => act('ruin:crew:rank', { pid: p.pid, role: 1 })}><SwapIcon /> {t('Passar a Sub-Líder')}</a>}
                              {lead && p.role === 1 && <a onClick={() => act('ruin:crew:rank', { pid: p.pid, role: 0 })}><SwapIcon /> {t('Passar a Membro')}</a>}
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
    ['Points', profile ? points(profile.points) : '0'],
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

// ------------------------------------------------------------------ lojas (NPC das armas e dos carros)

function ShopCard({ item, sell }: { item: ShopItem; sell: boolean }) {
  const max = sell ? Math.max(1, item.count ?? 1) : 10
  const [qty, setQty] = useState(sell ? max : 1)
  const set = (n: number) => setQty(Math.max(1, Math.min(max, Math.floor(n) || 1)))
  return (
    <div className="rx-card">
      <img className="rx-card-img" src={itemImage(item.name)} onError={onImageError} alt="" draggable={false} />
      <div className="rx-card-name">{item.label}</div>
      <div className="rx-card-price">{points(item.price)} Points</div>
      <div className="rx-card-controls">
        <button className="rx-card-ctl" onClick={() => set(qty - 1)}>-</button>
        <input type="number" min={1} max={max} value={qty} onChange={e => set(Number(e.target.value))} />
        <button className="rx-card-ctl" onClick={() => set(qty + 1)}>+</button>
      </div>
      <button className="rx-card-buy" onClick={() => call(sell ? 'ruin:shop:sell' : 'ruin:shop:buy', { item: item.name, count: qty })}>
        {sell ? t('Vender') : t('Comprar')}
      </button>
    </div>
  )
}

function ShopScreen({ view, shop }: { view: RuinView; shop: Shop }) {
  const [tab, setTab] = useState<'comprar' | 'vender'>('comprar')
  const open = (p: 'comprar' | 'vender') => {
    setTab(p)
    if (p === 'vender') call('ruin:shop:sellList', { type: shop.type })
  }
  const list = tab === 'comprar' ? shop.items : shop.sell ?? []
  return (
    <div className="rx" onContextMenu={e => e.preventDefault()}>
      <SideBar links={view.state?.links ?? {}}>
        <SideButton active={tab === 'comprar'} onClick={() => open('comprar')}>{t('Comprar')}</SideButton>
        <SideButton active={tab === 'vender'} onClick={() => open('vender')}>{t('Vender')}</SideButton>
      </SideBar>
      <div className="rx-shop">
        <div className="rx-shop-scroll">
          {list.map(it => <ShopCard key={`${tab}-${it.name}-${it.count ?? 0}`} item={it} sell={tab === 'vender'} />)}
          {tab === 'vender' && shop.sell && !shop.sell.length && <div className="rx-empty">{t('Não tens nada desta loja para vender.')}</div>}
        </div>
      </div>
    </div>
  )
}

// ------------------------------------------------------------------ teleporte (NPC das viagens)

// Limites do mapa do GTA (coordenadas do mundo) para pôr os pontos no sítio certo enquanto o mapa desenhado não chega
// do Lua. O mapa fica deitado, com o norte para a esquerda, como o do teleporte da LATINOS (Paleto à esquerda, a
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
function SquadPanel({ view }: { view: RuinView }) {
  const info = view.squadInfo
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

  return (
    <div className="rx-sq" onContextMenu={e => e.preventDefault()}>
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
                <thead><tr><th>ID</th><th>{t('Nome')}</th><th>{t('Zona')}</th><th>Points</th></tr></thead>
                <tbody>
                  {list.map(p => (
                    <tr key={p.pid} className={`rx-row ${sel === p.pid ? 'selected' : ''}`} onClick={() => { setSel(p.pid); setStatus(null) }}>
                      <td>#{p.pid}</td>
                      <td>{p.name}{p.dead && <span className="rx-staff-flag dead">{t('morto')}</span>}{p.hidden && <span className="rx-staff-flag">{t('escondido')}</span>}</td>
                      <td>{t(p.zone)}</td>
                      <td>{points(p.points)}</td>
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
                  <span>{t(selected.zone)} · {points(selected.points)} Points{selected.dead ? ` · ${t('morto')}` : ''}</span>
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
                  <span>Points</span>
                  <input type="number" min={1} value={amount} onChange={e => setAmount(Math.max(1, Math.floor(Number(e.target.value)) || 1))} />
                  <button className="ok" onClick={() => act('points', { value: amount })}>{t('Dar')}</button>
                  <button className="danger" onClick={() => act('points', { value: -amount })}>{t('Tirar')}</button>
                </div>
                <div className="rx-staff-field">
                  <span>{t('Item')}</span>
                  <select value={item} onChange={e => setItem(e.target.value)}>
                    {items.map(i => <option key={i.name} value={i.name}>{i.label} ({t(i.type === 'weapon' ? 'arma' : 'carro')})</option>)}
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
                    {([['Inventário', inspected.inventory], ['Contentor protegido', inspected.protected], ['Stash', inspected.stash]] as [string, RuinItem[]][]).map(([title, rows]) => (
                      <div key={title}>
                        <h4>{t(title)}</h4>
                        {rows.length ? rows.map(r => <div key={r.name} className="rx-staff-invrow"><ItemImage name={r.name} /><span>{r.label}</span><b>{r.count}x</b></div>)
                          : <div className="rx-muted">-</div>}
                      </div>
                    ))}
                    <div className="rx-staff-kd">Kills {inspected.kills} · Deaths {inspected.deaths}</div>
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

/** Emblema do Clutch (o "C" com a mira do logo.svg). */
function ClutchMark() {
  return (
    <svg viewBox="0 0 64 64" width={40} height={40}>
      <path d="M48.85 17.86 A22 22 0 1 0 48.85 46.14" fill="none" stroke="#ece8e1" strokeWidth={7} />
      <path d="M62 32 H44" stroke="#ff4f5e" strokeWidth={4} />
      <path d="M32 25 L39 32 L32 39 L25 32 Z" fill="#ff4f5e" />
    </svg>
  )
}

const svg = { width: 16, height: 16, viewBox: '0 0 24 24', fill: 'none', stroke: 'currentColor', strokeWidth: 2, strokeLinecap: 'round' as const, strokeLinejoin: 'round' as const }
function HeartIcon() { return <svg {...svg} fill="currentColor" stroke="none"><path d="M12 21s-7.5-4.6-9.6-9.2C.9 8.4 2.9 4.5 6.6 4.5c2.1 0 3.5 1.1 4.4 2.5.9-1.4 2.3-2.5 4.4-2.5 3.7 0 5.7 3.9 4.2 7.3C19.5 16.4 12 21 12 21z" /></svg> }
function ShieldIcon() { return <svg {...svg} fill="currentColor" stroke="none"><path d="M12 2 4 5v6c0 5.2 3.4 9.9 8 11 4.6-1.1 8-5.8 8-11V5l-8-3z" /></svg> }
function ChatIcon() { return <svg {...svg} width={26} height={26}><path d="M21 12a8 8 0 0 1-11.6 7.1L4 20l1-4.6A8 8 0 1 1 21 12z" /><path d="M9 11h.01M12 11h.01M15 11h.01" /></svg> }
function CartIcon() { return <svg {...svg} width={24} height={24}><path d="M3 4h2l2.4 11.2a1 1 0 0 0 1 .8h8.9a1 1 0 0 0 1-.8L20 8H6" /><circle cx="9" cy="20" r="1.4" /><circle cx="17" cy="20" r="1.4" /></svg> }
function UsersIcon() { return <svg {...svg} width={30} height={30}><circle cx="9" cy="8" r="3.5" /><path d="M2.5 20c.6-3.6 3.3-5.5 6.5-5.5s5.9 1.9 6.5 5.5" /><path d="M16 4.6a3.5 3.5 0 0 1 0 6.8M18.5 14.8c1.7.8 2.8 2.5 3.1 5.2" /></svg> }
function UserIcon() { return <svg {...svg}><circle cx="12" cy="8" r="4" /><path d="M4 21c.8-4.2 4-6.5 8-6.5s7.2 2.3 8 6.5" /></svg> }
function UserPlusIcon() { return <svg {...svg}><circle cx="10" cy="8" r="4" /><path d="M2.5 21c.8-4.2 3.8-6.5 7.5-6.5 1.4 0 2.7.3 3.8.9M19 14v6M16 17h6" /></svg> }
function SwapIcon() { return <svg {...svg}><path d="M4 8h14l-3-3M20 16H6l3 3" /></svg> }
function CrownIcon() { return <svg {...svg} width={14} height={14} fill="currentColor" stroke="none"><path d="M3 7l4.5 4L12 4l4.5 7L21 7l-2 12H5L3 7z" /></svg> }
function PinIcon() { return <svg {...svg}><path d="M12 22s7-6.1 7-12a7 7 0 1 0-14 0c0 5.9 7 12 7 12z" /><circle cx="12" cy="10" r="2.5" /></svg> }
