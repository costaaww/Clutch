-- Menu da staff na Ruína (F9 ou /ruina): lista dos jogadores da Ruína com ir ter, trazer, ver (spectate), curar,
-- reviver, dar e tirar Points e itens, ver o inventário e mandar para o lobby, mais o noclip e o teleporte para o
-- ponto marcado no mapa. O servidor (server/ruin_staff.lua) valida tudo; aqui só se faz o que ele devolve.
-- Noclip: WASD e a câmara, Espaço sobe, Ctrl desce, Shift mais rápido, Alt mais devagar.
local R = Config.Ruin

local noclip = false
local spectating -- server id de quem a staff está a ver
local savedPos   -- onde a staff estava antes de começar a ver alguém

local NOCLIP_CONTROLS = { 21, 22, 30, 31, 32, 33, 34, 35, 36, 19, 24, 25, 44, 37, 140, 141, 142, 143, 257, 263, 264 }
local STOP_CONTROL = 194 -- Backspace (INPUT_FRONTEND_RRIGHT): sai do spectate

local function feed(text, kind) Ruin.Feed(text, kind) end

--- A staff fica invisível para os outros, sem colisões e invencível (noclip e spectate).
local function hide(ped, on)
    SetEntityVisible(ped, not on, false)
    SetEntityCollision(ped, not on, not on)
    SetEntityInvincible(ped, on)
    FreezeEntityPosition(ped, on)
    SetEveryoneIgnorePlayer(PlayerId(), on)
    SetPlayerCanBeHassledByGangs(PlayerId(), not on)
    if not on then ResetEntityAlpha(ped) end
end

function Ruin.StaffHidden() return noclip or spectating ~= nil end

local function call(action, data)
    data = type(data) == 'table' and data or {}
    data.action = action
    return lib.callback.await('pvp:ruin:staff:action', false, data)
end

-- ------------------------------------------------------------------ noclip

local function noclipLoop()
    while noclip and Ruin.active do
        local ped = PlayerPedId()
        for _, c in ipairs(NOCLIP_CONTROLS) do DisableControlAction(0, c, true) end
        SetEntityLocallyVisible(ped) -- a staff vê-se a si própria; os outros não
        SetEntityVisible(ped, false, false)
        SetEntityCollision(ped, false, false)
        FreezeEntityPosition(ped, true)
        SetEntityInvincible(ped, true)
        local rot = GetGameplayCamRot(2)
        local rx, rz = math.rad(rot.x), math.rad(rot.z)
        local forward = vector3(-math.sin(rz) * math.cos(rx), math.cos(rz) * math.cos(rx), math.sin(rx))
        local right = vector3(math.cos(rz), math.sin(rz), 0.0)
        local move = vector3(0.0, 0.0, 0.0)
        if IsDisabledControlPressed(0, 32) then move = move + forward end -- W
        if IsDisabledControlPressed(0, 33) then move = move - forward end -- S
        if IsDisabledControlPressed(0, 34) then move = move - right end   -- A
        if IsDisabledControlPressed(0, 35) then move = move + right end   -- D
        if IsDisabledControlPressed(0, 22) then move = move + vector3(0.0, 0.0, 1.0) end -- Espaço
        if IsDisabledControlPressed(0, 36) then move = move - vector3(0.0, 0.0, 1.0) end -- Ctrl
        local speed = 12.0
        if IsDisabledControlPressed(0, 21) then speed = 60.0 elseif IsDisabledControlPressed(0, 19) then speed = 3.0 end
        local p = GetEntityCoords(ped)
        if #move > 0.0 then
            local n = p + move / #move * speed * GetFrameTime()
            SetEntityCoordsNoOffset(ped, n.x, n.y, n.z, true, true, true)
        end
        SetEntityHeading(ped, rot.z)
        Wait(0)
    end
end

local function setNoclip(on, tell)
    if on == noclip then return end
    if on and spectating then return feed('Sai primeiro do spectate.', 'error') end
    local ped = PlayerPedId()
    if on and GetVehiclePedIsIn(ped, false) ~= 0 then
        local p = GetEntityCoords(ped)
        ClearPedTasksImmediately(ped)
        SetEntityCoordsNoOffset(ped, p.x, p.y, p.z + 1.0, false, false, false)
    end
    if tell ~= false then
        local res = call('noclip', { on = on })
        if type(res) ~= 'table' or not res.ok then return feed(type(res) == 'table' and res.error or 'Algo de errado aconteceu', 'error') end
    end
    noclip = on
    hide(ped, on)
    if on then
        feed('Noclip ligado. Espaço sobe, Ctrl desce, Shift mais rápido.', 'success')
        CreateThread(noclipLoop)
    else
        -- Pousa no chão onde está.
        local p = GetEntityCoords(ped)
        local found, gz = GetGroundZFor_3dCoord(p.x, p.y, p.z + 1.0, false)
        if found then SetEntityCoordsNoOffset(ped, p.x, p.y, gz, false, false, false) end
        feed('Noclip desligado.')
    end
