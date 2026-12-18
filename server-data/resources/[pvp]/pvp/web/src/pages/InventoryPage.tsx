import { t } from '../i18n'
import { useEffect, useState } from 'react'
import type { ClothingData, ClothingRarity, Result, Settings, ShopItem, Skin, VipData, WardrobeSection } from '../types'
import { normalizeClothing } from '../types'
import { fetchNui } from '../hooks/useNui'
import type { WardrobeView } from './WardrobePage'
import { ClothesStage, vipDate, type Crate } from './ShopPage'
import { CratesPage } from './CratesPage'
import { WeaponStage } from '../components/WeaponStage'
import { useBack } from '../back'

type InvTab = 'weapons' | 'clothes' | 'crates' | 'other'
const INV_TABS: [InvTab, string][] = [['weapons', 'Armas'], ['clothes', 'Roupas'], ['crates', 'Caixas'], ['other', 'Outros']]
type SkinView = ShopItem & { rarityId?: string }
interface InventoryData extends Result { skins: SkinView[]; boxes: Crate[]; catalog: Record<string, SkinView>; rarities: ClothingRarity[]; sounds?: { id: string; label: string }[]; soundId?: string; counts?: Record<string, number>; vip?: VipData }

interface Props {
  coins: number
  run: (event: string, data?: object) => Promise<Result>
  onCoins: (coins: number) => void
  onSettings: (settings: Settings) => void
  sections: WardrobeSection[]
  skin: Skin
  onView: (view: WardrobeView) => void
}

