-- FFA durante a espera (Stab City). O servidor decide quem entra e sai (server/ffa.lua); aqui só se nasce, renasce,
-- e respondem as propostas por teclas (F1 aceitar, F2 continuar à procura, F3 cancelar), sem tirar o jogador do jogo.
Ffa = { active = false, fill = nil }

local F = Config.Ffa
local token = 0
local headKill = nil -- { attacker, at } do tiro na cabeça do antitank que me matou
local info = nil -- { bounds, center, respawn }

local KEY_ACCEPT, KEY_WAIT, KEY_CANCEL = 288, 289, 170 -- F1, F2, F3
local KEY_WEAPONS = 37 -- TAB (a roda de armas do GTA): no FFA abre a escolha de arma na NUI

-- Escolha de arma no FFA (pedido do Antonio, 21/12): em vez da roda do TAB, uma NUI com as armas; fica guardada
-- neste PC (KVP) para a próxima vez. O servidor entrega a arma escolhida (e a faca) a cada spawn.
local KVP_WEAPON = 'pvp_ffa_weapon'
local function validWeapon(id)
    local w = type(id) == 'string' and Weapons.ById[id]
    return w and w.category ~= 'melee' and w or nil
end
local chosen = GetResourceKvpString(KVP_WEAPON)
if not validWeapon(chosen) then chosen = validWeapon(F.DefaultWeapon) and F.DefaultWeapon or Weapons.Default end
local pickerOpen = false

local function isDead(ped) return IsEntityDead(ped) or IsPedFatallyInjured(ped) end

--- A roupa do lobby também no FFA (como em partida, client/game.lua).
local function wearOwnSkin(skin)
    if type(skin) ~= 'table' then return end
    local model = Appearance.ModelFor(skin)
    if GetEntityModel(PlayerPedId()) ~= model then
        RequestModel(model)
        local untilT = GetGameTimer() + 5000
        while not HasModelLoaded(model) and GetGameTimer() < untilT do Wait(0) end
        if HasModelLoaded(model) then
            SetPlayerModel(PlayerId(), model)
            SetModelAsNoLongerNeeded(model)
        end
    end
    Appearance.Apply(PlayerPedId(), skin)
end

local function groundAt(x, y, z)
    RequestCollisionAtCoord(x, y, z)
    for _, top in ipairs({ z + 40.0, z + 120.0, 300.0 }) do
        local ok, gz = GetGroundZFor_3dCoord(x, y, top, false)
        if ok and gz > 0.0 then return gz end
    end
end

