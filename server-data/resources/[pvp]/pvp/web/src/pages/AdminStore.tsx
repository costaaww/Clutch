import { t } from '../i18n'
import { useEffect, useState } from 'react'
import type { ClothingRarity, Result } from '../types'
import type { Crate } from './ShopPage'

// Admin → Loja: pacotes de skins, raridades, pacotes de roupa e caixas. O servidor valida e grava tudo (server/store.lua).

interface Bundle { id: string; label: string; discount: number; items: string[]; start?: string }
interface Pack { id: string; label: string; price: number; start?: string; m: [string, number][]; f: [string, number][] }
interface SkinRow { id: string; weapon: string; label: string; rarity: string; icon?: string; passOnly?: boolean }
interface StoreData extends Result {
  bundles: Bundle[]; bundleNow: string; packs: Pack[]; crates: Crate[]; skins: SkinRow[]
  skinRarities: { id: string; label: string; color: string; price: number }[]
  clothRarities: ClothingRarity[]; clothRarity: Record<string, string>
  slots: { key: string; label: string }[]; list: Record<string, Record<string, number[]>>; today: string
}
type Tab = 'bundles' | 'rarity' | 'packs' | 'crates'
type Run = (event: string, data?: object) => Promise<Result>

const photo = (pid: string) => `../../clothes/${pid.split(':').slice(1).join('_')}.webp`

function Row({ label, children }: { label: string; children: React.ReactNode }) {
  return <label className="adm-field"><span>{t(label)}</span><div>{children}</div></label>
}

