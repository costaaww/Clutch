if not lib then return end

require 'modules.bridge.client'
require 'modules.interface.client'
require 'modules.territories.client'
require 'modules.garage.client'
require 'modules.bank.client'
require 'modules.orgs.client'

local Utils = require 'modules.utils.client'
local Weapon = require 'modules.weapon.client'
local currentWeapon

exports('getCurrentWeapon', function()
	return currentWeapon
end)

RegisterNetEvent('ox_inventory:disarm', function(noAnim)
	currentWeapon = Weapon.Disarm(currentWeapon, noAnim)
end)

RegisterNetEvent('ox_inventory:clearWeapons', function()
	Weapon.ClearAll(currentWeapon)
end)

---O inventário só funciona dentro do modo Ruína: o recurso pvp liga-o com exports.ox_inventory:setActive(true) ao
---entrar e desliga-o ao sair. Desligado não abre, não dá armas, não tira armas e não mexe na roda de armas nem nas
---teclas do jogo (lobby, treinos e partidas ficam como se o recurso não existisse).
local active = false

exports('isActive', function() return active end)

local StashTarget

exports('setStashTarget', function(id, owner)
	StashTarget = id and {id=id, owner=owner}
end)

---@type boolean | number
local invBusy = true

---@type boolean?
local invOpen = false
local IsPedCuffed = IsPedCuffed
local playerPed = cache.ped

lib.onCache('ped', function(ped)
	playerPed = ped
	if active then Utils.WeaponWheel() end
end)

client.player:set('invBusy', true)
client.player:set('invHotkeys', false)
client.player:set('canUseWeapons', false)

local function canOpenInventory()
    if not active then return end

    if not PlayerData.loaded then
        return shared.info('cannot open inventory', '(player inventory has not loaded)')
    end

    if IsPauseMenuActive() or invOpen == nil then return end

    if invBusy or (currentWeapon?.timer or 0) > 0 then
        return shared.info('cannot open inventory', '(is busy)')
    end

    if PlayerData.dead or IsPedFatallyInjured(playerPed) then
        return shared.info('cannot open inventory', '(fatal injury)')
    end

    if PlayerData.cuffed or IsPedCuffed(playerPed) then
        return shared.info('cannot open inventory', '(cuffed)')
    end

    return true
end

---@param ped number
---@return boolean
local function canOpenTarget(ped)
	return IsPedFatallyInjured(ped)
	or IsEntityPlayingAnim(ped, 'dead', 'dead_a', 3)
	or IsPedCuffed(ped)
	or IsEntityPlayingAnim(ped, 'mp_arresting', 'idle', 3)
	or IsEntityPlayingAnim(ped, 'missminuteman_1ig_2', 'handsup_base', 3)
	or IsEntityPlayingAnim(ped, 'missminuteman_1ig_2', 'handsup_enter', 3)
	or IsEntityPlayingAnim(ped, 'random@mugging3', 'handsup_standing_base', 3)
end

---@class OpenInventory
---@field id string | integer
---@field label string
---@field type string
---@field slots integer
---@field weight integer
---@field maxWeight integer
---@field coords? vector3
---@field distance? integer
---@field instance? string | number
---@field [string] unknown
local GridConfig = require 'modules.grid.shared'

local dropGrid = GridConfig.Grid.inventories.drop or {}
local dropW = dropGrid.width or GridConfig.Grid.defaultWidth
local dropH = dropGrid.height or GridConfig.Grid.defaultHeight

local defaultInventory = {
	type = 'newdrop',
	label = 'Chão',
	slots = dropW * dropH,
	gridW = dropW,
	gridH = dropH,
	weight = 0,
	maxWeight = shared.dropweight,
	items = {}
}


---O inventário do jogador (esquerda) tem de ter sempre o tamanho da sua grelha, mesmo quando o servidor (lojas,
---stashes, etc.) devolve só label/peso: sem gridW/gridH a NUI cai para 5 colunas.
---@param left table
local function normalizeLeft(left)
	left.gridW = PlayerData.gridW or left.gridW
	left.gridH = PlayerData.gridH or left.gridH

	if left.gridW and left.gridH then left.slots = left.gridW * left.gridH end
end

---Cabeçalho do inventário do jogador: 💳 banco | emprego - grau [| 💼 sociedade (só se o grau for 'boss')] — ESX.
---@param over? { bank?: integer, society?: integer } valores já conhecidos (o ESX pode demorar a atualizar depois de uma operação no banco)
local function buildPlayerHeader(over)
	local ok, ESX = pcall(function() return exports.es_extended:getSharedObject() end)

	if not ok or not ESX then return end

	local data = ESX.GetPlayerData()

	if not data then return end

	local bank = 0

	for _, account in pairs(data.accounts or {}) do
		if account.name == 'bank' then bank = account.money or 0 break end
	end

	if over and over.bank then bank = over.bank end

	local job = data.job or {}
	local text = ('💳 %s | %s - %s'):format(lib.math.groupdigits(bank), job.label or '?', job.grade_label or '?')

	if job.grade_name == 'boss' and job.name and over and over.society then
		text = ('%s | 💼 %s'):format(text, lib.math.groupdigits(over.society))
	elseif job.grade_name == 'boss' and job.name then
		local p = promise.new()

		SetTimeout(1500, function() p:resolve(nil) end)

		local called = pcall(ESX.TriggerServerCallback, 'esx_society:getSocietyMoney', function(money) p:resolve(money) end, job.name)
		local money = called and Citizen.Await(p) or nil

		if money then text = ('%s | 💼 %s'):format(text, lib.math.groupdigits(money)) end
	end

	return text
end

local currentInventory = defaultInventory

---Menu (lista de botões no inventário secundário). Estado partilhado com closeInventory.
---@type promise?
local menuPromise
---@type table?
local menuData

---@param menu table
---@return table
local function buildMenuInventory(menu)
	local options = {}

	for i, option in ipairs(menu.options or {}) do
		options[i] = {
			label = option.label or tostring(option.value or i),
			description = option.description,
			icon = option.icon,
			disabled = option.disabled or nil,
			readOnly = option.readOnly or nil,
		}
	end

	return { type = 'menu', id = menu.id or 'menu', label = menu.label or 'Menu', slots = 0, items = {}, menu = options, clear = menu.clear or nil }
end

---Garagem (lista de veículos no inventário secundário).
---@type promise?
local garagePromise
---@type table?
local garageData

---Aceita tanto o formato próprio (`vehicles`) (`list` + `favorites`, com `value.plate` / `value.vehicle`).
---@param data table
---@return table[]
local function normalizeVehicles(data)
	local out = {}

	local function add(v, favorite)
		if type(v) ~= 'table' then return end

		local value = type(v.value) == 'table' and v.value or {}
		local vehicle = type(value.vehicle) == 'table' and value.vehicle or v
		local plate = v.plate or value.plate

		if not plate then return end

		local fuel = tonumber(vehicle.fuel or vehicle.fuelLevel or v.fuel) or 0
		local body = tonumber(vehicle.bodyHealth or v.body) or 1000
		local engine = tonumber(vehicle.engineHealth or v.engine) or 1000

		out[#out + 1] = {
			id = v.id ~= nil and tostring(v.id) or tostring(plate),
			plate = tostring(plate),
			model = vehicle.model or v.model,
			label = v.label or v.name or tostring(plate),
			alias = v.alias or '',
			favorite = favorite or v.favorite or false,
			inGarage = v.inGarage ~= false,
			body = math.max(0, math.min(100, math.floor(body / 10 + 0.5))),
			engine = math.max(0, math.min(100, math.floor(engine / 10 + 0.5))),
			fuel = math.max(0, math.min(100, math.floor(fuel + 0.5))),
		}
	end

	for _, v in ipairs(data.favorites or {}) do add(v, true) end
	for _, v in ipairs(data.vehicles or data.list or {}) do add(v, false) end

	return out
end

---@param data table
---@return table
local function buildGarageInventory(data)
	return {
		type = 'garage',
		id = data.id or 'garage',
		label = data.label or data.title or locale('ui_garage'),
		slots = 0,
		items = {},
		garage = { vehicles = normalizeVehicles(data), isPound = data.isPound and true or false },
	}
end

---Banco (estado das contas vindo do servidor).
local bankPromise
local bankData

local function buildBankInventory(data)
	return {
		type = 'bank',
		id = data.id or 'bank',
		label = data.label or locale('ui_bank'),
		slots = 0,
		items = {},
		bank = data.state,
	}
end

---Marketplace: o estado (anúncios, os meus e o dinheiro por recolher) vem de quem o abre, que também trata das ações.
local marketPromise
local marketData

local function buildMarketInventory(data)
	return {
		type = 'market',
		id = data.id or 'market',
		label = data.label or locale('ui_market'),
		slots = 0,
		items = {},
		market = data.state,
	}
end

---Barra de roupa (peças ao lado do inventário).
local function sendClothing()
	if not GridConfig.Clothing.enabled then return end

	SendNUIMessage({ action = 'setClothing', data = require 'modules.clothing.client'.getPieces() })
end

RegisterNUICallback('toggleClothing', function(data, cb)
	cb(true)

	if type(data.id) ~= 'string' then return end

	require 'modules.clothing.client'.togglePiece(data.id, sendClothing)
	sendClothing()
end)

---Atalhos 1-5: referências a itens (nome + nº de série nas armas) guardadas no servidor. O item continua no inventário;
---a tecla usa o slot da referência ou, se já lá não estiver esse item, o primeiro que corresponda.
---@type table<number, { name: string, serial?: string, slot?: number } | false>
local hotbarRefs = {}

local function sendHotbar()
	SendNUIMessage({ action = 'setHotbar', data = hotbarRefs })
end

local function loadHotbar()
	hotbarRefs = lib.callback.await('ox_inventory:getHotbar', false) or {}
	sendHotbar()
end

---@param index number 1-5
---@return number? slot
local function hotbarSlot(index)
	local ref = hotbarRefs[index]

	if not ref then return end

	local inSlot = ref.slot and PlayerData.inventory[ref.slot]

	if inSlot and inSlot.name == ref.name and (not ref.serial or inSlot.metadata?.serial == ref.serial) then return ref.slot end

	local fallback

	for slot, item in pairs(PlayerData.inventory) do
		if item and item.name == ref.name then
			if ref.serial and item.metadata?.serial == ref.serial then return slot end

			fallback = fallback and math.min(fallback, slot) or slot
		end
	end

	-- arma com outro nº de série (ex.: trocada): não usa uma diferente
	if not ref.serial then return fallback end
end

RegisterNUICallback('setHotbar', function(data, cb)
	cb(true)

	local list = lib.callback.await('ox_inventory:setHotbar', false, data.index, data.name, data.serial, data.slot)

	if list then
		hotbarRefs = list
		sendHotbar()
	end
end)


local function closeTrunk()
	if currentInventory.type == 'trunk' then
		CreateThread(function()
			local entity = currentInventory.entity
			local door = currentInventory.door
			Wait(900)

			if type(door) == 'table' then
				for i = 1, #door do
					SetVehicleDoorShut(entity, door[i], false)
				end
			else
				SetVehicleDoorShut(entity, door, false)
			end
		end)
	end
end

local CraftingBenches = require 'modules.crafting.client'
local Vehicles = lib.load('data.vehicles')
local Inventory = require 'modules.inventory.client'

