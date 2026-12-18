import { useEffect, useState } from 'react'
import { t } from '../i18n'
import { fetchNui, isBrowser } from '../hooks/useNui'

// Gestor de mapas (/pvpmapas, só admins). A NUI só pede ações; o servidor confirma o admin e grava tudo.
// As posições (centro, spawns, carros, zonas a evitar) são sempre as do admin no momento do clique: anda até ao
// sítio com o menu fechado e reabre-o com /pvpmapas (volta ao mesmo mapa e separador).

export interface Pos { x: number; y: number; z?: number; w?: number; r?: number; name?: string; model?: string | number }
type Side = 'a' | 'b'
export interface ManagedMap {
  id: string
  label: string
  custom: boolean
  hidden: boolean
  enabled: boolean
  modes: Record<string, boolean>
  veto: Record<string, boolean>
  reason?: string
  radius: Record<string, { value: number; own: boolean }>
  center?: Pos
  spawns: { a?: Pos; b?: Pos }
  cars: Record<Side, Pos[]>
  /** Carros fixos do mapa: uma lista só; aparecem em todas as rondas, para toda a gente. */
  fixed: Pos[]
  defense: 'cars' | 'none'
  attack: 'cars' | 'none'
  avoid: Pos[]
  photo: boolean
  photoUrl?: string
}
export interface CarTest { id: string; round: 1 | 2; mode: string }
export interface MapManagerState { maps: ManagedMap[]; modes: { id: string; label: string }[]; offered: number; test?: CarTest | null }
interface Res { ok: boolean; error?: string; message?: string; state?: MapManagerState }

type MTab = 'general' | 'zone' | 'teams' | 'cars' | 'water' | 'photo'
const TABS: { id: MTab; label: string }[] = [
  { id: 'general', label: 'Geral' },
  { id: 'zone', label: 'Zona' },
  { id: 'teams', label: 'Equipas' },
  { id: 'cars', label: 'Carros' },
  { id: 'water', label: 'Água' },
  { id: 'photo', label: 'Foto' },
]

// Fica entre aberturas do menu (o admin fecha-o para andar até ao sítio e volta ao mesmo mapa e separador).
let lastSel: string | null = null
let lastTab: MTab = 'general'
let lastPreview: string | null = null

const fmt = (p?: Pos) => (p ? `${p.x.toFixed(1)}, ${p.y.toFixed(1)}${p.z !== undefined ? `, ${p.z.toFixed(1)}` : ''}` : t('não gravado'))

interface Props {
  initial: MapManagerState
  onClose: () => void
  notify: (type: 'info' | 'success' | 'error', text: string) => void
}

