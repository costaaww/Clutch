-- Modo Ruína (servidor, autoritário): entrar/sair, zonas, mochila/bolso/cofre, loja, zombies, mortes, saque,
-- veículos e caixas do céu. Ver shared/ruin.lua (Config.Ruin). Só a staff entra enquanto StaffOnly = true.
local R = Config.Ruin
local T = Config.Text
local ITEMS = Ruin.Items

local players = {}    -- [src] = estado do jogador na Ruína
local containers = {} -- [id] = { id, kind, x, y, z, items, expires, label }
local nextContainer = 0
local vehicles = {}   -- [entity] = { owner = src, item = id }

local function fail(message) return { ok = false, error = message } end
local function now() return GetGameTimer() end

function Ruin.Has(src) return players[src] ~= nil end

-- ------------------------------------------------------------------ base de dados

CreateThread(function()
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS pvp_ruin (
        identifier VARCHAR(64) NOT NULL PRIMARY KEY,
        money INT NOT NULL DEFAULT 0,
        xp INT NOT NULL DEFAULT 0,
        bag LONGTEXT NULL,
        pocket LONGTEXT NULL,
        stash LONGTEXT NULL,
        kills INT NOT NULL DEFAULT 0,
        deaths INT NOT NULL DEFAULT 0,
        zkills INT NOT NULL DEFAULT 0,
        base VARCHAR(32) NULL,
        updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
    )]])
end)

--- Inventário lido da BD: só itens que existem, quantidades inteiras > 0.
local function cleanInv(text)
    local ok, t = pcall(json.decode, text or '{}')
    local inv = {}
    if ok and type(t) == 'table' then
        for id, n in pairs(t) do
            n = math.tointeger(tonumber(n))
            if ITEMS[id] and n and n > 0 then inv[id] = n end
        end
    end
    return inv
end

local function load(identifier)
    local row = MySQL.single.await('SELECT * FROM pvp_ruin WHERE identifier = ?', { identifier })
    if not row then
        local bag = {}
        for id, n in pairs(R.StartKit) do bag[id] = n end
        MySQL.insert.await('INSERT INTO pvp_ruin (identifier, money, bag, pocket, stash) VALUES (?, ?, ?, ?, ?)',
            { identifier, R.StartMoney, json.encode(bag), '{}', '{}' })
        return { money = R.StartMoney, xp = 0, bag = bag, pocket = {}, stash = {}, kills = 0, deaths = 0, zkills = 0, first = true }
    end
    return {
        money = row.money, xp = row.xp, bag = cleanInv(row.bag), pocket = cleanInv(row.pocket), stash = cleanInv(row.stash),
        kills = row.kills, deaths = row.deaths, zkills = row.zkills, base = row.base,
    }
end

local function save(st)
    st.dirty = false
    local function enc(t) return next(t) and json.encode(t) or '{}' end
    MySQL.update('UPDATE pvp_ruin SET money = ?, xp = ?, bag = ?, pocket = ?, stash = ?, kills = ?, deaths = ?, zkills = ?, base = ? WHERE identifier = ?',
        { st.money, st.xp, enc(st.bag), enc(st.pocket), enc(st.stash), st.kills, st.deaths, st.zkills, st.base, st.identifier })
end

-- ------------------------------------------------------------------ inventários

local CAPACITY = { bag = R.BagCapacity, pocket = R.PocketCapacity, stash = R.StashCapacity }

local function fits(inv, cap, id, n)
    return Ruin.Weight(inv) + ITEMS[id].weight * n <= cap + 1e-6
end

local function add(inv, id, n) inv[id] = (inv[id] or 0) + n end
local function take(inv, id, n)
    local have = inv[id] or 0
    if have < n then return false end
    inv[id] = have - n > 0 and have - n or nil
    return true
end

