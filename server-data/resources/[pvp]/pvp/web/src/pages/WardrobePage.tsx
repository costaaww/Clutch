import { t } from '../i18n'
import { useEffect, useRef, useState } from 'react'
import { fetchNui } from '../hooks/useNui'
import type { EditCamera, Result, Skin, SkinPreview, WardrobeField, WardrobeSection } from '../types'

type Run = (event: string, data?: object) => Promise<Result>

interface Props {
  sections: WardrobeSection[]
  /** Skin guardada do jogador (vem do grupo). */
  skin: Skin
  run: Run
  /** Fundo pedido ao App: boneco sobre o fundo dos menus enquanto o editor está aberto. */
  onView: (view: WardrobeView) => void
}

/** editor = boneco sobre o fundo dos menus; covered = painel sem a cena. */
export type WardrobeView = 'scene' | 'editor' | 'covered'

/** Vestuário: editor de personagem (pré-visualização no PED do lobby). As skins de armas estão no Loadout. */
export function WardrobePage({ sections, skin, run, onView }: Props) {
  useEffect(() => {
    onView('editor')
    return () => onView('scene')
  }, [onView])
  return (
    <div className="side-page wardrobe">
      <CharacterEditor sections={sections} saved={skin} run={run} />
    </div>
  )
}

function CharacterEditor({ sections, saved, run }: { sections: WardrobeSection[]; saved: Skin; run: Run }) {
  const [skin, setSkin] = useState<Skin>(saved)
  const [limits, setLimits] = useState<Record<string, [number, number]>>({})
  const [section, setSection] = useState(sections[0]?.id)
  const [dirty, setDirty] = useState(false)
  const [saving, setSaving] = useState(false)
  const [cameras, setCameras] = useState<EditCamera[]>([])
  const [camera, setCamera] = useState(sections[0]?.camera ?? 'body')
  const latest = useRef(0)

  // Aplica ao PED e recebe a skin corrigida + limites reais do modelo. Só conta a resposta mais recente.
  const preview = async (next: Skin) => {
    const id = ++latest.current
    setSkin(next)
    const res = (await run('wardrobe:preview', { skin: next })) as SkinPreview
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
    const next = { ...skin, [f.key]: value }
    if (f.texture) next[f.texture] = 0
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

  return (
    <section className="panel wardrobe-editor">
      <div className="wardrobe-sections">
        {sections.map(s => (
          <button key={s.id} className={`section-tab ${s.id === current?.id ? 'active' : ''}`} onClick={() => openSection(s)}>{t(s.label)}</button>
        ))}
      </div>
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

      <div className="wardrobe-fields">
        {current?.fields.map(f => {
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
        })}
      </div>

      <div className="wardrobe-actions">
        <button className="btn ghost" disabled={!dirty || saving} onClick={reset}>{t('Desfazer')}</button>
        <button className="btn" disabled={!dirty || saving} onClick={save}>{t(saving ? 'A guardar…' : 'Guardar')}</button>
      </div>
    </section>
  )
}

/** Só para a pré-visualização no browser; no jogo a lista vem de Config.Lobby.EditCameras. */
const BROWSER_CAMERAS: EditCamera[] = ['body', 'face', 'torso', 'legs', 'feet'].map(id => ({ id, label: id }))

// Ícones das câmaras do editor (ids de Config.Lobby.EditCameras); um id sem ícone mostra as iniciais.
const svg = (children: JSX.Element) => (
  <svg viewBox="0 0 24 24" width="26" height="26" fill="none" stroke="currentColor" strokeWidth="1.7" strokeLinecap="round" strokeLinejoin="round">{children}</svg>
)
const CAMERA_ICONS: Record<string, JSX.Element> = {
  body: svg(<><circle cx="12" cy="4" r="2" /><path d="M12 6.5v7M7 9.5h10M12 13.5l-3 7.5M12 13.5l3 7.5" /></>),
  face: svg(<><circle cx="12" cy="11" r="7" /><circle cx="9.5" cy="10" r=".6" fill="currentColor" /><circle cx="14.5" cy="10" r=".6" fill="currentColor" /><path d="M9.5 14c1.4 1.2 3.6 1.2 5 0" /></>),
  torso: svg(<path d="M8 3 4 6l2 4 2-1v12h8V9l2 1 2-4-4-3c-.5 1.5-2 2.5-4 2.5S8.5 4.5 8 3Z" />),
  legs: svg(<path d="M7 3h10l1 18h-4.5L12 10l-1.5 11H6L7 3Z" />),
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
