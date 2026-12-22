if not lib then return end

-- Marketplace (cliente): pontos no mapa (blip, marcador, tecla E) que abrem o painel do inventário.
-- A lógica e a validação ficam no servidor (modules/market/server.lua). Configuração em data/market.lua.
local cfg = lib.load('data.market')

if not cfg or cfg.enabled == false then return {} end

local busy = false
local distance = tonumber(cfg.useDistance) or 2.0

local function notify(key, type)
    lib.notify({ id = key, type = type or 'error', description = locale(key) })
end

for i = 1, #(cfg.points or {}) do
    local point = cfg.points[i]
    local b = cfg.blip

    if b then
        local blip = AddBlipForCoord(point.coords.x, point.coords.y, point.coords.z)

        SetBlipSprite(blip, b.sprite or 605)
        SetBlipColour(blip, b.colour or 5)
        SetBlipScale(blip, b.scale or 0.7)
        SetBlipAsShortRange(blip, true)
        BeginTextCommandSetBlipName('STRING')
        AddTextComponentString(point.label or locale('ui_market'))
        EndTextCommandSetBlipName(blip)
    end
end

---@param index integer
local function open(index)
    if busy then return end

    busy = true

    local state, err = lib.callback.await('ox_inventory:market:open', false, index)

    busy = false

    if not state then return notify(err or 'market_too_far') end

    local point = cfg.points[index]

    exports.ox_inventory:openMarket({ id = ('market-%s'):format(index), label = point.label or locale('ui_market'), state = state })
end

CreateThread(function()
    while true do
        local wait = 800

        if PlayerData.loaded and not busy and not IsEntityDead(cache.ped) and not LocalPlayer.state.invOpen then
            local coords = GetEntityCoords(cache.ped)

            for i = 1, #(cfg.points or {}) do
                local c = cfg.points[i].coords
                local d = #(coords - vec3(c.x, c.y, c.z))
                if d < 8.0 then
                    wait = 3
                    DrawMarker(20, c.x, c.y, c.z, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.5, 0.5, 0.3, 255, 255, 255, 155, false, true, 2, false, false, false, false)
                    if d < distance then
                        BeginTextCommandDisplayHelp('STRING')
                        AddTextComponentSubstringPlayerName(locale('market_interact'))
                        EndTextCommandDisplayHelp(0, false, true, -1)

                        if IsControlJustPressed(0, 38) then
                            local index = i

                            CreateThread(function() open(index) end)
                        end
                    end
                end
            end
        end

        Wait(wait)
    end
end)

return {}
