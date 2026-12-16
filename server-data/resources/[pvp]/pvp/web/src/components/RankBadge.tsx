import { useId } from 'react'
import { t } from '../i18n'
import type { Rank, RankDef } from '../types'

// Emblema vetorial de rank: cada tier tem a sua forma e ornamentos; a divisão aparece como divisas brancas.
// Não depende de imagens externas.
const SHIELD = 'M24 4 L39 9.5 V23 C39 33 32.5 39.5 24 44 C15.5 39.5 9 33 9 23 V9.5 Z'
const HEX = 'M24 3.5 L41 13 V35 L24 44.5 L7 35 V13 Z'
const GEM = 'M15 6 H33 L43 18 L24 44 L5 18 Z'
const OCT = 'M17 4 H31 L42 15 V30 L31 43 H17 L6 30 V15 Z'
const STAR = 'M24 3 L29.5 16 L43.5 17 L32.8 26.2 L36.2 40 L24 32.6 L11.8 40 L15.2 26.2 L4.5 17 L18.5 16 Z'

interface Tier { body: string; facets?: string; wings?: number; crown?: boolean; laurel?: boolean }

const TIERS: Record<string, Tier> = {
  bronze: { body: SHIELD },
  silver: { body: SHIELD, facets: 'M24 4 V44' },
  gold: { body: SHIELD, facets: 'M24 4 V44', wings: 1 },
  platinum: { body: HEX, facets: 'M24 3.5 V44.5 M7 13 L24 22 L41 13', wings: 2 },
  diamond: { body: GEM, facets: 'M5 18 H43 M15 6 L19 18 L24 6 L29 18 L33 6 M19 18 L24 44 L29 18', wings: 2 },
  emerald: { body: OCT, facets: 'M17 4 L20 12 H28 L31 4 M20 12 L13 22 L24 43 L35 22 L28 12', laurel: true },
  master: { body: STAR, crown: true, laurel: true },
}

// Asa esquerda (o lado direito é o espelho).
const WING = ['M9 12 L2 9.5 L4 17 L1 20.5 L7 24 L9 21 Z', 'M9 11 L0.5 7 L2.5 15 L0 18.5 L3 22 L1.5 26 L9 27 Z']
const LAUREL = 'M10 40 C4 35 3 27 6 20 M7 33 C4 32 3 30 3 27 M6 27 C3.5 25.5 3 23 3.5 21 M8 37.5 C5 37.5 3.5 36 2.5 34'

export function RankBadge({ rank, size = 40 }: { rank: Rank | RankDef; size?: number }) {
  const uid = useId().replace(/:/g, '')
  const tier = TIERS[rank.id] ?? TIERS.bronze
  const division = 'division' in rank ? rank.division ?? 0 : 0
  const c = rank.color
  const mirror = 'translate(48 0) scale(-1 1)'

  return (
    <svg className="rank-badge" width={size} height={size} viewBox="0 0 48 48" aria-label={t(rank.name)}>
      <defs>
        <linearGradient id={`f${uid}`} x1="0" y1="0" x2="0" y2="1">
          <stop offset="0" stopColor={c} />
          <stop offset=".55" stopColor={c} stopOpacity=".7" />
          <stop offset="1" stopColor={c} stopOpacity=".25" />
        </linearGradient>
        <linearGradient id={`h${uid}`} x1="0" y1="0" x2="0" y2="1">
          <stop offset="0" stopColor="#fff" stopOpacity=".45" />
          <stop offset=".5" stopColor="#fff" stopOpacity="0" />
        </linearGradient>
        <clipPath id={`c${uid}`}><path d={tier.body} /></clipPath>
      </defs>

      {tier.laurel && (
        <g fill="none" stroke={c} strokeWidth="1.4" strokeLinecap="round" opacity=".85">
          <path d={LAUREL} /><path d={LAUREL} transform={mirror} />
        </g>
      )}
      {tier.wings && (
        <g fill={c} fillOpacity=".55" stroke={c} strokeWidth=".8" strokeLinejoin="round">
          <path d={WING[tier.wings - 1]} /><path d={WING[tier.wings - 1]} transform={mirror} />
        </g>
      )}

      {/* Corpo: base escura + cor em degradê + brilho no topo + facetas */}
      <path d={tier.body} fill="#0b0d11" />
      <path d={tier.body} fill={`url(#f${uid})`} />
      <g clipPath={`url(#c${uid})`}>
        <rect x="0" y="0" width="48" height="48" fill={`url(#h${uid})`} />
        {tier.facets && <path d={tier.facets} fill="none" stroke="#fff" strokeOpacity=".22" strokeWidth=".9" />}
      </g>
      <path d={tier.body} fill="none" stroke={c} strokeWidth="1.6" strokeLinejoin="round" />
      <path d={tier.body} fill="none" stroke="#fff" strokeOpacity=".35" strokeWidth=".6" strokeLinejoin="round"
        transform="translate(24 24) scale(.82) translate(-24 -24)" />

      {tier.crown && (
        <path d="M15 9 L18 2.5 L21 6.5 L24 1 L27 6.5 L30 2.5 L33 9 Z" fill="#fff" stroke={c} strokeWidth=".8" strokeLinejoin="round" transform="translate(0 -1)" />
      )}

      {/* Divisões: divisas brancas empilhadas; o Mestre leva uma gema */}
      {rank.id === 'master'
        ? <path d="M24 19 L28 24 L24 30 L20 24 Z" fill="#fff" />
        : Array.from({ length: division }, (_, i) => (
          <path key={i} d={`M18 ${31 - i * 5.5} L24 ${26.5 - i * 5.5} L30 ${31 - i * 5.5}`}
            stroke="#fff" strokeWidth="2.6" fill="none" strokeLinecap="round" strokeLinejoin="round"
            style={{ filter: 'drop-shadow(0 1px 1px rgba(0,0,0,.6))' }} />
        ))}
    </svg>
  )
}

export function rankLabel(rank: Rank) {
  return rank.divisionLabel ? `${t(rank.name)} ${rank.divisionLabel}` : t(rank.name)
}
