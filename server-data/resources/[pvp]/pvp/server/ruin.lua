-- Modo Ruína (servidor, autoritário): entrar/sair, zonas, mochila/contentor protegido/cofre, atalhos, NPCs das bases
-- (loja, armeiro, garagem, cofre, médico, viagens), zombies e corpos para vasculhar, mortes, saque, mercado entre
-- jogadores, classificação, veículos, zona quente rotativa e caixas do céu.
-- Ver shared/ruin.lua (Config.Ruin). Só a staff entra enquanto StaffOnly = true.
local R = Config.Ruin
local T = Config.Text
local ITEMS = Ruin.Items

local players = {}    -- [src] = estado do jogador na Ruína
local containers = {} -- [id] = { id, kind, x, y, z, items, expires, label, hidden, netId }
local nextContainer = 0
local vehicles = {}   -- [entity] = { owner = src, item = id }
local market = {}     -- [id] = { id, seller, sellerName, item, qty, price }
local ready = false   -- tabelas criadas/migradas
local hot = { index = math.random(#R.Hot), endsAt = os.time() + R.HotRotate }
local npcPos = {}     -- [baseId] = { [role] = { x, y, z, h } } posições mudadas pela staff (data/ruin_npcs.json)
local NPC_FILE = 'data/ruin_npcs.json'

local function fail(message) return { ok = false, error = message } end
local function now() return GetGameTimer() end

function Ruin.Has(src) return players[src] ~= nil end

-- ------------------------------------------------------------------ base de dados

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

local function cleanShortcuts(text)
    local ok, t = pcall(json.decode, text or '[]')
    local out = {}
    for i = 1, R.Shortcuts do
        local id = ok and type(t) == 'table' and t[i]
        out[i] = (type(id) == 'string' and ITEMS[id]) and id or ''
    end
    return out
end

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
    -- Colunas novas (MariaDB e MySQL: sem ADD COLUMN IF NOT EXISTS).
    local function ensureColumn(name, ddl)
        local n = MySQL.scalar.await([[SELECT COUNT(*) FROM information_schema.COLUMNS
            WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'pvp_ruin' AND COLUMN_NAME = ?]], { name })
        if (tonumber(n) or 0) == 0 then MySQL.query.await('ALTER TABLE pvp_ruin ADD COLUMN ' .. ddl) end
    end
    ensureColumn('shortcuts', 'shortcuts LONGTEXT NULL')
    ensureColumn('hot_kills', 'hot_kills INT NOT NULL DEFAULT 0')
    ensureColumn('market_pending', 'market_pending INT NOT NULL DEFAULT 0')
    ensureColumn('name', '`name` VARCHAR(64) NULL')
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS pvp_ruin_market (
        id INT NOT NULL AUTO_INCREMENT PRIMARY KEY,
        seller VARCHAR(64) NOT NULL,
        seller_name VARCHAR(64) NULL,
        item VARCHAR(32) NOT NULL,
        qty INT NOT NULL,
        price INT NOT NULL,
        created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
        KEY idx_ruin_market_seller (seller)
    )]])
    for _, row in ipairs(MySQL.query.await('SELECT * FROM pvp_ruin_market') or {}) do
        local qty = math.tointeger(tonumber(row.qty)) or 0
        if ITEMS[row.item] and qty > 0 then
            market[row.id] = { id = row.id, seller = row.seller, sellerName = row.seller_name, item = row.item, qty = qty, price = math.tointeger(tonumber(row.price)) or 1 }
        end
    end
    ready = true
end)

local function load(identifier)
    local row = MySQL.single.await('SELECT * FROM pvp_ruin WHERE identifier = ?', { identifier })
    if not row then
        local bag = {}
        for id, n in pairs(R.StartKit) do bag[id] = n end
        MySQL.insert.await('INSERT INTO pvp_ruin (identifier, money, bag, pocket, stash) VALUES (?, ?, ?, ?, ?)',
            { identifier, R.StartMoney, json.encode(bag), '{}', '{}' })
        return { money = R.StartMoney, xp = 0, bag = bag, pocket = {}, stash = {}, kills = 0, deaths = 0, zkills = 0, hotKills = 0,
            shortcuts = cleanShortcuts(nil), first = true, pending = 0 }
    end
    -- Vendas no mercado enquanto estava fora.
    local pending = math.tointeger(tonumber(row.market_pending)) or 0
    if pending > 0 then
        MySQL.update.await('UPDATE pvp_ruin SET market_pending = market_pending - ? WHERE identifier = ?', { pending, identifier })
    end
    return {
        money = row.money + math.max(0, pending), xp = row.xp, bag = cleanInv(row.bag), pocket = cleanInv(row.pocket), stash = cleanInv(row.stash),
        kills = row.kills, deaths = row.deaths, zkills = row.zkills, hotKills = tonumber(row.hot_kills) or 0, base = row.base,
        shortcuts = cleanShortcuts(row.shortcuts), pending = pending,
    }
end

