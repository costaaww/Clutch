import { Avatar } from './Avatar'
import { t } from '../i18n'
import { formatClock, useNow } from '../hooks/useNow'
import { CombatReport } from './CombatReport'
import type { CombatReport as Report, GamePlayer, GameState, KillFeed, Result, Side, Vitals, WeaponSlot, StormInfo } from '../types'
import { BuyMenu, ItemIcon, weaponImage } from './BuyMenu'
import { keyOf, useBinds } from '../binds'
import { useEffect, useState } from 'react'
import { goSound, warmAudio } from '../pages/ShopPage'

const SIDE: Record<Side, string> = { attackers: 'Atacantes', defenders: 'Defensores' }
export const SIDE_LABEL = new Proxy(SIDE, { get: (o, k: Side) => t(o[k]) }) // traduzido a cada leitura
export const otherSide = (side: Side): Side => (side === 'attackers' ? 'defenders' : 'attackers')

interface Props {
  game: GameState
  /** Nome do colega observado depois de morrer. */
  spectating: string | null
  kills: KillFeed[]
  scoreboard: boolean
  outside: boolean
  buyOpen: boolean
  /** Arma na mão (realça a ranhura 1 ou 2). */
  slot: WeaponSlot | null
  vitals: Vitals
  /** Vida e colete dos colegas por server id. */
  mates: Record<string, { hp: number; armour: number }>
  /** Tempestade: fase e fim da fase (Date.now()); null fora do modo tempestade. */
  storm: (StormInfo & { until: number }) | null
  /** Relatório de combate da ronda (ao morrer ou no fim da ronda). */
  combat: (Report & { until?: number }) | null
  run: (event: string, data?: object) => Promise<Result>
}

/** Painel dos colegas (canto superior esquerdo): avatar, nome, colete e vida. Sem colegas (1v1) não aparece. */
function TeamPanel({ players, me, mates, spectating }: { players: GamePlayer[]; me: number; mates: Props['mates']; spectating: string | null }) {
  const list = players.filter(p => p.id !== me)
  if (list.length === 0) return null
  return (
    <div className="mates">
      {list.map(p => {
        const dead = p.alive === false || !!p.left
        const v = mates[String(p.id)] ?? { hp: dead ? 0 : 100, armour: 0 }
        const hp = dead ? 0 : Math.max(0, Math.min(100, v.hp))
        const armour = dead ? 0 : Math.max(0, Math.min(100, v.armour))
        return (
          <div key={p.id} className={`mate ${dead ? 'dead' : ''} ${spectating === p.name ? 'watched' : ''}`}>
            <div className="mate-avatar">
              <Avatar src={p.avatar} name={p.name} size={30} />
              {dead && <span className="mate-x" aria-label={t('Morto')}>✕</span>}
            </div>
            <div className="mate-info">
              <span className="mate-name">{p.name}</span>
              <div className="mate-bar armour" title={t('Colete')}><i style={{ width: `${armour}%` }} /></div>
              <div className="mate-bar hp" title={t('Vida')}><i style={{ width: `${hp}%` }} /></div>
            </div>
          </div>
        )
      })}
    </div>
  )
}


const WeaponIcon = ({ id }: { id: string }) => <img className="w-icon" src={weaponImage(id)} alt="" draggable={false} />


