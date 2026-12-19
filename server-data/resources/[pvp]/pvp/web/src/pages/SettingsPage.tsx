import { t } from '../i18n'
import { useEffect, useState, type ReactNode } from 'react'
import type { Result, Settings } from '../types'
import { keyFromCode, keyLabel, useBinds } from '../binds'

interface Props {
  initial: Settings
  weathers: { id: string; label: string }[]
  hours: { id: number; label: string }[]
  languages: { id: string; label: string }[]
  keyOptions: Record<string, number>
  run: (event: string, data?: object) => Promise<Result>
  onSaved: (settings: Settings) => void
}

/** Definições do jogador. Todas as opções têm efeito real; o servidor valida e guarda. */
export function SettingsPage({ initial, weathers, hours, languages, keyOptions, run, onSaved }: Props) {
  const [settings, setSettings] = useState(initial)
  const binds = useBinds()
  const [listening, setListening] = useState<string | null>(null) // ação à espera de uma tecla
  const [keyError, setKeyError] = useState('')
  const save = async (patch: Partial<Settings>) => {
    const next = { ...settings, ...patch }
    setSettings(next)
    const res = (await run('settings:save', next)) as Result & { settings?: Settings }
    if (res.ok && res.settings) {
      setSettings(res.settings)
      onSaved(res.settings)
    } else {
      setSettings(settings) // em erro volta ao valor anterior
    }
  }

  // Mudar uma tecla: clica na ação e carrega na tecla nova (Esc cancela). Se outra ação já a usava, troca com ela.
  useEffect(() => {
    if (!listening) return
    const onKey = (e: KeyboardEvent) => {
      e.preventDefault()
      e.stopPropagation() // o Esc aqui não volta à aba Jogar
      if (e.code === 'Escape') return setListening(null)
      const key = keyFromCode(e.code)
      if (!key || keyOptions[key] === undefined) return setKeyError(t('Essa tecla não pode ser usada (movimento, recarregar, chat, voz ou consola).'))
      const keys = Object.fromEntries(binds.map(b => [b.id, b.key]))
      const other = binds.find(b => b.key === key && b.id !== listening)
      if (other) keys[other.id] = keys[listening]
      keys[listening] = key
      setListening(null)
      setKeyError('')
      save({ keys })
    }
    window.addEventListener('keydown', onKey, true)
    return () => window.removeEventListener('keydown', onKey, true)
  }, [listening, binds, keyOptions])

  const [radioVolume, setRadioVolume] = useState<number | null>(null) // enquanto arrasta; grava ao largar
  const resetKeys = () => save({ keys: {} }) // o servidor repõe as teclas por defeito

  const wIndex = Math.max(0, weathers.findIndex(w => w.id === settings.weather))
  const weather = weathers[wIndex]
  const stepWeather = (dir: number) => save({ weather: weathers[(wIndex + dir + weathers.length) % weathers.length].id })

  const hIndex = Math.max(0, hours.findIndex(h => h.id === settings.hour))
  const hour = hours[hIndex]
  const stepHour = (dir: number) => save({ hour: hours[(hIndex + dir + hours.length) % hours.length].id })

  return (
    <div className="center-page settings">
      <section className="panel">
        <div className="panel-head"><h3>{t('Geral')}</h3></div>
        <Option label={t('Idioma')} hint={t('Língua de todo o servidor: menus, HUD e mensagens.')}>
          <div className="segmented toggle">
            {languages.map(l => (
              <button key={l.id} className={settings.language === l.id ? 'active' : ''} onClick={() => save({ language: l.id })}>{l.label}</button>
            ))}
          </div>
        </Option>
        <Option label={t('Pedidos de amizade')} hint={t('Desliga para ninguém te poder enviar pedidos de amizade (útil para streamers).')}>
          <Toggle value={settings.friendRequests} onChange={v => save({ friendRequests: v })} />
        </Option>
        <Option label={t('Boost FPS')} hint={t('Menos sombras, luzes, detalhe ao longe e efeitos de ecrã. Mais FPS, imagem mais simples.')}>
          <Toggle value={settings.boostFps} onChange={v => save({ boostFps: v })} />
        </Option>
      </section>

      <section className="panel">
        <div className="panel-head"><h3>{t('Rádio')}</h3></div>
        <Option label={t('Volume do rádio')} hint={t('Volume das vozes dos colegas de equipa no rádio.')}>
          <div className="range-row">
            <input type="range" min={0} max={100} step={5} value={radioVolume ?? settings.radioVolume ?? 60}
              onChange={e => setRadioVolume(Number(e.target.value))}
              onPointerUp={() => { if (radioVolume !== null) { save({ radioVolume }); setRadioVolume(null) } }}
              onKeyUp={() => { if (radioVolume !== null) { save({ radioVolume }); setRadioVolume(null) } }} />
            <span className="mono">{radioVolume ?? settings.radioVolume ?? 60}%</span>
          </div>
        </Option>
        <Option label={t('Bips do rádio')} hint={t('Som curto quando alguém começa e acaba de falar no rádio.')}>
          <Toggle value={settings.radioClicks ?? true} onChange={v => save({ radioClicks: v })} />
        </Option>
      </section>

      {binds.length > 0 && (
        <section className="panel">
          <div className="panel-head">
            <h3>{t('Teclas')}</h3>
            <button className="btn small" onClick={resetKeys}>{t('Repor')}</button>
          </div>
          <p className="muted small binds-hint">{t('Clica numa ação e carrega na tecla nova. Esc cancela. Se a tecla já estiver usada, as duas trocam.')}</p>
          {keyError && <p className="small bind-error">{keyError}</p>}
          {binds.map(b => (
            <button key={b.id} className={`bind-row ${listening === b.id ? 'listening' : ''}`} onClick={() => { setKeyError(''); setListening(listening === b.id ? null : b.id) }}>
              <span>{t(b.label)}</span>
              <kbd>{listening === b.id ? t('Carrega numa tecla…') : keyLabel(b.key)}</kbd>
            </button>
          ))}
        </section>
      )}

      <section className="panel">
        <div className="panel-head"><h3>{t('Gameplay')}</h3></div>
        <Option label={t('Hitmarker')} hint={t('Mostra o dano que fazes a flutuar onde acertas: vermelho na vida, azul no colete.')}>
          <Toggle value={settings.hitmarker ?? false} onChange={v => save({ hitmarker: v })} />
        </Option>
        {weathers.length > 0 && (
          <Option label={t('Clima')} hint={t('Clima das partidas. Só muda no teu ecrã.')}>
            <div className="picker">
              <button className="picker-arrow" onClick={() => stepWeather(-1)} aria-label={t('Clima anterior')}>‹</button>
              <span className="picker-value">{t(weather.label)}</span>
              <button className="picker-arrow" onClick={() => stepWeather(1)} aria-label={t('Clima seguinte')}>›</button>
            </div>
          </Option>
        )}
        {hours.length > 0 && (
          <Option label={t('Hora do dia')} hint={t('Hora das partidas. Só muda no teu ecrã.')}>
            <div className="picker">
              <button className="picker-arrow" onClick={() => stepHour(-1)} aria-label={t('Hora anterior')}>‹</button>
              <span className="picker-value">{t(hour.label)} · {String(hour.id).padStart(2, '0')}:00</span>
              <button className="picker-arrow" onClick={() => stepHour(1)} aria-label={t('Hora seguinte')}>›</button>
            </div>
          </Option>
        )}
      </section>

      <section className="panel">
        <div className="panel-head"><h3>{t('Áudio')}</h3></div>
        <Option label={t('Som de kill')} hint={t('Toca quando o servidor confirma um abate teu. Escolhe o som no Inventário → Outros.')}>
          <Toggle value={settings.killSound} onChange={v => save({ killSound: v })} />
        </Option>
      </section>
    </div>
  )
}

function Option({ label, hint, children }: { label: string; hint?: string; children: ReactNode }) {
  return (
    <div className="option">
      <div>
        <div className="option-label">{label}</div>
        {hint && <div className="muted small">{hint}</div>}
      </div>
      {children}
    </div>
  )
}

function Toggle({ value, onChange }: { value: boolean; onChange: (v: boolean) => void }) {
  return (
    <div className="segmented toggle">
      <button className={value ? 'active' : ''} onClick={() => onChange(true)}>{t('Ligado')}</button>
      <button className={!value ? 'active' : ''} onClick={() => onChange(false)}>{t('Desligado')}</button>
    </div>
  )
}
