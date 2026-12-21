import { useId } from 'react'
import type { ReactNode } from 'react'

type P = { size?: number }

const svg = (size: number, children: ReactNode) => (
  <svg width={size} height={size} viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth={2} strokeLinecap="round" strokeLinejoin="round">
    {children}
  </svg>
)

export const CrownIcon = ({ size = 14 }: P) => (
  <svg width={size} height={size} viewBox="0 0 24 24" fill="currentColor">
    <path d="M3 7l4.5 4L12 4l4.5 7L21 7l-2 12H5L3 7z" />
  </svg>
)

/** Coin do servidor: moeda cinzenta, vermelha e preta com o emblema da logo (C aberto + mira). Igual a web/public/coin.svg. */
export const CoinIcon = ({ size = 16 }: P) => {
  const id = 'coin' + useId().replace(/:/g, '') // ':' do useId parte o url(#...) em alguns browsers
  return (
    <svg width={size} height={size} viewBox="0 0 64 64">
      <defs>
        <linearGradient id={`${id}g`} x1="0" y1="0" x2="1" y2="1">
          <stop offset="0" stopColor="#4a4e57" />
          <stop offset=".5" stopColor="#24272d" />
          <stop offset="1" stopColor="#0c0d10" />
        </linearGradient>
      </defs>
      <circle cx="32" cy="32" r="30" fill="#8a8f99" />
      <circle cx="32" cy="32" r="27" fill={`url(#${id}g)`} />
      <circle cx="32" cy="32" r="22.5" fill="none" stroke="#ff4f5e" strokeWidth="1.5" opacity=".7" />
      <g transform="translate(32 32) scale(.62) translate(-32 -32)">
        <path d="M48.85 17.86 A22 22 0 1 0 48.85 46.14" fill="none" stroke="#c9ccd2" strokeWidth="8" strokeLinecap="round" />
        <path d="M62 32 H44" stroke="#ff4f5e" strokeWidth="5" />
        <path d="M32 24 L40 32 L32 40 L24 32 Z" fill="#ff4f5e" />
      </g>
    </svg>
  )
}

export const UserPlusIcon = ({ size = 16 }: P) =>
  svg(size, <><circle cx="9" cy="8" r="4" /><path d="M2 21c0-3.9 3.1-7 7-7s7 3.1 7 7" /><path d="M19 8v6M16 11h6" /></>)

export const UsersIcon = ({ size = 16 }: P) =>
  svg(size, <><circle cx="9" cy="8" r="4" /><path d="M2 21c0-3.9 3.1-7 7-7s7 3.1 7 7" /><path d="M16 4.3a4 4 0 0 1 0 7.4M22 21c0-3-1.8-5.6-4.5-6.6" /></>)

export const LogOutIcon = ({ size = 16 }: P) =>
  svg(size, <><path d="M9 21H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h4" /><path d="M16 17l5-5-5-5M21 12H9" /></>)

export const CloseIcon = ({ size = 16 }: P) => svg(size, <path d="M18 6L6 18M6 6l12 12" />)

export const KickIcon = ({ size = 14 }: P) =>
  svg(size, <><circle cx="9" cy="8" r="4" /><path d="M2 21c0-3.9 3.1-7 7-7s7 3.1 7 7" /><path d="M16 11h6" /></>)

export const RefreshIcon = ({ size = 14 }: P) =>
  svg(size, <><path d="M21 12a9 9 0 1 1-2.6-6.4" /><path d="M21 4v5h-5" /></>)

export const LockIcon = ({ size = 14 }: P) =>
  svg(size, <><rect x="4" y="11" width="16" height="10" rx="2" /><path d="M8 11V7a4 4 0 0 1 8 0v4" /></>)

export const MicIcon = ({ size = 14 }: P) =>
  svg(size, <><rect x="9" y="3" width="6" height="11" rx="3" /><path d="M5 11a7 7 0 0 0 14 0M12 18v3" /></>)

export const MicOffIcon = ({ size = 14 }: P) =>
  svg(size, <><path d="M15 9.3V6a3 3 0 0 0-5.7-1.3M9 9v2a3 3 0 0 0 5 2.2M5 11a7 7 0 0 0 11.5 5.4M19 11a7 7 0 0 1-.5 2.6M12 18v3M3 3l18 18" /></>)

