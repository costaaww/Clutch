-- Loja e Coins. O servidor é a única fonte de verdade: ofertas, preço e saldo nunca vêm do client.
Coins = {}

local T = Config.Text
local buying = {} -- [src] = true enquanto uma compra está a ser gravada (evita duas compras em paralelo)

--- Início do dia (00:00, hora do servidor) do instante `now`.
local function dayStart(now)
    local t = os.date('*t', now)
    return os.time({ year = t.year, month = t.month, day = t.day, hour = 0 })
end
Shop.DayStart = dayStart

--- 4 ofertas pessoais do dia. Determinístico por (jogador, dia): não precisa de tabela e não muda com restarts.
--- Só exclui itens comprados ANTES de hoje, para a oferta não mudar quando o jogador compra uma delas.
--- Nunca oferece skins do passe nem do pacote deste mês.
function Shop.DailyFor(identifier, inventory, now)
    local today = dayStart(now)
    local skip = {}
    for _, id in ipairs(Shop.BundleNow(now).items) do skip[id] = true end
    local pool = {}
    for _, item in ipairs(Shop.List) do
        local acquired = inventory[item.id]
        if not Shop.PassOnly[item.id] and not skip[item.id] and (not acquired or acquired >= today) then pool[#pool + 1] = item end
    end

    local seed = 7
    for i = 1, #identifier do seed = (seed * 31 + identifier:byte(i)) % 2147483647 end
    seed = (seed + today) % 2147483647
    local function rand(n)
        seed = (seed * 1103515245 + 12345) % 2147483648
        return seed % n + 1
    end

    local offers = {}
    for i = 1, math.min(Shop.DailyCount, #pool) do
        local j = rand(#pool - i + 1) + i - 1 -- Fisher-Yates parcial
        pool[i], pool[j] = pool[j], pool[i]
        offers[i] = pool[i]
    end
    return offers
end

local function today(now) return os.date('%Y-%m-%d', now) end

--- start = 'AAAA-MM-DD' (dia em que entra na loja) ou nil (sem data).
function Shop.Started(start, now) return not start or start <= today(now) end

--- Pacote à venda: o agendado (start) mais recente que já começou; sem nenhum, roda um por mês pelos que não têm data.
function Shop.BundleNow(now)
    local d, best, rotation = today(now), nil, {}
    for _, b in ipairs(Shop.Bundles) do
        if not b.start then rotation[#rotation + 1] = b
        elseif b.start <= d and (not best or b.start > best.start) then best = b end
    end
    if best then return best end
    if #rotation == 0 then rotation = Shop.Bundles end
    local t = os.date('*t', now)
    return rotation[(t.year * 12 + t.month - 1) % #rotation + 1]
end

--- Segundos até o pacote mudar: próximo agendado ou fim do mês (rotação). nil = fica até haver outro.
function Shop.BundleEndsIn(now)
    local d, ends = today(now), nil
    if not Shop.BundleNow(now).start then
        local t = os.date('*t', now)
        ends = os.time({ year = t.year, month = t.month + 1, day = 1, hour = 0 })
    end
    for _, b in ipairs(Shop.Bundles) do
        if b.start and b.start > d then
            local y, m, dd = b.start:match('^(%d+)-(%d+)-(%d+)$')
            local at = os.time({ year = tonumber(y), month = tonumber(m), day = tonumber(dd), hour = 0 })
            ends = ends and math.min(ends, at) or at
        end
    end
    return ends and ends - now or nil
end

--- Preço do pacote para este jogador: desconto sobre os itens que ainda não tem. 0 se já tem tudo.
function Shop.BundlePrice(bundle, inventory)
    local full, missing = 0, {}
    for _, id in ipairs(bundle.items) do
        if not inventory[id] then
            full = full + Shop.ById[id].price
            missing[#missing + 1] = id
        end
    end
    return math.floor(full * (1 - bundle.discount) / 50) * 50, missing, full
end

--- Atualiza o saldo mostrado na NUI do jogador.
local function pushCoins(src, coins)
    TriggerClientEvent('pvp:coins', src, coins)
end

--- Dá (ou tira) Coins a um jogador ligado. reason: 'tebex' | 'admin' | 'reward' | 'refund'.
function Coins.Add(src, amount, reason, reference)
    local p = PVP.Players[src]
    if not p then return nil end
    local balance = DB.AddCoins(p.identifier, amount, reason, reference)
    if balance then
        p.coins = balance
        pushCoins(src, balance)
    end
    return balance
end

lib.callback.register('pvp:shop:get', function(src)
    local p = PVP.Players[src]
    if not p then return { ok = false, error = T.NotLoaded } end

    local now = os.time()
    local bundle = Shop.BundleNow(now)
    local price, _, full = Shop.BundlePrice(bundle, p.inventory)
    -- Cópia do item do catálogo com `owned` para este jogador (o catálogo partilhado não é alterado).
    local function view(item)
        local copy = { owned = p.inventory[item.id] ~= nil, vip = Vip.Covers(p, item.id) or nil } -- vip: incluído no VIP dele
        for k, v in pairs(item) do copy[k] = v end
        return copy
    end
    local items, daily = {}, {}
    for i, id in ipairs(bundle.items) do items[i] = view(Shop.ById[id]) end
    for i, item in ipairs(Shop.DailyFor(p.identifier, p.inventory, now)) do daily[i] = view(item) end

    return {
        ok = true,
        coins = p.coins,
        daily = daily,
        dailyEndsIn = dayStart(now) + 86400 - now,
        bundle = { id = bundle.id, label = bundle.label, discount = bundle.discount, items = items, price = price, fullPrice = full },
        bundleEndsIn = Shop.BundleEndsIn(now),
        vip = Vip.Payload(p),

    }
end)

lib.callback.register('pvp:shop:buy', function(src, data)
    local p = PVP.Players[src]
    if not p then return { ok = false, error = T.NotLoaded } end
    if buying[src] or not Utils.Throttle(src, 'shop:buy', 1000) then return { ok = false, error = T.TooFast } end
    if type(data) ~= 'table' then return { ok = false, error = T.ItemNotFound } end

    local now = os.time()
    local itemIds, price, reference, label
    if data.bundle == true then
        local bundle = Shop.BundleNow(now)
        local missing
        price, missing = Shop.BundlePrice(bundle, p.inventory)
        if #missing == 0 then return { ok = false, error = T.AlreadyOwned } end
        if data.id ~= bundle.id then return { ok = false, error = T.OfferExpired } end
        itemIds, reference, label = missing, 'bundle:' .. bundle.id, bundle.label
    else
        local item = Shop.ById[data.item]
        if not item or Shop.PassOnly[item.id] then return { ok = false, error = T.ItemNotFound } end
        if p.inventory[item.id] then return { ok = false, error = T.AlreadyOwned } end
        -- Item solto: tem de estar nas ofertas de hoje ou no pacote deste mês (preço normal, sem desconto).
        local offered = false
        for _, offer in ipairs(Shop.DailyFor(p.identifier, p.inventory, now)) do
            if offer.id == item.id then offered = true break end
        end
        for _, id in ipairs(Shop.BundleNow(now).items) do
            if id == item.id then offered = true break end
        end
        if not offered then return { ok = false, error = T.OfferExpired } end
        itemIds, price, reference, label = { item.id }, item.price, item.id, ('%s · %s'):format(item.weaponLabel, item.label)
    end

    if p.coins < price then return { ok = false, error = T.NotEnoughCoins } end

    buying[src] = true
    local ok = DB.Purchase(p.identifier, itemIds, price, p.coins - price, reference)
    buying[src] = nil

    if not ok then return { ok = false, error = T.PurchaseFailed } end
    if PVP.Players[src] ~= p then return { ok = false } end -- saiu durante a compra (a compra ficou gravada)

    p.coins = p.coins - price
    for _, id in ipairs(itemIds) do p.inventory[id] = now end
    return { ok = true, message = T.Purchased:format(label), coins = p.coins, items = itemIds }
end)

-- Só consola ou admins (ace "command.pvp_givecoins"). Uso: pvp_givecoins <ID fixo do jogador> <quantidade>
-- Funciona com o jogador fora do servidor (grava na base de dados; vê o saldo novo quando entrar).
RegisterCommand('pvp_givecoins', function(source, args)
    local pid, amount = math.tointeger(tonumber(args[1])), math.tointeger(tonumber(args[2]))
    local target = pid and PVP.SourceFromPid(pid)
    local function reply(text)
        if source == 0 then print(text) else PVP.Notify(source, 'info', text) end
    end

    if not pid or not amount or amount == 0 then return reply('Uso: pvp_givecoins <ID fixo> <quantidade>') end
    local reference = source == 0 and 'console' or ('admin:' .. source)
    PVP.Audit(source == 0 and 'consola' or GetPlayerName(source), 'coins', ('%+d Coins a #%d'):format(amount, pid))
    if not target or not PVP.Players[target] then
        local row = MySQL.single.await('SELECT identifier, nickname FROM pvp_players WHERE pid = ?', { pid })
        if not row then return reply(T.PlayerNotFound) end
        local balance = DB.AddCoins(row.identifier, amount, 'admin', reference)
        if not balance then return reply('Falhou: o saldo não pode ficar negativo.') end
        return reply(('%s (fora do servidor) tem agora %d Coins.'):format(row.nickname or ('Jogador #' .. pid), balance))
    end

    local balance = Coins.Add(target, amount, 'admin', reference)
    if not balance then return reply('Falhou: o saldo não pode ficar negativo.') end
    if amount > 0 then PVP.Notify(target, 'success', T.CoinsReceived:format(amount)) end
    reply(('%s tem agora %d Coins.'):format(PVP.Players[target].name, balance))
end, true)

-- Só consola ou admins (ace "command.pvp_giveskin"). Uso: pvp_giveskin <ID fixo do jogador> <id da skin | all>
-- Ex.: pvp_giveskin 3 skin:pistol:gala   ·   pvp_giveskin 3 all
RegisterCommand('pvp_giveskin', function(source, args)
    local function reply(text)
        if source == 0 then print(text) else PVP.Notify(source, 'info', text) end
    end
    local target, which = PVP.SourceFromPid(tonumber(args[1])), args[2]
    if not target or not which then return reply('Uso: pvp_giveskin <ID fixo> <skin:arma:tema | all>') end
    local p = PVP.Players[target]
    if not p then return reply(T.PlayerNotFound) end

    local ids = {}
    if which == 'all' then
        for _, item in ipairs(Shop.List) do
            if not p.inventory[item.id] then ids[#ids + 1] = item.id end
        end
    elseif Shop.ById[which] then
        if p.inventory[which] then return reply(('%s já tem %s.'):format(p.name, which)) end
        ids[1] = which
    else
        return reply(('Skin desconhecida: %s (formato skin:<arma>:<tema>)'):format(which))
    end
    if #ids == 0 then return reply(('%s já tem todas as skins.'):format(p.name)) end

    if not DB.GiveItems(p.identifier, ids, 'admin') then return reply('Falhou a gravar na base de dados.') end
    if PVP.Players[target] ~= p then return end
    local now = os.time()
    for _, id in ipairs(ids) do p.inventory[id] = now end
    PVP.Notify(target, 'success', T.SkinsReceived:format(#ids))
    reply(('%s recebeu %d skin(s).'):format(p.name, #ids))
end, true)

AddEventHandler('playerDropped', function() buying[source] = nil end)

-- As pinturas de cor saíram da loja (dez. 2026): devolve as Coins gastas nelas, o valor exato do pvp_coin_log
-- (pinturas soltas 'tint:...' e os 4 pacotes antigos, que só tinham pinturas). O registo 'refund' com a
-- referência REFUND_REF marca quem já recebeu, por isso corre em cada arranque sem devolver duas vezes.
local REFUND_REF = 'tints-removed'
MySQL.ready(function()
    local rows = MySQL.query.await([[
        SELECT identifier, -SUM(delta) AS paid FROM pvp_coin_log
        WHERE reason = 'shop'
          AND (reference LIKE 'tint:%' OR reference IN ('bundle:gold', 'bundle:platinum', 'bundle:neon', 'bundle:military'))
          AND identifier NOT IN (SELECT identifier FROM pvp_coin_log WHERE reason = 'refund' AND reference = ?)
        GROUP BY identifier]], { REFUND_REF }) or {}

    for _, row in ipairs(rows) do
        local paid = math.tointeger(tonumber(row.paid))
        if paid and paid > 0 then
            local balance = DB.AddCoins(row.identifier, paid, 'refund', REFUND_REF)
            if balance then
                MySQL.prepare.await("DELETE FROM pvp_inventory WHERE identifier = ? AND item_id LIKE 'tint:%'", { row.identifier })
                print(('[pvp] Pinturas removidas: devolvidas %d Coins a %s.'):format(paid, row.identifier))
                for src, p in pairs(PVP.Players) do -- se já estiver ligado, atualiza o saldo na hora
                    if p.identifier == row.identifier then
                        p.coins = balance
                        TriggerClientEvent('pvp:coins', src, balance)
                        PVP.Notify(src, 'success', T.CoinsReceived:format(paid))
                    end
                end
            end
        end
    end
end)

-- Autoverificação: ofertas estáveis no mesmo dia, diferentes por jogador, e sem itens comprados antes de hoje.
do
    local now = os.time({ year = 2026, month = 12, day = 15, hour = 15 })
    local a1, a2 = Shop.DailyFor('char1:abc', {}, now), Shop.DailyFor('char1:abc', {}, now + 3600)
    assert(#a1 == Shop.DailyCount and a1[1].id == a2[1].id and a1[4].id == a2[4].id)
    local b = Shop.DailyFor('char1:xyz', {}, now)
    assert(a1[1].id ~= b[1].id or a1[2].id ~= b[2].id)
    local old = { [a1[1].id] = now - 2 * 86400 }
    for _, item in ipairs(Shop.DailyFor('char1:abc', old, now)) do assert(item.id ~= a1[1].id) end
    local today = { [a1[1].id] = now - 60 } -- comprado hoje: a oferta mantém-se
    assert(Shop.DailyFor('char1:abc', today, now)[1].id == a1[1].id)
    for d = 0, 40 do -- 40 dias: nunca skins do passe nem do pacote do mês nas ofertas diárias
        local t = now + d * 86400
        local inBundle = {}
        for _, id in ipairs(Shop.BundleNow(t).items) do inBundle[id] = true end
        for _, item in ipairs(Shop.DailyFor('char1:abc', {}, t)) do assert(not Shop.PassOnly[item.id] and not inBundle[item.id]) end
    end
    local price = Shop.BundlePrice(Shop.Bundles[1], {})
    assert(price > 0 and price % 50 == 0 and select(2, Shop.BundlePrice(Shop.Bundles[1], { [Shop.Bundles[1].items[1]] = 1 }))[1] == Shop.Bundles[1].items[2])
do -- pacotes agendados: o mais recente já começado ganha à rotação; o próximo marca o fim
    local saved, at = Shop.Bundles, os.time({ year = 2030, month = 5, day = 10, hour = 12 })
    Shop.Bundles = { { id = 'a' }, { id = 'b', start = '2030-05-01' }, { id = 'c', start = '2030-05-20' }, { id = 'd', start = '2030-04-01' } }
    assert(Shop.BundleNow(at).id == 'b' and Shop.BundleEndsIn(at) == os.time({ year = 2030, month = 5, day = 20, hour = 0 }) - at)
    assert(Shop.BundleNow(os.time({ year = 2030, month = 3, day = 1, hour = 12 })).id == 'a' and Shop.Started(nil, at) and not Shop.Started('2030-05-11', at))
    Shop.Bundles = saved
end
end