/** Inventário: tudo o que o jogador tem (skins de armas, roupa, caixas por abrir). A posse vem sempre do servidor. */
export function InventoryPage({ coins, run, onCoins, onSettings, sections, skin, onView }: Props) {
  const [tab, setTab] = useState<InvTab>('weapons')
  const [inv, setInv] = useState<InventoryData | null>(null)
  const [clothing, setClothing] = useState<ClothingData | null>(null)
  // Pré-visualização (como na Loja): uma skin de arma em 3D ou uma peça de roupa vestida no boneco.
  const [preview, setPreview] = useState<{ kind: 'skin'; item: SkinView } | { kind: 'cloth'; pid: string } | null>(null)
  useBack(preview ? () => setPreview(null) : null)

  const load = () => run('inventory:get').then(res => { if (res.ok) setInv(res as InventoryData) })
  useEffect(() => { load() }, []) // eslint-disable-line react-hooks/exhaustive-deps
  useEffect(() => { if (tab === 'clothes') run('clothing:get').then(res => { if (res.ok) setClothing(normalizeClothing(res)) }) }, [tab]) // eslint-disable-line react-hooks/exhaustive-deps

  const boxes = inv?.boxes ?? []
  // Quantas vezes tem cada item (só os repetidos vêm do servidor).
  const countBadge = (id: string) => { const n = inv?.counts?.[id] ?? 0; return n > 1 ? <span className="inv-count mono">×{n}</span> : null }
  const [cratesKey, setCratesKey] = useState(0)
  const tabs = (
    <div className="inv-bar">
    <nav className="shop-tabs">
      {INV_TABS.map(([id, label]) => (
        <button key={id} className={`shop-tab ${tab === id ? 'active' : ''}`} onClick={() => { setPreview(null); setTab(id) }}>
          {t(label)}{id === 'crates' && boxes.some(b => (b.count ?? 0) > 0) && <span className="adm-badge">{boxes.reduce((s, b) => s + (b.count ?? 0), 0)}</span>}
        </button>
      ))}
    </nav>
    <RedeemCode run={run} onDone={() => { load(); setCratesKey(k => k + 1); setPreview(null); setTab('crates') }} />
    </div>
  )

  if (preview?.kind === 'skin') {
    const item = preview.item
    return (
      <div className="shop-stage">
        <WeaponStage weapon={item.weapon} skin={item.model} layout="center" />
        <div className="stage-head">
          <button className="stage-back" onClick={() => setPreview(null)}>{t('‹ Voltar')}</button>
          <div className="muted small">{t('Inventário')} · {t(item.weaponLabel)}</div>
          <span className="stage-rarity" style={{ '--r': item.color, '--r-soft': item.color + '33', '--r-mid': item.color + '55', '--r-strong': item.color + '99' } as React.CSSProperties}>{t(item.rarity)}</span>
          <h2>{t(item.label)}</h2>
          <p className="muted small">{t('Equipa as skins no Loadout, em cada arma.')}</p>
        </div>
      </div>
    )
  }

  if (tab === 'crates') {
    return (
      <div className="shop inv">
        {tabs}
        {/* Caixas: destaque com a abertura, o que pode sair e as caixas do jogador (CratesPage). */}
        <CratesPage key={cratesKey} coins={coins} run={run} onCoins={onCoins} sections={sections} skin={skin} onView={onView} onChanged={load} embedded />
      </div>
    )
  }

  if (tab === 'other') {
    // Sons de kill: o servidor só deixa usar os que o jogador tem.
    const use = async (id: string) => {
      const res = (await run('inventory:useSound', { id })) as Result & { settings?: Settings }
      if (res.ok && res.settings) { onSettings(res.settings); setInv(i => (i ? { ...i, soundId: id } : i)) }
    }
    return (
      <div className="shop inv">
        {tabs}
        <h3 className="inv-title">{t('Sons de kill')}</h3>
        <div className="inv-grid">
          {(inv?.sounds ?? []).map(s => (
            <div key={s.id} className="inv-card inv-sound">
              <b>{t(s.label)}</b>
              <div className="inv-sound-actions">
                <button className="btn ghost small" onClick={() => fetchNui('settings:preview', { id: s.id })}>{t('Ouvir')}</button>
                {inv?.soundId === s.id
                  ? <span className="tag accent">{t('Em uso')}</span>
                  : <button className="btn small" onClick={() => use(s.id)}>{t('Usar')}</button>}
              </div>
            </div>
          ))}
        </div>
      </div>
    )
  }

  if (tab === 'weapons') {
    const skins = [...(inv?.skins ?? [])].sort((a, b) => a.weaponLabel.localeCompare(b.weaponLabel) || a.label.localeCompare(b.label))
    return (
      <div className="shop inv">
        {tabs}
        {inv?.vip?.weapons && <p className="muted small inv-vip">{t('VIP ativo até {0}: as skins com VIP podes usar enquanto durar.', vipDate(inv.vip.weapons))}</p>}
        {inv && skins.length === 0 && <p className="muted inv-empty">{t('Ainda não tens skins de armas.')}</p>}
        <div className="inv-grid">
          {skins.map(s => (
            <div key={s.id} className="offer inv-offer clickable" style={{ '--r': s.color } as React.CSSProperties} onClick={() => setPreview({ kind: 'skin', item: s })} title={t('Ver a arma')}>
              <div className="offer-art"><img src={s.icon} alt="" draggable={false} />{countBadge(s.id)}{s.vip && <span className="ws-vip">VIP</span>}</div>
              <div className="offer-info">
                <span className="offer-rarity">{t(s.rarity)}</span>
                <b className="offer-name">{t(s.label)}</b>
                <span className="muted small">{t(s.weaponLabel)}</span>
              </div>
            </div>
          ))}
        </div>
      </div>
    )
  }

  // Roupa: só as peças do sexo da personagem (as outras não se podem vestir), por campo.
  const sex = clothing?.sex ?? 'm'
  const label = (key: string) => sections.flatMap(s => s.fields).find(f => f.key === key)?.label ?? key
  const owned = (clothing?.owned ?? []).filter(pid => pid.split(':')[1] === sex)
  const keys = [...new Set(owned.map(pid => pid.split(':')[2]))]
  const rarityOf = (pid: string) => clothing?.rarities.find(r => r.id === (clothing.rarity[pid] ?? 'Common')) ?? clothing?.rarities[0]
  const nameOf = (pid: string) => {
    const [, s, k, n] = pid.split(':')
    return clothing?.customNames?.[pid] ?? clothing?.names?.[s]?.[k]?.[n] ?? `${t(label(k))} ${n}`
  }

  if (preview?.kind === 'cloth') {
    const pid = preview.pid
    const r = rarityOf(pid)
    return (
      <ClothesStage items={[pid]} focus={pid} skin={skin} sections={sections} onView={onView}>
        <div className="stage-head">
          <button className="stage-back" onClick={() => setPreview(null)}>{t('‹ Voltar')}</button>
          <div className="muted small">{t('Inventário')} · {t(label(pid.split(':')[2]))}</div>
          {r && <span className="stage-rarity" style={{ '--r': r.color, '--r-soft': r.color + '33', '--r-mid': r.color + '55', '--r-strong': r.color + '99' } as React.CSSProperties}>{t(r.label)}</span>}
          <h2>{nameOf(pid)}</h2>
          <p className="muted small">{t('A / D para rodar o boneco.')} {t('Veste a peça no separador Vestuário.')}</p>
        </div>
      </ClothesStage>
    )
  }

  return (
    <div className="shop inv">
      {tabs}
      {clothing?.vip && <p className="muted small inv-vip">{t('VIP ativo até {0}: podes vestir todas as roupas no Vestuário.', vipDate(clothing.vip))}</p>}
      {clothing && owned.length === 0 && <p className="muted inv-empty">{t('Ainda não tens peças de roupa.')}</p>}
      {keys.map(key => (
        <section key={key} className="inv-group">
          <h4>{t(label(key))}</h4>
          <div className="inv-grid inv-cloth-grid">
            {owned.filter(pid => pid.split(':')[2] === key).map(pid => {
              const [, s, k, n] = pid.split(':')
              const name = nameOf(pid)
              return (
                <div key={pid} className="offer inv-offer inv-cloth clickable" style={{ '--r': rarityOf(pid)?.color } as React.CSSProperties} title={name} onClick={() => setPreview({ kind: 'cloth', pid })}>
                  <div className="offer-art"><img src={`../../clothes/${s}_${k}_${n}.webp`} alt="" decoding="async" draggable={false} onError={e => { e.currentTarget.style.visibility = 'hidden' }} />{countBadge(pid)}</div>
                  <div className="offer-info">
                    <span className="offer-rarity">{t(rarityOf(pid)?.label ?? '')}</span>
                    <b className="offer-name">{name}</b>
                    <span className="muted small">{t(label(k))}</span>
                  </div>
                </div>
              )
            })}
          </div>
        </section>
      ))}
    </div>
  )
}

/** Campo "Código" (códigos promocionais, Config.Codes). O servidor valida tudo: existe, está dentro do prazo, ainda não foi usado. */
function RedeemCode({ run, onDone }: { run: (event: string, data?: object) => Promise<Result>; onDone: () => void }) {
  const [code, setCode] = useState('')
  // A mensagem (sucesso, inválido, expirado, já usado) aparece como aviso: run() já a mostra.
  const [busy, setBusy] = useState(false)
  const clean = code.trim()
  const submit = async (e: React.FormEvent) => {
    e.preventDefault()
    if (!clean || busy) return
    setBusy(true)
    const res = await run('code:redeem', { code: clean })
    setBusy(false)
    if (res.ok) { setCode(''); onDone() }
  }
  return (
    <form className="inv-code" onSubmit={submit}>
      <input className="coin-redeem-input" placeholder={t('Código')} value={code} spellCheck={false} maxLength={32}
        onChange={e => setCode(e.target.value)} />
      <button className="btn" type="submit" disabled={!clean || busy}>{busy ? t('A verificar…') : t('Usar código')}</button>
    </form>
  )
}
