if not lib then return end

-- Banco (cliente): detecta ATMs (props do mapa), marca balcões de banco, mostra o aviso e abre o painel do inventário.
-- A lógica e a validação ficam no servidor (modules/bank/server.lua). Configuração em data/banks.lua.
local cfg = lib.load('data.banks')

if not cfg or cfg.enabled == false then return {} end

local atmModels = cfg.atmModels or {}
local atmDistance = tonumber(cfg.atmDistance) or 1.6
local bankDistance = tonumber(cfg.bankDistance) or 2.0
local busy = false

local function notify(key, type)
    lib.notify({ id = key, type = type or 'error', description = locale(key) })
end

---@param origin { kind: 'atm' | 'bank', index?: integer, coords?: { x: number, y: number, z: number } }
---@param label string
local function open(origin, label)
    if busy then return end

    busy = true

    local ped = cache.ped
    local anim = cfg.animation

    -- como no gbank: o jogador fica parado a fazer a animação antes de o banco abrir
    if anim and anim.enabled ~= false then
        local dict = anim.dict or 'mp_common'

        FreezeEntityPosition(ped, true)
        lib.requestAnimDict(dict)
        TaskPlayAnim(ped, dict, anim.name or 'givetake1_a', 1.0, -1.0, anim.time or 2500, 49, 1, false, false, false)
        Wait(anim.time or 2500)
        ClearPedTasks(ped)
        FreezeEntityPosition(ped, false)
    end

    local state, err = lib.callback.await('ox_inventory:bank:open', false, origin)

    busy = false

    if not state then return notify(err or 'bank_too_far') end

    exports.ox_inventory:openBank({ id = ('bank-%s-%s'):format(origin.kind, origin.index or 'atm'), label = label, state = state, origin = origin })
end

---------------------------------------------------------------------------------------------------------------
-- Blips dos bancos

for i = 1, #(cfg.banks or {}) do
    local bank = cfg.banks[i]
    local b = cfg.blip

    if b then
        local blip = AddBlipForCoord(bank.coords.x, bank.coords.y, bank.coords.z)

        SetBlipSprite(blip, b.sprite or 108)
        SetBlipColour(blip, b.colour or 2)
        SetBlipScale(blip, b.scale or 0.7)
        SetBlipAsShortRange(blip, true)
        BeginTextCommandSetBlipName('STRING')
        AddTextComponentString(bank.label or locale('ui_bank'))
        EndTextCommandSetBlipName(blip)
    end
end

---------------------------------------------------------------------------------------------------------------
-- Balcões e ATMs

local function help()
    BeginTextCommandDisplayHelp('STRING')
    AddTextComponentSubstringPlayerName(locale('bank_interact'))
    EndTextCommandDisplayHelp(0, false, true, -1)
end

CreateThread(function()
    while true do
        local wait = 600

        if PlayerData.loaded and not busy and not IsEntityDead(cache.ped) and not LocalPlayer.state.invOpen then
            local coords = GetEntityCoords(cache.ped)

            -- balcões
            for i = 1, #(cfg.banks or {}) do
                local bank = cfg.banks[i]
                local distance = #(coords - vec3(bank.coords.x, bank.coords.y, bank.coords.z))

                if distance < 8.0 then
                    wait = 0

                    DrawMarker(29, bank.coords.x, bank.coords.y, bank.coords.z + 0.2, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0,
                        0.5, 0.5, 0.5, 80, 200, 120, 160, false, true, 2, false, false, false, false)

                    if distance < bankDistance then
                        help()

                        if IsControlJustPressed(0, 38) then
                            local index = i

                            CreateThread(function()
                                open({ kind = 'bank', index = index }, bank.label)
                            end)
                        end
                    end
                end
            end

            -- ATMs (props do mapa)
            if not cache.vehicle or cache.vehicle == 0 then
                for i = 1, #atmModels do
                    local atm = GetClosestObjectOfType(coords.x, coords.y, coords.z, atmDistance, atmModels[i], false, false, false)

                    if atm ~= 0 then
                        wait = 0
                        help()

                        if IsControlJustPressed(0, 38) then
                            local pos = GetEntityCoords(atm)

                            CreateThread(function()
                                open({ kind = 'atm', coords = { x = pos.x, y = pos.y, z = pos.z } }, locale('ui_bank_atm'))
                            end)
                        end

                        break
                    end
                end
            end
        end

        Wait(wait)
    end
end)

return {}