end

-- ------------------------------------------------------------------ spectate

local function stopSpectate(tell)
    if not spectating then return end
    spectating = nil
    local ped = PlayerPedId()
    NetworkSetInSpectatorMode(false, ped)
    if savedPos then
        SetEntityCoordsNoOffset(ped, savedPos.x, savedPos.y, savedPos.z, false, false, false)
        SetEntityHeading(ped, savedPos.h)
    end
    savedPos = nil
    hide(ped, false)
    PVP.SendUI('ruin:staffSpectate', false)
    if tell ~= false then CreateThread(function() call('stopSpectate') end) end
end

local function startSpectate(target, pos, name)
    if noclip then setNoclip(false, true) end
    local ped = PlayerPedId()
    if not spectating then
        local p = GetEntityCoords(ped)
        savedPos = { x = p.x, y = p.y, z = p.z, h = GetEntityHeading(ped) }
    else
        NetworkSetInSpectatorMode(false, ped)
    end
    spectating = target
    hide(ped, true)
    if type(pos) == 'table' then SetEntityCoordsNoOffset(ped, pos.x, pos.y, pos.z - 25.0, false, false, false) end -- perto, para o carregar
    PVP.SendUI('ruin:staffSpectate', { name = name })
    CreateThread(function()
        local current, missingSince, nextFollow = 0, nil, 0
        while spectating == target and Ruin.active do
            local player = GetPlayerFromServerId(target)
            local tped = player ~= -1 and GetPlayerPed(player) or 0
            local now = GetGameTimer()
            if tped ~= 0 and DoesEntityExist(tped) then
                missingSince = nil
                if tped ~= current then
                    current = tped
                    NetworkSetInSpectatorMode(true, tped)
                end
                if now >= nextFollow then
                    nextFollow = now + 500
                    local tp = GetEntityCoords(tped)
                    SetEntityCoordsNoOffset(PlayerPedId(), tp.x, tp.y, tp.z - 25.0, false, false, false)
                end
            else
                missingSince = missingSince or now
                if now - missingSince > 6000 then
                    feed('O jogador já não está por perto.', 'error')
                    stopSpectate(true)
                    break
                end
            end
            DisableControlAction(0, STOP_CONTROL, true)
            if IsDisabledControlJustPressed(0, STOP_CONTROL) and not Ruin.Screen() then
                stopSpectate(true)
                break
            end
            Wait(0)
        end
    end)
end

-- ------------------------------------------------------------------ resultados do servidor

