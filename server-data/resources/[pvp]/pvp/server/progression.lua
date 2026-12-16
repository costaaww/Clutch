-- Desafios diários/semanais e passe de batalha da temporada. Tudo é contado pelo servidor no fim da partida, a
-- partir das estatísticas validadas em server/game.lua; o client só pede para ver e para receber recompensas.
Progression = {}

local T = Config.Text
local CH, BP = Config.Challenges, Config.BattlePass
local busy = {} -- [src] = true enquanto uma compra/recompensa do passe está a ser gravada

--- Colunas TINYINT(1): o oxmysql devolve-as como boolean (true/false), não como 1/0.
local function yes(v) return v == true or v == 1 end

for _, level in ipairs(BP.Levels) do
    for _, reward in pairs(level) do
        assert(reward.coins or reward.crate or Shop.ById[reward.item], ('BattlePass: recompensa inválida %s'):format(tostring(reward.item)))
    end
end

--- Períodos atuais (UTC). A semana começa à segunda (o dia 0 do unix, 1/1/1970, foi uma quinta).
function Progression.Periods(now)
    local day = now // 86400
    local week = (day + 3) // 7
    return {
        daily = { key = 'd' .. day, number = day, endsIn = (day + 1) * 86400 - now },
        weekly = { key = 'w' .. week, number = week, endsIn = ((week + 1) * 7 - 3) * 86400 - now },
    }
end

