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

--- Nome dos colegas de equipa vivos por cima da cabeça (chamada em todos os frames).
local function drawTeammateNames()
    local s = Game.state
    if not s then return end
    local me = GetPlayerServerId(PlayerId())
    for _, p in ipairs(s.teams[s.myTeam] or {}) do
        if p.alive and not p.left and p.id ~= me then
            local player = GetPlayerFromServerId(p.id)
            local ped = player ~= -1 and GetPlayerPed(player) or 0
            if ped ~= 0 and DoesEntityExist(ped) then
                local pos = GetPedBoneCoords(ped, 31086, 0.0, 0.0, 0.0) -- SKEL_Head
                SetDrawOrigin(pos.x, pos.y, pos.z + 0.4, 0)
                SetTextFont(4)
                SetTextScale(0.0, 0.38)
                SetTextColour(255, 255, 255, 235)
                SetTextOutline()
                SetTextCentre(true)
                BeginTextCommandDisplayText('STRING')
                AddTextComponentSubstringPlayerName(p.name or '')
                EndTextCommandDisplayText(0.0, 0.0)
                ClearDrawOrigin()
            end
        end
    end
end

--- Sem mortes "só no meu ecrã": o GTA prevê o tiro no ecrã de quem dispara antes do servidor decidir. Um headshot do
--- GTA mata sempre (crítico, ignora o SetWeaponDamageModifier) e o colega/adversário ficava caído só nesse ecrã.
--- Sem críticos do GTA (o headshot é do servidor, Config.Game.Damage): com o dano local a 10% (SetWeaponDamageModifier)
--- nenhum tiro faz cair ninguém só no ecrã de quem dispara. NÃO usar NetworkSetFriendlyFireOption(false) / equipas do
--- GTA: em FiveM isso corta o dano entre TODOS os jogadores (o servidor nem recebe o weaponDamageEvent).
--- O fogo amigo é rejeitado no servidor (weaponDamageEvent em server/game.lua).
--- Colegas de equipa: neste client a cópia deles não leva dano nenhum (nem a previsão do GTA), por isso um tiro num
--- colega nunca o deita só no ecrã de quem dispara. É local (não muda nada para os adversários nem no servidor).
local protectedMates = {} -- [ped] = true, para repor no fim da partida

local function teammateIds()
    local s, ids = Game.state, {}
    if not s or not s.myTeam then return ids end
    for _, p in ipairs(s.teams[s.myTeam] or {}) do ids[p.id] = true end
    return ids
end

local function noLocalKills(ped)
    SetPedSuffersCriticalHits(ped, false)
    local mates = teammateIds()
    for _, player in ipairs(GetActivePlayers()) do
        local other = GetPlayerPed(player)
        if other ~= 0 and other ~= ped then
            SetPedSuffersCriticalHits(other, false) -- também a cópia local dos outros
            if mates[GetPlayerServerId(player)] then
                SetEntityCanBeDamaged(other, false)
                SetEntityInvincible(other, true)
                protectedMates[other] = true
            end
        end
    end
end

local function unprotectMates()
    for other in pairs(protectedMates) do
        if DoesEntityExist(other) then
            SetEntityCanBeDamaged(other, true)
            SetEntityInvincible(other, false)
        end
    end
    protectedMates = {}
end

--- Veículos fixos do mapa (statebag pvp:fixedVehicle, criados pelo servidor): cobertura sólida, mas trancados,
--- imóveis e indestrutíveis. Estas proteções são locais, por isso cada client aplica-as e repete-as durante a partida.
local function protectFixedVehicle(veh)
    SetEntityInvincible(veh, true)
    SetEntityCanBeDamaged(veh, false)
    SetEntityProofs(veh, true, true, true, true, true, true, true, true)
    SetVehicleCanBeVisiblyDamaged(veh, false)
    SetVehicleExplodesOnHighExplosionDamage(veh, false)
    SetDisableVehiclePetrolTankDamage(veh, true)
    SetDisableVehiclePetrolTankFires(veh, true)
    SetVehicleTyresCanBurst(veh, false)
    SetVehicleWheelsCanBreak(veh, false)
    SetVehicleCanBreak(veh, false)
    SetVehicleStrong(veh, true)
    SetVehicleEngineCanDegrade(veh, false)
    SetVehicleEngineOn(veh, false, true, true)
    SetVehicleUndriveable(veh, true)
    SetDontProcessVehicleGlass(veh, true)
    SetVehicleDoorsLocked(veh, 2)
    SetVehicleDoorsLockedForAllPlayers(veh, true)
    FreezeEntityPosition(veh, true)
