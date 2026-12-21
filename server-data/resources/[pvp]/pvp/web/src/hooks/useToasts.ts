import { useCallback, useState } from 'react'

export type ToastType = 'info' | 'success' | 'error'
export interface Toast {
  id: number
  type: ToastType
  text: string
  leaving?: boolean
}

const VISIBLE = 4      // no máximo 4 ao mesmo tempo; a mais antiga sai a deslizar
export const LIFETIME = 4200  // ms no ecrã (também a duração da linha de tempo em Toasts.tsx)
const EXIT = 420     // ms da animação de saída (igual ao CSS de .toast-wrap.leaving)

let nextId = 0

export function useToasts() {
  const [toasts, setToasts] = useState<Toast[]>([])

  const dismiss = useCallback((id: number) => {
    setToasts(list => list.map(t => (t.id === id ? { ...t, leaving: true } : t)))
    setTimeout(() => setToasts(list => list.filter(t => t.id !== id)), EXIT)
  }, [])

  const push = useCallback((type: ToastType, text: string) => {
    const id = ++nextId
    setToasts(list => {
      // A mesma mensagem repetida não empilha: fica só a nova.
      const kept = list.filter(t => !(t.text === text && t.type === type && !t.leaving))
      const active = kept.filter(t => !t.leaving)
      const extra = active.length - (VISIBLE - 1)
      if (extra > 0) {
        const old = new Set(active.slice(0, extra).map(t => t.id))
        old.forEach(oid => setTimeout(() => setToasts(l => l.filter(t => t.id !== oid)), EXIT))
        return [...kept.map(t => (old.has(t.id) ? { ...t, leaving: true } : t)), { id, type, text }]
      }
      return [...kept, { id, type, text }]
    })
    setTimeout(() => dismiss(id), LIFETIME)
  }, [dismiss])

  return { toasts, push }
}
