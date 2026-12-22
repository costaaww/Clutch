if not lib then return end

local CraftingBenches = {}
local Items = require 'modules.items.server'
local Inventory = require 'modules.inventory.server'
local Xp = require 'modules.crafting.xp'
local Territories = require 'modules.territories.server'
local craftCfg = require 'modules.grid.shared'.Crafting

---@param id number | string
---@param data table
local function createCraftingBench(id, data)
	CraftingBenches[id] = {}
	local recipes = data.items

	if recipes then
		for i = 1, #recipes do
			local recipe = recipes[i]
			local item = Items(recipe.name)

			if item then
				recipe.weight = item.weight
				recipe.slot = i
			else
				warn(('failed to setup crafting recipe (bench: %s, slot: %s) - item "%s" does not exist'):format(id, i, recipe.name))
			end

			for ingredient, needs in pairs(recipe.ingredients) do
				if needs < 1 then
					item = Items(ingredient)

					if item and not item.durability then
						item.durability = true
					end
				end
			end
		end

		if shared.target then
			data.points = nil
		else
			data.zones = nil
		end

		CraftingBenches[id] = data
	end
end

for id, data in pairs(lib.load('data.crafting') or {}) do createCraftingBench(data.name or id, data) end

---Bancada criada por outro recurso (também tem de a registar no cliente, com o mesmo id).
exports('RegisterCraftingBench', function(id, data) createCraftingBench(id, data) end)

---@param bench table
---@param index number
---@return table?
local function getCraftingGroups(bench, index)
	return (shared.target and bench.zones) and bench.zones[index].groups or bench.groups
end

---falls back to player coords if zones and points are both nil
---@param source number
---@param bench table
---@param index number
---@return vector3
local function getCraftingCoords(source, bench, index)
	if not bench.zones and not bench.points then
		return GetEntityCoords(GetPlayerPed(source))
	else
		return shared.target and bench.zones[index].coords or bench.points[index]
	end
end

lib.callback.register('ox_inventory:openCraftingBench', function(source, id, index)
	local left, bench = Inventory(source), CraftingBenches[id]

	if not left then return end

	if bench then
		local groups = getCraftingGroups(bench, index)
		local coords = getCraftingCoords(source, bench, index)

		if not coords then return end

		if groups and not server.hasGroup(left, groups) then return end
		if #(GetEntityCoords(GetPlayerPed(source)) - coords) > 10 then return end

		if left.open and left.open ~= source then
			local inv = Inventory(left.open) --[[@as OxInventory]]

			-- Why would the player inventory open with an invalid target? Can't repro but whatever.
			if inv?.player then
				inv:closeInventory()
			end
		end

		left:openInventory()
	end

	return { label = left.label, type = left.type, slots = left.slots, gridW = left.gridW, gridH = left.gridH, weight = left.weight, maxWeight = left.maxWeight }
end)

---Skill (XP pessoal) de uma receita: a da receita, senão a da bancada, senão a por omissão.
local function recipeSkill(bench, recipe)
	return recipe.skill or bench.skill or craftCfg.defaultSkill
end

---Skill do XP do job de uma receita.
local function recipeJobSkill(bench, recipe)
	return recipe.jobSkill or recipeSkill(bench, recipe)
end

---Job atual do jogador (nome e label).
---@param source number
---@return string? name, string? label
local function playerJob(source)
	local xPlayer = server.GetPlayerFromId and server.GetPlayerFromId(source)
	local job = xPlayer and xPlayer.job

	return job and job.name, job and job.label
end

