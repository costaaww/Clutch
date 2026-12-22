if not lib then return end

-- Territórios: influência por job dentro de zonas. Configuração em data/influences.lua.
-- Estado (dono + influência) guardado na tabela `ox_territories` (criada automaticamente).

local cfg = lib.load('data.influences') or {}

---@class OxTerritories
local Territories = {}

local zones = {} ---@type table<string, table>
local order = {} ---@type string[]
local whitelisted = {} ---@type table<string, boolean>
local jobLabels = {} ---@type table<string, string>
local inside = {} ---@type table<number, string> source -> id da zona
local ready = false

local COLORS = { '#4cc9f0', '#f72585', '#b5179e', '#7209b7', '#4361ee', '#4caf50', '#ff9f1c', '#2ec4b6' }

---------------------------------------------------------------------------------------------------------------
-- Configuração

local function minFor(zone, group)
    local m = zone.minMembers

    if type(m) == 'table' then return m[group] or m.default or cfg.minMembers or 2 end

    return m or cfg.minMembers or 2
end

local function labelOf(group)
    if not group then return nil end

    return (cfg.labels and cfg.labels[group]) or jobLabels[group] or group
end

local function colorOf(group)
    if not group then return '#6b7280' end

    local color = cfg.colors and cfg.colors[group]

    if color then return color end

    local sum = 0

    for i = 1, #group do sum += group:byte(i) end

    return COLORS[sum % #COLORS + 1]
end

local function groupOf(zone, job)
    if not job then return end

    if zone.jobSet[job] then return job end

    if zone.civis and not whitelisted[job] then return 'civis' end
end

local function setupZones()
    for i = 1, #(cfg.zones or {}) do
        local z = cfg.zones[i]

        if z.id and z.coords and z.radius then
            local set = {}
            local civis = false

            for j = 1, #(z.jobs or {}) do
                if z.jobs[j] == 'civis' then civis = true else set[z.jobs[j]] = true end
            end

            zones[z.id] = {
                id = z.id,
                label = z.label or z.id,
                coords = z.coords,
                radius = z.radius + 0.0,
                jobs = z.jobs or {},
                jobSet = set,
                civis = civis,
                minMembers = z.minMembers,
                tick = z.tick or cfg.tick or 5,
                step = z.step or cfg.step or 1,
                blip = z.blip ~= false,
                owner = z.initial and z.initial.owner or nil,
                influence = z.initial and z.initial.influence or 0,
                counts = {},
                status = 'empty',
                dominant = nil,
                nextTick = 0,
                dirty = true,
            }

            order[#order + 1] = z.id
        else
            warn(('território inválido na posição %s de data/influences.lua (precisa de id, coords e radius)'):format(i))
        end
    end
end

if cfg.enabled then setupZones() end

---------------------------------------------------------------------------------------------------------------
-- Base de dados

local function save(zone)
    MySQL.prepare('INSERT INTO `ox_territories` (`id`, `owner`, `influence`) VALUES (?, ?, ?) ON DUPLICATE KEY UPDATE `owner` = VALUES(`owner`), `influence` = VALUES(`influence`)',
        { zone.id, zone.owner, zone.influence })

    zone.dirty = false
end

local function saveAll()
    for i = 1, #order do
        local zone = zones[order[i]]

        if zone.dirty then save(zone) end
    end
end

local function refreshJobs()
    local ok, rows = pcall(MySQL.query.await, 'SELECT `name`, `label`, `whitelisted` FROM `jobs`')

    if not ok or type(rows) ~= 'table' then return end

    for i = 1, #rows do
        local row = rows[i]

        whitelisted[row.name] = row.whitelisted == 1 or row.whitelisted == true
        jobLabels[row.name] = row.label
    end
end

CreateThread(function()
    if not cfg.enabled then return end

    MySQL.ready(function()
        local ok, err = pcall(MySQL.query.await, [[CREATE TABLE IF NOT EXISTS `ox_territories` (
            `id` VARCHAR(60) NOT NULL,
            `owner` VARCHAR(50) NULL,
            `influence` FLOAT NOT NULL DEFAULT 0,
            PRIMARY KEY (`id`)
        ) ENGINE=InnoDB]])

        if not ok then warn(('não foi possível criar a tabela ox_territories: %s'):format(err)) end

        local rows = ok and MySQL.query.await('SELECT `id`, `owner`, `influence` FROM `ox_territories`') or {}

        for i = 1, #rows do
            local zone = zones[rows[i].id]

            if zone then
                zone.owner = rows[i].owner
                zone.influence = tonumber(rows[i].influence) or 0
                zone.dirty = false
            end
        end

        refreshJobs()
        ready = true
    end)
end)

-- a lista de jobs whitelisted pode mudar: volta a ler de vez em quando
CreateThread(function()
    while not ready do Wait(500) end

    while true do
        Wait(300000)
        refreshJobs()
    end
end)

CreateThread(function()
    while not ready do Wait(500) end

    while true do
        Wait(60000)
        saveAll()
    end
end)

AddEventHandler('onResourceStop', function(name)
    if name == cache.resource and ready then saveAll() end
end)

---------------------------------------------------------------------------------------------------------------
-- Lógica

---Quem domina neste momento e o que isso significa para a influência.
---@return string? dominant, string status
local function evaluate(zone)
    local top, topCount, tie = nil, 0, false

    for group, count in pairs(zone.counts) do
        if count > topCount then
            top, topCount, tie = group, count, false
        elseif count == topCount and count > 0 then
            tie = true
        end
    end

    if topCount == 0 then return nil, zone.owner and 'idle' or 'empty' end
    if tie then return nil, 'tie' end
    if topCount < minFor(zone, top) then return top, 'min' end

    if not zone.owner or zone.owner == top then
        return top, (zone.owner == top and zone.influence >= 100) and 'holding' or 'gaining'
    end

    return top, 'losing'
end

local function broadcastOwners()
    local list = {}

    for i = 1, #order do
        local zone = zones[order[i]]

        list[#list + 1] = {
            id = zone.id,
            label = zone.label,
            x = zone.coords.x, y = zone.coords.y, z = zone.coords.z,
            radius = zone.radius,
            blip = zone.blip,
            owner = zone.owner,
            influence = zone.influence,
        }
    end

    return list
end

local function applyTick(zone)
    local top, status = evaluate(zone)
    local ownerBefore = zone.owner

    if cfg.debug then
        local parts = {}

        for group, count in pairs(zone.counts) do parts[#parts + 1] = ('%s=%s'):format(group, count) end

        print(('^5[territórios]^7 %s | dentro: %s | estado: %s | dono: %s | influência: %s'):format(
            zone.id, #parts > 0 and table.concat(parts, ', ') or 'ninguém', status, zone.owner or '-', zone.influence))
    end

    if status == 'gaining' then
        if not zone.owner then
            zone.owner = top
            zone.influence = 0
        end

        zone.influence = math.min(100, zone.influence + zone.step)
        zone.dirty = true
    elseif status == 'losing' then
        zone.influence = zone.influence - zone.step

        if zone.influence <= 0 then
            zone.influence = 0
            zone.owner = nil
        end

        zone.dirty = true
    end

    if zone.owner ~= ownerBefore then
        TriggerClientEvent('ox_inventory:territoryOwners', -1, broadcastOwners())

        TriggerEvent('ox_inventory:territoryOwnerChanged', zone.id, zone.owner, ownerBefore)
    end
end

---@param source number
---@return string? job
local function playerJob(source)
    local xPlayer = server.GetPlayerFromId and server.GetPlayerFromId(source)

    return xPlayer and xPlayer.job and xPlayer.job.name
end

local function payloadFor(zone, group)
    local groups = {}
    local seen = {}

    local function add(key)
        if not key or seen[key] then return end

        seen[key] = true

        groups[#groups + 1] = {
            key = key,
            label = labelOf(key),
            color = colorOf(key),
            count = zone.counts[key] or 0,
            min = minFor(zone, key),
            owner = zone.owner == key,
        }
    end

    for key in pairs(zone.counts) do add(key) end

    add(zone.owner)
    add(group)

    table.sort(groups, function(a, b)
        if a.count ~= b.count then return a.count > b.count end

        return a.key < b.key
    end)

    return {
        id = zone.id,
        label = zone.label,
        owner = zone.owner,
        ownerLabel = labelOf(zone.owner),
        color = colorOf(zone.owner),
        influence = math.floor(zone.influence * 10 + 0.5) / 10,
        status = zone.status,
        dominant = zone.dominant,
        dominantLabel = labelOf(zone.dominant),
        dominantColor = colorOf(zone.dominant),
        you = group,
        groups = groups,
    }
end

-- presença dos jogadores (1 s) + influência (a cada `tick` segundos de cada zona)
CreateThread(function()
    if not cfg.enabled then return end

    while not ready do Wait(500) end

    while true do
        local now = os.time()
        local seen = {}

        for i = 1, #order do
            local zone = zones[order[i]]

            zone.counts = {}
            zone.members = {}
        end

        for _, id in ipairs(GetPlayers()) do
            local src = tonumber(id) --[[@as number]]
            local job = playerJob(src)

            if cfg.debug and not job and not seen[-src] then
                seen[-src] = true
                print(('^5[territórios]^7 jogador %s sem job (ESX não devolveu o jogador)'):format(src))
            end

            local ped = GetPlayerPed(src)

            if job and ped and ped ~= 0 then
                local coords = GetEntityCoords(ped)

                for i = 1, #order do
                    local zone = zones[order[i]]
                    local dx, dy = coords.x - zone.coords.x, coords.y - zone.coords.y

                    if dx * dx + dy * dy <= zone.radius * zone.radius then
                        local group = groupOf(zone, job)

                        if group then
                            zone.counts[group] = (zone.counts[group] or 0) + 1

                            if not seen[src] then
                                seen[src] = { zone = zone, group = group }
                            end
                        end
                    end
                end
            end
        end

        for i = 1, #order do
            local zone = zones[order[i]]

            if now >= zone.nextTick then
                zone.nextTick = now + zone.tick
                applyTick(zone)
            end

            zone.dominant, zone.status = evaluate(zone)
        end

        -- HUD: quem está dentro recebe o estado todos os segundos; quem saiu recebe `false` uma vez
        for src, data in pairs(seen) do
            inside[src] = data.zone.id
            TriggerClientEvent('ox_inventory:territory', src, payloadFor(data.zone, data.group))
        end

        for src in pairs(inside) do
            if not seen[src] then
                inside[src] = nil
                TriggerClientEvent('ox_inventory:territory', src, false)
            end
        end

        Wait(1000)
    end
end)

AddEventHandler('playerDropped', function()
    inside[source] = nil
end)

lib.callback.register('ox_inventory:getTerritories', function()
    while not ready do Wait(200) end

    return broadcastOwners()
end)

---------------------------------------------------------------------------------------------------------------
-- API

---Influência (0-100) que o jogador tem numa zona: a da zona se o seu grupo for o dono, senão 0.
---@param source number
---@param id string
---@return number influence, string? group, boolean known
function Territories.playerInfluence(source, id)
    local zone = zones[id]

    if not zone then return 0, nil, false end

    local group = groupOf(zone, playerJob(source))

    if group and zone.owner == group then return zone.influence, group, true end

    return 0, group, true
end

---@param id string
function Territories.get(id)
    local zone = zones[id]

    if not zone then return end

    return {
        id = zone.id,
        label = zone.label,
        owner = zone.owner,
        influence = zone.influence,
        status = zone.status,
        counts = table.clone(zone.counts),
    }
end

function Territories.set(id, owner, influence)
    local zone = zones[id]

    if not zone then return false end

    zone.owner = owner
    zone.influence = math.max(0, math.min(100, tonumber(influence) or 0))

    if not owner then zone.influence = 0 end

    zone.dirty = true

    TriggerClientEvent('ox_inventory:territoryOwners', -1, broadcastOwners())

    return true
end

exports('GetTerritory', Territories.get)
exports('GetTerritories', function()
    local list = {}

    for i = 1, #order do list[#list + 1] = Territories.get(order[i]) end

    return list
end)
exports('SetTerritory', Territories.set)
exports('GetTerritoryInfluence', function(id, job)
    local zone = zones[id]

    if not zone then return 0 end

    local group = groupOf(zone, job)

    return group and zone.owner == group and zone.influence or 0
end)
exports('GetPlayerTerritoryInfluence', Territories.playerInfluence)

return Territories
