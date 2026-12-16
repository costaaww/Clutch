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

export const CoinIcon = ({ size = 16 }: P) => (
  <svg width={size} height={size} viewBox="0 0 24 24">
    <circle cx="12" cy="12" r="10" fill="#f2c14e" />
    <circle cx="12" cy="12" r="6.5" fill="none" stroke="#a8781c" strokeWidth="2" />
    <path d="M12 8.5v7" stroke="#a8781c" strokeWidth="2" strokeLinecap="round" />
  </svg>
)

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
