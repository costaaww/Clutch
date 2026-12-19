-- Modo Ruína (client): entrar pelo Jogar, zonas no mapa, zombies à volta do jogador, saque no chão, mochila (I),
-- morte e renascimento numa base. O servidor (server/ruin.lua) decide tudo o que vale: aqui só se mostra e se pede.
local R = Config.Ruin
Ruin.active = false

local state, shop
local zone, protectUntil = 'safe', 0
local dead = false
local panelOpen = false
local blips = {}
local containers, props, dropBlips = {}, {}, {}
local zombies = {}   -- [entity] = { target = ped|nil, deadAt = ms|nil }
local reported = {}  -- zombies cuja morte já foi enviada ao servidor
local ammoSent = {}

local _, ZGROUP = AddRelationshipGroup('RUIN_ZOMBIE')
local PLAYER_GROUP = GetHashKey('PLAYER')
local ZOMBIE_WALK = 'move_m@drunk@verydrunk'

local function notify(kind, text) PVP.SendUI('notify', { type = kind, text = PVP.T(text) }) end

local function helpText(text)
    BeginTextCommandDisplayHelp('STRING')
    AddTextComponentSubstringPlayerName(text)
    EndTextCommandDisplayHelp(0, false, false, -1)
end

-- ------------------------------------------------------------------ mapa