--- Nasce num ponto da zona: procura o chão e um sítio seguro para o ped (até 8 tentativas; senão o centro).
local function spawnAt(s)
    token = token + 1
    local my = token
    DoScreenFadeOut(200)
    local t = GetGameTimer() + 1500
    while not IsScreenFadedOut() and GetGameTimer() < t do Wait(0) end
    if not Ffa.active or my ~= token then return end

    local ped = PlayerPedId()
    if isDead(ped) then
        NetworkResurrectLocalPlayer(s.x, s.y, s.z, s.h or 0.0, 0, false)
        TriggerEvent('esx:onPlayerSpawn') -- o ESX volta a marcar o jogador como vivo
        ped = PlayerPedId()
    end
    if IsPedInAnyVehicle(ped, true) then ClearPedTasksImmediately(ped) end
    FreezeEntityPosition(ped, true)

    local x, y, found = s.x, s.y, nil
    if s.fixed then -- spawn definido pela staff: posição exata (só espera pela colisão)
        SetEntityCoordsNoOffset(ped, s.x, s.y, s.z + 1.0, false, false, false)
        local untilT = GetGameTimer() + 2500
        RequestCollisionAtCoord(s.x, s.y, s.z)
        while not HasCollisionLoadedAroundEntity(ped) and GetGameTimer() < untilT do Wait(0) end
        found = vector3(s.x, s.y, s.z)
    end
    for _ = 1, found and 0 or 8 do
        SetEntityCoordsNoOffset(ped, x, y, s.z + 2.0, false, false, false)
        local untilT = GetGameTimer() + 2500
        RequestCollisionAtCoord(x, y, s.z)
        while not HasCollisionLoadedAroundEntity(ped) and GetGameTimer() < untilT do Wait(0) end
        local gz = groundAt(x, y, s.z)
        if gz then
            local ok, safe = GetSafeCoordForPed(x, y, gz + 1.0, true, 16)
            if ok and math.sqrt((safe.x - s.cx) ^ 2 + (safe.y - s.cy) ^ 2) <= s.radius + 15.0 then
                found = safe
                break
            end
            found = found or vector3(x, y, gz)
        end
        local a, d = math.random() * math.pi * 2, s.radius * math.sqrt(math.random())
        x, y = s.cx + math.cos(a) * d, s.cy + math.sin(a) * d
    end
    found = found or vector3(s.cx, s.cy, s.z)
    if not Ffa.active or my ~= token then return end

    SetEntityCoordsNoOffset(ped, found.x, found.y, found.z + 0.05, false, false, false)
    SetEntityHeading(ped, (s.h or 0.0) + 0.0)
    SetEntityVisible(ped, true, false)
    SetEntityCollision(ped, true, true)
    SetEntityInvincible(ped, false)
    SetEntityHealth(ped, 200)
    ClearPedBloodDamage(ped)
    SetPedSuffersCriticalHits(ped, true)
    SetCanAttackFriendly(ped, true, false)
    NetworkSetFriendlyFireOption(true)
    FreezeEntityPosition(ped, false)
    TriggerServerEvent('pvp:ffa:spawned', chosen) -- o servidor entrega a arma escolhida (com os acessórios do Loadout)
    DoScreenFadeIn(350)
end

local function call(name, data)
    CreateThread(function()
        local res = PVP.Localize(lib.callback.await(name, false, data))
        if res and not res.ok and res.error then PVP.SendUI('notify', { type = 'error', text = res.error }) end
    end)
end

--- Teclas das propostas: partida encontrada (aceitar / continuar à procura / cancelar) e pedido para completar.
local function promptKeys()
    local m = PVP.match
    if m and m.phase == 'accept' and not m.meAccepted then
        DisableControlAction(0, KEY_ACCEPT, true)
        DisableControlAction(0, KEY_WAIT, true)
        DisableControlAction(0, KEY_CANCEL, true)
        if IsDisabledControlJustPressed(0, KEY_ACCEPT) then call('pvp:match:accept')
        elseif IsDisabledControlJustPressed(0, KEY_WAIT) then call('pvp:match:decline')
        elseif m.alt and IsDisabledControlJustPressed(0, KEY_CANCEL) then call('pvp:mm:cancel') end
        return
    end
    local fill = Ffa.fill
    if fill then
        if GetGameTimer() > fill.untilT then
            Ffa.fill = nil
            return
        end
        DisableControlAction(0, KEY_ACCEPT, true)
        DisableControlAction(0, KEY_WAIT, true)
        if IsDisabledControlJustPressed(0, KEY_ACCEPT) or IsDisabledControlJustPressed(0, KEY_WAIT) then
            local accept = IsDisabledControlJustPressed(0, KEY_ACCEPT)
            Ffa.fill = nil
            PVP.SendUI('mm:fillClear')
            call('pvp:mm:fillRespond', { accept = accept })
        end
        return
    end
    -- Sem proposta: F3 cancela a procura (volta ao lobby).
    DisableControlAction(0, KEY_CANCEL, true)
    if IsDisabledControlJustPressed(0, KEY_CANCEL) then call('pvp:mm:cancel') end
end

-- Balas infinitas no FFA (pedido do Antonio, 20/12): a arma na mão nunca fica sem balas (recarrega normalmente).
local UNARMED = GetHashKey('WEAPON_UNARMED')
local infinite = {} -- [hash da arma] = true (para desligar ao sair)

