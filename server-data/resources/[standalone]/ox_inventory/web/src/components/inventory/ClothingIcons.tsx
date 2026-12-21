import React from 'react';

// Ícones SVG próprios (traço simples, 24x24) para cada peça da barra de roupa.
const paths: Record<string, React.ReactNode> = {
  mask: (
    <>
      <path d="M4 8c0-2 3-4 8-4s8 2 8 4v4c0 4-3 8-8 8s-8-4-8-8z" />
      <circle cx="9" cy="11" r="1.5" />
      <circle cx="15" cy="11" r="1.5" />
      <path d="M10 16h4" />
    </>
  ),
  hat: (
    <>
      <path d="M5 15a7 7 0 0 1 14 0z" />
      <path d="M3 15h18M19 15c1.5 0 2.5 1 2.5 2.5H12" />
    </>
  ),
  top: <path d="M8 3 3 6l2 4 3-1v12h8V9l3 1 2-4-5-3a4 4 0 0 1-8 0z" />,
  pants: <path d="M7 3h10l1 18h-4l-2-10-2 10H6z" />,
  shoes: <path d="M3 16v-6l4 1 3 3h5c3 0 6 1 6 4v1H3z" />,
  vest: (
    <>
      <path d="M7 3 4 7v14h16V7l-3-4-3 3h-4z" />
      <path d="M12 6v15" />
    </>
  ),
  gloves: <path d="M8 21v-5l-3-4 1-2 2 2V5a1 1 0 0 1 2 0v5V4a1 1 0 0 1 2 0v6V5a1 1 0 0 1 2 0v6V8a1 1 0 0 1 2 0v8c0 3-2 5-5 5z" />,
  glasses: (
    <>
      <circle cx="7" cy="14" r="4" />
      <circle cx="17" cy="14" r="4" />
      <path d="M11 14h2M3 14l1-6M21 14l-1-6" />
    </>
  ),
  watch: (
    <>
      <rect x="7" y="7" width="10" height="10" rx="3" />
      <path d="M9 7l1-4h4l1 4M9 17l1 4h4l1-4M12 10v2l1.5 1.5" />
    </>
  ),
  bracelet: (
    <>
      <ellipse cx="12" cy="12" rx="9" ry="6" />
      <ellipse cx="12" cy="12" rx="5" ry="2.5" />
    </>
  ),
  necklace: (
    <>
      <path d="M4 4c0 9 3 13 8 13s8-4 8-13" />
      <circle cx="12" cy="19.5" r="2" />
    </>
  ),
  ears: (
    <>
      <circle cx="12" cy="5.5" r="1.8" />
      <path d="M12 7.3V11" />
      <circle cx="12" cy="16" r="4.5" />
    </>
  ),
  bag: (
    <>
      <path d="M9 7V5a3 3 0 0 1 6 0v2" />
      <path d="M7 7h10a3 3 0 0 1 3 3v9a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2v-9a3 3 0 0 1 3-3z" />
      <path d="M9 14h6v4H9z" />
    </>
  ),
};

const ClothingIcon: React.FC<{ id: string }> = ({ id }) => (
  <svg
    className="clothing-piece-icon"
    viewBox="0 0 24 24"
    fill="none"
    stroke="currentColor"
    strokeWidth="1.6"
    strokeLinecap="round"
    strokeLinejoin="round"
  >
    {paths[id] ?? <circle cx="12" cy="12" r="6" />}
  </svg>
);

export default ClothingIcon;