export function MapManager({ initial, onClose, notify }: Props) {
  const [state, setState] = useState(initial)
  const [sel, setSel] = useState<string | null>(lastSel && initial.maps.some(m => m.id === lastSel) ? lastSel : initial.maps[0]?.id ?? null)
  const [tab, setTab] = useState<MTab>(lastTab)
  const [preview, setPreview] = useState<string | null>(lastPreview)
  const [busy, setBusy] = useState(false)
  const [newId, setNewId] = useState('')
  const [newLabel, setNewLabel] = useState('')
  const [newModes, setNewModes] = useState<Record<string, boolean>>(() => Object.fromEntries(initial.modes.map(m => [m.id, true])))
  const [confirmDelete, setConfirmDelete] = useState(false)

  useEffect(() => { setState(initial) }, [initial])
  useEffect(() => {
    lastSel = sel
    setConfirmDelete(false)
    if (state.test && state.test.id !== sel) act({ action: 'testcars', value: false }) // mudar de mapa desliga o teste
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [sel])
  useEffect(() => { lastTab = tab }, [tab])
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => { if (e.key === 'Escape') onClose() }
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  }, [onClose])

  const map = state.maps.find(m => m.id === sel) ?? null

  const act = async (data: Record<string, unknown>) => {
    if (busy) return
    setBusy(true)
    const res = await fetchNui<Res>('maps:action', { id: sel, ...data }, { ok: true, message: t('Pré-visualização: nada foi gravado.') })
    setBusy(false)
    if (res?.state) setState(res.state)
    if (!res?.ok) notify('error', res?.error ?? t('Erro desconhecido.'))
    else if (res.message) notify('success', res.message)
    return res
  }

  const create = async () => {
    const res = await act({ action: 'create', newId: newId.trim(), label: newLabel.trim(), modes: newModes })
    if (res?.ok) { setSel(newId.trim()); setNewId(''); setNewLabel(''); setTab('teams') }
  }

  const togglePreview = () => {
    const next = preview === sel ? null : sel
    setPreview(next)
    lastPreview = next
    act({ action: 'preview', value: next !== null })
  }

  const go = (p?: Pos) => p && act({ action: 'goto', x: p.x, y: p.y, z: p.z ?? 0, w: p.w })

  return (
    <div className="mm-root">
      <div className="mm-panel">
        <header className="mm-head">
          <div>
            <h2>{t('Gestor de mapas')}</h2>
            <span className="muted small">{t('As posições são as tuas quando clicas: fecha o menu, vai ao sítio e volta com /pvpmapas.')}</span>
          </div>
          <div className="mm-head-actions">
            {map && (
              <button className={`btn small ${preview === sel ? '' : 'ghost'}`} onClick={togglePreview}>
                {preview === sel ? t('Pré-visualização ligada') : t('Ver no mundo')}
              </button>
            )}
            {state.test && (
              <button className="btn small" disabled={busy} onClick={() => act({ action: 'testcars', id: state.test?.id, value: false })}>
                {t('Carros de teste: {0} · desligar', state.maps.find(m => m.id === state.test?.id)?.label ?? state.test.id)}
              </button>
            )}
            <button className="btn small ghost" onClick={onClose}>{t('Fechar')} · Esc</button>
          </div>
        </header>

        <div className="mm-body">
          <aside className="mm-side">
            <div className="mm-new">
              <h4>{t('Novo mapa')}</h4>
              <input className="mm-input" placeholder={t('id (a-z, 0-9, _)')} value={newId} maxLength={24}
                onChange={e => setNewId(e.target.value.toLowerCase().replace(/[^a-z0-9_]/g, ''))} />
              <input className="mm-input" placeholder={t('Nome')} value={newLabel} maxLength={40} onChange={e => setNewLabel(e.target.value)} />
              <div className="mm-pools">
                <span className="small muted">{t('Pool')}</span>
                {state.modes.map(m => (
                  <button key={m.id} className={`mm-seg ${newModes[m.id] ? 'active' : ''}`} onClick={() => setNewModes(v => ({ ...v, [m.id]: !v[m.id] }))}>{m.label}</button>
                ))}
              </div>
              <button className="btn small" disabled={busy || newId.length < 2} onClick={create}>{t('Criar aqui')}</button>
            </div>
            <div className="mm-list">
              {state.maps.map(m => {
                const inVeto = Object.values(m.veto).some(Boolean)
                return (
                  <button key={m.id} className={`mm-item ${m.id === sel ? 'active' : ''} ${m.hidden ? 'hidden' : ''}`} onClick={() => setSel(m.id)}>
                    <span className="mm-item-name">{m.label}</span>
                    <span className="mm-item-id mono">{state.modes.filter(x => m.modes[x.id]).map(x => x.label).join(' · ') || t('sem pool')}{m.custom ? ` · ${t('criado em jogo')}` : ''}</span>
                    <span className={`mm-chip ${inVeto ? 'on' : 'off'}`}>{inVeto ? t('No veto') : t(m.reason ?? 'Fora do veto')}</span>
                  </button>
                )
              })}
            </div>
          </aside>

          {map ? (
            <section className="mm-detail">
              <div className="mm-title">
                <h3>{map.label}</h3>
                <span className="mono muted">{map.id}</span>
              </div>
              <nav className="mm-tabs">
                {TABS.map(x => (
                  <button key={x.id} className={`mm-tab ${tab === x.id ? 'active' : ''}`} onClick={() => setTab(x.id)}>{t(x.label)}</button>
                ))}
              </nav>
              <div className="mm-content" key={`${map.id}-${tab}`}>
                {tab === 'general' && <General map={map} modes={state.modes} act={act} busy={busy} confirm={confirmDelete} setConfirm={setConfirmDelete} />}
                {tab === 'zone' && <Zone map={map} modes={state.modes} act={act} busy={busy} go={go} />}
                {tab === 'teams' && <Teams map={map} act={act} busy={busy} go={go} />}
                {tab === 'cars' && <Cars map={map} act={act} busy={busy} go={go} test={state.test ?? null} modes={state.modes} />}
                {tab === 'water' && <Water map={map} act={act} busy={busy} go={go} />}
                {tab === 'photo' && <Photo map={map} act={act} busy={busy} />}
              </div>
            </section>
          ) : (
            <section className="mm-detail mm-empty muted">{t('Escolhe um mapa ou cria um novo.')}</section>
          )}
        </div>
      </div>
    </div>
  )
}