---@param inv string?
---@param data any?
---@return boolean?
function client.openInventory(inv, data)
	if not active or invOpen == nil then return end

	if invOpen then
		if not inv and currentInventory.type == 'newdrop' then
			return client.closeInventory()
		end

		if IsNuiFocused() then
			if inv == 'container' and currentInventory.id == PlayerData.inventory[data].metadata.container then
				return client.closeInventory()
			end

			if currentInventory.type == 'drop' and (not data or currentInventory.id == (type(data) == 'table' and data.id or data)) then
				return client.closeInventory()
			end

			if inv ~= 'drop' and inv ~= 'container' then
				if (data?.id or data) == currentInventory.id then
					-- Triggering exports.ox_inventory:openInventory('stash', 'mystash') twice in rapid succession is weird behaviour
					return warn(("script tried to open inventory, but it is already open\n%s"):format(Citizen.InvokeNative(`FORMAT_STACK_TRACE` & 0xFFFFFFFF, nil, 0, Citizen.ResultAsString())))
				else
					return client.closeInventory()
				end
			end
		end
	elseif IsNuiFocused() then
		-- If triggering from another nui, may need to wait for focus to end.
		Wait(100)

        -- People still complain about this being an "error" and ask "how fix" despite being a warning
        -- for people with above room-temperature iqs to look into resource conflicts on their own.
		-- if IsNuiFocused() then
		-- 	warn('other scripts have nui focus and may cause issues (e.g. disable focus, prevent input, overlap inventory window)')
		-- end
	end

	if inv == 'dumpster' and cache.vehicle then
		return lib.notify({ id = 'inventory_right_access', type = 'error', description = locale('inventory_right_access') })
	end

	if not canOpenInventory() then
        return lib.notify({ id = 'inventory_player_access', type = 'error', description = locale('inventory_player_access') })
    end

    local left, right, accessError, craftInfo

    if inv == 'player' and data ~= cache.serverId then
        local targetId, targetPed, serverId

        if not data then
            targetId, targetPed = Utils.GetClosestPlayer()
            serverId = targetId and GetPlayerServerId(targetId)
            data = serverId
        else
            serverId = type(data) == 'table' and data.id or data
            targetId = serverId and GetPlayerFromServerId(serverId)
            targetPed = targetId and GetPlayerPed(targetId)
        end

        if serverId == cache.serverId then return end

        local targetCoords = targetPed and GetEntityCoords(targetPed)

        if not targetCoords or #(targetCoords - GetEntityCoords(playerPed)) > 1.8 or (not client.hasGroup(shared.police) and not Player(serverId).state.canSteal) then
            return lib.notify({ id = 'inventory_right_access', type = 'error', description = locale('inventory_right_access') })
        end
    end

    if inv == 'shop' and invOpen == false then
        if cache.vehicle then
            return lib.notify({ id = 'cannot_perform', type = 'error', description = locale('cannot_perform') })
        end

        left, right, accessError = lib.callback.await('ox_inventory:openShop', 200, data)

        if right then right.gridW = PlayerData.gridW end
    elseif inv == 'crafting' then
        if cache.vehicle then
            return lib.notify({ id = 'cannot_perform', type = 'error', description = locale('cannot_perform') })
        end

        left, right, accessError = lib.callback.await('ox_inventory:openCraftingBench', 200, data.id, data.index)

        if left then
            craftInfo = lib.callback.await('ox_inventory:getCraftXp', 200, data.id)

            right = CraftingBenches[data.id]

            if not right?.items then return end

            local coords, distance

            if not right.zones and not right.points then
                coords = GetEntityCoords(cache.ped)
                distance = 2
            else
                coords = shared.target and right.zones and right.zones[data.index].coords or right.points and right.points[data.index]
                distance = coords and shared.target and right.zones[data.index].distance or 2
            end

            right = {
                type = 'crafting',
                id = data.id,
                label = right.label or locale('crafting_bench'),
                index = data.index,
                slots = right.slots,
                items = right.items,
                coords = coords,
                distance = distance,
                skill = right.skill,
                xp = craftInfo
            }
        end
    elseif inv == 'menu' then
        left = lib.callback.await('ox_inventory:openMenu', 200)

        if left then right = buildMenuInventory(data) end
    elseif inv == 'garage' then
        left = lib.callback.await('ox_inventory:openMenu', 200)

        if left then right = buildGarageInventory(data) end
    elseif inv == 'bank' then
        left = lib.callback.await('ox_inventory:openMenu', 200)

        if left then right = buildBankInventory(data) end
    elseif inv == 'market' then
        left = lib.callback.await('ox_inventory:openMenu', 200)

        if left then right = buildMarketInventory(data) end
    elseif invOpen ~= nil then
        if inv == 'policeevidence' then
            if not data then
                local input = lib.inputDialog(locale('police_evidence'), {
                    { label = locale('locker_number'), type = 'number', required = true, icon = 'calculator' }
                }) --[[@as number[]? ]]

                if not input then return end

                data = input[1]
            end
        end

        left, right, accessError = lib.callback.await('ox_inventory:openInventory', false, inv, data)
    end

    if accessError then
        return lib.notify({ id = accessError, type = 'error', description = locale(accessError) })
    end

    -- Stash does not exist
    if not left then
        if left == false then return false end

        if invOpen == false then
            return lib.notify({ id = 'inventory_right_access', type = 'error', description = locale('inventory_right_access') })
        end

        if invOpen then return client.closeInventory() end
    end


	client.player:set('invOpen', true)

    SetInterval(client.interval, 100)
    SetNuiFocus(true, true)
    SetNuiFocusKeepInput(true)
    closeTrunk()

    -- menu com `clear`: vê-se o jogo por trás (sem desfoque nem o inventário do jogador ao lado)
    if client.screenblur and not right?.clear then Utils.blurIn() end

    currentInventory = right or defaultInventory
    left.items = PlayerData.inventory
    left.label = GetPlayerName(cache.playerId) or left.label
    normalizeLeft(left)
    left.groups = PlayerData.groups

    sendHotbar()
    sendClothing()
    SendNUIMessage({
        action = 'setupInventory',
        data = {
            leftInventory = left,
            rightInventory = currentInventory
        }
    })

    if inv and not currentInventory.coords and not currentInventory.clear and inv ~= 'container' and inv ~= 'glovebox' then
        currentInventory.coords = GetEntityCoords(playerPed)
    end

    if inv == 'trunk' then
        SetTimeout(200, function()
            local entity = data.entity or NetworkGetEntityFromNetworkId(data.netid)
            currentInventory.entity = entity
            currentInventory.door = data.door

            if not currentInventory.door then
                local vehicleHash = GetEntityModel(entity)
                local vehicleClass = GetVehicleClass(entity)
                currentInventory.door = vehicleClass == 12 and { 2, 3 } or Vehicles.Storage[vehicleHash] and 4 or 5
            end

            while currentInventory.entity == entity and invOpen and DoesEntityExist(entity) and Inventory.CanAccessTrunk(entity) do
                Wait(100)
            end

            if invOpen then client.closeInventory() end
        end)
    end

    return true
end

RegisterNetEvent('ox_inventory:openInventory', client.openInventory)
exports('openInventory', client.openInventory)

RegisterNetEvent('ox_inventory:forceOpenInventory', function(left, right)
	if source == '' then return end

	if not active or not PlayerData.loaded then return TriggerServerEvent('ox_inventory:closeInventory') end

	sendHotbar()

	client.player:set('invOpen', true)

	SetInterval(client.interval, 100)
	SetNuiFocus(true, true)
	SetNuiFocusKeepInput(true)
	closeTrunk()

	if client.screenblur then Utils.blurIn() end

	currentInventory = right or defaultInventory
	currentInventory.ignoreSecurityChecks = true
	left.items = PlayerData.inventory
	left.label = GetPlayerName(cache.playerId) or left.label
	normalizeLeft(left)
	left.groups = PlayerData.groups

	SendNUIMessage({
		action = 'setupInventory',
		data = {
			leftInventory = left,
			rightInventory = currentInventory
		}
	})
end)

local Animations = lib.load('data.animations')
local Items = require 'modules.items.client'
local usingItem = false

---@param data { name: string, label: string, count: number, slot: number, metadata: table<string, any>, weight: number }
lib.callback.register('ox_inventory:usingItem', function(data, noAnim)
	local item = Items[data.name]

	if item and usingItem then
		if not item.client then return true end
		---@cast item +OxClientProps
		item = item.client

		if type(item.anim) == 'string' then
			item.anim = Animations.anim[item.anim]
		end

		if item.prop then
			if item.prop[1] then
				for i = 1, #item.prop do
					if type(item.prop) == 'string' then
						item.prop = Animations.prop[item.prop[i]]
					end
				end
			elseif type(item.prop) == 'string' then
				item.prop = Animations.prop[item.prop]
			end
		end

		if not item.disable then
			item.disable = { combat = true }
		elseif item.disable.combat == nil then
			-- Backwards compatibility; you probably don't want people shooting while eating and bandaging anyway
			item.disable.combat = true
		end

		local success = (not item.usetime or noAnim or lib.progressBar({
			duration = item.usetime,
			label = item.label or locale('using', data.metadata.label or data.label),
			useWhileDead = item.useWhileDead,
			canCancel = item.cancel,
			disable = item.disable,
			anim = item.anim or item.scenario,
			prop = item.prop --[[@as ProgressProps]]
		})) and not PlayerData.dead

		if success then
			if item.notification then
				lib.notify({ description = item.notification })
			end

			-- som 3D opcional: client = { sound = { name = 'Drink_Water', set = 'HUD_FRONTEND_DEFAULT_SOUNDSET' } }
			-- (usa sons nativos; tocado a partir do ped para que os jogadores próximos também o ouçam)
			if item.sound and item.sound.name and GridConfig.Consume.enabled then
				local soundId = GetSoundId()
				PlaySoundFromEntity(soundId, item.sound.name, cache.ped, item.sound.set or 0, false, 0)
				SetTimeout(item.sound.duration or 3000, function()
					StopSound(soundId)
					ReleaseSoundId(soundId)
				end)
			end

			if item.status then
				if client.setPlayerStatus then
					client.setPlayerStatus(item.status)
				end
			end

			return true
		end
	end
end)

local function canUseItem(isAmmo)
	local ped = cache.ped

	return not usingItem
    and (not isAmmo or currentWeapon)
	and PlayerData.loaded
	and not PlayerData.dead
	and not invBusy
	and not lib.progressActive()
	and not IsPedRagdoll(ped)
	and not IsPedFalling(ped)
    and not IsPedShooting(playerPed)
end

---@param data table
---@param cb fun(response: SlotWithItem | false)?
---@param noAnim? boolean
local function useItem(data, cb, noAnim)
	local slotData, result = PlayerData.inventory[data.slot]

	if not slotData or not canUseItem(data.ammo and true) then
        if currentWeapon then
            return lib.notify({ id = 'cannot_perform', type = 'error', description = locale('cannot_perform') })
        end

        return
    end

	if currentWeapon and currentWeapon.timer ~= 0 then
        if not currentWeapon.timer or currentWeapon.timer - GetGameTimer() > 100 then return end

        DisablePlayerFiring(cache.playerId, true)
    end

    if invOpen and data.close then client.closeInventory() end

    usingItem = true
    ---@type boolean?
    result = lib.callback.await('ox_inventory:useItem', 200, data.name, data.slot, slotData.metadata, noAnim)

	if result and cb then
		local success, response = pcall(cb, result and slotData)

		if not success and response then
			warn(('^1An error occurred while calling item "%s" callback!\n^1SCRIPT ERROR: %s^0'):format(slotData.name, response))
		end
	end

    if result then
        TriggerEvent('ox_inventory:usedItem', slotData.name, slotData.slot, next(slotData.metadata) and slotData.metadata)
    end

	Wait(500)
    usingItem = false