--- `count` desafios da lista, sempre os mesmos para o mesmo período (igual para todos os jogadores).
function Progression.Pick(pool, count, number)
    local list, out = { table.unpack(pool) }, {}
    local seed = (number * 2654435761) % 2147483648
    for i = 1, math.min(count, #list) do
        seed = (seed * 1103515245 + 12345) % 2147483648
        local j = i + (seed >> 8) % (#list - i + 1)
        list[i], list[j] = list[j], list[i]
        out[i] = list[i]
    end
    return out
end

--- Desafios ativos: { { kind, period, def }, ... }
function Progression.Active(now)
    local periods, list = Progression.Periods(now), {}
    for _, kind in ipairs({ 'daily', 'weekly' }) do
        local count = kind == 'daily' and CH.Daily or CH.Weekly
        for _, def in ipairs(Progression.Pick(CH.Pool[kind], count, periods[kind].number)) do
            list[#list + 1] = { kind = kind, period = periods[kind].key, def = def }
        end
    end
    return list, periods
end

--- Estatísticas de uma partida para os desafios (pl = jogador de server/game.lua).
function Progression.MatchStats(pl)
    local s = { kills = pl.kills, headshots = pl.headshots, assists = pl.assists, matches = 1, wins = pl.won and 1 or 0,
        mvps = pl.mvp and 1 or 0, kills_pistol = 0, kills_primary = 0, kills_melee = 0 }
    for weaponId, w in pairs(pl.wstats or {}) do
        local key = 'kills_' .. Weapons.ById[weaponId].category
        s[key] = s[key] + w.kills
    end
    return s
end

function Progression.Level(xp)
    return math.min(#BP.Levels, xp // BP.XpPerLevel)
end

local function sourceOf(identifier)
    for src, p in pairs(PVP.Players) do
        if p.identifier == identifier then return src end
    end
end

--- Desafios + XP do passe de um jogador no fim de uma partida. Cada desafio só paga uma vez
--- (UPDATE ... WHERE completed = 0: só um pedido consegue mudar a linha).
local function applyMatch(identifier, stats)
    local xp, coins, crates, done = BP.MatchXp + (stats.wins > 0 and BP.WinXp or 0), 0, 0, {}
    for _, c in ipairs((Progression.Active(os.time()))) do
        local def, delta = c.def, stats[c.def.stat] or 0
        if delta > 0 then
            MySQL.prepare.await([[INSERT INTO pvp_challenge_progress (identifier, period, challenge_id, progress) VALUES (?, ?, ?, ?)
                ON DUPLICATE KEY UPDATE progress = LEAST(?, progress + VALUES(progress))]],
                { identifier, c.period, def.id, math.min(delta, def.goal), def.goal })
            local changed = MySQL.update.await([[UPDATE pvp_challenge_progress SET completed = 1
                WHERE identifier = ? AND period = ? AND challenge_id = ? AND completed = 0 AND progress >= ?]],
                { identifier, c.period, def.id, def.goal })
            if changed == 1 then
                coins, xp, crates = coins + def.coins, xp + def.xp, crates + (def.crate and 1 or 0)
                done[#done + 1] = def
            end
        end
    end

    MySQL.prepare.await('INSERT INTO pvp_battlepass (identifier, season_id, xp) VALUES (?, ?, ?) ON DUPLICATE KEY UPDATE xp = xp + VALUES(xp)',
        { identifier, Config.Season, xp })

    local src = sourceOf(identifier)
    if coins > 0 then
        if src then Coins.Add(src, coins, 'reward', 'challenges') else DB.AddCoins(identifier, coins, 'reward', 'challenges') end
    end
    if src then
        for _, def in ipairs(done) do PVP.Notify(src, 'success', T.ChallengeDone:format(def.label, def.coins)) end
        for _ = 1, crates do Clothing.GiveCrate(src) end
    elseif crates > 0 then -- saiu antes de acabar: sem personagem para sortear a peça, recebe as Coins da caixa
        DB.AddCoins(identifier, crates * Config.Clothing.CrateFallbackCoins, 'reward', 'crate')
    end
end

--- Chamado por server/game.lua quando a partida acaba. Quem abandonou não conta.
function Progression.OnMatchFinished(players)
    local seen = {}
    for _, pl in pairs(players) do
        if pl.identifier and not pl.left and not seen[pl.identifier] then
            seen[pl.identifier] = true
            local identifier, stats = pl.identifier, Progression.MatchStats(pl)
            CreateThread(function() applyMatch(identifier, stats) end)
        end
    end
end

local function passRow(identifier)
    return MySQL.single.await('SELECT xp, premium FROM pvp_battlepass WHERE identifier = ? AND season_id = ?', { identifier, Config.Season })
        or { xp = 0, premium = 0 }
end

local function rewardView(r)
    if r.coins then return { coins = r.coins } end
    if r.crate then return { crate = true, label = 'Caixa de roupa' } end
    local item = Shop.ById[r.item]
    return { item = item.id, label = item.label, weapon = item.weaponLabel, icon = item.icon, color = item.color, rarity = item.rarity }
end

--- Desafios ativos com o progresso do jogador: { daily = {...}, weekly = {...} }, periods.
local function playerChallenges(identifier)
    local active, periods = Progression.Active(os.time())
    local progress = {}
    for _, r in ipairs(MySQL.query.await('SELECT period, challenge_id, progress, completed FROM pvp_challenge_progress WHERE identifier = ? AND period IN (?, ?)',
        { identifier, periods.daily.key, periods.weekly.key }) or {}) do
        progress[r.period .. ':' .. r.challenge_id] = r
    end
    local challenges = { daily = {}, weekly = {} }
    for _, c in ipairs(active) do
        local r = progress[c.period .. ':' .. c.def.id]
        table.insert(challenges[c.kind], { id = c.def.id, label = c.def.label, goal = c.def.goal, coins = c.def.coins, xp = c.def.xp, crate = c.def.crate or nil,
            progress = r and r.progress or 0, completed = r and yes(r.completed) or false })
    end
    return challenges, periods
end

-- Só os desafios diários (painel do separador Jogar).
lib.callback.register('pvp:challenges:get', function(src)
    local p = PVP.Players[src]
    if not p then return { ok = false, error = T.NotLoaded } end
    if not Utils.Throttle(src, 'challenges:get', 300) then return { ok = false, error = T.TooFast } end
    local challenges, periods = playerChallenges(p.identifier)
    return { ok = true, daily = challenges.daily, endsIn = periods.daily.endsIn }
end)

-- Passe + desafios do jogador.
lib.callback.register('pvp:pass:get', function(src)
    local p = PVP.Players[src]
    if not p then return { ok = false, error = T.NotLoaded } end
    if not Utils.Throttle(src, 'pass:get', 500) then return { ok = false, error = T.TooFast } end

    local row = passRow(p.identifier)
    local claimed = {}
    for _, c in ipairs(MySQL.query.await('SELECT level, track FROM pvp_battlepass_claims WHERE identifier = ? AND season_id = ?',
        { p.identifier, Config.Season }) or {}) do
        claimed[c.level .. ':' .. c.track] = true
    end
    local levels = {}
    for i, l in ipairs(BP.Levels) do
        levels[i] = { level = i, free = rewardView(l.free), premium = rewardView(l.premium),
            freeClaimed = claimed[i .. ':free'] or false, premiumClaimed = claimed[i .. ':premium'] or false }
    end

    local challenges, periods = playerChallenges(p.identifier)

    return {
        ok = true,
        season = Seasons.Info(),
        coins = p.coins,
        xp = row.xp,
        level = Progression.Level(row.xp),
        xpPerLevel = BP.XpPerLevel,
        premium = yes(row.premium),
        premiumPrice = BP.PremiumPrice,
        levels = levels,
        challenges = challenges,
        dailyEndsIn = periods.daily.endsIn,
        weeklyEndsIn = periods.weekly.endsIn,
    }
end)

-- data = { level = 3, track = 'free' | 'premium' }. A chave primária de pvp_battlepass_claims impede receber duas vezes.
lib.callback.register('pvp:pass:claim', function(src, data)
    local p = PVP.Players[src]
    if not p then return { ok = false, error = T.NotLoaded } end
    if type(data) ~= 'table' then return { ok = false, error = T.ItemNotFound } end
    local level = math.tointeger(tonumber(data.level))
    local track = (data.track == 'free' or data.track == 'premium') and data.track or nil
    local reward = level and track and BP.Levels[level] and BP.Levels[level][track]
    if not reward then return { ok = false, error = T.ItemNotFound } end
    if busy[src] or not Utils.Throttle(src, 'pass:claim', 300) then return { ok = false, error = T.TooFast } end

    busy[src] = true
    local row = passRow(p.identifier)
    local err
    if Progression.Level(row.xp) < level then
        err = T.PassLocked
    elseif track == 'premium' and not yes(row.premium) then
        err = T.PassNeedPremium
    else
        local ref = ('pass:%d:%d:%s'):format(Config.Season, level, track)
        local queries = { { query = 'INSERT INTO pvp_battlepass_claims (identifier, season_id, level, track) VALUES (?, ?, ?, ?)',
            values = { p.identifier, Config.Season, level, track } } }
        if reward.coins then
            queries[2] = { query = 'UPDATE pvp_players SET coins = coins + ? WHERE identifier = ?', values = { reward.coins, p.identifier } }
            queries[3] = { query = "INSERT INTO pvp_coin_log (identifier, delta, balance_after, reason, reference) SELECT identifier, ?, coins, 'reward', ? FROM pvp_players WHERE identifier = ?",
                values = { reward.coins, ref, p.identifier } }
        elseif reward.item then
            queries[2] = { query = "INSERT IGNORE INTO pvp_inventory (identifier, item_id, source) VALUES (?, ?, 'reward')", values = { p.identifier, reward.item } }
        end
        if not MySQL.transaction.await(queries) then
            err = T.PassClaimed
        elseif reward.coins then
            p.coins = MySQL.scalar.await('SELECT coins FROM pvp_players WHERE identifier = ?', { p.identifier }) or p.coins
            TriggerClientEvent('pvp:coins', src, p.coins)
        elseif reward.crate then
            Clothing.GiveCrate(src)
        else
            p.inventory[reward.item] = p.inventory[reward.item] or os.time()
        end
    end
    busy[src] = nil
    if err then return { ok = false, error = err } end
    return { ok = true, message = T.PassReward, coins = p.coins }
end)

-- Passe premium da temporada, pago com Coins (coins UNSIGNED: sem saldo, a transação falha inteira).
lib.callback.register('pvp:pass:buy', function(src)
    local p = PVP.Players[src]
    if not p then return { ok = false, error = T.NotLoaded } end
    if busy[src] or not Utils.Throttle(src, 'pass:buy', 1000) then return { ok = false, error = T.TooFast } end
    if yes(passRow(p.identifier).premium) then return { ok = false, error = T.PassOwned } end
    if p.coins < BP.PremiumPrice then return { ok = false, error = T.NotEnoughCoins } end

    busy[src] = true
    local price = BP.PremiumPrice
    local ok = MySQL.transaction.await({
        { query = 'UPDATE pvp_players SET coins = coins - ? WHERE identifier = ?', values = { price, p.identifier } },
        { query = "INSERT INTO pvp_coin_log (identifier, delta, balance_after, reason, reference) SELECT identifier, ?, coins, 'shop', ? FROM pvp_players WHERE identifier = ?",
          values = { -price, 'pass:' .. Config.Season, p.identifier } },
        { query = 'INSERT INTO pvp_battlepass (identifier, season_id, xp, premium) VALUES (?, ?, 0, 1) ON DUPLICATE KEY UPDATE premium = 1',
          values = { p.identifier, Config.Season } },
    })
    if ok then
        p.coins = MySQL.scalar.await('SELECT coins FROM pvp_players WHERE identifier = ?', { p.identifier }) or p.coins
        TriggerClientEvent('pvp:coins', src, p.coins)
    end
    busy[src] = nil
    if not ok then return { ok = false, error = T.NotEnoughCoins } end
    return { ok = true, message = T.PassBought, coins = p.coins }
end)

AddEventHandler('playerDropped', function() busy[source] = nil end)

-- Até dez. 2026 o premium comprado não era reconhecido (TINYINT lido como 1 em vez de true) e o passe podia ser
-- pago várias vezes. Devolve as compras a mais de cada temporada (fica só a primeira). O registo 'refund' com a
-- referência 'pass-dup:<temporada>' marca quem já recebeu, por isso corre em cada arranque sem devolver duas vezes.
MySQL.ready(function()
    local rows = MySQL.query.await([[
        SELECT identifier, reference, -SUM(delta) AS paid, -MIN(delta) AS first, COUNT(*) AS n FROM pvp_coin_log l
        WHERE reason = 'shop' AND reference LIKE 'pass:%' AND reference NOT LIKE 'pass:%:%'
          AND NOT EXISTS (SELECT 1 FROM pvp_coin_log r WHERE r.identifier = l.identifier AND r.reason = 'refund'
              AND r.reference = CONCAT('pass-dup:', SUBSTRING(l.reference, 6)))
        GROUP BY identifier, reference HAVING n > 1]]) or {}

    for _, row in ipairs(rows) do
        local extra = math.tointeger(tonumber(row.paid) - tonumber(row.first))
        if extra and extra > 0 then
            local balance = DB.AddCoins(row.identifier, extra, 'refund', 'pass-dup:' .. row.reference:sub(6))
            if balance then
                print(('[pvp] Passe pago %d vezes: devolvidas %d Coins a %s.'):format(row.n, extra, row.identifier))
                for src, p in pairs(PVP.Players) do
                    if p.identifier == row.identifier then
                        p.coins = balance
                        TriggerClientEvent('pvp:coins', src, balance)
                        PVP.Notify(src, 'success', T.CoinsReceived:format(extra))
                    end
                end
            end
        end
    end
end)

-- Autoverificação
do
    assert(yes(true) and yes(1) and not yes(false) and not yes(0) and not yes(nil))
    local p = Progression.Periods(0) -- quinta 1/1/1970 00:00 UTC
    assert(p.daily.key == 'd0' and p.daily.endsIn == 86400 and p.weekly.key == 'w0' and p.weekly.endsIn == 4 * 86400)
    p = Progression.Periods(4 * 86400) -- segunda: semana nova
    assert(p.weekly.key == 'w1' and p.weekly.endsIn == 7 * 86400)
    local a, b = Progression.Pick(CH.Pool.daily, 3, 100), Progression.Pick(CH.Pool.daily, 3, 100)
    assert(#a == 3 and a[1] == b[1] and a[2] == b[2] and a[3] == b[3] and a[1] ~= a[2] and a[2] ~= a[3] and a[1] ~= a[3])
    local s = Progression.MatchStats({ kills = 3, headshots = 1, assists = 0, won = true, wstats = { pistol = { kills = 2 }, combatpdw = { kills = 1 } } })
    assert(s.kills_pistol == 2 and s.kills_primary == 1 and s.wins == 1 and s.mvps == 0 and s.matches == 1)
    assert(Progression.Level(0) == 0 and Progression.Level(BP.XpPerLevel * 3 + 5) == 3 and Progression.Level(10 ^ 9 // 1) == #BP.Levels)
end
