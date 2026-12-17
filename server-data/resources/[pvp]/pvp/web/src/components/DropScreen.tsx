import { useEffect, useState } from 'react'
import { t } from '../i18n'
import type { MatchDrop } from '../types'
import { fanfare } from '../pages/ShopPage'

const LEVEL: Record<string, number> = { Common: 0, Uncommon: 1, Rare: 2, Epic: 3, Legendary: 4 }

/** Drop de fim de partida (estilo CS2): cada peça entra a deslizar com a faixa da cor da raridade. O sorteio foi no servidor. */
export function DropScreen({ drops, onClose }: { drops: MatchDrop[]; onClose: () => void }) {
  const [shown, setShown] = useState(0) // quantas já foram reveladas
  useEffect(() => {
    if (shown >= drops.length) return
    const id = setTimeout(() => {
      fanfare(Math.min(2, LEVEL[drops[shown].rarity] ?? 0))
      setShown(n => n + 1)
    }, shown === 0 ? 450 : 900)
    return () => clearTimeout(id)
  }, [shown, drops])

  return (
    <div className="drop-screen">
      <div className="eyebrow">{t('Drop de fim de partida')}</div>
      <h1>{t(drops.length > 1 ? 'Drop duplo!' : 'Recebeste um item')}</h1>
      <div className="drop-row">
        {drops.map((d, i) => {
          const [, sex, key, n] = d.id.split(':')
          return (
            <div key={i} className={`drop-card ${i < shown ? 'in' : ''} lvl-${LEVEL[d.rarity] ?? 0}`} style={{ '--r': d.color } as React.CSSProperties}>
              <div className="drop-art">
                <img src={`../../clothes/${sex}_${key}_${n}.webp`} alt="" decoding="async" draggable={false} onError={e => { e.currentTarget.style.visibility = 'hidden' }} />
              </div>
              <div className="drop-band" />
              <div className="drop-info">
                <span className="drop-rarity">{t(d.label)}</span>
                <b className="drop-name">{d.name}</b>
                {d.count > 1 && <span className="drop-dup">{t('Repetido · agora tens ×{0}', d.count)}</span>}
              </div>
            </div>
          )
        })}
      </div>
      <p className="muted small">{t('A peça já está no teu Inventário. Veste-a no separador Vestuário.')}</p>
      <button className="btn" disabled={shown < drops.length} onClick={onClose}>{t('Continuar')}</button>
    </div>
  )
}
