/*
 * SPDX-License-Identifier: GPL-3.0-only
 * Copyright (C) 2022-2026 ESX Framework
 */

// Dicas do Clutch PVP (teclas e regras como estão em resources/[pvp]/pvp/shared/config.lua).
const tips = [
    'Na fase de compra, carrega em B para abrir o menu de compra.',
    '1, 2 e 3 trocam entre a arma principal, a secundária e a faca.',
    '4, 5 e 6 usam a adrenalina, o colete e o medkit.',
    'Carrega em Ctrl esquerdo para agachar.',
    'Um headshot de perto mata logo. De longe, tira 1,5× o dano.',
    'Cada kill dá $200, e um colete se não tiveres nenhum.',
    'Mantém Tab carregado para ver a tabela da partida.',
    'Depois de morrer, segues um colega vivo. Clique esquerdo e direito trocam de colega.',
    'Perder rondas seguidas dá mais dinheiro na ronda seguinte.',
    'Fica dentro da zona: fora dela perdes vida a cada segundo.',
]

// O texto acompanha o progresso real (loadFraction) que o FiveM envia.
const stages = [
    [0, 'A ligar ao servidor'],
    [25, 'A transferir recursos'],
    [60, 'A carregar o mapa'],
    [90, 'Quase pronto'],
    [100, 'Pronto'],
]

const el = {}
let shown = 0
let target = 0
let tipIndex = Math.floor(Math.random() * tips.length)
let completed = false

function render() {
    shown += (target - shown) * 0.08
    if (Math.abs(target - shown) < 0.2) shown = target

    const value = Math.min(100, Math.floor(shown))
    el.bar.style.width = `${value}%`
    el.percent.textContent = `${value}%`
    el.status.textContent = stages.filter(([from]) => value >= from).pop()[1]

    if (shown !== target) requestAnimationFrame(render)
}

function setProgress(fraction) {
    target = Math.min(Math.max(fraction * 100, 0), 100)
    requestAnimationFrame(render)
}

function notifyLoadingComplete() {
    if (completed) return
    completed = true
    fetch(`https://${GetParentResourceName()}/loadingComplete`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: '{}',
    }).catch(() => {})
}

function nextTip() {
    el.tip.style.opacity = '0'
    setTimeout(() => {
        tipIndex = (tipIndex + 1) % tips.length
        el.tip.textContent = tips[tipIndex]
        el.tip.style.opacity = '1'
    }, 400)
}

window.addEventListener('message', (event) => {
    const data = event.data
    if (!data || data.eventName !== 'loadProgress' || typeof data.loadFraction !== 'number') return
    setProgress(data.loadFraction)
    if (data.loadFraction >= 1) notifyLoadingComplete()
})

window.addEventListener('load', () => {
    for (const id of ['bar', 'percent', 'status', 'tip']) el[id] = document.getElementById(id)
    el.tip.textContent = tips[tipIndex]
    setInterval(nextTip, 7000)
})
