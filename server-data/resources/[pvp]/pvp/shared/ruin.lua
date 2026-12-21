-- Modo Ruína: mundo aberto com a identidade do Clutch. Safe zones com NPCs (armas, garagem, stand de carros na MAIN,
-- teleporte, lobby e Farm Zone), stashes, inventário de 40 kg que fica numa mala no chão quando se morre fora de uma
-- safe zone, contentor protegido de 25 kg, atalhos 1–7 (armas), mercado entre jogadores, squads e zombies na Farm Zone.
-- Quem morre fora de uma safe zone fica no chão DownSeconds e os outros podem revistá-lo (E no corpo).
-- Os carros não são itens: compram-se no stand e ficam na garagem do jogador (nunca se perdem).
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
    RespawnSeconds = 4,     -- morrer numa safe zone ou na Farm Zone: renasce logo a seguir
    DownSeconds = 30,       -- morrer fora de uma safe zone: fica no chão este tempo (sem câmara) e depois E para renascer
    DownMaxSeconds = 180,   -- renasce sozinho se ao fim disto ainda não carregou no E
    RobSeconds = 5,         -- barra de revistar um corpo (o inventário do morto; o contentor protegido nunca)
    RobRange = 3.0,         -- metros até ao corpo para revistar
    BagSeconds = 180,       -- a mala de quem sai do jogo no chão ou em combate fica no chão este tempo
    Plate = 'CLUTCH',       -- matrícula dos carros grátis da garagem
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
    -- zones = só nessas safe zones (sem zones = em todas).
    Npcs = {
        { role = 'armas', label = 'ARMAS', model = 's_m_y_ammucity_01', angle = 20, dist = 7 },
        { role = 'stand', label = 'STAND', model = 'cs_fbisuit_01', angle = 50, dist = 9, zones = { 'main' } },
        { role = 'carros', label = 'GARAGEM', model = 's_m_m_autoshop_01', angle = 80, dist = 7 },
        { role = 'teleportar', label = 'TELEPORTAR', model = 's_m_y_pilot_01', angle = 140, dist = 7 },
        { role = 'enterzone', label = 'FARM ZONE', model = 's_m_y_blackops_01', angle = 200, dist = 7 },
        { role = 'lobby', label = 'LOBBY', model = 's_m_m_ciasec_01', angle = 300, dist = 7 },
    },
    FarmNpc = { role = 'leavezone', label = 'SAIR DA FARM ZONE', model = 's_m_y_blackops_01', angle = 196, dist = 4 },

    -- Garagem (NPC GARAGEM de cada safe zone): os carros comprados no stand ficam gravados em pvp_ruin_vehicles e
    -- nunca se perdem. Tirar um carro apaga o que estiver no mundo com a mesma matrícula e cria-o junto do NPC, de graça.
    -- Os carros grátis aparecem sempre (só um de cada vez por jogador). Ao sair da Ruína ou ir para a Farm Zone, os
    -- carros do jogador desaparecem do mundo (continuam na garagem).
    Garage = {
        Cooldown = 10,      -- segundos entre carros tirados da garagem
        Range = 4.0,        -- metros até ao NPC para abrir a garagem
        Free = { { 'revolter', 'Revolter' }, { 'bf400', 'BF400' } },
    },

    -- Stand (NPC STAND, só na MAIN): pré-visualização sentado no carro (setas para trocar), test drive num mundo só
    -- do jogador e compra. Carros a dinheiro (preço base / MoneyDivisor, a conta 'money' do ESX) e VIP a Coins do Clutch.
    -- Só modelos do GTA normal que existem no sv_enforceGameBuild (3258), sem armas, sem voar e sem mais blindagem que o
    -- Kuruma Blindado. O client esconde qualquer modelo que o jogo não tenha (nunca aparece um carro invisível).
    Stand = {
        Zone = 'main',
        Range = 4.0,
        MoneyDivisor = 1000,
        Cooldown = 5,       -- segundos entre compras
        TestSeconds = 60,   -- duração do test drive
        Categories = {
            { label = 'CARROS A DINHEIRO', coin = 'money', cars = {
                { 'riata', 'Riata', 1000000 }, { 'manchez', 'Manchez', 1500000 }, { 'cypher', 'Cypher', 2500000 },
                { 'pariah', 'Pariah', 2500000 }, { 'jester', 'Jester', 2500000 }, { 'jester4', 'Jester RR', 2500000 },
                { 'rhinehart', 'Rhinehart', 5000000 }, { 'jugular', 'Jugular', 5000000 }, { 'kuruma', 'Kuruma', 5000000 },
                { 'toros', 'Toros', 6000000 }, { 'dubsta2', 'Dubsta', 6000000 }, { 'novak', 'Novak', 6000000 },
                { 'rebla', 'Rebla', 6000000 }, { 'schafter6', 'Schafter', 10000000 }, { 'xls2', 'XLS', 12000000 },
                { 'jubilee', 'Jubilee', 15000000 }, { 'baller8', 'Baller', 15000000 }, { 'dukes2', 'Duke', 17000000 },
                { 'kuruma2', 'Kuruma Blindado', 20000000 },
            } },
            { label = 'VIP 1000', coin = 'coins', cars = {
                { 'bati', 'Bati 801', 1000 }, { 'sultanrs', 'Sultan RS', 1000 }, { 'manchez2', 'Manchez Scout', 1000 },
                { 'hakuchou2', 'Hakuchou Drag', 1000 }, { 'shinobi', 'Shinobi', 1000 },
            } },
            { label = 'VIP 1500', coin = 'coins', cars = {
                { 'vectre', 'Vectre', 1500 }, { 'euros', 'Euros', 1500 }, { 'elegy', 'Elegy Retro Custom', 1500 },
            } },
            { label = 'VIP 2500', coin = 'coins', cars = {
                { 'baller7', 'Baller ST', 2500 }, { 'iwagen', 'I-Wagen', 2500 }, { 'astron', 'Astron', 2500 },
                { 'granger2', 'Granger 3600LX', 2500 },
            } },
            { label = 'EXCLUSIVOS', coin = 'coins', cars = {
                { 'ignus', 'Ignus', 1000000 }, { 'zeno', 'Zeno', 1000000 },
            } },
        },
    },

    -- Zombies (só na Farm Zone, criados em cada client).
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
    -- Vende-se à loja por metade do preço.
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
    -- Mercado: o que se pode anunciar e o preço máximo de cada oferta (uma oferta = 1 unidade).
    Market = {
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
        { 'weapon_compactrifle', 0.2 }, { 'weapon_assaultrifle', 0.2 }, { 'weapon_advancedrifle', 0.2 }, { 'weapon_gusenberg', 0.2 },
        { 'weapon_carbinerifle', 0.2 }, { 'weapon_bullpuprifle', 0.2 }, { 'weapon_specialcarbine', 0.15 },
        { 'weapon_carbinerifle_mk2', 0.15 }, { 'weapon_specialcarbine_mk2', 0.1 }, { 'weapon_bullpuprifle_mk2', 0.1 },
        { 'weapon_heavyrifle', 0.1 }, { 'weapon_tacticalrifle', 0.1 },
        { 'weapon_mg', 0.005 }, { 'weapon_combatmg', 0.005 }, { 'weapon_combatmg_mk2', 0.005 },
    },
}

