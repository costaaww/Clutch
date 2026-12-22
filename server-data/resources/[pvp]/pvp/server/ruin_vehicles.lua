-- Ruína: os carros que estão no mundo (tirados numa garagem, server/ruin_cars.lua): chaves, malas, reparação, tuning e o
-- fim dos carros vazios. O servidor sabe de quem é cada carro, quem está lá dentro e onde está.
local R = Config.Ruin
local V, TU = R.Vehicles, R.Tuning
local S = Ruin.Server
local I = Ruin.Inv
local fail, players, now = S.fail, S.players, S.now

Ruin.Vehicles = {}
local M = Ruin.Vehicles

-- [netId] = { veh, owner = src, id = id em pvp_ruin_vehicles (nil nos alugados e grátis), keys = { [src] = true },
--             last = último que lá esteve, emptyAt = desde quando está vazio, trunk = id da mala no ox }
local cars = {}
local trunks = {} -- [id da mala] = netId

function M.Add(netId, veh, owner, id, model)
    cars[netId] = { veh = veh, owner = owner, id = id, model = model, keys = { [owner] = true }, last = owner, emptyAt = now() }
end

--- Deixa de contar com o carro. A mala dos que não são de ninguém vai-se com ele; a dos comprados fica gravada.
local function forget(netId, c)
    cars[netId] = nil
    if not c.trunk then return end
    trunks[c.trunk] = nil
    if not c.id then I.RemoveStash(c.trunk) end
end

--- O carro registado com este netId, ou nil (os netId voltam a ser usados: confirma-se que ainda é o mesmo).
function M.Get(netId)
    local c = cars[netId]
    if not c then return nil end
    if NetworkGetEntityFromNetworkId(netId) == c.veh and DoesEntityExist(c.veh) then return c end
    forget(netId, c)
    return nil
end

--- Tira o carro do mundo.
function M.Remove(netId)
    local c = netId and M.Get(netId)
    if not c then return end
    forget(netId, c)
    DeleteEntity(c.veh)
end

--- Tira do mundo o carro id de pvp_ruin_vehicles, se lá estiver.
function M.RemoveOwned(id)
    for netId, c in pairs(cars) do
        if c.id == id then return M.Remove(netId) end
    end
end

local function near(src, c, range) return #(GetEntityCoords(GetPlayerPed(src)) - GetEntityCoords(c.veh)) <= range end

--- O netId do carro a que pertence esta mala, ou nil.
function M.TrunkOf(id) return trunks[id] end

--- src pode mexer na mala do carro netId? (vivo, a pé, ao pé dele e com o carro destrancado)
function M.CanTrunk(src, st, netId)
    local c = netId and M.Get(netId)
    return c ~= nil and not c.locked and not st.dead and GetVehiclePedIsIn(GetPlayerPed(src), false) == 0 and near(src, c, V.TrunkRange)
end

local function guard(src, key, ms)
    local st = players[src]
    if not st then return nil, fail('Não estás na Ruína.') end
    if not Utils.Throttle(src, 'ruin:' .. key, ms) then return nil, fail(Config.Text.TooFast) end
    if st.dead or st.testDrive then return nil, fail('Agora não podes fazer isto.') end
    return st
end

local function carFrom(data)
    local netId = math.tointeger(tonumber(type(data) == 'table' and data.netId))
    return netId and M.Get(netId), netId
end

-- ------------------------------------------------------------------ chaves

--- U: tranca ou destranca. Quem está ao volante de um carro sem ter as chaves fica com elas.
lib.callback.register('pvp:ruin:keys', function(src, data)
    local st, err = guard(src, 'keys', 800)
    if not st then return err end
    local c = carFrom(data)
    if not c or not near(src, c, V.KeysRange) then return fail('Nenhum veículo por perto') end
    if not c.keys[src] then
        if GetPedInVehicleSeat(c.veh, -1) ~= GetPlayerPed(src) then return fail('Não tens as chaves desse veículo') end
        c.keys[src] = true
        return { ok = true, message = 'Pegaste nas chaves do veículo' }
    end
    c.locked = not c.locked
    SetVehicleDoorsLocked(c.veh, c.locked and 2 or 1)
    return { ok = true, locked = c.locked, message = c.locked and 'Veículo trancado' or 'Veículo destrancado' }
end)

