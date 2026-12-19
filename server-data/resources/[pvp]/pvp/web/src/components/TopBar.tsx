import { Avatar } from './Avatar'
import { formatNumber, t } from '../i18n'
import { Logo } from './Logo'
import type { Profile, Tab } from '../types'
import { CoinIcon, UsersIcon } from './Icons'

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
}

export function TopBar({ tab, onTab, profile, friendsOpen, onFriends, admin, avatar, onCoins }: Props) {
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
          <div className="profile-name">{profile.name}</div>
        </div>
      </div>
    </header>
  )
}
