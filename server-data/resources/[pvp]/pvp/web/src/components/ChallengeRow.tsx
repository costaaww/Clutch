import { t } from '../i18n'
import { useEffect, useRef, useState, type CSSProperties } from 'react'
import type { Challenge, Result } from '../types'
import { LockIcon } from './Icons'
import { CrateArt } from '../pages/ShopPage'
import { playClaim, playDeny, playTick } from '../sfx'

const CLAIM_FX = 1150 // ms da animação de resgate antes de recarregar a lista (o desafio muda de lugar)
const SPARKS = 10

/** Um desafio: progresso, recompensa e, quando concluído, o botão Resgatar (o servidor valida e paga).
 *  Quando o servidor confirma o resgate: som (sfx.ts), brilho na linha, faíscas e o "+XP" a subir. */
export function ChallengeRow({ c, run, onClaimed }: { c: Challenge; run: (event: string, data?: object) => Promise<Result>; onClaimed: () => void }) {
  const [busy, setBusy] = useState(false)
  const [fx, setFx] = useState(false)
  const timers = useRef<number[]>([])
  useEffect(() => () => timers.current.forEach(clearTimeout), [])
  const claim = async () => {
    setBusy(true)
    const res = await run('challenges:claim', { id: c.id })
    setBusy(false)
    if (!res.ok) { playDeny(); return }
    playClaim()
    setFx(true)
    timers.current.push(window.setTimeout(onClaimed, CLAIM_FX), window.setTimeout(() => setFx(false), CLAIM_FX + 600))
  }
  const ready = c.completed && !c.claimed && !c.locked
  return (
    <div className={`challenge ${c.claimed ? 'done' : ''} ${ready ? 'ready' : ''} ${c.locked ? 'locked' : ''} ${fx ? 'claiming' : ''}`}>
      {fx && (
        <span className="claim-fx" aria-hidden>
          {Array.from({ length: SPARKS }, (_, i) => <i key={i} style={{ '--a': `${(360 / SPARKS) * i}deg` } as CSSProperties} />)}
          <b className="claim-float">+{c.xp} XP</b>
        </span>
      )}
      <div className="challenge-top">
        <span>{c.premium && <span className="tag accent challenge-premium">{t('Premium')}</span>}{t(c.label)}</span>
        <span className="mono muted">{c.claimed || fx ? '✓' : `${Math.min(c.progress, c.goal)} / ${c.goal}`}</span>
      </div>
      <div className="progress"><div style={{ width: `${Math.min(100, (c.progress / c.goal) * 100)}%` }} /></div>
      <div className="challenge-bottom">
        <div className="challenge-reward muted small">{c.xp} XP{c.crate && <> · {c.crateId && <span className="challenge-crate"><CrateArt id={c.crateId} /></span>}{t(c.crate)}</>}</div>
        {c.locked && <span className="muted small"><LockIcon size={12} /> {t('Só com o passe premium')}</span>}
        {fx && <span className="claim-done">✓ {t('Resgatado')}</span>}
        {ready && !fx && <button className="btn small primary claim-btn" disabled={busy} onMouseEnter={playTick} onClick={claim}>{t('Resgatar')}</button>}
      </div>
    </div>
  )
}
