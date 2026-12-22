-- Ruína (client): stand de carros (NPC STAND, no MOTEL) e garagem (no NPC GERAL), com os menus de client/ruin_ui.lua.
-- O servidor (server/ruin_cars.lua) decide quem pode, cobra e dá a matrícula; aqui só se mostra e se pede.
--  - Stand: categoria, carro, e depois Comprar ou Test drive, com o jogador invisível sentado no carro em pré-visualização.
--    O test drive é num mundo só do jogador, invencível, durante TestSeconds.
--  - Garagem: os carros do jogador e os grátis (ou os de aluguer, nas garagens do mapa). Tirar um cria-o no lugar da
--    garagem ou na estrada mais perto do NPC, com o jogador lá dentro.
local R = Config.Ruin
local ST = R.Stand

local preview -- { veh, back = vector4 } pré-visualização aberta
local testing = false

local function T(text) return PVP.T(text) end
local function feed(text, kind) Ruin.Feed(text, kind) end

local function fmt(n)
    local s = tostring(math.floor(tonumber(n) or 0))
    return (s:reverse():gsub('(%d%d%d)', '%1 '):reverse():gsub('^ ', ''))
end

local function priceText(car)
    return car.coin == 'coins' and (fmt(car.price) .. ' Coins') or ('$' .. fmt(car.price))
end

local function loadModel(model)
    local hash = type(model) == 'number' and model or GetHashKey(model)
    if not IsModelInCdimage(hash) or not IsModelAVehicle(hash) then return nil end
    RequestModel(hash)
    local timeout = GetGameTimer() + 8000
    while not HasModelLoaded(hash) do
        if GetGameTimer() > timeout then return nil end
        Wait(10)
    end
    return hash
end

--- Ponto à frente do NPC (no chão), virado de lado: onde fica o carro da pré-visualização.
local function frontOf(npc, dist)
    local h = math.rad(npc.h or 0.0)
    local x, y = npc.x - math.sin(h) * dist, npc.y + math.cos(h) * dist
    local z = npc.z + 1.0
    local found, gz = GetGroundZFor_3dCoord(x, y, z + 2.0, false)
    if found and math.abs(gz - z) < 5.0 then z = gz end
    return vector4(x, y, z, (npc.h or 0.0) + 90.0)
end

--- Estrada livre mais perto do NPC para criar um carro da garagem (ou à frente dele, se não houver estrada perto).
local function spawnSpot(npc)
    local s = npc.spot -- garagem de aluguer: tem lugar próprio
    if s and not IsPositionOccupied(s.x, s.y, s.z, 2.0, false, true, false, false, false, 0, false) then return s end
    local base = vector3(npc.x, npc.y, npc.z)
    for n = 1, 10 do
        local ok, pos, heading = GetNthClosestVehicleNodeWithHeading(npc.x, npc.y, npc.z, n, 1, 3.0, 0)
        if ok and #(pos - base) < 40.0 and not IsPositionOccupied(pos.x, pos.y, pos.z, 2.5, false, true, false, false, false, 0, false) then
            return vector4(pos.x, pos.y, pos.z, heading)
        end
    end
    return frontOf(npc, 6.0)
end

-- ------------------------------------------------------------------ garagem

local function spawnOwned(res, npc)
    local hash = loadModel(res.model)
    local netId = 0
    if hash and Ruin.active and not Ruin.IsDead() then
        local spot = spawnSpot(npc)
        local ped = PlayerPedId()
        local veh = CreateVehicle(hash, spot.x, spot.y, spot.z, spot.w, true, true)
        if veh ~= 0 then
            if type(res.props) == 'table' and next(res.props) then lib.setVehicleProperties(veh, res.props) end
            SetVehicleNumberPlateText(veh, res.plate)
            SetVehicleHasBeenOwnedByPlayer(veh, true)
            SetVehicleOnGroundProperly(veh)
            TaskWarpPedIntoVehicle(ped, veh, -1)
            SetVehicleEngineOn(veh, true, true, false)
            local timeout = GetGameTimer() + 3000
            while not NetworkGetEntityIsNetworked(veh) and GetGameTimer() < timeout do Wait(0) end
            if NetworkGetEntityIsNetworked(veh) then
                netId = NetworkGetNetworkIdFromEntity(veh)
                SetNetworkIdCanMigrate(netId, true)
            else
                DeleteEntity(veh)
            end
        end
    end
    if hash then SetModelAsNoLongerNeeded(hash) else feed('Este carro não existe neste servidor.', 'error') end
    TriggerServerEvent('pvp:ruin:garage:spawned', res.token, netId)
end

-- O servidor nunca chegou a ver o carro: apaga-se aqui (tira-se outra vez da garagem).
RegisterNetEvent('pvp:ruin:garage:gone', function(netId)
    local veh = NetworkDoesNetworkIdExist(netId) and NetToVeh(netId) or 0
    if veh == 0 or not DoesEntityExist(veh) then return end
    SetEntityAsMissionEntity(veh, true, true)
    DeleteEntity(veh)
    feed('O veículo não carregou. Tira-o outra vez da garagem.', 'error')
end)