type Act = (data: Record<string, unknown>) => Promise<Res | undefined>

function Row({ label, value, children }: { label: string; value?: string; children?: React.ReactNode }) {
  return (
    <div className="mm-row">
      <span className="mm-row-label">{label}</span>
      {value !== undefined && <span className="mm-row-value mono">{value}</span>}
      <span className="mm-row-actions">{children}</span>
    </div>
  )
}

function General({ map, modes, act, busy, confirm, setConfirm }: { map: ManagedMap; modes: MapManagerState['modes']; act: Act; busy: boolean; confirm: boolean; setConfirm: (v: boolean) => void }) {
  const [label, setLabel] = useState(map.label)
  return (
    <>
      <h4>{t('Nome')}</h4>
      <div className="mm-inline">
        <input className="mm-input wide" value={label} maxLength={40} onChange={e => setLabel(e.target.value)} />
        <button className="btn small" disabled={busy || !label.trim() || label === map.label} onClick={() => act({ action: 'label', label: label.trim() })}>{t('Gravar')}</button>
      </div>

      <h4>{t('Pool de mapas (veto)')}</h4>
      <label className="mm-check">
        <input type="checkbox" checked={map.enabled} disabled={busy || map.hidden} onChange={e => act({ action: 'enabled', value: e.target.checked })} />
        {t('Ativo no veto')}
      </label>
      <div className="mm-modes">
        {modes.map(m => (
          <label key={m.id} className="mm-check">
            <input type="checkbox" checked={!!map.modes[m.id]} disabled={busy}
              onChange={e => act({ action: 'modes', modes: { ...map.modes, [m.id]: e.target.checked } })} />
            {m.label}
            <span className={`mm-chip ${map.veto[m.id] ? 'on' : 'off'}`}>{map.veto[m.id] ? t('No veto') : t('Fora')}</span>
          </label>
        ))}
      </div>
      {map.reason && <p className="muted small">{t('Fora do veto: {0}', t(map.reason))}</p>}

      <h4>{map.custom ? t('Apagar') : t('Esconder')}</h4>
      {map.hidden ? (
        <button className="btn small" disabled={busy} onClick={() => act({ action: 'restore' })}>{t('Restaurar')}</button>
      ) : confirm ? (
        <div className="mm-inline">
          <span className="small">{map.custom ? t('Apagar este mapa de vez?') : t('Esconder este mapa (sai do veto)?')}</span>
          <button className="btn small danger" disabled={busy} onClick={() => { setConfirm(false); act({ action: 'delete' }) }}>{t('Sim')}</button>
          <button className="btn small ghost" onClick={() => setConfirm(false)}>{t('Não')}</button>
        </div>
      ) : (
        <button className="btn small ghost danger-text" onClick={() => setConfirm(true)}>{map.custom ? t('Apagar mapa') : t('Esconder mapa')}</button>
      )}
    </>
  )
}

function Zone({ map, modes, act, busy, go }: { map: ManagedMap; modes: MapManagerState['modes']; act: Act; busy: boolean; go: (p?: Pos) => void }) {
  const [values, setValues] = useState<Record<string, string>>(() =>
    Object.fromEntries(modes.map(m => [m.id, String(map.radius[m.id]?.value ?? '')])))
  return (
    <>
      <h4>{t('Centro')}</h4>
      <Row label={t('Centro da zona')} value={fmt(map.center)}>
        <button className="btn small" disabled={busy} onClick={() => act({ action: 'center' })}>{t('Usar a minha posição')}</button>
        <button className="btn small ghost" disabled={busy || !map.center} onClick={() => go(map.center)}>{t('Ir para lá')}</button>
      </Row>
      <h4>{t('Raio inicial por modo')}</h4>
      {modes.map(m => {
        const r = map.radius[m.id]
        return (
          <Row key={m.id} label={m.label} value={r ? `${r.value} m · ${r.own ? t('próprio') : t('da config')}` : '—'}>
            <input className="mm-input num" value={values[m.id] ?? ''} inputMode="numeric" maxLength={4}
              onChange={e => setValues(v => ({ ...v, [m.id]: e.target.value.replace(/[^0-9]/g, '') }))} />
            <button className="btn small" disabled={busy || !values[m.id]} onClick={() => act({ action: 'radius', mode: m.id, value: Number(values[m.id]) })}>{t('Gravar')}</button>
            <button className="btn small ghost" disabled={busy || !r?.own} onClick={() => act({ action: 'radius', mode: m.id, value: null })}>{t('Da config')}</button>
          </Row>
        )
      })}
    </>
  )
}