---Influência territorial do jogador para uma receita (na receita ou na bancada):
---```
---influence = {
---    zone = 'id',
---    access = 20,                                       -- opcional: influência mínima para poder craftar
---    tiers = {                                          -- vale o escalão mais alto cujo `from` foi atingido
---        { from = 1,  ingredients = { scrapmetal = 5 } },
---        { from = 50, ingredients = { scrapmetal = 2 }, duration = 3000 },
---    },
---}
---```
---Sem escalão atingido (ou sem influência) usa os `ingredients` e a `duration` normais da receita.
---@return table|false ingredients, number|string duration
local function influenceOverrides(source, bench, recipe)
	local inf = recipe.influence or bench.influence
	local ingredients, duration, countMult = recipe.ingredients, recipe.duration or 3000, 1

	if type(inf) == 'string' then inf = { zone = inf, access = 1 } end

	if not inf or not inf.zone then return ingredients, duration, countMult end

	local value = Territories.playerInfluence(source, inf.zone)
	local access = inf.access or inf.min

	if access and value < access then return false, 'craft_influence_low' end

	local best = -1

	for i = 1, #(inf.tiers or {}) do
		local tier = inf.tiers[i]
		local from = tier.from or 0

		if value >= from and from > best then
			best = from
			ingredients = tier.ingredients or recipe.ingredients
			duration = tier.duration or recipe.duration or 3000
			countMult = tier.countMult or 1
		end
	end

	return ingredients, duration, countMult
end

---Quantidade que o jogador vai realmente receber numa receita (já com o multiplicador de influência).
---Devolve min e max (iguais quando a receita tem quantidade fixa).
local function recipeCounts(source, bench, recipe)
	local _, _, countMult = influenceOverrides(source, bench, recipe)

	if type(countMult) ~= 'number' then countMult = 1 end -- acesso negado devolve (false, 'msg')

	local min, max

	if type(recipe.count) == 'number' then
		min, max = recipe.count, recipe.count
	elseif table.type(recipe.count) == 'array' then
		min, max = recipe.count[1], recipe.count[2]
	else
		min, max = 1, 1
	end

	return min * countMult, max * countMult
end

---Tudo o que a NUI precisa: XP pessoal da bancada + de cada skill usada nas receitas + XP do job do jogador.
local function buildCraftInfo(source, left, bench)
	if not craftCfg.enabled then return end

	local info = Xp.info(left.owner, bench.skill)
	local jobName, jobLabel = playerJob(source)

	info.skills = {}
	info.territories = {}
	info.counts = {} -- [índice da receita] = { min, max }
	info.job = jobName and { name = jobName, label = jobLabel, skills = {} } or nil

	for i = 1, #(bench.items or {}) do
		local recipe = bench.items[i]
		local skill = recipeSkill(bench, recipe)

		if not info.skills[skill] then info.skills[skill] = Xp.info(left.owner, skill) end

		local min, max = recipeCounts(source, bench, recipe)
		info.counts[i] = { min = min, max = max }

		local inf = recipe.influence or bench.influence
		local zone = type(inf) == 'string' and inf or inf?.zone

		if zone and not info.territories[zone] then
			info.territories[zone] = { influence = Territories.playerInfluence(source, zone), label = Territories.get(zone)?.label }
		end

		if info.job and (recipe.jobLevel or recipe.jobXp) then
			local jobSkill = recipeJobSkill(bench, recipe)

			if not info.job.skills[jobSkill] then info.job.skills[jobSkill] = Xp.jobInfo(jobName, jobSkill) end
		end
	end
	return info
end

-- Progresso de XP (pessoal + job) para uma bancada (callback separado: devolve um único valor, sem nils pelo meio).
lib.callback.register('ox_inventory:getCraftXp', function(source, id)
	local left, bench = Inventory(source), CraftingBenches[id]

	if not left or not bench or not craftCfg.enabled then return end

	return buildCraftInfo(source, left, bench)
end)

local TriggerEventHooks = require 'modules.hooks.server'
local GetLocks = require 'modules.locks'

