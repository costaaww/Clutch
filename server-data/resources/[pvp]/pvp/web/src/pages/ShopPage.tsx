import { formatNumber, t } from '../i18n'
import { useEffect, useState } from 'react'
import { CoinIcon } from '../components/Icons'
import { WeaponStage } from '../components/WeaponStage'
import type { ClothingData, Result, ShopData, ShopItem, Skin, VipData, WardrobeSection } from '../types'
import { normalizeClothing } from '../types'
import type { WardrobeView } from './WardrobePage'
import { fetchNui } from '../hooks/useNui'
import { useBack } from '../back'

interface Props {
  coins: number
  run: (event: string, data?: object) => Promise<Result>
  onCoins: (coins: number) => void
  /** Secções do Vestuário: só para os nomes dos campos (Casaco, Calças...). */
  sections: WardrobeSection[]
  /** Skin guardada do jogador: base para experimentar roupa no boneco. */
  skin: Skin
  /** Fundo pedido ao App: boneco sobre o fundo dos menus enquanto se experimenta roupa. */
  onView: (view: WardrobeView) => void
  /** Aba com que a Loja abre (a oferta do Inventário abre nos VIPs). */
  startTab?: ShopTab
}

type ShopTab = 'weapons' | 'clothes' | 'vip'
const SHOP_TABS: [ShopTab, string][] = [['weapons', 'Armas'], ['clothes', 'Roupas'], ['vip', 'VIPs']]

/** dd/mm/aaaa de uma data unix do servidor. */
export const vipDate = (unix: number) => {
  const d = new Date(unix * 1000)
  return `${String(d.getDate()).padStart(2, '0')}/${String(d.getMonth() + 1).padStart(2, '0')}/${d.getFullYear()}`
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
export function ShopPage({ coins, run, onCoins, sections, skin, onView, startTab }: Props) {
  const [tab, setTab] = useState<ShopTab>(startTab ?? 'weapons')
  const [shop, setShop] = useState<ShopData | null>(null)
  const [confirming, setConfirming] = useState<string | null>(null)
  const [busy, setBusy] = useState(false)
  // Vista ao estilo Valorant: um item em grande, ou o pacote com a barra das skins em baixo.
  const [view, setView] = useState<{ kind: 'item' | 'bundle'; item: ShopItem } | null>(null)
  useBack(view ? () => { setConfirming(null); setView(null) } : null)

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
          {!item.owned && item.vip && <div className="muted small">{t('Incluído no teu VIP')}</div>}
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

  const tabs = (
    <nav className="shop-tabs">
      {SHOP_TABS.map(([id, label]) => (
        <button key={id} className={`shop-tab ${tab === id ? 'active' : ''}`} onClick={() => { setConfirming(null); setTab(id) }}>{t(label)}</button>
      ))}
    </nav>
  )
  if (tab === 'vip') return <div className="shop">{tabs}<VipShop coins={coins} run={run} onCoins={onCoins} /></div>
  if (tab === 'clothes') return <div className="shop">{tabs}<ClothesShop coins={coins} run={run} onCoins={onCoins} sections={sections} skin={skin} onView={onView} /></div>

  return (
    <div className="shop">
      {tabs}
      {shop.vip?.weapons && <VipNote text={t('Todas as skins de armas estão incluídas no teu VIP até {0}. Comprar fica teu para sempre.', vipDate(shop.vip.weapons))} />}
      <section className="store-hero" style={rarity(hero)}>
        <div className="store-hero-info">
          <span className="store-kicker">{t('Pacote do mês')}</span>
          <h2 className="store-hero-title">{t(bundle.label)}</h2>
          <div className="store-chips">
            {shop.bundleEndsIn !== undefined && <span className="store-chip">⏱ {t('Termina em {0}', timeLeft(shop.bundleEndsIn))}</span>}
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
            <button key={item.id} className={`store-tile ws-tile ${item.owned ? 'owned' : ''}`} style={rarity(item.color)} onClick={() => open('bundle', item)} title={t('Ver a arma')}>
              <img src={item.icon} alt="" draggable={false} />
              <span className="store-tile-rarity">{t(item.rarity)}</span>
              <span className="store-tile-name">{t(item.weaponLabel)}</span>
              <span className="store-tile-price">{item.owned ? <>✓ {t('Comprado')}</> : <><CoinIcon /> {fmt(item.price)}</>}</span>
            </button>
          ))}
        </div>
      </section>

      <section className="store-daily">
        <header className="store-head">
          <h3>{t('Ofertas diárias')}</h3>
          <span className="store-chip">⏱ {t('Renovam em {0}', timeLeft(shop.dailyEndsIn))}</span>
        </header>
        <div className="store-grid ws-grid">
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
    <div className={`ws-card ${item.owned ? 'owned' : ''}`} style={rarity(item.color)} onClick={onOpen} title={t('Ver a arma')}>
      <div className="ws-art">
        <img src={item.icon} alt="" draggable={false} />
        <span className="ws-view">{t('Ver em 3D')}</span>
        {item.owned && <span className="ws-owned">✓ {t('Comprado')}</span>}
        {!item.owned && item.vip && <span className="ws-vip">VIP</span>}
      </div>
      <div className="ws-info">
        <span className="ws-weapon">{t(item.weaponLabel)}</span>
        <b className="ws-name">{t(item.label)}</b>
        <span className="ws-rarity">{t(item.rarity)}</span>
      </div>
      <div className="ws-foot" onClick={e => e.stopPropagation()}>
        {!item.owned && <span className={`shop-price ${coins < item.price ? 'short' : ''}`}><CoinIcon /> {fmt(item.price)}</span>}
        {action(item.id, item.price, !!item.owned, { item: item.id })}
      </div>
    </div>
  )
}

