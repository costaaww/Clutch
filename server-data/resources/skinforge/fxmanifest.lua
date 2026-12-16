fx_version 'cerulean'
game 'gta5'
lua54 'yes'

name 'skinforge'
description '310 cosmetic weapon skins, 5 for each of 62 GTA V guns, with an in-game wardrobe'
version '1.0.0'

shared_scripts { 'config.lua', 'data/skins.lua' }
client_scripts { 'client/skins.lua', 'client/menu.lua' }
server_script 'server.lua'

ui_page 'html/index.html'
files {
    'stream/skinforge.ytyp',
    'html/index.html',
    'html/app.js',
    'html/style.css',
    'html/fx.html',
    'html/fx/*.webm',
    'html/icons/*.webp',
}

data_file 'DLC_ITYP_REQUEST' 'stream/skinforge.ytyp'
