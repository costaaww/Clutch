-- Painel de administração do dono (site em <pvp_painel_url>admin, servido pelo mesmo SetHttpHandler do painel dos
-- ecrãs, server/screens.lua). Mostra estatísticas, jogadores, retenção, pagamentos Tebex, contas, registo da staff, e
-- deixa avisar, expulsar, banir, dar Coins/VIP, mudar cargos, reiniciar, mexer no Discord e emparelhar dispositivos.
--
-- Só o dono entra (pedido do Antonio, 19/12; sem depender do ID no jogo):
--   * por um dispositivo emparelhado (iPhone, PC): um código de 8 algarismos válido 10 min, dado pela consola do servidor
--     (pvp_painel_codigo), pelo painel já aberto (Servidor > Dispositivos) ou por /paineldispositivo no jogo; o browser
--     guarda uma chave e só o hash fica no servidor (KVP). Os dispositivos veem-se e revogam-se no painel.
--   * opcional, pelo IP: se a convar `pvp_painel_owners` tiver IDs fixos ("1,2"), os IPs com que essas contas jogaram
--     nos últimos OwnerIpDays dias também entram. Nome mostrado: convar pvp_painel_owner_name (defeito Antonio).
-- Cada pedido leva a sessão (?s=…), que só se obtém com o JSON do login: outro site não a consegue ler, por isso não
-- consegue mandar ações em nome do dono (CSRF).
--
-- O FXServer perde as respostas HTTP dadas mais tarde, por isso tudo responde logo: as consultas à base de dados correm
-- numa thread e o browser volta a pedir (cache com {loading}); as ações dão um "job" que o browser segue (/job).
WebAdmin = {}

local RES = GetCurrentResourceName()
local OwnerIpDays = 14
local SessionHours = 12
local PairSeconds = 600
local DevicesKvp = 'pvp:webadmin:devices'
local MetricsEvery = 300 -- s
local startedAt = os.time()

local function now() return os.time() end
local function rand(n) return exports[RES]:webadminRandom(n) end
local function hash(s) return exports[RES]:webadminHash(s) end
local function int(v) return math.tointeger(tonumber(v)) end
local function num(v) return v and tonumber(v) or nil end
local function clean(v, max) return Reports.Clean(type(v) == 'string' and v or '', max) end
local function fail(message) return { ok = false, error = message } end

