-- Aba Admin: só para quem tem a ACE `command.pvp_admin` (o group.admin do server.cfg já tem `command`).
-- Tudo é verificado aqui; a NUI só mostra a aba quando o servidor diz que o jogador é admin.
Admin = {}

local T = Config.Text
local BAN_HOURS = { [0] = true, [1] = true, [24] = true, [168] = true, [720] = true } -- 0 = permanente

function Admin.Is(src)
    return src ~= nil and IsPlayerAceAllowed(tostring(src), 'command.pvp_admin')
end

local function fail(message) return { ok = false, error = message } end

local function guard(src, key)
    local p = PVP.Players[src]
    if not p or not Admin.Is(src) then return nil, fail(T.NoPermission) end
    if not Utils.Throttle(src, 'admin:' .. key, key == 'get' and 300 or 500) then return nil, fail(T.TooFast) end
    return p
end

--- Conta pelo ID fixo (ligada ou não).
local function accountByPid(data)
    local pid = type(data) == 'table' and math.tointeger(tonumber(data.pid))
    return pid and MySQL.single.await("SELECT identifier, pid, COALESCE(nickname, CONCAT('Jogador #', pid)) AS name FROM pvp_players WHERE pid = ?", { pid })
end

--- Validação pura de um ban. Devolve motivo, horas (0 = permanente) ou nil + erro.
function Admin.ValidateBan(data)
    if type(data) ~= 'table' then return nil, T.ServerError end
    local hours = math.tointeger(tonumber(data.hours))
    if not hours or not BAN_HOURS[hours] then return nil, T.ServerError end
    local reason = Reports.Clean(data.reason, 120)
    if reason == '' then reason = 'Sem motivo' end
    return reason, hours
end

function Admin.BanMessage(id, reason, expires)
    return T.BanMessage:format(id, reason, expires and T.BanUntil:format(os.date('%d/%m/%Y %H:%M', expires)) or T.BanPermanent)
end

local ACTIVE = 'unbanned_at IS NULL AND (expires_at IS NULL OR expires_at > NOW())'
local ACTIVE_B = 'b.unbanned_at IS NULL AND (b.expires_at IS NULL OR b.expires_at > NOW())' -- o mesmo, com o alias b

-- ---------------------------------------------------------------- anti-evasão
-- Cada ligação deixa registados todos os identificadores (license, license2, steam, discord, xbl, live, fivem, ip)
-- e os tokens de hardware do FiveM (HWID). Um ban bloqueia todos os que a conta já usou; quem tentar entrar com
-- QUALQUER um deles (outra conta Rockstar, outro Steam, outro IP mas o mesmo PC…) é recusado e os identificadores
-- novos dessa tentativa passam também a pertencer ao ban.

