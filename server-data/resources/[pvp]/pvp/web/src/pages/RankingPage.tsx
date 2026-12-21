import { Avatar } from '../components/Avatar'
import { t } from '../i18n'
import { useEffect, useState } from 'react'
import { fetchNui, isBrowser, useNuiEvent } from '../hooks/useNui'
import { RankBadge, rankLabel } from '../components/RankBadge'
import { timeLeft } from './ShopPage'
import type { Leaderboard, LeaderboardEntry, Profile, RankDef, Result } from '../types'

interface Props {
  profile: Profile
  ranks: RankDef[]
  run: (event: string, data?: object) => Promise<Result>
}

type View = 'all' | 'near'

/** Posição de um lugar do pódio no ecrã (0-1): por cima da cabeça (x, y) e no meio da frente da plataforma (bx, by). */
interface PodiumPlate { place: number; x: number; y: number; bx: number; by: number }

// No browser não há cena 3D: o pódio de exemplo fica onde o jogo o põe (client/podium.lua, câmara horizontal a 11 m).
const DEMO_PLATES: PodiumPlate[] = [
  { place: 1, x: 0.5, y: 0.203, bx: 0.5, by: 0.536 },
  { place: 2, x: 0.388, y: 0.24, bx: 0.379, by: 0.556 },
  { place: 3, x: 0.612, y: 0.271, bx: 0.621, by: 0.573 },
]
// Plataformas de exemplo (fração do ecrã): topo e largura iguais às do jogo.
const DEMO_BLOCKS = [
  { place: 1, x: 0.5, top: 0.476 },
  { place: 2, x: 0.379, top: 0.516 },
  { place: 3, x: 0.621, top: 0.55 },
]
const DEMO_FLOOR = 0.596

/** Faixa de MMR de um rank, ex.: "150–349" ou "1650+". */
const mmrRange = (r: RankDef) => (r.max !== undefined ? `${r.min}–${r.max}` : `${r.min}+`)

/** Só no browser: ?emblemas mostra todos os emblemas em grande (prints). */
const SHOW_BADGES = isBrowser && new URLSearchParams(window.location.search).has('emblemas')

function BadgeSheet({ ranks }: { ranks: RankDef[] }) {
  return (
    <div className="rk-badge-sheet">
      {ranks.map(r => (
        <div key={r.id} className="rk-badge-card" style={{ ['--rc' as string]: r.color }}>
          <RankBadge rank={r} size={176} />
          <b>{t(r.name)}</b>
          <span className="mono">{mmrRange(r)} MMR</span>
        </div>
      ))}
    </div>
  )
}

const winRate = (e: LeaderboardEntry) => (e.wins + e.losses ? Math.round((e.wins / (e.wins + e.losses)) * 100) : 0)
/** Quantos lugares acima e abaixo do jogador mostra a vista "Perto de mim". */
const NEAR = 5

/**
 * Pódio 3D (client/podium.lua): pede ao jogo os 3 primeiros com a aparência deles numa câmara própria e recebe
 * a posição de cada lugar no ecrã. Enquanto existe, o fundo da NUI abre-se em cima (classe podium-view no body).
 */
function usePodium() {
  const [plates, setPlates] = useState<PodiumPlate[]>(isBrowser ? DEMO_PLATES : [])
  useNuiEvent<PodiumPlate[]>('ranking:podiumPlates', data => setPlates(Array.isArray(data) ? data : []))
  useEffect(() => {
    document.body.classList.add('podium-view')
    fetchNui('ranking:podium', { show: true })
    return () => {
      document.body.classList.remove('podium-view')
      fetchNui('ranking:podium', { show: false })
    }
  }, [])
  return plates
}

