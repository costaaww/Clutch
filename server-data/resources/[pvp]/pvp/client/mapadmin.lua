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
    if action == 'fixed_place' then return MapAdmin.StartFixedPlace(data, cb) end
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

-- Carro fixo da defesa (gestor de mapas → Carros): o admin escolhe o modelo e o lado; aqui cria-se um carro de TESTE
-- local (só ele o vê, em qualquer bucket) e põe-no ao volante. Conduz até ao sítio certo e confirma com E (ou
-- /pvpfixo confirmar): a posição, a direção e o modelo vão para o servidor (Admin.Is + validação em pvp:mapadmin,
-- ação fixed_save) e ficam em data/stormmaps.json como os outros fixos. X ou /pvpfixo cancelar apaga sem gravar.
local placing -- { id, side, index, model, hash, veh }

local MODEL_PATTERN = '^[%w_]+$'

local function modelHash(model)
    if type(model) == 'number' then return math.tointeger(model) end
    if type(model) ~= 'string' then return nil end
    if tonumber(model) then return math.tointeger(tonumber(model)) end
    model = model:lower()
    if #model < 2 or #model > 32 or not model:match(MODEL_PATTERN) then return nil end
    return joaat(model)
end

local function endPlace(reopen)
    local p = placing
    placing = nil
    if p and p.veh and DoesEntityExist(p.veh) then
        SetEntityAsMissionEntity(p.veh, true, true)
        DeleteVehicle(p.veh)
    end
    if p then SetModelAsNoLongerNeeded(p.hash) end
    if reopen then CreateThread(openMenu) end
end

local function confirmPlace()
    local p = placing
    if not p then return notify('error', 'Não estás a colocar nenhum carro fixo.') end
    if not DoesEntityExist(p.veh) then
        endPlace(true)
        return notify('error', 'O carro de teste desapareceu. Tenta outra vez.')
    end
    local c = GetEntityCoords(p.veh)
    local res = request({ action = 'fixed_save', id = p.id, side = p.side, index = p.index, model = p.model,
        x = c.x, y = c.y, z = c.z, w = GetEntityHeading(p.veh) })
    if not res.ok then return notify('error', res.error or 'Não foi possível gravar.') end
    notify('success', res.message or 'Carro fixo gravado.')
    endPlace(true)
end

local function cancelPlace()
    if not placing then return end
    endPlace(true)
    notify('info', 'Carro fixo cancelado: nada foi gravado.')
end

function MapAdmin.StartFixedPlace(data, cb)
    if placing then return cb({ ok = false, error = 'Já estás a colocar um carro fixo (E grava, X cancela).' }) end
    if Game and Game.active then return cb({ ok = false, error = 'Não podes usar isto durante uma partida.' }) end
    local side = (data.side == 'a' or data.side == 'b') and data.side or nil
    local hash = modelHash(data.model)
    if not side or not hash then return cb({ ok = false, error = 'Modelo ou lado inválido.' }) end
    if not IsModelInCdimage(hash) or not IsModelAVehicle(hash) then
        return cb({ ok = false, error = ('O modelo %s não existe ou não é um veículo.'):format(tostring(data.model)) })
    end
    local res = request({ action = 'goto' }) -- só para confirmar o admin
    if not res.ok then return cb(res) end
    cb({ ok = true, state = state })
    setOpen(false)
    CreateThread(function()
        RequestModel(hash)
        local deadline = GetGameTimer() + 8000
        while not HasModelLoaded(hash) and GetGameTimer() < deadline do Wait(0) end
        if not HasModelLoaded(hash) then
            notify('error', 'Não consegui carregar o modelo.')
            return openMenu()
        end
        local ped = PlayerPedId()
        -- Mover um fixo já gravado: começa onde ele está; senão, onde o admin está (e na direção dele).
        local x, y, z, w
        local m = findMap(data.id)
        local index = math.tointeger(tonumber(data.index))
        local cur = index and m and m.fixed and m.fixed[side] and m.fixed[side][index]
        if cur then
            x, y, z, w = cur.x, cur.y, cur.z, cur.w or 0.0
        else
            local ent = GetVehiclePedIsIn(ped, false)
            if ent == 0 then ent = ped end
            local c = GetEntityCoords(ent)
            x, y, z, w = c.x, c.y, c.z, GetEntityHeading(ent)
        end
        local old = GetVehiclePedIsIn(ped, false)
        if old ~= 0 then TaskLeaveVehicle(ped, old, 16) end
        local veh = CreateVehicle(hash, x, y, z + 0.3, w, false, false) -- local: só o admin o vê
        if veh == 0 then
            SetModelAsNoLongerNeeded(hash)
            notify('error', 'Não consegui criar o carro de teste.')
            return openMenu()
        end
        SetVehicleOnGroundProperly(veh)
        SetVehicleEngineOn(veh, true, true, false)
        SetPedIntoVehicle(ped, veh, -1)
        placing = { id = data.id, side = side, index = cur and index or nil, model = data.model, hash = hash, veh = veh }
        notify('info', 'Conduz o carro até ao sítio. E grava a posição, X cancela.')
    end)
end

RegisterCommand('pvpfixo', function(_, args)
    local arg = (args[1] or ''):lower()
    if arg == 'confirmar' then CreateThread(confirmPlace)
    elseif arg == 'cancelar' then CreateThread(cancelPlace)
    else notify('info', 'Usa /pvpfixo confirmar ou /pvpfixo cancelar.') end
end, false)

CreateThread(function()
    while true do
        if not placing then
            Wait(300)
        else
            -- E (buzina no carro / interagir a pé) grava; X (no carro) cancela.
            DisableControlAction(0, 86, true)
            DisableControlAction(0, 38, true)
            DisableControlAction(0, 73, true)
            BeginTextCommandDisplayHelp('STRING')
            AddTextComponentSubstringPlayerName(('Carro fixo %s (lado %s): ~INPUT_CONTEXT~ gravar aqui · ~INPUT_VEH_DUCK~ cancelar'):format(tostring(placing.model), placing.side))
            EndTextCommandDisplayHelp(0, false, false, -1)
            if IsDisabledControlJustPressed(0, 86) or IsDisabledControlJustPressed(0, 38) then
                confirmPlace()
            elseif IsDisabledControlJustPressed(0, 73) then
                cancelPlace()
            elseif Game and Game.active then
                endPlace(false)
            end
            Wait(0)
        end
    end
end)

AddEventHandler('onResourceStop', function(name)
    if name == GetCurrentResourceName() and placing then endPlace(false) end
end)
