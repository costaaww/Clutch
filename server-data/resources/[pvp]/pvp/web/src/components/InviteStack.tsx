import { t } from '../i18n'
import { useNow } from '../hooks/useNow'
import type { FillRequest, Invite } from '../types'

interface Props {
  invites: Invite[]
  onRespond: (invite: Invite, accept: boolean) => void
  /** Pedido para completar uma partida de outra fila (ex.: falta 1 jogador num 5v5). */
  fill?: FillRequest | null
  onFill?: (accept: boolean) => void
}

export function InviteStack({ invites, onRespond, fill, onFill }: Props) {
  const now = useNow(invites.length > 0 || !!fill)

  return (
    <div className="invite-stack">
      {fill && (
        <div className="invite-card fill-card">
          <div className="invite-title">{t('Partida quase completa')}</div>
          <div className="invite-text">
            {fill.missing === 1
              ? t('Falta 1 jogador num {0}. Queres entrar?', fill.label)
              : t('Faltam {0} jogadores num {1}. Queres entrar?', fill.missing, fill.label)}
            <small className="fill-note">{t('Sais da fila do {0} e a partida fica aceite.', fill.from)}</small>
          </div>
          <div className="invite-actions">
            <button className="btn" onClick={() => onFill?.(true)}>{t('Entrar')}</button>
            <button className="btn ghost" onClick={() => onFill?.(false)}>{t('Continuar no {0}', fill.from)}</button>
          </div>
          <div className="invite-timer" style={{ width: `${(Math.max(0, fill.expiresAt - now) / (fill.expiresIn * 1000)) * 100}%` }} />
        </div>
      )}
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
