-- Ruína: territórios de crew. Uma crew que ganha uma dominação (server/ruin_doms.lua) num sítio sem dono fica com ele. Cada
-- território rende Territory.Income por dia, à meia-noite do servidor, para o stash da crew. Um sítio com dono só muda de
-- mãos numa guerra, que o líder ou um sub-líder de outra crew marca e paga no menu da crew e começa às Territory.War.Hour.
local R = Config.Ruin
local C, W = R.Territory, R.Territory.War
local PLACES = R.Domination.Crew.Places
local S = Ruin.Server
local fail, players, notify, fmt, crews = S.fail, S.players, S.notify, S.fmt, S.crews

Ruin.Territory = {}
local T = Ruin.Territory

local owned = {}    -- [sítio] = { crew = id, since = os.time(), paid = dia do último pagamento (aaaammdd) }
local wars = {}     -- [sítio] = { id, place, attacker, defender, by = identifier, cost, at = os.time(), live, warned }
local declared = {} -- [id da crew] = dia em que declarou a última guerra (aaaammdd)
local busy = false  -- está a gravar uma guerra
local loaded = false

function T.Clock() return os.time() end -- os testes trocam o relógio
local function day(t) return tonumber(os.date('%Y%m%d', t)) end
local function when(t) return os.date('%d/%m, %H:%M', t) end
local function crewName(id) return crews[id] and crews[id].name or '?' end

-- ------------------------------------------------------------------ avisos

--- Aviso aos membros online das crews ids ({ [id] = true }), na Ruína ou fora dela. everyone: também a todos na Ruína.
local function tell(ids, text, kind, everyone)
    for src, p in pairs(PVP.Players) do
        local c = S.crewMember(p.identifier)
        local member = c and ids[c.id]
        if players[src] then
            if everyone or member then notify(src, text, kind) end
        elseif member then
            PVP.Notify(src, kind or 'info', text)
        end
    end
end
local function sides(w) return { [w.attacker] = true, [w.defender or -1] = true } end

-- ------------------------------------------------------------------ donos

function T.Owner(place) return owned[place] and owned[place].crew end

--- Quantos territórios tem a crew. attacks: conta também os que tem uma guerra marcada para conquistar.
local function count(crewId, attacks)
    local n = 0
    for _, o in pairs(owned) do if o.crew == crewId then n = n + 1 end end
    for _, w in pairs(attacks and wars or {}) do if w.attacker == crewId then n = n + 1 end end
    return n
end

--- O sítio passa para a crew (nil = fica sem dono). O primeiro pagamento é na meia-noite seguinte.
local function setOwner(place, crewId)
    local t = T.Clock()
    owned[place] = crewId and { crew = crewId, since = t, paid = day(t) } or nil
    MySQL.insert([[INSERT INTO pvp_ruin_territories (place, crew_id, since, paid) VALUES (?, ?, ?, ?)
        ON DUPLICATE KEY UPDATE crew_id = VALUES(crew_id), since = VALUES(since), paid = VALUES(paid)]], { place, crewId or 0, t, day(t) })
end

--- Uma crew ganhou a dominação de um sítio.
function T.Won(place, crewId)
    if not loaded or not crews[crewId] or owned[place] then return end
    if count(crewId, true) >= C.Max then
        return tell({ [crewId] = true }, ('A tua crew já tem %d territórios, o máximo.'):format(C.Max))
    end
    setOwner(place, crewId)
    tell({ [crewId] = true }, ('%s é agora um território da crew %s.'):format(place, crewName(crewId)), 'success', true)
end

-- ------------------------------------------------------------------ guerras

--- A próxima hora de guerra com pelo menos W.Notice horas de aviso.
function T.NextWar(t)
    local d = os.date('*t', t)
    local function at(add) return os.time({ year = d.year, month = d.month, day = d.day + add, hour = W.Hour, min = 0, sec = 0 }) end
    local today = at(0)
    return today - t >= W.Notice * 3600 and today or at(1)
end

