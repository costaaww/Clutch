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
local T = Config.Text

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
    return true, balance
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
            VALUES (?, NULLIF(?, ''), ?, ?, ?)]], { tx, accountFor(fivem) or '', fivem, coins, status })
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

-- ---------------------------------------------------------------------------- resgate pelo jogador
-- Janela "Comprar Coins" → "Resgatar código Tebex": o jogador cola o ID da transação (tbx-…) se as Coins não
-- chegaram sozinhas. Decisão: QUALQUER conta pode resgatar o código (funciona como voucher, dá para oferecer);
-- fica registado quem resgatou (identifier na transação e no pvp_coin_log, reference = transactionId).
-- Sem dupla entrega: a mesma linha de pvp_tebex_transactions serve o comando automático e o resgate, e só
-- quem muda pending → completed (UPDATE atómico em creditPending) credita.
-- O sv_tebexSecret só é lido aqui no servidor (GetConvar); nunca vai para o client nem para os logs.

--- Coins por pacote Tebex (Config.CoinPackages[].tebexId → coins + bonus).
local coinsByPackage = {}
for _, pack in ipairs(Config.CoinPackages or {}) do
    if pack.tebexId then coinsByPackage[tostring(pack.tebexId)] = pack.coins + (pack.bonus or 0) end
end

local redeemLog = {} -- [src] = { tempos dos últimos pedidos } (máx. 10 em 10 minutos)
AddEventHandler('playerDropped', function() redeemLog[source] = nil end)

local function redeemAllowed(src)
    if not Utils.Throttle(src, 'tebex:redeem', 5000) then return false end
    local now, list = os.time(), {}
    for _, t in ipairs(redeemLog[src] or {}) do if now - t < 600 then list[#list + 1] = t end end
    if #list >= 10 then redeemLog[src] = list return false end
    list[#list + 1] = now
    redeemLog[src] = list
    return true
end

--- GET à Plugin API da Tebex. Devolve (status HTTP, tabela ou nil).
local function fetchPayment(tx, secret)
    local p = promise.new()
    PerformHttpRequest(('https://plugin.tebex.io/payments/%s'):format(tx), function(status, body)
        p:resolve({ status = status, body = body })
    end, 'GET', '', { ['X-Tebex-Secret'] = secret, ['Accept'] = 'application/json' })
    local res = Citizen.Await(p)
    local ok, data = pcall(json.decode, res.body or '')
    return res.status, ok and type(data) == 'table' and data or nil
end

--- Coins de uma compra (soma dos pacotes de Coins × quantity; os outros pacotes são ignorados).
function Tebex.CoinsOf(payment)
    local total = 0
    for _, pkg in ipairs(type(payment.packages) == 'table' and payment.packages or {}) do
        local coins = coinsByPackage[tostring(pkg.id)]
        if coins then total = total + coins * math.max(1, math.tointeger(tonumber(pkg.quantity)) or 1) end
    end
    return total
end

--- Estado da compra na Tebex → 'complete' | 'refunded' | 'chargeback' | 'other'.
function Tebex.PaymentState(payment)
    local s = tostring(payment.status or ''):lower()
    if s == 'complete' or s == 'completed' then return 'complete' end
    if s:find('charge') then return 'chargeback' end
    if s:find('refund') then return 'refunded' end
    return 'other'
end

--- "TBX-123-ab " → "tbx-123-ab" (nil se não for um código da Tebex).
function Tebex.ParseCode(code)
    code = type(code) == 'string' and code:gsub('%s+', ''):lower() or ''
    return #code <= 64 and code:match('^tbx%-[%w%-]+$') and code or nil
end

lib.callback.register('pvp:tebex:redeem', function(src, data)
    local p = PVP.Players[src]
    if not p then return { ok = false, error = T.NotLoaded } end
    local tx = Tebex.ParseCode(type(data) == 'table' and data.code)
    -- Não é tbx-…: é um código do servidor (ex. ABERTURA) → mesma lógica e mensagens do campo Código (server/admin.lua).
    if not tx then return Store.RedeemCode(src, data) end
    if not redeemAllowed(src) then return { ok = false, error = T.TooFast } end

    local row = MySQL.single.await('SELECT coins, status FROM pvp_tebex_transactions WHERE transaction_id = ?', { tx })
    if not row then
        local secret = GetConvar('sv_tebexSecret', '')
        if secret == '' then
            print('^3[tebex] resgate pedido mas o sv_tebexSecret não está definido (secrets.cfg)^7')
            return { ok = false, error = T.TebexUnavailable }
        end
        local status, payment = fetchPayment(tx, secret)
        if status == 404 then return { ok = false, error = T.TebexBadCode } end
        if status ~= 200 or not payment then
            log('^3resgate %s: a Tebex respondeu %s^7', tx, tostring(status))
            return { ok = false, error = T.TebexUnavailable }
        end
        local state = Tebex.PaymentState(payment)
        if state == 'refunded' or state == 'chargeback' then return { ok = false, error = T.TebexRefunded } end
        if state ~= 'complete' then return { ok = false, error = T.TebexNotPaid } end
        local coins = Tebex.CoinsOf(payment)
        if coins <= 0 then return { ok = false, error = T.TebexNoCoins } end
        local buyer = type(payment.player) == 'table' and tostring(payment.player.uuid or ''):gsub('^fivem:', '') or ''
        local amount = tonumber(payment.amount)
        local currency = type(payment.currency) == 'table' and payment.currency.iso_4217 or nil
        MySQL.insert.await([[INSERT IGNORE INTO pvp_tebex_transactions (transaction_id, fivem_id, coins, price, currency, status)
            VALUES (?, NULLIF(?, ''), ?, NULLIF(?, ''), NULLIF(?, ''), 'pending')]], { tx, buyer:match('^%d+$') and buyer or '', coins, amount and tostring(amount) or '', type(currency) == 'string' and currency or '' })
        row = MySQL.single.await('SELECT coins, status FROM pvp_tebex_transactions WHERE transaction_id = ?', { tx })
        if not row then return { ok = false, error = T.PurchaseFailed } end
    end

    if row.status == 'pending' then
        local ok, balance = creditPending(tx, p.identifier, row.coins)
        if ok then
            log('resgate %s por %s (pid %s)', tx, p.identifier, tostring(p.pid))
            return { ok = true, message = T.TebexRedeemed:format(row.coins), coins = balance, amount = row.coins }
        end
        row.status = MySQL.scalar.await('SELECT status FROM pvp_tebex_transactions WHERE transaction_id = ?', { tx })
    end
    if row.status == 'refunded' or row.status == 'chargeback' then return { ok = false, error = T.TebexRefunded } end
    return { ok = false, error = T.TebexAlready }
end)