/** Roupas por comprar (do sexo da personagem): grelha por campo, preço pela raridade. O servidor valida a compra. */
function ClothesShop({ coins, run, onCoins, sections, skin, onView }: Props) {
  const [data, setData] = useState<ClothingData | null>(null)
  // Peça ou pacote aberto no boneco (como as skins de armas): pid = peça selecionada, pack = id do pacote.
  const [trying, setTrying] = useState<{ pid: string; pack?: string } | null>(null)
  useBack(trying ? () => { setConfirming(null); setTrying(null) } : null)
  const [confirming, setConfirming] = useState<string | null>(null)
  const [busy, setBusy] = useState(false)

  const load = () => run('clothing:get').then(res => { if (res.ok) setData(normalizeClothing(res)) })
  useEffect(() => { load() }, [run]) // eslint-disable-line react-hooks/exhaustive-deps
  if (!data) return <div className="center-page"><p className="muted">{t('A carregar a loja…')}</p></div>

  const labels = Object.fromEntries(sections.flatMap(s => s.fields).map(f => [f.key, f.label]))
  const rarityOf = (pid: string) => data.rarities.find(r => r.id === (data.rarity[pid] ?? 'Common')) ?? data.rarities[0]
  // Loja diária: só as peças de hoje (o servidor escolhe e só deixa comprar estas). As já compradas ficam com ✓.
  const daily = (data.daily ?? []).slice().sort((a, b) => rarityOf(a).price - rarityOf(b).price)

  const buy = async (pid: string) => {
    setBusy(true)
    const res = (await run('clothing:buy', { id: pid })) as Result & { coins?: number }
    setBusy(false)
    setConfirming(null)
    if (!res.ok) return
    if (res.coins !== undefined) onCoins(res.coins)
    setData(d => (d ? { ...d, owned: [...d.owned, pid] } : d))
    load() // preço dos pacotes muda com as peças que já tens
  }

  const buyPack = async (packId: string) => {
    setBusy(true)
    const res = (await run('clothing:buyPack', { id: packId })) as Result & { coins?: number }
    setBusy(false)
    setConfirming(null)
    if (res.ok && res.coins !== undefined) onCoins(res.coins)
    load()
  }
  const photo = (pid: string) => `../../clothes/${pid.split(':').slice(1).join('_')}.webp`
  const nameOf = (pid: string) => {
    const [, s, k, n] = pid.split(':')
    return data.customNames?.[pid] ?? data.names?.[s]?.[k]?.[n] ?? `${t(labels[k] ?? k)} ${n}`
  }
  const owned = (pid: string) => data.owned.includes(pid)

  const buyButton = (has: boolean, key: string, price: number, onBuy: () => void, label = 'Comprar') =>
    has ? <button className="btn ghost small" disabled>{t('Comprado')}</button>
      : confirming === key ? (
        <div className="shop-confirm">
          <button className="btn small" disabled={busy} onClick={onBuy}>{t('Confirmar')}</button>
          <button className="btn ghost small" disabled={busy} onClick={() => setConfirming(null)}>{t('Cancelar')}</button>
        </div>
      ) : <button className="btn small" disabled={coins < price} onClick={() => setConfirming(key)}>{t(coins < price ? 'Coins insuficientes' : label)}</button>

  if (trying) {
    const pack = trying.pack ? data.packs?.find(p => p.id === trying.pack) : undefined
    const pid = trying.pid
    const r = rarityOf(pid)
    return (
      <ClothesStage items={pack ? pack.items : [pid]} focus={pid} skin={skin} sections={sections} onView={onView}>
        <div className="stage-head">
          <button className="stage-back" onClick={() => { setConfirming(null); setTrying(null) }}>{t('‹ Voltar')}</button>
          <div className="muted small">{pack ? t('Pacote · {0}', t(pack.label)) : t(labels[pid.split(':')[2]] ?? '')}</div>
          <span className="stage-rarity" style={rarity(r.color)}>{t(r.label)}</span>
          <h2>{nameOf(pid)}</h2>
          <p className="muted small">{t('A / D para rodar o boneco.')}</p>
        </div>
        {pack && (
          <div className="stage-bar">
            {pack.items.map(i => (
              <button key={i} className={`stage-card ${i === pid ? 'selected' : ''} ${owned(i) ? 'owned' : ''}`} style={rarity(rarityOf(i).color)} onClick={() => { setConfirming(null); setTrying({ pid: i, pack: pack.id }) }}>
                <img src={photo(i)} alt="" draggable={false} onError={e => { e.currentTarget.style.visibility = 'hidden' }} />
                <span className="muted small">{t(labels[i.split(':')[2]] ?? '')}</span>
                <span className="stage-card-name">{nameOf(i)}{owned(i) ? ' ✓' : ''}</span>
              </button>
            ))}
          </div>
        )}
        <div className="stage-buy">
          <div className="stage-buy-row">
            <div>
              <div className="muted small">{t(pack ? 'Só esta peça' : 'Preço')}</div>
              <div className={`shop-price big ${coins < r.price ? 'short' : ''}`}><CoinIcon /> {fmt(r.price)}</div>
            </div>
            {buyButton(owned(pid), pid, r.price, () => buy(pid))}
          </div>
          {pack && (
            <div className="stage-buy-row">
              <div>
                <div className="muted small">{t('Pacote completo')}</div>
                {!pack.owned && (
                  <div className={`shop-price big ${coins < pack.price ? 'short' : ''}`}>{pack.price < pack.fullPrice && <span className="old">{fmt(pack.fullPrice)}</span>}<CoinIcon /> {fmt(pack.price)}</div>
                )}
              </div>
              {buyButton(pack.owned, 'pack:' + pack.id, pack.price, () => buyPack(pack.id), 'Comprar pacote')}
            </div>
          )}
        </div>
      </ClothesStage>
    )
  }

  const fieldOf = (pid: string) => t(labels[pid.split(':')[2]] ?? '')
  const openPack = (packId: string, pid: string) => { setConfirming(null); setTrying({ pid, pack: packId }) }

  // Mesmo desenho da loja de armas: cada pacote em destaque (como o pacote do mês) e as ofertas diárias em cartões.
  return (
    <>
      {data.vip && <VipNote text={t('Todas as roupas estão incluídas no teu VIP até {0}. Comprar fica teu para sempre.', vipDate(data.vip))} />}
      {(data.packs ?? []).map(pk => {
        const missing = pk.items.filter(pid => !owned(pid))
        // Comprar em separado as peças que faltam (preço da raridade): o que se poupa com o pacote.
        const separate = missing.reduce((s, pid) => s + rarityOf(pid).price, 0)
        const save = separate > pk.price ? Math.round((1 - pk.price / separate) * 100) : 0
        // Cor do destaque = a da peça mais rara do pacote.
        const top = pk.items.reduce((best, pid) => (rarityOf(pid).price > rarityOf(best).price ? pid : best), pk.items[0])
        return (
          <section key={pk.id} className="store-hero cloth-hero" style={rarity(rarityOf(top).color)}>
            <div className="store-hero-info">
              <span className="store-kicker">{t('Pacote de roupa')}</span>
              <h2 className="store-hero-title">{t(pk.label)}</h2>
              <div className="store-chips">
                <span className="store-chip">{t('{0} peças', pk.items.length)}</span>
                {!pk.owned && missing.length < pk.items.length && <span className="store-chip">✓ {t('Já tens {0} de {1}', pk.items.length - missing.length, pk.items.length)}</span>}
              </div>
              <div className="store-hero-buy">
                {pk.owned ? (
                  <span className="store-owned-all">✓ {t('Comprado')}</span>
                ) : (
                  <div className="store-hero-price">
                    {save > 0 && <span className="shop-tag">-{save}%</span>}
                    {save > 0 && <span className="old">{fmt(separate)}</span>}
                    <span className={`shop-price big ${coins < pk.price ? 'short' : ''}`}><CoinIcon /> {fmt(pk.price)}</span>
                  </div>
                )}
                <div className="store-hero-actions">
                  {buyButton(pk.owned, 'pack:' + pk.id, pk.price, () => buyPack(pk.id), 'Comprar pacote')}
                  <button className="btn ghost small" onClick={() => openPack(pk.id, pk.items[0])}>{t('Ver no boneco')}</button>
                </div>
                {!pk.owned && (
                  <p className="muted small">
                    {pk.price < pk.fullPrice
                      ? t('Preço ajustado: as peças que já tens são descontadas.')
                      : t('Compra o pacote inteiro, ou cada peça em separado ao preço normal.')}
                  </p>
                )}
              </div>
            </div>
            <div className="store-hero-items">
              {pk.items.map(pid => {
                const r = rarityOf(pid)
                return (
                  <button key={pid} className={`store-tile cloth-store-tile ${owned(pid) ? 'owned' : ''}`} style={rarity(r.color)} title={t('Ver no boneco')} onClick={() => openPack(pk.id, pid)}>
                    <img src={photo(pid)} alt="" decoding="async" draggable={false} onError={e => { e.currentTarget.style.visibility = 'hidden' }} />
                    <span className="store-tile-rarity">{t(r.label)}</span>
                    <span className="store-tile-name">{nameOf(pid)}</span>
                    <span className="store-tile-price">{owned(pid) ? '✓' : <><CoinIcon /> {fmt(r.price)}</>}</span>
                  </button>
                )
              })}
            </div>
          </section>
        )
      })}

      <section className="store-daily">
        <header className="store-head">
          <h3>{t('Ofertas diárias')}</h3>
          {data.dailyEndsIn !== undefined && <span className="store-chip">⏱ {t('Renovam em {0}', timeLeft(data.dailyEndsIn))}</span>}
        </header>
        {daily.length === 0 ? <p className="muted">{t('Não há roupa à venda.')}</p> : (
          <div className="store-grid">
            {daily.map(pid => {
              const mine = owned(pid)
              const r = rarityOf(pid)
              // Peça só do outro sexo (sem par): compra-se na mesma, mas não dá para a ver no boneco deste sexo.
              const other = pid.split(':')[1] !== (data.sex ?? 'm')
              return (
                <div key={pid} className={`offer cloth-offer ${mine ? 'owned' : ''} ${other ? 'other' : ''}`} style={rarity(r.color)} title={other ? undefined : t('Ver no boneco')} onClick={() => { if (other) return; setConfirming(null); setTrying({ pid }) }}>
                  <div className="offer-art">
                    <img src={photo(pid)} alt="" decoding="async" draggable={false} onError={e => { e.currentTarget.style.visibility = 'hidden' }} />
                  </div>
                  <div className="offer-info">
                    <span className="offer-rarity">{t(r.label)}</span>
                    <b className="offer-name">{nameOf(pid)}</b>
                    <span className="muted small">{fieldOf(pid)}{other && <> · {t(pid.split(':')[1] === 'f' ? 'Só mulher' : 'Só homem')}</>}</span>
                  </div>
                  <div className="offer-foot" onClick={e => e.stopPropagation()}>
                    <span className={`shop-price ${coins < r.price ? 'short' : ''}`}><CoinIcon /> {fmt(r.price)}</span>
                    {buyButton(mine, pid, r.price, () => buy(pid))}
                  </div>
                  {mine && <span className="offer-owned">✓ {t('Comprado')}</span>}
                </div>
              )
            })}
          </div>
        )}
        <p className="muted small shop-note">{t('As ofertas diárias são só tuas. A roupa comprada veste-se no separador Vestuário.')}</p>
      </section>
    </>
  )
}

