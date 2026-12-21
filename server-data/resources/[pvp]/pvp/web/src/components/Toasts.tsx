import type { CSSProperties } from 'react'
import { LIFETIME, type Toast, type ToastType } from '../hooks/useToasts'

// Ícone pequeno de cada tipo (traço fino, dentro de um círculo com a cor do tipo).
const ICON: Record<ToastType, JSX.Element> = {
  success: <path d="M5 12.5l4.2 4.2L19 7" />,
  error: <><path d="M12 7v6" /><path d="M12 17h.01" /></>,
  info: <><path d="M12 11v6" /><path d="M12 7h.01" /></>,
}

// Cada notificação vai dentro de um invólucro que encolhe ao sair, para as outras deslizarem para o lugar dela.
// A linha fina em baixo mostra, sem pressa, quanto tempo falta até desaparecer.
export function Toasts({ toasts }: { toasts: Toast[] }) {
  return (
    <div className="toasts">
      {toasts.map(t => (
        <div key={t.id} className={`toast-wrap${t.leaving ? ' leaving' : ''}`}>
          <div className={`toast toast-${t.type}`} style={{ '--toast-life': `${LIFETIME}ms` } as CSSProperties}>
            <i className="toast-ic">
              <svg viewBox="0 0 24 24" width="12" height="12" fill="none" stroke="currentColor" strokeWidth="2.6" strokeLinecap="round" strokeLinejoin="round">
                {ICON[t.type]}
              </svg>
            </i>
            <span className="toast-text">{t.text}</span>
            <i className="toast-life" />
          </div>
        </div>
      ))}
    </div>
  )
}
