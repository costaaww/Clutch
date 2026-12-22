// Sons curtos da NUI gerados com WebAudio (sem ficheiros). O AudioContext só nasce no primeiro clique/hover,
// por isso o CEF do FiveM deixa tocar (é sempre a seguir a um gesto do jogador).
let ctx: AudioContext | null = null
function audio(): AudioContext | null {
  try {
    ctx = ctx || new AudioContext()
    if (ctx.state === 'suspended') void ctx.resume()
    return ctx
  } catch {
    return null
  }
}

/** Uma nota com ataque rápido e cauda suave. */
function note(a: AudioContext, out: AudioNode, freq: number, at: number, dur: number, vol: number, type: OscillatorType = 'sine') {
  const o = a.createOscillator()
  const g = a.createGain()
  o.type = type
  o.frequency.setValueAtTime(freq, at)
  g.gain.setValueAtTime(0, at)
  g.gain.linearRampToValueAtTime(vol, at + 0.012)
  g.gain.exponentialRampToValueAtTime(0.0001, at + dur)
  o.connect(g).connect(out)
  o.start(at)
  o.stop(at + dur + 0.02)
}

/** Resgatar recompensa: arpejo brilhante a subir (Dó-Mi-Sol-Dó) com um "brilho" agudo por cima. */
export function playClaim() {
  const a = audio()
  if (!a) return
  const out = a.createGain()
  out.gain.value = 0.5
  out.connect(a.destination)
  const t0 = a.currentTime + 0.01
  const notes = [523.25, 659.25, 783.99, 1046.5]
  notes.forEach((f, i) => {
    note(a, out, f, t0 + i * 0.07, 0.5 + i * 0.08, 0.16)
    note(a, out, f * 2, t0 + i * 0.07, 0.25, 0.035, 'triangle')
  })
  // brilho final: duas notas agudas muito curtas
  note(a, out, 2093, t0 + 0.32, 0.35, 0.05, 'triangle')
  note(a, out, 2637, t0 + 0.38, 0.4, 0.04, 'triangle')
}

/** Passar o rato num botão de resgatar: um "tic" muito baixo. */
export function playTick() {
  const a = audio()
  if (!a) return
  note(a, a.destination, 1318.5, a.currentTime + 0.005, 0.07, 0.035, 'triangle')
}

/** O servidor recusou: duas notas graves a descer. */
export function playDeny() {
  const a = audio()
  if (!a) return
  const t0 = a.currentTime + 0.01
  note(a, a.destination, 311.1, t0, 0.14, 0.08, 'triangle')
  note(a, a.destination, 233.1, t0 + 0.09, 0.2, 0.08, 'triangle')
}

/** Interruptor das Definições: duas notas curtas a subir (liga) ou a descer (desliga). */
export function playToggle(on: boolean) {
  const a = audio()
  if (!a) return
  const t0 = a.currentTime + 0.005
  const [f1, f2] = on ? [880, 1318.5] : [880, 587.3]
  note(a, a.destination, f1, t0, 0.08, 0.05, 'triangle')
  note(a, a.destination, f2, t0 + 0.055, 0.12, 0.05, 'triangle')
}

/** Fim da partida, barra do rank: um "tic" por cada passo do contador de MMR. Na subida o tom vai subindo com a
 *  barra (k = 0..1); na descida desce e é mais baixo e discreto. */
export function playRankTick(k: number, up: boolean) {
  const a = audio()
  if (!a) return
  const t0 = a.currentTime + 0.005
  const f = up ? 660 + 900 * k : 620 - 260 * k
  note(a, a.destination, f, t0, up ? 0.09 : 0.07, up ? 0.045 : 0.03, 'triangle')
}

/** Mudou de rank: a subir, fanfarra curta (acorde maior a abrir com brilho); a descer, duas notas graves. */
export function playRankChange(up: boolean) {
  const a = audio()
  if (!a) return
  const out = a.createGain()
  out.gain.value = 0.55
  out.connect(a.destination)
  const t0 = a.currentTime + 0.01
  if (up) {
    ;[523.25, 659.25, 783.99, 1046.5, 1318.5].forEach((f, i) => {
      note(a, out, f, t0 + i * 0.06, 0.9, 0.12)
      note(a, out, f * 2, t0 + i * 0.06, 0.3, 0.03, 'triangle')
    })
    note(a, out, 2093, t0 + 0.34, 0.8, 0.05, 'triangle')
  } else {
    note(a, out, 392, t0, 0.35, 0.12, 'triangle')
    note(a, out, 293.7, t0 + 0.16, 0.55, 0.12, 'triangle')
  }
}
