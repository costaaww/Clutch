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

type View = 'all' | 'near'

const winRate = (e: LeaderboardEntry) => (e.wins + e.losses ? Math.round((e.wins / (e.wins + e.losses)) * 100) : 0)
/** Quantos lugares acima e abaixo do jogador mostra a vista "Perto de mim". */
const NEAR = 5

/** Ranking geral: um só MMR para todas as partidas competitivas (1v1, 2v2 e 5v5). */
export function RankingPage({ profile, ranks, run }: Props) {
  const [board, setBoard] = useState<Leaderboard | null>(null)
  const [query, setQuery] = useState('')
  const [view, setView] = useState<View>('all')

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
  const next = ranks[ranks.findIndex(r => r.id === rank.id) + 1]
  const top = board?.top ?? []
  const me = board?.me
  const meInTop = !!me && top.some(e => e.self)

  // Filtros: procura por nome e "Perto de mim" (só aparece se o jogador estiver no top enviado).
  const q = query.trim().toLowerCase()
  const near = view === 'near' && meInTop
  let list = top
  if (near && me) list = list.filter(e => Math.abs(e.position - me.position) <= NEAR)
  if (q) list = list.filter(e => e.name.toLowerCase().includes(q))
  const showTop3 = !q && !near && top.length > 0
  const rows = showTop3 ? list.slice(3) : list
  // A linha do jogador fica fixa em baixo quando não aparece no que está à vista.
  const pinMe = !!board && !rows.some(e => e.self) && !(showTop3 && top.slice(0, 3).some(e => e.self))

  // Quanto falta para passar o jogador logo acima (só se ele estiver no top enviado pelo servidor).
  const above = me && me.position > 1 ? top.find(e => e.position === me.position - 1) : undefined
  const gap = !me ? t('Sem classificação: joga uma partida competitiva')
    : me.position === 1 ? t('Estás em 1.º lugar!')
    : above ? t('Faltam {0} MMR para o #{1}', Math.max(1, above.mmr - me.mmr + 1), above.position)
    : ''

  return (
    // Cor do rank com transparência em hex de 8 dígitos (o CEF do FiveM pode não ter color-mix).
    <div className="rb" style={{ ['--rank' as string]: rank.color, ['--rank-soft' as string]: `${rank.color}1f`, ['--rank-mid' as string]: `${rank.color}66` }}>
      {/* O teu cartão: rank, progresso e estatísticas numa só faixa. */}
      <section className="rb-me">
        <div className="rb-me-rank">
          <RankBadge rank={rank} size={84} />
          <div className="rb-me-title">
            <span className="rb-kicker">{t('Rank atual')}</span>
            <b className="rb-rank-name">{rankLabel(rank)}</b>
            <span className="rb-mmr"><span className="mono">{rank.mmr}</span> MMR</span>
          </div>
        </div>

        <div className="rb-me-progress">
          <div className="rb-progress-top">
            <span>{rank.toNext !== undefined
              ? <><span className="mono">{rank.toNext}</span> {t('pontos para a próxima divisão')}</>
              : t('Rank máximo alcançado')}</span>
            {next && <span className="rb-next"><RankBadge rank={next} size={18} /> {t(next.name)} · <span className="mono">{next.min}</span></span>}
          </div>
          <div className="rb-bar"><i style={{ width: `${Math.round(rank.progress * 100)}%` }} /></div>
          <div className="rb-gap">{board ? gap : ''}</div>
        </div>

        <div className="rb-stats">
          <Stat label={t('Posição')} value={me ? `#${me.position}` : '—'} accent />
          <Stat label={t('V / D')} value={`${stats.wins} / ${stats.losses}`} />
          <Stat label="Win Rate" value={`${stats.winRate}%`} />
          <Stat label="K/D" value={stats.kd.toFixed(2)} />
          <Stat label={t('Melhor sequência')} value={stats.bestStreak} />
          <Stat label={t('MMR máximo')} value={stats.peakMmr} />
        </div>
      </section>

      <section className="rb-board">
        <header className="rb-head">
          <div className="rb-head-title">
            <h3>{t('Classificação geral')}</h3>
            {board?.season && <span className="rb-season">{t(board.season.name)} · {t('Termina em {0}', timeLeft(board.season.endsIn))}</span>}
          </div>
          <div className="rb-tools">
            {meInTop && (
              <div className="rb-seg">
                <button className={view === 'all' ? 'active' : ''} onClick={() => setView('all')}>{t('Top {0}', top.length)}</button>
                <button className={view === 'near' ? 'active' : ''} onClick={() => setView('near')}>{t('Perto de mim')}</button>
              </div>
            )}
            {top.length > 0 && (
              <input className="rb-search" value={query} onChange={e => setQuery(e.target.value)} placeholder={t('Procurar jogador')} maxLength={20} spellCheck={false} />
            )}
          </div>
        </header>

        {showTop3 && (
          <div className="rb-top3">
            {top.slice(0, 3).map(e => <TopCard key={e.position} entry={e} />)}
          </div>
        )}

        <div className="rb-row rb-cols">
          <span>#</span><span>{t('Jogador')}</span><span>{t('Rank')}</span><span className="num">MMR</span><span className="num">{t('Partidas')}</span><span>Win Rate</span>
        </div>
        <div className="rb-list">
          {!board && Array.from({ length: 8 }, (_, i) => <div key={i} className="rb-row rb-skeleton" />)}
          {board && top.length === 0 && (
            <div className="rb-empty">
              <b>{t('Ainda ninguém jogou partidas competitivas.')}</b>
              <span>{t('Joga uma partida competitiva para seres o primeiro da tabela.')}</span>
            </div>
          )}
          {rows.map(e => <Row key={e.position} entry={e} />)}
          {board && top.length > 0 && rows.length === 0 && !showTop3 && <div className="rb-empty"><span>{t('Nenhum jogador com esse nome no top.')}</span></div>}
        </div>

        {pinMe && (
          <div className="rb-pinned">
            {me ? <Row entry={me} /> : (
              <div className="rb-row self">
                <span className="rb-pos mono">—</span>
                <span className="rb-player"><Avatar name={profile.name} size={26} /><span className="rb-player-name">{profile.name}</span></span>
                <span className="rb-unranked">{t('Sem classificação: joga uma partida competitiva')}</span>
              </div>
            )}
          </div>
        )}
      </section>
    </div>
  )
}