/** Escolhe itens com foto: roupa (por sexo e campo) e, se withSkins, skins de armas. Clicar marca/desmarca. */
function PiecePicker({ data, value, onChange, withSkins = false, weights, onWeights }: {
  data: StoreData; value: string[]; onChange: (v: string[]) => void; withSkins?: boolean
  /** Caixas: chance de cada item (peso relativo; vazio = peso da raridade). */
  weights?: Record<string, number>; onWeights?: (w: Record<string, number>) => void
}) {
  const [sex, setSex] = useState('m')
  const [slot, setSlot] = useState(data.slots[0]?.key ?? '')
  const [q, setQ] = useState('')
  const skinMode = slot === '*skins'
  const skinOf = (id: string) => data.skins.find(s => s.id === id)
  const pic = (id: string) => skinOf(id)?.icon ?? photo(id)
  const colorOf = (id: string) => {
    const r = skinOf(id)?.rarity ?? data.clothRarity?.[id] ?? 'Common'
    return (data.clothRarities.find(x => x.id === r) ?? data.skinRarities.find(x => x.id === r))?.color
  }
  const nameOf = (id: string) => { const s = skinOf(id); return s ? `${s.weapon} · ${s.label}` : id.split(':').slice(1).join(' ') }
  const qq = q.trim().toLowerCase()
  const options = skinMode
    ? data.skins.filter(s => !s.passOnly && (!qq || `${s.weapon} ${s.label}`.toLowerCase().includes(qq))).map(s => s.id)
    : (data.list?.[sex]?.[slot] ?? []).filter(n => n > 0 && (!qq || String(n).includes(qq))).map(n => `cloth:${sex}:${slot}:${n}`)
  const rarityWeight = (id: string) => data.clothRarities.find(r => r.id === (skinOf(id)?.rarity ?? data.clothRarity?.[id] ?? 'Common'))?.weight ?? 1
  const weightOf = (id: string) => weights?.[id] ?? rarityWeight(id)
  const totalWeight = value.reduce((s, id) => s + weightOf(id), 0) || 1
  const toggle = (id: string) => onChange(value.includes(id) ? value.filter(x => x !== id) : [...value, id])
  return (
    <div className="st-picker">
      <div className="st-inline">
        {!skinMode && (
          <div className="st-seg">
            {[['m', 'Masculino'], ['f', 'Feminino']].map(([id, label]) => (
              <button key={id} className={sex === id ? 'active' : ''} onClick={() => setSex(id)}>{t(label)}</button>
            ))}
          </div>
        )}
        <input className="st-find" value={q} placeholder={t(skinMode ? 'Pesquisar skin' : 'Número')} onChange={e => setQ(e.target.value)} />
        <span className="muted small">{t('{0} escolhidas', value.length)}</span>
        {value.length > 0 && <button className="btn ghost small" onClick={() => onChange([])}>{t('Limpar')}</button>}
      </div>
      <div className="st-slots">
        {data.slots.map(s => <button key={s.key} className={slot === s.key ? 'active' : ''} onClick={() => setSlot(s.key)}>{t(s.label)}</button>)}
        {withSkins && <button className={skinMode ? 'active' : ''} onClick={() => setSlot('*skins')}>{t('Skins de armas')}</button>}
      </div>
      <div className="st-grid">
        {options.map(id => (
          <button key={id} className={`st-tile ${value.includes(id) ? 'on' : ''}`} style={{ '--r': colorOf(id) } as React.CSSProperties} title={nameOf(id)} onClick={() => toggle(id)}>
            <img src={pic(id)} alt="" decoding="async" draggable={false} onError={e => { e.currentTarget.style.visibility = 'hidden' }} />
            <span>{skinMode ? nameOf(id) : id.split(':')[3]}</span>
          </button>
        ))}
        {options.length === 0 && <div className="adm-empty">{t('Nada para mostrar.')}</div>}
      </div>
      {value.length > 0 && !weights && (
        <div className="st-chips">
          {value.map(id => (
            <button key={id} className="st-chip" title={t('Remover')} style={{ borderColor: colorOf(id) }} onClick={() => toggle(id)}>
              <img src={pic(id)} alt="" onError={e => { e.currentTarget.style.visibility = 'hidden' }} />
              <span>{nameOf(id)}</span> ×
            </button>
          ))}
        </div>
      )}
      {value.length > 0 && weights && (
        <div className="st-odds">
          <p className="adm-hint">{t('Chance de cada item: é relativa (o total não precisa de dar 100). Vazio = a da raridade. Itens que o jogador já tem não saem e a chance deles reparte-se pelos outros.')}</p>
          {value.map(id => (
            <div key={id} className="st-odd" style={{ borderColor: colorOf(id) }}>
              <img src={pic(id)} alt="" onError={e => { e.currentTarget.style.visibility = 'hidden' }} />
              <span className="st-odd-name">{nameOf(id)}</span>
              <input type="number" min={0.01} step={0.01} value={weights[id] ?? ''} placeholder={String(rarityWeight(id))}
                onChange={e => { const next = { ...weights }; if (e.target.value === '') delete next[id]; else next[id] = Number(e.target.value); onWeights?.(next) }} />
              <b className="mono">{(Math.round((weightOf(id) / totalWeight) * 1000) / 10).toFixed(1)}%</b>
              <button className="btn ghost small" title={t('Remover')} onClick={() => toggle(id)}>×</button>
            </div>
          ))}
        </div>
      )}
    </div>
  )
}
export function AdminStore({ run }: { run: Run }) {
  const [data, setData] = useState<StoreData | null>(null)
  const [tab, setTab] = useState<Tab>('bundles')
  const [edit, setEdit] = useState<{ kind: 'bundle' | 'pack' | 'crate'; value: Record<string, unknown>; isNew: boolean } | null>(null)
  const [confirm, setConfirm] = useState<string | null>(null)
  const [q, setQ] = useState('')
  const [busy, setBusy] = useState(false)

  const call = async (payload: object) => {
    setBusy(true)
    const res = (await run('admin:store', payload)) as StoreData
    setBusy(false)
    if (res.ok && Array.isArray(res.bundles)) setData(res)
    return res
  }
  useEffect(() => { call({ action: 'get' }) }, []) // eslint-disable-line react-hooks/exhaustive-deps

  if (!data) return <p className="muted">{t('A carregar…')}</p>

  const del = async (key: string, payload: object) => {
    if (confirm !== key) return setConfirm(key)
    setConfirm(null)
    await call(payload)
  }
  const saveEdit = async () => {
    if (!edit) return
    const v = edit.value
    let payload: object
    if (edit.kind === 'pack') {
      const pieces = (v.pieces as string[]) ?? []
      const of = (s: string) => pieces.filter(p => p.split(':')[1] === s).map(p => [p.split(':')[2], Number(p.split(':')[3])])
      payload = { action: 'pack', pack: { id: v.id, label: v.label, price: Number(v.price), start: v.start, m: of('m'), f: of('f') } }
    } else if (edit.kind === 'bundle') payload = { action: 'bundle', bundle: { ...v, discount: Number(v.discount) } }
    else payload = { action: 'crate', crate: { ...v, price: Number(v.price) } }
    const res = await call(payload)
    if (res.ok) setEdit(null)
  }
  const set = (k: string, val: unknown) => setEdit(e => (e ? { ...e, value: { ...e.value, [k]: val } } : e))
  const skinName = (id: string) => { const s = data.skins.find(x => x.id === id); return s ? `${s.weapon} · ${s.label}` : id }
  const qq = q.trim().toLowerCase()

  // ---------- editor (pacote de skins / pacote de roupa / caixa) ----------
  if (edit) {
    const v = edit.value
    const pieces = (v.pieces ?? v.items ?? []) as string[]
    const skins = data.skins.filter(s => !s.passOnly && (!qq || `${s.weapon} ${s.label}`.toLowerCase().includes(qq)))
    return (
      <section className="panel st">
        <header className="st-head">
          <button className="stage-back" onClick={() => setEdit(null)}>{t('‹ Voltar')}</button>
          <h3>{t(edit.isNew ? 'Novo' : 'Editar')} · {t(edit.kind === 'bundle' ? 'Pacote de skins' : edit.kind === 'pack' ? 'Pacote de roupa' : 'Caixa')}</h3>
        </header>
        <div className="adm-form">
          <Row label="Id"><input value={String(v.id ?? '')} disabled={!edit.isNew} maxLength={32} placeholder="ex.: inverno_2027" onChange={e => set('id', e.target.value)} /></Row>
          <Row label="Nome"><input value={String(v.label ?? '')} maxLength={40} onChange={e => set('label', e.target.value)} /></Row>
          {edit.kind === 'bundle'
            ? <Row label="Desconto %"><input type="number" min={0} max={90} value={String(v.discount ?? 25)} onChange={e => set('discount', e.target.value)} /></Row>
            : <Row label="Preço (Coins)"><input type="number" min={1} value={String(v.price ?? '')} onChange={e => set('price', e.target.value)} /></Row>}
          {edit.kind !== 'crate' && (
            <Row label="Começa em">
              <div className="st-inline">
                <input type="date" value={String(v.start ?? '')} onChange={e => set('start', e.target.value)} />
                {Boolean(v.start) && <button className="btn ghost small" onClick={() => set('start', '')}>{t('Sem data')}</button>}
              </div>
            </Row>
          )}
          <p className="adm-hint">
            {edit.kind === 'bundle' ? t('Com data: fica à venda a partir desse dia até começar o próximo agendado. Sem data: entra na rotação mensal.')
              : edit.kind === 'pack' ? t('Com data: só aparece na Loja a partir desse dia. Mete peças dos dois sexos: cada jogador vê as do seu.')
              : t('Preço = chave para abrir. Sem itens: pode sair qualquer peça de roupa paga. Com itens: só esses (roupa do sexo do jogador e skins de armas).')}
          </p>
          {edit.kind === 'bundle' ? (
            <>
              <Row label="Skins"><span className="muted small">{t('{0} escolhidas', ((v.items as string[]) ?? []).length)}</span></Row>
              <input className="st-search" value={q} placeholder={t('Pesquisar skin')} onChange={e => setQ(e.target.value)} />
              <div className="st-skins">
                {skins.map(s => {
                  const on = ((v.items as string[]) ?? []).includes(s.id)
                  return (
                    <label key={s.id} className={`st-skin ${on ? 'on' : ''}`}>
                      <input type="checkbox" checked={on} onChange={() => set('items', on ? (v.items as string[]).filter(x => x !== s.id) : [...((v.items as string[]) ?? []), s.id])} />
                      <span>{s.weapon} · {s.label}</span>
                    </label>
                  )
                })}
              </div>
            </>
          ) : (
            <PiecePicker data={data} value={pieces} withSkins={edit.kind === 'crate'} onChange={list => set(edit.kind === 'pack' ? 'pieces' : 'items', list)}
              weights={edit.kind === 'crate' ? ((v.weights as Record<string, number>) ?? {}) : undefined} onWeights={wts => set('weights', wts)} />
          )}
          <button className="btn" disabled={busy} onClick={saveEdit}>{t('Gravar')}</button>
        </div>
      </section>
    )
  }

  const packPieces = (p: Pack) => [...(p.m ?? []).map(([k, n]) => `cloth:m:${k}:${n}`), ...(p.f ?? []).map(([k, n]) => `cloth:f:${k}:${n}`)]
  const when = (start?: string) => (!start ? t('Sem data') : start > data.today ? t('Começa a {0}', start) : t('Desde {0}', start))

  return (
    <section className="panel st">
      <div className="adm-tabs">
        {([['bundles', 'Pacotes de skins'], ['rarity', 'Raridades'], ['packs', 'Pacotes de roupa'], ['crates', 'Caixas']] as [Tab, string][]).map(([id, label]) => (
          <button key={id} className={tab === id ? 'active' : ''} onClick={() => { setTab(id); setConfirm(null); setQ('') }}>{t(label)}</button>
        ))}
      </div>

      {tab === 'bundles' && (
        <>
          <button className="btn small" onClick={() => setEdit({ kind: 'bundle', isNew: true, value: { id: '', label: '', discount: 25, items: [], start: '' } })}>{t('Novo pacote')}</button>
          <div className="adm-list">
            {data.bundles.map(b => (
              <div key={b.id} className="adm-row">
                <div className="adm-main">
                  <div className="adm-name">{b.label} {b.id === data.bundleNow && <span className="adm-badge">{t('À venda')}</span>}</div>
                  <div className="adm-sub">{`-${b.discount}% · ${when(b.start)} · `}{b.items.map(skinName).join(', ')}</div>
                </div>
                <div className="adm-actions">
                  <button className="btn ghost small" onClick={() => setEdit({ kind: 'bundle', isNew: false, value: { ...b, start: b.start ?? '' } })}>{t('Editar')}</button>
                  <button className={`btn small ${confirm === 'b:' + b.id ? '' : 'ghost'}`} onClick={() => del('b:' + b.id, { action: 'deleteBundle', id: b.id })}>{t(confirm === 'b:' + b.id ? 'Confirmar' : 'Apagar')}</button>
                </div>
              </div>
            ))}
          </div>
        </>
      )}

      {tab === 'rarity' && (
        <div className="st-rarity">
          <div className="adm-col">
            <h4>{t('Skins de armas')}</h4>
            <input className="st-search" value={q} placeholder={t('Pesquisar skin')} onChange={e => setQ(e.target.value)} />
            <div className="adm-list">
              {data.skins.filter(s => !qq || `${s.weapon} ${s.label}`.toLowerCase().includes(qq)).map(s => (
                <div key={s.id} className="adm-row">
                  <div className="adm-main"><div className="adm-name">{s.weapon} · {s.label}</div>{s.passOnly && <div className="adm-sub">{t('Do passe')}</div>}</div>
                  <select value={s.rarity} disabled={busy} onChange={e => call({ action: 'skinRarity', id: s.id, rarity: e.target.value })}
                    style={{ color: data.skinRarities.find(r => r.id === s.rarity)?.color }}>
                    {data.skinRarities.map(r => <option key={r.id} value={r.id}>{t(r.label)} · {r.price}</option>)}
                  </select>
                </div>
              ))}
            </div>
          </div>
          <div className="adm-col">
            <h4>{t('Peças de roupa')}</h4>
            <p className="adm-hint">{t('Escolhe a peça e a raridade (muda o preço no Vestuário e a probabilidade nas caixas).')}</p>
            <ClothRarity data={data} busy={busy} onSet={(id, rarity) => call({ action: 'clothRarity', id, rarity })} />
          </div>
        </div>
      )}

      {tab === 'packs' && (
        <>
          <button className="btn small" onClick={() => setEdit({ kind: 'pack', isNew: true, value: { id: '', label: '', price: 300, start: '', pieces: [] } })}>{t('Novo pacote')}</button>
          <div className="adm-list">
            {data.packs.length === 0 && <div className="adm-empty">{t('Sem pacotes de roupa.')}</div>}
            {data.packs.map(p => (
              <div key={p.id} className="adm-row">
                <div className="adm-main">
                  <div className="adm-name">{p.label} {(!p.start || p.start <= data.today) && <span className="adm-badge">{t('À venda')}</span>}</div>
                  <div className="adm-sub">{p.price} Coins · {when(p.start)} · {t('{0} peças', packPieces(p).length)}</div>
                </div>
                <div className="adm-actions">
                  <button className="btn ghost small" onClick={() => setEdit({ kind: 'pack', isNew: false, value: { id: p.id, label: p.label, price: p.price, start: p.start ?? '', pieces: packPieces(p) } })}>{t('Editar')}</button>
                  <button className={`btn small ${confirm === 'p:' + p.id ? '' : 'ghost'}`} onClick={() => del('p:' + p.id, { action: 'deletePack', id: p.id })}>{t(confirm === 'p:' + p.id ? 'Confirmar' : 'Apagar')}</button>
                </div>
              </div>
            ))}
          </div>
        </>
      )}

      {tab === 'crates' && (
        <>
          <button className="btn small" onClick={() => setEdit({ kind: 'crate', isNew: true, value: { id: '', label: '', price: 120, items: [] } })}>{t('Nova caixa')}</button>
          <div className="adm-list">
            {data.crates.length === 0 && <div className="adm-empty">{t('Não há caixas à venda.')}</div>}
            {data.crates.map(c => (
              <div key={c.id} className="adm-row">
                <div className="adm-main">
                  <div className="adm-name">{c.label}</div>
                  <div className="adm-sub">{t('Chave')}: {c.price} Coins · {c.items.length ? t('{0} itens', c.items.length) : t('Todas as peças pagas')}</div>
                </div>
                <div className="adm-actions">
                  <button className="btn ghost small" onClick={() => setEdit({ kind: 'crate', isNew: false, value: { ...c } })}>{t('Editar')}</button>
                  <button className={`btn small ${confirm === 'c:' + c.id ? '' : 'ghost'}`} onClick={() => del('c:' + c.id, { action: 'deleteCrate', id: c.id })}>{t(confirm === 'c:' + c.id ? 'Confirmar' : 'Apagar')}</button>
                </div>
              </div>
            ))}
          </div>
        </>
      )}
    </section>
  )
}

