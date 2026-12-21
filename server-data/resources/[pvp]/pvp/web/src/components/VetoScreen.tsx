import { useEffect } from 'react'
import { Avatar } from './Avatar'
import { t } from '../i18n'
import { formatClock, useNow } from '../hooks/useNow'
import type { Match, Mode, Result, Side } from '../types'
import { RankBadge } from './RankBadge'

const SIDE: Record<Side, string> = { attackers: 'Atacantes', defenders: 'Defensores' }
const SIDE_LABEL = new Proxy(SIDE, { get: (o, k: Side) => t(o[k]) }) // traduzido a cada leitura

interface Props {
  match: Match
  modes: Mode[]
  selfId: number
  run: (event: string, data?: object) => Promise<Result>
}

/** Som curto e discreto quando passa a ser a vez da minha equipa (WebAudio, sem ficheiros). */
function turnPing() {
  try {
    const Ctx = window.AudioContext || (window as unknown as { webkitAudioContext: typeof AudioContext }).webkitAudioContext
    const ctx = new Ctx(), t0 = ctx.currentTime
    for (const [freq, at] of [[660, 0], [990, 0.09]] as const) {
      const o = ctx.createOscillator(), g = ctx.createGain()
      o.type = 'sine'; o.frequency.value = freq
      g.gain.setValueAtTime(0.0001, t0 + at)
      g.gain.exponentialRampToValueAtTime(0.06, t0 + at + 0.02)
      g.gain.exponentialRampToValueAtTime(0.0001, t0 + at + 0.18)
      o.connect(g).connect(ctx.destination)
      o.start(t0 + at); o.stop(t0 + at + 0.2)
    }
    setTimeout(() => ctx.close(), 600)
  } catch { /* sem áudio: fica só o visual */ }
}

/** Escolha de mapa: 5 mapas e 2 rondas de banimento, uma por equipa. Em cada ronda, cada jogador da equipa vota em até
 *  2 mapas e os 2 mais votados são banidos (empate: sorteio). Sobra 1 mapa. */
