if not lib then return end

-- Garagens, depósitos e garagens de organizações (tabela `owned_vehicles`). Pontos em data/garages.lua.
-- O servidor valida tudo: quem é o dono, em que estado está o veículo e se o jogador está perto do ponto.

local cfg = lib.load('data.garages')

if not cfg or cfg.enabled == false then return end

local USE_DISTANCE = 12.0

---@alias GarageKind 'garage' | 'impound' | 'org'

---Ponto de configuração (e o sítio onde se abre ou guarda) para o tipo e índice pedidos.
---@param kind GarageKind
---@param index string | number
---@param action 'open' | 'store'
---@return vector3? coords, table? point
local function getPoint(kind, index, action)
    if kind == 'garage' then
        local p = cfg.Garages and cfg.Garages[tonumber(index) or index]

        return p and (action == 'store' and p.delete or p.location), p
    elseif kind == 'impound' then
        local p = cfg.Impounded and cfg.Impounded[tonumber(index) or index]

        return p and p.location, p
    elseif kind == 'org' then
        local p = cfg.orgs and cfg.orgs[index]

        return p and (action == 'store' and p.deletePoint or p.coords), p
    end
end

---@param source number
---@param coords vector3?
local function isNear(source, coords)
    if not coords then return false end

    local ped = GetPlayerPed(source)

    return ped ~= 0 and #(GetEntityCoords(ped) - vec3(coords.x, coords.y, coords.z)) <= USE_DISTANCE
end

---@param kind GarageKind
---@param index string | number
---@param action 'open' | 'store'
---@return table? player, table? point, string? ownerKey, string? error
local function validate(source, kind, index, action)
    local player = server.GetPlayerFromId and server.GetPlayerFromId(source)

    if not player then return end

    local coords, point = getPoint(kind, index, action)

    if not point then return end
    if not isNear(source, coords) then return end

    if kind == 'org' and player.job?.name ~= index then return nil, nil, nil, 'garage_wrong_job' end

    return player, point, kind == 'org' and ('job:%s'):format(index) or player.identifier
end

