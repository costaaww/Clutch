if not lib then return end

---Camada genérica de roupa/outfits. O inventário só fala com esta interface; o que lê/aplica a aparência vem de um
---adapter (Clothing.adapter em data/grid.lua): 'default' (natives), 'illenium-appearance' ou 'fivem-appearance'.
---Para um sistema de roupa próprio, acrescente um adapter em `adapters` (ver formato abaixo) ou altere `Clothing.adapter`.
local GridConfig = require 'modules.grid.shared'
local cfg = GridConfig.Clothing

local Clothing = {}

local COMPONENTS = { 1, 3, 4, 5, 6, 7, 8, 9, 10, 11 } -- máscara, tronco, pernas, mochila, sapatos, acessórios, camisola, colete, decalques, casaco
local PROPS = { 0, 1, 2, 6, 7 } -- chapéu, óculos, orelhas, relógio, pulseira

---@class ClothingAdapter
---@field get fun(): table aparência atual (serializável)
---@field set fun(appearance: table) aplica uma aparência

---@type table<string, ClothingAdapter>
local adapters = {
    default = {
        get = function()
            local ped = cache.ped
            local data = { components = {}, props = {} }

            for i = 1, #COMPONENTS do
                local id = COMPONENTS[i]
                data.components[tostring(id)] = { GetPedDrawableVariation(ped, id), GetPedTextureVariation(ped, id) }
            end

            for i = 1, #PROPS do
                local id = PROPS[i]
                data.props[tostring(id)] = { GetPedPropIndex(ped, id), GetPedPropTextureIndex(ped, id) }
            end

            return data
        end,
        set = function(data)
            local ped = cache.ped

            for id, v in pairs(data.components or {}) do
                SetPedComponentVariation(ped, tonumber(id), v[1], v[2], 0)
            end

            for id, v in pairs(data.props or {}) do
                id = tonumber(id)
                if v[1] == -1 then ClearPedProp(ped, id) else SetPedPropIndex(ped, id, v[1], v[2], false) end
            end
        end,
    },
    ['illenium-appearance'] = {
        get = function() return exports['illenium-appearance']:getPedAppearance(cache.ped) end,
        set = function(data) exports['illenium-appearance']:setPlayerAppearance(data) end,
    },
    ['fivem-appearance'] = {
        get = function() return exports['fivem-appearance']:getPedAppearance(cache.ped) end,
        set = function(data) exports['fivem-appearance']:setPlayerAppearance(data) end,
    },
}

---Regista um adapter próprio: `exports.ox_inventory:registerClothingAdapter('nome', { get = fn, set = fn })`.
---@param name string
---@param adapter ClothingAdapter
function Clothing.registerAdapter(name, adapter)
    if type(name) == 'string' and type(adapter) == 'table' and adapter.get and adapter.set then
        adapters[name] = adapter
    end
end

local function adapter()
    local a = adapters[cfg.adapter]

    if not a then
        warn(('Clothing adapter "%s" não existe (a usar "default").'):format(cfg.adapter))
        a = adapters.default
    end

    return a
end

---------------------------------------------------------------------------------------------------------------
-- Itens de roupa (metadata.prop/component + drawable + texture): equipar guarda o estado anterior para repor.

local previous = {}