end

AddEventHandler('ox_inventory:usedItem', function(name, slot, metadata)
    TriggerServerEvent('ox_inventory:usedItemInternal', slot)
end)

AddEventHandler('ox_inventory:item', useItem)
exports('useItem', useItem)

---@param slot number
---@return boolean?
---Mete um carregador (item) na arma equipada. O servidor valida e consome o carregador.
---@param item table
---@param data table
local function loadClip(item, data)
	local cfg = GridConfig.Ammo
	local ped = cache.ped

	if not currentWeapon or not currentWeapon.ammo then
		return lib.notify({ id = 'weapon_hand_required', type = 'error', description = locale('weapon_hand_required') })
	end

	if data.clip.ammo ~= 'any' and currentWeapon.ammo ~= data.clip.ammo then
		return lib.notify({ id = 'clip_incompatible', type = 'error', description = locale('clip_incompatible') })
	end

	local weaponData = Items[currentWeapon.name]
	local max = weaponData.maxAmmo or cfg.maxAmmo

	if (currentWeapon.metadata.ammo or 0) + data.clip.rounds > max then
		return lib.notify({ id = 'ammo_full', type = 'error', description = locale('ammo_full') })
	end

	if not canUseItem() or (currentWeapon.timer and currentWeapon.timer ~= 0) then return end

	if invOpen then client.closeInventory() end

	usingItem = true

	local hash = currentWeapon.hash
	local slot = currentWeapon.slot

	local ok = (cfg.loadTime <= 0 or lib.progressBar({
		duration = cfg.loadTime,
		label = locale('loading_clip', data.label),
		canCancel = true,
		disable = { combat = true },
	})) and currentWeapon and currentWeapon.slot == slot and not PlayerData.dead

	if ok then
		-- sincroniza primeiro o estado real da arma (total e carregador)
		local _, clip = GetAmmoInClip(ped, hash)

		lib.callback.await('ox_inventory:updateWeapon', false, 'ammo', GetAmmoInPedWeapon(ped, hash), slot, nil, clip)

		local success, total, inClip, reason = lib.callback.await('ox_inventory:loadClip', false, data.slot)

		if success and currentWeapon and currentWeapon.slot == slot then
			currentWeapon.metadata.ammo = total
			currentWeapon.metadata.ammoInClip = inClip

			SetPedAmmo(ped, hash, total)
			SetAmmoInClip(ped, hash, math.max(0, math.min(inClip, total)))
		elseif reason then
			lib.notify({ id = 'clip_failed', type = 'error', description = locale(reason, data.label) })
		end
	end

	Wait(300)
	usingItem = false
end

local function useSlot(slot, noAnim)
	if not slot then return end

	local item = PlayerData.inventory[slot]
	if not item then return end

	local data = Items[item.name]
	if not data then return end

	if canUseItem(data.ammo and true) then
		if data.component and not currentWeapon then
			return lib.notify({ id = 'weapon_hand_required', type = 'error', description = locale('weapon_hand_required') })
		end

		local durability = item.metadata.durability --[[@as number?]]
		local consume = data.consume --[[@as number?]]
		local label = item.metadata.label or item.label --[[@as string]]

		-- Naive durability check to get an early exit
		-- People often don't call the 'useItem' export and then complain about "broken" items being usable
		-- This won't work with degradation since we need access to os.time on the server
		if durability and durability <= 100 and consume then
			if durability <= 0 then
				return lib.notify({ type = 'error', description = locale('no_durability', label) })
			elseif consume ~= 0 and consume < 1 and durability < consume * 100 then
				return lib.notify({ type = 'error', description = locale('not_enough_durability', label) })
			end
		end

		data.slot = slot

		if item.metadata.container then
			return client.openInventory('container', item.slot)
		elseif data.client then
			if invOpen and data.close then client.closeInventory() end

			if data.export then
				return data.export(data, {name = item.name, slot = item.slot, metadata = item.metadata})
			elseif data.client.event then -- re-add it, so I don't need to deal with morons taking screenshots of errors when using trigger event
				return TriggerEvent(data.client.event, data, {name = item.name, slot = item.slot, metadata = item.metadata})
			end
		end

		if data.effect then
			data:effect({name = item.name, slot = item.slot, metadata = item.metadata})
		elseif data.weapon then
			if EnableWeaponWheel or not client.player:get('canUseWeapons') then return end

			if IsCinematicCamRendering() then SetCinematicModeActive(false) end

			if currentWeapon then
                if not currentWeapon.timer or currentWeapon.timer ~= 0 then return end

				local weaponSlot = currentWeapon.slot
				currentWeapon = Weapon.Disarm(currentWeapon)

				if weaponSlot == data.slot then return end
			end

            GiveWeaponToPed(playerPed, data.hash, 0, false, true)
            SetCurrentPedWeapon(playerPed, data.hash, false)

            if data.hash ~= GetSelectedPedWeapon(playerPed) then
                lib.print.info(('failed to equip %s (cause unknown)'):format(item.name))
                return lib.notify({ type = 'error', description = locale('cannot_use', data.label) })
            end

            RemoveWeaponFromPed(cache.ped, data.hash)

			useItem(data, function(result)
				if result then
                    local sleep
					currentWeapon, sleep = Weapon.Equip(item, data, noAnim)

					if sleep then Wait(sleep) end
				end
			end, noAnim)
		elseif data.clip then
			loadClip(item, data)
		elseif currentWeapon then
			if data.ammo then
				if GridConfig.Ammo.enabled and not GridConfig.Ammo.allowLooseAmmo then
					return lib.notify({ id = 'use_clip', type = 'error', description = locale('ammo_use_clip') })
				end

				if EnableWeaponWheel or currentWeapon.metadata.durability <= 0 then return end

				local clipSize = GetMaxAmmoInClip(playerPed, currentWeapon.hash, true)
				local currentAmmo = GetAmmoInPedWeapon(playerPed, currentWeapon.hash)
				local _, maxAmmo = GetMaxAmmo(playerPed, currentWeapon.hash)

				if maxAmmo < clipSize then clipSize = maxAmmo end

				if currentAmmo == clipSize then return end

				useItem(data, function(resp)
					if not resp or resp.name ~= currentWeapon?.ammo then return end

					if currentWeapon.metadata.specialAmmo ~= resp.metadata.type and type(currentWeapon.metadata.specialAmmo) == 'string' then
						local clipComponentKey = ('%s_CLIP'):format(Items[currentWeapon.name].model:gsub('WEAPON_', 'COMPONENT_'))
						local specialClip = ('%s_%s'):format(clipComponentKey, (resp.metadata.type or currentWeapon.metadata.specialAmmo):upper())

						if type(resp.metadata.type) == 'string' then
							if not HasPedGotWeaponComponent(playerPed, currentWeapon.hash, specialClip) then
								if not DoesWeaponTakeWeaponComponent(currentWeapon.hash, specialClip) then
									warn('cannot use clip with this weapon')
									return
								end

								local defaultClip = ('%s_01'):format(clipComponentKey)

								if not HasPedGotWeaponComponent(playerPed, currentWeapon.hash, defaultClip) then
									warn('cannot use clip with currently equipped clip')
									return
								end

								if currentAmmo > 0 then
									warn('cannot mix special ammo with base ammo')
									return
								end

								currentWeapon.metadata.specialAmmo = resp.metadata.type

								GiveWeaponComponentToPed(playerPed, currentWeapon.hash, specialClip)
							end
						elseif HasPedGotWeaponComponent(playerPed, currentWeapon.hash, specialClip) then
							if currentAmmo > 0 then
								warn('cannot mix special ammo with base ammo')
								return
							end

							currentWeapon.metadata.specialAmmo = nil

							RemoveWeaponComponentFromPed(playerPed, currentWeapon.hash, specialClip)
						end
					end

					if maxAmmo > clipSize then
						clipSize = GetMaxAmmoInClip(playerPed, currentWeapon.hash, true)
					end

					currentAmmo = GetAmmoInPedWeapon(playerPed, currentWeapon.hash)
					local missingAmmo = clipSize - currentAmmo
					local addAmmo = resp.count > missingAmmo and missingAmmo or resp.count
					local newAmmo = currentAmmo + addAmmo

					if newAmmo == currentAmmo then return end

                    AddAmmoToPed(playerPed, currentWeapon.hash, addAmmo)

					if cache.vehicle then
						if cache.seat > -1 or IsVehicleStopped(cache.vehicle) then
							TaskReloadWeapon(playerPed, true)
                        else
                            -- This is a hacky solution for forcing ammo to properly load into the
                            -- weapon clip while driving; without it, ammo will be added but won't
                            -- load until the player stops doing anything. i.e. if you keep shooting,
                            -- the weapon will not reload until the clip empties.
                            -- And yes - for some reason RefillAmmoInstantly needs to run in a loop.
                            lib.waitFor(function()
                                RefillAmmoInstantly(playerPed)

                                local _, ammo = GetAmmoInClip(playerPed, currentWeapon.hash)
                                return ammo == newAmmo or nil
                            end)
                        end
					else
						Wait(100)
						MakePedReload(playerPed)

						SetTimeout(100, function()
							while IsPedReloading(playerPed) do
								DisableControlAction(0, 22, true)
								Wait(0)
							end
						end)
					end

					lib.callback.await('ox_inventory:updateWeapon', false, 'load', newAmmo, false, currentWeapon.metadata.specialAmmo)
				end)
			elseif data.component then
				local components = data.client.component

                if not components then return end

				local componentType = data.type
				local weaponComponents = PlayerData.inventory[currentWeapon.slot].metadata.components

				-- Checks if the weapon already has the same component type attached
				for componentIndex = 1, #weaponComponents do
					if componentType == Items[weaponComponents[componentIndex]].type then
						return lib.notify({ id = 'component_slot_occupied', type = 'error', description = locale('component_slot_occupied', componentType) })
					end
				end

				for i = 1, #components do
					local component = components[i]

					if DoesWeaponTakeWeaponComponent(currentWeapon.hash, component) then
						if HasPedGotWeaponComponent(playerPed, currentWeapon.hash, component) then
							lib.notify({ id = 'component_has', type = 'error', description = locale('component_has', label) })
						else
							useItem(data, function(data)
								if data then
									local success = lib.callback.await('ox_inventory:updateWeapon', false, 'component', tostring(data.slot), currentWeapon.slot)

									if success then
										GiveWeaponComponentToPed(playerPed, currentWeapon.hash, component)
										TriggerEvent('ox_inventory:updateWeaponComponent', 'added', component, data.name)
									end
								end
							end)
						end
						return
					end
				end
				lib.notify({ id = 'component_invalid', type = 'error', description = locale('component_invalid', label) })
			elseif data.allowArmed then
				useItem(data)
            else
                return lib.notify({ id = 'cannot_perform', type = 'error', description = locale('cannot_perform') })
			end
		elseif not data.ammo and not data.component then
			useItem(data)
		end
    end
end
exports('useSlot', useSlot)

