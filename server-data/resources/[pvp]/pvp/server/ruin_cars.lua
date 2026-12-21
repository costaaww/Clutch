-- Ruína: stand de carros (NPC STAND, só na MAIN) e garagem (NPC GARAGEM de cada safe zone). O servidor decide tudo:
-- quem pode abrir (está na Ruína, vivo, na safe zone certa e perto do NPC), o preço, o pagamento e a matrícula.
-- Os carros comprados ficam em pvp_ruin_vehicles e nunca se perdem: tirar um carro apaga o que estiver no mundo com a
-- mesma matrícula e o client cria-o outra vez junto do NPC. Ver Config.Ruin.Garage e Config.Ruin.Stand.
local R = Config.Ruin
local G, ST = R.Garage, R.Stand
local S = Ruin.Server

local OK = { ok = true }
local TEST_BUCKET = 30000 -- test drive: bucket TEST_BUCKET + src (um mundo só do jogador)
local SPAWN_WAIT = 5000   -- ms à espera de que o carro criado pelo client chegue ao servidor

local ready = false
local cars = {}     -- [src] = { [plate] = netId } carros do jogador no mundo (os grátis têm plate = 'free')
local pending = {}  -- [src] = { token, model, plate, at }
local buying = {}   -- [src] = true enquanto uma compra está a ser feita (nunca duas ao mesmo tempo)

Ruin.Cars = {}

CreateThread(function()
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS pvp_ruin_vehicles (
        id INT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
        identifier VARCHAR(64) NOT NULL,
        plate VARCHAR(8) NOT NULL,
        model VARCHAR(50) NOT NULL,
        props LONGTEXT NULL,
        alias VARCHAR(30) NULL,
        favorite TINYINT(1) NOT NULL DEFAULT 0,
        created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
        UNIQUE KEY uq_plate (plate),
        KEY idx_owner (identifier)
    ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4]])
    ready = true
end)

local function fail(message) return { ok = false, error = message } end
local function now() return GetGameTimer() end
local function trimPlate(p) return (tostring(p or ''):gsub('%s+', ''):upper()) end
local function sameHash(a, b) return (a & 0xFFFFFFFF) == (b & 0xFFFFFFFF) end

--- Onde está um NPC (x, y) na safe zone: a posição escolhida pela staff ou a de origem (ângulo e distância do centro).
local function npcXY(zoneId, role)
    local o = S.npcAt(zoneId, role)
    if type(o) == 'table' and tonumber(o.x) and tonumber(o.y) then return tonumber(o.x), tonumber(o.y) end
    local z, def = Ruin.ZoneById(zoneId), Ruin.NpcRoles[role]
    if not z or not def then return nil end
    local a = math.rad(def.angle)
    return z.x + math.cos(a) * def.dist, z.y + math.sin(a) * def.dist
end

--- O jogador pode usar o NPC role? Devolve o estado da Ruína ou nil e o erro.
local function atNpc(src, role, range, key, ms)
    local st = S.players[src]
    if not st then return nil, fail('Não estás na Ruína.') end
    if not Utils.Throttle(src, 'ruin:' .. key, ms or 300) then return nil, fail(Config.Text.TooFast) end
    if not ready then return nil, fail('A Ruína ainda está a arrancar. Tenta daqui a uns segundos.') end
    if st.dead or st.farm or st.testDrive or not st.safe then return nil, fail('Não estás em uma safe zone') end
    local def = Ruin.NpcRoles[role]
    if not def or not Ruin.NpcInZone(def, st.safe) then return nil, fail('Algo de errado aconteceu') end
    local x, y = npcXY(st.safe, role)
    local pos = GetEntityCoords(GetPlayerPed(src))
    if not x or (pos.x - x) ^ 2 + (pos.y - y) ^ 2 > (range + 2.0) ^ 2 then return nil, fail('Estás demasiado longe.') end
    return st
end

-- ------------------------------------------------------------------ carros no mundo

local function deleteNet(netId)
    local veh = netId and NetworkGetEntityFromNetworkId(netId)
    if veh and veh ~= 0 and DoesEntityExist(veh) and GetEntityType(veh) == 2 then DeleteEntity(veh) end
end

--- Apaga do mundo o carro com esta matrícula (o que o jogador tirou antes, mesmo que outro o esteja a conduzir).
local function deletePlate(plate)
    local want = trimPlate(plate)
    for _, veh in ipairs(GetAllVehicles()) do
        if DoesEntityExist(veh) and trimPlate(GetVehicleNumberPlateText(veh)) == want then DeleteEntity(veh) end
    end
end

--- Tira do mundo todos os carros de src (ao sair da Ruína ou ir para a Farm Zone). Continuam na garagem.
function Ruin.Cars.Clear(src)
    for _, netId in pairs(cars[src] or {}) do deleteNet(netId) end
    cars[src], pending[src] = nil, nil
end

AddEventHandler('playerDropped', function()
    local src = source
    Ruin.Cars.Clear(src)
    buying[src] = nil
end)

-- ------------------------------------------------------------------ pagamento

local function plateFree(plate)
    return MySQL.scalar.await('SELECT 1 FROM pvp_ruin_vehicles WHERE plate = ?', { plate }) == nil
