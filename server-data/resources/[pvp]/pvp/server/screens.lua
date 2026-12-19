-- Painel da staff para ver os ecrãs dos jogadores (site servido pelo próprio FXServer, sem porta nova).
--   Miniaturas: enquanto há um painel aberto, cada jogador manda uma captura pequena a cada Config.Screens.ThumbEvery s.
--   Ao vivo: a staff carrega num jogador e esse jogador passa a mandar capturas maiores seguidas (até LiveMaxFps).
--   Entrada por IP, sem login: só responde a pedidos que vêm de um IP de staff. Os IPs saem da base de dados
--   (pvp_player_ids, os "ip:…" das contas com um grupo de Config.Screens.StaffGroups em users.group, vistos nos últimos
--   StaffIpDays dias) e da staff ligada agora (Admin.IsMod). A lista é lida outra vez de minuto a minuto.
--   O IP é o da ligação ao FXServer (req.address): atrás de um proxy (pvp_painel_url noutro domínio) seria o do proxy.
-- As capturas só existem em memória (nada é gravado) e só chegam ao servidor quando ele as pede.
Screens = {}

local C = Config.Screens
local RES = GetCurrentResourceName()

local thumbs = {}   -- [src] = { img, at, seq }
local live = {}     -- [src] = { seen (último pedido do browser), img, seq }
local asked = {}    -- [src] = { thumb = os.clock() do pedido, live = bool }
local seq = 0
local lastViewer = 0
local staffIps = {} -- [ip] = nome da staff
local refused = {}  -- [ip] = última vez que se escreveu na consola que foi recusado

local function now() return os.time() end

function Screens.SiteUrl()
    local custom = GetConvar('pvp_painel_url', '')
    if custom ~= '' then return custom:match('/$') and custom or custom .. '/' end
    local base = GetConvar('web_baseUrl', '')
    if base ~= '' then return ('https://%s/%s/painel/'):format(base, RES) end
    return ('http://<ip-do-servidor>:30120/%s/painel/'):format(RES)
end

local function viewerActive() return now() - lastViewer <= 10 end

--- "1.2.3.4:5678", "[::ffff:1.2.3.4]:5678", "ip:1.2.3.4" → "1.2.3.4".
local function ipOf(addr)
    addr = tostring(addr or ''):gsub('^ip:', '')
    local ip = addr:match('^%[(.-)%]') or addr:match('^([^:]+):%d+$') or addr
    return (ip:lower():gsub('^::ffff:', ''))
end

