import { t } from '../i18n'
import { useState } from 'react'
import type { GameResult, Result } from '../types'
import { FlagIcon } from './Icons'
import { ReportModal } from './ReportModal'
import { otherSide, TeamTable } from './GameHud'
import { RankBadge } from './RankBadge'

/** Ecrã final da partida, mostrado por cima do lobby até o jogador continuar. */
interface Props {
  result: GameResult
  selfId: number
  reasons: { id: string; label: string }[]
  run: (event: string, data?: object) => Promise<Result>
  onClose: () => void
}

export function ResultScreen({ result, selfId, reasons, run, onClose }: Props) {
  const [reporting, setReporting] = useState(false)
  const others = [...result.teams.attackers, ...result.teams.defenders].filter(p => p.id !== selfId)
  const mine = result.myTeam
  const enemy = otherSide(mine)
  const delta = result.mmrAfter !== undefined && result.mmrBefore !== undefined ? result.mmrAfter - result.mmrBefore : null

  return (
    <div className={`result ${result.won ? 'win' : 'loss'}`}>
      <div className="eyebrow">{t(result.map)} · {result.mode}</div>
      <h1>{t(result.won ? 'Vitória' : 'Derrota')}</h1>
      <div className="result-score mono">{result.score[mine]} : {result.score[enemy]}</div>

      {delta !== null && result.rank && (
        <div className="result-rank">
          <RankBadge rank={result.rank} size={44} />
          <div>
            <div className="result-rank-name">{t(result.rank.name)} {result.rank.divisionLabel}</div>
            <div className={`mono ${delta >= 0 ? 'up' : 'down'}`}>{delta >= 0 ? '+' : ''}{delta} MMR · {result.mmrAfter}</div>
          </div>
        </div>
      )}

      <div className="result-teams">
        <TeamTable side={mine} players={result.teams[mine]} mine />
        <TeamTable side={enemy} players={result.teams[enemy]} mine={false} />
      </div>

      <div className="result-actions">
        {others.length > 0 && reasons.length > 0 && (
          <button className="btn ghost" onClick={() => setReporting(true)}><FlagIcon /> {t('Reportar jogador')}</button>
        )}
        <button className="btn" onClick={onClose}>{t('Continuar')}</button>
      </div>
      {reporting && <ReportModal players={others} reasons={reasons} run={run} onClose={() => setReporting(false)} />}
    </div>
  )
}
