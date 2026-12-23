fx_version 'cerulean'
game 'gta5'
lua54 'yes'
node_version '22' -- server/discord_bot.js usa o WebSocket e o fetch do Node 22

name 'pvp'
description 'Servidor PvP competitivo — resource único'
version '0.1.0'

-- Ordem importa: bibliotecas externas → config → módulos partilhados → módulos que dependem deles.
shared_scripts {
    '@ox_lib/init.lua',
    '@es_extended/imports.lua',
    'shared/config.lua',
    'shared/lang.lua',
    'shared/ranks.lua',
    'shared/utils.lua',
    'shared/maps.lua',
    'shared/storm.lua',
    'shared/weapons.lua',
    'shared/tournament_rules.lua',
    'shared/weaponskins.lua',
    'shared/loadout.lua',
    'shared/shop.lua',
    'shared/weaponattach.lua', -- acessórios com o tema da skin (depois do loadout e da loja)
    'shared/clothing.lua',
    'shared/ruin.lua',
}

server_scripts {
    '@oxmysql/lib/MySQL.lua',
    'server/database.lua',
    'server/main.lua',
    'server/party.lua',
    'server/matchmaker.lua',
    'server/matchmaking.lua',
    'server/matches.lua',
    'server/ffa.lua',
    'server/game.lua',
    'server/ping.lua',
    'server/ranking.lua',
    'server/settings.lua',
    'server/shop.lua',
    'server/tebex.lua',
    'server/vip.lua',
    'server/wardrobe.lua',
    'server/clothing.lua',
    'server/loadout.lua',
    'server/reports.lua',
    'server/seasons.lua',
    'server/progression.lua',
    'server/friends.lua',
    'server/whitelist.lua',
    'server/playtime.lua',
    'server/tournament.lua', -- torneio oficial 2v2: /torneio no Discord e aba Torneio no lobby
    'server/tournament_loadout.lua', -- sub-aba Loadout do torneio (tudo desbloqueado, só nas partidas do torneio)
    'server/discord_bot.js', -- bot do Discord: comando /playtime (ligação ao gateway do Discord)
    'server/ruin_inv.lua', -- ponte da Ruína com o ox_inventory (antes do ruin.lua)
    'server/ruin_shop.lua', -- lojas da Ruína (no ox_inventory)
    'server/ruin.lua',
    'server/ruin_body.lua', -- reviver, carregar e registo das mortes da Ruína
    'server/ruin_zones.lua', -- zona vermelha e zona azul da Ruína
    'server/ruin_crew.lua', -- stashes, roupas, kills e registo das crews da Ruína
    'server/ruin_doms.lua', -- dominações de crews e solo da Ruína
    'server/ruin_bank.lua', -- banco da Ruína
    'server/ruin_bounty.lua', -- cabeça a prémio da Ruína
    'server/ruin_territory.lua', -- territórios e guerras de crew da Ruína (depois das dominações)
    'server/ruin_work.lua', -- farms, lavagem, fabrico e venda de armas da Ruína
    'server/ruin_vehicles.lua', -- carros da Ruína no mundo (chaves, malas, reparar, tuning, carros vazios)
    'server/ruin_cars.lua', -- stand e garagens dos carros da Ruína
    'server/ruin_staff.lua',
    'server/ruin_rewards.lua', -- salário, prémio diário e códigos da Ruína
    'server/ruin_social.lua', -- tops, estatísticas, pedidos de ajuda, copiar roupa e parados da Ruína
    'server/admin.lua',
    'server/restart.lua',
    'server/anticheat.lua',
    'server/screens.lua',
    'server/webadmin.js', -- aleatórios seguros e hashes para o painel de administração
    'server/webadmin.lua', -- painel de administração do dono (<pvp_painel_url>admin)
}

client_scripts {
    'client/appearance.lua',
    'client/lobby.lua',
    'client/podium.lua', -- pódio 3D do top 3 na aba Ranking
    'client/main.lua',
    'client/party.lua',
    'client/matchmaking.lua',
    'client/matches.lua',
    'client/ffa.lua',
    'client/ping.lua',
    'client/game.lua',
    'client/killx.lua', -- X de abate na mira no instante do headshot do antitank
    'client/crouch.lua',
    'client/stamina.lua',
    'client/hitmarker.lua',
    'client/settings.lua',
    'client/shop.lua',
    'client/wardrobe.lua',
    'client/clothing.lua',
    'client/mapadmin.lua',
    'client/noclip.lua', -- noclip da staff (Ruína e fora do lobby)
    'client/ruin.lua',
    'client/ruin_ui.lua', -- menus de botões da Ruína, no painel do inventário
    'client/ruin_npcs.lua', -- menus dos NPCs, interior da MAIN e Cayo Perico
    'client/ruin_work.lua', -- sítios de trabalho da Ruína (farms, lavagem, fabrico, venda)
    'client/ruin_cars.lua', -- stand e garagens dos carros da Ruína
    'client/ruin_vehicles.lua', -- garagens de aluguer, chaves, malas, reparar e tuning da Ruína
    'client/ruin_antitank.lua', -- Ruína: um tiro na cabeça mata logo
    'client/ruin_body.lua', -- Ruína: ficar no chão ao morrer, revistar, reviver e carregar
    'client/ruin_zones.lua', -- zona vermelha e zona azul da Ruína
    'client/ruin_squad.lua', -- menu da squad da Ruína (J ou K)
    'client/ruin_crew.lua', -- menu da crew da Ruína (membros, convites, stashes, roupas, registo)
    'client/ruin_market.lua', -- marketplace da Ruína
    'client/ruin_doms.lua', -- dominações de crews e solo da Ruína
    'client/ruin_bounty.lua', -- cabeça a prémio da Ruína no mapa
    'client/ruin_territory.lua', -- territórios de crew da Ruína (mapa e menu)
    'client/ruin_staff.lua',
    'client/ruin_menu.lua', -- menu rápido (F1), /daily, /stats, /top, /fps e /copiarpreset da Ruína
    'client/weaponskins.lua',
    'client/tracers.lua', -- rastros das balas a condizer com a skin da arma (desligados)
    'client/skintrails.lua', -- rastro de partículas que a arma com skin deixa ao mexer
    'client/admin.lua',
    'client/restart.lua',
    'client/anticheat.lua',
    'client/screens.lua',
}

-- A NUI é compilada (web/ → npm run build) para web/dist.
ui_page 'web/dist/index.html'

files {
    'web/dist/index.html',
    'web/dist/**/*',
    'stream/skinforge.ytyp',
    'stream/attach/clutch_attach.ytyp',
    'data/clothing.json', -- quantas peças há de cada campo (gerado pelo /pvpfotos)
    'clothes/*.webp',     -- fotos das peças (geradas pelo /pvpfotos; aparecem depois de "restart pvp")
    'maps/*.webp',        -- imagens dos mapas (tiradas com /pvpmapa)
}
-- staff/index.html (painel dos ecrãs) NÃO vai para os jogadores: o servidor lê-o com LoadResourceFile.

-- Skins de armas: os modelos em stream/ são enviados automaticamente; o .ytyp regista-os no jogo.
data_file 'DLC_ITYP_REQUEST' 'stream/skinforge.ytyp'
-- Acessórios com o tema da skin (stream/attach, gerados no Blender): usam as texturas vgt_<tema> das skins.
data_file 'DLC_ITYP_REQUEST' 'stream/attach/clutch_attach.ytyp'

dependencies {
    'es_extended',
    'oxmysql',
    'ox_lib',
    'ox_inventory', -- inventário da Ruína
}
