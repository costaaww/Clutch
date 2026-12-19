-- Aba Admin (client): só reencaminha para o servidor, que verifica a permissão em cada ação.
for _, name in ipairs({ 'get', 'kick', 'ban', 'unban', 'endMatch', 'spectate', 'closeReport', 'clip', 'store', 'warn', 'restart' }) do
    PVP.Forward('admin:' .. name, 'pvp:admin:' .. name)
end

local roaming = false -- saiu do lobby pela aba Admin (o noclip fora do lobby, no fim deste ficheiro, só funciona assim)

-- Sair do lobby: o servidor confirma (admin e disponível) e o lobby fecha. Voltar: /lobby.
RegisterNUICallback('admin:leaveLobby', function(_, cb)
    local res = PVP.Localize(lib.callback.await('pvp:admin:leaveLobby', false))
    cb(res)
    if res.ok then
        PVP.CloseLobby()
        roaming = true
    end
end)

-- Aviso da staff a todos (/aviso ou aba Admin > Aviso): faixa no topo do ecrã + som, no lobby e em jogo.
RegisterNetEvent('pvp:warning', function(text)
    if type(text) ~= 'string' or text == '' then return end
    PlaySoundFrontend(-1, 'TIMER_STOP', 'HUD_MINI_GAME_SOUNDSET', true)
    PVP.SendUI('warning', { text = text })
end)

-- Passou a admin / deixou de ser (/pvpgrupo): a NUI mostra ou esconde a aba Admin.
RegisterNetEvent('pvp:admin:changed', function(admin, staff) PVP.SendUI('lobby:admin', { admin = admin == true, staff = staff == true }) end)

local watching   -- estado da partida observada (pvp:admin:spectateState)
local target     -- server id do jogador observado

