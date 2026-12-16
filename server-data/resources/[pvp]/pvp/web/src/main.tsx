import { StrictMode } from 'react'
import { createRoot } from 'react-dom/client'
import App from './App'
import './styles/global.css'

// Tab não navega entre elementos da NUI (senão aparece o contorno de foco); o TAB do jogo vem do client.
window.addEventListener('keydown', e => { if (e.key === 'Tab') e.preventDefault() }, true)

createRoot(document.getElementById('root')!).render(
  <StrictMode>
    <App />
  </StrictMode>,
)