-- ------------------------------------------------------------------ malas

--- K ao pé de um carro destrancado: devolve o id da mala, que o client abre no ox (as regras estão em server/ruin_inv.lua).
lib.callback.register('pvp:ruin:trunk', function(src, data)
    local st, err = guard(src, 'trunk', 500)
    if not st then return err end
    local c, netId = carFrom(data)
    if not c then return fail('Nenhum veículo por perto') end
    if c.locked then return fail('Veículo trancado') end
    if not M.CanTrunk(src, st, netId) then return fail('Estás demasiado longe.') end
    if not c.trunk then
        local kg = V.Trunks[c.model] or V.TrunkWeight
        if c.id then
            c.trunk = 'ruinamala-' .. c.id
            I.CarStash(c.trunk, 'Mala', V.TrunkSlots, kg)
        else
            c.trunk = I.TempStash('Mala', V.TrunkSlots, kg)
        end
        if not c.trunk then return fail(Config.Text.ServerError) end
        trunks[c.trunk] = netId
    end
    return { ok = true, id = c.trunk }
end)

-- ------------------------------------------------------------------ reparação

--- Reparar (grátis): o servidor conta o tempo e no fim manda arranjar o carro a quem o controla no jogo.
lib.callback.register('pvp:ruin:repair', function(src, data)
    local st, err = guard(src, 'repair', 500)
    if not st then return err end
    local c, netId = carFrom(data)
    if not c or GetVehiclePedIsIn(GetPlayerPed(src), false) ~= 0 or not near(src, c, V.RepairRange) then return fail('Nenhum veículo por perto') end
    if st.repairing then return fail(Config.Text.TooFast) end
    if st.reviving or st.carrying or st.work then return fail('Já estás ocupado.') end
    local token = { netId = netId }
    st.repairing = token
    CreateThread(function()
        Wait(V.RepairSeconds * 1000)
        if st.repairing ~= token then return end
        st.repairing = nil
        if players[src] ~= st or st.dead or M.Get(netId) ~= c or not near(src, c, V.RepairRange) then return end
        TriggerClientEvent('pvp:ruin:repair:fix', NetworkGetEntityOwner(c.veh), netId)
    end)
    return { ok = true, seconds = V.RepairSeconds }
end)

RegisterNetEvent('pvp:ruin:repair:stop', function()
    local st = players[source]
    if st then st.repairing = nil end
end)

-- ------------------------------------------------------------------ tuning (só no próprio carro, comprado no stand)

--- O carro comprado por src que ele está a conduzir, ou nil.
local function ownDriven(src)
    local ped = GetPlayerPed(src)
    local veh = GetVehiclePedIsIn(ped, false)
    if veh == 0 or GetPedInVehicleSeat(veh, -1) ~= ped then return nil end
    local c = M.Get(NetworkGetNetworkIdFromEntity(veh))
    return c and c.id and c.owner == src and c or nil
end

--- As alterações pedidas, só com o que existe em Config.Ruin.Tuning (formato do ox_lib). choice[chave] = número.
function Ruin.CleanTuning(choice)
    local out = {}
    if type(choice) ~= 'table' then return out end
    local function int(key) return math.tointeger(tonumber(choice[key])) end
    for _, m in ipairs(TU.Mods) do
        local n = int(m[1])
        if n and n >= -1 and n < 100 then out[m[1]] = n end
    end
    if type(choice.modXenon) == 'boolean' then out.modXenon = choice.modXenon end
    for _, key in ipairs({ 'color1', 'color2' }) do
        local colour = TU.Colours[int(key) or 0]
        if colour then out[key] = colour[2] end
    end
    local neon = int('neon')
    if neon == 0 then
        out.neonEnabled = { false, false, false, false }
    elseif neon and TU.Neons[neon] then
        local n = TU.Neons[neon]
        out.neonEnabled, out.neonColor = { true, true, true, true }, { n[2], n[3], n[4] }
    end
    return out
