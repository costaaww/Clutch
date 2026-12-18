import { t } from '../i18n'
import { useEffect, useRef, useState, type ReactNode } from 'react'
import { fetchNui, isBrowser } from '../hooks/useNui'
import { mockBuyClosed } from '../mock'
import { keyFromCode, keyLabel, useBinds } from '../binds'
import type { Economy, GameItem, Result, WeaponCategory } from '../types'

interface Props {
  economy: Economy
  items: GameItem[]
  run: (event: string, data?: object) => Promise<Result>
  leaving?: boolean
}

const GROUPS: { category: WeaponCategory; label: string }[] = [
  { category: 'pistol', label: 'Pistolas' },
  { category: 'primary', label: 'Principais' },
]

// Ícones do GTA Wiki em web/public/weapons/gta/<nome>.webp (todas as armas); aqui o nome de cada arma de shared/weapons.lua.
const GTA_ICON: Record<string, string> = {
  pistol: 'pistol', pistol50: 'pistol_50', combatpdw: 'combat_pdw', assaultsmg: 'assault_smg', bullpuprifle: 'bullpup_rifle',
  specialcarbine: 'special_carbine', bullpuprifle_mk2: 'bullpup_rifle_mk_ii', specialcarbine_mk2: 'special_carbine_mk_ii',
  microsmg: 'micro_smg', advancedrifle: 'advanced_rifle',
}
export const weaponImage = (id: string) => `weapons/gta/${GTA_ICON[id] ?? id}.webp`
/** Símbolos dos consumíveis (não há ícones do jogo para estes). Usados no HUD e no menu de compra. */
const ITEM_GLYPH: Record<string, ReactNode> = {
  adrenaline: <path d="M13 2 4 14h7l-1 8 9-12h-7z" />,
  vest: <path d="M12 2 4 5v6c0 5 3.4 9.4 8 11 4.6-1.6 8-6 8-11V5z" />,
  medkit: <path d="M9 3h6v6h6v6h-6v6H9v-6H3V9h6z" />,
}
export const ItemIcon = ({ id }: { id: string }) => (
  <svg viewBox="0 0 24 24" className="i-icon" aria-hidden>{ITEM_GLYPH[id] ?? <circle cx="12" cy="12" r="8" />}</svg>
)
/** Dinheiro a contar até ao valor novo em ~300 ms (só visual; o valor real vem do servidor). */
function useCountUp(value: number) {
  const [shown, setShown] = useState(value)
  const from = useRef(value)
  useEffect(() => {
    const start = performance.now(), a = from.current
    let raf = 0
    const step = (now: number) => {
      const k = Math.min(1, (now - start) / 300), e = 1 - Math.pow(1 - k, 3)
      const v = Math.round(a + (value - a) * e)
      from.current = v
      setShown(v)
      if (k < 1) raf = requestAnimationFrame(step)
    }
    raf = requestAnimationFrame(step)
    return () => cancelAnimationFrame(raf)
  }, [value])
  return shown
}

const close = () => (isBrowser ? mockBuyClosed() : fetchNui('game:buyClose'))

/** Clique direito = vender (como no Valorant). O servidor só aceita o que foi comprado nesta ronda. */
const onSell = (sell: () => void) => (e: React.MouseEvent) => { e.preventDefault(); sell() }

/** Tecla de atalho do n-ésimo cartão (1–9, depois 0). */
const HOTKEYS = ['1', '2', '3', '4', '5', '6', '7', '8', '9', '0']

/** Menu de compra (tecla B na fase de compra). Uma arma principal e uma pistola; clique direito vende. O servidor valida tudo.
 *  Atalhos: 1–9/0 compram o cartão com esse número; B ou Esc fecham. */
