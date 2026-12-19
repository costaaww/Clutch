-- Modo Ruína (client): entrar pelo Jogar, zonas no mapa, NPCs das bases, zombies à volta do jogador, corpos para
-- vasculhar (E), saque no chão, inventário (TAB ou I), atalhos 1–5, F1/F2 curar/colete, K guardar o veículo, grupo no
-- mapa, morte e renascimento numa base. O servidor (server/ruin.lua) decide tudo o que vale: aqui só se mostra e se pede.
local R = Config.Ruin
Ruin.active = false

local state, shop
local zone, protectUntil = 'safe', 0
local hotZone
local dead = false
local panelOpen = false
local blips, hotBlips = {}, {}
local containers, props, dropBlips = {}, {}, {}
local zombies = {}   -- [entity] = { target = ped|nil, deadAt = ms|nil }
local reported = {}  -- zombies cuja morte já foi enviada ao servidor
local ammoSent = {}
local npcOverrides = {}
local npcs = {}      -- [base:role] = { ped, blip, x, y, z, h, role, label, base }
local nearNpc, nearCorpse
local crew = {}      -- [serverId] = { name, blip, ped }
local busy = false   -- a usar um item / a vasculhar

local _, ZGROUP = AddRelationshipGroup('RUIN_ZOMBIE')
local PLAYER_GROUP = GetHashKey('PLAYER')
local ZOMBIE_WALK = 'move_m@drunk@verydrunk'
local UNARMED = GetHashKey('WEAPON_UNARMED')

local WEAPON_ITEM = {} -- [hash] = item
for _, it in ipairs(R.Items) do if it.weapon then WEAPON_ITEM[GetHashKey(it.weapon)] = it end end

local KEYS = { tab = 37, e = 38, k = 311, f1 = 288, f2 = 289, slots = { 157, 158, 160, 164, 165 } }

local function notify(kind, text) PVP.SendUI('notify', { type = kind, text = PVP.T(text) }) end

local function helpText(text)
    BeginTextCommandDisplayHelp('STRING')
    AddTextComponentSubstringPlayerName(text)
    EndTextCommandDisplayHelp(0, false, false, -1)
end

local function drawText3D(x, y, z, text, scale)
    SetDrawOrigin(x, y, z, 0)
    SetTextScale(0.0, scale or 0.32)
    SetTextFont(4)
    SetTextProportional(true)
    SetTextColour(255, 255, 255, 230)
    SetTextOutline()
    SetTextCentre(true)
    BeginTextCommandDisplayText('STRING')
    AddTextComponentSubstringPlayerName(text)
    EndTextCommandDisplayText(0.0, 0.0)
    ClearDrawOrigin()
end

local function zoneAt(x, y) return Ruin.ZoneAt(x, y, hotZone and hotZone.id) end

--- Quantos há de um item na mochila e no contentor protegido.
local function owned(id)
    local bag, pocket = 0, 0
    for _, it in ipairs(state and state.bag or {}) do if it.id == id then bag = it.count end end
    for _, it in ipairs(state and state.pocket or {}) do if it.id == id then pocket = it.count end end
    return bag, pocket
end

-- ------------------------------------------------------------------ mapa