function Teams({ map, act, busy, go }: { map: ManagedMap; act: Act; busy: boolean; go: (p?: Pos) => void }) {
  return (
    <>
      <h4>{t('Spawns das equipas')}</h4>
      <p className="muted small">{t('Fica no sítio e virado para onde a equipa deve olhar. As equipas trocam de lado na ronda 4.')}</p>
      {(['a', 'b'] as Side[]).map(side => (
        <Row key={side} label={t('Lado {0}', side.toUpperCase())} value={fmt(map.spawns[side])}>
          <button className="btn small" disabled={busy} onClick={() => act({ action: 'spawn', side })}>{t('Usar a minha posição')}</button>
          <button className="btn small ghost" disabled={busy || !map.spawns[side]} onClick={() => go(map.spawns[side])}>{t('Ir para lá')}</button>
        </Row>
      ))}
    </>
  )
}

// Modelos comuns para os carros fixos (qualquer outro escreve-se no campo de texto).
const FIXED_MODELS = ['brioso', 'kuruma', 'burrito', 'tiptruck2', 'sultan', 'speedo', 'mule', 'benson', 'rumpo', 'baller']

/** Carro fixo do mapa: escolhe o modelo; o jogo cria um carro de teste e põe-te ao volante. Conduz até ao sítio,
 *  E grava (posição, direção e modelo), X cancela. Os fixos aparecem sempre, em todas as rondas, para toda a gente. */
function FixedPlacer({ act, busy, model, setModel }: { act: Act; busy: boolean; model: string; setModel: (m: string) => void }) {
  const valid = /^[a-z0-9_]{2,32}$/i.test(model.trim())
  return (
    <div className="mm-test mm-fixed">
      <div className="mm-test-head">
        <h4>{t('Colocar carro fixo')}</h4>
        <span className="muted small">{t('Escolhe o modelo: ficas ao volante de um carro de teste. Conduz até ao sítio e carrega em E para gravar (X ou /pvpfixo cancelar para desistir).')}</span>
      </div>
      <div className="mm-choices">
        <div className="mm-choice">
          <span>{t('Modelo')}</span>
          {FIXED_MODELS.slice(0, 4).map(m => (
            <button key={m} className={`mm-seg ${model === m ? 'active' : ''}`} disabled={busy} onClick={() => setModel(m)}>{m}</button>
          ))}
          <input className="mm-model" list="mm-fixed-models" value={model} spellCheck={false} placeholder={t('outro modelo')}
            onChange={e => setModel(e.target.value.toLowerCase().replace(/[^a-z0-9_]/g, ''))} />
          <datalist id="mm-fixed-models">{FIXED_MODELS.map(m => <option key={m} value={m} />)}</datalist>
        </div>
        <button className="btn small" disabled={busy || !valid} onClick={() => act({ action: 'fixed_place', model: model.trim() })}>{t('Criar carro de teste')}</button>
      </div>
    </div>
  )
}

/** Carros fixos gravados (lista única): ir lá, mover (carro de teste no sítio dele), trocar o modelo, remover. */
function FixedList({ map, act, busy, go, model }: { map: ManagedMap; act: Act; busy: boolean; go: (p?: Pos) => void; model: string }) {
  const list = Array.isArray(map.fixed) ? map.fixed : []
  return (
    <div className="mm-cars">
      <div className="mm-cars-head"><span>{t('Carros fixos')} · {list.length}</span></div>
      {list.length === 0 && <span className="muted small">{t('Nenhum carro fixo.')}</span>}
      {list.map((c, i) => (
        <Row key={i} label={`${i + 1}${c.name ? ` · ${c.name}` : ''}`} value={fmt(c)}>
          <button className="btn small ghost" disabled={busy} onClick={() => go(c)}>{t('Ir')}</button>
          <button className="btn small ghost" disabled={busy} title={t('Cria um carro de teste neste sítio para o mudares de lugar')}
            onClick={() => act({ action: 'fixed_place', index: i + 1, model: String(c.model ?? c.name ?? '') })}>{t('Mover')}</button>
          {model && model !== c.name && (
            <button className="btn small ghost" disabled={busy} onClick={() => act({ action: 'fixed_model', index: i + 1, model })}>{t('Passar a {0}', model)}</button>
          )}
          <button className="btn small ghost danger-text" disabled={busy} onClick={() => act({ action: 'fixed_remove', index: i + 1 })}>{t('Remover')}</button>
        </Row>
      ))}
    </div>
  )
}

