-- Modo Ruína: mundo aberto partilhado com zombies, zonas seguras (bases) e zonas quentes.
-- Por agora só a staff o vê (Admin.IsMod). Sem matchmaking: entra-se pelo Jogar e aparece-se logo numa base.
-- Config.Ruin é usado no servidor (autoritário) e no client (só para mostrar zonas, marcadores e o HUD).
Config.Ruin = {
    Enabled = true,
    StaffOnly = true,        -- só Admin.IsMod pode entrar (o botão só aparece à staff)
    Bucket = 7777,           -- routing bucket do mundo da Ruína (todos juntos, sem população do GTA)
    CombatSeconds = 20,      -- depois de dar/levar um tiro de um jogador: não se pode sair nem abrir o cofre
    ProtectSeconds = 3,      -- ao sair de uma zona segura: invencível uns segundos (acaba se disparar)
    RespawnSeconds = 6,
    StartMoney = 500,
    StartKit = { bat = 1, bandage = 5 }, -- primeira entrada: vai para a mochila
    BagCapacity = 40.0,      -- kg (perde-se ao morrer fora das zonas seguras)
    PocketCapacity = 3.0,    -- kg (bolso protegido: fica sempre)
    StashCapacity = 400.0,   -- kg (cofre, só nas zonas seguras)
    DropSeconds = 300,       -- a mochila de quem morre fica no chão este tempo

    -- Zonas seguras: sem dano entre jogadores, sem zombies; loja e cofre. Spawn = centro.
    Bases = {
        { id = 'legion', label = 'Base Legion', x = 195.2, y = -933.9, z = 30.69, h = 145.0, r = 70.0 },
        { id = 'sandy', label = 'Base Sandy', x = 1853.6, y = 3686.5, z = 34.27, h = 210.0, r = 60.0 },
        { id = 'paleto', label = 'Base Paleto', x = -447.3, y = 6013.9, z = 31.72, h = 45.0, r = 60.0 },
    },
    -- Zonas quentes: PvP, mais zombies, saque e dinheiro a dobrar, caixas do céu.
    Hot = {
        { id = 'porto', label = 'Porto', x = 1000.0, y = -3050.0, r = 260.0 },
        { id = 'aeroporto', label = 'Aeroporto', x = -1250.0, y = -2850.0, r = 330.0 },
        { id = 'labs', label = 'Humane Labs', x = 3540.0, y = 3700.0, r = 220.0 },
        { id = 'zancudo', label = 'Zancudo', x = -2200.0, y = 3150.0, r = 420.0 },
    },
    HotMultiplier = 2,

    Zombies = {
        Models = { 'u_m_y_zombie_01', 'a_m_m_skidrow_01', 'a_m_m_tramp_01', 'a_f_m_tramp_01', 'a_m_o_tramp_01', 'a_m_y_methhead_01' },
        Near = 14, NearHot = 22,       -- zombies à volta de cada jogador (conta os de todos)
        SpawnMin = 45.0, SpawnMax = 85.0,
        Despawn = 140.0,
        Health = 260,                 -- 100 = morto (o GTA conta a vida dos peds a partir de 100)
        Aggro = 45.0,                 -- distância a que perseguem
        Money = { 6, 18 }, Xp = 10,   -- por zombie (a dobrar nas zonas quentes)
        LootChance = 0.35,
        MaxRewardsPerMinute = 45,
    },
    KillXp = 120, KillMoney = 150,   -- matar um jogador fora das zonas seguras

    Airdrop = { Interval = 600, Lifetime = 420, FirstAfter = 120 },

    -- Nível n precisa de Levels.Base * (n-1)^Levels.Exp de XP no total.
    Levels = { Base = 120, Exp = 1.6, Max = 50 },

    Ammo = {
        pistol = { label = 'Munições de pistola' },
        smg = { label = 'Munições de SMG' },
        shotgun = { label = 'Cartuchos' },
        rifle = { label = 'Munições de espingarda' },
    },

    -- kind: weapon | ammo | heal | armour | vehicle | junk. price 0 = não se vende na loja. sell = o que a loja paga.
    Items = {
        { id = 'bat', label = 'Taco', kind = 'weapon', weapon = 'WEAPON_BAT', icon = 'baseball_bat', weight = 1.5, price = 60, sell = 15, level = 1 },
        { id = 'machete', label = 'Machete', kind = 'weapon', weapon = 'WEAPON_MACHETE', icon = 'machete', weight = 1.5, price = 180, sell = 45, level = 2 },
        { id = 'pistol', label = 'Pistola', kind = 'weapon', weapon = 'WEAPON_PISTOL', ammo = 'pistol', icon = 'pistol', weight = 1.2, price = 450, sell = 110, level = 1 },
        { id = 'combatpistol', label = 'Pistola de combate', kind = 'weapon', weapon = 'WEAPON_COMBATPISTOL', ammo = 'pistol', icon = 'combat_pistol', weight = 1.2, price = 900, sell = 220, level = 4 },
        { id = 'heavypistol', label = 'Pistola pesada', kind = 'weapon', weapon = 'WEAPON_HEAVYPISTOL', ammo = 'pistol', icon = 'heavy_pistol', weight = 1.5, price = 1500, sell = 360, level = 7 },
        { id = 'microsmg', label = 'Micro SMG', kind = 'weapon', weapon = 'WEAPON_MICROSMG', ammo = 'smg', icon = 'micro_smg', weight = 2.5, price = 2200, sell = 520, level = 6 },
        { id = 'pdw', label = 'PDW de combate', kind = 'weapon', weapon = 'WEAPON_COMBATPDW', ammo = 'smg', icon = 'combat_pdw', weight = 3.0, price = 3600, sell = 860, level = 10 },
        { id = 'shotgun', label = 'Caçadeira', kind = 'weapon', weapon = 'WEAPON_PUMPSHOTGUN', ammo = 'shotgun', icon = 'pump_shotgun', weight = 3.5, price = 2800, sell = 650, level = 8 },
        { id = 'rifle', label = 'Espingarda de assalto', kind = 'weapon', weapon = 'WEAPON_ASSAULTRIFLE', ammo = 'rifle', icon = 'assault_rifle', weight = 4.0, price = 6500, sell = 1500, level = 14 },
        { id = 'carbine', label = 'Carabina', kind = 'weapon', weapon = 'WEAPON_CARBINERIFLE', ammo = 'rifle', icon = 'carbine_rifle', weight = 4.0, price = 8200, sell = 1900, level = 18 },
        { id = 'specialcarbine', label = 'Carabina especial', kind = 'weapon', weapon = 'WEAPON_SPECIALCARBINE', ammo = 'rifle', icon = 'special_carbine', weight = 4.2, price = 0, sell = 2600, level = 1 }, -- só no saque

        { id = 'ammo_pistol', label = 'Munições de pistola', kind = 'ammo', ammo = 'pistol', weight = 0.01, price = 2, sell = 0, level = 1, pack = 24 },
        { id = 'ammo_smg', label = 'Munições de SMG', kind = 'ammo', ammo = 'smg', weight = 0.01, price = 3, sell = 0, level = 6, pack = 30 },
        { id = 'ammo_shotgun', label = 'Cartuchos', kind = 'ammo', ammo = 'shotgun', weight = 0.03, price = 6, sell = 0, level = 8, pack = 16 },
        { id = 'ammo_rifle', label = 'Munições de espingarda', kind = 'ammo', ammo = 'rifle', weight = 0.015, price = 5, sell = 0, level = 14, pack = 30 },

        { id = 'bandage', label = 'Ligadura', kind = 'heal', heal = 25, duration = 2500, weight = 0.1, price = 40, sell = 8, level = 1 },
        { id = 'medkit', label = 'Kit médico', kind = 'heal', heal = 100, duration = 6000, weight = 0.6, price = 220, sell = 50, level = 3 },
        { id = 'armour_light', label = 'Colete leve', kind = 'armour', armour = 50, duration = 3000, weight = 2.0, price = 300, sell = 70, level = 2 },
        { id = 'armour_heavy', label = 'Colete pesado', kind = 'armour', armour = 100, duration = 4500, weight = 4.0, price = 900, sell = 200, level = 9 },

        { id = 'veh_faggio', label = 'Chave: Faggio', kind = 'vehicle', model = 'faggio', vtype = 'bike', weight = 0.1, price = 400, sell = 100, level = 1 },
        { id = 'veh_sanchez', label = 'Chave: Sanchez', kind = 'vehicle', model = 'sanchez', vtype = 'bike', weight = 0.1, price = 1500, sell = 350, level = 5 },
        { id = 'veh_rebel', label = 'Chave: Rebel', kind = 'vehicle', model = 'rebel2', vtype = 'automobile', weight = 0.1, price = 3000, sell = 700, level = 8 },
        { id = 'veh_mesa', label = 'Chave: Mesa', kind = 'vehicle', model = 'mesa3', vtype = 'automobile', weight = 0.1, price = 6000, sell = 1400, level = 15 },

        { id = 'scrap', label = 'Sucata', kind = 'junk', weight = 0.8, price = 0, sell = 12, level = 1 },
        { id = 'cables', label = 'Cabos', kind = 'junk', weight = 0.4, price = 0, sell = 25, level = 1 },
        { id = 'electronics', label = 'Peças eletrónicas', kind = 'junk', weight = 0.5, price = 0, sell = 60, level = 1 },
        { id = 'jewels', label = 'Joias', kind = 'junk', weight = 0.2, price = 0, sell = 150, level = 1 },
        { id = 'gold', label = 'Barra de ouro', kind = 'junk', weight = 1.0, price = 0, sell = 600, level = 1 },
    },

    -- Saque: { item, mín., máx., peso do sorteio }. "draws" = quantos itens sai de uma vez.
    Loot = {
        zombie = { draws = 1, list = {
            { 'ammo_pistol', 6, 18, 30 }, { 'bandage', 1, 2, 22 }, { 'scrap', 1, 2, 28 }, { 'cables', 1, 2, 16 },
            { 'electronics', 1, 1, 8 }, { 'ammo_smg', 8, 20, 8 }, { 'ammo_shotgun', 3, 8, 5 }, { 'jewels', 1, 1, 3 },
            { 'pistol', 1, 1, 2 }, { 'medkit', 1, 1, 2 },
        } },
        hot = { draws = 1, list = {
            { 'ammo_smg', 15, 30, 22 }, { 'ammo_rifle', 15, 30, 16 }, { 'ammo_shotgun', 6, 12, 10 }, { 'electronics', 1, 2, 18 },
            { 'jewels', 1, 2, 10 }, { 'medkit', 1, 1, 8 }, { 'armour_light', 1, 1, 6 }, { 'microsmg', 1, 1, 4 },
            { 'shotgun', 1, 1, 3 }, { 'gold', 1, 1, 2 }, { 'rifle', 1, 1, 1 },
        } },
        airdrop = { draws = 5, list = {
            { 'specialcarbine', 1, 1, 10 }, { 'rifle', 1, 1, 12 }, { 'pdw', 1, 1, 14 }, { 'armour_heavy', 1, 1, 14 },
            { 'ammo_rifle', 60, 120, 22 }, { 'ammo_smg', 60, 120, 18 }, { 'medkit', 2, 4, 18 }, { 'gold', 1, 3, 10 },
        } },
    },
}

