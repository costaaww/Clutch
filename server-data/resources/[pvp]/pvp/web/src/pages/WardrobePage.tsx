import { getLanguage, t } from '../i18n'
import { useEffect, useRef, useState } from 'react'
import { fetchNui, useNuiEvent } from '../hooks/useNui'
import { CoinIcon, LockIcon } from '../components/Icons'
import type { ClothingData, EditCamera, Result, Skin, SkinPreview, WardrobeField, WardrobeSection } from '../types'
import { normalizeClothing } from '../types'

type Run = (event: string, data?: object) => Promise<Result>

interface Props {
  sections: WardrobeSection[]
  /** Skin guardada do jogador (vem do grupo). */
  skin: Skin
  run: Run
  /** Fundo pedido ao App: boneco sobre o fundo dos menus enquanto o editor está aberto. */
  onView: (view: WardrobeView) => void
  /** Admin: mostra o ajuste do casaco (braços + t-shirt). */
  admin?: boolean
}

/** editor = boneco sobre o fundo dos menus; covered = painel sem a cena. */
export type WardrobeView = 'scene' | 'editor' | 'covered'

/** Vestuário: editor de personagem (pré-visualização no PED do lobby). As skins de armas estão no Loadout. */
export function WardrobePage({ sections, skin, run, onView, admin }: Props) {
  useEffect(() => {
    onView('editor')
    return () => onView('scene')
  }, [onView])
  return (
    <div className="side-page wardrobe">
      <CharacterEditor sections={sections} saved={skin} run={run} admin={admin} />
    </div>
  )
}