local function closeWar(w, state)
    if wars[w.place] == w then wars[w.place] = nil end
    if w.id then MySQL.update('UPDATE pvp_ruin_wars SET state = ? WHERE id = ?', { state, w.id }) end
end

--- Acaba sem ninguém a jogar: quem a pagou recebe o dinheiro no banco.
local function cancelWar(w)
    closeWar(w, 'cancelled')
    if w.live then Ruin.Doms.StopWar(w.place) end
    if (w.cost or 0) > 0 and not Ruin.Bank.Add(w.by, w.cost) then
        print(('[pvp] ruína: não foi possível devolver $%d a %s (guerra %s)'):format(w.cost, w.by, tostring(w.id)))
    end
    tell(sides(w), ('A guerra por %s foi cancelada.'):format(w.place), 'info', true)
end

--- Fim da guerra. winner = crew que ganhou (nil = ninguém); absent = 'attacker' ou 'defender' se um lado não apareceu.
local function endWar(w, winner, absent)
    local ids, name = sides(w), crewName(w.attacker)
    if winner == w.attacker and crews[winner] and count(winner) < C.Max then
        closeWar(w, 'won')
        setOwner(w.place, winner)
        tell(ids, (absent == 'defender' and 'Ninguém defendeu %s: o território passa para a crew %s.'
            or 'A guerra por %s acabou: o território passa para a crew %s.'):format(w.place, name), 'info', true)
    else
        closeWar(w, 'held')
        if absent == 'attacker' then
            tell(ids, ('A crew %s não apareceu na guerra por %s e perdeu o dinheiro.'):format(name, w.place), 'info', true)
        elseif w.defender and crews[w.defender] then
            tell(ids, ('A crew %s defendeu %s.'):format(crewName(w.defender), w.place), 'info', true)
        else
            tell(ids, ('A guerra por %s acabou sem mudar de dono.'):format(w.place), 'info', true)
        end
    end
    print(('[pvp] ruína: guerra por %s acabou (atacou %s)'):format(w.place, name))
end

--- test: guerra da staff, em que basta 1 vivo de cada lado e só se espera TestShowMinutes pelo outro.
local function startWar(w, test)
    w.live = true
    for _, p in ipairs(PLACES) do
        if p.name == w.place then
            Ruin.Doms.StartWar({ place = p, attacker = w.attacker, defender = w.defender, minAlive = test and 1 or W.MinAlive,
                showMinutes = test and W.TestShowMinutes or W.ShowMinutes, minutes = W.Minutes,
                done = function(winner, absent) endWar(w, winner, absent) end })
        end
    end
    tell(sides(w), ('Começou a guerra por %s. A crew %s está a atacar.'):format(w.place, crewName(w.attacker)), 'info', true)
end

--- Porque é que esta crew não pode atacar este sítio (nil = pode).
local function whyNot(c, place)
    local o = owned[place]
    if not o then return 'Este sítio não tem dono: ganha-se numa dominação.' end
    if o.crew == c.id then return 'Este território já é da tua crew.' end
    if wars[place] then return 'Já há uma guerra marcada para este território.' end
    if declared[c.id] == day(T.Clock()) then return 'A tua crew já declarou uma guerra hoje.' end
    if count(c.id, true) >= C.Max then return ('A tua crew já tem %d territórios, o máximo.'):format(C.Max) end
    return nil
end

--- Quem manda na crew de src, ou nil + a resposta de erro.
local function guard(src, key, role)
    local st = players[src]
    if not st then return nil, fail('Não estás na Ruína.') end
    if not Utils.Throttle(src, 'ruin:territory:' .. key, 500) then return nil, fail(Config.Text.TooFast) end
    if not loaded then return nil, fail(Config.Text.ServerError) end
    local c, me = S.crewMember(st.identifier)
    if not c then return nil, fail('Não estás numa crew.') end
    if me.role < role then return nil, fail('O teu cargo na crew não deixa fazer isto.') end
    return st, c, me
end