export function VetoScreen({ match, modes, selfId, run }: Props) {
  const now = useNow()
  const left = match.deadline - now
  // Caster/staff a ver (match.watching): só a ver, sem equipa; no torneio com o nome de cada equipa.
  const watching = match.watching === true
  const sideName = (side: Side) => match.labels?.[side] || SIDE_LABEL[side]
  const myTurn = !watching && match.phase === 'veto' && match.turn === match.myTeam
  const modeLabel = modes.find(m => m.id === match.mode)?.label ?? match.mode
  // Vez de banir: "mine" (a minha equipa) ou "theirs" (a adversária); vazio fora do veto.
  const turnState = match.phase === 'veto' && !watching ? (myTurn ? 'mine' : 'theirs') : ''
  useEffect(() => { if (myTurn) turnPing() }, [myTurn])

  let headline: string
  if (watching && match.phase === 'accept') headline = t('À espera que os jogadores aceitem · {0}/{1}', match.accepted ?? 0, match.total ?? 0)
  else if (watching && match.phase === 'veto') headline = t('{0} a banir', sideName(match.turn!))
  else if (match.phase === 'draw') headline = t('Sorteio: {0} banem primeiro', sideName(match.firstBan))
  else if (match.phase === 'ready') headline = t('Mapa escolhido')
  else if (myTurn) headline = t('A tua equipa vota para banir')
  else headline = t('{0} a banir', SIDE_LABEL[match.turn!])

  // Rondas: uma por equipa, a começar pela sorteada.
  const done = match.turnsDone ?? 0
  const second: Side = match.firstBan === 'attackers' ? 'defenders' : 'attackers'
  const order: Side[] = Array.from({ length: Math.max(1, match.turns ?? 2) }, (_, i) => (i % 2 === 0 ? match.firstBan : second))
  const perPlayer = match.votesPerPlayer ?? 2
  const banCount = match.bansThisTurn ?? 2
  const myVotes = match.maps.filter(m => m.votes?.includes(selfId)).length
  const names = new Map((match.teams[match.myTeam] ?? []).map(p => [p.id, p.name]))
  const stepState = (i: number) => (i < done || match.phase === 'ready' ? 'done' : i === done && match.phase === 'veto' ? 'active' : '')

  const team = (side: Side) => (
    <div className={`veto-team ${side} ${side === match.myTeam ? 'mine' : ''} ${match.turn === side ? 'turn' : ''}`}>
      <div className="veto-team-head">
        <span>{sideName(side)}</span>
        {side === match.myTeam && <span className="tag">{t('A tua equipa')}</span>}
      </div>
      {match.teams[side].map(p => (
        <div key={p.id} className={`veto-player ${p.id === selfId ? 'self' : ''}`}>
          <Avatar src={p.avatar} name={p.name} size={26} />
          <span>{p.name}</span>
          <RankBadge rank={p.rank} size={26} />
        </div>
      ))}
    </div>
  )

  return (
    <div className={`veto ${turnState ? 'turn-' + turnState : ''} my-${match.myTeam}`}>
      <header className="veto-head">
        <div className="eyebrow">
          {watching ? t('A assistir · {0}', modeLabel) : t('Partida encontrada · {0}', modeLabel)}
          {watching && <button className="btn ghost small veto-leave" onClick={() => run('match:unwatch')}>{t('Sair')}</button>}
        </div>
        {turnState ? (
          <div key={turnState} className={`veto-banner ${turnState}`}>
            <span className="veto-banner-text">{turnState === 'mine' ? t('A tua equipa está a banir') : t('A equipa adversária está a banir…')}</span>
            <span className={`veto-banner-clock mono ${left < 5000 ? 'urgent' : ''}`}>{formatClock(left)}</span>
            {turnState === 'mine' && <span className="veto-banner-hint">{t('Vota em até {0} mapas · os {2} mais votados são banidos · {1} / {0} votos usados', perPlayer, myVotes, banCount)}</span>}
          </div>
        ) : (
          <>
            <h2>{headline}</h2>
            <div className="veto-clock mono">{formatClock(left)}</div>
          </>
        )}
        <div className={`veto-steps ${match.phase === 'draw' ? 'drawing' : ''}`}>
          {order.map((side, i) => (
            <div key={i} className={`veto-step ${side} ${stepState(i)}`}>
              <span className="mono">{t('{0}.º', i + 1)}</span> {t('Ronda de banimento · {0}', sideName(side))}
              {side === match.myTeam && t(' (tu)')}
            </div>
          ))}
        </div>
      </header>

      <div className="veto-body">
        {team('attackers')}

        <div className="veto-maps">
          {match.maps.map(map => {
            const banned = !!map.bannedBy
            const selected = match.phase === 'ready' && match.map === map.id
            const clickable = myTurn && !banned
            const voters = map.votes ?? []
            const mine = voters.includes(selfId)
            return (
              <button
                key={map.id}
                className={`map-card ${banned ? 'banned' : ''} ${selected ? 'selected' : ''} ${clickable ? 'clickable' : ''} ${mine ? 'voted' : ''}`}
                disabled={!clickable}
                onClick={() => run('match:ban', { map: map.id })}
                style={{
                  // Se maps/<id>.webp (na raiz do resource, tirada com /pvpmapa) não existir, só a camada de gradiente aparece.
                  backgroundImage: `linear-gradient(180deg, transparent 35%, rgba(6,8,11,.95)), url(../../maps/${map.id}.webp), linear-gradient(160deg, ${map.color}, #0b0e13 80%)`,
                }}
              >
                <div className="map-info">
                  <div className="map-label">{t(map.label)}</div>
                  <div className="map-desc">{t(map.description)}</div>
                </div>
                {banned && <div className="map-stamp">{t('Banido · {0}', sideName(map.bannedBy!))}</div>}
                {selected && <div className="map-stamp pick">{t('A jogar')}</div>}
                {clickable && voters.length > 0 && (
                  <div className="map-votes">
                    <b className="mono">{voters.length}</b>
                    <span>{voters.map(id => names.get(id) ?? '?').join(', ')}</span>
                  </div>
                )}
                {clickable && <div className="map-hover">{t(mine ? 'Tirar voto' : 'Votar para banir')}</div>}
              </button>
            )
          })}
        </div>

        {team('defenders')}
      </div>
    </div>
  )
}
