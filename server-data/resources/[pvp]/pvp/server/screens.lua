-- Painel da staff para ver os ecrãs dos jogadores (site servido pelo próprio FXServer, sem porta nova).
--   Miniaturas: enquanto há um painel aberto, cada jogador manda uma captura pequena a cada Config.Screens.ThumbEvery s.
--   Ao vivo: a staff carrega num jogador e esse jogador passa a mandar capturas maiores seguidas (até LiveMaxFps).
--   Entrada por IP, sem login: só responde a pedidos que vêm de um IP de staff. Os IPs saem da base de dados
--   (pvp_player_ids, os "ip:…" das contas com um grupo de Config.Screens.StaffGroups em users.group, vistos nos últimos
--   StaffIpDays dias), da staff ligada agora (Admin.IsMod) e dos IPs registados pelo link do Discord (/staff painel:
--   link de uso único, 10 min; quem o abre fica com o IP na tabela pvp_painel_ips durante IpLinkDays dias).
--   A lista é lida outra vez de minuto a minuto.
--   O IP é o da ligação ao FXServer (req.address): atrás de um proxy (pvp_painel_url noutro domínio) seria o do proxy.
-- As capturas só existem em memória (nada é gravado) e só chegam ao servidor quando ele as pede.
Screens = {}

local C = Config.Screens
local RES = GetCurrentResourceName()

local thumbs = {}   -- [src] = { img, at, seq }
local live = {}     -- [src] = { seen (último pedido do browser), img, seq }
local rtc = {} -- [src] = { sid, seen, offer, w, h, error, parts = {}, by }
local function liveCount()
    local n = 0
    for _ in pairs(live) do n = n + 1 end
    for id in pairs(rtc) do if not live[id] then n = n + 1 end end
    return n
end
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

local links = {} -- [chave do link do Discord] = { name, discord, expires }

