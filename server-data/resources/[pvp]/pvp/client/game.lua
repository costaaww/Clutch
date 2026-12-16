-- Gameplay (client): spawn, zona, deteção da própria morte, consumíveis e HUD.
-- O servidor decide tudo (rondas, armas, quantidades); o client só executa e reporta a sua morte.
Game = { active = false, state = nil }

local cfg = Config.Game
local ITEMS = {}
for _, def in ipairs(cfg.Items) do ITEMS[def.id] = def end

local zone            -- { center, radius }
local buyOpen = false -- menu de compra (tecla B) aberto
local alive = false
local damagers = {}   -- server ids que me acertaram nesta vida (assistências)
local lastHit         -- último tiro com dano da config: { attacker, weapon, headshot, at }
local using = false

local function isDead(ped)
    return IsEntityDead(ped) or IsPedFatallyInjured(ped)
end

local function resurrect(pos)
    NetworkResurrectLocalPlayer(pos.x, pos.y, pos.z, 0.0, 0, false)
    TriggerEvent('esx:onPlayerSpawn') -- o ESX volta a marcar o jogador como vivo
    return PlayerPedId()
end

-- Modo espectador: depois de morrer segue um colega de equipa vivo (como no Valorant, só a própria equipa).
local spectating -- server id do colega observado

