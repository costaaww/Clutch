if not lib then return end

-- Menu genérico (lista de botões no inventário secundário): o servidor só marca o inventário do jogador como aberto.
local Inventory = require 'modules.inventory.server'

lib.callback.register('ox_inventory:openMenu', function(source)
    local left = Inventory(source)

    if not left then return end

    if left.open and left.open ~= source then
        local inv = Inventory(left.open) --[[@as OxInventory]]

        if inv?.player then inv:closeInventory() end
    end

    left:openInventory()

    return { label = left.label, type = left.type, slots = left.slots, gridW = left.gridW, gridH = left.gridH, weight = left.weight, maxWeight = left.maxWeight }
end)
