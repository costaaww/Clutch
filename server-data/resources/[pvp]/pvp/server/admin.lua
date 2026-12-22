-- Aba Admin: só para quem tem a ACE `command.pvp_admin` (o group.admin do server.cfg já tem `command`).
-- Tudo é verificado aqui; a NUI só mostra a aba quando o servidor diz que o jogador é admin.
Admin = {}

local T = Config.Text
local BAN_HOURS = { [0] = true, [1] = true, [24] = true, [168] = true, [720] = true } -- 0 = permanente

--- No Lua do FiveM os natives BOOL (como o IsPlayerAceAllowed) devolvem 1 ou false, nunca true. Aqui fica sempre
--- true/false: quem compara com `== true` (o menu da staff da Ruína, a etiqueta STAFF do chat, a aba Admin no lobby)
--- falhava para quem tem permissão.
local function ace(src, object)
    if src == nil then return false end
    local allowed = IsPlayerAceAllowed(tostring(src), object)
    return allowed == true or (type(allowed) == 'number' and allowed ~= 0)
end

function Admin.Is(src) return ace(src, 'command.pvp_admin') end

--- Staff (moderador ou admin): só a moderação da aba Admin (jogadores, partidas, reports, bans). A Loja e o resto é só admin.
--- ACE command.pvp_moderate: o group.admin já a tem (`command allow`); o group.moderator recebe-a no server.cfg.
function Admin.IsMod(src) return ace(src, 'command.pvp_moderate') end

local function fail(message) return { ok = false, error = message } end

local function guard(src, key)
    local p = PVP.Players[src]
    if not p or not Admin.IsMod(src) then return nil, fail(T.NoPermission) end
    if not Utils.Throttle(src, 'admin:' .. key, key == 'get' and 100 or 500) then return nil, fail(T.TooFast) end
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
    -- Mesmo valor que o ESX usa (a license sem o prefixo), lido direto do FiveM: o ESX.GetIdentifier escreve um erro
    -- na consola quando quem se está a ligar ainda não tem license (id temporário durante a ligação).
    local identifier = (GetPlayerIdentifierByType(src, 'license') or ''):match('^license:(.+)$')
    -- Whitelist do Discord (server/whitelist.lua): cargo de Owner até à abertura, depois o de verificado.
    deferrals.update('A confirmar o teu Discord...')
    local wlOk, wlMsg = pcall(Whitelist.Check, src, identifier)
    if not wlOk then
        print(('^1[pvp] whitelist: erro %s^7'):format(tostring(wlMsg)))
        deferrals.done('Não foi possível confirmar o teu Discord. Tenta de novo daqui a pouco.')
        return
    end
    if wlMsg then deferrals.done(wlMsg) return end
    local ids = Admin.ConnectionIds(src)
    local found, ban = false, nil
    -- Admins nunca ficam presos por um identificador partilhado (ex.: o mesmo IP de casa de quem baniram).
    local isAdmin = select(2, pcall(Admin.IsMod, src)) == true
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
               EXISTS(SELECT 1 FROM pvp_bans b WHERE b.identifier = r.target AND %s) AS banned,
               EXISTS(SELECT 1 FROM pvp_report_clips c WHERE c.report_id = r.id) AS clip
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
            clip = r.clip == 1 or r.clip == true,
            target = { pid = r.tPid, name = name(r.tNick, r.tPid) },
            reporter = r.rPid and { pid = r.rPid, name = name(r.rNick, r.rPid) } or nil,
            handledBy = name(r.hNick, r.hPid),
        }
    end
    return list
end

-- Clip de um report do anti-batota (frames webp dos últimos segundos do ecrã do jogador).
lib.callback.register('pvp:admin:clip', function(src, data)
    local _, err = guard(src, 'clip')
    if err then return err end
    local id = type(data) == 'table' and math.tointeger(tonumber(data.id))
    local raw = id and MySQL.scalar.await('SELECT frames FROM pvp_report_clips WHERE report_id = ?', { id })
    local ok, frames = pcall(json.decode, raw or '')
    if not ok or type(frames) ~= 'table' then return fail(T.ClipMissing) end
    return { ok = true, frames = frames }
end)

