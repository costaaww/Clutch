import { useCallback, useState } from 'react'

export type ToastType = 'info' | 'success' | 'error'
export interface Toast {
  id: number
  type: ToastType
  text: string
}

let nextId = 0

export function useToasts() {
  const [toasts, setToasts] = useState<Toast[]>([])

  const push = useCallback((type: ToastType, text: string) => {
    const id = ++nextId
    setToasts(list => [...list.slice(-3), { id, type, text }])
    setTimeout(() => setToasts(list => list.filter(t => t.id !== id)), 4000)
  }, [])

  return { toasts, push }
}
