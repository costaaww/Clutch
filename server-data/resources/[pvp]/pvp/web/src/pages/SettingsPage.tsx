import { t } from '../i18n'
import { useEffect, useRef, useState, type CSSProperties, type ReactNode } from 'react'
import type { Result, Settings } from '../types'
import { keyFromCode, keyLabel, useBinds } from '../binds'
import { fetchNui, isBrowser } from '../hooks/useNui'
import { playTick, playToggle } from '../sfx'

interface Props {
  initial: Settings
  weathers: { id: string; label: string }[]
  hours: { id: number; label: string }[]
  languages: { id: string; label: string }[]
  keyOptions: Record<string, number>
  run: (event: string, data?: object) => Promise<Result>
  onSaved: (settings: Settings) => void
}

type Section = 'general' | 'match' | 'radio' | 'keys' | 'audio'

// Ícones de traço (24x24) de cada secção e de algumas opções.
const ic = (d: ReactNode, size = 18) => (
  <svg viewBox="0 0 24 24" width={size} height={size} fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">{d}</svg>
)
const ICONS: Record<Section, ReactNode> = {
  general: ic(<><circle cx="12" cy="12" r="3" /><path d="M19.4 15a1.7 1.7 0 0 0 .3 1.8l.1.1a2 2 0 1 1-2.8 2.8l-.1-.1a1.7 1.7 0 0 0-1.8-.3 1.7 1.7 0 0 0-1 1.5V21a2 2 0 1 1-4 0v-.1a1.7 1.7 0 0 0-1.1-1.5 1.7 1.7 0 0 0-1.8.3l-.1.1a2 2 0 1 1-2.8-2.8l.1-.1a1.7 1.7 0 0 0 .3-1.8 1.7 1.7 0 0 0-1.5-1H3a2 2 0 1 1 0-4h.1a1.7 1.7 0 0 0 1.5-1.1 1.7 1.7 0 0 0-.3-1.8l-.1-.1a2 2 0 1 1 2.8-2.8l.1.1a1.7 1.7 0 0 0 1.8.3H9a1.7 1.7 0 0 0 1-1.5V3a2 2 0 1 1 4 0v.1a1.7 1.7 0 0 0 1 1.5 1.7 1.7 0 0 0 1.8-.3l.1-.1a2 2 0 1 1 2.8 2.8l-.1.1a1.7 1.7 0 0 0-.3 1.8V9a1.7 1.7 0 0 0 1.5 1H21a2 2 0 1 1 0 4h-.1a1.7 1.7 0 0 0-1.5 1z" /></>),
  match: ic(<><circle cx="12" cy="12" r="8" /><path d="M12 2v4M12 18v4M2 12h4M18 12h4" /><circle cx="12" cy="12" r="1.5" /></>),
  radio: ic(<><path d="M4 10h16v10H4z" /><path d="M8 10l9-6" /><circle cx="9" cy="15" r="2" /><path d="M14 14h3M14 17h3" /></>),
  keys: ic(<><rect x="2" y="6" width="20" height="13" rx="2" /><path d="M6 10h.01M10 10h.01M14 10h.01M18 10h.01M7 15h10" /></>),
  audio: ic(<><path d="M11 5L6 9H3v6h3l5 4z" /><path d="M15.5 8.5a5 5 0 0 1 0 7M18.5 5.5a9 9 0 0 1 0 13" /></>),
}
const SECTIONS: { id: Section; label: string; hint: string; color: string }[] = [
  { id: 'general', label: 'Geral', hint: 'Idioma, amigos e desempenho', color: '255, 79, 94' },
  { id: 'match', label: 'Gameplay', hint: 'Hitmarker, clima e hora', color: '245, 185, 66' },
  { id: 'radio', label: 'Rádio', hint: 'Volume e bips da equipa', color: '61, 220, 151' },
  { id: 'keys', label: 'Teclas', hint: 'As tuas teclas de jogo', color: '140, 180, 255' },
  { id: 'audio', label: 'Áudio', hint: 'Som de kill', color: '200, 140, 255' },
]

