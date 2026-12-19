-- Painel da staff para ver os ecrãs dos jogadores (site servido pelo próprio FXServer, sem porta nova).
--   Miniaturas: enquanto há um painel aberto, cada jogador manda uma captura pequena a cada Config.Screens.ThumbEvery s.
--   Ao vivo: a staff carrega num jogador e esse jogador passa a mandar capturas maiores seguidas (até LiveMaxFps).
--   Entrada: login com o Discord; só entra quem tem um dos cargos de Config.Screens.Roles no servidor do Discord
--   (lidos com o bot da whitelist). Convars: pvp_painel_discord_id (ID da aplicação) e pvp_painel_discord_secret (segredo,
--   só no cfg privado). Na aplicação do Discord, Redirects: <pvp_painel_url>api/callback
-- As capturas só existem em memória (nada é gravado) e só chegam ao servidor quando ele as pede.
Screens = {}

local C = Config.Screens
local RES = GetCurrentResourceName()

local states = {}   -- [state do OAuth] = expira
local sessions = {} -- [token] = { name, expires, seen }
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
    if custom ~= '' then return custom:match('/$') and custom or custom .. '/' end
    local base = GetConvar('web_baseUrl', '')
    if base ~= '' then return ('https://%s/%s/painel/'):format(base, RES) end
    return ('http://<ip-do-servidor>:30120/%s/painel/'):format(RES)
end

local allowedRoles -- definida mais abaixo

local function viewerActive() return now() - lastViewer <= 10 end

local function header(req, name)
    if type(req.headers) ~= 'table' then return nil end
    for k, v in pairs(req.headers) do
        if type(k) == 'string' and k:lower() == name then return v end
    end
end

local function auth(req, query)
    -- O token vem no endereço (?t=) e/ou no cabeçalho X-Token: alguns proxies (cfx.re) tiram cabeçalhos próprios.
    local cookie = (header(req, 'cookie') or ''):match('pvp_painel=(%w+)')
    local token = (query and query.t ~= '' and query.t) or header(req, 'x-token') or cookie
    local s = token and sessions[token]
    if not s and cookie and cookie ~= token then token, s = cookie, sessions[cookie] end
    if not s then return nil, token and 'sessão desconhecida' or 'sem sessão' end
    if s.expires < now() then sessions[token] = nil return nil, 'sessão expirada' end
    s.seen = now()
    lastViewer = now()
    -- De 10 em 10 min volta a ver os cargos: quem perder o cargo de staff no Discord sai do painel.
    if s.discord and now() - (s.checked or 0) > 600 then
        s.checked = now()
        CreateThread(function()
            local roles, err = Whitelist.FetchRoles(s.discord)
            if (roles and not allowedRoles(roles)) or err == 404 then
                sessions[token] = nil
                print(('[pvp] painel da staff: %s perdeu o acesso (cargos do Discord)'):format(s.name))
            end
        end)
    end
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

local function urlencode(v)
    return (tostring(v):gsub('[^%w%-_%.~]', function(c) return ('%%%02X'):format(c:byte()) end))
end

local function discordConfig()
    local id, secret = GetConvar('pvp_painel_discord_id', ''), GetConvar('pvp_painel_discord_secret', '')
    if id == '' or secret == '' then return nil end
    return id, secret, Screens.SiteUrl() .. 'api/callback'
end

local function redirect(res, url, cookie)
    local headers = { Location = url, ['Cache-Control'] = 'no-store' }
    if cookie then headers['Set-Cookie'] = cookie end
    res.writeHead(302, headers)
    res.send('')
end

--- Volta ao site com o resultado no "#" do endereço (não fica nos logs nem no histórico do servidor).
local function backToSite(res, params) redirect(res, Screens.SiteUrl() .. '#' .. params) end
local function loginError(res, text) backToSite(res, 'erro=' .. urlencode(text)) end