local function alivePlayers()
    local list = {}
    for _, side in ipairs({ 'attackers', 'defenders' }) do
        for _, p in ipairs(watching and watching.teams[side] or {}) do
            if p.alive and not p.left then list[#list + 1] = p end
        end
    end
    return list
end

local function sendOverlay()
    local name
    for _, p in ipairs(alivePlayers()) do
        if p.id == target then name = p.name end
    end
    PVP.SendUI('admin:spectate', { state = watching, target = name })
end

--- Passa ao jogador vivo seguinte (dir = 1) ou anterior (dir = -1).
local function cycle(dir)
    local list = alivePlayers()
    if #list == 0 then target = nil return sendOverlay() end
    local index = 0
    for i, p in ipairs(list) do
        if p.id == target then index = i end
    end
    target = list[index == 0 and 1 or (index - 1 + dir) % #list + 1].id
    sendOverlay()
end

-- Câmara própria à volta do observado: o rato roda (órbita), a roda do rato aproxima/afasta.
local orbit = { cam = nil, yaw = 0.0, pitch = -12.0, dist = 4.5 }

local function orbitCamera(tped)
    if not orbit.cam then
        orbit.cam = CreateCam('DEFAULT_SCRIPTED_CAMERA', true)
        orbit.yaw = GetEntityHeading(tped)
        RenderScriptCams(true, true, 300, true, false)
    end
    orbit.yaw = orbit.yaw - GetDisabledControlNormal(0, 1) * 8.0                       -- rato X
    orbit.pitch = math.max(-70.0, math.min(40.0, orbit.pitch - GetDisabledControlNormal(0, 2) * 6.0)) -- rato Y
    if IsDisabledControlJustPressed(0, 241) then orbit.dist = math.max(1.5, orbit.dist - 0.6) end  -- roda para cima
    if IsDisabledControlJustPressed(0, 242) then orbit.dist = math.min(14.0, orbit.dist + 0.6) end -- roda para baixo
    local c = GetEntityCoords(tped) + vec3(0.0, 0.0, 0.6)
    local y, p = math.rad(orbit.yaw), math.rad(orbit.pitch)
    local x = c.x + math.sin(y) * math.cos(p) * orbit.dist
    local yy = c.y - math.cos(y) * math.cos(p) * orbit.dist
    local z = c.z - math.sin(p) * orbit.dist
    SetCamCoord(orbit.cam, x, yy, z)
    PointCamAtCoord(orbit.cam, c.x, c.y, c.z)
end

local function stopOrbit()
    if not orbit.cam then return end
    RenderScriptCams(false, true, 300, true, false)
    DestroyCam(orbit.cam, false)
    orbit.cam = nil
end

local function spectateLoop()
    local ped = PlayerPedId()
    local current, lastHud
    while watching do
        ped = PlayerPedId()
        SetEntityVisible(ped, false, false)
        SetEntityCollision(ped, false, false)
        FreezeEntityPosition(ped, true)
        SetEntityInvincible(ped, true)

        local player = target and GetPlayerFromServerId(target) or -1
        local tped = player ~= -1 and GetPlayerPed(player) or 0
        if tped ~= 0 and DoesEntityExist(tped) then
            -- O próprio PED acompanha o observado (escondido por baixo dele) para o OneSync continuar a enviá-lo.
            local c = GetEntityCoords(tped)
            SetEntityCoordsNoOffset(ped, c.x, c.y, c.z - 8.0, false, false, false)
            if current ~= tped then
                NetworkSetInSpectatorMode(true, tped)
                current = tped
            end
        elseif current then
            NetworkSetInSpectatorMode(false, ped)
            current = nil
        end

        -- HUD do observado (vida, colete, munição, arma na mão): só vai para a NUI quando muda.
        if target then
            local v, pub = Game.RemoteHud(target)
            local weapon = pub.slot == 'knife' and 'knife' or pub.slot and pub[pub.slot] or nil
            local hud = { hp = v.hp, armour = v.armour, clip = v.clip, reserve = v.reserve, weapon = weapon }
            local key = json.encode(hud)
            if key ~= lastHud then
                lastHud = key
                PVP.SendUI('admin:spectateHud', hud)
            end
        elseif lastHud then
            lastHud = nil
            PVP.SendUI('admin:spectateHud', false)
        end

        for _ = 1, 25 do -- ~0,5 s a ler teclas antes de reposicionar
            -- Tudo desligado (cliques do rato incluídos: já não fazem nada); sem push-to-talk, o admin nunca fala.
            DisableAllControlActions(0)
            if tped ~= 0 and DoesEntityExist(tped) then orbitCamera(tped) end
            if IsDisabledControlJustPressed(0, 175) or IsDisabledControlJustPressed(0, 38) then cycle(1) end  -- seta direita / E
            if IsDisabledControlJustPressed(0, 174) or IsDisabledControlJustPressed(0, 44) then cycle(-1) end -- seta esquerda / Q
            if IsDisabledControlJustPressed(0, 177) then -- Backspace: a única forma de sair
                stopOrbit()
                lib.callback.await('pvp:admin:stopSpectate', false)
                return
            end
            if not watching then break end
            Wait(0)
        end
    end
end

RegisterNetEvent('pvp:admin:spectate', function(data)
    PVP.CloseLobby()
    watching, target = data.state, nil
    local ped = PlayerPedId()
    SetEntityVisible(ped, false, false)
    SetEntityCollision(ped, false, false)
    FreezeEntityPosition(ped, true)
    SetEntityCoordsNoOffset(ped, data.center.x, data.center.y, data.center.z + 30.0, false, false, false)
    SetTimeout(1500, function() if watching then cycle(1) end end) -- dá tempo ao OneSync de enviar os jogadores
    sendOverlay()
    CreateThread(spectateLoop)
end)

RegisterNetEvent('pvp:admin:spectateState', function(state)
    if not watching then return end
    watching = state
    local still = false
    for _, p in ipairs(alivePlayers()) do
        if p.id == target then still = true end
    end
    if still then sendOverlay() else cycle(1) end
end)

RegisterNetEvent('pvp:admin:spectateEnd', function()
    if not watching then return end
    watching, target = nil, nil
    stopOrbit()
    local ped = PlayerPedId()
    NetworkSetInSpectatorMode(false, ped)
    SetEntityVisible(ped, true, false)
    SetEntityCollision(ped, true, true)
    FreezeEntityPosition(ped, false)
    SetEntityInvincible(ped, false)
    PVP.SendUI('admin:spectate', false)
    PVP.SendUI('admin:spectateHud', false)
    PVP.OpenLobby()
end)

-- ------------------------------------------------------------------ noclip fora do lobby
-- Depois de "Sair do lobby", a staff liga e desliga o noclip com F9 (a tecla do menu da staff da Ruína: na Ruína o
-- F9 abre esse menu e isto não faz nada) ou /pvp_noclip. Mesmo movimento do noclip da Ruína (client/noclip.lua).
-- O servidor confirma que é staff e que está disponível, fora de partidas e da Ruína. Desliga-se sozinho ao voltar
-- ao lobby, entrar numa partida ou na Ruína, ao assistir uma partida ou ao morrer.
local freeNoclip = false

local function notify(kind, text) PVP.SendUI('notify', { type = kind, text = PVP.T(text) }) end

local function noclipBlocked() return Lobby.open or Game.active or Ruin.active or watching ~= nil end

--- restore: devolve o ped ao normal (visível, com colisões, pousado). Sem restore, quem tomou conta do ped
--- (lobby, Ruína, assistir) já o põe como precisa.
local function stopFreeNoclip(restore)
    if not freeNoclip then return end
    freeNoclip = false
    local ped = PlayerPedId()
    if restore then
        Noclip.Hide(ped, false)
        if not IsEntityDead(ped) then Noclip.Land(ped) end
    else
        SetEveryoneIgnorePlayer(PlayerId(), false)
        SetPlayerCanBeHassledByGangs(PlayerId(), true)
    end
end

local function freeNoclipLoop()
    while freeNoclip do
        local ped = PlayerPedId()
        if Lobby.open or Ruin.active or watching then stopFreeNoclip(false) break end
        if Game.active or IsEntityDead(ped) or IsPedFatallyInjured(ped) then stopFreeNoclip(true) break end
        Noclip.Step(ped)
        Wait(0)
    end
end

local function toggleFreeNoclip()
    if freeNoclip then
        stopFreeNoclip(true)
        return notify('info', 'Noclip desligado.')
    end
    if not roaming or noclipBlocked() then return end
    local res = PVP.Localize(lib.callback.await('pvp:admin:noclip', false, { on = true }))
    if not res.ok then return notify('error', res.error) end
    if freeNoclip or not roaming or noclipBlocked() then return end
    local ped = PlayerPedId()
    if IsEntityDead(ped) or IsPedFatallyInjured(ped) then return end
    Noclip.LeaveVehicle(ped)
    freeNoclip = true
    Noclip.Hide(ped, true)
    notify('success', 'Noclip ligado. Espaço sobe, Ctrl desce, Shift mais rápido.')
    CreateThread(freeNoclipLoop)
end

RegisterCommand('pvp_noclip', function() CreateThread(toggleFreeNoclip) end, false)
RegisterKeyMapping('pvp_noclip', 'Staff: noclip fora do lobby', 'keyboard', (Config.Ruin and Config.Ruin.StaffKey) or 'F9')

AddEventHandler('onResourceStop', function(resource)
    if resource ~= GetCurrentResourceName() or not freeNoclip then return end
    Noclip.Hide(PlayerPedId(), false)
end)

-- Volta ao lobby depois de "Sair do lobby". Não faz nada a meio de uma partida ou enquanto assiste.
RegisterCommand('lobby', function()
    -- Na Ruína volta-se ao lobby só pelo NPC LOBBY de uma safe zone: uma tecla ligada ao /lobby (ex.: F2, que lá é o
    -- curar colete) não faz nada, nem aviso.
    if Ruin.active then return end
    if Game.active or watching then return end
    stopFreeNoclip(true)
    roaming = false
    PVP.OpenLobby()
end, false)