local function aliveTeammates()
    local s, list = Game.state, {}
    if not s then return list end
    local me = GetPlayerServerId(PlayerId())
    for _, p in ipairs(s.teams[s.myTeam] or {}) do
        if p.alive and not p.left and p.id ~= me then list[#list + 1] = p end
    end
    return list
end

local function spectate(target)
    local player = target and GetPlayerFromServerId(target.id) or -1
    local ped = player ~= -1 and GetPlayerPed(player) or 0
    if ped ~= 0 then
        NetworkSetInSpectatorMode(true, ped)
        spectating = target.id
        PVP.SendUI('game:spectate', { name = target.name })
    else
        if spectating then NetworkSetInSpectatorMode(false, PlayerPedId()) end
        spectating = nil
        PVP.SendUI('game:spectate', false)
    end
end

--- Passa ao colega seguinte (dir = 1) ou anterior (dir = -1); sem colegas vivos sai do modo espectador.
local function cycleSpectate(dir)
    local list = aliveTeammates()
    if #list == 0 then return spectate(nil) end
    local index = 0
    for i, p in ipairs(list) do
        if p.id == spectating then index = i end
    end
    if index == 0 then return spectate(list[1]) end
    spectate(list[(index - 1 + dir) % #list + 1])
end

local function reportDeath(ped)
    alive = false
    SetTimeout(2000, function()
        if Game.active and not alive and not spectating then cycleSpectate(1) end
    end)
    local killerId, weapon, headshot
    if lastHit and GetGameTimer() - lastHit.at < 3000 then
        -- Morte pelo dano da config (pvp:game:damage): o GTA não sabe quem matou.
        killerId, weapon, headshot = lastHit.attacker, lastHit.weapon, lastHit.headshot
    else
        local source = GetPedSourceOfDeath(ped)
        if source ~= 0 and source ~= ped and IsEntityAPed(source) and IsPedAPlayer(source) then
            killerId = GetPlayerServerId(NetworkGetPlayerIndexFromPed(source))
        end
        local hit, bone = GetPedLastDamageBone(ped)
        weapon, headshot = GetPedCauseOfDeath(ped), hit and bone == 31086
    end
    lastHit = nil
    local assists = {}
    for id in pairs(damagers) do
        if id ~= killerId then assists[#assists + 1] = id end
    end
    TriggerServerEvent('pvp:game:died', killerId, weapon, headshot, assists)
end

-- Controlos nativos de troca de arma (roda, teclas 1–9, roda do rato): a troca faz-se só pela barra 1/2.
local UNARMED = GetHashKey('WEAPON_UNARMED') & 0xFFFFFFFF
-- 140/141/142: ataques corpo a corpo (a coronhada com a arma na mão, tecla R)
local WEAPON_CONTROLS = { 37, 14, 15, 16, 17, 157, 158, 159, 160, 161, 162, 163, 164, 165, 140, 141, 142 }

local KNIFE = Weapons.ById[Weapons.Knife].hashKey
local MELEE_CONTROLS = { [140] = true, [141] = true, [142] = true }

--- Ranhura da arma na mão: 'primary', 'pistol', 'knife' ou nil (desarmado/outra).
local function heldSlot(ped)
    local s = Game.state
    local held = GetSelectedPedWeapon(ped) & 0xFFFFFFFF
    if not s then return nil end
    if held == KNIFE then return 'knife' end
    for _, slot in ipairs({ 'primary', 'pistol' }) do
        local w = s.economy[slot] and Weapons.ById[s.economy[slot]]
        if w and w.hashKey == held then return slot end
    end
end

--- Vida (0–100), colete e munição da arma na mão, para o HUD da NUI. Só leitura: não mexe nas armas.
local function vitals(ped)
    local maxHealth = GetEntityMaxHealth(ped)
    local hp = math.max(0, math.floor((GetEntityHealth(ped) - 100) * 100 / math.max(1, maxHealth - 100) + 0.5))
    local data = { hp = alive and hp or 0, armour = GetPedArmour(ped) }
    local hash = GetSelectedPedWeapon(ped)
    if (hash & 0xFFFFFFFF) ~= UNARMED and (hash & 0xFFFFFFFF) ~= KNIFE then
        local _, clip = GetAmmoInClip(ped, hash)
        data.clip = clip
        data.reserve = math.max(0, GetAmmoInPedWeapon(ped, hash) - clip)
    end
    return data
end

local function gameLoop()
    local nextZoneCheck, outside, slot, lastVitals, nextVitals = 0, false, nil, nil, 0
    while Game.active do
        local ped = PlayerPedId()
        NetworkOverrideClockTime(Game.hour or 12, 0, 0) -- hora das Definições (só neste ecrã)
        -- Com a faca na mão os ataques corpo a corpo ficam ativos; com armas de fogo não há coronhada.
        local knifeInHand = (GetSelectedPedWeapon(ped) & 0xFFFFFFFF) == KNIFE
        for _, control in ipairs(WEAPON_CONTROLS) do
            if not (knifeInHand and MELEE_CONTROLS[control]) then DisableControlAction(0, control, true) end
        end
        -- Sem modo stealth do GTA (Ctrl): agachar é o client/crouch.lua.
        DisableControlAction(0, 36, true)
        if GetPedStealthMovement(ped) then SetPedStealthMovement(ped, false, 'DEFAULT_ACTION') end
        -- O HUD da NUI mostra a arma e a munição; esconde os do GTA.
        HideHudComponentThisFrame(2)  -- ícone da arma
        HideHudComponentThisFrame(20) -- estatísticas da roda de armas
        DisplayAmmoThisFrame(false)

        if GetGameTimer() >= nextVitals then
            nextVitals = GetGameTimer() + 100
            local v = vitals(ped)
            local key = ('%d:%d:%s:%s'):format(v.hp, v.armour, v.clip or '-', v.reserve or '-')
            if key ~= lastVitals then
                lastVitals = key
                PVP.SendUI('game:vitals', v)
            end
        end

        local current = heldSlot(ped)
        if current ~= slot then
            slot = current
            PVP.SendUI('game:slot', slot or false)
        end

        if zone then
            local c, r = zone.center, zone.radius
            DrawMarker(1, c.x, c.y, c.z - 40.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, r * 2.0, r * 2.0, 120.0,
                255, 79, 94, 35, false, false, 2, false, nil, nil, false)
        end

        if alive and isDead(ped) then reportDeath(ped) end

        if spectating then
            if IsControlJustPressed(0, 24) then cycleSpectate(1) -- clique esquerdo: seguinte
            elseif IsControlJustPressed(0, 25) then cycleSpectate(-1) end -- clique direito: anterior
        end

        if GetGameTimer() >= nextZoneCheck then
            nextZoneCheck = GetGameTimer() + 500
            local live = alive and Game.state and Game.state.phase == 'live'
            local out = live and zone and #(GetEntityCoords(ped).xy - zone.center.xy) > zone.radius or false
            if out then ApplyDamageToPed(ped, math.ceil(cfg.ZoneDamage / 2), false) end
            if out ~= outside then
                outside = out
                PVP.SendUI('game:zone', out)
            end
        end
        Wait(0)
    end
end

function Game.Use(id)
    local def = ITEMS[id]
    local s = Game.state
    if not def or using or not alive or not s or s.phase ~= 'live' then return end
    for _, item in ipairs(s.items) do
        if item.id == id and item.count <= 0 then return end
    end

    using = true
    local done = lib.progressBar({
        duration = def.duration,
        label = PVP.T(def.label),
        canCancel = true,
        useWhileDead = false,
        anim = def.anim,
    })
    if done and alive then
        local res = lib.callback.await('pvp:game:use', false, { item = id })
        if res and res.ok then
            local ped, player = PlayerPedId(), PlayerId()
            if def.heal then SetEntityHealth(ped, math.min(GetEntityMaxHealth(ped), GetEntityHealth(ped) + def.heal)) end
            if def.sprint then
                ResetPlayerStamina(player)
                SetRunSprintMultiplierForPlayer(player, def.sprint)
                SetTimeout(def.sprintTime, function() SetRunSprintMultiplierForPlayer(player, 1.0) end)
            end
        elseif res and res.error then
            lib.notify({ description = PVP.T(res.error), type = 'error' })
        end
    end
    using = false
end

--- Tecla 1/2/3: pega na arma principal/secundária/faca (só se o servidor a entregou e ela está no inventário do ped).
function Game.Equip(slot)
    local s = Game.state
    if not alive or using or not s or s.phase ~= 'live' then return end
    local w = slot == 'knife' and Weapons.ById[Weapons.Knife] or s.economy[slot] and Weapons.ById[s.economy[slot]]
    local ped = PlayerPedId()
    if w and HasPedGotWeapon(ped, w.hashKey, false) then SetCurrentPedWeapon(ped, w.hashKey, true) end
end

--- Abre/fecha o menu de compra. Só abre na fase de compra; a NUI fica com o foco enquanto está aberto.
local function setBuyMenu(open)
    local s = Game.state
    open = open and Game.active and s and s.economy.canBuy or false
    if open == buyOpen then return end
    buyOpen = open
    SetNuiFocus(open, open)
    PVP.SendUI('game:buy', open)
end

local function stop()
    setBuyMenu(false)
    spectate(nil)
    Game.active, Game.state, zone, alive = false, nil, nil, false
    ClearOverrideWeather()
    NetworkClearClockTimeOverride()
    SetNuiFocus(false, false)
    PVP.SendUI('game:end')

    local ped = PlayerPedId()
    if isDead(ped) then ped = resurrect(GetEntityCoords(ped)) end
    SetEntityHealth(ped, GetEntityMaxHealth(ped))
    FreezeEntityPosition(ped, false)
    SetRunSprintMultiplierForPlayer(PlayerId(), 1.0)
end

RegisterNetEvent('pvp:game:start', function(data)
    zone = { center = data.center, radius = data.radius }
    Game.active = true
    PVP.match = nil
    PVP.SendUI('match:ended')
    PVP.CloseLobby()
    -- Clima escolhido nas Definições (só neste ecrã); stop() repõe o do jogo.
    local weather = PVP.Setting('weather') or Config.Settings.Defaults.weather
    SetWeatherTypeNowPersist(weather)
    SetOverrideWeather(weather)
    Game.hour = PVP.Setting('hour') or Config.Settings.Defaults.hour
    CreateThread(gameLoop)
end)

RegisterNetEvent('pvp:game:spawn', function(pos)
    if not Game.active then return end
    DoScreenFadeOut(250)
    while not IsScreenFadedOut() do Wait(0) end
    spectate(nil)

    local ped = PlayerPedId()
    if isDead(ped) then ped = resurrect(pos) end

    SetEntityCoordsNoOffset(ped, pos.x, pos.y, pos.z + 1.0, false, false, false)
    FreezeEntityPosition(ped, true)
    RequestCollisionAtCoord(pos.x, pos.y, pos.z)
    local timeout = GetGameTimer() + 3000
    while not HasCollisionLoadedAroundEntity(ped) and GetGameTimer() < timeout do Wait(0) end
    local found, groundZ = GetGroundZFor_3dCoord(pos.x, pos.y, pos.z + 3.0, false)
    -- A posição de um ped é a da anca (~1 m acima dos pés); congelado, a física não o levanta.
    SetEntityCoordsNoOffset(ped, pos.x, pos.y, (found and groundZ or pos.z) + 1.0, false, false, false)
    if zone then SetEntityHeading(ped, GetHeadingFromVector_2d(zone.center.x - pos.x, zone.center.y - pos.y)) end

    SetEntityHealth(ped, GetEntityMaxHealth(ped))
    ClearPedBloodDamage(ped)
    SetEntityVisible(ped, true, false)
    SetEntityInvincible(ped, false)
    SetPedDropsWeaponsWhenDead(ped, false)
    SetRunSprintMultiplierForPlayer(PlayerId(), 1.0)
    damagers, alive, lastHit = {}, true, nil

    DoScreenFadeIn(300)
end)

RegisterNetEvent('pvp:game:state', function(state)
    if not Game.active then return end
    Game.state = state
    PVP.SendUI('game:state', state)
    if spectating then -- o colega observado morreu ou saiu: passa ao seguinte
        local still = false
        for _, p in ipairs(aliveTeammates()) do
            if p.id == spectating then still = true end
        end
        if not still then cycleSpectate(1) end
    end
    FreezeEntityPosition(PlayerPedId(), state.phase == 'buy')
    if buyOpen and not state.economy.canBuy then setBuyMenu(false) end
end)

RegisterNetEvent('pvp:game:kill', function(feed)
    local me = GetPlayerServerId(PlayerId())
    feed.mine = feed.killerId == me or feed.victimId == me -- destacado no feed
    PVP.SendUI('game:kill', feed)
    if feed.killerId and feed.killerId == GetPlayerServerId(PlayerId()) then
        if PVP.Setting('hitmarker') then PVP.SendUI('game:hit', true) end
        if PVP.Setting('killSound') then PVP.PlayKillSound(PVP.Setting('killSoundId')) end
    end
end)

-- Partida terminada por um admin: sem ecrã de resultado.
RegisterNetEvent('pvp:game:cancelled', function()
    if not Game.active then return end
    stop()
    PVP.OpenLobby()
end)

RegisterNetEvent('pvp:game:result', function(result)
    stop()
    PVP.SendUI('game:result', result)
    PVP.OpenLobby()
end)

-- Quem me acerta conta para as assistências (só a vítima precisa de saber); os meus acertos mostram o hitmarker.
AddEventHandler('gameEventTriggered', function(name, args)
    if not Game.active or name ~= 'CEventNetworkEntityDamage' then return end
    local victim, attacker = args[1], args[2]
    local me = PlayerPedId()
    if attacker == me and victim ~= me then
        -- Armas de fogo: o hitmarker vem do servidor (pvp:game:hitConfirm); aqui só a faca, que usa o dano do GTA.
        local knife = (GetSelectedPedWeapon(me) & 0xFFFFFFFF) == KNIFE
        if knife and PVP.Setting('hitmarker') and DoesEntityExist(victim) and IsEntityAPed(victim) and IsPedAPlayer(victim) then
            PVP.SendUI('game:hit', false)
        end
        return
    end
    if victim ~= me or not attacker or attacker == victim then return end
    if DoesEntityExist(attacker) and IsEntityAPed(attacker) and IsPedAPlayer(attacker) then
        damagers[GetPlayerServerId(NetworkGetPlayerIndexFromPed(attacker))] = true
    end
end)

-- Dano calculado pelo servidor (Config.Game.Damage; o do GTA foi cancelado). Só o servidor dispara este evento.
-- amount = vida de 0 a 100: o colete absorve primeiro, exceto na cabeça. kill = headshot dentro da headshotDistance.
RegisterNetEvent('pvp:game:damage', function(attackerId, weaponHash, amount, kill, headshot)
    if not Game.active or not alive then return end
    local ped = PlayerPedId()
    damagers[attackerId] = true
    lastHit = { attacker = attackerId, weapon = weaponHash, headshot = headshot == true, at = GetGameTimer() }
    if kill then return SetEntityHealth(ped, 0) end

    local left = amount
    if not headshot then
        local armour = GetPedArmour(ped)
        local absorbed = math.min(armour, left)
        SetPedArmour(ped, armour - absorbed)
        left = left - absorbed
    end
    if left <= 0 then return end
    local scale = (GetEntityMaxHealth(ped) - 100) / 100 -- vida do HUD (0–100) → vida do GTA (o ped morre aos 100)
    local health = GetEntityHealth(ped) - math.ceil(left * scale)
    SetEntityHealth(ped, health <= 100 and 0 or health)
end)

-- Acerto confirmado pelo servidor (o dano do GTA foi cancelado, por isso o evento local de dano pode não chegar).
RegisterNetEvent('pvp:game:hitConfirm', function()
    if Game.active and PVP.Setting('hitmarker') then PVP.SendUI('game:hit', false) end
end)

PVP.Forward('game:buy', 'pvp:game:buy')
PVP.Forward('game:sell', 'pvp:game:sell')

RegisterNUICallback('game:buyClose', function(_, cb)
    cb({})
    setBuyMenu(false)
end)

RegisterCommand('pvp_buy', function() setBuyMenu(not buyOpen) end, false)
RegisterKeyMapping('pvp_buy', 'PvP: menu de compra', 'keyboard', cfg.BuyKey)

-- Barra como no CS/Valorant: 1 principal, 2 secundária, 3 faca, 4–6 itens. Nomes novos (pvp_slotN) para que as teclas
-- antigas (Y/H/J), já guardadas nas definições de quem jogou, não fiquem por cima.
RegisterCommand('pvp_slot1', function() Game.Equip('primary') end, false)
RegisterKeyMapping('pvp_slot1', 'PvP: arma principal', 'keyboard', '1')
RegisterCommand('pvp_slot2', function() Game.Equip('pistol') end, false)
RegisterKeyMapping('pvp_slot2', 'PvP: arma secundária', 'keyboard', '2')
RegisterCommand('pvp_slot3', function() Game.Equip('knife') end, false)
RegisterKeyMapping('pvp_slot3', 'PvP: faca', 'keyboard', '3')
for _, def in ipairs(cfg.Items) do
    local command = 'pvp_slot' .. def.key
    RegisterCommand(command, function() Game.Use(def.id) end, false)
    RegisterKeyMapping(command, ('PvP: usar %s'):format(def.label:lower()), 'keyboard', def.key)
end

RegisterCommand('+pvp_scoreboard', function() if Game.active then PVP.SendUI('game:scoreboard', true) end end, false)
RegisterCommand('-pvp_scoreboard', function() PVP.SendUI('game:scoreboard', false) end, false)
RegisterKeyMapping('+pvp_scoreboard', 'PvP: tabela da partida', 'keyboard', 'TAB')

AddEventHandler('onResourceStop', function(resource)
    if resource ~= GetCurrentResourceName() or not Game.active then return end
    FreezeEntityPosition(PlayerPedId(), false)
    SetRunSprintMultiplierForPlayer(PlayerId(), 1.0)
end)