/** Ranking geral: pódio do top 3 em cima, a tabela em baixo (um só MMR para 1v1, 2v2 e 5v5). */
export function RankingPage({ profile, ranks, run }: Props) {
  const [board, setBoard] = useState<Leaderboard | null>(null)
  const [query, setQuery] = useState('')
  const [view, setView] = useState<View>('all')
  const plates = usePodium()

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
  // Os 3 primeiros estão no pódio: a tabela começa no 4.º (a não ser a procurar ou em "Perto de mim").
  const rows = !q && !near ? list.slice(3) : list
  // A linha do jogador fica fixa em baixo quando não aparece no que está à vista (nem no pódio).
  const onPodium = !q && !near && top.slice(0, 3).some(e => e.self)
  const pinMe = !!board && !rows.some(e => e.self) && !onPodium

  // Quanto falta para passar o jogador logo acima (só se ele estiver no top enviado pelo servidor).
  const above = me && me.position > 1 ? top.find(e => e.position === me.position - 1) : undefined
  const gap = !me ? t('Sem classificação: joga uma partida competitiva')
    : me.position === 1 ? t('Estás em 1.º lugar!')
    : above ? t('Faltam {0} MMR para o #{1}', Math.max(1, above.mmr - me.mmr + 1), above.position)
    : ''

  return (
    // Cor do rank com transparência em hex de 8 dígitos (o CEF do FiveM pode não ter color-mix).
    <div className="rk" style={{ ['--rank' as string]: rank.color, ['--rank-soft' as string]: `${rank.color}24` }}>
      {isBrowser && <DemoStage />}
      {SHOW_BADGES && <BadgeSheet ranks={ranks} />}

      {/* Pódio: nome, rank e MMR por cima de cada lugar; número grande na frente de cada plataforma. */}
      <div className="rk-podium">
        {plates.map(p => {
          const e = top[p.place - 1]
          return (
            <div key={p.place}>
              <div className={`rk-plate m${p.place} ${e?.self ? 'self' : ''}`} style={{ left: `${p.x * 100}%`, top: `${p.y * 100}%`, animationDelay: `${0.15 + (p.place - 1) * 0.12}s` }}>
                {e ? (
                  <>
                    {p.place === 1 && <span className="rk-crown"><TrophyIcon /> {t('Campeão da temporada')}</span>}
                    <div className="rk-plate-id">
                      <Avatar src={e.avatar} name={e.name} size={p.place === 1 ? 34 : 28} />
                      <b className="rk-plate-name">{e.name}</b>
                    </div>
                    <div className="rk-plate-rank">
                      <RankBadge rank={e.rank} size={p.place === 1 ? 22 : 18} />
                      <span style={{ color: e.rank.color }}>{rankLabel(e.rank)}</span>
                      <span className="rk-plate-mmr mono">{e.mmr} <small>MMR</small></span>
                    </div>
                  </>
                ) : board ? <span className="rk-plate-empty">{t('Lugar livre')}</span> : null}
              </div>
              <span className={`rk-place-num m${p.place}`} style={{ left: `${p.bx * 100}%`, top: `${p.by * 100}%` }}>{p.place}</span>
            </div>
          )
        })}
      </div>

      <header className="rk-head">
        <div className="rk-title">
          <span className="rk-kicker">{t('Classificação geral')}</span>
          <h2>Ranking</h2>
          {board?.season && <span className="rk-season">{t(board.season.name)} · {t('Termina em {0}', timeLeft(board.season.endsIn))}</span>}
          {/* Escada de ranks: todos os ranks com o MMR de cada um; o teu destacado. */}
          <ol className="rk-ladder">
            {[...ranks].reverse().map(r => (
              <li key={r.id} className={r.id === rank.id ? 'current' : ''} style={{ ['--rc' as string]: r.color }}>
                <RankBadge rank={r} size={34} />
                <span className="rk-ladder-name">{t(r.name)}</span>
                <span className="rk-ladder-mmr mono">{mmrRange(r)}</span>
              </li>
            ))}
          </ol>
        </div>

        <section className="rk-me">
          <RankBadge rank={rank} size={64} />
          <div className="rk-me-info">
            <div className="rk-me-top">
              <b className="rk-me-rank">{rankLabel(rank)}</b>
              <span className="rk-me-pos mono">{me ? `#${me.position}` : '—'}</span>
            </div>
            <div className="rk-me-bar"><i style={{ width: `${Math.round(rank.progress * 100)}%` }} /></div>
            <div className="rk-me-sub">
              <span><span className="mono">{rank.mmr}</span> MMR</span>
              <span>{rank.toNext !== undefined
                ? <><span className="mono">{rank.toNext}</span> {t('para o próximo rank')}</>
                : t('Rank máximo alcançado')}</span>
            </div>
            <div className="rk-me-foot">
              <span>{board ? gap : ''}</span>
              {next && <span className="rk-next"><RankBadge rank={next} size={14} /> {t(next.name)} · <span className="mono">{next.min}</span></span>}
            </div>
            <div className="rk-me-stats">
              <span><b className="mono">{stats.wins}</b>V</span>
              <span><b className="mono">{stats.losses}</b>D</span>
              <span><b className="mono">{stats.winRate}%</b>WR</span>
              <span><b className="mono">{stats.kd.toFixed(2)}</b>K/D</span>
              <span><b className="mono">{stats.peakMmr}</b>{t('Pico')}</span>
            </div>
          </div>
        </section>
      </header>

      <section className="rk-board">
        <header className="rk-board-head">
          <h3>{q || near ? t('Resultados') : t('Do 4.º lugar para baixo')}</h3>
          <div className="rk-tools">
            {meInTop && (
              <div className="rb-seg">
                <button className={view === 'all' ? 'active' : ''} onClick={() => setView('all')}>{t('Top {0}', top.length)}</button>
                <button className={view === 'near' ? 'active' : ''} onClick={() => setView('near')}>{t('Perto de mim')}</button>
              </div>
            )}
            {top.length > 0 && (
              <input className="rk-search" value={query} onChange={e => setQuery(e.target.value)} placeholder={t('Procurar jogador')} maxLength={20} spellCheck={false} />
            )}
          </div>
        </header>

        <div className="rk-row rk-cols">
          <span>#</span><span>{t('Jogador')}</span><span>{t('Rank')}</span><span className="num">MMR</span><span className="num">{t('Partidas')}</span><span>Win Rate</span>
        </div>
        <div className="rk-list">
          {!board && Array.from({ length: 6 }, (_, i) => <div key={i} className="rk-row rk-skeleton" />)}
          {board && top.length === 0 && (
            <div className="rk-empty">
              <b>{t('Ainda ninguém jogou partidas competitivas.')}</b>
              <span>{t('Joga uma partida competitiva para seres o primeiro da tabela.')}</span>
            </div>
          )}
          {rows.map((e, i) => <Row key={e.position} entry={e} index={i} />)}
          {board && top.length > 0 && rows.length === 0 && (q || near) && <div className="rk-empty"><span>{t('Nenhum jogador com esse nome no top.')}</span></div>}
        </div>

        {pinMe && (
          <div className="rk-pinned">
            {me ? <Row entry={me} index={0} /> : (
              <div className="rk-row self">
                <span className="rk-pos mono">—</span>
                <span className="rk-player"><Avatar name={profile.name} size={26} /><span className="rk-player-name">{profile.name}</span><span className="rk-you">{t('Tu')}</span></span>
                <span className="rk-unranked">{t('Sem classificação: joga uma partida competitiva')}</span>
              </div>
            )}
          </div>
        )}
      </section>
    </div>
  )
}