Ruin = Ruin or {}
local R = Config.Ruin

Ruin.Items = {}
for _, it in ipairs(R.Items) do
    assert(not Ruin.Items[it.id], 'item repetido na Ruína: ' .. it.id)
    Ruin.Items[it.id] = it
    if it.ammo then assert(R.Ammo[it.ammo], 'munição desconhecida: ' .. it.ammo) end
end
for tier, t in pairs(R.Loot) do
    for _, e in ipairs(t.list) do assert(Ruin.Items[e[1]], ('saque %s: item %s não existe'):format(tier, e[1])) end
end
for id in pairs(R.StartKit) do assert(Ruin.Items[id], 'kit inicial: ' .. id) end

--- Zona em (x, y): 'safe' (base), 'hot' (zona quente) ou 'wild' (o resto), e a definição.
function Ruin.ZoneAt(x, y)
    for _, b in ipairs(R.Bases) do
        local dx, dy = x - b.x, y - b.y
        if dx * dx + dy * dy <= b.r * b.r then return 'safe', b end
    end
    for _, h in ipairs(R.Hot) do
        local dx, dy = x - h.x, y - h.y
        if dx * dx + dy * dy <= h.r * h.r then return 'hot', h end
    end
    return 'wild', nil
end

--- XP total para chegar ao nível n.
function Ruin.XpFor(level)
    if level <= 1 then return 0 end
    return math.floor(R.Levels.Base * (level - 1) ^ R.Levels.Exp + 0.5)
end

function Ruin.LevelOf(xp)
    local level = 1
    while level < R.Levels.Max and xp >= Ruin.XpFor(level + 1) do level = level + 1 end
    return level
end

--- Peso (kg) de um inventário { [id] = quantidade }.
function Ruin.Weight(inv)
    local w = 0.0
    for id, n in pairs(inv) do
        local it = Ruin.Items[id]
        if it then w = w + it.weight * n end
    end
    return w
end

-- Auto-testes
assert(Ruin.ZoneAt(195.0, -933.0) == 'safe' and Ruin.ZoneAt(1000.0, -3050.0) == 'hot' and Ruin.ZoneAt(0.0, 0.0) == 'wild')
assert(Ruin.LevelOf(0) == 1 and Ruin.LevelOf(Ruin.XpFor(2)) == 2 and Ruin.LevelOf(Ruin.XpFor(2) - 1) == 1)
assert(math.abs(Ruin.Weight({ bat = 2, bandage = 5 }) - 3.5) < 1e-6)