CreateThread(function()
    MySQL.ready(function()
        local ok, err = pcall(MySQL.query.await, [[CREATE TABLE IF NOT EXISTS `ox_garage_vehicles` (
            `plate` VARCHAR(12) NOT NULL,
            `owner_key` VARCHAR(60) NOT NULL,
            `alias` VARCHAR(48) NOT NULL DEFAULT '',
            `favorite` TINYINT(1) NOT NULL DEFAULT 0,
            PRIMARY KEY (`plate`, `owner_key`)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci]])

        if not ok then warn(('não foi possível criar a tabela ox_garage_vehicles: %s'):format(err)) end
    end)
end)

---@param plate string
local function trim(plate)
    return (tostring(plate):gsub('^%s*(.-)%s*$', '%1'))
end

---@param alias any
---@return string
local function cleanAlias(alias)
    if type(alias) ~= 'string' then return '' end

    alias = alias:gsub('[%c]', ''):gsub('^%s*(.-)%s*$', '%1')

    local length = utf8.len(alias)

    if not length then return '' end

    if length > 16 then alias = alias:sub(1, (utf8.offset(alias, 17) or #alias + 1) - 1) end

    return alias
end

---Linhas do jogador/organização que cada tipo de ponto mostra.
---@return table[]
local function queryVehicles(kind, point, player, ownerKey)
    local rows

    if kind == 'garage' then
        rows = MySQL.query.await('SELECT `plate`, `vehicle`, `stored` FROM `owned_vehicles` WHERE `owner` = ? AND `type` = ? AND `stored` = 1 AND `job` IS NULL',
            { player.identifier, point.type or 'car' })
    elseif kind == 'impound' then
        rows = MySQL.query.await('SELECT `plate`, `vehicle`, `stored` FROM `owned_vehicles` WHERE `owner` = ? AND `stored` IN (0, 2)', { player.identifier })
    else
        rows = MySQL.query.await('SELECT `plate`, `vehicle`, `stored` FROM `owned_vehicles` WHERE `job` = ?', { player.job.name })
    end

    local meta = MySQL.query.await('SELECT `plate`, `alias`, `favorite` FROM `ox_garage_vehicles` WHERE `owner_key` = ?', { ownerKey }) or {}
    local byPlate = {}

    for i = 1, #meta do byPlate[trim(meta[i].plate)] = meta[i] end

    local list = {}

    for i = 1, #(rows or {}) do
        local row = rows[i]
        local props = row.vehicle and json.decode(row.vehicle)

        if props then
            local plate = trim(row.plate)
            local m = byPlate[plate]

            list[#list + 1] = {
                id = plate,
                plate = plate,
                props = props,
                alias = m and m.alias or '',
                favorite = m and m.favorite == 1 or false,
                inGarage = kind ~= 'org' or row.stored == 1,
            }
        end
    end

    return list
end

lib.callback.register('ox_inventory:garage:list', function(source, kind, index)
    local player, point, ownerKey, err = validate(source, kind, index, 'open')

    if not player then return nil, err end

    return queryVehicles(kind, point, player, ownerKey)
end)

---@param plate string
---@return boolean
local function isOnMap(plate)
    plate = trim(plate):upper()

    for _, entity in ipairs(GetAllVehicles()) do
        if trim(GetVehicleNumberPlateText(entity) or ''):upper() == plate then return true end
    end

    return false
end

lib.callback.register('ox_inventory:garage:takeOut', function(source, kind, index, plate)
    local player, point, _, err = validate(source, kind, index, 'open')

    if not player then return nil, err end
    if type(plate) ~= 'string' then return end

    local row

    if kind == 'garage' then
        row = MySQL.single.await('SELECT `vehicle` FROM `owned_vehicles` WHERE TRIM(`plate`) = ? AND `owner` = ? AND `type` = ? AND `stored` = 1 AND `job` IS NULL',
            { trim(plate), player.identifier, point.type or 'car' })
    elseif kind == 'impound' then
        row = MySQL.single.await('SELECT `vehicle` FROM `owned_vehicles` WHERE TRIM(`plate`) = ? AND `owner` = ? AND `stored` IN (0, 2)', { trim(plate), player.identifier })

        if row and isOnMap(plate) then return nil, 'garage_in_map' end

        local price = tonumber(cfg.poundPrice) or 0

        if row and price > 0 then
            if player.getMoney() >= price then
                player.removeMoney(price, 'Depósito')
            elseif player.getAccount('bank').money >= price then
                player.removeAccountMoney('bank', price, 'Depósito')
            else
                return nil, 'garage_no_money'
            end
        end
    else
        row = MySQL.single.await('SELECT `vehicle` FROM `owned_vehicles` WHERE TRIM(`plate`) = ? AND `job` = ? AND `stored` = 1', { trim(plate), player.job.name })
    end

    if not row then return nil, 'garage_unavailable' end

    local props = json.decode(row.vehicle)

    if not props then return nil, 'garage_unavailable' end

    MySQL.update.await('UPDATE `owned_vehicles` SET `stored` = 2 WHERE TRIM(`plate`) = ?', { trim(plate) })

    return props
end)

lib.callback.register('ox_inventory:garage:store', function(source, kind, index, props)
    local player, _, _, err = validate(source, kind, index, 'store')

    if not player then return false, err end
    if type(props) ~= 'table' or type(props.plate) ~= 'string' then return false end

    local plate = trim(props.plate)
    local row

    if kind == 'org' then
        row = MySQL.single.await('SELECT 1 AS ok FROM `owned_vehicles` WHERE TRIM(`plate`) = ? AND `job` = ?', { plate, player.job.name })
    else
        row = MySQL.single.await('SELECT 1 AS ok FROM `owned_vehicles` WHERE TRIM(`plate`) = ? AND `owner` = ? AND `job` IS NULL', { plate, player.identifier })
    end

    if not row then return false, 'garage_not_yours' end

    MySQL.update.await('UPDATE `owned_vehicles` SET `stored` = 1, `vehicle` = ? WHERE TRIM(`plate`) = ?', { json.encode(props), plate })

    return true
end)

lib.callback.register('ox_inventory:garage:favorite', function(source, kind, index, plate)
    local player, _, ownerKey = validate(source, kind, index, 'open')

    if not player or type(plate) ~= 'string' then return false end

    plate = trim(plate)

    MySQL.update.await('INSERT INTO `ox_garage_vehicles` (`plate`, `owner_key`, `favorite`) VALUES (?, ?, 1) ON DUPLICATE KEY UPDATE `favorite` = 1 - `favorite`',
        { plate, ownerKey })

    return true
end)

lib.callback.register('ox_inventory:garage:alias', function(source, kind, index, plate, alias)
    local player, _, ownerKey = validate(source, kind, index, 'open')

    if not player or type(plate) ~= 'string' then return false end

    plate = trim(plate)
    alias = cleanAlias(alias)

    MySQL.update.await('INSERT INTO `ox_garage_vehicles` (`plate`, `owner_key`, `alias`) VALUES (?, ?, ?) ON DUPLICATE KEY UPDATE `alias` = VALUES(`alias`)',
        { plate, ownerKey, alias })

    return true
end)