function CharacterEditor({ sections, saved, run, admin }: { sections: WardrobeSection[]; saved: Skin; run: Run; admin?: boolean }) {
  const [fit, setFit] = useState<{ arms: number; tshirt: number } | null>(null) // admin a testar o ajuste do casaco
  const [skin, setSkin] = useState<Skin>(saved)
  const [limits, setLimits] = useState<Record<string, [number, number]>>({})
  const [section, setSection] = useState(sections[0]?.id)
  const [dirty, setDirty] = useState(false)
  const [saving, setSaving] = useState(false)
  const [cameras, setCameras] = useState<EditCamera[]>([])
  const [camera, setCamera] = useState(sections[0]?.camera ?? 'body')
  const latest = useRef(0)
  const [clothing, setClothing] = useState<ClothingData | null>(null)
  const [slot, setSlot] = useState<string>()
  const [search, setSearch] = useState('')

  useEffect(() => {
    run('clothing:get').then(res => { if (res.ok) setClothing(normalizeClothing(res)) })
  }, [run])
  // Peça ganha numa caixa enquanto o Vestuário está aberto.
  useNuiEvent<string>('clothing:owned', id => setClothing(c => (c ? { ...c, owned: [...c.owned, id] } : c)))

  // Aplica ao PED e recebe a skin corrigida + limites reais do modelo. Só conta a resposta mais recente.
  const preview = async (next: Skin, fitTest?: { arms: number; tshirt: number }) => {
    const id = ++latest.current
    setSkin(next)
    const res = (await run('wardrobe:preview', { skin: next, fitTest })) as SkinPreview
    if (id !== latest.current || !res.ok) return
    setSkin(res.skin)
    setLimits(res.limits ?? {})
  }

  useEffect(() => {
    fetchNui<{ cameras?: EditCamera[] }>('wardrobe:editor', { open: true, camera }, { cameras: BROWSER_CAMERAS }).then(res => {
      if (Array.isArray(res?.cameras)) setCameras(res.cameras)
    })
    preview(saved)
    return () => { fetchNui('wardrobe:editor', { open: false }) }
  }, []) // eslint-disable-line react-hooks/exhaustive-deps

  const pickCamera = (id: string) => {
    setCamera(id)
    fetchNui('wardrobe:camera', { id })
  }

  const openSection = (s: WardrobeSection) => {
    setSection(s.id)
    if (s.camera && s.camera !== camera) pickCamera(s.camera)
  }

  /** Muda de área (Físico / Roupa / Acessórios): abre a 1.ª secção dela, com a câmara dessa secção. */
  const openArea = (id: AreaId) => {
    const first = sections.find(s => areaOf(s) === id)
    if (!first || areaOf(current) === id) return
    setSlot(undefined)
    setSearch('')
    openSection(first)
  }

  // A / D rodam o boneco enquanto estiverem carregados (exceto a escrever num campo).
  useEffect(() => {
    const held = { a: false, d: false }
    const send = () => fetchNui('wardrobe:turn', { dir: (held.d ? 1 : 0) - (held.a ? 1 : 0) })
    const onKey = (down: boolean) => (e: KeyboardEvent) => {
      const key = e.key.toLowerCase()
      if ((key !== 'a' && key !== 'd') || e.repeat) return
      if (down && e.target instanceof HTMLInputElement) return
      if (held[key] === down) return
      held[key] = down
      send()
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

  const change = (f: WardrobeField, dir: number) => {
    const [min, max] = limits[f.key] ?? [0, 0]
    if (max <= min) return
    const step = f.step ?? 1
    const current = skin[f.key] ?? min
    let value = current + dir * step
    if (value > max) value = min
    if (value < min) value = max
    set(f, value)
  }

  /** Valor escrito à mão: arredonda ao passo e fica dentro dos limites do modelo. */
  const type = (f: WardrobeField, text: string) => {
    const [min, max] = limits[f.key] ?? [0, 0]
    const n = Number(text)
    if (text.trim() === '' || !Number.isFinite(n) || max <= min) return
    const step = f.step ?? 1
    const value = Math.max(min, Math.min(max, Math.round(n / step) * step))
    if (value !== (skin[f.key] ?? min)) set(f, value)
  }

  const set = (f: WardrobeField, value: number) => {
    if (f.key === 'torso_1') setFit(null)
    if (f.camera && f.camera !== camera) pickCamera(f.camera)
    const next = { ...skin, [f.key]: value }
    if (f.texture) next[f.texture] = 0
    // Trocar de sexo veste a roupa inicial desse sexo (os números das peças não são os mesmos).
    if (f.key === 'sex') for (const [key, n] of Object.entries(clothing?.defaults?.[value === 1 ? 'f' : 'm'] ?? {})) { next[key] = n; next[key.replace(/_1$/, '_2')] = 0 }
    setDirty(true)
    preview(next)
  }

  const save = async () => {
    setSaving(true)
    const res = await run('wardrobe:saveSkin', skin)
    setSaving(false)
    if (res.ok) setDirty(false)
  }

  const reset = () => {
    setDirty(false)
    preview(saved)
  }

  const current = sections.find(s => s.id === section) ?? sections[0]
  const slots = new Map((clothing?.slots ?? []).map(s => [s.key, s]))
  // Secções com roupa mostram a grelha de peças; as restantes (base, cara, cabelo) os seletores.
  const gridFields = current?.fields.filter(f => !f.hidden && (slots.has(f.key) || f.kind === 'gloves')) ?? []
  const active = gridFields.find(f => f.key === slot) ?? gridFields[0]
  const sex = skin.sex === 1 ? 'f' : 'm'
  const pieceId = (key: string, n: number) => `cloth:${sex}:${key}:${n}`
  const bought = (key: string, n: number) => {
    const s = slots.get(key)
    if (s?.only) return s.only.includes(n)
    if (s?.extraFree?.includes(n) || clothing?.defaults?.[sex]?.[key] === n) return true
    return !s || s.free || n === (s.prop ? -1 : 0) || !!clothing?.owned.includes(pieceId(key, n))
  }
  // Igual a Clothing.Allowed (shared/clothing.lua): fora das listas fechadas não aparece.
  const allowed = (key: string, n: number) => {
    const only = slots.get(key)?.only
    const list = clothing?.list?.[sex]?.[key]
    const isDefault = n === (slots.get(key)?.prop ? -1 : 0)
    return (!list || list.includes(n) || isDefault) && (!only || only.includes(n))
  }
  // Pode vestir: tem a peça ou o VIP de roupa dá acesso a todas as permitidas (o servidor confirma ao gravar).
  const owns = (key: string, n: number) => bought(key, n) || (!!clothing?.vip && allowed(key, n))
  const pieceName = (label: string, key: string, n: number) =>
    n < 0 ? t('Nenhum') : clothing?.customNames?.[pieceId(key, n)] ?? clothing?.names?.[sex]?.[key]?.[String(n)] ?? `${t(label)} ${n}`
  const rarityOf = (id: string) => clothing?.rarities.find(r => r.id === (clothing.rarity[id] ?? 'Common')) ?? clothing?.rarities[0]

  const buy = async (key: string, n: number) => {
    const id = pieceId(key, n)
    const res = await run('clothing:buy', { id })
    if (res.ok) setClothing(c => (c ? { ...c, owned: [...c.owned, id] } : c))
  }

  const renderField = (f: WardrobeField) => {
    const [min, max] = limits[f.key] ?? [0, 0]
    const value = skin[f.key] ?? min
    const fixed = max <= min
    return (
      <div key={f.key} className="option">
        <div className="option-label">{t(f.label)}</div>
        <div className={`picker ${fixed ? 'disabled' : ''}`}>
          <button className="picker-arrow" disabled={fixed} onClick={() => change(f, -1)} aria-label={t('{0} anterior', t(f.label))}>‹</button>
          {f.names || fixed ? (
            <span className="picker-value">{display(f, value, min, max)}</span>
          ) : (
            <NumberInput key={value} value={value} max={max} step={f.step} onCommit={text => type(f, text)} />
          )}
          <button className="picker-arrow" disabled={fixed} onClick={() => change(f, 1)} aria-label={t('{0} seguinte', t(f.label))}>›</button>
        </div>
      </div>
    )
  }

  /** Físico: uma linha por campo (nome, seletor e barra com a posição do valor entre o mínimo e o máximo do modelo). */
  const renderRow = (f: WardrobeField, showLabel: boolean) => {
    const [min, max] = limits[f.key] ?? [0, 0]
    const value = skin[f.key] ?? min
    const fixed = max <= min
    // Campos com nomes e poucas opções (ex.: sexo): botões lado a lado em vez de setas.
    if (f.names && !fixed && max - min <= 2) {
      const options: number[] = []
      for (let n = min; n <= max; n++) options.push(n)
      return (
        <div key={f.key} className="wd-row">
          {showLabel && <span className="wd-row-label">{t(f.label)}</span>}
          <div className="wd-seg">
            {options.map(n => (
              <button key={n} className={n === value ? 'active' : ''} onClick={() => n !== value && set(f, n)}>{display(f, n, min, max)}</button>
            ))}
          </div>
        </div>
      )
    }
    const pct = fixed ? 0 : Math.max(0, Math.min(1, (value - min) / (max - min)))
    const centered = min < 0 && max > 0 // traços da cara: a barra parte do meio
    const zero = centered ? -min / (max - min) : 0
    const from = Math.min(zero, pct)
    return (
      <div key={f.key} className={`wd-row ${fixed ? 'fixed' : ''}`}>
        <div className="wd-row-main">
          {showLabel && <span className="wd-row-label">{t(f.label)}</span>}
          <div className={`picker ${fixed ? 'disabled' : ''}`}>
            <button className="picker-arrow" disabled={fixed} onClick={() => change(f, -1)} aria-label={t('{0} anterior', t(f.label))}>‹</button>
            {f.names || fixed ? (
              <span className="picker-value">{display(f, value, min, max)}</span>
            ) : (
              <NumberInput key={value} value={value} max={max} step={f.step} onCommit={text => type(f, text)} />
            )}
            <button className="picker-arrow" disabled={fixed} onClick={() => change(f, 1)} aria-label={t('{0} seguinte', t(f.label))}>›</button>
          </div>
        </div>
        {!fixed && (
          <div className={`wd-track ${centered ? 'centered' : ''}`}>
            <i style={{ left: `${from * 100}%`, width: `${Math.abs(pct - zero) * 100}%` }} />
            <b style={{ left: `${pct * 100}%` }} />
          </div>
        )}
      </div>
    )
  }

  /** Campos de uma secção do Físico, juntos em cartões por tema (Herança, Nariz, Barba...). */
  const renderBody = (s: WardrobeSection) => {
    const groups: { title: string; fields: WardrobeField[] }[] = []
    for (const f of s.fields.filter(x => !x.hidden)) {
      const title = groupOf(f.key) ?? s.label
      const last = groups[groups.length - 1]
      if (last && last.title === title) last.fields.push(f)
      else groups.push({ title, fields: [f] })
    }
    return groups.map((g, i) => (
      <div key={`${g.title}_${i}`} className="wd-group" style={{ animationDelay: `${Math.min(i, 6) * 40}ms` }}>
        <div className="wd-group-title">{t(g.title)}</div>
        {g.fields.map(f => renderRow(f, !(g.fields.length === 1 && f.label === g.title)))}
      </div>
    ))
  }

  const renderGrid = (f: WardrobeField) => {
    const [min, max] = limits[f.key] ?? [0, -1]
    const worn = skin[f.key] ?? min
    const query = search.trim().toLowerCase()
    // Luvas: peça paga como as outras; a 0 é "Sem luvas" (grátis, sem foto).
    const glove = f.kind === 'gloves'
    const nameOf = (n: number) => (glove ? (n === 0 ? t('Sem luvas') : `${t('Luvas')} ${n}`) : pieceName(f.label, f.key, n))
    const photo = (n: number) => (n >= (glove ? 1 : 0) ? `../../clothes/${sex}_${f.key}_${n}.webp` : null)
    const values: number[] = []
    // Só as peças que o jogador tem (e as grátis). Admins veem todas, para poderem fazer o ajuste dos casacos.
    for (let n = min; n <= max; n++) if (allowed(f.key, n) && (admin || owns(f.key, n) || n === worn) && (!query || nameOf(n).toLowerCase().includes(query))) values.push(n)
    const first = slots.get(f.key)?.extraFree ?? [] // ex.: "Sem casaco" fica no início da grelha
    // Ordem: "Sem casaco", depois as que o jogador tem (incluindo grátis), depois as por comprar; o resto por número.
    const rank = (n: number) => (first.includes(n) ? 0 : owns(f.key, n) ? 1 : 2)
    values.sort((a, b) => rank(a) - rank(b) || a - b)
    const texture = current?.fields.find(x => x.key === f.texture)
    const wornOwned = owns(f.key, worn)
    const wornRarity = rarityOf(pieceId(f.key, worn))
    return (
      <>
        <div className="wd-cats" style={{ gridTemplateColumns: `repeat(${gridFields.length > 5 ? 3 : Math.max(3, gridFields.length)}, minmax(0, 1fr))` }}>
          {gridFields.map(g => (
            <button key={g.key} className={`wd-cat ${g.key === f.key ? 'active' : ''}`} title={t(g.label)} onClick={() => { setSlot(g.key); setSearch('') }}>
              {SLOT_ICONS[g.key] ?? <span className="cloth-slot-initials">{t(g.label).slice(0, 2)}</span>}
              <span className="wd-cat-label">{t(g.label)}</span>
            </button>
          ))}
        </div>


        <input className="cloth-search" placeholder={t('Procurar…')} value={search} onChange={e => setSearch(e.target.value)} />
        <div className="wd-grid">
          {values.map(n => {
            const id = pieceId(f.key, n)
            const mine = owns(f.key, n)
            const viaVip = mine && !bought(f.key, n) // só pelo VIP de roupa
            const r = rarityOf(id)
            const src = photo(n)
            return (
              <button key={`tile_${sex}_${f.key}_${n}`} className={`wd-tile ${n === worn ? 'selected' : ''} ${mine ? '' : 'locked'}`} style={{ '--r': r?.color } as React.CSSProperties}
                onClick={() => set(f, n)} title={nameOf(n)}>
                <span className={`wd-tile-art ${src ? '' : 'missing'}`}>
                  <span className="wd-tile-ph">{SLOT_ICONS[f.key] ?? t(f.label).slice(0, 2)}</span>
                  {src && <img key={`img_${sex}_${f.key}_${n}`} src={src} alt="" decoding="async" draggable={false} onError={e => { e.currentTarget.parentElement?.classList.add('missing'); e.currentTarget.style.display = 'none' }} />}
                </span>
                <span className="wd-tile-name">{nameOf(n)}</span>
                {n === worn && <span className="wd-badge on">✓</span>}
                {!mine && <span className="wd-badge lock"><LockIcon size={10} /> {r?.price}</span>}
                {viaVip && <span className="wd-badge vip">VIP</span>}
              </button>
            )
          })}
          {values.length === 0 && <p className="muted small wd-empty">{t('Nenhuma peça encontrada.')}</p>}
        </div>

        {(texture || f.key === 'torso_1') && (
          <div className="wd-options">
            {texture && renderField(texture)}
            {f.key === 'torso_1' && (() => { // a t-shirt vem do casaco; só a cor se escolhe
              const shirtColor = current?.fields.find(x => x.key === 'tshirt_2')
              return shirtColor && renderField(shirtColor)
            })()}
          </div>
        )}
        {admin && f.key === 'torso_1' && (() => {
          const cur = fit ?? { arms: skin.arms ?? 0, tshirt: skin.tshirt_1 ?? 0 }
          const step = (field: 'arms' | 'tshirt', dir: number) => {
            const [min, max] = limits[field === 'arms' ? 'arms' : 'tshirt_1'] ?? [0, 0]
            let v = cur[field] + dir
            if (v > max) v = min
            if (v < min) v = max
            const next = { ...cur, [field]: v }
            setFit(next)
            preview({ ...skin, arms: next.arms, tshirt_1: next.tshirt }, next)
          }
          const saveFit = async () => {
            const res = await run('clothing:saveFit', { sex, torso: skin.torso_1 ?? 0, arms: cur.arms, tshirt: cur.tshirt })
            if (res.ok) setFit(null)
          }
          return (
            <div className="fit-admin">
              <div className="option-label">{t('Ajuste do casaco {0} (admin)', skin.torso_1 ?? 0)}</div>
              {(['arms', 'tshirt'] as const).map(field => (
                <div key={field} className="picker">
                  <button className="picker-arrow" onClick={() => step(field, -1)}>‹</button>
                  <span className="picker-value">{t(field === 'arms' ? 'Braços' : 'T-shirt')} {cur[field]}</span>
                  <button className="picker-arrow" onClick={() => step(field, 1)}>›</button>
                </div>
              ))}
              <button className="btn small" onClick={saveFit}>{t('Gravar para este casaco')}</button>
            </div>
          )
        })()}
        {!wornOwned && wornRarity && ( // pré-visualização de uma peça que não tens: a compra fica junto ao Guardar
          <button className="btn cloth-buy" onClick={() => buy(f.key, worn)}>
            {t('Comprar')} {nameOf(worn)} · <CoinIcon size={12} /> {wornRarity.price}
          </button>
        )}
      </>
    )
  }
  const area = areaOf(current)
  const areaInfo = AREAS.find(a => a.id === area) ?? AREAS[0]
  const areaSections = sections.filter(s => areaOf(s) === area)
  // Resumo de cada área tirado da config: secções do Físico, peças da Roupa e dos Acessórios.
  const summary = (id: AreaId) => {
    const list = sections.filter(s => areaOf(s) === id)
    const names = id === 'body' ? list.map(s => s.label) : list.flatMap(s => s.fields.filter(f => !f.hidden && f.kind !== 'texture' && f.kind !== 'propTexture').map(f => f.label))
    return names.map(n => tw(n)).join(' · ')
  }
  return (
    <section className="panel wardrobe-editor" style={{ '--wd-c': areaInfo.color } as React.CSSProperties}>
      <div className="wd-areas">
        {AREAS.filter(a => sections.some(s => areaOf(s) === a.id)).map(a => (
          <button key={a.id} className={`wd-area ${a.id === area ? 'active' : ''}`} style={{ '--c': a.color } as React.CSSProperties} onClick={() => openArea(a.id)}>
            <span className="wd-area-ic">{a.icon}</span>
            <span className="wd-area-text">
              <b>{tw(a.label)}</b>
              <small>{summary(a.id)}</small>
            </span>
          </button>
        ))}
      </div>
      {areaSections.length > 1 && (
        <div className="wd-subnav">
          {areaSections.map(s => (
            <button key={s.id} className={s.id === current?.id ? 'active' : ''} onClick={() => openSection(s)}>
              {SECTION_ICONS[s.id]}
              <span>{tw(s.label)}</span>
            </button>
          ))}
        </div>
      )}
      {cameras.length > 0 && (
        <div className="edit-cameras">
          {cameras.map(c => (
            <button key={c.id} className={`edit-camera ${c.id === camera ? 'active' : ''}`} onClick={() => pickCamera(c.id)} title={t(c.label)} aria-label={t(c.label)}>
              {CAMERA_ICONS[c.id] ?? <span>{c.label.slice(0, 2)}</span>}
            </button>
          ))}
          <span className="edit-turn-hint">A / D<br />{t('rodar')}</span>
        </div>
      )}

      <div key={current?.id} className={`wardrobe-fields wd-body ${active ? 'cloth-view' : 'body-view'}`}>
        {active ? renderGrid(active) : current && renderBody(current)}
      </div>

      <div className="wardrobe-actions">
        <span className={`wd-status ${dirty ? 'dirty' : ''}`}>{t(dirty ? 'Alterações por guardar' : 'Tudo guardado')}</span>
        <button className="btn ghost" disabled={!dirty || saving} onClick={reset}>{t('Desfazer')}</button>
        <button className="btn" disabled={!dirty || saving} onClick={save}>{t(saving ? 'A guardar…' : 'Guardar')}</button>
      </div>
    </section>
  )
}

/** As três áreas do editor: o corpo (Físico), a roupa e os acessórios. As secções de Config.Wardrobe ficam na área do seu id;
 *  uma secção nova sem área conhecida vai para a Roupa. */
type AreaId = 'body' | 'clothes' | 'acc'
const AREA_OF: Record<string, AreaId> = { base: 'body', face: 'body', hair: 'body', props: 'acc' }
const areaOf = (s?: WardrobeSection): AreaId => (s && AREA_OF[s.id]) || 'clothes'

/** "Acessórios" no dicionário da NUI é o das armas (Attachments); aqui é o de vestir. */
const tw = (text: string) => (text === 'Acessórios' && getLanguage() === 'en' ? 'Accessories' : t(text))

/** Cartões do Físico: junta campos seguidos com o mesmo tema (chaves do esx_skin). Sem tema = nome da secção. */
const GROUPS: [RegExp, string][] = [
  [/^sex$/, 'Sexo'],
  [/^(dad|mom|face_md_weight|skin_md_weight)$/, 'Herança'],
  [/^eye_color$/, 'Olhos'],
  [/^nose_/, 'Nariz'],
  [/^(eyebrows_[56]|eye_squint)$/, 'Olhos e sobrancelhas'],
  [/^(cheeks_|lip_)/, 'Bochechas e lábios'],
  [/^(jaw_|chin_|neck_)/, 'Maxilar, queixo e pescoço'],
  [/^hair_/, 'Cabelo'],
  [/^eyebrows_/, 'Sobrancelhas'],
  [/^beard_/, 'Barba'],
]
const groupOf = (key: string) => GROUPS.find(([re]) => re.test(key))?.[1]

const areaSvg = (children: JSX.Element) => (
  <svg viewBox="0 0 24 24" width="22" height="22" fill="none" stroke="currentColor" strokeWidth="1.7" strokeLinecap="round" strokeLinejoin="round">{children}</svg>
)
const AREAS: { id: AreaId; label: string; color: string; icon: JSX.Element }[] = [
  { id: 'body', label: 'Físico', color: '63, 196, 216', icon: areaSvg(<><circle cx="12" cy="7" r="4" /><path d="M4.5 21c.8-4.2 3.8-7 7.5-7s6.7 2.8 7.5 7" /></>) },
  { id: 'clothes', label: 'Roupa', color: '255, 79, 94', icon: areaSvg(<path d="M8 3 3 6.5l2 3.5 2-1V21h10V9l2 1 2-3.5L16 3c-.6 1.6-2.1 2.6-4 2.6S8.6 4.6 8 3Z" />) },
  { id: 'acc', label: 'Acessórios', color: '255, 185, 56', icon: areaSvg(<><circle cx="6.5" cy="14" r="3.5" /><circle cx="17.5" cy="14" r="3.5" /><path d="M10 14c1.3-1 2.7-1 4 0M3 14 2 9M21 14l1-5" /></>) },
]

/** Ícones das secções do Físico (ids de Config.Wardrobe). */
const SECTION_ICONS: Record<string, JSX.Element> = {
  base: areaSvg(<><circle cx="12" cy="4" r="2" /><path d="M12 6.5v7M7 9.5h10M12 13.5l-3 7.5M12 13.5l3 7.5" /></>),
  face: areaSvg(<><circle cx="12" cy="11" r="7" /><circle cx="9.5" cy="10" r=".6" fill="currentColor" /><circle cx="14.5" cy="10" r=".6" fill="currentColor" /><path d="M9.5 14c1.4 1.2 3.6 1.2 5 0" /></>),
  hair: areaSvg(<><path d="M5 14c-1-6 2.5-10 7-10s8 4 7 10" /><path d="M5 14c2-1 3.5-3.5 4-6 1.5 2.5 5 4 10 6" /><path d="M7 14v3c0 2.5 2.2 4 5 4s5-1.5 5-4v-3" /></>),
}

/** Só para a pré-visualização no browser; no jogo a lista vem de Config.Lobby.EditCameras. */
const BROWSER_CAMERAS: EditCamera[] = ['body', 'face', 'torso', 'legs', 'wrist', 'feet'].map(id => ({ id, label: id }))

// Ícones das câmaras do editor (ids de Config.Lobby.EditCameras); um id sem ícone mostra as iniciais.
const svg = (children: JSX.Element) => (
  <svg viewBox="0 0 24 24" width="26" height="26" fill="none" stroke="currentColor" strokeWidth="1.7" strokeLinecap="round" strokeLinejoin="round">{children}</svg>
)
// Ícones das peças de roupa (chaves de Config.Wardrobe); uma chave sem ícone mostra as iniciais.
const slotSvg = (children: JSX.Element) => (
  <svg viewBox="0 0 24 24" width="22" height="22" fill="none" stroke="currentColor" strokeWidth="1.6" strokeLinecap="round" strokeLinejoin="round">{children}</svg>
)
const SLOT_ICONS: Record<string, JSX.Element> = {
  torso_1: slotSvg(<><path d="M8 3 3 6l2 5 2-1v11h10V10l2 1 2-5-5-3" /><path d="M8 3l4 5 4-5M12 8v13" /></>),
  tshirt_1: slotSvg(<path d="M8 3 3 6.5l2 3.5 2-1V21h10V9l2 1 2-3.5L16 3c-.6 1.6-2.1 2.6-4 2.6S8.6 4.6 8 3Z" />),
  arms: slotSvg(<><path d="M7 21V12c0-1 .5-2 1.5-2.5L11 8V4.5a1.2 1.2 0 0 1 2.4 0V9" /><path d="M13.4 8.5V3.8a1.2 1.2 0 0 1 2.4 0V9M15.8 8.8V5a1.2 1.2 0 0 1 2.4 0v8.5c0 3-2 5-4.6 5.5L12 21" /></>),
  pants_1: slotSvg(<path d="M6 3h12l1 18h-5l-2-11-2 11H5L6 3ZM6 7h12" />),
  shoes_1: slotSvg(<path d="M3 17v-6c0-1 .8-2 2-2h1l3 3 4 1c4 .8 8 2 8 4v1H3ZM3 19.5h18" />),
  mask_1: slotSvg(<><path d="M4 7c3-2 13-2 16 0v5c0 5-4 9-8 9s-8-4-8-9V7Z" /><path d="M7.5 11h3M13.5 11h3M10 16.5c1.3.7 2.7.7 4 0" /></>),
  chain_1: slotSvg(<><path d="M5 4c0 6 3 10 7 10s7-4 7-10" /><circle cx="12" cy="17.5" r="3" /></>),
  helmet_1: slotSvg(<><path d="M4 15c0-5 3.6-9 8-9s8 4 8 9" /><path d="M2 15h17c1.5 0 3 .7 3 2H2v-2Z" /></>),
  glasses_1: slotSvg(<><circle cx="6.5" cy="14" r="3.5" /><circle cx="17.5" cy="14" r="3.5" /><path d="M10 14c1.3-1 2.7-1 4 0M3 14 2 9M21 14l1-5" /></>),
  gloves: slotSvg(<path d="M7 21v-6L4.5 11.5a1.5 1.5 0 0 1 2.4-1.8L8 11V5a1.5 1.5 0 0 1 3 0v5V3.5a1.5 1.5 0 0 1 3 0V10V5a1.5 1.5 0 0 1 3 0v6l.5-2a1.5 1.5 0 0 1 3 .5L19 16v5Z" />),
}

const CAMERA_ICONS: Record<string, JSX.Element> = {
  body: svg(<><circle cx="12" cy="4" r="2" /><path d="M12 6.5v7M7 9.5h10M12 13.5l-3 7.5M12 13.5l3 7.5" /></>),
  face: svg(<><circle cx="12" cy="11" r="7" /><circle cx="9.5" cy="10" r=".6" fill="currentColor" /><circle cx="14.5" cy="10" r=".6" fill="currentColor" /><path d="M9.5 14c1.4 1.2 3.6 1.2 5 0" /></>),
  torso: svg(<path d="M8 3 4 6l2 4 2-1v12h8V9l2 1 2-4-4-3c-.5 1.5-2 2.5-4 2.5S8.5 4.5 8 3Z" />),
  legs: svg(<path d="M7 3h10l1 18h-4.5L12 10l-1.5 11H6L7 3Z" />),
  wrist: svg(<><rect x="7" y="7" width="10" height="10" rx="2.5" /><path d="M9 7 9.7 3h4.6L15 7M9 17l.7 4h4.6l.7-4M12 10v2.2l1.4 1.2" /></>), // relógio
  feet: svg(<path d="M4 17h16v-1.5c0-1.2-1-2-2.3-2.3L13 12l-2-5H6l-1 5-1 3v2ZM4 17v2h16v-2" />),
}

/** Número editável no meio do seletor: aplica ao carregar Enter ou ao sair do campo. */
function NumberInput({ value, max, step, onCommit }: { value: number; max: number; step?: number; onCommit: (text: string) => void }) {
  const [text, setText] = useState(String(value))
  return (
    <span className="picker-value picker-input">
      <input
        type="number"
        value={text}
        step={step ?? 1}
        onChange={e => setText(e.target.value)}
        onBlur={() => onCommit(text)}
        onKeyDown={e => { if (e.key === 'Enter') e.currentTarget.blur() }}
        onFocus={e => e.currentTarget.select()}
      />
      {!step && <small>/ {max}</small>}
      {step && <small>%</small>}
    </span>
  )
}

function display(f: WardrobeField, value: number, min: number, max: number) {
  if (f.names) return f.names[value] !== undefined ? t(f.names[value]) : value
  if (min < -1) return value > 0 ? `+${value}` : `${value}` // traços da cara: -10 a +10
  if (value === -1) return t('Nenhum')
  if (f.step) return `${value}%`
  return `${value} / ${max}`
}