local function save(st)
    st.dirty = false
    local function enc(t) return next(t) and json.encode(t) or '{}' end
    MySQL.update('UPDATE pvp_ruin SET money = ?, xp = ?, bag = ?, pocket = ?, stash = ?, kills = ?, deaths = ?, zkills = ?, hot_kills = ?, base = ?, shortcuts = ?, `name` = ? WHERE identifier = ?',
        { st.money, st.xp, enc(st.bag), enc(st.pocket), enc(st.stash), st.kills, st.deaths, st.zkills, st.hotKills, st.base,
            json.encode(st.shortcuts), st.name, st.identifier })
end

-- ------------------------------------------------------------------ inventários

local function capOf(st, where)
    if where == 'bag' then return Ruin.BagCap(Ruin.LevelOf(st.xp)) end
    if where == 'pocket' then return R.PocketCapacity end
    if where == 'stash' then return R.StashCapacity end
    return nil
end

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

local function itemInfo(id, n)
    local it = ITEMS[id]
    return { id = id, count = n, label = it.label, kind = it.kind, weight = it.weight, icon = it.icon, vclass = it.vclass, sell = it.sell,
        shop = it.shop, level = it.level, heal = it.heal, armour = it.armour, ammo = it.ammo }
end

local function list(inv)
    local out = {}
    for id, n in pairs(inv) do out[#out + 1] = itemInfo(id, n) end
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

-- ------------------------------------------------------------------ zona quente (uma de cada vez)

local function activeHot() return R.Hot[hot.index] end

local function hotPayload()
    local h = activeHot()
    return { id = h.id, label = h.label, x = h.x, y = h.y, r = h.r, endsIn = math.max(0, hot.endsAt - os.time()) }
end

-- ------------------------------------------------------------------ estado para a NUI

local function payload(st)
    local level = Ruin.LevelOf(st.xp)
    return {
        money = st.money, xp = st.xp, level = level,
        levelXp = Ruin.XpFor(level), nextXp = level < R.Levels.Max and Ruin.XpFor(level + 1) or nil,
        bag = list(st.bag), pocket = list(st.pocket), stash = list(st.stash),
        bagWeight = Ruin.Weight(st.bag), pocketWeight = Ruin.Weight(st.pocket), stashWeight = Ruin.Weight(st.stash),
        bagCap = Ruin.BagCap(level), pocketCap = R.PocketCapacity, stashCap = R.StashCapacity,
        zone = st.zone, zoneLabel = st.zoneLabel, base = st.zone == 'safe' and st.base or nil,
        combat = math.max(0, math.ceil(((st.combatUntil or 0) - now()) / 1000)),
        kills = st.kills, deaths = st.deaths, zkills = st.zkills, hotKills = st.hotKills,
        shortcuts = st.shortcuts,
        vehicle = st.vehicle and ITEMS[st.vehicleItem].label or nil,
        dead = st.dead == true,
        hot = hotPayload(),
        medicPrice = R.Medic.Price, travelPrice = R.Travel.Price,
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
    if after > before then
        feed(src, ('Nível %d!'):format(after), 'level')
        if Ruin.BagCap(after) > Ruin.BagCap(before) then feed(src, ('A mochila passou a levar %d kg.'):format(math.floor(Ruin.BagCap(after))), 'level') end
    end
end

local function shopList()
    local out = {}
    for _, it in ipairs(R.Items) do
        if it.price > 0 then
            out[#out + 1] = { id = it.id, label = it.label, kind = it.kind, price = it.price * (it.pack or 1), pack = it.pack or 1,
                level = it.level, weight = it.weight * (it.pack or 1), icon = it.icon, vclass = it.vclass, shop = it.shop }
        end
    end
    return out
end
local SHOP = shopList()

-- ------------------------------------------------------------------ contentores no chão (mochilas, caixas do céu, corpos)

local function containerPayload(c)
    return { id = c.id, kind = c.kind, label = c.label, items = list(c.items) }
end

local function broadcastContainers()
    local out = {}
    for _, c in pairs(containers) do
        if not c.hidden then out[#out + 1] = { id = c.id, kind = c.kind, x = c.x, y = c.y, z = c.z, label = c.label } end
    end
    for src in pairs(players) do TriggerClientEvent('pvp:ruin:containers', src, out) end
end

local function addContainer(kind, x, y, z, items, seconds, label)
    if not next(items) then return nil end
    nextContainer = nextContainer + 1
    containers[nextContainer] = { id = nextContainer, kind = kind, x = x, y = y, z = z, items = items, expires = os.time() + seconds, label = label }
    broadcastContainers()
    return containers[nextContainer]
end

local function corpseEntity(c)
    if not c.netId then return nil end
    local ent = NetworkGetEntityFromNetworkId(c.netId)
    if ent and ent ~= 0 and DoesEntityExist(ent) then return ent end
    return nil
end

local function nearContainer(src, id, range)
    local c = containers[math.tointeger(tonumber(id)) or -1]
    if not c then return nil end
    local cx, cy = c.x, c.y
    local ent = corpseEntity(c)
    if ent then local p = GetEntityCoords(ent); cx, cy = p.x, p.y end
    local pos = GetEntityCoords(GetPlayerPed(src))
    local dx, dy = pos.x - cx, pos.y - cy
    if dx * dx + dy * dy > (range or 4.0) ^ 2 then return nil end
    return c
end

local function removeContainer(c)
    containers[c.id] = nil
    local ent = corpseEntity(c)
    if ent then Entity(ent).state:set('ruinSearched', true, true) end
    if not c.hidden then broadcastContainers() end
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

-- ------------------------------------------------------------------ grupo (os colegas aparecem no mapa)

local function crewOf(src)
    local party = Party.Get(src)
    local out = {}
    if party then
        for _, m in ipairs(party.members) do
            if m ~= src and players[m] then out[#out + 1] = { id = m, name = players[m].name } end
        end
    end
    return out
end

local function pushCrew(src)
    local st = players[src]
    if not st then return end
    local crew = crewOf(src)
    local sig = {}
    for _, m in ipairs(crew) do sig[#sig + 1] = tostring(m.id) end
    sig = table.concat(sig, ',')
    if sig == st.crewSig then return end
    st.crewSig = sig
    TriggerClientEvent('pvp:ruin:crew', src, crew)
end

local function pushCrewAround(src)
    local party = Party.Get(src)
    if party then for _, m in ipairs(party.members) do pushCrew(m) end end
end

-- ------------------------------------------------------------------ NPCs (posições mudadas pela staff)

do
    local text = LoadResourceFile(GetCurrentResourceName(), NPC_FILE)
    local ok, t = pcall(json.decode, text or '{}')
    npcPos = (ok and type(t) == 'table') and t or {}
end

-- ------------------------------------------------------------------ entrar / sair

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
    if not ready then return fail('A Ruína ainda está a arrancar. Tenta daqui a uns segundos.') end
    if players[src] then return fail('Já estás na Ruína.') end
    if p.status ~= PVP.Status.Available then return fail(T.Busy) end
    if not Utils.Throttle(src, 'ruin:enter', 3000) then return fail(T.TooFast) end

    local st = load(p.identifier)
    if players[src] or not PVP.Players[src] then return fail(T.ServerError) end -- saiu ou entrou duas vezes durante a leitura
    st.identifier, st.name = p.identifier, p.name
    local b = Ruin.BaseById(st.base) or R.Bases[1]
    st.base, st.zone, st.zoneId, st.zoneLabel = b.id, 'safe', b.id, b.label
    st.rewards = {}
    st.dirty = st.pending > 0 or st.first == true
    players[src] = st
    p.status = PVP.Status.InMatch -- não entra em filas nem recebe convites enquanto está na Ruína

    SetPlayerRoutingBucket(src, R.Bucket)
    print(('[pvp] ruína: %s entrou (%s)'):format(p.name, b.label))
    CreateThread(function()
        Wait(1500) -- o client já está no sítio
        if players[src] ~= st then return end
        syncWeapons(src, st)
        push(src, st)
        broadcastContainers()
        pushCrewAround(src)
        if st.first then feed(src, 'Bem-vindo à Ruína. Tens 500 $, um taco e ligaduras.', 'level') end
        if st.pending > 0 then feed(src, ('Mercado: venderam-se coisas tuas enquanto estavas fora  ·  +%d $'):format(st.pending), 'loot') end
    end)
    return { ok = true, spawn = spawnPos(b), shop = SHOP, state = payload(st), npcs = npcPos, hot = hotPayload() }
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
    pushCrewAround(src)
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
    -- Sair do jogo a meio de um combate fora das bases conta como morrer: a mochila fica no chão.
    if st.zone ~= 'safe' and not st.dead and (st.combatUntil or 0) > now() then
        if next(st.bag) then
            local pos = GetEntityCoords(GetPlayerPed(src))
            addContainer('bag', pos.x, pos.y, pos.z, st.bag, R.DropSeconds, st.name)
            st.bag = {}
        end
        st.deaths = st.deaths + 1
    end
    storeVehicle(st, true)
    save(st)
    players[src] = nil
    pushCrewAround(src)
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
    if c then res.container = containerPayload(c) end
    return res
end)

-- Mover entre mochila, contentor protegido e cofre (o cofre só numa base e fora de combate).
lib.callback.register('pvp:ruin:move', function(src, data)
    local st, err = guard(src, 'move', 150)
    if not st then return err end
    if st.dead then return fail('Estás morto.') end
    data = type(data) == 'table' and data or {}
    local from, to, id = data.from, data.to, data.item
    if not capOf(st, from) or not capOf(st, to) or from == to or not ITEMS[id] then return fail(T.ServerError) end
    if from == 'stash' or to == 'stash' then
        if st.zone ~= 'safe' then return fail('O cofre só se abre numa base.') end
        if (st.combatUntil or 0) > now() then return fail('Estás em combate.') end
    end
    local n = math.min(count(data), st[from][id] or 0)
    if n <= 0 then return fail('Não tens esse item.') end
    if not fits(st[to], capOf(st, to), id, n) then
        -- Move o que couber.
        local free = capOf(st, to) - Ruin.Weight(st[to])
        n = ITEMS[id].weight > 0 and math.min(n, math.floor(free / ITEMS[id].weight + 1e-6)) or n
        if n <= 0 then return fail('Não há espaço.') end
    end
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
    if st.zone ~= 'safe' or st.dead then return fail('As lojas só funcionam numa base.') end
    local it = ITEMS[type(data) == 'table' and data.item]
    if not it or it.price <= 0 then return fail(T.ServerError) end
    if Ruin.LevelOf(st.xp) < it.level then return fail(('Precisas do nível %d.'):format(it.level)) end
    local qty = it.pack or 1
    local price = it.price * qty
    if st.money < price then return fail('Não tens dinheiro suficiente.') end
    local into = fits(st.bag, capOf(st, 'bag'), it.id, qty) and 'bag' or (fits(st.stash, R.StashCapacity, it.id, qty) and 'stash' or nil)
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
    if not it or not capOf(st, from) or it.sell <= 0 then return fail('Isto não se vende.') end
    local n = math.min(count(data), st[from][it.id] or 0)
    if n <= 0 then return fail('Não tens esse item.') end
    take(st[from], it.id, n)
    st.money = st.money + it.sell * n
    st.dirty = true
    syncWeapons(src, st)
    push(src, st)
    return { ok = true, message = ('+%d $'):format(it.sell * n), state = payload(st) }
end)

-- Consumíveis e veículos. A vida aplica-se no client depois desta resposta (o servidor não muda a vida de um jogador).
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
        local dist = it.vclass == 'heli' and 7.0 or 3.0
        local x, y = pos.x - math.sin(rad) * dist, pos.y + math.cos(rad) * dist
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
    if #(GetEntityCoords(GetPlayerPed(src)) - GetEntityCoords(st.vehicle)) > 10.0 and st.zone ~= 'safe' then return fail('Aproxima-te do teu veículo.') end
    storeVehicle(st, true)
    push(src, st)
    return { ok = true, message = 'Veículo guardado na mochila.', state = payload(st) }
end)

-- Largar no chão (fica um saco que qualquer um pode apanhar).
lib.callback.register('pvp:ruin:drop', function(src, data)
    local st, err = guard(src, 'drop', 1000)
    if not st then return err end
    if st.dead then return fail('Estás morto.') end
    data = type(data) == 'table' and data or {}
    local from, it = data.from, ITEMS[data.item]
    if (from ~= 'bag' and from ~= 'pocket') or not it then return fail(T.ServerError) end
    local n = math.min(count(data), st[from][it.id] or 0)
    if n <= 0 then return fail('Não tens esse item.') end
    local ped = GetPlayerPed(src)
    if GetVehiclePedIsIn(ped, false) ~= 0 then return fail('Sai do veículo primeiro.') end
    take(st[from], it.id, n)
    local pos = GetEntityCoords(ped)
    addContainer('bag', pos.x, pos.y, pos.z - 0.9, { [it.id] = n }, R.DropSeconds, st.name)
    st.dirty = true
    syncWeapons(src, st)
    push(src, st)
    return { ok = true, message = ('Largaste %s ×%d.'):format(it.label, n), state = payload(st) }
end)

-- Atalhos 1–5 (só guardam o item; usar é no client: arma na mão, recarregar, curar, tirar o veículo).
lib.callback.register('pvp:ruin:shortcut', function(src, data)
    local st, err = guard(src, 'shortcut', 120)
    if not st then return err end
    data = type(data) == 'table' and data or {}
    local slot = math.tointeger(tonumber(data.slot))
    if not slot or slot < 1 or slot > R.Shortcuts then return fail(T.ServerError) end
    local fromSlot = math.tointeger(tonumber(data.fromSlot))
    if fromSlot and fromSlot >= 1 and fromSlot <= R.Shortcuts then
        st.shortcuts[slot], st.shortcuts[fromSlot] = st.shortcuts[fromSlot], st.shortcuts[slot]
    else
        local id = type(data.item) == 'string' and data.item or ''
        if id ~= '' and not ITEMS[id] then return fail(T.ServerError) end
        if id ~= '' then for i = 1, R.Shortcuts do if st.shortcuts[i] == id then st.shortcuts[i] = '' end end end
        st.shortcuts[slot] = id
    end
    st.dirty = true
    push(src, st)
    return { ok = true, state = payload(st) }
end)

-- Tirar de uma mochila no chão, de uma caixa do céu ou de um corpo (um item ou tudo o que couber).
lib.callback.register('pvp:ruin:loot', function(src, data)
    local st, err = guard(src, 'loot', 150)
    if not st then return err end
    if st.dead then return fail('Estás morto.') end
    data = type(data) == 'table' and data or {}
    local c = nearContainer(src, data.container)
    if not c then return fail('Estás longe demais.') end
    local ids = {}
    if data.item then ids[1] = data.item else for id in pairs(c.items) do ids[#ids + 1] = id end end
    local cap = capOf(st, 'bag')
    local took, full = 0, false
    for _, id in ipairs(ids) do
        local have = c.items[id] or 0
        local it = ITEMS[id]
        if it and have > 0 then
            local want = data.item and math.min(have, count(data) == 1 and data.count == nil and have or count(data)) or have
            local free = cap - Ruin.Weight(st.bag)
            local n = math.min(want, it.weight > 0 and math.floor(free / it.weight + 1e-6) or want)
            if n < want then full = true end
            if n > 0 then
                take(c.items, id, n)
                add(st.bag, id, n)
                took = took + n
            end
        end
    end
    if not next(c.items) then removeContainer(c) elseif not c.hidden then broadcastContainers() end
    if took > 0 then st.dirty = true; syncWeapons(src, st); push(src, st) end
    local res = { ok = took > 0, error = took == 0 and 'Não há espaço na mochila.' or nil, message = full and 'Mochila cheia.' or nil, state = payload(st) }
    if containers[c.id] then res.container = containerPayload(c) end
    return res
end)

-- Vasculhar um zombie morto (E). O corpo tem um contentor escondido criado quando o servidor pagou a morte.
lib.callback.register('pvp:ruin:search', function(src, data)
    local st, err = guard(src, 'search', 400)
    if not st then return err end
    if st.dead then return fail('Estás morto.') end
    local netId = math.tointeger(tonumber(type(data) == 'table' and data.netId))
    local ent = netId and NetworkGetEntityFromNetworkId(netId)
    if not ent or ent == 0 or not DoesEntityExist(ent) then return fail('O corpo já não está aqui.') end
    local cid = Entity(ent).state.ruinLoot
    local c = cid and containers[cid]
    if not c or c.kind ~= 'corpse' then return fail('Já foi vasculhado.') end
    if #(GetEntityCoords(GetPlayerPed(src)) - GetEntityCoords(ent)) > 3.5 then return fail('Estás longe demais.') end
    if not next(c.items) then
        removeContainer(c)
        return { ok = true, empty = true, message = 'Não encontraste nada.' }
    end
    return { ok = true, container = containerPayload(c), state = payload(st) }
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

-- ------------------------------------------------------------------ NPCs: médico e viagens

lib.callback.register('pvp:ruin:heal', function(src)
    local st, err = guard(src, 'heal', 1500)
    if not st then return err end
    if st.dead then return fail('Estás morto.') end
    if st.zone ~= 'safe' then return fail('O médico está nas bases.') end
    local ped = GetPlayerPed(src)
    local maxHp = GetEntityMaxHealth and GetEntityMaxHealth(ped) or 200
    if GetEntityHealth(ped) >= maxHp then return fail('Não estás ferido.') end
    if st.money < R.Medic.Price then return fail('Não tens dinheiro suficiente.') end
    st.money = st.money - R.Medic.Price
    st.dirty = true
    push(src, st)
    return { ok = true, healFull = true, message = ('Tratado  ·  -%d $'):format(R.Medic.Price), state = payload(st) }
end)

lib.callback.register('pvp:ruin:travel', function(src, data)
    local st, err = guard(src, 'travel', 1500)
    if not st then return err end
    if st.dead then return fail('Estás morto.') end
    if st.zone ~= 'safe' then return fail('Só se viaja a partir de uma base.') end
    if (st.combatUntil or 0) > now() then return fail('Estás em combate.') end
    local b = Ruin.BaseById(type(data) == 'table' and data.base)
    if not b then return fail(T.ServerError) end
    if b.id == st.base then return fail('Já estás nesta base.') end
    if os.time() < (st.travelAt or 0) then return fail('Espera um pouco antes de voltar a viajar.') end
    if st.money < R.Travel.Price then return fail('Não tens dinheiro suficiente.') end
    st.money = st.money - R.Travel.Price
    st.travelAt = os.time() + R.Travel.Cooldown
    storeVehicle(st, true)
    st.base = b.id
    st.dirty = true
    push(src, st)
    return { ok = true, spawn = spawnPos(b), message = ('Viagem para %s  ·  -%d $'):format(b.label, R.Travel.Price) }
end)

-- ------------------------------------------------------------------ mercado entre jogadores (usa o cofre)

local function marketList(st)
    local out = {}
    for _, o in pairs(market) do
        local it = ITEMS[o.item]
        out[#out + 1] = { id = o.id, item = o.item, label = it.label, kind = it.kind, icon = it.icon, vclass = it.vclass, weight = it.weight,
            qty = o.qty, price = o.price, seller = o.sellerName or 'Sobrevivente', mine = o.seller == st.identifier }
    end
    table.sort(out, function(a, b)
        if a.label ~= b.label then return a.label < b.label end
        if a.price ~= b.price then return a.price < b.price end
        return a.id < b.id
    end)
    while #out > 300 do out[#out] = nil end
    return out
end

lib.callback.register('pvp:ruin:market', function(src)
    local st, err = guard(src, 'market', 400)
    if not st then return err end
    return { ok = true, offers = marketList(st), fee = R.Market.Fee, maxOffers = R.Market.MaxOffers, maxPrice = R.Market.MaxPrice }
end)

lib.callback.register('pvp:ruin:market:sell', function(src, data)
    local st, err = guard(src, 'msell', 1000)
    if not st then return err end
    if st.dead then return fail('Estás morto.') end
    data = type(data) == 'table' and data or {}
    local it = ITEMS[data.item]
    local price = math.tointeger(tonumber(data.price))
    if not it then return fail(T.ServerError) end
    if not price or price < 1 or price > R.Market.MaxPrice then return fail(('O preço por unidade tem de ser entre 1 e %d $.'):format(R.Market.MaxPrice)) end
    local n = math.min(count(data), st.stash[it.id] or 0)
    if n <= 0 then return fail('Para vender no mercado o item tem de estar no cofre.') end
    if price * n > 2000000000 then return fail('Valor total demasiado alto.') end
    local mine = 0
    for _, o in pairs(market) do if o.seller == st.identifier then mine = mine + 1 end end
    if mine >= R.Market.MaxOffers then return fail(('Só podes ter %d ofertas ao mesmo tempo.'):format(R.Market.MaxOffers)) end
    take(st.stash, it.id, n)
    st.dirty = true
    local id = MySQL.insert.await('INSERT INTO pvp_ruin_market (seller, seller_name, item, qty, price) VALUES (?, ?, ?, ?, ?)',
        { st.identifier, st.name, it.id, n, price })
    if not id then
        add(st.stash, it.id, n)
        return fail(T.ServerError)
    end
    market[id] = { id = id, seller = st.identifier, sellerName = st.name, item = it.id, qty = n, price = price }
    if players[src] == st then push(src, st) end
    return { ok = true, message = 'Oferta publicada no mercado.', offers = marketList(st), state = payload(st) }
end)

lib.callback.register('pvp:ruin:market:buy', function(src, data)
    local st, err = guard(src, 'mbuy', 600)
    if not st then return err end
    if st.dead then return fail('Estás morto.') end
    data = type(data) == 'table' and data or {}
    local o = market[math.tointeger(tonumber(data.id)) or -1]
    if not o then return fail('Essa oferta já não existe.') end
    if o.seller == st.identifier then return fail('Essa oferta é tua.') end
    local n = math.min(count(data), o.qty)
    local total = o.price * n
    if st.money < total then return fail('Não tens dinheiro suficiente.') end
    if not fits(st.stash, R.StashCapacity, o.item, n) then return fail('Não há espaço no cofre.') end
    st.money = st.money - total
    add(st.stash, o.item, n)
    st.dirty = true
    o.qty = o.qty - n
    if o.qty <= 0 then
        market[o.id] = nil
        MySQL.update('DELETE FROM pvp_ruin_market WHERE id = ?', { o.id })
    else
        MySQL.update('UPDATE pvp_ruin_market SET qty = ? WHERE id = ?', { o.qty, o.id })
    end
    local payout = total - math.floor(total * R.Market.Fee)
    local label = ITEMS[o.item].label
    local sellerSrc
    for s, other in pairs(players) do if other.identifier == o.seller then sellerSrc = s end end
    if sellerSrc then
        local ss = players[sellerSrc]
        ss.money = ss.money + payout
        ss.dirty = true
        feed(sellerSrc, ('Mercado: vendeste %s ×%d  ·  +%d $'):format(label, n, payout), 'loot')
        push(sellerSrc, ss)
    else
        MySQL.update('UPDATE pvp_ruin SET market_pending = market_pending + ? WHERE identifier = ?', { payout, o.seller })
    end
    push(src, st)
    return { ok = true, message = ('Compraste %s ×%d. Está no cofre.'):format(label, n), offers = marketList(st), state = payload(st) }
end)

lib.callback.register('pvp:ruin:market:cancel', function(src, data)
    local st, err = guard(src, 'mcancel', 600)
    if not st then return err end
    local o = market[math.tointeger(tonumber(type(data) == 'table' and data.id)) or -1]
    if not o or o.seller ~= st.identifier then return fail('Essa oferta já não existe.') end
    market[o.id] = nil
    MySQL.update('DELETE FROM pvp_ruin_market WHERE id = ?', { o.id })
    add(st.stash, o.item, o.qty)
    st.dirty = true
    push(src, st)
    return { ok = true, message = 'Oferta retirada: voltou para o cofre.', offers = marketList(st), state = payload(st) }
end)

-- ------------------------------------------------------------------ classificação

local topCache, topAt = nil, 0
lib.callback.register('pvp:ruin:top', function(src)
    local st, err = guard(src, 'top', 800)
    if not st then return err end
    if not topCache or os.time() - topAt > 30 then
        local rows = MySQL.query.await('SELECT identifier, `name`, xp, kills, deaths, zkills, hot_kills FROM pvp_ruin ORDER BY xp DESC LIMIT 30') or {}
        topCache = {}
        for i, r in ipairs(rows) do
            topCache[i] = { rank = i, id = r.identifier, name = r.name or 'Sobrevivente', level = Ruin.LevelOf(r.xp), xp = r.xp,
                kills = r.kills, deaths = r.deaths, zkills = r.zkills, hotKills = tonumber(r.hot_kills) or 0 }
        end
        topAt = os.time()
    end
    local out = {}
    for i, e in ipairs(topCache) do
        out[i] = { rank = e.rank, name = e.name, level = e.level, xp = e.xp, kills = e.kills, deaths = e.deaths, zkills = e.zkills,
            hotKills = e.hotKills, me = e.id == st.identifier }
    end
    return { ok = true, players = out }
end)

-- ------------------------------------------------------------------ zombies

local VEHICLE_CAUSES = { [GetHashKey('WEAPON_RUN_OVER_BY_CAR')] = true, [GetHashKey('WEAPON_RAMMED_BY_CAR')] = true }

RegisterNetEvent('pvp:ruin:zkill', function(netId)
    local src = source
    local st = players[src]
    if not st or st.dead or not Utils.Throttle(src, 'ruin:z', 150) then return end
    netId = math.tointeger(tonumber(netId)) or 0
    local ent = NetworkGetEntityFromNetworkId(netId)
    if not ent or ent == 0 or not DoesEntityExist(ent) or GetEntityType(ent) ~= 1 then return end
    local bag = Entity(ent).state
    if not bag.ruinZ or bag.ruinPaid then return end
    if GetEntityHealth(ent) > 100 then return end -- vivo (os peds morrem aos 100)
    local ped = GetPlayerPed(src)
    local killer = GetPedSourceOfDeath(ent)
    if killer ~= 0 and killer ~= ped then return end
    if #(GetEntityCoords(ped) - GetEntityCoords(ent)) > 120.0 then return end
    bag:set('ruinPaid', true, true)
    if VEHICLE_CAUSES[GetPedCauseOfDeath(ent)] or GetVehiclePedIsIn(ped, false) ~= 0 then -- atropelar não conta
        bag:set('ruinSearched', true, true)
        return
    end

    local t = os.time()
    local recent = {}
    for _, at in ipairs(st.rewards) do if t - at < 60 then recent[#recent + 1] = at end end
    st.rewards = recent
    if #recent >= R.Zombies.MaxRewardsPerMinute then bag:set('ruinSearched', true, true) return end
    recent[#recent + 1] = t

    local isHot = st.zone == 'hot'
    local ztype = Ruin.ZombieTypes[bag.ruinZ] or Ruin.ZombieTypes.normal
    local mult = (isHot and R.HotMultiplier or 1) * (ztype and ztype.reward or 1)
    local money = math.floor(math.random(R.Zombies.Money[1], R.Zombies.Money[2]) * mult + 0.5)
    local xp = math.floor(R.Zombies.Xp * mult + 0.5)
    st.money = st.money + money
    st.zkills = st.zkills + 1
    gainXp(src, st, xp)

    -- O saque fica no corpo: vasculha-se com E (qualquer jogador).
    local items = {}
    local chance = R.Zombies.LootChance * (isHot and 1.25 or 1) * (ztype and ztype.id == 'brute' and 1.6 or 1)
    if math.random() < math.min(1.0, chance) then roll(isHot and 'hot' or 'zombie', items) end
    local pos = GetEntityCoords(ent)
    nextContainer = nextContainer + 1
    containers[nextContainer] = { id = nextContainer, kind = 'corpse', hidden = true, x = pos.x, y = pos.y, z = pos.z, items = items,
        expires = os.time() + R.Zombies.CorpseSeconds + 15, label = 'Zombie', netId = netId }
    bag:set('ruinLoot', nextContainer, true)

    st.dirty = true
    feed(src, ('+%d $  ·  +%d XP'):format(money, xp), 'loot')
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
    for src, s in pairs({ [sender] = st, [target] = vt }) do
        if (s.combatUntil or 0) <= t then
            feed(src, 'Em combate: se saíres do jogo agora morres e a mochila fica no chão.', 'death')
        end
        s.combatUntil = t + R.CombatSeconds * 1000
        if (s.combatPushed or 0) + 2000 < t then -- o HUD mostra a contagem (no máximo de 2 em 2 s)
            s.combatPushed = t
            TriggerClientEvent('pvp:ruin:combat', src, R.CombatSeconds)
        end
    end
    st.lastVictim, vt.lastAttacker, vt.lastAttackerAt = target, sender, t
end)

-- ------------------------------------------------------------------ mortes

local function respawn(src, st)
    SetTimeout(R.RespawnSeconds * 1000, function()
        if players[src] ~= st then return end
        local b = nearestBase(st.deathPos or vector3(R.Bases[1].x, R.Bases[1].y, 0.0))
        st.base, st.zone, st.zoneId, st.zoneLabel = b.id, 'safe', b.id, b.label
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
        if ks.zone == 'hot' or st.zone == 'hot' then ks.hotKills = ks.hotKills + 1 end
        ks.money = ks.money + R.KillMoney
        gainXp(killer, ks, R.KillXp)
        ks.dirty = true
        feed(killer, ('Abateste %s  ·  +%d $'):format(st.name, R.KillMoney), 'kill')
        push(killer, ks)
    end
    -- Ecrã de morte: quem matou e com quanta vida/colete ficou.
    local info = false
    if ks then
        local kp = GetPlayerPed(killer)
        local maxHp = GetEntityMaxHealth and GetEntityMaxHealth(kp) or 200
        info = { name = ks.name, hp = math.max(0, math.min(100, math.floor((GetEntityHealth(kp) - 100) * 100 / math.max(1, maxHp - 100) + 0.5))), armour = GetPedArmour(kp) }
    end
    TriggerClientEvent('pvp:ruin:killed', src, info)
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
        local hotId = activeHot().id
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
                    local zone, def = Ruin.ZoneAt(pos.x, pos.y, hotId)
                    local zoneId = def and def.id or nil
                    if zone ~= st.zone or zoneId ~= st.zoneId then
                        local leavingSafe = st.zone == 'safe' and zone ~= 'safe'
                        if leavingSafe then st.protectedUntil = t + R.ProtectSeconds * 1000 end
                        if zone == 'safe' then st.base = def.id end
                        st.zone, st.zoneId, st.zoneLabel = zone, zoneId, def and def.label or nil
                        TriggerClientEvent('pvp:ruin:zone', src, { zone = zone, label = st.zoneLabel, base = zone == 'safe' and zoneId or nil, protect = leavingSafe and R.ProtectSeconds or 0 })
                        push(src, st)
                    end
                end
            end
            -- Veículo que desapareceu (apagado pelo jogo): perde-se.
            if st.vehicle and not DoesEntityExist(st.vehicle) then
                vehicles[st.vehicle] = nil
                st.vehicle, st.vehicleItem = nil, nil
                feed(src, 'O teu veículo foi destruído.', 'death')
                push(src, st)
            end
        end
    end
end)

-- Gravação, contentores que expiram, grupo, zona quente rotativa e caixas do céu.
CreateThread(function()
    local nextDrop = os.time() + R.Airdrop.FirstAfter
    while true do
        Wait(5000)
        for src, st in pairs(players) do
            if st.dirty then save(st) end
            pushCrew(src)
        end

        local t, changed = os.time(), false
        for id, c in pairs(containers) do
            if c.expires <= t then
                containers[id] = nil
                if not c.hidden then changed = true end
            end
        end
        if changed then broadcastContainers() end

        if t >= hot.endsAt then
            if #R.Hot > 1 then
                local nxt = math.random(#R.Hot - 1)
                if nxt >= hot.index then nxt = nxt + 1 end
                hot.index = nxt
            end
            hot.endsAt = t + R.HotRotate
            local hp = hotPayload()
            for src in pairs(players) do
                TriggerClientEvent('pvp:ruin:hot', src, hp)
                TriggerClientEvent('pvp:ruin:event', src, { text = ('Nova zona quente: %s'):format(hp.label) })
            end
            print(('[pvp] ruína: zona quente agora é %s'):format(hp.label))
        end

        if next(players) and t >= nextDrop then
            nextDrop = t + R.Airdrop.Interval
            local h = activeHot()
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

-- /ruina (staff, para testar): dinheiro|xp <valor> | caixa | zona | npc <papel> [reset]
RegisterCommand('ruina', function(src, args)
    local st = players[src]
    if src == 0 or not st or not Admin.IsMod(src) then return end
    local v = math.tointeger(tonumber(args[2]))
    if args[1] == 'dinheiro' and v then st.money = math.max(0, v)
    elseif args[1] == 'xp' and v then st.xp = math.max(0, v)
    elseif args[1] == 'caixa' then
        local pos = GetEntityCoords(GetPlayerPed(src))
        addContainer('airdrop', pos.x + 4.0, pos.y, nil, roll('airdrop', {}), R.Airdrop.Lifetime, 'Teste')
    elseif args[1] == 'zona' then
        hot.endsAt = 0 -- muda no próximo ciclo (até 5 s)
        return feed(src, 'A zona quente vai mudar daqui a uns segundos.', 'info')
    elseif args[1] == 'npc' and Ruin.Npcs[args[2] or ''] then
        if st.zone ~= 'safe' or not st.base then return feed(src, 'Tens de estar numa base.', 'info') end
        local role = args[2]
        npcPos[st.base] = npcPos[st.base] or {}
        if args[3] == 'reset' then
            npcPos[st.base][role] = nil
        else
            local ped = GetPlayerPed(src)
            local pos = GetEntityCoords(ped)
            local function r2(n) return math.floor(n * 100 + 0.5) / 100 end
            npcPos[st.base][role] = { x = r2(pos.x), y = r2(pos.y), z = r2(pos.z - 1.0), h = r2(GetEntityHeading(ped)) }
        end
        SaveResourceFile(GetCurrentResourceName(), NPC_FILE, json.encode(npcPos, { indent = true }), -1)
        for other in pairs(players) do TriggerClientEvent('pvp:ruin:npcs', other, npcPos) end
        return feed(src, ('NPC %s %s (%s).'):format(Ruin.Npcs[role].label, args[3] == 'reset' and 'voltou ao sítio de origem' or 'mudado para aqui', st.base), 'info')
    else
        local roles = {}
        for _, n in ipairs(R.Npcs) do roles[#roles + 1] = n.role end
        return feed(src, 'uso: /ruina dinheiro|xp <valor> | caixa | zona | npc <' .. table.concat(roles, '|') .. '> [reset]', 'info')
    end
    st.dirty = true
    push(src, st)
end, false)