/** Definições do jogador. Todas as opções têm efeito real; o servidor valida e guarda. */
export function SettingsPage({ initial, weathers, hours, languages, keyOptions, run, onSaved }: Props) {
  const [settings, setSettings] = useState(initial)
  const [section, setSection] = useState<Section>('general')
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
      playToggle(true)
      save({ keys })
    }
    window.addEventListener('keydown', onKey, true)
    return () => window.removeEventListener('keydown', onKey, true)
  }, [listening, binds, keyOptions])

  const [radioVolume, setRadioVolume] = useState<number | null>(null) // enquanto arrasta; grava ao largar
  const resetKeys = () => save({ keys: {} }) // o servidor repõe as teclas por defeito
  const volume = radioVolume ?? settings.radioVolume ?? 60
  const commitVolume = () => { if (radioVolume !== null) { save({ radioVolume }); setRadioVolume(null) } }

  const wIndex = Math.max(0, weathers.findIndex(w => w.id === settings.weather))
  const weather = weathers[wIndex]
  const stepWeather = (dir: number) => { playTick(); save({ weather: weathers[(wIndex + dir + weathers.length) % weathers.length].id }) }

  const hIndex = Math.max(0, hours.findIndex(h => h.id === settings.hour))
  const hour = hours[hIndex]
  const stepHour = (dir: number) => { playTick(); save({ hour: hours[(hIndex + dir + hours.length) % hours.length].id }) }

  const current = SECTIONS.find(s => s.id === section)!
  const visible = SECTIONS.filter(s => s.id !== 'keys' || binds.length > 0)

  return (
    <div className="center-page cfg" style={{ '--cfg-c': current.color } as CSSProperties}>
      <nav className="cfg-nav">
        <div className="cfg-nav-title">{t('Definições')}</div>
        {visible.map(s => (
          <button key={s.id} className={`cfg-nav-item ${section === s.id ? 'active' : ''}`} style={{ '--c': s.color } as CSSProperties}
            onMouseEnter={playTick} onClick={() => { setSection(s.id); setListening(null) }}>
            <span className="cfg-nav-ic">{ICONS[s.id]}</span>
            <span className="cfg-nav-text"><b>{t(s.label)}</b><small>{t(s.hint)}</small></span>
          </button>
        ))}
        <p className="cfg-nav-foot muted small">{t('Gravado automaticamente.')}</p>
      </nav>

      <section className="cfg-body" key={section}>
        <header className="cfg-head">
          <span className="cfg-head-ic">{ICONS[section]}</span>
          <div>
            <h2>{t(current.label)}</h2>
            <p className="muted small">{t(current.hint)}</p>
          </div>
          {section === 'keys' && <button className="btn small cfg-reset" onClick={resetKeys}>{t('Repor')}</button>}
        </header>

        {section === 'general' && (
          <>
            <Card icon={ic(<><circle cx="12" cy="12" r="9" /><path d="M3 12h18M12 3a14 14 0 0 1 0 18M12 3a14 14 0 0 0 0 18" /></>)}
              label={t('Idioma')} hint={t('Língua de todo o servidor: menus, HUD e mensagens.')}>
              <div className="cfg-langs">
                {languages.map(l => (
                  <button key={l.id} className={`cfg-lang ${settings.language === l.id ? 'active' : ''}`} onClick={() => { playToggle(true); save({ language: l.id }) }}>
                    <span className="cfg-lang-code">{l.id.toUpperCase()}</span>{l.label}
                  </button>
                ))}
              </div>
            </Card>
            <Card icon={ic(<><circle cx="9" cy="8" r="4" /><path d="M2 21a7 7 0 0 1 14 0M19 8v6M16 11h6" /></>)}
              label={t('Pedidos de amizade')} hint={t('Desliga para ninguém te poder enviar pedidos de amizade (útil para streamers).')}>
              <Switch value={settings.friendRequests} onChange={v => save({ friendRequests: v })} />
            </Card>
            <Card icon={ic(<><path d="M13 2L4 14h7l-1 8 9-12h-7z" /></>)} className={settings.boostFps ? 'cfg-boost on' : 'cfg-boost'}
              label={t('Boost FPS')} hint={t('Menos sombras, luzes, detalhe ao longe e efeitos de ecrã. Mais FPS, imagem mais simples.')}>
              <Switch value={settings.boostFps} onChange={v => save({ boostFps: v })} />
            </Card>
          </>
        )}

        {section === 'match' && (
          <>
            {(weathers.length > 0 || hours.length > 0) && (
              <div className="cfg-scene-card">
                <LiveSky weather={weather?.id ?? 'CLEAR'} hour={hour?.id ?? 12} label={`${weather ? t(weather.label) : ''} · ${hour ? `${String(hour.id).padStart(2, '0')}:00` : ''}`} />
                <div className="cfg-scene-controls">
                  {weathers.length > 0 && (
                    <Stepper label={t('Clima')} value={t(weather.label)} onPrev={() => stepWeather(-1)} onNext={() => stepWeather(1)}
                      prevLabel={t('Clima anterior')} nextLabel={t('Clima seguinte')} />
                  )}
                  {hours.length > 0 && (
                    <Stepper label={t('Hora do dia')} value={`${t(hour.label)} · ${String(hour.id).padStart(2, '0')}:00`} onPrev={() => stepHour(-1)} onNext={() => stepHour(1)}
                      prevLabel={t('Hora anterior')} nextLabel={t('Hora seguinte')} />
                  )}
                  <p className="muted small">{t('Clima e hora das partidas. Só mudam no teu ecrã.')}</p>
                </div>
              </div>
            )}
            <Card icon={ic(<><circle cx="12" cy="12" r="7" /><path d="M12 2v4M12 18v4M2 12h4M18 12h4" /></>)}
              label={t('Hitmarker')} hint={t('Mostra o dano que fazes a flutuar onde acertas: vermelho na vida, azul no colete.')}
              extra={settings.hitmarker ? <span className="cfg-hit-demo" aria-hidden><i>27</i><i className="armor">14</i></span> : null}>
              <Switch value={settings.hitmarker ?? true} onChange={v => save({ hitmarker: v })} />
            </Card>
            <Card icon={ic(<><path d="M5 7V5a1 1 0 0 1 1-1h12a1 1 0 0 1 1 1v2M12 4v16M9 20h6" /></>)}
              label={t('Nome de quem matas')} hint={t('Mostra "KILLED" e o nome por baixo da mira quando matas alguém, em todos os modos.')}>
              <Switch value={settings.killName ?? true} onChange={v => save({ killName: v })} />
            </Card>
          </>
        )}

        {section === 'radio' && (
          <>
            <div className="cfg-card cfg-volume">
              <div className="cfg-volume-top">
                <span className={`cfg-speaker lvl-${volume === 0 ? 0 : volume < 34 ? 1 : volume < 67 ? 2 : 3}`}>
                  {ic(<><path d="M11 5L6 9H3v6h3l5 4z" /><path className="w1" d="M15 9.5a3.5 3.5 0 0 1 0 5" /><path className="w2" d="M17.5 7a7 7 0 0 1 0 10" /><path className="w3" d="M20 4.5a10.5 10.5 0 0 1 0 15" /></>, 30)}
                </span>
                <div>
                  <div className="cfg-label">{t('Volume do rádio')}</div>
                  <div className="muted small">{t('Volume das vozes dos colegas de equipa no rádio.')}</div>
                </div>
                <b className="cfg-volume-num mono">{volume}<small>%</small></b>
              </div>
              <input className="cfg-range" type="range" min={0} max={100} step={5} value={volume} style={{ '--v': `${volume}%` } as CSSProperties}
                onChange={e => setRadioVolume(Number(e.target.value))} onPointerUp={commitVolume} onKeyUp={commitVolume} />
            </div>
            <Card icon={ic(<><path d="M2 12h3l2-5 3 10 3-12 3 9 2-2h4" /></>)}
              label={t('Bips do rádio')} hint={t('Som curto quando alguém começa e acaba de falar no rádio.')}>
              <Switch value={settings.radioClicks ?? true} onChange={v => save({ radioClicks: v })} />
            </Card>
          </>
        )}

        {section === 'keys' && binds.length > 0 && (
          <>
            <p className="muted small cfg-keys-hint">{t('Clica numa ação e carrega na tecla nova. Esc cancela. Se a tecla já estiver usada, as duas trocam.')}</p>
            {keyError && <p className="small bind-error">{keyError}</p>}
            <div className="cfg-keys">
              {binds.map(b => (
                <button key={b.id} className={`cfg-key ${listening === b.id ? 'listening' : ''}`}
                  onClick={() => { playTick(); setKeyError(''); setListening(listening === b.id ? null : b.id) }}>
                  <span>{t(b.label)}</span>
                  <kbd className="cfg-keycap">{listening === b.id ? t('Carrega numa tecla…') : keyLabel(b.key)}</kbd>
                </button>
              ))}
            </div>
          </>
        )}

        {section === 'audio' && (
          <Card icon={ic(<><path d="M9 18V5l12-2v13" /><circle cx="6" cy="18" r="3" /><circle cx="18" cy="16" r="3" /></>)}
            label={t('Som de kill')} hint={t('Toca quando o servidor confirma um abate teu. Escolhe o som no Inventário → Outros.')}
            extra={<button className="btn ghost small cfg-listen" onClick={() => fetchNui('settings:preview', { id: settings.killSoundId })}>▶ {t('Ouvir')}</button>}>
            <Switch value={settings.killSound} onChange={v => save({ killSound: v })} />
          </Card>
        )}
      </section>
    </div>
  )
}

