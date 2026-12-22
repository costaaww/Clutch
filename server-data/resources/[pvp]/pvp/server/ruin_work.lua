-- Ruína: trabalhos no mapa (Config.Ruin.Work) — farms, venda de droga, lavagem e venda de armas. O fabrico é a bancada do ox_inventory (fim do ficheiro).
-- O client só pede para começar ou parar e mostra a barra. O tempo, a distância, os itens e o dinheiro são contados aqui:
-- cada volta só dá alguma coisa se o jogador esteve sempre vivo, a pé e ao pé do sítio.
local R = Config.Ruin
local S = Ruin.Server
local I = Ruin.Inv
local ITEMS = Ruin.Items
local fail, fmt = S.fail, S.fmt

local function near(src, w, range)
    return #(GetEntityCoords(GetPlayerPed(src)) - vector3(w.x, w.y, w.z)) <= range
end

--- Continua a poder trabalhar? (o mesmo trabalho, vivo, a pé e por perto). st.work = { place, item, slot }.
local function still(src, st, job)
    return S.players[src] == st and st.work == job and not st.dead and not st.staffHidden and not st.testDrive
        and GetVehiclePedIsIn(GetPlayerPed(src), false) == 0 and near(src, job.place, R.WorkLeave)
end

--- O que falta para o trabalho, ou nil. Volta a ver-se no fim, porque entretanto o inventário pode ter mudado.
local function missing(src, job)
    local w = job.place
    if w.kind == 'farm' then
        if w.take and I.Count(src, w.take[1]) < w.take[2] then
            return ('Precisas de %dx %s.'):format(w.take[2], ITEMS[w.take[1]].label)
        end
        if w.give[1] ~= 'bank' and not w.take and not I.Fits(src, w.give[1], w.give[2]) then return 'Não tens espaço suficiente' end
    elseif w.kind == 'wash' then
        if I.Count(src, 'black_money') < R.Wash.Min then return ('Só podes lavar a partir de $%s sujos.'):format(fmt(R.Wash.Min)) end
    end
    return nil
end

--- Dá dinheiro ou itens; o que não couber vai para o stash de recompensas.
local function reward(src, st, name, n)
    local where = I.Reward(src, st.identifier, name, n)
    if where == 'stash' then S.notify(src, 'Não tens espaço: ficou no stash de recompensas.') end
    if not where then print(('[pvp] ruína: não consegui dar %dx %s a %s'):format(n, name, st.name)) end
end

--- O fim de uma volta. Devolve a mensagem, ou nil e o erro.
local function finish(src, st, job)
    local w = job.place
    local err = missing(src, job)
    if err then return nil, err end
    if w.kind == 'farm' then
        if w.take and not I.Take(src, w.take[1], w.take[2]) then return nil, 'Algo de errado aconteceu' end
        local name, n = w.give[1], w.give[2]
        if name == 'bank' then
            if not Ruin.Bank.Add(st.identifier, n) then return nil, Config.Text.ServerError end
            return ('Recebeste $%s no banco.'):format(fmt(n))
        end
        if w.take then
            reward(src, st, name, n)
            return ('Recebeste $%s sujos.'):format(fmt(n))
        end
        if not I.Add(src, name, n) then return nil, 'Não tens espaço suficiente' end
        return ('+%d %s'):format(n, ITEMS[name].label)
    elseif w.kind == 'wash' then
        local dirty = I.Count(src, 'black_money')
        if not I.Take(src, 'black_money', dirty) then return nil, 'Algo de errado aconteceu' end
        local clean = dirty * Ruin.WashRate(tonumber(os.date('%H'))) // 100
        reward(src, st, 'money', clean)
        print(('[pvp] ruína: %s lavou $%s (recebeu $%s)'):format(st.name, fmt(dirty), fmt(clean)))
        return ('Lavaste $%s e recebeste $%s.'):format(fmt(dirty), fmt(clean))
    end
    local price = Ruin.SellPrice(job.item)
    if not I.TakeWeapon(src, job.item, job.slot) then return nil, 'Já não tens essa arma aí.' end
    reward(src, st, 'black_money', price)
    print(('[pvp] ruína: %s vendeu %s por $%s sujos'):format(st.name, job.item, fmt(price)))
    return ('Vendeste %s por $%s sujos.'):format(ITEMS[job.item].label, fmt(price))
end

local function stop(src, st, job)
    if st.work ~= job then return end -- o jogador já parou (e pode ter começado outro)
    st.work = nil
    if S.players[src] == st then TriggerClientEvent('pvp:ruin:work', src, false) end
end

