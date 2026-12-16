import { t } from '../i18n'
import { useState } from 'react'
import type { GamePlayer, Result } from '../types'

interface Props {
  players: GamePlayer[]
  reasons: { id: string; label: string }[]
  onClose: () => void
  run: (event: string, data?: object) => Promise<Result>
}

/** Report de um jogador da última partida. Vai para o Discord da staff (o servidor valida e limita). */
export function ReportModal({ players, reasons, onClose, run }: Props) {
  const [target, setTarget] = useState(players[0]?.id ?? 0)
  const [reason, setReason] = useState(reasons[0]?.id ?? '')
  const [details, setDetails] = useState('')
  const [busy, setBusy] = useState(false)

  const send = async () => {
    setBusy(true)
    const res = await run('report', { target, reason, details })
    setBusy(false)
    if (res.ok) onClose()
  }

  return (
    <div className="report-backdrop" onMouseDown={e => { if (e.target === e.currentTarget) onClose() }}>
      <div className="panel report">
        <div className="panel-head"><h3>{t('Reportar jogador')}</h3></div>
        <label className="report-field">
          <span>{t('Jogador')}</span>
          <select value={target} onChange={e => setTarget(Number(e.target.value))}>
            {players.map(p => <option key={p.id} value={p.id}>{p.name}</option>)}
          </select>
        </label>
        <div className="report-field">
          <span>{t('Motivo')}</span>
          <div className="report-reasons">
            {reasons.map(r => (
              <button key={r.id} className={`chip ${reason === r.id ? 'active' : ''}`} onClick={() => setReason(r.id)}>{t(r.label)}</button>
            ))}
          </div>
        </div>
        <label className="report-field">
          <span>{t('Detalhes (opcional)')}</span>
          <textarea value={details} maxLength={300} rows={4} onChange={e => setDetails(e.target.value)} />
        </label>
        <div className="report-actions">
          <button className="btn ghost" onClick={onClose}>{t('Cancelar')}</button>
          <button className="btn" disabled={busy || !target || !reason} onClick={send}>{t('Enviar report')}</button>
        </div>
      </div>
    </div>
  )
}