local function keepAmmo(ped)
    local ok, weapon = GetCurrentPedWeapon(ped, true)
    if not ok or weapon == UNARMED or weapon == 0 then return end
    if not infinite[weapon] then
        infinite[weapon] = true
        SetPedInfiniteAmmo(ped, true, weapon)
    end
    local okMax, max = GetMaxAmmo(ped, weapon)
    if okMax and max and max > 0 and GetAmmoInPedWeapon(ped, weapon) < max then SetPedAmmo(ped, weapon, max) end
end

local function stopInfiniteAmmo(ped)
    for weapon in pairs(infinite) do SetPedInfiniteAmmo(ped, false, weapon) end
    infinite = {}
end

-- Rádio do grupo no FFA: a mesma tecla das partidas (Definições → Teclas → Falar na rádio). O canal é o
-- servidor que o põe (server/ffa.lua); aqui só se carrega/larga o +radiotalk do pma-voice.
local radioDown = false

local function radioKey()
    local control = Config.Keys.Options[PVP.Keys().radio]
    if not control then return end
    DisableControlAction(0, control, true)
    if IsDisabledControlJustPressed(0, control) and not radioDown then
        radioDown = true
        ExecuteCommand('+radiotalk')
    elseif radioDown and not IsDisabledControlPressed(0, control) then
        radioDown = false
        ExecuteCommand('-radiotalk')
    end
end

local function radioRelease()
    if radioDown then radioDown = false; ExecuteCommand('-radiotalk') end
end

-- Antitank também no FFA (pedido do Antonio, 21/12): as mesmas regras das partidas (Config.Game.AntiTank) — um
-- tiro na cabeça de outro jogador até à distância da arma mata logo e tira o colete (.50 sem limite). No FFA não
-- há equipas: qualquer jogador conta. Aplicado no jogo de quem leva o tiro, como em client/game.lua.
local AT = Config.Game.AntiTank or {}
local AT_DIST, AT_HEAD = {}, {}
for name, dist in pairs(AT.HeadshotDistance or {}) do AT_DIST[GetHashKey(name) & 0xFFFFFFFF] = dist end
for _, b in ipairs(AT.Bones or { 31086, 12844 }) do AT_HEAD[b] = true end

AddEventHandler('entityDamaged', function(victim, attacker, weapon)
    if not Ffa.active or not AT.Enabled then return end
    local me = PlayerPedId()
    if victim ~= me or isDead(me) or not attacker or attacker == me or not DoesEntityExist(attacker) then return end
    if IsEntityAVehicle(attacker) then attacker = GetPedInVehicleSeat(attacker, -1) end
    if not attacker or attacker == 0 or not IsEntityAPed(attacker) or not IsPedAPlayer(attacker) then return end
    local maxDist = AT_DIST[(tonumber(weapon) or 0) & 0xFFFFFFFF]
    if not maxDist then return end
    local hit, bone = GetPedLastDamageBone(victim)
    if not hit or not AT_HEAD[bone] then return end
    if #(GetPedBoneCoords(me, bone, 0.0, 0.0, 0.0) - GetEntityCoords(attacker)) > maxDist then return end
    headKill = { attacker = GetPlayerServerId(NetworkGetPlayerIndexFromPed(attacker)), at = GetGameTimer() }
    SetPedArmour(victim, 0)
    SetEntityHealth(victim, 0)
end)

-- Último jogador que me acertou (pedido do Antonio, 21/12): às vezes o GTA não regista quem matou
-- (GetPedSourceOfDeath dá 0) e a morte ficava sem "Morreste para X" / "Mataste X". Usa-se quem acertou há pouco.
local LAST_HIT_MS = 5000
local lastHit = nil -- { id, at }

AddEventHandler('gameEventTriggered', function(name, args)
    if not Ffa.active or name ~= 'CEventNetworkEntityDamage' then return end
    local victim, attacker = args[1], args[2]
    if victim ~= PlayerPedId() or not attacker or attacker == victim or not DoesEntityExist(attacker) then return end
    if IsEntityAVehicle(attacker) then attacker = GetPedInVehicleSeat(attacker, -1) end
    if not attacker or attacker == 0 or not IsEntityAPed(attacker) or not IsPedAPlayer(attacker) then return end
    local id = GetPlayerServerId(NetworkGetPlayerIndexFromPed(attacker))
    if id and id > 0 then lastHit = { id = id, at = GetGameTimer() } end
end)