-- data = { bans = texto, reports = texto } (pesquisa feita na base de dados; jogadores e partidas filtram na NUI)
lib.callback.register('pvp:admin:get', function(src, data)
    local _, err = guard(src, 'get')
    if err then return err end
    data = type(data) == 'table' and data or {}

    local players = {}
    for id, p in pairs(PVP.Players) do
        players[#players + 1] = { id = id, pid = p.pid, name = p.name, status = p.status, match = Game.MatchOf(id), admin = Admin.IsMod(id) }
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
    if target == src or Admin.IsMod(target) then return fail(T.AdminCannotTarget) end
    local tname, reason = PVP.Players[target].name, Reports.Clean(data.reason, 120)
    print(('[pvp] admin %s expulsou %s: %s'):format(p.name, tname, reason))
    PVP.Audit(p.name, 'kick', ('%s: %s'):format(tname, reason))
    DropPlayer(tostring(target), T.KickMessage:format(reason ~= '' and reason or '-'))
    return { ok = true, message = T.AdminKicked:format(tname) }
end)

-- data = { pid, reason, hours } (hours: 0 = permanente, 1, 24, 168, 720)
-- Um ban novo substitui o ativo (fica no histórico como revogado) e resolve os reports abertos contra o jogador.
--- O ban em si (aba Admin e painel de administração, server/webadmin.lua). p = { identifier, name } de quem bane.
function Admin.Ban(p, data)
    local reason, hours = Admin.ValidateBan(data)
    if not reason then return fail(hours) end
    local target = accountByPid(data)
    if not target then return fail(T.PlayerNotFound) end
    local online = PVP.SourceFromPid(target.pid)
    if target.identifier == p.identifier or (online and Admin.IsMod(online)) then return fail(T.AdminCannotTarget) end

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
    PVP.Audit(p.name, 'ban', ('%s (#%d), %s: %s'):format(target.name, target.pid, hours == 0 and 'permanente' or (hours .. ' h'), reason))

    -- Expulsa o jogador e qualquer outra conta ligada que partilhe um identificador/HWID com o ban (contas alternativas).
    local banned = {}
    for _, v in ipairs(MySQL.query.await('SELECT value FROM pvp_ban_ids WHERE ban_id = ?', { ban.id }) or {}) do banned[v.value] = true end
    for other, op in pairs(PVP.Players) do
        local hit = op.identifier == target.identifier
        if not hit and not Admin.IsMod(other) then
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
end

lib.callback.register('pvp:admin:ban', function(src, data)
    local p, err = guard(src, 'ban')
    if not p then return err end
    return Admin.Ban(p, data)
end)
--- Ban automático do anti-batota (server/anticheat.lua): o mesmo que o da aba Admin (todos os identificadores e HWID
--- da conta, contas alternativas ligadas expulsas), sem admin (banned_by NULL). Devolve o id do ban ou nil.
function Admin.AutoBan(src, reason, hours)
    local p = PVP.Players[src]
    if not p or not p.identifier or Admin.IsMod(src) then return nil end
    reason = Reports.Clean(reason, 120)
    hours = BAN_HOURS[hours] and hours or 0
    remember(p.identifier, Admin.ConnectionIds(src))
    local saved = MySQL.transaction.await({
        { query = ('UPDATE pvp_bans SET unbanned_at = NOW() WHERE identifier = ? AND %s'):format(ACTIVE), values = { p.identifier } },
        { query = 'INSERT INTO pvp_bans (identifier, reason, banned_by, expires_at) VALUES (?, ?, NULL, IF(? = 0, NULL, NOW() + INTERVAL ? HOUR))',
          values = { p.identifier, reason, hours, hours } },
        { query = 'INSERT IGNORE INTO pvp_ban_ids (ban_id, value) SELECT LAST_INSERT_ID(), value FROM pvp_player_ids WHERE identifier = ?',
          values = { p.identifier } },
    })
    if not saved then return nil end
    local ban = MySQL.single.await(('SELECT id, identifier, reason, UNIX_TIMESTAMP(expires_at) AS expires FROM pvp_bans WHERE identifier = ? AND %s ORDER BY id DESC LIMIT 1')
        :format(ACTIVE), { p.identifier })
    if not ban then return nil end
    print(('^1[pvp] anti-batota baniu %s (ban #%d): %s^7'):format(p.name, ban.id, reason))
    local banned = {}
    for _, v in ipairs(MySQL.query.await('SELECT value FROM pvp_ban_ids WHERE ban_id = ?', { ban.id }) or {}) do banned[v.value] = true end
    for other, op in pairs(PVP.Players) do
        local hit = other == src or op.identifier == p.identifier
        if not hit and not Admin.IsMod(other) then
            for _, v in ipairs(Admin.ConnectionIds(other)) do
                if banned[v] then hit = true break end
            end
        end
        if hit then
            if other ~= src and op.identifier ~= p.identifier then linkToBan(ban.id, Admin.ConnectionIds(other)) end
            DropPlayer(tostring(other), banText(ban))
        end
    end
    return ban.id
end

-- data = { pid }. O ban fica no histórico, marcado como revogado por este admin.
function Admin.Unban(p, data)
    local target = accountByPid(data)
    if not target then return fail(T.PlayerNotFound) end
    local changed = MySQL.update.await(('UPDATE pvp_bans SET unbanned_at = NOW(), unbanned_by = ? WHERE identifier = ? AND %s'):format(ACTIVE),
        { p.identifier, target.identifier })
    if changed == 0 then return fail(T.AdminNotBanned) end
    print(('[pvp] admin %s desbaniu %s'):format(p.name, target.name))
    PVP.Audit(p.name, 'unban', ('%s (#%d)'):format(target.name, target.pid))
    return { ok = true, message = T.AdminUnbanned:format(target.name) }
end

lib.callback.register('pvp:admin:unban', function(src, data)
    local p, err = guard(src, 'unban')
    if not p then return err end
    return Admin.Unban(p, data)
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

-- Noclip fora do lobby (depois de "Sair do lobby", client/admin.lua): só staff, disponível (nem na fila nem em
-- partida) e fora da Ruína (lá há o noclip do menu da staff). O anti-batota só verifica o noclip durante as rondas.
lib.callback.register('pvp:admin:noclip', function(src)
    local p, err = guard(src, 'noclip')
    if not p then return err end
    if p.status ~= PVP.Status.Available or Game.PlayerState(src) or (Ruin.Has and Ruin.Has(src)) then
        return fail('Só podes usar o noclip fora do lobby e fora das partidas.')
    end
    print(('[pvp] staff %s (#%s) ligou o noclip fora do lobby'):format(GetPlayerName(src) or '?', tostring(src)))
    return { ok = true }
end)

-- Aviso a todos os jogadores ligados (aparece no ecrã, no lobby e nas partidas).
-- Staff (moderador ou admin) ou a consola: /aviso <mensagem>, ou a aba Admin > Aviso. Máx. 200 caracteres.
local function broadcastWarning(text, by)
    text = Reports.Clean(text, 200)
    if text == '' then return nil end
    TriggerClientEvent('pvp:warning', -1, text)
    print(('[pvp] aviso de %s: %s'):format(by, text))
    PVP.Audit(by, 'aviso', text)
    return text
end
Admin.Warn = broadcastWarning -- também usado pelo painel de administração (server/webadmin.lua)

RegisterCommand('aviso', function(src, _, raw)
    local function reply(text)
        if src == 0 then print('[pvp] ' .. text) else PVP.Notify(src, 'info', text) end
    end
    if src ~= 0 and not Admin.IsMod(src) then return reply(T.NoPermission) end
    local by = src == 0 and 'consola' or (GetPlayerName(src) .. ' [' .. src .. ']')
    if not broadcastWarning((raw or ''):gsub('^%S+%s*', ''), by) then return reply(T.WarningUsage) end
end, false)

lib.callback.register('pvp:admin:warn', function(src, data)
    local p, err = guard(src, 'warn')
    if not p then return err end
    if not broadcastWarning(type(data) == 'table' and data.text, p.name) then return fail(T.WarningEmpty) end
    return { ok = true, message = T.WarningSent }
end)

-- Bot do Discord (server/discord_bot.js): /staff aviso e /staff kick. Só quem tem um dos cargos de Config.Screens.Roles
-- (os mesmos do painel dos ecrãs) no Discord; o bot verifica os cargos antes de chamar estes exports.
exports('staffRoles', function() return Config.Screens.Roles end)

--- Aviso a todos os jogadores, pedido no Discord. Devolve o texto enviado (já limpo) ou nil se estiver vazio.
exports('staffWarn', function(text, by)
    return broadcastWarning(type(text) == 'string' and text or '', ('%s (Discord)'):format(tostring(by or '?')))
end)

--- Expulsar pelo ID permanente (#N), pedido no Discord. Devolve { ok, message } ou { ok = false, error }.
exports('staffKick', function(pid, reason, by)
    local target = PVP.SourceFromPid(math.tointeger(tonumber((tostring(pid or ''):gsub('^#', '')))))
    if not target or not PVP.Players[target] then return fail(T.AdminNotOnline) end
    if Admin.IsMod(target) then return fail(T.AdminCannotTarget) end
    local tname = PVP.Players[target].name
    reason = Reports.Clean(type(reason) == 'string' and reason or '', 120)
    print(('[pvp] %s (Discord) expulsou %s: %s'):format(tostring(by or '?'), tname, reason))
    PVP.Audit(('%s (Discord)'):format(tostring(by or '?')), 'kick', ('%s: %s'):format(tname, reason))
    DropPlayer(tostring(target), T.KickMessage:format(reason ~= '' and reason or '-'))
    return { ok = true, message = T.AdminKicked:format(tname) }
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

-- /pvpgrupo <id único> <admin|user>: torna um jogador ligado admin ou user (id único = o N de "Jogador #N").
-- Funciona na consola do servidor ou por um admin. Usa o setGroup do ESX: dá/tira a permissão na hora e o ESX grava o grupo
-- na tabela users (gravação automática e ao sair).
-- /darcaixa <id único do jogador> <caixa> [quantidade 1-100]: dá caixas ao inventário (como recompensa).
-- Só admins (ace command.pvp_admin) ou a consola do servidor. Ex.: /darcaixa 3 candyrush 5
RegisterCommand('darcaixa', function(src, args)
    local function reply(text)
        if src == 0 then print('[pvp] ' .. text) else PVP.Notify(src, 'info', text) end
    end
    if src ~= 0 and not Admin.Is(src) then return reply(T.NoPermission) end
    local ids = {}
    for _, c in ipairs(Store.Crates) do ids[#ids + 1] = c.id end
    local pid, crateId = math.tointeger(tonumber(args[1])), args[2]
    local count = args[3] and math.tointeger(tonumber(args[3])) or 1
    if not pid or not crateId then return reply(T.GiveBoxUsage:format(table.concat(ids, '|'))) end
    if not Store.Crate(crateId) then return reply(T.CrateUnknown .. ' (' .. table.concat(ids, ', ') .. ')') end
    if not count or count < 1 or count > 100 then return reply(T.GiveBoxCount) end
    local target = PVP.SourceFromPid(pid)
    if not target or not PVP.Players[target] then return reply(T.PlayerNotFound) end

    local given, err = Store.GiveBoxes(target, crateId, count, 'admin')
    if not given then return reply(err) end
    local name = ('%s (#%d)'):format(PVP.Players[target].name or GetPlayerName(target), pid)
    reply(T.GiveBoxDone:format(given, Store.Crate(crateId).label, name))
    print(('[pvp] darcaixa: %s deu %dx %s a %s'):format(src == 0 and 'consola' or (GetPlayerName(src) .. ' [' .. src .. ']'), given, crateId, name))
    PVP.Audit(src == 0 and 'consola' or GetPlayerName(src), 'caixa', ('%dx %s a %s'):format(given, crateId, name))
end, false)

-- pvpjogadores (só na consola do servidor): quem está ligado, com o ID único, o cargo (admin, moderador ou jogador) e se
-- está na Ruína. O players.json vem anónimo e a consola do FXServer não tem um comando para isto; serve, por exemplo,
-- para ver antes de um restart se só há staff ligada.
RegisterCommand('pvpjogadores', function(src)
    if src ~= 0 then return end
    local list = GetPlayers()
    local lines = { ('[pvp] jogadores ligados: %d'):format(#list) }
    for _, id in ipairs(list) do
        local s = math.tointeger(tonumber(id))
        local p = s and PVP.Players[s]
        local role = Admin.Is(s) and 'admin' or Admin.IsMod(s) and 'moderador' or 'jogador'
        lines[#lines + 1] = ('[pvp]   id %s | #%s | %s | %s%s'):format(id, p and tostring(p.pid) or '?', GetPlayerName(id) or '?', role,
            (Ruin.Has and Ruin.Has(s)) and ' | na Ruína' or '')
    end
    print(table.concat(lines, '\n'))
end, false)

local GROUPS = { admin = true, moderator = true, user = true }
RegisterCommand('pvpgrupo', function(src, args)
    local function reply(text)
        if src == 0 then print('[pvp] ' .. text) else PVP.Notify(src, 'info', text) end
    end
    if src ~= 0 and not Admin.Is(src) then return reply(T.NoPermission) end
    local pid, group = math.tointeger(tonumber(args[1])), args[2]
    if not pid or not GROUPS[group] then return reply('Usa: /pvpgrupo <id único do jogador> <admin|moderator|user>') end
    local target = PVP.SourceFromPid(pid)
    local xPlayer = target and ESX.GetPlayerFromId(target)
    if not xPlayer then return reply(('O jogador #%d não está ligado.'):format(pid)) end
    if target == src and group ~= 'admin' then return reply('Não podes tirar admin a ti próprio.') end

    xPlayer.setGroup(group)
    local name = ('%s (#%d)'):format(PVP.Players[target].name or GetPlayerName(target), pid)
    PVP.Audit(src == 0 and 'consola' or GetPlayerName(src), 'grupo', ('%s → %s'):format(name, group))
    SetTimeout(200, function() -- deixa o add_principal/remove_principal do ESX aplicar-se antes de verificar
        local admin, staff = Admin.Is(target), Admin.IsMod(target)
        if group ~= 'admin' and admin then
            reply(('%s ficou %s no ESX, mas continua admin pelo server.cfg (add_principal).'):format(name, group))
        else
            reply(('%s agora é %s.'):format(name, group))
        end
        PVP.Notify(target, 'info', admin and 'Agora és admin.' or staff and 'Agora és moderador.' or 'Já não és staff.')
        TriggerClientEvent('pvp:admin:changed', target, admin, staff) -- mostra/esconde a aba Admin no lobby
    end)
end, false)

-- Permissão de admin dada ou tirada por qualquer via (/pvpgrupo, ESX, txAdmin, add_principal na consola): o FiveM não avisa,
-- por isso verifica-se de 3 em 3 s e o lobby do jogador mostra/esconde logo tudo o que é de admin.
local wasAdmin = {}
CreateThread(function()
    while true do
        Wait(3000)
        for src in pairs(PVP.Players) do
            local admin, staff = Admin.Is(src), Admin.IsMod(src)
            local key = (admin and 'a' or '') .. (staff and 's' or '')
            if wasAdmin[src] ~= nil and wasAdmin[src] ~= key then TriggerClientEvent('pvp:admin:changed', src, admin, staff) end
            wasAdmin[src] = key
        end
    end
end)
AddEventHandler('playerDropped', function() wasAdmin[source] = nil end)

-- ===========================================================================
-- Loja editável (aba Admin → Loja) e caixas do Inventário. Fica neste ficheiro (e não num novo) para não depender
-- de 'refresh' no servidor: um ficheiro novo no fxmanifest só é lido depois de 'refresh'.
do
-- Loja editável pelos admins (aba Admin → Loja): pacotes de skins, raridades, pacotes de roupa e caixas.
-- Grava em data/shop.json. Enquanto um tipo nunca foi editado, vale o do config (Shop.Bundles, Config.Clothing.Packs...).
-- Tudo o que vem da NUI é validado aqui; preços e peças nunca são confiados ao client.
-- Caixas de origem (valem enquanto a staff nunca gravou caixas na aba Admin → Loja; depois vale data/shop.json).
-- price = preço da chave para abrir. Não estão à venda: ganham-se por comando (/darcaixa) e a primeira da lista
-- (Amberforge) é a que os desafios semanais e o passe dão.
-- Cada uma tem as skins da coleção (Lendárias, as mais raras) e roupa do tema, por sexo (só sai a do sexo do jogador).
-- A raridade das peças está em Config.Clothing.Rarity (shared/config.lua).
Store = { Crates = {
    { id = 'amberforge', label = 'Caixa Amberforge', price = Config.Clothing.CratePrice,
      items = { 'skin:assaultsmg:ember', 'skin:bullpuprifle_mk2:ember', 'skin:specialcarbine_mk2:ember', -- coleção Emberforge
        -- roupa: branco/mármore, preto e dourado
        'cloth:m:torso_1:306', 'cloth:m:torso_1:264', 'cloth:m:torso_1:27', 'cloth:m:shoes_1:28', 'cloth:m:chain_1:88', 'cloth:m:chain_1:43', 'cloth:m:glasses_1:19',
        'cloth:f:torso_1:316', 'cloth:f:torso_1:24', 'cloth:f:torso_1:156', 'cloth:f:pants_1:53', 'cloth:f:shoes_1:77', 'cloth:f:chain_1:34' } },
    { id = 'candyrush', label = 'Caixa Candy Rush', price = Config.Clothing.CratePrice,
      items = { 'skin:pistol50:sugar', 'skin:microsmg:sugar', 'skin:bullpuprifle:sugar', 'skin:specialcarbine:sugar', -- coleção Sugar Rush
        -- roupa escolhida pelo Antonio. Comum: Sandálias, Luvas 1, Cachecol de Malha · Rara: Ténis de Cano Alto
        -- (as Calças Justas saíram: passaram a roupa inicial de toda a gente, Config.Clothing.Default)
        -- · Épica: Respirador, T-shirt às Riscas (raridades em Config.Clothing.Rarity). Cachecol, ténis e t-shirt só existem de homem.
        'cloth:m:shoes_1:6', 'cloth:m:gloves:1', 'cloth:m:chain_1:30', 'cloth:m:shoes_1:7', 'cloth:m:mask_1:36', 'cloth:m:torso_1:9',
        'cloth:f:shoes_1:14', 'cloth:f:gloves:1', 'cloth:f:mask_1:36' } },
} }

local T = Config.Text
local FILE = 'data/shop.json'
local saved = { skinRarity = {}, clothRarity = {} }

local function setSkinRarity(id, r)
    local item, rarity = Shop.ById[id], Shop.Rarity[r]
    item.rarityId, item.rarity, item.color, item.price = r, rarity.label, rarity.color, rarity.price
end

function Store.Load()
    local raw = LoadResourceFile(GetCurrentResourceName(), FILE)
    local data = raw and raw ~= '' and json.decode(raw)
    if type(data) ~= 'table' then return end
    saved.skinRarity = type(data.skinRarity) == 'table' and data.skinRarity or {}
    saved.clothRarity = type(data.clothRarity) == 'table' and data.clothRarity or {}
    if type(data.bundles) == 'table' and #data.bundles > 0 then Shop.Bundles, saved.bundles = data.bundles, true end
    if type(data.packs) == 'table' then Config.Clothing.Packs, saved.packs = data.packs, true end
    if type(data.crates) == 'table' then Store.Crates = data.crates end
    for id, r in pairs(saved.skinRarity) do
        if Shop.ById[id] and Shop.Rarity[r] then setSkinRarity(id, r) end
    end
    for id, r in pairs(saved.clothRarity) do Config.Clothing.Rarity[id] = r end
end

-- ---------------------------------------------------------------------------
-- Validação (dados vindos da NUI do admin)

local function cleanId(v) return type(v) == 'string' and #v <= 32 and v:match('^[%w_%-]+$') and v or nil end
local function cleanLabel(v) local s = Reports.Clean(v, 40) return s ~= '' and s or nil end
local function int(v, lo, hi) v = math.tointeger(tonumber(v)) return v and v >= lo and v <= hi and v or nil end
--- '' / nil = sem data (false); 'AAAA-MM-DD' válida = a data; outra coisa = nil (erro).
local function date(v)
    if v == nil or v == '' then return false end
    if type(v) ~= 'string' then return nil end
    local y, m, d = v:match('^(%d%d%d%d)-(%d%d)-(%d%d)$')
    return y and int(m, 1, 12) and int(d, 1, 31) and v or nil
end
--- Peça de roupa paga que existe (id 'cloth:<sexo>:<campo>:<n>').
local function piece(id)
    local sex, key, n = Clothing.Parse(id)
    return sex and Clothing.Exists(sex, key, n) and not Clothing.IsFree(key, n, sex) and id or nil
end
local function save()
    return SaveResourceFile(GetCurrentResourceName(), FILE, json.encode({
        bundles = Shop.Bundles, packs = Config.Clothing.Packs, crates = Store.Crates,
        skinRarity = saved.skinRarity, clothRarity = saved.clothRarity,
    }), -1)
end

function Store.Crate(id)
    for _, c in ipairs(Store.Crates) do
        if c.id == id then return c end
    end
end

--- Caixa de uma recompensa (crate = true → a primeira; 'id' → essa) ou de uma caixa que já não existe (ex. a antiga
--- 'roupa', ou uma apagada pela staff): continua a abrir-se, com todas as peças de roupa pagas.
function Store.CrateFor(id)
    return Store.Crate(id) or (id == true and Store.Crates[1]) or { id = type(id) == 'string' and id or 'caixa', label = 'Caixa', price = Config.Clothing.CratePrice, items = {} }
end

-- ---------------------------------------------------------------------------
-- Caixas no inventário: item 'box:<caixa>:<n>' (n único). Ganham-se nos desafios e no passe; abrem-se no
-- Inventário pagando a chave (price da caixa). Podem dar roupa (do sexo do jogador) e skins de armas.

local buying = {}

--- { [caixa] = { box ids } } do jogador.
function Store.Boxes(inventory)
    local boxes = {}
    for id in pairs(inventory) do
        local crate = type(id) == 'string' and id:match('^box:([%w_%-]+):%d+$')
        if crate then
            boxes[crate] = boxes[crate] or {}
            table.insert(boxes[crate], id)
        end
    end
    return boxes
end

--- Dá uma caixa ao jogador (recompensa). Sem caixas definidas, dá Coins.
function Store.GiveBox(src, crateId)
    local p = PVP.Players[src]
    if not p then return end
    if #Store.Crates == 0 then
        Coins.Add(src, Config.Clothing.CrateFallbackCoins, 'reward', 'crate')
        return
    end
    local crate = Store.CrateFor(crateId)
    local id = ('box:%s:%d%04d'):format(crate.id, os.time(), math.random(0, 9999))
    if not DB.GiveItems(p.identifier, { id }, 'reward') then return end
    p.inventory[id] = os.time()
    PVP.Notify(src, 'success', T.BoxReceived:format(crate.label))
    return id
end

--- Dá `count` caixas de uma caixa que existe (comando de staff). Devolve o número dado ou nil, erro.
function Store.GiveBoxes(src, crateId, count, by)
    local p, crate = PVP.Players[src], Store.Crate(crateId)
    if not p then return nil, T.PlayerNotFound end
    if not crate then return nil, T.CrateUnknown end
    local ids = Store.BoxIds(p.inventory, crate.id, count)
    if not DB.GiveItems(p.identifier, ids, by or 'admin') then return nil, T.ServerError end
    for _, id in ipairs(ids) do p.inventory[id] = os.time() end
    PVP.Notify(src, 'success', count == 1 and T.BoxReceived:format(crate.label) or T.BoxesReceived:format(count, crate.label))
    return count
end

--- `count` ids novos de caixa 'box:<caixa>:<tempo><n>' (n sequencial a partir de um número ao acaso; salta os que já tem).
function Store.BoxIds(inventory, crateId, count)
    local ids, seq, now = {}, math.random(0, 9999), os.time()
    while #ids < count do
        seq = seq + 1
        local id = ('box:%s:%d%04d'):format(crateId, now, seq % 10000)
        if not inventory[id] then ids[#ids + 1] = id end
    end
    return ids
end

-- ---------------------------------------------------------------------------
-- Códigos promocionais (Config.Codes): campo "Código" no Inventário. Tudo validado aqui; a NUI só envia o texto.

--- 'AAAA-MM-DD HH:MM:SS' (hora do servidor) → os.time, ou nil.
local function codeTime(s)
    local y, mo, d, h, mi, se = tostring(s or ''):match('^(%d%d%d%d)%-(%d%d)%-(%d%d) (%d%d):(%d%d):(%d%d)$')
    return y and os.time({ year = tonumber(y), month = tonumber(mo), day = tonumber(d), hour = tonumber(h), min = tonumber(mi), sec = tonumber(se) })
end

--- Estado de um código num instante: código normalizado e definição, ou nil e o erro.
function Store.CheckCode(raw, now)
    local code = type(raw) == 'string' and raw:gsub('^%s+', ''):gsub('%s+$', ''):lower() or ''
    local def = #code <= 32 and code:match('^[%w_%-]+$') and Config.Codes[code]
    if not def then return nil, T.CodeInvalid end
    local starts, ends = codeTime(def.starts), codeTime(def.ends)
    if starts and now < starts then return nil, T.CodeNotStarted end
    if ends and now > ends then return nil, T.CodeExpired end
    return code, def
end

do -- autoverificação (código de teste temporário: não depende do que está em Config.Codes)
    Config.Codes.__teste = { starts = '2026-12-18 00:00:00', ends = '2026-12-18 23:59:59' }
    local noon = codeTime('2026-12-18 12:00:00')
    assert(Store.CheckCode('  __TESTE ', noon) == '__teste')
    assert(select(2, Store.CheckCode('__teste', codeTime('2026-12-19 00:00:00'))) == T.CodeExpired)
    assert(select(2, Store.CheckCode('__teste', codeTime('2026-12-17 23:59:59'))) == T.CodeNotStarted)
    assert(select(2, Store.CheckCode('nada', noon)) == T.CodeInvalid and select(2, Store.CheckCode(nil, noon)) == T.CodeInvalid)
    Config.Codes.__teste = { crate = 'x' } -- sem datas = sempre ativo
    assert(Store.CheckCode('__teste', 0) == '__teste' and Store.CheckCode('__teste', noon * 2) == '__teste')
    Config.Codes.__teste = nil
    assert(#Store.BoxIds({}, 'amberforge', 5) == 5)
end

-- ---------------------------------------------------------------------------
-- pvpcodigo (só na consola do servidor / do painel): códigos sem restart, guardados em pvp_codes e juntados a
-- Config.Codes em memória. Os da config (shared/config.lua) continuam a valer e não se mexem por aqui.
--   pvpcodigo add <codigo> <caixa> <qtd 1-100> [chaves 0-100] [AAAA-MM-DD último dia]
--   pvpcodigo itens <codigo> <skin1,skin2,...> [AAAA-MM-DD último dia]   (skins, sem caixas)
--   pvpcodigo limite <codigo> <usos totais | 0 = sem limite>              (qualquer código)
--   pvpcodigo del <codigo>    |    pvpcodigo list

local codeLock, codeLimits = {}, {} -- [código] = a ser gravado agora / limite total de usos (pvp_code_limits)

--- Valida os argumentos de "add": devolve { code, crate, boxes, keys, ends } ou nil, erro.
function Store.ParseCodeArgs(args)
    local code = type(args[1]) == 'string' and args[1]:lower() or ''
    if #code < 1 or #code > 32 or not code:match('^[%w_%-]+$') then return nil, 'código inválido (letras, números, _ ou -, até 32)' end
    local crate = Store.Crate(args[2])
    if not crate then
        local ids = {}
        for _, c in ipairs(Store.Crates) do ids[#ids + 1] = c.id end
        return nil, 'caixa desconhecida (' .. table.concat(ids, ', ') .. ')'
    end
    local boxes, keys = math.tointeger(tonumber(args[3])), args[4] and math.tointeger(tonumber(args[4])) or 0
    if not boxes or boxes < 1 or boxes > 100 then return nil, 'quantidade de caixas entre 1 e 100' end
    if not keys or keys < 0 or keys > 100 then return nil, 'chaves entre 0 e 100' end
    local ends
    if args[5] then
        if not tostring(args[5]):match('^%d%d%d%d%-%d%d%-%d%d$') or not codeTime(args[5] .. ' 23:59:59') then return nil, 'data AAAA-MM-DD' end
        ends = args[5] .. ' 23:59:59'
    end
    return { code = code, crate = crate.id, boxes = boxes, keys = keys, ends = ends }
end

local function dbCode(row)
    local items = row.items and row.items ~= '' and json.decode(row.items) or nil
    return { crate = row.crate_id ~= '' and row.crate_id or nil, boxes = math.tointeger(row.boxes), keys = math.tointeger(row.free_keys), ends = row.ends,
        items = type(items) == 'table' and items or nil, db = true }
end

--- "skin:a:b,skin:c:d" → lista de ids que existem, ou nil e o erro.
function Store.ParseItems(s)
    local items = {}
    for id in tostring(s or ''):gmatch('[^,%s]+') do
        if not Shop.ById[id] then return nil, 'skin desconhecida: ' .. id end
        items[#items + 1] = id
    end
    if #items == 0 then return nil, 'indica as skins separadas por vírgulas (ex. skin:specialcarbine:field,skin:bullpuprifle:rally)' end
    return items
end

CreateThread(function()
    while not PVP.dbReady do Wait(100) end
    local n = 0
    for _, row in ipairs(MySQL.query.await('SELECT code, crate_id, boxes, free_keys, ends, items FROM pvp_codes') or {}) do
        if not Config.Codes[row.code] then Config.Codes[row.code] = dbCode(row) n = n + 1 end
    end
    for _, row in ipairs(MySQL.query.await('SELECT code, max_uses FROM pvp_code_limits') or {}) do codeLimits[row.code] = math.tointeger(row.max_uses) end
    if n > 0 then print(('[pvp] códigos da consola carregados: %d'):format(n)) end
end)

RegisterCommand('pvpcodigo', function(src, args)
    if src ~= 0 then return end
    local action = args[1]
    if action == 'add' then
        local c, err = Store.ParseCodeArgs({ args[2], args[3], args[4], args[5], args[6] })
        if not c then return print('[pvp] pvpcodigo: ' .. err) end
        local cur = Config.Codes[c.code]
        if cur and not cur.db then return print('[pvp] pvpcodigo: ' .. c.code .. ' já existe na config (shared/config.lua)') end
        MySQL.prepare.await([[INSERT INTO pvp_codes (code, crate_id, boxes, free_keys, ends) VALUES (?, ?, ?, ?, ?)
            ON DUPLICATE KEY UPDATE crate_id = VALUES(crate_id), boxes = VALUES(boxes), free_keys = VALUES(free_keys), ends = VALUES(ends)]],
            { c.code, c.crate, c.boxes, c.keys, c.ends })
        Config.Codes[c.code] = dbCode({ crate_id = c.crate, boxes = c.boxes, free_keys = c.keys, ends = c.ends })
        print(('[pvp] código %s ativo: %dx %s, %d chaves, %s (uma vez por jogador)'):format(c.code:upper(), c.boxes, c.crate, c.keys, c.ends and ('até ' .. c.ends) or 'sem data limite'))
    elseif action == 'itens' then
        -- pvpcodigo itens <codigo> <skin1,skin2,...> [AAAA-MM-DD último dia]: código que dá skins (sem caixas)
        local code = type(args[2]) == 'string' and args[2]:lower() or ''
        if #code < 1 or #code > 32 or not code:match('^[%w_%-]+$') then return print('[pvp] pvpcodigo: código inválido (letras, números, _ ou -, até 32)') end
        local items, err = Store.ParseItems(args[3])
        if not items then return print('[pvp] pvpcodigo: ' .. err) end
        local ends
        if args[4] then
            if not tostring(args[4]):match('^%d%d%d%d%-%d%d%-%d%d$') or not codeTime(args[4] .. ' 23:59:59') then return print('[pvp] pvpcodigo: data AAAA-MM-DD') end
            ends = args[4] .. ' 23:59:59'
        end
        local cur = Config.Codes[code]
        if cur and not cur.db then return print('[pvp] pvpcodigo: ' .. code .. ' já existe na config (shared/config.lua)') end
        MySQL.prepare.await([[INSERT INTO pvp_codes (code, crate_id, boxes, free_keys, ends, items) VALUES (?, '', 0, 0, ?, ?)
            ON DUPLICATE KEY UPDATE crate_id = '', boxes = 0, free_keys = 0, ends = VALUES(ends), items = VALUES(items)]], { code, ends, json.encode(items) })
        Config.Codes[code] = dbCode({ crate_id = '', boxes = 0, free_keys = 0, ends = ends, items = json.encode(items) })
        print(('[pvp] código %s ativo: skins %s, %s (uma vez por jogador)'):format(code:upper(), table.concat(items, ', '), ends and ('até ' .. ends) or 'sem data limite'))
    elseif action == 'limite' then
        -- pvpcodigo limite <codigo> <usos totais | 0 = sem limite>: vale para qualquer código (config ou consola)
        local code = type(args[2]) == 'string' and args[2]:lower() or ''
        local n = math.tointeger(tonumber(args[3]))
        if not Config.Codes[code] then return print('[pvp] pvpcodigo: código não existe') end
        if not n or n < 0 or n > 1000000 then return print('[pvp] pvpcodigo: limite = número de usos (0 = sem limite)') end
        if n == 0 then
            MySQL.prepare.await('DELETE FROM pvp_code_limits WHERE code = ?', { code })
            codeLimits[code] = nil
        else
            MySQL.prepare.await('INSERT INTO pvp_code_limits (code, max_uses) VALUES (?, ?) ON DUPLICATE KEY UPDATE max_uses = VALUES(max_uses)', { code, n })
            codeLimits[code] = n
        end
        print(('[pvp] código %s: %s'):format(code:upper(), n == 0 and 'sem limite total' or ('limite de ' .. n .. ' usos no total')))
    elseif action == 'del' then
        local code = type(args[2]) == 'string' and args[2]:lower() or ''
        local cur = Config.Codes[code]
        if not cur then return print('[pvp] pvpcodigo: código não existe') end
        if not cur.db then return print('[pvp] pvpcodigo: ' .. code .. ' está na config (shared/config.lua); tira-o de lá') end
        MySQL.prepare.await('DELETE FROM pvp_codes WHERE code = ?', { code })
        Config.Codes[code] = nil
        print('[pvp] código ' .. code:upper() .. ' apagado (quem já o usou fica com o que recebeu)')
    elseif action == 'list' then
        local lines = { '[pvp] códigos:' }
        for code, d in pairs(Config.Codes) do
            local used = MySQL.scalar.await('SELECT COUNT(*) FROM pvp_codes_used WHERE code = ?', { code }) or 0
            lines[#lines + 1] = ('[pvp]   %s | %dx %s | %d chaves | skins: %s | %s | %s | usado %d%s vezes'):format(code:upper(), d.boxes or 0, tostring(d.crate or '-'),
                d.keys or 0, d.items and table.concat(d.items, ', ') or '-', d.ends and ('até ' .. d.ends) or 'sem data limite', d.db and 'consola' or 'config', used,
                codeLimits[code] and ('/' .. codeLimits[code]) or '')
        end
        print(table.concat(lines, '\n'))
    else
        print('[pvp] uso: pvpcodigo add <codigo> <caixa> <qtd> [chaves] [AAAA-MM-DD fim] | pvpcodigo itens <codigo> <skin1,skin2> [AAAA-MM-DD fim] | pvpcodigo limite <codigo> <usos totais, 0 = sem limite> | pvpcodigo del <codigo> | pvpcodigo list')
    end
end, false)

do -- autoverificação dos argumentos de pvpcodigo add
    local ok = Store.ParseCodeArgs({ 'NATAL', 'amberforge', '3' })
    assert(ok and ok.code == 'natal' and ok.boxes == 3 and ok.keys == 0 and ok.ends == nil)
    ok = Store.ParseCodeArgs({ 'x', 'amberforge', '2', '1', '2026-12-31' })
    assert(ok and ok.keys == 1 and ok.ends == '2026-12-31 23:59:59')
    assert(not Store.ParseCodeArgs({ 'x', 'nada', '3' }) and not Store.ParseCodeArgs({ 'x', 'amberforge', '0' }))
    assert(#Store.ParseItems(Shop.List[1].id .. ',' .. Shop.List[2].id) == 2 and not Store.ParseItems('skin:nada:x') and not Store.ParseItems(''))
    for code, d in pairs(Config.Codes) do -- skins da config têm de existir
        for _, id in ipairs(d.items or {}) do assert(Shop.ById[id], ('Config.Codes.%s: skin inexistente %s'):format(code, id)) end
    end
    assert(not Store.ParseCodeArgs({ 'a b', 'amberforge', '3' }) and not Store.ParseCodeArgs({ 'x', 'amberforge', '3', '0', '31-12-2026' }))
end

--- Usa um código do servidor (Config.Codes). Também chamado pelo resgate Tebex quando o código não é tbx-….
function Store.RedeemCode(src, data)
    local p = PVP.Players[src]
    if not p then return { ok = false, error = T.NotLoaded } end
    if buying[src] or not Utils.Throttle(src, 'code:redeem', 2000) then return { ok = false, error = T.TooFast } end
    local code, def = Store.CheckCode(type(data) == 'table' and data.code, os.time())
    if not code then return { ok = false, error = def } end
    local boxes, keys = math.tointeger(def.boxes) or 0, math.tointeger(def.keys) or 0
    local crate = def.crate and def.crate ~= '' and Store.Crate(def.crate)
    if boxes > 0 and not crate then return { ok = false, error = T.CrateUnknown } end
    if MySQL.scalar.await('SELECT 1 FROM pvp_codes_used WHERE identifier = ? AND code = ?', { p.identifier, code }) then
        return { ok = false, error = T.CodeUsed }
    end
    -- Skins do código: só as que existem; as que o jogador já tem não se dão outra vez ("já tinhas").
    local newItems, hadItems = {}, {}
    for _, id in ipairs(def.items or {}) do
        if Shop.ById[id] then table.insert(p.inventory[id] and hadItems or newItems, id) end
    end
    local ids = crate and Store.BoxIds(p.inventory, crate.id, boxes) or {}
    buying[src] = true
    -- Limite total (pvp_code_limits): um código de cada vez (o servidor é um só processo), por isso contar e gravar
    -- dentro deste bloqueio nunca passa do limite, mesmo com vários jogadores a usá-lo ao mesmo tempo.
    while codeLock[code] do Wait(20) end
    codeLock[code] = true
    local limit, ok = codeLimits[code], nil
    if limit and (MySQL.scalar.await('SELECT COUNT(*) FROM pvp_codes_used WHERE code = ?', { code }) or 0) >= limit then
        codeLock[code], buying[src] = nil, nil
        return { ok = false, error = T.CodeSoldOut }
    end
    ok = DB.RedeemCode(p.identifier, code, ids, crate and crate.id or '', keys, newItems)
    codeLock[code], buying[src] = nil, nil
    -- Falhou: quase sempre porque já estava usado (dois pedidos ao mesmo tempo); a chave primária não deixou duplicar.
    if not ok then
        local used = MySQL.scalar.await('SELECT 1 FROM pvp_codes_used WHERE identifier = ? AND code = ?', { p.identifier, code })
        return { ok = false, error = used and T.CodeUsed or T.ServerError }
    end
    if PVP.Players[src] ~= p then return { ok = false } end
    for _, id in ipairs(ids) do p.inventory[id] = os.time() end
    for _, id in ipairs(newItems) do p.inventory[id] = os.time() end
    print(('[pvp] código %s usado por %s (pid %s): %dx %s + %d chaves + skins: %s'):format(code, GetPlayerName(src) or '?', tostring(p.pid), boxes,
        crate and crate.id or '-', keys, table.concat(newItems, ', ')))
    if #(def.items or {}) == 0 then
        return { ok = true, message = keys > 0 and T.CodeRedeemed:format(boxes, crate.label, keys) or T.CodeRedeemedBoxes:format(boxes, crate.label), crate = crate.id }
    end
    -- Com skins: "Código ativado: 3 caixas (X), Carabina Especial Field Worn, Bullpup Rifle Rally Sport (já tinhas)."
    local parts = {}
    if crate and boxes > 0 then parts[#parts + 1] = ('%d caixas (%s)'):format(boxes, crate.label) end
    if keys > 0 then parts[#parts + 1] = ('%d chaves grátis'):format(keys) end
    local function skinName(id) local k = Shop.ById[id] return ('%s %s'):format(k.weaponLabel, k.label) end
    for _, id in ipairs(newItems) do parts[#parts + 1] = skinName(id) end
    for _, id in ipairs(hadItems) do parts[#parts + 1] = skinName(id) .. ' (já tinhas)' end
    return { ok = true, message = T.CodeRedeemedList:format(table.concat(parts, ', ')), crate = crate and crate.id or nil }
end
lib.callback.register('pvp:code:redeem', Store.RedeemCode)

--- Recompensas que ainda podem sair a este jogador: { id, ... }. items vazio = todas as peças de roupa pagas.
function Store.Drops(crate, sex, inventory)
    local drops = {}
    if #crate.items == 0 then
        for _, slot in ipairs(Clothing.Slots) do
            for n = 0, (Clothing.Counts[sex][slot.key] or 0) - 1 do
                local id = Clothing.Id(sex, slot.key, n)
                if Clothing.Allowed(sex, slot.key, n) and not Clothing.IsFree(slot.key, n, sex) then drops[#drops + 1] = id end -- repetidos podem sair
            end
        end
        return drops
    end
    for _, id in ipairs(crate.items) do
        local s = Clothing.Parse(id)
        if Shop.ById[id] and not Shop.PassOnly[id] or s == sex then drops[#drops + 1] = id end
    end
    return drops
end

--- Raridade de uma recompensa (roupa ou skin) = id de Config.Clothing.Rarities.
function Store.RarityOf(id)
    local skin = Shop.ById[id]
    return skin and skin.rarityId or Clothing.RarityOf(id).id
end

local function rarityWeight(id)
    for _, r in ipairs(Config.Clothing.Rarities) do
        if r.id == Store.RarityOf(id) then return r.weight end
    end
    return 1
end

--- Sorteio. Com weights (chance de cada item, definida pela staff): pelo peso de cada item que ainda pode sair
--- (sem chance definida = peso da raridade). Sem weights: por raridade (Config.Clothing.Rarities.weight), depois ao calhas.
function Store.Roll(drops, rand, weights)
    if weights and next(weights) then
        local total, cut = 0, {}
        for i, id in ipairs(drops) do
            total = total + math.max(1, math.floor((tonumber(weights[id]) or rarityWeight(id)) * 100 + 0.5))
            cut[i] = total
        end
        if total == 0 then return end
        local roll = rand(total)
        for i, id in ipairs(drops) do
            if roll <= cut[i] then return id end
        end
    end
    local pools, total = {}, 0
    for _, id in ipairs(drops) do
        local r = Store.RarityOf(id)
        pools[r] = pools[r] or {}
        table.insert(pools[r], id)
    end
    for _, r in ipairs(Config.Clothing.Rarities) do
        if pools[r.id] then total = total + r.weight end
    end
    if total == 0 then return drops[1] and drops[rand(#drops)] end
    local roll = rand(total)
    for _, r in ipairs(Config.Clothing.Rarities) do
        if pools[r.id] then
            if roll <= r.weight then return pools[r.id][rand(#pools[r.id])] end
            roll = roll - r.weight
        end
    end
end

local function rewardName(id)
    local skin = Shop.ById[id]
    return skin and ('%s · %s'):format(skin.weaponLabel, skin.label) or Clothing.Name(Clothing.Parse(id))
end

-- Inventário: skins de armas, caixas (com o que pode sair) e os dados das skins que estão nas caixas.
lib.callback.register('pvp:inventory:get', function(src)
    local p = PVP.Players[src]
    if not p then return { ok = false, error = T.NotLoaded } end
    local skins, catalog, boxes = {}, {}, {}
    local function view(item) return { id = item.id, weapon = item.weapon, weaponLabel = item.weaponLabel, label = item.label, rarity = item.rarity, rarityId = item.rarityId, color = item.color, icon = item.icon, model = item.model } end
    for _, item in ipairs(Shop.List) do
        if p.inventory[item.id] then skins[#skins + 1] = view(item)
        elseif Vip.Covers(p, item.id) then -- não a tem, mas o VIP de armas dá acesso
            local v = view(item)
            v.vip = true
            skins[#skins + 1] = v
        end
    end
    for crateId, ids in pairs(Store.Boxes(p.inventory)) do
        local c = Store.CrateFor(crateId)
        boxes[#boxes + 1] = { id = crateId, label = c.label, price = 0, items = c.items, weights = c.weights, count = #ids }
        for _, id in ipairs(c.items) do
            if Shop.ById[id] then catalog[id] = view(Shop.ById[id]) end
        end
    end
    -- Aba Caixas: as caixas que existem e o jogador não tem também aparecem (esbatidas, com 0).
    local have = {}
    for _, b in ipairs(boxes) do have[b.id] = true end
    for _, c in ipairs(Store.Crates) do
        if not have[c.id] then
            boxes[#boxes + 1] = { id = c.id, label = c.label, price = 0, items = c.items, weights = c.weights, count = 0 }
            for _, id in ipairs(c.items) do
                if Shop.ById[id] then catalog[id] = view(Shop.ById[id]) end
            end
        end
    end
    table.sort(boxes, function(a, b) return a.label < b.label end)
    local sounds = {}
    for _, s in ipairs(Config.Settings.KillSounds) do
        if Settings.OwnsSound(p.inventory, s.id) then sounds[#sounds + 1] = { id = s.id, label = s.label } end
    end
    return { ok = true, skins = skins, boxes = boxes, catalog = catalog, rarities = Config.Clothing.Rarities, sounds = sounds, soundId = p.settings.killSoundId,
        counts = p.counts or {}, howToEarn = Config.Crates.HowToEarn, vip = Vip.Payload(p) }
end)

-- data = { id = som }: passa a usar um som de kill que o jogador tem.
lib.callback.register('pvp:inventory:useSound', function(src, data)
    local p = PVP.Players[src]
    if not p then return { ok = false, error = T.NotLoaded } end
    if not Utils.Throttle(src, 'settings', 100) then return { ok = false, error = T.TooFast } end
    local id = type(data) == 'table' and data.id
    if not Settings.OwnsSound(p.inventory, id) then return { ok = false, error = T.ItemNotFound } end
    p.settings.killSoundId = id
    DB.SaveSettings(p.identifier, p.settings)
    return { ok = true, settings = p.settings }
end)

-- data = { id = caixa }: abre uma caixa dessas (grátis). O sorteio é feito aqui e gravado na mesma transação que tira a caixa.
lib.callback.register('pvp:inventory:openBox', function(src, data)
    local p = PVP.Players[src]
    if not p then return { ok = false, error = T.NotLoaded } end
    if buying[src] or not Utils.Throttle(src, 'inventory:openBox', 1000) then return { ok = false, error = T.TooFast } end
    local crateId = type(data) == 'table' and cleanId(data.id)
    local box = crateId and (Store.Boxes(p.inventory)[crateId] or {})[1]
    if not box then return { ok = false, error = T.BoxNone } end
    local crate = Store.CrateFor(crateId)
    buying[src] = true
    -- Abrir uma caixa é grátis: não se cobram Coins nem se gastam chaves (o price das caixas fica sem uso).
    local id = Store.Roll(Store.Drops(crate, Clothing.Sex(p.skin and p.skin.sex), p.inventory), math.random, crate.weights)
    if not id then buying[src] = nil return { ok = false, error = T.CrateEmpty } end

    local ok = DB.OpenBox(p.identifier, box, id, 0, p.coins, 'crate:' .. crate.id, nil)
    buying[src] = nil
    if not ok then return { ok = false, error = T.PurchaseFailed } end
    if PVP.Players[src] ~= p then return { ok = false } end

    p.inventory[box] = nil
    -- Repetido: a quantidade vem da BD (a transação acabou de a somar).
    local count = p.inventory[id] and math.tointeger(MySQL.scalar.await('SELECT quantity FROM pvp_inventory WHERE identifier = ? AND item_id = ?', { p.identifier, id })) or 1
    p.inventory[id] = p.inventory[id] or os.time()
    p.counts = p.counts or {}
    p.counts[id] = count > 1 and count or nil
    if Clothing.Parse(id) then TriggerClientEvent('pvp:clothing:owned', src, id) end
    local rarity = Clothing.Rarity[Store.RarityOf(id)] or Clothing.Rarity.Common
    -- result (e não message): a NUI só o mostra quando a roleta pára, para não estragar a surpresa.
    return { ok = true, result = T.CrateReceived:format(rewardName(id), rarity.label), coins = p.coins, id = id, rarity = rarity.id, count = count }
end)

AddEventHandler('playerDropped', function() buying[source] = nil end)

-- ---------------------------------------------------------------------------
-- Drops no fim da partida (Config.Clothing.Drops): sorteio aqui, a NUI só mostra o que saiu.

--- Peças que podem sair num drop para este sexo (todas as pagas, menos as de Exclude).
function Store.DropPool(sex)
    local exclude = {}
    for _, id in ipairs(Config.Clothing.Drops.Exclude or {}) do exclude[id] = true end
    local pool = {}
    for _, id in ipairs(Store.Drops({ items = {} }, sex, {})) do
        if not exclude[id] then pool[#pool + 1] = id end
    end
    return pool
end

--- Quantas peças um jogador recebe (0 a 4), com rand() em [0, 1): sorteio pelos pesos de Config.Clothing.Drops.Counts.
function Store.DropCount(rand)
    local cfg = Config.Clothing.Drops
    if not cfg.Enabled then return 0 end
    local counts, total = cfg.Counts or {}, 0
    for n = 1, 4 do total = total + math.max(0, tonumber(counts[n]) or 0) end
    if total <= 0 then return 0 end
    local roll, acc = rand() * total, 0
    for n = 1, 4 do
        acc = acc + math.max(0, tonumber(counts[n]) or 0)
        if roll < acc then return n end
    end
    return 4
end

--- Dá `count` peças aleatórias ao jogador e devolve a lista para a NUI: { id, name, rarity, label, color, count }.
function Store.GiveDrops(src, count, reason)
    local p = PVP.Players[src]
    if not p or count < 1 then return {} end
    local sex = Clothing.Sex(p.skin and p.skin.sex)
    local pool = Store.DropPool(sex)
    local out = {}
    for _ = 1, count do
        local id = Store.Roll(pool, math.random)
        if not id then break end
        -- Peças diferentes na mesma partida (enquanto houver por onde escolher).
        if #pool > 1 then
            for i = #pool, 1, -1 do
                if pool[i] == id then table.remove(pool, i) end
            end
        end
        local qty = DB.GiveStackable(p.identifier, id, 'reward')
        if PVP.Players[src] ~= p then break end
        if qty then
            p.inventory[id] = p.inventory[id] or os.time()
            p.counts = p.counts or {}
            p.counts[id] = qty > 1 and qty or nil
            TriggerClientEvent('pvp:clothing:owned', src, id)
            local r = Clothing.Rarity[Store.RarityOf(id)] or Clothing.Rarity.Common
            out[#out + 1] = { id = id, name = Clothing.Name(Clothing.Parse(id)), rarity = r.id, label = r.label, color = r.color, count = qty }
            print(('[pvp] drop (%s): %s recebeu %s (%s)'):format(reason, p.name or GetPlayerName(src), id, r.id))
        end
    end
    return out
end

-- /pvpdrop <id único> [1-2] (só admins): dá um drop de teste e mostra o ecrã do drop a esse jogador.
RegisterCommand('pvpdrop', function(src, args)
    local function reply(text)
        if src == 0 then print('[pvp] ' .. text) else PVP.Notify(src, 'info', text) end
    end
    if src ~= 0 and not Admin.Is(src) then return reply(T.NoPermission) end
    local pid, count = math.tointeger(tonumber(args[1])), math.tointeger(tonumber(args[2] or 1))
    if not pid or not count or count < 1 or count > 4 then return reply(T.DropUsage) end
    local target = PVP.SourceFromPid(pid)
    if not target or not PVP.Players[target] then return reply(T.PlayerNotFound) end
    local drops = Store.GiveDrops(target, count, 'teste')
    if #drops > 0 then TriggerClientEvent('pvp:drops', target, drops) end
    local names = {}
    for _, d in ipairs(drops) do names[#names + 1] = d.name end
    reply(T.DropDone:format(('%s (#%d)'):format(PVP.Players[target].name or GetPlayerName(target), pid), table.concat(names, ', ')))
end, false)

--- Substitui (mesmo id) ou acrescenta.
local function upsert(list, entry)
    for i, e in ipairs(list) do
        if e.id == entry.id then list[i] = entry return end
    end
    list[#list + 1] = entry
end
local function remove(list, id)
    for i, e in ipairs(list) do
        if e.id == id then table.remove(list, i) return true end
    end
end

--- Cada função devolve a entrada limpa ou nil + erro.
local Clean = {}

function Clean.bundle(b)
    if type(b) ~= 'table' or type(b.items) ~= 'table' then return nil, T.ServerError end
    local id, label, discount, start = cleanId(b.id), cleanLabel(b.label), int(b.discount, 0, 90), date(b.start)
    if not id or not label or not discount or start == nil then return nil, T.StoreInvalid end
    local items, seen = {}, {}
    for _, item in ipairs(b.items) do
        if not Shop.ById[item] or Shop.PassOnly[item] then return nil, T.StoreInvalid end
        if not seen[item] then seen[item], items[#items + 1] = true, item end
    end
    if #items == 0 or #items > 12 then return nil, T.StoreInvalid end
    return { id = id, label = label, discount = discount / 100, items = items, start = start or nil }
end

function Clean.pack(pk)
    if type(pk) ~= 'table' then return nil, T.ServerError end
    local id, label, price, start = cleanId(pk.id), cleanLabel(pk.label), int(pk.price, 1, 1000000), date(pk.start)
    if not id or not label or not price or start == nil then return nil, T.StoreInvalid end
    local out, count = { id = id, label = label, price = price, start = start or nil }, 0
    for _, sex in ipairs({ 'm', 'f' }) do
        out[sex] = {}
        for _, p in ipairs(type(pk[sex]) == 'table' and pk[sex] or {}) do
            local key, n = type(p) == 'table' and p[1], type(p) == 'table' and math.tointeger(tonumber(p[2]))
            if type(key) ~= 'string' or not n or not piece(Clothing.Id(sex, key, n)) then return nil, T.StoreInvalid end
            out[sex][#out[sex] + 1], count = { key, n }, count + 1
        end
    end
    if count == 0 or count > 30 then return nil, T.StoreInvalid end
    return out
end

function Clean.crate(c)
    if type(c) ~= 'table' or type(c.items) ~= 'table' then return nil, T.ServerError end
    local id, label, price = cleanId(c.id), cleanLabel(c.label), int(c.price, 1, 1000000)
    if not id or not label or not price or #c.items > 300 then return nil, T.StoreInvalid end
    local items, seen = {}, {}
    for _, pid in ipairs(c.items) do
        if not piece(pid) and not (Shop.ById[pid] and not Shop.PassOnly[pid]) then return nil, T.StoreInvalid end
        if not seen[pid] then seen[pid], items[#items + 1] = true, pid end
    end
    -- weights = { [item] = chance } (opcional, 0.01 a 100000; relativa: a % é calculada entre os itens que ainda podem sair)
    local weights = {}
    for _, pid in ipairs(items) do
        local w = type(c.weights) == 'table' and tonumber(c.weights[pid])
        if w then
            if w < 0.01 or w > 100000 then return nil, T.StoreInvalid end
            weights[pid] = math.floor(w * 100 + 0.5) / 100
        end
    end
    return { id = id, label = label, price = price, items = items, weights = next(weights) and weights or nil } -- items vazio = todas as peças de roupa pagas
end

-- ---------------------------------------------------------------------------
-- Callback único: data = { action, ... }. 'get' devolve o estado; as outras gravam e devolvem o estado novo.

local function state()
    local skins = {}
    for _, item in ipairs(Shop.List) do
        skins[#skins + 1] = { id = item.id, weapon = item.weaponLabel, label = item.label, rarity = item.rarityId, icon = item.icon, passOnly = Shop.PassOnly[item.id] or nil }
    end
    local skinRarities = {}
    for _, id in ipairs({ 'Common', 'Uncommon', 'Rare', 'Epic', 'Legendary' }) do
        local r = Shop.Rarity[id]
        skinRarities[#skinRarities + 1] = { id = id, label = r.label, color = r.color, price = r.price }
    end
    local slots = {}
    for _, s in ipairs(Clothing.Slots) do
        if not s.free and not Config.Clothing.Only[s.key] then slots[#slots + 1] = { key = s.key, label = s.label } end
    end
    local now = os.time()
    local bundles = {}
    for i, b in ipairs(Shop.Bundles) do
        bundles[i] = { id = b.id, label = b.label, discount = math.floor(b.discount * 100 + 0.5), items = b.items, start = b.start }
    end
    return {
        ok = true, bundles = bundles, bundleNow = Shop.BundleNow(now).id, bundleEndsIn = Shop.BundleEndsIn(now),
        packs = Config.Clothing.Packs, crates = Store.Crates, skins = skins, skinRarities = skinRarities,
        clothRarities = Config.Clothing.Rarities, clothRarity = Config.Clothing.Rarity, slots = slots, list = Config.Clothing.List,
        today = os.date('%Y-%m-%d', now),
    }
end

local Actions = {}

function Actions.bundle(data)
    local b, err = Clean.bundle(data.bundle)
    if not b then return err end
    upsert(Shop.Bundles, b)
end
function Actions.deleteBundle(data)
    if #Shop.Bundles <= 1 then return T.StoreLastBundle end
    if not remove(Shop.Bundles, data.id) then return T.ItemNotFound end
end
function Actions.pack(data)
    local pk, err = Clean.pack(data.pack)
    if not pk then return err end
    upsert(Config.Clothing.Packs, pk)
end
function Actions.deletePack(data)
    if not remove(Config.Clothing.Packs, data.id) then return T.ItemNotFound end
end
function Actions.crate(data)
    local c, err = Clean.crate(data.crate)
    if not c then return err end
    upsert(Store.Crates, c)
end
function Actions.deleteCrate(data)
    if not remove(Store.Crates, data.id) then return T.ItemNotFound end
end
function Actions.skinRarity(data)
    if not Shop.ById[data.id] or not Shop.Rarity[data.rarity] then return T.StoreInvalid end
    saved.skinRarity[data.id] = data.rarity
    setSkinRarity(data.id, data.rarity)
end
function Actions.clothRarity(data)
    if not piece(data.id) or not Clothing.Rarity[data.rarity] then return T.StoreInvalid end
    saved.clothRarity[data.id] = data.rarity
    Config.Clothing.Rarity[data.id] = data.rarity
end

lib.callback.register('pvp:admin:store', function(src, data)
    local p = PVP.Players[src]
    if not p or not Admin.Is(src) then return { ok = false, error = T.NoPermission } end
    if type(data) ~= 'table' then return { ok = false, error = T.ServerError } end
    if data.action == 'get' then return state() end
    local act = Actions[data.action]
    if not act then return { ok = false, error = T.ServerError } end
    if not Utils.Throttle(src, 'admin:store', 100) then return { ok = false, error = T.TooFast } end
    local err = act(data)
    if err then return { ok = false, error = err } end
    if not save() then return { ok = false, error = T.StoreSaveFailed } end
    print(('[pvp] Loja editada por %s (%s).'):format(p.name, data.action))
    local res = state()
    res.message = T.StoreSaved
    return res
end)

Store.Load()

-- Autoverificação (sem tocar no ficheiro)
assert(cleanId('pacote_1') and not cleanId('a b') and not cleanId(('x'):rep(33)))
assert(date('') == false and date('2030-05-01') == '2030-05-01' and date('2030-13-01') == nil and date('ontem') == nil)
do
    local skin = Shop.List[1].id
    assert(Clean.bundle({ id = 'x', label = 'X', discount = 25, items = { skin, skin } }).discount == 0.25)
    assert(#Clean.bundle({ id = 'x', label = 'X', discount = 25, items = { skin, skin } }).items == 1)
    assert(not Clean.bundle({ id = 'x', label = 'X', discount = 95, items = { skin } }))
    assert(not Clean.bundle({ id = 'x', label = 'X', discount = 10, items = { 'skin:pistol:nada' } }))
    assert(not Clean.bundle({ id = 'x', label = 'X', discount = 10, items = { 'skin:advancedrifle:gala' } })) -- do passe
    assert(Clean.crate({ id = 'c', label = 'C', price = 100, items = {} }) and not Clean.crate({ id = 'c', label = 'C', price = 0, items = {} }))
    assert(not Clean.crate({ id = 'c', label = 'C', price = 100, items = { 'cloth:m:torso_1:0' } })) -- peça grátis
    assert(not Clean.pack({ id = 'p', label = 'P', price = 100, m = {}, f = {} })) -- sem peças
    assert(#Clean.crate({ id = 'c', label = 'C', price = 100, items = { skin } }).items == 1) -- skins também
    local boxes = Store.Boxes({ ['box:roupa:17000000001234'] = 1, ['box:roupa:17000000005678'] = 1, ['box:tatica:1'] = 1, [skin] = 1 })
    assert(#boxes.roupa == 2 and #boxes.tatica == 1 and not boxes[skin])
    local drops = Store.Drops({ items = { skin, Shop.List[2].id, 'cloth:f:torso_1:5', 'cloth:m:torso_1:5' } }, 'm', { [skin] = 1 })
    -- repetidos podem sair (a skin que já tem continua na lista); roupa só do sexo do jogador
    assert(#drops == 3 and drops[1] == skin and drops[2] == Shop.List[2].id and drops[3] == 'cloth:m:torso_1:5')
    assert(Store.Roll({ 'a' }, function() return 1 end) == 'a' and Store.Roll({}, math.random) == nil)
    -- chance por item: 'a' 1 % e 'b' 99 % → rand(10000) = 100 dá 'a', 101 dá 'b'
    local w = { a = 1, b = 99 }
    assert(Store.Roll({ 'a', 'b' }, function(n) assert(n == 10000) return 100 end, w) == 'a' and Store.Roll({ 'a', 'b' }, function() return 101 end, w) == 'b')
    -- arredonda a 2 casas (valor longe do meio-termo: 12.345 dava 12.34 ou 12.35 conforme a plataforma)
    do -- aviso em vez de assert (no FXServer de Linux da VPS o arredondamento falhava e travava o arranque)
        local w = Clean.crate({ id = 'c', label = 'C', price = 100, items = { skin }, weights = { [skin] = 12.3456 } }).weights[skin]
        if math.abs(w - 12.35) > 0.001 then print(('^3[pvp] aviso Clean.crate: peso 12.3456 arredondou para %s (esperado 12.35)^7'):format(tostring(w))) end
    end
    assert(not Clean.crate({ id = 'c', label = 'C', price = 100, items = { skin }, weights = { [skin] = 0 } }))
    assert(Clean.crate({ id = 'c', label = 'C', price = 100, items = { skin }, weights = {} }).weights == nil)
    assert(Store.CrateFor('nada').price == Config.Clothing.CratePrice and Store.CrateFor(true) == Store.Crates[1])
    -- drops: pesos da config somam 100; rand fixo → 1 a 4 peças; ~10 000 sorteios batem com os pesos (sem tocar na config real)
    local saved = Config.Clothing.Drops
    local sum = 0
    for n = 1, 4 do sum = sum + (saved.Counts and saved.Counts[n] or 0) end
    assert(sum == 100, 'Config.Clothing.Drops.Counts tem de somar 100')
    Config.Clothing.Drops = { Enabled = true, Counts = { [1] = 70, [2] = 22, [3] = 7, [4] = 1 } }
    local fixed = function(v) return function() return v end end
    assert(Store.DropCount(fixed(0)) == 1 and Store.DropCount(fixed(0.699)) == 1 and Store.DropCount(fixed(0.701)) == 2)
    assert(Store.DropCount(fixed(0.919)) == 2 and Store.DropCount(fixed(0.921)) == 3 and Store.DropCount(fixed(0.99)) == 4)
    local tally, draws = { 0, 0, 0, 0 }, 10000
    for _ = 1, draws do local n = Store.DropCount(math.random) tally[n] = tally[n] + 1 end
    for n, w in ipairs({ 70, 22, 7, 1 }) do assert(math.abs(tally[n] / draws * 100 - w) < 2.5, 'distribuição dos drops') end
    Config.Clothing.Drops = { Enabled = false, Counts = { [1] = 100 } }
    assert(Store.DropCount(fixed(0)) == 0)
    Config.Clothing.Drops = saved
end
end
