if not lib then return end

-- Banco no inventário (servidor): contas, histórico e operações. O cliente só pede; aqui valida-se tudo
-- (sessão aberta junto a um ATM/balcão, distância, saldo, espaço no inventário, acesso a contas partilhadas).
local cfg = lib.load('data.banks')

if not cfg or cfg.enabled == false then return end

local Inventory = require 'modules.inventory.server'

local ESX = setmetatable({}, {
    __index = function(_, index)
        return exports.es_extended:getSharedObject()[index]
    end
})

local SESSION_RANGE = 8.0 -- o jogador pode afastar-se até aqui do ponto onde abriu
local OPEN_RANGE = 6.0
local MAX_INT = 2000000000

---@class BankSession
---@field coords vector3

local sessions = {} ---@type table<number, BankSession>
local busy = {} ---@type table<number, boolean>

---------------------------------------------------------------------------------------------------------------
-- Base de dados

CreateThread(function()
    MySQL.ready(function()
        local ok, err = pcall(MySQL.query.await, [[CREATE TABLE IF NOT EXISTS `ox_bank_transactions` (
            `id` INT UNSIGNED NOT NULL AUTO_INCREMENT,
            `account` VARCHAR(70) NOT NULL,
            `kind` VARCHAR(16) NOT NULL,
            `amount` INT NOT NULL,
            `note` VARCHAR(80) NOT NULL DEFAULT '',
            `other` VARCHAR(80) NOT NULL DEFAULT '',
            `time` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
            PRIMARY KEY (`id`),
            KEY `account` (`account`, `id`)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci]])

        if not ok then return lib.print.error(('[banco] não foi possível criar ox_bank_transactions: %s'):format(err)) end

        ok, err = pcall(MySQL.query.await, [[CREATE TABLE IF NOT EXISTS `ox_bank_access` (
            `owner` VARCHAR(60) NOT NULL,
            `owner_name` VARCHAR(60) NOT NULL DEFAULT '',
            `guest` VARCHAR(60) NOT NULL,
            `guest_name` VARCHAR(60) NOT NULL DEFAULT '',
            PRIMARY KEY (`owner`, `guest`),
            KEY `guest` (`guest`)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci]])

        if not ok then lib.print.error(('[banco] não foi possível criar ox_bank_access: %s'):format(err)) end
    end)
end)

---@param account string
---@param kind string
---@param amount integer
---@param note? string
---@param other? string
local function log(account, kind, amount, note, other)
    MySQL.insert('INSERT INTO `ox_bank_transactions` (`account`, `kind`, `amount`, `note`, `other`) VALUES (?, ?, ?, ?, ?)',
        { account, kind, amount, note or '', other or '' })
end

---------------------------------------------------------------------------------------------------------------
-- Contas

---@class BankAccount
---@field id string
---@field key string          chave do histórico
---@field type 'personal' | 'society' | 'friend'
---@field label string
---@field balance fun(): integer
---@field add fun(n: integer)
---@field remove fun(n: integer)
---@field owner? string       identifier do dono (partilhadas)

---@param job string
local function getSociety(job)
    local account

    local function shared(name)
        local acc

        pcall(TriggerEvent, 'esx_addonaccount:getSharedAccount', name, function(a) acc = a end)

        return acc
    end

    account = shared(('society_%s'):format(job))

    -- o esx_society pode ter registado a sociedade com outro nome de conta
    if not account then
        local society

        pcall(TriggerEvent, 'esx_society:getSociety', job, function(s) society = s end)

        if society and society.account then account = shared(society.account) end
    end

    if not account then account = shared(job) end

    return account
end

---@param player table
---@return boolean
local function canBusiness(player)
    local job = player.job

    if not job or not job.name or job.name == 'unemployed' then return false end

    local ranks = cfg.businessOverrides and cfg.businessOverrides[job.name] or cfg.businessRanks

    return ranks and ranks[job.grade_name] == true or false
end

---@param player table
---@return BankAccount
local function personalAccount(player)
    return {
        id = 'personal',
        key = 'p:' .. player.identifier,
        type = 'personal',
        label = player.getName(),
        balance = function() return player.getAccount('bank').money end,
        add = function(n) player.addAccountMoney('bank', n) end,
        remove = function(n) player.removeAccountMoney('bank', n) end,
    }
end

---@param player table
---@return BankAccount?
local function societyAccount(player)
    if not canBusiness(player) then
        local job = player.job or {}

        if job.grade_name == 'boss' then lib.print.warn(('banco: job "%s" grau "%s" sem permissão (businessRanks)'):format(tostring(job.name), tostring(job.grade_name))) end

        return
    end

    local acc = getSociety(player.job.name)

    if not acc then
        lib.print.warn(('banco: conta da empresa não encontrada para o job "%s" (esx_addonaccount society_%s)'):format(player.job.name, player.job.name))

        return
    end

    return {
        id = 'society',
        key = 's:' .. player.job.name,
        type = 'society',
        label = player.job.label or player.job.name,
        balance = function() return acc.money end,
        add = function(n) acc.addMoney(n) end,
        remove = function(n) acc.removeMoney(n) end,
    }
end

---Conta pessoal de outra pessoa a que o jogador tem acesso (o dono tem de estar online).
---@param player table
---@param owner string
---@return BankAccount? account, string? error
local function friendAccount(player, owner)
    if type(owner) ~= 'string' or owner == player.identifier then return end

    local row = MySQL.single.await('SELECT `owner_name` FROM `ox_bank_access` WHERE `owner` = ? AND `guest` = ?', { owner, player.identifier })

    if not row then return nil, 'bank_no_access' end

    local target = ESX.GetPlayerFromIdentifier(owner)

    if not target then return nil, 'bank_owner_offline' end

    local account = personalAccount(target)

    account.id = 'friend:' .. owner
    account.type = 'friend'
    account.label = row.owner_name ~= '' and row.owner_name or target.getName()
    account.owner = owner

    return account
end

---@param player table
---@param id string
---@return BankAccount? account, string? error
local function resolve(player, id)
    if id == 'personal' then return personalAccount(player) end

    if id == 'society' then
        local account = societyAccount(player)

        return account, not account and 'bank_no_business' or nil
    end

    if type(id) == 'string' and id:sub(1, 7) == 'friend:' then return friendAccount(player, id:sub(8)) end

    return nil, 'bank_invalid'
end

---------------------------------------------------------------------------------------------------------------
-- Estado enviado ao painel

---@param key string
local function history(key)
    local rows = MySQL.query.await([[SELECT `kind`, `amount`, `note`, `other`, UNIX_TIMESTAMP(`time`) AS `t` FROM `ox_bank_transactions`
        WHERE `account` = ? AND `time` > (NOW() - INTERVAL ? DAY) ORDER BY `id` DESC LIMIT ?]],
        { key, tonumber(cfg.historyDays) or 7, tonumber(cfg.maxHistory) or 60 }) or {}

    local out = {}

    for i = 1, #rows do
        local r = rows[i]

        out[i] = { kind = r.kind, amount = r.amount, note = r.note, other = r.other, time = r.t }
    end

    return out
end

---@param player table
local function buildState(player)
    local accounts = {}
    local list = { personal = personalAccount(player) }
    local order = { 'personal' }

    local society = societyAccount(player)

    if society then
        list.society = society
        order[#order + 1] = 'society'
    end

    local guestRows = MySQL.query.await('SELECT `owner`, `owner_name` FROM `ox_bank_access` WHERE `guest` = ?', { player.identifier }) or {}

    for i = 1, #guestRows do
        local account = friendAccount(player, guestRows[i].owner)

        if account then
            list[account.id] = account
            order[#order + 1] = account.id
        end
    end

    for i = 1, #order do
        local a = list[order[i]]

        accounts[i] = {
            id = a.id,
            type = a.type,
            label = a.label,
            balance = a.balance(),
            history = history(a.key),
        }
    end

    local shared = MySQL.query.await('SELECT `guest`, `guest_name` FROM `ox_bank_access` WHERE `owner` = ?', { player.identifier }) or {}
    local sharedOut = {}

    for i = 1, #shared do
        sharedOut[i] = { identifier = shared[i].guest, name = shared[i].guest_name }
    end

    return {
        accounts = accounts,
        shared = sharedOut,
        cash = Inventory.GetItemCount(player.source, 'money') or 0,
        currency = cfg.currency or '€',
        maxShared = cfg.maxShared or 5,
        name = player.getName(),
        serverId = player.source,
    }
end

---------------------------------------------------------------------------------------------------------------
-- Sessão (abrir junto a um ATM ou balcão)

---@param source number
---@param coords vector3
local function near(source, coords, range)
    local ped = GetPlayerPed(source)

    return ped ~= 0 and #(GetEntityCoords(ped) - coords) <= range
end

---@param source number
---@param origin { kind: 'atm' | 'bank', index?: integer, coords?: vector3 }
---@return vector3?
local function originCoords(source, origin)
    if type(origin) ~= 'table' then return end

    if origin.kind == 'bank' then
        local bank = cfg.banks and cfg.banks[tonumber(origin.index)]

        return bank and vec3(bank.coords.x, bank.coords.y, bank.coords.z)
    end

    if origin.kind == 'atm' and type(origin.coords) == 'table' then
        local x, y, z = tonumber(origin.coords.x), tonumber(origin.coords.y), tonumber(origin.coords.z)

        if not (x and y and z) then return end

        local claimed = vec3(x, y, z)

        if cfg.strictATM then
            for i = 1, #(cfg.atmCoords or {}) do
                local c = cfg.atmCoords[i]

                if #(vec3(c.x, c.y, c.z) - claimed) < 1.5 and near(source, claimed, OPEN_RANGE) then return claimed end
            end

            return
        end

        return near(source, claimed, OPEN_RANGE) and claimed or nil
    end
end

---@param source number
---@return table? player
local function activePlayer(source)
    local session = sessions[source]

    if not session then return end

    local player = server.GetPlayerFromId(source)

    if not player or not near(source, session.coords, SESSION_RANGE) then
        sessions[source] = nil

        return
    end

    return player
end

lib.callback.register('ox_inventory:bank:open', function(source, origin)
    local player = server.GetPlayerFromId(source)

    if not player then return end

    local coords = originCoords(source, origin)

    if not coords then return nil, 'bank_too_far' end

    sessions[source] = { coords = coords }

    return buildState(player)
end)

lib.callback.register('ox_inventory:bank:refresh', function(source)
    local player = activePlayer(source)

    if not player then return nil, 'bank_too_far' end

    return buildState(player)
end)

AddEventHandler('playerDropped', function()
    sessions[source] = nil
    busy[source] = nil
end)

RegisterNetEvent('ox_inventory:bankClosed', function()
    sessions[source] = nil
end)

---Empurra os saldos para o cliente (HUD do topo escuta estes eventos) logo após uma operação.
---@param player table?
local function pushAccounts(player)
    if not player then return end

    local bank = player.getAccount('bank')
    local cash = Inventory.GetItemCount(player.source, 'money') or 0

    -- tabelas montadas à mão: não dependem dos campos extra de cada fork do ESX
    TriggerClientEvent('esx:setAccountMoney', player.source, { name = 'bank', label = bank.label or 'Bank', money = bank.money })
    TriggerClientEvent('esx:setAccountMoney', player.source, { name = 'money', label = 'Money', money = cash })
    TriggerClientEvent('ox_inventory:bankChanged', player.source, { bank = bank.money, cash = cash })
end

---Dinheiro da empresa (o "maleta" do HUD): avisa todos os jogadores desse job.
---@param job string
local function pushSociety(job)
    local acc = getSociety(job)

    if not acc then return end

    local ok, players = pcall(ESX.GetExtendedPlayers, 'job', job)

    if not ok or type(players) ~= 'table' then return end

    for i = 1, #players do
        TriggerClientEvent('esx_addonaccount:setMoney', players[i].source, ('society_%s'):format(job), acc.money)
    end
end

---------------------------------------------------------------------------------------------------------------
-- Operações

---@param value any
---@return integer?
local function parseAmount(value)
    local n = tonumber(value)

    if not n or n ~= n or n < 1 or n > MAX_INT then return end

    n = math.floor(n)

    local max = tonumber(cfg.maxAmount) or 0

    if max > 0 and n > max then return end

    return n
end

---@param value any
local function cleanNote(value)
    if type(value) ~= 'string' then return '' end

    value = value:gsub('[%c]', ' '):gsub('^%s+', ''):gsub('%s+$', '')

    return value:sub(1, 60)
end

---@param source number
---@param action 'deposit' | 'withdraw' | 'transfer'
---@param accountId string
---@param amountRaw any
---@param extra any   ID do jogador (transferência)
---@param noteRaw any
---@return boolean ok, string key, table? state
local function perform(source, action, accountId, amountRaw, extra, noteRaw)
    local player = activePlayer(source)

    if not player then return false, 'bank_too_far' end

    local amount = parseAmount(amountRaw)

    if not amount then return false, 'bank_invalid_amount' end

    local account, err = resolve(player, accountId)

    if not account then return false, err or 'bank_invalid' end

    local actor = player.getName()
    local other = account.type == 'friend' and actor or ''

    if action == 'deposit' then
        if (Inventory.GetItemCount(source, 'money') or 0) < amount then return false, 'bank_no_cash' end

        if not Inventory.RemoveItem(source, 'money', amount) then return false, 'bank_no_cash' end

        account.add(amount)
        log(account.key, 'deposit', amount, '', other)

        return true, 'bank_deposited'
    elseif action == 'withdraw' then
        if account.balance() < amount then return false, 'bank_no_funds' end

        if not Inventory.CanCarryItem(source, 'money', amount) then return false, 'bank_no_space' end

        account.remove(amount)

        if not Inventory.AddItem(source, 'money', amount) then
            account.add(amount)

            return false, 'bank_no_space'
        end

        log(account.key, 'withdraw', amount, '', other)

        return true, 'bank_withdrew'
    elseif action == 'transfer' then
        local targetId = tonumber(extra)

        if not targetId or targetId == source then return false, 'bank_invalid_target' end

        if amount < (tonumber(cfg.minTransfer) or 1) then return false, 'bank_invalid_amount' end

        local target = server.GetPlayerFromId(targetId)

        if not target then return false, 'bank_invalid_target' end

        if account.balance() < amount then return false, 'bank_no_funds' end

        local note = cleanNote(noteRaw)
        local to = personalAccount(target)

        account.remove(amount)
        to.add(amount)

        log(account.key, 'transfer_out', amount, note, target.getName())
        log(to.key, 'transfer_in', amount, note, account.type == 'personal' and actor or account.label)

        TriggerClientEvent('ox_inventory:bankNotice', targetId, 'bank_received', amount, account.type == 'personal' and actor or account.label)

        return true, 'bank_transferred'
    end

    return false, 'bank_invalid'
end

lib.callback.register('ox_inventory:bank:do', function(source, action, accountId, amount, extra, note)
    if busy[source] then return false, 'bank_busy' end

    if action ~= 'deposit' and action ~= 'withdraw' and action ~= 'transfer' then return false, 'bank_invalid' end

    if type(accountId) ~= 'string' or #accountId > 80 then return false, 'bank_invalid' end

    busy[source] = true

    local ok, result, key = pcall(perform, source, action, accountId, amount, extra, note)

    busy[source] = nil

    if not ok then
        lib.print.error(('[banco] erro em %s (%s): %s'):format(action, source, result))

        return false, 'bank_invalid'
    end

    local player = server.GetPlayerFromId(source)

    if result then
        pushAccounts(player)

        -- dono da conta partilhada e destinatário da transferência
        local owner = type(accountId) == 'string' and accountId:sub(1, 7) == 'friend:' and ESX.GetPlayerFromIdentifier(accountId:sub(8))

        if owner and owner.source ~= source then pushAccounts(owner) end

        if accountId == 'society' and player and player.job then pushSociety(player.job.name) end

        if action == 'transfer' then pushAccounts(server.GetPlayerFromId(tonumber(extra))) end
    end

    -- pcall devolve (true, ok, key): `result` = ok, `key` = mensagem
    return result, key, result and player and buildState(player) or nil
end)

---------------------------------------------------------------------------------------------------------------
-- Acesso partilhado

lib.callback.register('ox_inventory:bank:grant', function(source, targetId)
    local player = activePlayer(source)

    if not player then return false, 'bank_too_far' end

    targetId = tonumber(targetId)

    local target = targetId and targetId ~= source and server.GetPlayerFromId(targetId)

    if not target then return false, 'bank_invalid_target' end

    local count = MySQL.scalar.await('SELECT COUNT(*) FROM `ox_bank_access` WHERE `owner` = ?', { player.identifier }) or 0

    if count >= (tonumber(cfg.maxShared) or 5) then return false, 'bank_share_limit' end

    MySQL.update.await([[INSERT INTO `ox_bank_access` (`owner`, `owner_name`, `guest`, `guest_name`) VALUES (?, ?, ?, ?)
        ON DUPLICATE KEY UPDATE `owner_name` = VALUES(`owner_name`), `guest_name` = VALUES(`guest_name`)]],
        { player.identifier, player.getName(), target.identifier, target.getName() })

    return true, 'bank_shared', buildState(player)
end)

---Dono retira o acesso a um convidado (`guest`) ou o convidado sai de uma conta (`owner`).
lib.callback.register('ox_inventory:bank:revoke', function(source, owner, guest)
    local player = activePlayer(source)

    if not player then return false, 'bank_too_far' end

    if type(owner) == 'string' and owner ~= '' and #owner <= 60 then
        MySQL.update.await('DELETE FROM `ox_bank_access` WHERE `owner` = ? AND `guest` = ?', { owner, player.identifier })
    elseif type(guest) == 'string' and guest ~= '' and #guest <= 60 then
        MySQL.update.await('DELETE FROM `ox_bank_access` WHERE `owner` = ? AND `guest` = ?', { player.identifier, guest })
    else
        return false, 'bank_invalid'
    end

    return true, 'bank_unshared', buildState(player)
end)

-- limpeza de histórico antigo ao arrancar
CreateThread(function()
    MySQL.ready(function()
        pcall(MySQL.update.await, 'DELETE FROM `ox_bank_transactions` WHERE `time` < (NOW() - INTERVAL 60 DAY)')
    end)
end)