-- "Mataste X" no momento do abate (pedido do Antonio, 21/12): o jogo de quem mata vê logo a morte do outro e mostra
-- o aviso sem esperar pela volta vítima -> servidor -> eu. O aviso do servidor chega depois e só corrige o nome/headshot.
local names = {}       -- [id do servidor] = nome do PVP (o servidor manda ao entrar no FFA)
local shownKill = {}   -- [id da vítima] = GetGameTimer() do aviso local
local watching = {}    -- [ped] = true enquanto se espera que a vida a 0 do antitank chegue
local KILL_DEDUP_MS = 4000

RegisterNetEvent('pvp:ffa:names', function(list)
    if type(list) ~= 'table' then return end
    for id, n in pairs(list) do names[tonumber(id)] = n or nil end
end)

local function localKill(ped)
    local idx = NetworkGetPlayerIndexFromPed(ped)
    local id = idx and idx ~= -1 and GetPlayerServerId(idx) or 0
    if not id or id <= 0 then return end
    local now = GetGameTimer()
    if shownKill[id] and now - shownKill[id] < KILL_DEDUP_MS then return end
    shownKill[id] = now
    local hit, bone = GetPedLastDamageBone(ped)
    PVP.SendUI('ffa:kill', { victim = names[id] or GetPlayerName(idx), headshot = hit and AT_HEAD[bone] == true or false })
end

AddEventHandler('gameEventTriggered', function(name, args)
    if not Ffa.active or name ~= 'CEventNetworkEntityDamage' then return end
    local victim, attacker, fatal = args[1], args[2], args[6]
    local me = PlayerPedId()
    if attacker ~= me or victim == me or not victim or not DoesEntityExist(victim) then return end
    if not IsEntityAPed(victim) or not IsPedAPlayer(victim) then return end
    if fatal == 1 or IsPedFatallyInjured(victim) then return localKill(victim) end
    -- Tiro na cabeça: o antitank mata no jogo da vítima e a vida a 0 chega cá um pouco depois.
    local hit, bone = GetPedLastDamageBone(victim)
    if not hit or not AT_HEAD[bone] or watching[victim] then return end
    watching[victim] = true
    CreateThread(function()
        local untilAt = GetGameTimer() + 800
        while Ffa.active and GetGameTimer() < untilAt and DoesEntityExist(victim) do
            if IsPedFatallyInjured(victim) then localKill(victim) break end
            Wait(0)
        end
        watching[victim] = nil
    end)
end)

--- Quem me matou (id do servidor) ou 0: o antitank guarda-o (o GTA pode não saber, fui eu a pôr a vida a 0);
--- senão o GTA; senão quem me acertou nos últimos segundos.
local function killerOf(ped)
    if headKill and GetGameTimer() - headKill.at < 3000 then return headKill.attacker, true end
    local src = GetPedSourceOfDeath(ped)
    if src and src ~= 0 and src ~= ped then
        if IsEntityAVehicle(src) then src = GetPedInVehicleSeat(src, -1) end
        if src and src ~= 0 and IsEntityAPed(src) and IsPedAPlayer(src) then
            local id = GetPlayerServerId(NetworkGetPlayerIndexFromPed(src))
            if id and id > 0 then return id, false end
        end
    end
    if lastHit and GetGameTimer() - lastHit.at < LAST_HIT_MS then return lastHit.id, false end
    return 0, false
end

