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

--- Ponto aleatório (uniforme no círculo). O client procura o chão e um sítio seguro perto dele.
function Ffa.Spawn(count)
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
    TriggerClientEvent('pvp:ffa:start', src, { spawn = Ffa.Spawn(Ffa.Count()), skin = PVP.WithDefaultClothes(p and p.skin),
        bounds = F.Bounds, center = F.Center, respawn = F.RespawnSeconds })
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
    TriggerClientEvent('pvp:ffa:respawn', src, Ffa.Spawn(Ffa.Count()))
end)

AddEventHandler('playerDropped', function() leave(source, true) end)

do -- autoverificação (só aviso)
    local ok, err = pcall(function()
        assert(Ffa.Radius(1) == F.MinRadius and Ffa.Radius(2) == F.MinRadius)
        assert(Ffa.Radius(4) > Ffa.Radius(3) and Ffa.Radius(1000) == F.MaxRadius)
        local s = Ffa.Spawn(10)
        assert(math.sqrt((s.x - F.Center.x) ^ 2 + (s.y - F.Center.y) ^ 2) <= Ffa.Radius(10) + 0.01)
    end)
    if not ok then print('^3[pvp] autoverificação do FFA falhou: ' .. tostring(err) .. '^7') end
end
