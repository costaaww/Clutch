import { formatNumber, t } from '../i18n'
import { useEffect, useState } from 'react'
import { CoinIcon } from './Icons'
import type { Result, VipData } from '../types'
import '../styles/vipoffer.css'

interface Showcase { clothes: { id: string; color: string }[]; skins: { icon: string; color: string }[] }

interface Props {
  coins: number
  run: (event: string, data?: object) => Promise<Result>
  onCoins: (coins: number) => void
  /** Abre a janela Comprar Coins (quando não chegam). */
  onBuyCoins: () => void
  /** Abre a aba VIPs da Loja. */
  onShop: () => void
  onClose: () => void
}

const photo = (pid: string) => `../../clothes/${pid.split(':').slice(1).join('_')}.webp`
const hide = (e: React.SyntheticEvent<HTMLImageElement>) => { e.currentTarget.parentElement!.style.display = 'none' }

/** Uma fila de miniaturas a rolar sem fim (a lista vai duas vezes e anda metade da largura). */
function Belt({ items, reverse, speed }: { items: { src: string; color: string; skin?: boolean }[]; reverse?: boolean; speed: number }) {
  if (!items.length) return null
  const list = items.length < 8 ? [...items, ...items, ...items] : items
  return (
    <div className="vo-belt">
      <div className={`vo-belt-track ${reverse ? 'rev' : ''}`} style={{ animationDuration: `${speed}s` }}>
        {[...list, ...list].map((it, i) => (
          <span key={i} className={`vo-thumb ${it.skin ? 'skin' : ''}`} style={{ '--r': it.color, '--r-soft': it.color + '33' } as React.CSSProperties}>
            <img src={it.src} alt="" draggable={false} decoding="async" onError={hide} />
          </span>
        ))}
      </div>
    </div>
  )
}

/** Oferta grande do Acesso All: aparece sempre que se abre o Inventário (menos a quem já o tem ativo).
 *  Preço, dias e compra vêm do servidor (pvp:vip:offer / pvp:vip:buy). */
export function VipOffer({ coins, run, onCoins, onBuyCoins, onShop, onClose }: Props) {
  const [vip, setVip] = useState<VipData | null>(null)
  const [show, setShow] = useState<Showcase>({ clothes: [], skins: [] })
  const [confirming, setConfirming] = useState(false)
  const [busy, setBusy] = useState(false)
  const [done, setDone] = useState<number | null>(null)

  useEffect(() => {
    run('vip:offer').then(res => {
      if (!res.ok) return onClose()
      const r = res as Result & { vip: VipData; showcase?: Showcase }
      const now = r.vip.now || Math.floor(Date.now() / 1000)
      const all = r.vip.tiers.find(x => x.id === 'all')
      if (!all || (all.ends && all.ends > now)) return onClose() // já tem o Acesso All: nada a oferecer
      setVip(r.vip)
      setShow({ clothes: Array.isArray(r.showcase?.clothes) ? r.showcase!.clothes : [], skins: Array.isArray(r.showcase?.skins) ? r.showcase!.skins : [] })
    })
  }, []) // eslint-disable-line react-hooks/exhaustive-deps

  if (!vip) return null
  const all = vip.tiers.find(x => x.id === 'all')!
  const separate = vip.tiers.filter(x => x.id !== 'all').reduce((s, x) => s + x.price, 0)
  const save = separate > all.price ? separate - all.price : 0
  const pct = separate > 0 ? Math.round((save / separate) * 100) : 0
  const short = coins < all.price

  const buy = async () => {
    setBusy(true)
    const res = (await run('vip:buy', { tier: 'all' })) as Result & { coins?: number; vip?: VipData }
    setBusy(false)
    setConfirming(false)
    if (res.ok && res.coins !== undefined) onCoins(res.coins)
    if (res.ok) {
      setDone(Date.now())
      setTimeout(onClose, 2200)
    }
  }

  const clothes = show.clothes.map(c => ({ src: photo(c.id), color: c.color }))
  const skins = show.skins.map(s => ({ src: s.icon, color: s.color, skin: true }))
  const half = Math.ceil(clothes.length / 2)

  return (
    <div className="vo-backdrop" onClick={onClose}>
      <div className={`vo-modal ${done ? 'bought' : ''}`} onClick={e => e.stopPropagation()}>
        <button className="vo-close" onClick={onClose} aria-label={t('Fechar')}>×</button>
        <div className="vo-belts" aria-hidden>
          <Belt items={clothes.slice(0, half)} speed={38} />
          <Belt items={skins} reverse speed={46} />
          <Belt items={clothes.slice(half)} speed={42} />
        </div>
        <div className="vo-fade" aria-hidden />
        <span className="vo-rays" aria-hidden />

        <div className="vo-body">
          <span className="vo-kicker">{t('Oferta especial')} · VIP</span>
          <h2 className="vo-title">{t('Acesso')} <b>ALL</b></h2>
          <p className="vo-sub">{t('Todas as roupas e todas as skins de armas, incluindo as das caixas e do passe, durante {0} dias.', vip.days)}</p>
          <div className="vo-tags">
            <span>✓ {t('Todas as roupas')}</span>
            <span>✓ {t('Todas as skins de armas')}</span>
            <span>✓ {t('{0} dias', vip.days)}</span>
          </div>

          <div className="vo-price-row">
            {save > 0 && <span className="vo-old"><CoinIcon size={16} /> {formatNumber(separate)}</span>}
            <span className={`vo-price ${short ? 'short' : ''}`}><CoinIcon size={30} /> {formatNumber(all.price)}</span>
            {pct > 0 && <span className="vo-save">-{pct}%</span>}
          </div>

          {done ? (
            <div className="vo-done">{t('Acesso All ativo! Aproveita.')}</div>
          ) : confirming ? (
            <div className="vo-confirm">
              <span>{t('Vais gastar {0} Coins no {1}.', formatNumber(all.price), t(all.label))}</span>
              <div className="vo-btns">
                <button className="vo-cta" disabled={busy} onClick={buy}>{t('Confirmar')}</button>
                <button className="vo-cta ghost" disabled={busy} onClick={() => setConfirming(false)}>{t('Cancelar')}</button>
              </div>
            </div>
          ) : (
            <div className="vo-btns">
              {short
                ? <button className="vo-cta pulse" onClick={() => { onClose(); onBuyCoins() }}>{t('Comprar Coins e aproveitar')}</button>
                : <button className="vo-cta pulse" onClick={() => setConfirming(true)}>{t('Aproveitar agora')}</button>}
              <button className="vo-cta ghost" onClick={() => { onClose(); onShop() }}>{t('Ver todos os VIPs')}</button>
            </div>
          )}
          {!done && <button className="vo-later" onClick={onClose}>{t('Agora não')}</button>}
        </div>

        {done && (
          <span className="vo-burst" key={done} aria-hidden>
            {Array.from({ length: 20 }, (_, i) => <i key={i} style={{ transform: `rotate(${i * 18}deg)`, animationDelay: `${(i % 5) * 25}ms` }} />)}
          </span>
        )}
      </div>
    </div>
  )
}
