import { t } from '../i18n'
import { useState, type ReactNode } from 'react'
import { fetchNui } from '../hooks/useNui'
import type { Result, Settings } from '../types'

interface Props {
  initial: Settings
  killSounds: { id: string; label: string }[]
  weathers: { id: string; label: string }[]
  hours: { id: number; label: string }[]
  languages: { id: string; label: string }[]
  run: (event: string, data?: object) => Promise<Result>
  onSaved: (settings: Settings) => void
}

/** Definições do jogador. Todas as opções têm efeito real; o servidor valida e guarda. */
export function SettingsPage({ initial, killSounds, weathers, hours, languages, run, onSaved }: Props) {
  const [settings, setSettings] = useState(initial)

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

  // Seletor circular: as setas passam ao som anterior/seguinte e tocam-no.
  const index = Math.max(0, killSounds.findIndex(s => s.id === settings.killSoundId))
  const sound = killSounds[index]
  const step = (dir: number) => {
    const next = killSounds[(index + dir + killSounds.length) % killSounds.length]
    save({ killSoundId: next.id })
    fetchNui('settings:preview', { id: next.id })
  }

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
      </section>

      <section className="panel">
        <div className="panel-head"><h3>{t('Gameplay')}</h3></div>
        <Option label={t('Hitmarker')} hint={t('Marca no centro do ecrã quando acertas num jogador; fica vermelha quando o abate é confirmado.')}>
          <Toggle value={settings.hitmarker} onChange={v => save({ hitmarker: v })} />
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
        <Option label={t('Som de kill')} hint={t('Toca quando o servidor confirma um abate teu.')}>
          <Toggle value={settings.killSound} onChange={v => save({ killSound: v })} />
        </Option>
        <Option label={t('Tipo de som')} hint={t('{0} de {1} · as setas mudam e tocam o som', index + 1, killSounds.length)}>
          <div className={`picker ${settings.killSound ? '' : 'disabled'}`}>
            <button className="picker-arrow" disabled={!settings.killSound} onClick={() => step(-1)} aria-label={t('Som anterior')}>‹</button>
            <button className="picker-value" onClick={() => fetchNui('settings:preview', { id: sound.id })} title={t('Ouvir')}>
              {t(sound.label)}
            </button>
            <button className="picker-arrow" disabled={!settings.killSound} onClick={() => step(1)} aria-label={t('Som seguinte')}>›</button>
          </div>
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
