import { t } from '../i18n'
import { useEffect, useRef, useState } from 'react'
import type { GameResult, MatchDrop, Rank, RankDef, Result } from '../types'
import { isBrowser } from '../hooks/useNui'
import { FlagIcon } from './Icons'
import { ReportModal } from './ReportModal'
import { otherSide, TeamTable } from './GameHud'
import { RankBadge } from './RankBadge'
import { playRankChange, playRankTick } from '../sfx'

/** Ecrã final da partida, mostrado por cima do lobby até o jogador continuar (Enter ou botão). */
interface Props {
  result: GameResult
  selfId: number
  reasons: { id: string; label: string }[]
  /** Lista dos ranks (Config/shared/ranks.lua, vem no lobby): o rank seguinte no fim da barra. */
  ranks?: RankDef[]
  run: (event: string, data?: object) => Promise<Result>
  onClose: () => void
}

const signed = (n: number) => `${n >= 0 ? '+' : ''}${n}`
const MAX_CARDS = 8

/** Peças ganhas nesta partida, uma carta por peça (a mesma peça duas vezes = uma carta com ×2). */
function Rewards({ drops }: { drops: MatchDrop[] }) {
  const groups: { drop: MatchDrop; n: number }[] = []
  for (const d of drops) {
    const g = groups.find(x => x.drop.id === d.id)
    if (g) g.n++
    else groups.push({ drop: d, n: 1 })
  }
  const shown = groups.length > MAX_CARDS ? groups.slice(0, MAX_CARDS - 1) : groups
  const rest = groups.slice(shown.length).reduce((n, g) => n + g.n, 0)
  return (
    <section className="res-rewards">
      <h4>{t(drops.length === 1 ? '{0} peça adicionada ao guarda-roupa' : '{0} peças adicionadas ao guarda-roupa', drops.length)}</h4>
      <div className="res-reward-row">
        {shown.map(({ drop: d, n }, i) => {
          const [, sex, key, num] = d.id.split(':')
          return (
            <div key={d.id} className="res-reward" style={{ '--r': d.color, animationDelay: `${0.35 + i * 0.07}s` } as React.CSSProperties} title={`${d.name} · ${t(d.label)}`}>
              <div className="res-reward-art">
                <img src={`../../clothes/${sex}_${key}_${num}.webp`} alt="" decoding="async" draggable={false} onError={e => { e.currentTarget.style.visibility = 'hidden' }} />
                {n > 1 && <span className="res-reward-count mono">×{n}</span>}
              </div>
              <b className="res-reward-name">{d.name}</b>
              <small className="res-reward-rarity">{t(d.label)}</small>
            </div>
          )
        })}
        {rest > 0 && (
          <div className="res-reward more" style={{ animationDelay: `${0.35 + shown.length * 0.07}s` }}>
            <b className="mono">+{rest}</b>
            <small>{t('no Inventário')}</small>
          </div>
        )}
      </div>
    </section>
  )
}

// ---------------------------------------------------------------- barra do rank animada
// Linha do tempo (ms desde que o ecrã abre): espera, a barra anda de antes para depois e, se mudar de divisão,
// enche (ou esvazia) até ao fim, troca o emblema com um brilho e continua na divisão nova. Tudo com ease.
const RANK_START = 1000
const RANK_FILL = 1500 // sem mudar de divisão
const RANK_A = 1100 // até ao limite da divisão
const RANK_PAUSE = 550 // troca do emblema
const RANK_B = 1000 // na divisão nova
const easeInOut = (x: number) => (x < 0.5 ? 4 * x * x * x : 1 - Math.pow(-2 * x + 2, 3) / 2)
const easeOut = (x: number) => 1 - Math.pow(1 - x, 3)
const clamp01 = (x: number) => Math.min(1, Math.max(0, x))
/** Pré-visualização no browser: ?t=ms congela a animação nesse instante (prints). */
const FROZEN = isBrowser ? Number(new URLSearchParams(window.location.search).get('t') ?? NaN) : NaN