---Mantém `ammo` / `ammoInClip` da arma equipada atualizados no servidor (e por isso no inventário/hotbar) em qualquer
---situação: disparar, recarregar com R, trocar de carregador... Só envia quando os valores ficam estáveis (sem disparar
---nem recarregar) e mudaram desde o último envio.
CreateThread(function()
	local sentSlot, sentClip, sentTotal
	local pendClip, pendTotal, pendCount = nil, nil, 0

	while true do
		local weapon = currentWeapon

		if GridConfig.Ammo.enabled and weapon and weapon.timer and weapon.ammo and weapon.metadata.ammo and not usingItem then
			Wait(150)

			local ped = cache.ped
			local hash = weapon.hash

			if currentWeapon == weapon and GetSelectedPedWeapon(ped) == hash then
				if sentSlot ~= weapon.slot then
					sentSlot, sentClip, sentTotal = weapon.slot, weapon.metadata.ammoInClip, weapon.metadata.ammo
					pendClip, pendTotal, pendCount = nil, nil, 0
				end

				local _, clip = GetAmmoInClip(ped, hash)
				local total = GetAmmoInPedWeapon(ped, hash)

				if IsPedShooting(ped) or IsPedReloading(ped) then
					pendCount = 0
				elseif clip ~= sentClip or total ~= sentTotal then
					if clip == pendClip and total == pendTotal then
						pendCount += 1
					else
						pendClip, pendTotal, pendCount = clip, total, 1
					end

					if pendCount >= 2 then
						-- o total só desce (balas gastas); o carregador pode subir ao recarregar
						if total < (weapon.metadata.ammo or 0) then weapon.metadata.ammo = total end

						weapon.metadata.ammoInClip = math.min(clip, weapon.metadata.ammo or clip)

						TriggerServerEvent('ox_inventory:updateWeapon', 'ammo', weapon.metadata.ammo, weapon.slot, nil, clip)

						sentClip, sentTotal = clip, total
						pendClip, pendTotal, pendCount = nil, nil, 0
					end
				end
			end
		else
			sentSlot = nil
			Wait(500)
		end
	end
end)

---@param id number
---@param slot number
local function useButton(id, slot)
	if PlayerData.loaded and not invBusy then
		local item = PlayerData.inventory[slot]
		if not item then return end

		local data = Items[item.name]
		local buttons = data?.buttons

		if buttons and buttons[id]?.action then
			buttons[id].action(slot)
		end
	end
end

local function openNearbyInventory() client.openInventory('player') end

exports('openNearbyInventory', openNearbyInventory)

local currentInstance
local playerCoords
local Shops = require 'modules.shops.client'

---@todo remove or replace when the bridge module gets restructured
function OnPlayerData(key, val)
	if key ~= 'groups' and key ~= 'ped' and key ~= 'dead' then return end

	if key == 'groups' then
		Inventory.Stashes()
		Inventory.Evidence()
		Shops.refreshShops()
	elseif not active then
		return
	elseif key == 'dead' and val then
		currentWeapon = Weapon.Disarm(currentWeapon)
		client.closeInventory()
	end

	if active then Utils.WeaponWheel() end
end

-- People consistently ignore errors when one of the "modules" failed to load
if not Utils or not Weapon or not Items or not Inventory then return end

local invHotkeys = false

---@type function?
local function registerCommands()
	if client.enablestealcommand then
		RegisterCommand('steal', openNearbyInventory, false)
	end

	local function openGlovebox(vehicle)
		if not IsPedInAnyVehicle(playerPed, false) or not NetworkGetEntityIsNetworked(vehicle) then return end

		if IsEntityDead(vehicle) then return end

		local vehicleHash = GetEntityModel(vehicle)
		local vehicleClass = GetVehicleClass(vehicle)
		local checkVehicle = Vehicles.Storage[vehicleHash]

		-- No storage or no glovebox
		if (checkVehicle == 0 or checkVehicle == 2) or (not Vehicles.glovebox[vehicleClass] and not Vehicles.glovebox.models[vehicleHash]) then return end

		local isOpen = client.openInventory('glovebox', { netid = NetworkGetNetworkIdFromEntity(vehicle) })

		if isOpen then
			currentInventory.entity = vehicle
		end
	end

	local primary = lib.addKeybind({
		name = 'inv',
		description = locale('open_player_inventory'),
		defaultKey = client.keys[1],
		onPressed = function()
			if not active then return end

			if invOpen then
				return client.closeInventory()
			end

			-- outro ecrã aberto (painel da squad, stand, chat...): a tecla é dele
			if IsNuiFocused() then return end

			-- também dentro de veículos: na Ruína não há porta-luvas nem mala dos carros
			return client.openInventory()
		end
	})

	lib.addKeybind({
		name = 'inv2',
		description = locale('open_secondary_inventory'),
		defaultKey = client.keys[2],
		onPressed = function(self)
			-- na Ruína não se abrem malas de carros nem caixotes; esta tecla só fecha
			if not active or not invOpen and not StashTarget then return end

            if primary:getCurrentKey() == self:getCurrentKey() then
                return warn(("secondary inventory keybind '%s' disabled (keybind cannot match primary inventory keybind)"):format(self:getCurrentKey()))
            end

			if invOpen then
				return client.closeInventory()
			end

			if invBusy or not canOpenInventory() then
				return lib.notify({ id = 'inventory_player_access', type = 'error', description = locale('inventory_player_access') })
			end

			if StashTarget then
				return client.openInventory('stash', StashTarget)
			end

			if cache.vehicle then
				return openGlovebox(cache.vehicle)
			end

			local entity, entityType = Utils.Raycast(2|16)

			if not entity then return end

			if not shared.target and entityType == 3 then
				local model = GetEntityModel(entity)

				if Inventory.Dumpsters:includes(model) then
					return Inventory.OpenDumpster(entity)
				end
			end

			if entityType ~= 2 then return end

			Inventory.OpenTrunk(entity)
		end
	})

	lib.addKeybind({
		name = 'reloadweapon',
		description = locale('reload_weapon'),
		defaultKey = 'r',
		onPressed = function(self)
			if not active or GridConfig.Ammo.infinite or not currentWeapon or EnableWeaponWheel or not canUseItem(true) then return end

			if currentWeapon.ammo then
				if currentWeapon.metadata.durability > 0 then
					-- munições na arma: o R do GTA recarrega com as que lá estão; sem reserva, mete um carregador
					if GridConfig.Ammo.enabled then
						local _, inClip = GetAmmoInClip(cache.ped, currentWeapon.hash)

						if GetAmmoInPedWeapon(cache.ped, currentWeapon.hash) > inClip then return end

						for name, clip in pairs(GridConfig.Ammo.clips) do
							local clipSlot = (clip.ammo == 'any' or clip.ammo == currentWeapon.ammo) and Inventory.GetSlotIdWithItem(name)

							if clipSlot then return useSlot(clipSlot) end
						end

						return
					end

					local slotId = Inventory.GetSlotIdWithItem(currentWeapon.ammo, { type = currentWeapon.metadata.specialAmmo }, false)

					if slotId then
						useSlot(slotId)
					end
				else
					lib.notify({ id = 'no_durability', type = 'error', description = locale('no_durability', currentWeapon.label) })
				end
			end
		end
	})

	lib.addKeybind({
		name = 'hotbar',
		description = locale('disable_hotbar'),
		defaultKey = client.keys[3],
		onPressed = function()
			if not active or EnableWeaponWheel or not invHotkeys or IsNuiFocused() then return end
			SendNUIMessage({ action = 'toggleHotbar' })
		end
	})

	for i = 1, 5 do
		lib.addKeybind({
			name = ('hotkey%s'):format(i),
			description = locale('use_hotbar', i),
			defaultKey = tostring(i),
			onPressed = function()
				if not active or invOpen or EnableWeaponWheel or not invHotkeys or IsNuiFocused() then return end
				useSlot(hotbarSlot(i))
			end
		})
	end

	registerCommands = nil
end

function client.closeInventory()
	if not client.interval then return end

	if menuPromise then
		local p = menuPromise
		menuPromise, menuData = nil, nil
		p:resolve(nil)
	end

	if garagePromise then
		local p = garagePromise
		garagePromise, garageData = nil, nil
		p:resolve(nil)
	end

	if marketPromise then
		local p = marketPromise
		marketPromise, marketData = nil, nil
		p:resolve(nil)
	end

	if bankPromise then
		local p = bankPromise
		bankPromise, bankData = nil, nil
		TriggerServerEvent('ox_inventory:bankClosed')
		p:resolve(nil)
	end

	if invOpen then
		invOpen = nil
		SetNuiFocus(false, false)
		SetNuiFocusKeepInput(false)
		Utils.blurOut()
		closeTrunk()
		SendNUIMessage({ action = 'closeInventory' })
		SetInterval(client.interval, 200)
		Wait(200)

		if invOpen ~= nil then return end

		TriggerServerEvent('ox_inventory:closeInventory')

		currentInventory = defaultInventory
		client.player:set('invOpen', false)
		defaultInventory.coords = nil
	end
end

RegisterNetEvent('ox_inventory:closeInventory', client.closeInventory)
exports('closeInventory', client.closeInventory)
exports('closeMenu', client.closeInventory)

---@param menu table
local function showMenu(menu)
	menuData = menu
	currentInventory = buildMenuInventory(menu)
	SendNUIMessage({ action = 'setupInventory', data = { rightInventory = currentInventory } })
end

---Abre um menu de botões no inventário e devolve o valor da opção escolhida (nil se fechado sem escolher).
---@param data { id?: string, label?: string, options: table[] }
---  option: { label, value?, description?, icon?, disabled?, menu? (submenu), onSelect?(value, option), event?, serverEvent?, args? }
---@return any value
local function openMenu(data)
	if type(data) ~= 'table' or type(data.options) ~= 'table' or #data.options == 0 then return end

	if invOpen and currentInventory.type ~= 'menu' then client.closeInventory() end

	-- um menu já aberto (ex.: outro script) é substituído e devolve nil a quem o abriu
	if menuPromise then
		local old = menuPromise
		menuPromise = nil
		old:resolve(nil)
	end

	local p = promise.new()
	menuPromise = p

	if invOpen and currentInventory.type == 'menu' then
		showMenu(data)
	else
		menuData = data
		client.openInventory('menu', data)

		if currentInventory.type ~= 'menu' and menuPromise == p then
			menuPromise, menuData = nil, nil
			p:resolve(nil)
		end
	end

	return Citizen.Await(p)
end

exports('openMenu', openMenu)

