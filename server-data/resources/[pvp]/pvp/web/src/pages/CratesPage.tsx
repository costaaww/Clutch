import { formatNumber, t } from '../i18n'
import { useEffect, useRef, useState } from 'react'
import { CoinIcon } from '../components/Icons'
import type { ClothingData, ClothingRarity, Result, ShopItem, Skin, WardrobeSection } from '../types'
import { normalizeClothing } from '../types'
import type { WardrobeView } from './WardrobePage'
import { useBack } from '../back'
import { WeaponStage } from '../components/WeaponStage'
import { ClothesStage, CrateArt, fanfare, REEL_LEN, REEL_TILE, REEL_TIME, REEL_WIN, tick, type Crate } from './ShopPage'

type SkinView = ShopItem & { rarityId?: string }
interface CratesData extends Result { boxes: Crate[]; catalog: Record<string, SkinView>; rarities: ClothingRarity[]; howToEarn?: string[] }

interface Props {
  coins: number
  run: (event: string, data?: object) => Promise<Result>
  onCoins: (coins: number) => void
  sections: WardrobeSection[]
  skin: Skin
  onView: (view: WardrobeView) => void
  /** Dentro do Inventário: sem scroll próprio, e avisa o Inventário quando uma caixa é aberta (badge do sub-separador). */
  embedded?: boolean
  onChanged?: () => void
}

const fmt = formatNumber

/** Aba Caixas: caixa escolhida em destaque (abre-se aqui, com a roleta), o que pode sair e as caixas do jogador.
 *  O sorteio e o custo (Config.Crates.OpenCost; 0 = grátis) são sempre do servidor. */
