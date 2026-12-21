import { useCallback, useEffect, useState } from 'react'
import { Avatar } from '../components/Avatar'
import { TrophyIcon } from '../components/Icons'
import { t } from '../i18n'
import { useNuiEvent } from '../hooks/useNui'
import { timeLeft } from './ShopPage'
import { LoadoutPage } from './LoadoutPage'
import { TournamentStats } from '../components/TournamentStats'
import type { Result, TournamentData, TournamentInfo, TournamentLive, TournamentMatch, TournamentTeam } from '../types'

interface Props {
  run: (event: string, data?: object) => Promise<Result>
}

type View = 'bracket' | 'teams' | 'podium' | 'loadout' | 'stats'

const WEEKDAYS = ['Domingo', 'Segunda', 'Terça', 'Quarta', 'Quinta', 'Sexta', 'Sábado']
const STATE_LABEL: Record<TournamentInfo['state'], string> = { inscricoes: 'Inscrições abertas', a_decorrer: 'A decorrer', terminado: 'Terminado' }
const pad = (n: number) => String(n).padStart(2, '0')
const list = <T,>(v: unknown): T[] => (Array.isArray(v) ? (v as T[]) : v && typeof v === 'object' ? (Object.values(v) as T[]) : [])

/** Nome de cada ronda a contar do fim (traduzido aqui, não no Lua). */
function roundLabel(round: number, total: number) {
  const fromEnd = total - round
  if (fromEnd === 0) return t('Final')
  if (fromEnd === 1) return t('Meias-finais')
  if (fromEnd === 2) return t('Quartos de final')
  if (fromEnd === 3) return t('Oitavos de final')
  return t('Ronda {0}', round)
}

/** Lua manda {} em vez de [] e omite os campos nil: normaliza tudo. */
function normalize(info: TournamentInfo): TournamentInfo {
  return {
    ...info,
    prizes: list(info.prizes),
    teams: list<TournamentTeam>(info.teams).map(tm => ({ ...tm, players: list(tm.players) })),
    rounds: list<TournamentInfo['rounds'][number]>(info.rounds).map(r => ({ ...r, matches: list<TournamentMatch>(r.matches).sort((x, y) => x.position - y.position) })),
  }
}

/** Aba Torneio: info, equipas, bracket por rondas (3.º lugar à parte) e pódio. Os dados vêm de pvp:tournament:get. */
export function TournamentPage({ run }: Props) {
  const [data, setData] = useState<TournamentInfo | false | null>(null)
  // Pré-visualização no browser: ?stats=1 abre logo nas Estatísticas.
  const [view, setView] = useState<View | null>(() => (new URLSearchParams(window.location.search).get('stats') ? 'stats' : null))
  // Placar ao vivo (evento tournament:live a cada ronda, uma partida de cada vez): por cima do último pvp:tournament:get.
  const [liveNow, setLiveNow] = useState<Record<number, TournamentLive>>({})
  useNuiEvent<TournamentLive | false>('tournament:live', v => { if (v && v.id) setLiveNow(map => ({ ...map, [v.id]: v })) })

  const load = useCallback(() => {
    run('tournament:get').then(res => {
      if (!res.ok) return
      const tour = (res as TournamentData).tournament
      setData(tour ? normalize(tour) : false)
      setLiveNow({}) // os dados acabados de chegar já trazem o placar
    })
  }, [run])

  useEffect(load, [load])
  useNuiEvent('tournament:changed', load) // equipa nova, bracket gerado, resultado...

  if (data === null) return <div className="tn"><div className="tn-card tn-loading" /></div>
  if (data === false) return <Empty />

  const teams: Record<number, TournamentTeam> = {}
  for (const tm of data.teams) teams[tm.id] = tm
  const hasBracket = data.rounds.length > 0
  const podium = data.state === 'terminado' && data.podium ? data.podium : null
  const current: View = view ?? (podium ? 'podium' : hasBracket ? 'bracket' : 'teams')
  // Várias partidas ao mesmo tempo (Antonio, 21/12).
  const lives = (data.lives && data.lives.length ? data.lives : data.live ? [data.live] : []).map(l => liveNow[l.id] ?? l)
  const canWatch = data.canWatch === true

  return (
    <div className="tn">
      <Header info={data} teams={teams} run={run} />
      {lives.map(l => <LiveStrip key={l.id} live={l} canWatch={canWatch} run={run} />)}

      <section className={`tn-card tn-body ${current === 'loadout' ? 'tn-body-clear' : ''}`}>
        <header className="tn-body-head">
          <div className="rb-seg">
            {podium && <button className={current === 'podium' ? 'active' : ''} onClick={() => setView('podium')}>{t('Pódio')}</button>}
            <button className={current === 'bracket' ? 'active' : ''} onClick={() => setView('bracket')}>{t('Bracket')}</button>
            <button className={current === 'teams' ? 'active' : ''} onClick={() => setView('teams')}>{t('Equipas')} · {data.teams.length}</button>
            <button className={current === 'loadout' ? 'active' : ''} onClick={() => setView('loadout')}>{t('Loadout')}</button>
            {data.canStats && <button className={current === 'stats' ? 'active' : ''} onClick={() => setView('stats')}>{t('Estatísticas')}</button>}
          </div>
          {current === 'bracket' && hasBracket && <Legend />}
        </header>

        {current === 'podium' && podium && <Podium podium={podium} teams={teams} prizes={data.prizes} />}
        {current === 'bracket' && (hasBracket
          ? <Bracket info={data} teams={teams} lives={lives} canWatch={canWatch} run={run} />
          : <div className="tn-empty-inline">
              <b>{t('O bracket ainda não foi sorteado.')}</b>
              <span>{t('É sorteado pela staff quando fecharem as inscrições.')}</span>
            </div>)}
        {current === 'teams' && <Teams teams={data.teams} />}
        {/* Réplica do Loadout com tudo desbloqueado, só para as partidas do torneio (server/tournament_loadout.lua). */}
        {current === 'loadout' && <div className="tn-loadout"><LoadoutPage run={run} tournament /></div>}
        {/* Só staff (o servidor também recusa os dados a quem não é). */}
        {current === 'stats' && data.canStats && <TournamentStats run={run} />}
      </section>
    </div>
  )
}

