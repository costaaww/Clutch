import { t } from '../i18n'
import type { Nameplate, Party } from '../types'
import { CrownIcon } from './Icons'

interface Props {
  plates: Nameplate[]
  party: Party
  selfId: number
  focused: number | null
  onFocus: (id: number | null) => void
}

/** Nomes por cima dos PEDs 3D. As posições (0-1) vêm do Lua (GetScreenCoordFromWorldCoord). */
export function Nameplates({ plates, party, selfId, focused, onFocus }: Props) {
  return (
    <>
      {plates.map(p => {
        const member = party.members.find(m => m.id === p.id)
        if (!member) return null
        return (
          <button
            key={p.id}
            className={`nameplate ${p.id === selfId ? 'self' : ''}`}
            style={{ left: `${p.x * 100}%`, top: `${p.y * 100}%` }}
            onClick={() => onFocus(p.id)}
            title={t('Ver personagem')}
          >
            {member.isLeader && <span className="leader"><CrownIcon size={11} /></span>}
            <span>{member.name}</span>
            <i style={{ background: member.rank.color }} />
          </button>
        )
      })}
      {focused !== null && (
        <button className="btn ghost focus-back" onClick={() => onFocus(null)}>{t('Voltar ao grupo')}</button>
      )}
    </>
  )
}
