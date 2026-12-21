import { useId } from 'react'
import { t } from '../i18n'
import type { Rank, RankDef } from '../types'

// Emblemas de rank (SVG próprio, sem imagens): metal com gradientes e brilho, uma paleta por rank e uma forma que
// cresce de rank para rank: escudo (Bronze) → escudo com asas pequenas (Prata) → escudo alado com estrela e louros
// (Ouro) → brasão hexagonal com asas (Platina) → diamante lapidado com asas (Diamante) → esmeralda com louros e asas
// (Esmeralda) → medalhão coroado com asas grandes e raios (Mestre).

interface Palette { hi: string; base: string; lo: string; deep: string }
const PALETTES: Record<string, Palette> = {
  bronze: { hi: '#ffd2a8', base: '#c9824f', lo: '#7a4524', deep: '#2a160c' },
  silver: { hi: '#ffffff', base: '#b9c6d3', lo: '#647384', deep: '#161c23' },
  gold: { hi: '#fff3c2', base: '#f2c14e', lo: '#a26f17', deep: '#2b1e07' },
  platinum: { hi: '#dcfffb', base: '#4fd1c5', lo: '#1c7880', deep: '#082427' },
  diamond: { hi: '#e6eaff', base: '#7b8cff', lo: '#3640b0', deep: '#10143a' },
  emerald: { hi: '#d1ffe5', base: '#3ddc84', lo: '#117142', deep: '#062417' },
  master: { hi: '#f8deff', base: '#d56bff', lo: '#7426a3', deep: '#200a2e' },
}

// Formas (viewBox 64x64, centro 32,32).
const SHIELD = 'M32 8 L50 14 V30 C50 42 42 50 32 56 C22 50 14 42 14 30 V14 Z'
const SHIELD_IN = 'M32 13 L45.5 17.4 V30 C45.5 39.3 39.6 45.8 32 50.4 C24.4 45.8 18.5 39.3 18.5 30 V17.4 Z'
const HEX = 'M32 6 L52 17.5 V40.5 L32 52 L12 40.5 V17.5 Z'
const HEX_IN = 'M32 11.5 L47.2 20.3 V37.7 L32 46.5 L16.8 37.7 V20.3 Z'
const GEM = 'M20 12 H44 L54 25 L32 55 L10 25 Z'
const OCT = 'M24 8 H40 L52 20 V40 L40 52 H24 L12 40 V20 Z'
const OCT_IN = 'M26.5 14 H37.5 L46 22.5 V37.5 L37.5 46 H26.5 L18 37.5 V22.5 Z'
const OCT_TABLE = 'M28.8 20.5 H35.2 L39.5 24.8 V35.2 L35.2 39.5 H28.8 L24.5 35.2 V24.8 Z'
const MEDAL_STAR = 'M32 8 L36 18 L46.5 13.5 L42 24 L56 28 L42 32 L46.5 42.5 L36 38 L32 48 L28 38 L17.5 42.5 L22 32 L8 28 L22 24 L17.5 13.5 L28 18 Z'

const star = (cx: number, cy: number, r: number, inner = 0.45, points = 5) => {
  const pts: string[] = []
  for (let i = 0; i < points * 2; i++) {
    const a = -Math.PI / 2 + (i * Math.PI) / points
    const rr = i % 2 ? r * inner : r
    pts.push(`${(cx + Math.cos(a) * rr).toFixed(2)} ${(cy + Math.sin(a) * rr).toFixed(2)}`)
  }
  return `M${pts.join(' L')} Z`
}
const SPARKLE = 'M32 19 L34.6 29.4 L45 32 L34.6 34.6 L32 45 L29.4 34.6 L19 32 L29.4 29.4 Z'

