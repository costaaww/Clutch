import { useState } from 'react'
import { useNuiEvent } from '../hooks/useNui'

/**
 * "KILLED nome" por baixo da mira ao matar alguém, em todos os modos (FFA, partidas e Ruína).
 * O client (PVP.KillName, client/killx.lua) só o manda com a opção ligada nas Definições.
 */
export function KillName() {
  const [kill, setKill] = useState<{ victim: string; at: number } | null>(null)
  useNuiEvent<{ victim: string; update?: boolean }>('killname', k => {
    // update: o aviso já apareceu no momento do abate; o servidor só acerta o nome.
    if (k.update) setKill(prev => prev && { ...prev, victim: k.victim || prev.victim })
    else setKill({ victim: k.victim, at: Date.now() })
  })
  if (!kill) return null
  return <div className="kill-name" key={kill.at}><b>KILLED</b> {kill.victim}</div>
}
