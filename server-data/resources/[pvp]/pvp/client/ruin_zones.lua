-- Ruína (client): zona vermelha e zona azul (server/ruin_zones.lua). Mostra-as no mapa, manda o painel para a NUI e, na
-- azul, guarda qualquer arma que não seja a permitida (o servidor também anula o dano das outras).
local C = Config.Ruin.Zones

local LOOK = { red = { colour = 1, label = 'Zona vermelha' }, blue = { colour = 38, label = 'Zona azul' } }
local blips = {}
local kind -- 'red', 'blue' ou nil: a zona onde estou (diz o servidor)
local warnedAt = 0

local UNARMED = GetHashKey('WEAPON_UNARMED')
local ALLOWED = GetHashKey(C.Blue.weapon)

local function clearBlips()
    for _, b in ipairs(blips) do if DoesBlipExist(b) then RemoveBlip(b) end end
    blips = {}
end

local function show(zones)
    clearBlips()
    if type(zones) ~= 'table' then return end
    for k, look in pairs(LOOK) do
        local z = zones[k]
        if z then
            local area = AddBlipForRadius(z.x, z.y, z.z, C.Radius)
            SetBlipColour(area, look.colour)
            SetBlipAlpha(area, 100)
            local blip = AddBlipForCoord(z.x, z.y, z.z)
            SetBlipSprite(blip, 310)
            SetBlipScale(blip, 0.9)
            SetBlipColour(blip, look.colour)
            SetBlipAsShortRange(blip, true)
            BeginTextCommandSetBlipName('STRING')
            AddTextComponentSubstringPlayerName(('%s: %s'):format(PVP.T(look.label), z.name))
            EndTextCommandSetBlipName(blip)
            blips[#blips + 1] = area
            blips[#blips + 1] = blip
        end
    end
end

function Ruin.ZoneKind() return kind end

function Ruin.ZonesStart()
    CreateThread(function()
        local res = lib.callback.await('pvp:ruin:zones:get', false)
        if Ruin.active and type(res) == 'table' and res.ok then show(res.zones) end
    end)
end

function Ruin.ZonesStop()
    clearBlips()
    kind = nil
    PVP.SendUI('ruin:zone', false)
end

--- 4x por segundo (client/ruin.lua).
function Ruin.ZonesTick(ped)
    if kind ~= 'blue' then return end
    local weapon = GetSelectedPedWeapon(ped)
    if weapon == UNARMED or weapon == ALLOWED then return end
    TriggerEvent('ox_inventory:disarm', true)
    if GetGameTimer() - warnedAt > 4000 then
        warnedAt = GetGameTimer()
        Ruin.Feed('Na zona azul só podes usar a Pistol .50.', 'error')
    end
end

RegisterNetEvent('pvp:ruin:zones', function(zones)
    if Ruin.active then show(zones) end
end)

RegisterNetEvent('pvp:ruin:zone', function(data)
    if not Ruin.active then return end
    kind = type(data) == 'table' and data.kind or nil
    PVP.SendUI('ruin:zone', kind and data or false)
end)
