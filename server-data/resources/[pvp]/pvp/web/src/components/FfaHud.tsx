import { useEffect, useState } from 'react'
import { t } from '../i18n'
import { useNow } from '../hooks/useNow'
import { fetchNui, useNuiEvent } from '../hooks/useNui'
import { weaponImage } from './BuyMenu'
import type { FillRequest, Match, Mode, Party } from '../types'

interface Props {
  party: Party | null
  modes: Mode[]
  match: Match | null
  fill: FillRequest | null
  /** Segundos até ao matchmaking inteligente (Config.Matchmaking.Alternatives.After). */
  smartAfter: number
}

const clock = (ms: number) => {
  const s = Math.max(0, Math.floor(ms / 1000))
  return `${Math.floor(s / 60)}:${String(s % 60).padStart(2, '0')}`
}

/** FFA da espera: indicador pequeno no topo (estado e tempo da procura) e as propostas por teclas (F1/F2/F3). */
interface Death { cause: 'player' | 'zone' | 'other'; killer?: string; headshot?: boolean; respawn: number; at: number }
interface Kill { victim: string; headshot?: boolean; at: number }
interface FfaWeapon { id: string; label: string; category: 'pistol' | 'primary' }
interface Picker { weapons: FfaWeapon[]; current: string }

const PICK_GROUPS: { category: FfaWeapon['category']; label: string }[] = [
  { category: 'primary', label: 'Principais' },
  { category: 'pistol', label: 'Pistolas' },
]

/** Escolha de arma do FFA (TAB, em vez da roda do GTA). Clicar ou carregar no número escolhe; Esc ou TAB fecham.
 *  A arma escolhida fica guardada e é a que se recebe a cada spawn. */
function FfaWeaponPicker({ picker }: { picker: Picker }) {
  const ordered = PICK_GROUPS.flatMap(g => picker.weapons.filter(w => w.category === g.category))
  const pick = (id: string) => fetchNui('ffa:weapon', { id })
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape' || e.key === 'Tab') { e.preventDefault(); fetchNui('ffa:weaponsClose'); return }
      const n = Number(e.key)
      if (Number.isInteger(n) && n >= 1 && n <= ordered.length) pick(ordered[n - 1].id)
    }
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  }, [picker])
  return (
    <div className="buy-menu buy-v2 ffa-picker" onMouseDown={e => { if (e.target === e.currentTarget) fetchNui('ffa:weaponsClose') }}>
      <div className="buy-panel">
        <div className="buy-watermark" aria-hidden="true"><img src="./logo.webp" alt="" draggable={false} /></div>
        <div className="buy-head">
          <h2>{t('Escolhe a arma')}</h2>
          <span className="muted small">{t('Recebes esta arma em cada spawn')} · {t('{0} ou Esc para fechar', 'TAB')}</span>
        </div>
        {PICK_GROUPS.map(group => {
          const list = picker.weapons.filter(w => w.category === group.category)
          if (!list.length) return null
          return (
            <section key={group.category}>
              <h4>{t(group.label)}</h4>
              <div className="buy-grid">
                {list.map(w => {
                  const n = ordered.indexOf(w) + 1
                  const selected = w.id === picker.current
                  return (
                    <button key={w.id} className={`buy-card ${selected ? 'selected' : ''}`} onClick={() => pick(w.id)}
                      style={{ animationDelay: `${60 + n * 25}ms` }}>
                      <span className="buy-art" style={{ backgroundImage: `url(${weaponImage(w.id)})` }} aria-hidden />
                      <div className="buy-label">{t(w.label)}</div>
                      <div className="buy-price mono">{selected ? t('Equipada') : n <= 9 ? <kbd>{n}</kbd> : null}</div>
                    </button>
                  )
                })}
              </div>
            </section>
          )
        })}
      </div>
    </div>
  )
}

