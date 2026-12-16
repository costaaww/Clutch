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
    if type(data) ~= 'table' then return nil, T.ItemNotFound end
    local hours = math.tointeger(tonumber(data.hours))
    if not hours or not BAN_HOURS[hours] then return nil, T.ItemNotFound end
    local reason = Reports.Clean(data.reason, 120)
    if reason == '' then reason = 'Sem motivo' end
    return reason, hours
end

function Admin.BanMessage(reason, expires)
    return T.BanMessage:format(reason, expires and T.BanUntil:format(os.date('%d/%m/%Y %H:%M', expires)) or T.BanPermanent)
end

local function activeBan(identifier)
    return MySQL.single.await([[SELECT reason, UNIX_TIMESTAMP(expires_at) AS expires FROM pvp_bans
        WHERE identifier = ? AND (expires_at IS NULL OR expires_at > NOW())]], { identifier })
end

-- Quem está banido não chega a entrar (o identifier é o mesmo que o ESX usa: a license sem prefixo).
AddEventHandler('playerConnecting', function(_, _, deferrals)
    local src = source
    deferrals.defer()
    Wait(0)
    local ok, identifier = pcall(ESX.GetIdentifier, src)
    local found, ban = false, nil
    if ok and identifier then found, ban = pcall(activeBan, identifier) end
    if found and ban then
        deferrals.done(Admin.BanMessage(ban.reason, ban.expires and math.floor(tonumber(ban.expires))))
    else
        deferrals.done()
    end
end)

lib.callback.register('pvp:admin:get', function(src)
    local _, err = guard(src, 'get')
    if err then return err end

    local players = {}
    for id, p in pairs(PVP.Players) do
        players[#players + 1] = { id = id, pid = p.pid, name = p.name, status = p.status, match = Game.MatchOf(id), admin = Admin.Is(id) }
    end
    table.sort(players, function(a, b) return a.pid < b.pid end)

    local now, bans = os.time(), {}
    for _, row in ipairs(MySQL.query.await([[
        SELECT o.pid, COALESCE(o.nickname, CONCAT('Jogador #', o.pid)) AS name, b.reason,
               UNIX_TIMESTAMP(b.expires_at) AS expires, UNIX_TIMESTAMP(b.created_at) AS created,
               COALESCE(a.nickname, CONCAT('Jogador #', a.pid)) AS byName
        FROM pvp_bans b
        JOIN pvp_players o ON o.identifier = b.identifier
        LEFT JOIN pvp_players a ON a.identifier = b.banned_by
        WHERE b.expires_at IS NULL OR b.expires_at > NOW()
        ORDER BY b.created_at DESC LIMIT 100]]) or {}) do
        bans[#bans + 1] = { pid = row.pid, name = row.name, reason = row.reason, by = row.byName,
            agoSeconds = now - math.floor(tonumber(row.created) or now),
            expiresIn = row.expires and (math.floor(tonumber(row.expires)) - now) or nil }
    end

    return { ok = true, players = players, matches = Game.List(), bans = bans }
end)

-- data = { pid, reason }
lib.callback.register('pvp:admin:kick', function(src, data)
    local p, err = guard(src, 'kick')
    if not p then return err end
    local target = PVP.SourceFromPid(type(data) == 'table' and math.tointeger(tonumber(data.pid)))
    if not target then return fail(T.AdminNotOnline) end
    if target == src or Admin.Is(target) then return fail(T.AdminCannotTarget) end
    local name, reason = PVP.Players[target].name, Reports.Clean(data.reason, 120)
    print(('[pvp] admin %s expulsou %s: %s'):format(p.name, name, reason))
    DropPlayer(tostring(target), T.KickMessage:format(reason ~= '' and reason or '-'))
    return { ok = true, message = T.AdminKicked:format(name) }
end)

-- data = { pid, reason, hours } (hours: 0 = permanente, 1, 24, 168, 720)
lib.callback.register('pvp:admin:ban', function(src, data)
    local p, err = guard(src, 'ban')
    if not p then return err end
    local reason, hours = Admin.ValidateBan(data)
    if not reason then return fail(hours) end
    local target = accountByPid(data)
    if not target then return fail(T.PlayerNotFound) end
    local online = PVP.SourceFromPid(target.pid)
    if target.identifier == p.identifier or (online and Admin.Is(online)) then return fail(T.AdminCannotTarget) end

    MySQL.insert.await([[INSERT INTO pvp_bans (identifier, reason, banned_by, expires_at)
        VALUES (?, ?, ?, IF(? = 0, NULL, NOW() + INTERVAL ? HOUR))
        ON DUPLICATE KEY UPDATE reason = VALUES(reason), banned_by = VALUES(banned_by), expires_at = VALUES(expires_at), created_at = NOW()]],
        { target.identifier, reason, p.identifier, hours, hours })
    print(('[pvp] admin %s baniu %s (%s h): %s'):format(p.name, target.name, hours == 0 and 'perm' or hours, reason))
    if online then DropPlayer(tostring(online), Admin.BanMessage(reason, hours > 0 and os.time() + hours * 3600 or nil)) end
    return { ok = true, message = T.AdminBanned:format(target.name) }
end)

-- data = { pid }
lib.callback.register('pvp:admin:unban', function(src, data)
    local p, err = guard(src, 'unban')
    if not p then return err end
    local target = accountByPid(data)
    if not target then return fail(T.PlayerNotFound) end
    if MySQL.update.await('DELETE FROM pvp_bans WHERE identifier = ?', { target.identifier }) == 0 then return fail(T.AdminNotBanned) end
    print(('[pvp] admin %s desbaniu %s'):format(p.name, target.name))
    return { ok = true, message = T.AdminUnbanned:format(target.name) }
end)

-- data = { id } (id da partida a decorrer)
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
end
