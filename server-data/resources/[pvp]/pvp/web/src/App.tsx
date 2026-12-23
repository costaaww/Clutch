import { setLanguage, t } from './i18n'
import { useCallback, useEffect, useRef, useState } from 'react'
import { GameHud } from './components/GameHud'
import { InviteModal } from './components/InviteModal'
import { InviteStack } from './components/InviteStack'
import { FfaHud } from './components/FfaHud'
import { NamePrompt } from './components/NamePrompt'
import { Nameplates } from './components/Nameplates'
import { ResultScreen } from './components/ResultScreen'
import { DropScreen } from './components/DropScreen'
import { Toasts } from './components/Toasts'
import { WarningBanner, type Warning } from './components/WarningBanner'
import { TopBar } from './components/TopBar'
import { VetoScreen } from './components/VetoScreen'
import { MatchFound } from './components/MatchFound'
import { ErrorBoundary } from './components/ErrorBoundary'
import { RuinHud, RuinPanel, useRuin } from './components/Ruin'
import { fetchNui, isBrowser, useNuiEvent } from './hooks/useNui'
import { KillName } from './components/KillName'
import { KillX } from './components/KillX'
import { useToasts } from './hooks/useToasts'
import { setBinds } from './binds'
import { loadMock, mockRun, MOCK_MAPS } from './mock'
import { MapManager, type MapManagerState } from './components/MapManager'
import { FfaSpawnManager, type FfaSpawnState } from './components/FfaSpawnManager'
import { processClothingPhoto } from './clothingPhoto'
import { shrinkScreen } from './screenShrink'
import { screenRtc } from './screenStream'
import { PlayPage } from './pages/PlayPage'
import { LoadoutPage } from './pages/LoadoutPage'
import { PassPage } from './pages/PassPage'
import { FriendsPanel } from './components/FriendsPanel'
import { RankingPage } from './pages/RankingPage'
import { WardrobePage, type WardrobeView } from './pages/WardrobePage'
import { ShopPage } from './pages/ShopPage'
import { CoinsModal } from './components/CoinsModal'
import { VipOffer } from './components/VipOffer'
import { goBack } from './back'
import { SettingsPage } from './pages/SettingsPage'
import { InventoryPage } from './pages/InventoryPage'
import { TournamentPage } from './pages/TournamentPage'
import { AdminPage, AdminSpectate, type AdminSpectateHud, type SpectateView } from './pages/AdminPage'

/** npm run dev com ?ruina no endereço: em vez do lobby de exemplo, abre os ecrãs da Ruína com dados de exemplo. */
const RUIN_PREVIEW = import.meta.env.DEV && isBrowser && new URLSearchParams(window.location.search).has('ruina')

/** Armas e consumíveis que o jogador observado publica (statebag pvpHud). */
interface SpectateLoadout { primary?: string; pistol?: string; items?: Record<string, number> }

/** Estado da partida com as armas e os consumíveis do jogador observado no lugar dos meus (só para o HUD). */
function withLoadout(game: GameState, l: SpectateLoadout): GameState {
  return {
    ...game,
    economy: { ...game.economy, primary: l.primary, pistol: l.pistol ?? '', canBuy: false },
    items: game.items.map(i => ({ ...i, count: l.items?.[i.id] ?? 0 })),
  }
}
import type { CombatReport, ChatMessage, Counts, GameResult, GameState, MatchDrop, FillRequest, Invite, KillFeed, LobbyOpen, Match, Nameplate, Party, Result, Tab, Vitals, WeaponSlot } from './types'

// Separadores onde a cena 3D fica visível (os outros cobrem o ecrã com um painel).
const SCENE_TABS: Tab[] = ['play', 'wardrobe']

// Tempos relativos do Lua → instantes absolutos do relógio da NUI.
const withQueueStart = (party: Party): Party =>
  party.queue ? { ...party, queue: { ...party.queue, startedAt: Date.now() - party.queue.elapsed * 1000 } } : party
const withDeadline = (match: Match): Match => ({ ...match, deadline: Date.now() + match.timeLeft * 1000 })