function CarList({ map, side, act, busy, go }: { map: ManagedMap; side: Side; act: Act; busy: boolean; go: (p?: Pos) => void }) {
  const kind = 'cars'
  const list = Array.isArray(map.cars?.[side]) ? map.cars[side] : []
  return (
    <div className="mm-cars">
      <div className="mm-cars-head">
        <span>{t('Lado {0}', side.toUpperCase())} · {list.length}</span>
        <button className="btn small" disabled={busy} onClick={() => act({ action: 'car_add', kind, side })}>{t('Acrescentar aqui')}</button>
      </div>
      {list.length === 0 && <span className="muted small">{t('Sem posições gravadas: são escolhidas sozinhas.')}</span>}
      {list.map((c, i) => (
        <Row key={i} label={`${i + 1}${c.name ? ` · ${c.name}` : ''}`} value={fmt(c)}>
          <button className="btn small ghost" disabled={busy} onClick={() => go(c)}>{t('Ir')}</button>
          <button className="btn small ghost danger-text" disabled={busy} onClick={() => act({ action: 'car_remove', kind, side, index: i + 1 })}>{t('Remover')}</button>
        </Row>
      ))}
    </div>
  )
}

function CarTestBox({ map, act, busy, test, modes }: { map: ManagedMap; act: Act; busy: boolean; test: CarTest | null; modes: MapManagerState['modes'] }) {
  const on = test?.id === map.id
  const pool = modes.filter(m => map.modes[m.id])
  const [mode, setMode] = useState(() => (on ? test!.mode : pool[pool.length - 1]?.id ?? modes[modes.length - 1]?.id ?? ''))
  const round = on ? test!.round : 1
  const start = (r: 1 | 2, m = mode) => act({ action: 'testcars', value: true, round: r, mode: m })
  // Ataque sempre no lado A e defesa no B (Storm.SideKey); as equipas trocam de papel e de lado na ronda 4.
  const atk = round === 1 ? 'A' : 'B'
  const def = round === 1 ? 'B' : 'A'
  return (
    <div className="mm-test">
      <div className="mm-test-head">
        <h4>{t('Testar carros')}</h4>
        <span className="muted small">{t('Cria os carros como numa ronda a sério, no sítio onde estás (só tu e quem estiver contigo os vê).')}</span>
      </div>
      <div className="mm-choices">
        <div className="mm-choice">
          <span>{t('Modo')}</span>
          {modes.map(m => (
            <button key={m.id} className={`mm-seg ${mode === m.id ? 'active' : ''}`} disabled={busy}
              onClick={() => { setMode(m.id); if (on) start(round, m.id) }}>{m.label}</button>
          ))}
        </div>
        {on ? (
          <>
            <button className="btn small" disabled={busy} onClick={() => start(round === 1 ? 2 : 1)}>{t('Trocar lado')}</button>
            <button className="btn small ghost" disabled={busy} onClick={() => act({ action: 'testcars', value: false })}>{t('Desligar teste')}</button>
          </>
        ) : (
          <button className="btn small" disabled={busy || !mode} onClick={() => start(1)}>{t('Testar carros')}</button>
        )}
      </div>
      {on && (
        <p className="small">{t('Ronda {0}: ataque no lado {1}, defesa no lado {2}.', round, atk, def)}</p>
      )}
    </div>
  )
}

