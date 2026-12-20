import { fetchNui } from './hooks/useNui'

/**
 * Painel de administração (Ecrãs → ao vivo): vídeo do jogo por WebRTC, direto do jogador para o browser da staff.
 * O jogo é desenhado num canvas pequeno com a textura especial do FiveM (a mesma do screenshot-basic: um texImage2D de
 * 1x1 seguido de três texParameterf em WRAP_T) e o canvas vira um vídeo (captureStream) codificado pelo browser.
 * É muito mais leve do que tirar capturas seguidas (cada captura era uma imagem inteira codificada em JPG + WebP), e o
 * codificador do WebRTC baixa sozinho a resolução/fps se o PC do jogador não aguentar.
 * O servidor só passa a oferta e a resposta (client/screens.lua, server/screens.lua); o vídeo não passa por ele.
 */
type Cfg = { width: number; fps: number; kbps: number; ice: string[] }
type Msg = { kind: 'start' | 'answer' | 'stop'; sid: string; cfg?: Cfg; sdp?: string }

let cur: { sid: string; pc: RTCPeerConnection; canvas: HTMLCanvasElement; raf: number; stop: () => void } | null = null

const out = (kind: string, sid: string, data: unknown = '') => fetchNui('screens:rtcOut', { kind, sid, data })

function stop() {
  if (!cur) return
  const c = cur
  cur = null
  c.stop()
}

const VS = `attribute vec2 p; varying vec2 uv;
void main() { uv = (p + 1.0) * 0.5; gl_Position = vec4(p, 0.0, 1.0); }` // a textura do jogo já vem com o topo em t = 1
const FS = `precision mediump float; varying vec2 uv; uniform sampler2D t;
void main() { gl_FragColor = vec4(texture2D(t, uv).rgb, 1.0); }`

/** Canvas com o jogo desenhado `fps` vezes por segundo. null se o WebGL não der. */
function gameCanvas(width: number, fps: number) {
  const ratio = (window.innerHeight || 1080) / (window.innerWidth || 1920)
  const w = Math.max(320, Math.min(width, window.innerWidth || width)) & ~1
  const h = Math.round(w * ratio) & ~1
  const canvas = document.createElement('canvas')
  canvas.width = w
  canvas.height = h
  canvas.style.cssText = 'position:fixed;left:0;top:0;width:2px;height:2px;opacity:0;pointer-events:none;z-index:-1'
  document.body.appendChild(canvas)
  const gl = canvas.getContext('webgl', { antialias: false, alpha: false, depth: false, stencil: false, preserveDrawingBuffer: false })
  if (!gl) { canvas.remove(); return null }
  const sh = (type: number, src: string) => { const s = gl.createShader(type)!; gl.shaderSource(s, src); gl.compileShader(s); return s }
  const prog = gl.createProgram()!
  gl.attachShader(prog, sh(gl.VERTEX_SHADER, VS))
  gl.attachShader(prog, sh(gl.FRAGMENT_SHADER, FS))
  gl.linkProgram(prog)
  if (!gl.getProgramParameter(prog, gl.LINK_STATUS)) { canvas.remove(); return null }
  gl.useProgram(prog)
  const buf = gl.createBuffer()
  gl.bindBuffer(gl.ARRAY_BUFFER, buf)
  gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1, -1, 1, -1, -1, 1, 1, 1]), gl.STATIC_DRAW)
  const loc = gl.getAttribLocation(prog, 'p')
  gl.enableVertexAttribArray(loc)
  gl.vertexAttribPointer(loc, 2, gl.FLOAT, false, 0, 0)
  // Textura do jogo (igual ao CfxTexture do @citizenfx/three).
  const tex = gl.createTexture()
  gl.activeTexture(gl.TEXTURE0)
  gl.bindTexture(gl.TEXTURE_2D, tex)
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE)
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE)
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR)
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR)
  gl.pixelStorei(gl.UNPACK_ALIGNMENT, 1)
  gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGB, 1, 1, 0, gl.RGB, gl.UNSIGNED_BYTE, new Uint8Array(3))
  gl.texParameterf(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE)
  gl.texParameterf(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.MIRRORED_REPEAT)
  gl.texParameterf(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.REPEAT)
  gl.uniform1i(gl.getUniformLocation(prog, 't'), 0)
  gl.viewport(0, 0, w, h)
  const every = 1000 / fps
  let last = 0, raf = 0
  const draw = (t: number) => {
    raf = requestAnimationFrame(draw)
    if (t - last < every - 2) return
    last = t
    gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4)
  }
  raf = requestAnimationFrame(draw)
  return { canvas, w, h, raf: () => raf }
}