local function ownerPids()
    local list = {}
    for n in GetConvar('pvp_painel_owners', ''):gmatch('%d+') do list[#list + 1] = math.tointeger(tonumber(n)) end
    return list
end

local function isOwnerPid(pid)
    for _, o in ipairs(ownerPids()) do if o == pid then return true end end
    return false
end

-- ===========================================================================
-- Entrada: IPs do dono, dispositivos, sessões, emparelhamento

local ownerIps = {}   -- [ip] = nome
local owner = nil     -- { identifier, pid, name } do primeiro dono (quem fica no registo e nos bans)
local sessions = {}   -- [token] = { name, via = 'ip'|'device', ip, dev, exp }
local pairing = nil   -- { code, exp, tries }
local devices = {}    -- [hash] = { label, created, used }

local function loadDevices()
    local ok, d = pcall(json.decode, GetResourceKvpString(DevicesKvp) or '')
    devices = ok and type(d) == 'table' and d or {}
end
local function saveDevices() SetResourceKvp(DevicesKvp, json.encode(devices)) end

local function refreshOwnerIps()
    local pids = ownerPids()
    local ips = {}
    if #pids > 0 then
        local marks = ('?,'):rep(#pids):sub(1, -2)
        local args = {}
        for _, p in ipairs(pids) do args[#args + 1] = p end
        local ok, rows = pcall(MySQL.query.await, ([[SELECT p.identifier, p.pid, COALESCE(p.nickname, CONCAT('Jogador #', p.pid)) AS name
            FROM pvp_players p WHERE p.pid IN (%s) ORDER BY p.pid]]):format(marks), args)
        if ok and rows and rows[1] then
            owner = { identifier = rows[1].identifier, pid = rows[1].pid, name = rows[1].name }
        end
        args[#args + 1] = OwnerIpDays
        local ok2, list = pcall(MySQL.query.await, ([[SELECT i.value, COALESCE(p.nickname, CONCAT('Jogador #', p.pid)) AS name
            FROM pvp_player_ids i JOIN pvp_players p ON p.identifier = i.identifier
            WHERE p.pid IN (%s) AND i.value LIKE 'ip:%%' AND i.last_seen > NOW() - INTERVAL ? DAY]]):format(marks), args)
        if ok2 then
            for _, r in ipairs(list or {}) do
                local ip = Screens.IpOf(r.value)
                if ip ~= '' then ips[ip] = r.name end
            end
        else
            print(('^1[pvp] painel de administração: não consegui ler os IPs do dono: %s^7'):format(tostring(list)))
        end
    else
        owner = nil
    end
    for id, p in pairs(PVP.Players) do
        if isOwnerPid(p.pid) then
            local ip = Screens.IpOf(GetPlayerEndpoint(id))
            if ip ~= '' then ips[ip] = p.name end
        end
    end
    ownerIps = ips
end

local function ownerName() return owner and owner.name or GetConvar('pvp_painel_owner_name', 'Antonio') end
local function by(s) return ('%s (painel)'):format(s and s.name or ownerName()) end
--- Quem fica como autor nos bans/desbans (a conta do dono).
local function actor(s) return { identifier = owner and owner.identifier or nil, name = by(s) } end

local function newSession(name, via, ip, dev)
    local token = rand(24)
    sessions[token] = { name = name, via = via, ip = ip, dev = dev, exp = now() + SessionHours * 3600 }
    return token
end

local function session(req, query)
    local s = sessions[query.s or '']
    if not s then return nil end
    if s.exp < now() then sessions[query.s] = nil return nil end
    if s.via == 'ip' and (s.ip ~= Screens.IpOf(req.address) or not ownerIps[s.ip]) then return nil end
    if s.via == 'device' and not devices[s.dev] then return nil end
    return s
end

local function startPairing()
    pairing = { code = exports[RES]:webadminCode(), exp = now() + PairSeconds, tries = 0 }
    return pairing.code
end

-- ===========================================================================
-- Cache (consultas feitas numa thread) e jobs (ações)

local cache = {}
local function cached(key, ttl, loader)
    local c = cache[key]
    if not c then c = {} cache[key] = c end
    c.used = now()
    if (not c.at or now() - c.at >= ttl) and not c.busy then
        c.busy = true
        CreateThread(function()
            local ok, data = pcall(loader)
            if ok then c.data, c.err = data, nil
            else
                c.err = tostring(data)
                print(('^1[pvp] painel de administração: erro em %s: %s^7'):format(key, c.err))
            end
            c.at, c.busy = now(), false
        end)
    end
    return c.data, c.err
end
local function forget(prefix)
    for k in pairs(cache) do if k:sub(1, #prefix) == prefix then cache[k] = nil end end
end

local jobs, jobSeq = {}, 0
local function job(fn)
    jobSeq = jobSeq + 1
    local id = jobSeq
    jobs[id] = { at = now() }
    CreateThread(function()
        local ok, r = pcall(fn)
        jobs[id].result = ok and (type(r) == 'table' and r or { ok = true }) or fail('Erro no servidor: ' .. tostring(r))
    end)
    return id
end

CreateThread(function() -- limpeza
    while true do
        Wait(60000)
        local t = now()
        for k, c in pairs(cache) do if t - (c.used or 0) > 600 then cache[k] = nil end end
        for id, j in pairs(jobs) do if t - j.at > 300 then jobs[id] = nil end end
        for k, s in pairs(sessions) do if s.exp < t then sessions[k] = nil end end
        if pairing and pairing.exp < t then pairing = nil end
    end
end)

-- ===========================================================================
-- Discord (API REST com o token do bot; só dentro de threads)

local function discord(method, path, body)
    local token = GetConvar('discord:botToken', '')
    if token == '' then return nil, 'Falta o token do bot (discord:botToken).' end
    local p = promise.new()
    PerformHttpRequest('https://discord.com/api/v10' .. path, function(status, resBody)
        p:resolve({ status = status, body = resBody })
    end, method, body and json.encode(body) or '', { Authorization = 'Bot ' .. token, ['Content-Type'] = 'application/json' })
    local r = Citizen.Await(p)
    local okJson, data = pcall(json.decode, r.body or '')
    if not r.status or r.status < 200 or r.status >= 300 then
        return nil, ('O Discord respondeu %s%s'):format(tostring(r.status),
            okJson and type(data) == 'table' and data.message and (': ' .. data.message) or '')
    end
    return okJson and data or {}
end

local function guild() return GetConvar('discord:guildId', '') end

local function discordInfo()
    local g = guild()
    if g == '' then error('Falta o discord:guildId.') end
    local info, err = discord('GET', ('/guilds/%s?with_counts=true'):format(g))
    if not info then error(err) end
    local channels, err2 = discord('GET', ('/guilds/%s/channels'):format(g))
    if not channels then error(err2) end
    local cats, text = {}, {}
    for _, c in ipairs(channels) do if c.type == 4 then cats[c.id] = c.name end end
    for _, c in ipairs(channels) do
        if c.type == 0 or c.type == 5 then
            text[#text + 1] = { id = c.id, name = c.name, category = cats[c.parent_id or ''] or '', position = c.position or 0 }
        end
    end
    table.sort(text, function(a, b) if a.category ~= b.category then return a.category < b.category end return a.position < b.position end)
    local roles = {}
    for _, r in ipairs(info.roles or {}) do
        if r.id ~= g and not r.managed then
            roles[#roles + 1] = { id = r.id, name = r.name, color = r.color, position = r.position }
        end
    end
    table.sort(roles, function(a, b) return a.position > b.position end)
    return { name = info.name, members = info.approximate_member_count, online = info.approximate_presence_count,
        channels = text, roles = roles }
end

local function discordIdOf(pid)
    return MySQL.scalar.await([[SELECT SUBSTRING(i.value, 9) FROM pvp_player_ids i JOIN pvp_players p ON p.identifier = i.identifier
        WHERE p.pid = ? AND i.value LIKE 'discord:%' ORDER BY i.last_seen DESC LIMIT 1]], { pid })
end

-- ===========================================================================
-- Métricas: amostra de 5 em 5 min e jogadores ativos por dia (retenção)

local function liveCounts()
    local c = { players = 0, lobby = 0, queue = 0, match = 0, ruin = 0 }
    for src, p in pairs(PVP.Players) do
        c.players = c.players + 1
        if Ruin and Ruin.Has and Ruin.Has(src) then c.ruin = c.ruin + 1
        elseif p.status == PVP.Status.InMatch then c.match = c.match + 1
        elseif p.status == PVP.Status.Searching then c.queue = c.queue + 1
        else c.lobby = c.lobby + 1 end
    end
    return c
end

function WebAdmin.Seen(identifier)
    if identifier then MySQL.prepare('INSERT IGNORE INTO pvp_daily_active (day, identifier) VALUES (CURDATE(), ?)', { identifier }) end
end

CreateThread(function()
    while not PVP.dbReady do Wait(1000) end
    loadDevices()
    local lastPrune = 0
    while true do
        refreshOwnerIps()
        local t = now()
        if t - (WebAdmin.lastSample or 0) >= MetricsEvery then
            WebAdmin.lastSample = t
            local c = liveCounts()
            pcall(MySQL.insert.await, 'INSERT IGNORE INTO pvp_metrics (players, lobby, queue, in_match, ruin, matches, lua_kb) VALUES (?, ?, ?, ?, ?, ?, ?)',
                { c.players, c.lobby, c.queue, c.match, c.ruin, #Game.List(), math.floor(collectgarbage('count')) })
            for _, p in pairs(PVP.Players) do WebAdmin.Seen(p.identifier) end
            if t - lastPrune > 86400 then
                lastPrune = t
                pcall(MySQL.query.await, 'DELETE FROM pvp_metrics WHERE at < NOW() - INTERVAL 120 DAY')
            end
        end
        Wait(60000)
    end
end)

-- ===========================================================================
-- Dados

local function rows(q, args) return MySQL.query.await(q, args or {}) or {} end
local function scalar(q, args) return MySQL.scalar.await(q, args or {}) end

local function overviewDb()
    return {
        accounts = scalar('SELECT COUNT(*) FROM pvp_players') or 0,
        newToday = scalar('SELECT COUNT(*) FROM pvp_players WHERE created_at >= CURDATE()') or 0,
        new7 = scalar('SELECT COUNT(*) FROM pvp_players WHERE created_at >= NOW() - INTERVAL 7 DAY') or 0,
        dauToday = scalar('SELECT COUNT(*) FROM pvp_daily_active WHERE day = CURDATE()') or 0,
        seen24 = scalar('SELECT COUNT(*) FROM pvp_players WHERE last_seen >= NOW() - INTERVAL 1 DAY') or 0,
        matchesToday = scalar("SELECT COUNT(*) FROM pvp_matches WHERE started_at >= CURDATE() AND status = 'finished'") or 0,
        openReports = scalar("SELECT COUNT(*) FROM pvp_reports WHERE status = 'open'") or 0,
        activeBans = scalar('SELECT COUNT(*) FROM pvp_bans WHERE unbanned_at IS NULL AND (expires_at IS NULL OR expires_at > NOW())') or 0,
        peakToday = scalar('SELECT MAX(players) FROM pvp_metrics WHERE at >= CURDATE()') or 0,
        revenueToday = num(scalar("SELECT SUM(price) FROM pvp_tebex_transactions WHERE status IN ('completed', 'pending') AND created_at >= CURDATE()")) or 0,
        revenue30 = num(scalar("SELECT SUM(price) FROM pvp_tebex_transactions WHERE status IN ('completed', 'pending') AND created_at >= NOW() - INTERVAL 30 DAY")) or 0,
        totalPlaytime = num(scalar('SELECT SUM(playtime) FROM pvp_players')) or 0,
    }
end

local function overviewLive()
    local c = liveCounts()
    local matches = {}
    for _, m in ipairs(Game.List()) do
        matches[#matches + 1] = { id = m.id, mode = m.mode, map = m.map, round = m.round, score = m.score, players = #m.players, spectators = m.spectators }
    end
    return {
        counts = c, max = GetConvarInt('sv_maxclients', 48), matches = matches, uptime = now() - startedAt,
        restart = Restart and Restart.State() or nil,
        staffOnly = GetConvar('pvp_whitelist_staffonly', '0') == '1', reopen = GetConvar('pvp_whitelist_reopen', ''),
        luaKb = math.floor(collectgarbage('count')), resources = GetNumResources(),
        hostname = GetConvar('sv_projectName', GetConvar('sv_hostname', 'Clutch')),
    }
end

local RANGES = { ['24h'] = { 1, 300 }, ['7d'] = { 7, 3600 }, ['30d'] = { 30, 6 * 3600 }, ['90d'] = { 90, 86400 } }
local function metrics(range)
    local r = RANGES[range] or RANGES['24h']
    local list = {}
    for _, m in ipairs(rows([[SELECT FLOOR(UNIX_TIMESTAMP(at) / ?) * ? AS t, MAX(players) AS peak, ROUND(AVG(players), 1) AS avg,
            ROUND(AVG(in_match), 1) AS inMatch, ROUND(AVG(queue), 1) AS queue, ROUND(AVG(ruin), 1) AS ruin, MAX(matches) AS matches,
            ROUND(AVG(lua_kb)) AS luaKb
        FROM pvp_metrics WHERE at >= NOW() - INTERVAL ? DAY GROUP BY t ORDER BY t]], { r[2], r[2], r[1] })) do
        list[#list + 1] = { t = num(m.t), peak = num(m.peak), avg = num(m.avg), inMatch = num(m.inMatch), queue = num(m.queue),
            ruin = num(m.ruin), matches = num(m.matches), luaKb = num(m.luaKb) }
    end
    local modes = rows([[SELECT mode, COUNT(*) AS n FROM pvp_matches WHERE status = 'finished' AND started_at >= NOW() - INTERVAL ? DAY
        GROUP BY mode ORDER BY n DESC]], { r[1] })
    local maps = rows([[SELECT map, COUNT(*) AS n, ROUND(AVG(TIMESTAMPDIFF(SECOND, started_at, ended_at)) / 60, 1) AS minutes
        FROM pvp_matches WHERE status = 'finished' AND started_at >= NOW() - INTERVAL ? DAY GROUP BY map ORDER BY n DESC LIMIT 15]], { r[1] })
    local hours = rows([[SELECT HOUR(at) AS h, ROUND(AVG(players), 1) AS avg FROM pvp_metrics WHERE at >= NOW() - INTERVAL 14 DAY
        GROUP BY h ORDER BY h]])
    return { range = range, points = list, modes = modes, maps = maps, hours = hours,
        cancelled = scalar("SELECT COUNT(*) FROM pvp_matches WHERE status = 'cancelled' AND started_at >= NOW() - INTERVAL ? DAY", { r[1] }) or 0 }
end

local function retention()
    local cohorts = {}
    for _, r in ipairs(rows([[SELECT DATE_FORMAT(DATE(p.created_at), '%Y-%m-%d') AS d, COUNT(*) AS n,
            SUM(EXISTS(SELECT 1 FROM pvp_daily_active a WHERE a.identifier = p.identifier AND a.day = DATE(p.created_at) + INTERVAL 1 DAY)) AS d1,
            SUM(EXISTS(SELECT 1 FROM pvp_daily_active a WHERE a.identifier = p.identifier AND a.day = DATE(p.created_at) + INTERVAL 7 DAY)) AS d7,
            SUM(EXISTS(SELECT 1 FROM pvp_daily_active a WHERE a.identifier = p.identifier AND a.day = DATE(p.created_at) + INTERVAL 30 DAY)) AS d30,
            SUM(DATE(p.last_seen) > DATE(p.created_at)) AS back,
            ROUND(AVG(p.playtime) / 60) AS minutes
        FROM pvp_players p WHERE p.created_at >= CURDATE() - INTERVAL 45 DAY GROUP BY d ORDER BY d DESC]])) do
        cohorts[#cohorts + 1] = { day = r.d, n = num(r.n), d1 = num(r.d1), d7 = num(r.d7), d30 = num(r.d30), back = num(r.back), minutes = num(r.minutes) }
    end
    local dau = rows([[SELECT DATE_FORMAT(day, '%Y-%m-%d') AS d, COUNT(*) AS n FROM pvp_daily_active
        WHERE day >= CURDATE() - INTERVAL 45 DAY GROUP BY day ORDER BY day]])
    local signups = rows([[SELECT DATE_FORMAT(DATE(created_at), '%Y-%m-%d') AS d, COUNT(*) AS n FROM pvp_players
        WHERE created_at >= CURDATE() - INTERVAL 45 DAY GROUP BY d ORDER BY d]])
    local buckets = rows([[SELECT CASE WHEN playtime < 600 THEN '< 10 min' WHEN playtime < 3600 THEN '10–60 min'
            WHEN playtime < 5 * 3600 THEN '1–5 h' WHEN playtime < 20 * 3600 THEN '5–20 h' ELSE '20 h +' END AS b,
            MIN(playtime) AS o, COUNT(*) AS n FROM pvp_players GROUP BY b ORDER BY o]])
    return {
        firstDay = scalar("SELECT DATE_FORMAT(MIN(day), '%Y-%m-%d') FROM pvp_daily_active"),
        dau = dau, signups = signups, cohorts = cohorts, playtime = buckets,
        wau = scalar('SELECT COUNT(DISTINCT identifier) FROM pvp_daily_active WHERE day >= CURDATE() - INTERVAL 6 DAY') or 0,
        mau = scalar('SELECT COUNT(DISTINCT identifier) FROM pvp_daily_active WHERE day >= CURDATE() - INTERVAL 29 DAY') or 0,
        seen7 = scalar('SELECT COUNT(*) FROM pvp_players WHERE last_seen >= NOW() - INTERVAL 7 DAY') or 0,
        seen30 = scalar('SELECT COUNT(*) FROM pvp_players WHERE last_seen >= NOW() - INTERVAL 30 DAY') or 0,
        churned = scalar('SELECT COUNT(*) FROM pvp_players WHERE playtime >= 3600 AND last_seen < NOW() - INTERVAL 7 DAY') or 0,
        accounts = scalar('SELECT COUNT(*) FROM pvp_players') or 0,
    }
end

local function tebex()
    local function sums(where)
        local r = MySQL.single.await(([[SELECT COUNT(*) AS n, COALESCE(SUM(price), 0) AS total, COALESCE(SUM(coins), 0) AS coins
            FROM pvp_tebex_transactions WHERE status IN ('completed', 'pending') AND %s]]):format(where)) or {}
        return { n = num(r.n) or 0, total = num(r.total) or 0, coins = num(r.coins) or 0 }
    end
    local latest = {}
    for _, r in ipairs(rows([[SELECT t.transaction_id AS tx, t.package_id AS package, t.coins, t.price, t.currency, t.status,
            UNIX_TIMESTAMP(t.created_at) AS at, t.fivem_id AS fivem, p.pid, COALESCE(p.nickname, CONCAT('Jogador #', p.pid)) AS name
        FROM pvp_tebex_transactions t LEFT JOIN pvp_players p ON p.identifier = t.identifier ORDER BY t.created_at DESC LIMIT 150]])) do
        latest[#latest + 1] = { tx = r.tx, package = r.package, coins = num(r.coins), price = num(r.price), currency = r.currency,
            status = r.status, at = num(r.at), pid = r.pid, name = r.pid and r.name or nil, fivem = r.fivem }
    end
    local packages = {}
    for _, pk in ipairs(Config.CoinPackages or {}) do
        if pk.tebexId then
            packages[tostring(pk.tebexId)] = ('%d Coins%s'):format(pk.coins or 0, (pk.bonus or 0) > 0 and (' + ' .. pk.bonus) or '')
        end
    end
    return {
        today = sums('created_at >= CURDATE()'), week = sums('created_at >= NOW() - INTERVAL 7 DAY'),
        month = sums('created_at >= NOW() - INTERVAL 30 DAY'), all = sums('1'),
        byStatus = rows('SELECT status, COUNT(*) AS n, COALESCE(SUM(price), 0) AS total FROM pvp_tebex_transactions GROUP BY status'),
        byDay = rows([[SELECT DATE_FORMAT(DATE(created_at), '%Y-%m-%d') AS d, COUNT(*) AS n, COALESCE(SUM(price), 0) AS total
            FROM pvp_tebex_transactions WHERE status IN ('completed', 'pending') AND created_at >= CURDATE() - INTERVAL 30 DAY GROUP BY d ORDER BY d]]),
        byPackage = rows([[SELECT package_id AS package, COUNT(*) AS n, COALESCE(SUM(price), 0) AS total FROM pvp_tebex_transactions
            WHERE status IN ('completed', 'pending') GROUP BY package_id ORDER BY total DESC]]),
        top = rows([[SELECT p.pid, COALESCE(p.nickname, CONCAT('Jogador #', p.pid)) AS name, COUNT(*) AS n, COALESCE(SUM(t.price), 0) AS total
            FROM pvp_tebex_transactions t JOIN pvp_players p ON p.identifier = t.identifier
            WHERE t.status = 'completed' GROUP BY t.identifier ORDER BY total DESC LIMIT 15]]),
        payers = scalar("SELECT COUNT(DISTINCT identifier) FROM pvp_tebex_transactions WHERE status = 'completed'") or 0,
        accounts = scalar('SELECT COUNT(*) FROM pvp_players') or 0,
        latest = latest, packages = packages,
        economy = {
            circulation = num(scalar('SELECT SUM(coins) FROM pvp_players')) or 0,
            flows = rows([[SELECT reason, COALESCE(SUM(GREATEST(delta, 0)), 0) AS gained, COALESCE(SUM(LEAST(delta, 0)), 0) AS spent, COUNT(*) AS n
                FROM pvp_coin_log WHERE created_at >= NOW() - INTERVAL 30 DAY GROUP BY reason]]),
            vips = rows('SELECT tier, COUNT(*) AS n FROM pvp_vip WHERE expires_at > NOW() GROUP BY tier'),
        },
    }
end

local function userSearch(q)
    q = tostring(q or ''):sub(1, 64)
    local text = q:gsub('^#', '')
    local like = '%' .. text:gsub('[%%_\\]', '\\%0') .. '%'
    local list = {}
    for _, r in ipairs(rows([[SELECT p.pid, COALESCE(p.nickname, CONCAT('Jogador #', p.pid)) AS name, p.coins, p.playtime,
            UNIX_TIMESTAMP(p.created_at) AS created, UNIX_TIMESTAMP(p.last_seen) AS seen, u.`group` AS grp
        FROM pvp_players p LEFT JOIN users u ON u.identifier = p.identifier
        WHERE ? = '' OR p.nickname LIKE ? OR p.name LIKE ? OR CAST(p.pid AS CHAR) = ? OR p.identifier = ?
            OR p.identifier IN (SELECT identifier FROM pvp_player_ids WHERE value IN (?, ?, ?))
        ORDER BY p.last_seen DESC LIMIT 60]], { text, like, like, text, text, 'discord:' .. text, 'fivem:' .. text, 'license:' .. text })) do
        local src = PVP.SourceFromPid(r.pid)
        list[#list + 1] = { pid = r.pid, name = r.name, coins = num(r.coins), playtime = num(r.playtime), created = num(r.created),
            seen = num(r.seen), group = r.grp, online = src ~= nil }
    end
    return list
end

local function userDetail(pid)
    local p = MySQL.single.await([[SELECT p.identifier, p.pid, p.name AS fivemName, p.nickname, p.coins, p.playtime,
            UNIX_TIMESTAMP(p.created_at) AS created, UNIX_TIMESTAMP(p.last_seen) AS seen, u.`group` AS grp
        FROM pvp_players p LEFT JOIN users u ON u.identifier = p.identifier WHERE p.pid = ?]], { pid })
    if not p then return { missing = true } end
    local id = p.identifier
    local src = PVP.SourceFromPid(pid)
    local ids = {}
    for _, r in ipairs(rows('SELECT value, UNIX_TIMESTAMP(last_seen) AS seen FROM pvp_player_ids WHERE identifier = ? ORDER BY last_seen DESC', { id })) do
        ids[#ids + 1] = { value = r.value, seen = num(r.seen) }
    end
    return {
        pid = p.pid, name = p.nickname or ('Jogador #' .. p.pid), fivemName = p.fivemName, identifier = id, coins = num(p.coins),
        playtime = num(p.playtime), created = num(p.created), seen = num(p.seen), group = p.grp or 'user',
        online = src and { id = src, status = PVP.Players[src] and PVP.Players[src].status, ping = GetPlayerPing(src),
            admin = Admin.Is(src), mod = Admin.IsMod(src), ruin = Ruin and Ruin.Has and Ruin.Has(src) or false } or nil,
        owner = isOwnerPid(p.pid),
        ids = ids,
        vip = rows("SELECT tier, UNIX_TIMESTAMP(expires_at) AS expires FROM pvp_vip WHERE identifier = ? AND expires_at > NOW()", { id }),
        ranking = rows([[SELECT r.season_id AS season, r.mmr, r.peak_mmr AS peak, r.wins, r.losses FROM pvp_ranking r
            WHERE r.identifier = ? ORDER BY r.season_id DESC LIMIT 3]], { id }),
        matches = scalar('SELECT COUNT(*) FROM pvp_match_players WHERE identifier = ?', { id }) or 0,
        bans = rows([[SELECT id, reason, UNIX_TIMESTAMP(created_at) AS created, UNIX_TIMESTAMP(expires_at) AS expires,
            UNIX_TIMESTAMP(unbanned_at) AS unbanned FROM pvp_bans WHERE identifier = ? ORDER BY id DESC LIMIT 10]], { id }),
        reports = scalar('SELECT COUNT(*) FROM pvp_reports WHERE target = ?', { id }) or 0,
        coinLog = rows([[SELECT delta, balance_after AS balance, reason, reference, UNIX_TIMESTAMP(created_at) AS at FROM pvp_coin_log
            WHERE identifier = ? ORDER BY id DESC LIMIT 30]], { id }),
        payments = rows([[SELECT transaction_id AS tx, package_id AS package, coins, price, currency, status, UNIX_TIMESTAMP(created_at) AS at
            FROM pvp_tebex_transactions WHERE identifier = ? ORDER BY created_at DESC LIMIT 30]], { id }),
        days = rows("SELECT DATE_FORMAT(day, '%Y-%m-%d') AS d FROM pvp_daily_active WHERE identifier = ? ORDER BY day DESC LIMIT 60", { id }),
    }
end

local function staffList()
    local list = {}
    for _, r in ipairs(rows([[SELECT p.pid, COALESCE(p.nickname, CONCAT('Jogador #', p.pid)) AS name, u.`group` AS grp,
            UNIX_TIMESTAMP(p.last_seen) AS seen, p.playtime
        FROM users u JOIN pvp_players p ON p.identifier = u.identifier WHERE u.`group` IN ('admin', 'moderator')
        ORDER BY u.`group`, p.pid]])) do
        local src = PVP.SourceFromPid(r.pid)
        list[#list + 1] = { pid = r.pid, name = r.name, group = r.grp, seen = num(r.seen), playtime = num(r.playtime),
            online = src ~= nil, ace = src and (Admin.Is(src) and 'admin' or Admin.IsMod(src) and 'moderator') or nil, owner = isOwnerPid(r.pid) }
    end
    return list
end

local function auditLog(q, before)
    q = tostring(q or ''):sub(1, 64)
    local like = '%' .. q:gsub('[%%_\\]', '\\%0') .. '%'
    local list = {}
    for _, r in ipairs(rows([[SELECT id, UNIX_TIMESTAMP(at) AS at, by_name AS who, action, detail FROM pvp_admin_log
        WHERE (? = '' OR by_name LIKE ? OR action LIKE ? OR detail LIKE ?) AND (? = 0 OR id < ?) ORDER BY id DESC LIMIT 200]],
        { q, like, like, like, before or 0, before or 0 })) do
        list[#list + 1] = { id = r.id, at = num(r.at), who = r.who, action = r.action, detail = r.detail }
    end
    local bans = rows([[SELECT COALESCE(a.nickname, CONCAT('Jogador #', a.pid), 'Anti-batota') AS who, COUNT(*) AS n
        FROM pvp_bans b LEFT JOIN pvp_players a ON a.identifier = b.banned_by WHERE b.created_at >= NOW() - INTERVAL 30 DAY GROUP BY who ORDER BY n DESC]])
    local reports = rows([[SELECT COALESCE(h.nickname, CONCAT('Jogador #', h.pid)) AS who, COUNT(*) AS n
        FROM pvp_reports r JOIN pvp_players h ON h.identifier = r.handled_by WHERE r.handled_at >= NOW() - INTERVAL 30 DAY GROUP BY who ORDER BY n DESC]])
    return { list = list, bans = bans, reports = reports }
end

local function devicesList()
    local list = {}
    for h, d in pairs(devices) do list[#list + 1] = { id = h:sub(1, 12), label = d.label, created = d.created, used = d.used } end
    table.sort(list, function(a, b) return (a.used or 0) > (b.used or 0) end)
    return list
end

-- ===========================================================================
-- Consola: as últimas linhas do log do servidor (em memória) e comandos. Segredos que apareçam são tapados.

local ConsoleMax = 1500
local consoleLines, consoleSeq, consolePartial = {}, 0, ''

local SECRET_VARS = { 'sv_licensekey', 'mysql_connection_string', 'discord:bottoken', 'sv_tebexsecret', 'rcon_password',
    'whitelist:webhook', 'pvp_painel_discord_secret', 'steam_webapikey', 'adhesive_cdnkey' }

--- Tapa segredos numa linha da consola (licenças, tokens, connection strings, passwords, webhooks).
function WebAdmin.Redact(line)
    local low = line:lower()
    for _, v in ipairs(SECRET_VARS) do
        if low:find(v, 1, true) then return '[linha escondida: fala de ' .. v .. ']' end
    end
    line = line:gsub('cfxk_[%w_]+', 'cfxk_***')
    -- tokens com pontos (JWT, token do bot): uma só passagem, sem retrocesso (o padrão antigo era lento em linhas compridas)
    line = line:gsub('[%w_%-%.]+', function(t)
        if #t >= 50 and select(2, t:gsub('%.', '')) >= 2 then return '***token***' end
    end)
    line = line:gsub('(mysql://)[^%s"\']+', '%1***')
    line = line:gsub('([Pp]ass[%w]*%s*[=:]%s*)[^;%s"\']+', '%1***')
    line = line:gsub('([Bb]ot%s+)[%w_%-%.]+', '%1***')
    line = line:gsub('(discord%.com/api/webhooks/)[^%s"\']+', '%1***')
    line = line:gsub('(tbx%-)[%w%-]+', '%1***')
    return line
end

local function consolePush(text)
    text = (consolePartial .. text):gsub('\27%[[%d;]*m', ''):gsub('%^%d', '')
    consolePartial = ''
    for line, nl in text:gmatch('([^\n]*)(\n?)') do
        if nl == '' then consolePartial = line break end
        line = line:gsub('\r', '')
        if line ~= '' then
            consoleSeq = consoleSeq + 1
            consoleLines[#consoleLines + 1] = { seq = consoleSeq, t = os.time(), text = WebAdmin.Redact(line:sub(1, 2000)) }
            if #consoleLines > ConsoleMax then table.remove(consoleLines, 1) end
        end
    end
    if #consolePartial > 4000 then consolePush('\n') end
end
WebAdmin.ConsolePush = consolePush

if RegisterConsoleListener then
    RegisterConsoleListener(function(channel, message)
        pcall(consolePush, ((channel and channel ~= '' and channel ~= 'script:' .. RES) and ('[' .. channel .. '] ') or '') .. tostring(message or ''))
    end)
end

-- Respostas pequenas (~10 KB): com jogadores ligados o FXServer não acaba respostas grandes. O browser pede o resto a seguir.
local ConsoleBudget = 10 * 1024
local function consoleSince(since)
    local first, size = #consoleLines + 1, 0
    if since == 0 then -- primeira vez: as últimas linhas que cabem
        while first > 1 and size + #consoleLines[first - 1].text + 40 <= ConsoleBudget do
            first = first - 1
            size = size + #consoleLines[first].text + 40
        end
        return { table.unpack(consoleLines, first) }
    end
    local out = {}
    for _, l in ipairs(consoleLines) do
        if l.seq > since then
            size = size + #l.text + 40
            if size > ConsoleBudget and #out > 0 then break end
            out[#out + 1] = l
        end
    end
    return out
end

-- ===========================================================================
-- Ações (cada uma corre numa thread; devolve { ok, message } ou { ok = false, error })

local GROUPS = { admin = true, moderator = true, user = true }
local Actions = {}

local function account(pid)
    pid = int(pid)
    return pid and MySQL.single.await("SELECT identifier, pid, COALESCE(nickname, CONCAT('Jogador #', pid)) AS name FROM pvp_players WHERE pid = ?", { pid })
end

function Actions.warn(s, q)
    local text = Admin.Warn(q.text or '', by(s))
    if not text then return fail('Escreve a mensagem.') end
    return { ok = true, message = 'Aviso enviado a todos.' }
end

function Actions.dm(s, q)
    local target = PVP.SourceFromPid(int(q.pid))
    local text = clean(q.text, 200)
    if not target then return fail('Esse jogador não está ligado.') end
    if text == '' then return fail('Escreve a mensagem.') end
    PVP.Notify(target, 'info', text)
    TriggerClientEvent('chat:addMessage', target, { args = { 'Staff', text } })
    PVP.Audit(by(s), 'mensagem', ('a #%d: %s'):format(int(q.pid), text))
    return { ok = true, message = 'Mensagem enviada.' }
end

function Actions.kick(s, q)
    local target = PVP.SourceFromPid(int(q.pid))
    if not target or not PVP.Players[target] then return fail('Esse jogador não está ligado.') end
    local name, reason = PVP.Players[target].name, clean(q.reason, 120)
    PVP.Audit(by(s), 'kick', ('%s: %s'):format(name, reason))
    print(('[pvp] %s expulsou %s: %s'):format(by(s), name, reason))
    DropPlayer(tostring(target), Config.Text.KickMessage:format(reason ~= '' and reason or '-'))
    return { ok = true, message = ('%s foi expulso.'):format(name) }
end

function Actions.ban(s, q)
    return Admin.Ban(actor(s), { pid = q.pid, reason = q.reason, hours = int(q.hours) })
end

function Actions.unban(s, q)
    return Admin.Unban(actor(s), { pid = q.pid })
end

function Actions.coins(s, q)
    local a, amount = account(q.pid), int(q.amount)
    if not a then return fail('Conta não encontrada.') end
    if not amount or amount == 0 or math.abs(amount) > 1000000 then return fail('Quantidade inválida.') end
    local src = PVP.SourceFromPid(a.pid)
    local balance
    if src and PVP.Players[src] then
        balance = Coins.Add(src, amount, 'admin', 'painel')
        if balance and amount > 0 then PVP.Notify(src, 'success', Config.Text.CoinsReceived:format(amount)) end
    else
        balance = DB.AddCoins(a.identifier, amount, 'admin', 'painel')
    end
    if not balance then return fail('Falhou: o saldo não pode ficar negativo.') end
    PVP.Audit(by(s), 'coins', ('%+d Coins a %s (#%d) → %d'):format(amount, a.name, a.pid, balance))
    return { ok = true, message = ('%s tem agora %d Coins.'):format(a.name, balance) }
end

function Actions.vip(s, q)
    local a, tier, days = account(q.pid), Shop.Vip.ById[q.tier or ''], int(q.days)
    if not a then return fail('Conta não encontrada.') end
    if not tier or not days or days < 0 or days > Shop.Vip.maxDays then return fail('VIP ou dias inválidos.') end
    local src = PVP.SourceFromPid(a.pid)
    local p = src and PVP.Players[src]
    local current = p and p.vip and p.vip[tier.id]
    if not p then current = num(scalar('SELECT UNIX_TIMESTAMP(expires_at) FROM pvp_vip WHERE identifier = ? AND tier = ?', { a.identifier, tier.id })) end
    local ends = days > 0 and Vip.Extend(current, now(), days) or nil
    if not DB.SetVip(a.identifier, tier.id, ends) then return fail('Falhou a gravar na base de dados.') end
    if p and PVP.Players[src] == p then
        p.vip = p.vip or {}
        p.vip[tier.id] = ends
        if ends then PVP.Notify(src, 'success', Config.Text.VipBought:format(tier.label, os.date('%d/%m/%Y', ends))) else Vip.Enforce(src) end
    end
    PVP.Audit(by(s), 'vip', ('%s %d dias a %s (#%d)'):format(tier.id, days, a.name, a.pid))
    return { ok = true, message = ends and ('%s tem %s até %s.'):format(a.name, tier.label, os.date('%d/%m/%Y', ends))
        or ('%s já não tem %s.'):format(a.name, tier.label) }
end

function Actions.group(s, q)
    local a, group = account(q.pid), q.group
    if not a then return fail('Conta não encontrada.') end
    if not GROUPS[group] then return fail('Cargo inválido.') end
    if isOwnerPid(a.pid) and group ~= 'admin' then return fail('Não podes tirar admin ao dono.') end
    local src = PVP.SourceFromPid(a.pid)
    local xPlayer = src and ESX.GetPlayerFromId(src)
    if xPlayer then
        xPlayer.setGroup(group)
        PVP.Notify(src, 'info', group == 'admin' and 'Agora és admin.' or group == 'moderator' and 'Agora és moderador.' or 'Já não és staff.')
    else
        if MySQL.update.await('UPDATE users SET `group` = ? WHERE identifier = ?', { group, a.identifier }) == 0 then
            return fail('Essa conta não tem linha na tabela users do ESX.')
        end
    end
    PVP.Audit(by(s), 'grupo', ('%s (#%d) → %s'):format(a.name, a.pid, group))
    forget('staff')
    return { ok = true, message = ('%s agora é %s%s.'):format(a.name, group, xPlayer and '' or ' (vale quando voltar a entrar)') }
end

function Actions.restart(s, q)
    if not Restart then return fail('O restart agendado não está carregado.') end
    if Restart.Running() then return fail('O restart já está a acontecer.') end
    local minutes = tonumber(q.minutes)
    local seconds = minutes and math.floor(minutes * 60)
    if not seconds or seconds < Restart.MinSeconds or seconds > Restart.MaxSeconds then return fail('Escolhe entre 1 minuto e 7 dias.') end
    Restart.Schedule(seconds, by(s))
    return { ok = true, message = ('Restart agendado para as %s.'):format(os.date('%H:%M', now() + seconds)) }
end

function Actions.restartcancel(s)
    if not Restart or not Restart.Cancel(by(s)) then return fail('Não há restart agendado.') end
    return { ok = true, message = 'Restart cancelado.' }
end

function Actions.staffonly(s, q)
    local on = q.on == '1'
    SetConvar('pvp_whitelist_staffonly', on and '1' or '0')
    if q.reopen ~= nil then SetConvar('pvp_whitelist_reopen', clean(q.reopen, 5):match('^%d%d?:%d%d$') or '') end
    PVP.Audit(by(s), 'só staff', on and ('ligado%s'):format(q.reopen and q.reopen ~= '' and (', reabre ' .. q.reopen) or '') or 'desligado')
    return { ok = true, message = on and 'Agora só a staff consegue entrar (quem já está fica).' or 'O servidor está aberto a todos.' }
end

function Actions.alert(s, q)
    local text = clean(q.text, 1800)
    if text == '' then return fail('Escreve a mensagem.') end
    local done = {}
    if q.game == '1' then
        if Admin.Warn(text:sub(1, 200), by(s)) then done[#done + 1] = 'no jogo' end
    end
    if q.channel and q.channel ~= '' then
        if not q.channel:match('^%d+$') then return fail('Canal inválido.') end
        -- Sem @everyone por engano: só se a caixa estiver marcada (lista nunca vazia, para o JSON sair como array).
        local body = { allowed_mentions = { parse = q.ping == '1' and { 'everyone', 'roles', 'users' } or { 'users' } } }
        if q.title and q.title ~= '' then
            body.embeds = { { title = clean(q.title, 200), description = text, color = 16733525, timestamp = os.date('!%Y-%m-%dT%H:%M:%SZ') } }
            if q.ping == '1' then body.content = '@everyone' end
        else
            body.content = (q.ping == '1' and '@everyone ' or '') .. text
        end
        local ok, err = discord('POST', ('/channels/%s/messages'):format(q.channel), body)
        if not ok then return fail(err) end
        done[#done + 1] = 'no Discord'
        PVP.Audit(by(s), 'discord', ('mensagem em #%s: %s'):format(q.channelName or q.channel, text:sub(1, 300)))
    end
    if #done == 0 then return fail('Escolhe onde enviar (jogo e/ou um canal do Discord).') end
    return { ok = true, message = 'Enviado ' .. table.concat(done, ' e ') .. '.' }
end

function Actions.dcrole(s, q)
    local a = account(q.pid)
    if not a then return fail('Conta não encontrada.') end
    if not (q.role or ''):match('^%d+$') then return fail('Cargo inválido.') end
    local uid = discordIdOf(a.pid)
    if not uid then return fail('Essa conta não tem o Discord ligado.') end
    local add = q.add == '1'
    local ok, err = discord(add and 'PUT' or 'DELETE', ('/guilds/%s/members/%s/roles/%s'):format(guild(), uid, q.role))
    if not ok then return fail(err) end
    PVP.Audit(by(s), 'discord', ('%s cargo %s a %s (#%d)'):format(add and 'deu' or 'tirou', q.roleName or q.role, a.name, a.pid))
    return { ok = true, message = add and 'Cargo dado no Discord.' or 'Cargo tirado no Discord.' }
end

function Actions.dcmember(s, q)
    local a = account(q.pid)
    if not a then return fail('Conta não encontrada.') end
    local uid = discordIdOf(a.pid)
    if not uid then return fail('Essa conta não tem o Discord ligado.') end
    local m, err = discord('GET', ('/guilds/%s/members/%s'):format(guild(), uid))
    if not m then return fail(err) end
    return { ok = true, member = { id = uid, user = m.user and (m.user.global_name or m.user.username) or nil, nick = m.nick,
        roles = m.roles or {}, joined = m.joined_at } }
end

function Actions.cmd(s, q)
    local cmd = tostring(q.cmd or ''):gsub('[\r\n]', ' '):sub(1, 500):match('^%s*(.-)%s*$')
    if cmd == '' then return fail('Escreve um comando.') end
    PVP.Audit(by(s), 'consola', WebAdmin.Redact(cmd))
    consolePush(('> %s\n'):format(cmd))
    -- Comandos que param/reiniciam o próprio pvp (onde o painel corre) não podem correr cá dentro: o FXServer
    -- crashou (SEGV) depois de um "restart pvp" dado pelo site (20/12). Vão pela consola do servidor (FIFO da VPS,
    -- convar pvp_console_fifo) e correm fora do pvp, meio segundo depois de o site ter a resposta.
    local first, rest = cmd:match('^(%S+)%s*(.-)$')
    first, rest = (first or ''):lower(), (rest or ''):lower()
    local self_ = (first == 'restart' or first == 'stop' or first == 'ensure') and (rest == RES:lower() or rest == '')
        or first == 'quit'
    local fifo = GetConvar('pvp_console_fifo', '')
    if self_ and fifo ~= '' then
        SetTimeout(500, function()
            local f = io.open(fifo, 'a')
            if f then f:write(cmd .. '\n') f:close() else ExecuteCommand(cmd) end
        end)
        return { ok = true, message = 'Enviado pela consola do servidor.' }
    end
    ExecuteCommand(cmd)
    return { ok = true }
end

function Actions.pairstart(s)
    return { ok = true, code = startPairing(), seconds = PairSeconds }
end

function Actions.devrevoke(s, q)
    for h in pairs(devices) do
        if h:sub(1, 12) == q.id then
            devices[h] = nil
            saveDevices()
            for k, ss in pairs(sessions) do if ss.dev == h then sessions[k] = nil end end
            PVP.Audit(by(s), 'dispositivo', 'revogado ' .. tostring(q.id))
            return { ok = true, message = 'Dispositivo revogado.' }
        end
    end
    return fail('Dispositivo não encontrado.')
end

function Actions.logout(s, q)
    sessions[q.s or ''] = nil
    return { ok = true }
end

-- ===========================================================================
-- Rotas

local R = Screens.Routes
Screens.AdminSession = session -- os ecrãs (api/players e api/live do server/screens.lua) também aceitam esta sessão
-- Com jogadores ligados o HTTP do FXServer não acaba respostas grandes (> ~16 KB) e o browser fica "a carregar".
-- Uma resposta maior que BlobPart fica guardada aqui e o browser pede as partes em paralelo a api/admin/blob.
local BlobPart, blobs, blobSeq = 8 * 1024, {}, 0
local function reply(res, status, body)
    local text = body and json.encode(body) or '{}'
    if #text <= BlobPart then
        res.writeHead(status, { ['Content-Type'] = 'application/json; charset=utf-8', ['Cache-Control'] = 'no-store' })
        return res.send(text)
    end
    for k, b in pairs(blobs) do if now() - b.at > 60 then blobs[k] = nil end end
    blobSeq = blobSeq + 1
    blobs[blobSeq] = { text = text, at = now() }
    Screens.Reply(res, 200, { blob = blobSeq, parts = math.ceil(#text / BlobPart), status = status })
end

local function api(path, fn)
    R['GET /api/admin/' .. path] = function(req, res, _, query)
        local s = session(req, query)
        if not s then return reply(res, 401, { error = 'Sessão terminada.', relogin = true }) end
        fn(req, res, query, s)
    end
end

local function serveCached(res, data, err)
    if data then return reply(res, 200, data) end
    if err then return reply(res, 500, { error = err }) end
    reply(res, 202, { loading = true })
end

-- Com jogadores ligados o HTTP do FXServer deixa de acabar respostas grandes (o admin.html parava nos ~21 KB de 56 KB).
-- Por isso a página vai aos bocados: um carregador pequeno pede ?part=0..N-1 (12 KB cada), junta-os e escreve a página.
local PartSize = 12 * 1024
-- O carregador está em staff/admin-loader.html (lido a cada pedido, como o admin.html: mudá-lo não precisa de restart).

Screens.ServeAdmin = function(_, res, query)
    local html = LoadResourceFile(RES, 'staff/admin.html')
    local headers = { ['Cache-Control'] = 'no-store', ['X-Frame-Options'] = 'DENY', ['Referrer-Policy'] = 'no-referrer' }
    if not html then
        headers['Content-Type'] = 'text/plain; charset=utf-8'
        res.writeHead(404, headers)
        return res.send('staff/admin.html não encontrado')
    end
    local n, v = math.ceil(#html / PartSize), hash(html):sub(1, 12) -- versão: muda com o ficheiro (o browser guarda a página)
    local part = query and tonumber(query.part)
    if part then
        if query.v ~= v then res.writeHead(409, headers) return res.send('') end -- o ficheiro mudou a meio: o carregador recomeça
        part = math.floor(part)
        if part < 0 or part >= n then res.writeHead(404, headers) return res.send('') end
        headers['Content-Type'] = 'application/octet-stream'
        res.writeHead(200, headers)
        return res.send(html:sub(part * PartSize + 1, (part + 1) * PartSize))
    end
    headers['Content-Type'] = 'text/html; charset=utf-8'
    res.writeHead(200, headers)
    local loader = LoadResourceFile(RES, 'staff/admin-loader.html') or 'staff/admin-loader.html não encontrado'
    res.send((loader:gsub('__N__', tostring(n)):gsub('__V__', v)))
end

local loginTries = {} -- [ip] = { n, at }
R['GET /api/admin/login'] = function(req, res, _, query)
    local ip = Screens.IpOf(req.address)
    local dev = query.dev and query.dev ~= '' and hash(query.dev) or nil
    if dev and devices[dev] then
        devices[dev].used = now()
        saveDevices()
        return reply(res, 200, { s = newSession(ownerName(), 'device', ip, dev), name = ownerName(), via = 'device' })
    end
    if ownerIps[ip] then
        return reply(res, 200, { s = newSession(ownerIps[ip], 'ip', ip), name = ownerIps[ip], via = 'ip' })
    end
    local t = loginTries[ip] or { n = 0, at = now() }
    t.n, t.at = t.n + 1, now()
    loginTries[ip] = t
    if t.n == 1 or t.n % 20 == 0 then print('[pvp] painel de administração: entrada recusada (IP/dispositivo desconhecido)') end
    reply(res, 401, { error = 'Este IP ou dispositivo não tem acesso.', pair = true, deviceInvalid = dev ~= nil })
end

R['GET /api/admin/pair'] = function(req, res, _, query)
    if not pairing or pairing.exp < now() then return reply(res, 403, { error = 'Não há código ativo. Pede um código novo.' }) end
    pairing.tries = pairing.tries + 1
    if pairing.tries > 5 then
        pairing = nil
        return reply(res, 429, { error = 'Demasiadas tentativas. Gera um código novo.' })
    end
    if tostring(query.code or ''):gsub('%D', '') ~= pairing.code then return reply(res, 403, { error = 'Código errado.' }) end
    pairing = nil
    local token = rand(32)
    local h = hash(token)
    local label = clean(query.label, 40)
    devices[h] = { label = label ~= '' and label or 'Dispositivo', created = now(), used = now() }
    saveDevices()
    PVP.Audit(ownerName(), 'dispositivo', ('emparelhado: %s'):format(devices[h].label))
    print(('[pvp] painel de administração: dispositivo emparelhado (%s)'):format(devices[h].label))
    reply(res, 200, { dev = token, s = newSession(ownerName(), 'device', Screens.IpOf(req.address), h), name = ownerName() })
end

api('overview', function(_, res)
    local db, err = cached('overview', 30, overviewDb)
    reply(res, 200, { live = overviewLive(), db = db, dbError = err, owner = ownerName() })
end)
api('metrics', function(_, res, q)
    local range = RANGES[q.range or ''] and q.range or '24h'
    serveCached(res, cached('metrics:' .. range, 60, function() return metrics(range) end))
end)
api('players', function(_, res)
    local list = {}
    for id, p in pairs(PVP.Players) do
        list[#list + 1] = { id = id, pid = p.pid, name = p.name, status = p.status, match = Game.MatchOf(id), ping = GetPlayerPing(id),
            ruin = Ruin and Ruin.Has and Ruin.Has(id) or false, role = Admin.Is(id) and 'admin' or Admin.IsMod(id) and 'moderator' or nil,
            coins = p.coins }
    end
    table.sort(list, function(a, b) return (a.pid or 0) < (b.pid or 0) end)
    reply(res, 200, { players = list, matches = Game.List() })
end)
api('users', function(_, res, q) serveCached(res, cached('users:' .. (q.q or ''), 15, function() return { list = userSearch(q.q) } end)) end)
api('user', function(_, res, q)
    local pid = int(q.pid)
    if not pid then return reply(res, 400, { error = 'ID inválido.' }) end
    local c = cache['user:' .. pid]
    if q.fresh == '1' and c and not c.busy and c.at and now() - c.at >= 3 then cache['user:' .. pid] = nil end
    serveCached(res, cached('user:' .. pid, 20, function() return userDetail(pid) end))
end)
api('retention', function(_, res) serveCached(res, cached('retention', 600, retention)) end)
api('tebex', function(_, res) serveCached(res, cached('tebex', 60, tebex)) end)
api('staff', function(_, res) serveCached(res, cached('staff', 30, function() return { list = staffList() } end)) end)
api('log', function(_, res, q)
    local before = int(q.before) or 0
    serveCached(res, cached(('log:%s:%d'):format(q.q or '', before), 10, function() return auditLog(q.q, before) end))
end)
api('discord', function(_, res, q)
    -- fresh só apaga a cache se já tiver 15 s (senão cada repetição do browser ia outra vez ao Discord e dava 429)
    local c = cache.discord
    if q.fresh == '1' and c and not c.busy and c.at and now() - c.at >= 15 then cache.discord = nil end
    serveCached(res, cached('discord', 300, discordInfo))
end)
api('console', function(_, res, q)
    reply(res, 200, { lines = consoleSince(int(q.since) or 0), seq = consoleSeq, listening = RegisterConsoleListener ~= nil })
end)
-- Lista dos comandos registados (para o autocompletar da consola). Os do motor (quit, refresh, ensure...) não vêm aqui.
api('commands', function(_, res)
    local list, seen = {}, {}
    for _, c in ipairs(GetRegisteredCommands and GetRegisteredCommands() or {}) do
        local n = c.name and tostring(c.name):lower()
        if n and n ~= '' and not seen[n] then seen[n] = true; list[#list + 1] = n end
    end
    for _, n in ipairs({ 'refresh', 'ensure', 'start', 'stop', 'restart', 'quit', 'say', 'set', 'setr', 'exec', 'add_ace', 'remove_ace',
        'add_principal', 'remove_principal', 'clientkick', 'test_ace', 'cmdlist', 'resmon', 'netstat' }) do
        if not seen[n] then seen[n] = true; list[#list + 1] = n end
    end
    table.sort(list)
    reply(res, 200, { commands = list })
end)
api('blob', function(_, res, q)
    local b, i = blobs[int(q.id) or 0], int(q.i)
    if not b or not i or i < 0 or i * BlobPart >= #b.text then return Screens.Reply(res, 404, { error = 'Já não existe.' }) end
    res.writeHead(200, { ['Content-Type'] = 'application/octet-stream', ['Cache-Control'] = 'no-store' })
    res.send(b.text:sub(i * BlobPart + 1, (i + 1) * BlobPart))
end)
api('devices', function(_, res) reply(res, 200, { list = devicesList(), pairing = pairing and { left = pairing.exp - now() } or nil }) end)
api('meta', function(_, res)
    local tiers = {}
    for _, t in ipairs(Shop.Vip.tiers) do tiers[#tiers + 1] = { id = t.id, label = t.label } end
    reply(res, 200, { vipTiers = tiers, screensUrl = Screens.SiteUrl(), maxDays = Shop.Vip.maxDays })
end)
api('action', function(_, res, q, s)
    local fn = Actions[q['do'] or '']
    if not fn then return reply(res, 400, { error = 'Ação desconhecida.' }) end
    reply(res, 200, { job = job(function() return fn(s, q) end) })
end)
api('job', function(_, res, q)
    local j = jobs[int(q.id) or 0]
    if not j then return reply(res, 404, { error = 'Já não existe.' }) end
    if not j.result then return reply(res, 202, { loading = true }) end
    forget('user:') forget('overview') forget('tebex') forget('log:') forget('staff')
    reply(res, 200, j.result)
end)

-- pvp_painel_codigo (só na consola do servidor): código para emparelhar um dispositivo sem ID no jogo (o primeiro
-- iPhone/PC do dono). Aparece no log do servidor.
RegisterCommand('pvp_painel_codigo', function(src)
    if src ~= 0 then return end
    local code = startPairing()
    print(('[pvp] painel de administração: código para emparelhar %s %s (10 min, uma vez)'):format(code:sub(1, 4), code:sub(5)))
end, true)

-- /paineldispositivo (só o dono, no jogo): código para emparelhar o telemóvel sem estar ao PC.
RegisterCommand('paineldispositivo', function(src)
    local p = PVP.Players[src]
    if src == 0 or not p or not isOwnerPid(p.pid) then return end
    local code = startPairing()
    local text = ('Código para o painel: %s %s (10 min). Abre %sadmin no telemóvel e escreve-o.'):format(code:sub(1, 4), code:sub(5), Screens.SiteUrl())
    TriggerClientEvent('chat:addMessage', src, { args = { 'Painel', text } })
    PVP.Notify(src, 'info', text)
end, false)

print(('[pvp] painel de administração: %sadmin (dispositivos emparelhados%s)'):format(Screens.SiteUrl(),
    #ownerPids() > 0 and (' e IPs das contas ' .. table.concat(ownerPids(), ', ')) or ''))

-- Para o bot do Discord (server/discord_bot.js, mensagem de estado no canal pvp_status_canal): contagens, partidas a
-- decorrer, há quanto tempo o pvp está ligado, restart agendado e se a entrada está só para a staff.
exports('serverStatus', function()
    local matches = {}
    for _, m in ipairs(Game.List()) do
        local playing = 0
        for _, pl in ipairs(m.players) do if not pl.left then playing = playing + 1 end end
        matches[#matches + 1] = { mode = m.mode, map = m.map, round = m.round, phase = m.phase,
            a = m.score and m.score.attackers or 0, d = m.score and m.score.defenders or 0, players = playing, spectators = m.spectators }
    end
    local restart = Restart and Restart.State() or nil
    return { counts = liveCounts(), max = GetConvarInt('sv_maxclients', 48), connected = GetNumPlayerIndices(), matches = matches,
        uptime = now() - startedAt, restartAt = restart and restart.at or nil,
        staffOnly = GetConvar('pvp_whitelist_staffonly', '0') == '1', reopen = GetConvar('pvp_whitelist_reopen', '') }
end)
