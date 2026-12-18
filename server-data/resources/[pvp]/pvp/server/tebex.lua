-- Entrega de Coins compradas na Tebex. A Tebex corre estes comandos na consola do servidor (nunca um jogador):
--   clutch_coins <fivemId> <coins> <transactionId>
--       Crédito. fivemId = {id} da Tebex (número da conta cfx.re; também aceita "fivem:123").
--       Cada transactionId só credita uma vez. Se a conta ainda não existir (nunca entrou), fica pendente e é
--       creditada quando o jogador entrar com essa conta cfx.re.
--   clutch_coins_revoke <fivemId> <coins> <transactionId> [refunded|chargeback]
--       Reembolso/chargeback. Tira as Coins (o saldo nunca fica negativo: fica a 0). Só tira uma vez.
--       Se a compra ainda estava pendente, só a cancela.
-- Pacotes na Tebex: comando "clutch_coins {id} <coins> {transaction}" ao comprar e
-- "clutch_coins_revoke {id} <coins> {transaction}" em refund/chargeback, sem exigir o jogador online.
Tebex = {}

local MAX_COINS = 1000000

local function log(text, ...)
    print(('^5[tebex]^7 ' .. text):format(...))
end

--- "123", "fivem:123" → "123" (nil se não for um número).
local function parseFivem(value)
    value = tostring(value or ''):gsub('^fivem:', '')
    return value:match('^%d+$') and #value <= 20 and value or nil
end

local function parseArgs(args)
    local fivem = parseFivem(args[1])
    local coins = math.tointeger(tonumber(args[2]))
    local tx = args[3]
    if not fivem or not coins or coins <= 0 or coins > MAX_COINS then return nil end
    if type(tx) ~= 'string' or #tx == 0 or #tx > 64 or not tx:match('^[%w%-_%.]+$') then return nil end
    return fivem, coins, tx
end

--- Conta (identifier) ligada a esta conta cfx.re, a mais recente se houver várias.
local function accountFor(fivem)
    return MySQL.scalar.await([[SELECT i.identifier FROM pvp_player_ids i JOIN pvp_players p ON p.identifier = i.identifier
        WHERE i.value = ? ORDER BY i.last_seen DESC LIMIT 1]], { 'fivem:' .. fivem })
end

local function onlineSource(identifier)
    for src, p in pairs(PVP.Players) do
        if p.identifier == identifier then return src, p end
    end
end

--- Mexe no saldo e atualiza a NUI se o jogador estiver ligado. Devolve o saldo novo (nil se falhar).
local function applyCoins(identifier, delta, reason, reference)
    local balance = DB.AddCoins(identifier, delta, reason, reference)
    local src, p = onlineSource(identifier)
    if balance and src then
        p.coins = balance
        TriggerClientEvent('pvp:coins', src, balance)
        if delta > 0 then PVP.Notify(src, 'success', T.TebexThanks:format(delta)) end
    end
    return balance
end

--- Credita uma transação gravada (pendente → completed). Só uma chamada ganha a transação.
local function creditPending(tx, identifier, coins)
    local claimed = MySQL.update.await([[UPDATE pvp_tebex_transactions SET status = 'completed', identifier = ?
        WHERE transaction_id = ? AND status = 'pending']], { identifier, tx })
    if claimed ~= 1 then return false end
    local balance = applyCoins(identifier, coins, 'tebex', tx)
    if not balance then -- volta a pendente para tentar de novo
        MySQL.update.await("UPDATE pvp_tebex_transactions SET status = 'pending' WHERE transaction_id = ?", { tx })
        log('^1falhou o crédito de %s (%d Coins a %s); ficou pendente^7', tx, coins, identifier)
        return false
    end
    log('^2%s: %d Coins creditadas a %s (saldo %d)^7', tx, coins, identifier, balance)
    return true
end