function Cars({ map, act, busy, go, test, modes }: { map: ManagedMap; act: Act; busy: boolean; go: (p?: Pos) => void; test: CarTest | null; modes: MapManagerState['modes'] }) {
  const opt = (cur: string, value: string, label: string, action: string) => (
    <button className={`mm-seg ${cur === value ? 'active' : ''}`} disabled={busy} onClick={() => cur !== value && act({ action, value })}>{t(label)}</button>
  )
  const [model, setModel] = useState('kuruma')
  return (
    <>
      <CarTestBox map={map} act={act} busy={busy} test={test} modes={modes} />
      <h4>{t('Carros da ronda')}</h4>
      <div className="mm-choices">
        <div className="mm-choice"><span>{t('Ataque')}</span>{opt(map.attack, 'cars', 'Carros', 'attack')}{opt(map.attack, 'none', 'Sem', 'attack')}</div>
        <div className="mm-choice"><span>{t('Defesa')}</span>{opt(map.defense, 'cars', 'Carros', 'defense')}{opt(map.defense, 'none', 'Sem', 'defense')}</div>
        <button className="btn small ghost" disabled={busy || (map.attack === 'none' && map.defense === 'none')} onClick={() => act({ action: 'nocars' })}>{t('Sem carros normais')}</button>
      </div>
      <p className="muted small">{t('Ataque e Defesa só mudam os carros normais (Brioso/Kuruma). Os carros fixos aparecem sempre.')}</p>
      <p className="muted small">{t('Para gravar um carro entra nele (ou fica a pé para um sultan) e clica em Acrescentar aqui.')}</p>
      <h4>{t('Posições dos carros normais')}</h4>
      <div className="mm-two"><CarList map={map} side="a" act={act} busy={busy} go={go} /><CarList map={map} side="b" act={act} busy={busy} go={go} /></div>
      <h4>{t('Carros fixos (aparecem sempre, trancados e em godmode)')}</h4>
      <FixedPlacer act={act} busy={busy} model={model} setModel={setModel} />
      <FixedList map={map} act={act} busy={busy} go={go} model={model} />
    </>
  )
}

function Water({ map, act, busy, go }: { map: ManagedMap; act: Act; busy: boolean; go: (p?: Pos) => void }) {
  const [r, setR] = useState('100')
  return (
    <>
      <h4>{t('Zonas a evitar (água)')}</h4>
      <p className="muted small">{t('As zonas seguintes da tempestade nunca têm o centro dentro destes círculos.')}</p>
      <div className="mm-inline">
        <span className="small">{t('Raio')}</span>
        <input className="mm-input num" value={r} inputMode="numeric" maxLength={4} onChange={e => setR(e.target.value.replace(/[^0-9]/g, ''))} />
        <span className="small">m</span>
        <button className="btn small" disabled={busy || !r} onClick={() => act({ action: 'avoid_add', r: Number(r) })}>{t('Acrescentar aqui')}</button>
      </div>
      {map.avoid.length === 0 && <span className="muted small">{t('Nenhuma zona a evitar.')}</span>}
      {map.avoid.map((a, i) => (
        <Row key={i} label={`${i + 1} · ${Math.round(a.r ?? 0)} m`} value={fmt({ x: a.x, y: a.y })}>
          <button className="btn small ghost" disabled={busy} onClick={() => go({ x: a.x, y: a.y, z: map.center?.z ?? 40 })}>{t('Ir')}</button>
          <button className="btn small ghost danger-text" disabled={busy} onClick={() => act({ action: 'avoid_remove', index: i + 1 })}>{t('Remover')}</button>
        </Row>
      ))}
    </>
  )
}

function Photo({ map, act, busy }: { map: ManagedMap; act: Act; busy: boolean }) {
  const src = map.photoUrl ?? (map.photo && !isBrowser ? `../../maps/${map.id}.webp` : null)
  return (
    <>
      <h4>{t('Foto do veto')}</h4>
      <div className="mm-photo" style={src ? { backgroundImage: `url(${src})` } : undefined}>
        {!src && <span className="muted small">{t('Sem foto')}</span>}
      </div>
      <p className="muted small">{t('Câmara livre: WASD e rato para mover, Q/E descer/subir, Shift mais rápido, roda para zoom, Enter tira a foto, Backspace cancela. Depois o menu volta a abrir aqui.')}</p>
      <p className="muted small">{t('A foto aparece já neste menu; no veto aparece depois de restart pvp.')}</p>
      <button className="btn small" disabled={busy} onClick={() => act({ action: 'photo' })}>{t('Tirar foto')}</button>
    </>
  )
}
