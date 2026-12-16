import { Avatar } from '../components/Avatar'
import { t } from '../i18n'
import { useEffect, useState } from 'react'
import { RankBadge, rankLabel } from '../components/RankBadge'
import { timeLeft } from './ShopPage'
import type { Leaderboard, LeaderboardEntry, Profile, RankDef, Result } from '../types'

interface Props {
  profile: Profile
  ranks: RankDef[]
  run: (event: string, data?: object) => Promise<Result>
}

const winRate = (e: LeaderboardEntry) => (e.wins + e.losses ? Math.round((e.wins / (e.wins + e.losses)) * 100) : 0)

/** Ranking geral: um só MMR para todas as partidas competitivas (1v1, 2v2 e 5v5). */
export function RankingPage({ profile, ranks, run }: Props) {
  const [board, setBoard] = useState<Leaderboard | null>(null)

  useEffect(() => {
    let alive = true
    run('ranking:get').then(res => {
      if (!alive || !res.ok) return
      const data = res as Leaderboard
      setBoard({ ...data, top: Array.isArray(data.top) ? data.top : [] }) // Lua envia {} para listas vazias
    })
    return () => { alive = false }
  }, [run])

  // O perfil que vem com a classificação é lido agora no servidor; até lá, o do lobby.
  const { rank, stats } = board?.profile ?? profile
  const tier = ranks.findIndex(r => r.id === rank.id)
  const next = ranks[tier + 1]
  const podium = board?.top.slice(0, 3) ?? []
  const rest = board?.top.slice(3) ?? []

  return (
    // Cor do rank com transparência em hex de 8 dígitos (o CEF do FiveM pode não ter color-mix).
    <div className="rk" style={{ ['--rank' as string]: rank.color, ['--rank-weak' as string]: `${rank.color}59`, ['--rank-mid' as string]: `${rank.color}99` }}>
      <aside className="rk-side">
        <section className="rk-card rk-hero">
          <div className="rk-hero-glow" />
          {board?.season && (
            <div className="rk-season">
              <span>{t(board.season.name)}</span>
              <span className="muted">{t('Termina em {0}', timeLeft(board.season.endsIn))}</span>
            </div>
          )}
          <RankBadge rank={rank} size={128} />
          <div className="eyebrow">{t('Rank atual')}</div>
          <h2 style={{ color: rank.color }}>{rankLabel(rank)}</h2>
          <div className="rk-mmr"><span className="mono">{rank.mmr}</span> MMR</div>

          <div className="rk-progress">
            <div className="rk-bar"><div style={{ width: `${Math.round(rank.progress * 100)}%` }} /></div>
            <div className="rk-progress-text">
              {rank.toNext !== undefined
                ? <><span className="mono">{rank.toNext}</span> {t('pontos para a próxima divisão')}</>
                : t('Rank máximo alcançado')}
            </div>
          </div>
        </section>

        <section className="rk-card rk-stats">
          <Stat label={t('Vitórias')} value={stats.wins} />
          <Stat label={t('Derrotas')} value={stats.losses} />
          <Stat label="Win Rate" value={`${stats.winRate}%`} />
          <Stat label="K/D" value={stats.kd.toFixed(2)} />
          <Stat label={t('Melhor sequência')} value={stats.bestStreak} />
          <Stat label={t('MMR máximo')} value={stats.peakMmr} />
        </section>

        <section className="rk-card rk-ladder">
          <div className="rk-title">
            <h3>Ranks</h3>
            {next && <span className="muted small">{t('Próximo')}: <b style={{ color: next.color }}>{t(next.name)}</b> · <span className="mono">{next.min}</span></span>}
          </div>
          <div className="rk-track">
            {ranks.map((r, i) => (
              <div key={r.id} className={`rk-step ${i < tier ? 'done' : ''} ${i === tier ? 'current' : ''}`} title={t(r.name)}>
                <RankBadge rank={r} size={i === tier ? 38 : 28} />
                <span className="mono">{r.min}</span>
              </div>
            ))}
          </div>
        </section>
      </aside>

      <section className="rk-card rk-board">
        <div className="rk-title">
          <h3>{t('Classificação geral')}</h3>
          {board && <span className="muted small">{t('Top {0}', board.top.length)}</span>}
        </div>

        {!board && <div className="muted small rk-empty">{t('A carregar…')}</div>}
        {board && board.top.length === 0 && <div className="muted small rk-empty">{t('Ainda ninguém jogou partidas competitivas.')}</div>}

        {podium.length > 0 && (
          <div className="rk-podium">
            {[podium[1], podium[0], podium[2]].map(e => e && <PodiumCard key={e.position} entry={e} />)}
          </div>
        )}

        {rest.length > 0 && (
          <>
            <div className="rk-row rk-head">
              <span>#</span><span>{t('Jogador')}</span><span>{t('Rank')}</span><span>MMR</span><span>{t('V / D')}</span><span>Win Rate</span>
            </div>
            <div className="rk-list">{rest.map(e => <Row key={e.position} entry={e} />)}</div>
          </>
        )}

        {board?.me && <Row entry={board.me} pinned />}
        {board && !board.me && (
          <div className="rk-row self pinned rk-unranked">
            <span className="mono rk-pos">—</span>
            <span className="rk-name">{profile.name}</span>
            <span className="muted">{t('Sem classificação: joga uma partida competitiva')}</span>
          </div>
        )}
      </section>
    </div>
  )
}

function PodiumCard({ entry }: { entry: LeaderboardEntry }) {
  return (
    <div className={`rk-podium-card p${entry.position} ${entry.self ? 'self' : ''}`} style={{ ['--tier' as string]: entry.rank.color }}>
      <div className="rk-medal mono">{entry.position}</div>
      <RankBadge rank={entry.rank} size={entry.position === 1 ? 64 : 52} />
      <div className="rk-podium-name"><Avatar src={entry.avatar} name={entry.name} size={22} />{entry.name}</div>
      <div className="small" style={{ color: entry.rank.color }}>{rankLabel(entry.rank)}</div>
      <div className="rk-podium-mmr"><span className="mono">{entry.mmr}</span> MMR</div>
      <div className="muted small mono">{entry.wins}V · {entry.losses}D · {winRate(entry)}%</div>
    </div>
  )
}

function Row({ entry, pinned }: { entry: LeaderboardEntry; pinned?: boolean }) {
  const wr = winRate(entry)
  return (
    <div className={`rk-row ${entry.self ? 'self' : ''} ${pinned ? 'pinned' : ''}`}>
      <span className="mono rk-pos">{entry.position}</span>
      <span className="rk-name"><Avatar src={entry.avatar} name={entry.name} size={22} />{entry.name}</span>
      <span className="rk-rank">
        <RankBadge rank={entry.rank} size={22} />
        <span style={{ color: entry.rank.color }}>{rankLabel(entry.rank)}</span>
      </span>
      <span className="mono">{entry.mmr}</span>
      <span className="mono muted">{entry.wins} / {entry.losses}</span>
      <span className="rk-wr">
        <span className="rk-wr-bar"><i style={{ width: `${wr}%` }} /></span>
        <span className="mono">{wr}%</span>
      </span>
    </div>
  )
}

function Stat({ label, value }: { label: string; value: string | number }) {
  return (
    <div className="rk-stat">
      <div className="rk-stat-value mono">{value}</div>
      <div className="rk-stat-label">{label}</div>
    </div>
  )
}
