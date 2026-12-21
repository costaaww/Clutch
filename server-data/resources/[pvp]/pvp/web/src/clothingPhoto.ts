import { fetchNui } from './hooks/useNui'

const SIZE = 256

/** É fundo verde (o DrawPoly do /pvpfotos)? */
const isGreen = (r: number, g: number, b: number) => g > 90 && g - Math.max(r, b) > 50

/**
 * /pvpfotos: recebe a captura do ecrã (data URI do screenshot-basic), tira o fundo verde, recorta à volta do que sobra
 * e devolve ao Lua um webp 256×256 em base64 (sem o prefixo data:). image vazio = falhou.
 */
export function processClothingPhoto({ token, image, crop }: { token: number; image: string; crop?: number }) {
  const done = (out: string) => fetchNui('clothing:photoDone', { token, image: out })
  const img = new Image()
  img.onerror = () => done('')
  img.onload = () => {
    const src = document.createElement('canvas')
    src.width = img.width
    src.height = img.height
    const ctx = src.getContext('2d', { willReadFrequently: true })!
    ctx.drawImage(img, 0, 0)
    const data = ctx.getImageData(0, 0, src.width, src.height)
    const px = data.data
    let minX = src.width, minY = src.height, maxX = -1, maxY = -1
    for (let i = 0; i < px.length; i += 4) {
      if (isGreen(px[i], px[i + 1], px[i + 2])) {
        px[i + 3] = 0
        continue
      }
      const p = i / 4
      const x = p % src.width, y = (p - x) / src.width
      // Ignora as margens (contador de FPS, marca do FiveM): a peça está sempre ao centro.
      if (x < src.width * 0.06 || x > src.width * 0.94 || y < src.height * 0.05) continue
      // crop (luvas): só conta o quadrado central (fração da altura); o resto do braço/cabeça fica de fora.
      if (crop && (Math.abs(x - src.width / 2) > src.height * crop / 2 || Math.abs(y - src.height / 2) > src.height * crop / 2)) continue
      if (x < minX) minX = x
      if (x > maxX) maxX = x
      if (y < minY) minY = y
      if (y > maxY) maxY = y
    }
    if (maxX < 0) return done('')
    // Bordas: os píxeis colados ao fundo ficam com reflexo verde do chroma. Nesses (só na borda, para não estragar
    // peças verdes), o verde desce ao nível do vermelho/azul e ficam meio transparentes.
    const W = src.width, H = src.height
    const edge: number[] = []
    for (let y = 1; y < H - 1; y++) {
      for (let x = 1; x < W - 1; x++) {
        const i = (y * W + x) * 4
        if (px[i + 3] === 0) continue
        if (px[i + 3 - 4] === 0 || px[i + 3 + 4] === 0 || px[i + 3 - W * 4] === 0 || px[i + 3 + W * 4] === 0) edge.push(i)
      }
    }
    for (const i of edge) {
      const m = Math.max(px[i], px[i + 2])
      if (px[i + 1] > m) { px[i + 1] = m; px[i + 3] = 150 }
    }
    ctx.putImageData(data, 0, 0)
    const w = maxX - minX + 1, h = maxY - minY + 1
    const scale = Math.min(SIZE / w, SIZE / h) * 0.92
    const out = document.createElement('canvas')
    out.width = out.height = SIZE
    out.getContext('2d')!.drawImage(src, minX, minY, w, h, (SIZE - w * scale) / 2, (SIZE - h * scale) / 2, w * scale, h * scale)
    done(out.toDataURL('image/webp', 0.85).replace(/^data:image\/webp;base64,/, ''))
  }
  img.src = image
}

// Autoverificação do critério do verde.
console.assert(isGreen(0, 255, 0) && isGreen(30, 200, 40) && !isGreen(200, 200, 200) && !isGreen(40, 60, 30), 'isGreen')