export function CratesPage({ coins, run, onCoins, sections, skin, onView, embedded, onChanged }: Props) {
  const [inv, setInv] = useState<CratesData | null>(null)
  const [data, setData] = useState<ClothingData | null>(null)
  const [selected, setSelected] = useState<string | null>(null)
  const [preview, setPreview] = useState<string | null>(null)
  const [confirming, setConfirming] = useState(false)
  const [busy, setBusy] = useState(false)
  const [reel, setReel] = useState<{ items: string[]; offset: number; width: number; spinning: boolean; won: string; count?: number } | null>(null)
  const hero = useRef<HTMLDivElement>(null)
  const track = useRef<HTMLDivElement>(null)

  const load = () => run('inventory:get').then(res => { if (res.ok) setInv(res as CratesData) })
  useEffect(() => {
    load()
    run('clothing:get').then(res => { if (res.ok) setData(normalizeClothing(res)) })
  }, []) // eslint-disable-line react-hooks/exhaustive-deps

  const boxes = inv?.boxes ?? []
  const crate = boxes.find(c => c.id === selected) ?? boxes.find(c => (c.count ?? 0) > 0) ?? boxes[0]
  const left = crate?.count ?? 0
  const keys = crate?.keys ?? 0
  // Com chave grátis (códigos) abrir não custa Coins; o servidor decide na mesma.
  const price = keys > 0 ? 0 : crate?.price ?? 0
  const unopened = boxes.reduce((s, b) => s + (b.count ?? 0), 0)
  const catalog = inv?.catalog ?? {}
  const rarities = inv?.rarities ?? []

  useBack(reel?.spinning ? () => {} : preview ? () => setPreview(null) : reel ? () => setReel(null) : confirming ? () => setConfirming(false) : null)

  // Clique de cada peça que passa pela linha do meio enquanto a roleta gira.
  useEffect(() => {
    if (!reel?.spinning || !reel.offset) return
    let last = -1, frame = 0
    const half = reel.width / 2
    const loop = () => {
      const el = track.current
      if (el) {
        const x = new DOMMatrixReadOnly(getComputedStyle(el).transform).m41
        const index = Math.floor((half - x) / REEL_TILE)
        if (index !== last) { if (last >= 0) tick(); last = index }
      }
      frame = requestAnimationFrame(loop)
    }
    frame = requestAnimationFrame(loop)
    return () => cancelAnimationFrame(frame)
  }, [reel?.spinning, reel?.offset, reel?.width])

  // Igual a Store.Drops (server/admin.lua): sem itens = todas as peças de roupa pagas; com itens = esses (roupa do teu sexo, skins).
  const sex = data?.sex ?? 'm'
  const rarityOf = (pid: string) => rarities.find(r => r.id === (catalog[pid]?.rarityId ?? data?.rarity[pid] ?? 'Common')) ?? rarities[0]
  const drops: string[] = []
  if (crate?.items.length) {
    for (const pid of crate.items) if (catalog[pid] || pid.split(':')[1] === sex) drops.push(pid)
  } else if (crate) {
    for (const s of data?.slots ?? []) {
      if (s.free || s.only) continue
      for (const n of data?.list?.[sex]?.[s.key] ?? []) {
        const free = n === (s.prop ? -1 : 0) || s.extraFree?.includes(n) || data?.defaults?.[sex]?.[s.key] === n
        if (!free) drops.push(`cloth:${sex}:${s.key}:${n}`)
      }
    }
  }
  const byRarity = rarities.map(r => ({ r, items: drops.filter(pid => rarityOf(pid)?.id === r.id) })).filter(g => g.items.length > 0)
  const custom = crate?.weights && Object.keys(crate.weights).length > 0 ? crate.weights : null
  const itemWeight = (pid: string) => custom?.[pid] ?? rarityOf(pid)?.weight ?? 1
  const total = (custom ? drops.reduce((s, pid) => s + itemWeight(pid), 0) : byRarity.reduce((s, g) => s + (g.r.weight ?? 0), 0)) || 1
  const pct = (n: number) => Math.round((n / total) * 1000) / 10
  const groupPct = (g: { r: ClothingRarity; items: string[] }) => (custom ? pct(g.items.reduce((s, pid) => s + itemWeight(pid), 0)) : pct(g.r.weight ?? 0))
  const chance = (pid: string) => {
    if (custom) return pct(itemWeight(pid))
    const g = byRarity.find(x => x.r.id === rarityOf(pid)?.id)
    return g ? Math.round(((g.r.weight ?? 0) / total / g.items.length) * 1000) / 10 : 0
  }
  const photo = (pid: string) => catalog[pid]?.icon ?? `../../clothes/${pid.split(':').slice(1).join('_')}.webp`
  const nameOf = (pid: string) => {
    if (catalog[pid]) return `${t(catalog[pid].weaponLabel)} · ${t(catalog[pid].label)}`
    const [, ps, k, n] = pid.split(':')
    const label = sections.flatMap(x => x.fields).find(f => f.key === k)?.label ?? k
    return data?.customNames?.[pid] ?? data?.names?.[ps]?.[k]?.[n] ?? `${t(label)} ${n}`
  }
  // Cor da caixa: a da raridade mais alta que pode sair (dá o brilho do destaque).
  const theme = byRarity.length ? byRarity[byRarity.length - 1].r.color : '#f5b942'
  /** Cor da barra de cada cartão: a raridade mais alta dos itens com raridade conhecida dessa caixa. */
  const topColor = (c: Crate) => {
    let best = -1
    for (const pid of c.items) best = Math.max(best, rarities.findIndex(r => r.id === (catalog[pid]?.rarityId ?? data?.rarity[pid])))
    return best >= 0 ? rarities[best].color : theme
  }

  const filler = () => {
    let roll = Math.random() * byRarity.reduce((s, g) => s + (g.r.weight ?? 0), 0)
    for (const g of byRarity) {
      roll -= g.r.weight ?? 0
      if (roll <= 0) return g.items[Math.floor(Math.random() * g.items.length)]
    }
    return drops[0]
  }

  const open = async () => {
    if (!crate) return
    setBusy(true)
    const res = (await run('inventory:openBox', { id: crate.id })) as Result & { coins?: number; id?: string; count?: number; keys?: number }
    setBusy(false)
    setConfirming(false)
    if (!res.ok || !res.id) return
    if (res.coins !== undefined) onCoins(res.coins)
    if (res.keys !== undefined) setInv(v => (v ? { ...v, boxes: v.boxes.map(b => (b.id === crate.id ? { ...b, keys: res.keys } : b)) } : v))
    const items = Array.from({ length: REEL_LEN }, filler)
    items[REEL_WIN] = res.id
    const width = Math.max(320, (hero.current?.clientWidth ?? 900) - 48)
    const jitter = (Math.random() - 0.5) * (REEL_TILE - 24)
    const offset = REEL_WIN * REEL_TILE + REEL_TILE / 2 - width / 2 + jitter
    setReel({ items, offset: 0, width, spinning: true, won: res.id, count: res.count })
    requestAnimationFrame(() => requestAnimationFrame(() => setReel(r => (r ? { ...r, offset } : r))))
  }

  // Skin de arma: a arma em 3D com a skin aplicada (como no Inventário e na Loja).
  if (preview && catalog[preview]) {
    const item = catalog[preview]
    const r = rarityOf(preview)
    const color = r?.color ?? item.color
    return (
      <div className="shop-stage">
        <WeaponStage weapon={item.weapon} skin={item.model} layout="center" />
        <div className="stage-head">
          <button className="stage-back" onClick={() => setPreview(null)}>{t('‹ Voltar')}</button>
          <div className="muted small">{t(crate?.label ?? '')} · {t(item.weaponLabel)}</div>
          <span className="stage-rarity" style={{ '--r': color, '--r-soft': color + '33', '--r-mid': color + '55', '--r-strong': color + '99' } as React.CSSProperties}>{t(r?.label ?? item.rarity)}</span>
          <h2>{t(item.label)}</h2>
          <p className="muted small">{t('Pode sair nesta caixa · {0}%', chance(preview))}</p>
        </div>
      </div>
    )
  }

  if (preview) {
    const r = rarityOf(preview)
    const [, s, k, n] = preview.split(':')
    const label = sections.flatMap(x => x.fields).find(f => f.key === k)?.label ?? k
    return (
      <ClothesStage items={[preview]} focus={preview} skin={skin} sections={sections} onView={onView}>
        <div className="stage-head">
          <button className="stage-back" onClick={() => setPreview(null)}>{t('‹ Voltar')}</button>
          <div className="muted small">{crate?.label} · {t(label)}</div>
          {r && <span className="stage-rarity" style={{ '--r': r.color, '--r-soft': r.color + '33', '--r-mid': r.color + '55', '--r-strong': r.color + '99' } as React.CSSProperties}>{t(r.label)}</span>}
          <h2>{data?.customNames?.[preview] ?? data?.names?.[s]?.[k]?.[n] ?? `${t(label)} ${n}`}</h2>
          <p className="muted small">{t('A / D para rodar o boneco.')}</p>
        </div>
      </ClothesStage>
    )
  }

  const tile = (pid: string, key: string) => {
    const r = rarityOf(pid)
    return (
      <div key={key} className={`cloth-tile crate-drop ${catalog[pid] ? 'skin' : ''}`} style={{ '--r': r?.color } as React.CSSProperties}>
        <img src={photo(pid)} alt="" decoding="async" draggable={false} onError={e => { e.currentTarget.style.display = 'none' }} />
      </div>
    )
  }

  const won = reel ? rarityOf(reel.won) : null
  const level = won ? Math.max(0, rarities.findIndex(r => r.id === won.id)) : 0
  const canOpen = !!crate && left > 0 && drops.length > 0 && coins >= price && !busy

  return (
    <div className={`crates-page ${embedded ? 'embedded' : ''}`}>
      <div className="cp-main">
        <section className={`cp-hero ${reel ? 'opening' : ''}`} ref={hero} style={{ '--r': reel && won ? won.color : theme } as React.CSSProperties}>
          {!inv && <p className="muted">{t('A carregar…')}</p>}
          {inv && !crate && <p className="muted">{t('Ainda não há caixas no servidor.')}</p>}
          {crate && !reel && (
            <>
              <span className="cp-eyebrow">{t('Caixa')}</span>
              <div className="cp-hero-art"><CrateArt id={crate.id} /></div>
              <h2 className="cp-hero-name">{t(crate.label)}</h2>
              <span className="cp-hero-count">{t('Tens {0}', left)}</span>
              {keys > 0 && <span className="cp-keys">{keys === 1 ? t('1 chave grátis') : t('{0} chaves grátis', keys)}</span>}
              <div className="cp-hero-actions">
                {confirming ? (
                  <>
                    <button className="btn" disabled={busy} onClick={open}>{t('Confirmar')} · <CoinIcon /> {fmt(price)}</button>
                    <button className="btn ghost" disabled={busy} onClick={() => setConfirming(false)}>{t('Cancelar')}</button>
                  </>
                ) : (
                  <button className="btn cp-open" disabled={!canOpen} onClick={() => (price > 0 ? setConfirming(true) : open())}>
                    {left <= 0 ? t('Não tens esta caixa') : coins < price ? t('Coins insuficientes') : keys > 0 ? t('Abrir grátis') : t('Abrir')}
                    {left > 0 && price > 0 && <> · <CoinIcon /> {fmt(price)}</>}
                  </button>
                )}
              </div>
              {price > 0 && <p className="muted small cp-note">{t('Cada caixa abre com uma chave ({0} Coins). Podem sair itens repetidos: ficam a contar no Inventário.', fmt(price))}</p>}
            </>
          )}
          {crate && reel && won && (
            <div className={`cp-open-view ${reel.spinning ? '' : 'revealed'}`}>
              <div className="crate-reel" style={{ width: reel.width }}>
                <div className="crate-reel-track" ref={track} style={{ transform: `translateX(${-reel.offset}px)`, transition: reel.offset ? `transform ${REEL_TIME}ms cubic-bezier(.06,.72,.16,1)` : 'none' }}
                  onTransitionEnd={() => { setReel(r => (r ? { ...r, spinning: false } : r)); fanfare(level); load(); onChanged?.() }}>
                  {reel.items.map((pid, i) => tile(pid, `${i}`))}
                </div>
                <div className="crate-reel-marker" />
              </div>
              {!reel.spinning && (
                <div className={`cp-won level-${level}`}>
                  <span className="cp-eyebrow">{t('Recebeste')}</span>
                  <div className="cp-won-card">
                    <img src={photo(reel.won)} alt="" decoding="async" draggable={false} onError={e => { e.currentTarget.style.display = 'none' }} />
                  </div>
                  <span className="cp-won-rarity">{t(won.label)}</span>
                  <h2 className="cp-won-name">{nameOf(reel.won)}</h2>
                  {(reel.count ?? 1) > 1 && <span className="cr-dup">{t('Repetido · agora tens ×{0}', reel.count ?? 1)}</span>}
                  <div className="cp-hero-actions">
                    {left > 0 && <button className="btn" disabled={!canOpen} onClick={() => (price > 0 ? setConfirming(true) : open())}>{keys > 0 ? t('Abrir outra grátis') : t('Abrir outra')}{price > 0 && <> · <CoinIcon /> {fmt(price)}</>}</button>}
                    <button className="btn ghost" onClick={() => setPreview(reel.won)}>{t('Ver')}</button>
                    <button className="btn ghost" onClick={() => setReel(null)}>{t('Fechar')}</button>
                  </div>
                  {confirming && (
                    <div className="cp-hero-actions">
                      <button className="btn small" disabled={busy} onClick={() => { setReel(null); open() }}>{t('Confirmar')}</button>
                      <button className="btn ghost small" disabled={busy} onClick={() => setConfirming(false)}>{t('Cancelar')}</button>
                    </div>
                  )}
                </div>
              )}
            </div>
          )}
        </section>

        <aside className="cp-side">
          <div className="panel cp-odds">
            <h4>{t('O que pode sair')}</h4>
            <div className="cp-odds-list">
              {byRarity.map(g => (
                <div key={g.r.id} className="cp-odds-group">
                  <div className="cp-odds-head" style={{ color: g.r.color }}>
                    <b>{t(g.r.label)}</b>
                    <span className="mono">{groupPct(g)}%</span>
                  </div>
                  {g.items.map(pid => (
                    <div key={pid} className={`cp-odds-item ${reel?.spinning ? '' : 'clickable'}`} style={{ '--r': g.r.color } as React.CSSProperties}
                      onClick={reel?.spinning ? undefined : () => setPreview(pid)} title={catalog[pid] ? t('Ver a arma com esta skin') : t('Ver no boneco')}>
                      <span className="cp-odds-art"><img src={photo(pid)} alt="" decoding="async" draggable={false} onError={e => { e.currentTarget.style.visibility = 'hidden' }} /></span>
                      <span className="cp-odds-name">{nameOf(pid)}</span>
                      <span className="cp-odds-pct mono">{chance(pid)}%</span>
                      {!reel?.spinning && <span className="cp-odds-eye" aria-hidden>{t('Ver')}</span>}
                    </div>
                  ))}
                </div>
              ))}
            </div>
          </div>
          <div className="panel cp-earn">
            <h4>{t('Como ganhar')}</h4>
            <ul>{(inv?.howToEarn ?? []).map(line => <li key={line}>{t(line)}</li>)}</ul>
            {price > 0 && <p className="muted small cp-cost"><CoinIcon /> {t('Abrir uma caixa custa {0} Coins (a chave).', fmt(price))}</p>}
          </div>
        </aside>
      </div>

      <section className="cp-mine">
        <div className="cp-mine-head">
          <h4>{t('As tuas caixas')}</h4>
          <span className="muted small">{t('{0} por abrir', unopened)}</span>
        </div>
        <div className="cp-grid">
          {boxes.map(c => (
            <button key={c.id} style={{ '--r': topColor(c) } as React.CSSProperties} className={`cp-card ${c.id === crate?.id ? 'active' : ''} ${(c.count ?? 0) > 0 ? '' : 'empty'}`} disabled={!!reel?.spinning}
              onClick={() => { setSelected(c.id); setReel(null); setConfirming(false) }}>
              {(c.count ?? 0) > 0 && <span className="cp-card-count mono">×{c.count}</span>}
              {(c.keys ?? 0) > 0 && <span className="cp-card-keys mono" title={t('{0} chaves grátis', c.keys ?? 0)}>{t('{0} grátis', c.keys ?? 0)}</span>}
              <span className="cp-card-art"><CrateArt id={c.id} /></span>
              <b className="cp-card-name">{t(c.label)}</b>
            </button>
          ))}
        </div>
      </section>
    </div>
  )
}
