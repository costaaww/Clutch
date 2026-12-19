import { useEffect, useState } from 'react'
import { t } from '../i18n'
import { fetchNui } from '../hooks/useNui'

// Gestor de spawns do FFA da espera (/pvpffa, só admins), no estilo do gestor de mapas. A NUI só pede ações; o
// servidor confirma o admin e usa a posição e a direção dele no momento do clique (server/ffa.lua, pvp:ffaadmin).

export interface FfaSpawn { x: number; y: number; z: number; h: number; by?: string; dist: number; center: number }
export interface FfaSpawnState {
  spawns: FfaSpawn[]
  max: number
  center: { x: number; y: number; z: number }
  bounds: number
  radius: { min: number; max: number }
  players: number
  enabled: boolean
  showing?: boolean
}
interface Res { ok: boolean; error?: string; message?: string; state?: FfaSpawnState }

let lastSel: number | null = null // fica entre aberturas (o admin fecha o menu para ir ao sítio)

const fmt = (p: { x: number; y: number; z: number }) => `${p.x.toFixed(1)}, ${p.y.toFixed(1)}, ${p.z.toFixed(1)}`

interface Props {
  initial: FfaSpawnState
  onClose: () => void
  notify: (type: 'info' | 'success' | 'error', text: string) => void
}

