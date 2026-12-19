import { useState, type ReactElement } from 'react'

// Ícones dos itens da Ruína. As armas usam as imagens do jogo (public/weapons/gta); o resto são desenhos nossos em SVG.

interface IconItem { id: string; kind: string; icon?: string; vclass?: string; label?: string }

const PATHS: Record<string, ReactElement> = {
  ammo: (
    <>
      <path d="M9 40V23a4.5 4.5 0 0 1 9 0v17z" />
      <path d="M19.5 40V19a4.5 4.5 0 0 1 9 0v21z" />
      <path d="M30 40V23a4.5 4.5 0 0 1 9 0v17z" />
      <path d="M9 34h9M19.5 34h9M30 34h9" />
    </>
  ),
  bandage: (
    <>
      <rect x="7" y="16" width="34" height="16" rx="8" transform="rotate(-35 24 24)" />
      <path d="M20.5 24h7M24 20.5v7" />
    </>
  ),
  medkit: (
    <>
      <rect x="7" y="15" width="34" height="24" rx="3" />
      <path d="M18 15v-5h12v5" />
      <path d="M24 21v12M18 27h12" />
    </>
  ),
  armour: (
    <>
      <path d="M16 7l-7 4.5V38l15 4 15-4V11.5L32 7l-4 6h-8z" />
      <path d="M24 13v29M14 24h6M28 24h6" />
    </>
  ),
  bike: (
    <>
      <circle cx="11" cy="32" r="7" />
      <circle cx="37" cy="32" r="7" />
      <path d="M11 32l8-12h9l9 12M19 20l-3-5h-5M28 20l3-6h6" />
    </>
  ),
  car: (
    <>
      <path d="M4 32v-7l6-2 5-8h17l6 8 6 2v7" />
      <path d="M19 32h10M4 32h3M41 32h3M14 23h21" />
      <circle cx="13" cy="32" r="4.5" />
      <circle cx="35" cy="32" r="4.5" />
    </>
  ),
  heli: (
    <>
      <path d="M5 11h38M24 11v6" />
      <path d="M13 17h17a8 8 0 0 1 0 16H18a6 6 0 0 1-6-6v-4z" />
      <path d="M38 25h6M44 21v8M17 33v5M31 33v5M12 38h24" />
    </>
  ),
  scrap: (
    <>
      <path d="M24 6l15 9v18l-15 9-15-9V15z" />
      <circle cx="24" cy="24" r="6" />
    </>
  ),
  cables: (
    <>
      <ellipse cx="22" cy="24" rx="15" ry="12" />
      <ellipse cx="22" cy="24" rx="8.5" ry="6.5" />
      <path d="M37 24c5 0 6 7 2 11" />
    </>
  ),
  electronics: (
    <>
      <rect x="14" y="14" width="20" height="20" rx="2" />
      <rect x="20" y="20" width="8" height="8" />
      <path d="M18 8v6M24 8v6M30 8v6M18 34v6M24 34v6M30 34v6M8 18h6M8 24h6M8 30h6M34 18h6M34 24h6M34 30h6" />
    </>
  ),
  jewels: (
    <>
      <path d="M12 10h24l8 10-20 20L4 20z" />
      <path d="M4 20h40M18 10l-4 10 10 20 10-20-4-10" />
    </>
  ),
  gold: (
    <>
      <path d="M5 37l6-15h26l6 15z" />
      <path d="M14 22l3-9h14l3 9" />
      <path d="M17 30h14" />
    </>
  ),
  weapon: (
    <>
      <path d="M6 20h30l4-4h3v8H31l-3 3h-6l-2 9h-7l2-9H6z" />
    </>
  ),
  unknown: <circle cx="24" cy="24" r="12" />,
}

function shape(item: IconItem): string {
  if (item.kind === 'vehicle') return item.vclass === 'heli' ? 'heli' : item.vclass === 'bike' ? 'bike' : 'car'
  if (item.kind === 'heal') return item.id === 'medkit' ? 'medkit' : 'bandage'
  if (item.kind === 'armour') return 'armour'
  if (item.kind === 'ammo') return 'ammo'
  if (item.kind === 'junk') return PATHS[item.id] ? item.id : 'scrap'
  if (item.kind === 'weapon') return 'weapon'
  return 'unknown'
}

export function ItemIcon({ item, size = 'md' }: { item: IconItem; size?: 'sm' | 'md' | 'lg' }) {
  const [broken, setBroken] = useState(false)
  if (item.kind === 'weapon' && item.icon && !broken) {
    return <img className={`ri-icon ri-${size} img`} src={`./weapons/gta/${item.icon}.webp`} alt="" draggable={false} onError={() => setBroken(true)} />
  }
  return (
    <svg className={`ri-icon ri-${size} svg k-${item.kind}`} viewBox="0 0 48 48" fill="none" stroke="currentColor" strokeWidth={2.4} strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
      {PATHS[shape(item)]}
    </svg>
  )
}
