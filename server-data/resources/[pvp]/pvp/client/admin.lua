-- Aba Admin (client): só reencaminha para o servidor, que verifica a permissão em cada ação.
for _, name in ipairs({ 'get', 'kick', 'ban', 'unban', 'endMatch', 'spectate', 'closeReport', 'store' }) do
    PVP.Forward('admin:' .. name, 'pvp:admin:' .. name)
end

-- Sair do lobby: o servidor confirma (admin e disponível) e o lobby fecha. Voltar: /lobby.
RegisterNUICallback('admin:leaveLobby', function(_, cb)
    local res = PVP.Localize(lib.callback.await('pvp:admin:leaveLobby', false))
    cb(res)
    if res.ok then PVP.CloseLobby() end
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
            DisableAllControlActions(0)
            EnableControlAction(0, 249, true) -- push-to-talk
            if IsDisabledControlJustPressed(0, 175) then cycle(1) end  -- seta direita
            if IsDisabledControlJustPressed(0, 174) then cycle(-1) end -- seta esquerda
            if IsDisabledControlJustPressed(0, 177) then               -- Backspace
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

-- Volta ao lobby depois de "Sair do lobby". Não faz nada a meio de uma partida ou enquanto assiste.
RegisterCommand('lobby', function()
    if Game.active or watching then return end
    PVP.OpenLobby()
end, false)
