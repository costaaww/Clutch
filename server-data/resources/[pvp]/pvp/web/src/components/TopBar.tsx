import { formatNumber, t } from '../i18n'
import { Logo } from './Logo'
import type { Profile, Tab } from '../types'
import { CoinIcon, UsersIcon } from './Icons'
import { RankBadge, rankLabel } from './RankBadge'

export const TABS: { id: Tab; label: string }[] = [
  { id: 'play', label: 'Jogar' },
  { id: 'loadout', label: 'Loadout' },
  { id: 'pass', label: 'Passe' },
  { id: 'wardrobe', label: 'Vestuário' },
  { id: 'shop', label: 'Loja' },
  { id: 'settings', label: 'Definições' },
  { id: 'ranking', label: 'Ranking' },
]

interface Props {
  tab: Tab
  onTab: (tab: Tab) => void
  profile: Profile
  friendsOpen: boolean
  onFriends: () => void
}

export function TopBar({ tab, onTab, profile, friendsOpen, onFriends }: Props) {
  return (
    <header className="topbar">
      <Logo />

      <nav className="tabs">
        {TABS.map(tb => (
          <button key={tb.id} className={`tab ${tab === tb.id ? 'active' : ''}`} onClick={() => onTab(tb.id)}>
            {t(tb.label)}
          </button>
        ))}
      </nav>

      <div className="topbar-right">
        <div className="coins" title="Coins">
          <CoinIcon />
          <span>{formatNumber(profile.coins)}</span>
        </div>
        <button className={`icon-btn friends-btn ${friendsOpen ? 'active' : ''}`} title={t('Amigos')} onClick={onFriends}>
          <UsersIcon size={20} />
        </button>
        <div className="profile-chip">
          <RankBadge rank={profile.rank} size={30} />
          <div>
            <div className="profile-name">{profile.name}</div>
            <div className="profile-rank" style={{ color: profile.rank.color }}>{rankLabel(profile.rank)}</div>
          </div>
        </div>
      </div>
    </header>
  )
}