--- Faz no jogo da staff o que o servidor devolveu (ir ter, ver alguém...) e mostra a mensagem no feed.
local function apply(action, res)
    if type(res) ~= 'table' then return end
    if not res.ok then
        if res.error then feed(res.error, 'error') end
        return
    end
    if res.stopSpectate then stopSpectate(false) end
    if action == 'goTo' and res.pos then
        if spectating then stopSpectate(false) end
        local p = res.pos
        CreateThread(function()
            if noclip then
                SetEntityCoordsNoOffset(PlayerPedId(), p.x, p.y, p.z, false, false, false)
            else
                Ruin.MoveTo({ x = p.x, y = p.y, z = p.z, h = GetEntityHeading(PlayerPedId()) })
            end
        end)
    end
    if res.spectate then startSpectate(res.spectate, res.pos, res.name) end
    if res.noclip ~= nil and res.noclip ~= noclip then setNoclip(res.noclip, false) end
    if res.view then
        local v = res.view
        PVP.SendUI('ruin:staffView', v)
        print(('[pvp] ruína: inventário de %s (#%s), %s Points'):format(v.name, tostring(v.pid), tostring(v.points)))
        for _, group in ipairs({ { 'inventário', v.inventory }, { 'protegido', v.protected }, { 'stash', v.stash } }) do
            local parts = {}
            for _, e in ipairs(group[2] or {}) do parts[#parts + 1] = ('%dx %s'):format(e.count, e.label) end
            print(('  %s: %s'):format(group[1], #parts > 0 and table.concat(parts, ', ') or '-'))
        end
    end
    if res.message then feed(res.message, 'success') end
end

-- ------------------------------------------------------------------ menu (NUI)

local function sendList()
    local res = lib.callback.await('pvp:ruin:staff:list', false)
    if type(res) ~= 'table' or not res.ok then
        feed(type(res) == 'table' and res.error or Config.Text.ServerError, 'error')
        return false
    end
    res.noclip = noclip
    PVP.SendUI('ruin:staff', res)
    return true
end

local function openMenu()
    if not Ruin.active or not Ruin.staff then return end
    if Ruin.Screen() == 'staff' then return Ruin.CloseScreen() end
    if Ruin.Screen() or Ruin.IsDead() then return end
    CreateThread(function()
        if sendList() and Ruin.active and not Ruin.Screen() then
            PVP.SendUI('ruin:staffOpen')
            Ruin.OpenScreen('staff', false)
        end
    end)
end

RegisterCommand('ruina_staff', openMenu, false)
RegisterKeyMapping('ruina_staff', 'Ruína: menu da staff', 'keyboard', R.StaffKey or 'F9')

RegisterNUICallback('ruin:staff:action', function(data, cb)
    if type(data) ~= 'table' or type(data.action) ~= 'string' then return cb({ ok = false }) end
    local action = data.action
    local res = PVP.Localize(call(action, data))
    cb(res)
    apply(action, res)
    -- Ir ter, ver e noclip fecham o menu; o resto fica aberto com a lista atualizada.
    if res and res.ok and (action == 'goTo' or action == 'spectate') then
        Ruin.CloseScreen()
    elseif Ruin.Screen() == 'staff' then
        sendList()
    end
end)

RegisterNUICallback('ruin:staff:noclip', function(_, cb)
    cb({})
    Ruin.CloseScreen()
    CreateThread(function() setNoclip(not noclip) end)
end)

RegisterNUICallback('ruin:staff:refresh', function(_, cb)
    cb({})
    CreateThread(sendList)
end)

-- ------------------------------------------------------------------ teleporte para o ponto do mapa

local function tpm()
    local blip = GetFirstBlipInfoId(8)
    if not DoesBlipExist(blip) then return feed('Marca primeiro um ponto no mapa.', 'error') end
    local c = GetBlipInfoIdCoord(blip)
    CreateThread(function()
        local ped = PlayerPedId()
        DoScreenFadeOut(250)
        Wait(300)
        FreezeEntityPosition(ped, true)
        local z = c.z
        for h = 950.0, 0.0, -50.0 do
            SetEntityCoordsNoOffset(ped, c.x, c.y, h, false, false, false)
            RequestCollisionAtCoord(c.x, c.y, h)
            Wait(40)
            local found, gz = GetGroundZFor_3dCoord(c.x, c.y, h + 0.0, false)
            if found then z = gz + 1.0 break end
        end
        SetEntityCoordsNoOffset(ped, c.x, c.y, z, false, false, false)
        if not noclip then FreezeEntityPosition(ped, false) end
        DoScreenFadeIn(400)
    end)
end

RegisterNUICallback('ruin:staff:tpm', function(_, cb)
    cb({})
    Ruin.CloseScreen()
    tpm()
end)

-- ------------------------------------------------------------------ eventos do servidor

RegisterNetEvent('pvp:ruin:staff:open', function() openMenu() end)
RegisterNetEvent('pvp:ruin:staff:noclip', function()
    if Ruin.active and Ruin.staff then CreateThread(function() setNoclip(not noclip) end) end
end)
RegisterNetEvent('pvp:ruin:staff:tpm', function()
    if Ruin.active and Ruin.staff then tpm() end
end)
RegisterNetEvent('pvp:ruin:staff:result', function(action, res)
    if Ruin.active and type(action) == 'string' then apply(action, PVP.Localize(res)) end
end)

-- A staff mandou-me para o lobby (o servidor já me tirou da Ruína).
RegisterNetEvent('pvp:ruin:kicked', function()
    if not Ruin.active then return end
    Ruin.Stop()
    Wait(200)
    PVP.OpenLobby()
    feed('A staff mandou-te para o lobby.', 'error')
end)

RegisterNetEvent('pvp:ruin:staff:heal', function()
    if not Ruin.active or Ruin.IsDead() then return end
    local ped = PlayerPedId()
    SetEntityHealth(ped, GetEntityMaxHealth(ped))
    SetPedArmour(ped, 100)
    feed('A staff encheu-te a vida e o colete.', 'success')
end)

RegisterNetEvent('pvp:ruin:staff:moveTo', function(pos)
    if not Ruin.active or type(pos) ~= 'table' or not tonumber(pos.x) then return end
    CreateThread(function() Ruin.MoveTo({ x = pos.x + 0.0, y = pos.y + 0.0, z = pos.z + 0.0, h = (tonumber(pos.h) or 0.0) + 0.0 }) end)
end)

--- Ao sair da Ruína (client/ruin.lua chama isto): desliga o noclip e o spectate sem avisar o servidor.
function Ruin.StaffStop()
    if spectating then stopSpectate(false) end
    if noclip then
        noclip = false
        hide(PlayerPedId(), false)
    end
    Ruin.staff = false
end

AddEventHandler('onResourceStop', function(resource)
    if resource ~= GetCurrentResourceName() or not (noclip or spectating) then return end
    local ped = PlayerPedId()
    NetworkSetInSpectatorMode(false, ped)
    hide(ped, false)
end)
