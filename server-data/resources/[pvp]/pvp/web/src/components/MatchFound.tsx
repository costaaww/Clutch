import { useEffect, useRef } from 'react'
import { t } from '../i18n'
import { useNow } from '../hooks/useNow'
import type { Match, Mode, Result } from '../types'

interface Props {
  match: Match
  modes: Mode[]
  run: (event: string, data?: object) => Promise<Result>
}

const R = 186
const C = 2 * Math.PI * R

/** Partida encontrada: todos têm de aceitar antes do veto. O anel esvazia com o tempo; Enter também aceita. */
export function MatchFound({ match, modes, run }: Props) {
  const now = useNow(true, 100)
  const total = Math.max(1, match.acceptTime ?? 12) * 1000
  const left = Math.max(0, match.deadline - now)
  const frac = Math.min(1, left / total)
  const modeLabel = modes.find(m => m.id === match.mode)?.label ?? match.mode
  const alt = match.alt
  const altLabel = alt ? `${alt.mine}v${alt.theirs}` : ''
  const accepted = match.accepted ?? 0
  const players = match.total ?? 0
  const sent = useRef(false)

  const accept = () => {
    if (match.meAccepted || sent.current) return
    sent.current = true
    run('match:accept').then(res => { if (!res.ok) sent.current = false })
  }
  const decline = () => { if (!match.meAccepted) run('match:decline') }

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => { if (e.key === 'Enter') { e.preventDefault(); accept() } }
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  })

  return (
    <div className="mf">
      <div className={`mf-circle ${match.meAccepted ? 'done' : ''} ${left < 4000 ? 'urgent' : ''}`}>
        <svg className="mf-ring" viewBox="0 0 400 400" aria-hidden="true">
          <circle className="mf-track" cx="200" cy="200" r={R} />
          <circle className="mf-timer" cx="200" cy="200" r={R} strokeDasharray={C} strokeDashoffset={C * (1 - frac)} />
        </svg>
        {!alt && <img className="mf-emblem" src="./logo.webp" alt="" draggable={false} />}
        <h2 className="mf-title">{alt ? t('Partida alternativa') : t('Partida encontrada')}</h2>
        <div className="mf-meta">
          <span>{alt ? altLabel : modeLabel}</span>
          <i />
          <b className="mono">{accepted}/{players}</b>
        </div>
        <div className="mf-pips">
          {Array.from({ length: players }, (_, i) => <span key={i} className={i < accepted ? 'on' : ''} />)}
        </div>
        {alt && (
          <div className="mf-alt">
            <span>{t('Não há jogadores para uma partida normal. A tua equipa tem {0}, a outra tem {1}.', alt.mine, alt.theirs)}</span>
            {alt.mine < alt.theirs && <span>{t('Se perderem, perdem só metade do MMR.')}</span>}
            {alt.split && <span className="mf-alt-warn">{t('O teu grupo fica separado nesta partida.')}</span>}
          </div>
        )}
        <button className="mf-accept" disabled={match.meAccepted} onClick={accept}>
          {match.meAccepted ? t('Aceite') : alt ? t('Jogar {0}', altLabel) : t('Aceitar')}
        </button>
        {match.meAccepted
          ? <small className="mf-wait">{t('À espera dos outros jogadores…')}</small>
          : <button className="mf-decline" onClick={decline}>{alt ? t('Continuar à procura') : t('Recusar')}</button>}
      </div>
    </div>
  )
}