---@param metadata { prop?: number, component?: number, drawable: number, texture: number }
---@return boolean? equipped true = equipou, false = desequipou
function Clothing.toggle(metadata)
    if not cfg.enabled then return end

    local ped = cache.ped
    local key, worn

    if metadata.prop then
        key = 'p' .. metadata.prop
        worn = GetPedPropIndex(ped, metadata.prop) == metadata.drawable
            and GetPedPropTextureIndex(ped, metadata.prop) == metadata.texture
    elseif metadata.component then
        key = 'c' .. metadata.component
        worn = GetPedDrawableVariation(ped, metadata.component) == metadata.drawable
            and GetPedTextureVariation(ped, metadata.component) == metadata.texture
    else
        return
    end

    if worn then
        local prev = previous[key]

        if metadata.prop then
            if prev and prev[1] ~= -1 then SetPedPropIndex(ped, metadata.prop, prev[1], prev[2], false) else ClearPedProp(ped, metadata.prop) end
        elseif prev then
            SetPedComponentVariation(ped, metadata.component, prev[1], prev[2], 0)
        end

        previous[key] = nil
        lib.notify({ id = 'clothing', type = 'inform', description = locale('clothing_removed') })

        return false
    end

    if metadata.prop then
        previous[key] = { GetPedPropIndex(ped, metadata.prop), GetPedPropTextureIndex(ped, metadata.prop) }
        SetPedPropIndex(ped, metadata.prop, metadata.drawable, metadata.texture, false)
    else
        previous[key] = { GetPedDrawableVariation(ped, metadata.component), GetPedTextureVariation(ped, metadata.component) }
        SetPedComponentVariation(ped, metadata.component, metadata.drawable, metadata.texture, 0)
    end

    lib.notify({ id = 'clothing', type = 'success', description = locale('clothing_equipped') })

    return true
end

---------------------------------------------------------------------------------------------------------------
-- Peças (barra de roupa ao lado do inventário): clicar tira/põe cada peça. Ao tirar guardamos a variação atual
-- (em memória) para a repor; o estado visível é lido do ped, por isso funciona com qualquer sistema de skin.

---@alias ClothingPart { c?: number, p?: number, naked: number[], silent?: boolean } silent = muda com a peça mas não conta para "vestida" (ex.: braços/torso ao tirar a camisola) c = componente, p = prop, naked = { masculino, feminino }

---@type { id: string, anim: { [1]: string, [2]: string, [3]: number, [4]: number }, parts: ClothingPart[] }[]
-- anim = { dicionário, clip, duração (ms) usada só se o clip não existir ou durar > 3.5 s, fase (0-1) do clip em que a roupa muda } — animações base do GTA V.
-- A roupa muda quando o clip chega a essa fase (sincronizado com a animação real, não com um tempo fixo).
local PIECES = {
	{ id = 'mask',     anim = { 'mp_masks@standard_car@ds@', 'put_on_mask', 1200, 0.55 }, parts = { { c = 1, naked = { 0, 0 } } } },
	{ id = 'hat',      anim = { 'missheist_agency2ahelmet', 'take_off_helmet_stand', 1200, 0.5 }, parts = { { p = 0, naked = { -1, -1 } } } },
	{ id = 'top',      anim = { 'clothingtie', 'try_tie_positive_a', 2000, 0.5 }, parts = { { c = 11, naked = { 15, 18 } }, { c = 8, naked = { 15, 15 } }, { c = 3, naked = { 15, 15 }, silent = true } } },
	{ id = 'pants',    anim = { 're@construction', 'out_of_breath', 1800, 0.5 }, parts = { { c = 4, naked = { 21, 15 } } } },
	{ id = 'shoes',    anim = { 'random@domestic', 'pickup_low', 1400, 0.45 }, parts = { { c = 6, naked = { 34, 35 } } } },
	{ id = 'vest',     anim = { 'clothingtie', 'try_tie_negative_a', 1800, 0.5 }, parts = { { c = 9, naked = { 0, 0 } } } },
	{ id = 'gloves',   anim = { 'nmt_3_rcm-10', 'cs_nigel_dual-10', 1500, 0.5 }, parts = { { c = 3, naked = { 15, 15 } } } },
	{ id = 'glasses',  anim = { 'clothingspecs', 'take_off', 1300, 0.4 }, parts = { { p = 1, naked = { -1, -1 } } } },
	{ id = 'watch',    anim = { 'nmt_3_rcm-10', 'cs_nigel_dual-10', 1500, 0.5 }, parts = { { p = 6, naked = { -1, -1 } } } },
	{ id = 'bracelet', anim = { 'nmt_3_rcm-10', 'cs_nigel_dual-10', 1500, 0.5 }, parts = { { p = 7, naked = { -1, -1 } } } },
	{ id = 'necklace', anim = { 'clothingtie', 'try_tie_positive_a', 1800, 0.5 }, parts = { { c = 7, naked = { 0, 0 } } } },
	{ id = 'ears',     anim = { 'mp_cp_stolen_tut', 'b_think', 1300, 0.5 }, parts = { { p = 2, naked = { -1, -1 } } } },
	{ id = 'bag',      anim = { 'clothingtie', 'try_tie_negative_a', 1800, 0.5 }, parts = { { c = 5, naked = { 0, 0 } } } },
}

