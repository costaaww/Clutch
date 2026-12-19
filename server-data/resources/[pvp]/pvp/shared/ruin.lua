-- Modo Ruína: porte do modo extinction da LATINOS (o servidor antigo do Antonio) com a identidade do Clutch.
-- Os mesmos ecrãs, abas, fluxos, preços, NPCs e teclas: safe zones com NPCs (armas, carros, teleporte, lobby e Farm
-- Zone), stashes, inventário de 40 kg que fica numa mala no chão quando se morre fora de uma safe zone, contentor
-- protegido de 25 kg, atalhos 1–7, mercado entre jogadores, squads e zombies na Farm Zone.
-- Config.Ruin é usado no servidor (que decide tudo) e no client (zonas, NPCs, stashes, zombies e textos).
-- Por agora só a staff entra (StaffOnly). Os avisos são sempre os nativos do GTA (feed, ajuda e textos 3D).
Config.Ruin = {
    Enabled = true,
    StaffOnly = true,       -- só Admin.IsMod entra (o botão do Jogar só aparece à staff)
    Bucket = 7777,          -- routing bucket do mundo da Ruína (todos juntos, sem população do GTA)
    FarmBucket = 7778,      -- Farm Zone: os zombies e quem está a farmar ficam à parte do PvP
    StartPoints = 5000,     -- points da primeira entrada
    MaxWeight = 40,         -- kg do inventário (perde-se ao morrer fora de uma safe zone)
    MaxProtected = 25,      -- kg do contentor protegido (nunca se perde)
    FastSlots = 7,          -- atalhos 1–7 (a mesma arma pode estar em vários)
    SquadMax = 4,           -- jogadores por squad dentro da Ruína
    CrewMax = 15,           -- membros por crew (as crews ficam gravadas; na mesma crew há fogo amigo e não há blips)
    CrewName = { Min = 3, Max = 20 }, -- caracteres no nome de uma crew
    CrewInviteMinutes = 10, -- um convite para uma crew vale este tempo
    SafeRadius = 100.0,
    ExitInvincible = 5,     -- segundos invencível (meio transparente) ao sair de uma safe zone
    CombatSeconds = 5,      -- depois de disparar fora de uma safe zone: não se guarda nada no contentor protegido
    RespawnSeconds = 4,     -- câmara da morte e depois renasce na safe zone mais perto (MAIN ou PALETO)
    BagSeconds = 180,       -- a mala de quem morre fica no chão este tempo
    VehicleCooldown = 15,   -- segundos entre veículos tirados dos atalhos
    StoreCooldown = 5,      -- segundos depois de guardar um veículo (K)
    StoreMaxSpeed = 45.0,   -- km/h: acima disto não se guarda o veículo
    Plate = 'CLUTCH',
    Discord = nil,          -- convite do Discord no ícone da barra lateral do inventário (nil = sem ícone)
    LootPerMinute = 15,     -- zombies vasculhados por minuto, no máximo (aparece 1 a cada 5 s)
    StaffKey = 'F9',        -- menu da staff na Ruína (noclip, spectate, dar points e itens...)

    -- Chat da Ruína (tecla T): só existe aqui; no lobby, no veto e nas partidas não há chat.
    Chat = { MaxLength = 200, Cooldown = 800 },

    -- Mapa do teleporte, desenhado no client com a altura do terreno e a água do próprio jogo (sem imagens).
    -- Uma célula a cada Step metros; LevelStep metros por cor de relevo.
    Map = { MinX = -4200, MaxX = 4600, MinY = -4400, MaxY = 8600, Step = 40, LevelStep = 13 },

    -- Safe zones (raio SafeRadius): invencível, sem dano entre jogadores, com NPCs e stash. A primeira é o spawn.
    SafeZones = {
        { id = 'main', label = 'MAIN', x = -599.0378, y = -1121.6660, z = 22.3242, h = 270.4838 },
        { id = 'paleto', label = 'PALETO', x = 122.5950, y = 6628.3989, z = 31.9234, h = 0.0 },
        { id = 'ikea', label = 'IKEA', x = 2749.2141, y = 3472.3035, z = 55.6794, h = 0.0 },
        { id = 'rancho', label = 'RANCHO', x = 368.3007, y = -2124.2732, z = 16.2249, h = 0.0 },
    },
    RespawnZones = { 'main', 'paleto' }, -- quem morre renasce na mais perto destas
    -- Stashes (caixa de munições no chão): cada jogador tem o seu, igual em todas.
    Stashes = {
        { x = -577.6533, y = -1126.619, z = 22.3725 },
        { x = 367.5218, y = -2146.0977, z = 16.3451 },
        { x = 2764.9680, y = 3456.5742, z = 55.7468 },
        { x = 139.7254, y = 6608.9062, z = 31.8385 },
    },
    -- Farm Zone: entra-se pelo NPC de cada safe zone. Lá é-se invencível e aparecem zombies à volta.
    Farm = { x = -1282.9550, y = -1617.3717, z = 4.0928, h = 16.2585 },

    -- NPCs de cada safe zone. A posição por defeito é um ângulo e uma distância a partir do centro (o client procura
    -- chão livre ali perto). A staff muda-a com /ruina npc <papel> [reset] (fica em data/ruin_npcs.json).
    Npcs = {
        { role = 'armas', label = 'ARMAS', model = 's_m_y_ammucity_01', angle = 20, dist = 7 },
        { role = 'carros', label = 'CARROS', model = 's_m_m_autoshop_01', angle = 80, dist = 7 },
        { role = 'teleportar', label = 'TELEPORTAR', model = 's_m_y_pilot_01', angle = 140, dist = 7 },
        { role = 'enterzone', label = 'FARM ZONE', model = 's_m_y_blackops_01', angle = 200, dist = 7 },
        { role = 'lobby', label = 'LOBBY', model = 's_m_m_ciasec_01', angle = 300, dist = 7 },
    },
    FarmNpc = { role = 'leavezone', label = 'SAIR DA FARM ZONE', model = 's_m_y_blackops_01', angle = 196, dist = 4 },

    -- Zombies (só na Farm Zone, criados em cada client). Classes e taxas iguais às da LATINOS.
    Zombies = {
        SpawnWait = 5000, Max = 29, MinDst = 3, MaxDst = 5, Ahead = 40.0, Despawn = 100.0,
        Damage = 5, AttackEvery = 2000, AttackDist = 1.5, AttackDistVehicle = 3.5, LootDist = 7.0,
        Classes = {
            { id = 'normal', rate = 1.40, health = 200, headshot = true, clipset = 'move_m@drunk@verydrunk',
                models = { 'a_m_y_downtown_01', 'a_m_y_acult_02', 'a_m_m_skidrow_01', 'a_m_y_genstreet_01' } },
            { id = 'armored', rate = 0.35, health = 200, headshot = false, clipset = 'move_m@drunk@verydrunk',
                models = { 's_m_y_cop_01', 's_m_y_swat_01', 's_m_m_armoured_01' } },
            { id = 'infected', rate = 0.15, health = 100, headshot = true, fast = true, clipset = 'move_characters@orleans@core@',
                models = { 'a_m_m_hillbilly_02', 'a_m_o_acult_02' },
                object = { model = 'p_gasmask_s', bone = 31086, offset = { 0.0, 0.0, 0.0 }, rotation = { 0.0, -90.0, 180.0 } } },
            { id = 'grenadier', rate = 0.10, health = 200, headshot = true, clipset = 'move_m@drunk@verydrunk',
                models = { 's_m_m_doctor_01', 's_m_m_scientist_01' },
                object = { model = 'prop_gascyl_01a', bone = 24816, offset = { 0.15, -0.22, 0.0 }, rotation = { 0.0, 88.0, 6.0 } } },
        },
        Blood = { 'BigRunOverByVehicle', 'BigHitByVehicle', 'SCR_Dumpster', 'SCR_Torture', 'TD_SHOTGUN_FRONT_KILL', 'Burnt_Ped_Head_Torso' },
    },

    -- Armas da loja (nome do item = nome da arma em minúsculas): label, preço em points, peso em kg.
    -- Vende-se à loja por metade do preço. Os pesos são escolhidos por nós (na LATINOS estavam só na base de dados).
    Weapons = {
        { 'weapon_pistol', 'Pistol', 100, 1 }, { 'weapon_pistol_mk2', 'Pistol MK II', 200, 1 },
        { 'weapon_pistol50', 'Pistol .50', 600, 1 }, { 'weapon_revolver', 'Revolver', 1250, 1 },
        { 'weapon_revolver_mk2', 'Revolver MK II', 1500, 1 }, { 'weapon_minismg', 'Mini SMG', 2000, 2 },
        { 'weapon_microsmg', 'Micro SMG', 2100, 2 }, { 'weapon_tecpistol', 'Tec Pistol', 2100, 2 },
        { 'weapon_combatpdw', 'Combat PDW', 2500, 2 }, { 'weapon_smg', 'SMG', 2550, 2 },
        { 'weapon_smg_mk2', 'SMG MK II', 2625, 2 }, { 'weapon_assaultsmg', 'Assault SMG', 2625, 2 },
        { 'weapon_compactrifle', 'Compact Rifle', 3500, 3 }, { 'weapon_assaultrifle', 'Assault Rifle', 3500, 3 },
        { 'weapon_advancedrifle', 'Advanced Rifle', 4500, 3 }, { 'weapon_gusenberg', 'Gusenberg Sweeper', 4500, 3 },
        { 'weapon_carbinerifle', 'Carbine Rifle', 4500, 3 }, { 'weapon_bullpuprifle', 'Bullpup Rifle', 4900, 3 },
        { 'weapon_specialcarbine', 'Special Carbine', 4900, 3 }, { 'weapon_carbinerifle_mk2', 'Carbine MK II', 5250, 3 },
        { 'weapon_specialcarbine_mk2', 'Special Carbine MK II', 5250, 3 }, { 'weapon_bullpuprifle_mk2', 'Bullpup Rifle MK II', 5500, 3 },
        { 'weapon_heavyrifle', 'Heavy Rifle', 6250, 3 }, { 'weapon_tacticalrifle', 'Tactical Rifle', 7500, 3 },
        { 'weapon_mg', 'MG', 8000, 4 }, { 'weapon_combatmg', 'M60', 10000, 4 },
        { 'weapon_combatmg_mk2', 'M60 MK II', 11500, 4 }, { 'weapon_musket', 'Musket', 50000, 4 },
        { 'weapon_rpg', 'RPG', 60000, 5 }, { 'weapon_marksmanrifle', 'Marksman Rifle', 80000, 4 },
        { 'weapon_hominglauncher', 'Homing Launcher', 85000, 5 }, { 'weapon_marksmanrifle_mk2', 'Marksman Rifle MK II', 100000, 4 },
        { 'weapon_heavysniper', 'AWP', 250000, 4 }, { 'weapon_heavysniper_mk2', 'AWP MK II', 300000, 4 },
        { 'weapon_sniperrifle', 'Sniper Rifle', nil, 4 }, -- não está na loja: só no mercado
    },
    -- Veículos da loja (o item é o modelo): label e preço. Ocupam VehicleWeight kg.
    Vehicles = {
        { 'club', 'Club', 1000 }, { 'issi6', 'Issi', 1250 }, { 'brioso', 'Brioso', 1500 }, { 'revolter', 'Revolter', 2500 },
        { 'dominator4', 'Dominator', 2500 }, { 'brutus', 'Brutus', 2500 }, { 'deathbike', 'Deathbike', 2000 },
        { 'zr380', 'ZR380', 5000 }, { 'insurgent2', 'Insurgent', 70000 }, { 'dukes2', 'Duke', 50000 },
        { 'baller6', 'Baller', 75000 }, { 'vigilante', 'Vigilante', 75000 }, { 'scarab', 'Scarab', 100000 },
        { 'nightshark', 'Nightshark', 90000 }, { 'maverick', 'Maverick', 50000 }, { 'buzzard2', 'Buzzard', 75000 },
        { 'thruster', 'Thruster', 75000 }, { 'oppressor', 'Oppressor', 150000 }, { 'deluxo', 'Deluxo', 150000 },
        { 'oppressor2', 'Oppressor MK II', 250000 },
    },
    VehicleWeight = 5,

    -- Mercado: o que se pode anunciar e o preço máximo de cada oferta (uma oferta = 1 unidade).
    Market = {
        { 'club', 10000 }, { 'issi6', 12500 }, { 'brioso', 17500 }, { 'revolter', 50000 }, { 'deathbike', 100000 },
        { 'dominator4', 125000 }, { 'brutus', 150000 }, { 'zr380', 175000 }, { 'insurgent2', 200000 }, { 'dukes2', 250000 },
        { 'baller6', 275000 }, { 'vigilante', 300000 }, { 'scarab', 500000 }, { 'nightshark', 550000 }, { 'maverick', 700000 },
        { 'buzzard2', 1000000 }, { 'thruster', 1250000 }, { 'oppressor', 3000000 }, { 'deluxo', 3500000 },
        { 'weapon_pistol', 200 }, { 'weapon_pistol_mk2', 400 }, { 'weapon_pistol50', 750 }, { 'weapon_minismg', 900 },
        { 'weapon_microsmg', 1200 }, { 'weapon_tecpistol', 1200 }, { 'weapon_combatpdw', 1200 }, { 'weapon_smg', 1500 },
        { 'weapon_assaultsmg', 1750 }, { 'weapon_compactrifle', 1900 }, { 'weapon_assaultrifle', 2000 },
        { 'weapon_advancedrifle', 2500 }, { 'weapon_carbinerifle', 2500 }, { 'weapon_bullpuprifle', 3000 },
        { 'weapon_specialcarbine', 4000 }, { 'weapon_carbinerifle_mk2', 5000 }, { 'weapon_specialcarbine_mk2', 5500 },
        { 'weapon_bullpuprifle_mk2', 5500 }, { 'weapon_mg', 7000 }, { 'weapon_combatmg', 7500 }, { 'weapon_combatmg_mk2', 10000 },
        { 'weapon_musket', 100000 }, { 'weapon_sniperrifle', 300000 }, { 'weapon_rpg', 1250000 },
        { 'weapon_hominglauncher', 1750000 }, { 'weapon_heavysniper', 3000000 }, { 'weapon_heavysniper_mk2', 3500000 },
        { 'weapon_gusenberg', 3000000 }, { 'weapon_revolver', 3500000 }, { 'weapon_revolver_mk2', 3500000 },
    },

    -- Vasculhar um zombie: 2 em 3 vezes dá Points (LootPoints), senão um item sorteado por estas hipóteses.
    LootPoints = { 50, 500 },
    Loot = {
        { 'weapon_pistol', 10.0 }, { 'weapon_pistol_mk2', 10.0 }, { 'weapon_pistol50', 10.0 }, { 'weapon_revolver', 10.0 },
        { 'weapon_revolver_mk2', 7.0 }, { 'weapon_minismg', 7.205 }, { 'weapon_microsmg', 7.5 }, { 'weapon_tecpistol', 7.48 },
        { 'weapon_combatpdw', 7.0 }, { 'weapon_smg', 7.0 }, { 'weapon_smg_mk2', 7.0 }, { 'weapon_assaultsmg', 5.0 },
        { 'club', 0.7 }, { 'issi6', 0.5 }, { 'brioso', 0.5 }, { 'revolter', 0.4 }, { 'dominator4', 0.2 }, { 'brutus', 0.2 },
        { 'deathbike', 0.2 }, { 'zr380', 0.2 },
        { 'weapon_compactrifle', 0.2 }, { 'weapon_assaultrifle', 0.2 }, { 'weapon_advancedrifle', 0.2 }, { 'weapon_gusenberg', 0.2 },
        { 'weapon_carbinerifle', 0.2 }, { 'weapon_bullpuprifle', 0.2 }, { 'weapon_specialcarbine', 0.15 },
        { 'weapon_carbinerifle_mk2', 0.15 }, { 'weapon_specialcarbine_mk2', 0.1 }, { 'weapon_bullpuprifle_mk2', 0.1 },
        { 'weapon_heavyrifle', 0.1 }, { 'weapon_tacticalrifle', 0.1 },
        { 'weapon_mg', 0.005 }, { 'weapon_combatmg', 0.005 }, { 'weapon_combatmg_mk2', 0.005 },
    },
}

