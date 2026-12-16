/** Emblema do Clutch PVP: um "C" aberto (o momento clutch) com uma mira vermelha a entrar pela abertura. */
export function LogoMark({ size = 32 }: { size?: number }) {
  return (
    <svg className="logo-mark" width={size} height={size} viewBox="0 0 64 64" aria-hidden="true">
      {/* C: arco de 22 de raio, aberto à direita entre -40° e 40° */}
      <path d="M48.85 17.86 A22 22 0 1 0 48.85 46.14" fill="none" stroke="var(--text, #ece8e1)" strokeWidth="7" />
      {/* mira: risco que entra pela abertura + centro em losango */}
      <path d="M62 32 H44" stroke="var(--accent, #ff4f5e)" strokeWidth="4" />
      <path d="M32 25 L39 32 L32 39 L25 32 Z" fill="var(--accent, #ff4f5e)" />
    </svg>
  )
}

/** Logótipo completo: emblema + "CLUTCH" + "PVP". */
export function Logo() {
  return (
    <div className="logo" aria-label="Clutch PVP">
      <LogoMark />
      <div className="logo-text">
        <span className="logo-name">CLUTCH</span>
        <span className="logo-sub">PVP</span>
      </div>
    </div>
  )
}
