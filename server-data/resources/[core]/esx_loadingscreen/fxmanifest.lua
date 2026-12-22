-- SPDX-License-Identifier: GPL-3.0-only
-- Copyright (C) 2022-2026 ESX Framework

fx_version "cerulean"
game "gta5"
lua54 "yes"

author 'ESX-Framework'
description 'Loading screen do Clutch PvP (animação da logo feita no Blender + barra de progresso).'
version '1.16.3'

loadscreen "web/index.html"
loadscreen_manual_shutdown "yes"

client_script "client/main.lua"

files {
    "web/index.html",
    "web/style.css",
    "web/script.js",
    "web/intro.webm",
    "web/loop.webm",
    "web/loop.jpg",
    "web/intro.wav"
}
