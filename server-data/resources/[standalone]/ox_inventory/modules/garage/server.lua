if not lib then return end

-- Garagem (lista de veículos no inventário secundário).
-- Abrir o painel reutiliza o callback do menu; aqui só existe a pré-visualização do porta-bagagens.
local Inventory = require 'modules.inventory.server'
local Items = require 'modules.items.server'
local db = require 'modules.mysql.server'

local MAX_PREVIEW = 60

---@param plate string
---@return table[]
local function readTrunk(plate)
    if server.trimplate then plate = string.strtrim(plate) end

    local items = {}
    local inv = Inventory(('trunk%s'):format(plate))
    local source = inv and inv.items

    if not source then
        local row = db.loadTrunk(plate)
        local raw = row and row.trunk

        if type(raw) == 'string' then raw = json.decode(raw) end

        source = raw
    end

    if type(source) ~= 'table' then return items end

    for _, v in pairs(source) do
        local item = v and v.name and Items(v.name)

        if item and (v.count or 0) > 0 then
            items[#items + 1] = {
                name = item.name,
                label = v.metadata and v.metadata.label or item.label,
                count = v.count,
                slot = v.slot or 0,
            }
        end
    end

    table.sort(items, function(a, b) return a.slot < b.slot end)

    if #items > MAX_PREVIEW then
        for i = #items, MAX_PREVIEW + 1, -1 do items[i] = nil end
    end

    return items
end

lib.callback.register('ox_inventory:garageTrunk', function(source, plate)
    if type(plate) ~= 'string' or #plate == 0 or #plate > 12 then return {} end

    if not Inventory(source) then return {} end

    local ok, result = pcall(readTrunk, plate)

    return ok and result or {}
end)
require 'modules.garage.vehicles'