/** Partida do torneio ao vivo (só há uma de cada vez). Casters e staff têm o botão "Assistir". */
/** Pedir para assistir à partida ao vivo (casters e staff): o mesmo que /assistir. */
function useWatch(run: Props['run'], match?: number) {
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState('')
  const watch = () => {
    if (busy) return
    setBusy(true)
    setError('')
    run('tournament:watch', match ? { match } : undefined).then(res => {
      setBusy(false)
      if (!res.ok) setError(res.error ?? t('Não foi possível assistir.'))
    })
  }
  return { busy, error, watch }
}

/** "Ronda 6" ou "Prolongamento · ronda 2" da partida ao vivo; '' antes da 1.ª ronda. */
function liveRound(live: TournamentLive) {
  if (live.round === undefined) return ''
  return live.overtime ? t('Prolongamento · ronda {0}', live.otRound || 1) : t('Ronda {0}', live.round)
}
const hasScore = (live: TournamentLive) => typeof live.scoreA === 'number' && typeof live.scoreB === 'number'

function LiveStrip({ live, canWatch, run }: { live: TournamentLive; canWatch: boolean; run: Props['run'] }) {
  const { busy, error, watch } = useWatch(run, live.id)
  return (
    <section className="tn-card tn-live">
      <span className="tn-live-dot" />
      <span className="tn-live-kicker">{t('Ao vivo')}</span>
      <b className="tn-live-match">
        <span className="mono">P{live.id}</span> {live.a}{' '}
        {hasScore(live) ? <span className="tn-live-score mono" key={`${live.scoreA}-${live.scoreB}`}>{live.scoreA} - {live.scoreB}</span> : <small>vs</small>}
        {' '}{live.b}
      </b>
      {live.playing && liveRound(live) && <span className="tn-live-round">{liveRound(live)}</span>}
      {!live.playing && <span className="tn-live-wait">{t('A aceitar / a escolher o mapa')}</span>}
      {error && <span className="tn-live-error">{error}</span>}
      {canWatch && (
        <button className="btn small tn-live-btn" disabled={busy} onClick={watch}>
          {t('Assistir')}
        </button>
      )}
    </section>
  )
}

function dateText(info: TournamentInfo) {
  if (!info.date) return '—'
  const d = info.date
  return t('{0}, {1}/{2} às {3}:{4}', t(WEEKDAYS[d.wday] ?? ''), pad(d.day), pad(d.month), pad(d.hour), pad(d.min))
}

