import { t } from '../i18n'
import { useEffect, useRef } from 'react'
import { fetchNui } from '../hooks/useNui'

interface Props {
  /** Id da arma (Weapons.List); a arma é mostrada pelo jogo numa câmara própria. */
  weapon: string
  /** Modelo da skin (shared/weaponskins.lua), mostrada por cima da arma. */
  skin?: string
  /** Acessórios equipados (ids de shared/loadout.lua), montados na arma pelo jogo. */
  attachments?: string[]
  /** side: à direita do painel do Loadout; center: grande ao centro (Loja). */
  layout: 'side' | 'center' | 'tour'
}

/** Fundo do cartão de uma skin: ícone sobre a cor da raridade. */
export const swatchStyle = (s: { color?: string; icon?: string }) =>
  ({ backgroundImage: `url(${s.icon}), linear-gradient(135deg, ${s.color}55, #0b0e13 140%)`, backgroundSize: 'contain, auto', backgroundRepeat: 'no-repeat', backgroundPosition: 'center' })

/**
 * Clone 3D da arma: pede ao jogo para a mostrar e roda-a para os lados ao arrastar com o botão esquerdo (só na horizontal).
 * Enquanto existe, o fundo da NUI abre-se ao centro (classe weapon-view no body) para se ver a arma.
 */
export function WeaponStage({ weapon, skin, attachments, layout }: Props) {
  const rotation = useRef({ yaw: 0, pitch: 0 })
  const drag = useRef<{ x: number; y: number } | null>(null)
  const frame = useRef(0)

  useEffect(() => {
    document.body.classList.add('weapon-view')
    return () => {
      document.body.classList.remove('weapon-view')
      cancelAnimationFrame(frame.current)
      fetchNui('wardrobe:weaponPreview', {})
    }
  }, [])

  // Outra arma ou outros acessórios voltam à posição inicial (o jogo recria o objeto); outra skin mantém a rotação.
  const parts = (attachments ?? []).slice().sort().join(',')
  useEffect(() => { rotation.current = { yaw: 0, pitch: 0 } }, [weapon, layout, parts])
  useEffect(() => {
    fetchNui('wardrobe:weaponPreview', { weapon, skin, layout, attachments: parts ? parts.split(',') : [] })
  }, [weapon, skin, layout, parts])

  const onDown = (e: React.PointerEvent) => {
    if (e.button !== 0) return
    drag.current = { x: e.clientX, y: e.clientY }
    e.currentTarget.setPointerCapture(e.pointerId)
  }
  const onMove = (e: React.PointerEvent) => {
    if (!drag.current) return
    const r = rotation.current
    r.yaw += (e.clientX - drag.current.x) * 0.5
    drag.current = { x: e.clientX, y: e.clientY }
    if (!frame.current) {
      frame.current = requestAnimationFrame(() => {
        frame.current = 0
        fetchNui('wardrobe:weaponRotate', rotation.current)
      })
    }
  }
  const onUp = () => { drag.current = null }

  return (
    <div className={`weapon-drag ${layout}`} onPointerDown={onDown} onPointerMove={onMove} onPointerUp={onUp} onPointerCancel={onUp}>
      <span className="weapon-drag-hint">{t('Arrasta com o botão esquerdo para rodar')}</span>
    </div>
  )
}