async function start(sid: string, cfg: Cfg) {
  stop()
  const fps = Math.max(5, Math.min(60, cfg.fps || 30))
  if (!window.RTCPeerConnection || !HTMLCanvasElement.prototype.captureStream) return out('fail', sid, 'O jogo deste jogador não tem WebRTC.')
  const g = gameCanvas(cfg.width || 1280, fps)
  if (!g) return out('fail', sid, 'Sem WebGL no jogo deste jogador.')
  const stream = g.canvas.captureStream(fps)
  const track = stream.getVideoTracks()[0]
  if ('contentHint' in track) track.contentHint = 'motion'
  const pc = new RTCPeerConnection({ iceServers: (cfg.ice || []).map(urls => ({ urls })) })
  const me = {
    sid, pc, canvas: g.canvas, raf: 0,
    stop: () => {
      cancelAnimationFrame(g.raf())
      track.stop()
      try { pc.close() } catch { /* já fechado */ }
      g.canvas.remove()
    },
  }
  cur = me
  try {
    const sender = pc.addTrack(track, stream)
    pc.onconnectionstatechange = () => {
      if (cur !== me) return
      if (pc.connectionState === 'failed' || pc.connectionState === 'closed') { out('fail', sid, 'A ligação de vídeo caiu.'); stop() }
    }
    await pc.setLocalDescription(await pc.createOffer())
    try {
      const p = sender.getParameters()
      if (!p.encodings || !p.encodings.length) p.encodings = [{}]
      p.encodings[0].maxBitrate = Math.max(300, cfg.kbps || 3000) * 1000
      p.encodings[0].maxFramerate = fps
      p.degradationPreference = 'balanced'
      await sender.setParameters(p)
    } catch { /* fica com o que o browser escolher */ }
    // Sem trickle: espera pelos candidatos (no máximo 2,5 s) e manda a oferta inteira de uma vez.
    await new Promise<void>(done => {
      if (pc.iceGatheringState === 'complete') return done()
      const to = setTimeout(done, 2500)
      pc.addEventListener('icegatheringstatechange', () => { if (pc.iceGatheringState === 'complete') { clearTimeout(to); done() } })
    })
    if (cur !== me) return
    out('offer', sid, { sdp: pc.localDescription?.sdp || '', w: g.w, h: g.h })
  } catch (e) {
    if (cur === me) { out('fail', sid, 'Erro no WebRTC: ' + String((e as Error)?.message || e)); stop() }
  }
}

export function screenRtc(m: Msg) {
  if (!m || typeof m.sid !== 'string') return
  if (m.kind === 'start' && m.cfg) start(m.sid, m.cfg)
  else if (m.kind === 'answer' && cur && cur.sid === m.sid && m.sdp) {
    const me = cur
    me.pc.setRemoteDescription({ type: 'answer', sdp: m.sdp }).catch(e => {
      if (cur === me) { out('fail', me.sid, 'Resposta inválida: ' + String(e?.message || e)); stop() }
    })
  } else if (m.kind === 'stop' && (!cur || cur.sid === m.sid || m.sid === '*')) stop()
}
