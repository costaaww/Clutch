import { t } from '../i18n'
import { useEffect, useState } from 'react'
import { fetchNui, isBrowser } from '../hooks/useNui'
import { mockRun } from '../mock'
import { timeLeft } from '../pages/ShopPage'
import type { Challenge, Result } from '../types'
import { ChallengeRow } from './ChallengeRow'

type Data = Result & { daily: Challenge[]; endsIn: number }

/** Sugestões de desafios diários (canto superior direito do Jogar). Lido sem avisos: se falhar, não aparece. */
export function DailyChallenges({ run }: { run: (event: string, data?: object) => Promise<Result> }) {
  const [data, setData] = useState<Data | null>(null)
  const [version, setVersion] = useState(0) // recarrega depois de resgatar

  useEffect(() => {
    let alive = true
    fetchNui<Data>('challenges:get', {}, isBrowser ? (mockRun('challenges:get', {}) as Data) : undefined).then(res => {
      if (alive && res?.ok) setData({ ...res, daily: Array.isArray(res.daily) ? res.daily : [] }) // Lua envia {} para listas vazias
    })
    return () => { alive = false }
  }, [version])

  if (!data || data.daily.length === 0) return null
  // Primeiro os prontos a resgatar, depois os que faltam (mais perto de acabar primeiro), no fim os já resgatados.
  const rank = (c: Challenge) => (c.claimed ? 2 : c.completed && !c.locked ? 0 : 1)
  const list = [...data.daily].sort((a, b) => rank(a) - rank(b) || b.progress / b.goal - a.progress / a.goal)

  return (
    <section className="panel daily">
      <div className="panel-head">
        <h3>{t('Desafios diários')}</h3>
        <span className="muted small">{t('Renovam em {0}', timeLeft(data.endsIn))}</span>
      </div>
      {list.map(c => <ChallengeRow key={c.id} c={c} run={run} onClaimed={() => setVersion(v => v + 1)} />)}

    </section>
  )
}