export const REEL_TILE = 128 // largura de cada peça na roleta (120px + 8px de espaço)
export const REEL_LEN = 60
export const REEL_WIN = 52 // posição da peça sorteada na roleta
export const REEL_TIME = 7000

// Sons da caixa (WebAudio, sem ficheiros): clique a cada peça que passa e fanfarra ao revelar (maior com a raridade).
let audioCtx: AudioContext | null = null
function tone(freq: number, dur: number, type: OscillatorType, vol: number, delay = 0) {
  try {
    audioCtx ??= new AudioContext()
    const at = audioCtx.currentTime + delay
    const osc = audioCtx.createOscillator()
    const gain = audioCtx.createGain()
    osc.type = type
    osc.frequency.setValueAtTime(freq, at)
    gain.gain.setValueAtTime(vol, at)
    gain.gain.exponentialRampToValueAtTime(0.0001, at + dur)
    osc.connect(gain).connect(audioCtx.destination)
    osc.start(at)
    osc.stop(at + dur)
  } catch { /* sem áudio: a caixa abre na mesma */ }
}
/** Prepara o áudio da NUI antes de ser preciso (o primeiro som não fica à espera de o AudioContext arrancar). */
export function warmAudio() {
  try { audioCtx ??= new AudioContext(); if (audioCtx.state === 'suspended') void audioCtx.resume() } catch { /* sem áudio */ }
}
/** Som de início de ronda: sintetizado na hora (sem ficheiro para carregar, por isso sem atraso). */
export function goSound() {
  tone(110, 0.22, 'sine', 0.22)
  tone(880, 0.12, 'square', 0.045)
  tone(1320, 0.3, 'sawtooth', 0.035, 0.06)
}
export const tick = () => tone(1400 + Math.random() * 200, 0.035, 'triangle', 0.05)
export function fanfare(level: number) {
  const notes = [523, 659, 784, 1047, 1319, 1568]
  for (let i = 0; i < 3 + level; i++) tone(notes[i], 0.22, 'square', 0.035, i * 0.08)
  const end = (3 + level) * 0.08
  for (const n of [523, 659, 784].map(n => n * (level >= 2 ? 2 : 1))) tone(n, 0.6 + level * 0.25, 'sawtooth', 0.02, end)
}

