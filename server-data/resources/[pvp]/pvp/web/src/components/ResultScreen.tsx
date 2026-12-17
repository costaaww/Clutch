import { t } from '../i18n'
import { useEffect, useState } from 'react'
import type { GameResult, Result } from '../types'
import { FlagIcon } from './Icons'
import { ReportModal } from './ReportModal'
import { otherSide, TeamTable } from './GameHud'
import { RankBadge } from './RankBadge'

/** Ecrã final da partida, mostrado por cima do lobby até o jogador continuar (Enter ou botão). */
interface Props {
  result: GameResult
  selfId: number
  reasons: { id: string; label: string }[]
  run: (event: string, data?: object) => Promise<Result>
  onClose: () => void
}

const signed = (n: number) => `${n >= 0 ? '+' : ''}${n}`

export function ResultScreen({ result, selfId, reasons, run, onClose }: Props) {
  const [reporting, setReporting] = useState(false)
  const [details, setDetails] = useState(false)
  const others = [...result.teams.attackers, ...result.teams.defenders].filter(p => p.id !== selfId)
  const mine = result.myTeam
  const enemy = otherSide(mine)
  const delta = result.mmrAfter !== undefined && result.mmrBefore !== undefined ? result.mmrAfter - result.mmrBefore : null
  const s = result.stats
  const hsPct = s && s.kills > 0 ? Math.round((s.headshots / s.kills) * 100) : 0
  const kd = s ? (s.deaths > 0 ? s.kills / s.deaths : s.kills).toFixed(2) : '0.00'
  const drops = result.drops?.reduce((n, d) => n + d.count, 0) ?? 0
  const rank = result.rank

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => { if (e.key === 'Enter' && !reporting) onClose() }
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  }, [onClose, reporting])

  return (
    <div className={`result ${result.won ? 'win' : 'loss'}`}>
      <header className="res-head">
        <div className="eyebrow">{t('Relatório da partida')} · {t(result.map)} · {result.mode}</div>
        <h1>{t(result.won ? 'Vitória' : 'Derrota')}</h1>
        <div className="res-score mono"><b className="mine">{result.score[mine]}</b><span>:</span><b>{result.score[enemy]}</b></div>
      </header>

      {details ? (
        <div className="result-teams">
          <TeamTable side={mine} players={result.teams[mine]} mine />
          <TeamTable side={enemy} players={result.teams[enemy]} mine={false} />
        </div>
      ) : (
        <div className="res-grid">
          <section className="res-card res-points">
            <h4>{t('Pontos aplicados')}</h4>
            {(result.mmrLines ?? []).map((l, i) => (
              <div key={i} className="res-line" style={{ animationDelay: `${0.25 + i * 0.12}s` }}>
                <span>{t(l.label, l.arg ?? '')}</span>
                <b className={l.value >= 0 ? 'up' : 'down'}>{signed(l.value)}</b>
              </div>
            ))}
            {delta !== null && (
              <div className="res-line total">
                <span>{t('Total')}</span>
                <b className={delta >= 0 ? 'up' : 'down'}>{signed(delta)} MMR</b>
              </div>
            )}
          </section>

          <section className="res-card res-center">
            {delta !== null && (
              <div className={`res-delta ${delta >= 0 ? 'up' : 'down'}`}>
                <b>{signed(delta)}</b>
                <small>MMR</small>
              </div>
            )}
            {s?.mvp && <div className="res-mvp">{t('MVP da partida')}</div>}
            {drops > 0 && (
              <div className="res-drops">
                <b>{drops}</b>
                <span>{t(drops === 1 ? '{0} peça adicionada ao guarda-roupa' : '{0} peças adicionadas ao guarda-roupa', drops)}</span>
              </div>
            )}
          </section>

          <section className="res-card res-summary">
            <h4>{t('Resumo')}</h4>
            {s && (
              <div className="res-tiles">
                <div><b>{s.kills}</b><small>{t('Abates')}</small></div>
                <div><b>{s.deaths}</b><small>{t('Mortes')}</small></div>
                <div><b>{s.assists}</b><small>{t('Assistências')}</small></div>
                <div><b>{s.damage}</b><small>{t('Dano')}</small></div>
                <div><b>{hsPct}%</b><small>{t('Headshots')}</small></div>
                <div><b>{kd}</b><small>K/D</small></div>
              </div>
            )}
            {result.xp !== undefined && (
              <div className="res-xp">
                <span>{t('Passe de batalha')}</span>
                <b>+{result.xp} XP</b>
              </div>
            )}
          </section>
        </div>
      )}

      {rank && result.mmrAfter !== undefined && (
        <div className="res-rank">
          <RankBadge rank={rank} size={52} />
          <div className="res-rank-info">
            <div className="res-rank-name" style={{ color: rank.color }}>{t(rank.name)} {rank.divisionLabel}</div>
            <div className="res-bar"><i style={{ width: `${Math.round(rank.progress * 100)}%`, background: rank.color }} /></div>
            <small className="mono">
              {result.mmrAfter} MMR{rank.toNext !== undefined && rank.toNext > 0 ? ` · ${t('faltam {0} para subir', rank.toNext)}` : ''}
            </small>
          </div>
        </div>
      )}

      <div className="result-actions">
        <button className="btn ghost" onClick={() => setDetails(d => !d)}>{t(details ? 'Resumo' : 'Detalhes da partida')}</button>
        {others.length > 0 && reasons.length > 0 && (
          <button className="btn ghost" onClick={() => setReporting(true)}><FlagIcon /> {t('Reportar jogador')}</button>
        )}
        <button className="btn" onClick={onClose}>{t('Continuar')} <kbd>Enter</kbd></button>
      </div>
      {reporting && <ReportModal players={others} reasons={reasons} run={run} onClose={() => setReporting(false)} />}
    </div>
  )
}