export const FlagIcon = ({ size = 14 }: P) =>
  svg(size, <><path d="M5 21V4M5 4h11l-2 4 2 4H5" /></>)

export const TrophyIcon = ({ size = 16 }: P) =>
  svg(size, <><path d="M8 21h8M12 17v4M7 4h10v5a5 5 0 0 1-10 0V4z" /><path d="M17 5h3v2a3 3 0 0 1-3 3M7 5H4v2a3 3 0 0 0 3 3" /></>)

/* === Barra do lobby (nova): ícones das abas === */
export const CrosshairIcon = ({ size = 16 }: P) =>
  svg(size, <><circle cx="12" cy="12" r="7" /><path d="M12 2v5M12 17v5M2 12h5M17 12h5" /><circle cx="12" cy="12" r="1" fill="currentColor" /></>)

export const ShirtIcon = ({ size = 16 }: P) =>
  svg(size, <path d="M8 3l-5 3 2 5 3-1v11h8V10l3 1 2-5-5-3a4 4 0 0 1-8 0z" />)

export const BackpackIcon = ({ size = 16 }: P) =>
  svg(size, <><path d="M5 10a5 5 0 0 1 5-5h4a5 5 0 0 1 5 5v9a2 2 0 0 1-2 2H7a2 2 0 0 1-2-2v-9z" /><path d="M9 5V4a1 1 0 0 1 1-1h4a1 1 0 0 1 1 1v1M8 21v-5h8v5M8 12h8" /></>)

export const PassIcon = ({ size = 16 }: P) =>
  svg(size, <><path d="M3 8a2 2 0 0 0 0 4v0a2 2 0 0 0 0 4v3h18v-3a2 2 0 0 1 0-4 2 2 0 0 1 0-4V5H3v3z" /><path d="M12 8.5l1.1 2.2 2.4.3-1.8 1.7.5 2.4-2.2-1.2-2.2 1.2.5-2.4-1.8-1.7 2.4-.3z" /></>)

export const ChartIcon = ({ size = 16 }: P) =>
  svg(size, <path d="M5 21V13M12 21V4M19 21v-11M3 21h18" />)

export const CartIcon = ({ size = 16 }: P) =>
  svg(size, <><path d="M2 3h3l2.7 12.4a2 2 0 0 0 2 1.6h8.6a2 2 0 0 0 2-1.5L22 7H6.2" /><circle cx="10" cy="20.5" r="1.2" /><circle cx="18" cy="20.5" r="1.2" /></>)

export const GearIcon = ({ size = 16 }: P) =>
  svg(size, <><circle cx="12" cy="12" r="3" /><path d="M19.4 15a1.7 1.7 0 0 0 .3 1.8l.1.1a2 2 0 1 1-2.8 2.8l-.1-.1a1.7 1.7 0 0 0-1.8-.3 1.7 1.7 0 0 0-1 1.5V21a2 2 0 1 1-4 0v-.1a1.7 1.7 0 0 0-1.1-1.5 1.7 1.7 0 0 0-1.8.3l-.1.1a2 2 0 1 1-2.8-2.8l.1-.1a1.7 1.7 0 0 0 .3-1.8 1.7 1.7 0 0 0-1.5-1H3a2 2 0 1 1 0-4h.1a1.7 1.7 0 0 0 1.5-1.1 1.7 1.7 0 0 0-.3-1.8l-.1-.1a2 2 0 1 1 2.8-2.8l.1.1a1.7 1.7 0 0 0 1.8.3H9a1.7 1.7 0 0 0 1-1.5V3a2 2 0 1 1 4 0v.1a1.7 1.7 0 0 0 1 1.5 1.7 1.7 0 0 0 1.8-.3l.1-.1a2 2 0 1 1 2.8 2.8l-.1.1a1.7 1.7 0 0 0-.3 1.8V9a1.7 1.7 0 0 0 1.5 1H21a2 2 0 1 1 0 4h-.1a1.7 1.7 0 0 0-1.5 1z" /></>)

export const ShieldIcon = ({ size = 16 }: P) =>
  svg(size, <><path d="M12 3l8 3v6c0 4.5-3.4 8.2-8 9-4.6-.8-8-4.5-8-9V6l8-3z" /><path d="M9 12l2 2 4-4" /></>)
