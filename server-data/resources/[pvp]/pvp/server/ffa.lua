-- FFA durante a espera (Stab City): quem está à procura de partida joga até a partida arrancar.
-- Entra sozinho ao começar a procurar (estado "searching") e sai quando a procura acaba ou a partida passa da
-- aceitação. Numa proposta (fase de aceitação) continua no FFA: se alguém recusar, nem dá por ela.
-- Não conta para nada: sem MMR, estatísticas, XP de armas nem desafios (nada disto é chamado daqui).
Ffa = {}

local F = Config.Ffa
local players = {} -- [src] = { joinedAt }

function Ffa.Has(src) return players[src] ~= nil end

function Ffa.Count()
    local n = 0
    for _ in pairs(players) do n = n + 1 end
    return n
end

--- Raio da zona de spawn: quanto menos jogadores, mais perto do centro (e uns dos outros).
function Ffa.Radius(count)
    return math.max(F.MinRadius, math.min(F.MaxRadius, F.MinRadius + F.RadiusPerPlayer * math.max(0, (count or 1) - 2)))
end

--- Spawns definidos pela staff (/pvpffa), gravados em data/ffaspawns.json. Sem nenhum, usa o círculo à volta do centro.
local FILE = 'data/ffaspawns.json'
local points = {}

local function loadPoints()
    local raw = LoadResourceFile(GetCurrentResourceName(), FILE)
    local ok, data = pcall(json.decode, raw or '[]')
    points = {}
    for _, p in ipairs(ok and type(data) == 'table' and data or {}) do
        if tonumber(p.x) and tonumber(p.y) and tonumber(p.z) then
            points[#points + 1] = { x = p.x + 0.0, y = p.y + 0.0, z = p.z + 0.0, h = (tonumber(p.h) or 0) + 0.0, by = p.by }
        end
    end
end

local function savePoints()
    return SaveResourceFile(GetCurrentResourceName(), FILE, json.encode(points, { indent = true }), -1)
end

local function dist2(a, b) return (a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 end

--- Até onde se pode ir antes de renascer: o raio do config, alargado para cobrir todos os spawns definidos.
function Ffa.Bounds()
    local b = F.Bounds
    for _, p in ipairs(points) do b = math.max(b, math.sqrt(dist2(p, F.Center)) + 40.0) end
    return b
end

--- Posições dos outros jogadores vivos no FFA (para não nascer em cima de ninguém).
local function others(except)
    local out = {}
    for id in pairs(players) do
        if id ~= except then
            local ped = GetPlayerPed(id)
            if ped ~= 0 and GetEntityHealth(ped) > 0 then
                local c = GetEntityCoords(ped)
                out[#out + 1] = { x = c.x, y = c.y }
            end
        end
    end
    return out
end

--- Escolhe um spawn definido: com poucos jogadores só os mais perto do centro (ficam juntos); entre esses, um dos
--- mais afastados dos outros jogadores (com sorte à mistura, para não ser sempre o mesmo).
function Ffa.PickPoint(list, count, enemies)
    if #list == 0 then return nil end
    local sorted = {}
    for i, p in ipairs(list) do sorted[i] = p end
    table.sort(sorted, function(a, b) return dist2(a, F.Center) < dist2(b, F.Center) end)
    local k = math.min(#sorted, math.max(3, (count or 1) * 2))
    local pool = {}
    for i = 1, k do
        local p, near = sorted[i], math.huge
        for _, e in ipairs(enemies or {}) do near = math.min(near, dist2(p, e)) end
        pool[i] = { p = p, score = near + math.random() * 100.0 }
    end
    table.sort(pool, function(a, b) return a.score > b.score end)
    return pool[math.random(1, math.min(#pool, 2))].p
end

--- Ponto de spawn. Spawn definido: o client usa a posição exata. Senão, ponto aleatório (uniforme no círculo) e o
--- client procura o chão e um sítio seguro perto dele.
function Ffa.Spawn(count, src)
    local p = Ffa.PickPoint(points, count, others(src))
    if p then
        return { x = p.x, y = p.y, z = p.z, h = p.h, fixed = true, cx = F.Center.x, cy = F.Center.y, radius = Ffa.Radius(count) }
    end
    local r = Ffa.Radius(count)
    local a, d = math.random() * math.pi * 2, r * math.sqrt(math.random())
    return { x = F.Center.x + math.cos(a) * d, y = F.Center.y + math.sin(a) * d, z = F.Center.z, h = math.random(0, 359) + 0.0,
        cx = F.Center.x, cy = F.Center.y, radius = r }
end

--- Armas do Loadout (todas, com os acessórios equipados), entregues pelo servidor.
local function giveWeapons(src)
    local ped = GetPlayerPed(src)
    if ped == 0 then return end
    RemoveAllPedWeapons(ped, true)
    for _, w in ipairs(Weapons.List) do
        GiveWeaponToPed(ped, w.hashKey, w.ammo or 0, false, w.id == Weapons.Default)
        for _, component in ipairs(PVP.WeaponComponents(src, w.id)) do GiveWeaponComponentToPed(ped, w.hashKey, component) end
    end
    SetPedArmour(ped, F.Armour or 0)
end

local function enter(src)
    local p = PVP.Players[src]
    players[src] = { joinedAt = os.time() }
    SetPlayerRoutingBucket(src, F.Bucket)
    TriggerClientEvent('pvp:ffa:start', src, { spawn = Ffa.Spawn(Ffa.Count(), src), skin = PVP.WithDefaultClothes(p and p.skin),
        bounds = Ffa.Bounds(), center = F.Center, respawn = F.RespawnSeconds })
end

--- Sai do FFA. toLobby: volta ao bucket do lobby (não quando sai do jogo).
local function leave(src, dropped)
    if not players[src] then return end
    players[src] = nil
    if dropped then return end
    local ped = GetPlayerPed(src)
    if ped ~= 0 then RemoveAllPedWeapons(ped, true); SetPedArmour(ped, 0) end
    -- Se já está numa partida, a partida trata do bucket (Game.Start).
    if not Game.PlayerState(src) then SetPlayerRoutingBucket(src, Config.Lobby.BucketOffset + src) end
    TriggerClientEvent('pvp:ffa:stop', src)
end
Ffa.Leave = leave

--- Quem deve estar no FFA: à procura de partida, ou numa proposta/partida ainda na fase de aceitação (só se já lá
--- estava). Nunca quem está numa partida, na Ruína ou sem perfil.
local function wants(src, p)
    if not F.Enabled or not p or Game.PlayerState(src) or (Ruin and Ruin.Has and Ruin.Has(src)) then return false end
    if p.status == PVP.Status.Searching then return true end
    return players[src] ~= nil and p.status == PVP.Status.InMatch and Matches.InAccept(src)
end
Ffa.Wants = wants

CreateThread(function()
    SetRoutingBucketPopulationEnabled(F.Bucket, false)
    SetRoutingBucketEntityLockdownMode(F.Bucket, 'relaxed')
    while true do
        Wait(1000)
        for src, p in pairs(PVP.Players) do
            local want = wants(src, p)
            if want and not players[src] then enter(src)
            elseif not want and players[src] then leave(src) end
        end
        for src in pairs(players) do
            if not PVP.Players[src] then players[src] = nil end
        end
    end
end)

-- O client nasceu (entrada ou respawn): entrega as armas.
RegisterNetEvent('pvp:ffa:spawned', function()
    local src = source
    if not players[src] or not Utils.Throttle(src, 'ffa:spawned', 1000) then return end
    giveWeapons(src)
end)

-- O client morreu (ou saiu da zona): novo ponto de spawn.
RegisterNetEvent('pvp:ffa:respawn', function()
    local src = source
    if not players[src] or not Utils.Throttle(src, 'ffa:respawn', math.max(1000, (F.RespawnSeconds - 1) * 1000)) then return end
    TriggerClientEvent('pvp:ffa:respawn', src, Ffa.Spawn(Ffa.Count(), src))
end)

AddEventHandler('playerDropped', function() leave(source, true) end)

-- /pvpffa: a staff define os spawns do FFA no sítio onde está (posição e direção do boneco).
--   adicionar            grava um spawn aqui
--   apagar [n]           apaga o spawn n (sem n: o mais perto de ti)
--   lista                mostra os spawns gravados (número, distância a ti)
--   ir <n>               teleporta-te para o spawn n
--   ver                  mostra/esconde os spawns no mapa e no chão (só para ti)
--   limpar confirmar     apaga todos (volta ao círculo à volta do centro)
local USAGE = 'Uso: /pvpffa adicionar | apagar [n] | lista | ir <n> | ver | limpar confirmar'

local function sendPoints(src)
    TriggerClientEvent('pvp:ffa:staffPoints', src, points)
end

RegisterCommand('pvpffa', function(src, args)
    local function reply(text, kind)
        if src == 0 then print('[pvp] ' .. text) else PVP.Notify(src, kind or 'info', text) end
    end
    if src == 0 or not Admin.Is(src) then return reply(T.NoPermission, 'error') end
    local action = (args[1] or ''):lower()
    local ped = GetPlayerPed(src)
    local c = GetEntityCoords(ped)
    local here = { x = c.x, y = c.y, z = c.z }

    local function nearest()
        local best, bd
        for i, p in ipairs(points) do
            local d = dist2(p, here) + (p.z - here.z) ^ 2
            if not bd or d < bd then best, bd = i, d end
        end
        return best, bd and math.sqrt(bd)
    end

    if action == 'adicionar' or action == 'add' then
        if GetVehiclePedIsIn(ped, false) ~= 0 then return reply('Sai do carro primeiro (o spawn fica onde está o boneco).', 'error') end
        points[#points + 1] = { x = here.x, y = here.y, z = here.z - 0.95, h = GetEntityHeading(ped) + 0.0, by = GetPlayerName(src) }
        if not savePoints() then table.remove(points); return reply('Não consegui gravar ' .. FILE, 'error') end
        sendPoints(src)
        return reply(('Spawn %d gravado (%d no total).'):format(#points, #points), 'success')
    elseif action == 'apagar' or action == 'remove' then
        local n = tonumber(args[2])
        local d
        if not n then n, d = nearest() end
        if not n or not points[n] then return reply(#points == 0 and 'Não há spawns gravados.' or 'Esse spawn não existe.', 'error') end
        table.remove(points, n)
        if not savePoints() then return reply('Não consegui gravar ' .. FILE, 'error') end
        sendPoints(src)
        return reply(('Spawn %d apagado%s. Ficam %d (os números a seguir desceram um).'):format(n,
            d and (' (a %.0f m de ti)'):format(d) or '', #points), 'success')
    elseif action == 'lista' or action == 'list' then
        if #points == 0 then return reply('Sem spawns gravados: o FFA usa o círculo à volta do centro de Stab City.') end
        local parts = {}
        for i, p in ipairs(points) do
            parts[#parts + 1] = ('%d (%.0f m)'):format(i, math.sqrt(dist2(p, here) + (p.z - here.z) ^ 2))
        end
        return reply(('%d spawns: %s'):format(#points, table.concat(parts, ', ')))
    elseif action == 'ir' or action == 'tp' then
        local p = points[tonumber(args[2] or '') or 0]
        if not p then return reply('Esse spawn não existe. Vê os números com /pvpffa lista.', 'error') end
        SetEntityCoords(ped, p.x, p.y, p.z + 0.5, false, false, false, false)
        SetEntityHeading(ped, p.h)
        return reply(('No spawn %d.'):format(tonumber(args[2])))
    elseif action == 'ver' or action == 'show' then
        TriggerClientEvent('pvp:ffa:staffShow', src, points)
        return
    elseif action == 'limpar' or action == 'clear' then
        if (args[2] or ''):lower() ~= 'confirmar' then return reply('Isto apaga todos os spawns. Para confirmar: /pvpffa limpar confirmar', 'error') end
        local n = #points
        points = {}
        if not savePoints() then return reply('Não consegui gravar ' .. FILE, 'error') end
        sendPoints(src)
        return reply(('%d spawns apagados. O FFA volta a usar o círculo à volta do centro.'):format(n), 'success')
    end
    reply(USAGE)
end, false)

loadPoints()

do -- autoverificação (só aviso)
    local ok, err = pcall(function()
        assert(Ffa.Radius(1) == F.MinRadius and Ffa.Radius(2) == F.MinRadius)
        assert(Ffa.Radius(4) > Ffa.Radius(3) and Ffa.Radius(1000) == F.MaxRadius)
        local s = Ffa.Spawn(10)
        if #points == 0 then assert(math.sqrt((s.x - F.Center.x) ^ 2 + (s.y - F.Center.y) ^ 2) <= Ffa.Radius(10) + 0.01) end
        -- Spawns definidos: com 1 jogador só os 3 mais perto do centro; foge de quem já lá está.
        local c = F.Center
        local list = { { x = c.x + 200, y = c.y, z = 0 }, { x = c.x + 5, y = c.y, z = 0 }, { x = c.x, y = c.y + 20, z = 0 },
            { x = c.x - 20, y = c.y, z = 0 }, { x = c.x + 150, y = c.y + 150, z = 0 } }
        for _ = 1, 20 do
            local p = Ffa.PickPoint(list, 1, { { x = c.x + 5, y = c.y } })
            assert(p ~= list[1] and p ~= list[5] and p ~= list[2], 'spawn perto do centro e longe do inimigo')
        end
        assert(Ffa.PickPoint({}, 3, {}) == nil)
    end)
    if not ok then print('^3[pvp] autoverificação do FFA falhou: ' .. tostring(err) .. '^7') end
end
