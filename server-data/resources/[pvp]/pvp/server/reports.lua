-- Reports de jogadores e alertas anti-batota → tabela pvp_reports (aba Admin) e, se configurado, webhook do Discord.
-- O URL vem do convar do servidor `pvp_reports_webhook` (set, não setr: nunca chega aos clients).
Reports = {}

local T = Config.Text
local C = Config.Reports
local REASONS = {}
for _, r in ipairs(C.Reasons) do REASONS[r.id] = r end

local function webhook()
    local url = GetConvar('pvp_reports_webhook', '')
    return (url:match('^https://discord%.com/api/webhooks/') or url:match('^https://discordapp%.com/api/webhooks/')) and url or nil
end

--- Texto seguro para o embed: sem caracteres de controlo e com limite de tamanho.
function Reports.Clean(text, max)
    if type(text) ~= 'string' then return '' end
    text = text:gsub('[%c]', ' '):gsub('`', "'"):match('^%s*(.-)%s*$')
    local cut = Utils.Truncate(text, max)
    return cut == text and text or cut .. '…'
end

local function send(embed)
    local url = webhook()
    if not url then return false end -- opcional: os reports ficam sempre na aba Admin
    embed.timestamp = os.date('!%Y-%m-%dT%H:%M:%SZ')
    -- allowed_mentions vazio: um texto com @everyone ou <@id> nunca notifica ninguém
    PerformHttpRequest(url, function(status)
        if status < 200 or status >= 300 then print(('^1[pvp] webhook de reports respondeu %s^7'):format(tostring(status))) end
    end, 'POST', json.encode({ username = 'Clutch PVP', embeds = { embed }, allowed_mentions = { parse = {} } }),
        { ['Content-Type'] = 'application/json' })
    return true
end

local function who(name, pid, identifier)
    return ('%s (#%s)\n`%s`'):format(Reports.Clean(name, 32), tostring(pid or '?'), tostring(identifier or '?'))
end

--- Campo da partida. Sempre devolve um campo: um nil a meio da lista de campos fazia o Discord recusar o report.
local function matchField(m)
    if not m then return { name = 'Partida', value = 'Report feito fora de uma partida', inline = false } end
    return { name = 'Partida', value = ('%s · %s · id %s%s'):format(m.mode or '?', m.map or '?', tostring(m.id or '?'),
        m.round and (' · ronda ' .. m.round) or ''), inline = false }
end

--- Guarda o report (aparece na aba Admin) e avisa os admins ligados.
--- done(id) (opcional) recebe o id do report gravado.
local function store(kind, reporter, target, reason, details, match, done)
    MySQL.insert([[INSERT INTO pvp_reports (kind, reporter, target, reason, details, match_info) VALUES (?, ?, ?, ?, ?, ?)]],
        { kind, reporter, target.identifier, reason, Utils.Truncate(details, 600), Utils.Truncate(matchField(match).value, 120) },
        function(id) if done and id then done(id) end end)
    local text = T.AdminNewReport:format(Reports.Clean(target.name, 32))
    for src in pairs(PVP.Players) do
        if Admin.IsMod(src) then PVP.Notify(src, 'info', text) end
    end
end

--- Alerta automático da validação de tiros (server/game.lua).
function Reports.Anticheat(src, pl, reasons, match)
    local p = PVP.Players[src]
    local list = {}
    for i, r in ipairs(reasons) do list[i] = '• ' .. Reports.Clean(r, 80) end
    if pl.identifier then
        store('anticheat', nil, { identifier = pl.identifier, name = pl.name },
            ('Tiros rejeitados: %d'):format(pl.flags), table.concat(list, '\n'), match)
    end
    send({
        title = '⚠️ Anti-batota: tiros rejeitados',
        color = 0xff4f5e,
        fields = {
            { name = 'Jogador', value = who(pl.name, p and p.pid, pl.identifier), inline = true },
            { name = 'Tiros rejeitados', value = tostring(pl.flags), inline = true },
            matchField(match),
            { name = 'Motivos', value = table.concat(list, '\n'), inline = false },
        },
    })
end

