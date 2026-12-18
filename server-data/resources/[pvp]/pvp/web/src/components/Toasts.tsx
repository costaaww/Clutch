import type { Toast } from '../hooks/useToasts'

// Cada notificação vai dentro de um invólucro que encolhe ao sair, para as outras deslizarem para o lugar dela.
export function Toasts({ toasts }: { toasts: Toast[] }) {
  return (
    <div className="toasts">
      {toasts.map(t => (
        <div key={t.id} className={`toast-wrap${t.leaving ? ' leaving' : ''}`}>
          <div className={`toast toast-${t.type}`}>
            <i className="toast-dot" />
            <span>{t.text}</span>
          </div>
        </div>
      ))}
    </div>
  )
}