// Penas da asa esquerda (a direita é o espelho), de cima para baixo.
const FEATHERS = [
  'M16 19 C10 17 5 13.5 1.5 9 C3 16.5 8 22 15 25 Z',
  'M15 25 C9 24.5 4 22 0.5 18.5 C2.5 26 8 30.5 15 31.5 Z',
  'M15 31.5 C10 32 5.5 31 2.5 29 C5 35.5 10 38.5 16 38.5 Z',
  'M16.5 38 C12.5 39.5 9 39.5 6 38.5 C9 43.5 13 45.5 18 44.5 Z',
]
const MIRROR = 'translate(64 0) scale(-1 1)'

/** Folhas de louro ao longo de um arco (lado esquerdo; o direito é o espelho). */
function laurel(r: number, from: number, to: number, n: number) {
  const leaves: { x: number; y: number; rot: number }[] = []
  for (let i = 0; i < n; i++) {
    const a = ((from + ((to - from) * i) / (n - 1)) * Math.PI) / 180
    leaves.push({ x: 32 + Math.cos(a) * r, y: 32 + Math.sin(a) * r, rot: (a * 180) / Math.PI - 90 })
  }
  const p0 = { x: 32 + Math.cos((from * Math.PI) / 180) * r, y: 32 + Math.sin((from * Math.PI) / 180) * r }
  const p1 = { x: 32 + Math.cos((to * Math.PI) / 180) * r, y: 32 + Math.sin((to * Math.PI) / 180) * r }
  // Arco do ramo (de baixo para cima, sentido do relógio no ecrã).
  const stem = `M${p0.x.toFixed(2)} ${p0.y.toFixed(2)} A${r} ${r} 0 0 1 ${p1.x.toFixed(2)} ${p1.y.toFixed(2)}`
  return { leaves, stem }
}
/** Folha pontiaguda (ao longo do eixo x, a partir da origem). */
const LEAF = 'M0 0 C1.6 -2 4.6 -2.2 6.6 -0.4 C4.6 1.4 1.8 1.6 0 0 Z'
const LAUREL_GOLD = laurel(25, 115, 195, 5)
const LAUREL_EMERALD = laurel(27, 108, 200, 6)

