-- Painel da staff para ver os ecrãs dos jogadores (site servido pelo próprio FXServer, sem porta nova).
--   Miniaturas: enquanto há um painel aberto, cada jogador manda uma captura pequena a cada Config.Screens.ThumbEvery s.
--   Ao vivo: a staff carrega num jogador e esse jogador passa a mandar capturas maiores seguidas (até LiveMaxFps).
--   Entrada: /painel em jogo (staff) ou na consola dá um código de 6 dígitos para pôr no site.
-- As capturas só existem em memória (nada é gravado) e só chegam ao servidor quando ele as pede.
Screens = {}

local C = Config.Screens
local RES = GetCurrentResourceName()

local codes = {}    -- [código] = { name, expires }
local sessions = {} -- [token] = { name, expires, seen }
local tries = {}    -- [ip] = { count, reset }
local thumbs = {}   -- [src] = { img, at, seq }
local live = {}     -- [src] = { seen (último pedido do browser), img, seq }
local asked = {}    -- [src] = { thumb = os.clock() do pedido, live = bool }
local seq = 0
local lastViewer = 0

local function now() return os.time() end

local function randomToken(n)
    local chars, out = 'abcdefghijkmnopqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789', {}
    for i = 1, n do
        local k = math.random(1, #chars)
        out[i] = chars:sub(k, k)
    end
    return table.concat(out)
end

function Screens.SiteUrl()
    local custom = GetConvar('pvp_painel_url', '')
    if custom ~= '' then return custom end
    local base = GetConvar('web_baseUrl', '')
    if base ~= '' then return ('https://%s/%s/painel/'):format(base, RES) end
    return ('http://<ip-do-servidor>:30120/%s/painel/'):format(RES)
end

--- Novo código de entrada (6 dígitos, 2 min, uma vez).
function Screens.NewCode(name)
    for k, v in pairs(codes) do if v.expires < now() then codes[k] = nil end end
    local code
    repeat code = ('%06d'):format(math.random(0, 999999)) until not codes[code]
    codes[code] = { name = name, expires = now() + 120 }
    return code
end

local function viewerActive() return now() - lastViewer <= 10 end

local function header(req, name)
    if type(req.headers) ~= 'table' then return nil end
    for k, v in pairs(req.headers) do
        if type(k) == 'string' and k:lower() == name then return v end
    end
end

local function auth(req, query)
    -- O token vem no endereço (?t=) e/ou no cabeçalho X-Token: alguns proxies (cfx.re) tiram cabeçalhos próprios.
    local token = (query and query.t ~= '' and query.t) or header(req, 'x-token')
    local s = token and sessions[token]
    if not s then return nil end
    if s.expires < now() then sessions[token] = nil return nil end
    s.seen = now()
    lastViewer = now()
    return s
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

routes['POST /api/login'] = function(req, res, body, query)
    local ip = (req.address or ''):match('^[^:]+') or '?'
    local t = tries[ip]
    if not t or t.reset < now() then t = { count = 0, reset = now() + 60 } tries[ip] = t end
    t.count = t.count + 1
    if t.count > 5 then return reply(res, 429, { error = 'Demasiadas tentativas. Espera um minuto.' }) end
    local ok, data = pcall(json.decode, body or '')
    if not ok or type(data) ~= 'table' then data = {} end
    local code = tostring(data.code or (query and query.code) or ''):gsub('%D', '')
    local c = codes[code]
    if not c or c.expires < now() then
        print(('[pvp] painel da staff: código recusado (%s) de %s'):format(code, ip))
        return reply(res, 401, { error = 'Código errado ou expirado. Escreve /painel em jogo para teres outro.' })
    end
    codes[code] = nil
    local token = randomToken(40)
    sessions[token] = { name = c.name, expires = now() + C.SessionHours * 3600, seen = now() }
    print(('[pvp] painel da staff: entrou %s'):format(c.name))
    reply(res, 200, { token = token, name = c.name })
end

routes['GET /api/login'] = function(req, res, _, query) return routes['POST /api/login'](req, res, nil, query) end

routes['GET /api/players'] = function(req, res, _, query)
    local s = auth(req, query)
    if not s then return reply(res, 401, { error = 'Sessão terminada.' }) end
    reply(res, 200, { name = s.name, now = now(), every = C.ThumbEvery, players = playerList(tonumber(query.since) or 0), seq = seq })
end

routes['GET /api/live'] = function(req, res, _, query)
    local s = auth(req, query)
    if not s then return reply(res, 401, { error = 'Sessão terminada.' }) end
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
    local name = src == 0 and 'consola' or (GetPlayerName(src) .. ' [' .. src .. ']')
    local code = Screens.NewCode(name)
    local text = ('Painel dos ecrãs: abre %s e escreve o código %s (válido 2 minutos).'):format(Screens.SiteUrl(), code)
    if src == 0 then return print('[pvp] ' .. text) end
    PVP.Notify(src, 'info', text)
    TriggerClientEvent('chat:addMessage', src, { args = { 'Painel', text } })
end
RegisterCommand('painel', command, false)
print(('[pvp] painel da staff ativo: %s'):format(Screens.SiteUrl()))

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
        for token, s in pairs(sessions) do if s.expires < t then sessions[token] = nil end end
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
    local c = Screens.NewCode('teste')
    assert(#c == 6 and codes[c])
    codes[c] = nil
end