/** Caixas do Inventário: carregar mostra o que pode sair; abrir (paga a chave) roda a roleta (estilo CS). O sorteio é feito no servidor.
 *  Podem dar roupa (do sexo do jogador) e skins de armas (catalog = dados dessas skins; ownedSkins = as que já tem). */
export interface Crate { id: string; label: string; price: number; items: string[]; weights?: Record<string, number>; count?: number; /** chaves grátis (códigos): abrem sem pagar */ keys?: number }

/** Veste as peças no boneco do lobby (como no Vestuário) e põe a câmara na zona da peça. Ao sair, o boneco volta à skin guardada. */
export function ClothesStage({ items, focus, skin, sections, onView, children }: { items: string[]; focus: string; skin: Skin; sections: WardrobeSection[]; onView: (view: WardrobeView) => void; children: React.ReactNode }) {
  const cameraOf = (pid: string) => {
    const key = pid.split(':')[2]
    const s = sections.find(s => s.fields.some(f => f.key === key))
    return s?.fields.find(f => f.key === key)?.camera ?? s?.camera ?? 'body'
  }

  useEffect(() => {
    onView('editor')
    fetchNui('wardrobe:editor', { open: true, camera: cameraOf(focus) })
    return () => {
      fetchNui('wardrobe:editor', { open: false })
      onView('scene')
    }
  }, []) // eslint-disable-line react-hooks/exhaustive-deps

  useEffect(() => { fetchNui('wardrobe:camera', { id: cameraOf(focus) }); setColor(0); setShirt(0) }, [focus]) // eslint-disable-line react-hooks/exhaustive-deps

  // Cor da peça em foco (só na pré-visualização: ter a peça dá todas as cores). Quantas há vem do client (limits).
  const [color, setColor] = useState(0)
  const [colors, setColors] = useState(0)
  const [shirt, setShirt] = useState(0) // casaco: cor da t-shirt que vem com ele
  const [shirts, setShirts] = useState(0)
  const focusKey = focus.split(':')[2]
  const textureKey = sections.flatMap(s => s.fields).find(f => f.key === focusKey)?.texture
  useEffect(() => {
    const next: Skin = { ...skin }
    for (const pid of items) {
      const [, , key, n] = pid.split(':')
      next[key] = Number(n)
      next[key.replace(/_1$/, '_2')] = 0
    }
    if (textureKey) next[textureKey] = color
    const jacket = focusKey === 'torso_1'
    if (jacket) next.tshirt_2 = shirt
    fetchNui<{ limits?: Record<string, [number, number]> }>('wardrobe:preview', { skin: next }, textureKey ? { limits: { [textureKey]: [0, 4], tshirt_2: [0, 2] } } : {})
      .then(res => {
        setColors(textureKey && res?.limits?.[textureKey] ? res.limits[textureKey][1] + 1 : 0)
        setShirts(jacket && res?.limits?.tshirt_2 ? res.limits.tshirt_2[1] + 1 : 0)
      })
      .catch(() => { setColors(0); setShirts(0) })
  }, [items.join(), color, shirt]) // eslint-disable-line react-hooks/exhaustive-deps

  // A / D rodam o boneco enquanto estiverem carregados (igual ao Vestuário).
  useEffect(() => {
    const held = { a: false, d: false }
    const onKey = (down: boolean) => (e: KeyboardEvent) => {
      const key = e.key.toLowerCase()
      if ((key !== 'a' && key !== 'd') || e.repeat || held[key] === down) return
      held[key] = down
      fetchNui('wardrobe:turn', { dir: (held.d ? 1 : 0) - (held.a ? 1 : 0) })
    }
    const down = onKey(true)
    const up = onKey(false)
    window.addEventListener('keydown', down)
    window.addEventListener('keyup', up)
    return () => {
      window.removeEventListener('keydown', down)
      window.removeEventListener('keyup', up)
      fetchNui('wardrobe:turn', { dir: 0 })
    }
  }, [])

  return (
    <div className="shop-stage clothes-stage">
      {children}
      {(colors > 1 || shirts > 1) && (
        <div className="stage-color">
          {([[colors, color, setColor, 'Cor'], [shirts, shirt, setShirt, 'Cor da t-shirt']] as const).filter(([n]) => n > 1).map(([n, value, set, label]) => (
            <div key={label} className="stage-color-row">
              <span className="muted small">{t(label)}</span>
              <button className="btn ghost small" onClick={() => set((value + n - 1) % n)}>‹</button>
              <span className="mono">{value + 1} / {n}</span>
              <button className="btn ghost small" onClick={() => set((value + 1) % n)}>›</button>
            </div>
          ))}
        </div>
      )}
    </div>
  )
}
/** Imagem da caixa: web/public/crates/<id>.webp (ou .png); sem imagem, o ícone de caixa. */
export function CrateArt({ id }: { id: string }) {
  const [step, setStep] = useState(0) // 0 = webp, 1 = png, 2 = sem imagem
  if (step >= 2) return <>📦</>
  return <img className="crate-img" src={`crates/${id}.${step === 0 ? 'webp' : 'png'}`} alt="" draggable={false} onError={() => setStep(n => n + 1)} />
}

