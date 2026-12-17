-- Gestor de mapas (/pvpmapas, só admins): criar, editar, esconder/apagar e fotografar os mapas num menu da NUI.
-- O servidor confirma o admin em todas as ações e lê as posições do próprio jogador (server/game.lua, pvp:mapadmin).
-- Aqui fica só o que é do client: abrir/fechar o menu, ir até um ponto, a pré-visualização no mundo e a foto.

MapAdmin = { photoPending = false }

local open = false
local state          -- último estado do servidor (todos os mapas)
local preview = nil  -- id do mapa a desenhar no mundo, ou nil
local back           -- posição antes da foto, para voltar depois

local function notify(kind, text) PVP.SendUI('notify', { type = kind, text = text }) end

local function setOpen(on)
    open = on
    SetNuiFocus(on, on)
    if on then PVP.SendUI('maps:open', state) else PVP.SendUI('maps:close') end
end

local function request(data)
    local res = lib.callback.await('pvp:mapadmin', false, data)
    if type(res) ~= 'table' then return { ok = false, error = 'Sem resposta do servidor.' } end
    if res.state then state = res.state end
    return res
end

local function openMenu()
    if Game and Game.active then return notify('error', 'Não podes usar isto durante uma partida.') end
    local res = request({ action = 'list' })
    if not res.ok then return notify('error', res.error or Config.Text.NoPermission) end
    if Lobby and Lobby.open then PVP.CloseLobby() end
    setOpen(true)
end

RegisterCommand('pvpmapas', openMenu, false)

RegisterNUICallback('maps:close', function(_, cb)
    cb({})
    setOpen(false)
end)

RegisterNUICallback('maps:action', function(data, cb)
    if type(data) ~= 'table' then return cb({ ok = false }) end
    local action = data.action
    if action == 'preview' then
        preview = data.value == true and data.id or nil
        return cb({ ok = true, state = state })
    end
    if action == 'goto' or action == 'photo' then
        local res = request({ action = 'goto' }) -- só para confirmar o admin
        if not res.ok then return cb(res) end
        cb({ ok = true, state = state })
        setOpen(false)
        if action == 'goto' then
            local x, y, z = tonumber(data.x), tonumber(data.y), tonumber(data.z)
            if not (x and y and z) then return end
            local ped = PlayerPedId()
            local ent = GetVehiclePedIsIn(ped, false)
            if ent == 0 then ent = ped end
            SetEntityCoordsNoOffset(ent, x, y, z + 1.0, false, false, false)
            if tonumber(data.w) then SetEntityHeading(ent, data.w + 0.0) end
            notify('info', 'Estás no sítio. /pvpmapas para voltar ao menu.')
        else
            local c = GetEntityCoords(PlayerPedId())
            back = { x = c.x, y = c.y, z = c.z }
            MapAdmin.photoPending, MapAdmin.photoStarted = true, false
            ExecuteCommand('pvpmapa ' .. tostring(data.id))
            -- A foto não chegou a começar (sem screenshot-basic, sem permissão...): o menu volta logo.
            CreateThread(function()
                Wait(2000)
                if MapAdmin.photoPending and not MapAdmin.photoStarted then
                    MapAdmin.photoPending, back = false, nil
                    openMenu()
                end
            end)
        end
        return
    end
    cb(request(data))
end)

--- Fim da foto (client/clothing.lua): volta ao sítio onde estava e reabre o menu.
function MapAdmin.AfterPhoto()
    MapAdmin.photoPending = false
    if back then
        SetEntityCoordsNoOffset(PlayerPedId(), back.x, back.y, back.z, false, false, false)
        back = nil
    end
    Wait(1500) -- o servidor grava a foto
    openMenu()
end

-- Pré-visualização no mundo: centro e círculo da zona (raio do 5v5), spawns a/b, carros, fixos e zonas a evitar.
local function findMap(id)
    for _, m in ipairs(state and state.maps or {}) do if m.id == id then return m end end
end

local function ring(x, y, z, r, cr, cg, cb)
    local n = math.max(24, math.floor(r / 4))
    for i = 0, n - 1 do
        local a1, a2 = i / n * 2 * math.pi, (i + 1) / n * 2 * math.pi
        DrawLine(x + math.cos(a1) * r, y + math.sin(a1) * r, z, x + math.cos(a2) * r, y + math.sin(a2) * r, z, cr, cg, cb, 220)
    end
end

