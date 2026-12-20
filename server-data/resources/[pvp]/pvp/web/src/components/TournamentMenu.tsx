import { t } from '../i18n'
import { useEffect } from 'react'
import { fetchNui, isBrowser } from '../hooks/useNui'
import { mockBuyClosed } from '../mock'
import { keyFromCode, keyLabel, useBinds } from '../binds'
import { ItemIcon, weaponImage } from './BuyMenu'
import type { Economy, GameItem, Result, Side, TournamentRules } from '../types'

const close = () => (isBrowser ? mockBuyClosed() : fetchNui('game:buyClose'))

/** Texto curto da ronda no torneio: "Ronda 3 / 10" ou "Prolongamento 1 · ronda 2 de 2". */
export function tournamentRoundLabel(round: number, info: TournamentRules) {
  if (info.overtime) return t('Prolongamento {0} · ronda {1} de 2', info.block || 1, info.blockRound || 1)
  return t('Ronda {0} / {1}', round, info.regulation)
}

/** Que equipa está em matchpoint (do ponto de vista de `mine`): 'mine', 'enemy', 'both' ou null. */
export function matchPointOf(info: TournamentRules | undefined, mine: Side): 'mine' | 'enemy' | 'both' | null {
  if (!info) return null
  const enemy: Side = mine === 'attackers' ? 'defenders' : 'attackers'
  const a = info.matchpoint[mine], b = info.matchpoint[enemy]
  return a && b ? 'both' : a ? 'mine' : b ? 'enemy' : null
}

interface Props {
  economy: Economy
  items: GameItem[]
  round: number
  info: TournamentRules
  mine: Side
  run: (event: string, data?: object) => Promise<Result>
  leaving?: boolean
}

/** Menu de armas do torneio (sem dinheiro): abre sozinho nas rondas com escolha; TAB, a tecla do menu ou Esc fecham.
 *  A arma escolhida fica para as rondas seguintes até o jogador trocar. O servidor valida tudo. */
export function TournamentMenu({ economy, items, round, info, mine, run, leaving }: Props) {
  const binds = useBinds()
  const tabKey = binds.find(b => b.id === 'scoreboard')?.key ?? 'TAB'
  const buyKey = binds.find(b => b.id === 'buy')?.key ?? 'B'
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (e.repeat) return // a tecla que abriu o menu ainda está carregada: não o fecha logo
      const key = keyFromCode(e.code)
      if (e.key === 'Escape' || key === tabKey || key === buyKey) { e.preventDefault(); close() }
    }
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  }, [tabKey, buyKey])
  const chosen = economy.choice ?? economy.primary
  const mp = matchPointOf(info, mine)

  return (
    <div className={`buy-menu tm-menu ${leaving ? 'leaving' : ''}`} onMouseDown={e => { if (e.target === e.currentTarget) close() }}>
      <div className="buy-panel tm-panel">
        <div className="buy-watermark" aria-hidden="true"><img src="./logo.webp" alt="" draggable={false} /></div>
        <div className="tm-head">
          <div className="tm-title">
            <small>{t('Torneio')} · {tournamentRoundLabel(round, info)}</small>
            <h2>{t('Escolhe a tua arma')}</h2>
          </div>
          {mp && <span className={`tm-mp ${mp}`}>{t('MATCHPOINT')}</span>}
          <div className="tm-keys">
            <span><kbd>{keyLabel(tabKey)}</kbd> {t('ou')} <kbd>Esc</kbd></span>
            <small>{t('abre e fecha este menu')}</small>
          </div>
        </div>
        <p className="tm-note">{t('A arma escolhida fica para as próximas rondas até a trocares. A Pistola .50 vem sempre como secundária.')}</p>
        <div className="buy-grid tm-grid">
          {economy.catalog.map((w, n) => {
            const on = chosen === w.id
            return (
              <button
                key={w.id}
                className={`buy-card tm-card ${on ? 'selected' : ''}`}
                onClick={() => !on && run('game:buy', { weapon: w.id })}
                style={{ backgroundImage: `url(${weaponImage(w.id)})`, animationDelay: `${60 + n * 35}ms` }}
              >
                <div className="buy-label">{t(w.label)}</div>
                <div className="buy-price mono">{on ? t('Escolhida') : t('Escolher')}</div>
              </button>
            )
          })}
        </div>
        <div className="tm-gear">
          <h4>{t('Equipamento desta ronda')}</h4>
          <div className="tm-gear-row">
            {items.map(i => (
              <span key={i.id} className="tm-gear-item">
                <ItemIcon id={i.id} />
                <b>{t(i.label)}</b>
                <em className="mono">{i.infinite ? '∞' : `×${i.count}`}</em>
              </span>
            ))}
            <span className="tm-gear-item">
              <img className="tm-gear-weapon" src={weaponImage(economy.pistol)} alt="" draggable={false} />
              <b>{t('Pistola .50')}</b>
            </span>
          </div>
        </div>
      </div>
    </div>
  )
}
