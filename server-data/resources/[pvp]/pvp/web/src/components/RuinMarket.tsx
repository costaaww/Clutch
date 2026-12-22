// Marketplace da Ruína (NPC MARKETPLACE ou o menu da squad): jogadores a vender a jogadores, com o aspeto do inventário
// (dois painéis escuros com slots). Paga-se e recebe-se pelo banco; o servidor (server/ruin.lua) decide tudo.
import { useEffect, useMemo, useState, type ReactNode } from 'react'
import { t } from '../i18n'
import { call, itemImage, money, onImageError, type OfferRow, type RuinItem, type RuinView } from './Ruin'

const COLS = 6
const ROWS = 5

/** 300000 → "$300K", para caber no slot. */
const short = (n: number) => n >= 1e6 ? `$${+(n / 1e6).toFixed(2)}M` : n >= 1e4 ? `$${+(n / 1e3).toFixed(1)}K` : `$${n}`

/** Grelha de slots do inventário: completa com slots vazios até encher as linhas à vista. */
function Slots({ count, children }: { count: number; children: ReactNode }) {
  const total = Math.max(COLS * ROWS, Math.ceil(count / COLS) * COLS)
  return (
    <div className="rm-slots">
      {children}
      {Array.from({ length: total - count }, (_, i) => <div key={`e${i}`} className="rm-slot empty" />)}
    </div>
  )
}

function Slot({ name, label, left, right, on, dim, onClick }: {
  name: string; label: string; left?: string; right?: string; on: boolean; dim?: boolean; onClick: () => void
}) {
  return (
    <button className={`rm-slot ${on ? 'on' : ''} ${dim ? 'dim' : ''}`} onClick={onClick}>
      <span className="rm-slot-info"><i>{left}</i><b>{right}</b></span>
      <img src={itemImage(name)} onError={onImageError} alt="" draggable={false} />
      <span className="rm-slot-label">{label}</span>
    </button>
  )
}

export function MarketScreen({ view }: { view: RuinView }) {
  const [tab, setTab] = useState<'buy' | 'sell'>('buy')
  const { market, close } = view
  const toClaim = market.mine.filter(o => o.sold).length
  return (
    <div className="rm">
      <div className="rm-panel">
        <div className="rm-head">
          <p>Marketplace</p>
          <button className={tab === 'buy' ? 'on' : ''} onClick={() => setTab('buy')}>{t('Comprar')}</button>
          <button className={tab === 'sell' ? 'on' : ''} onClick={() => setTab('sell')}>
            {t('Vender')}{toClaim > 0 && <em>{toClaim}</em>}
          </button>
          <span className="rm-bank">{t('Banco')} <b>{money(market.bank)}</b></span>
          <button className="rm-close" onClick={close}>ESC</button>
        </div>
        {!market.safe && <div className="rm-warn">{t('Só podes comprar e vender dentro de uma safe zone.')}</div>}
        <div className="rm-cols">{tab === 'buy' ? <Buy view={view} /> : <Sell view={view} />}</div>
      </div>
    </div>
  )
}

function Buy({ view }: { view: RuinView }) {
  const { market, offers } = view
  const [search, setSearch] = useState('')
  const [picked, setPicked] = useState<string | null>(null)
  const [confirm, setConfirm] = useState<number | null>(null) // oferta à espera do segundo clique
  const [busy, setBusy] = useState(false)

  const q = search.trim().toLowerCase()
  const rows = useMemo(() => market.items.filter(r => !q || r.label.toLowerCase().includes(q))
    .sort((a, b) => Number(b.offers > 0) - Number(a.offers > 0)), [market.items, q])
  const item = market.items.find(r => r.item === picked)
  const list = offers && offers.item === picked ? offers.items : []

  const pick = (name: string) => {
    setPicked(name)
    setConfirm(null)
    call('ruin:market:select', { item: name })
  }
  const buy = async (o: OfferRow) => {
    if (confirm !== o.offerId) return setConfirm(o.offerId)
    setConfirm(null)
    setBusy(true)
    await call('ruin:market:buy', { offerId: o.offerId, item: o.item })
    setBusy(false)
  }

  return (
    <>
      <div className="rm-col">
        <input className="rm-input" placeholder={t('Pesquisar...')} value={search} onChange={e => setSearch(e.target.value)} />
        <Slots count={rows.length}>
          {rows.map(r => (
            <Slot key={r.item} name={r.item} label={r.label} left={r.offers > 0 ? `${r.offers}x` : ''} right={r.price ? short(r.price) : ''}
              on={r.item === picked} dim={r.offers === 0} onClick={() => pick(r.item)} />
          ))}
        </Slots>
      </div>
      <div className="rm-col side">
        <Preview name={item?.item} label={item?.label} hint={t('Escolhe um artigo para veres as ofertas.')} />
        <div className="rm-list">
          {item && !list.length && <div className="rm-empty">{t('Ninguém está a vender isto agora.')}</div>}
          {list.map(o => (
            <div key={o.offerId} className="rm-row">
              <span>{o.sellerName}</span>
              <b>{money(o.price)}</b>
              <button className={confirm === o.offerId ? 'ok' : ''} disabled={busy || !market.safe} onClick={() => buy(o)}>
                {confirm === o.offerId ? t('Confirmar') : t('Comprar')}
              </button>
            </div>
          ))}
        </div>
      </div>
    </>
  )
}