/** Top 3: cartões discretos lado a lado; a cor da medalha só no número e na borda de cima. */
function TopCard({ entry }: { entry: LeaderboardEntry }) {
  return (
    <div className={`rb-top m${entry.position} ${entry.self ? 'self' : ''}`}>
      <span className="rb-top-pos mono">{entry.position}</span>
      <Avatar src={entry.avatar} name={entry.name} size={44} />
      <div className="rb-top-info">
        <b className="rb-top-name">{entry.name}</b>
        <span className="rb-top-rank"><RankBadge rank={entry.rank} size={16} /><span style={{ color: entry.rank.color }}>{rankLabel(entry.rank)}</span></span>
      </div>
      <div className="rb-top-mmr"><b className="mono">{entry.mmr}</b><span>MMR</span></div>
    </div>
  )
}

function Row({ entry }: { entry: LeaderboardEntry }) {
  const wr = winRate(entry)
  const medal = entry.position <= 3 ? ` m${entry.position}` : ''
  return (
    <div className={`rb-row ${entry.self ? 'self' : ''}`}>
      <span className={`rb-pos mono${medal}`}>{entry.position}</span>
      <span className="rb-player"><Avatar src={entry.avatar} name={entry.name} size={26} /><span className="rb-player-name">{entry.name}</span></span>
      <span className="rb-rank"><RankBadge rank={entry.rank} size={22} /><span style={{ color: entry.rank.color }}>{rankLabel(entry.rank)}</span></span>
      <span className="num mono">{entry.mmr}</span>
      <span className="num rb-games"><span className="mono">{entry.wins + entry.losses}</span><small className="mono">{entry.wins}V · {entry.losses}D</small></span>
      <span className="rb-wr">
        <span className={`rb-wr-bar ${wr >= 50 ? 'good' : 'bad'}`}><i style={{ width: `${wr}%` }} /></span>
        <span className="mono">{wr}%</span>
      </span>
    </div>
  )
}

function Stat({ label, value, accent }: { label: string; value: string | number; accent?: boolean }) {
  return (
    <div className={`rb-stat ${accent ? 'accent' : ''}`}>
      <b className="mono">{value}</b>
      <span>{label}</span>
    </div>
  )
}