function Header({ info, teams, run }: { info: TournamentInfo; teams: Record<number, TournamentTeam>; run: Props['run'] }) {
  const mine = info.mine ? teams[info.mine] : undefined
  const startsIn = info.date ? info.date.startsIn : 0
  return (
    <section className="tn-card tn-head">
      <div className="tn-title">
        <span className="tn-icon"><TrophyIcon size={30} /></span>
        <div className="tn-title-text">
          <span className="rb-kicker">{t('Torneio oficial')}</span>
          <b className="tn-name">{info.name}</b>
          <div className="tn-meta">
            <span className="tn-chip">{info.format}</span>
            <span className="tn-chip">{dateText(info)}</span>
            <span className={`tn-chip tn-state ${info.state}`}>{t(STATE_LABEL[info.state])}</span>
            {info.state === 'inscricoes' && startsIn > 0 && <span className="tn-soon">{t('Começa em {0}', timeLeft(startsIn))}</span>}
          </div>
        </div>
      </div>

      <div className="tn-prizes">
        {info.prizes.map(p => (
          <div key={p.place} className={`tn-prize m${p.place}`}>
            <span className="tn-prize-place mono">{p.place}.º</span>
            <span className="tn-prize-text">{t(p.text)}</span>
          </div>
        ))}
      </div>

      <MyTeam info={info} mine={mine} teams={teams} run={run} />
    </section>
  )
}

/** Faixa da equipa do jogador: próximo jogo, eliminada ou campeã. Sem equipa: como se inscrever. */
function MyTeam({ info, mine, teams, run }: { info: TournamentInfo; mine?: TournamentTeam; teams: Record<number, TournamentTeam>; run: Props['run'] }) {
  // Mudar o nome da equipa (só os membros; o servidor confirma e grava). Enter grava, Esc cancela.
  const [editing, setEditing] = useState(false)
  const [draft, setDraft] = useState('')
  const [renameError, setRenameError] = useState('')
  const [saving, setSaving] = useState(false)
  const save = () => {
    if (saving) return
    setSaving(true)
    setRenameError('')
    run('tournament:rename', { nome: draft }).then(res => {
      setSaving(false)
      if (!res.ok) return setRenameError(res.error ?? t('Não foi possível mudar o nome.'))
      setEditing(false) // o bracket e o nome atualizam com tournament:changed
    })
  }
  if (!mine) {
    return (
      <div className="tn-mine none">
        <span>{info.state === 'inscricoes' ? t('Inscrições por ticket no Discord: junta o teu parceiro e inscreve a tua dupla.') : t('Não estás inscrito neste torneio.')}</span>
      </div>
    )
  }
  const podium = info.podium || {}
  const place = podium.first === mine.id ? 1 : podium.second === mine.id ? 2 : podium.third === mine.id ? 3 : 0
  const next = info.next || null
  const total = info.rounds.length
  let status: string
  if (info.state === 'inscricoes') status = t('Inscrita. O bracket é sorteado quando fecharem as inscrições.')
  else if (place && info.state === 'terminado') status = t('Terminou em {0}.º lugar!', place)
  else if (next) {
    const rival = teams[next.a === mine.id ? next.b ?? 0 : next.a ?? 0]
    const where = next.third ? t('3.º lugar') : `${roundLabel(next.round, total)} #${next.position}`
    status = next.state === 'a_jogar' ? t('A jogar agora: {0} contra {1}', where, rival?.name ?? '?')
      : rival ? t('Próximo jogo: {0} contra {1}', where, rival.name) : t('Próximo jogo: {0} (adversário a definir)', where)
  } else if (info.eliminated) status = t('Eliminada. Obrigado por jogares!')
  else status = t('À espera do próximo jogo.')
  return (
    <div className={`tn-mine ${place === 1 ? 'champ' : ''}`}>
      <span className="tn-mine-kicker">{t('A tua equipa')}</span>
      {editing ? (
        <span className="tn-rename-form">
          <input
            autoFocus maxLength={24} value={draft}
            onChange={e => setDraft(e.target.value)}
            onKeyDown={e => { if (e.key === 'Enter') save(); if (e.key === 'Escape') { e.stopPropagation(); setEditing(false) } }}
          />
          <button className="btn small" disabled={saving || draft.trim().length < 3} onClick={save}>{t('Guardar')}</button>
          <button className="btn ghost small" onClick={() => setEditing(false)}>{t('Cancelar')}</button>
          {renameError && <span className="tn-rename-error">{renameError}</span>}
        </span>
      ) : (
        <>
          <b>{mine.name}</b>
          {info.state !== 'terminado' && (
            <button className="tn-rename" title={t('Mudar o nome da equipa')} onClick={() => { setDraft(mine.name); setRenameError(''); setEditing(true) }}>
              <svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" strokeWidth="2" aria-hidden><path d="M4 20h4L19 9l-4-4L4 16z" /><path d="m14 6 4 4" /></svg>
            </button>
          )}
        </>
      )}
      <span className="tn-mine-players">{mine.players.map(p => p.name).join(' · ')}</span>
      <span className="tn-mine-status">{status}</span>
    </div>
  )
}

