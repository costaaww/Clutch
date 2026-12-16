-- Skins de armas (modelos em stream/, do pack Skinforge): desenhadas por cima da arma normal, só mudam o aspeto.
-- Só as armas das partidas. Vendem-se na Loja (shared/shop.lua); no Loadout veem-se todas e equipam-se as compradas.
-- t = tema, model = modelo da skin, kind = 'p' pistola, fx = pontos do fumo (já não usados: o fumo foi removido), sp = peças que rodam.
SkinThemes = {
    field    = { label = 'Field Worn', rarity = 'Common', anim = {  }, fx = false, light = false },
    heirloom = { label = 'Heirloom', rarity = 'Common', anim = {  }, fx = false, light = false },
    rally    = { label = 'Rally Sport', rarity = 'Uncommon', anim = { 'g' }, fx = 'exhaust', light = false },
    crew     = { label = 'Site Crew', rarity = 'Uncommon', anim = { 'g' }, fx = false, light = false },
    sunken   = { label = 'Sunken', rarity = 'Rare', anim = { 'g' }, fx = 'mist', light = { 70, 210, 200 } },
    coin     = { label = 'Insert Coin', rarity = 'Rare', anim = { 'g' }, fx = false, light = { 140, 120, 255 } },
    boiler   = { label = 'Boiler Works', rarity = 'Epic', anim = { 'g' }, fx = 'steam', light = { 255, 170, 80 } },
    cryo     = { label = 'Cryo Lab', rarity = 'Epic', anim = { 'g' }, fx = 'cold', light = { 110, 200, 255 } },
    ossuary  = { label = 'Ossuary', rarity = 'Epic', anim = { 'g' }, fx = 'ghost', light = { 100, 255, 170 } },
    gala     = { label = 'Winter Gala', rarity = 'Legendary', anim = { 'g' }, fx = 'snow', light = { 255, 214, 150 } },
    sugar    = { label = 'Sugar Rush', rarity = 'Legendary', anim = { 'g' }, fx = 'sparkle', light = { 255, 140, 200 } },
    ember    = { label = 'Emberforge', rarity = 'Legendary', anim = { 'g', 'a' }, fx = 'smoke', light = { 255, 110, 30 } },
}

