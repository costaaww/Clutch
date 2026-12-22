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

---O dono dos saldos (data/banks.lua). Exports:
---  bankNear(source): boolean                    o jogador pode usar o banco agora?
---  bankGet(identifier): integer                 saldo
---  bankAdd(identifier, n): boolean              põe (false = não ficou gravado)
---  bankTake(identifier, n): boolean             tira, só se houver tanto
---  bankReceive(identifier, name, n): boolean     põe na conta de outra pessoa, mesmo que ainda não a tenha aberto
---  bankAccount(id): table?                      ID fixo -> { identifier, name, pid, source? }, também com a pessoa offline
---  bankNames(identifiers): table                { [identifier] = { name, pid } }
---  bankName(source): string?, integer?          nome e ID fixo mostrados
local bank = exports[cfg.provider]

local MAX_INT = 2000000000

local sessions = {} ---@type table<number, true>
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

---Pagamento feito com o saldo por quem o guarda (cfg.provider): fica nos movimentos da conta.
---@param identifier string
---@param amount integer
---@param note string
exports('bankPurchase', function(identifier, amount, note)
    if GetInvokingResource() ~= cfg.provider then return end

    log('p:' .. identifier, 'purchase', amount, note)
end)

---------------------------------------------------------------------------------------------------------------
-- Contas

---@class BankAccount
---@field id string
---@field key string          chave do histórico
---@field type 'personal' | 'friend'
---@field label string
---@field balance fun(): integer
---@field add fun(n: integer): boolean       ficou gravado?
---@field remove fun(n: integer): boolean    havia saldo e saiu?
---@field owner? string       identifier do dono (partilhadas)

---@param player table
---@return string name, integer? id
local function nameOf(player)
    local name, id = bank:bankName(player.source)

    return name or player.getName(), id
end

---@param name string
---@param id? integer
local function withId(name, id)
    return id and ('%s (#%s)'):format(name, id) or name
end

---@param player table
---@return BankAccount
local function personalAccount(player)
    return {
        id = 'personal',
        key = 'p:' .. player.identifier,
        type = 'personal',
        label = withId(nameOf(player)),
        balance = function() return bank:bankGet(player.identifier) end,
        add = function(n) return bank:bankAdd(player.identifier, n) end,
        remove = function(n) return bank:bankTake(player.identifier, n) end,
    }
end

---Conta pessoal de outra pessoa a que o jogador tem acesso (o dono tem de estar online).
---@param player table
---@param owner string
---@return BankAccount? account, string? error
local function friendAccount(player, owner)
    if type(owner) ~= 'string' or owner == player.identifier then return end

    local row = MySQL.single.await('SELECT `owner` FROM `ox_bank_access` WHERE `owner` = ? AND `guest` = ?', { owner, player.identifier })

    if not row then return nil, 'bank_no_access' end

    local target = ESX.GetPlayerFromIdentifier(owner)

    if not target then return nil, 'bank_owner_offline' end

    local account = personalAccount(target)

    account.id = 'friend:' .. owner
    account.type = 'friend'
    account.owner = owner

    return account
end

---@param player table
---@param id string
---@return BankAccount? account, string? error
local function resolve(player, id)
    if id == 'personal' then return personalAccount(player) end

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

    local guestRows = MySQL.query.await('SELECT `owner` FROM `ox_bank_access` WHERE `guest` = ?', { player.identifier }) or {}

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
    local sharedOut, guests = {}, {}

    for i = 1, #shared do guests[i] = shared[i].guest end

    local names = bank:bankNames(guests) or {}

    for i = 1, #shared do
        local guest = names[shared[i].guest]

        sharedOut[i] = { identifier = shared[i].guest, name = guest and guest.name or shared[i].guest_name, pid = guest and guest.pid }
    end

    local name, shownId = nameOf(player)

    return {
        accounts = accounts,
        shared = sharedOut,
        cash = Inventory.GetItemCount(player.source, 'money') or 0,
        currency = cfg.currency or '€',
        maxShared = cfg.maxShared or 5,
        name = name,
        pid = shownId,
    }
end

---------------------------------------------------------------------------------------------------------------
-- Sessão (só enquanto estiver ao pé de um NPC do banco)

