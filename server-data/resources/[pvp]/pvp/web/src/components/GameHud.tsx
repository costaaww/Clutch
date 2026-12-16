import { t } from '../i18n'
import type { ReactNode } from 'react'
import { formatClock, useNow } from '../hooks/useNow'
import type { GamePlayer, GameState, KillFeed, Result, Side, Vitals, WeaponSlot } from '../types'
import { BuyMenu, weaponImage } from './BuyMenu'

const SIDE: Record<Side, string> = { attackers: 'Atacantes', defenders: 'Defensores' }
export const SIDE_LABEL = new Proxy(SIDE, { get: (o, k: Side) => t(o[k]) }) // traduzido a cada leitura
export const otherSide = (side: Side): Side => (side === 'attackers' ? 'defenders' : 'attackers')

interface Props {
  game: GameState
  /** Hitmarker atual: kill = abate confirmado pelo servidor. */
  hit: { key: number; kill: boolean } | null
  /** Nome do colega observado depois de morrer. */
  spectating: string | null
  kills: KillFeed[]
  scoreboard: boolean
  outside: boolean
  buyOpen: boolean
  /** Arma na mão (realça a ranhura 1 ou 2). */
  slot: WeaponSlot | null
  vitals: Vitals
  run: (event: string, data?: object) => Promise<Result>
}


const WeaponIcon = ({ id }: { id: string }) => <img className="w-icon" src={weaponImage(id)} alt="" draggable={false} />

/** Símbolos dos consumíveis (não há ícones do jogo para estes). */
const ITEM_GLYPH: Record<string, ReactNode> = {
  adrenaline: <path d="M13 2 4 14h7l-1 8 9-12h-7z" />,
  vest: <path d="M12 2 4 5v6c0 5 3.4 9.4 8 11 4.6-1.6 8-6 8-11V5z" />,
  medkit: <path d="M9 3h6v6h6v6h-6v6H9v-6H3V9h6z" />,
}
const ItemIcon = ({ id }: { id: string }) => (
  <svg viewBox="0 0 24 24" className="i-icon" aria-hidden>{ITEM_GLYPH[id] ?? <circle cx="12" cy="12" r="8" />}</svg>
)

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
            <i className="team-dot" />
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
export function GameHud({ game, hit, kills, scoreboard, outside, spectating, buyOpen, slot, vitals, run }: Props) {
  const now = useNow()
  const left = game.deadline - now
  const mine = game.myTeam
  const enemy = otherSide(mine)
  const eco = game.economy

  const pips = (side: Side) => (
    <div className={`pips ${side}`}>
      {game.teams[side].map(p => <span key={p.id} className={`pip ${p.alive && !p.left ? 'alive' : ''}`} />)}
    </div>
  )

  let banner: { title: string; sub: string; cls: string } | null = null
  if (game.phase === 'buy') {
    const weapon = t(eco.canBuy ? 'Carrega em B para comprar' : 'Fase de compra')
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
        {pips(mine)}
        <div className={`hud-score ${mine}`}>
          <b>{game.score[mine]}</b>
          <small>{SIDE_LABEL[mine]}</small>
        </div>
        <div className="hud-center">
          <div className={`hud-clock mono ${game.phase === 'live' && left < 10000 ? 'urgent' : ''}`}>{formatClock(left)}</div>
          <div className="hud-round">{t('Ronda {0} · {1} · até {2}', game.round, t(game.map), game.roundsToWin)}</div>
          {game.overtime && <div className="hud-overtime">{t('Prolongamento')}</div>}
        </div>
        <div className={`hud-score ${enemy}`}>
          <b>{game.score[enemy]}</b>
          <small>{SIDE_LABEL[enemy]}</small>
        </div>
        {pips(enemy)}
      </div>

      <div className="killfeed">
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

      {hit && <div key={hit.key} className={`hitmarker ${hit.kill ? 'kill' : ''}`} />}

      {spectating && (
        <div className="spectate-bar">
          <small>{t('A observar')}</small>
          <b>{spectating}</b>
          <span className="muted small">{t('Clique esquerdo / direito para trocar')}</span>
        </div>
      )}

      {outside && <div className="zone-warning">{t('Fora da zona — volta para dentro!')}</div>}

      {banner && !buyOpen && (
        <div className={`hud-banner ${banner.cls}`} key={`${game.round}-${game.phase}`}>
          <h2>{banner.title}</h2>
          <p>{banner.sub}</p>
        </div>
      )}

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
            <kbd>{i.key}</kbd>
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
              <kbd>{key}</kbd>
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