function Row({ entry, index }: { entry: LeaderboardEntry; index: number }) {
  const wr = winRate(entry)
  const medal = entry.position <= 3 ? ` m${entry.position}` : ''
  return (
    <div className={`rk-row ${entry.self ? 'self' : ''}`} style={{ animationDelay: `${Math.min(index, 12) * 0.03}s` }}>
      <span className={`rk-pos mono${medal}`}>{entry.position}</span>
      <span className="rk-player">
        <Avatar src={entry.avatar} name={entry.name} size={26} />
        <span className="rk-player-name">{entry.name}</span>
        {entry.self && <span className="rk-you">{t('Tu')}</span>}
      </span>
      <span className="rk-rank"><RankBadge rank={entry.rank} size={22} /><span style={{ color: entry.rank.color }}>{rankLabel(entry.rank)}</span></span>
      <span className="num mono rk-mmr">{entry.mmr}</span>
      <span className="num rk-games"><span className="mono">{entry.wins + entry.losses}</span><small className="mono">{entry.wins}V · {entry.losses}D</small></span>
      <span className="rk-wr">
        <span className={`rk-wr-bar ${wr >= 50 ? 'good' : 'bad'}`}><i style={{ width: `${wr}%` }} /></span>
        <span className="mono">{wr}%</span>
      </span>
    </div>
  )
}

function TrophyIcon() {
  return (
    <svg width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
      <path d="M8 21h8M12 17v4M7 4h10v5a5 5 0 0 1-10 0V4Z" /><path d="M17 5h3v2a3 3 0 0 1-3 3M7 5H4v2a3 3 0 0 0 3 3" />
    </svg>
  )
}

/** Só no browser: fundo e plataformas de exemplo no lugar da cena 3D do jogo (sem PEDs). */
function DemoStage() {
  return (
    <div className="rk-demo" aria-hidden="true">
      <div className="rk-demo-floor" style={{ top: `${DEMO_FLOOR * 100}%` }} />
      {DEMO_BLOCKS.map(b => (
        <div key={b.place} className={`rk-demo-block m${b.place}`} style={{ left: `${b.x * 100}%`, top: `${b.top * 100}%`, height: `${(DEMO_FLOOR - b.top) * 100}%` }} />
      ))}
    </div>
  )
}
