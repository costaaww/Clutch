local containers = {}
local GridConfig = require 'modules.grid.shared'

local function arrayToSet(tbl)
	local size = #tbl
	local set = table.create(0, size)

	for i = 1, size do
		set[tbl[i]] = true
	end

	return set
end

---Registers items with itemName as containers (i.e. backpacks, wallets).
---Dimensões da grelha de um container. Com `width`/`height` explícitos usa-os; caso contrário
---deriva-os do número de slots (compatibilidade com containers definidos só por `slots`).
---@param properties table
---@return number width, number height
local function containerGrid(properties)
	if properties.width and properties.height then
		return math.max(1, math.floor(properties.width)), math.max(1, math.floor(properties.height))
	end

	local slots = math.max(1, math.floor(properties.slots or 1))
	local preset = GridConfig.Grid.inventories.container
	local width = math.min(slots, preset and preset.width or GridConfig.Grid.defaultWidth)

	return width, math.ceil(slots / width)
end

---@param itemName string
---@param properties ItemContainerProperties
---@todo Rework containers for flexibility, improved data structure; then export this method.
local function setContainerProperties(itemName, properties)
	local blacklist, whitelist = properties.blacklist, properties.whitelist

	if blacklist then
		local tableType = table.type(blacklist)

		if tableType == 'array' then
			blacklist = arrayToSet(blacklist)
		elseif tableType ~= 'hash' then
			TypeError('blacklist', 'table', type(blacklist))
		end
	end

	if whitelist then
		local tableType = table.type(whitelist)

		if tableType == 'array' then
			whitelist = arrayToSet(whitelist)
		elseif tableType ~= 'hash' then
			TypeError('whitelist', 'table', type(whitelist))
		end
	end

	local width, height = containerGrid(properties)

	containers[itemName] = {
		-- `size` mantém o formato original ({ slots, maxWeight }) para não partir quem o lê
		size = { width * height, properties.maxWeight },
		grid = { width, height },
		blacklist = blacklist,
		whitelist = whitelist,
	}
end

exports('setContainerProperties', setContainerProperties)

-- Containers definidos diretamente em data/items.lua:
--   backpack = { container = true, containerWidth = 5, containerHeight = 4, containerWeight = 15000,
--                containerBlacklist = { 'backpack' }, containerWhitelist = { ... } }
for name, item in pairs(require 'modules.items.shared') do
	if item.container and type(item.containerWidth) == 'number' and type(item.containerHeight) == 'number' then
		setContainerProperties(name, {
			width = item.containerWidth,
			height = item.containerHeight,
			maxWeight = item.containerWeight or 1000,
			blacklist = item.containerBlacklist,
			whitelist = item.containerWhitelist,
		})
	end
end

return containers
