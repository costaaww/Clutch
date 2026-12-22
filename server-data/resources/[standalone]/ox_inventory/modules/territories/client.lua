if not lib then return end

-- Territórios (cliente): mostra o painel da zona onde estás e mantém os blips de raio no mapa.
local cfg = lib.load('data.influences') or {}

if not cfg.enabled then return {} end

local blips = {} ---@type table<string, { radius: number, blip: number }>

local function blipColour(owner)
    local colours = cfg.blipColours or {}

    return (owner and colours[owner]) or colours.neutral or 4
end

local function clearBlips()
    for _, entry in pairs(blips) do
        if DoesBlipExist(entry.radius) then RemoveBlip(entry.radius) end
        if DoesBlipExist(entry.blip) then RemoveBlip(entry.blip) end
    end

    table.wipe(blips)
end

---@param list { id: string, label: string, x: number, y: number, z: number, radius: number, blip: boolean, owner?: string }[]
local function applyZones(list)
    clearBlips()

    for i = 1, #list do
        local zone = list[i]

        if zone.blip then
            local radius = AddBlipForRadius(zone.x, zone.y, zone.z, zone.radius)
            local colour = blipColour(zone.owner)

            SetBlipHighDetail(radius, true)
            SetBlipColour(radius, colour)
            SetBlipAlpha(radius, 90)

            local blip = AddBlipForCoord(zone.x, zone.y, zone.z)

            SetBlipSprite(blip, 439)
            SetBlipScale(blip, 0.7)
            SetBlipColour(blip, colour)
            SetBlipAsShortRange(blip, true)
            BeginTextCommandSetBlipName('STRING')
            AddTextComponentSubstringPlayerName(zone.label)
            EndTextCommandSetBlipName(blip)

            blips[zone.id] = { radius = radius, blip = blip }
        end
    end
end

RegisterNetEvent('ox_inventory:territoryOwners', applyZones)

RegisterNetEvent('ox_inventory:territory', function(data)
    SendNUIMessage({ action = 'territory', data = data })
end)

-- lista inicial (o servidor só responde depois de carregar o estado da base de dados)
CreateThread(function()
    for _ = 1, 20 do
        local list = lib.callback.await('ox_inventory:getTerritories', false)

        if list then
            applyZones(list)

            return
        end

        Wait(3000)
    end
end)

AddEventHandler('onResourceStop', function(name)
    if name == cache.resource then clearBlips() end
end)

return {}