function allowedRoles(roles)
    for _, r in ipairs(roles or {}) do
        for _, want in ipairs(C.Roles) do if r == want then return true end end
    end
    return false
end

routes['GET /api/discord'] = function(_, res)
    local id, _, uri = discordConfig()
    if not id then return loginError(res, 'O login com o Discord ainda não está configurado no servidor.') end
    for k, v in pairs(states) do if v < now() then states[k] = nil end end
    local state = randomToken(24)
    states[state] = now() + 300
    redirect(res, ('https://discord.com/oauth2/authorize?client_id=%s&response_type=code&scope=identify&redirect_uri=%s&state=%s')
        :format(urlencode(id), urlencode(uri), state))
end

-- O FXServer não entrega respostas dadas mais tarde (depois de um PerformHttpRequest): a resposta perde-se e o browser
-- fica sem a sessão. Por isso o callback responde logo com uma página "A confirmar…" que vai perguntando a
-- api/finish até a troca com o Discord acabar. O callback pode chegar 2 vezes com o mesmo state: só a 1.ª conta.
local logins = {} -- [state] = { done = bool, token, name, error, expires }

local function waitingPage(res, state)
    res.writeHead(200, { ['Content-Type'] = 'text/html; charset=utf-8', ['Cache-Control'] = 'no-store' })
    res.send(([[<!DOCTYPE html><html lang="pt"><head><meta charset="utf-8"><title>Clutch · Painel da staff</title>
<style>body{margin:0;min-height:100vh;display:grid;place-items:center;background:#0b0d12;color:#e8eaef;font:15px system-ui,sans-serif}</style>
</head><body><div id="m">A confirmar com o Discord…</div><script>
(function () {
  var tries = 0
  function go(q) { location.replace('../' + q) }
  function ask() {
    fetch('finish?state=%s&_=' + Date.now(), { cache: 'no-store' }).then(function (r) { return r.json() }).then(function (d) {
      if (d.token) { try { localStorage.setItem('clutchStaffToken', d.token) } catch (e) {} return go('?t=' + encodeURIComponent(d.token)) }
      if (d.error) return go('?erro=' + encodeURIComponent(d.error))
      if (++tries > 40) return go('?erro=' + encodeURIComponent('O Discord demorou demasiado. Tenta outra vez.'))
      setTimeout(ask, 500)
    }).catch(function () { if (++tries > 40) return go(''); setTimeout(ask, 1000) })
  }
  ask()
})()
</script></body></html>]]):format(state))
end

routes['GET /api/callback'] = function(_, res, _, query)
    local id, secret, uri = discordConfig()
    local state = (query.state or ''):match('^%w+$') or ''
    if logins[state] then return waitingPage(res, state) end -- 2.ª chamada com o mesmo state
    if not id or not states[state] or states[state] < now() then return loginError(res, 'O login expirou. Tenta outra vez.') end
    states[state] = nil
    if (query.code or '') == '' then return loginError(res, 'Login cancelado no Discord.') end
    local login = { done = false, expires = now() + 120 }
    logins[state] = login
    local function fail(text) login.done, login.error = true, text end
    local form = ('client_id=%s&client_secret=%s&grant_type=authorization_code&code=%s&redirect_uri=%s')
        :format(urlencode(id), urlencode(secret), urlencode(query.code), urlencode(uri))
    PerformHttpRequest('https://discord.com/api/v10/oauth2/token', function(status, body)
        local ok, tok = pcall(json.decode, body or '')
        if status ~= 200 or not ok or type(tok) ~= 'table' or not tok.access_token then
            print(('^1[pvp] painel da staff: o Discord recusou o login (HTTP %s)^7'):format(tostring(status)))
            return fail('O Discord recusou o login. Tenta outra vez.')
        end
        PerformHttpRequest('https://discord.com/api/v10/users/@me', function(status2, body2)
            local ok2, user = pcall(json.decode, body2 or '')
            if status2 ~= 200 or not ok2 or type(user) ~= 'table' or not user.id then
                return fail('Não consegui ler a tua conta do Discord.')
            end
            CreateThread(function()
                local roles = Whitelist.FetchRoles(user.id)
                local name = user.global_name or user.username or tostring(user.id)
                if not allowedRoles(roles) then
                    print(('[pvp] painel da staff: recusado %s (Discord %s), sem cargo de staff'):format(name, user.id))
                    return fail(roles and 'A tua conta do Discord não tem o cargo de Staff nem de Owner.'
                        or 'Não consegui ler os teus cargos no Discord do Clutch (tens de estar no servidor).')
                end
                local token = randomToken(40)
                sessions[token] = { name = name, discord = user.id, expires = now() + C.SessionHours * 3600, seen = now(), checked = now() }
                print(('[pvp] painel da staff: entrou %s (Discord %s)'):format(name, user.id))
                login.done, login.token, login.name = true, token, name
            end)
        end, 'GET', '', { Authorization = 'Bearer ' .. tok.access_token })
    end, 'POST', form, { ['Content-Type'] = 'application/x-www-form-urlencoded' })
    waitingPage(res, state)
end

routes['GET /api/finish'] = function(_, res, _, query)
    local state = query.state or ''
    local login = logins[state]
    for k, v in pairs(logins) do if v.expires < now() then logins[k] = nil end end
    if not login then return reply(res, 200, { error = 'O login expirou. Tenta outra vez.' }) end
    if not login.done then return reply(res, 200, { wait = true }) end
    logins[state] = nil
    if login.error then return reply(res, 200, { error = login.error }) end
    res.writeHead(200, {
        ['Content-Type'] = 'application/json; charset=utf-8', ['Cache-Control'] = 'no-store',
        ['Set-Cookie'] = ('pvp_painel=%s; Path=/%s/painel/; Max-Age=%d; HttpOnly; SameSite=Lax'):format(login.token, RES, C.SessionHours * 3600),
    })
    res.send(json.encode({ token = login.token, name = login.name }))
end

routes['GET /api/logout'] = function(req, res, _, query)
    local token = query.t or ''
    if sessions[token] then sessions[token] = nil end
    local cookie = (header(req, 'cookie') or ''):match('pvp_painel=(%w+)')
    if cookie then sessions[cookie] = nil end
    res.writeHead(200, { ['Content-Type'] = 'application/json', ['Set-Cookie'] = ('pvp_painel=; Path=/%s/painel/; Max-Age=0'):format(RES) })
    res.send('{}')
end

routes['GET /api/players'] = function(req, res, _, query)
    local s, why = auth(req, query)
    if not s then return reply(res, 401, { error = 'Sessão terminada.', why = why }) end
    reply(res, 200, { name = s.name, now = now(), every = C.ThumbEvery, players = playerList(tonumber(query.since) or 0), seq = seq })
end

routes['GET /api/live'] = function(req, res, _, query)
    local s, why = auth(req, query)
    if not s then return reply(res, 401, { error = 'Sessão terminada.', why = why }) end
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
    local text = ('Painel dos ecrãs: abre %s e entra com o Discord (precisas do cargo de Staff ou Owner).'):format(Screens.SiteUrl())
    if src == 0 then return print('[pvp] ' .. text) end
    PVP.Notify(src, 'info', text)
    TriggerClientEvent('chat:addMessage', src, { args = { 'Painel', text } })
end
RegisterCommand('painel', command, false)
print(('[pvp] painel da staff ativo: %s%s'):format(Screens.SiteUrl(), discordConfig() and '' or ' (falta pvp_painel_discord_id/pvp_painel_discord_secret)'))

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
    assert(urlencode('a b/é') == 'a%20b%2F%C3%A9')
    assert(allowedRoles({ 'x', C.Roles[1] }) and not allowedRoles({ 'x' }) and not allowedRoles(nil))
end