function Card({ icon, label, hint, extra, className = '', children }: { icon: ReactNode; label: string; hint?: string; extra?: ReactNode; className?: string; children: ReactNode }) {
  return (
    <div className={`cfg-card ${className}`}>
      <span className="cfg-card-ic">{icon}</span>
      <div className="cfg-card-text">
        <div className="cfg-label">{label}</div>
        {hint && <div className="muted small">{hint}</div>}
      </div>
      {extra}
      {children}
    </div>
  )
}

/** Interruptor com bolinha que salta; som curto a subir (liga) ou a descer (desliga). */
function Switch({ value, onChange }: { value: boolean; onChange: (v: boolean) => void }) {
  return (
    <button className={`cfg-switch ${value ? 'on' : ''}`} role="switch" aria-checked={value}
      onClick={() => { playToggle(!value); onChange(!value) }}>
      <span className="cfg-switch-label">{value ? t('Ligado') : t('Desligado')}</span>
      <i className="cfg-switch-knob" />
    </button>
  )
}

function Stepper({ label, value, onPrev, onNext, prevLabel, nextLabel }: { label: string; value: string; onPrev: () => void; onNext: () => void; prevLabel: string; nextLabel: string }) {
  return (
    <div className="cfg-stepper">
      <span className="cfg-stepper-label">{label}</span>
      <div className="cfg-stepper-row">
        <button onClick={onPrev} aria-label={prevLabel}>‹</button>
        <b key={value}>{value}</b>
        <button onClick={onNext} aria-label={nextLabel}>›</button>
      </div>
    </div>
  )
}