local busy = false

---Toca a animação e devolve uma função que espera pelo fim do clip (a roupa muda só depois).
---Se o clip não chegar a tocar, espera a duração prevista na mesma, para a roupa nunca mudar "de repente".
---@param def table
---@return fun()? finish
local function playAnim(def)
	if not cfg.animations or cache.vehicle then return end

	local dict, clip, maxDuration = def.anim[1], def.anim[2], def.anim[3]

	if not pcall(lib.requestAnimDict, dict, 1000) then return end

	local ped = cache.ped
	local length = math.floor(GetAnimDuration(dict, clip) * 1000)
	if length <= 0 or length > 3500 then length = maxDuration end

	TaskPlayAnim(ped, dict, clip, 4.0, 4.0, length, 48, 0.0, false, false, false)

	local startedAt = GetGameTimer()

	return function()
		-- espera o clip arrancar (pode demorar uns frames)
		local limit = GetGameTimer() + 600
		local started = false

		while GetGameTimer() < limit do
			if IsEntityPlayingAnim(ped, dict, clip, 3) then started = true break end
			Wait(0)
		end

		if started then
			local timeout = GetGameTimer() + length + 500

			while GetGameTimer() < timeout and IsEntityPlayingAnim(ped, dict, clip, 3) do Wait(0) end
		else
			-- não arrancou: respeita o tempo previsto
			local remaining = startedAt + length - GetGameTimer()

			if remaining > 0 then Wait(remaining) end
		end

		StopAnimTask(ped, dict, clip, 1.0)
	end
end

local removed = {} ---@type table<string, { model: number, saved: table[] }>
local FEMALE_MODEL = `mp_f_freemode_01`

local function nakedValue(part)
	return part.naked[GetEntityModel(cache.ped) == FEMALE_MODEL and 2 or 1]
end

local function partWorn(part)
	local ped = cache.ped

	if part.p then return GetPedPropIndex(ped, part.p) ~= -1 end

	return GetPedDrawableVariation(ped, part.c) ~= nakedValue(part)
end

local function pieceWorn(def)
	for i = 1, #def.parts do
		local part = def.parts[i]

		if not part.silent and partWorn(part) then return true end
	end

	return false
end

---Lista para a NUI. state: 2 = vestida, 1 = tirada (pode repor), 0 = nada para repor.
---@return { id: string, label: string, state: number }[]
function Clothing.getPieces()
	local list = {}
	local model = GetEntityModel(cache.ped)

	for i = 1, #PIECES do
		local def = PIECES[i]
		local state = 0

		if pieceWorn(def) then
			state = 2
		elseif removed[def.id] and removed[def.id].model == model then
			state = 1
		end

		list[i] = { id = def.id, label = locale('cloth_' .. def.id), state = state }
	end

	return list
end

---A roupa só muda DEPOIS da animação terminar. `onDone` é chamado quando a peça já mudou (para atualizar a NUI).
---@param id string
---@param onDone? fun()
---@return boolean? ok
function Clothing.togglePiece(id, onDone)
	if not cfg.enabled then return end

	local def

	for i = 1, #PIECES do
		if PIECES[i].id == id then def = PIECES[i] break end
	end

	if not def then return end

	if busy then return end

	local ped = cache.ped
	local model = GetEntityModel(ped)
	local taking = pieceWorn(def)
	local r = removed[id]

	if not taking and (not r or r.model ~= model) then
		lib.notify({ id = 'clothing', type = 'inform', description = locale('cloth_nothing') })

		return false
	end

	busy = true

	CreateThread(function()
		local finish = playAnim(def)

		-- espera o clip acabar antes de mexer na roupa
		if finish then finish() end

		ped = cache.ped

		if taking then
			local saved = {}

			for i = 1, #def.parts do
				local part = def.parts[i]

				if part.p then
					saved[i] = { GetPedPropIndex(ped, part.p), GetPedPropTextureIndex(ped, part.p) }
					ClearPedProp(ped, part.p)
				else
					saved[i] = { GetPedDrawableVariation(ped, part.c), GetPedTextureVariation(ped, part.c) }
					SetPedComponentVariation(ped, part.c, nakedValue(part), 0, 0)
				end
			end

			removed[id] = { model = model, saved = saved }
		else
			for i = 1, #def.parts do
				local part, v = def.parts[i], r.saved[i]

				if part.p then
					if v[1] ~= -1 then SetPedPropIndex(ped, part.p, v[1], v[2], false) end
				else
					SetPedComponentVariation(ped, part.c, v[1], v[2], 0)
				end
			end

			removed[id] = nil
		end

		busy = false

		if onDone then onDone() end
	end)

	return true
