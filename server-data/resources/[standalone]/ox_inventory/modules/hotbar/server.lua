if not lib then return end

-- Atalhos (teclas 1-5): referências a itens do inventário. O item NÃO sai do inventário; o atalho só guarda
-- o nome do item, o slot onde está (o mesmo item pode estar em vários) e o nº de série, nas armas. Persistido por personagem em `ox_inventory_hotbar`.
local Inventory = require 'modules.inventory.server'
local Items = require 'modules.items.server'

local SLOTS = 5
local cache = {} ---@type table<string, table<number, { name: string, serial?: string, slot?: number }>>
local ready = false

CreateThread(function()
    MySQL.ready(function()
        local ok, err = pcall(MySQL.query.await, [[CREATE TABLE IF NOT EXISTS `ox_inventory_hotbar` (
            `owner` VARCHAR(80) NOT NULL,
            `slot` TINYINT NOT NULL,
            `name` VARCHAR(100) NOT NULL,
            `serial` VARCHAR(100) NULL,
            PRIMARY KEY (`owner`, `slot`)
        ) ENGINE=InnoDB]])

        if ok then
            ok, err = pcall(function()
                local has = MySQL.scalar.await("SELECT COUNT(*) FROM information_schema.columns WHERE table_schema = DATABASE() AND table_name = 'ox_inventory_hotbar' AND column_name = 'item_slot'")

                if (tonumber(has) or 0) == 0 then MySQL.query.await('ALTER TABLE `ox_inventory_hotbar` ADD COLUMN `item_slot` SMALLINT NULL') end
            end)
        end

        if not ok then warn(('não foi possível criar a tabela ox_inventory_hotbar: %s'):format(err)) end

        ready = true
    end)
end)

---@param owner string
local function load(owner)
    if cache[owner] then return cache[owner] end

    while not ready do Wait(100) end

    local rows = MySQL.query.await('SELECT `slot`, `name`, `serial`, `item_slot` FROM `ox_inventory_hotbar` WHERE `owner` = ?', { owner }) or {}
    local data = {}

    for i = 1, #rows do
        local row = rows[i]
        data[row.slot] = { name = row.name, serial = row.serial, slot = row.item_slot }
    end

    cache[owner] = data

    return data
end

---@param data table<number, table>
---@return table
local function toList(data)
    local list = {}

    for i = 1, SLOTS do list[i] = data[i] or false end

    return list
end

lib.callback.register('ox_inventory:getHotbar', function(source)
    local inv = Inventory(source)

    if not inv or not inv.owner then return {} end

    return toList(load(inv.owner))
end)

---@param source number
---@param index number
---@param name? string  nil = limpar o atalho
---@param serial? string
---@param itemSlot? number slot do inventário onde o item está
lib.callback.register('ox_inventory:setHotbar', function(source, index, name, serial, itemSlot)
    local inv = Inventory(source)

    if not inv or not inv.owner then return end
    if math.type(index) ~= 'integer' or index < 1 or index > SLOTS then return end

    local data = load(inv.owner)

    if name == nil then
        if data[index] then
            data[index] = nil
            MySQL.prepare('DELETE FROM `ox_inventory_hotbar` WHERE `owner` = ? AND `slot` = ?', { inv.owner, index })
        end

        return toList(data)
    end

    if type(name) ~= 'string' or not Items(name) then return end
    if serial ~= nil and type(serial) ~= 'string' then return end
    -- só se pode ligar um item que o jogador tenha
    if Inventory.GetItemCount(inv, name) < 1 then return end

    -- o slot tem de ter mesmo esse item; sem slot, vale o primeiro que houver
    if math.type(itemSlot) ~= 'integer' or inv.items[itemSlot]?.name ~= name then itemSlot = nil end

    -- o mesmo item pode estar em vários atalhos
    data[index] = { name = name, serial = serial, slot = itemSlot }
    MySQL.prepare("INSERT INTO `ox_inventory_hotbar` (`owner`, `slot`, `name`, `serial`, `item_slot`) VALUES (?, ?, ?, NULLIF(?, ''), NULLIF(?, 0)) ON DUPLICATE KEY UPDATE `name` = VALUES(`name`), `serial` = VALUES(`serial`), `item_slot` = VALUES(`item_slot`)", { inv.owner, index, name, serial or '', itemSlot or 0 })

    return toList(data)
end)