local function take(data, npc)
    local res = PVP.Localize(lib.callback.await('pvp:ruin:garage:take', false, data))
    if not res.ok then return feed(res.error, 'error') end
    spawnOwned(res, npc)
end

--- O último carro que tirei, ao pé do NPC GERAL (tecla X).
function Ruin.TakeLast(npc) take({ last = true }, npc) end

--- npc = o NPC GERAL ou uma garagem de aluguer (npc.rental = o número dela em Ruin.Rentals).
--- menu: o menu a que se volta (nil numa garagem de aluguer).
function Ruin.OpenGarage(npc, menu)
    local res = PVP.Localize(lib.callback.await('pvp:ruin:garage:list', false, { rental = npc.rental }))
    if not res.ok then return feed(res.error, 'error') end
    local options = {}
    for _, c in ipairs(res.cars or {}) do
        local label = GetLabelText(GetDisplayNameFromVehicleModel(GetHashKey(c.model)))
        if label == 'NULL' or label == '' then label = c.model end
        options[#options + 1] = {
            title = (c.alias and c.alias ~= '' and c.alias or label) .. '  ·  ' .. c.plate,
            description = T('Tirar da garagem (grátis)'),
            onSelect = function() CreateThread(function() take({ id = c.id, rental = npc.rental }, npc) end) end,
        }
    end
    if #options == 0 then
        options[1] = { title = T('Ainda não tens carros. Compra um no STAND do MOTEL.'), disabled = true }
    end
    local free, freeTitle = {}, T('Alugar um carro')
    for _, f in ipairs(res.free or {}) do
        free[#free + 1] = {
            title = f.label, description = res.price and ('$%d'):format(res.price) or T('Grátis'),
            onSelect = function() CreateThread(function() take({ free = f.model, rental = npc.rental }, npc) end) end,
        }
    end
    Ruin.RegisterMenu({ id = 'ruin_garage_free', title = freeTitle, menu = 'ruin_garage', options = free })
    table.insert(options, 1, { title = freeTitle, menu = 'ruin_garage_free' })
    Ruin.RegisterMenu({ id = 'ruin_garage', title = T('Garagem pessoal'), menu = menu, options = options })
    Ruin.ShowMenu('ruin_garage')
end

-- ------------------------------------------------------------------ stand

local function deletePreview()
    if preview and preview.veh and DoesEntityExist(preview.veh) then
        SetEntityAsMissionEntity(preview.veh, true, true)
        DeleteEntity(preview.veh)
    end
    if preview then preview.veh = nil end
end

local function previewCar(car)
    if not preview or not car then return end
    preview.seq = (preview.seq or 0) + 1
    local seq = preview.seq
    local hash = loadModel(car.model)
    if not preview or preview.seq ~= seq or testing then return end -- entretanto escolheu outro carro
    deletePreview()
    if not hash then return end
    local ped = PlayerPedId()
    local spot = preview.spot
    local veh = CreateVehicle(hash, spot.x, spot.y, spot.z, spot.w, false, false) -- só neste client
    SetModelAsNoLongerNeeded(hash)
    if veh == 0 then return end
    preview.veh = veh
    SetVehicleOnGroundProperly(veh)
    SetEntityInvincible(veh, true)
    SetVehicleDoorsLocked(veh, 4)
    FreezeEntityPosition(veh, true)
    SetPedIntoVehicle(ped, veh, -1)
end

local function closeStand()
    if not preview then return end
    deletePreview()
    local back, ped = preview.back, PlayerPedId()
    preview = nil
    SetEntityCoords(ped, back.x, back.y, back.z, false, false, false, false)
    SetEntityHeading(ped, back.w)
    SetEntityVisible(ped, true, false)
    FreezeEntityPosition(ped, false)
    Ruin.carsBusy = false
end

local openStand -- (cat, idx) abre o menu desse carro; sem eles, as categorias

local function testDrive(cat, idx, car)
    local res = PVP.Localize(lib.callback.await('pvp:ruin:stand:test', false, { category = cat, car = idx }))
    if not res.ok then feed(res.error, 'error') return openStand(cat, idx) end
    deletePreview()
    testing = true
    local ped = PlayerPedId()
    local hash = loadModel(car.model)
    local spot = vector4(ST.TestAt.x, ST.TestAt.y, ST.TestAt.z, ST.TestAt.h)
    local veh = hash and CreateVehicle(hash, spot.x, spot.y, spot.z, spot.w, false, false) or 0
    if hash then SetModelAsNoLongerNeeded(hash) end
    if veh ~= 0 then
        SetVehicleOnGroundProperly(veh)
        SetEntityVisible(ped, true, false)
        FreezeEntityPosition(ped, false)
        SetEntityInvincible(ped, true)
        SetEntityInvincible(veh, true)
        SetPedIntoVehicle(ped, veh, -1)
        SetVehicleEngineOn(veh, true, true, false)
        local ends = GetGameTimer() + (res.seconds or ST.TestSeconds) * 1000
        feed(T('Test drive: sai do carro (F) para acabar.'))
        while Ruin.active and GetGameTimer() < ends and DoesEntityExist(veh) and GetVehiclePedIsIn(PlayerPedId(), false) == veh do
            local left = math.ceil((ends - GetGameTimer()) / 1000)
            AddTextEntry('ruinTest', T('Test drive') .. ': ' .. left .. ' s')
            BeginTextCommandDisplayHelp('ruinTest')
            EndTextCommandDisplayHelp(0, false, false, -1)
            Wait(0)
        end
        SetEntityAsMissionEntity(veh, true, true)
        DeleteEntity(veh)
    end
    lib.callback.await('pvp:ruin:stand:testEnd', false)
    testing = false
    if not Ruin.active or not preview then return closeStand() end
    local back = preview.back
    ped = PlayerPedId()
    SetEntityCoords(ped, back.x, back.y, back.z, false, false, false, false)
    SetEntityVisible(ped, false, false)
    openStand(cat, idx)