local function list(inv)
    local out = {}
    for id, n in pairs(inv) do
        local it = ITEMS[id]
        out[#out + 1] = { id = id, count = n, label = it.label, kind = it.kind, weight = it.weight, icon = it.icon, sell = it.sell }
    end
    table.sort(out, function(a, b) if a.kind ~= b.kind then return a.kind < b.kind end return a.label < b.label end)
    return out
end

--- Sorteia o saque de uma tabela (Config.Ruin.Loot[tier]) para dentro de `into`.
local function roll(tier, into)
    local t = R.Loot[tier]
    local total = 0
    for _, e in ipairs(t.list) do total = total + e[4] end
    for _ = 1, t.draws do
        local r, acc = math.random() * total, 0
        for _, e in ipairs(t.list) do
            acc = acc + e[4]
            if r <= acc then
                add(into, e[1], math.random(e[2], e[3]))
                break
            end
        end
    end
    return into
end

-- ------------------------------------------------------------------ armas (o servidor entrega; o client só acerta as munições)

local function weaponsOf(st)
    local want, ammo = {}, {}
    for id in pairs(st.bag) do
        local it = ITEMS[id]
        if it.kind == 'weapon' then want[it.weapon] = it end
        if it.kind == 'ammo' then ammo[it.ammo] = (ammo[it.ammo] or 0) + st.bag[id] end
    end
    return want, ammo
end

--- Arma na mão = arma na mochila. Tira as que saíram, dá as novas e diz ao client quantas balas tem cada tipo.
local function syncWeapons(src, st)
    local ped = GetPlayerPed(src)
    if ped == 0 or st.dead then return end
    local want, ammo = weaponsOf(st)
    st.given = st.given or {}
    for hash in pairs(st.given) do
        if not want[hash] then RemoveWeaponFromPed(ped, GetHashKey(hash)); st.given[hash] = nil end
    end
    for hash in pairs(want) do
        if not st.given[hash] then GiveWeaponToPed(ped, GetHashKey(hash), 0, false, false); st.given[hash] = true end
    end
    local perWeapon = {}
    for hash, it in pairs(want) do
        if it.ammo then perWeapon[hash] = ammo[it.ammo] or 0 end
    end
    TriggerClientEvent('pvp:ruin:ammo', src, perWeapon)
end

-- ------------------------------------------------------------------ estado para a NUI

local function payload(st)
    local level = Ruin.LevelOf(st.xp)
    return {
        money = st.money, xp = st.xp, level = level,
        levelXp = Ruin.XpFor(level), nextXp = level < R.Levels.Max and Ruin.XpFor(level + 1) or nil,
        bag = list(st.bag), pocket = list(st.pocket), stash = st.zone == 'safe' and list(st.stash) or nil,
        bagWeight = Ruin.Weight(st.bag), pocketWeight = Ruin.Weight(st.pocket), stashWeight = Ruin.Weight(st.stash),
        bagCap = R.BagCapacity, pocketCap = R.PocketCapacity, stashCap = R.StashCapacity,
        zone = st.zone, zoneLabel = st.zoneLabel,
        combat = math.max(0, math.ceil(((st.combatUntil or 0) - now()) / 1000)),
        kills = st.kills, deaths = st.deaths, zkills = st.zkills,
        vehicle = st.vehicle and ITEMS[st.vehicleItem].label or nil,
        dead = st.dead == true,
    }
end

local function push(src, st)
    st = st or players[src]
    if st then TriggerClientEvent('pvp:ruin:state', src, payload(st)) end
end

local function feed(src, text, kind)
    TriggerClientEvent('pvp:ruin:feed', src, { text = text, kind = kind or 'info' })
end

local function gainXp(src, st, amount)
    local before = Ruin.LevelOf(st.xp)
    st.xp = st.xp + amount
    local after = Ruin.LevelOf(st.xp)
    if after > before then feed(src, ('Nível %d!'):format(after), 'level') end
end

local function shopList()
    local out = {}
    for _, it in ipairs(R.Items) do
        if it.price > 0 then
            out[#out + 1] = { id = it.id, label = it.label, kind = it.kind, price = it.price * (it.pack or 1), pack = it.pack or 1,
                level = it.level, weight = it.weight * (it.pack or 1), icon = it.icon }
        end
    end
    return out
end
local SHOP = shopList()

-- ------------------------------------------------------------------ contentores no chão (mochilas, caixas do céu)

local function broadcastContainers()
    local out = {}
    for _, c in pairs(containers) do out[#out + 1] = { id = c.id, kind = c.kind, x = c.x, y = c.y, z = c.z, label = c.label } end
    for src in pairs(players) do TriggerClientEvent('pvp:ruin:containers', src, out) end
end

local function addContainer(kind, x, y, z, items, seconds, label)
    if not next(items) then return nil end
    nextContainer = nextContainer + 1
    containers[nextContainer] = { id = nextContainer, kind = kind, x = x, y = y, z = z, items = items, expires = os.time() + seconds, label = label }
    broadcastContainers()
    return containers[nextContainer]
end

local function nearContainer(src, id)
    local c = containers[math.tointeger(tonumber(id)) or -1]
    if not c then return nil end
    local pos = GetEntityCoords(GetPlayerPed(src))
    local dx, dy = pos.x - c.x, pos.y - c.y
    if dx * dx + dy * dy > 4.0 * 4.0 then return nil end
    return c
end

-- ------------------------------------------------------------------ veículos

local function storeVehicle(st, giveBack)
    local veh = st.vehicle
    if veh and DoesEntityExist(veh) then DeleteEntity(veh) end
    if veh then vehicles[veh] = nil end
    if giveBack and st.vehicleItem then add(st.bag, st.vehicleItem, 1) end
    st.vehicle, st.vehicleItem = nil, nil
    st.dirty = true
end

-- ------------------------------------------------------------------ entrar / sair

local function baseById(id)
    for _, b in ipairs(R.Bases) do if b.id == id then return b end end
    return R.Bases[1]
end

local function nearestBase(pos)
    local best, bestD
    for _, b in ipairs(R.Bases) do
        local d = (pos.x - b.x) ^ 2 + (pos.y - b.y) ^ 2
        if not bestD or d < bestD then best, bestD = b, d end
    end
    return best
end

local function spawnPos(b)
    return { x = b.x, y = b.y, z = b.z, h = b.h }
end

SetRoutingBucketPopulationEnabled(R.Bucket, false)
SetRoutingBucketEntityLockdownMode(R.Bucket, 'inactive') -- os zombies são criados pelos clients

lib.callback.register('pvp:ruin:enter', function(src)
    local p = PVP.Players[src]
    if not R.Enabled or not p then return fail(T.ServerError) end
    if R.StaffOnly and not Admin.IsMod(src) then return fail(T.NoPermission) end
    if players[src] then return fail('Já estás na Ruína.') end
    if p.status ~= PVP.Status.Available then return fail(T.Busy) end
    if not Utils.Throttle(src, 'ruin:enter', 3000) then return fail(T.TooFast) end

    local data = load(p.identifier)
    local st = data
    st.identifier, st.name = p.identifier, p.name
    st.zone, st.zoneLabel = 'safe', nil
    st.rewards = {}
    players[src] = st
    p.status = PVP.Status.InMatch -- não entra em filas nem recebe convites enquanto está na Ruína

    SetPlayerRoutingBucket(src, R.Bucket)
    local b = baseById(st.base)
    st.zoneLabel = b.label
    print(('[pvp] ruína: %s entrou (%s)'):format(p.name, b.label))
    CreateThread(function()
        Wait(1500) -- o client já está no sítio
        syncWeapons(src, st)
        push(src, st)
        broadcastContainers()
        if data.first then feed(src, 'Bem-vindo à Ruína. Tens 500 $, um taco e ligaduras.', 'level') end
    end)
    return { ok = true, spawn = spawnPos(b), shop = SHOP, state = payload(st) }
end)

local function leave(src, st)
    local ped = GetPlayerPed(src)
    if ped ~= 0 then RemoveAllPedWeapons(ped, true); SetPedArmour(ped, 0) end
    storeVehicle(st, true)
    save(st)
    players[src] = nil
    local p = PVP.Players[src]
    if p then p.status = PVP.Status.Available end
    SetPlayerRoutingBucket(src, Config.Lobby.BucketOffset + src)
end

lib.callback.register('pvp:ruin:leave', function(src)
    local st = players[src]
    if not st then return { ok = true } end
    if not st.dead and (st.combatUntil or 0) > now() then return fail('Estás em combate. Espera uns segundos.') end
    leave(src, st)
    return { ok = true }
end)

AddEventHandler('playerDropped', function()
    local src = source
    local st = players[src]
    if not st then return end
    -- Sair a meio de um combate fora das bases: a mochila fica no chão (não se foge com o saque).
    if st.zone ~= 'safe' and (st.combatUntil or 0) > now() and next(st.bag) then
        local pos = GetEntityCoords(GetPlayerPed(src))
        addContainer('bag', pos.x, pos.y, pos.z, st.bag, R.DropSeconds, st.name)
        st.bag = {}
    end
    storeVehicle(st, true)
    save(st)
    players[src] = nil
end)

-- ------------------------------------------------------------------ ações do jogador

local function guard(src, key, ms)
    local st = players[src]
    if not st then return nil, fail('Não estás na Ruína.') end
    if not Utils.Throttle(src, 'ruin:' .. key, ms or 250) then return nil, fail(T.TooFast) end
    return st
end

local function count(data)
    local n = math.tointeger(tonumber(type(data) == 'table' and data.count))
    return (n and n > 0 and n <= 100000) and n or 1
end

lib.callback.register('pvp:ruin:get', function(src, data)
    local st, err = guard(src, 'get', 100)
    if not st then return err end
    local res = { ok = true, state = payload(st), shop = SHOP }
    local c = type(data) == 'table' and data.container and nearContainer(src, data.container)
    if c then res.container = { id = c.id, kind = c.kind, label = c.label, items = list(c.items) } end
    return res
end)

-- Mover entre mochila, bolso e cofre (o cofre só numa base e fora de combate).
lib.callback.register('pvp:ruin:move', function(src, data)
    local st, err = guard(src, 'move')
    if not st then return err end
    if st.dead then return fail('Estás morto.') end
    data = type(data) == 'table' and data or {}
    local from, to, id = data.from, data.to, data.item
    if not CAPACITY[from] or not CAPACITY[to] or from == to or not ITEMS[id] then return fail(T.ServerError) end
    if (from == 'stash' or to == 'stash') and st.zone ~= 'safe' then return fail('O cofre só se abre numa base.') end
    local n = math.min(count(data), st[from][id] or 0)
    if n <= 0 then return fail('Não tens esse item.') end
    if not fits(st[to], CAPACITY[to], id, n) then return fail('Não há espaço.') end
    take(st[from], id, n)
    add(st[to], id, n)
    st.dirty = true
    syncWeapons(src, st)
    push(src, st)
    return { ok = true, state = payload(st) }
end)

lib.callback.register('pvp:ruin:buy', function(src, data)
    local st, err = guard(src, 'buy')
    if not st then return err end
    if st.zone ~= 'safe' or st.dead then return fail('A loja só funciona numa base.') end
    local it = ITEMS[type(data) == 'table' and data.item]
    if not it or it.price <= 0 then return fail(T.ServerError) end
    if Ruin.LevelOf(st.xp) < it.level then return fail(('Precisas do nível %d.'):format(it.level)) end
    local qty = it.pack or 1
    local price = it.price * qty
    if st.money < price then return fail('Não tens dinheiro suficiente.') end
    local into = fits(st.bag, R.BagCapacity, it.id, qty) and 'bag' or (fits(st.stash, R.StashCapacity, it.id, qty) and 'stash' or nil)
    if not into then return fail('Não há espaço na mochila nem no cofre.') end
    st.money = st.money - price
    add(st[into], it.id, qty)
    st.dirty = true
    syncWeapons(src, st)
    push(src, st)
    return { ok = true, message = into == 'stash' and 'Mochila cheia: foi para o cofre.' or nil, state = payload(st) }
end)

lib.callback.register('pvp:ruin:sell', function(src, data)
    local st, err = guard(src, 'sell')
    if not st then return err end
    if st.zone ~= 'safe' or st.dead then return fail('Só podes vender numa base.') end
    data = type(data) == 'table' and data or {}
    local it, from = ITEMS[data.item], data.from
    if not it or not CAPACITY[from] or it.sell <= 0 then return fail('Isto não se vende.') end
    local n = math.min(count(data), st[from][it.id] or 0)
    if n <= 0 then return fail('Não tens esse item.') end
    take(st[from], it.id, n)
    st.money = st.money + it.sell * n
    st.dirty = true
    syncWeapons(src, st)
    push(src, st)
    return { ok = true, message = ('+%d $'):format(it.sell * n), state = payload(st) }
end)

-- Consumíveis e chaves. A vida aplica-se no client depois desta resposta (o servidor não muda a vida de um jogador).
lib.callback.register('pvp:ruin:use', function(src, data)
    local st, err = guard(src, 'use', 800)
    if not st then return err end
    if st.dead then return fail('Estás morto.') end
    local it = ITEMS[type(data) == 'table' and data.item]
    if not it or not (it.kind == 'heal' or it.kind == 'armour' or it.kind == 'vehicle') then return fail('Isto não se usa.') end
    local from = (st.bag[it.id] or 0) > 0 and 'bag' or ((st.pocket[it.id] or 0) > 0 and 'pocket' or nil)
    if not from then return fail('Não tens esse item.') end
    local ped = GetPlayerPed(src)

    if it.kind == 'vehicle' then
        if st.vehicle and DoesEntityExist(st.vehicle) then return fail('Já tens um veículo cá fora. Guarda-o primeiro.') end
        if GetVehiclePedIsIn(ped, false) ~= 0 then return fail('Sai do veículo primeiro.') end
        local pos, h = GetEntityCoords(ped), GetEntityHeading(ped)
        local rad = math.rad(h)
        local x, y = pos.x - math.sin(rad) * 3.0, pos.y + math.cos(rad) * 3.0
        local veh = CreateVehicleServerSetter(GetHashKey(it.model), it.vtype, x, y, pos.z, h)
        local timeout = now() + 3000
        while (not veh or veh == 0 or not DoesEntityExist(veh)) and now() < timeout do Wait(50) end
        if not veh or veh == 0 or not DoesEntityExist(veh) then return fail('O veículo não apareceu. Tenta noutro sítio.') end
        SetEntityRoutingBucket(veh, R.Bucket)
        take(st[from], it.id, 1)
        st.vehicle, st.vehicleItem = veh, it.id
        vehicles[veh] = { owner = src, item = it.id }
        st.dirty = true
        push(src, st)
        return { ok = true, vehicle = NetworkGetNetworkIdFromEntity(veh) }
    end

    take(st[from], it.id, 1)
    st.usedAt = now()
    if it.kind == 'armour' then SetPedArmour(ped, math.max(GetPedArmour(ped), it.armour)) end
    st.dirty = true
    push(src, st)
    return { ok = true, heal = it.heal }
end)

lib.callback.register('pvp:ruin:storeVehicle', function(src)
    local st, err = guard(src, 'store', 1000)
    if not st then return err end
    if not st.vehicle or not DoesEntityExist(st.vehicle) then return fail('Não tens nenhum veículo cá fora.') end
    if (st.combatUntil or 0) > now() then return fail('Estás em combate.') end
    if #(GetEntityCoords(GetPlayerPed(src)) - GetEntityCoords(st.vehicle)) > 10.0 then return fail('Aproxima-te do teu veículo.') end
    storeVehicle(st, true)
    push(src, st)
    return { ok = true, message = 'Veículo guardado na mochila.' }
end)

-- Tirar de uma mochila no chão ou de uma caixa do céu (um item ou tudo o que couber).
lib.callback.register('pvp:ruin:loot', function(src, data)
    local st, err = guard(src, 'loot')
    if not st then return err end
    if st.dead then return fail('Estás morto.') end
    data = type(data) == 'table' and data or {}
    local c = nearContainer(src, data.container)
    if not c then return fail('Estás longe demais.') end
    local ids = {}
    if data.item then ids[1] = data.item else for id in pairs(c.items) do ids[#ids + 1] = id end end
    local took, full = 0, false
    for _, id in ipairs(ids) do
        local have = c.items[id] or 0
        local it = ITEMS[id]
        if it and have > 0 then
            local free = R.BagCapacity - Ruin.Weight(st.bag)
            local n = math.min(have, it.weight > 0 and math.floor(free / it.weight + 1e-6) or have)
            if n < have then full = true end
            if n > 0 then
                take(c.items, id, n)
                add(st.bag, id, n)
                took = took + n
            end
        end
    end
    if not next(c.items) then containers[c.id] = nil end
    broadcastContainers()
    if took > 0 then st.dirty = true; syncWeapons(src, st); push(src, st) end
    local res = { ok = took > 0, error = took == 0 and 'Não há espaço na mochila.' or nil, message = full and 'Mochila cheia.' or nil, state = payload(st) }
    if containers[c.id] then res.container = { id = c.id, kind = c.kind, label = c.label, items = list(c.items) } end
    return res
end)

-- Munições gastas: o client diz quantas balas tem cada arma; o servidor só aceita que desçam.
RegisterNetEvent('pvp:ruin:ammoReport', function(report)
    local src = source
    local st = players[src]
    if not st or st.dead or type(report) ~= 'table' or not Utils.Throttle(src, 'ruin:ammo', 900) then return end
    local _, ammo = weaponsOf(st)
    local seen = {}
    for hash, n in pairs(report) do
        n = math.tointeger(tonumber(n))
        local weapon
        for _, it in ipairs(R.Items) do if it.weapon == hash and it.ammo then weapon = it end end
        if n and weapon and not seen[weapon.ammo] and (st.bag[weapon.id] or 0) > 0 then
            seen[weapon.ammo] = true
            local have = ammo[weapon.ammo] or 0
            if n >= 0 and n < have then
                local spend = have - n
                for _, it in ipairs(R.Items) do -- tira das caixas desse tipo
                    if spend <= 0 then break end
                    if it.kind == 'ammo' and it.ammo == weapon.ammo and (st.bag[it.id] or 0) > 0 then
                        local cut = math.min(spend, st.bag[it.id])
                        take(st.bag, it.id, cut)
                        spend = spend - cut
                    end
                end
                st.dirty = true
            end
        end
    end
end)

-- ------------------------------------------------------------------ zombies

local VEHICLE_CAUSES = { [GetHashKey('WEAPON_RUN_OVER_BY_CAR')] = true, [GetHashKey('WEAPON_RAMMED_BY_CAR')] = true }

RegisterNetEvent('pvp:ruin:zkill', function(netId)
    local src = source
    local st = players[src]
    if not st or st.dead or not Utils.Throttle(src, 'ruin:z', 150) then return end
    local ent = NetworkGetEntityFromNetworkId(math.tointeger(tonumber(netId)) or 0)
    if not ent or ent == 0 or not DoesEntityExist(ent) or GetEntityType(ent) ~= 1 then return end
    local bag = Entity(ent).state
    if not bag.ruinZ or bag.ruinPaid then return end
    if GetEntityHealth(ent) > 100 then return end -- vivo (os peds morrem aos 100)
    local ped = GetPlayerPed(src)
    local killer = GetPedSourceOfDeath(ent)
    if killer ~= 0 and killer ~= ped then return end
    if #(GetEntityCoords(ped) - GetEntityCoords(ent)) > 120.0 then return end
    bag:set('ruinPaid', true, true)
    if VEHICLE_CAUSES[GetPedCauseOfDeath(ent)] or GetVehiclePedIsIn(ped, false) ~= 0 then return end -- atropelar não conta

    local t = os.time()
    local recent = {}
    for _, at in ipairs(st.rewards) do if t - at < 60 then recent[#recent + 1] = at end end
    st.rewards = recent
    if #recent >= R.Zombies.MaxRewardsPerMinute then return end
    recent[#recent + 1] = t

    local hot = st.zone == 'hot'
    local mult = hot and R.HotMultiplier or 1
    local money = math.random(R.Zombies.Money[1], R.Zombies.Money[2]) * mult
    st.money = st.money + money
    st.zkills = st.zkills + 1
    gainXp(src, st, R.Zombies.Xp * mult)
    local text = ('+%d $'):format(money)
    if math.random() < R.Zombies.LootChance * (hot and 1.5 or 1) then
        local got = roll(hot and 'hot' or 'zombie', {})
        for id, n in pairs(got) do
            if fits(st.bag, R.BagCapacity, id, n) then
                add(st.bag, id, n)
                text = text .. ('  ·  %s ×%d'):format(ITEMS[id].label, n)
            else
                text = text .. '  ·  mochila cheia'
            end
        end
        syncWeapons(src, st)
    end
    st.dirty = true
    feed(src, text, 'loot')
    push(src, st)
end)

-- ------------------------------------------------------------------ dano entre jogadores

local UNARMED = GetHashKey('WEAPON_UNARMED') & 0xFFFFFFFF

local function sameParty(a, b)
    local pa = Party.Get(a)
    return pa ~= nil and pa == Party.Get(b) and #pa.members > 1
end

AddEventHandler('weaponDamageEvent', function(sender, data)
    sender = math.tointeger(tonumber(sender)) or sender
    local st = players[sender]
    if not st or type(data) ~= 'table' then return end
    local t = now()
    local netId = math.tointeger(tonumber(data.hitGlobalId or (type(data.hitGlobalIds) == 'table' and data.hitGlobalIds[1])))
    local victim = netId and NetworkGetEntityFromNetworkId(netId)
    if not victim or victim == 0 or not DoesEntityExist(victim) or not IsPedAPlayer(victim) then
        if st.zone == 'safe' then CancelEvent() end -- dentro da base não se dispara
        return
    end
    local target = NetworkGetEntityOwner(victim)
    local vt = players[target]
    if not vt or target == sender then return end
    -- Golpes sem arma vêm quase sempre de zombies (o dono do zombie é quem envia): não marcam combate.
    local unarmed = ((math.tointeger(tonumber(data.weaponType)) or 0) & 0xFFFFFFFF) == UNARMED
    local protected = vt.zone == 'safe' or (vt.protectedUntil or 0) > t
    if protected then return CancelEvent() end
    if unarmed then return end
    if st.zone == 'safe' or sameParty(sender, target) then return CancelEvent() end
    st.protectedUntil = 0 -- quem dispara perde a proteção de saída
    st.combatUntil = t + R.CombatSeconds * 1000
    vt.combatUntil = t + R.CombatSeconds * 1000
    st.lastVictim, vt.lastAttacker, vt.lastAttackerAt = target, sender, t
    for src, s in pairs({ [sender] = st, [target] = vt }) do -- o HUD mostra a contagem (no máximo de 2 em 2 s)
        if (s.combatPushed or 0) + 2000 < t then
            s.combatPushed = t
            TriggerClientEvent('pvp:ruin:combat', src, R.CombatSeconds)
        end
    end
end)

-- ------------------------------------------------------------------ mortes

local function respawn(src, st)
    SetTimeout(R.RespawnSeconds * 1000, function()
        if players[src] ~= st then return end
        local b = nearestBase(st.deathPos or vector3(R.Bases[1].x, R.Bases[1].y, 0.0))
        st.base, st.zone, st.zoneLabel = b.id, 'safe', b.label
        st.respawnAt = now()
        TriggerClientEvent('pvp:ruin:respawn', src, spawnPos(b))
    end)
end

local function died(src, st, ped)
    st.dead = true
    st.deaths = st.deaths + 1
    st.combatUntil = 0
    st.given = {}
    local pos = GetEntityCoords(ped)
    st.deathPos = pos
    RemoveAllPedWeapons(ped, true)

    local killerPed = GetPedSourceOfDeath(ped)
    local killer
    if killerPed ~= 0 and IsPedAPlayer(killerPed) then killer = NetworkGetEntityOwner(killerPed) end
    if not killer and st.lastAttacker and now() - (st.lastAttackerAt or 0) < 10000 then killer = st.lastAttacker end
    local ks = killer and killer ~= src and players[killer]

    local lost = st.zone ~= 'safe' and next(st.bag) ~= nil
    if lost then
        addContainer('bag', pos.x, pos.y, pos.z, st.bag, R.DropSeconds, st.name)
        st.bag = {}
    end
    if ks then
        ks.kills = ks.kills + 1
        ks.money = ks.money + R.KillMoney
        gainXp(killer, ks, R.KillXp)
        ks.dirty = true
        feed(killer, ('Abateste %s  ·  +%d $'):format(st.name, R.KillMoney), 'kill')
        push(killer, ks)
    end
    feed(src, lost and 'Morreste. A tua mochila ficou no chão.' or 'Morreste. Não perdeste nada (zona segura).', 'death')
    st.dirty = true
    push(src, st)
    respawn(src, st)
end

-- Zonas e mortes lidas no servidor (2x por segundo).
CreateThread(function()
    while true do
        Wait(500)
        local t = now()
        for src, st in pairs(players) do
            local ped = GetPlayerPed(src)
            if ped ~= 0 and DoesEntityExist(ped) then
                if not st.dead and GetEntityHealth(ped) <= 100 then -- 100 = sem vida
                    died(src, st, ped)
                elseif st.dead and st.respawnAt and t - st.respawnAt > 1500 and GetEntityHealth(ped) > 100 then
                    st.dead, st.respawnAt = false, nil
                    syncWeapons(src, st)
                    push(src, st)
                elseif not st.dead then
                    local pos = GetEntityCoords(ped)
                    local zone, def = Ruin.ZoneAt(pos.x, pos.y)
                    if zone ~= st.zone then
                        if st.zone == 'safe' then st.protectedUntil = t + R.ProtectSeconds * 1000 end
                        if zone == 'safe' then st.base = def.id end
                        st.zone, st.zoneLabel = zone, def and def.label or nil
                        TriggerClientEvent('pvp:ruin:zone', src, { zone = zone, label = st.zoneLabel, protect = st.zone ~= 'safe' and R.ProtectSeconds or 0 })
                        push(src, st)
                    end
                end
            end
            -- Veículo que desapareceu (apagado pelo jogo): a chave perde-se.
            if st.vehicle and not DoesEntityExist(st.vehicle) then
                vehicles[st.vehicle] = nil
                st.vehicle, st.vehicleItem = nil, nil
                feed(src, 'O teu veículo foi destruído.', 'death')
                push(src, st)
            end
        end
    end
end)

-- Gravação, contentores que expiram e caixas do céu.
CreateThread(function()
    local nextDrop = os.time() + R.Airdrop.FirstAfter
    while true do
        Wait(5000)
        for _, st in pairs(players) do if st.dirty then save(st) end end

        local t, changed = os.time(), false
        for id, c in pairs(containers) do
            if c.expires <= t then containers[id] = nil; changed = true end
        end
        if changed then broadcastContainers() end

        if next(players) and t >= nextDrop then
            nextDrop = t + R.Airdrop.Interval
            local h = R.Hot[math.random(#R.Hot)]
            local a, d = math.random() * math.pi * 2, math.sqrt(math.random()) * h.r * 0.6
            local x, y = h.x + math.cos(a) * d, h.y + math.sin(a) * d
            addContainer('airdrop', x, y, nil, roll('airdrop', {}), R.Airdrop.Lifetime, h.label)
            for src in pairs(players) do
                TriggerClientEvent('pvp:ruin:event', src, { text = ('Caixa do céu: %s'):format(h.label), x = x, y = y })
            end
            print(('[pvp] ruína: caixa do céu em %s'):format(h.label))
        end
    end
end)

AddEventHandler('onResourceStop', function(name)
    if name ~= GetCurrentResourceName() then return end
    for _, st in pairs(players) do
        if st.vehicle and DoesEntityExist(st.vehicle) then DeleteEntity(st.vehicle) end
        save(st)
    end
end)

-- /ruina dinheiro|xp <valor>: staff, para testar (só a si próprio).
RegisterCommand('ruina', function(src, args)
    local st = players[src]
    if src == 0 or not st or not Admin.IsMod(src) then return end
    local v = math.tointeger(tonumber(args[2]))
    if args[1] == 'dinheiro' and v then st.money = math.max(0, v)
    elseif args[1] == 'xp' and v then st.xp = math.max(0, v)
    elseif args[1] == 'caixa' then
        local pos = GetEntityCoords(GetPlayerPed(src))
        addContainer('airdrop', pos.x + 4.0, pos.y, nil, roll('airdrop', {}), R.Airdrop.Lifetime, 'Teste')
    else return feed(src, 'uso: /ruina dinheiro|xp <valor> | caixa', 'info') end
    st.dirty = true
    push(src, st)
end, false)