local function radiusBlip(x, y, r, color, sprite, label)
    local area = AddBlipForRadius(x, y, 0.0, r)
    SetBlipColour(area, color)
    SetBlipAlpha(area, 90)
    local icon = AddBlipForCoord(x, y, 0.0)
    SetBlipSprite(icon, sprite)
    SetBlipColour(icon, color)
    SetBlipScale(icon, 0.85)
    SetBlipAsShortRange(icon, false)
    BeginTextCommandSetBlipName('STRING')
    AddTextComponentSubstringPlayerName(label)
    EndTextCommandSetBlipName(icon)
    blips[#blips + 1], blips[#blips + 2] = area, icon
end

local function createBlips()
    for _, b in ipairs(R.Bases) do radiusBlip(b.x, b.y, b.r, 2, 40, b.label) end
    for _, h in ipairs(R.Hot) do radiusBlip(h.x, h.y, h.r, 1, 310, h.label) end
end

local function clearBlips()
    for _, b in ipairs(blips) do if DoesBlipExist(b) then RemoveBlip(b) end end
    blips = {}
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

local function isZombie(ped) return DoesEntityExist(ped) and Entity(ped).state.ruinZ == true end

local function nearbyZombies(pos, radius)
    local n = 0
    for _, ped in ipairs(GetGamePool('CPed')) do
        if not IsPedAPlayer(ped) and isZombie(ped) and not IsPedDeadOrDying(ped, true) and #(GetEntityCoords(ped) - pos) < radius then n = n + 1 end
    end
    return n
end

local function spawnZombie(origin)
    local Z = R.Zombies
    local a = math.random() * math.pi * 2
    local d = Z.SpawnMin + math.random() * (Z.SpawnMax - Z.SpawnMin)
    local x, y = origin.x + math.cos(a) * d, origin.y + math.sin(a) * d
    if Ruin.ZoneAt(x, y) == 'safe' then return end
    local found, gz = GetGroundZFor_3dCoord(x, y, origin.z + 60.0, false)
    if not found or math.abs(gz - origin.z) > 40.0 then return end
    local ok, safe = GetSafeCoordForPed(x, y, gz + 1.0, false, 16)
    if ok and type(safe) == 'vector3' then x, y, gz = safe.x, safe.y, safe.z end
    local model = Z.Models[math.random(#Z.Models)]
    local hash = GetHashKey(model)
    if not pcall(lib.requestModel, hash, 3000) then return end
    local ped = CreatePed(4, hash, x, y, gz, math.random() * 360.0, true, true)
    SetModelAsNoLongerNeeded(hash)
    if not ped or ped == 0 then return end

    SetEntityAsMissionEntity(ped, true, true)
    local timeout = GetGameTimer() + 1500
    while not NetworkGetEntityIsNetworked(ped) and GetGameTimer() < timeout do Wait(0) end
    if not NetworkGetEntityIsNetworked(ped) then DeletePed(ped) return end
    Entity(ped).state:set('ruinZ', true, true)
    SetEntityMaxHealth(ped, Z.Health)
    SetEntityHealth(ped, Z.Health)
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
    RemoveAllPedWeapons(ped, true)
    if HasAnimSetLoaded(ZOMBIE_WALK) then SetPedMovementClipset(ped, ZOMBIE_WALK, 1.0) end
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
            if Ruin.ZoneAt(p.x, p.y) ~= 'safe' then list[#list + 1] = { ped = ped, pos = p } end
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
                    if now - z.deadAt > 12000 then deletePed(ped); zombies[ped] = nil end
                elseif Ruin.ZoneAt(zp.x, zp.y) == 'safe' or #(zp - pos) > R.Zombies.Despawn then
                    deletePed(ped); zombies[ped] = nil
                else
                    if HasAnimSetLoaded(ZOMBIE_WALK) and not z.walk then SetPedMovementClipset(ped, ZOMBIE_WALK, 1.0); z.walk = true end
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
            AddTextComponentSubstringPlayerName('Caixa do céu')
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

-- ------------------------------------------------------------------ mochila (NUI)

local function openPanel(containerId)
    local res = lib.callback.await('pvp:ruin:get', false, { container = containerId })
    if not res or not res.ok then return end
    panelOpen = true
    PVP.SendUI('ruin:panel', { container = res.container, state = res.state, shop = res.shop, tab = res.container and 'loot' or nil })
    SetNuiFocus(true, true)
    SetNuiFocusKeepInput(false)
end

local function closePanel()
    panelOpen = false
    SetNuiFocus(false, false)
    PVP.SendUI('ruin:panel', false)
end

RegisterCommand('ruinamochila', function()
    if not Ruin.active or dead or IsPauseMenuActive() then return end
    if panelOpen then closePanel() else openPanel(nearestContainer(GetEntityCoords(PlayerPedId()), 3.0)) end
end, false)
RegisterKeyMapping('ruinamochila', 'Ruína: mochila, loja e cofre', 'keyboard', 'I')

RegisterNUICallback('ruin:close', function(_, cb) cb({}); closePanel() end)

for _, name in ipairs({ 'get', 'move', 'buy', 'sell', 'loot', 'storeVehicle' }) do
    PVP.Forward('ruin:' .. name, 'pvp:ruin:' .. name)
end

local using = false
RegisterNUICallback('ruin:use', function(data, cb)
    local it = Ruin.Items[type(data) == 'table' and data.item]
    if not it or using or dead then return cb({ ok = false }) end
    if it.kind == 'vehicle' then
        local res = PVP.Localize(lib.callback.await('pvp:ruin:use', false, { item = it.id }))
        cb(res)
        if res.ok and res.vehicle then
            closePanel()
            local timeout = GetGameTimer() + 3000
            local veh = 0
            while GetGameTimer() < timeout do
                veh = NetworkGetEntityFromNetworkId(res.vehicle)
                if veh ~= 0 and DoesEntityExist(veh) then break end
                Wait(50)
            end
            if veh ~= 0 then SetVehicleOnGroundProperly(veh); TaskWarpPedIntoVehicle(PlayerPedId(), veh, -1) end
        end
        return
    end
    cb({ ok = true })
    closePanel()
    using = true
    local done = lib.progressBar({
        duration = it.duration or 2500,
        label = PVP.T(it.label),
        canCancel = true,
        useWhileDead = false,
        anim = it.kind == 'armour' and { dict = 'clothingtie', clip = 'try_tie_negative_a' } or { dict = 'missheistdockssetup1clipboard@idle_a', clip = 'idle_a' },
    })
    if done and not dead then
        local res = PVP.Localize(lib.callback.await('pvp:ruin:use', false, { item = it.id }))
        if res.ok and res.heal then
            local ped = PlayerPedId()
            SetEntityHealth(ped, math.min(GetEntityMaxHealth(ped), GetEntityHealth(ped) + res.heal))
        elseif not res.ok then
            notify('error', res.error or 'Erro')
        end
    end
    using = false
end)

-- ------------------------------------------------------------------ eventos do servidor

RegisterNetEvent('pvp:ruin:state', function(s)
    if not Ruin.active then return end
    state = s
    PVP.SendUI('ruin:state', s)
end)

RegisterNetEvent('pvp:ruin:zone', function(z)
    if not Ruin.active or type(z) ~= 'table' then return end
    setZone(z.zone, z.protect)
    PVP.SendUI('ruin:zone', z)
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
        if not dead and not panelOpen then
            local pos = GetEntityCoords(ped)
            local id, d = nearestContainer(pos, 25.0)
            if id then
                local c = containers[id]
                if c.z then
                    local color = c.kind == 'airdrop' and { 245, 185, 66 } or { 255, 79, 94 }
                    DrawMarker(2, c.x, c.y, c.z + 1.2, 0.0, 0.0, 0.0, 0.0, 180.0, 0.0, 0.35, 0.35, 0.35, color[1], color[2], color[3], 200, true, true, 2, false, nil, nil, false)
                end
                if d <= 2.5 then
                    helpText(c.kind == 'airdrop' and '~INPUT_CONTEXT~ Abrir a caixa do céu' or ('~INPUT_CONTEXT~ Revistar a mochila de %s'):format(c.label or '?'))
                    if IsControlJustPressed(0, 38) then CreateThread(function() openPanel(id) end) end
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
    containers, props, reported, ammoSent = {}, {}, {}, {}
    SetRelationshipBetweenGroups(5, ZGROUP, PLAYER_GROUP)
    SetRelationshipBetweenGroups(5, PLAYER_GROUP, ZGROUP)
    SetRelationshipBetweenGroups(0, ZGROUP, ZGROUP)
    placePlayer(res.spawn)
    setZone('safe', 0)
    createBlips()
    PVP.SendUI('ruin:start', { state = state, shop = shop, key = 'I' })
    CreateThread(frameLoop)
    CreateThread(statusLoop)
    CreateThread(zombieLoop)
    CreateThread(containerLoop)
end

function Ruin.Stop()
    if not Ruin.active then return end
    Ruin.active = false
    if panelOpen then closePanel() end
    clearBlips()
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
    dead = false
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

RegisterNUICallback('ruin:leave', function(_, cb)
    if panelOpen then closePanel() end
    cb(Ruin.Leave())
end)

AddEventHandler('onResourceStop', function(resource)
    if resource ~= GetCurrentResourceName() or not Ruin.active then return end
    SetEntityInvincible(PlayerPedId(), false)
    for _, ped in ipairs(GetGamePool('CPed')) do
        if not IsPedAPlayer(ped) and isZombie(ped) and NetworkGetEntityOwner(ped) == PlayerId() then deletePed(ped) end
    end
    for id in pairs(props) do removeProp(id) end
    clearBlips()
end)
