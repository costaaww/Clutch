import { t } from '../i18n'
import { useState } from 'react'
import type { Challenge, Result } from '../types'
import { LockIcon } from './Icons'
import { CrateArt } from '../pages/ShopPage'

/** Um desafio: progresso, recompensa e, quando concluído, o botão Resgatar (o servidor valida e paga). */
export function ChallengeRow({ c, run, onClaimed }: { c: Challenge; run: (event: string, data?: object) => Promise<Result>; onClaimed: () => void }) {
  const [busy, setBusy] = useState(false)
  const claim = async () => {
    setBusy(true)
    const res = await run('challenges:claim', { id: c.id })
    setBusy(false)
    if (res.ok) onClaimed()
  }
  const ready = c.completed && !c.claimed && !c.locked
  return (
    <div className={`challenge ${c.claimed ? 'done' : ''} ${ready ? 'ready' : ''} ${c.locked ? 'locked' : ''}`}>
      <div className="challenge-top">
        <span>{c.premium && <span className="tag accent challenge-premium">{t('Premium')}</span>}{t(c.label)}</span>
        <span className="mono muted">{c.claimed ? '✓' : `${Math.min(c.progress, c.goal)} / ${c.goal}`}</span>
      </div>
      <div className="progress"><div style={{ width: `${Math.min(100, (c.progress / c.goal) * 100)}%` }} /></div>
      <div className="challenge-bottom">
        <div className="challenge-reward muted small">{c.xp} XP{c.crate && <> · {c.crateId && <span className="challenge-crate"><CrateArt id={c.crateId} /></span>}{t(c.crate)}</>}</div>
        {c.locked && <span className="muted small"><LockIcon size={12} /> {t('Só com o passe premium')}</span>}
        {ready && <button className="btn small primary" disabled={busy} onClick={claim}>{t('Resgatar')}</button>}
      </div>
    </div>
  )
}