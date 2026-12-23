-- Ruína (client): dominações de crews e solo (server/ruin_doms.lua): blips, NPCs das solo e o painel da NUI.
local SC = Config.Ruin.Domination.Solo
local blips, peds = {}, {}
local active = {} -- [índice] = { by } das solo ativas

local function T(text) return PVP.T(text) end

local function addBlip(p, sprite, colour, text)
    local area = AddBlipForRadius(p.x, p.y, p.z, p.radius)
    SetBlipColour(area, colour)
    SetBlipAlpha(area, 110)
    local blip = AddBlipForCoord(p.x, p.y, p.z)
    SetBlipSprite(blip, sprite)
    SetBlipScale(blip, 0.8)
    SetBlipColour(blip, colour)
    SetBlipAsShortRange(blip, true)
    BeginTextCommandSetBlipName('STRING')
    AddTextComponentSubstringPlayerName(text)
    EndTextCommandSetBlipName(blip)
    blips[#blips + 1] = area
    blips[#blips + 1] = blip
end

local function deletePed(i)
    local ped = peds[i]
    peds[i] = nil
    if ped and DoesEntityExist(ped) then DeleteEntity(ped) end
end

local function show(doms)
    for _, b in ipairs(blips) do if DoesBlipExist(b) then RemoveBlip(b) end end
    blips, active = {}, {}
    if type(doms) == 'table' then
        if doms.crew then addBlip(doms.crew, 491, 46, T('Dominação de crews')) end
        for _, w in ipairs(doms.wars or {}) do addBlip(w, 491, 1, T('Guerra por %s'):format(w.name)) end
        for _, s in ipairs(doms.solo or {}) do
            active[s.index] = { by = s.by }
            addBlip(SC.Places[s.index], 833, s.by and 1 or 2, T('Dominação solo'))
        end
    end
    for i in pairs(peds) do if not active[i] then deletePed(i) end end
end

function Ruin.DomsStart()
    CreateThread(function()
        local res = lib.callback.await('pvp:ruin:doms:get', false)
        if Ruin.active and type(res) == 'table' and res.ok then show(res.doms) end
    end)
end

function Ruin.DomsStop()
    show(nil)
    PVP.SendUI('ruin:dom', false)
end

--- 4x por segundo: os NPCs das solo ativas e o índice da que está ao alcance (nil se já tem dono).
function Ruin.DomsNear(pos, labels)
    local best
    for i, a in pairs(active) do
        local p = SC.Places[i]
        local d = #(pos - vector3(p.x, p.y, p.z))
        if d < 150.0 and not peds[i] then
            peds[i] = Ruin.SpawnNpc(SC.Model, p.x, p.y, p.z - 1.0, p.h)
        elseif d > 250.0 and peds[i] then
            deletePed(i)
        end
        if d <= 15.0 then labels[#labels + 1] = { x = p.x, y = p.y, z = p.z + 1.2, text = a.by or T('Dominação solo') } end
        if d <= 2.5 and not a.by and not IsPedInAnyVehicle(PlayerPedId(), true) then best = i end
    end
    return best
end

function Ruin.StartSolo(i)
    local res = PVP.Localize(lib.callback.await('pvp:ruin:solo:start', false, { index = i }))
    if type(res) ~= 'table' or not res.ok then
        return Ruin.Feed(type(res) == 'table' and res.error or Config.Text.ServerError, 'error')
    end
    Ruin.Feed('Estás a dominar. Não saias do círculo.', 'success')
end

RegisterNetEvent('pvp:ruin:doms', function(doms)
    if Ruin.active then show(doms) end
end)

RegisterNetEvent('pvp:ruin:dom', function(data)
    if Ruin.active then PVP.SendUI('ruin:dom', data or false) end
end)