export default function App() {
  const [visible, setVisible] = useState(false)
  const [tab, setTab] = useState<Tab>('play')
  const [lobby, setLobby] = useState<LobbyOpen | null>(null)
  const [party, setParty] = useState<Party | null>(null)
  const [plates, setPlates] = useState<Nameplate[]>([])
  const [focused, setFocused] = useState<number | null>(null)
  const [wardrobeView, setWardrobeView] = useState<WardrobeView>('scene')
  const [invites, setInvites] = useState<Invite[]>([])
  const [fill, setFill] = useState<FillRequest | null>(null)
  const [ffa, setFfa] = useState(false)
  const [inviteOpen, setInviteOpen] = useState(false)
  const [friendsOpen, setFriendsOpen] = useState(false)
  const [counts, setCounts] = useState<Counts>({})
  const [coinsOpen, setCoinsOpen] = useState(false)
  // Oferta do Acesso All: abre sempre que se clica na Loja. shopVip = a Loja abre na aba VIPs.
  const [vipOffer, setVipOffer] = useState(0)
  const [shopVip, setShopVip] = useState(false)
  const [match, setMatch] = useState<Match | null>(null)
  const [game, setGame] = useState<GameState | null>(null)
  const [kills, setKills] = useState<KillFeed[]>([])
  const [scoreboard, setScoreboard] = useState(false)
  const [outside, setOutside] = useState(false)
  const [result, setResult] = useState<GameResult | null>(null)
  const [drops, setDrops] = useState<MatchDrop[] | null>(null) // drops da partida: aparecem depois do ecrã final
  const killKey = useRef(0)
  const [messages, setMessages] = useState<ChatMessage[]>([])
  const { toasts, push } = useToasts()
  const ruin = useRuin() // modo Ruína (só staff): HUD e mochila quando o lobby está fechado

  useNuiEvent<GameState>('game:state', data => {
    setGame({ ...data, deadline: Date.now() + data.timeLeft * 1000 })
    // O relatório da ronda que acabou fica no fim da ronda e durante a compra seguinte; sai quando a ronda nova começa.
    if (data.phase === 'live' && lastPhase.current !== 'live') setCombat(null)
    lastPhase.current = data.phase
  })
  // Relatório de combate: ao morrer fica até à ronda seguinte; no fim da ronda (vivo) mostra-se uns segundos.
  const [combat, setCombat] = useState<CombatReport | null>(null)
  const lastPhase = useRef<string | null>(null)
  useNuiEvent<CombatReport>('game:combat', data => setCombat(data || null))
  useNuiEvent<Omit<KillFeed, 'key'>>('game:kill', data => {
    const key = ++killKey.current
    setKills(list => [...list.slice(-4), { ...data, key }])
    setTimeout(() => setKills(list => list.filter(k => k.key !== key)), 6000)
  })
  useNuiEvent<boolean>('game:scoreboard', setScoreboard)
  useNuiEvent<boolean>('game:zone', setOutside)
  const [slot, setSlot] = useState<WeaponSlot | null>(null)
  const [vitals, setVitals] = useState<Vitals>({ hp: 100, armour: 0 })
  useNuiEvent<Vitals>('game:vitals', setVitals)
  useNuiEvent<WeaponSlot | false>('game:slot', data => setSlot(data || null))
  const [buyOpen, setBuyOpen] = useState(false)
  useNuiEvent<boolean>('game:buy', setBuyOpen)
  const [spectating, setSpectating] = useState<string | null>(null)
  useNuiEvent<{ name: string } | false>('game:spectate', data => {
    setSpectating(data ? data.name : null)
    if (!data) setSpecLoadout(null)
  })
  // Armas e consumíveis do jogador observado (o HUD mostra os dele, não os meus).
  const [specLoadout, setSpecLoadout] = useState<SpectateLoadout | null>(null)
  // Vida e colete dos colegas ([server id] = { hp, armour }) para o painel do canto superior esquerdo.
  const [mates, setMates] = useState<Record<string, { hp: number; armour: number }>>({})
  useNuiEvent<Record<string, { hp: number; armour: number }>>('game:mates', data => setMates(data || {}))
  useNuiEvent<SpectateLoadout | false>('game:spectateHud', data => setSpecLoadout(data || null))
  // Aviso "Zona a fechar" (o client manda quando uma fase da tempestade começa a encolher); some ao fim de 4 s.
  const [closing, setClosing] = useState(0)
  // Aviso da staff a todos: fica 12 s no ecrã (um novo substitui o anterior e reinicia o tempo).
  const [warning, setWarning] = useState<Warning | null>(null)
  useNuiEvent<{ text: string }>('warning', d => { if (d && typeof d.text === 'string' && d.text) setWarning({ text: d.text, key: Date.now() }) })
  useEffect(() => {
    if (!warning) return
    const id = setTimeout(() => setWarning(null), 12000)
    return () => clearTimeout(id)
  }, [warning])
  useNuiEvent('game:stormClosing', () => setClosing(Date.now()))
  useNuiEvent('game:end', () => {
    setGame(null)
    setKills([])
    setScoreboard(false)
    setOutside(false)
    setSlot(null)
    setVitals({ hp: 100, armour: 0 })
    setSpectating(null)
    setSpecLoadout(null)
    setMates({})
    setClosing(0)
    setCombat(null)
    setBuyOpen(false)
  })
  useNuiEvent<GameResult>('game:result', setResult)
  useNuiEvent<MatchDrop[]>('game:drops', d => { if (Array.isArray(d) && d.length) setDrops(d) }) // /pvpdrop (admin)
  useNuiEvent('clothing:photo', processClothingPhoto) // /pvpfotos (admin)
  useNuiEvent('screens:shrink', shrinkScreen) // painel da staff (client/screens.lua)
  useNuiEvent('screens:rtc', screenRtc) // ecrã ao vivo por vídeo (WebRTC) para o painel de administração
  const [mapsState, setMapsState] = useState<MapManagerState | null>(null) // gestor de mapas (/pvpmapas)
  useNuiEvent<MapManagerState | null>('maps:open', data => setMapsState(data && Array.isArray(data.maps) ? data : (isBrowser ? (MOCK_MAPS as MapManagerState) : null)))
  useNuiEvent('maps:close', () => setMapsState(null))
  const closeMaps = useCallback(() => { setMapsState(null); fetchNui('maps:close') }, [])
  const [ffaSpawns, setFfaSpawns] = useState<FfaSpawnState | null>(null) // spawns do FFA (/pvpffa)
  useNuiEvent<FfaSpawnState | null>('ffaspawns:open', data => setFfaSpawns(data && Array.isArray(data.spawns) ? data : null))
  useNuiEvent('ffaspawns:close', () => setFfaSpawns(null))
  const closeFfaSpawns = useCallback(() => { setFfaSpawns(null); fetchNui('ffaspawns:close') }, [])
  const [adminView, setAdminView] = useState<SpectateView | null>(null)
  useNuiEvent<SpectateView | false>('admin:spectate', data => setAdminView(data || null))
  const [adminHud, setAdminHud] = useState<AdminSpectateHud | null>(null)
  useNuiEvent<AdminSpectateHud | false>('admin:spectateHud', data => setAdminHud(data || null))
  useNuiEvent<{ admin: boolean; staff: boolean }>('lobby:admin', ({ admin, staff }) => {
    setLobby(l => (l ? { ...l, admin: admin || undefined, staff: staff || undefined } : l))
    if (!staff && !admin) setTab(t => (t === 'admin' ? 'play' : t))
  })

  useNuiEvent<LobbyOpen>('lobby:open', data => {
    setLanguage(data.settings?.language, data.lang)
    setBinds(data.keyBinds, data.settings?.keys)
    setLobby(data)
    setParty(withQueueStart(data.party))
    setCounts(data.counts ?? {})
    setMatch(data.match ? withDeadline(data.match) : null)
    setTab('play')
    setFocused(null)
    setVisible(true)
  })
  useNuiEvent('lobby:close', () => {
    setVisible(false)
    setInviteOpen(false)
    setFriendsOpen(false)
    setFocused(null)
  })
  useNuiEvent<Party>('party:update', data => {
    setParty(p => {
      if (p && p.id !== data.id) setMessages([]) // grupo novo: chat novo
      return withQueueStart(data)
    })
  })
  useNuiEvent<Omit<ChatMessage, 'key'>>('party:chat', data => {
    const key = ++killKey.current
    setMessages(list => [...list.slice(-49), { ...data, key }])
  })
  useNuiEvent<number>('profile:coins', coins => setLobby(l => (l ? { ...l, profile: { ...l.profile, coins } } : l)))
  useNuiEvent<Counts>('mm:counts', data => setCounts(data ?? {}))
  useNuiEvent<Match>('match:update', data => {
    setMatch(withDeadline(data))
    setInviteOpen(false)
    setFriendsOpen(false)
  })
  useNuiEvent('match:ended', () => setMatch(null))
  useNuiEvent<Nameplate[]>('lobby:nameplates', data => setPlates(Array.isArray(data) ? data : []))
  useNuiEvent<Omit<Invite, 'expiresAt'>>('party:invited', data =>
    setInvites(list => [...list.filter(i => i.partyId !== data.partyId), { ...data, expiresAt: Date.now() + data.expiresIn * 1000 }]),
  )
  useNuiEvent<{ type: 'info' | 'success' | 'error'; text: string }>('notify', data => push(data.type, data.text))
  useNuiEvent<Omit<FillRequest, 'expiresAt'>>('mm:fill', data => setFill({ ...data, expiresAt: Date.now() + data.expiresIn * 1000 }))
  useNuiEvent('mm:fillClear', () => setFill(null))
  useNuiEvent('ffa:start', () => setFfa(true))
  useNuiEvent('ffa:stop', () => setFfa(false))

  useEffect(() => {
    fetchNui('ui:ready')
    if (RUIN_PREVIEW) import('./components/RuinPreview').then(m => m.startRuinPreview())
    else if (isBrowser) loadMock()
    // No lobby o jogo também recebe o teclado (Alt+Enter); a escrever num campo, deixa de receber.
    const typing = (e: FocusEvent) => {
      const el = e.target as HTMLElement | null
      fetchNui('ui:typing', { typing: e.type === 'focusin' && !!el?.matches('input, textarea, [contenteditable]') })
    }
    document.addEventListener('focusin', typing)
    document.addEventListener('focusout', typing)
    return () => {
      document.removeEventListener('focusin', typing)
      document.removeEventListener('focusout', typing)
    }
  }, [])

  // Pedido para completar outra partida: some quando expira.
  useEffect(() => {
    if (!fill) return
    const t = setTimeout(() => setFill(null), Math.max(0, fill.expiresAt - Date.now()))
    return () => clearTimeout(t)
  }, [fill])

  // Remove convites expirados.
  useEffect(() => {
    if (!invites.length) return
    const t = setInterval(() => setInvites(list => list.filter(i => i.expiresAt > Date.now())), 1000)
    return () => clearInterval(t)
  }, [invites.length])

  const focus = useCallback((id: number | null) => {
    const next = id === focused ? null : id
    setFocused(next)
    fetchNui('lobby:focus', { id: next })
  }, [focused])

  // Sair de um separador com cena: volta a câmara ao grupo.
  useEffect(() => {
    if (!SCENE_TABS.includes(tab) && focused !== null) focus(null)
  }, [tab, focused, focus])

  useEffect(() => {
    if (!visible) return
    const onKey = (e: KeyboardEvent) => {
      if (e.key !== 'Escape' || match) return
      if (vipOffer) setVipOffer(0)
      else if (result) setResult(null)
      else if (inviteOpen) setInviteOpen(false)
      else if (friendsOpen) setFriendsOpen(false)
      else if (focused !== null) focus(null) // o lobby em si não se fecha: só sai quando a partida começa
      else if (coinsOpen) setCoinsOpen(false)
      else if (!(e.target instanceof HTMLInputElement || e.target instanceof HTMLTextAreaElement) && goBack()) return // fecha a pré-visualização aberta
      // Nas outras abas, ESC volta a Jogar (não enquanto se escreve nem no editor do Vestuário).
      else if (tab !== 'play' && wardrobeView !== 'editor' && !(e.target instanceof HTMLInputElement || e.target instanceof HTMLTextAreaElement)) setTab('play')
    }
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  }, [visible, inviteOpen, friendsOpen, coinsOpen, focused, focus, match, result, tab, wardrobeView, vipOffer])

  /** Chama uma ação no servidor (via Lua) e mostra o erro/mensagem devolvidos. */
  const run = useCallback(async (event: string, data: object = {}) => {
    const res = await fetchNui<Result>(event, data, isBrowser ? mockRun(event, data as Record<string, unknown>) : undefined)
    if (!res?.ok) push('error', res?.error ?? t('Erro desconhecido.'))
    else if (res.message) push('success', res.message)
    return res ?? { ok: false }
  }, [push])

  const respond = (invite: Invite, accept: boolean) => {
    setInvites(list => list.filter(i => i !== invite))
    run('party:respond', { partyId: invite.partyId, accept })
  }
  const respondFill = (accept: boolean) => {
    setFill(null)
    run('mm:fillRespond', { accept })
  }

  if (!visible || !lobby || !party) {
    // Fora do lobby as notificações do servidor também aparecem (por cima do HUD).
    return (
      <>
        {ruin.state && !game && !adminView && <RuinHud view={ruin} />}
        {ffa && !game && !adminView && <FfaHud party={party} modes={lobby?.modes ?? []} match={match} fill={fill} smartAfter={lobby?.smartAfter ?? 45} />}
        {ruin.state && ruin.screen && <RuinPanel view={ruin} />}
        {adminView ? <AdminSpectate view={adminView} hud={adminHud} kills={kills} closing={closing} />
          : game && <GameHud game={spectating && specLoadout ? withLoadout(game, specLoadout) : game} kills={kills} scoreboard={scoreboard} outside={outside} spectating={spectating} mates={mates} closing={closing} combat={combat} buyOpen={buyOpen} slot={slot} vitals={vitals} run={run} />}
        {mapsState && <MapManager initial={mapsState} onClose={closeMaps} notify={push} />}
        {ffaSpawns && <FfaSpawnManager initial={ffaSpawns} onClose={closeFfaSpawns} notify={push} />}
        <WarningBanner warning={warning} onClose={() => setWarning(null)} />
        <KillX />
        <KillName />
        <Toasts toasts={toasts} />
      </>
    )
  }
  // No editor a cena 3D continua visível (o boneco), mas com o fundo dos menus por cima e sem nomes.
  // Vestuário e Loja (experimentar roupa): boneco sobre o fundo dos menus.
  const editorView = (tab === 'wardrobe' || tab === 'shop' || tab === 'inventory') && wardrobeView === 'editor'
  const sceneVisible = (SCENE_TABS.includes(tab) && !(tab === 'wardrobe' && wardrobeView === 'covered')) || editorView

  return (
    <div className={`lobby ${sceneVisible ? 'scene' : 'covered'} ${editorView ? 'editor-view' : ''} tab-${tab}`}>
      <div className="vignette" />
      {!sceneVisible && <div className="watermark" aria-hidden="true"><img src="./logo.webp" alt="" /></div>}
      <TopBar tab={tab} onTab={id => { setShopVip(false); setTab(id); if (id === 'shop') setVipOffer(Date.now()) }} profile={lobby.profile} friendsOpen={friendsOpen} onFriends={() => setFriendsOpen(v => !v)} admin={lobby.admin || lobby.staff}
        avatar={party.members.find(m => m.id === lobby.selfId)?.avatar} onCoins={() => setCoinsOpen(true)} navStyle={lobby.navStyle} />

      {sceneVisible && !editorView && (
        <Nameplates plates={plates} party={party} selfId={lobby.selfId} focused={focused} onFocus={focus} />
      )}

      <main className="page" key={tab}>
        <ErrorBoundary>
        {tab === 'play' && (
          <PlayPage modes={lobby.modes} party={party} counts={counts} selfId={lobby.selfId} messages={messages} onInvite={() => setInviteOpen(true)} run={run} staff={!!(lobby.admin || lobby.staff)} />
        )}
        {tab === 'loadout' && <LoadoutPage run={run} />}
        {tab === 'pass' && (
          <PassPage run={run} sections={Array.isArray(lobby.wardrobe) ? lobby.wardrobe : []}
            skin={party.members.find(m => m.id === lobby.selfId)?.skin ?? {}} onView={setWardrobeView} />
        )}
        {tab === 'wardrobe' && (
          <WardrobePage
            sections={Array.isArray(lobby.wardrobe) ? lobby.wardrobe : []}
            skin={party.members.find(m => m.id === lobby.selfId)?.skin ?? {}}
            run={run}
            onView={setWardrobeView}
            admin={lobby.admin}
          />
        )}
        {tab === 'inventory' && (
          <InventoryPage
            coins={lobby.profile.coins}
            run={run}
            sections={Array.isArray(lobby.wardrobe) ? lobby.wardrobe : []}
            skin={party.members.find(m => m.id === lobby.selfId)?.skin ?? {}}
            onView={setWardrobeView}
            onCoins={coins => setLobby(l => (l ? { ...l, profile: { ...l.profile, coins } } : l))}
            onSettings={settings => setLobby(l => (l ? { ...l, settings } : l))}
          />
        )}
        {tab === 'shop' && (
          <ShopPage
            key={shopVip ? 'vip' : 'base'}
            startTab={shopVip ? 'vip' : undefined}
            coins={lobby.profile.coins}
            run={run}
            sections={Array.isArray(lobby.wardrobe) ? lobby.wardrobe : []}
            skin={party.members.find(m => m.id === lobby.selfId)?.skin ?? {}}
            onView={setWardrobeView}
            onCoins={coins => setLobby(l => (l ? { ...l, profile: { ...l.profile, coins } } : l))}
          />
        )}
        {tab === 'settings' && (
          <SettingsPage
            initial={lobby.settings}
            weathers={Array.isArray(lobby.weathers) ? lobby.weathers : []}
            hours={Array.isArray(lobby.hours) ? lobby.hours : []}
            languages={lobby.languages}
            keyOptions={lobby.keyOptions ?? {}}
            run={run}
            onSaved={settings => {
              setLanguage(settings.language)
              setBinds(lobby.keyBinds, settings.keys)
              setLobby(l => (l ? { ...l, settings } : l))
            }}
          />
        )}
        {tab === 'admin' && (lobby.admin || lobby.staff) && <AdminPage run={run} full={!!lobby.admin} />}
        {tab === 'ranking' && <RankingPage profile={lobby.profile} ranks={lobby.ranks} run={run} />}
        {tab === 'tournament' && <TournamentPage run={run} />}
        </ErrorBoundary>
      </main>

      {coinsOpen && <CoinsModal packages={Array.isArray(lobby.coinPackages) ? lobby.coinPackages : []} onClose={() => setCoinsOpen(false)} run={run}
        onCoins={coins => setLobby(l => (l ? { ...l, profile: { ...l.profile, coins } } : l))} />}
      {vipOffer > 0 && tab === 'shop' && !match && (
        <VipOffer key={vipOffer} coins={lobby.profile.coins} run={run} onClose={() => setVipOffer(0)}
          onCoins={coins => setLobby(l => (l ? { ...l, profile: { ...l.profile, coins } } : l))}
          onBuyCoins={() => setCoinsOpen(true)} onShop={() => { setShopVip(true); setTab('shop') }} />
      )}
      {inviteOpen && <InviteModal onClose={() => setInviteOpen(false)} run={run} />}
      {friendsOpen && <FriendsPanel run={run} onClose={() => setFriendsOpen(false)} />}
      {result && <ResultScreen result={result} selfId={lobby.selfId} ranks={lobby.ranks} reasons={Array.isArray(lobby.reportReasons) ? lobby.reportReasons : []} run={run} onClose={() => setResult(null)} />}
      {!result && drops && <DropScreen drops={drops} onClose={() => setDrops(null)} />}
      {match && (match.phase === 'accept' && !match.watching
        ? <MatchFound match={match} modes={lobby.modes} run={run} />
        : <VetoScreen match={match} modes={lobby.modes} selfId={lobby.selfId} run={run} />)}
      <InviteStack invites={invites} onRespond={respond} fill={match ? null : fill} onFill={respondFill} />
      {lobby.profile.needsName && (
        <NamePrompt profileId={lobby.profile.id} onDone={profile => setLobby(l => (l ? { ...l, profile: { ...l.profile, ...profile, needsName: false } } : l))} />
      )}
      {tab !== 'play' && !editorView && (
        <button className="esc-hint" onClick={() => { if (!goBack()) setTab('play') }}><kbd>ESC</kbd> {t('Voltar')}</button>
      )}
      {mapsState && <MapManager initial={mapsState} onClose={closeMaps} notify={push} />}
        {ffaSpawns && <FfaSpawnManager initial={ffaSpawns} onClose={closeFfaSpawns} notify={push} />}
      <WarningBanner warning={warning} onClose={() => setWarning(null)} />
      <Toasts toasts={toasts} />
    </div>
  )
}