export function BuyMenu({ economy, items, run, leaving }: Props) {
  const buyKey = useBinds().find(b => b.id === 'buy')?.key ?? 'B' // a tecla do menu também o fecha
  const money = useCountUp(economy.money)

  // Todos os cartões pela ordem do ecrã (pistolas, principais, equipamento), para os atalhos de teclado.
  type Card = { key: string; buy: () => void }
  const cards: Card[] = []
  const weapons = GROUPS.map(group => ({
    group,
    list: economy.catalog.filter(w => w.category === group.category).map(w => {
      const owned = economy[w.category] === w.id
      const card = { key: w.id, buy: () => { if (!owned) run('game:buy', { weapon: w.id }) } }
      cards.push(card)
      return { w, owned, sellable: owned && !!economy.sellable?.[w.category], hotkey: HOTKEYS[cards.length - 1] }
    }),
  }))
  const gear = items.map(i => {
    const full = i.count >= i.max
    cards.push({ key: i.id, buy: () => { if (!full) run('game:buy', { item: i.id }) } })
    return { i, full, hotkey: HOTKEYS[cards.length - 1] }
  })
  const latest = useRef(cards)
  latest.current = cards

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      const key = keyFromCode(e.code)
      if (e.key === 'Escape' || key === buyKey) return void close()
      if (e.repeat) return
      const n = HOTKEYS.indexOf(e.key)
      if (n >= 0 && latest.current[n]) latest.current[n].buy()
    }
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  }, [buyKey])

  const price = (cost: number, owned: boolean, sellable: boolean, ownedText: string) => {
    if (sellable) return <span className="buy-price mono">{t('Vender · {0}', `$${cost}`)}</span>
    if (owned) return <span className="buy-price mono">✓ {ownedText}</span>
    if (cost === 0) return <span className="buy-price mono">{t('Grátis')}</span>
    if (cost > economy.money) return <span className="buy-price mono">${cost} <small>{t('faltam {0}', `$${cost - economy.money}`)}</small></span>
    return <span className="buy-price mono">${cost}</span>
  }

  return (
    <div className={`buy-menu ${leaving ? 'leaving' : ''}`} onMouseDown={e => { if (e.target === e.currentTarget) close() }}>
      <div className="buy-panel">
        <div className="buy-head">
          <h2>{t('Comprar')}</h2>
          <div className="buy-wallet">
            <b className="buy-money mono">${money}</b>
            <span className="buy-min mono">{t('Mín. próxima ronda: {0}', `$${economy.nextMin}`)}</span>
          </div>
          <span className="muted small buy-help">
            <kbd>1</kbd>–<kbd>9</kbd> {t('comprar')} · {t('clique direito vende')} · <kbd>{keyLabel(buyKey)}</kbd>/<kbd>Esc</kbd> {t('fechar')}
          </span>
        </div>
        {weapons.map(({ group, list }) => (
          <section key={group.category}>
            <h4>{t(group.label)}</h4>
            <div className="buy-grid">
              {list.map(({ w, owned, sellable, hotkey }, n) => (
                <button
                  key={w.id}
                  // Sem "disabled": trocar uma arma comprada nesta ronda devolve o dinheiro dela (o servidor decide).
                  className={`buy-card ${owned ? 'selected' : ''} ${sellable ? 'sellable' : ''} ${!owned && w.price > economy.money ? 'expensive' : ''}`}
                  onClick={() => !owned && run('game:buy', { weapon: w.id })}
                  onContextMenu={onSell(() => sellable && run('game:sell', { weapon: w.id }))}
                  style={{ backgroundImage: `url(${weaponImage(w.id)})`, animationDelay: `${60 + n * 25}ms` }}
                >
                  {hotkey && <kbd className="buy-key">{hotkey}</kbd>}
                  <div className="buy-label">{t(w.label)}</div>
                  {price(w.price, owned, sellable, t('Equipada'))}
                </button>
              ))}
            </div>
          </section>
        ))}
        <section>
          <h4>{t('Equipamento')}</h4>
          <div className="buy-grid">
            {gear.map(({ i, full, hotkey }, n) => (
              <button
                key={i.id}
                className={`buy-card item ${full ? 'selected' : ''} ${i.sellable > 0 ? 'sellable' : ''} ${!full && i.price > economy.money ? 'expensive' : ''}`}
                onClick={() => !full && run('game:buy', { item: i.id })}
                onContextMenu={onSell(() => i.sellable > 0 && run('game:sell', { item: i.id }))}
                style={{ animationDelay: `${60 + n * 25}ms` }}
              >
                {hotkey && <kbd className="buy-key">{hotkey}</kbd>}
                <ItemIcon id={i.id} />
                <div className="buy-label">{t(i.label)} <span className="muted mono">{i.count}/{i.max}</span></div>
                {price(i.price, full, false, t('Máximo'))}
              </button>
            ))}
          </div>
        </section>
      </div>
    </div>
  )
}