interface RankFrame { pct: number; trail: number; rank: Rank; mmr: number; shown: number; swapped: boolean; done: boolean }

/** Estado da barra no instante ms (função pura: o mesmo instante dá sempre o mesmo frame). */
function rankFrame(before: Rank, after: Rank, mmrBefore: number, mmrAfter: number, ms: number): RankFrame {
  const delta = mmrAfter - mmrBefore
  const crossed = before.id !== after.id
  const up = delta >= 0
  const p0 = clamp01(before.progress), p1 = clamp01(after.progress)
  const total = crossed ? RANK_A + RANK_PAUSE + RANK_B : RANK_FILL
  const e = ms - RANK_START
  const overall = easeInOut(clamp01(e / total))
  const mmr = Math.round(mmrBefore + delta * overall)
  const shown = Math.round(delta * overall)
  if (!crossed) {
    const pct = p0 + (p1 - p0) * overall
    return { pct, trail: up ? pct : p0, rank: after, mmr, shown, swapped: false, done: e >= total }
  }
  const edge = up ? 1 : 0
  if (e < RANK_A) {
    const k = easeInOut(clamp01(e / RANK_A))
    const pct = p0 + (edge - p0) * k
    return { pct, trail: up ? pct : p0, rank: before, mmr, shown, swapped: false, done: false }
  }
  const k = easeOut(clamp01((e - RANK_A - RANK_PAUSE) / RANK_B))
  const start = 1 - edge
  const pct = start + (p1 - start) * k
  return { pct, trail: up ? pct : start, rank: after, mmr, shown, swapped: true, done: e >= total }
}

/** Rank em destaque: emblema, nome, barra a encher/esvaziar com o MMR ganho ou perdido e a subida/descida. */
function RankProgress({ before, after, mmrBefore, mmrAfter, ranks }: { before: Rank; after: Rank; mmrBefore: number; mmrAfter: number; ranks: RankDef[] }) {
  const [ms, setMs] = useState(Number.isFinite(FROZEN) ? FROZEN : 0)
  const startRef = useRef(0)
  useEffect(() => {
    if (Number.isFinite(FROZEN)) return
    let frame = 0
    const tick = (now: number) => {
      if (!startRef.current) startRef.current = now
      const e = now - startRef.current
      setMs(e)
      if (e < RANK_START + RANK_A + RANK_PAUSE + RANK_B + 200) frame = requestAnimationFrame(tick)
    }
    frame = requestAnimationFrame(tick)
    return () => cancelAnimationFrame(frame)
  }, [])

  const f = rankFrame(before, after, mmrBefore, mmrAfter, ms)
  const delta = mmrAfter - mmrBefore
  const up = delta >= 0

  // Som a acompanhar a barra: um tic por cada ponto do contador (no máximo um a cada 45 ms) e uma fanfarra (ou notas
  // graves) quando muda de rank. Nada nas pré-visualizações congeladas (?t=).
  const sound = useRef({ shown: 0, at: 0, swapped: false })
  useEffect(() => {
    if (Number.isFinite(FROZEN)) return
    const s = sound.current
    if (f.swapped && !s.swapped) { s.swapped = true; playRankChange(up) }
    const now = performance.now()
    if (f.shown !== s.shown && now - s.at >= 45) {
      s.shown = f.shown
      s.at = now
      playRankTick(delta ? Math.abs(f.shown / delta) : 1, up)
    }
  }, [f.shown, f.swapped, up, delta])
  const label = before.id === after.id ? '' : t(up ? 'Promovido a {0}' : 'Despromovido para {0}', t(after.name))
  const r = f.rank
  // Rank seguinte (da lista do lobby): emblema e nome no fim da barra.
  const next = ranks[ranks.findIndex(x => x.id === r.id) + 1]

  return (
    <section className={`rsr ${up ? 'up' : 'down'} ${f.swapped ? 'swapped' : ''}`} style={{ '--rc': r.color } as React.CSSProperties}>
      <div className="rsr-badge" key={r.id}>
        <RankBadge rank={r} size={118} />
      </div>
      <div className="rsr-main">
        <div className="rsr-top">
          <div className="rsr-title">
            <span className="rsr-kicker">{t('Rank competitivo')}</span>
            <b className="rsr-name" key={r.id}>{t(r.name)}</b>
          </div>
          <div className={`rsr-delta mono ${up ? 'up' : 'down'}`}>
            <b>{signed(f.shown)}</b><small>MMR</small>
          </div>
        </div>
        <div className="rsr-bar">
          <i className="rsr-trail" style={{ width: `${Math.max(f.trail, f.pct) * 100}%` }} />
          <i className="rsr-fill" style={{ width: `${f.pct * 100}%` }} />
          <span className="rsr-head" style={{ left: `${f.pct * 100}%` }} />
        </div>
        <div className="rsr-scale mono">
          <span>{r.min}</span>
          {r.max !== undefined && <span>{r.max + 1}</span>}
        </div>
        <div className="rsr-foot">
          <span className="mono rsr-mmr">{f.mmr} MMR</span>
          {f.swapped && label && <span className={`rsr-change ${up ? 'up' : 'down'}`}>{label}</span>}
          {f.done && (next && r.toNext !== undefined
            ? <span className="rsr-next">{t('Faltam {0} para', r.toNext)} <RankBadge rank={next} size={20} /> <b style={{ color: next.color }}>{t(next.name)}</b></span>
            : r.toNext === undefined ? <span className="rsr-next">{t('Rank máximo')}</span> : null)}
        </div>
      </div>
    </section>
  )
}

