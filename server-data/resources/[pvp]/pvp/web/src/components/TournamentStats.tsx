import { useEffect, useMemo, useState } from 'react'
import { t, formatNumber } from '../i18n'
import type { Result } from '../types'

/** Jogador nas estatísticas do torneio (Tournament.StatsSummary no servidor). */
export interface StatsPlayer {
  name: string
  teamName?: string
  matches: number
  wins: number
  kills: number
  deaths: number
  assists: number
  headshots: number
  hsPct: number
  damage: number
  avgDamage: number
  mvps: number
  kd: number
}
interface StatsTeam { id: number; name: string; kills: number; deaths: number; kd: number }
export interface TournamentStatsData {
  tournament: string
  players: StatsPlayer[]
  teams: StatsTeam[]
  tops: Record<'kills' | 'kd' | 'headshots' | 'hsPct' | 'damage' | 'mvps', StatsPlayer[]>
  kdMin: number
  hsMin: number
}

type Col = 'name' | 'teamName' | 'matches' | 'kills' | 'deaths' | 'kd' | 'assists' | 'headshots' | 'hsPct' | 'damage' | 'mvps'
const COLS: { id: Col; label: string; num?: boolean }[] = [
  { id: 'name', label: 'Jogador' }, { id: 'teamName', label: 'Equipa' }, { id: 'matches', label: 'Partidas', num: true },
  { id: 'kills', label: 'K', num: true }, { id: 'deaths', label: 'D', num: true }, { id: 'kd', label: 'K/D', num: true },
  { id: 'assists', label: 'A', num: true }, { id: 'headshots', label: 'HS', num: true }, { id: 'hsPct', label: '% HS', num: true },
  { id: 'damage', label: 'Dano', num: true }, { id: 'mvps', label: 'MVP', num: true },
]
const list = <T,>(v: unknown): T[] => (Array.isArray(v) ? (v as T[]) : v && typeof v === 'object' ? (Object.values(v) as T[]) : [])

/** Sub-aba Estatísticas da aba Torneio (só staff): destaques no topo e a tabela de todos os jogadores, ordenável. */
export function TournamentStats({ run }: { run: (event: string, data?: object) => Promise<Result> }) {
  const [data, setData] = useState<TournamentStatsData | null>(null)
  const [error, setError] = useState('')
  const [sort, setSort] = useState<{ col: Col; desc: boolean }>({ col: 'kills', desc: true })

  useEffect(() => {
    run('tournament:stats').then(res => {
      if (!res.ok) return setError(res.error ?? t('Não foi possível carregar as estatísticas.'))
      const s = (res as Result & { stats: TournamentStatsData }).stats
      const tops = (s.tops ?? {}) as TournamentStatsData['tops']
      setData({ ...s, players: list(s.players), teams: list(s.teams),
        tops: { kills: list(tops.kills), kd: list(tops.kd), headshots: list(tops.headshots), hsPct: list(tops.hsPct), damage: list(tops.damage), mvps: list(tops.mvps) } })
    })
  }, [run])

  const rows = useMemo(() => {
    if (!data) return []
    const out = [...data.players]
    out.sort((a, b) => {
      const x = a[sort.col] ?? '', y = b[sort.col] ?? ''
      const cmp = typeof x === 'number' && typeof y === 'number' ? x - y : String(x).localeCompare(String(y))
      return sort.desc ? -cmp : cmp
    })
    return out
  }, [data, sort])

  if (error) return <div className="tn-empty-inline"><b>{error}</b></div>
  if (!data) return <div className="tn-empty-inline"><span>{t('A carregar…')}</span></div>
  if (data.players.length === 0) {
    return (
      <div className="tn-empty-inline">
        <b>{t('Ainda não há estatísticas.')}</b>
        <span>{t('Contam as partidas do bracket jogadas no servidor (os testes não contam).')}</span>
      </div>
    )
  }

  const card = (title: string, p: StatsPlayer | undefined, value: (p: StatsPlayer) => string, note?: string) => (
    <div className="ts-card">
      <small>{title}</small>
      {p ? <><b>{p.name}</b><span className="ts-card-value mono">{value(p)}</span>{p.teamName && <em>{p.teamName}</em>}</> : <b>—</b>}
      {note && <i>{note}</i>}
    </div>
  )
  const click = (col: Col) => setSort(s => ({ col, desc: s.col === col ? !s.desc : col !== 'name' && col !== 'teamName' }))

  return (
    <div className="ts">
      <div className="ts-cards">
        {card(t('Mais kills'), data.tops.kills[0], p => formatNumber(p.kills))}
        {card(`${t('Melhor K/D')} · ${t('mín. {0} partida(s)', data.kdMin)}`, data.tops.kd[0], p => p.kd.toFixed(2))}
        {card(t('Mais headshots'), data.tops.headshots[0], p => `${p.headshots} · ${p.hsPct}%`)}
        {card(t('Mais dano'), data.tops.damage[0], p => formatNumber(p.damage))}
        {card(t('Mais MVPs'), data.tops.mvps[0], p => String(p.mvps))}
      </div>
      <div className="ts-table-wrap">
        <table className="ts-table">
          <thead>
            <tr>
              {COLS.map(c => (
                <th key={c.id} className={`${c.num ? 'num' : ''} ${sort.col === c.id ? 'sorted' : ''}`} onClick={() => click(c.id)}>
                  {t(c.label)}{sort.col === c.id && <span className="ts-arrow">{sort.desc ? '▼' : '▲'}</span>}
                </th>
              ))}
            </tr>
          </thead>
          <tbody>
            {rows.map(p => (
              <tr key={p.name + (p.teamName ?? '')}>
                <td className="ts-name">{p.name}</td>
                <td className="muted">{p.teamName ?? '—'}</td>
                <td className="num mono">{p.matches}</td>
                <td className="num mono">{p.kills}</td>
                <td className="num mono">{p.deaths}</td>
                <td className="num mono">{p.kd.toFixed(2)}</td>
                <td className="num mono">{p.assists}</td>
                <td className="num mono">{p.headshots}</td>
                <td className="num mono">{p.hsPct}%</td>
                <td className="num mono">{formatNumber(p.damage)}</td>
                <td className="num mono">{p.mvps}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      {data.teams.length > 0 && (
        <div className="ts-teams">
          <small>{t('Equipas')}</small>
          {data.teams.map(tm => (
            <span key={tm.id} className="ts-team"><b>{tm.name}</b> <span className="mono">{tm.kills} K · K/D {tm.kd.toFixed(2)}</span></span>
          ))}
        </div>
      )}
    </div>
  )
}