/** Tabela K/D/A de uma equipa (TAB e ecrã de resultado). money = mostra a coluna do dinheiro (só na partida). */
export function TeamTable({ side, players, mine, money = false, me, score }: { side: Side; players: GamePlayer[]; mine: boolean; money?: boolean; me?: number; score?: number }) {
  const sorted = [...players].sort((a, b) => b.kills - a.kills || a.deaths - b.deaths)
  return (
    <div className={`team-table ${side} ${money ? 'with-money' : ''}`}>
      <div className="team-table-head">
        <span className="team-title">
          {score !== undefined && <b className="team-score mono">{score}</b>}
          {SIDE_LABEL[side]}{mine && <small>{t(' · a tua equipa')}</small>}
        </span>
        {money && <span className="mono" title={t(mine ? 'Dinheiro atual' : 'Dinheiro no início da ronda')}>$</span>}
        <span className="mono">K</span><span className="mono">D</span><span className="mono">A</span>
      </div>
      {sorted.map(p => (
        <div key={p.id} className={`team-row ${p.alive === false || p.left ? 'dead' : ''} ${p.id === me ? 'me' : ''}`}>
          <span className="team-name">
            <Avatar src={p.avatar} name={p.name} size={24} />
            {p.name}
            {p.mvp && <em className="tag mvp">MVP</em>}
            {p.left && <em className="tag">{t('Saiu')}</em>}
          </span>
          {money && <span className="mono money">{p.money !== undefined ? `$${p.money}` : '—'}</span>}
          <span className="mono">{p.kills}</span><span className="mono">{p.deaths}</span><span className="mono">{p.assists}</span>
        </div>
      ))}
    </div>
  )
}

/** HUD da partida: marcador, relógio, vivos, killfeed, consumíveis, dinheiro, menu de compra e TAB. */
/** Por baixo do minimapa: fase da tempestade e quanto falta para a zona fechar (ou acabar de fechar). */
function StormTimer({ storm, now }: { storm: StormInfo & { until: number }; now: number }) {
  const left = storm.until - now
  let label: string
  if (storm.phase === 0) label = t('Tempestade')
  else if (storm.closed) label = t('Zona fechada')
  else if (storm.shrinking) label = t('A zona está a fechar')
  else label = t('A zona fecha em')
  return (
    <div className={`storm-timer ${storm.shrinking || storm.closed ? 'shrinking' : ''}`}>
      <div className="storm-pips">
        {Array.from({ length: storm.phases }, (_, i) => (
          <span key={i} className={`storm-pip ${i + 1 < storm.phase || storm.closed ? 'done' : i + 1 === storm.phase ? 'now' : ''}`} />
        ))}
      </div>
      <div className="storm-row">
        <span className="storm-label">{label}</span>
        {storm.phase > 0 && !storm.closed && <b className="storm-clock">{formatClock(left)}</b>}
      </div>
      {storm.phase > 0 && <small className="storm-dmg">{t('Fora da zona: {0} de vida/s', storm.damage)}</small>}
    </div>
  )
}

