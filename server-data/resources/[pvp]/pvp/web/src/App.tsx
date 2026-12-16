import { setLanguage, t } from './i18n'
import { useCallback, useEffect, useRef, useState } from 'react'
import { GameHud } from './components/GameHud'
import { InviteModal } from './components/InviteModal'
import { InviteStack } from './components/InviteStack'
import { NamePrompt } from './components/NamePrompt'
import { Nameplates } from './components/Nameplates'
import { ResultScreen } from './components/ResultScreen'
import { Toasts } from './components/Toasts'
import { TopBar } from './components/TopBar'
import { VetoScreen } from './components/VetoScreen'
import { fetchNui, isBrowser, useNuiEvent } from './hooks/useNui'
import { useToasts } from './hooks/useToasts'
import { loadMock, mockRun } from './mock'
import { processClothingPhoto } from './clothingPhoto'
import { PlayPage } from './pages/PlayPage'
import { LoadoutPage } from './pages/LoadoutPage'
import { PassPage } from './pages/PassPage'
import { FriendsPanel } from './components/FriendsPanel'
import { RankingPage } from './pages/RankingPage'
import { WardrobePage, type WardrobeView } from './pages/WardrobePage'
import { ShopPage } from './pages/ShopPage'
import { SettingsPage } from './pages/SettingsPage'
import { AdminPage, AdminSpectate, type SpectateView } from './pages/AdminPage'
import type { ChatMessage, Counts, GameResult, GameState, Invite, KillFeed, LobbyOpen, Match, Nameplate, Party, Result, Tab, Vitals, WeaponSlot } from './types'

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
  const [inviteOpen, setInviteOpen] = useState(false)
  const [friendsOpen, setFriendsOpen] = useState(false)
  const [counts, setCounts] = useState<Counts>({})
  const [match, setMatch] = useState<Match | null>(null)
  const [game, setGame] = useState<GameState | null>(null)
  const [kills, setKills] = useState<KillFeed[]>([])
  const [scoreboard, setScoreboard] = useState(false)
  const [outside, setOutside] = useState(false)
  const [result, setResult] = useState<GameResult | null>(null)
  const killKey = useRef(0)
  const [messages, setMessages] = useState<ChatMessage[]>([])
  const { toasts, push } = useToasts()

  useNuiEvent<GameState>('game:state', data => setGame({ ...data, deadline: Date.now() + data.timeLeft * 1000 }))
  useNuiEvent<Omit<KillFeed, 'key'>>('game:kill', data => {
    const key = ++killKey.current
    setKills(list => [...list.slice(-4), { ...data, key }])
    setTimeout(() => setKills(list => list.filter(k => k.key !== key)), 6000)
  })
  const [hit, setHit] = useState<{ key: number; kill: boolean } | null>(null)
  useNuiEvent<boolean>('game:hit', kill => {
    const key = ++killKey.current
    setHit({ key, kill })
    setTimeout(() => setHit(h => (h?.key === key ? null : h)), kill ? 450 : 200)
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
  useNuiEvent<{ name: string } | false>('game:spectate', data => setSpectating(data ? data.name : null))
  useNuiEvent('game:end', () => {
    setGame(null)
    setKills([])
    setScoreboard(false)
    setOutside(false)
    setSlot(null)
    setVitals({ hp: 100, armour: 0 })
    setSpectating(null)
    setBuyOpen(false)
  })
  useNuiEvent<GameResult>('game:result', setResult)
  useNuiEvent('clothing:photo', processClothingPhoto) // /pvpfotos (admin)
  const [adminView, setAdminView] = useState<SpectateView | null>(null)
  useNuiEvent<SpectateView | false>('admin:spectate', data => setAdminView(data || null))

  useNuiEvent<LobbyOpen>('lobby:open', data => {
    setLanguage(data.settings?.language, data.lang)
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

  useEffect(() => {
    fetchNui('ui:ready')
    if (isBrowser) loadMock()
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
      if (result) setResult(null)
      else if (inviteOpen) setInviteOpen(false)
      else if (friendsOpen) setFriendsOpen(false)
      else if (focused !== null) focus(null) // o lobby em si não se fecha: só sai quando a partida começa
      // Nas outras abas, ESC volta a Jogar (não enquanto se escreve nem no editor do Vestuário).
      else if (tab !== 'play' && wardrobeView !== 'editor' && !(e.target instanceof HTMLInputElement || e.target instanceof HTMLTextAreaElement)) setTab('play')
    }
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  }, [visible, inviteOpen, friendsOpen, focused, focus, match, result, tab, wardrobeView])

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

  if (!visible || !lobby || !party) {
    if (adminView) return <AdminSpectate view={adminView} />
    return game ? <GameHud game={game} hit={hit} kills={kills} scoreboard={scoreboard} outside={outside} spectating={spectating} buyOpen={buyOpen} slot={slot} vitals={vitals} run={run} /> : null
  }
  // No editor a cena 3D continua visível (o boneco), mas com o fundo dos menus por cima e sem nomes.
  const editorView = tab === 'wardrobe' && wardrobeView === 'editor'
  const sceneVisible = SCENE_TABS.includes(tab) && !(tab === 'wardrobe' && wardrobeView === 'covered')

  return (
    <div className={`lobby ${sceneVisible ? 'scene' : 'covered'} ${editorView ? 'editor-view' : ''} tab-${tab}`}>
      <div className="vignette" />
      {!sceneVisible && <div className="watermark" aria-hidden="true"><img src="./logo.webp" alt="" /></div>}
      <TopBar tab={tab} onTab={setTab} profile={lobby.profile} friendsOpen={friendsOpen} onFriends={() => setFriendsOpen(v => !v)} admin={lobby.admin}
        avatar={party.members.find(m => m.id === lobby.selfId)?.avatar} />

      {sceneVisible && !editorView && (
        <Nameplates plates={plates} party={party} selfId={lobby.selfId} focused={focused} onFocus={focus} />
      )}

      <main className="page" key={tab}>
        {tab === 'play' && (
          <PlayPage modes={lobby.modes} party={party} counts={counts} selfId={lobby.selfId} messages={messages} onInvite={() => setInviteOpen(true)} run={run} />
        )}
        {tab === 'loadout' && <LoadoutPage run={run} />}
        {tab === 'pass' && <PassPage run={run} />}
        {tab === 'wardrobe' && (
          <WardrobePage
            sections={Array.isArray(lobby.wardrobe) ? lobby.wardrobe : []}
            skin={party.members.find(m => m.id === lobby.selfId)?.skin ?? {}}
            run={run}
            onView={setWardrobeView}
          />
        )}
        {tab === 'shop' && (
          <ShopPage
            coins={lobby.profile.coins}
            run={run}
            onCoins={coins => setLobby(l => (l ? { ...l, profile: { ...l.profile, coins } } : l))}
          />
        )}
        {tab === 'settings' && (
          <SettingsPage
            initial={lobby.settings}
            killSounds={lobby.killSounds}
            weathers={Array.isArray(lobby.weathers) ? lobby.weathers : []}
            hours={Array.isArray(lobby.hours) ? lobby.hours : []}
            languages={lobby.languages}
            run={run}
            onSaved={settings => {
              setLanguage(settings.language)
              setLobby(l => (l ? { ...l, settings } : l))
            }}
          />
        )}
        {tab === 'admin' && lobby.admin && <AdminPage run={run} />}
        {tab === 'ranking' && <RankingPage profile={lobby.profile} ranks={lobby.ranks} run={run} />}
      </main>

      {inviteOpen && <InviteModal onClose={() => setInviteOpen(false)} run={run} />}
      {friendsOpen && <FriendsPanel run={run} onClose={() => setFriendsOpen(false)} />}
      {result && <ResultScreen result={result} selfId={lobby.selfId} reasons={Array.isArray(lobby.reportReasons) ? lobby.reportReasons : []} run={run} onClose={() => setResult(null)} />}
      {match && <VetoScreen match={match} modes={lobby.modes} selfId={lobby.selfId} run={run} />}
      <InviteStack invites={invites} onRespond={respond} />
      {lobby.profile.needsName && (
        <NamePrompt profileId={lobby.profile.id} onDone={profile => setLobby(l => (l ? { ...l, profile: { ...l.profile, ...profile, needsName: false } } : l))} />
      )}
      {tab !== 'play' && !editorView && (
        <button className="esc-hint" onClick={() => setTab('play')}><kbd>ESC</kbd> {t('Voltar')}</button>
      )}
      <Toasts toasts={toasts} />
    </div>
  )
}