--- Abre/fecha a escolha de arma (TAB). A NUI fica com o rato; Esc, TAB ou escolher uma arma fecham.
local function setPicker(open)
    open = open and Ffa.active or false
    if open == pickerOpen then return end
    pickerOpen = open
    SetNuiFocus(open, open)
    if open then
        local list = {}
        for _, w in ipairs(Weapons.List) do
            if w.category ~= 'melee' then list[#list + 1] = { id = w.id, label = w.label, category = w.category } end
        end
        PVP.SendUI('ffa:weapons', { weapons = list, current = chosen })
    else
        PVP.SendUI('ffa:weaponsClose')
    end
end

RegisterNUICallback('ffa:weapon', function(data, cb)
    cb({})
    local id = type(data) == 'table' and data.id
    if not Ffa.active or not validWeapon(id) then return setPicker(false) end
    chosen = id
    SetResourceKvp(KVP_WEAPON, id)
    setPicker(false)
    TriggerServerEvent('pvp:ffa:weapon', id) -- vivo: troca já; morto: fica para o próximo spawn
end)

RegisterNUICallback('ffa:weaponsClose', function(_, cb)
    cb({})
    setPicker(false)
end)

local function weaponKeys(ped)
    DisableControlAction(0, KEY_WEAPONS, true) -- nada de roda de armas do GTA no FFA
    HideHudComponentThisFrame(19) -- HUD_WEAPON_WHEEL
    HideHudComponentThisFrame(20) -- HUD_WEAPON_WHEEL_STATS
    if pickerOpen then
        -- Uma proposta de partida tem as teclas F1/F2: fecha a escolha para não ficarem presas na NUI.
        local m = PVP.match
        if (m and m.phase == 'accept' and not m.meAccepted) or Ffa.fill then setPicker(false) end
        return
    end
    if IsDisabledControlJustPressed(0, KEY_WEAPONS) and not IsPauseMenuActive() then setPicker(true) end
end

-- Barreira invisível (pedido do Antonio, 21/12): quem passa o limite da zona morre (conta como morte normal, com
-- o tempo de respawn). Perto do limite aparece o aviso para voltar.
local EDGE_WARN = 20.0

local function loop()
    local my = token
    local deadSince, ammoAt, edge, outZone = nil, 0, false, false
    while Ffa.active do
        local ped = PlayerPedId()
        promptKeys()
        radioKey()
        weaponKeys(ped)
        if AT.Enabled and not isDead(ped) then
            -- Capacetes não protegem da bala na cabeça (flag 438 = DisableHelmetArmor), como nas partidas.
            SetPedConfigFlag(ped, 438, true)
            SetPedSuffersCriticalHits(ped, true)
        end
        SetPlayerCanDoDriveBy(PlayerId(), false)
        if GetGameTimer() - ammoAt > 250 then
            ammoAt = GetGameTimer()
            keepAmmo(ped)
        end
        if isDead(ped) then
            if not deadSince then
                deadSince = GetGameTimer()
                local killer, head = killerOf(ped)
                if outZone then killer, head = 0, false end
                headKill, lastHit = nil, nil
                -- O servidor confirma e devolve o nome de quem matou (e avisa quem matou: "Mataste X").
                TriggerServerEvent('pvp:ffa:died', killer, head == true, outZone)
                PVP.SendUI('ffa:dead', { respawn = info.respawn or 3, cause = outZone and 'zone' or (killer ~= 0 and 'player' or 'other') })
                if edge then edge = false; PVP.SendUI('ffa:edge', false) end
            end
            if GetGameTimer() - deadSince > (info.respawn or 3) * 1000 then
                deadSince = GetGameTimer() + 4000 -- não volta a pedir enquanto o servidor responde
                TriggerServerEvent('pvp:ffa:respawn')
            end
        else
            if deadSince then deadSince = nil; outZone = false; PVP.SendUI('ffa:alive') end
            local p, c = GetEntityCoords(ped), info.center
            local dist, bounds = math.sqrt((p.x - c.x) ^ 2 + (p.y - c.y) ^ 2), info.bounds or 170.0
            local near = dist > bounds - EDGE_WARN
            if near ~= edge then edge = near; PVP.SendUI('ffa:edge', near) end
            if dist > bounds and not IsScreenFadedOut() then
                outZone = true
                SetPedArmour(ped, 0)
                SetEntityHealth(ped, 0)
            end
        end
        Wait(0)
    end
end

RegisterNetEvent('pvp:ffa:start', function(data)
    if Ffa.active or (Game and Game.active) or (Ruin and Ruin.active) or type(data) ~= 'table' then return end
    Ffa.active, Ffa.fill = true, nil
    info = { bounds = data.bounds, center = data.center, respawn = data.respawn }
    PVP.CloseLobby()
    PVP.SendUI('ffa:start')
    wearOwnSkin(data.skin)
    DisplayRadar(false)
    CreateThread(loop)
    spawnAt(data.spawn)
end)

-- Resposta do servidor à morte: quem me matou (nome do PVP) / a quem eu matei.
RegisterNetEvent('pvp:ffa:killedBy', function(data)
    if Ffa.active and type(data) == 'table' then PVP.SendUI('ffa:dead', data) end
end)

RegisterNetEvent('pvp:ffa:kill', function(data)
    if not Ffa.active or type(data) ~= 'table' then return end
    local id = tonumber(data.id)
    if id and shownKill[id] and GetGameTimer() - shownKill[id] < KILL_DEDUP_MS then
        -- Já mostrado no momento do abate: só acerta o nome e o headshot, sem repetir nem contar outra vez.
        shownKill[id] = nil
        return PVP.SendUI('ffa:kill', { victim = data.victim, headshot = data.headshot, update = true })
    end
    PVP.SendUI('ffa:kill', data)
end)

RegisterNetEvent('pvp:ffa:respawn', function(spawn)
    if Ffa.active and type(spawn) == 'table' then spawnAt(spawn) end
end)

--- Sai do FFA. lobby: volta a abrir o lobby (não quando a partida já começou).
function Ffa.Stop(lobby)
    if not Ffa.active then return end
    setPicker(false)
    Ffa.active, Ffa.fill = false, nil
    token = token + 1
    PVP.SendUI('ffa:stop')
    local ped = PlayerPedId()
    if isDead(ped) then
        local p = GetEntityCoords(ped)
        NetworkResurrectLocalPlayer(p.x, p.y, p.z, 0.0, 0, false)
        TriggerEvent('esx:onPlayerSpawn')
        ped = PlayerPedId()
    end
    stopInfiniteAmmo(ped)
    radioRelease()
    RemoveAllPedWeapons(ped, true)
    SetPedArmour(ped, 0)
    SetPlayerCanDoDriveBy(PlayerId(), true)
    if IsScreenFadedOut() or IsScreenFadingOut() then DoScreenFadeIn(0) end
    if lobby and not (Game and Game.active) then
        Wait(150)
        PVP.OpenLobby()
    end
end

RegisterNetEvent('pvp:ffa:stop', function() Ffa.Stop(true) end)
RegisterNetEvent('pvp:game:start', function() Ffa.Stop(false) end) -- segurança: a partida começa sempre fora do FFA

AddEventHandler('onResourceStop', function(resource)
    if resource == GetCurrentResourceName() and Ffa.active then
        RemoveAllPedWeapons(PlayerPedId(), true)
        DoScreenFadeIn(0)
    end
end)

-- Staff (/pvpffa ver): mostra os spawns definidos no mapa (blips) e no chão (marcadores com o número).
local staffShow, staffPoints, staffBlips = false, {}, {}

local function clearBlips()
    for _, b in ipairs(staffBlips) do RemoveBlip(b) end
    staffBlips = {}
end

local function drawBlips()
    clearBlips()
    if not staffShow then return end
    for i, p in ipairs(staffPoints) do
        local b = AddBlipForCoord(p.x + 0.0, p.y + 0.0, p.z + 0.0)
        SetBlipSprite(b, 1)
        SetBlipColour(b, 46)
        SetBlipScale(b, 0.7)
        ShowNumberOnBlip(b, i)
        staffBlips[#staffBlips + 1] = b
    end
end

RegisterNetEvent('pvp:ffa:staffPoints', function(list)
    staffPoints = type(list) == 'table' and list or {}
    drawBlips()
end)

local function setShow(on)
    if staffShow == on then return end
    staffShow = on
    drawBlips()
    if not staffShow then return end
    CreateThread(function()
        while staffShow do
            local me = GetEntityCoords(PlayerPedId())
            for i, p in ipairs(staffPoints) do
                local x, y, z = p.x + 0.0, p.y + 0.0, p.z + 0.0
                if #(me - vector3(x, y, z)) < 120.0 then
                    DrawMarker(1, x, y, z - 0.05, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.2, 1.2, 0.6, 245, 185, 66, 150, false, false, 2, false, nil, nil, false)
                    local h = math.rad((p.h or 0.0) + 0.0)
                    DrawMarker(2, x - math.sin(h) * 0.9, y + math.cos(h) * 0.9, z + 0.4, 0.0, 0.0, 0.0, 90.0, (p.h or 0.0) + 0.0, 0.0, 0.4, 0.4, 0.4, 255, 255, 255, 180, false, false, 2, false, nil, nil, false)
                    local onScreen, sx, sy = World3dToScreen2d(x, y, z + 1.2)
                    if onScreen then
                        SetTextScale(0.0, 0.4)
                        SetTextFont(4)
                        SetTextCentre(true)
                        SetTextOutline()
                        SetTextColour(255, 255, 255, 230)
                        BeginTextCommandDisplayText('STRING')
                        AddTextComponentSubstringPlayerName(('FFA %d'):format(i))
                        EndTextCommandDisplayText(sx, sy)
                    end
                end
            end
            Wait(0)
        end
    end)
end

RegisterNetEvent('pvp:ffa:staffShow', function(list)
    staffPoints = type(list) == 'table' and list or {}
    setShow(not staffShow)
    TriggerEvent('chat:addMessage', { args = { 'FFA', staffShow and ('%d spawns à vista. /pvpffa ver para esconder.'):format(#staffPoints) or 'Spawns escondidos.' } })
end)

-- Gestor de spawns do FFA (/pvpffa, só admins), como o gestor de mapas: a NUI só pede, o servidor confirma o
-- admin e usa a posição dele. "Ir" fecha o menu e leva-te ao spawn; volta com /pvpffa.
local menuOpen = false

local function notify(kind, text) PVP.SendUI('notify', { type = kind, text = text }) end

local function request(data)
    local res = lib.callback.await('pvp:ffaadmin', false, data)
    if type(res) ~= 'table' then return { ok = false, error = 'Sem resposta do servidor.' } end
    if res.state then res.state.showing = staffShow end
    return res
end

local function setMenu(on, state)
    menuOpen = on
    SetNuiFocus(on, on)
    if on then PVP.SendUI('ffaspawns:open', state) else PVP.SendUI('ffaspawns:close') end
end

local function openMenu()
    if Game and Game.active then return notify('error', 'Não podes usar isto durante uma partida.') end
    local res = request({ action = 'list' })
    if not res.ok then return notify('error', res.error or Config.Text.NoPermission) end
    if Lobby and Lobby.open then PVP.CloseLobby() end
    setMenu(true, res.state)
end

RegisterNetEvent('pvp:ffa:staffMenu', function() CreateThread(openMenu) end)

RegisterNUICallback('ffaspawns:close', function(_, cb)
    cb({})
    setMenu(false)
end)

RegisterNUICallback('ffaspawns:action', function(data, cb)
    if type(data) ~= 'table' then return cb({ ok = false }) end
    if data.action == 'show' then
        local res = request({ action = 'list' })
        if not res.ok then return cb(res) end
        staffPoints = res.state.spawns or {}
        setShow(data.value == true)
        res.state.showing = staffShow
        return cb(res)
    end
    local res = request(data)
    cb(res)
    if res.ok and data.action == 'goto' then
        setMenu(false)
        notify('info', 'Estás no spawn. /pvpffa para voltar ao menu.')
    end
end)

AddEventHandler('onResourceStop', function(res) if res == GetCurrentResourceName() then clearBlips() end end)

-- Stab City: a roulote do Trevor (parque das roulotes dos Lost, ~49.5, 3744.5) é um IPL que o jogo só carrega na
-- história. Sem ele fica só a base vazia no meio do FFA.
CreateThread(function()
    if not IsIplActive('methtrailer_grp1') then RequestIpl('methtrailer_grp1') end
end)
