import { useEffect, useRef } from 'react'

declare global {
  interface Window {
    invokeNative?: unknown
    GetParentResourceName?: () => string
  }
}

/** true quando a NUI corre num browser normal (npm run dev) e não dentro do FiveM. */
export const isBrowser = !window.invokeNative

/** Chama um RegisterNUICallback do Lua. No browser devolve `mock`. */
export async function fetchNui<T = unknown>(event: string, data: unknown = {}, mock?: T): Promise<T> {
  if (isBrowser) return mock as T
  const resource = window.GetParentResourceName ? window.GetParentResourceName() : 'pvp'
  try {
    const res = await fetch(`https://${resource}/${event}`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json; charset=UTF-8' },
      body: JSON.stringify(data),
    })
    const text = await res.text()
    return (text ? JSON.parse(text) : undefined) as T
  } catch (err) {
    // Callback que não existe no Lua ou resposta inválida: quem chama recebe undefined em vez de uma exceção.
    console.error(`[pvp] NUI callback ${event} falhou:`, err)
    return undefined as T
  }
}

/** Ouve mensagens SendNUIMessage({ action, data }) enviadas pelo Lua. */
export function useNuiEvent<T>(action: string, handler: (data: T) => void) {
  const ref = useRef(handler)
  ref.current = handler

  useEffect(() => {
    const listener = (event: MessageEvent<{ action?: string; data: T }>) => {
      if (event.data?.action === action) ref.current(event.data.data)
    }
    window.addEventListener('message', listener)
    return () => window.removeEventListener('message', listener)
  }, [action])
}

/** Envia uma mensagem como se viesse do Lua (usado pelo modo browser). */
export function emitNui(action: string, data?: unknown) {
  window.postMessage({ action, data }, '*')
}
