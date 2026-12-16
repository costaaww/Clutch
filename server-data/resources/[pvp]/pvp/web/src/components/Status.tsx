import { t } from '../i18n'
import type { PlayerStatus } from '../types'

const LABELS: Record<PlayerStatus, string> = {
  available: 'Disponível',
  searching: 'À procura de partida',
  in_match: 'Em partida',
}

export function Status({ status }: { status: PlayerStatus }) {
  return (
    <span className={`status status-${status}`}>
      <i />
      {t(LABELS[status] ?? status)}
    </span>
  )
}