/** Raridade de uma peça de roupa + lista das que já têm raridade marcada. */
function ClothRarity({ data, busy, onSet }: { data: StoreData; busy: boolean; onSet: (id: string, rarity: string) => void }) {
  const [picked, setPicked] = useState<string[]>([])
  const [rarity, setRarity] = useState(data.clothRarities[1]?.id ?? 'Rare')
  const select = (value: string, onChange: (v: string) => void) => (
    <select value={value} disabled={busy} onChange={e => onChange(e.target.value)} style={{ color: data.clothRarities.find(r => r.id === value)?.color }}>
      {data.clothRarities.map(r => <option key={r.id} value={r.id}>{t(r.label)} · {r.price}</option>)}
    </select>
  )
  const marked = Object.entries(data.clothRarity ?? {}).filter(([, r]) => r !== 'Common')
  return (
    <>
      <PiecePicker data={data} value={picked} onChange={setPicked} />
      <div className="st-inline">
        {select(rarity, setRarity)}
        <button className="btn small" disabled={busy || picked.length === 0} onClick={() => { picked.forEach(id => onSet(id, rarity)); setPicked([]) }}>{t('Aplicar')}</button>
      </div>
      <div className="adm-list">
        {marked.map(([id, r]) => (
          <div key={id} className="adm-row">
            <img className="st-thumb" src={photo(id)} alt="" onError={e => { e.currentTarget.style.display = 'none' }} />
            <div className="adm-main"><div className="adm-name">{id.split(':').slice(1).join(' ')}</div></div>
            {select(r, v => onSet(id, v))}
          </div>
        ))}
      </div>
    </>
  )
}
