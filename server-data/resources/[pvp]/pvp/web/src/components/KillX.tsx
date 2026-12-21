import { useState } from 'react'
import { useNuiEvent } from '../hooks/useNui'

/**
 * X vermelho na mira no instante do abate (pedido do Antonio, 21/12). O GTA só mostra o dele quando a morte acontece
 * no jogo de quem dispara; nas mortes do antitank (a vítima é que se mata no jogo dela) chegava tarde ou não chegava.
 * O client (client/killx.lua) prevê o abate no tiro e manda 'killx' logo.
 */
export function KillX() {
  const [key, setKey] = useState(0)
  useNuiEvent<unknown>('killx', () => setKey(k => k + 1))
  if (!key) return null
  return (
    <div className="killx" key={key} aria-hidden>
      <i /><i /><i /><i />
    </div>
  )
}
