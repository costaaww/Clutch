import { useId } from 'react'
import { t } from '../i18n'
import type { Rank, RankDef } from '../types'

// Emblemas de rank (SVG, sem imagens nem emoji): traço limpo na cor do tier, interior escuro com um véu da cor
// e um símbolo ao centro. A moldura evolui de tier para tier (escudo → escudo com asas → hexágono → gema →
// octógono com louros → estrela coroada). A divisão (I, II, III) são três traços por baixo: acesos até à atual.
const SHIELD = 'M24 3 L39 8 V21 C39 30 33 36 24 40 C15 36 9 30 9 21 V8 Z'
const NOTCHED = 'M9 8 L18 5 L24 8.5 L30 5 L39 8 V21 C39 30 33 36 24 40 C15 36 9 30 9 21 Z'
const HEX = 'M24 2.5 L40 11.5 V29.5 L24 38.5 L8 29.5 V11.5 Z'
const GEM = 'M14 5 H34 L42 15 L24 39 L6 15 Z'
const OCT = 'M17 3 H31 L41 13 V27 L31 38 H17 L7 27 V13 Z'
const STAR = 'M24 2 L29.2 13.6 L42 14.8 L32.4 23.4 L35.2 36.5 L24 29.8 L12.8 36.5 L15.6 23.4 L6 14.8 L18.8 13.6 Z'

// Símbolos ao centro (desenhados a cheio ou a traço, na cor do tier).
const CHEVRON = 'M17 23 L24 17 L31 23'
const CHEVRON2 = 'M17 19 L24 13 L31 19 M17 27 L24 21 L31 27'
const SMALL_STAR = 'M24 11 L26.6 17 L33 17.5 L28.1 21.7 L29.7 28 L24 24.6 L18.3 28 L19.9 21.7 L15 17.5 L21.4 17 Z'
const DIAMOND = 'M24 11 L31 19.5 L24 30 L17 19.5 Z'
const GEM_FACETS = 'M6 15 H42 M14 5 L19 15 L24 5 L29 15 L34 5 M19 15 L24 39 L29 15'

interface Tier { body: string; symbol?: { d: string; stroke?: boolean }; facets?: string; wings?: 1 | 2; laurel?: boolean; crown?: boolean }

const TIERS: Record<string, Tier> = {
  bronze: { body: SHIELD, symbol: { d: CHEVRON, stroke: true } },
  silver: { body: NOTCHED, symbol: { d: CHEVRON2, stroke: true } },
  gold: { body: SHIELD, symbol: { d: SMALL_STAR }, wings: 1 },
  platinum: { body: HEX, symbol: { d: SMALL_STAR }, wings: 2 },
  diamond: { body: GEM, facets: GEM_FACETS },
  emerald: { body: OCT, symbol: { d: DIAMOND }, laurel: true },
  master: { body: STAR, laurel: true, crown: true },
}

// Asa esquerda (a direita é o espelho) e louro esquerdo.
const WINGS = { 1: 'M9.5 11 L3 9 L5 15 L2.5 18 L9.5 21 Z', 2: 'M8.5 12 L1 9 L3 15.5 L0.5 19 L3 22 L1.5 26 L8.5 26 Z' }
const LAUREL = 'M9.5 37 C4 32.5 3 25 5.5 18 M6.8 30.5 C4.2 29.8 3 27.8 3 25.2 M5.6 24.5 C3.4 23.2 3 21 3.4 19 M8 34.5 C5.4 34.6 3.9 33.3 3 31.5'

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
          <stop offset="0" stopColor={c} stopOpacity=".42" />
          <stop offset="1" stopColor={c} stopOpacity=".08" />
        </linearGradient>
      </defs>

      {tier.laurel && (
        <g fill="none" stroke={c} strokeWidth="1.5" strokeLinecap="round" opacity=".8">
          <path d={LAUREL} /><path d={LAUREL} transform={mirror} />
        </g>
      )}
      {tier.wings && (
        <g fill={c} fillOpacity=".35" stroke={c} strokeWidth="1" strokeLinejoin="round">
          <path d={WINGS[tier.wings]} /><path d={WINGS[tier.wings]} transform={mirror} />
        </g>
      )}

      <path d={tier.body} fill="#0d1015" />
      <path d={tier.body} fill={`url(#f${uid})`} />
      {tier.facets && <path d={tier.facets} fill="none" stroke={c} strokeOpacity=".55" strokeWidth="1" strokeLinejoin="round" />}
      <path d={tier.body} fill="none" stroke={c} strokeWidth="2" strokeLinejoin="round" />

      {tier.symbol && (tier.symbol.stroke
        ? <path d={tier.symbol.d} fill="none" stroke={c} strokeWidth="3" strokeLinecap="round" strokeLinejoin="round" />
        : <path d={tier.symbol.d} fill={c} />)}
      {tier.crown && <>
        <path d="M17.5 23.5 L19 15.5 L22 19 L24 13.5 L26 19 L29 15.5 L30.5 23.5 Z" fill={c} stroke={c} strokeWidth="1" strokeLinejoin="round" />
        <path d="M17.5 26 H30.5" stroke={c} strokeWidth="1.8" strokeLinecap="round" />
      </>}

      {/* Divisões: três traços por baixo, acesos até à divisão atual. */}
      {division > 0 && [0, 1, 2].map(i => (
        <rect key={i} x={14 + i * 7.5} y="43.5" width="5" height="2.6" rx="1.3" fill={i < division ? c : '#ffffff'} fillOpacity={i < division ? 1 : 0.14} />
      ))}
    </svg>
  )
}

export function rankLabel(rank: Rank) {
  return rank.divisionLabel ? `${t(rank.name)} ${rank.divisionLabel}` : t(rank.name)
}
