import { t } from '../i18n'
import { useCallback, useEffect, useState } from 'react'
import type { Result } from '../types'

// Admin → Restart: agendar um restart do servidor. O servidor (server/restart.lua) avisa todos 30, 15, 5 e 1 minuto
// antes, expulsa toda a gente com uma mensagem e fecha o servidor para o txAdmin / serviço o voltar a ligar.

interface RestartState { at: number; by: string; left: number }
interface RestartData extends Result { restart?: RestartState | null }
type Run = (event: string, data?: object) => Promise<Result>

const PRESETS = [
  { min: 5, label: '5 min' },
  { min: 15, label: '15 min' },
  { min: 30, label: '30 min' },
  { min: 60, label: '1 hora' },
  { min: 120, label: '2 horas' },
]

const pad = (n: number) => String(n).padStart(2, '0')
function clock(seconds: number) {
  const s = Math.max(0, Math.floor(seconds))
  const h = Math.floor(s / 3600), m = Math.floor((s % 3600) / 60)
  return h ? `${h}:${pad(m)}:${pad(s % 60)}` : `${m}:${pad(s % 60)}`
}
/** Segundos até à próxima vez que o relógio deste PC marca HH:MM (hoje, ou amanhã se já passou). */
function secondsUntil(hhmm: string) {
  const [h, m] = hhmm.split(':').map(Number)
  if (!Number.isFinite(h) || !Number.isFinite(m)) return 0
  const now = new Date(), at = new Date(now)
  at.setHours(h, m, 0, 0)
  if (at.getTime() <= now.getTime() + 30000) at.setDate(at.getDate() + 1)
  return Math.round((at.getTime() - now.getTime()) / 1000)
}
const timeAt = (secondsFromNow: number) => {
  const d = new Date(Date.now() + secondsFromNow * 1000)
  return `${pad(d.getHours())}:${pad(d.getMinutes())}`
}

export function AdminRestart({ run }: { run: Run }) {
  const [state, setState] = useState<RestartState | null>(null)
  const [base, setBase] = useState(0)            // Date.now() quando state.left foi lido
  const [now, setNow] = useState(Date.now())
  const [mode, setMode] = useState<'in' | 'at'>('in')
  const [minutes, setMinutes] = useState(30)
  const [hhmm, setHhmm] = useState('')
  const [confirm, setConfirm] = useState<string | null>(null)

  const apply = (res: RestartData) => {
    if (!res.ok) return
    setState(res.restart ?? null)
    setBase(Date.now())
  }
  const load = useCallback(async () => apply((await run('admin:restart', { action: 'get' })) as RestartData), [run])

  useEffect(() => {
    load()
    const poll = setInterval(load, 5000)
    const tick = setInterval(() => setNow(Date.now()), 1000)
    return () => { clearInterval(poll); clearInterval(tick) }
  }, [load])

  const left = state ? state.left - (now - base) / 1000 : 0
  const seconds = mode === 'in' ? minutes * 60 : hhmm ? secondsUntil(hhmm) : 0

  const act = async (key: string, payload: object) => {
    if (confirm !== key) return setConfirm(key)
    setConfirm(null)
    apply((await run('admin:restart', payload)) as RestartData)
  }

  return (
    <section className="panel adm-restart">
      <div className="adm-side">{t('Restart do servidor')}</div>
      {state ? (
        <div className="adm-restart-state on">
          <div>
            <div className="adm-restart-clock">{clock(left)}</div>
            <div className="adm-sub">{t('Restart às {0} · agendado por {1}', timeAt(left), state.by)}</div>
          </div>
          <button className={`btn small ${confirm === 'cancel' ? '' : 'ghost'}`} onClick={() => act('cancel', { action: 'cancel' })}>
            {confirm === 'cancel' ? t('Confirmar') : t('Cancelar restart')}
          </button>
        </div>
      ) : (
        <div className="adm-restart-state"><span className="adm-empty">{t('Não há nenhum restart agendado.')}</span></div>
      )}

      <div className="adm-form">
        <div className="report-field">
          <span>{t('Quando')}</span>
          <div className="report-reasons">
            <button className={`chip ${mode === 'in' ? 'active' : ''}`} onClick={() => { setMode('in'); setConfirm(null) }}>{t('Daqui a')}</button>
            <button className={`chip ${mode === 'at' ? 'active' : ''}`} onClick={() => { setMode('at'); setConfirm(null) }}>{t('A uma hora')}</button>
          </div>
        </div>
        {mode === 'in' ? (
          <div className="report-field">
            <span>{t('Daqui a')}</span>
            <div className="report-reasons">
              {PRESETS.map(p => (
                <button key={p.min} className={`chip ${minutes === p.min ? 'active' : ''}`} onClick={() => { setMinutes(p.min); setConfirm(null) }}>{t(p.label)}</button>
              ))}
              <input className="adm-restart-num" type="number" min={1} max={10080} value={minutes}
                onChange={e => { setMinutes(Math.max(1, Math.min(10080, Math.floor(Number(e.target.value) || 1)))); setConfirm(null) }} />
              <span className="adm-sub">{t('minutos')}</span>
            </div>
          </div>
        ) : (
          <label className="report-field">
            <span>{t('Hora (relógio deste PC)')}</span>
            <input type="time" value={hhmm} onChange={e => { setHhmm(e.target.value); setConfirm(null) }} />
          </label>
        )}
        <p className="adm-hint">
          {seconds > 0 && <>{t('Restart às {0} (daqui a {1}).', timeAt(seconds), clock(seconds))} </>}
          {t('Todos os jogadores veem um aviso grande 30, 15, 5 e 1 minuto antes. Na hora, são todos expulsos com uma mensagem e o servidor reinicia.')}
          {state && <> {t('Agendar outro substitui o atual.')}</>}
        </p>
        <button className={`btn ${confirm === 'schedule' ? '' : 'ghost'}`} disabled={seconds < 60}
          onClick={() => act('schedule', { action: 'schedule', seconds })}>
          {confirm === 'schedule' ? t('Confirmar restart') : t('Agendar restart')}
        </button>
      </div>
    </section>
  )
}