end

local function buy(cat, idx, car)
    local res = PVP.Localize(lib.callback.await('pvp:ruin:stand:buy', false, { category = cat, car = idx }))
    feed(res.ok and res.message or res.error, res.ok and 'success' or 'error')
    if res.ok and res.balance then preview.balance = res.balance end
    openStand(cat, idx)
end

--- Categorias e carros que este jogo tem: { { cat = índice em Ruin.Stand, cars = { índice do carro... } } }.
local function visibleStand()
    local out = {}
    for ci, c in ipairs(Ruin.Stand) do
        local cars = {}
        for vi, car in ipairs(c.cars) do
            local hash = GetHashKey(car.model)
            if IsModelInCdimage(hash) and IsModelAVehicle(hash) then cars[#cars + 1] = vi end
        end
        if #cars > 0 then out[#out + 1] = { cat = ci, cars = cars } end
    end
    return out
end

local function standClosed() if not testing then closeStand() end end

local function carMenu(cat, idx)
    local car = Ruin.StandCar(cat, idx)
    if not car then return end
    CreateThread(function() previewCar(car) end)
    Ruin.RegisterMenu({ id = 'ruin_stand_car', title = car.label, menu = 'ruin_stand_list', clear = true, onClose = standClosed, options = {
        { title = T('Comprar'), description = priceText(car), onSelect = function() buy(cat, idx, car) end },
        { title = T('Test drive'), description = ('%d s'):format(preview.testSeconds or ST.TestSeconds), onSelect = function() testDrive(cat, idx, car) end },
    } })
    Ruin.ShowMenu('ruin_stand_car')
end

--- Os carros de uma categoria (entry de visibleStand).
local function registerList(entry)
    local c, options = Ruin.Stand[entry.cat], {}
    for i, vi in ipairs(entry.cars) do
        options[i] = { title = c.cars[vi].label, description = priceText(c.cars[vi]), arrow = true, onSelect = function() carMenu(entry.cat, vi) end }
    end
    Ruin.RegisterMenu({ id = 'ruin_stand_list', title = T(c.label), menu = 'ruin_stand', clear = true, onClose = standClosed, options = options })
end

openStand = function(cat, idx)
    if not preview then return end
    preview.rows = preview.rows or visibleStand()
    if #preview.rows == 0 then
        feed('O stand não tem carros neste momento.', 'error')
        return closeStand()
    end
    local b, options = preview.balance or {}, {}
    for i, entry in ipairs(preview.rows) do
        if entry.cat == cat then registerList(entry) end
        options[i] = { title = T(Ruin.Stand[entry.cat].label), arrow = true, onSelect = function()
            registerList(entry)
            Ruin.ShowMenu('ruin_stand_list')
        end }
    end
    Ruin.RegisterMenu({ id = 'ruin_stand', title = ('%s · $%s · %s Coins'):format(T('STAND'), fmt(b.money), fmt(b.coins)),
        clear = true, onClose = standClosed, options = options })
    if cat and idx then return carMenu(cat, idx) end
    local first = preview.rows[1]
    CreateThread(function() previewCar(Ruin.StandCar(first.cat, first.cars[1])) end)
    Ruin.ShowMenu('ruin_stand')
end

function Ruin.OpenStand()
    if preview or #Ruin.Stand == 0 then return end
    local res = PVP.Localize(lib.callback.await('pvp:ruin:stand:open', false))
    if not res.ok then return feed(res.error, 'error') end
    local ped = PlayerPedId()
    local pos = GetEntityCoords(ped)
    preview = { back = vector4(pos.x, pos.y, pos.z, GetEntityHeading(ped)), spot = vector4(ST.Preview.x, ST.Preview.y, ST.Preview.z, ST.Preview.h),
        balance = res.balance, testSeconds = res.testSeconds }
    Ruin.carsBusy = true
    SetEntityVisible(ped, false, false)
    openStand()
end

--- Sai do stand sem perguntar (ao sair da Ruína, morrer...).
function Ruin.CloseCars()
    Ruin.CloseTuning()
    if preview then
        Ruin.HideMenu()
        closeStand()
    end
    testing = false
    Ruin.carsBusy = false
end
