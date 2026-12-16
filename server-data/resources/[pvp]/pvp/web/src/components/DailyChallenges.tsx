import { t } from '../i18n'
import { useEffect, useState } from 'react'
import { fetchNui, isBrowser } from '../hooks/useNui'
import { mockRun } from '../mock'
import { timeLeft } from '../pages/ShopPage'
import type { Challenge, Result } from '../types'
import { CoinIcon } from './Icons'

type Data = Result & { daily: Challenge[]; endsIn: number }

/** Sugestões de desafios diários (canto superior direito do Jogar). Lido sem avisos: se falhar, não aparece. */
export function DailyChallenges() {
  const [data, setData] = useState<Data | null>(null)

  useEffect(() => {
    let alive = true
    fetchNui<Data>('challenges:get', {}, isBrowser ? (mockRun('challenges:get', {}) as Data) : undefined).then(res => {
      if (alive && res?.ok) setData({ ...res, daily: Array.isArray(res.daily) ? res.daily : [] }) // Lua envia {} para listas vazias
    })
    return () => { alive = false }
  }, [])

  if (!data || data.daily.length === 0) return null
  // Primeiro os que faltam fazer, mais perto de acabar primeiro.
  const list = [...data.daily].sort((a, b) => Number(a.completed) - Number(b.completed) || b.progress / b.goal - a.progress / a.goal)

  return (
    <section className="panel daily">
      <div className="panel-head">
        <h3>{t('Desafios diários')}</h3>
        <span className="muted small">{t('Renovam em {0}', timeLeft(data.endsIn))}</span>
      </div>
      {list.map(c => (
        <div key={c.id} className={`challenge ${c.completed ? 'done' : ''}`}>
          <div className="challenge-top">
            <span>{t(c.label)}</span>
            <span className="mono muted">{c.completed ? '✓' : `${c.progress} / ${c.goal}`}</span>
          </div>
          <div className="progress"><div style={{ width: `${Math.min(100, (c.progress / c.goal) * 100)}%` }} /></div>
          <div className="challenge-reward muted small"><CoinIcon size={12} /> {c.coins} · {c.xp} XP</div>
        </div>
      ))}
    </section>
  )
}
