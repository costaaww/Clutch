if not lib then return end

-- Garagens, depósitos e garagens de organizações (cliente): blips, marcadores, abrir a lista no inventário,
-- retirar e guardar veículos. A lista em si é o painel "garage" do inventário. Pontos em data/garages.lua.
local cfg = lib.load('data.garages')

if not cfg or cfg.enabled == false then return {} end

local ESX = setmetatable({}, {
    __index = function(_, index)
        return exports.es_extended:getSharedObject()[index]
    end
})

local useDistance = tonumber(cfg.useDistance) or 2.5
local busy = false

local function notify(key, type)
    lib.notify({ id = key, type = type or 'error', description = locale(key) })
end

---@param model number
---@return string
local function modelLabel(model)
    local name = GetDisplayNameFromVehicleModel(model)
    local label = GetLabelText(name)

    return label ~= 'NULL' and label or name
end

---@param list table[]
---@return table[]
local function toPanel(list)
    local out = {}

    for i = 1, #list do
        local v = list[i]
        local props = v.props or {}

        out[i] = {
            id = v.id,
            plate = v.plate,
            model = props.model,
            label = props.model and modelLabel(props.model) or v.plate,
            alias = v.alias,
            favorite = v.favorite,
            inGarage = v.inGarage,
            body = props.bodyHealth or 1000,
            engine = props.engineHealth or 1000,
            fuel = props.fuelLevel or 0,
        }
    end

    return out
end

---------------------------------------------------------------------------------------------------------------
-- Pontos

---@class GaragePoint
---@field kind 'garage' | 'impound' | 'org'
---@field index string | number
---@field action 'open' | 'store'
---@field coords vector3
---@field point table
---@field color integer[]

local points = {} ---@type GaragePoint[]

local GREEN, RED, YELLOW = { 0, 255, 0 }, { 255, 0, 0 }, { 255, 255, 0 }

local function addBlip(point, coords)
    if not point.blip then return end

    local blip = AddBlipForCoord(coords.x, coords.y, coords.z)

    SetBlipSprite(blip, point.blip.type)
    SetBlipColour(blip, point.blip.color)
    SetBlipScale(blip, point.blip.size)
    SetBlipAsShortRange(blip, true)
    BeginTextCommandSetBlipName('STRING')
    AddTextComponentString(point.blip.name)
    EndTextCommandSetBlipName(blip)
end