end

lib.callback.register('pvp:ruin:tuning:open', function(src)
    local st, err = guard(src, 'tuning', 500)
    if not st then return err end
    if not ownDriven(src) then return fail('Tens de estar ao volante de um carro teu (comprado no stand).') end
    return { ok = true }
end)

lib.callback.register('pvp:ruin:tuning:save', function(src, choice)
    local st, err = guard(src, 'tuning:save', 1000)
    if not st then return err end
    local c = ownDriven(src)
    if not c then return fail('Tens de estar ao volante de um carro teu (comprado no stand).') end
    local text = MySQL.scalar.await('SELECT props FROM pvp_ruin_vehicles WHERE id = ? AND identifier = ?', { c.id, st.identifier })
    local ok, props = pcall(json.decode, text or '{}')
    props = ok and type(props) == 'table' and props or {}
    for k, v in pairs(Ruin.CleanTuning(choice)) do props[k] = v end
    MySQL.update.await('UPDATE pvp_ruin_vehicles SET props = ? WHERE id = ? AND identifier = ?', { json.encode(props), c.id, st.identifier })
    return { ok = true, message = 'Alterações guardadas no carro.' }
end)

-- ------------------------------------------------------------------ carros vazios

--- Segundos que um carro vazio dura neste sítio.
function M.EmptySeconds(pos)
    if Ruin.Doms.InCrew(pos) then return V.Empty.Domination end
    local kind = Ruin.Zones.At(pos)
    if kind then return kind == 'blue' and V.Empty.Blue or V.Empty.Red end
    for _, w in ipairs(R.Work) do
        if w.radius and (pos.x - w.x) ^ 2 + (pos.y - w.y) ^ 2 <= w.radius ^ 2 then return V.Empty.Farm end
    end
    return V.Empty.Default
end

--- 1x por segundo: tira os carros vazios há tempo a mais, ou logo que o último ocupante se afasta. Enquanto alguém tem a
--- mala aberta ou o está a reparar, espera.
function M.Step()
    local inside, held = {}, {}
    for src, st in pairs(players) do
        local veh = GetVehiclePedIsIn(GetPlayerPed(src), false)
        if veh ~= 0 then inside[veh] = src end
        if st.repairing then held[st.repairing.netId] = true end
        if st.trunkOpen then
            if M.CanTrunk(src, st, st.trunkOpen) then held[st.trunkOpen] = true else st.trunkOpen = nil end
        end
    end
    local t = now()
    local list = {}
    for netId in pairs(cars) do list[#list + 1] = netId end
    for _, netId in ipairs(list) do
        local c = M.Get(netId)
        if c and inside[c.veh] then
            c.last, c.emptyAt = inside[c.veh], nil
        elseif c and held[netId] then
            c.emptyAt = t
        elseif c then
            c.emptyAt = c.emptyAt or t
            local empty = t - c.emptyAt
            local far = not players[c.last] or not near(c.last, c, V.Empty.Distance)
            if (far and empty >= 2000) or empty >= M.EmptySeconds(GetEntityCoords(c.veh)) * 1000 then M.Remove(netId) end
        end
    end
end

CreateThread(function()
    while true do
        Wait(1000)
        M.Step()
    end
end)

-- Autoverificação
do
    local c = Ruin.CleanTuning({ modEngine = 3, modArmor = 500, modFake = 1, color1 = 2, color2 = 99, neon = 0, modXenon = 1 })
    assert(c.modEngine == 3 and not c.modArmor and not c.modFake and c.color1 == TU.Colours[2][2] and not c.color2 and c.neonEnabled[1] == false and c.modXenon == nil)
end