export function ResultScreen({ result, selfId, reasons, ranks, run, onClose }: Props) {
  const [reporting, setReporting] = useState(false)
  const [details, setDetails] = useState(false)
  const others = [...result.teams.attackers, ...result.teams.defenders].filter(p => p.id !== selfId)
  const mine = result.myTeam
  const enemy = otherSide(mine)
  const delta = result.mmrAfter !== undefined && result.mmrBefore !== undefined ? result.mmrAfter - result.mmrBefore : null
  // Bónus de desempenho = soma das linhas depois da primeira (vitória/derrota/abandono), como no servidor.
  const lines = result.mmrLines ?? []
  const bonus = lines.slice(1).reduce((n, l) => n + l.value, 0)
  const s = result.stats
  const hsPct = s && s.kills > 0 ? Math.round((s.headshots / s.kills) * 100) : 0
  const kd = s ? (s.deaths > 0 ? s.kills / s.deaths : s.kills).toFixed(2) : '0.00'
  const rank = result.rank

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => { if (e.key === 'Enter' && !reporting) onClose() }
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  }, [onClose, reporting])

  return (
    <div className={`result ${result.won ? 'win' : 'loss'}`}>
      {/* Logo do Clutch PvP grande e suave ao fundo. */}
      <div className="res-logo" aria-hidden="true"><img src="./logo.webp" alt="" draggable={false} /></div>
      <header className="res-head">
        <div className="eyebrow">{t('Relatório da partida')} · {t(result.map)} · {result.mode}</div>
        <h1>{t(result.won ? 'Vitória' : 'Derrota')}</h1>
        <div className="res-score mono"><b className="mine">{result.score[mine]}</b><span>:</span><b>{result.score[enemy]}</b></div>
        {s?.mvp && <div className="res-mvp">{t('MVP da partida')}</div>}
      </header>

      {rank && result.mmrAfter !== undefined && result.mmrBefore !== undefined && (
        <RankProgress before={result.rankBefore ?? rank} after={rank} mmrBefore={result.mmrBefore} mmrAfter={result.mmrAfter} ranks={Array.isArray(ranks) ? ranks : []} />
      )}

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
              <div key={i} className="res-line" style={{ animationDelay: `${0.9 + i * 0.1}s` }}>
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
            {lines.length > 1 && (
              <div className="res-perf">
                <span>{t('Bónus de desempenho')}</span>
                <b className={bonus >= 0 ? 'up' : 'down'}>{signed(bonus)} MMR</b>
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

      {!details && result.drops && result.drops.length > 0 && <Rewards drops={result.drops} />}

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