end

--- Matrícula nova e única: 3 letras, espaço e 4 números (8 caracteres, o máximo do GTA).
local LETTERS = 'ABCDEFGHJKLMNPRSTUVWXYZ'
local function newPlate()
    for _ = 1, 30 do
        local p = ''
        for _ = 1, 3 do local i = math.random(#LETTERS); p = p .. LETTERS:sub(i, i) end
        p = p .. ' ' .. ('%04d'):format(math.random(0, 9999))
        if trimPlate(p) ~= trimPlate(R.Plate) and plateFree(p) then return p end
    end
    return nil
end

--- Cobra price à conta 'money' do ESX. Devolve uma função para devolver o dinheiro, ou nil.
local function chargeMoney(src, price)
    local xPlayer = ESX.GetPlayerFromId(src)
    local acc = xPlayer and xPlayer.getAccount('money')
    if not acc or (tonumber(acc.money) or 0) < price then return nil end
    if xPlayer.removeAccountMoney('money', price, 'Ruína: stand') == false then return nil end -- o ox não o tirou
    return function()
        local x = ESX.GetPlayerFromId(src)
        if x then x.addAccountMoney('money', price, 'Ruína: stand (devolvido)') end
    end
end

--- Cobra price em Coins do Clutch (pvp_players.coins, com registo no pvp_coin_log). O UPDATE só passa se houver saldo,
--- por isso nunca fica negativo. Devolve uma função para devolver as Coins, ou nil.
local function chargeCoins(src, price, reference)
    local p = PVP.Players[src]
    if not p then return nil end
    local done = MySQL.update.await('UPDATE pvp_players SET coins = coins - ? WHERE identifier = ? AND coins >= ?',
        { price, p.identifier, price })
    if (tonumber(done) or 0) ~= 1 then return nil end
    MySQL.insert.await([[INSERT INTO pvp_coin_log (identifier, delta, balance_after, reason, reference)
        SELECT identifier, ?, coins, 'shop', ? FROM pvp_players WHERE identifier = ?]], { -price, reference, p.identifier })
    local function push()
        local bal = MySQL.scalar.await('SELECT coins FROM pvp_players WHERE identifier = ?', { p.identifier })
        if bal and PVP.Players[src] == p then
            p.coins = math.tointeger(tonumber(bal)) or p.coins
            TriggerClientEvent('pvp:coins', src, p.coins)
        end
    end
    push()
    return function() Coins.Add(src, price, 'refund', reference) end
end

local function balances(src)
    local xPlayer = ESX.GetPlayerFromId(src)
    local acc = xPlayer and xPlayer.getAccount('money')
    local p = PVP.Players[src]
    return { money = acc and math.tointeger(tonumber(acc.money)) or 0, coins = p and p.coins or 0 }
end

-- ------------------------------------------------------------------ stand

lib.callback.register('pvp:ruin:stand:open', function(src)
    local st, err = atNpc(src, 'stand', ST.Range, 'stand:open', 800)
    if not st then return err end
    return { ok = true, categories = Ruin.Stand, balance = balances(src), testSeconds = ST.TestSeconds }
end)

lib.callback.register('pvp:ruin:stand:buy', function(src, data)
    local st, err = atNpc(src, 'stand', ST.Range + 6.0, 'stand:buy', 500) -- na pré-visualização está sentado no carro
    if not st then return err end
    local car = type(data) == 'table' and Ruin.StandCar(data.category, data.car)
    if not car then return fail('Algo de errado aconteceu') end
    if buying[src] or (st.standCooldown or 0) > now() then return fail('Aguarda uns segundos antes de comprar outra vez.') end
    buying[src] = true
    st.standCooldown = now() + ST.Cooldown * 1000
    local ok, res = pcall(function()
        local plate = newPlate()
        if not plate then return fail(Config.Text.ServerError) end
        local refund
        if car.coin == 'coins' then
            refund = chargeCoins(src, car.price, 'ruin-car:' .. car.model)
            if not refund then return fail('Não tens Coins suficientes.') end
        else
            refund = chargeMoney(src, car.price)
            if not refund then return fail('Não tens dinheiro suficiente.') end
        end
        local id = MySQL.insert.await('INSERT INTO pvp_ruin_vehicles (identifier, plate, model, props) VALUES (?, ?, ?, ?)',
            { st.identifier, plate, car.model, '{}' })
        if not id then
            refund()
            return fail(Config.Text.ServerError)
        end
        print(('[pvp] ruína: %s comprou %s (%s %s, matrícula %s)'):format(st.name, car.model, car.price, car.coin, plate))
        return { ok = true, message = 'Carro comprado! Está na tua garagem (NPC GARAGEM).', plate = plate, balance = balances(src) }
    end)
    buying[src] = nil
    if not ok then
        print(('[pvp] ruína: erro na compra do stand: %s'):format(res))
        return fail(Config.Text.ServerError)
    end
    return res
end)

--- Test drive: o jogador passa para um mundo só dele durante TestSeconds (o client cria o carro e põe-no invencível).
local function endTest(src, st)
    if not st or not st.testDrive then return end
    st.testDrive = nil
    if S.players[src] == st then SetPlayerRoutingBucket(src, st.farm and R.FarmBucket or R.Bucket) end
end

lib.callback.register('pvp:ruin:stand:test', function(src, data)
    local st, err = atNpc(src, 'stand', ST.Range + 6.0, 'stand:test', 2000)
    if not st then return err end
    local car = type(data) == 'table' and Ruin.StandCar(data.category, data.car)
    if not car then return fail('Algo de errado aconteceu') end
    local token = {}
    st.testDrive = token
    SetPlayerRoutingBucket(src, TEST_BUCKET + src)
    SetRoutingBucketPopulationEnabled(TEST_BUCKET + src, false)
    SetTimeout((ST.TestSeconds + 10) * 1000, function()
        if st.testDrive == token then endTest(src, st) end -- o client não avisou: volta à Ruína na mesma
    end)
    return { ok = true, model = car.model, seconds = ST.TestSeconds }
end)

lib.callback.register('pvp:ruin:stand:testEnd', function(src)
    endTest(src, S.players[src])
    return OK
end)

--- Ao sair da Ruína a meio de um test drive (leave() muda o bucket para o lobby).
function Ruin.Cars.Left(src, st)
    if st then st.testDrive = nil end
    Ruin.Cars.Clear(src)
end

-- ------------------------------------------------------------------ garagem

lib.callback.register('pvp:ruin:garage:list', function(src)
    local st, err = atNpc(src, 'carros', G.Range, 'garage:list', 500)
    if not st then return err end
    local list = {}
    for _, row in ipairs(MySQL.query.await([[SELECT id, plate, model, alias, favorite FROM pvp_ruin_vehicles
        WHERE identifier = ? ORDER BY favorite DESC, id]], { st.identifier }) or {}) do
        list[#list + 1] = { id = row.id, plate = row.plate, model = row.model, alias = row.alias, favorite = row.favorite == 1 or row.favorite == true }
    end
    local free = {}
    for _, v in ipairs(G.Free) do free[#free + 1] = { model = v[1], label = v[2] } end
    return { ok = true, cars = list, free = free }
end)

lib.callback.register('pvp:ruin:garage:take', function(src, data)
    local st, err = atNpc(src, 'carros', G.Range, 'garage:take', 500)
    if not st then return err end
    if GetVehiclePedIsIn(GetPlayerPed(src), false) ~= 0 then return fail('Sai do veículo primeiro.') end
    if (st.garageCooldown or 0) > now() then return fail('Estás em cooldown') end
    local model, plate, props
    if type(data) == 'table' and data.free then
        local free = Ruin.FreeCar(tostring(data.free))
        if not free then return fail('Algo de errado aconteceu') end
        model, plate, props = free.model, 'free', {}
    else
        local id = math.tointeger(tonumber(type(data) == 'table' and data.id))
        local row = id and MySQL.single.await('SELECT plate, model, props FROM pvp_ruin_vehicles WHERE id = ? AND identifier = ?',
            { id, st.identifier })
        if not row then return fail('Este carro não é teu.') end
        model, plate = row.model, row.plate
        local ok, t = pcall(json.decode, row.props or '{}')
        props = (ok and type(t) == 'table') and t or {}
        deletePlate(plate) -- nunca ficam dois com a mesma matrícula
    end
    local mine = cars[src]
    if mine and mine[plate] then deleteNet(mine[plate]); mine[plate] = nil end
    st.garageCooldown = now() + G.Cooldown * 1000
    local token = ('%d-%d'):format(math.random(100000, 999999), now())
    pending[src] = { token = token, model = model, plate = plate }
    return { ok = true, model = model, plate = plate == 'free' and R.Plate or plate, props = props, token = token }
end)

-- O client criou o carro: fica registado como do jogador (para sair do mundo quando ele sai da Ruína). Se não chegar
-- ao servidor em SPAWN_WAIT, o client apaga o dele.
RegisterNetEvent('pvp:ruin:garage:spawned', function(token, netId)
    local src = source
    local p = pending[src]
    if not p or p.token ~= token then return end
    pending[src] = nil
    netId = math.tointeger(tonumber(netId)) or 0
    CreateThread(function()
        local veh, deadline = 0, now() + SPAWN_WAIT
        while netId ~= 0 and S.players[src] do
            local e = NetworkGetEntityFromNetworkId(netId)
            if e and e ~= 0 and DoesEntityExist(e) then veh = e break end
            if now() >= deadline then break end
            Wait(100)
        end
        if veh ~= 0 and GetEntityType(veh) == 2 and sameHash(GetEntityModel(veh), GetHashKey(p.model)) and S.players[src] then
            cars[src] = cars[src] or {}
            cars[src][p.plate] = netId
            return
        end
        if veh ~= 0 then DeleteEntity(veh) end
        if netId ~= 0 then TriggerClientEvent('pvp:ruin:garage:gone', src, netId) end
    end)
end)

-- Autoverificação
assert(trimPlate(' ab c 12 ') == 'ABC12' and sameHash(-1, 0xFFFFFFFF))
