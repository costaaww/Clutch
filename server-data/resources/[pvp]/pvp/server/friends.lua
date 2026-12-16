-- Lista de amigos: pedido por ID permanente, aceitar/recusar, remover. Uma linha por pedido em pvp_friends
-- (identifier = quem pediu). O client só vê pid, nome e estado, nunca o identifier.
local T = Config.Text
Friends = {}

--- true se um dos dois bloqueou o outro (pedidos de amizade e convites de grupo ficam impedidos).
function Friends.IsBlocked(a, b)
    return (MySQL.scalar.await('SELECT 1 FROM pvp_blocks WHERE (identifier = ? AND blocked_identifier = ?) OR (identifier = ? AND blocked_identifier = ?) LIMIT 1',
        { a, b, b, a })) ~= nil
end

local function fail(message) return { ok = false, error = message } end

local function sourceOf(identifier)
    for src, p in pairs(PVP.Players) do
        if p.identifier == identifier then return src end
    end
end

--- Avisa a NUI de um jogador ligado para reler a lista.
local function changed(identifier)
    local src = sourceOf(identifier)
    if src then TriggerClientEvent('pvp:friends:changed', src) end
end

local function accountByPid(data)
    local pid = type(data) == 'table' and math.tointeger(tonumber(data.pid))
    return pid and MySQL.single.await("SELECT identifier, pid, COALESCE(nickname, CONCAT('Jogador #', pid)) AS name FROM pvp_players WHERE pid = ?", { pid })
end

local function guard(src, key)
    local p = PVP.Players[src]
    if not p then return nil, fail(T.NotLoaded) end
    -- A leitura da lista é pedida automaticamente a cada mudança (ver changed): limite curto para não perder atualizações.
    if not Utils.Throttle(src, 'friends:' .. key, key == 'get' and 150 or 500) then return nil, fail(T.TooFast) end
    return p
end