local function label3d(x, y, z, text)
    local on, sx, sy = World3dToScreen2d(x, y, z)
    if not on then return end
    SetTextScale(0.32, 0.32)
    SetTextFont(4)
    SetTextCentre(true)
    SetTextOutline()
    SetTextColour(255, 255, 255, 230)
    BeginTextCommandDisplayText('STRING')
    AddTextComponentSubstringPlayerName(text)
    EndTextCommandDisplayText(sx, sy)
end

-- Ao testar (pré-visualização ligada) os carros gravados aparecem a sério, só para o admin (locais, parados e
-- indestrutíveis): os normais com o modelo da partida, os fixos com o modelo gravado. Saem ao desligar.
local testCars, testKey = {}, nil

local function clearTestCars()
    for _, veh in ipairs(testCars) do
        if DoesEntityExist(veh) then DeleteEntity(veh) end
    end
    testCars = {}
end

local function spawnTestCars(m)
    clearTestCars()
    for _, kind in ipairs({ 'cars', 'fixed' }) do
        for _, side in ipairs({ 'a', 'b' }) do
            for _, c in ipairs(m[kind] and m[kind][side] or {}) do
                local model = tonumber(c.model) or GetHashKey(c.model or Config.Storm.Cars.Model)
                if IsModelInCdimage(model) and pcall(lib.requestModel, model, 5000) then
                    local veh = CreateVehicle(model, c.x, c.y, c.z, c.w or 0.0, false, false)
                    if veh ~= 0 then
                        SetEntityInvincible(veh, true)
                        SetVehicleDoorsLocked(veh, kind == 'fixed' and 2 or 1)
                        SetVehicleOnGroundProperly(veh)
                        FreezeEntityPosition(veh, true)
                        testCars[#testCars + 1] = veh
                    end
                    SetModelAsNoLongerNeeded(model)
                end
            end
        end
    end
end

-- Volta a criar os carros quando a pré-visualização muda de mapa ou o servidor manda um estado novo.
CreateThread(function()
    while true do
        local m = preview and findMap(preview)
        local key = m and (tostring(state) .. m.id) or nil
        if key ~= testKey then
            testKey = key
            if m then spawnTestCars(m) else clearTestCars() end
        end
        Wait(250)
    end
end)

AddEventHandler('onResourceStop', function(name)
    if name == GetCurrentResourceName() then clearTestCars() end
end)

CreateThread(function()
    while true do
        local m = preview and findMap(preview)
        if not m then
            Wait(500)
        else
            local me = GetEntityCoords(PlayerPedId())
            local z = me.z
            local c = m.center
            if c then
                DrawMarker(1, c.x, c.y, c.z - 1.0, 0, 0, 0, 0, 0, 0, 1.5, 1.5, 40.0, 255, 255, 255, 120, false, false, 2, false, nil, nil, false)
                label3d(c.x, c.y, c.z + 2.0, ('%s · centro'):format(m.label))
                for _, v in pairs(m.radius or {}) do ring(c.x, c.y, z, v.value or 0, 255, 255, 255) end
            end
            for side, col in pairs({ a = { 255, 79, 94 }, b = { 79, 179, 255 } }) do
                local p = m.spawns and m.spawns[side]
                if p then
                    DrawMarker(1, p.x, p.y, p.z - 1.0, 0, 0, 0, 0, 0, 0, 2.0, 2.0, 20.0, col[1], col[2], col[3], 140, false, false, 2, false, nil, nil, false)
                    label3d(p.x, p.y, p.z + 1.5, 'Spawn ' .. side)
                end
                for i, car in ipairs(m.cars and m.cars[side] or {}) do
                    DrawMarker(36, car.x, car.y, car.z + 1.0, 0, 0, 0, 0, 0, 0, 1.2, 1.2, 1.2, col[1], col[2], col[3], 200, false, true, 2, false, nil, nil, false)
                    label3d(car.x, car.y, car.z + 2.2, ('Carro %s%d'):format(side, i))
                end
                for i, car in ipairs(m.fixed and m.fixed[side] or {}) do
                    DrawMarker(36, car.x, car.y, car.z + 1.0, 0, 0, 0, 0, 0, 0, 1.2, 1.2, 1.2, 255, 200, 60, 200, false, true, 2, false, nil, nil, false)
                    label3d(car.x, car.y, car.z + 2.2, ('Fixo %s%d'):format(side, i))
                end
            end
            for i, a in ipairs(m.avoid or {}) do
                ring(a.x, a.y, z, a.r, 60, 140, 255)
                label3d(a.x, a.y, z + 2.0, ('Evitar %d'):format(i))
            end
            Wait(0)
        end
    end
end)