local function refreshStaffIps()
    local groups = C.StaffGroups or { 'admin', 'moderator' }
    local ok, rows = pcall(MySQL.query.await, ([[SELECT i.value, p.name FROM pvp_player_ids i
        JOIN users u ON u.identifier = i.identifier
        LEFT JOIN pvp_players p ON p.identifier = i.identifier
        WHERE i.value LIKE 'ip:%%' AND u.`group` IN (%s) AND i.last_seen > NOW() - INTERVAL ? DAY]])
        :format(('?,'):rep(#groups):sub(1, -2)), (function()
            local args = {}
            for _, g in ipairs(groups) do args[#args + 1] = g end
            args[#args + 1] = C.StaffIpDays or 30
            return args
        end)())
    if not ok then
        print(('^1[pvp] painel da staff: não consegui ler os IPs da staff: %s^7'):format(tostring(rows)))
        return
    end
    local ips = {}
    for _, r in ipairs(rows or {}) do
        local ip = ipOf(r.value)
        if ip ~= '' then ips[ip] = r.name or ips[ip] or 'Staff' end
    end
    for id in pairs(PVP.Players) do
        if Admin.IsMod(id) then
            local ip = ipOf(GetPlayerEndpoint(id))
            if ip ~= '' then ips[ip] = PVP.Players[id].name or GetPlayerName(id) or 'Staff' end
        end
    end
    staffIps = ips
end

CreateThread(function()
    Wait(2000)
    while true do
        refreshStaffIps()
        Wait(60000)
    end
end)

local function auth(req)
    local ip = ipOf(req.address)
    local name = staffIps[ip]
    if not name then
        if now() - (refused[ip] or 0) > 300 then
            refused[ip] = now()
            print(('[pvp] painel da staff: recusado um pedido de um IP que não é de staff')) -- sem o IP no log
        end
        return nil, 'este IP não é de nenhum staff'
    end
    lastViewer = now()
    return { name = name }
end

local function reply(res, status, body)
    res.writeHead(status, { ['Content-Type'] = 'application/json; charset=utf-8', ['Cache-Control'] = 'no-store' })
    res.send(body and json.encode(body) or '{}')
end

local function playerList(since)
    local list = {}
    for id, p in pairs(PVP.Players) do
        local t = thumbs[id]
        list[#list + 1] = {
            id = id, pid = p.pid, name = p.name, status = p.status, match = Game.MatchOf(id), staff = Admin.IsMod(id),
            ping = GetPlayerPing(id), at = t and t.at or nil, seq = t and t.seq or 0,
            img = t and t.seq > since and t.img or nil,
        }
    end
    table.sort(list, function(a, b) return (a.pid or 0) < (b.pid or 0) end)
    return list
end

local routes = {}

routes['GET /api/players'] = function(req, res, _, query)
    local s, why = auth(req)
    if not s then return reply(res, 401, { error = 'Sem acesso.', why = why }) end
    reply(res, 200, { name = s.name, now = now(), every = C.ThumbEvery, players = playerList(tonumber(query.since) or 0), seq = seq })
end

routes['GET /api/live'] = function(req, res, _, query)
    local s, why = auth(req)
    if not s then return reply(res, 401, { error = 'Sem acesso.', why = why }) end
    local id = math.tointeger(tonumber(query.id))
    if not id or not PVP.Players[id] then return reply(res, 404, { error = 'O jogador já não está ligado.' }) end
    local l = live[id]
    if not l then
        local count = 0
        for _ in pairs(live) do count = count + 1 end
        if count >= C.MaxLive then return reply(res, 429, { error = ('Já há %d jogadores em direto. Fecha um primeiro.'):format(C.MaxLive) }) end
        l = { seq = 0 }
        live[id] = l
        TriggerClientEvent('pvp:screens:live', id, true, C.LiveWidth, C.LiveQuality, C.LiveMaxFps)
        print(('[pvp] painel da staff: %s está a ver o ecrã de %s [%d]'):format(s.name, GetPlayerName(id) or '?', id))
    end
    l.seen = now()
    local after = tonumber(query.after) or 0
    reply(res, 200, { seq = l.seq, img = l.seq > after and l.img or nil })
end

local function serveSite(res)
    local html = LoadResourceFile(RES, 'staff/index.html')
    res.writeHead(html and 200 or 404, { ['Content-Type'] = 'text/html; charset=utf-8', ['Cache-Control'] = 'no-store' })
    res.send(html or 'staff/index.html não encontrado')
end

local function parseQuery(qs)
    local q = {}
    for k, v in (qs or ''):gmatch('([^&=?]+)=([^&]*)') do q[k] = v end
    return q
end

SetHttpHandler(function(req, res)
    if not C.Enabled then res.writeHead(404) return res.send('') end
    local path, qs = (req.path or '/'):match('^([^?]*)%??(.*)$')
    path = path:gsub('^/painel', ''):gsub('/+$', '')
    if path == '' then
        if not (req.path or ''):match('/$') then -- /pvp/painel → /pvp/painel/ (os pedidos relativos do site precisam da barra)
            res.writeHead(302, { Location = ('/%s/painel/'):format(RES) })
            return res.send('')
        end
        return serveSite(res)
    end
    local route = routes[(req.method or 'GET'):upper() .. ' ' .. path]
    if not route then res.writeHead(404) return res.send('') end
    local query = parseQuery(qs)
    local function run(body)
        local ok, err = pcall(route, req, res, body, query)
        if not ok then
            print(('^1[pvp] painel da staff: erro em %s %s: %s^7'):format(req.method, path, tostring(err)))
            pcall(reply, res, 500, { error = 'Erro no servidor: ' .. tostring(err) })
        end
    end
    if req.method == 'POST' then req.setDataHandler(run) else run(nil) end
end)

-- Capturas que chegam dos jogadores (só aceites quando foram pedidas).
RegisterNetEvent('pvp:screens:frame', function(kind, img)
    local src = source
    local a = asked[src]
    if type(img) ~= 'string' or #img > C.MaxImageKB * 1366 or not img:find('^data:image/') then return end
    seq = seq + 1
    if kind == 'thumb' and a and a.thumb then
        a.thumb = nil
        thumbs[src] = { img = img, at = now(), seq = seq }
    elseif kind == 'live' and live[src] then
        live[src].img, live[src].seq = img, seq
    end
end)

AddEventHandler('playerDropped', function()
    local src = source
    thumbs[src], live[src], asked[src] = nil, nil, nil
end)

local function command(src)
    if src ~= 0 and not Admin.IsMod(src) then return PVP.Notify(src, 'error', Config.Text.NoPermission) end
    local text = ('Painel dos ecrãs: abre %s (só abre a partir do IP com que jogas como staff).'):format(Screens.SiteUrl())
    if src == 0 then return print('[pvp] ' .. text) end
    PVP.Notify(src, 'info', text)
    TriggerClientEvent('chat:addMessage', src, { args = { 'Painel', text } })
end
RegisterCommand('painel', command, false)
print(('[pvp] painel da staff ativo: %s (entrada pelo IP da staff)'):format(Screens.SiteUrl()))

-- Pedidos de capturas: as miniaturas só enquanto há painel aberto, espalhadas no tempo; o ao vivo fecha-se sozinho
-- 6 s depois de o browser deixar de pedir.
CreateThread(function()
    math.randomseed(GetGameTimer() + os.time())
    local turn = 0
    while true do
        Wait(250)
        local t = now()
        for id, l in pairs(live) do
            if not PVP.Players[id] or t - (l.seen or 0) > 6 then
                live[id] = nil
                TriggerClientEvent('pvp:screens:live', id, false)
            end
        end
        if viewerActive() then
            turn = turn + 1
            local ids = {}
            for id in pairs(PVP.Players) do ids[#ids + 1] = id end
            table.sort(ids)
            -- Cada jogador num "quarto de segundo" próprio do ciclo, para não chegarem todas as capturas de uma vez.
            local slots = math.max(1, C.ThumbEvery * 4)
            for i, id in ipairs(ids) do
                if (i + turn) % slots == 0 and not live[id] then
                    local a = asked[id] or {}
                    asked[id] = a
                    a.thumb = t
                    TriggerClientEvent('pvp:screens:thumb', id, C.ThumbWidth, C.ThumbQuality)
                end
            end
        else
            if next(thumbs) then thumbs = {} end -- painel fechado: as miniaturas antigas não ficam em memória
        end
    end
end)

-- Autoverificação
do
    local q = parseQuery('since=12&id=3')
    assert(q.since == '12' and q.id == '3')
    assert(#randomToken(40) == 40)
    assert(urlencode('a b/é') == 'a%20b%2F%C3%A9')
    assert(allowedRoles({ 'x', C.Roles[1] }) and not allowedRoles({ 'x' }) and not allowedRoles(nil))
end
