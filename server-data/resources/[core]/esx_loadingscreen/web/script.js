/*
 * SPDX-License-Identifier: GPL-3.0-only
 * Copyright (C) 2022-2026 ESX Framework
 */

// Percentagem de entrada no servidor, a partir dos eventos reais que o FiveM manda ao loadscreen
// (docs.fivem.net/docs/scripting-manual/slots/loading-screens/):
//  - loadProgress.loadFraction: progresso geral que o próprio jogo calcula (0..1);
//  - startInitFunctionOrder / initFunctionInvoked / endInitFunction: funções de arranque por fase;
//  - startDataFileEntries / onDataFileEntry / endDataFileEntries: ficheiros do mapa.
// A barra mostra o maior dos dois valores (o do jogo ou o das fases), nunca anda para trás
// e só chega a 100% quando o jogo diz que acabou.

// Peso de cada fase no total (soma 1). O mapa é a fase mais longa.
const PHASES = [
    ['INIT_CORE', 0.04],
    ['INIT_BEFORE_MAP_LOADED', 0.10],
    ['MAP', 0.48],
    ['INIT_AFTER_MAP_LOADED', 0.16],
    ['INIT_SESSION', 0.22],
]

const phase = {}
for (const [name] of PHASES) phase[name] = { total: 0, done: 0, started: false, ended: false }

let gameFraction = 0
let target = 0      // valor real (0..100), só sobe
let shown = 0       // valor desenhado, persegue o target
let finished = false
let notified = false
const el = {}

function phaseFraction(p) {
    if (p.ended) return 1
    if (!p.started || p.total <= 0) return 0
    return Math.min(p.done / p.total, 0.99)
}

function phasesEstimate() {
    let sum = 0
    for (const [name, weight] of PHASES) sum += weight * phaseFraction(phase[name])
    return sum
}

function update() {
    if (finished) {
        target = 100
    } else {
        const real = Math.max(gameFraction, phasesEstimate())
        target = Math.max(target, Math.min(real * 100, 99))
    }
    requestAnimationFrame(render)
}

function render() {
    shown += (target - shown) * 0.18
    if (target - shown < 0.05) shown = target

    const value = Math.floor(shown + 1e-6) // 0.58 * 100 = 57.999... em vírgula flutuante
    el.fill.style.width = `${shown}%`
    el.percent.textContent = `${value}%`
    el.loader.setAttribute('aria-valuenow', value)

    if (shown < target) {
        requestAnimationFrame(render)
    } else if (finished && value >= 100) {
        notifyLoadingComplete()
    }
}

function notifyLoadingComplete() {
    if (notified || typeof GetParentResourceName !== 'function') return
    notified = true
    fetch(`https://${GetParentResourceName()}/loadingComplete`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: '{}',
    }).catch(() => {})
}

function finish() {
    finished = true
    update()
}

const handlers = {
    startInitFunction({ type }) {
        if (phase[type]) phase[type].started = true
    },
    startInitFunctionOrder({ type, count }) {
        const p = phase[type]
        if (!p) return
        p.started = true
        p.total += Math.max(0, count | 0)
    },
    initFunctionInvoked({ type }) {
        if (phase[type]) phase[type].done += 1
    },
    endInitFunction({ type }) {
        const p = phase[type]
        if (!p) return
        p.ended = true
        // Fases anteriores ficam dadas como feitas.
        for (const [name] of PHASES) {
            if (name === type) break
            phase[name].ended = true
        }
        if (type === 'INIT_SESSION') finish()
    },
    startDataFileEntries({ count }) {
        const p = phase.MAP
        p.started = true
        p.total = Math.max(p.total, count | 0)
        phase.INIT_CORE.ended = true
        phase.INIT_BEFORE_MAP_LOADED.ended = true
    },
    onDataFileEntry() {
        phase.MAP.done += 1
    },
    endDataFileEntries() {
        phase.MAP.ended = true
    },
    loadProgress({ loadFraction }) {
        if (typeof loadFraction !== 'number' || Number.isNaN(loadFraction)) return
        gameFraction = Math.max(gameFraction, Math.min(Math.max(loadFraction, 0), 1))
        if (loadFraction >= 1) finish()
    },
}

window.addEventListener('message', (event) => {
    const data = event.data
    if (!data || typeof data.eventName !== 'string') return
    const handler = handlers[data.eventName]
    if (!handler) return
    handler(data)
    if (!finished) update()
})

// ---------- vídeo: intro uma vez, depois loop; som só se o browser deixar ----------
const INTRO_SECONDS = 3
const video = {}
let loopStarted = false
let testFreeze = false

