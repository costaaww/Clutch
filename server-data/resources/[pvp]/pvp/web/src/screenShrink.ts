import { fetchNui } from './hooks/useNui'

/**
 * Painel da staff (client/screens.lua): recebe a captura do ecrã (data URI do screenshot-basic), reduz para `width`
 * px de largura e devolve ao Lua um webp em data URI. image vazio = falhou.
 */
export function shrinkScreen({ token, image, width, quality }: { token: number; image: string; width: number; quality: number }) {
  const done = (out: string) => fetchNui('screens:shrunk', { token, image: out })
  const img = new Image()
  img.onerror = () => done('')
  img.onload = () => {
    const w = Math.min(width || 384, img.width)
    const h = Math.round((img.height * w) / img.width)
    const canvas = document.createElement('canvas')
    canvas.width = w
    canvas.height = h
    canvas.getContext('2d')!.drawImage(img, 0, 0, w, h)
    let out = canvas.toDataURL('image/webp', quality || 0.5)
    if (!out.startsWith('data:image/webp')) out = canvas.toDataURL('image/jpeg', quality || 0.5) // CEF sem webp
    done(out)
  }
  img.src = image
}