function Legend() {
  return (
    <div className="tn-legend">
      <span><i className="dot live" />{t('A decorrer')}</span>
      <span><i className="dot win" />{t('Vencedor')}</span>
      <span><i className="dot self" />{t('A tua equipa')}</span>
    </div>
  )
}

interface LiveProps {
  lives: TournamentLive[]
  canWatch: boolean
  run: Props['run']
}

function Bracket({ info, teams, lives, canWatch, run }: { info: TournamentInfo; teams: Record<number, TournamentTeam> } & LiveProps) {
  const total = info.rounds.length
  // Altura de cada "fatia" da primeira ronda: as rondas seguintes ocupam o dobro, para os jogos ficarem a meio dos dois de onde vêm.
  const first = info.rounds[0]?.matches.length ?? 1
  // Altura de cada "fatia" da 1.ª ronda (cartões compactos: o id e o "ao vivo" ficam por cima do cartão).
  const slot = first > 8 ? 62 : first > 4 ? 80 : first > 2 ? 130 : 180
  return (
    <div className="tn-bracket-wrap">
      <div className="tn-bracket">
        {info.rounds.map(r => (
          <div key={r.round} className="tn-round">
            <div className="tn-round-head">{roundLabel(r.round, total)}</div>
            <div className="tn-round-body">
              {r.matches.map(m => (
                <div key={m.id} className={`tn-slot ${r.round < total ? 'feeds' : ''} ${m.position % 2 ? 'top' : 'bottom'}`}
                  style={{ height: slot * 2 ** (r.round - 1) }}>
                  {r.round > 1 && <i className="tn-in" />}
                  <MatchCard match={m} teams={teams} lives={lives} canWatch={canWatch} run={run} />
                </div>
              ))}
            </div>
          </div>
        ))}
        {info.third && (
          <div className="tn-round tn-third">
            <div className="tn-round-head">{t('3.º lugar')}</div>
            <div className="tn-round-body">
              <div className="tn-slot" style={{ height: slot * 2 ** (total - 1) }}>
                <MatchCard match={info.third} teams={teams} lives={lives} canWatch={canWatch} run={run} />
              </div>
            </div>
          </div>
        )}
      </div>
    </div>
  )
}

function MatchCard({ match: m, teams, lives, canWatch, run }: { match: TournamentMatch; teams: Record<number, TournamentTeam> } & LiveProps) {
  const done = m.state === 'terminado' || m.state === 'bye'
  // Partida a decorrer: placar ao vivo; casters e staff clicam no cartão para assistir (como /assistir).
  const now = m.state === 'a_jogar' ? lives.find(l => l.id === m.id) ?? null : null
  const scored = !!now && hasScore(now)
  const watchable = !!now && canWatch // a aceitar / no veto: vê o banimento de mapas e entra no jogo quando começar
  const { busy, error, watch } = useWatch(run, m.id)
  const row = (id: number | undefined, score: number | undefined) => {
    const tm = id ? teams[id] : undefined
    const won = done && m.winner !== undefined && m.winner === id
    const lost = m.state === 'terminado' && id !== undefined && !won
    const absent = !!m.dq && id !== undefined && (m.dq === 'ab' || (m.dq === 'a' ? id === m.a : id === m.b))
    return (
      <div className={`tn-team ${won ? 'won' : ''} ${lost ? 'lost' : ''} ${tm?.self ? 'self' : ''} ${tm ? '' : 'tbd'}`}>
        <span className="tn-team-name">{tm ? tm.name : m.state === 'bye' ? t('Sem adversário') : t('A definir')}</span>
        {absent && <em className="tn-dq">{t('Faltou')}</em>}
        <span className={`tn-score mono ${scored ? 'live' : ''}`} key={scored ? `${score}` : undefined}>
          {(m.state === 'terminado' || scored) && score !== undefined ? score : ''}
        </span>
      </div>
    )
  }
  // Sem adversário (bye): uma linha discreta, sem cartão.
  if (m.state === 'bye') {
    const tm = teams[m.winner ?? m.a ?? m.b ?? 0]
    return (
      <div className={`tn-bye ${tm?.self ? 'self' : ''}`}>
        <span className="tn-bye-name">{tm ? tm.name : '—'}</span>
        <span className="tn-bye-tag">{t('Passa direto')}</span>
      </div>
    )
  }
  return (
    <div
      className={`tn-match ${m.state} ${watchable ? 'watchable' : ''} ${busy ? 'busy' : ''}`}
      onClick={watchable ? watch : undefined}
      title={watchable ? t('Clicar para assistir') : undefined}
      role={watchable ? 'button' : undefined}
    >
      <div className="tn-match-tag">
        <span className="mono">P{m.id}</span>
        {m.state === 'a_jogar' && (
          <span className="tn-live-tag"><i className="tn-live-dot small" />{now && now.playing && liveRound(now) ? liveRound(now) : t('Ao vivo')}</span>
        )}
      </div>
      {row(m.a, scored ? now!.scoreA : m.scoreA)}
      {row(m.b, scored ? now!.scoreB : m.scoreB)}
      {watchable && <div className="tn-watch-hint">{error || t('Clicar para assistir')}</div>}
    </div>
  )
}

