import { useState } from 'react'
import { t } from '../i18n'
import { useNow } from '../hooks/useNow'
import { useNuiEvent } from '../hooks/useNui'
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

export function FfaHud({ party, modes, match, fill, smartAfter }: Props) {
  const now = useNow(true, 250)
  // Morte: o client manda logo (tempo de respawn e causa); o servidor completa com o nome de quem matou.
  const [death, setDeath] = useState<Death | null>(null)
  const [kill, setKill] = useState<Kill | null>(null)
  const [edge, setEdge] = useState(false)
  useNuiEvent<Partial<Death>>('ffa:dead', d => setDeath(prev => ({
    cause: d.cause ?? prev?.cause ?? 'other', killer: d.killer ?? prev?.killer, headshot: d.headshot ?? prev?.headshot,
    respawn: d.respawn ?? prev?.respawn ?? 3, at: prev?.at ?? Date.now(),
  })))
  useNuiEvent('ffa:alive', () => setDeath(null))
  useNuiEvent<{ victim: string; headshot?: boolean }>('ffa:kill', k => setKill({ victim: k.victim, headshot: k.headshot, at: Date.now() }))
  useNuiEvent<boolean>('ffa:edge', on => setEdge(on === true))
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

  return (
    <>
    <div className="ffa-hud">
      <div className={`ffa-pill ${prompt ? 'found' : ''}`}>
        <span className="ffa-tag">FFA</span>
        <span className="searching-pulse" />
        <span className="ffa-status">{status}</span>
        {mode && <span className="ffa-mode">{mode.label}</span>}
        <span className="mono ffa-time">{clock(elapsed)}</span>
      </div>

      {prompt && !prompt.meAccepted && (
        <div className="ffa-prompt">
          <div className="ffa-prompt-title">
            {alt ? <>{t('Partida alternativa')} <b>{alt.mine}v{alt.theirs}</b></> : <>{t('Partida encontrada')} <b>{mode?.label ?? prompt.mode}</b></>}
            <span className="mono">{prompt.accepted ?? 0}/{prompt.total ?? 0}</span>
          </div>
          {alt?.split && <div className="ffa-prompt-warn">{t('O teu grupo fica separado nesta partida.')}</div>}
          <div className="ffa-keys">
            <span><kbd>F1</kbd>{t('Aceitar')}</span>
            <span><kbd>F2</kbd>{alt ? t('Continuar à procura') : t('Recusar')}</span>
            {alt && <span><kbd>F3</kbd>{t('Cancelar procura')}</span>}
          </div>
          <div className="ffa-bar" style={{ width: `${(left / total) * 100}%` }} />
        </div>
      )}

      {!prompt && fill && (
        <div className="ffa-prompt">
          <div className="ffa-prompt-title">
            {fill.missing === 1 ? t('Falta 1 jogador num {0}. Queres entrar?', fill.label) : t('Faltam {0} jogadores num {1}. Queres entrar?', fill.missing, fill.label)}
          </div>
          <div className="ffa-keys">
            <span><kbd>F1</kbd>{t('Entrar')}</span>
            <span><kbd>F2</kbd>{t('Continuar no {0}', fill.from)}</span>
          </div>
          <div className="ffa-bar" style={{ width: `${(left / total) * 100}%` }} />
        </div>
      )}

      {!prompt && !fill && <div className="ffa-hint"><kbd>TAB</kbd>{t('armas')} · <kbd>F3</kbd>{t('cancelar procura')}</div>}

      {showKill && !death && (
        <div className="ffa-kill" key={showKill.at}>
          {t('Mataste')} <b>{showKill.victim}</b>{showKill.headshot && <span className="ffa-hs">{t('Headshot')}</span>}
        </div>
      )}

      {edge && !death && <div className="ffa-edge">{t('Estás a sair da zona. Volta para trás ou morres.')}</div>}

    </div>
      {death && (
        <div className="ffa-death">
          <div className="ffa-death-title">
            {death.cause === 'zone' ? t('Saíste da zona') : death.killer ? <>{t('Morreste para')} <b>{death.killer}</b></> : t('Morreste')}
            {death.headshot && <span className="ffa-hs">{t('Headshot')}</span>}
          </div>
          <div className="ffa-death-timer">
            {respawnLeft > 0 ? t('Renasces em {0} s', respawnLeft) : t('A renascer…')}
          </div>
          <div className="ffa-death-bar"><span style={{ width: `${Math.min(100, ((now - death.at) / (death.respawn * 1000)) * 100)}%` }} /></div>
        </div>
      )}
    </>
  )
}