Ruin = Ruin or {}
local R = Config.Ruin

-- Catálogo: Ruin.Items[nome] = { name, label, type = 'weapon'|'vehicle', weight, price (loja, ou nil), maxPrice (mercado,
-- ou nil), order }. Ruin.ItemList segue a ordem da loja (é a ordem dos itens no inventário).
Ruin.Items, Ruin.ItemList = {}, {}
local function addItem(name, label, kind, price, weight)
    assert(not Ruin.Items[name], 'item repetido na Ruína: ' .. name)
    local it = { name = name, label = label, type = kind, price = price, weight = weight, order = #Ruin.ItemList + 1 }
    Ruin.Items[name] = it
    Ruin.ItemList[#Ruin.ItemList + 1] = it
end
for _, w in ipairs(R.Weapons) do addItem(w[1], w[2], 'weapon', w[3], w[4]) end
for _, v in ipairs(R.Vehicles) do addItem(v[1], v[2], 'vehicle', v[3], R.VehicleWeight) end
Ruin.MarketList = {}
for _, m in ipairs(R.Market) do
    local it = assert(Ruin.Items[m[1]], 'mercado: item desconhecido ' .. m[1])
    it.maxPrice = m[2]
    Ruin.MarketList[#Ruin.MarketList + 1] = it
end
Ruin.LootTotal = 0
for _, l in ipairs(R.Loot) do
    assert(Ruin.Items[l[1]], 'saque: item desconhecido ' .. l[1])
    Ruin.LootTotal = Ruin.LootTotal + l[2]
end

--- Loja de um tipo ('weapons' | 'vehicles'): os itens com preço, pela ordem da LATINOS.
function Ruin.ShopItems(shopType)
    local kind = shopType == 'vehicles' and 'vehicle' or 'weapon'
    local out = {}
    for _, it in ipairs(Ruin.ItemList) do
        if it.type == kind and it.price then out[#out + 1] = it end
    end
    return out
end

--- Peso (kg) de um inventário { [nome] = quantidade }.
function Ruin.Weight(inv)
    local w = 0
    for name, n in pairs(inv) do
        local it = Ruin.Items[name]
        if it then w = w + it.weight * n end
    end
    return w
end

--- Safe zone em (x, y), ou nil.
function Ruin.SafeZoneAt(x, y)
    local r2 = R.SafeRadius * R.SafeRadius
    for _, z in ipairs(R.SafeZones) do
        local dx, dy = x - z.x, y - z.y
        if dx * dx + dy * dy <= r2 then return z end
    end
    return nil
end

function Ruin.ZoneById(id)
    for _, z in ipairs(R.SafeZones) do if z.id == id then return z end end
    return nil
end

--- Ponto de renascer (MAIN ou PALETO) mais perto de (x, y).
function Ruin.RespawnFor(x, y)
    local best, bestD
    for _, id in ipairs(R.RespawnZones) do
        local z = Ruin.ZoneById(id)
        local d = (x - z.x) ^ 2 + (y - z.y) ^ 2
        if not bestD or d < bestD then best, bestD = z, d end
    end
    return best
end

--- Item sorteado pelas hipóteses de Config.Ruin.Loot. roll ∈ [0, 1) (math.random() no servidor).
function Ruin.LootItem(roll)
    local target, acc = roll * Ruin.LootTotal, 0
    for _, l in ipairs(R.Loot) do
        acc = acc + l[2]
        if target <= acc then return l[1] end
    end
    return R.Loot[#R.Loot][1]
end

Ruin.NpcRoles = {}
for _, n in ipairs(R.Npcs) do Ruin.NpcRoles[n.role] = n end

-- Auto-testes
assert(#Ruin.ShopItems('weapons') == 34 and #Ruin.ShopItems('vehicles') == 20 and #Ruin.MarketList == 49)
assert(Ruin.Items.weapon_sniperrifle.maxPrice == 300000 and Ruin.Items.weapon_sniperrifle.price == nil and Ruin.Items.oppressor2.maxPrice == nil)
assert(Ruin.Weight({ weapon_pistol = 2, weapon_mg = 1, club = 1 }) == 11)
assert(Ruin.SafeZoneAt(-599.0, -1121.0).id == 'main' and Ruin.SafeZoneAt(0.0, 0.0) == nil and Ruin.SafeZoneAt(-599.0 + 99.0, -1121.67).id == 'main')
assert(Ruin.RespawnFor(2749.0, 3472.0).id == 'paleto' and Ruin.RespawnFor(368.0, -2124.0).id == 'main')
assert(Ruin.LootItem(0) == 'weapon_pistol' and Ruin.LootItem(0.999999) == 'weapon_combatmg_mk2')