export function GameHud({ game, kills, scoreboard, outside, spectating, mates, storm, combat, buyOpen, slot, vitals, run }: Props) {
  const now = useNow()
  const binds = useBinds()
  const left = game.deadline - now
  const mine = game.myTeam
  // Fim da contagem: o som e o "LUTA!" saem no instante exato em que o "1" desaparece (mesmo prazo que a contagem).
  const [go, setGo] = useState(0)
  useEffect(() => {
    if (game.phase !== 'buy') return
    const wait = game.deadline - Date.now()
    if (wait <= 0) return
    const warm = setTimeout(warmAudio, Math.max(0, wait - 3500))
    const fire = setTimeout(() => { goSound(); setGo(Date.now()) }, wait)
    return () => { clearTimeout(warm); clearTimeout(fire) }
  }, [game.phase, game.round, game.deadline])
  useEffect(() => {
    if (!go) return
    const id = setTimeout(() => setGo(0), 750)
    return () => clearTimeout(id)
  }, [go])
  const enemy = otherSide(mine)
  const eco = game.economy

  // Fotos quadradas lado a lado (como no CS2); quem morreu ou saiu fica a preto e branco.
  const roster = (side: Side, right = false) => {
    const alive = game.teams[side].filter(p => p.alive && !p.left).length
    return (
      <div className={`hud-team ${side} ${right ? 'right' : ''}`}>
        <div className="hud-faces">
          {game.teams[side].map(p => (
            <span key={p.id} className={`hud-face ${p.alive && !p.left ? '' : 'dead'}`} title={p.name}><Avatar src={p.avatar} name={p.name} size={40} /></span>
          ))}
        </div>
        <span className="hud-alive">{t(alive === 1 ? '{0} vivo' : '{0} vivos', alive)}</span>
      </div>
    )
  }

  let banner: { title: string; sub: string; cls: string } | null = null
  if (game.phase === 'buy') {
    const weapon = eco.canBuy ? t('Carrega em {0} para comprar', keyOf(binds, 'buy', 'B')) : t('Fase de compra')
    banner = game.swapped
      ? { title: t('Troca de lados'), sub: t('Agora és {0} · {1}', SIDE_LABEL[mine].toLowerCase(), weapon), cls: '' }
      : { title: t('Ronda {0}', game.round), sub: weapon, cls: '' }
  } else if (game.phase === 'end' && game.roundWinner) {
    const won = game.roundWinner === mine
    banner = { title: t(won ? 'Ronda ganha' : 'Ronda perdida'), sub: t('{0} venceram a ronda', SIDE_LABEL[game.roundWinner]), cls: won ? 'win' : 'loss' }
  }

  return (
    <div className="hud">
      <div className="hud-top">
        {roster(mine)}
        <div className={`hud-score ${mine}`}>
          <b>{game.score[mine]}</b>
          <small>{SIDE_LABEL[mine]}</small>
        </div>
        <div className="hud-center">
          <div className={`hud-clock mono ${game.phase === 'live' && left < 10000 ? 'urgent' : ''}`}>{formatClock(left)}</div>
        </div>
        <div className={`hud-score ${enemy}`}>
          <b>{game.score[enemy]}</b>
          <small>{SIDE_LABEL[enemy]}</small>
        </div>
        {roster(enemy, true)}
      </div>

      {storm && <StormTimer storm={storm} now={now} />}
      {combat && (spectating || game.phase === 'end') && (!combat.until || now < combat.until) && (
        <CombatReport report={combat} top={storm ? 430 : 200} />
      )}

      <div className={`killfeed ${storm ? 'below-map' : ''}`}>
        {kills.map(k => {
          const w = k.weapon ? eco.catalog.find(c => c.label === k.weapon) : undefined
          return (
            <div key={k.key} className={`kill ${k.mine ? 'mine' : ''}`}>
              {k.killer && <span className={`kill-name ${k.killerSide}`}>{k.killer}</span>}
              <span className="kill-weapon">
                {w ? <WeaponIcon id={w.id} /> : k.weapon ? <span>{t(k.weapon)}</span> : <SkullIcon />}
                {k.headshot && <HeadshotIcon />}
              </span>
              <span className={`kill-name ${k.victimSide}`}>{k.victim}</span>
            </div>
          )
        })}
      </div>


      <TeamPanel players={game.teams[mine]} me={game.myId ?? -1} mates={mates} spectating={spectating} />

      {spectating && (
        <div className="spectate-bar">
          <small>{t('A observar')}</small>
          <b>{spectating}</b>
          <span className="muted small">{t('Clique esquerdo / direito para trocar')}</span>
        </div>
      )}

      {outside && <div className="zone-warning">{t('Fora da zona — volta para dentro!')}</div>}

      {banner && !buyOpen && !(game.phase === 'buy' && left <= 3000) && ( // nos últimos 3 s fica só a contagem
        <div className={`hud-banner ${banner.cls}`} key={`${game.round}-${game.phase}`}>
          <h2>{banner.title}</h2>
          <p>{banner.sub}</p>
        </div>
      )}

      {/* Últimos 3 s da fase de compra: 3, 2, 1 (o som e o "LUTA!" saem quando o 1 desaparece). */}
      {game.phase === 'buy' && left > 0 && left <= 3000 && (
        (() => {
          const n = Math.ceil(left / 1000)
          return (
            <div className="round-countdown" key={n}><b>{n}</b></div>
          )
        })()
      )}

      {go > 0 && <div className="round-go" key={go}><b>{t('LUTA!')}</b></div>}

      {buyOpen && eco.canBuy && <BuyMenu economy={eco} items={game.items} run={run} />}

      {/* Em baixo, como no Valorant: vida e colete à esquerda, consumíveis ao centro, armas e munição à direita. */}
      <div className="vitals">
        <div className="vital-hp">
          <b className="mono">{vitals.hp}</b>
          <div className="vital-bar"><i style={{ width: `${vitals.hp}%` }} /></div>
        </div>
        <div className={`vital-armour ${vitals.armour > 0 ? '' : 'none'}`}>
          <ItemIcon id="vest" />
          <b className="mono">{vitals.armour}</b>
        </div>
      </div>

      <div className="abilities">
        {game.items.map(i => (
          <div key={i.id} className={`ability ${i.count === 0 ? 'empty' : ''}`} title={t(i.label)}>
            <ItemIcon id={i.id} />
            <div className="charges">
              {Array.from({ length: i.max }, (_, n) => <span key={n} className={n < i.count ? 'on' : ''} />)}
            </div>
            <kbd>{keyOf(binds, i.id, i.key)}</kbd>
          </div>
        ))}
      </div>

      <div className="arsenal">
        <div className="ammo">
          {vitals.clip !== undefined && (
            <>
              <b className="mono">{vitals.clip}</b>
              <span className="mono">/ {vitals.reserve ?? 0}</span>
            </>
          )}
        </div>
        {([['1', 'primary'], ['2', 'pistol'], ['3', 'knife']] as const).map(([key, id]) => {
          const weapon = id === 'knife' ? 'knife' : eco[id]
          return (
            <div key={key} className={`arm ${slot === id ? 'active' : ''} ${weapon ? '' : 'empty'}`}>
              <kbd>{keyOf(binds, id, key)}</kbd>
              {weapon ? <WeaponIcon id={weapon} /> : <span className="arm-none">{id === 'primary' ? t('Sem arma principal') : '—'}</span>}
            </div>
          )
        })}
      </div>

      {scoreboard && (
        <div className="scoreboard">
          <div className="scoreboard-head">
            <span>{t(game.map)}</span>
            <span>{t('Ronda {0} · até {1}', game.round, game.roundsToWin)}</span>
          </div>
          <TeamTable side={mine} players={game.teams[mine]} mine money me={game.myId} score={game.score[mine]} />
          <TeamTable side={enemy} players={game.teams[enemy]} mine={false} money me={game.myId} score={game.score[enemy]} />
        </div>
      )}
    </div>
  )
}

/** Headshot no feed: mira com ponto. */
const HeadshotIcon = () => (
  <svg className="kill-hs" viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" strokeWidth="2" aria-label="Headshot">
    <circle cx="12" cy="12" r="7" /><path d="M12 2v5M12 17v5M2 12h5M17 12h5" /><circle cx="12" cy="12" r="1.5" fill="currentColor" />
  </svg>
)

/** Morte sem autor (zona, queda...). */
const SkullIcon = () => (
  <svg viewBox="0 0 24 24" width="16" height="16" fill="currentColor" aria-hidden="true">
    <path d="M12 2C7 2 3.5 5.6 3.5 10.2c0 2.6 1.1 4.4 2.5 5.6V19a1 1 0 0 0 1 1h2v-2h1.5v2h3v-2H15v2h2a1 1 0 0 0 1-1v-3.2c1.4-1.2 2.5-3 2.5-5.6C20.5 5.6 17 2 12 2Zm-3.5 11a2 2 0 1 1 0-4 2 2 0 0 1 0 4Zm7 0a2 2 0 1 1 0-4 2 2 0 0 1 0 4Z" />
  </svg>
)