RegisterNUICallback('menuSelect', function(data, cb)
	cb(true)

	if not menuData or currentInventory.type ~= 'menu' then return end

	local option = menuData.options[tonumber(data.index)]

	if not option or option.disabled or option.readOnly then return end

	-- "Voltar" (adicionado automaticamente nos submenus)
	if option._back then return showMenu(option._back) end

	-- submenu: mostra outras opções sem fechar; o openMenu original continua à espera de uma escolha final
	if type(option.menu) == 'table' and type(option.menu.options) == 'table' then
		local sub = { id = option.menu.id or menuData.id, label = option.menu.label or option.label, options = {} }

		for i, o in ipairs(option.menu.options) do sub.options[i] = o end

		sub.options[#sub.options + 1] = { label = locale('ui_back'), _back = menuData }

		return showMenu(sub)
	end

	local value = option.value
	if value == nil then value = tonumber(data.index) end

	local p = menuPromise
	menuPromise, menuData = nil, nil

	-- quem abriu vai mostrar outro menu a seguir: o painel fica aberto
	if option.keepOpen then
		if p then p:resolve(value) end

		return
	end

	client.closeInventory()

	if p then p:resolve(value) end

	CreateThread(function()
		if option.onSelect then option.onSelect(value, option) end
		if option.event then TriggerEvent(option.event, table.unpack(option.args or {})) end
		if option.serverEvent then TriggerServerEvent(option.serverEvent, table.unpack(option.args or {})) end
	end)
end)

---Abre a lista de veículos no inventário. Devolve o id do veículo escolhido (nil se fechar sem escolher).
---@param data { label?: string, isPound?: boolean, vehicles?: table[], favorites?: table[], onSelect?: fun(id: string), onFavorite?: fun(id: string), onAlias?: fun(id: string, alias: string), keepOpen?: boolean }
---@return string? id
local function openGarage(data)
	if type(data) ~= 'table' then return end

	if invOpen and currentInventory.type ~= 'garage' then client.closeInventory() end

	if garagePromise then
		local old = garagePromise
		garagePromise = nil
		old:resolve(nil)
	end

	local p = promise.new()
	garagePromise = p
	garageData = data

	if invOpen and currentInventory.type == 'garage' then
		currentInventory = buildGarageInventory(data)
		SendNUIMessage({ action = 'setupInventory', data = { rightInventory = currentInventory } })
	else
		client.openInventory('garage', data)

		if currentInventory.type ~= 'garage' and garagePromise == p then
			garagePromise, garageData = nil, nil
			p:resolve(nil)
		end
	end

	return Citizen.Await(p)
end

exports('openGarage', openGarage)

-- (elements, favorites, title, isPound, onSelect, onFavorite, onAlias)
AddEventHandler('ox_inventory:garage', function(elements, favorites, title, isPound, onSelect, onFavorite, onAlias)
	CreateThread(function()
		openGarage({ list = elements, favorites = favorites, label = title, isPound = isPound, onSelect = onSelect, onFavorite = onFavorite, onAlias = onAlias })
	end)
end)

---Atualiza a lista de uma garagem já aberta (depois de favoritar ou mudar o nome).
---@param data table
local function updateGarage(data)
	if not garageData or currentInventory.type ~= 'garage' then return end

	for k, v in pairs(data) do
		if k == 'vehicles' or k == 'list' or k == 'favorites' or k == 'isPound' then garageData[k] = v end
	end

	if data.list and not data.vehicles then garageData.vehicles = nil end

	currentInventory = buildGarageInventory(garageData)
	SendNUIMessage({ action = 'setupInventory', data = { rightInventory = currentInventory } })
end

exports('updateGarage', updateGarage)

AddEventHandler('ox_inventory:updateGarage', function(elements, favorites, isPound)
	updateGarage({ list = elements, favorites = favorites, isPound = isPound })
end)

---Abre o banco no inventário. `data.state` é o estado devolvido por `ox_inventory:bank:open`.
---@param data { state: table, origin: table, label?: string }
local function openBank(data)
	if type(data) ~= 'table' or type(data.state) ~= 'table' then return end

	if invOpen and currentInventory.type ~= 'bank' then client.closeInventory() end

	if bankPromise then
		local old = bankPromise
		bankPromise = nil
		old:resolve(nil)
	end

	local p = promise.new()
	bankPromise = p
	bankData = data

	if invOpen and currentInventory.type == 'bank' then
		currentInventory = buildBankInventory(data)
		SendNUIMessage({ action = 'setupInventory', data = { rightInventory = currentInventory } })
	else
		client.openInventory('bank', data)

		if currentInventory.type ~= 'bank' and bankPromise == p then
			bankPromise, bankData = nil, nil
			TriggerServerEvent('ox_inventory:bankClosed')
			p:resolve(nil)
		end
	end

	return Citizen.Await(p)
end

exports('openBank', openBank)

---Abre o marketplace no inventário. O estado e as ações são de quem o abre.
---@param data { state: table, label?: string, onAction: fun(action: string, a: any, b: any): boolean, string?, table? }
local function openMarket(data)
	if type(data) ~= 'table' or type(data.state) ~= 'table' or not data.onAction then return end

	if invOpen and currentInventory.type ~= 'market' then client.closeInventory() end

	if marketPromise then
		local old = marketPromise
		marketPromise = nil
		old:resolve(nil)
	end

	local p = promise.new()
	marketPromise = p
	marketData = data

	if invOpen and currentInventory.type == 'market' then
		currentInventory = buildMarketInventory(data)
		SendNUIMessage({ action = 'setupInventory', data = { rightInventory = currentInventory } })
	else
		client.openInventory('market', data)

		if currentInventory.type ~= 'market' and marketPromise == p then
			marketPromise, marketData = nil, nil
			p:resolve(nil)
		end
	end

	return Citizen.Await(p)
end

exports('openMarket', openMarket)

---Atualiza o marketplace, se estiver aberto.
---@param state table
exports('updateMarket', function(state)
	if not marketData or currentInventory.type ~= 'market' then return end

	marketData.state = state
	currentInventory = buildMarketInventory(marketData)
	SendNUIMessage({ action = 'setupInventory', data = { rightInventory = currentInventory } })
end)

local marketBusy = false

---Executa uma operação do marketplace e devolve ao painel { ok, message, state }.
RegisterNUICallback('marketAction', function(data, cb)
	if marketBusy or not marketData or currentInventory.type ~= 'market' then return cb({ ok = false }) end

	marketBusy = true

	local called, ok, message, state = pcall(marketData.onAction, data.action, data.a, data.b)

	marketBusy = false

	cb({ ok = called and ok or false, message = called and message or nil, state = called and state or nil })
end)

local bankBusy = false

---Executa uma operação no servidor e devolve ao painel { ok, message, state }.
local function bankCall(name, ...)
	if bankBusy or not bankData or currentInventory.type ~= 'bank' then return { ok = false } end

	bankBusy = true

	local ok, key, state = lib.callback.await(name, false, ...)

	bankBusy = false

	return { ok = ok and true or false, message = key and locale(key) or nil, state = state }
end

RegisterNUICallback('bankAction', function(data, cb)
	cb(bankCall('ox_inventory:bank:do', data.action, data.account, data.amount, data.target, data.note))
end)

RegisterNUICallback('bankRefresh', function(_, cb)
	if not bankData or currentInventory.type ~= 'bank' then return cb({ ok = false }) end

	local state, key = lib.callback.await('ox_inventory:bank:refresh', false)

	cb({ ok = state ~= nil, state = state, message = key and locale(key) or nil })
end)

RegisterNUICallback('bankGrant', function(data, cb)
	cb(bankCall('ox_inventory:bank:grant', data.target))
end)

RegisterNUICallback('bankRevoke', function(data, cb)
	cb(bankCall('ox_inventory:bank:revoke', data.owner, data.guest))
end)

RegisterNetEvent('ox_inventory:bankNotice', function(key, amount, from)
	lib.notify({ type = 'success', description = locale(key, amount, from) })
end)

RegisterNUICallback('garageSelect', function(data, cb)
	cb(true)

	if not garageData or currentInventory.type ~= 'garage' then return end

	local id = tostring(data.id)
	local info = garageData
	local p = garagePromise

	if not info.keepOpen then
		garagePromise, garageData = nil, nil
		client.closeInventory()
	end

	if p and not info.keepOpen then p:resolve(id) end

	if info.onSelect then
		CreateThread(function() info.onSelect(tonumber(id) or id) end)
	end
end)

RegisterNUICallback('garageFavorite', function(data, cb)
	cb(true)

	if not garageData or currentInventory.type ~= 'garage' or not garageData.onFavorite then return end

	local id = tostring(data.id)

	CreateThread(function() garageData.onFavorite(tonumber(id) or id) end)
end)

RegisterNUICallback('garageAlias', function(data, cb)
	cb(true)

	if not garageData or currentInventory.type ~= 'garage' or not garageData.onAlias then return end

	local id = tostring(data.id)
	local alias = type(data.alias) == 'string' and data.alias:sub(1, 16) or ''

	CreateThread(function() garageData.onAlias(tonumber(id) or id, alias) end)
end)

RegisterNUICallback('garageTrunk', function(data, cb)
	cb(true)

	if currentInventory.type ~= 'garage' or type(data.plate) ~= 'string' then return end

	local items = lib.callback.await('ox_inventory:garageTrunk', false, data.plate) or {}

	SendNUIMessage({ action = 'garageTrunk', data = { id = tostring(data.id), items = items } })
end)

---@param data updateSlot[]
---@param weight number
local function updateInventory(data, weight)
	local changes = {}
    ---@type table<string, number>
	local itemCount = {}

	for i = 1, #data do
		local v = data[i]

		if not v.inventory or v.inventory == cache.serverId then
			v.inventory = 'player'
			local item = v.item

			if currentWeapon?.slot == item?.slot then
                if item.metadata then
				    currentWeapon.metadata = item.metadata
				    TriggerEvent('ox_inventory:currentWeapon', currentWeapon)
                else
                    currentWeapon = Weapon.Disarm(currentWeapon, true)
                end
			end

			local curItem = PlayerData.inventory[item.slot]

			if curItem and curItem.name then
				itemCount[curItem.name] = (itemCount[curItem.name] or 0) - curItem.count
			end

			if item.count then
				itemCount[item.name] = (itemCount[item.name] or 0) + item.count
			end

			changes[item.slot] = item.count and item or false
			if not item.count then item.name = nil end
			PlayerData.inventory[item.slot] = item.name and item or nil
		end
	end

	SendNUIMessage({ action = 'refreshSlots', data = { items = data, itemCount = itemCount} })

    if weight ~= PlayerData.weight then client.setPlayerData('weight', weight) end

	for itemName, count in pairs(itemCount) do
		local item = Items(itemName)

        if item then
            item.count += count

            TriggerEvent('ox_inventory:itemCount', item.name, item.count)

            if count < 0 then
                if shared.framework == 'esx' then
                    TriggerEvent('esx:removeInventoryItem', item.name, item.count)
                end

                if item.client?.remove then
                    item.client.remove(item.count)
                end
            elseif count > 0 then
                if shared.framework == 'esx' then
                    TriggerEvent('esx:addInventoryItem', item.name, item.count)
                end

                if item.client?.add then
                    item.client.add(item.count)
                end
            end
        end
	end

	client.setPlayerData('inventory', PlayerData.inventory)
	TriggerEvent('ox_inventory:updateInventory', changes)
end

RegisterNetEvent('ox_inventory:updateSlots', function(items, weights)
	if source ~= '' and next(items) then updateInventory(items, weights) end
end)

RegisterNetEvent('ox_inventory:inventoryReturned', function(data)
	if source == '' then return end
	if currentWeapon then currentWeapon = Weapon.Disarm(currentWeapon) end

	lib.notify({ description = locale('items_returned') })
	client.closeInventory()

	local num, items = 0, {}

	for _, slotData in pairs(data[1]) do
		num += 1
		items[num] = { item = slotData, inventory = cache.serverId }
	end

	updateInventory(items, data[3])
end)

RegisterNetEvent('ox_inventory:inventoryConfiscated', function(message)
	if source == '' then return end
	if message then lib.notify({ description = locale('items_confiscated') }) end
	if currentWeapon then currentWeapon = Weapon.Disarm(currentWeapon) end

	client.closeInventory()

	local num, items = 0, {}

	for slot in pairs(PlayerData.inventory) do
		num += 1
		items[num] = { item = { slot = slot }, inventory = cache.serverId }
	end

	updateInventory(items, 0)
end)


---Mostra a ajuda "Pressiona E para interagir" (ESX.ShowHelpNotification) e abre o drop com o E.
---@param point CPoint
local function nearbyDrop(point)
	if not active or point.instance and point.instance ~= currentInstance then return end

	-- sem objeto físico no chão, desenha o marcador
	if not point.entity then
		DrawMarker(client.dropmarker.type, point.coords.x, point.coords.y, point.coords.z, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, client.dropmarker.scale[1], client.dropmarker.scale[2], client.dropmarker.scale[3],
		---@diagnostic disable-next-line: param-type-mismatch
		client.dropmarker.colour[1], client.dropmarker.colour[2], client.dropmarker.colour[3], 222, false, false, 0, true, false, false, false)
	end

	if not point.isClosest or point.currentDistance >= 1.2 or invOpen ~= false or cache.vehicle then return end

	Utils.showHelp(locale('drop_interact'))

	if IsControlJustReleased(0, 38) then
		CreateThread(function()
			client.openInventory('drop', { id = point.invId })
		end)
	end
end

---@param point CPoint
local function onEnterDrop(point)
	if not point.instance or point.instance == currentInstance and not point.entity then
		local model = point.model or client.dropmodel

        -- Prevent breaking inventory on invalid point.model instead use default client.dropmodel
        if not IsModelValid(model) and not IsModelInCdimage(model) then
            model = client.dropmodel
        end
		lib.requestModel(model)

		local entity = CreateObject(model, point.coords.x, point.coords.y, point.coords.z, false, true, true)

		SetModelAsNoLongerNeeded(model)
		PlaceObjectOnGroundProperly(entity)
		FreezeEntityPosition(entity, true)
		SetEntityCollision(entity, false, true)

		point.entity = entity
	end
end

local function onExitDrop(point)
	local entity = point.entity

	if entity then
		Utils.DeleteEntity(entity)
		point.entity = nil
	end
end

local function createDrop(dropId, data)
	local point = lib.points.new({
		coords = data.coords,
		distance = 16,
		invId = dropId,
		instance = data.instance,
		model = data.model
	})

	if point.model or client.dropprops then
		point.distance = 30
		point.onEnter = onEnterDrop
		point.onExit = onExitDrop
	end

	point.nearby = nearbyDrop

	client.drops[dropId] = point
end

RegisterNetEvent('ox_inventory:createDrop', function(dropId, data, owner, slot)
	if client.drops then
		createDrop(dropId, data)
	end

	if owner == cache.serverId then
		if currentWeapon?.slot == slot then
			currentWeapon = Weapon.Disarm(currentWeapon)
		end

		if invOpen and #(GetEntityCoords(playerPed) - data.coords) <= 1 then
			if not cache.vehicle then
				client.openInventory('drop', dropId)
			else
				SendNUIMessage({
					action = 'setupInventory',
					data = { rightInventory = currentInventory }
				})
			end
		end
	end
end)

RegisterNetEvent('ox_inventory:removeDrop', function(dropId)
	if client.drops then
		local point = client.drops[dropId]

		if point then
			client.drops[dropId] = nil
			point:remove()

			if point.entity then Utils.DeleteEntity(point.entity) end
		end
	end
end)

---@type function?
local function setStateBagHandler(stateId)
	AddStateBagChangeHandler('invOpen', stateId, function(_, _, value)
		invOpen = value
	end)

	AddStateBagChangeHandler('invBusy', stateId, function(_, _, value)
		invBusy = value
	end)

    AddStateBagChangeHandler('canUseWeapons', stateId, function(_, _, value)
        if not value and currentWeapon then
            currentWeapon = Weapon.Disarm(currentWeapon)
        end
    end)

	AddStateBagChangeHandler('instance', stateId, function(_, _, value)
		currentInstance = value

		if client.drops then
			-- Iterate over known drops and remove any points in a different instance (ignoring no instance)
			for dropId, point in pairs(client.drops) do
				if point.instance then
					if point.entity then
						Utils.DeleteEntity(point.entity)
						point.entity = nil
					end

					point:remove()

					if point.instance == value then
						-- Recreate the drop using data from the old point
						createDrop(dropId, point)
					end
				end
			end
		end
	end)

	AddStateBagChangeHandler('dead', stateId, function(_, _, value)
		if active then Utils.WeaponWheel() end
		PlayerData.dead = value
	end)

	AddStateBagChangeHandler('invHotkeys', stateId, function(_, _, value)
		invHotkeys = value
	end)

	setStateBagHandler = nil
end

RegisterNetEvent('txcl:heal', function()
    if source == '' then return end

    PlayerData.dead = false
end)

lib.onCache('seat', function(seat)
	if not active then return end

	if seat then
		local hasWeapon = GetCurrentPedVehicleWeapon(cache.ped)

		if hasWeapon then
			return Utils.WeaponWheel(true)
		end
	end

	Utils.WeaponWheel(false)
end)

lib.onCache('vehicle', function()
	if invOpen and (not currentInventory.entity or currentInventory.entity == cache.vehicle) then
		return client.closeInventory()
	end
end)

---Aplica o estado (ligado ou desligado). Corre quando o pvp o muda e quando o inventário acaba de carregar.
local function applyActive()
	if not PlayerData.loaded then return end

	if active then
		PlayerData.dead = IsPedFatallyInjured(PlayerPedId())
		Utils.WeaponWheel(false, true)
	else
		if currentWeapon then currentWeapon = Weapon.Disarm(currentWeapon, true) end
		if invOpen then CreateThread(client.closeInventory) end
		SendNUIMessage({ action = 'closeInventory' })
		Utils.WeaponWheel(true, true)
	end

	client.player:setr('invBusy', not active)
	client.player:set('invHotkeys', active)
	client.player:set('canUseWeapons', active)
end

---@type string? recurso que ligou o inventário
local activeOwner

---@param state boolean
exports('setActive', function(state)
	activeOwner = GetInvokingResource()
	active = state == true
	client.active = active
	applyActive()
end)

AddEventHandler('onClientResourceStop', function(resourceName)
	if active and resourceName == activeOwner then
		active, client.active = false, false
		applyActive()
	end
end)

RegisterNetEvent('ox_inventory:setPlayerInventory', function(currentDrops, inventory, weight, player, grid)
	CreateThread(function() Wait(500) loadHotbar() end)
	if source == '' then return end

    ---@class PlayerData
    ---@field inventory table<number, SlotWithItem?>
    ---@field weight number
    ---@field groups table<string, number>
	PlayerData = player
	PlayerData.gridW, PlayerData.gridH = grid and grid[1] or 5, grid and grid[2] or 4
	PlayerData.id = cache.playerId
	PlayerData.source = cache.serverId
    PlayerData.maxWeight = shared.playerweight

	setmetatable(PlayerData, {
		__index = function(self, key)
			if key == 'ped' then
				return PlayerPedId()
			end
		end
	})

	if setStateBagHandler then setStateBagHandler(('player:%s'):format(cache.serverId)) end

	local ItemData = table.create(0, #Items)

	for _, v in pairs(Items --[[@as table<string, OxClientItem>]]) do
		local buttons = v.buttons and {} or nil

		if buttons then
			for i = 1, #v.buttons do
				buttons[i] = {label = v.buttons[i].label, group = v.buttons[i].group}
			end
		end

		ItemData[v.name] = {
			size = v.size,
			canRotate = GridConfig.Grid.enabled and GridConfig.Grid.allowRotation and v.rotate ~= false and v.size ~= nil and v.size[1] ~= v.size[2] or false,
			label = v.label,
			stack = v.stack,
			close = v.close,
			count = 0,
			description = v.description,
			buttons = buttons,
			ammoName = v.ammoname,
			image = v.client?.image,
			editable = v.editable or nil,
			limit = v.limit,
			clip = v.clip,
		}
	end

	for _, data in pairs(inventory) do
		local item = Items[data.name]

		if item then
			item.count += data.count
			ItemData[data.name].count += data.count
			local add = item.client?.add

			if add then
				add(item.count)
			end
		end
	end

	local phone = Items.phone

	if phone and phone.count < 1 then
		pcall(function()
			return exports.npwd:setPhoneDisabled(true)
		end)
	end

	client.setPlayerData('inventory', inventory)
	client.setPlayerData('weight', weight)
	currentWeapon = nil
	if active then Weapon.ClearAll() end

	local uiLocales = {}
	local locales = lib.getLocales()

	for k, v in pairs(locales) do
		if k:find('^ui_')then
			uiLocales[k] = v
		end
	end

	uiLocales['$'] = locales['$']
	uiLocales.ammo_type = locales.ammo_type

	client.drops = currentDrops

	for dropId, data in pairs(currentDrops) do
		createDrop(dropId, data)
	end

	---@param point CPoint
	local function nearbyLicense(point)
		---@diagnostic disable-next-line: param-type-mismatch
		DrawMarker(2, point.coords.x, point.coords.y, point.coords.z, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.3, 0.2, 0.15, 30, 150, 30, 222, false, false, 0, true, false, false, false)

		if point.isClosest and point.currentDistance < 1.2 then
			Utils.showHelp(point.message)

			if IsControlJustReleased(0, 38) then
				lib.callback('ox_inventory:buyLicense', 1000, function(success, message)
					if success ~= nil then
						lib.notify({
							id = message,
							type = success == false and 'error' or 'success',
							description = locale(message, locale('license', point.type:gsub("^%l", string.upper)))
						})
					end
				end, point.invId)
			end
		end
	end

	for id, data in pairs(lib.load('data.licenses') or {}) do
		lib.points.new({
			coords = data.coords,
			distance = 16,
			inv = 'license',
			type = data.name,
			price = data.price,
			invId = id,
			nearby = nearbyLicense,
			message = ('**%s**  \n%s'):format(locale('purchase_license', data.name), locale('interact_prompt', GetControlInstructionalButton(0, 38, true):sub(3)))
		})
	end

	while not client.uiLoaded do Wait(50) end

	SendNUIMessage({
		action = 'init',
		data = {
			locale = uiLocales,
			items = ItemData,
			leftInventory = {
				id = cache.playerId,
				slots = PlayerData.gridW * PlayerData.gridH,
				gridW = PlayerData.gridW,
				gridH = PlayerData.gridH,
				items = PlayerData.inventory,
				maxWeight = shared.playerweight,
			},
			grid = {
				enabled = GridConfig.Grid.enabled,
				allowRotation = GridConfig.Grid.allowRotation,
				weightEnabled = not GridConfig.Limits.ignoreWeight,
				contextMenu = GridConfig.UI.contextMenu,
				tooltip = GridConfig.UI.tooltip,
				weaponPanel = GridConfig.UI.weaponPanel,
				ammoEnabled = GridConfig.Ammo.enabled and not GridConfig.Ammo.allowLooseAmmo,
				autoSort = GridConfig.AutoSort.enabled,
				autoSortRotation = GridConfig.AutoSort.allowRotation,
				metadata = GridConfig.Metadata,
			},
			imagepath = client.imagepath
		}
	})

	PlayerData.loaded = true

	if not client.disablesetupnotification then
		lib.notify({ description = locale('inventory_setup') })
	end

	Shops.refreshShops()
	Inventory.Stashes()
	Inventory.Evidence()

	if registerCommands then registerCommands() end

	TriggerEvent('ox_inventory:updateInventory', PlayerData.inventory)

	client.interval = SetInterval(function()
		if not active then return end

        local canSteal = canOpenTarget(playerPed)

        if canSteal ~= client.player:get('canSteal') then
            client.player:setr('canSteal', canSteal)
        end

		if invOpen == false then
			playerCoords = GetEntityCoords(playerPed)

			if currentWeapon and IsPedUsingActionMode(playerPed) then
				SetPedUsingActionMode(playerPed, false, -1, 'DEFAULT_ACTION')
			end

		elseif invOpen == true then
			if not canOpenInventory() then
				client.closeInventory()
			else
				playerCoords = GetEntityCoords(playerPed)

				if not currentInventory.ignoreSecurityChecks then
                    local maxDistance = (currentInventory.distance or currentInventory.type == 'stash' and 4.8 or 1.8) + 0.2

					if currentInventory.type == 'otherplayer' then
						local id = GetPlayerFromServerId(currentInventory.id --[[@as number]])
						local ped = GetPlayerPed(id)
						local pedCoords = GetEntityCoords(ped)

						if not id or #(playerCoords - pedCoords) > maxDistance or (not client.hasGroup(shared.police) and not Player(currentInventory.id).state.canSteal) then
							client.closeInventory()
							lib.notify({ id = 'inventory_lost_access', type = 'error', description = locale('inventory_lost_access') })
						else
							TaskTurnPedToFaceCoord(playerPed, pedCoords.x, pedCoords.y, pedCoords.z, 50)
						end

					elseif currentInventory.coords and (#(playerCoords - currentInventory.coords) > maxDistance or canSteal) then
						client.closeInventory()
						lib.notify({ id = 'inventory_lost_access', type = 'error', description = locale('inventory_lost_access') })
					end
				end
			end
		end

		if client.parachute and GetPedParachuteState(playerPed) ~= -1 then
			Utils.DeleteEntity(client.parachute[1])
			client.parachute = false
		end

		if EnableWeaponWheel then return end

		local weaponHash = GetSelectedPedWeapon(playerPed)

		if currentWeapon then
			if weaponHash ~= currentWeapon.hash and currentWeapon.timer then
				local weaponCount = Items[currentWeapon.name]?.count

				if weaponCount > 0 then
					SetCurrentPedWeapon(playerPed, currentWeapon.hash, true)
					if currentWeapon.metadata.ammo then SetAmmoInClip(playerPed, currentWeapon.hash, GridConfig.Ammo.enabled and math.min(currentWeapon.metadata.ammoInClip or currentWeapon.metadata.ammo, currentWeapon.metadata.ammo) or currentWeapon.metadata.ammo) end
					SetPedCurrentWeaponVisible(playerPed, true, false, false, false)

					weaponHash = GetSelectedPedWeapon(playerPed)
				end

				if weaponHash ~= currentWeapon.hash then
                    lib.print.info(('%s was forcibly unequipped (caused by game behaviour or another resource)'):format(currentWeapon.name))
					currentWeapon = Weapon.Disarm(currentWeapon, true)
				end
			end
		elseif client.weaponmismatch and not client.ignoreweapons[weaponHash] then
			local weaponType = GetWeapontypeGroup(weaponHash)

			if weaponType ~= 0 and weaponType ~= `GROUP_UNARMED` then
				Weapon.Disarm(currentWeapon, true)
			end
		end
	end, 200)

	local playerId = cache.playerId
	local EnableKeys = client.enablekeys
	local DisablePlayerVehicleRewards = DisablePlayerVehicleRewards
	local DisableAllControlActions = DisableAllControlActions
	local HideHudAndRadarThisFrame = HideHudAndRadarThisFrame
	local EnableControlAction = EnableControlAction
	local DisablePlayerFiring = DisablePlayerFiring
	local HudWeaponWheelIgnoreSelection = HudWeaponWheelIgnoreSelection
	local DisableControlAction = DisableControlAction
	local IsPedShooting = IsPedShooting
	local IsControlJustReleased = IsControlJustReleased

	client.tick = SetInterval(function()
		if not active then return end

		DisablePlayerVehicleRewards(playerId)

		if invOpen then
			DisableAllControlActions(0)
			HideHudAndRadarThisFrame()

			for i = 1, #EnableKeys do
				EnableControlAction(0, EnableKeys[i], true)
			end

			if currentInventory.type == 'drop' or currentInventory.type == 'newdrop' then
				EnableControlAction(0, 30, true)
				EnableControlAction(0, 31, true)
			end
		else
			if invBusy then
				DisableControlAction(0, 23, true)
				DisableControlAction(0, 36, true)
			end

			if usingItem or invOpen or IsPedCuffed(playerPed) then
				DisablePlayerFiring(playerId, true)
			end

			if not EnableWeaponWheel then
				HudWeaponWheelIgnoreSelection()
				DisableControlAction(0, 37, true)
			end

			if currentWeapon and currentWeapon.timer then
				DisableControlAction(0, 80, true)
				DisableControlAction(0, 140, true)

				if currentWeapon.metadata.durability <= 0 or not currentWeapon.timer then
					DisablePlayerFiring(playerId, true)
				elseif client.aimedfiring and not currentWeapon.melee and currentWeapon.group ~= `GROUP_PETROLCAN` and not IsPlayerFreeAiming(playerId) then
					DisablePlayerFiring(playerId, true)
				end

				local weaponAmmo = currentWeapon.metadata.ammo

				if not invBusy and currentWeapon.timer ~= 0 and currentWeapon.timer < GetGameTimer() then
					currentWeapon.timer = 0

					if weaponAmmo then
						local clip

						if GridConfig.Ammo.enabled and currentWeapon.ammo then
							_, clip = GetAmmoInClip(playerPed, currentWeapon.hash)
							currentWeapon.metadata.ammoInClip = clip
						end

						TriggerServerEvent('ox_inventory:updateWeapon', 'ammo', weaponAmmo, nil, nil, clip)

						if client.autoreload and not GridConfig.Ammo.enabled and currentWeapon.ammo and GetAmmoInPedWeapon(playerPed, currentWeapon.hash) == 0 then
							local slotId = Inventory.GetSlotIdWithItem(currentWeapon.ammo, { type = currentWeapon.metadata.specialAmmo }, false)

							if slotId then
								CreateThread(function() useSlot(slotId) end)
							end
						end

					elseif currentWeapon.metadata.durability then
						TriggerServerEvent('ox_inventory:updateWeapon', 'melee', currentWeapon.melee)
						currentWeapon.melee = 0
					end
				elseif weaponAmmo then
					if IsPedShooting(playerPed) then
						local currentAmmo
						local durabilityDrain = Items[currentWeapon.name].durability

						if currentWeapon.group == `GROUP_PETROLCAN` or currentWeapon.group == `GROUP_FIREEXTINGUISHER` then
							currentAmmo = weaponAmmo - durabilityDrain < 0 and 0 or weaponAmmo - durabilityDrain
							currentWeapon.metadata.durability = currentAmmo
							currentWeapon.metadata.ammo = (weaponAmmo < currentAmmo) and 0 or currentAmmo

							if currentAmmo <= 0 then
								SetPedInfiniteAmmo(playerPed, false, currentWeapon.hash)
							end
						else
							currentAmmo = GetAmmoInPedWeapon(playerPed, currentWeapon.hash)

							if currentAmmo < weaponAmmo then
								currentAmmo = (weaponAmmo < currentAmmo) and 0 or currentAmmo
								currentWeapon.metadata.ammo = currentAmmo
								currentWeapon.metadata.durability = currentWeapon.metadata.durability - (durabilityDrain * math.abs((weaponAmmo or 0.1) - currentAmmo))
							end
						end

						if currentAmmo <= 0 then
							if cache.vehicle then
								TaskSwapWeapon(playerPed, true)
							end

							currentWeapon.timer = GetGameTimer() + 200
						else currentWeapon.timer = GetGameTimer() + (GetWeaponTimeBetweenShots(currentWeapon.hash) * 1000) + 100 end
					end
				elseif currentWeapon.throwable then
					if not invBusy and IsControlPressed(0, 24) then
						invBusy = 1

						CreateThread(function()
							local weapon = currentWeapon

							while currentWeapon and (not IsPedWeaponReadyToShoot(cache.ped) or IsDisabledControlPressed(0, 24)) and GetSelectedPedWeapon(playerPed) == weapon.hash do
								Wait(0)
							end

							if GetSelectedPedWeapon(playerPed) == weapon.hash then Wait(700) end

							while IsPedPlantingBomb(playerPed) do Wait(0) end

							TriggerServerEvent('ox_inventory:updateWeapon', 'throw', nil, weapon.slot)
							client.player:setr('invBusy', false)

							currentWeapon = nil

							RemoveWeaponFromPed(playerPed, weapon.hash)
							TriggerEvent('ox_inventory:currentWeapon')
						end)
					end
				elseif currentWeapon.melee and IsControlJustReleased(0, 24) and IsPedPerformingMeleeAction(playerPed) then
					currentWeapon.melee += 1
					currentWeapon.timer = GetGameTimer() + 200
				end
			end
		end
	end)

	client.player:set('invOpen', false)
	applyActive()
	collectgarbage('collect')
end)

AddEventHandler('onResourceStop', function(resourceName)
	if shared.resource == resourceName then
		client.onLogout()
	end
end)

RegisterNetEvent('ox_inventory:viewInventory', function(left, right)
	if source == '' then return end

	if not active or not PlayerData.loaded then return TriggerServerEvent('ox_inventory:closeInventory') end

	client.player:set('invOpen', true)
	SetInterval(client.interval, 100)
	SetNuiFocus(true, true)
	SetNuiFocusKeepInput(true)
	closeTrunk()

	if client.screenblur then Utils.blurIn() end

	currentInventory = right or defaultInventory
	currentInventory.ignoreSecurityChecks = true
    currentInventory.type = 'inspect'
	left.items = PlayerData.inventory
	left.label = GetPlayerName(cache.playerId) or left.label
	normalizeLeft(left)
	left.groups = PlayerData.groups

	SendNUIMessage({
		action = 'setupInventory',
		data = {
			leftInventory = left,
			rightInventory = currentInventory
		}
	})
end)

---Roda um item no sítio. O servidor valida a posição final; a NUI só mostra o resultado.
RegisterNUICallback('rotateItem', function(data, cb)
	if not invOpen or invBusy or usingItem then return cb(false) end

	cb(lib.callback.await('ox_inventory:rotateItem', false, {
		type = data.type,
		slot = data.slot,
		rot = data.rot,
	}) and true or false)
end)

---Organiza automaticamente (servidor calcula e valida).
RegisterNUICallback('autoSort', function(data, cb)
	if not invOpen or invBusy or usingItem then return cb(false) end

	local ok, reason = lib.callback.await('ox_inventory:autoSort', false, { type = data.type })

	if ok then
		lib.notify({ id = 'inventory_sort', type = 'success', description = locale('sort_done') })
	else
		lib.notify({ id = 'inventory_sort', type = 'error', description = locale(reason or 'sort_failed') })
	end

	cb(ok and true or false)
end)

---Guarda a etiqueta/nota de um item (o servidor limita e limpa o texto).
RegisterNUICallback('setItemNote', function(data, cb)
	if not invOpen or invBusy or usingItem then return cb(false) end

	local ok, reason = lib.callback.await('ox_inventory:setItemNote', false, {
		type = data.type,
		slot = data.slot,
		label = data.label,
		description = data.description,
	})

	lib.notify({
		id = 'inventory_note',
		type = ok and 'success' or 'error',
		description = locale(ok and 'note_saved' or (reason or 'note_invalid')),
	})

	cb(ok and true or false)
end)

RegisterNUICallback('uiLoaded', function(_, cb)
	client.uiLoaded = true
	cb(1)
end)

RegisterNUICallback('getItemData', function(itemName, cb)
	cb(Items[itemName])
end)

RegisterNUICallback('removeComponent', function(data, cb)
	cb(1)

	if not currentWeapon then
		return TriggerServerEvent('ox_inventory:updateWeapon', 'component', data)
	end

	if data.slot ~= currentWeapon.slot then
		return lib.notify({ id = 'weapon_hand_wrong', type = 'error', description = locale('weapon_hand_wrong') })
	end

	local itemSlot = PlayerData.inventory[currentWeapon.slot]

    if not itemSlot then return end

	for _, component in pairs(Items[data.component].client.component) do
		if HasPedGotWeaponComponent(playerPed, currentWeapon.hash, component) then
			for k, v in pairs(itemSlot.metadata.components) do
				if v == data.component then
					local success = lib.callback.await('ox_inventory:updateWeapon', false, 'component', k)

					if success then
						RemoveWeaponComponentFromPed(playerPed, currentWeapon.hash, component)
						TriggerEvent('ox_inventory:updateWeaponComponent', 'removed', component, data.component)
					end

					break
				end
			end
		end
	end
end)

RegisterNUICallback('removeAmmo', function(slot, cb)
	cb(1)
	local slotData = PlayerData.inventory[slot]

	if not slotData or not slotData.metadata.ammo or slotData.metadata.ammo == 0 then return end

	local success = lib.callback.await('ox_inventory:removeAmmoFromWeapon', false, slot)

	if success and slot == currentWeapon?.slot then
		SetPedAmmo(playerPed, currentWeapon.hash, 0)
	end
end)

RegisterNUICallback('useItem', function(slot, cb)
	useSlot(slot --[[@as number]])
	cb(1)
end)

local function giveItemToTarget(serverId, slotId, count)
    if type(slotId) ~= 'number' then return TypeError('slotId', 'number', type(slotId)) end
    if count and type(count) ~= 'number' then return TypeError('count', 'number', type(count)) end

    if slotId == currentWeapon?.slot then
        currentWeapon = Weapon.Disarm(currentWeapon)
    end

    Utils.PlayAnim(0, 'mp_common', 'givetake1_a', 1.0, 1.0, 2000, 50, 0.0, 0, 0, 0)

    local notification = lib.callback.await('ox_inventory:giveItem', false, slotId, serverId, count or 0)

    if notification then
        lib.notify({ type = 'error', description = locale(table.unpack(notification)) })
    end
end

exports('giveItemToTarget', giveItemToTarget)

local function isGiveTargetValid(ped, coords)
    if cache.vehicle and GetVehiclePedIsIn(ped, false) == cache.vehicle then
        return true
    end

    local entity = Utils.Raycast(1|4|8|16, coords + vec3(0, 0, 0.5), 0.2)

    return entity == ped and IsEntityVisible(ped)
end

RegisterNUICallback('giveItem', function(data, cb)
	cb(1)

    if usingItem then return end

	if client.giveplayerlist then
		local coords = cache.vehicle and GetWorldPositionOfEntityBone(playerPed, 0) or GetEntityCoords(playerPed)

		local nearbyPlayers = lib.getNearbyPlayers(coords, 3.0)
        local nearbyCount = #nearbyPlayers

		if nearbyCount == 0 then return end

        if nearbyCount == 1 then
			local option = nearbyPlayers[1]

            if not isGiveTargetValid(option.ped, option.coords) then return end

            return giveItemToTarget(GetPlayerServerId(option.id), data.slot, data.count)
        end

        local giveList, n = {}, 0

		for i = 1, #nearbyPlayers do
			local option = nearbyPlayers[i]

            if isGiveTargetValid(option.ped, option.coords) then
				option.id = GetPlayerServerId(option.id)
				local playerName = Utils.getPlayerName(option.id)
                ---@diagnostic disable-next-line: inject-field
				option.label = playerName
				n += 1
				giveList[n] = option
			end
		end

        if n == 0 then return end

		lib.registerMenu({
			id = 'ox_inventory:givePlayerList',
			title = 'Give item',
			options = giveList,
		}, function(selected)
            giveItemToTarget(giveList[selected].id, data.slot, data.count)
        end)

		return lib.showMenu('ox_inventory:givePlayerList')
	end

    if cache.vehicle then
		local seats = GetVehicleMaxNumberOfPassengers(cache.vehicle) - 1

		if seats >= 0 then
			local passenger = GetPedInVehicleSeat(cache.vehicle, cache.seat - 2 * (cache.seat % 2) + 1)

			if passenger ~= 0 and IsEntityVisible(passenger) then
                return giveItemToTarget(GetPlayerServerId(NetworkGetPlayerIndexFromPed(passenger)), data.slot, data.count)
			end
		end

        return
	end

    local entity = Utils.Raycast(1|2|4|8|16, GetOffsetFromEntityInWorldCoords(cache.ped, 0.0, 3.0, 0.5), 0.2)

    if entity and IsPedAPlayer(entity) and IsEntityVisible(entity) and #(GetEntityCoords(playerPed, true) - GetEntityCoords(entity, true)) < 3.0 then
        return giveItemToTarget(GetPlayerServerId(NetworkGetPlayerIndexFromPed(entity)), data.slot, data.count)
    end
end)

RegisterNUICallback('useButton', function(data, cb)
	useButton(data.id, data.slot)
	cb(1)
end)

RegisterNUICallback('exit', function(_, cb)
	client.closeInventory()
	cb(1)
end)

RegisterNetEvent('ox_inventory:craftXp', function(info, leveledUp, jobLevel)
	if currentInventory?.type == 'crafting' then currentInventory.xp = info end

	SendNUIMessage({ action = 'craftXp', data = info })

	if leveledUp then
		lib.notify({ type = 'success', description = locale('craft_level_up', info.level) })
	end

	if jobLevel then
		lib.notify({ type = 'success', description = locale('craft_job_level_up', jobLevel) })
	end
end)

lib.callback.register('ox_inventory:startCrafting', function(id, recipe, duration)
	recipe = CraftingBenches[id].items[recipe]

	return lib.progressBar({
		label = locale('crafting_item', recipe.metadata?.label or Items[recipe.name].label),
		duration = duration or recipe.duration or 3000,
		canCancel = true,
		disable = {
			move = true,
			combat = true,
		},
		anim = {
			dict = 'anim@amb@clubhouse@tutorial@bkr_tut_ig3@',
			clip = 'machinic_loop_mechandplayer',
		}
	})
end)

local swapActive = false

---Synchronise and validate all item movement between the NUI and server.
RegisterNUICallback('swapItems', function(data, cb)
    if swapActive or not invOpen or invBusy or usingItem then return cb(false) end

    swapActive = true

	if data.toType == 'newdrop' then
		if cache.vehicle or IsPedFalling(playerPed) then
			swapActive = false
			return cb(false)
		end

		local coords = GetEntityCoords(playerPed)

		if IsEntityInWater(playerPed) then
			local destination = vec3(coords.x, coords.y, -200)
			local handle = StartShapeTestLosProbe(coords.x, coords.y, coords.z, destination.x, destination.y, destination.z, 511, cache.ped, 4)

			while true do
				Wait(0)
				local retval, hit, endCoords = GetShapeTestResult(handle)

				if retval ~= 1 then
					if not hit then return end

					data.coords = vec3(endCoords.x, endCoords.y, endCoords.z + 1.0)

					break
				end
			end
		else
			data.coords = coords
		end
    end

	if currentInstance then
		data.instance = currentInstance
	end

	if currentWeapon and data.fromType ~= data.toType then
		if (data.fromType == 'player' and data.fromSlot == currentWeapon.slot) or (data.toType == 'player' and data.toSlot == currentWeapon.slot) then
			currentWeapon = Weapon.Disarm(currentWeapon, true)
		end
	end

	local success, response, weaponSlot = lib.callback.await('ox_inventory:swapItems', false, data)
    swapActive = false

	cb(success or false)

	if success then
        if weaponSlot and currentWeapon then
            currentWeapon.slot = weaponSlot
        end

		if response then
			updateInventory(response.items, response.weight)
		end
	elseif response then
		if type(response) == 'table' then
			SendNUIMessage({ action = 'refreshSlots', data = { items = response } })
		else
			lib.notify({ type = 'error', description = locale(response) })
		end
	end
end)

RegisterNUICallback('buyItem', function(data, cb)
	---@type boolean, false | { [1]: number, [2]: SlotWithItem, [3]: SlotWithItem | false, [4]: number}, NotifyProps
	local response, data, message = lib.callback.await('ox_inventory:buyItem', 100, data)

	if data then
		updateInventory({
			{
				item = data[2],
				inventory = cache.serverId
			}
		}, data[4])

		if data[3] then
			SendNUIMessage({
				action = 'refreshSlots',
				data = {
					items = {
						{
							item = data[3],
							inventory = 'shop'
						}
					}
				}
			})
		end
	end

	if message then
		lib.notify(message)
	end

	cb(response)
end)

RegisterNUICallback('craftItem', function(data, cb)
	cb(true)

	local id, index = currentInventory.id, currentInventory.index

	-- O inventário fecha-se durante a barra de progresso e NÃO volta a abrir (nem ao terminar nem ao cancelar).
	-- Modo contínuo (Enter sobre o botão): repete até cancelares a barra ou faltarem materiais/espaço/nível.
	local total = data.auto and 200 or data.count

	for i = 1, total do
		local success, response = lib.callback.await('ox_inventory:craftItem', 200, id, index, data.fromSlot, data.toSlot)

		if not success then
			if response then
				if data.auto and i > 1 and response == 'craft_no_materials' then
					lib.notify({ type = 'inform', description = locale('craft_auto_done') })
				else
					lib.notify({ type = 'error', description = locale(response or 'cannot_perform') })
				end
			end

			break
		end
	end
end)

lib.callback.register('ox_inventory:getVehicleData', function(netid)
	local entity = NetworkGetEntityFromNetworkId(netid)

	if entity then
		return GetEntityModel(entity), GetVehicleClass(entity)
	end
end)

---Recarga automática: com o sistema de munição do Grid o GTA não recarrega sozinho (o ox_inventory desliga o
---auto-reload), por isso quando o carregador fica a 0 e a arma ainda tem balas guardadas, recarrega-se aqui.
CreateThread(function()
	while true do
		local wait = 500

		if currentWeapon and currentWeapon.ammo and GridConfig.Ammo.enabled and GridConfig.Ammo.autoReload ~= false then
			wait = 200

			local ped = cache.ped
			local hash = currentWeapon.hash

			if hash and not invBusy and not IsPedReloading(ped) and not IsPedDeadOrDying(ped, true) and GetSelectedPedWeapon(ped) == hash then
				local _, clip = GetAmmoInClip(ped, hash)

				if clip == 0 and GetAmmoInPedWeapon(ped, hash) > 0 then
					MakePedReload(ped)
				end
			end
		end

		Wait(wait)
	end
end)