local function declare(src, st, c, place)
    local defender, t = owned[place].crew, T.Clock()
    local refund, done = Ruin.Bank.Pay(src, st.identifier, W.Cost, 'Guerra de crews')
    if not refund then return fail(('Declarar guerra custa $%s e não tens dinheiro suficiente.'):format(fmt(W.Cost))) end
    local at = T.NextWar(t)
    local ok, id = pcall(MySQL.insert.await, [[INSERT INTO pvp_ruin_wars (place, attacker, defender, identifier, cost, starts_at, day)
        VALUES (?, ?, ?, ?, ?, ?, ?)]], { place, c.id, defender, st.identifier, W.Cost, at, day(t) })
    if not ok or not id then
        refund()
        return fail(Config.Text.ServerError)
    end
    local w = { id = id, place = place, attacker = c.id, defender = defender, by = st.identifier, cost = W.Cost, at = at }
    if crews[c.id] ~= c or T.Owner(place) ~= defender or wars[place] then -- mudou enquanto se pagava
        closeWar(w, 'cancelled')
        refund()
        return fail(Config.Text.TooFast)
    end
    wars[place], declared[c.id] = w, day(t)
    done()
    tell(sides(w), ('A crew %s declarou guerra à crew %s por %s. Começa a %s.'):format(c.name, crewName(defender), place, when(at)), 'info', true)
    print(('[pvp] ruína: %s (%s) declarou guerra por %s'):format(st.name, c.name, place))
    return { ok = true }
end

lib.callback.register('pvp:ruin:territory:war', function(src, data)
    local st, c = guard(src, 'war', S.CREW_ROLE.SUBLEADER)
    if not st then return c end
    local p = PLACES[math.tointeger(tonumber(type(data) == 'table' and data.index)) or -1]
    if not p or st.dead then return fail('Algo de errado aconteceu') end
    local why = whyNot(c, p.name)
    if why then return fail(why) end
    if busy then return fail(Config.Text.TooFast) end
    busy = true
    local ok, res = pcall(declare, src, st, c, p.name)
    busy = false
    if ok then return res end
    print('[pvp] ruína: erro a declarar guerra: ' .. tostring(res))
    return fail(Config.Text.ServerError)
end)

--- O menu dos territórios (menu da crew).
lib.callback.register('pvp:ruin:territory:menu', function(src)
    local st, c, me = guard(src, 'menu', S.CREW_ROLE.ROOKIE)
    if not st then return c end
    local rows = {}
    for i, p in ipairs(PLACES) do
        local o, w = owned[p.name], wars[p.name]
        rows[i] = { index = i, name = p.name, owner = o and crewName(o.crew) or nil, since = o and os.date('%d/%m', o.since) or nil,
            war = w and { by = crewName(w.attacker), live = w.live, at = when(w.at) } or nil,
            attack = me.role >= S.CREW_ROLE.SUBLEADER and whyNot(c, p.name) == nil }
    end
    return { ok = true, rows = rows, cost = fmt(W.Cost), next = when(T.NextWar(T.Clock())) }
end)

-- ------------------------------------------------------------------ mapa