/**
 * Pré-visualização AO VIVO do clima e da hora das partidas: o fundo da NUI abre um recorte do tamanho desta moldura
 * (classe sky-view no body + variáveis --sky-*) e o jogo mostra por ele a cidade com o clima e a hora escolhidos,
 * aplicados com os mesmos natives das partidas (client/settings.lua, callback settings:sky). Ao sair repõe o lobby.
 */
function LiveSky({ weather, hour, label }: { weather: string; hour: number; label: string }) {
  const frame = useRef<HTMLDivElement>(null)

  useEffect(() => {
    const body = document.body
    body.classList.add('sky-view')
    const place = () => {
      const r = frame.current?.getBoundingClientRect()
      if (!r) return
      body.style.setProperty('--sky-x', `${r.left}px`)
      body.style.setProperty('--sky-y', `${r.top}px`)
      body.style.setProperty('--sky-w', `${r.width}px`)
      body.style.setProperty('--sky-h', `${r.height}px`)
    }
    // A secção entra a deslizar: acompanha a moldura durante a animação e depois em cada mudança de tamanho.
    let raf = 0
    const until = performance.now() + 700
    const follow = () => { place(); if (performance.now() < until) raf = requestAnimationFrame(follow) }
    follow()
    const ro = new ResizeObserver(place)
    if (frame.current) ro.observe(frame.current)
    window.addEventListener('resize', place)
    return () => {
      cancelAnimationFrame(raf)
      ro.disconnect()
      window.removeEventListener('resize', place)
      body.classList.remove('sky-view')
      ;['--sky-x', '--sky-y', '--sky-w', '--sky-h'].forEach(v => body.style.removeProperty(v))
      fetchNui('settings:sky', {})
    }
  }, [])

  useEffect(() => { fetchNui('settings:sky', { weather, hour }) }, [weather, hour])

  return (
    <div className="cfg-live" ref={frame}>
      <span className="cfg-live-badge"><i />{t('Ao vivo')}</span>
      <span className="cfg-live-label">{label}</span>
      {isBrowser && <span className="cfg-live-note">{t('A imagem do jogo aparece aqui dentro do FiveM.')}</span>}
    </div>
  )
}
