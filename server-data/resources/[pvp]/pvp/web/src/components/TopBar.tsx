import { Avatar } from './Avatar'
import { formatNumber, t } from '../i18n'
import { Logo } from './Logo'
import type { Profile, Tab } from '../types'
import type { ReactNode } from 'react'
import { BackpackIcon, CartIcon, ChartIcon, CoinIcon, CrosshairIcon, GearIcon, PassIcon, ShieldIcon, ShirtIcon, TrophyIcon, UsersIcon } from './Icons'

export const TABS: { id: Tab; label: string }[] = [
  { id: 'play', label: 'Jogar' },
  { id: 'loadout', label: 'Loadout' },
  { id: 'pass', label: 'Passe' },
  { id: 'wardrobe', label: 'Vestuário' },
  { id: 'inventory', label: 'Inventário' },
  { id: 'ranking', label: 'Ranking' },
  { id: 'tournament', label: 'Torneio' },
  { id: 'shop', label: 'Loja' },
  { id: 'settings', label: 'Definições' },
]
const ADMIN_TAB = { id: 'admin' as Tab, label: 'Admin' }

interface Props {
  tab: Tab
  onTab: (tab: Tab) => void
  profile: Profile
  friendsOpen: boolean
  onFriends: () => void
  admin?: boolean
  /** Avatar do Discord do próprio jogador (vem com o grupo, que é atualizado quando chega). */
  avatar?: string
  onCoins: () => void
  /** Estilo da barra (Config.Lobby.NavStyle): 'nova' (ícones + JOGAR ao centro) ou 'classica' (abas com texto). */
  navStyle?: 'nova' | 'classica'
}

export function TopBar(props: Props) {
  return props.navStyle === 'classica' ? <ClassicTopBar {...props} /> : <NavBar {...props} />
}

/* === Barra nova: ícones à esquerda e à direita, JOGAR ao centro. Cada ícone abre a mesma aba da barra clássica. === */
type NavItem = { id: Tab; label: string; icon: ReactNode }
const NAV_LEFT: NavItem[] = [
  { id: 'loadout', label: 'Loadout', icon: <CrosshairIcon size={22} /> },
  { id: 'wardrobe', label: 'Vestuário', icon: <ShirtIcon size={22} /> },
  { id: 'inventory', label: 'Inventário', icon: <BackpackIcon size={22} /> },
  { id: 'ranking', label: 'Ranking', icon: <ChartIcon size={22} /> },
]
const NAV_RIGHT: NavItem[] = [
  { id: 'tournament', label: 'Torneio', icon: <TrophyIcon size={22} /> },
  { id: 'pass', label: 'Passe', icon: <PassIcon size={22} /> },
  { id: 'shop', label: 'Loja', icon: <CartIcon size={22} /> },
  { id: 'settings', label: 'Definições', icon: <GearIcon size={22} /> },
]
const NAV_ADMIN: NavItem = { id: 'admin', label: 'Admin', icon: <ShieldIcon size={22} /> }

function NavBar({ tab, onTab, profile, friendsOpen, onFriends, admin, avatar, onCoins }: Props) {
  const item = (tb: NavItem) => (
    <button key={tb.id} className={`nav-ico ${tab === tb.id ? 'active' : ''}`} data-tip={t(tb.label)} aria-label={t(tb.label)} onClick={() => onTab(tb.id)}>
      {tb.icon}
    </button>
  )
  return (
    <header className="navbar">
      <div className="navbar-side left">
        <Logo />
        <nav className="nav-rail left">{NAV_LEFT.map(item)}</nav>
      </div>

      <button className={`nav-play ${tab === 'play' ? 'active' : ''}`} onClick={() => onTab('play')}>
        <span><i />{t('Jogar')}<i /></span>
      </button>

      <div className="navbar-side right">
        <nav className="nav-rail right">
          {NAV_RIGHT.map(item)}
          {admin && item(NAV_ADMIN)}
        </nav>
      </div>

      {/* Conta do jogador, à parte da barra: Coins, amigos e perfil, encostados à direita. */}
      <div className="nav-account">
        <button className="nav-coins" data-tip={t('Comprar Coins')} onClick={onCoins}>
          <CoinIcon size={18} />
          <span>{formatNumber(profile.coins)}</span>
        </button>
        {/* Perfil com o botão dos amigos ao pé do nome (como na barra clássica). */}
        <div className="nav-profile">
          <Avatar src={avatar} name={profile.name} size={30} />
          <div className="profile-name">{profile.name} <span className="profile-id mono">#{profile.id}</span></div>
          <button className={`nav-friends ${friendsOpen ? 'active' : ''}`} data-tip={t('Amigos')} aria-label={t('Amigos')} onClick={onFriends}>
            <UsersIcon size={18} />
          </button>
        </div>
      </div>
    </header>
  )
}

/* Barra clássica (a de antes). Para voltar a ela: Config.Lobby.NavStyle = 'classica'. */
function ClassicTopBar({ tab, onTab, profile, friendsOpen, onFriends, admin, avatar, onCoins }: Props) {
  return (
    <header className="topbar">
      <Logo />

      <nav className="tabs">
        {(admin ? [...TABS.slice(0, -2), ADMIN_TAB, ...TABS.slice(-2)] : TABS).map(tb => (
          <button key={tb.id} className={`tab ${tab === tb.id ? 'active' : ''}`} onClick={() => onTab(tb.id)}>
            {t(tb.label)}
          </button>
        ))}
      </nav>

      <div className="topbar-right">
        <button className="coins" title={t('Comprar Coins')} onClick={onCoins}>
          <CoinIcon />
          <span>{formatNumber(profile.coins)}</span>
        </button>
        <button className={`icon-btn friends-btn ${friendsOpen ? 'active' : ''}`} title={t('Amigos')} onClick={onFriends}>
          <UsersIcon size={20} />
        </button>
        <div className="profile-chip">
          <Avatar src={avatar} name={profile.name} size={30} />
          <div className="profile-name">{profile.name} <span className="profile-id mono">#{profile.id}</span></div>
        </div>
      </div>
    </header>
  )
}