local function credit(fivem, coins, tx)
    local inserted = MySQL.update.await([[INSERT IGNORE INTO pvp_tebex_transactions (transaction_id, fivem_id, coins, status)
        VALUES (?, ?, ?, 'pending')]], { tx, fivem, coins })
    if inserted ~= 1 then
        local status = MySQL.scalar.await('SELECT status FROM pvp_tebex_transactions WHERE transaction_id = ?', { tx })
        return log('^3%s já existe (%s): nada creditado^7', tx, tostring(status))
    end
    local identifier = accountFor(fivem)
    if not identifier then
        return log('^3%s: a conta fivem:%s ainda não entrou no servidor; %d Coins pendentes até entrar^7', tx, fivem, coins)
    end
    creditPending(tx, identifier, coins)
end

local function revoke(fivem, coins, tx, status)
    local row = MySQL.single.await('SELECT identifier, coins, status FROM pvp_tebex_transactions WHERE transaction_id = ?', { tx })
    if not row then -- nunca chegou o crédito: fica marcada para que um crédito atrasado não entre
        MySQL.insert.await([[INSERT IGNORE INTO pvp_tebex_transactions (transaction_id, identifier, fivem_id, coins, status)
            VALUES (?, ?, ?, ?, ?)]], { tx, accountFor(fivem), fivem, coins, status })
        return log('^3%s: não havia compra registada; marcada como %s (nada tirado)^7', tx, status)
    end
    if row.status == 'pending' then
        MySQL.update.await("UPDATE pvp_tebex_transactions SET status = ? WHERE transaction_id = ? AND status = 'pending'", { status, tx })
        return log('^3%s: estava pendente; cancelada (%s), nada tirado^7', tx, status)
    end
    if row.status ~= 'completed' then
        return log('^3%s já estava %s: nada tirado^7', tx, row.status)
    end
    local changed = MySQL.update.await("UPDATE pvp_tebex_transactions SET status = ? WHERE transaction_id = ? AND status = 'completed'", { status, tx })
    if changed ~= 1 then return log('^3%s: já revogada noutra chamada^7', tx) end

    local identifier = row.identifier
    local balance = MySQL.scalar.await('SELECT coins FROM pvp_players WHERE identifier = ?', { identifier }) or 0
    local take = math.min(balance, math.min(coins, row.coins))
    if take > 0 then
        local after = applyCoins(identifier, -take, 'refund', tx)
        if not after then
            MySQL.update.await("UPDATE pvp_tebex_transactions SET status = 'completed' WHERE transaction_id = ?", { tx })
            return log('^1%s: falhou a retirada das Coins; volta a completed para tentar de novo^7', tx)
        end
        balance = after
    end
    log('^2%s (%s): %d Coins retiradas a %s (saldo %d)^7', tx, status, take, identifier, balance)
end

RegisterCommand('clutch_coins', function(source, args)
    if source ~= 0 then return end
    local fivem, coins, tx = parseArgs(args)
    if not fivem then return log('Uso: clutch_coins <fivemId> <coins> <transactionId>') end
    credit(fivem, coins, tx)
end, true)

RegisterCommand('clutch_coins_revoke', function(source, args)
    if source ~= 0 then return end
    local fivem, coins, tx = parseArgs(args)
    local status = (args[4] or 'refunded'):lower()
    if not fivem or (status ~= 'refunded' and status ~= 'chargeback') then
        return log('Uso: clutch_coins_revoke <fivemId> <coins> <transactionId> [refunded|chargeback]')
    end
    revoke(fivem, coins, tx, status)
end, true)

--- Ao entrar: credita as compras pendentes desta conta cfx.re (server/main.lua, depois de carregar o jogador).
function Tebex.OnPlayerLoaded(src)
    local p = PVP.Players[src]
    local fivem = parseFivem(GetPlayerIdentifierByType(src, 'fivem'))
    if not p or not fivem then return end
    MySQL.insert.await([[INSERT INTO pvp_player_ids (identifier, value) VALUES (?, ?)
        ON DUPLICATE KEY UPDATE last_seen = NOW()]], { p.identifier, 'fivem:' .. fivem })
    for _, row in ipairs(MySQL.query.await([[SELECT transaction_id, coins FROM pvp_tebex_transactions
        WHERE fivem_id = ? AND status = 'pending' ORDER BY created_at]], { fivem }) or {}) do
        creditPending(row.transaction_id, p.identifier, row.coins)
    end
end