function VipNote({ text }: { text: string }) {
  return <div className="vip-note"><span className="vip-chip">VIP</span><span>{text}</span></div>
}

const VIP_PERKS: Record<string, string[]> = {
  clothes: ['Todas as roupas do servidor', 'Também as das caixas e do passe', 'Veste tudo no Vestuário'],
  weapons: ['Todas as skins de armas', 'Também as das caixas e do passe', 'Equipa tudo no Loadout'],
  all: ['Todas as roupas do servidor', 'Todas as skins de armas', 'Caixas e passe incluídos', 'O melhor valor'],
}

/** Emblema de cada VIP (desenho simples em SVG, na cor do nível). */
const VIP_GLYPH: Record<string, React.ReactNode> = {
  clothes: <path d="M8 3 4 5.5 2 10l3.5 1.6V21h13v-9.4L22 10l-2-4.5L16 3c-.6 1.6-2.1 2.6-4 2.6S8.6 4.6 8 3z" />,
  weapons: <path d="M2 9h15l1-2h3v4h-2l-1 2h-4l-1.5 4.5c-.2.6-.8 1-1.4 1H8.5L10 13H6l-1 2H2z" />,
  all: <path d="M3 8l4.5 3.5L12 4l4.5 7.5L21 8l-2 11H5zM5 20.5h14V22H5z" />,
}

