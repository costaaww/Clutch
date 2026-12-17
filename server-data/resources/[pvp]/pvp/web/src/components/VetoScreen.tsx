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

/** Escolha de mapa: três mapas, cada equipa bane um, o restante é jogado. */
export function VetoScreen({ match, modes, selfId, run }: Props) {
  const now = useNow()
  const left = match.deadline - now
  const myTurn = match.phase === 'veto' && match.turn === match.myTeam
  const modeLabel = modes.find(m => m.id === match.mode)?.label ?? match.mode

  let headline: string
  if (match.phase === 'draw') headline = t('Sorteio: {0} banem primeiro', SIDE_LABEL[match.firstBan])
  else if (match.phase === 'ready') headline = t('Mapa escolhido')
  else if (myTurn) headline = t('A tua equipa bane um mapa')
  else headline = t('{0} a banir', SIDE_LABEL[match.turn!])

  // Turnos: 1.º banimento = equipa sorteada, 2.º = a outra.
  const bans = match.maps.filter(m => m.bannedBy).length
  const order: Side[] = [match.firstBan, match.firstBan === 'attackers' ? 'defenders' : 'attackers']
  const stepState = (i: number) => (i < bans ? 'done' : i === bans && match.phase === 'veto' ? 'active' : '')

  const team = (side: Side) => (
    <div className={`veto-team ${side} ${side === match.myTeam ? 'mine' : ''} ${match.turn === side ? 'turn' : ''}`}>
      <div className="veto-team-head">
        <span>{SIDE_LABEL[side]}</span>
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
    <div className="veto">
      <header className="veto-head">
        <div className="eyebrow">{t('Partida encontrada · {0}', modeLabel)}</div>
        <h2>{headline}</h2>
        <div className={`veto-clock mono ${left < 5000 && match.phase === 'veto' ? 'urgent' : ''}`}>{formatClock(left)}</div>
        <div className={`veto-steps ${match.phase === 'draw' ? 'drawing' : ''}`}>
          {order.map((side, i) => (
            <div key={side} className={`veto-step ${side} ${stepState(i)}`}>
              <span className="mono">{t('{0}.º', i + 1)}</span> {t('Banimento · {0}', SIDE_LABEL[side])}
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
            return (
              <button
                key={map.id}
                className={`map-card ${banned ? 'banned' : ''} ${selected ? 'selected' : ''} ${clickable ? 'clickable' : ''}`}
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
                {banned && <div className="map-stamp">{t('Banido · {0}', SIDE_LABEL[map.bannedBy!])}</div>}
                {selected && <div className="map-stamp pick">{t('A jogar')}</div>}
                {clickable && <div className="map-hover">{t('Banir')}</div>}
              </button>
            )
          })}
        </div>

        {team('defenders')}
      </div>
    </div>
  )
}