SkinGuns = {
    { weapon = 'WEAPON_PISTOL', label = 'Pistol', class = 'Pistols', skins = {
        { t = 'field', model = 'w_vg_pistol_field', kind = 'p', fx = {  }, sp = {  } },
        { t = 'rally', model = 'w_vg_pistol_rally', kind = 'p', fx = { vec3(0.1536, 0.0195, 0.0111), vec3(0.1536, -0.0195, 0.0111) }, sp = {  } },
        { t = 'sunken', model = 'w_vg_pistol_sunken', kind = 'p', fx = { vec3(0.0925, 0.0000, 0.0602) }, sp = { { p = 'fish_s', at = vec3(0.0755, 0.0000, 0.0627), ax = 'z', w = 70.0 } } },
        { t = 'boiler', model = 'w_vg_pistol_boiler', kind = 'p', fx = { vec3(0.0925, 0.0000, 0.0747) }, sp = { { p = 'gear_s', at = vec3(0.0264, 0.0187, 0.0360), ax = 'y', w = 80.0 }, { p = 'gear2_s', at = vec3(0.0435, 0.0187, 0.0394), ax = 'y', w = -133.0 }, { p = 'gear_s', at = vec3(0.0264, -0.0187, 0.0360), ax = 'y', w = -80.0 }, { p = 'gear2_s', at = vec3(0.0435, -0.0187, 0.0394), ax = 'y', w = 133.0 } } },
        { t = 'gala', model = 'w_vg_pistol_gala', kind = 'p', fx = { vec3(0.0755, 0.0000, 0.0664) }, sp = { { p = 'star_s', at = vec3(0.1189, 0.0000, 0.0737), ax = 'z', w = 60.0 } } },
    } },
    { weapon = 'WEAPON_PISTOL50', label = 'Pistol .50', class = 'Pistols', skins = {
        { t = 'field', model = 'w_vg_pistol50_field', kind = 'p', fx = {  }, sp = {  } },
        { t = 'rally', model = 'w_vg_pistol50_rally', kind = 'p', fx = { vec3(0.2036, 0.0220, 0.0111), vec3(0.2036, -0.0220, 0.0111) }, sp = {  } },
        { t = 'sunken', model = 'w_vg_pistol50_sunken', kind = 'p', fx = { vec3(0.1175, 0.0000, 0.0722) }, sp = { { p = 'fish_s', at = vec3(0.0905, 0.0000, 0.0747), ax = 'z', w = 70.0 } } },
        { t = 'cryo', model = 'w_vg_pistol50_cryo', kind = 'p', fx = { vec3(0.0973, 0.0000, 0.0043), vec3(0.1580, 0.0000, 0.0043) }, sp = { { p = 'fan_s', at = vec3(0.0349, 0.0185, 0.0445), ax = 'y', w = 420.0 }, { p = 'fan_s', at = vec3(0.0349, -0.0185, 0.0445), ax = 'y', w = -420.0 } } },
        { t = 'sugar', model = 'w_vg_pistol50_sugar', kind = 'p', fx = { vec3(0.1776, 0.0000, 0.0919) }, sp = { { p = 'lolly_s', at = vec3(0.1776, 0.0000, 0.0919), ax = 'z', w = 90.0 } } },
    } },
    { weapon = 'WEAPON_COMBATPDW', label = 'Combat PDW', class = 'SMGs', skins = {
        { t = 'heirloom', model = 'w_vg_combatpdw_heirloom', kind = 'l', fx = {  }, sp = {  } },
        { t = 'crew', model = 'w_vg_combatpdw_crew', kind = 'l', fx = {  }, sp = { { p = 'beacon', at = vec3(-0.0830, 0.0000, 0.0876), ax = 'z', w = 200.0 } } },
        { t = 'coin', model = 'w_vg_combatpdw_coin', kind = 'l', fx = {  }, sp = { { p = 'coin', at = vec3(0.2760, 0.0000, 0.1037), ax = 'z', w = 160.0 } } },
        { t = 'boiler', model = 'w_vg_combatpdw_boiler', kind = 'l', fx = { vec3(0.2190, 0.0000, 0.1106) }, sp = { { p = 'gear', at = vec3(0.0010, 0.0242, 0.0450), ax = 'y', w = 80.0 }, { p = 'gear2', at = vec3(0.0285, 0.0242, 0.0505), ax = 'y', w = -133.0 }, { p = 'gear', at = vec3(0.0010, -0.0242, 0.0450), ax = 'y', w = -80.0 }, { p = 'gear2', at = vec3(0.0285, -0.0242, 0.0505), ax = 'y', w = 133.0 } } },
        { t = 'gala', model = 'w_vg_combatpdw_gala', kind = 'l', fx = { vec3(0.1740, 0.0000, 0.0920) }, sp = { { p = 'star', at = vec3(0.2740, 0.0000, 0.1160), ax = 'z', w = 60.0 } } },
    } },
    { weapon = 'WEAPON_ASSAULTSMG', label = 'Assault SMG', class = 'SMGs', skins = {
        { t = 'field', model = 'w_vg_assaultsmg_field', kind = 'l', fx = {  }, sp = {  } },
        { t = 'rally', model = 'w_vg_assaultsmg_rally', kind = 'l', fx = { vec3(0.2400, 0.0150, 0.0430), vec3(0.2400, -0.0150, 0.0430) }, sp = {  } },
        { t = 'sunken', model = 'w_vg_assaultsmg_sunken', kind = 'l', fx = { vec3(0.2050, 0.0000, 0.0680) }, sp = { { p = 'fish', at = vec3(0.2030, 0.0000, 0.0699), ax = 'z', w = 70.0 } } },
        { t = 'ossuary', model = 'w_vg_assaultsmg_ossuary', kind = 'l', fx = { vec3(0.1860, 0.0000, 0.1030) }, sp = { { p = 'wisp', at = vec3(0.2045, 0.0000, 0.0480), ax = 'x', w = 110.0 } } },
        { t = 'ember', model = 'w_vg_assaultsmg_ember', kind = 'l', fx = { vec3(0.2025, 0.0000, 0.0700), vec3(0.2860, 0.0000, 0.0604) }, sp = { { p = 'runes', at = vec3(0.2055, 0.0000, 0.0480), ax = 'x', w = -55.0 } } },
    } },
    { weapon = 'WEAPON_BULLPUPRIFLE', label = 'Bullpup Rifle', class = 'Rifles', skins = {
        { t = 'field', model = 'w_vg_bullpuprifle_field', kind = 'l', fx = {  }, sp = {  } },
        { t = 'rally', model = 'w_vg_bullpuprifle_rally', kind = 'l', fx = { vec3(0.2800, 0.0270, 0.0250), vec3(0.2800, -0.0270, 0.0250) }, sp = {  } },
        { t = 'sunken', model = 'w_vg_bullpuprifle_sunken', kind = 'l', fx = { vec3(0.1900, 0.0000, 0.0740) }, sp = { { p = 'fish', at = vec3(0.1660, 0.0000, 0.0780), ax = 'z', w = 70.0 } } },
        { t = 'cryo', model = 'w_vg_bullpuprifle_cryo', kind = 'l', fx = { vec3(0.1720, 0.0000, 0.0140), vec3(0.2260, 0.0000, 0.0140) }, sp = { { p = 'fan', at = vec3(-0.1150, 0.0225, 0.0425), ax = 'y', w = 420.0 }, { p = 'fan', at = vec3(-0.1150, -0.0225, 0.0425), ax = 'y', w = -420.0 } } },
        { t = 'sugar', model = 'w_vg_bullpuprifle_sugar', kind = 'l', fx = { vec3(0.2380, 0.0000, 0.0990) }, sp = { { p = 'lolly', at = vec3(0.2380, 0.0000, 0.0990), ax = 'z', w = 90.0 } } },
    } },
    { weapon = 'WEAPON_SPECIALCARBINE', label = 'Special Carbine', class = 'Rifles', skins = {
        { t = 'field', model = 'w_vg_specialcarbine_field', kind = 'l', fx = {  }, sp = {  } },
        { t = 'rally', model = 'w_vg_specialcarbine_rally', kind = 'l', fx = { vec3(0.3600, 0.0280, 0.0270), vec3(0.3600, -0.0280, 0.0270) }, sp = {  } },
        { t = 'sunken', model = 'w_vg_specialcarbine_sunken', kind = 'l', fx = { vec3(0.2300, 0.0000, 0.0820) }, sp = { { p = 'fish', at = vec3(0.1900, 0.0000, 0.1102), ax = 'z', w = 70.0 } } },
        { t = 'cryo', model = 'w_vg_specialcarbine_cryo', kind = 'l', fx = { vec3(0.2000, 0.0000, 0.0160), vec3(0.2900, 0.0000, 0.0160) }, sp = { { p = 'fan', at = vec3(-0.0200, 0.0225, 0.0480), ax = 'y', w = 420.0 }, { p = 'fan', at = vec3(-0.0200, -0.0225, 0.0480), ax = 'y', w = -420.0 } } },
        { t = 'sugar', model = 'w_vg_specialcarbine_sugar', kind = 'l', fx = { vec3(0.3180, 0.0000, 0.1070) }, sp = { { p = 'lolly', at = vec3(0.3180, 0.0000, 0.1070), ax = 'z', w = 90.0 } } },
    } },
    { weapon = 'WEAPON_BULLPUPRIFLE_MK2', label = 'Bullpup Rifle Mk II', class = 'Rifles', skins = {
        { t = 'heirloom', model = 'w_vg_bullpuprifle_mk2_heirloom', kind = 'l', fx = {  }, sp = {  } },
        { t = 'crew', model = 'w_vg_bullpuprifle_mk2_crew', kind = 'l', fx = {  }, sp = { { p = 'beacon', at = vec3(-0.2630, 0.0000, 0.0779), ax = 'z', w = 200.0 } } },
        { t = 'coin', model = 'w_vg_bullpuprifle_mk2_coin', kind = 'l', fx = {  }, sp = { { p = 'coin', at = vec3(0.2660, 0.0000, 0.0956), ax = 'z', w = 160.0 } } },
        { t = 'ossuary', model = 'w_vg_bullpuprifle_mk2_ossuary', kind = 'l', fx = { vec3(0.2660, 0.0000, 0.1186) }, sp = { { p = 'wisp', at = vec3(0.2020, 0.0000, 0.0430), ax = 'x', w = 110.0 } } },
        { t = 'ember', model = 'w_vg_bullpuprifle_mk2_ember', kind = 'l', fx = { vec3(0.1700, 0.0000, 0.0800), vec3(0.4400, 0.0000, 0.0611) }, sp = { { p = 'runes', at = vec3(0.2180, 0.0000, 0.0430), ax = 'x', w = -55.0 } } },
    } },
    { weapon = 'WEAPON_SPECIALCARBINE_MK2', label = 'Special Carbine Mk II', class = 'Rifles', skins = {
        { t = 'heirloom', model = 'w_vg_specialcarbine_mk2_heirloom', kind = 'l', fx = {  }, sp = {  } },
        { t = 'crew', model = 'w_vg_specialcarbine_mk2_crew', kind = 'l', fx = {  }, sp = { { p = 'beacon', at = vec3(-0.0730, 0.0000, 0.1130), ax = 'z', w = 200.0 } } },
        { t = 'coin', model = 'w_vg_specialcarbine_mk2_coin', kind = 'l', fx = {  }, sp = { { p = 'coin', at = vec3(0.3560, 0.0000, 0.0970), ax = 'z', w = 160.0 } } },
        { t = 'ossuary', model = 'w_vg_specialcarbine_mk2_ossuary', kind = 'l', fx = { vec3(0.3560, 0.0000, 0.1200) }, sp = { { p = 'wisp', at = vec3(0.2425, 0.0000, 0.0470), ax = 'x', w = 110.0 } } },
        { t = 'ember', model = 'w_vg_specialcarbine_mk2_ember', kind = 'l', fx = { vec3(0.1925, 0.0000, 0.0880), vec3(0.4900, 0.0000, 0.0611) }, sp = { { p = 'runes', at = vec3(0.2675, 0.0000, 0.0470), ax = 'x', w = -55.0 } } },
    } },
    { weapon = 'WEAPON_PISTOL_MK2', label = 'Pistol Mk II', class = 'Pistols', skins = {
        { t = 'heirloom', model = 'w_vg_pistol_mk2_heirloom', kind = 'p', fx = {  }, sp = {  } },
        { t = 'crew', model = 'w_vg_pistol_mk2_crew', kind = 'p', fx = {  }, sp = { { p = 'beacon_s', at = vec3(-0.0384, 0.0000, 0.0580), ax = 'z', w = 200.0 } } },
        { t = 'coin', model = 'w_vg_pistol_mk2_coin', kind = 'p', fx = {  }, sp = { { p = 'coin_s', at = vec3(0.1271, 0.0000, 0.0708), ax = 'z', w = 160.0 } } },
        { t = 'cryo', model = 'w_vg_pistol_mk2_cryo', kind = 'p', fx = { vec3(0.0822, 0.0000, 0.0043), vec3(0.1236, 0.0000, 0.0043) }, sp = { { p = 'fan_s', at = vec3(0.0164, 0.0160, 0.0380), ax = 'y', w = 420.0 }, { p = 'fan_s', at = vec3(0.0164, -0.0160, 0.0380), ax = 'y', w = -420.0 } } },
        { t = 'sugar', model = 'w_vg_pistol_mk2_sugar', kind = 'p', fx = { vec3(0.1346, 0.0000, 0.0799) }, sp = { { p = 'lolly_s', at = vec3(0.1346, 0.0000, 0.0799), ax = 'z', w = 90.0 } } },
    } },
    { weapon = 'WEAPON_MICROSMG', label = 'Micro SMG', class = 'SMGs', skins = {
        { t = 'heirloom', model = 'w_vg_microsmg_heirloom', kind = 'l', fx = {  }, sp = {  } },
        { t = 'crew', model = 'w_vg_microsmg_crew', kind = 'l', fx = {  }, sp = { { p = 'beacon', at = vec3(-0.0730, 0.0000, 0.0790), ax = 'z', w = 200.0 } } },
        { t = 'coin', model = 'w_vg_microsmg_coin', kind = 'l', fx = {  }, sp = { { p = 'coin', at = vec3(0.1160, 0.0000, 0.0997), ax = 'z', w = 160.0 } } },
        { t = 'cryo', model = 'w_vg_microsmg_cryo', kind = 'l', fx = { vec3(0.1400, 0.0000, 0.0300), vec3(0.1400, 0.0000, 0.0300) }, sp = { { p = 'fan', at = vec3(-0.0150, 0.0215, 0.0460), ax = 'y', w = 420.0 }, { p = 'fan', at = vec3(-0.0150, -0.0215, 0.0460), ax = 'y', w = -420.0 } } },
        { t = 'sugar', model = 'w_vg_microsmg_sugar', kind = 'l', fx = { vec3(0.1280, 0.0000, 0.1070) }, sp = { { p = 'lolly', at = vec3(0.1280, 0.0000, 0.1070), ax = 'z', w = 90.0 } } },
    } },
    { weapon = 'WEAPON_SMG', label = 'SMG', class = 'SMGs', skins = {
        { t = 'field', model = 'w_vg_smg_field', kind = 'l', fx = {  }, sp = {  } },
        { t = 'rally', model = 'w_vg_smg_rally', kind = 'l', fx = { vec3(0.3200, 0.0260, 0.0320), vec3(0.3200, -0.0260, 0.0320) }, sp = {  } },
        { t = 'sunken', model = 'w_vg_smg_sunken', kind = 'l', fx = { vec3(0.2150, 0.0000, 0.0770) }, sp = { { p = 'fish', at = vec3(0.1850, 0.0000, 0.0888), ax = 'z', w = 70.0 } } },
        { t = 'boiler', model = 'w_vg_smg_boiler', kind = 'l', fx = { vec3(0.2225, 0.0000, 0.1088) }, sp = { { p = 'gear', at = vec3(0.0110, 0.0222, 0.0460), ax = 'y', w = 80.0 }, { p = 'gear2', at = vec3(0.0385, 0.0222, 0.0515), ax = 'y', w = -133.0 }, { p = 'gear', at = vec3(0.0110, -0.0222, 0.0460), ax = 'y', w = -80.0 }, { p = 'gear2', at = vec3(0.0385, -0.0222, 0.0515), ax = 'y', w = 133.0 } } },
        { t = 'gala', model = 'w_vg_smg_gala', kind = 'l', fx = { vec3(0.1850, 0.0000, 0.0870) }, sp = { { p = 'star', at = vec3(0.2640, 0.0000, 0.1028), ax = 'z', w = 60.0 } } },
    } },
    { weapon = 'WEAPON_ADVANCEDRIFLE', label = 'Advanced Rifle', class = 'Rifles', skins = {
        { t = 'heirloom', model = 'w_vg_advancedrifle_heirloom', kind = 'l', fx = {  }, sp = {  } },
        { t = 'crew', model = 'w_vg_advancedrifle_crew', kind = 'l', fx = {  }, sp = { { p = 'beacon', at = vec3(-0.2830, 0.0000, 0.0799), ax = 'z', w = 200.0 } } },
        { t = 'coin', model = 'w_vg_advancedrifle_coin', kind = 'l', fx = {  }, sp = { { p = 'coin', at = vec3(0.2960, 0.0000, 0.0789), ax = 'z', w = 160.0 } } },
        { t = 'boiler', model = 'w_vg_advancedrifle_boiler', kind = 'l', fx = { vec3(0.2885, 0.0000, 0.0919) }, sp = { { p = 'gear', at = vec3(-0.0340, 0.0262, 0.0445), ax = 'y', w = 80.0 }, { p = 'gear2', at = vec3(-0.0065, 0.0262, 0.0500), ax = 'y', w = -133.0 }, { p = 'gear', at = vec3(-0.0340, -0.0262, 0.0445), ax = 'y', w = -80.0 }, { p = 'gear2', at = vec3(-0.0065, -0.0262, 0.0500), ax = 'y', w = 133.0 } } },
        { t = 'gala', model = 'w_vg_advancedrifle_gala', kind = 'l', fx = { vec3(0.2710, 0.0000, 0.0800) }, sp = { { p = 'star', at = vec3(0.2940, 0.0000, 0.0859), ax = 'z', w = 60.0 } } },
    } },
}