local function run(src, st, job)
    local w = job.place
    while true do
        for _ = 1, w.seconds do
            Wait(1000)
            if not still(src, st, job) then return stop(src, st, job) end
        end
        local ok, message, err = pcall(finish, src, st, job)
        if not ok then
            print(('[pvp] ruína: erro no trabalho %s: %s'):format(w.id, tostring(message)))
            message, err = nil, Config.Text.ServerError
        end
        if S.players[src] == st then S.notify(src, message or err, message and 'success' or 'error') end
        if not message or w.kind ~= 'farm' or not still(src, st, job) or missing(src, job) then return stop(src, st, job) end
        TriggerClientEvent('pvp:ruin:work', src, w.seconds) -- outra volta
    end
end

--- O jogador está neste sítio e pode usá-lo? Devolve o estado e o sítio, ou nil e o erro.
local function atPlace(src, data, key)
    local st = S.players[src]
    if not st then return nil, fail('Não estás na Ruína.') end
    if not Utils.Throttle(src, 'ruin:' .. key, 700) then return nil, fail(Config.Text.TooFast) end
    local w = type(data) == 'table' and type(data.id) == 'string' and Ruin.WorkById[data.id]
    if not w or w.kind == 'craft' then return nil, fail('Algo de errado aconteceu') end
    if st.dead or st.staffHidden or st.testDrive or not near(src, w, R.WorkRange + 1.0) then return nil, fail('Estás demasiado longe.') end
    if GetVehiclePedIsIn(GetPlayerPed(src), false) ~= 0 then return nil, fail('Sai do veículo primeiro.') end
    return st, w
end

--- Para o menu do sítio: as armas que se podem vender ou quanto rende a lavagem agora.
lib.callback.register('pvp:ruin:work:info', function(src, data)
    local st, w = atPlace(src, data, 'work:info')
    if not st then return w end
    if w.kind == 'wash' then
        return { ok = true, dirty = I.Count(src, 'black_money'), rate = Ruin.WashRate(tonumber(os.date('%H'))) }
    elseif w.kind == 'sell' then
        local list = {}
        for _, it in ipairs(I.Weapons(src)) do
            local price = Ruin.SellPrice(it.name)
            if price then
                list[#list + 1] = { slot = it.slot, item = it.name, label = ITEMS[it.name].label, price = price,
                    durability = it.durability and math.floor(it.durability) }
            end
        end
        return { ok = true, weapons = list }
    end
    return { ok = true }
end)

lib.callback.register('pvp:ruin:work:start', function(src, data)
    local st, w = atPlace(src, data, 'work:start')
    if not st then return w end
    if st.work then return fail('Já estás a trabalhar.') end
    local job = { place = w }
    if w.kind == 'sell' then
        job.item = type(data.item) == 'string' and ITEMS[data.item] and data.item or nil
        job.slot = math.tointeger(tonumber(data.slot))
        if not job.item or not job.slot or not Ruin.SellPrice(job.item) then return fail('Algo de errado aconteceu') end
    end
    local err = missing(src, job)
    if err then return fail(err) end
    st.work = job
    CreateThread(function() run(src, st, job) end)
    return { ok = true, seconds = w.seconds }
end)

RegisterNetEvent('pvp:ruin:work:stop', function()
    local st = S.players[source]
    if st then st.work = nil end
end)

-- ------------------------------------------------------------------ fabrico (bancada do ox_inventory)

local benches = {} -- [id da bancada] = sítio

--- Regista as bancadas no ox (server/ruin_inv.lua chama isto quando ele arranca).
function Ruin.RegisterBenches()
    for _, w in ipairs(R.Work) do
        if w.kind == 'craft' then
            local bench = Ruin.CraftBench(w)
            benches[bench.id] = w
            exports.ox_inventory:RegisterCraftingBench(bench.id, { label = bench.label, items = bench.items, points = { vector3(w.x, w.y, w.z) } })
        end
    end
end

--- Pode fabricar aqui? As regras dos outros trabalhos, mais as que o ox já vê (dinheiro, espaço e tempo).
function Ruin.CanCraft(p)
    local st, w = S.players[p.source], benches[p.benchId]
    return st ~= nil and w ~= nil and not st.dead and not st.staffHidden and not st.testDrive and not st.work
        and GetVehiclePedIsIn(GetPlayerPed(p.source), false) == 0 and near(p.source, w, R.WorkRange + 1.0)
end

AddEventHandler('ox_inventory:crafted', function(src, benchId, name)
    local st = S.players[src]
    if st and benches[benchId] then print(('[pvp] ruína: %s fabricou %s'):format(st.name, name:lower())) end
end)