local function radiusBlip(list, x, y, r, color, sprite, label, alpha)
    local area = AddBlipForRadius(x, y, 0.0, r)
    SetBlipColour(area, color)
    SetBlipAlpha(area, alpha or 90)
    local icon = AddBlipForCoord(x, y, 0.0)
    SetBlipSprite(icon, sprite)
    SetBlipColour(icon, color)
    SetBlipScale(icon, 0.85)
    SetBlipAsShortRange(icon, false)
    BeginTextCommandSetBlipName('STRING')
    AddTextComponentSubstringPlayerName(label)
    EndTextCommandSetBlipName(icon)
    list[#list + 1], list[#list + 2] = area, icon
end

local function createBlips()
    for _, b in ipairs(R.Bases) do radiusBlip(blips, b.x, b.y, b.r, 2, 40, PVP.T(b.label)) end
end

local function drawHot()
    for _, b in ipairs(hotBlips) do if DoesBlipExist(b) then RemoveBlip(b) end end
    hotBlips = {}
    if hotZone then radiusBlip(hotBlips, hotZone.x, hotZone.y, hotZone.r, 1, 310, PVP.T('Zona quente') .. ': ' .. PVP.T(hotZone.label), 110) end
end

local function clearBlips()
    for _, b in ipairs(blips) do if DoesBlipExist(b) then RemoveBlip(b) end end
    blips = {}
    for _, b in ipairs(hotBlips) do if DoesBlipExist(b) then RemoveBlip(b) end end
    hotBlips = {}
    for _, b in pairs(dropBlips) do if DoesBlipExist(b) then RemoveBlip(b) end end
    dropBlips = {}
end

-- ------------------------------------------------------------------ jogador

local function placePlayer(pos)
    DoScreenFadeOut(250)
    while not IsScreenFadedOut() do Wait(0) end
    local ped = PlayerPedId()
    if IsEntityDead(ped) or IsPedFatallyInjured(ped) then
        NetworkResurrectLocalPlayer(pos.x, pos.y, pos.z, pos.h or 0.0, 0, false)
        TriggerEvent('esx:onPlayerSpawn')
        ped = PlayerPedId()
    end
    if IsPedInAnyVehicle(ped, true) then ClearPedTasksImmediately(ped) end
    FreezeEntityPosition(ped, true)
    SetEntityCoordsNoOffset(ped, pos.x, pos.y, pos.z + 1.0, false, false, false)
    RequestCollisionAtCoord(pos.x, pos.y, pos.z)
    local timeout = GetGameTimer() + 4000
    while not HasCollisionLoadedAroundEntity(ped) and GetGameTimer() < timeout do Wait(0) end
    local found, gz = GetGroundZFor_3dCoord(pos.x, pos.y, pos.z + 2.0, false)
    SetEntityCoordsNoOffset(ped, pos.x, pos.y, (found and gz or pos.z) + 1.0, false, false, false)
    SetEntityHeading(ped, (pos.h or 0.0) + 0.0)
    FreezeEntityPosition(ped, false)
    SetEntityVisible(ped, true, false)
    SetEntityHealth(ped, GetEntityMaxHealth(ped))
    ClearPedBloodDamage(ped)
    SetPedDropsWeaponsWhenDead(ped, false)
    SetPedRelationshipGroupHash(ped, PLAYER_GROUP)
    dead = false
    DoScreenFadeIn(400)
end

local function setZone(z, protect)
    zone = z
    protectUntil = protect and protect > 0 and GetGameTimer() + protect * 1000 or 0
    SetEntityInvincible(PlayerPedId(), zone == 'safe' or protectUntil > 0)
end

-- ------------------------------------------------------------------ zombies

local function zombieType(ped)
    local t = Entity(ped).state.ruinZ
    return t and (Ruin.ZombieTypes[t] or Ruin.ZombieTypes.normal) or nil
end

local function isZombie(ped) return DoesEntityExist(ped) and Entity(ped).state.ruinZ ~= nil end

local function nearbyZombies(pos, radius)
    local n = 0
    for _, ped in ipairs(GetGamePool('CPed')) do
        if not IsPedAPlayer(ped) and isZombie(ped) and not IsPedDeadOrDying(ped, true) and #(GetEntityCoords(ped) - pos) < radius then n = n + 1 end
    end
    return n
end

local function pickType()
    local total = 0
    for _, t in ipairs(R.Zombies.Types) do total = total + t.weight end
    local r = math.random() * total
    for _, t in ipairs(R.Zombies.Types) do
        r = r - t.weight
        if r <= 0 then return t end
    end
    return R.Zombies.Types[1]
end

local function spawnZombie(origin)
    local Z = R.Zombies
    local a = math.random() * math.pi * 2
    local d = Z.SpawnMin + math.random() * (Z.SpawnMax - Z.SpawnMin)
    local x, y = origin.x + math.cos(a) * d, origin.y + math.sin(a) * d
    if zoneAt(x, y) == 'safe' then return end
    local found, gz = GetGroundZFor_3dCoord(x, y, origin.z + 60.0, false)
    if not found or math.abs(gz - origin.z) > 40.0 then return end
    local ok, safe = GetSafeCoordForPed(x, y, gz + 1.0, false, 16)
    if ok and type(safe) == 'vector3' then x, y, gz = safe.x, safe.y, safe.z end
    local kind = pickType()
    local models = kind.models or Z.Models
    local hash = GetHashKey(models[math.random(#models)])
    if not pcall(lib.requestModel, hash, 3000) then return end
    local ped = CreatePed(4, hash, x, y, gz, math.random() * 360.0, true, true)
    SetModelAsNoLongerNeeded(hash)
    if not ped or ped == 0 then return end

    SetEntityAsMissionEntity(ped, true, true)
    local timeout = GetGameTimer() + 1500
    while not NetworkGetEntityIsNetworked(ped) and GetGameTimer() < timeout do Wait(0) end
    if not NetworkGetEntityIsNetworked(ped) then DeletePed(ped) return end
    Entity(ped).state:set('ruinZ', kind.id, true)
    SetEntityMaxHealth(ped, kind.health)
    SetEntityHealth(ped, kind.health)
    SetPedArmour(ped, 0)
    SetPedRelationshipGroupHash(ped, ZGROUP)
    SetPedCombatAttributes(ped, 46, true) -- luta sempre
    SetPedCombatAttributes(ped, 5, true)
    SetPedFleeAttributes(ped, 0, false)
    SetPedCombatAbility(ped, 0)
    SetPedCombatRange(ped, 0)
    SetPedSeeingRange(ped, Z.Aggro)
    SetPedHearingRange(ped, Z.Aggro)
    SetPedAlertness(ped, 3)
    SetPedKeepTask(ped, true)
    DisablePedPainAudio(ped, true)
    StopPedSpeaking(ped, true)
    SetPedConfigFlag(ped, 281, true) -- não fica a rastejar ferido
    if kind.id == 'brute' then SetPedSuffersCriticalHits(ped, false) end
    RemoveAllPedWeapons(ped, true)
    if kind.slow and HasAnimSetLoaded(ZOMBIE_WALK) then SetPedMovementClipset(ped, ZOMBIE_WALK, 1.0) end
    ApplyPedDamagePack(ped, 'BigHitByVehicle', 0.0, 9.0)
    TaskWanderStandard(ped, 10.0, 10)
    zombies[ped] = {}
end

local function deletePed(ped)
    if not DoesEntityExist(ped) then return end
    SetEntityAsMissionEntity(ped, true, true)
    DeletePed(ped)
end

local function playerTargets()
    local list = {}
    for _, pl in ipairs(GetActivePlayers()) do
        local ped = GetPlayerPed(pl)
        if ped ~= 0 and not IsEntityDead(ped) then
            local p = GetEntityCoords(ped)
            if zoneAt(p.x, p.y) ~= 'safe' then list[#list + 1] = { ped = ped, pos = p } end
        end
    end
    return list
end

-- Gera zombies à volta (só fora das bases) e controla os que são deste client.
local function zombieLoop()
    RequestAnimSet(ZOMBIE_WALK)
    local nextSpawn = 0
    while Ruin.active do
        Wait(500)
        local me = PlayerPedId()
        local pos = GetEntityCoords(me)
        local now = GetGameTimer()

        if not dead and zone ~= 'safe' and now >= nextSpawn then
            nextSpawn = now + 1000
            local want = zone == 'hot' and R.Zombies.NearHot or R.Zombies.Near
            local have = nearbyZombies(pos, R.Zombies.SpawnMax + 15.0)
            for _ = 1, math.min(2, want - have) do spawnZombie(pos) end
        end

        local targets = playerTargets()
        for _, ped in ipairs(GetGamePool('CPed')) do
            if not IsPedAPlayer(ped) and isZombie(ped) and NetworkGetEntityOwner(ped) == PlayerId() then
                local z = zombies[ped] or {}
                zombies[ped] = z
                local zp = GetEntityCoords(ped)
                if IsPedDeadOrDying(ped, true) then
                    z.deadAt = z.deadAt or now
                    -- O corpo fica para ser vasculhado; depois de vasculhado sai mais cedo.
                    local keep = Entity(ped).state.ruinSearched and 6000 or R.Zombies.CorpseSeconds * 1000
                    if now - z.deadAt > keep or #(zp - pos) > R.Zombies.Despawn then deletePed(ped); zombies[ped] = nil end
                elseif zoneAt(zp.x, zp.y) == 'safe' or #(zp - pos) > R.Zombies.Despawn then
                    deletePed(ped); zombies[ped] = nil
                else
                    local kind = zombieType(ped)
                    if kind and kind.slow and HasAnimSetLoaded(ZOMBIE_WALK) and not z.walk then SetPedMovementClipset(ped, ZOMBIE_WALK, 1.0); z.walk = true end
                    local best, bestD
                    for _, t in ipairs(targets) do
                        local d = #(t.pos - zp)
                        if d < R.Zombies.Aggro and (not bestD or d < bestD) then best, bestD = t.ped, d end
                    end
                    if best ~= z.target then
                        z.target = best
                        ClearPedTasks(ped)
                        if best then TaskCombatPed(ped, best, 0, 16) else TaskWanderStandard(ped, 10.0, 10) end
                    end
                end
            end
        end
        for ped in pairs(zombies) do if not DoesEntityExist(ped) then zombies[ped] = nil end end
    end
    -- Ao sair: apaga os zombies que são meus.
    for _, ped in ipairs(GetGamePool('CPed')) do
        if not IsPedAPlayer(ped) and isZombie(ped) and NetworkGetEntityOwner(ped) == PlayerId() then deletePed(ped) end
    end
    zombies = {}
end

-- Morte de um zombie às minhas mãos: o servidor confirma (dono, vida, distância) e paga.
AddEventHandler('gameEventTriggered', function(name, args)
    if not Ruin.active or name ~= 'CEventNetworkEntityDamage' then return end
    local victim, attacker = args[1], args[2]
    if attacker ~= PlayerPedId() or reported[victim] or not isZombie(victim) then return end
    CreateThread(function()
        Wait(400) -- a vida chega primeiro ao servidor
        if reported[victim] or not DoesEntityExist(victim) or not IsPedDeadOrDying(victim, true) then return end
        reported[victim] = true
        TriggerServerEvent('pvp:ruin:zkill', NetworkGetNetworkIdFromEntity(victim))
    end)
end)

--- Corpo de zombie por vasculhar mais perto (até 2 m).
local function findCorpse(pos)
    local best, bestD
    for _, ped in ipairs(GetGamePool('CPed')) do
        if not IsPedAPlayer(ped) and IsPedDeadOrDying(ped, true) then
            local bag = Entity(ped).state
            if bag.ruinLoot and not bag.ruinSearched then
                local d = #(GetEntityCoords(ped) - pos)
                if d < 2.0 and (not bestD or d < bestD) then best, bestD = ped, d end
            end
        end
    end
    return best
end

-- ------------------------------------------------------------------ NPCs das bases

local function despawnNpcs(baseId)
    for key, n in pairs(npcs) do
        if not baseId or n.base == baseId then
            if n.ped and DoesEntityExist(n.ped) then DeletePed(n.ped) end
            if n.blip and DoesBlipExist(n.blip) then RemoveBlip(n.blip) end
            npcs[key] = nil
        end
    end
end

local function npcSpot(base, def)
    local o = npcOverrides[base.id] and npcOverrides[base.id][def.role]
    if type(o) == 'table' and tonumber(o.x) then return o.x + 0.0, o.y + 0.0, o.z + 0.0, (tonumber(o.h) or 0.0) + 0.0 end
    local a = math.rad(def.angle)
    local x, y = base.x + math.cos(a) * def.dist, base.y + math.sin(a) * def.dist
    -- Chão livre ali perto (fora de interiores e de água); sem isso, o chão por baixo do ponto.
    local ok, safe = GetSafeCoordForPed(x, y, base.z + 1.0, true, 12)
    if ok and type(safe) == 'vector3' and #(vector2(safe.x, safe.y) - vector2(x, y)) < 12.0 then x, y = safe.x, safe.y end
    local found, gz = GetGroundZFor_3dCoord(x, y, base.z + 15.0, false)
    if not found then return nil end
    return x, y, gz, GetHeadingFromVector_2d(base.x - x, base.y - y)
end

local function spawnNpc(base, def)
    local key = base.id .. ':' .. def.role
    if npcs[key] then return end
    local x, y, z, h = npcSpot(base, def)
    if not x then return end
    local entry = { base = base.id, role = def.role, label = def.label, x = x, y = y, z = z, h = h }
    local hash = GetHashKey(def.model)
    if pcall(lib.requestModel, hash, 4000) then
        local ped = CreatePed(4, hash, x, y, z, h, false, false)
        SetModelAsNoLongerNeeded(hash)
        if ped and ped ~= 0 then
            SetEntityHeading(ped, h)
            FreezeEntityPosition(ped, true)
            SetEntityInvincible(ped, true)
            SetBlockingOfNonTemporaryEvents(ped, true)
            SetPedCanRagdoll(ped, false)
            SetPedDiesWhenInjured(ped, false)
            SetPedFleeAttributes(ped, 0, false)
            SetPedCanBeTargetted(ped, false)
            TaskStartScenarioInPlace(ped, def.role == 'medic' and 'CODE_HUMAN_MEDIC_TIME_OF_DEATH' or 'WORLD_HUMAN_STAND_IMPATIENT', 0, true)
            entry.ped = ped
        end
    end
    local blip = AddBlipForCoord(x, y, z)
    SetBlipSprite(blip, def.blip)
    SetBlipColour(blip, def.color)
    SetBlipScale(blip, 0.7)
    SetBlipAsShortRange(blip, true)
    BeginTextCommandSetBlipName('STRING')
    AddTextComponentSubstringPlayerName(PVP.T(def.label))
    EndTextCommandSetBlipName(blip)
    entry.blip = blip
    npcs[key] = entry
end

local function npcLoop()
    while Ruin.active do
        local pos = GetEntityCoords(PlayerPedId())
        for _, b in ipairs(R.Bases) do
            local d = #(vector2(pos.x, pos.y) - vector2(b.x, b.y))
            if d < 160.0 then
                for _, def in ipairs(R.Npcs) do spawnNpc(b, def) end
            elseif d > 220.0 then
                despawnNpcs(b.id)
            end
        end
        Wait(1000)
    end
end

-- ------------------------------------------------------------------ grupo

local function clearCrew()
    for _, c in pairs(crew) do if c.blip and DoesBlipExist(c.blip) then RemoveBlip(c.blip) end end
    crew = {}
end

RegisterNetEvent('pvp:ruin:crew', function(list)
    if not Ruin.active or type(list) ~= 'table' then return end
    clearCrew()
    for _, m in ipairs(list) do
        local id = math.tointeger(tonumber(m.id))
        if id then crew[id] = { name = tostring(m.name or '') } end
    end
end)

local function updateCrewBlips()
    for id, c in pairs(crew) do
        local pl = GetPlayerFromServerId(id)
        local ped = pl ~= -1 and GetPlayerPed(pl) or 0
        if ped ~= 0 and DoesEntityExist(ped) then
            if not c.blip or not DoesBlipExist(c.blip) or c.ped ~= ped then
                if c.blip and DoesBlipExist(c.blip) then RemoveBlip(c.blip) end
                local b = AddBlipForEntity(ped)
                SetBlipSprite(b, 1)
                SetBlipColour(b, 3)
                SetBlipScale(b, 0.85)
                ShowFriendIndicatorOnBlip(b, true)
                BeginTextCommandSetBlipName('STRING')
                AddTextComponentSubstringPlayerName(c.name)
                EndTextCommandSetBlipName(b)
                c.blip, c.ped = b, ped
            end
        else
            if c.blip and DoesBlipExist(c.blip) then RemoveBlip(c.blip) end
            c.blip, c.ped = nil, nil
        end
    end
end

-- ------------------------------------------------------------------ saque no chão

local MODELS = { airdrop = 'prop_box_ammo03a', bag = 'prop_cs_heist_bag_02' }

local function removeProp(id)
    if props[id] and DoesEntityExist(props[id]) then DeleteObject(props[id]) end
    props[id] = nil
    if dropBlips[id] and DoesBlipExist(dropBlips[id]) then RemoveBlip(dropBlips[id]) end
    dropBlips[id] = nil
end

RegisterNetEvent('pvp:ruin:containers', function(list)
    if not Ruin.active or type(list) ~= 'table' then return end
    local keep = {}
    for _, c in ipairs(list) do
        keep[c.id] = true
        local old = containers[c.id]
        c.z = c.z or (old and old.z)
        containers[c.id] = c
        if c.kind == 'airdrop' and not dropBlips[c.id] then
            local b = AddBlipForCoord(c.x, c.y, 0.0)
            SetBlipSprite(b, 478)
            SetBlipColour(b, 46)
            SetBlipScale(b, 1.0)
            BeginTextCommandSetBlipName('STRING')
            AddTextComponentSubstringPlayerName(PVP.T('Caixa do céu'))
            EndTextCommandSetBlipName(b)
            dropBlips[c.id] = b
        end
    end
    for id in pairs(containers) do
        if not keep[id] then containers[id] = nil; removeProp(id) end
    end
end)

local function nearestContainer(pos, maxDist)
    local best, bestD
    for id, c in pairs(containers) do
        local dx, dy = pos.x - c.x, pos.y - c.y
        local d = math.sqrt(dx * dx + dy * dy)
        if d <= maxDist and (not bestD or d < bestD) then best, bestD = id, d end
    end
    return best, bestD
end

local function containerLoop()
    while Ruin.active do
        Wait(1000)
        local pos = GetEntityCoords(PlayerPedId())
        for id, c in pairs(containers) do
            local dx, dy = pos.x - c.x, pos.y - c.y
            local d = math.sqrt(dx * dx + dy * dy)
            if d < 150.0 and not c.z then
                local found, gz = GetGroundZFor_3dCoord(c.x, c.y, pos.z + 150.0, false)
                if found then c.z = gz end
            end
            if d < 120.0 and c.z and not props[id] then
                local hash = GetHashKey(MODELS[c.kind] or MODELS.airdrop)
                if pcall(lib.requestModel, hash, 3000) then
                    local obj = CreateObjectNoOffset(hash, c.x, c.y, c.z, false, false, false)
                    PlaceObjectOnGroundProperly(obj)
                    FreezeEntityPosition(obj, true)
                    SetEntityCollision(obj, false, false)
                    props[id] = obj
                    SetModelAsNoLongerNeeded(hash)
                end
            elseif d > 160.0 and props[id] then
                DeleteObject(props[id]); props[id] = nil
            end
        end
    end
end

-- ------------------------------------------------------------------ inventário e painéis (NUI)

local function showPanel(data)
    panelOpen = true
    PVP.SendUI('ruin:panel', data)
    SetNuiFocus(true, true)
    SetNuiFocusKeepInput(false)
end

--- opts: { container = id } (saque no chão) | { npc = papel } | { tab = 'market'|'top'|... }
local function openPanel(opts)
    opts = opts or {}
    local res = lib.callback.await('pvp:ruin:get', false, { container = opts.container })
    if not res or not res.ok or not Ruin.active or dead then return end
    state = res.state
    showPanel({ container = res.container, state = res.state, shop = res.shop, npc = opts.npc, tab = res.container and 'loot' or opts.tab })
end

local function closePanel()
    panelOpen = false
    SetNuiFocus(false, false)
    PVP.SendUI('ruin:panel', false)
end

local function toggleInventory()
    if not Ruin.active or dead or IsPauseMenuActive() then return end
    if panelOpen then closePanel() return end
    CreateThread(function() openPanel({ container = (nearestContainer(GetEntityCoords(PlayerPedId()), 3.0)) }) end)
end

RegisterCommand('ruinamochila', toggleInventory, false)
RegisterKeyMapping('ruinamochila', 'Ruína: inventário', 'keyboard', 'I')

RegisterNUICallback('ruin:close', function(_, cb) cb({}); closePanel() end)

for _, name in ipairs({ 'get', 'move', 'buy', 'sell', 'loot', 'storeVehicle', 'drop', 'shortcut', 'market', 'market:sell', 'market:buy', 'market:cancel', 'top' }) do
    PVP.Forward('ruin:' .. name, 'pvp:ruin:' .. name)
end

local function enterVehicle(netId)
    local timeout = GetGameTimer() + 3000
    local veh = 0
    while GetGameTimer() < timeout do
        veh = NetworkGetEntityFromNetworkId(netId)
        if veh ~= 0 and DoesEntityExist(veh) then break end
        Wait(50)
    end
    if veh ~= 0 and DoesEntityExist(veh) then
        SetVehicleOnGroundProperly(veh)
        TaskWarpPedIntoVehicle(PlayerPedId(), veh, -1)
    end
end

local function heal(amount)
    local ped = PlayerPedId()
    if amount == 'full' then SetEntityHealth(ped, GetEntityMaxHealth(ped)) return end
    SetEntityHealth(ped, math.min(GetEntityMaxHealth(ped), GetEntityHealth(ped) + amount))
end

--- Usa um consumível (barra de progresso) ou tira um veículo. Corre numa thread própria.
local function useItem(it)
    if busy or dead or not it then return end
    if it.kind == 'vehicle' then
        busy = true
        local res = PVP.Localize(lib.callback.await('pvp:ruin:use', false, { item = it.id }))
        busy = false
        if not res.ok then return notify('error', res.error) end
        if panelOpen then closePanel() end
        if res.vehicle then enterVehicle(res.vehicle) end
        return
    end
    if it.kind ~= 'heal' and it.kind ~= 'armour' then return end
    if panelOpen then closePanel() end
    busy = true
    local inVehicle = IsPedInAnyVehicle(PlayerPedId(), false)
    local done = lib.progressBar({
        duration = it.duration or 2500,
        label = PVP.T(it.label),
        canCancel = true,
        useWhileDead = false,
        disable = { combat = true },
        anim = not inVehicle and (it.kind == 'armour' and { dict = 'clothingtie', clip = 'try_tie_negative_a' } or { dict = 'missheistdockssetup1clipboard@idle_a', clip = 'idle_a' }) or nil,
    })
    if done and not dead then
        local res = PVP.Localize(lib.callback.await('pvp:ruin:use', false, { item = it.id }))
        if res.ok and res.heal then heal(res.heal)
        elseif not res.ok then notify('error', res.error or 'Erro') end
    end
    busy = false
end

RegisterNUICallback('ruin:use', function(data, cb)
    local it = Ruin.Items[type(data) == 'table' and data.item]
    if not it or busy or dead then return cb({ ok = false }) end
    cb({ ok = true })
    CreateThread(function() useItem(it) end)
end)

RegisterNUICallback('ruin:heal', function(_, cb)
    local res = PVP.Localize(lib.callback.await('pvp:ruin:heal', false))
    if res.ok and res.healFull then heal('full') end
    cb(res)
end)

RegisterNUICallback('ruin:travel', function(data, cb)
    local res = PVP.Localize(lib.callback.await('pvp:ruin:travel', false, data))
    cb(res)
    if res.ok and res.spawn then
        closePanel()
        CreateThread(function() placePlayer(res.spawn) end)
    end
end)

RegisterNUICallback('ruin:leave', function(_, cb)
    if panelOpen then closePanel() end
    cb(Ruin.Leave())
end)

--- Melhor consumível de um tipo na mochila ou no contentor protegido (F1 = vida, F2 = colete).
local function bestOf(kind)
    local best
    for _, list in ipairs({ state and state.bag or {}, state and state.pocket or {} }) do
        for _, e in ipairs(list) do
            local it = Ruin.Items[e.id]
            if it and it.kind == kind and (not best or (it.heal or it.armour or 0) > (best.heal or best.armour or 0)) then best = it end
        end
    end
    return best
end

-- Atalhos 1–5: arma na mão (ou guardá-la), recarregar com a munição, curar, colete, veículo.
local function useShortcut(i)
    if not state or dead or busy then return end
    local id = state.shortcuts and state.shortcuts[i]
    local it = id and id ~= '' and Ruin.Items[id]
    if not it then return end
    local bag, pocket = owned(id)
    local ped = PlayerPedId()
    if it.kind == 'weapon' then
        if bag <= 0 then return notify('error', 'Essa arma não está na mochila.') end
        local hash = GetHashKey(it.weapon)
        if not HasPedGotWeapon(ped, hash, false) then return end
        local _, current = GetCurrentPedWeapon(ped, true)
        SetCurrentPedWeapon(ped, current == hash and UNARMED or hash, true)
    elseif it.kind == 'ammo' then
        if bag <= 0 then return notify('error', 'Não tens essa munição na mochila.') end
        local _, current = GetCurrentPedWeapon(ped, true)
        local w = WEAPON_ITEM[current]
        if not w or w.ammo ~= it.ammo then return notify('error', 'Essa munição não serve na arma que tens na mão.') end
        MakePedReload(ped)
    elseif bag + pocket > 0 then
        useItem(it)
    else
        notify('error', 'Já não tens esse item.')
    end
end

-- ------------------------------------------------------------------ vasculhar e falar com NPCs

local function searchCorpse(ped)
    if busy or dead or not DoesEntityExist(ped) then return end
    local me = PlayerPedId()
    if IsPedInAnyVehicle(me, false) then return notify('error', 'Sai do veículo para vasculhar.') end
    busy = true
    local netId = NetworkGetNetworkIdFromEntity(ped)
    TaskTurnPedToFaceEntity(me, ped, 600)
    local done = lib.progressBar({
        duration = R.Zombies.SearchMs,
        label = PVP.T('A vasculhar…'),
        canCancel = true,
        useWhileDead = false,
        disable = { move = true, car = true, combat = true },
        anim = { dict = 'amb@medic@standing@kneel@base', clip = 'base' },
    })
    busy = false
    if not done or dead then return end
    local res = PVP.Localize(lib.callback.await('pvp:ruin:search', false, { netId = netId }))
    if not res.ok then return notify('error', res.error) end
    if res.empty then return notify('info', res.message or 'Não encontraste nada.') end
    if res.container then
        state = res.state or state
        showPanel({ container = res.container, state = state, shop = shop, tab = 'loot' })
    end
end

local function talkTo(npc)
    if npc.role == 'exit' then
        CreateThread(Ruin.Leave)
        return
    end
    CreateThread(function() openPanel({ npc = npc.role }) end)
end

-- ------------------------------------------------------------------ eventos do servidor

RegisterNetEvent('pvp:ruin:state', function(s)
    if not Ruin.active then return end
    state = s
    if s and s.hot then hotZone = hotZone or s.hot end
    PVP.SendUI('ruin:state', s)
end)

RegisterNetEvent('pvp:ruin:zone', function(z)
    if not Ruin.active or type(z) ~= 'table' then return end
    setZone(z.zone, z.protect)
    PVP.SendUI('ruin:zone', z)
end)

RegisterNetEvent('pvp:ruin:hot', function(h)
    if not Ruin.active or type(h) ~= 'table' then return end
    hotZone = h
    drawHot()
    PVP.SendUI('ruin:hot', h)
end)

RegisterNetEvent('pvp:ruin:npcs', function(t)
    if not Ruin.active or type(t) ~= 'table' then return end
    npcOverrides = t
    despawnNpcs() -- voltam a aparecer no sítio novo no ciclo seguinte
end)

RegisterNetEvent('pvp:ruin:combat', function(seconds)
    if Ruin.active then PVP.SendUI('ruin:combat', seconds) end
end)

RegisterNetEvent('pvp:ruin:feed', function(f)
    if Ruin.active and type(f) == 'table' then
        f.text = PVP.T(f.text)
        PVP.SendUI('ruin:feed', f)
    end
end)

RegisterNetEvent('pvp:ruin:event', function(e)
    if not Ruin.active or type(e) ~= 'table' then return end
    PlaySoundFrontend(-1, 'TIMER_STOP', 'HUD_MINI_GAME_SOUNDSET', true)
    PVP.SendUI('ruin:event', { text = PVP.T(e.text) })
end)

RegisterNetEvent('pvp:ruin:killed', function(info)
    if Ruin.active then PVP.SendUI('ruin:killed', info or false) end
end)

-- Munições (o servidor diz quantas balas há de cada tipo, por arma).
RegisterNetEvent('pvp:ruin:ammo', function(perWeapon)
    if not Ruin.active or type(perWeapon) ~= 'table' then return end
    CreateThread(function()
        local ped = PlayerPedId()
        for name, n in pairs(perWeapon) do
            local hash = GetHashKey(name)
            local timeout = GetGameTimer() + 2000
            while not HasPedGotWeapon(ped, hash, false) and GetGameTimer() < timeout do Wait(50) end
            SetPedAmmo(ped, hash, math.tointeger(n) or 0)
            ammoSent[name] = math.tointeger(n) or 0
        end
    end)
end)

RegisterNetEvent('pvp:ruin:respawn', function(pos)
    if not Ruin.active then return end
    placePlayer(pos)
    setZone('safe', 0)
    PVP.SendUI('ruin:dead', false)
end)

-- ------------------------------------------------------------------ ciclos

local function frameLoop()
    while Ruin.active do
        Wait(0)
        local ped, player = PlayerPedId(), PlayerId()
        local now = GetGameTimer()
        -- Teclas da Ruína: TAB (sem a roda de armas), 1–5 (sem os atalhos de armas do GTA), F1, F2, K.
        DisableControlAction(0, KEYS.tab, true)
        for _, c in ipairs(KEYS.slots) do DisableControlAction(0, c, true) end
        DisableControlAction(0, KEYS.k, true)
        DisableControlAction(0, KEYS.f1, true)
        DisableControlAction(0, KEYS.f2, true)
        if zone == 'safe' then
            DisablePlayerFiring(player, true)
            DisableControlAction(0, 140, true) -- golpes
            DisableControlAction(0, 141, true)
            DisableControlAction(0, 142, true)
        end
        if protectUntil > 0 and now > protectUntil then
            protectUntil = 0
            SetEntityInvincible(ped, zone == 'safe')
        end
        if protectUntil > 0 and IsPedShooting(ped) then -- disparar acaba com a proteção
            protectUntil = 0
            SetEntityInvincible(ped, false)
        end

        if not panelOpen and not dead and not IsPauseMenuActive() then
            if IsDisabledControlJustPressed(0, KEYS.tab) then toggleInventory() end
            for i, c in ipairs(KEYS.slots) do
                if IsDisabledControlJustPressed(0, c) then CreateThread(function() useShortcut(i) end) end
            end
            if IsDisabledControlJustPressed(0, KEYS.f1) then local it = bestOf('heal'); if it then CreateThread(function() useItem(it) end) else notify('error', 'Não tens ligaduras nem kits médicos.') end end
            if IsDisabledControlJustPressed(0, KEYS.f2) then local it = bestOf('armour'); if it then CreateThread(function() useItem(it) end) else notify('error', 'Não tens coletes.') end end
            if IsDisabledControlJustPressed(0, KEYS.k) and state and state.vehicle then
                CreateThread(function()
                    local res = PVP.Localize(lib.callback.await('pvp:ruin:storeVehicle', false))
                    notify(res.ok and 'success' or 'error', res.ok and res.message or res.error)
                end)
            end

            local pos = GetEntityCoords(ped)
            local prompt = false
            -- NPCs: nome por cima e E para falar.
            for _, n in pairs(npcs) do
                local d = #(pos - vector3(n.x, n.y, n.z))
                if d < 14.0 then drawText3D(n.x, n.y, n.z + 2.15, PVP.T(n.label), 0.34) end
            end
            if nearNpc and not busy then
                helpText(('~INPUT_CONTEXT~ %s'):format(PVP.T(nearNpc.role == 'exit' and 'Voltar ao lobby' or ('Falar: ' .. nearNpc.label))))
                prompt = true
                if IsControlJustPressed(0, KEYS.e) then talkTo(nearNpc) end
            end
            -- Corpos de zombies.
            if not prompt and nearCorpse and not busy then
                helpText(('~INPUT_CONTEXT~ %s'):format(PVP.T('Vasculhar')))
                prompt = true
                if IsControlJustPressed(0, KEYS.e) then local c = nearCorpse; CreateThread(function() searchCorpse(c) end) end
            end
            -- Mochilas no chão e caixas do céu.
            local id, d = nearestContainer(pos, 25.0)
            if id then
                local c = containers[id]
                if c.z then
                    local color = c.kind == 'airdrop' and { 245, 185, 66 } or { 255, 79, 94 }
                    DrawMarker(2, c.x, c.y, c.z + 1.2, 0.0, 0.0, 0.0, 0.0, 180.0, 0.0, 0.35, 0.35, 0.35, color[1], color[2], color[3], 200, true, true, 2, false, nil, nil, false)
                end
                if d <= 2.5 and not prompt then
                    helpText(c.kind == 'airdrop' and PVP.T('~INPUT_CONTEXT~ Abrir a caixa do céu') or ('~INPUT_CONTEXT~ %s %s'):format(PVP.T('Revistar a mochila de'), c.label or '?'))
                    if IsControlJustPressed(0, KEYS.e) then CreateThread(function() openPanel({ container = id }) end) end
                end
            end
            -- Nomes dos colegas do grupo.
            for _, c in pairs(crew) do
                if c.ped and DoesEntityExist(c.ped) then
                    local p = GetEntityCoords(c.ped)
                    if #(p - pos) < 80.0 then drawText3D(p.x, p.y, p.z + 1.1, c.name, 0.3) end
                end
            end
        end
        if panelOpen then DisableControlAction(0, 1, true); DisableControlAction(0, 2, true) end
    end
end

local function statusLoop()
    local last = {}
    local nextAmmo = 0
    while Ruin.active do
        Wait(250)
        local ped = PlayerPedId()
        local now = GetGameTimer()
        local pos = GetEntityCoords(ped)
        DisplayRadar(true)
        if not dead and (IsEntityDead(ped) or IsPedFatallyInjured(ped)) then
            dead = true
            if panelOpen then closePanel() end
            PVP.SendUI('ruin:dead', { seconds = R.RespawnSeconds })
        end
        local maxHealth = GetEntityMaxHealth(ped)
        local hp = math.max(0, math.min(100, math.floor((GetEntityHealth(ped) - 100) * 100 / math.max(1, maxHealth - 100) + 0.5)))
        local armour = GetPedArmour(ped)
        if hp ~= last.hp or armour ~= last.armour then
            last.hp, last.armour = hp, armour
            PVP.SendUI('ruin:vitals', { hp = hp, armour = armour })
        end
        -- Arma na mão (o HUD realça o atalho).
        local _, current = GetCurrentPedWeapon(ped, true)
        local wItem = WEAPON_ITEM[current]
        local wId = wItem and wItem.id or ''
        if wId ~= last.weapon then
            last.weapon = wId
            PVP.SendUI('ruin:weapon', wId)
        end
        -- NPC e corpo mais perto (o E do frameLoop usa isto).
        nearNpc = nil
        if zone == 'safe' then
            local bestD
            for _, n in pairs(npcs) do
                local d = #(pos - vector3(n.x, n.y, n.z + 1.0))
                if d < 2.4 and (not bestD or d < bestD) then nearNpc, bestD = n, d end
            end
        end
        nearCorpse = (not dead and zone ~= 'safe') and findCorpse(pos) or nil
        updateCrewBlips()
        -- Balas que restam em cada arma (o servidor só aceita que desçam).
        if now >= nextAmmo and not dead and state then
            nextAmmo = now + 2000
            local report, changed = {}, false
            for _, it in ipairs(state.bag or {}) do
                local def = Ruin.Items[it.id]
                if def and def.kind == 'weapon' and def.ammo then
                    local hash = GetHashKey(def.weapon)
                    if HasPedGotWeapon(ped, hash, false) then
                        local n = GetAmmoInPedWeapon(ped, hash)
                        report[def.weapon] = n
                        if ammoSent[def.weapon] ~= n then changed = true; ammoSent[def.weapon] = n end
                    end
                end
            end
            if changed then TriggerServerEvent('pvp:ruin:ammoReport', report) end
        end
    end
end

-- ------------------------------------------------------------------ entrar / sair

local function start(res)
    PVP.CloseLobby()
    Ruin.active = true
    state, shop = res.state, res.shop
    hotZone = res.hot
    npcOverrides = type(res.npcs) == 'table' and res.npcs or {}
    containers, props, reported, ammoSent, npcs, crew = {}, {}, {}, {}, {}, {}
    SetRelationshipBetweenGroups(5, ZGROUP, PLAYER_GROUP)
    SetRelationshipBetweenGroups(5, PLAYER_GROUP, ZGROUP)
    SetRelationshipBetweenGroups(0, ZGROUP, ZGROUP)
    placePlayer(res.spawn)
    setZone('safe', 0)
    createBlips()
    drawHot()
    local bases = {}
    for _, b in ipairs(R.Bases) do bases[#bases + 1] = { id = b.id, label = b.label } end
    PVP.SendUI('ruin:start', { state = state, shop = shop, hot = hotZone, bases = bases })
    CreateThread(frameLoop)
    CreateThread(statusLoop)
    CreateThread(zombieLoop)
    CreateThread(containerLoop)
    CreateThread(npcLoop)
end

function Ruin.Stop()
    if not Ruin.active then return end
    Ruin.active = false
    if panelOpen then closePanel() end
    clearBlips()
    clearCrew()
    despawnNpcs()
    for id in pairs(props) do removeProp(id) end
    containers, props = {}, {}
    local ped = PlayerPedId()
    SetEntityInvincible(ped, false)
    if IsEntityDead(ped) or IsPedFatallyInjured(ped) then
        local p = GetEntityCoords(ped)
        NetworkResurrectLocalPlayer(p.x, p.y, p.z, 0.0, 0, false)
        TriggerEvent('esx:onPlayerSpawn')
    end
    RemoveAllPedWeapons(PlayerPedId(), true)
    dead, busy, nearNpc, nearCorpse = false, false, nil, nil
    PVP.SendUI('ruin:stop')
end

function Ruin.Leave()
    local res = PVP.Localize(lib.callback.await('pvp:ruin:leave', false))
    if not res.ok then notify('error', res.error) return res end
    Ruin.Stop()
    Wait(200)
    PVP.OpenLobby()
    return res
end

RegisterNUICallback('ruin:enter', function(_, cb)
    local res = PVP.Localize(lib.callback.await('pvp:ruin:enter', false))
    cb(res)
    if res.ok then start(res) end
end)

AddEventHandler('onResourceStop', function(resource)
    if resource ~= GetCurrentResourceName() or not Ruin.active then return end
    SetEntityInvincible(PlayerPedId(), false)
    for _, ped in ipairs(GetGamePool('CPed')) do
        if not IsPedAPlayer(ped) and isZombie(ped) and NetworkGetEntityOwner(ped) == PlayerId() then deletePed(ped) end
    end
    for id in pairs(props) do removeProp(id) end
    despawnNpcs()
    clearCrew()
    clearBlips()
end)
