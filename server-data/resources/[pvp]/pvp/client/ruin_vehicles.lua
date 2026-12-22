-- Ruína (client): garagens de aluguer, chaves (U), malas (K), reparar (G ao pé de um carro estragado) e /tunning no próprio carro. O servidor
-- (server/ruin_vehicles.lua) confirma tudo; aqui ficam as animações, os menus e a pré-visualização.
local R = Config.Ruin
local V, TU = R.Vehicles, R.Tuning
local repairing = false

local function T(text) return PVP.T(text) end

local function ask(name, data)
    local res = PVP.Localize(lib.callback.await(name, false, data))
    if type(res) == 'table' and res.ok then return res end
    Ruin.Feed(type(res) == 'table' and res.error or Config.Text.ServerError, 'error')
    return nil
end

--- Carro da rede mais perto, a pé.
local function closest(pos, range)
    local veh = lib.getClosestVehicle(pos, range, false)
    return veh and NetworkGetEntityIsNetworked(veh) and veh or nil
end

-- ------------------------------------------------------------------ garagens de aluguer

local blips, peds = {}, {}

--- 4x por segundo: junta os textos 3D das garagens perto e devolve a que está ao alcance.
function Ruin.RentalNear(pos, labels)
    if IsPedInAnyVehicle(PlayerPedId(), true) then return nil end
    for i, g in ipairs(Ruin.Rentals) do
        local d = #(pos - vector3(g.x, g.y, g.z))
        if d <= 15.0 then labels[#labels + 1] = { x = g.x, y = g.y, z = g.z + 1.2, text = T('GARAGEM') } end
        if d <= 2.2 then return { x = g.x, y = g.y, z = g.z - 1.0, h = g.h, spot = g.spot, rental = i } end
    end
    return nil
end

local function deletePed(i)
    local ped = peds[i]
    peds[i] = nil
    if ped and DoesEntityExist(ped) then DeleteEntity(ped) end
end

--- NPCs das garagens: só com o jogador perto (ao longe o chão ainda não carregou).
function Ruin.VehiclesTick(pos)
    for i, g in ipairs(Ruin.Rentals) do
        local d = #(pos - vector3(g.x, g.y, g.z))
        if d < 150.0 and not peds[i] then
            peds[i] = Ruin.SpawnNpc(R.Garage.RentModel, g.x, g.y, g.z - 1.0, g.h)
        elseif d > 250.0 and peds[i] then
            deletePed(i)
        end
    end
end

function Ruin.VehiclesStart()
    for i, g in ipairs(Ruin.Rentals) do
        local blip = AddBlipForCoord(g.x, g.y, g.z)
        SetBlipSprite(blip, 523)
        SetBlipColour(blip, 26)
        SetBlipScale(blip, 0.5)
        SetBlipAsShortRange(blip, true)
        BeginTextCommandSetBlipName('STRING')
        AddTextComponentSubstringPlayerName(T('Aluguer de carros'))
        EndTextCommandSetBlipName(blip)
        blips[i] = blip
    end
end

function Ruin.VehiclesStop()
    for _, b in ipairs(blips) do if DoesBlipExist(b) then RemoveBlip(b) end end
    blips = {}
    for i in ipairs(Ruin.Rentals) do deletePed(i) end
end

-- ------------------------------------------------------------------ chaves

local function toggleLock()
    if not Ruin.active or Ruin.IsDead() or Ruin.Screen() or Ruin.carsBusy then return end
    local ped = PlayerPedId()
    local veh = GetVehiclePedIsIn(ped, false)
    if veh == 0 then veh = closest(GetEntityCoords(ped), V.KeysRange - 1.0) end
    if not veh then return Ruin.Feed('Nenhum veículo por perto', 'error') end
    local res = ask('pvp:ruin:keys', { netId = NetworkGetNetworkIdFromEntity(veh) })
    if not res then return end
    Ruin.Feed(res.message, res.locked and 'error' or 'success')
    if res.locked == nil then return end
    lib.playAnim(ped, 'anim@mp_player_intmenu@key_fob@', 'fob_click_fp', 8.0, 8.0, 1000, 49, 0.0, false, 0, false)
    local at = GetEntityCoords(veh)
    PlaySoundFromCoord(-1, 'PIN_BUTTON', at.x, at.y, at.z, 'ATM_SOUNDS', true, 5, false)
    for _ = 1, 2 do
        SetVehicleLights(veh, 2)
        Wait(150)
        SetVehicleLights(veh, 0)
        Wait(150)
    end
end
RegisterCommand('ruina_chaves', toggleLock, false)
RegisterKeyMapping('ruina_chaves', 'Ruína: trancar/destrancar o veículo', 'keyboard', 'U')

-- ------------------------------------------------------------------ malas

local trunkOpen, invClosedAt = false, 0
-- O K também fecha o inventário (tecla do ox): sem isto, a mesma tecla fechava-o e abria logo a mala.
AddStateBagChangeHandler('invOpen', ('player:%s'):format(GetPlayerServerId(PlayerId())), function(_, _, value)
    if not value then invClosedAt = GetGameTimer() end
end)

--- K: ao pé de um carro abre a mala; longe de um, o menu da squad e da crew.
local function openTrunk()
    if trunkOpen or not Ruin.active or Ruin.IsDead() or Ruin.Screen() or Ruin.carsBusy or Ruin.IsWorking() then return end
    if GetGameTimer() - invClosedAt < 400 or IsPedInAnyVehicle(PlayerPedId(), true) then return end
    local veh = closest(GetEntityCoords(PlayerPedId()), V.TrunkRange - 1.0)
    if not veh then return ExecuteCommand('ruina_squad') end
    local res = ask('pvp:ruin:trunk', { netId = NetworkGetNetworkIdFromEntity(veh) })
    if not res or not DoesEntityExist(veh) then return end
    trunkOpen = true
    local door = GetIsDoorValid(veh, 5) and 5 or nil
    if exports.ox_inventory:openInventory('stash', res.id) then
        if door then SetVehicleDoorOpen(veh, door, false, false) end
        while Ruin.active and LocalPlayer.state.invOpen do
            if not DoesEntityExist(veh) or #(GetEntityCoords(PlayerPedId()) - GetEntityCoords(veh)) > V.TrunkRange then
                exports.ox_inventory:closeInventory()
                break
            end
            Wait(100)
        end
        if door and DoesEntityExist(veh) then SetVehicleDoorShut(veh, door, false) end
    end
    trunkOpen = false
end
RegisterCommand('ruina_mala', openTrunk, false)
RegisterKeyMapping('ruina_mala', 'Ruína: abrir a mala do veículo ou o menu da squad', 'keyboard', 'K')

-- ------------------------------------------------------------------ reparar

function Ruin.IsRepairing() return repairing end

--- 4x por segundo: o carro estragado que está ao alcance, ou nil.
function Ruin.RepairNear(pos)
    if repairing or Ruin.carsBusy or IsPedInAnyVehicle(PlayerPedId(), true) then return nil end
    local veh = closest(pos, V.RepairRange - 1.0)
    if not veh then return nil end
    if GetVehicleEngineHealth(veh) > 990.0 and GetVehicleBodyHealth(veh) > 990.0 and not IsVehicleDamaged(veh) then return nil end
    return veh
end

function Ruin.Repair(veh)
    if repairing or Ruin.BodyNear() or not DoesEntityExist(veh) then return end
    repairing = true
    local res = ask('pvp:ruin:repair', { netId = NetworkGetNetworkIdFromEntity(veh) })
    if res then
        local done = lib.progressCircle({
            label = T('A reparar...'), duration = res.seconds * 1000, position = 'bottom', useWhileDead = false, canCancel = true,
            disable = { car = true, move = true, combat = true, sprint = true },
            anim = { dict = 'amb@prop_human_bum_bin@idle_a', clip = 'idle_a', flag = 16 },
        })
        if not done then TriggerServerEvent('pvp:ruin:repair:stop') end
    end
    repairing = false
end

-- Chega a quem controla o carro no jogo: só esse o consegue arranjar para todos.
RegisterNetEvent('pvp:ruin:repair:fix', function(netId)
    local veh = NetworkDoesNetworkIdExist(netId) and NetToVeh(netId) or 0
    if veh == 0 or not DoesEntityExist(veh) then return end
    SetVehicleFixed(veh)
    SetVehicleDeformationFixed(veh)
    SetVehicleUndriveable(veh, false)
    SetVehicleEngineOn(veh, true, true, false)
end)

-- ------------------------------------------------------------------ tuning

local KEYS = { 'color1', 'color2', 'neonEnabled', 'neonColor', 'modXenon' }
for _, m in ipairs(TU.Mods) do KEYS[#KEYS + 1] = m[1] end

--- As opções de cada linha do menu: { label } e o que cada uma põe em choice.
local function rowsFor(veh, now)
    local rows = {}
    local function colourRow(key, label)
        local values, current = {}, 1
        for i, c in ipairs(TU.Colours) do
            values[i] = T(c[1])
            if c[2] == now[key] then current = i end
        end
        rows[#rows + 1] = { label = label, values = values, current = current, set = function(i) return key, i end }
    end
    colourRow('color1', 'Cor primária')
    colourRow('color2', 'Cor secundária')
    local neons, neon = { T('Sem neon') }, 1
    for i, c in ipairs(TU.Neons) do
        neons[i + 1] = T(c[1])
        local is = now.neonColor
        if now.neonEnabled and now.neonEnabled[1] and is and is[1] == c[2] and is[2] == c[3] and is[3] == c[4] then neon = i + 1 end
    end
    rows[#rows + 1] = { label = 'Neon', values = neons, current = neon, set = function(i) return 'neon', i - 1 end }
    rows[#rows + 1] = { label = 'Xénon', values = { T('Não'), T('Sim') }, current = now.modXenon and 2 or 1,
        set = function(i) return 'modXenon', i == 2 end }
    for _, m in ipairs(TU.Mods) do
        local n = GetNumVehicleMods(veh, m[2])
        if n > 0 then
            local values = { T('De série') }
            for i = 0, n - 1 do
                local text = GetLabelText(GetModTextLabel(veh, m[2], i) or '')
                values[i + 2] = (text ~= 'NULL' and text ~= '') and text or ('%s %d'):format(T('Opção'), i + 1)
            end
            rows[#rows + 1] = { label = m[3], values = values, current = (now[m[1]] or -1) + 2, set = function(i) return m[1], i - 2 end }
        end
    end
    return rows
end

--- Mostra no carro o que foi escolhido (as mesmas contas do servidor em Ruin.CleanTuning).
local function preview(veh, key, value)
    local p = {}
    if key == 'color1' or key == 'color2' then
        p[key] = TU.Colours[value][2]
    elseif key == 'neon' then
        local n = TU.Neons[value]
        p.neonEnabled = { n ~= nil, n ~= nil, n ~= nil, n ~= nil }
        if n then p.neonColor = { n[2], n[3], n[4] } end
    else
        p[key] = value
    end
    lib.setVehicleProperties(veh, p)
end

local tuning = false

--- Fecha o menu sem perguntar (ao morrer, ao sair da Ruína...). O onClose repõe o carro.
function Ruin.CloseTuning()
    if tuning then Ruin.HideMenu() end
end

local function openTuning()
    if not Ruin.active or Ruin.IsDead() or Ruin.Screen() or Ruin.carsBusy then return end
    if not ask('pvp:ruin:tuning:open') then return end
    local veh = GetVehiclePedIsIn(PlayerPedId(), false)
    if veh == 0 then return end
    SetVehicleModKit(veh, 0)
    local all = lib.getVehicleProperties(veh) or {}
    local before, choice, saved = {}, {}, false
    for _, k in ipairs(KEYS) do before[k] = all[k] end
    local rows = rowsFor(veh, before)
    Ruin.carsBusy, tuning = true, true
    local function finish()
        if not saved and DoesEntityExist(veh) then lib.setVehicleProperties(veh, before) end
        Ruin.carsBusy, tuning = false, false
    end
    local openMain
    --- As escolhas de uma peça: carregar numa mostra-a logo no carro.
    local function openRow(r)
        local options = {}
        for i, label in ipairs(r.values) do
            options[i] = { title = label, description = i == r.current and T('Escolhido') or nil, stay = true, onSelect = function()
                if not DoesEntityExist(veh) then return end
                local key, value = r.set(i)
                r.current, choice[key] = i, value
                preview(veh, key, value)
                openRow(r)
            end }
        end
        table.insert(options, 1, { title = T('Voltar'), arrow = true, onSelect = function() openMain() end })
        Ruin.RegisterMenu({ id = 'ruin_tuning_row', title = T(r.label), clear = true, onClose = finish, options = options })
        Ruin.ShowMenu('ruin_tuning_row')
    end
    openMain = function()
        local options = { { title = T('Guardar'), onSelect = function()
            local res = ask('pvp:ruin:tuning:save', choice)
            saved = res ~= nil
            if res then Ruin.Feed(res.message, 'success') end
            finish()
        end } }
        for _, r in ipairs(rows) do
            options[#options + 1] = { title = T(r.label), description = r.values[r.current], arrow = true, onSelect = function() openRow(r) end }
        end
        Ruin.RegisterMenu({ id = 'ruin_tuning', title = T('TUNING'), clear = true, onClose = finish, options = options })
        Ruin.ShowMenu('ruin_tuning')
    end
    openMain()
end
RegisterCommand('tunning', openTuning, false)
RegisterCommand('tuning', openTuning, false)
