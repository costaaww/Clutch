import { Component, type ReactNode } from 'react'
import { t } from '../i18n'

/** Um erro numa página do lobby fica nessa página: mostra uma mensagem em vez de fazer desaparecer a NUI inteira. */
export class ErrorBoundary extends Component<{ children: ReactNode }, { error: Error | null }> {
  state = { error: null as Error | null }

  static getDerivedStateFromError(error: Error) {
    return { error }
  }

  componentDidCatch(error: Error) {
    console.error('[pvp] erro na NUI:', error)
  }

  render() {
    if (!this.state.error) return this.props.children
    return (
      <div className="center-page">
        <p className="muted">{t('Esta página teve um erro. Muda de aba e volta a abrir.')}</p>
        <button className="btn small" onClick={() => this.setState({ error: null })}>{t('Tentar de novo')}</button>
      </div>
    )
  }
}