---@param source number
---@return table? player
local function activePlayer(source)
    if not sessions[source] then return end

    local player = server.GetPlayerFromId(source)

    if not player or not bank:bankNear(source) then
        sessions[source] = nil

        return
    end

    return player
end

lib.callback.register('ox_inventory:bank:open', function(source)
    local player = server.GetPlayerFromId(source)

    if not player then return end

    if not bank:bankNear(source) then return nil, 'bank_too_far' end

    sessions[source] = true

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
---@param extra any   ID fixo do jogador (transferência)
---@param noteRaw any
---@return boolean ok, string key, table? state
local function perform(source, action, accountId, amountRaw, extra, noteRaw)
    local player = activePlayer(source)

    if not player then return false, 'bank_too_far' end

    local amount = parseAmount(amountRaw)

    if not amount then return false, 'bank_invalid_amount' end

    local account, err = resolve(player, accountId)

    if not account then return false, err or 'bank_invalid' end

    local actor = withId(nameOf(player))
    local other = account.type == 'friend' and actor or ''

    if action == 'deposit' then
        if (Inventory.GetItemCount(source, 'money') or 0) < amount then return false, 'bank_no_cash' end

        if not Inventory.RemoveItem(source, 'money', amount) then return false, 'bank_no_cash' end

        if not account.add(amount) then
            Inventory.AddItem(source, 'money', amount)

            return false, 'bank_invalid'
        end

        log(account.key, 'deposit', amount, '', other)

        return true, 'bank_deposited'
    elseif action == 'withdraw' then
        if account.balance() < amount then return false, 'bank_no_funds' end

        if not Inventory.CanCarryItem(source, 'money', amount) then return false, 'bank_no_space' end

        if not account.remove(amount) then return false, 'bank_no_funds' end

        if not Inventory.AddItem(source, 'money', amount) then
            account.add(amount)

            return false, 'bank_no_space'
        end

        log(account.key, 'withdraw', amount, '', other)

        return true, 'bank_withdrew'
    elseif action == 'transfer' then
        if amount < (tonumber(cfg.minTransfer) or 1) then return false, 'bank_invalid_amount' end

        local target = bank:bankAccount(tonumber(extra))

        if not target then return false, 'bank_no_account' end
        if target.identifier == player.identifier or account.key == 'p:' .. target.identifier then return false, 'bank_self' end
        if account.balance() < amount then return false, 'bank_no_funds' end

        local note = cleanNote(noteRaw)
        local from = account.type == 'personal' and actor or account.label

        if not account.remove(amount) then return false, 'bank_no_funds' end

        if not bank:bankReceive(target.identifier, target.name, amount) then
            account.add(amount)

            return false, 'bank_invalid'
        end

        log(account.key, 'transfer_out', amount, note, withId(target.name, target.pid))
        log('p:' .. target.identifier, 'transfer_in', amount, note, from)

        if target.source then TriggerClientEvent('ox_inventory:bankNotice', target.source, 'bank_received', amount, from) end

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

    -- pcall devolve (true, ok, key): `result` = ok, `key` = mensagem
    return result, key, result and player and buildState(player) or nil
end)

---------------------------------------------------------------------------------------------------------------
-- Acesso partilhado

lib.callback.register('ox_inventory:bank:grant', function(source, pid)
    local player = activePlayer(source)

    if not player then return false, 'bank_too_far' end

    local target = bank:bankAccount(tonumber(pid))

    if not target then return false, 'bank_no_account' end
    if target.identifier == player.identifier then return false, 'bank_self' end

    local count = MySQL.scalar.await('SELECT COUNT(*) FROM `ox_bank_access` WHERE `owner` = ?', { player.identifier }) or 0

    if count >= (tonumber(cfg.maxShared) or 5) then return false, 'bank_share_limit' end

    MySQL.update.await([[INSERT INTO `ox_bank_access` (`owner`, `owner_name`, `guest`, `guest_name`) VALUES (?, ?, ?, ?)
        ON DUPLICATE KEY UPDATE `owner_name` = VALUES(`owner_name`), `guest_name` = VALUES(`guest_name`)]],
        { player.identifier, (nameOf(player)), target.identifier, target.name })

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

