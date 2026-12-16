import { Avatar } from './Avatar'
import { t } from '../i18n'
import type { Party, Result } from '../types'
import { CrownIcon, KickIcon, LogOutIcon, MicIcon, UserPlusIcon } from './Icons'
import { RankBadge, rankLabel } from './RankBadge'
import { Status } from './Status'

interface Props {
  party: Party
  selfId: number
  onInvite: () => void
  run: (action: string, data?: object) => Promise<Result>
}

export function PartyPanel({ party, selfId, onInvite, run }: Props) {
  const isLeader = party.leader === selfId
  const full = party.members.length >= party.maxSize
  const emptySlots = Math.max(0, party.maxSize - party.members.length)

  return (
    <section className="panel party">
      <div className="panel-head">
        <h3>{t('Grupo')}</h3>
        <span className="muted mono">{party.members.length}/{party.maxSize}</span>
      </div>

      <ul className="party-list">
        {party.members.map(m => (
          <li key={m.id} className={`party-member ${m.id === selfId ? 'self' : ''}`}>
            <Avatar src={m.avatar} name={m.name} size={34} />
            <RankBadge rank={m.rank} size={34} />
            <div className="member-info">
              <div className="member-name">
                {m.isLeader && <span className="leader" title={t('Líder')}><CrownIcon size={12} /></span>}
                <span>{m.name}</span>
                <span className="muted mono">#{m.pid}</span>
                {m.voice && <span className="member-voice" title={t('No chat de voz')}><MicIcon size={12} /></span>}
              </div>
              <div className="member-meta">
                <Status status={m.status} />
                <span style={{ color: m.rank.color }}>{rankLabel(m.rank)}</span>
              </div>
            </div>
            {isLeader && m.id !== selfId && (
              <div className="member-actions">
                <button className="icon-btn" title={t('Transferir liderança')} onClick={() => run('party:promote', { target: m.id })}>
                  <CrownIcon size={13} />
                </button>
                <button className="icon-btn danger" title={t('Expulsar')} onClick={() => run('party:kick', { target: m.id })}>
                  <KickIcon />
                </button>
              </div>
            )}
          </li>
        ))}
        {Array.from({ length: emptySlots }, (_, i) => (
          <li key={`empty-${i}`} className="party-member empty">
            <span className="empty-slot" />
            <span className="muted">{t('Lugar livre')}</span>
          </li>
        ))}
      </ul>

      <div className="party-actions">
        {isLeader && !full && (
          <button className="btn" onClick={onInvite}>
            <UserPlusIcon /> {t('Convidar')}
          </button>
        )}
        {party.members.length > 1 && (
          <button className="btn ghost" onClick={() => run('party:leave')}>
            <LogOutIcon /> {t('Sair do grupo')}
          </button>
        )}
      </div>
    </section>
  )
}