Ruin = Ruin or {}
local R = Config.Ruin

-- Catálogo: Ruin.Items[nome] = { name, label, type = 'weapon', weight, price (loja, ou nil), maxPrice (mercado,
-- ou nil), order }. Ruin.ItemList segue a ordem da loja (é a ordem dos itens no inventário).
Ruin.Items, Ruin.ItemList = {}, {}
local function addItem(name, label, kind, price, weight)
    assert(not Ruin.Items[name], 'item repetido na Ruína: ' .. name)
    local it = { name = name, label = label, type = kind, price = price, weight = weight, order = #Ruin.ItemList + 1 }
    Ruin.Items[name] = it
    Ruin.ItemList[#Ruin.ItemList + 1] = it
end
for _, w in ipairs(R.Weapons) do addItem(w[1], w[2], 'weapon', w[3], w[4]) end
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

--- Loja de armas: os itens com preço, pela ordem da lista.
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

--- O NPC def existe na safe zone zoneId? (sem zones = em todas)
function Ruin.NpcInZone(def, zoneId)
    if type(def.zones) ~= 'table' then return true end
    for _, id in ipairs(def.zones) do if id == zoneId then return true end end
    return false
end

-- Stand: Ruin.Stand[i] = { label, coin, cars = { { model, label, price, coin } } }. Os preços a dinheiro já vêm
-- divididos por MoneyDivisor.
Ruin.Stand = {}
do
    local S = R.Stand
    for _, c in ipairs(S.Categories) do
        local cars = {}
        for _, v in ipairs(c.cars) do
            local price = c.coin == 'money' and math.max(1, math.floor(v[3] / S.MoneyDivisor)) or v[3]
            cars[#cars + 1] = { model = v[1], label = v[2], price = price, coin = c.coin }
        end
        if #cars > 0 then Ruin.Stand[#Ruin.Stand + 1] = { label = c.label, coin = c.coin, cars = cars } end
    end
end

--- Carro do stand pela categoria e posição (índices a partir de 1), ou nil.
function Ruin.StandCar(cat, idx)
    local c = Ruin.Stand[math.tointeger(tonumber(cat)) or 0]
    return c and c.cars[math.tointeger(tonumber(idx)) or 0] or nil
end

--- Carro grátis da garagem pelo modelo, ou nil.
function Ruin.FreeCar(model)
    for _, v in ipairs(R.Garage.Free) do if v[1] == model then return { model = v[1], label = v[2] } end end
    return nil
end

-- Auto-testes
assert(#Ruin.ShopItems('weapons') == 34 and #Ruin.ShopItems('vehicles') == 0 and #Ruin.MarketList == 30)
assert(Ruin.Items.weapon_sniperrifle.maxPrice == 300000 and Ruin.Items.weapon_sniperrifle.price == nil and Ruin.Items.weapon_rpg.maxPrice == 1250000)
assert(Ruin.Weight({ weapon_pistol = 2, weapon_mg = 1 }) == 6)
assert(Ruin.SafeZoneAt(-599.0, -1121.0).id == 'main' and Ruin.SafeZoneAt(0.0, 0.0) == nil and Ruin.SafeZoneAt(-599.0 + 99.0, -1121.67).id == 'main')
assert(Ruin.RespawnFor(2749.0, 3472.0).id == 'paleto' and Ruin.RespawnFor(368.0, -2124.0).id == 'main')
assert(Ruin.StandCar(1, 1).model == 'riata' and Ruin.StandCar(1, 1).price == 1000 and Ruin.StandCar(1, 19).price == 20000)
assert(#Ruin.Stand == 5 and Ruin.StandCar(2, 1).model == 'bati' and Ruin.StandCar(2, 1).price == 1000 and Ruin.StandCar(5, 2).price == 1000000)
do -- nenhum carro repetido no stand
    local seen = {}
    for _, c in ipairs(Ruin.Stand) do
        for _, car in ipairs(c.cars) do
            assert(not seen[car.model], 'carro repetido no stand: ' .. car.model)
            seen[car.model] = true
        end
    end
end
assert(Ruin.StandCar(1, 20) == nil and Ruin.StandCar('x', 1) == nil and Ruin.FreeCar('bf400') and not Ruin.FreeCar('riata'))
assert(Ruin.NpcInZone(Ruin.NpcRoles.stand, 'main') and not Ruin.NpcInZone(Ruin.NpcRoles.stand, 'paleto') and Ruin.NpcInZone(Ruin.NpcRoles.carros, 'ikea'))
assert(Ruin.LootItem(0) == 'weapon_pistol' and Ruin.LootItem(0.999999) == 'weapon_combatmg_mk2')