--- Identificadores e tokens de uma ligação: { "license:…", "ip:…", "token:3:…", … }.
function Admin.ConnectionIds(src)
    local list = {}
    for _, id in ipairs(GetPlayerIdentifiers(src) or {}) do list[#list + 1] = id end
    for i = 0, (GetNumPlayerTokens(src) or 0) - 1 do
        local token = GetPlayerToken(src, i)
        if token then list[#list + 1] = 'token:' .. token end
    end
    return list
end

local function marks(n) return ('?,'):rep(n):sub(1, -2) end
assert(marks(3) == '?,?,?' and marks(1) == '?')

--- Guarda os identificadores vistos para a conta (para um ban offline também os apanhar).
local function remember(identifier, ids)
    if not identifier or #ids == 0 then return end
    local rows, values = {}, {}
    for _, v in ipairs(ids) do
        rows[#rows + 1] = '(?, ?)'
        values[#values + 1], values[#values + 2] = identifier, v
    end
    MySQL.insert.await(('INSERT INTO pvp_player_ids (identifier, value) VALUES %s ON DUPLICATE KEY UPDATE last_seen = NOW()')
        :format(table.concat(rows, ',')), values)
end

--- Ban ativo que apanhe esta conta ou qualquer um dos identificadores.
local function findBan(identifier, ids)
    local values = { identifier or '' }
    for _, v in ipairs(ids) do values[#values + 1] = v end
    local byIds = #ids > 0 and ('OR b.id IN (SELECT ban_id FROM pvp_ban_ids WHERE value IN (%s))'):format(marks(#ids)) or ''
    return MySQL.single.await(([[SELECT b.id, b.identifier, b.reason, UNIX_TIMESTAMP(b.expires_at) AS expires FROM pvp_bans b
        WHERE %s AND (b.identifier = ? %s) ORDER BY b.expires_at IS NULL DESC, b.expires_at DESC LIMIT 1]]):format(ACTIVE_B, byIds), values)
end

--- Junta identificadores ao ban (os que a pessoa usou para tentar fugir dele).
local function linkToBan(banId, ids)
    if #ids == 0 then return end
    local rows, values = {}, {}
    for _, v in ipairs(ids) do
        rows[#rows + 1] = '(?, ?)'
        values[#values + 1], values[#values + 2] = banId, v
    end
    MySQL.insert.await(('INSERT IGNORE INTO pvp_ban_ids (ban_id, value) VALUES %s'):format(table.concat(rows, ',')), values)
end

local function banText(ban)
    return Admin.BanMessage(ban.id, ban.reason, ban.expires and math.floor(tonumber(ban.expires)))
end

-- Quem está banido não chega a entrar (o identifier é o mesmo que o ESX usa: a license sem prefixo).
AddEventHandler('playerConnecting', function(_, _, deferrals)
    local src = source
    deferrals.defer()
    Wait(0)
    local ok, identifier = pcall(ESX.GetIdentifier, src)
    identifier = ok and identifier or nil
    local ids = Admin.ConnectionIds(src)
    local found, ban = false, nil
    -- Admins nunca ficam presos por um identificador partilhado (ex.: o mesmo IP de casa de quem baniram).
    local isAdmin = select(2, pcall(Admin.Is, src)) == true
    if not isAdmin then found, ban = pcall(findBan, identifier, ids) end
    if found and ban then
        pcall(linkToBan, ban.id, ids)
        if identifier and identifier ~= ban.identifier then
            print(('^3[pvp] evasão de ban: a conta %s tentou entrar com identificadores do ban #%d^7'):format(identifier, ban.id))
        end
        deferrals.done(banText(ban))
        return
    end
    deferrals.done()
    pcall(remember, identifier, ids)
end)

-- Restart do resource: quem já está ligado também fica registado.
AddEventHandler('onResourceStart', function(resource)
    if resource ~= GetCurrentResourceName() then return end
    CreateThread(function()
        while not PVP.dbReady do Wait(100) end
        for _, xPlayer in pairs(ESX.GetExtendedPlayers()) do
            pcall(remember, xPlayer.identifier, Admin.ConnectionIds(xPlayer.source))
        end
    end)
end)
--- Texto da pesquisa → (texto limpo, padrão LIKE com % e _ escapados).
function Admin.Search(q)
    q = Reports.Clean(q, 40)
    return q, '%' .. q:gsub('[%%_\\]', '\\%0') .. '%'
end

local function num(v) return v and math.floor(tonumber(v)) or nil end

local function name(nickname, pid) return pid and (nickname or ('Jogador #' .. pid)) or nil end

local function bans(q)
    local text, like = Admin.Search(q)
    local list = {}
    for _, r in ipairs(MySQL.query.await(([[
        SELECT b.id, o.pid, o.nickname, b.reason,
               UNIX_TIMESTAMP(b.created_at) AS created, UNIX_TIMESTAMP(b.expires_at) AS expires,
               UNIX_TIMESTAMP(b.unbanned_at) AS unbannedAt, TIMESTAMPDIFF(SECOND, NOW(), b.expires_at) AS remaining,
               (%s) AS active,
               a.pid AS byPid, a.nickname AS byNick, u.pid AS unPid, u.nickname AS unNick,
               (SELECT COUNT(*) FROM pvp_ban_ids i WHERE i.ban_id = b.id) AS idCount,
               (SELECT COUNT(DISTINCT x.identifier) FROM pvp_ban_ids i JOIN pvp_player_ids x ON x.value = i.value
                 WHERE i.ban_id = b.id AND x.identifier <> b.identifier) AS alts
        FROM pvp_bans b
        JOIN pvp_players o ON o.identifier = b.identifier
        LEFT JOIN pvp_players a ON a.identifier = b.banned_by
        LEFT JOIN pvp_players u ON u.identifier = b.unbanned_by
        WHERE ? = '' OR o.nickname LIKE ? OR CAST(o.pid AS CHAR) = ? OR b.reason LIKE ? OR a.nickname LIKE ? OR CAST(a.pid AS CHAR) = ?
              OR CAST(b.id AS CHAR) = ?
        ORDER BY active DESC, b.created_at DESC LIMIT 100]]):format(ACTIVE_B),
        { text, like, text, like, like, text, (text:gsub('^#', '')) }) or {}) do
        list[#list + 1] = {
            id = r.id, pid = r.pid, name = name(r.nickname, r.pid), reason = r.reason,
            created = num(r.created), expires = num(r.expires), remaining = num(r.remaining),
            status = r.unbannedAt and 'revoked' or ((r.active == 1 or r.active == true) and 'active' or 'expired'),
            by = name(r.byNick, r.byPid) or 'Consola', unbannedAt = num(r.unbannedAt), unbannedBy = name(r.unNick, r.unPid),
            idCount = num(r.idCount) or 0, alts = num(r.alts) or 0,
        }
    end
    return list
end

local function reports(q)
    local text, like = Admin.Search(q)
    local list = {}
    for _, r in ipairs(MySQL.query.await(([[
        SELECT r.id, r.kind, r.reason, r.details, r.match_info, r.status,
               UNIX_TIMESTAMP(r.created_at) AS created, UNIX_TIMESTAMP(r.handled_at) AS handledAt,
               t.pid AS tPid, t.nickname AS tNick, rp.pid AS rPid, rp.nickname AS rNick, h.pid AS hPid, h.nickname AS hNick,
               EXISTS(SELECT 1 FROM pvp_bans b WHERE b.identifier = r.target AND %s) AS banned
        FROM pvp_reports r
        JOIN pvp_players t ON t.identifier = r.target
        LEFT JOIN pvp_players rp ON rp.identifier = r.reporter
        LEFT JOIN pvp_players h ON h.identifier = r.handled_by
        WHERE ? = '' OR t.nickname LIKE ? OR CAST(t.pid AS CHAR) = ? OR rp.nickname LIKE ? OR CAST(rp.pid AS CHAR) = ?
              OR r.reason LIKE ? OR r.details LIKE ?
        ORDER BY r.status = 'open' DESC, r.created_at DESC LIMIT 100]]):format(ACTIVE_B),
        { text, like, text, like, text, like, like }) or {}) do
        list[#list + 1] = {
            id = r.id, kind = r.kind, reason = r.reason, details = r.details, match = r.match_info, status = r.status,
            created = num(r.created), handledAt = num(r.handledAt), banned = r.banned == 1 or r.banned == true,
            target = { pid = r.tPid, name = name(r.tNick, r.tPid) },
            reporter = r.rPid and { pid = r.rPid, name = name(r.rNick, r.rPid) } or nil,
            handledBy = name(r.hNick, r.hPid),
        }
    end
    return list
end

-- data = { bans = texto, reports = texto } (pesquisa feita na base de dados; jogadores e partidas filtram na NUI)
lib.callback.register('pvp:admin:get', function(src, data)
    local _, err = guard(src, 'get')
    if err then return err end
    data = type(data) == 'table' and data or {}

    local players = {}
    for id, p in pairs(PVP.Players) do
        players[#players + 1] = { id = id, pid = p.pid, name = p.name, status = p.status, match = Game.MatchOf(id), admin = Admin.Is(id) }
    end
    table.sort(players, function(a, b) return a.pid < b.pid end)

    return {
        ok = true, players = players, matches = Game.List(), bans = bans(data.bans), reports = reports(data.reports),
        openReports = MySQL.scalar.await("SELECT COUNT(*) FROM pvp_reports WHERE status = 'open'") or 0,
    }
end)

-- data = { pid, reason }
lib.callback.register('pvp:admin:kick', function(src, data)
    local p, err = guard(src, 'kick')
    if not p then return err end
    local target = PVP.SourceFromPid(type(data) == 'table' and math.tointeger(tonumber(data.pid)))
    if not target then return fail(T.AdminNotOnline) end
    if target == src or Admin.Is(target) then return fail(T.AdminCannotTarget) end
    local tname, reason = PVP.Players[target].name, Reports.Clean(data.reason, 120)
    print(('[pvp] admin %s expulsou %s: %s'):format(p.name, tname, reason))
    DropPlayer(tostring(target), T.KickMessage:format(reason ~= '' and reason or '-'))
    return { ok = true, message = T.AdminKicked:format(tname) }
end)

-- data = { pid, reason, hours } (hours: 0 = permanente, 1, 24, 168, 720)
-- Um ban novo substitui o ativo (fica no histórico como revogado) e resolve os reports abertos contra o jogador.
lib.callback.register('pvp:admin:ban', function(src, data)
    local p, err = guard(src, 'ban')
    if not p then return err end
    local reason, hours = Admin.ValidateBan(data)
    if not reason then return fail(hours) end
    local target = accountByPid(data)
    if not target then return fail(T.PlayerNotFound) end
    local online = PVP.SourceFromPid(target.pid)
    if target.identifier == p.identifier or (online and Admin.Is(online)) then return fail(T.AdminCannotTarget) end

    -- O ban leva todos os identificadores e tokens que a conta já usou (e os da ligação atual, se estiver online).
    if online then remember(target.identifier, Admin.ConnectionIds(online)) end
    local saved = MySQL.transaction.await({
        { query = ('UPDATE pvp_bans SET unbanned_at = NOW(), unbanned_by = ? WHERE identifier = ? AND %s'):format(ACTIVE),
          values = { p.identifier, target.identifier } },
        { query = 'INSERT INTO pvp_bans (identifier, reason, banned_by, expires_at) VALUES (?, ?, ?, IF(? = 0, NULL, NOW() + INTERVAL ? HOUR))',
          values = { target.identifier, reason, p.identifier, hours, hours } },
        { query = 'INSERT IGNORE INTO pvp_ban_ids (ban_id, value) SELECT LAST_INSERT_ID(), value FROM pvp_player_ids WHERE identifier = ?',
          values = { target.identifier } },
        { query = "UPDATE pvp_reports SET status = 'closed', handled_by = ?, handled_at = NOW() WHERE target = ? AND status = 'open'",
          values = { p.identifier, target.identifier } },
    })
    if not saved then return fail(T.ServerError) end
    local ban = MySQL.single.await(('SELECT id, identifier, reason, UNIX_TIMESTAMP(expires_at) AS expires FROM pvp_bans WHERE identifier = ? AND %s ORDER BY id DESC LIMIT 1')
        :format(ACTIVE), { target.identifier })
    if not ban then return fail(T.ServerError) end
    print(('[pvp] admin %s baniu %s (ban #%d, %s h): %s'):format(p.name, target.name, ban.id, hours == 0 and 'perm' or hours, reason))

    -- Expulsa o jogador e qualquer outra conta ligada que partilhe um identificador/HWID com o ban (contas alternativas).
    local banned = {}
    for _, v in ipairs(MySQL.query.await('SELECT value FROM pvp_ban_ids WHERE ban_id = ?', { ban.id }) or {}) do banned[v.value] = true end
    for other, op in pairs(PVP.Players) do
        local hit = op.identifier == target.identifier
        if not hit and not Admin.Is(other) then
            for _, v in ipairs(Admin.ConnectionIds(other)) do
                if banned[v] then hit = true break end
            end
        end
        if hit then
            if op.identifier ~= target.identifier then
                print(('^3[pvp] ban #%d: conta alternativa %s expulsa (identificador partilhado)^7'):format(ban.id, op.name))
                linkToBan(ban.id, Admin.ConnectionIds(other))
            end
            DropPlayer(tostring(other), banText(ban))
        end
    end
    return { ok = true, message = T.AdminBanned:format(target.name, ban.id) }
end)
-- data = { pid }. O ban fica no histórico, marcado como revogado por este admin.
lib.callback.register('pvp:admin:unban', function(src, data)
    local p, err = guard(src, 'unban')
    if not p then return err end
    local target = accountByPid(data)
    if not target then return fail(T.PlayerNotFound) end
    local changed = MySQL.update.await(('UPDATE pvp_bans SET unbanned_at = NOW(), unbanned_by = ? WHERE identifier = ? AND %s'):format(ACTIVE),
        { p.identifier, target.identifier })
    if changed == 0 then return fail(T.AdminNotBanned) end
    print(('[pvp] admin %s desbaniu %s'):format(p.name, target.name))
    return { ok = true, message = T.AdminUnbanned:format(target.name) }
end)

-- data = { id } (report aberto)
lib.callback.register('pvp:admin:closeReport', function(src, data)
    local p, err = guard(src, 'closeReport')
    if not p then return err end
    local id = type(data) == 'table' and math.tointeger(tonumber(data.id))
    if not id or MySQL.update.await("UPDATE pvp_reports SET status = 'closed', handled_by = ?, handled_at = NOW() WHERE id = ? AND status = 'open'",
        { p.identifier, id }) == 0 then return fail(T.ReportNotFound) end
    return { ok = true, message = T.AdminReportClosed }
end)
lib.callback.register('pvp:admin:endMatch', function(src, data)
    local p, err = guard(src, 'endMatch')
    if not p then return err end
    local id = type(data) == 'table' and math.tointeger(tonumber(data.id))
    if not id or not Game.Cancel(id) then return fail(T.MatchNotFound) end
    print(('[pvp] admin %s terminou a partida %d'):format(p.name, id))
    return { ok = true, message = T.AdminMatchEnded }
end)

lib.callback.register('pvp:admin:spectate', function(src, data)
    local p, err = guard(src, 'spectate')
    if not p then return err end
    local message = Game.Spectate(src, type(data) == 'table' and math.tointeger(tonumber(data.id)))
    if message then return fail(message) end
    return { ok = true }
end)

lib.callback.register('pvp:admin:stopSpectate', function(src)
    if not PVP.Players[src] then return fail(T.NotLoaded) end
    Game.StopSpectate(src) -- sem verificar admin: só sai de um modo em que só um admin pode ter entrado
    return { ok = true }
end)

-- Sair do lobby para andar livre (no próprio bucket, sozinho). Só disponível, nunca na fila ou em partida.
lib.callback.register('pvp:admin:leaveLobby', function(src)
    local p, err = guard(src, 'leaveLobby')
    if not p then return err end
    if p.status ~= PVP.Status.Available then return fail(T.AdminBusy) end
    return { ok = true }
end)

-- Autoverificação
do
    local r, h = Admin.ValidateBan({ reason = '  batota\n', hours = 24 })
    assert(r == 'batota' and h == 24)
    assert(Admin.ValidateBan({ reason = 'x', hours = 5 }) == nil and Admin.ValidateBan({ hours = '0' }) == 'Sem motivo')
    assert(Admin.ValidateBan('x') == nil)
    assert(Admin.BanMessage(7, 'batota'):find('#7', 1, true) and Admin.BanMessage(7, 'x'):find(T.BanPermanent, 1, true))
    local q, like = Admin.Search(' 50%_a ')
    assert(q == '50%_a' and like == '%50\\%\\_a%')
end
