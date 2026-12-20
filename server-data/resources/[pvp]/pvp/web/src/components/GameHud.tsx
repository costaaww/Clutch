import { Avatar } from './Avatar'
import { t } from '../i18n'
import { formatClock, useNow } from '../hooks/useNow'
import { CombatReport } from './CombatReport'
import type { CombatReport as Report, GamePlayer, GameState, KillFeed, Result, Side, Vitals, WeaponSlot } from '../types'
import { BuyMenu, ItemIcon, weaponImage } from './BuyMenu'
import { TournamentMenu, matchPointOf, tournamentRoundLabel } from './TournamentMenu'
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
  /** Hora (Date.now()) do último aviso "Zona a fechar"; 0 = nenhum. */
  closing: number
  /** Relatório de combate da ronda (ao morrer ou no fim da ronda). */
  combat: Report | null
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
export function GameHud({ game, kills, scoreboard, outside, spectating, mates, closing, combat, buyOpen, slot, vitals, run }: Props) {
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
  // Torneio (shared/tournament_rules.lua): número da ronda, rondas de .50, prolongamento e MATCHPOINT.
  const tour = game.tournament
  const mp = matchPointOf(tour, mine)
  const roundText = tour ? tournamentRoundLabel(game.round, tour) : ''

  // Relatório de combate: ao sair fica mais 300 ms com a animação de saída (fade + desliza para a direita).
  const crWanted = combat && !buyOpen && (spectating || game.phase === 'end' || game.phase === 'buy') ? combat : null
  const [crShown, setCrShown] = useState<Report | null>(crWanted)
  const [crLeaving, setCrLeaving] = useState(false)
  useEffect(() => {
    if (crWanted) { setCrShown(crWanted); setCrLeaving(false); return }
    if (!crShown) return
    setCrLeaving(true)
    const id = setTimeout(() => { setCrShown(null); setCrLeaving(false) }, 300)
    return () => clearTimeout(id)
  }, [crWanted]) // eslint-disable-line react-hooks/exhaustive-deps

  // Menu de compra: ao fechar fica mais 200 ms com a animação de saída.
  const buyWanted = buyOpen && eco.canBuy
  const [buyShown, setBuyShown] = useState(buyWanted)
  const [buyLeaving, setBuyLeaving] = useState(false)
  useEffect(() => {
    if (buyWanted) { setBuyShown(true); setBuyLeaving(false); return }
    if (!buyShown) return
    setBuyLeaving(true)
    const id = setTimeout(() => { setBuyShown(false); setBuyLeaving(false) }, 200)
    return () => clearTimeout(id)
  }, [buyWanted]) // eslint-disable-line react-hooks/exhaustive-deps

  // Fotos quadradas lado a lado; quem morreu ou saiu fica a preto e branco.
  const roster = (side: Side, right = false) => (
    <div className={`hud-team ${side} ${right ? 'right' : ''}`}>
      <div className="hud-faces">
        {game.teams[side].map(p => (
          <span key={p.id} className={`hud-face ${p.alive && !p.left ? '' : 'dead'}`} title={p.name}><Avatar src={p.avatar} name={p.name} size={34} /></span>
        ))}
      </div>
    </div>
  )
  // Caixa do marcador: pontos da equipa e, por baixo, um losango por ronda precisa para ganhar (aceso = ganha).
  // Os vivos veem-se nas fotos (mortos a cinzento).
  const scoreBox = (side: Side) => (
    <div className={`hud-score ${side}`}>
      <b>{game.score[side]}</b>
      <div className="hud-alive-pips">
        {Array.from({ length: Math.min(game.roundsToWin, 8) }, (_, i) => <span key={i} className={i < game.score[side] ? 'on' : ''} />)}
      </div>
    </div>
  )

  let banner: { title: string; sub: string; cls: string } | null = null
  if (game.phase === 'buy' && tour) {
    const pick = eco.canBuy ? t('{0} abre e fecha o menu de armas', keyOf(binds, 'scoreboard', 'TAB')) : ''
    const sub: string[] = []
    let title = roundText, cls = 'tour'
    if (tour.pistol) { title = t('Só Pistola .50'); sub.push(roundText, t('Sem escolha de arma nesta ronda')); cls = 'tour pistol' }
    else if (tour.overtime && tour.block === 1 && tour.blockRound === 1) { title = t('Prolongamento'); sub.push(t('Ganha quem vencer as 2 rondas do bloco')) }
    if (game.swapped) sub.push(t('Troca de lados · agora és {0}', SIDE_LABEL[mine].toLowerCase()))
    if (mp) {
      title = t('MATCHPOINT')
      cls = `tour mp ${mp}`
      sub.unshift(mp === 'mine' ? t('A tua equipa ganha a partida se vencer esta ronda') : mp === 'enemy' ? t('Os adversários ganham a partida se vencerem esta ronda') : t('Quem vencer esta ronda ganha a partida'))
      if (tour.pistol) sub.push(t('Só Pistola .50'))
    }
    if (pick) sub.push(pick)
    banner = { title, sub: sub.filter(Boolean).join(' · '), cls }
  } else if (game.phase === 'buy') {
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
        {scoreBox(mine)}
        <div className="hud-center">
          <div className={`hud-clock mono ${game.phase === 'live' && left < 10000 ? 'urgent' : ''}`}>{formatClock(left)}</div>
        </div>
        {scoreBox(enemy)}
        {roster(enemy, true)}
      </div>

      {tour && (
        <div className="hud-tour">
          <span className="hud-tour-round">{roundText}</span>
          {tour.pistol && <span className="hud-tour-tag pistol">{t('Só .50')}</span>}
          {mp && <span className={`hud-tour-tag mp ${mp}`} key={`mp-${game.round}`}>{t('MATCHPOINT')}</span>}
        </div>
      )}

      {crShown && (
        <div className={crLeaving ? 'cr-leaving' : ''}><CombatReport report={crShown} top={220} /></div>
      )}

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


      <TeamPanel players={game.teams[mine]} me={game.myId ?? -1} mates={mates} spectating={spectating} />

      {spectating && (
        <div className="spectate-bar">
          <small>{t('A observar')}</small>
          <b>{spectating}</b>
          <span className="muted small">{t('Clique esquerdo / direito para trocar')}</span>
        </div>
      )}

      {(outside || now - closing < 4000) && (
        <div className="hud-alerts">
          {now - closing < 4000 && (
            <div className="zone-closing" key={closing}>
              <b>{t('Zona a fechar')}</b>
              <small>{t('Vai para a área segura')}</small>
            </div>
          )}
          {outside && <div className="zone-warning">{t('Fora da zona — volta para dentro!')}</div>}
        </div>
      )}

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

      {buyShown && (tour
        ? <TournamentMenu economy={eco} items={game.items} round={game.round} info={tour} mine={mine} run={run} leaving={buyLeaving} />
        : <BuyMenu economy={eco} items={game.items} run={run} leaving={buyLeaving} />)}

      {/* Em baixo ao centro: colete (fino) por cima da vida (com rasto do dano), sem números. */}
      {(() => {
        const hp = Math.max(0, Math.min(100, vitals.hp))
        const armour = Math.max(0, Math.min(100, vitals.armour))
        return (
          <div className={`vitals ${hp <= 25 ? 'low' : ''}`}>
            <div className="vital-bars">
              <div className={`vital-armour ${armour > 0 ? '' : 'none'}`} title={t('Colete')}>
                <div className="vital-track"><i style={{ width: `${armour}%` }} /></div>
              </div>
              <div className="vital-hp" title={t('Vida')}>
                <i className="trail" style={{ width: `${hp}%` }} />
                <i className="fill" style={{ width: `${hp}%` }} />
              </div>
            </div>
          </div>
        )
      })()}

      {/* Em baixo à direita: arma principal e pistola em cartões (munição na que está na mão);
          ao lado, a faca e os consumíveis em quadrados pequenos com a tecla. */}
      <div className="arsenal">
        {([['1', 'primary'], ['2', 'pistol']] as const).map(([key, id]) => {
          const weapon = eco[id]
          if (!weapon && id === 'primary') return null // sem arma principal não aparece o cartão
          return (
            <div key={key} className={`arm-card ${slot === id ? 'active' : ''} ${weapon ? '' : 'empty'}`}>
              <kbd>{keyOf(binds, id, key)}</kbd>
              {weapon ? <WeaponIcon id={weapon} /> : <span className="arm-none">{id === 'primary' ? t('Sem arma principal') : '—'}</span>}
              {slot === id && vitals.clip !== undefined && (
                <span className="arm-ammo mono"><b>{vitals.clip}</b>/{vitals.reserve ?? 0}</span>
              )}
            </div>
          )
        })}
        <div className="arm-grid">
          <div className={`arm-cell ${slot === 'knife' ? 'active' : ''}`} title={t('Faca')}>
            <kbd>{keyOf(binds, 'knife', '3')}</kbd>
            <WeaponIcon id="knife" />
          </div>
          {game.items.map(i => (
            <div key={i.id} className={`arm-cell ${i.count === 0 ? 'empty' : ''}`} title={t(i.label)}>
              <kbd>{keyOf(binds, i.id, i.key)}</kbd>
              <ItemIcon id={i.id} />
              {i.infinite ? <small className="mono">∞</small> : i.max > 1 && <small className="mono">{i.count}</small>}
            </div>
          ))}
        </div>
      </div>

      {scoreboard && (
        <div className="scoreboard">
          <div className="scoreboard-head">
            <span>{t(game.map)}</span>
            <span>{tour ? roundText : t('Ronda {0} · até {1}', game.round, game.roundsToWin)}</span>
          </div>
          <TeamTable side={mine} players={game.teams[mine]} mine money={!tour} me={game.myId} score={game.score[mine]} />
          <TeamTable side={enemy} players={game.teams[enemy]} mine={false} money={!tour} me={game.myId} score={game.score[enemy]} />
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