function Teams({ teams }: { teams: TournamentTeam[] }) {
  if (teams.length === 0) {
    return (
      <div className="tn-empty-inline">
        <b>{t('Ainda não há equipas inscritas.')}</b>
        <span>{t('Inscrições por ticket no Discord: junta o teu parceiro e inscreve a tua dupla.')}</span>
      </div>
    )
  }
  return (
    <div className="tn-teams">
      {teams.map((tm, i) => (
        <div key={tm.id} className={`tn-team-card ${tm.self ? 'self' : ''}`}>
          <div className="tn-team-card-head">
            <span className="tn-seed mono">{tm.seed ?? i + 1}</span>
            <b>{tm.name}</b>
            {tm.self && <span className="tn-you">{t('A tua equipa')}</span>}
          </div>
          {tm.players.map((p, j) => (
            <div key={j} className="tn-player">
              <Avatar src={p.avatar} name={p.name} size={28} />
              <span className="tn-player-name">{p.name}</span>
              <span className="tn-player-id mono">{p.pid ? `#${p.pid}` : t('Discord')}</span>
            </div>
          ))}
        </div>
      ))}
    </div>
  )
}

function Podium({ podium, teams, prizes }: { podium: { first?: number; second?: number; third?: number }; teams: Record<number, TournamentTeam>; prizes: TournamentInfo['prizes'] }) {
  const places = [
    { place: 2, id: podium.second },
    { place: 1, id: podium.first },
    { place: 3, id: podium.third },
  ]
  return (
    <div className="tn-podium">
      {places.map(({ place, id }) => {
        const tm = id ? teams[id] : undefined
        const prize = prizes.find(p => p.place === place)
        return (
          <div key={place} className={`tn-step m${place} ${tm?.self ? 'self' : ''}`}>
            <div className="tn-step-team">
              <div className="tn-step-avatars">{tm?.players.map((p, j) => <Avatar key={j} src={p.avatar} name={p.name} size={place === 1 ? 52 : 44} />)}</div>
              <b className="tn-step-name">{tm ? tm.name : '—'}</b>
              <span className="tn-step-players">{tm ? tm.players.map(p => p.name).join(' · ') : ''}</span>
            </div>
            <div className="tn-step-block">
              <span className="tn-step-place mono">{place}</span>
              {prize && <span className="tn-step-prize">{t(prize.text)}</span>}
            </div>
          </div>
        )
      })}
    </div>
  )
}

function Empty() {
  return (
    <div className="tn">
      <div className="tn-card tn-empty">
        <span className="tn-icon big"><TrophyIcon size={44} /></span>
        <b>{t('Ainda não há nenhum torneio marcado.')}</b>
        <span>{t('Inscrições por ticket no Discord: junta o teu parceiro e inscreve a tua dupla.')}</span>
        <span className="muted small">{t('Quando a staff abrir um torneio, as equipas e o bracket aparecem aqui.')}</span>
      </div>
    </div>
  )
}
