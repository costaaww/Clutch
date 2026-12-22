import { Avatar } from './Avatar'
import { RankBadge } from './RankBadge'
import { t } from '../i18n'
import type { GamePlayer, GameState, Side } from '../types'

const SIDE: Record<Side, string> = { attackers: 'Atacantes', defenders: 'Defensores' }
const other = (side: Side): Side => (side === 'attackers' ? 'defenders' : 'attackers')

/** Coluna de uma equipa no TAB: cabeçalho com a cor da equipa e os vivos, e uma linha por jogador. */
const CrownIcon = () => (
  <svg viewBox="0 0 24 24" width="16" height="16" fill="currentColor" aria-hidden="true">
    <path d="M3 8.5 7.5 12 12 5l4.5 7L21 8.5 19 18H5L3 8.5Zm2.2 11h13.6v1.8H5.2z" />
  </svg>
)

function TeamColumn({ side, players, mine, money, me, flip, top }: { side: Side; players: GamePlayer[]; mine: boolean; money: boolean; me?: number; flip: boolean; top?: number }) {
  const sorted = [...players].sort((a, b) => b.kills - a.kills || a.deaths - b.deaths)
  const alive = players.filter(p => p.alive !== false && !p.left).length
  return (
    <section className={`sb-team ${side} ${mine ? 'mine' : 'enemy'} ${money ? 'with-money' : ''} ${flip ? 'flip' : ''}`}>
      <div className="sb-team-head">
        <span className="sb-team-name">{t(SIDE[side])}</span>
        <span className="sb-team-tag">{t(mine ? 'A tua equipa' : 'Adversários')}</span>
        <span className="sb-alive" title={t('{0} vivos', alive)}>
          {players.map((p, i) => <i key={p.id} className={i < alive ? 'on' : ''} />)}
          <b className="mono">{alive}/{players.length}</b>
        </span>
      </div>
      <div className="sb-cols">
        <span>{t('Jogador')}</span>
        {money && <span title={t(mine ? 'Dinheiro atual' : 'Dinheiro no início da ronda')}>$</span>}
        <span title={t('Abates')}>K</span><span title={t('Assistências')}>A</span><span title={t('Mortes')}>D</span>
      </div>
      <div className="sb-rows">
        {sorted.map((p, i) => {
          const dead = p.alive === false || !!p.left
          return (
            <div key={p.id} className={`sb-row ${dead ? 'dead' : ''} ${p.id === me ? 'me' : ''}`} style={{ animationDelay: `${60 + i * 35}ms` }}>
              <span className="sb-player">
                <span className="sb-avatar">
                  <Avatar src={p.avatar} name={p.name} size={34} />
                  {dead && <span className="sb-x" aria-label={t('Morto')}>✕</span>}
                </span>
                {p.rank && <span className="sb-rank" title={t(p.rank.name)}><RankBadge rank={p.rank} size={26} /></span>}
                <span className="sb-name">{p.name}</span>
                {p.id === top && <span className="sb-crown" title={t('Mais abates da partida')}><CrownIcon /></span>}
                {p.id === me && <em className="sb-chip me">{t('Tu')}</em>}
                {p.left && <em className="sb-chip">{t('Saiu')}</em>}
              </span>
              {money && <span className="mono sb-money">{p.money !== undefined ? `$${p.money}` : '—'}</span>}
              <span className="mono sb-k">{p.kills}</span>
              <span className="mono sb-a">{p.assists}</span>
              <span className="mono sb-d">{p.deaths}</span>
            </div>
          )
        })}
      </div>
    </section>
  )
}

/** Tabela da partida (tecla TAB): mapa e ronda no topo, marcador ao centro e as duas equipas lado a lado
 *  (a tua à esquerda). Dinheiro: colegas ao vivo, adversários no início da ronda (como manda o servidor). */
export function Scoreboard({ game, roundText }: { game: GameState; roundText: string }) {
  const mine = game.myTeam
  const enemy = other(mine)
  const tour = game.tournament
  const money = !tour
  const pips = Math.min(game.roundsToWin, 16)
  // Coroa para quem tem mais abates na partida (só se for o único com esse número).
  const all = [...game.teams.attackers, ...game.teams.defenders]
  const best = Math.max(0, ...all.map(p => p.kills))
  const leaders = all.filter(p => p.kills === best)
  const top = best > 0 && leaders.length === 1 ? leaders[0].id : undefined
  const pipRow = (side: Side) => (
    <div className={`sb-pips ${side}`}>
      {Array.from({ length: pips }, (_, i) => <i key={i} className={i < game.score[side] ? 'on' : ''} />)}
    </div>
  )
  return (
    <div className="sb-v2-wrap">
      <div className={`sb-v2 mine-${mine}`}>
        <header className="sb-top">
          <div className="sb-map">
            <small>{t('Mapa')}</small>
            <b>{t(game.map)}</b>
          </div>
          <div className="sb-score">
            <div className={`sb-score-side ${mine}`}>
              <b className="sb-num">{game.score[mine]}</b>
              {pipRow(mine)}
            </div>
            <span className="sb-vs">VS</span>
            <div className={`sb-score-side ${enemy} right`}>
              <b className="sb-num">{game.score[enemy]}</b>
              {pipRow(enemy)}
            </div>
          </div>
          <div className="sb-round">
            <small>{game.mode}</small>
            <b>{tour ? roundText : t('Ronda {0}', game.round)}</b>
            {!tour && <small>{t('Até {0}', game.roundsToWin)}</small>}
          </div>
        </header>
        <div className="sb-teams">
          <TeamColumn side={mine} players={game.teams[mine]} mine money={money} me={game.myId} flip={false} top={top} />
          <TeamColumn side={enemy} players={game.teams[enemy]} mine={false} money={money} me={game.myId} flip top={top} />
        </div>
        {money && <footer className="sb-foot">{t('$ da tua equipa ao vivo · $ dos adversários no início da ronda')}</footer>}
      </div>
    </div>
  )
}
