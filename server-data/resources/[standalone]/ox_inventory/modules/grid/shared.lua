if not lib then return end

-- Carrega data/grid.lua e garante valores por omissão para tudo o que for omitido.
local defaults = {
    Grid = {
        enabled = true,
        allowRotation = true,
        defaultWidth = 5,
        defaultHeight = 4,
        expandOnOverflow = true,
        fixedSize = true,
        inventories = {},
        defaultSize = { 1, 1 },
        weaponSize = { 3, 2 },
        ammoSize = { 1, 1 },
        itemSizes = {},
    },
    Limits = { enabled = true, ignoreWeight = true, defaultLimit = nil, componentLimit = nil, itemLimits = {} },
    UI = { contextMenu = false, tooltip = false, weaponPanel = true },
    Ammo = { enabled = true, infinite = false, maxAmmo = 250, allowLooseAmmo = false, loadTime = 1500, clips = {} },
    Crafting = { enabled = true, defaultSkill = 'crafting', maxLevel = 50, baseXp = 100, exponent = 1.5, defaultXp = 10 },
    Bags = { enabled = true, weightContribution = 1.0 },
    Durability = { enabled = true, onZero = 'lock' },
    Clothing = { enabled = true, adapter = 'default', maxOutfits = 10, animations = true },
    Consume = { enabled = true, adapter = 'esx_status', sounds = {} },
    AutoSort = { enabled = true, allowRotation = true, cooldown = 1500 },
    Metadata = { maxLabel = 40, maxDescription = 200 },
}

local function merge(base, override)
    if type(override) ~= 'table' then return base end

    for k, v in pairs(override) do
        if type(v) == 'table' and type(base[k]) == 'table' and table.type(v) ~= 'array' then
            merge(base[k], v)
        else
            base[k] = v
        end
    end

    return base
end

return merge(defaults, lib.load('data.grid'))
