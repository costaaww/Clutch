import { StrictMode } from 'react'
import { createRoot } from 'react-dom/client'
import App from './App'
import './styles/global.css'

// Tab não navega entre elementos da NUI (senão aparece o contorno de foco); o TAB do jogo vem do client.
window.addEventListener('keydown', e => { if (e.key === 'Tab') e.preventDefault() }, true)
// HUD desenhado para 1920×1080: em resoluções menores (ou 4:3 esticado) encolhe na mesma proporção, sem passar de 70%.
// Lobby: a mesma proporção, mas também cresce em 1440p/4K (até 1.5×) para o texto não ficar minúsculo.
const fitHud = () => {
  const fit = Math.min(innerWidth / 1920, innerHeight / 1080)
  document.documentElement.style.setProperty('--hud-scale', String(Math.max(0.7, Math.min(1, fit))))
  document.documentElement.style.setProperty('--ui-scale', String(Math.max(0.7, Math.min(1.5, fit))))
}
fitHud()
window.addEventListener('resize', fitHud)

createRoot(document.getElementById('root')!).render(
  <StrictMode>
    <App />
  </StrictMode>,
)