local function payload()
    local out, sig = {}, {}
    for i, p in ipairs(PLACES) do
        local crewId = T.Owner(p.name)
        if crewId and crews[crewId] then
            out[#out + 1] = { index = i, crew = crewName(crewId), colour = C.Colours[(crewId - 1) % #C.Colours + 1] }
            sig[#sig + 1] = i .. ':' .. crewId .. ':' .. crewName(crewId)
        end
    end
    return out, table.concat(sig, '|')
end

local lastSig = ''
local function push()
    local data, sig = payload()
    if sig == lastSig then return end
    lastSig = sig
    for src in pairs(players) do TriggerClientEvent('pvp:ruin:territories', src, data) end
end

lib.callback.register('pvp:ruin:territories:get', function(src)
    if not players[src] then return fail('Não estás na Ruína.') end
    return { ok = true, list = (payload()) }
end)

-- ------------------------------------------------------------------ rendimento

--- Paga um território. Com o stash cheio fica por pagar e tenta-se outra vez daqui a um minuto.
local function income(place, o, today)
    local ids = { [o.crew] = true }
    if Ruin.Crew.Income(o.crew, C.Income, place) then
        o.paid, o.retry = today, nil
        MySQL.update('UPDATE pvp_ruin_territories SET paid = ? WHERE place = ?', { today, place })
        tell(ids, ('O território %s rendeu $%s para o stash da crew.'):format(place, fmt(C.Income)), 'success')
    else
        if not o.retry then tell(ids, ('O stash da crew está cheio: o território %s ainda não pagou.'):format(place), 'error') end
        o.retry = T.Clock() + 60
    end
end

--- 1x por segundo: donos que se desfizeram, pagamentos, avisos e começo das guerras.
function T.Update()
    if not loaded then return end
    local t = T.Clock()
    local today = day(t)
    for _, p in ipairs(PLACES) do -- pelos sítios: durante a volta mudam os donos e as guerras
        local o, w = owned[p.name], wars[p.name]
        if o and not crews[o.crew] then -- a crew desfez-se
            setOwner(p.name, nil)
            o = nil
            if w and not w.live then cancelWar(w) w = nil end
        end
        if o and o.paid < today and (o.retry or 0) <= t then income(p.name, o, today) end
        if w and not w.live then
            if not crews[w.attacker] or t >= w.at + W.Minutes * 60 then -- desfez-se, ou o servidor esteve desligado à hora
                cancelWar(w)
            elseif t >= w.at then
                startWar(w)
            elseif not w.warned and w.at - t <= W.Warn * 60 then
                w.warned = true
                tell(sides(w), ('A guerra por %s começa dentro de %d minutos.'):format(p.name, math.max(1, math.ceil((w.at - t) / 60))), 'info', true)
            end
        end
    end
    push()
end

-- ------------------------------------------------------------------ staff

local ACCENTS = { ['á'] = 'a', ['à'] = 'a', ['â'] = 'a', ['ã'] = 'a', ['é'] = 'e', ['ê'] = 'e', ['í'] = 'i', ['ó'] = 'o', ['ô'] = 'o', ['õ'] = 'o', ['ú'] = 'u', ['ç'] = 'c',
    ['Á'] = 'a', ['À'] = 'a', ['Â'] = 'a', ['Ã'] = 'a', ['É'] = 'e', ['Ê'] = 'e', ['Í'] = 'i', ['Ó'] = 'o', ['Ô'] = 'o', ['Õ'] = 'o', ['Ú'] = 'u', ['Ç'] = 'c' }
local function plain(s) return (s:gsub('[\xC2-\xDF][\x80-\xBF]', ACCENTS):lower()) end

--- "stab city lobos do sul" → 'Stab City', 'lobos do sul'. Sem ligar a maiúsculas nem a acentos.
function T.Parse(text)
    text = plain(text)
    for _, p in ipairs(PLACES) do
        local name = plain(p.name)
        if text == name then return p.name, '' end
        if text:sub(1, #name + 1) == name .. ' ' then return p.name, text:sub(#name + 2) end
    end
end

local function findCrew(name)
    for _, c in pairs(crews) do if plain(c.name) == name then return c end end
end

local USAGE = 'Uso: /ruina territorio listar | limpar <sítio> | dar <sítio> <crew> | guerra <sítio> <crew> | pagar'

--- /ruina territorio ... (args = as palavras a seguir a "territorio").
function T.Staff(args)
    if not loaded then return false, Config.Text.ServerError end
    local action = (args[1] or ''):lower()
    if action == 'listar' then
        local out = {}
        for i, p in ipairs(PLACES) do
            local w = wars[p.name]
            out[i] = p.name .. ': ' .. (owned[p.name] and crewName(owned[p.name].crew) or 'sem dono')
                .. (w and (' (guerra de %s, %s)'):format(crewName(w.attacker), w.live and 'a decorrer' or when(w.at)) or '')
        end
        return true, table.concat(out, ' · ')
    elseif action == 'pagar' then
        local n = 0
        for place, o in pairs(owned) do
            if crews[o.crew] then income(place, o, day(T.Clock())) n = n + 1 end
        end
        return n > 0, n > 0 and ('Pagos %d territórios.'):format(n) or 'Nenhum território tem dono.'
    elseif action ~= 'limpar' and action ~= 'dar' and action ~= 'guerra' then
        return false, USAGE
    end
    local place, rest = T.Parse(table.concat(args, ' ', 2))
    if not place then return false, 'Sítio desconhecido.' end
    local w = wars[place]
    if action == 'limpar' then
        if w then cancelWar(w) end
        if owned[place] then setOwner(place, nil) end
        return true, ('%s ficou sem dono.'):format(place)
    end
    local c = findCrew(rest)
    if not c then return false, 'Não existe nenhuma crew com esse nome.' end
    if w then return false, 'Já há uma guerra marcada para este território.' end
    if action == 'dar' then
        setOwner(place, c.id)
        return true, ('%s ficou da crew %s.'):format(place, c.name)
    end
    if T.Owner(place) == c.id then return false, 'Esse território já é dessa crew.' end
    w = { place = place, attacker = c.id, defender = T.Owner(place), at = T.Clock() }
    wars[place] = w
    startWar(w, true)
    return true, ('Guerra de teste em %s: basta 1 vivo.'):format(place)
end

-- ------------------------------------------------------------------ base de dados e ciclo

CreateThread(function()
    while not S.ready() do Wait(200) end -- as crews têm de estar carregadas
    -- crew_id 0 = sem dono. since e starts_at: segundos (os.time). paid e day: aaaammdd.
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS pvp_ruin_territories (
        place VARCHAR(32) NOT NULL PRIMARY KEY, crew_id INT NOT NULL DEFAULT 0,
        since BIGINT NOT NULL DEFAULT 0, paid INT NOT NULL DEFAULT 0
    )]])
    -- state: pending (marcada), won (o atacante ficou com ele), held (não mudou de dono), cancelled.
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS pvp_ruin_wars (
        id INT NOT NULL AUTO_INCREMENT PRIMARY KEY, place VARCHAR(32) NOT NULL, attacker INT NOT NULL, defender INT NOT NULL,
        identifier VARCHAR(64) NOT NULL, cost INT NOT NULL, starts_at BIGINT NOT NULL, day INT NOT NULL,
        state VARCHAR(10) NOT NULL DEFAULT 'pending', created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
        KEY idx_ruin_wars_state (state)
    )]])
    local function n(v) return math.tointeger(tonumber(v)) or 0 end
    for _, r in ipairs(MySQL.query.await('SELECT place, crew_id, since, paid FROM pvp_ruin_territories WHERE crew_id > 0') or {}) do
        owned[r.place] = { crew = n(r.crew_id), since = n(r.since), paid = n(r.paid) }
    end
    for _, r in ipairs(MySQL.query.await("SELECT * FROM pvp_ruin_wars WHERE state = 'pending' ORDER BY id") or {}) do
        wars[r.place] = { id = n(r.id), place = r.place, attacker = n(r.attacker), defender = n(r.defender), by = r.identifier,
            cost = n(r.cost), at = n(r.starts_at) }
    end
    for _, r in ipairs(MySQL.query.await("SELECT attacker, MAX(day) AS day FROM pvp_ruin_wars WHERE state <> 'cancelled' GROUP BY attacker") or {}) do
        declared[n(r.attacker)] = n(r.day)
    end
    loaded = true
    while true do
        Wait(1000)
        T.Update()
    end
end)

-- Autoverificação
do
    local function at(d, h, m) return os.time({ year = 2026, month = 12, day = d, hour = h, min = m or 0, sec = 0 }) end
    assert(T.NextWar(at(23, 18)) == at(23, W.Hour) and T.NextWar(at(23, 18, 1)) == at(24, W.Hour)) -- 3 h de aviso
    assert(T.NextWar(at(31, 22)) == os.time({ year = 2027, month = 1, day = 1, hour = W.Hour, min = 0, sec = 0 }))
    local place, rest = T.Parse('cacadores Lobos do Sul')
    assert(place == 'Caçadores' and rest == 'lobos do sul' and T.Parse('stab') == nil and T.Parse('STAB CITY') == 'Stab City')
end
