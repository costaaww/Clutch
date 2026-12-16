import { t } from '../i18n'
import { useNow } from '../hooks/useNow'
import type { Invite } from '../types'

interface Props {
  invites: Invite[]
  onRespond: (invite: Invite, accept: boolean) => void
}

export function InviteStack({ invites, onRespond }: Props) {
  const now = useNow(invites.length > 0)

  return (
    <div className="invite-stack">
      {invites.map(inv => {
        const left = Math.max(0, inv.expiresAt - now)
        return (
          <div key={inv.partyId} className="invite-card">
            <div className="invite-title">{t('Convite de grupo')}</div>
            <div className="invite-text"><b>{inv.from.name}</b> {t('convidou-te para o grupo.')}</div>
            <div className="invite-actions">
              <button className="btn" onClick={() => onRespond(inv, true)}>{t('Aceitar')}</button>
              <button className="btn ghost" onClick={() => onRespond(inv, false)}>{t('Recusar')}</button>
            </div>
            <div className="invite-timer" style={{ width: `${(left / (inv.expiresIn * 1000)) * 100}%` }} />
          </div>
        )
      })}
    </div>
  )
}