end

local function fixedVehiclesLoop()
    while Game.active do
        for _, veh in ipairs(GetGamePool('CVehicle')) do
            if Entity(veh).state['pvp:fixedVehicle'] then protectFixedVehicle(veh) end
        end
        -- Nunca entrar (nem pelas portas de trás): cancela a tentativa se o alvo for um veículo fixo.
        local ped = PlayerPedId()
        local trying = GetVehiclePedIsTryingToEnter(ped)
        if trying ~= 0 and Entity(trying).state['pvp:fixedVehicle'] then ClearPedTasksImmediately(ped) end
        Wait(250)
    end
end

-- Assim que um veículo fixo aparece neste client (entra no alcance), protege-o logo.
AddStateBagChangeHandler('pvp:fixedVehicle', nil, function(bagName, _, value)
    if not value then return end
    local veh = GetEntityFromStateBagName(bagName)
    local tries = 0
    while veh == 0 and tries < 20 do Wait(50); tries = tries + 1; veh = GetEntityFromStateBagName(bagName) end
    if veh ~= 0 and IsEntityAVehicle(veh) then protectFixedVehicle(veh) end
end)

local function gameLoop()
    local nextZoneCheck, outside, slot, lastVitals, nextVitals = 0, false, nil, nil, 0
    local nextSafety = 0
    NetworkSetFriendlyFireOption(true)
    while Game.active do
        local ped = PlayerPedId()
        SetPedCanRagdoll(ped, false) -- sem ragdoll nas partidas (o ped muda ao renascer, por isso em todos os frames)
        if GetGameTimer() >= nextSafety then
            nextSafety = GetGameTimer() + 500
            noLocalKills(ped)
        end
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

        drawTeammateNames()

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
    SetPedCanRagdoll(PlayerPedId(), true)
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
            PVP.SendUI('notify', { type = 'error', text = PVP.T(res.error) })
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
    -- Repõe o que noLocalKills mudou (críticos e colegas protegidos) para o lobby.
    SetPedSuffersCriticalHits(ped, true)
    unprotectMates()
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
    -- O GTA aplica já o dano do tiro ao PED do adversário no ecrã de quem dispara, antes do servidor decidir. O servidor
    -- cancela esse dano e usa o da config, mas se a previsão do GTA matar, o adversário fica caído só neste ecrã
    -- (citizenfx/fivem#2395). Com o dano do GTA reduzido a 10%, a previsão quase nunca mata; o dano real não muda.
    -- Com DamageHeadshotOnly o corpo leva o dano normal do GTA: a previsão local é igual ao que o servidor aplica, por isso
    -- o modificador fica a 1.0 (os colegas estão protegidos em noLocalKills e os críticos do GTA estão desligados).
    for id in pairs(Config.Game.Damage) do
        local w = Weapons.ById[id]
        if w then SetWeaponDamageModifier(w.hashKey, Config.Game.DamageHeadshotOnly and 1.0 or 0.1) end
    end
    CreateThread(gameLoop)
    CreateThread(fixedVehiclesLoop)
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
    SetPedArmour(ped, Config.Game.SpawnArmour) -- colete grátis vestido logo ao nascer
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
    local newRound = state.phase == 'buy' and not (Game.state and Game.state.phase == 'buy' and Game.state.round == state.round)
    Game.state = state
    PVP.SendUI('game:state', state)
    if newRound then
        setBuyMenu(true) -- a ronda começa com o menu de compra aberto (B/Esc fecha)
        -- O som de início ("LUTA!") toca na NUI, no mesmo relógio da contagem 3, 2, 1 (ver GameHud.tsx).
    end    if spectating then -- o colega observado morreu ou saiu: passa ao seguinte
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

-- Drop de teste (/pvpdrop): mostra só o ecrã do drop.
RegisterNetEvent('pvp:drops', function(drops)
    PVP.SendUI('game:drops', drops)
end)

-- Quem me acerta conta para as assistências (só a vítima precisa de saber).
-- Antitank (Config.Game.AntiTank): ossos da cabeça lidos com GetPedLastDamageBone no jogo de quem dispara.
local HEAD_BONES = { [31086] = true, [12844] = true } -- SKEL_Head, IK_Head
local NECK_BONES = { [39317] = true }                -- SKEL_Neck_1 (só com NeckCountsAsHead)

AddEventHandler('gameEventTriggered', function(name, args)
    if not Game.active or name ~= 'CEventNetworkEntityDamage' then return end
    local victim, attacker = args[1], args[2]
    local me = PlayerPedId()
    -- Fui eu a acertar noutro jogador: se o osso foi a cabeça, confirma-o ao servidor (só promove tiros a headshot).
    local at = Config.Game.AntiTank
    if attacker == me and victim ~= me and at and at.Enabled and DoesEntityExist(victim) and IsEntityAPed(victim) and IsPedAPlayer(victim) then
        local hit, bone = GetPedLastDamageBone(victim)
        ClearPedLastDamageBone(victim) -- o próximo acerto lê o seu próprio osso
        if hit and (HEAD_BONES[bone] or (at.NeckCountsAsHead and NECK_BONES[bone])) then
            local player = NetworkGetPlayerIndexFromPed(victim)
            if player ~= -1 then TriggerServerEvent('pvp:game:headHint', GetPlayerServerId(player)) end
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

PVP.Forward('game:buy', 'pvp:game:buy')
PVP.Forward('game:sell', 'pvp:game:sell')

RegisterNUICallback('game:buyClose', function(_, cb)
    cb({})
    setBuyMenu(false)
end)

-- Teclas (menu de compra, armas, itens, tabela…): client/settings.lua, com as escolhidas nas Definições.
function Game.ToggleBuy() setBuyMenu(not buyOpen) end


AddEventHandler('onResourceStop', function(resource)
    if resource ~= GetCurrentResourceName() or not Game.active then return end
    FreezeEntityPosition(PlayerPedId(), false)
    SetRunSprintMultiplierForPlayer(PlayerId(), 1.0)
end)

-- Animação da rádio: o pma-voice só a mete ao carregar na tecla; aqui faz-se nós para a parar enquanto o jogador mira
-- e a retomar sozinha se ainda estiver a falar quando deixa de mirar.
local RADIO_DICT, RADIO_ANIM = 'random@arrests', 'generic_radio_enter' -- as mesmas do pma-voice (client/module/radio.lua)
local radioTalking = false
CreateThread(function()
    if GetResourceState('pma-voice') == 'started' then exports['pma-voice']:setDisableRadioAnim(true) end
end)
AddEventHandler('pma-voice:radioActive', function(on)
    radioTalking = on == true
    if not radioTalking then return end
    CreateThread(function()
        lib.requestAnimDict(RADIO_DICT)
        while radioTalking do
            local ped = PlayerPedId()
            local playing = IsEntityPlayingAnim(ped, RADIO_DICT, RADIO_ANIM, 3)
            if IsPlayerFreeAiming(PlayerId()) then
                if playing then StopAnimTask(ped, RADIO_DICT, RADIO_ANIM, -4.0) end
            elseif not playing then
                TaskPlayAnim(ped, RADIO_DICT, RADIO_ANIM, 8.0, 2.0, -1, 50, 2.0, false, false, false)
            end
            Wait(0)
        end
        StopAnimTask(PlayerPedId(), RADIO_DICT, RADIO_ANIM, -4.0)
        RemoveAnimDict(RADIO_DICT)
    end)
end)