export function RankBadge({ rank, size = 40 }: { rank: Rank | RankDef; size?: number }) {
  const uid = useId().replace(/:/g, '')
  const id = PALETTES[rank.id] ? rank.id : 'bronze'
  const p = PALETTES[id]
  const metal = `m${uid}`, inner = `i${uid}`, glow = `g${uid}`, shine = `s${uid}`, sym = `y${uid}`, clip = `c${uid}`

  const wings = (count: number, scale = 1) => (
    <g fill={`url(#${metal})`} stroke={p.lo} strokeWidth="0.6" strokeLinejoin="round">
      {[false, true].map(m => (
        <g key={String(m)} transform={`${m ? MIRROR : ''} translate(${16 * (1 - scale)} ${32 * (1 - scale)}) scale(${scale})`}>
          {FEATHERS.slice(0, count).map((d, i) => <path key={i} d={d} opacity={1 - i * 0.12} />)}
        </g>
      ))}
    </g>
  )
  const leaves = ({ leaves: list, stem }: ReturnType<typeof laurel>) => (
    <g>
      {[false, true].map(m => (
        <g key={String(m)} transform={m ? MIRROR : undefined}>
          <path d={stem} fill="none" stroke={p.lo} strokeWidth="1" strokeLinecap="round" />
          {list.map((l, i) => (
            <g key={i} transform={`translate(${l.x.toFixed(2)} ${l.y.toFixed(2)}) rotate(${l.rot.toFixed(1)})`}>
              <path d={LEAF} transform="rotate(-38)" fill={`url(#${metal})`} stroke={p.lo} strokeWidth="0.35" />
              <path d={LEAF} transform="rotate(38) scale(1 -1)" fill={`url(#${metal})`} stroke={p.lo} strokeWidth="0.35" opacity=".85" />
            </g>
          ))}
        </g>
      ))}
    </g>
  )
  /** Corpo metálico com bisel, interior escuro com brilho da cor e reflexo diagonal. */
  const body = (outer: string, innerPath?: string) => (
    <>
      <path d={outer} fill={`url(#${metal})`} stroke={p.lo} strokeWidth="0.8" strokeLinejoin="round" />
      {innerPath && <path d={innerPath} fill={`url(#${inner})`} stroke={p.hi} strokeOpacity=".55" strokeWidth="0.7" strokeLinejoin="round" />}
      <clipPath id={clip}><path d={outer} /></clipPath>
      <path d="M0 0 H40 L8 64 H0 Z" fill={`url(#${shine})`} clipPath={`url(#${clip})`} />
    </>
  )

  let art: React.ReactNode
  switch (id) {
    case 'bronze':
      art = <>
        {body(SHIELD, SHIELD_IN)}
        <path d="M23.5 36 L32 28.5 L40.5 36" fill="none" stroke={`url(#${sym})`} strokeWidth="4.2" strokeLinecap="round" strokeLinejoin="round" />
        <circle cx="32" cy="20.5" r="1.6" fill={p.hi} opacity=".8" />
      </>
      break
    case 'silver':
      art = <>
        {wings(2, 0.85)}
        {body(SHIELD, SHIELD_IN)}
        <path d="M23.5 31 L32 24 L40.5 31 M23.5 39.5 L32 32.5 L40.5 39.5" fill="none" stroke={`url(#${sym})`} strokeWidth="3.6" strokeLinecap="round" strokeLinejoin="round" />
      </>
      break
    case 'gold':
      art = <>
        {leaves(LAUREL_GOLD)}
        {wings(3)}
        {body(SHIELD, SHIELD_IN)}
        <path d={star(32, 31.5, 9.5)} fill={`url(#${sym})`} stroke={p.lo} strokeWidth="0.6" strokeLinejoin="round" />
      </>
      break
    case 'platinum':
      art = <>
        {wings(3, 1.05)}
        {body(HEX, HEX_IN)}
        <path d={SPARKLE} fill={`url(#${sym})`} stroke={p.lo} strokeWidth="0.6" strokeLinejoin="round" />
        <circle cx="32" cy="32" r="13" fill="none" stroke={p.hi} strokeOpacity=".35" strokeWidth="0.8" />
      </>
      break
    case 'diamond':
      art = <>
        {wings(4)}
        <path d={GEM} fill={`url(#${metal})`} stroke={p.lo} strokeWidth="0.8" strokeLinejoin="round" />
        {/* Facetas: claras à esquerda/em cima, escuras à direita/em baixo. */}
        <path d="M10 25 L20 12 L26 25 Z" fill={p.hi} opacity=".55" />
        <path d="M26 25 L32 12 L38 25 Z" fill={p.hi} opacity=".8" />
        <path d="M38 25 L44 12 L54 25 Z" fill={p.base} opacity=".7" />
        <path d="M10 25 H26 L32 55 Z" fill={p.base} opacity=".55" />
        <path d="M26 25 H38 L32 55 Z" fill={p.hi} opacity=".35" />
        <path d="M38 25 H54 L32 55 Z" fill={p.deep} opacity=".55" />
        <path d="M10 25 H54 M20 12 L26 25 L32 12 L38 25 L44 12 M26 25 L32 55 L38 25" fill="none" stroke={p.hi} strokeOpacity=".7" strokeWidth="0.7" strokeLinejoin="round" />
        <path d={GEM} fill="none" stroke={p.hi} strokeOpacity=".5" strokeWidth="0.6" strokeLinejoin="round" />
        <path d="M24 17 l1.2 2.8 2.8 1.2 -2.8 1.2 -1.2 2.8 -1.2 -2.8 -2.8 -1.2 2.8 -1.2 Z" fill="#fff" />
      </>
      break
    case 'emerald':
      art = <>
        {leaves(LAUREL_EMERALD)}
        {wings(3, 0.95)}
        {body(OCT, OCT_IN)}
        <path d={OCT_TABLE} fill={`url(#${sym})`} stroke={p.hi} strokeOpacity=".8" strokeWidth="0.6" strokeLinejoin="round" />
        <path d="M26.5 14 L28.8 20.5 M37.5 14 L35.2 20.5 M46 22.5 L39.5 24.8 M46 37.5 L39.5 35.2 M37.5 46 L35.2 39.5 M26.5 46 L28.8 39.5 M18 37.5 L24.5 35.2 M18 22.5 L24.5 24.8"
          stroke={p.hi} strokeOpacity=".5" strokeWidth="0.6" />
        <path d="M29.5 23 l0.9 2 2 0.9 -2 0.9 -0.9 2 -0.9 -2 -2 -0.9 2 -0.9 Z" fill="#fff" />
      </>
      break
    default: // master
      art = <>
        {/* Fitas por baixo do medalhão. */}
        <path d="M24 40 L19 57 L24.5 54 L27 58.5 L30 44 Z M40 40 L45 57 L39.5 54 L37 58.5 L34 44 Z" fill={`url(#${metal})`} stroke={p.lo} strokeWidth="0.6" strokeLinejoin="round" />
        {wings(4, 1.1)}
        <path d={MEDAL_STAR} fill={`url(#${metal})`} stroke={p.lo} strokeWidth="0.7" strokeLinejoin="round" transform="translate(0 4)" />
        <circle cx="32" cy="32" r="12.5" fill={`url(#${metal})`} stroke={p.lo} strokeWidth="0.8" />
        <circle cx="32" cy="32" r="10" fill={`url(#${inner})`} stroke={p.hi} strokeOpacity=".6" strokeWidth="0.7" />
        <path d={star(32, 32.5, 6.8)} fill={`url(#${sym})`} />
        {/* Coroa. */}
        <path d="M21.5 17 L23 7 L27.5 12 L32 4 L36.5 12 L41 7 L42.5 17 Z" fill={`url(#${metal})`} stroke={p.lo} strokeWidth="0.7" strokeLinejoin="round" />
        <rect x="21.5" y="16.2" width="21" height="2.6" rx="1" fill={p.lo} />
        <circle cx="32" cy="4.2" r="1.5" fill={p.hi} /><circle cx="23" cy="7.2" r="1.1" fill={p.hi} /><circle cx="41" cy="7.2" r="1.1" fill={p.hi} />
        <circle cx="32" cy="13.5" r="1.4" fill="#fff" opacity=".9" />
      </>
  }

  return (
    <svg className="rank-badge" width={size} height={size} viewBox="0 0 64 64" aria-label={t(rank.name)}>
      <defs>
        <linearGradient id={metal} x1="0.1" y1="0" x2="0.9" y2="1">
          <stop offset="0" stopColor={p.hi} />
          <stop offset=".45" stopColor={p.base} />
          <stop offset="1" stopColor={p.lo} />
        </linearGradient>
        <radialGradient id={inner} cx=".5" cy=".38" r=".7">
          <stop offset="0" stopColor={p.lo} />
          <stop offset=".75" stopColor={p.deep} />
        </radialGradient>
        <radialGradient id={glow} cx=".5" cy=".5" r=".5">
          <stop offset="0" stopColor={p.base} stopOpacity=".45" />
          <stop offset="1" stopColor={p.base} stopOpacity="0" />
        </radialGradient>
        <linearGradient id={shine} x1="0" y1="0" x2="1" y2="0">
          <stop offset="0" stopColor="#fff" stopOpacity=".32" />
          <stop offset="1" stopColor="#fff" stopOpacity="0" />
        </linearGradient>
        <linearGradient id={sym} x1="0" y1="0" x2="0" y2="1">
          <stop offset="0" stopColor="#fff" />
          <stop offset=".35" stopColor={p.hi} />
          <stop offset="1" stopColor={p.base} />
        </linearGradient>
      </defs>
      <circle cx="32" cy="33" r="31" fill={`url(#${glow})`} />
      {art}
    </svg>
  )
}

/** Nome do rank (sem divisões). */
export function rankLabel(rank: Rank | RankDef) {
  return t(rank.name)
}
