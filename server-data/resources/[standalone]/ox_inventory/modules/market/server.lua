if not lib then return end

-- Marketplace (servidor): anúncios, compras e ganhos. O cliente só pede; aqui valida-se tudo
-- (sessão junto a um ponto, o item está mesmo no slot, saldo, espaço, compra atómica contra duplicados).
local cfg = lib.load('data.market')

if not cfg or cfg.enabled == false then return end

local Inventory = require 'modules.inventory.server'
local Items = require 'modules.items.server'

local ESX = setmetatable({}, {
    __index = function(_, index)
        return exports.es_extended:getSharedObject()[index]
    end
})

local SESSION_RANGE = 8.0
local MAX_INT = 2000000000

local sessions = {} ---@type table<number, { coords: vector3 }>
local busy = {} ---@type table<number, boolean>

CreateThread(function()
    MySQL.ready(function()
        local ok, err = pcall(MySQL.query.await, [[CREATE TABLE IF NOT EXISTS `ox_market_listings` (
            `id` INT UNSIGNED NOT NULL AUTO_INCREMENT,
            `seller` VARCHAR(60) NOT NULL,
            `seller_name` VARCHAR(60) NOT NULL DEFAULT '',
            `item` VARCHAR(60) NOT NULL,
            `count` INT NOT NULL,
            `metadata` LONGTEXT NULL,
            `price` INT NOT NULL,
            `status` VARCHAR(10) NOT NULL DEFAULT 'active',
            `created` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
            `expires` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
            PRIMARY KEY (`id`),
            KEY `status` (`status`, `id`),
            KEY `seller` (`seller`, `status`)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci]])

        if not ok then return lib.print.error(('[marketplace] não foi possível criar ox_market_listings: %s'):format(err)) end

        ok, err = pcall(MySQL.query.await, [[CREATE TABLE IF NOT EXISTS `ox_market_earnings` (
            `owner` VARCHAR(60) NOT NULL,
            `amount` BIGINT NOT NULL DEFAULT 0,
            PRIMARY KEY (`owner`)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci]])

        if not ok then lib.print.error(('[marketplace] não foi possível criar ox_market_earnings: %s'):format(err)) end
    end)
end)

---------------------------------------------------------------------------------------------------------------
-- Estado

---@param row table
---@param own string
local function toListing(row, own)
    local item = Items(row.item)
    local metadata = row.metadata and json.decode(row.metadata) or {}
    local info

    if item and item.weapon then
        local parts = {}

        if metadata.durability then parts[#parts + 1] = ('%d%%'):format(math.floor(metadata.durability + 0.5)) end
        if metadata.ammo then parts[#parts + 1] = ('%s balas'):format(metadata.ammo) end

        info = #parts > 0 and table.concat(parts, ' · ') or nil
    elseif metadata.durability and metadata.durability > 100 then
        info = nil
    elseif metadata.durability then
        info = ('%d%%'):format(math.floor(metadata.durability + 0.5))
    end

    return {
        id = row.id,
        name = row.item,
        label = metadata.label or (item and item.label) or row.item,
        count = row.count,
        price = row.price,
        seller = row.seller_name,
        mine = row.seller == own,
        weapon = item and item.weapon and true or false,
        stack = item and not item.weapon and item.stack ~= false or false,
        expired = row.status == 'active' and row.expired == 1,
        info = info,
    }
end

---@param player table
local function buildState(player)
    local id = player.identifier

    local rows = MySQL.query.await([[SELECT `id`, `seller`, `seller_name`, `item`, `count`, `metadata`, `price`, `status`, (`expires` < NOW()) AS `expired`
        FROM `ox_market_listings` WHERE `status` = 'active' AND (`expires` >= NOW() OR `seller` = ?) ORDER BY `id` DESC LIMIT ?]],
        { id, (tonumber(cfg.maxShown) or 150) + 50 }) or {}

    local listings, mine = {}, {}

    for i = 1, #rows do
        local l = toListing(rows[i], id)

        if l.mine then
            mine[#mine + 1] = l
        elseif not l.expired and #listings < (tonumber(cfg.maxShown) or 150) then
            listings[#listings + 1] = l
        end
    end

    local earnings = MySQL.scalar.await('SELECT `amount` FROM `ox_market_earnings` WHERE `owner` = ?', { id }) or 0

    return {
        listings = listings,
        mine = mine,
        earnings = earnings,
        bank = player.getAccount('bank').money,
        currency = cfg.currency or '€',
        fee = cfg.fee or 0,
        maxListings = cfg.maxListings or 10,
        maxPrice = cfg.maxPrice or 5000000,
        serverId = player.source,
    }
end

---------------------------------------------------------------------------------------------------------------
-- Sessão

local function near(source, coords, range)
    local ped = GetPlayerPed(source)

    return ped ~= 0 and #(GetEntityCoords(ped) - coords) <= range
end

local function activePlayer(source)
    local session = sessions[source]

    if not session then return end

    local player = server.GetPlayerFromId(source)

    if not player or not near(source, session.coords, SESSION_RANGE) then
        sessions[source] = nil

        return
    end

    return player
end

lib.callback.register('ox_inventory:market:open', function(source, index)
    local player = server.GetPlayerFromId(source)
    local point = player and cfg.points and cfg.points[tonumber(index)]

    if not point then return end

    local coords = vec3(point.coords.x, point.coords.y, point.coords.z)

    if not near(source, coords, (tonumber(cfg.useDistance) or 2.0) + 4.0) then return nil, 'market_too_far' end

    sessions[source] = { coords = coords }

    return buildState(player)
end)

lib.callback.register('ox_inventory:market:refresh', function(source)
    local player = activePlayer(source)

    if not player then return nil, 'market_too_far' end

    return buildState(player)
end)

RegisterNetEvent('ox_inventory:marketClosed', function()
    sessions[source] = nil
end)

AddEventHandler('playerDropped', function()
    sessions[source] = nil
    busy[source] = nil
end)

---------------------------------------------------------------------------------------------------------------
-- Operações

---@param value any
---@param max integer
local function parseInt(value, max)
    local n = tonumber(value)

    if not n or n ~= n or n < 1 or n > max then return end

    return math.floor(n)
end

---@return boolean ok, string key
local function sell(player, slotId, countRaw, priceRaw)
    local source = player.source
    local slot = parseInt(slotId, 500)
    local count = parseInt(countRaw, MAX_INT)
    local price = parseInt(priceRaw, MAX_INT)

    if not slot or not count then return false, 'market_invalid' end

    -- `price` é por unidade (nas armas e itens sem stack, é o preço do item)
    if not price or price < (tonumber(cfg.minPrice) or 1) or price > (tonumber(cfg.maxPrice) or 5000000) then return false, 'market_invalid_price' end

    local item = Inventory.GetSlot(source, slot)

    if not item or not item.name or item.count < count then return false, 'market_no_item' end

    if cfg.blockedItems and cfg.blockedItems[item.name] then return false, 'market_blocked' end

    local def = Items(item.name)

    if not def then return false, 'market_invalid' end

    -- armas e itens sem stack vão um a um
    if def.weapon or def.stack == false then count = 1 end

    if price * count > MAX_INT then return false, 'market_invalid_price' end

    local active = MySQL.scalar.await('SELECT COUNT(*) FROM `ox_market_listings` WHERE `seller` = ? AND `status` = \'active\'', { player.identifier }) or 0

    if active >= (tonumber(cfg.maxListings) or 10) then return false, 'market_limit' end

    -- a arma equipada é guardada antes de sair do inventário
    if def.weapon then TriggerClientEvent('ox_inventory:disarm', source, true) end

    local metadata = item.metadata and json.encode(item.metadata) or nil

    if not Inventory.RemoveItem(source, item.name, count, item.metadata, slot) then return false, 'market_no_item' end

    MySQL.insert.await([[INSERT INTO `ox_market_listings` (`seller`, `seller_name`, `item`, `count`, `metadata`, `price`, `expires`)
        VALUES (?, ?, ?, ?, ?, ?, (NOW() + INTERVAL ? HOUR))]],
        { player.identifier, player.getName(), item.name, count, metadata, price, tonumber(cfg.duration) or 72 })

    return true, 'market_listed'
end

---@return boolean ok, string key
local function buy(player, idRaw, qtyRaw)
    local source = player.source
    local id = parseInt(idRaw, MAX_INT)

    if not id then return false, 'market_invalid' end

    local row = MySQL.single.await([[SELECT `id`, `seller`, `seller_name`, `item`, `count`, `metadata`, `price`, (`expires` < NOW()) AS `expired`
        FROM `ox_market_listings` WHERE `id` = ? AND `status` = 'active']], { id })

    if not row or row.expired == 1 then return false, 'market_gone' end

    if row.seller == player.identifier then return false, 'market_own' end

    local def = Items(row.item)
    local stackable = def and not def.weapon and def.stack ~= false
    local qty = stackable and parseInt(qtyRaw, MAX_INT) or 1

    if not qty then return false, 'market_invalid' end

    if qty > row.count then return false, 'market_gone' end

    local cost = row.price * qty
    local metadata = row.metadata and json.decode(row.metadata) or nil

    if player.getAccount('bank').money < cost then return false, 'market_no_funds' end

    if not Inventory.CanCarryItem(source, row.item, qty, metadata) then return false, 'market_no_space' end

    -- reserva as unidades: só um pedido consegue tirar estas unidades do anúncio (o status usa o `count` anterior)
    if MySQL.update.await([[UPDATE `ox_market_listings` SET `status` = IF(`count` = ?, 'sold', 'active'), `count` = `count` - ?
        WHERE `id` = ? AND `status` = 'active' AND `count` >= ?]], { qty, qty, id, qty }) ~= 1 then
        return false, 'market_gone'
    end

    player.removeAccountMoney('bank', cost)

    if not Inventory.AddItem(source, row.item, qty, metadata) then
        player.addAccountMoney('bank', cost)
        MySQL.update.await('UPDATE `ox_market_listings` SET `status` = \'active\', `count` = `count` + ? WHERE `id` = ?', { qty, id })

        return false, 'market_no_space'
    end

    local gain = cost - math.floor(cost * (tonumber(cfg.fee) or 0))

    MySQL.update.await([[INSERT INTO `ox_market_earnings` (`owner`, `amount`) VALUES (?, ?)
        ON DUPLICATE KEY UPDATE `amount` = `amount` + VALUES(`amount`)]], { row.seller, gain })

    local seller = ESX.GetPlayerFromIdentifier(row.seller)

    if seller then
        TriggerClientEvent('ox_inventory:marketNotice', seller.source, 'market_sold', gain, row.item)
    end

    return true, 'market_bought'
end

---@return boolean ok, string key
local function cancel(player, idRaw)
    local source = player.source
    local id = parseInt(idRaw, MAX_INT)

    if not id then return false, 'market_invalid' end

    local row = MySQL.single.await([[SELECT `id`, `item`, `count`, `metadata` FROM `ox_market_listings`
        WHERE `id` = ? AND `seller` = ? AND `status` = 'active']], { id, player.identifier })

    if not row then return false, 'market_gone' end

    local metadata = row.metadata and json.decode(row.metadata) or nil

    if not Inventory.CanCarryItem(source, row.item, row.count, metadata) then return false, 'market_no_space' end

    if MySQL.update.await('UPDATE `ox_market_listings` SET `status` = \'cancelled\' WHERE `id` = ? AND `status` = \'active\'', { id }) ~= 1 then
        return false, 'market_gone'
    end

    if not Inventory.AddItem(source, row.item, row.count, metadata) then
        MySQL.update.await('UPDATE `ox_market_listings` SET `status` = \'active\' WHERE `id` = ?', { id })

        return false, 'market_no_space'
    end

    return true, 'market_cancelled'
end

---@return boolean ok, string key
local function collect(player)
    -- zera e lê numa só instrução: dois pedidos seguidos não recolhem duas vezes
    local amount = MySQL.scalar.await('SELECT `amount` FROM `ox_market_earnings` WHERE `owner` = ?', { player.identifier }) or 0

    if amount <= 0 then return false, 'market_no_earnings' end

    if MySQL.update.await('UPDATE `ox_market_earnings` SET `amount` = `amount` - ? WHERE `owner` = ? AND `amount` >= ?', { amount, player.identifier, amount }) ~= 1 then
        return false, 'market_no_earnings'
    end

    player.addAccountMoney('bank', amount)

    return true, 'market_collected'
end

local actions = { sell = sell, buy = buy, cancel = cancel, collect = collect }

lib.callback.register('ox_inventory:market:do', function(source, action, a, b, c)
    if busy[source] then return false, 'market_busy' end

    local fn = type(action) == 'string' and actions[action]

    if not fn then return false, 'market_invalid' end

    local player = activePlayer(source)

    if not player then return false, 'market_too_far' end

    busy[source] = true

    local ok, result, key = pcall(fn, player, a, b, c)

    busy[source] = nil

    if not ok then
        lib.print.error(('[marketplace] erro em %s (%s): %s'):format(action, source, result))

        return false, 'market_invalid'
    end

    -- pcall devolve (true, ok, key)
    if result then
        local bank = player.getAccount('bank')

        TriggerClientEvent('esx:setAccountMoney', source, { name = 'bank', label = bank.label or 'Bank', money = bank.money })
    end

    return result, key, buildState(player)
end)

-- remove anúncios vendidos/cancelados com mais de 30 dias
CreateThread(function()
    MySQL.ready(function()
        pcall(MySQL.update.await, [[DELETE FROM `ox_market_listings` WHERE `status` <> 'active' AND `created` < (NOW() - INTERVAL 30 DAY)]])
    end)
end)