function Sell({ view }: { view: RuinView }) {
  const { sellable, mine, safe } = view.market
  const [picked, setPicked] = useState<string | null>(null)
  const [qty, setQty] = useState('1')
  const [price, setPrice] = useState('')
  const [busy, setBusy] = useState(false)
  const item: RuinItem | undefined = sellable.find(i => i.name === picked)

  // Vendeu-se tudo ou saiu do inventário: larga a escolha.
  useEffect(() => { if (picked && !item) setPicked(null) }, [picked, item])

  const n = Math.floor(Number(qty))
  const p = Math.floor(Number(price))
  const valid = !!item && n >= 1 && n <= item.count && p >= 1
  const run = async (event: string, data: Record<string, unknown>) => {
    setBusy(true)
    const res = await call(event, data) as { ok?: boolean } | undefined
    setBusy(false)
    return res?.ok === true
  }
  const publish = async () => {
    if (item && await run('ruin:market:publish', { item: item.name, count: n, price: p })) { setQty('1'); setPrice('') }
  }

  return (
    <>
      <div className="rm-col">
        <div className="rm-title">{t('Inventário')}</div>
        {sellable.length === 0 && <div className="rm-empty">{t('Não tens nada no inventário que se possa anunciar.')}</div>}
        <Slots count={sellable.length}>
          {sellable.map(i => (
            <Slot key={i.name} name={i.name} label={i.label} left={`${i.count}x`} on={i.name === picked}
              onClick={() => { setPicked(i.name); setQty('1'); setPrice('') }} />
          ))}
        </Slots>
      </div>
      <div className="rm-col side">
        <Preview name={item?.name} label={item?.label} hint={t('Escolhe o que queres vender.')} />
        <form className="rm-form" onSubmit={e => { e.preventDefault(); if (valid && !busy && safe) void publish() }}>
          <label>{t('Quantidade')}
            <input className="rm-input" type="number" min={1} max={item?.count ?? 1} value={qty} disabled={!item} onChange={e => setQty(e.target.value)} />
          </label>
          <label>{t('Preço de cada')}
            <input className="rm-input" type="number" min={1} value={price} disabled={!item} onChange={e => setPrice(e.target.value)} />
          </label>
          <button className="ok" disabled={!valid || busy || !safe}>{t('Publicar')}</button>
        </form>
        <div className="rm-title">{t('Minhas ofertas')}</div>
        <div className="rm-list">
          {!mine.length && <div className="rm-empty">{t('Ainda não tens nada à venda.')}</div>}
          {mine.map(o => (
            <div key={o.offerId} className="rm-row">
              <img src={itemImage(o.item)} onError={onImageError} alt="" draggable={false} />
              <span>{o.label}</span>
              <b>{money(o.price)}</b>
              {o.sold
                ? <button className="ok" disabled={busy || !safe} onClick={() => run('ruin:market:claim', { offerId: o.offerId })}>{t('Resgatar')}</button>
                : <button disabled={busy || !safe} onClick={() => run('ruin:market:delete', { offerId: o.offerId })}>{t('Retirar')}</button>}
            </div>
          ))}
        </div>
      </div>
    </>
  )
}

function Preview({ name, label, hint }: { name?: string; label?: string; hint: string }) {
  return (
    <div className="rm-preview">
      {name ? <><img src={itemImage(name)} onError={onImageError} alt="" draggable={false} /><p>{label}</p></> : <span>{hint}</span>}
    </div>
  )
}
