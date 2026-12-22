if not lib then return end

-- Organizações (cliente): marcador no local da org e menu de ações no inventário (exports.ox_inventory:openMenu).
-- Em vez do menu do ESX, o menu usa o painel de seleção do próprio inventário.
local cfg = lib.load('data.orgs')

if not cfg or cfg.enabled == false then return end

local Clothing = require 'modules.clothing.client'

local function getESX()
    return exports.es_extended:getSharedObject()
end

local function getJob()
    local ok, job = pcall(function() return exports.es_extended:getSharedObject().GetPlayerData().job end)

    return ok and job or nil
end

---Abre o inventário de um baú depois de o menu fechar.
---@param id string
local function openStash(id)
    Wait(150)
    exports.ox_inventory:openInventory('stash', id)
end

local function applyDressing(index)
    TriggerEvent('skinchanger:getSkin', function(skin)
        getESX().TriggerServerCallback('zcore:orgs:getPlayerOutfit', function(clothes)
            TriggerEvent('skinchanger:loadClothes', skin, clothes)
            TriggerEvent('esx_skin:setLastSkin', skin)

            TriggerEvent('skinchanger:getSkin', function(newSkin)
                TriggerServerEvent('esx_skin:save', newSkin)
            end)
        end, index)
    end)
end

---Opções do submenu "Roupa". Devolve nil se não houver roupa.
---@return table[]?
local function clothesOptions()
    local options = {}

    if cfg.clothes == 'dressing' then
        local dressing
        local done = false

        getESX().TriggerServerCallback('zcore:orgs:getPlayerDressing', function(list)
            dressing, done = list, true
        end)

        local timeout = GetGameTimer() + 3000

        while not done and GetGameTimer() < timeout do Wait(0) end

        for i = 1, #(dressing or {}) do
            options[#options + 1] = { label = dressing[i], icon = 'shirt', onSelect = function() applyDressing(i) end }
        end
    else
        local names = {}

        for name in pairs(Clothing.list() or {}) do names[#names + 1] = name end

        table.sort(names)

        for i = 1, #names do
            local name = names[i]
            options[#options + 1] = { label = name, icon = 'shirt', onSelect = function() Clothing.apply(name) end }
        end
    end

    return #options > 0 and options or nil
end

---@param job table  job do jogador (ESX)
---@param jobName string
local function openActionsMenu(job, jobName)
    local options = {
        {
            label = locale('org_storage'),
            onSelect = function() openStash(jobName) end,
        },
        {
            label = locale('org_clothes'),
            -- submenu do inventário: só se houver roupa guardada
            menu = {
                label = locale('org_clothes'),
                options = clothesOptions() or { { label = locale('org_no_outfits'), disabled = true } },
            },
        },
    }

    if job.grade_name == (cfg.bossGradeName or 'boss') then
        if cfg.society ~= false then
            options[#options + 1] = {
                label = locale('org_boss'),
                onSelect = function()
                    Wait(150)
                    TriggerEvent('esx_society:openBossMenu', jobName, { wash = false })
                end,
            }
        end

        options[#options + 1] = {
            label = locale('org_boss_storage'),
            onSelect = function() openStash(jobName .. '_chefes') end,
        }
    end

    exports.ox_inventory:openMenu({ id = 'org_actions', label = job.label or jobName, options = options })
end

-- só as orgs onde o jogador tem o job interessam; a lista é recalculada a cada 5 s
local points = {}

CreateThread(function()
    while true do
        local job = getJob()

        points = {}

        if job and job.name then
            for key, org in pairs(cfg.orgs or {}) do
                if (org.job or key) == job.name then points[#points + 1] = org.actions end
            end
        end

        Wait(5000)
    end
end)

CreateThread(function()
    local textShown = false

    while true do
        local wait = 1000

        if #points > 0 then
            local coords = GetEntityCoords(cache.ped)

            for i = 1, #points do
                local p = points[i]
                local dist = #(coords - p)

                if dist <= (cfg.markerDistance or 10.0) then
                    wait = 3
                    DrawMarker(20, p.x, p.y, p.z, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.5, 0.5, 0.2, 66, 135, 245, 222, false, false, 0, true, false, false, false)

                    if dist <= (cfg.interactDistance or 1.5) then
                        BeginTextCommandDisplayHelp('STRING')
                        AddTextComponentSubstringPlayerName(locale('interact_prompt'))
                        EndTextCommandDisplayHelp(0, false, true, -1)

                        if IsControlJustReleased(0, 38) and not LocalPlayer.state.invOpen and not IsPedDeadOrDying(cache.ped, true) then
                            local job = getJob()

                            if job then CreateThread(function() openActionsMenu(job, job.name) end) end
                        end
                    end
                end
            end
        end

        Wait(wait)
    end
end)