--- Deteção do anti-batota (server/anticheat.lua): fica na aba Admin (reports do tipo anticheat) e vai para o Discord.
--- action = o que foi feito ('log', 'kick', 'ban'); banId quando houve ban.
function Reports.Detection(src, info, done)
    local p = info.player or PVP.Players[src] or {}
    local name = p.name or GetPlayerName(src) or ('#' .. tostring(src))
    local identifier = p.identifier
    local actions = { log = 'Só registado', kick = 'Expulso', ban = info.banId and ('Banido (ban #%s)'):format(info.banId) or 'Banido' }
    local lines = {}
    for i, r in ipairs(info.details or {}) do lines[i] = '• ' .. Reports.Clean(r, 120) end
    local details = table.concat(lines, '\n')
    if identifier then
        store('anticheat', nil, { identifier = identifier, name = name },
            Utils.Truncate(('Anti-batota: %s'):format(info.label), 60), details, info.match, done)
    end
    send({
        title = ('🛡️ Anti-batota: %s'):format(Reports.Clean(info.label, 80)),
        color = info.action == 'ban' and 0xff2d3d or info.action == 'kick' and 0xffa53d or 0xffd84f,
        fields = {
            { name = 'Jogador', value = who(name, p.pid, identifier), inline = true },
            { name = 'Castigo', value = actions[info.action] or info.action, inline = true },
            matchField(info.match),
            { name = 'Detalhes', value = details ~= '' and Utils.Truncate(details, 1000) or '-', inline = false },
        },
    })
end

--- Validação pura de um pedido de report. Devolve reason, details ou nil + erro.
function Reports.Validate(data)
    if type(data) ~= 'table' then return nil, T.ReportInvalid end
    local reason = REASONS[data.reason]
    if not reason then return nil, T.ReportInvalid end
    return reason, Reports.Clean(data.details, C.MaxDetails)
end

lib.callback.register('pvp:report', function(src, data)
    local p = PVP.Players[src]
    if not p then return { ok = false, error = T.NotLoaded } end
    if not Utils.Throttle(src, 'report:try', 2000) then return { ok = false, error = T.TooFast } end -- antes de qualquer consulta à BD

    local reason, details = Reports.Validate(data)
    if not reason then return { ok = false, error = details } end

    -- Alvo: alguém da última partida (data.target = id no servidor) ou qualquer conta pelo ID permanente.
    local target
    local id = math.tointeger(tonumber(data.target))
    if id and p.lastMatch and p.lastMatch.roster[id] then
        target = p.lastMatch.roster[id]
    else
        local pid = math.tointeger(tonumber(data.pid))
        if not pid then return { ok = false, error = T.ReportInvalid } end
        local row = MySQL.single.await("SELECT identifier, pid, COALESCE(nickname, CONCAT('Jogador #', pid)) AS name FROM pvp_players WHERE pid = ?", { pid })
        if not row then return { ok = false, error = T.PlayerNotFound } end
        target = row
    end
    if target.identifier == p.identifier then return { ok = false, error = T.ReportSelf } end

    p.reported = p.reported or {}
    local last = p.reported[target.identifier]
    if last and os.time() - last < C.SameTarget then return { ok = false, error = T.ReportAgain } end
    if not Utils.Throttle(src, 'report', C.Cooldown * 1000) then return { ok = false, error = T.TooFast } end
    p.reported[target.identifier] = os.time()

    local fromMatch = p.lastMatch and p.lastMatch.roster[id] and p.lastMatch or nil
    store('player', p.identifier, target, reason.label, details, fromMatch)
    send({
        title = '🚩 Report: ' .. reason.label,
        color = 0xffb938,
        fields = {
            { name = 'Reportado', value = who(target.name, target.pid, target.identifier), inline = true },
            { name = 'Por', value = who(p.name, p.pid, p.identifier), inline = true },
            matchField(fromMatch),
            { name = 'Detalhes', value = details ~= '' and details or '—', inline = false },
        },
    })
    return { ok = true, message = T.ReportSent }
end)

assert(Reports.Clean('  a\nb`c  ', 10) == "a b'c")
assert(Reports.Clean(('x'):rep(20), 5) == 'xxxxx…' and Reports.Clean('abcdã', 5) == 'abcdã' and Reports.Clean('abcdãx', 5) == 'abcdã…')
assert(matchField(nil).value and matchField({ mode = '5v5' }).value:find('5v5'))
assert(Reports.Validate({ reason = 'nope' }) == nil and Reports.Validate({ reason = 'toxic', details = 3 }) == REASONS.toxic)