end

---------------------------------------------------------------------------------------------------------------
-- Outfits (guardados localmente por personagem; não têm impacto em itens nem em segurança do inventário).

local function kvpKey()
    local id = PlayerData and (PlayerData.identifier or PlayerData.source) or cache.serverId

    return ('ox_inventory:outfits:%s'):format(id)
end

---@return table<string, table>
function Clothing.list()
    local raw = GetResourceKvpString(kvpKey())

    return raw and json.decode(raw) or {}
end

local function persist(outfits)
    SetResourceKvp(kvpKey(), json.encode(outfits))
end

---@param name string
---@return boolean
function Clothing.save(name)
    if not cfg.enabled or type(name) ~= 'string' then return false end

    name = name:gsub('%c', ' '):gsub('^%s+', ''):gsub('%s+$', ''):sub(1, 30)

    if name == '' then
        lib.notify({ type = 'error', description = locale('outfit_invalid') })
        return false
    end

    local outfits = Clothing.list()
    local count = 0

    for _ in pairs(outfits) do count += 1 end

    if not outfits[name] and count >= cfg.maxOutfits then
        lib.notify({ type = 'error', description = locale('outfit_limit') })
        return false
    end

    outfits[name] = adapter().get()
    persist(outfits)
    lib.notify({ type = 'success', description = locale('outfit_saved') })

    return true
end

---@param name string
---@return boolean
function Clothing.apply(name)
    local outfit = Clothing.list()[name]

    if not cfg.enabled or not outfit then return false end

    adapter().set(outfit)

    return true
end

---@param name string
function Clothing.delete(name)
    local outfits = Clothing.list()

    outfits[name] = nil
    persist(outfits)
end

---Menu simples (ox_lib) — `/outfits`. Não abre com o inventário aberto.
function Clothing.openMenu()
    if not cfg.enabled or LocalPlayer.state.invOpen then return end

    local options = {
        {
            title = locale('ui_save_outfit'),
            icon = 'floppy-disk',
            onSelect = function()
                local input = lib.inputDialog(locale('ui_save_outfit'), { { type = 'input', label = locale('ui_outfit_name'), required = true, max = 30 } })

                if input then Clothing.save(input[1]) end
            end,
        },
    }

    for name in pairs(Clothing.list()) do
        options[#options + 1] = {
            title = name,
            icon = 'shirt',
            menu = 'ox_inventory_outfit:' .. name,
        }

        lib.registerContext({
            id = 'ox_inventory_outfit:' .. name,
            title = name,
            menu = 'ox_inventory_outfits',
            options = {
                { title = locale('ui_apply'), onSelect = function() Clothing.apply(name) end },
                { title = locale('ui_delete'), onSelect = function() Clothing.delete(name) end },
            },
        })
    end

    lib.registerContext({ id = 'ox_inventory_outfits', title = locale('ui_outfits'), options = options })
    lib.showContext('ox_inventory_outfits')
end

if cfg.enabled then
    RegisterCommand('outfits', Clothing.openMenu, false)
end

exports('registerClothingAdapter', Clothing.registerAdapter)
exports('saveOutfit', Clothing.save)
exports('applyOutfit', Clothing.apply)
exports('deleteOutfit', Clothing.delete)
exports('getOutfits', Clothing.list)

return Clothing