lib.callback.register('ox_inventory:craftItem', function(source, id, index, recipeId, toSlot)
	local left, bench = Inventory(source), CraftingBenches[id]

	if not left then return end

	if bench then
		local groups = getCraftingGroups(bench, index)
		local coords = getCraftingCoords(source, bench, index)

		if groups and not server.hasGroup(left, groups) then return end
		if #(GetEntityCoords(GetPlayerPed(source)) - coords) > 10 then return end

		local recipe = bench.items[recipeId]

		if recipe then
			-- influência territorial: acesso mínimo e ingredientes/duração por escalão
			local ingredients, duration, countMult = influenceOverrides(source, bench, recipe)

			if not ingredients then return false, duration end

			if craftCfg.enabled then
				local jobName = playerJob(source)

				-- nível pessoal
				if recipe.level and Xp.level(left.owner, recipeSkill(bench, recipe)) < recipe.level then
					return false, 'craft_level_low'
				end

				-- nível do job
				if recipe.jobLevel and Xp.jobLevel(jobName, recipeJobSkill(bench, recipe)) < recipe.jobLevel then
					return false, 'craft_job_level_low'
				end
			end

			local tbl, num = {}, 0

			for name in pairs(ingredients) do
				num += 1
				tbl[num] = name
			end

			local craftedItem = Items(recipe.name)
			local craftCount = (type(recipe.count) == 'number' and recipe.count) or (table.type(recipe.count) == 'array' and math.random(recipe.count[1], recipe.count[2])) or 1
			craftCount = craftCount * countMult
			
			-- Modified weight calculation
			local newWeight = left.weight
			local items = Inventory.Search(left, 'slots', tbl) or {}
			---@todo new iterator or something to accept a map
			-- First subtract weight of ingredients that will be removed
			for name, needs in pairs(ingredients) do
				if needs > 0 then
					local item = Items(name)
					if item then
						newWeight -= (item.weight * needs)
					end
				end
			end

			-- Add weight of crafted item
			newWeight += (craftedItem.weight + (recipe.metadata?.weight or 0)) * craftCount

			if newWeight > left.maxWeight then return false, 'cannot_carry' end

			local items = Inventory.Search(left, 'slots', tbl) or {}
			table.wipe(tbl)

			for name, needs in pairs(ingredients) do
				if needs == 0 then break end

				local slots = items[name] or items

                if #slots == 0 then return false, 'craft_no_materials' end

				for i = 1, #slots do
					local slot = slots[i]

					if needs == 0 then
						if not slot.metadata.durability or slot.metadata.durability > 0 then
							break
						end
					elseif needs < 1 then
						local item = Items(name)
						local durability = slot.metadata.durability

						if durability and durability >= needs * 100 then
							if durability > 100 then
								local degrade = (slot.metadata.degrade or item.degrade) * 60
								local percentage = ((durability - os.time()) * 100) / degrade

								if percentage >= needs * 100 then
									tbl[slot.slot] = needs
									break
								end
							else
								tbl[slot.slot] = needs
								break
							end
						end
					elseif needs <= slot.count then
						tbl[slot.slot] = needs
						break
					else
						tbl[slot.slot] = slot.count
						needs -= slot.count
					end

					if needs == 0 then break end
					-- Player does not have enough items (ui should prevent crafting if lacking items, so this shouldn't trigger)
					if needs > 0 and i == #slots then return false, 'craft_no_materials' end
				end
			end

			-- Só se pode craftar se o item final couber na grelha. Os ingredientes que vão ser consumidos por completo
			-- libertam o seu espaço antes de o resultado ser entregue, por isso contam como livres.
			local freed = {}

			for slot, count in pairs(tbl) do
				local invSlot = left.items[slot]

				if invSlot and count >= 1 and count >= invSlot.count then freed[slot] = true end
			end

			if not Inventory.CanCarryItem(left, craftedItem, craftCount, recipe.metadata, freed) then
				return false, 'cannot_carry'
			end

            local lockIds = {}

            for slot in pairs(tbl) do
                lockIds[#lockIds + 1] = ('inventory-%s:slot-%s'):format(left.id, slot)
            end

            local activeSlots <close> = GetLocks(lockIds)

            if not activeSlots then return end

			local hooks <close> = TriggerEventHooks('craftItem', {
				source = source,
				benchId = id,
				benchIndex = index,
				recipe = recipe,
				toInventory = left.id,
				toSlot = toSlot,
			})

			if not hooks.success then return false end

			local started = GetGameTimer()

			if not lib.callback.await('ox_inventory:startCrafting', source, id, recipeId, duration) then
				hooks.success = false
				return false
			end

			-- Os ingredientes só saem no fim: cancelar a barra (ou morrer) não gasta nada. Entretanto pode ter mudado tudo.
			if GetGameTimer() - started < duration - 250 or Inventory(source) ~= left
				or #(GetEntityCoords(GetPlayerPed(source)) - coords) > 10 then
				hooks.success = false
				return false
			end

			for slot, count in pairs(tbl) do
				local invSlot = left.items[slot]

				if not invSlot or not ingredients[invSlot.name] or count >= 1 and invSlot.count < count then
					hooks.success = false
					return false, 'craft_no_materials'
				end
			end

			if not Inventory.CanCarryItem(left, craftedItem, craftCount, recipe.metadata, freed) then
				hooks.success = false
				return false, 'cannot_carry'
			end

			for name, needs in pairs(ingredients) do
				if Inventory.GetItemCount(left, name) < needs then hooks.success = false return false, 'craft_no_materials' end
			end

			for slot, count in pairs(tbl) do
				local invSlot = left.items[slot]

				if not invSlot then hooks.success = false return end

				if count < 1 then
					local item = Items(invSlot.name)
					local durability = invSlot.metadata.durability or 100

					if durability > 100 then
						local degrade = (invSlot.metadata.degrade or item.degrade) * 60
						durability -= degrade * count
					else
						durability -= count * 100
					end

					if invSlot.count > 1 then
						local emptySlot = Inventory.GetEmptySlot(left, item.name)

						if emptySlot then
							local ok, newItem = Inventory.SetSlot(left, item, 1, table.deepclone(invSlot.metadata), emptySlot)

							if ok and newItem then
                                    Items.UpdateDurability(left, newItem --[[@as SlotWithItem]], item, durability < 0 and 0 or durability)
							end
						end

						invSlot.count -= 1
                            invSlot.weight = Inventory.SlotWeight(item, invSlot)

						left:syncSlotsWithClients({
							{
								item = invSlot,
								inventory = left.id
							}
						}, true)
					else
                            Items.UpdateDurability(left, invSlot, item, durability < 0 and 0 or durability)
					end
				else
					local removed = invSlot and Inventory.RemoveItem(left, invSlot.name, count, nil, slot)
					-- Failed to remove item (inventory state unexpectedly changed?)
					if not removed then hooks.success = false return end
				end
			end

			do
				Inventory.AddItem(left, craftedItem, craftCount, recipe.metadata or {}, craftedItem.stack and toSlot or nil)
				TriggerEvent('ox_inventory:crafted', source, id, recipe.name, craftCount)

				if craftCfg.enabled then
					local _, leveledUp = Xp.add(left.owner, recipeSkill(bench, recipe), recipe.xp or (recipe.jobXp and 0 or craftCfg.defaultXp)) -- receitas só de job não dão XP pessoal
					local jobLevel = false

					if recipe.jobXp then
						local jobName = playerJob(source)

						if jobName then
							local jobInfo, jobUp = Xp.jobAdd(jobName, recipeJobSkill(bench, recipe), recipe.jobXp)

							if jobUp then jobLevel = jobInfo.level end
						end
					end

					TriggerClientEvent('ox_inventory:craftXp', source, buildCraftInfo(source, left, bench), leveledUp, jobLevel)
				end
			end

			return true
		end
	end
end)