for index, point in pairs(cfg.Garages or {}) do
    points[#points + 1] = { kind = 'garage', index = index, action = 'open', coords = point.location, point = point, color = GREEN }
    points[#points + 1] = { kind = 'garage', index = index, action = 'store', coords = point.delete, point = point, color = RED }
    addBlip(point, point.location)
end

for index, point in pairs(cfg.Impounded or {}) do
    points[#points + 1] = { kind = 'impound', index = index, action = 'open', coords = point.location, point = point, color = YELLOW }
    addBlip(point, point.location)
end

for job, point in pairs(cfg.orgs or {}) do
    points[#points + 1] = { kind = 'org', index = job, action = 'open', coords = point.coords, point = point, color = GREEN }
    points[#points + 1] = { kind = 'org', index = job, action = 'store', coords = point.deletePoint, point = point, color = RED }
end

---------------------------------------------------------------------------------------------------------------
-- Retirar e guardar

---@param p GaragePoint
---@param plate string
local function takeOut(p, plate)
    local spawn = p.point.spawn or p.point.spawnPoint
    local spot = vec3(spawn.x, spawn.y, spawn.z)

    if not ESX.Game.IsSpawnPointClear(spot, 2.5) then return notify('garage_spawn_blocked') end

    local props, err = lib.callback.await('ox_inventory:garage:takeOut', false, p.kind, p.index, plate)

    if not props then return notify(err or 'garage_unavailable') end

    ESX.Game.SpawnVehicle(props.model, spot, spawn.w, function(vehicle)
        ESX.Game.SetVehicleProperties(vehicle, props)
        SetVehRadioStation(vehicle, 'OFF')

        if GetResourceState('ox_fuel') == 'started' then
            exports.ox_fuel:setFuel(vehicle, props.fuelLevel or 100)
        end

        TaskWarpPedIntoVehicle(cache.ped, vehicle, -1)
    end)
end

---@param p GaragePoint
local function store(p)
    local vehicle = cache.vehicle

    if not vehicle or vehicle == 0 then return end

    local props = ESX.Game.GetVehicleProperties(vehicle)
    local ok, err = lib.callback.await('ox_inventory:garage:store', false, p.kind, p.index, props)

    if not ok then return notify(err or 'garage_not_yours') end

    NetworkRequestControlOfEntity(vehicle)
    ESX.Game.DeleteVehicle(vehicle)
    notify('garage_stored', 'success')
end

---@param p GaragePoint
local function open(p)
    if busy then return end

    busy = true

    local list, err = lib.callback.await('ox_inventory:garage:list', false, p.kind, p.index)

    if not list then
        busy = false

        return notify(err or 'garage_unavailable')
    end

    if #list == 0 then
        busy = false

        return notify(p.kind == 'impound' and 'garage_no_impounded' or 'garage_no_vehicles')
    end

    local function refresh()
        local fresh = lib.callback.await('ox_inventory:garage:list', false, p.kind, p.index)

        if fresh then exports.ox_inventory:updateGarage({ vehicles = toPanel(fresh) }) end
    end

    exports.ox_inventory:openGarage({
        id = ('garage-%s-%s'):format(p.kind, p.index),
        label = p.kind == 'impound' and locale('garage_impound') or locale('ui_garage'),
        isPound = p.kind == 'impound',
        vehicles = toPanel(list),
        onSelect = function(id) takeOut(p, tostring(id)) end,
        onFavorite = function(id)
            if lib.callback.await('ox_inventory:garage:favorite', false, p.kind, p.index, tostring(id)) then refresh() end
        end,
        onAlias = function(id, alias)
            if lib.callback.await('ox_inventory:garage:alias', false, p.kind, p.index, tostring(id), alias) then refresh() end
        end,
    })

    busy = false
end

---------------------------------------------------------------------------------------------------------------
-- Marcadores e tecla E

CreateThread(function()
    while true do
        local wait = 1000

        if PlayerData.loaded and not busy then
            local ped = cache.ped
            local coords = GetEntityCoords(ped)
            local inVehicle = cache.vehicle and cache.vehicle ~= 0

            if not IsEntityDead(ped) then
                for i = 1, #points do
                    local p = points[i]
                    local isStore = p.action == 'store'
                    local available = (not isStore or inVehicle) and (p.kind ~= 'org' or (PlayerData.groups and PlayerData.groups[p.index]))

                    if available then
                        local distance = #(coords - p.coords)

                        if distance < (isStore and 15.0 or 5.0) then
                            wait = 0

                            local size = p.point.markers and p.point.markers.size or { x = 0.5, y = 0.5, z = 0.3 }

                            DrawMarker(p.point.markers and p.point.markers.type or 20, p.coords.x, p.coords.y, p.coords.z + 1.0, 0.0, 0.0, 0.0, 0, 0.0, 0.0,
                                size.x, size.y, size.z, p.color[1], p.color[2], p.color[3], 175, false, true, 2, false, false, false, false)

                            if distance < useDistance then
                                BeginTextCommandDisplayHelp('STRING')
                                AddTextComponentSubstringPlayerName(locale('garage_interact'))
                                EndTextCommandDisplayHelp(0, false, true, -1)

                                if IsControlJustPressed(0, 38) then
                                    if isStore then
                                        CreateThread(function() store(p) end)
                                    else
                                        CreateThread(function() open(p) end)
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end

        Wait(wait)
    end
end)

return {}