lib.callback.register('pvp:friends:get', function(src)
    local p, err = guard(src, 'get')
    if not p then return err end
    local friends, incoming, outgoing = {}, {}, {}
    for _, row in ipairs(MySQL.query.await([[
        SELECT f.identifier AS requester, f.status, o.identifier AS other, o.pid, o.avatar, COALESCE(o.nickname, CONCAT('Jogador #', o.pid)) AS name
        FROM pvp_friends f
        JOIN pvp_players o ON o.identifier = IF(f.identifier = ?, f.friend_identifier, f.identifier)
        WHERE f.identifier = ? OR f.friend_identifier = ?]], { p.identifier, p.identifier, p.identifier }) or {}) do
        local online = sourceOf(row.other)
        local entry = { pid = row.pid, name = row.name, avatar = row.avatar, online = online ~= nil, status = online and PVP.Players[online].status or nil }
        if row.status == 'accepted' then
            friends[#friends + 1] = entry
        elseif row.requester == p.identifier then
            outgoing[#outgoing + 1] = entry
        else
            incoming[#incoming + 1] = entry
        end
    end
    table.sort(friends, function(a, b)
        if a.online ~= b.online then return a.online end
        return a.name:lower() < b.name:lower()
    end)
    local blocked = MySQL.query.await([[
        SELECT o.pid, o.avatar, COALESCE(o.nickname, CONCAT('Jogador #', o.pid)) AS name
        FROM pvp_blocks b JOIN pvp_players o ON o.identifier = b.blocked_identifier
        WHERE b.identifier = ? ORDER BY b.created_at DESC]], { p.identifier }) or {}
    return { ok = true, friends = friends, incoming = incoming, outgoing = outgoing, blocked = blocked, max = Config.Friends.Max }
end)

-- data = { pid }. Se o outro já tinha pedido, fica logo aceite.
lib.callback.register('pvp:friends:add', function(src, data)
    local p, err = guard(src, 'add')
    if not p then return err end
    local other = accountByPid(data)
    if not other then return fail(T.PlayerNotFound) end
    if other.identifier == p.identifier then return fail(T.FriendSelf) end
    if Friends.IsBlocked(p.identifier, other.identifier) then return fail(T.PlayerBlocked) end

    local existing = MySQL.single.await('SELECT identifier, status FROM pvp_friends WHERE (identifier = ? AND friend_identifier = ?) OR (identifier = ? AND friend_identifier = ?)',
        { p.identifier, other.identifier, other.identifier, p.identifier })
    if existing and (existing.status == 'accepted' or existing.identifier == p.identifier) then return fail(T.FriendAlready) end

    if existing then -- pedido dele para mim: aceita
        MySQL.update.await("UPDATE pvp_friends SET status = 'accepted' WHERE identifier = ? AND friend_identifier = ?", { other.identifier, p.identifier })
        changed(other.identifier)
        return { ok = true, message = T.FriendAdded:format(other.name) }
    end

    local target = sourceOf(other.identifier)
    local settings = target and PVP.Players[target].settings or Settings.Sanitize(DB.GetSettings(other.identifier))
    if settings.friendRequests == false then return fail(T.FriendRequestsOff) end

    local count = MySQL.scalar.await('SELECT COUNT(*) FROM pvp_friends WHERE identifier = ? OR friend_identifier = ?', { p.identifier, p.identifier }) or 0
    if count >= Config.Friends.Max then return fail(T.FriendLimit) end
    MySQL.insert.await('INSERT IGNORE INTO pvp_friends (identifier, friend_identifier) VALUES (?, ?)', { p.identifier, other.identifier })
    target = sourceOf(other.identifier)
    if target then
        PVP.Notify(target, 'info', T.FriendRequestReceived:format(p.name))
        TriggerClientEvent('pvp:friends:changed', target)
    end
    return { ok = true, message = T.FriendRequestSent:format(other.name) }
end)

-- data = { pid, accept = true|false } para um pedido recebido.
lib.callback.register('pvp:friends:respond', function(src, data)
    local p, err = guard(src, 'respond')
    if not p then return err end
    local other = accountByPid(data)
    if not other then return fail(T.PlayerNotFound) end
    local query = data.accept == true and "UPDATE pvp_friends SET status = 'accepted' WHERE identifier = ? AND friend_identifier = ? AND status = 'pending'"
        or "DELETE FROM pvp_friends WHERE identifier = ? AND friend_identifier = ? AND status = 'pending'"
    if MySQL.update.await(query, { other.identifier, p.identifier }) ~= 1 then return fail(T.InviteExpired) end
    changed(other.identifier)
    return { ok = true, message = data.accept == true and T.FriendAdded:format(other.name) or nil }
end)

-- data = { pid }: remove amigo ou cancela um pedido (em qualquer direção).
lib.callback.register('pvp:friends:remove', function(src, data)
    local p, err = guard(src, 'remove')
    if not p then return err end
    local other = accountByPid(data)
    if not other then return fail(T.PlayerNotFound) end
    MySQL.update.await('DELETE FROM pvp_friends WHERE (identifier = ? AND friend_identifier = ?) OR (identifier = ? AND friend_identifier = ?)',
        { p.identifier, other.identifier, other.identifier, p.identifier })
    changed(other.identifier)
    return { ok = true, message = T.FriendRemoved:format(other.name) }
end)

-- data = { pid }: bloqueia (e desfaz amizade/pedidos entre os dois).
lib.callback.register('pvp:friends:block', function(src, data)
    local p, err = guard(src, 'block')
    if not p then return err end
    local other = accountByPid(data)
    if not other then return fail(T.PlayerNotFound) end
    if other.identifier == p.identifier then return fail(T.FriendSelf) end
    local ok = MySQL.transaction.await({
        { query = 'DELETE FROM pvp_friends WHERE (identifier = ? AND friend_identifier = ?) OR (identifier = ? AND friend_identifier = ?)',
          values = { p.identifier, other.identifier, other.identifier, p.identifier } },
        { query = 'INSERT IGNORE INTO pvp_blocks (identifier, blocked_identifier) VALUES (?, ?)', values = { p.identifier, other.identifier } },
    })
    if not ok then return fail(T.BlockFailed) end
    changed(other.identifier)
    return { ok = true, message = T.PlayerBlockedDone:format(other.name) }
end)

-- data = { pid }
lib.callback.register('pvp:friends:unblock', function(src, data)
    local p, err = guard(src, 'unblock')
    if not p then return err end
    local other = accountByPid(data)
    if not other then return fail(T.PlayerNotFound) end
    MySQL.update.await('DELETE FROM pvp_blocks WHERE identifier = ? AND blocked_identifier = ?', { p.identifier, other.identifier })
    return { ok = true, message = T.PlayerUnblocked:format(other.name) }
end)