function startLoop() {
    if (loopStarted || testFreeze) return
    loopStarted = true
    const { intro, loop } = video
    loop.currentTime = 0
    // A intro fica parada no último frame (igual ao 1.º do loop) até o loop estar mesmo a tocar.
    loop.addEventListener('playing', () => intro.classList.add('done'), { once: true })
    const p = loop.play()
    if (p) p.catch(() => intro.classList.add('done')) // sem vídeo: fica o poster do loop
}

function playSfx() {
    const { intro, sfx } = video
    if (testFreeze || !sfx) return
    sfx.volume = 0.35
    try { sfx.currentTime = intro.currentTime } catch (e) { /* ainda sem dados */ }
    // O áudio pode arrancar uns ms depois do vídeo: quando começa, acerta-se pelo vídeo.
    sfx.addEventListener('playing', () => {
        if (Math.abs(sfx.currentTime - intro.currentTime) > 0.04 && !intro.ended) sfx.currentTime = intro.currentTime
    }, { once: true })
    // Se o CEF bloquear som sem interação, a promessa falha e fica tudo em silêncio (o vídeo é muted).
    const p = sfx.play()
    if (p) p.catch(() => {})
}

function setupVideo() {
    for (const id of ['intro', 'loop', 'sfx']) video[id] = document.getElementById(id)
    const { intro, loop } = video
    intro.src = 'intro.webm'
    loop.src = 'loop.webm'
    loop.preload = 'auto'
    intro.addEventListener('ended', startLoop)
    intro.addEventListener('error', () => { intro.classList.add('done'); startLoop() })
    intro.addEventListener('playing', playSfx, { once: true })
    // Se a intro não arrancar (autoplay bloqueado, ficheiro em falta), passa ao loop na mesma.
    setTimeout(() => { if (intro.paused && intro.currentTime === 0) { intro.classList.add('done'); startLoop() } }, 4000)
    const p = intro.play()
    if (p) p.catch(() => {})
}

// ---------- só no browser (fora do FiveM): simulação para testes ----------
// ?pct=47 fixa a barra em 47%; ?simular=1 corre uma sequência de eventos falsa; ?t=4 fixa a animação.
function browserTest() {
    if (typeof GetParentResourceName === 'function') return
    const params = new URLSearchParams(location.search)
    const send = (data) => window.postMessage(data, '*')
    if (params.has('t')) {
        // ?t=4 congela a animação nesse segundo (0-3 s: intro; depois: loop), para prints.
        testFreeze = true
        const t = Number(params.get('t')) || 0
        const seek = (v, time) => {
            if (v.readyState >= 1) v.currentTime = time
            else v.addEventListener('loadedmetadata', () => { v.currentTime = time }, { once: true })
        }
        video.intro.pause()
        if (t < INTRO_SECONDS) {
            seek(video.intro, t)
        } else {
            video.intro.classList.add('done')
            seek(video.loop, (t - INTRO_SECONDS) % 8)
        }
    }
    if (params.has('pct')) {
        // Mostra logo o valor pedido (sem a animação da barra) para tirar prints.
        const pct = Math.min(Math.max(Number(params.get('pct')) || 0, 0), 100)
        handlers.loadProgress({ loadFraction: pct / 100 })
        update()
        shown = target
        render()
        return
    }
    if (!params.has('simular')) return
    const steps = []
    const init = (type, n) => {
        steps.push({ eventName: 'startInitFunction', type })
        steps.push({ eventName: 'startInitFunctionOrder', type, order: 0, count: n })
        for (let i = 0; i < n; i++) steps.push({ eventName: 'initFunctionInvoked', type, name: `f${i}` })
        steps.push({ eventName: 'endInitFunction', type })
    }
    init('INIT_CORE', 6)
    init('INIT_BEFORE_MAP_LOADED', 12)
    steps.push({ eventName: 'startDataFileEntries', count: 60 })
    for (let i = 0; i < 60; i++) {
        steps.push({ eventName: 'onDataFileEntry', type: 'X', isNew: true, name: `d${i}` })
        steps.push({ eventName: 'loadProgress', loadFraction: 0.14 + 0.48 * (i / 60) })
    }
    steps.push({ eventName: 'endDataFileEntries' })
    init('INIT_AFTER_MAP_LOADED', 20)
    init('INIT_SESSION', 24)
    let i = 0
    const tick = () => { if (i < steps.length) { send(steps[i++]); setTimeout(tick, 60) } }
    tick()
}

window.addEventListener('load', () => {
    for (const id of ['fill', 'percent', 'loader']) el[id] = document.getElementById(id)
    render()
    setupVideo()
    browserTest()
})