const DAY = 86400

/** Aba VIPs: três subscrições de 30 dias pagas em Coins. Preços, datas e compra são do servidor.
 *  Cada nível tem a sua cor e emblema; o de melhor valor brilha (shimmer) e o que o jogador tem mostra os dias que faltam. */
function VipShop({ coins, run, onCoins }: { coins: number; run: Props['run']; onCoins: (coins: number) => void }) {
  const [vip, setVip] = useState<VipData | null>(null)
  const [confirming, setConfirming] = useState<string | null>(null)
  const [busy, setBusy] = useState(false)
  const [burst, setBurst] = useState<{ tier: string; n: number } | null>(null)
  const load = () => run('vip:get').then(res => { if (res.ok) setVip((res as Result & { vip: VipData }).vip) })
  useEffect(() => { load() }, []) // eslint-disable-line react-hooks/exhaustive-deps
  useEffect(() => {
    if (!burst) return
    const id = setTimeout(() => setBurst(null), 1800)
    return () => clearTimeout(id)
  }, [burst])

  const buy = async (tier: string) => {
    setBusy(true)
    const res = (await run('vip:buy', { tier })) as Result & { coins?: number; vip?: VipData }
    setBusy(false)
    setConfirming(null)
    if (res.ok && res.coins !== undefined) onCoins(res.coins)
    if (res.ok) setBurst({ tier, n: Date.now() }) // pequena celebração no cartão comprado
    if (res.ok && res.vip) setVip(res.vip)
    else await load()
  }

  if (!vip) return <div className="center-page"><p className="muted">{t('A carregar a loja…')}</p></div>
  const now = vip.now || Math.floor(Date.now() / 1000)
  const daysLeft = (ends: number) => Math.max(0, Math.ceil((ends - now) / DAY))
  const priceOf = (id: string) => vip.tiers.find(x => x.id === id)?.price ?? 0
  // Poupança do VIP completo face a comprar os outros dois em separado.
  const saveOf = (tier: VipData['tiers'][number]) => {
    if (!(tier.clothes && tier.weapons)) return 0
    const separate = priceOf('clothes') + priceOf('weapons')
    return separate > tier.price ? separate - tier.price : 0
  }
  const mine = vip.tiers.filter(x => x.ends && x.ends > now)

  return (
    <section className="vip-page">
      <header className="vip-hero">
        <div className="vip-hero-text">
          <span className="vip-hero-kicker">{t('Clutch VIP')}</span>
          <h3 className="vip-hero-title">{t('Desbloqueia tudo.')}</h3>
          <span className="vip-hero-sub">{t('Subscrições de {0} dias pagas em Coins. Dão acesso enquanto estão ativas; comprar outra vez prolonga.', vip.days)}</span>
        </div>
        <div className={`vip-hero-status ${mine.length ? 'on' : ''}`}>
          {mine.length ? (
            mine.map(x => (
              <span key={x.id} className={`vip-hero-pill vip-${x.id}`}>
                <b>{t(x.label)}</b> {t('{0} dias', daysLeft(x.ends!))}
              </span>
            ))
          ) : (
            <span className="vip-hero-pill off">{t('Ainda não tens VIP')}</span>
          )}
        </div>
      </header>

      <div className="vip-grid">
        {vip.tiers.map(tier => {
          const active = !!tier.ends && tier.ends > now
          const short = coins < tier.price
          const save = saveOf(tier)
          const left = active ? daysLeft(tier.ends!) : 0
          const pct = active ? Math.min(100, (left / Math.max(1, vip.days)) * 100) : 0
          return (
            <div key={tier.id} className={`vip-card vip-${tier.id} ${tier.best ? 'best' : ''} ${active ? 'active' : ''}`}>
              <span className="vip-glow" aria-hidden />
              {tier.best && <span className="vip-shine" aria-hidden />}
              {tier.best && <span className="vip-ribbon">{t('Mais popular')}</span>}
              {burst?.tier === tier.id && (
                <span className="vip-burst" key={burst.n} aria-hidden>
                  <i className="vip-burst-ring" />
                  {Array.from({ length: 16 }, (_, i) => <i key={i} className="vip-burst-dot" style={{ transform: `rotate(${i * 22.5}deg)`, animationDelay: `${(i % 4) * 30}ms` }} />)}
                </span>
              )}

              <div className="vip-top">
                <span className="vip-emblem"><svg viewBox="0 0 24 24" aria-hidden>{VIP_GLYPH[tier.id] ?? <circle cx="12" cy="12" r="8" />}</svg></span>
                <div className="vip-title">
                  <span className="vip-kicker">VIP · {t('{0} dias', vip.days)}</span>
                  <h4 className="vip-name">{t(tier.label)}</h4>
                </div>
              </div>

              <ul className="vip-perks">
                {(VIP_PERKS[tier.id] ?? []).map(p => <li key={p}><i>✓</i>{t(p)}</li>)}
              </ul>

              {active ? (
                <div className="vip-active">
                  <div className="vip-active-row">
                    <span className="vip-active-tag">● {t('Ativo')}</span>
                    <span className="vip-active-days"><b>{left}</b> {t(left === 1 ? 'dia' : 'dias')}</span>
                  </div>
                  <span className="vip-active-bar"><i style={{ width: `${pct}%` }} /></span>
                  <span className="vip-active-until">{t('Ativo até {0}', vipDate(tier.ends!))}</span>
                </div>
              ) : (
                <div className="vip-price-row">
                  <span className={`vip-price ${short ? 'short' : ''}`}><CoinIcon size={22} /> {fmt(tier.price)}</span>
                  {save > 0 && <span className="vip-save">{t('Poupas {0}', fmt(save))}</span>}
                </div>
              )}

              {confirming === tier.id ? (
                <div className="vip-confirm">
                  <span className="vip-confirm-text">{t('Vais gastar {0} Coins em {1}.', fmt(tier.price), t(tier.label))}</span>
                  <div className="vip-confirm-btns">
                    <button className="vip-cta" disabled={busy} onClick={() => buy(tier.id)}>{t('Confirmar')}</button>
                    <button className="vip-cta ghost" disabled={busy} onClick={() => setConfirming(null)}>{t('Cancelar')}</button>
                  </div>
                </div>
              ) : (
                <button className="vip-cta" disabled={short} onClick={() => setConfirming(tier.id)}>
                  {short ? t('Coins insuficientes') : active ? <>{t('Prolongar {0} dias', vip.days)} · <CoinIcon size={14} /> {fmt(tier.price)}</> : t('Ativar VIP')}
                </button>
              )}
            </div>
          )
        })}
      </div>
      <p className="muted small shop-note">{t('O VIP não te dá os itens para sempre: quando acaba, o que não compraste volta ao padrão. O que comprares na Loja fica sempre teu.')}</p>
    </section>
  )
}