export function FfaSpawnManager({ initial, onClose, notify }: Props) {
  const [state, setState] = useState(initial)
  const [sel, setSel] = useState<number | null>(lastSel !== null && lastSel < initial.spawns.length ? lastSel : null)
  const [busy, setBusy] = useState(false)
  const [confirmClear, setConfirmClear] = useState(false)
  const [confirmDelete, setConfirmDelete] = useState(false)

  useEffect(() => { setState(initial) }, [initial])
  useEffect(() => { lastSel = sel; setConfirmDelete(false) }, [sel])
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => { if (e.key === 'Escape') onClose() }
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  }, [onClose])

  const act = async (data: Record<string, unknown>) => {
    if (busy) return
    setBusy(true)
    const res = await fetchNui<Res>('ffaspawns:action', data, { ok: true, message: t('Pré-visualização: nada foi gravado.') })
    setBusy(false)
    if (res?.state) {
      setState(res.state)
      setSel(s => (s !== null && s >= res.state!.spawns.length ? (res.state!.spawns.length ? res.state!.spawns.length - 1 : null) : s))
    }
    if (!res?.ok) notify('error', res?.error ?? t('Erro desconhecido.'))
    else if (res.message) notify('success', res.message)
    return res
  }

  const add = async () => {
    const res = await act({ action: 'add' })
    if (res?.ok && res.state) setSel(res.state.spawns.length - 1)
  }

  const spawn = sel !== null ? state.spawns[sel] : undefined
  const full = state.spawns.length >= state.max

  return (
    <div className="mm-root">
      <div className="mm-panel ffa-mgr">
        <header className="mm-head">
          <div>
            <h2>{t('Spawns do FFA')}</h2>
            <span className="muted small">{t('Cada spawn fica onde estás e virado para onde olhas. Vai ao sítio com o menu fechado e volta com /pvpffa.')}</span>
          </div>
          <div className="mm-head-actions">
            <button className={`btn small ${state.showing ? '' : 'ghost'}`} disabled={busy} onClick={() => act({ action: 'show', value: !state.showing })}>
              {state.showing ? t('Spawns à vista · esconder') : t('Ver no mundo')}
            </button>
            <button className="btn small ghost" onClick={onClose}>{t('Fechar')} · Esc</button>
          </div>
        </header>

        <div className="mm-body">
          <aside className="mm-side">
            <div className="mm-new">
              <h4>{t('Novo spawn')}</h4>
              <span className="muted small">{t('A pé, no sítio e virado para onde o jogador deve nascer a olhar.')}</span>
              <button className="btn small" disabled={busy || full} onClick={add}>{full ? t('Máximo de {0} spawns', state.max) : t('Adicionar aqui')}</button>
            </div>
            <div className="mm-list">
              <button className={`mm-item ${sel === null ? 'active' : ''}`} onClick={() => setSel(null)}>
                <span className="mm-item-name">{t('Resumo')}</span>
                <span className="mm-item-id">{t('{0} spawns · {1} no FFA agora', state.spawns.length, state.players)}</span>
                <span className={`mm-chip ${state.spawns.length ? 'on' : 'off'}`}>{state.spawns.length ? t('Definidos') : t('Aleatórios')}</span>
              </button>
              {state.spawns.map((s, i) => (
                <button key={i} className={`mm-item ${sel === i ? 'active' : ''}`} onClick={() => setSel(i)}>
                  <span className="mm-item-name">{t('Spawn {0}', i + 1)}</span>
                  <span className="mm-item-id mono">{t('{0} m do centro', s.center)}{s.by ? ` · ${s.by}` : ''}</span>
                  <span className="mm-chip off">{t('{0} m', s.dist)}</span>
                </button>
              ))}
            </div>
          </aside>

          {spawn && sel !== null ? (
            <section className="mm-detail">
              <div className="mm-title">
                <h3>{t('Spawn {0}', sel + 1)}</h3>
                <span className="mono muted">{spawn.by ? t('gravado por {0}', spawn.by) : ''}</span>
              </div>
              <div className="mm-content" key={sel}>
                <h4>{t('Posição')}</h4>
                <div className="mm-row">
                  <span className="mm-row-label">{t('Coordenadas')}</span>
                  <span className="mm-row-value mono">{fmt(spawn)} · {Math.round(spawn.h)}°</span>
                </div>
                <div className="mm-row">
                  <span className="mm-row-label">{t('Distâncias')}</span>
                  <span className="mm-row-value">{t('{0} m de ti · {1} m do centro de Stab City', spawn.dist, spawn.center)}</span>
                </div>
                <h4>{t('Ações')}</h4>
                <div className="mm-row">
                  <span className="mm-row-label">{t('Ir para lá')}</span>
                  <span className="mm-row-value">{t('Fecha o menu e leva-te ao spawn.')}</span>
                  <span className="mm-row-actions"><button className="btn small ghost" disabled={busy} onClick={() => act({ action: 'goto', index: sel + 1 })}>{t('Ir')}</button></span>
                </div>
                <div className="mm-row">
                  <span className="mm-row-label">{t('Mudar')}</span>
                  <span className="mm-row-value">{t('Passa este spawn para onde estás agora (e a direção para onde olhas).')}</span>
                  <span className="mm-row-actions"><button className="btn small" disabled={busy} onClick={() => act({ action: 'move', index: sel + 1 })}>{t('Usar a minha posição')}</button></span>
                </div>
                <div className="mm-row">
                  <span className="mm-row-label">{t('Apagar')}</span>
                  <span className="mm-row-value">{t('Os números dos spawns seguintes descem um.')}</span>
                  <span className="mm-row-actions">
                    {confirmDelete ? (
                      <>
                        <button className="btn small danger" disabled={busy} onClick={() => { setConfirmDelete(false); act({ action: 'remove', index: sel + 1 }) }}>{t('Sim')}</button>
                        <button className="btn small ghost" onClick={() => setConfirmDelete(false)}>{t('Não')}</button>
                      </>
                    ) : (
                      <button className="btn small ghost danger-text" disabled={busy} onClick={() => setConfirmDelete(true)}>{t('Apagar spawn')}</button>
                    )}
                  </span>
                </div>
              </div>
            </section>
          ) : (
            <section className="mm-detail">
              <div className="mm-title">
                <h3>{t('FFA de Stab City')}</h3>
                <span className="mono muted">{fmt(state.center)}</span>
              </div>
              <div className="mm-content">
                <h4>{t('Como nascem os jogadores')}</h4>
                <p className="small">
                  {state.spawns.length
                    ? t('Nos {0} spawns definidos, na posição exata. Com poucos jogadores só os mais perto do centro, para ficarem juntos, e sempre um afastado de quem já lá está.', state.spawns.length)
                    : t('Sem spawns definidos: num ponto aleatório à volta do centro, entre {0} m (2 jogadores) e {1} m (muitos jogadores).', state.radius.min, state.radius.max)}
                </p>
                <div className="mm-row">
                  <span className="mm-row-label">{t('No FFA agora')}</span>
                  <span className="mm-row-value">{t('{0} jogadores', state.players)}{state.enabled ? '' : ` · ${t('FFA desligado no config')}`}</span>
                </div>
                <div className="mm-row">
                  <span className="mm-row-label">{t('Limite da zona')}</span>
                  <span className="mm-row-value">{t('{0} m do centro: quem passa disto volta a nascer. Alarga sozinho para cobrir todos os spawns.', state.bounds)}</span>
                </div>
                <div className="mm-row">
                  <span className="mm-row-label">{t('Spawns')}</span>
                  <span className="mm-row-value">{t('{0} de {1}', state.spawns.length, state.max)}</span>
                </div>
                <h4>{t('Apagar todos')}</h4>
                {confirmClear ? (
                  <div className="mm-inline">
                    <span className="small">{t('Apagar os {0} spawns? O FFA volta aos pontos aleatórios.', state.spawns.length)}</span>
                    <button className="btn small danger" disabled={busy} onClick={() => { setConfirmClear(false); act({ action: 'clear' }) }}>{t('Sim')}</button>
                    <button className="btn small ghost" onClick={() => setConfirmClear(false)}>{t('Não')}</button>
                  </div>
                ) : (
                  <div><button className="btn small ghost danger-text" disabled={busy || !state.spawns.length} onClick={() => setConfirmClear(true)}>{t('Apagar todos os spawns')}</button></div>
                )}
              </div>
            </section>
          )}
        </div>
      </div>
    </div>
  )
}
