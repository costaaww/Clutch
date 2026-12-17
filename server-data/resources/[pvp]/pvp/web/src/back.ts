import { useEffect } from 'react'

// Sub-vista aberta (pré-visualização, caixa aberta...): ESC e o "Voltar" do lobby fecham-na antes de mudar de aba.
let handler: (() => void) | null = null

/** Fecha a sub-vista aberta. Devolve false se não havia nenhuma. */
export function goBack() {
  if (!handler) return false
  handler()
  return true
}

/** Regista o "voltar" da sub-vista enquanto ela está aberta (null = nenhuma). */
export function useBack(fn: (() => void) | null) {
  useEffect(() => {
    if (!fn) return
    handler = fn
    return () => { if (handler === fn) handler = null }
  })
}