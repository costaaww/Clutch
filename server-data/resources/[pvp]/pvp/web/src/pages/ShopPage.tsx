import { formatNumber, t } from '../i18n'
import { useEffect, useState } from 'react'
import { CoinIcon } from '../components/Icons'
import { WeaponStage } from '../components/WeaponStage'
import type { Result, ShopData, ShopItem } from '../types'

interface Props {
  coins: number
  run: (event: string, data?: object) => Promise<Result>
  onCoins: (coins: number) => void
}

const fmt = formatNumber

/** Cor da raridade e as suas versões transparentes (#rrggbbaa: o CEF do FiveM pode não ter color-mix). */
const rarity = (color: string) =>
  ({ '--r': color, '--r-soft': color + '33', '--r-mid': color + '55', '--r-strong': color + '99' }) as React.CSSProperties

/** "5h 12m" ou "12 dias". */
export function timeLeft(seconds: number) {
  if (seconds >= 86400 * 2) return t('{0} dias', Math.floor(seconds / 86400))
  const h = Math.floor(seconds / 3600)
  const m = Math.floor((seconds % 3600) / 60)
  return h > 0 ? `${h}h ${m}m` : `${m}m`
}

/** Loja: 4 ofertas diárias pessoais + pacote do mês. Ofertas, preços e saldo vêm e são validados no servidor. */
export function ShopPage({ coins, run, onCoins }: Props) {
  const [shop, setShop] = useState<ShopData | null>(null)
  const [confirming, setConfirming] = useState<string | null>(null)
  const [busy, setBusy] = useState(false)
  // Vista ao estilo Valorant: um item em grande, ou o pacote com a barra das skins em baixo.
  const [view, setView] = useState<{ kind: 'item' | 'bundle'; item: ShopItem } | null>(null)

  const load = () =>
    run('shop:get').then(res => {
      if (!res.ok) return
      const data = res as ShopData
      setShop({ ...data, daily: Array.isArray(data.daily) ? data.daily : [] }) // Lua envia {} para listas vazias
    })

  useEffect(() => { load() }, []) // eslint-disable-line react-hooks/exhaustive-deps

  const buy = async (payload: object) => {
    setBusy(true)
    const res = (await run('shop:buy', payload)) as Result & { coins?: number }
    setBusy(false)
    setConfirming(null)
    if (res.ok && res.coins !== undefined) onCoins(res.coins)
    await load() // estado "comprado", preço do pacote ou oferta expirada: sempre o que o servidor diz
  }

  if (!shop) return <div className="center-page"><p className="muted">{t('A carregar a loja…')}</p></div>

  const { bundle } = shop
  const bundleOwned = bundle.price === 0

  const action = (key: string, price: number, has: boolean, payload: object) =>
    has ? (
      <button className="btn ghost small" disabled>{t('Comprado')}</button>
    ) : confirming === key ? (
      <div className="shop-confirm">
        <button className="btn small" disabled={busy} onClick={() => buy(payload)}>{t('Confirmar')}</button>
        <button className="btn ghost small" disabled={busy} onClick={() => setConfirming(null)}>{t('Cancelar')}</button>
      </div>
    ) : (
      <button className="btn small" disabled={coins < price} onClick={() => setConfirming(key)}>
        {t(coins < price ? 'Coins insuficientes' : 'Comprar')}
      </button>
    )

  const open = (kind: 'item' | 'bundle', item: ShopItem) => {
    setConfirming(null)
    setView({ kind, item })
  }

  if (view) {
    // Depois de comprar a loja é recarregada: usa a versão atual do item (estado "comprado").
    const item = [...bundle.items, ...shop.daily].find(i => i.id === view.item.id) ?? view.item
    const close = () => { setConfirming(null); setView(null) }
    return (
      <div className="shop-stage">
        <WeaponStage weapon={item.weapon} skin={item.model} layout="center" />
        <div className="stage-head">
          <button className="stage-back" onClick={close}>{t('‹ Voltar')}</button>
          <div className="muted small">{view.kind === 'bundle' ? t('Pacote · {0}', t(bundle.label)) : t(item.weaponLabel)}</div>
          <span className="stage-rarity" style={rarity(item.color)}>{t(item.rarity)}</span>
          <h2>{view.kind === 'bundle' ? `${t(item.weaponLabel)} · ${t(item.label)}` : t(item.label)}</h2>
        </div>

        {view.kind === 'bundle' && (
          <div className="stage-bar">
            {bundle.items.map(i => (
              <button key={i.id} className={`stage-card ${i.id === item.id ? 'selected' : ''} ${i.owned ? 'owned' : ''}`} style={rarity(i.color)} onClick={() => open('bundle', i)}>
                <img src={i.icon} alt="" draggable={false} />
                <span className="muted small">{t(i.weaponLabel)}</span>
                <span className="stage-card-name">{t(i.label)}{i.owned ? ' ✓' : ''}</span>
              </button>
            ))}
          </div>
        )}

        <div className="stage-buy">
          <div className="stage-buy-row">
            <div>
              <div className="muted small">{t(view.kind === 'bundle' ? 'Só esta skin' : 'Preço')}</div>
              <div className={`shop-price big ${coins < item.price ? 'short' : ''}`}><CoinIcon /> {fmt(item.price)}</div>
            </div>
            {action(item.id, item.price, !!item.owned, { item: item.id })}
          </div>
          {view.kind === 'bundle' && (
            <div className="stage-buy-row">
              <div>
                <div className="muted small">{t('Pacote completo')} <span className="shop-tag">-{Math.round(bundle.discount * 100)}%</span></div>
                {!bundleOwned && (
                  <div className={`shop-price big ${coins < bundle.price ? 'short' : ''}`}><span className="old">{fmt(bundle.fullPrice)}</span><CoinIcon /> {fmt(bundle.price)}</div>
                )}
              </div>
              {action('bundle', bundle.price, bundleOwned, { bundle: true, id: bundle.id })}
            </div>
          )}
        </div>
      </div>
    )
  }

  const hero = bundle.items[0]?.color ?? '#ff4f5e'
  const bundleTotal = bundle.items.reduce((s, i) => s + i.price, 0)

  return (
    <div className="shop">
      <section className="store-hero" style={rarity(hero)}>
        <div className="store-hero-info">
          <span className="store-kicker">{t('Pacote do mês')}</span>
          <h2 className="store-hero-title">{t(bundle.label)}</h2>
          <div className="store-chips">
            <span className="store-chip">⏱ {t('Termina em {0}', timeLeft(shop.bundleEndsIn))}</span>
            <span className="store-chip">{bundle.items.length} skins</span>
          </div>
          <div className="store-hero-buy">
            {bundleOwned ? (
              <span className="store-owned-all">✓ {t('Comprado')}</span>
            ) : (
              <div className="store-hero-price">
                <span className="shop-tag">-{Math.round(bundle.discount * 100)}%</span>
                <span className="old">{fmt(bundle.fullPrice || bundleTotal)}</span>
                <span className={`shop-price big ${coins < bundle.price ? 'short' : ''}`}><CoinIcon /> {fmt(bundle.price)}</span>
              </div>
            )}
            <div className="store-hero-actions">
              {action('bundle', bundle.price, bundleOwned, { bundle: true, id: bundle.id })}
              <button className="btn ghost small" onClick={() => bundle.items[0] && open('bundle', bundle.items[0])}>{t('Ver pacote')}</button>
            </div>
            {!bundleOwned && (
              <p className="muted small">
                {bundle.items.some(i => i.owned)
                  ? t('Preço ajustado: as skins que já tens são descontadas.')
                  : t('Compra o pacote inteiro com desconto, ou cada skin em separado ao preço normal.')}
              </p>
            )}
          </div>
        </div>
        <div className="store-hero-items">
          {bundle.items.map(item => (
            <div key={item.id} className={`store-tile ${item.owned ? 'owned' : ''}`} style={rarity(item.color)}>
              <img src={item.icon} alt="" draggable={false} />
              <span className="store-tile-name">{t(item.weaponLabel)}</span>
              <span className="store-tile-price">{item.owned ? '✓' : <><CoinIcon /> {fmt(item.price)}</>}</span>
            </div>
          ))}
        </div>
      </section>

      <section className="store-daily">
        <header className="store-head">
          <h3>{t('Ofertas diárias')}</h3>
          <span className="store-chip">⏱ {t('Renovam em {0}', timeLeft(shop.dailyEndsIn))}</span>
        </header>
        <div className="store-grid">
          {shop.daily.map(item => <OfferCard coins={coins} key={item.id} item={item} action={action} onOpen={() => open('item', item)} />)}
        </div>
        <p className="muted small shop-note">{t('As ofertas diárias são só tuas. As skins compradas equipam-se no separador Vestuário.')}</p>
      </section>
    </div>
  )
}

type Action = (key: string, price: number, has: boolean, payload: object) => JSX.Element

/** Oferta diária: arte da skin com o brilho da raridade, nome, preço e compra. Clicar abre a arma em 3D. */
function OfferCard({ item, coins, action, onOpen }: { item: ShopItem; coins: number; action: Action; onOpen: () => void }) {
  return (
    <div className={`offer ${item.owned ? 'owned' : ''}`} style={rarity(item.color)} onClick={onOpen} title={t('Ver a arma')}>
      <div className="offer-art"><img src={item.icon} alt="" draggable={false} /></div>
      <div className="offer-info">
        <span className="offer-rarity">{t(item.rarity)}</span>
        <b className="offer-name">{t(item.label)}</b>
        <span className="muted small">{t(item.weaponLabel)}</span>
      </div>
      <div className="offer-foot" onClick={e => e.stopPropagation()}>
        <span className={`shop-price ${coins < item.price ? 'short' : ''}`}><CoinIcon /> {fmt(item.price)}</span>
        {action(item.id, item.price, !!item.owned, { item: item.id })}
      </div>
      {item.owned && <span className="offer-owned">✓ {t('Comprado')}</span>}
    </div>
  )
}