export function FfaHud({ party, modes, match, fill, smartAfter }: Props) {
  const now = useNow(true, 250)
  // Morte: o client manda logo (tempo de respawn e causa); o servidor completa com o nome de quem matou.
  const [death, setDeath] = useState<Death | null>(null)
  const [kill, setKill] = useState<Kill | null>(null)
  const [edge, setEdge] = useState(false)
  // Abates e mortes desta espera no FFA (só para mostrar; não contam para nada) e abates seguidos sem morrer.
  const [stats, setStats] = useState({ kills: 0, deaths: 0 })
  const [streak, setStreak] = useState(0)
  useNuiEvent<Partial<Death>>('ffa:dead', d => {
    // A morte chega duas vezes: primeiro do client (traz o tempo de respawn), depois do servidor (quem matou). Conta a 1.ª.
    if (d.respawn !== undefined) { setStats(st => ({ ...st, deaths: st.deaths + 1 })); setStreak(0) }
  })
  useNuiEvent<Partial<Death>>('ffa:dead', d => setDeath(prev => ({
    cause: d.cause ?? prev?.cause ?? 'other', killer: d.killer ?? prev?.killer, headshot: d.headshot ?? prev?.headshot,
    respawn: d.respawn ?? prev?.respawn ?? 3, at: prev?.at ?? Date.now(),
  })))
  useNuiEvent('ffa:alive', () => setDeath(null))
  useNuiEvent<{ victim: string; headshot?: boolean; update?: boolean }>('ffa:kill', k => {
    // update: o aviso já apareceu no momento do abate; o servidor só confirma o nome e o headshot.
    if (k.update) { setKill(prev => prev && { ...prev, victim: k.victim || prev.victim, headshot: prev.headshot || k.headshot }); return }
    setKill({ victim: k.victim, headshot: k.headshot, at: Date.now() })
    setStats(st => ({ ...st, kills: st.kills + 1 }))
    setStreak(n => n + 1)
  })
  useNuiEvent<boolean>('ffa:edge', on => setEdge(on === true))
  const [picker, setPicker] = useState<Picker | null>(null)
  useNuiEvent<Picker>('ffa:weapons', d => setPicker(d && Array.isArray(d.weapons) ? d : null))
  useNuiEvent('ffa:weaponsClose', () => setPicker(null))
  const showKill = kill && now - kill.at < 3500 ? kill : null
  const respawnLeft = death ? Math.max(0, Math.ceil((death.at + death.respawn * 1000 - now) / 1000)) : 0
  const queue = party?.queue
  const mode = modes.find(m => m.id === queue?.mode)
  const elapsed = queue ? now - queue.startedAt : 0
  const smart = queue?.alt && elapsed >= smartAfter * 1000
  const prompt = match && match.phase === 'accept' ? match : null
  const alt = prompt?.alt

  let status = t('À procura de partida')
  if (prompt) status = prompt.meAccepted ? t('À espera dos outros jogadores…') : alt ? t('Partida alternativa') : t('Partida encontrada')
  else if (smart) status = t('A procurar combinações em todos os lobbies')

  const left = prompt ? Math.max(0, prompt.deadline - now) : fill ? Math.max(0, fill.expiresAt - now) : 0
  const total = prompt ? (prompt.acceptTime ?? 12) * 1000 : fill ? fill.expiresIn * 1000 : 1

  const ring = death ? Math.min(1, (now - death.at) / (death.respawn * 1000)) : 0
  const C = 2 * Math.PI * 34 // perímetro do anel da contagem

  return (
    <>
    <div className="ffa-hud ffa-v2">
      <div className={`ffa-pill ${prompt ? 'found' : ''}`}>
        <span className="ffa-tag">FFA</span>
        <span className="ffa-status"><span className="searching-pulse" />{status}</span>
        {mode && <span className="ffa-mode">{mode.label}</span>}
        <span className="mono ffa-time">{clock(elapsed)}</span>
        <span className="ffa-score" title={t('Abates e mortes nesta espera')}>
          <span className="k"><b className="mono">{stats.kills}</b>{t('abates')}</span>
          <span className="d"><b className="mono">{stats.deaths}</b>{t('mortes')}</span>
        </span>
      </div>

      {prompt && !prompt.meAccepted && (
        <div className="ffa-prompt">
          <div className="ffa-prompt-kicker">{alt ? t('Partida alternativa') : t('Partida encontrada')}</div>
          <div className="ffa-prompt-title">
            <b>{alt ? `${alt.mine}v${alt.theirs}` : mode?.label ?? prompt.mode}</b>
            <span className="mono">{t('{0}/{1} aceitaram', prompt.accepted ?? 0, prompt.total ?? 0)}</span>
          </div>
          {alt?.split && <div className="ffa-prompt-warn">{t('O teu grupo fica separado nesta partida.')}</div>}
          <div className="ffa-keys">
            <span className="go"><kbd>F1</kbd>{t('Aceitar')}</span>
            <span><kbd>F2</kbd>{alt ? t('Continuar à procura') : t('Recusar')}</span>
            {alt && <span><kbd>F3</kbd>{t('Cancelar procura')}</span>}
          </div>
          <div className="ffa-bar"><span style={{ width: `${(left / total) * 100}%` }} /></div>
        </div>
      )}

      {!prompt && fill && (
        <div className="ffa-prompt">
          <div className="ffa-prompt-kicker">{t('Lugar livre')}</div>
          <div className="ffa-prompt-title small">
            {fill.missing === 1 ? t('Falta 1 jogador num {0}. Queres entrar?', fill.label) : t('Faltam {0} jogadores num {1}. Queres entrar?', fill.missing, fill.label)}
          </div>
          <div className="ffa-keys">
            <span className="go"><kbd>F1</kbd>{t('Entrar')}</span>
            <span><kbd>F2</kbd>{t('Continuar no {0}', fill.from)}</span>
          </div>
          <div className="ffa-bar"><span style={{ width: `${(left / total) * 100}%` }} /></div>
        </div>
      )}

      {!prompt && !fill && (
        <div className="ffa-hint">
          <span><kbd>TAB</kbd>{t('escolher arma')}</span>
          <span><kbd>F3</kbd>{t('cancelar procura')}</span>
        </div>
      )}
    </div>

    {/* Confirmação do abate no meio do ecrã (também por cima do ecrã de morte: quem morre logo a seguir a matar
        continua a ver o "Mataste X"). */}
    {showKill && (
      <div className={`ffa-kill ${showKill.headshot ? 'hs' : ''}`} key={showKill.at}>
        <svg className="ffa-kill-mark" viewBox="0 0 64 64" aria-hidden>
          <circle cx="32" cy="32" r="20" />
          <path d="M32 4v14M32 46v14M4 32h14M46 32h14" />
          <circle className="dot" cx="32" cy="32" r="3.5" />
        </svg>
        <div className="ffa-kill-text">
          <span className="ffa-kill-label">{t('Mataste')}{showKill.headshot && <span className="ffa-hs">{t('Headshot')}</span>}</span>
          <b>{showKill.victim}</b>
          {streak > 1 && <span className="ffa-streak">{t('{0} seguidos', streak)}</span>}
        </div>
      </div>
    )}

    {edge && !death && (
      <>
        <div className="ffa-edge-vignette" />
        <div className="ffa-edge">
          <svg viewBox="0 0 24 24" aria-hidden><path d="M12 3 2 20h20zM12 10v4M12 17v.5" /></svg>
          {t('Estás a sair da zona. Volta para trás ou morres.')}
        </div>
      </>
    )}

      {death && (
        <>
        <div className="ffa-death-vignette" />
        <div className="ffa-death">
          <div className="ffa-death-ring">
            <svg viewBox="0 0 80 80" aria-hidden>
              <circle className="bg" cx="40" cy="40" r="34" />
              <circle className="fg" cx="40" cy="40" r="34" style={{ strokeDasharray: C, strokeDashoffset: C * (1 - ring) }} />
            </svg>
            <span className="mono">{respawnLeft > 0 ? respawnLeft : '…'}</span>
          </div>
          <div className="ffa-death-info">
            <span className="ffa-death-kicker">
              {death.cause === 'zone' ? t('Saíste da zona') : t('Eliminado')}
              {death.headshot && <span className="ffa-hs">{t('Headshot')}</span>}
            </span>
            <div className="ffa-death-title">
              {death.cause === 'zone' ? t('A barreira apanhou-te') : death.killer ? <>{t('Morreste para')} <b>{death.killer}</b></> : t('Morreste')}
            </div>
            <div className="ffa-death-timer">
              {respawnLeft > 0 ? t('Renasces em {0} s', respawnLeft) : t('A renascer…')}
            </div>
          </div>
        </div>
        </>
      )}
      {picker && <FfaWeaponPicker picker={picker} />}
    </>
  )
}