local function newKey()
    local chars, out = 'abcdefghijkmnopqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789', {}
    for i = 1, 32 do
        local k = math.random(1, #chars)
        out[i] = chars:sub(k, k)
    end
    return table.concat(out)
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
    local okLinks, linked = pcall(MySQL.query.await, 'SELECT ip, name FROM pvp_painel_ips WHERE expires_at > NOW()')
    for _, r in ipairs(okLinks and linked or {}) do
        local ip = ipOf(r.ip)
        if ip ~= '' then ips[ip] = ips[ip] or r.name or 'Staff' end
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
    pcall(MySQL.query.await, [[CREATE TABLE IF NOT EXISTS `pvp_painel_ips` (
  `ip` VARCHAR(64) NOT NULL,
  `name` VARCHAR(64) NOT NULL,
  `discord` VARCHAR(32) NULL,
  `added_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  `expires_at` DATETIME NOT NULL,
  PRIMARY KEY (`ip`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4]])
    while true do
        refreshStaffIps()
        Wait(60000)
    end
end)

--- query.s = sessão do painel de administração (server/webadmin.lua): o dono vê os ecrãs dentro desse painel.
local function auth(req, query)
    if query and query.s and Screens.AdminSession then
        local s = Screens.AdminSession(req, query)
        if s then
            lastViewer = now()
            return { name = s.name }
        end
    end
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

-- Com jogadores ligados o HTTP do FXServer não acaba respostas grandes (> ~16 KB). Com ?chunked=1 as imagens não vêm
-- no JSON: vem o número de partes e o browser pede-as a /api/img (ImgPart cada uma).
local ImgPart = 10 * 1024
local function partsOf(img) return img and math.ceil(#img / ImgPart) or nil end

-- As últimas imagens de cada jogador ficam guardadas: o browser pede as partes depois de saber o seq, e no vídeo ao
-- vivo chegam várias imagens novas entretanto (com só a atual e a anterior quase nenhuma chegava inteira).
local Keep = 12
local function remember(hist, n, img)
    hist = hist or {}
    hist[#hist + 1] = { seq = n, img = img }
    while #hist > Keep do table.remove(hist, 1) end
    return hist
end
local function findImg(box, want)
    if not box or not want then return nil end
    for i = #(box.hist or {}), 1, -1 do
        if box.hist[i].seq == want then return box.hist[i].img end
    end
    return box.seq == want and box.img or nil
end

local function playerList(since, chunked)
    local list = {}
    for id, p in pairs(PVP.Players) do
        local t = thumbs[id]
        local new = t and t.seq > since
        list[#list + 1] = {
            id = id, pid = p.pid, name = p.name, status = p.status, match = Game.MatchOf(id), staff = Admin.IsMod(id),
            ping = GetPlayerPing(id), at = t and t.at or nil, seq = t and t.seq or 0,
            img = new and not chunked and t.img or nil,
            parts = new and chunked and partsOf(t.img) or nil,
        }
    end
    table.sort(list, function(a, b) return (a.pid or 0) < (b.pid or 0) end)
    return list
end

-- Rotas do site (o painel de administração, server/webadmin.lua, junta as suas aqui: só pode haver um SetHttpHandler).
Screens.Routes = {}
local routes = Screens.Routes

--- Bot do Discord (/staff painel): link de uso único que regista o IP de quem o abrir (o Discord não dá o IP).
--- O bot já confirmou os cargos de staff antes de chamar isto.
exports('painelLink', function(discordId, name)
    for k, v in pairs(links) do if v.expires < now() then links[k] = nil end end
    local key = newKey()
    links[key] = { name = tostring(name or 'Staff'):sub(1, 64), discord = tostring(discordId or ''):sub(1, 32), expires = now() + 600 }
    return Screens.SiteUrl() .. 'api/entrar?k=' .. key
end)

routes['GET /api/entrar'] = function(req, res, _, query)
    local key = (query.k or ''):match('^%w+$') or ''
    local link = links[key]
    links[key] = nil -- uso único, mesmo que falhe
    local function page(text)
        res.writeHead(200, { ['Content-Type'] = 'text/html; charset=utf-8', ['Cache-Control'] = 'no-store' })
        res.send(('<!DOCTYPE html><meta charset="utf-8"><body style="margin:0;min-height:100vh;display:grid;place-items:center;'
            .. 'background:#0b0d12;color:#e8eaef;font:15px system-ui,sans-serif"><p>%s</p>'):format(text))
    end
    if not link or link.expires < now() then
        return page('Este link já foi usado ou expirou. Pede outro no Discord com /staff painel.')
    end
    local ip = ipOf(req.address)
    if ip == '' then return page('Não consegui ler o teu IP. Tenta outra vez.') end
    staffIps[ip] = link.name
    local days = C.IpLinkDays or 30
    -- Sem esperar pela base de dados (o FXServer perde respostas dadas mais tarde).
    MySQL.insert('INSERT INTO pvp_painel_ips (ip, name, discord, expires_at) VALUES (?, ?, ?, NOW() + INTERVAL ? DAY) '
        .. 'ON DUPLICATE KEY UPDATE name = VALUES(name), discord = VALUES(discord), expires_at = VALUES(expires_at)',
        { ip, link.name, link.discord, days })
    print(('[pvp] painel da staff: %s registou um IP pelo link do Discord (%d dias)'):format(link.name, days))
    res.writeHead(302, { Location = Screens.SiteUrl(), ['Cache-Control'] = 'no-store' })
    res.send('')
end

routes['GET /api/players'] = function(req, res, _, query)
    local s, why = auth(req, query)
    if not s then return reply(res, 401, { error = 'Sem acesso.', why = why }) end
    reply(res, 200, { name = s.name, now = now(), every = C.ThumbEvery, players = playerList(tonumber(query.since) or 0, query.chunked == '1'), seq = seq })
end

routes['GET /api/live'] = function(req, res, _, query)
    local s, why = auth(req, query)
    if not s then return reply(res, 401, { error = 'Sem acesso.', why = why }) end
    local id = math.tointeger(tonumber(query.id))
    if not id or not PVP.Players[id] then return reply(res, 404, { error = 'O jogador já não está ligado.' }) end
    local l = live[id]
    if not l then
        if liveCount() >= C.MaxLive then return reply(res, 429, { error = ('Já há %d jogadores em direto. Fecha um primeiro.'):format(C.MaxLive) }) end
        l = { seq = 0 }
        live[id] = l
        TriggerClientEvent('pvp:screens:live', id, true, C.LiveWidth, C.LiveQuality, C.LiveMaxFps)
        print(('[pvp] painel da staff: %s está a ver o ecrã de %s [%d]'):format(s.name, GetPlayerName(id) or '?', id))
    end
    l.seen = now()
    local after = tonumber(query.after) or 0
    if query.chunked == '1' then return reply(res, 200, { seq = l.seq, parts = l.seq > after and partsOf(l.img) or nil }) end
    reply(res, 200, { seq = l.seq, img = l.seq > after and l.img or nil })
end

-- Ao vivo por WebRTC (painel de administração). O browser pede start, recebe a oferta do jogador em poll, manda a
-- resposta aos bocados (o SDP não cabe bem num só URL) e continua a fazer poll enquanto vê; 8 s sem poll fecha.
local function rtcStop(id, why)
    local r = rtc[id]
    if not r then return end
    rtc[id] = nil
    TriggerClientEvent('pvp:screens:rtc', id, 'stop', r.sid)
end
Screens.RtcStop = rtcStop

routes['GET /api/rtc/start'] = function(req, res, _, query)
    local s, why = auth(req, query)
    if not s then return reply(res, 401, { error = 'Sem acesso.', why = why }) end
    local id = math.tointeger(tonumber(query.id))
    if not id or not PVP.Players[id] then return reply(res, 404, { error = 'O jogador já não está ligado.' }) end
    if rtc[id] then rtcStop(id) end
    if liveCount() >= C.MaxLive then return reply(res, 429, { error = ('Já há %d jogadores em direto. Fecha um primeiro.'):format(C.MaxLive) }) end
    local sid = newKey():sub(1, 16)
    rtc[id] = { sid = sid, seen = now(), by = s.name }
    local presets = C.RtcPresets or {}
    local qname = presets[query.q or ''] and query.q or C.RtcDefault or 'media'
    local q = presets[qname] or { width = 960, fps = 30, kbps = 2200 }
    TriggerClientEvent('pvp:screens:rtc', id, 'start', sid, { width = q.width, fps = q.fps, kbps = q.kbps, ice = C.RtcIce or {} })
    print(('[pvp] painel: %s está a ver o ecrã de %s [%d] em vídeo (%s)'):format(s.name, GetPlayerName(id) or '?', id, qname))
    reply(res, 200, { sid = sid, ice = C.RtcIce or {}, q = qname, kbps = q.kbps })
end

routes['GET /api/rtc/poll'] = function(req, res, _, query)
    local s = auth(req, query)
    if not s then return reply(res, 401, { error = 'Sem acesso.' }) end
    local id = math.tointeger(tonumber(query.id))
    local r = id and rtc[id]
    if not r or r.sid ~= query.sid then return reply(res, 404, { error = 'O vídeo já fechou.' }) end
    r.seen = now()
    if r.error then
        local e = r.error
        rtc[id] = nil
        return reply(res, 200, { error = e })
    end
    -- A oferta só vai uma vez (pode ter uns KB); depois o poll é só para manter o vídeo aberto.
    if r.offer and query.want == '1' then return reply(res, 200, { offer = r.offer, w = r.w, h = r.h }) end
    reply(res, 200, { ok = true, ready = r.offer ~= nil })
end

routes['GET /api/rtc/answer'] = function(req, res, _, query)
    local s = auth(req, query)
    if not s then return reply(res, 401, { error = 'Sem acesso.' }) end
    local id = math.tointeger(tonumber(query.id))
    local r = id and rtc[id]
    if not r or r.sid ~= query.sid then return reply(res, 404, { error = 'O vídeo já fechou.' }) end
    local i, n = math.tointeger(tonumber(query.i)), math.tointeger(tonumber(query.n))
    if not i or not n or n < 1 or n > 40 or i < 0 or i >= n or #(query.d or '') > 4000 then return reply(res, 400, { error = 'Parte inválida.' }) end
    r.seen = now()
    r.parts = r.parts or {}
    r.parts[i + 1] = query.d
    for k = 1, n do if not r.parts[k] then return reply(res, 200, { ok = true }) end end
    local sdp = table.concat(r.parts, '', 1, n)
    r.parts = {}
    TriggerClientEvent('pvp:screens:rtc', id, 'answer', r.sid, sdp)
    reply(res, 200, { ok = true, sent = true })
end

routes['GET /api/rtc/stop'] = function(req, res, _, query)
    local s = auth(req, query)
    if not s then return reply(res, 401, { error = 'Sem acesso.' }) end
    local id = math.tointeger(tonumber(query.id))
    if id and rtc[id] and rtc[id].sid == query.sid then rtcStop(id) end
    reply(res, 200, { ok = true })
end

RegisterNetEvent('pvp:screens:rtcOut', function(kind, sid, data)
    local src = source
    local r = rtc[src]
    if not r or r.sid ~= sid then return end
    if kind == 'offer' and type(data) == 'table' and type(data.sdp) == 'string' and #data.sdp < 11000 and data.sdp:find('^v=0') then
        r.offer, r.w, r.h = data.sdp, tonumber(data.w), tonumber(data.h)
    elseif kind == 'fail' then
        r.error = type(data) == 'string' and data:sub(1, 200) or 'O vídeo falhou no jogo.'
    end
end)

-- Uma parte (texto) de uma imagem: ?kind=thumb|live&id=&seq=&i= (a imagem atual ou a anterior, pelo seq).
routes['GET /api/img'] = function(req, res, _, query)
    local s = auth(req, query)
    if not s then return reply(res, 401, { error = 'Sem acesso.' }) end
    local id, want, i = math.tointeger(tonumber(query.id)), tonumber(query.seq), math.tointeger(tonumber(query.i))
    local box = id and (query.kind == 'live' and live[id] or query.kind == 'thumb' and thumbs[id]) or nil
    local img = findImg(box, want)
    if not img or not i or i < 0 or i >= partsOf(img) then return reply(res, 404, { error = 'Já não há essa imagem.' }) end
    res.writeHead(200, { ['Content-Type'] = 'text/plain; charset=utf-8', ['Cache-Control'] = 'no-store' })
    res.send(img:sub(i * ImgPart + 1, (i + 1) * ImgPart))
end

local function serveSite(res)
    local html = LoadResourceFile(RES, 'staff/index.html')
    res.writeHead(html and 200 or 404, { ['Content-Type'] = 'text/html; charset=utf-8', ['Cache-Control'] = 'no-store' })
    res.send(html or 'staff/index.html não encontrado')
end

local function unescape(v)
    return (v:gsub('+', ' '):gsub('%%(%x%x)', function(h) return string.char(tonumber(h, 16)) end))
end

local function parseQuery(qs)
    local q = {}
    for k, v in (qs or ''):gmatch('([^&=?]+)=([^&]*)') do q[unescape(k)] = unescape(v) end
    return q
end

-- Para o painel de administração (server/webadmin.lua).
Screens.IpOf, Screens.Reply = ipOf, reply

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
    if path == '/admin' and Screens.ServeAdmin then return Screens.ServeAdmin(req, res, parseQuery(qs)) end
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
        local old = thumbs[src]
        thumbs[src] = { img = img, at = now(), seq = seq, hist = remember(old and old.hist, seq, img) }
    elseif kind == 'live' and live[src] then
        local l = live[src]
        l.img, l.seq, l.hist = img, seq, remember(l.hist, seq, img)
    end
end)

AddEventHandler('playerDropped', function()
    local src = source
    thumbs[src], live[src], asked[src], rtc[src] = nil, nil, nil, nil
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
        for id, r in pairs(rtc) do
            if not PVP.Players[id] or t - (r.seen or 0) > 8 then rtcStop(id) end
        end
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
                if (i + turn) % slots == 0 and not live[id] and not rtc[id] then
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
    local q = parseQuery('since=12&id=3&t=ol%C3%A1+mundo%26')
    assert(q.since == '12' and q.id == '3' and q.t == 'olá mundo&')
    assert(ipOf('1.2.3.4:5678') == '1.2.3.4' and ipOf('[::ffff:1.2.3.4]:5678') == '1.2.3.4' and ipOf('ip:1.2.3.4') == '1.2.3.4')
end
