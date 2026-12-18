import { t } from '../i18n'

export type Warning = { text: string; key: number }

/** Aviso da staff a todos os jogadores (/aviso ou Admin > Aviso): faixa no topo, no lobby e em jogo. Clicar fecha. */
export function WarningBanner({ warning, onClose }: { warning: Warning | null; onClose: () => void }) {
  if (!warning) return null
  return (
    <div key={warning.key} className="warning-banner" role="alert" onClick={onClose}>
      <span className="warning-title">{t('Aviso')}</span>
      <p className="warning-text">{warning.text}</p>
    </div>
  )
}
