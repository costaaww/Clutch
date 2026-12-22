-- Ruína: tops, estatísticas (/stats), pedidos de ajuda à staff (/report), copiar a roupa de um colega (/copiarpreset) e
-- quem fica parado numa safe zone.
local R = Config.Ruin
local S = Ruin.Server
local fail, players, notify = S.fail, S.players, S.notify

Ruin.Social = {}
local O = Ruin.Social

local function guard(src, key, ms)
    local st = players[src]
    if not st then return nil, fail('Não estás na Ruína.') end
    if not Utils.Throttle(src, 'ruin:' .. key, ms) then return nil, fail(Config.Text.TooFast) end
    return st
end

local function int(v) return math.floor(tonumber(v) or 0) end

-- ------------------------------------------------------------------ tops e estatísticas

local NAME = "COALESCE(p.nickname, CONCAT('Jogador #', p.pid)) AS name"
local TOPS = {
    solo = function()
        return MySQL.query.await(([[SELECT %s, r.kills, r.deaths FROM pvp_ruin r JOIN pvp_players p ON p.identifier = r.identifier
            WHERE r.kills > 0 ORDER BY r.kills DESC, r.deaths LIMIT ?]]):format(NAME), { R.TopSize })
    end,
    soloMonth = function()
        return MySQL.query.await(([[SELECT %s, r.kills, r.deaths FROM pvp_ruin_month r JOIN pvp_players p ON p.identifier = r.identifier
            WHERE r.month = ? AND r.kills > 0 ORDER BY r.kills DESC, r.deaths LIMIT ?]]):format(NAME), { Ruin.Body.Month(), R.TopSize })
    end,
}
for key, field in pairs({ crew = { 'kills', 'deaths' }, crewMonth = { 'monthKills', 'monthDeaths' } }) do
    TOPS[key] = function()
        local list = {}
        for id, c in pairs(S.crews) do
            local s = Ruin.Crew.Stats(id)
            if s[field[1]] > 0 then list[#list + 1] = { name = c.name, kills = s[field[1]], deaths = s[field[2]] } end
        end
        table.sort(list, function(a, b)
            if a.kills ~= b.kills then return a.kills > b.kills end
            if a.deaths ~= b.deaths then return a.deaths < b.deaths end
            return a.name < b.name
        end)
        for i = #list, R.TopSize + 1, -1 do list[i] = nil end
        return list
    end
end

local cache = {} -- [top] = { at, rows }: lê-se da base de dados no máximo 1x por minuto

lib.callback.register('pvp:ruin:top', function(src, data)
    local st, err = guard(src, 'top', 500)
    if not st then return err end
    local kind = type(data) == 'table' and type(data.kind) == 'string' and data.kind or ''
    if not TOPS[kind] then return fail('Algo de errado aconteceu') end
    local c = cache[kind]
    if not c or S.now() - c.at > 60000 then
        local rows = {}
        for i, r in ipairs(TOPS[kind]() or {}) do rows[i] = { name = r.name, kills = int(r.kills), deaths = int(r.deaths) } end
        c = { at = S.now(), rows = rows }
        cache[kind] = c
    end
    return { ok = true, rows = c.rows }
end)

lib.callback.register('pvp:ruin:mystats', function(src)
    local st, err = guard(src, 'mystats', 500)
    if not st then return err end
    local m = MySQL.single.await('SELECT kills, deaths FROM pvp_ruin_month WHERE identifier = ? AND month = ?', { st.identifier, Ruin.Body.Month() }) or {}
    local p = PVP.Players[src]
    return { ok = true, month = { kills = int(m.kills), deaths = int(m.deaths) }, total = { kills = st.kills, deaths = st.deaths },
        bank = Ruin.Bank.Get(st.identifier), coins = p and p.coins or 0 }
end)

-- ------------------------------------------------------------------ pedidos de ajuda

-- [src de quem pediu] = { st, text, at, by = src da staff, staffSt, back = onde a staff estava }
local reports = {}

local function onDuty()
    local out = {}
    for src, st in pairs(players) do if st.staffMode and Admin.IsMod(src) then out[#out + 1] = src end end
    return out
end

local function attending(src)
    for who, r in pairs(reports) do if r.by == src then return who, r end end
    return nil
end

--- A staff volta para onde estava antes de atender.
local function sendBack(r)
    if r.by and r.back and players[r.by] == r.staffSt and not r.staffSt.dead then TriggerClientEvent('pvp:ruin:staff:moveTo', r.by, r.back) end
end

--- Comando só para quem está na Ruína (e, com staff, só para a staff em serviço).
local function command(name, staff, fn)
    RegisterCommand(name, function(src, args)
        local st = players[src]
        if not st then return end
        if staff and not Admin.IsMod(src) then return notify(src, Config.Text.NoPermission, 'error') end
        if not Utils.Throttle(src, 'ruin:cmd:' .. name, 1000) then return notify(src, Config.Text.TooFast, 'error') end
        if staff == 'duty' and not st.staffMode then return notify(src, 'Entra primeiro em serviço com /modostaff.', 'error') end
        fn(src, st, args)
    end, false)
end

command('modostaff', true, function(src, st)
    if not st.safe then return notify(src, 'Só podes mudar o modo staff numa safe zone.', 'error') end
    if st.staffMode and attending(src) then return notify(src, 'Acaba primeiro o pedido com /terminar.', 'error') end
    st.staffMode = not st.staffMode or nil
    notify(src, st.staffMode and 'Estás em serviço: recebes os pedidos de ajuda.' or 'Saíste de serviço.', 'success')
end)

command('report', false, function(src, st, args)
    if st.staffMode then return notify(src, 'Em serviço não podes pedir ajuda.', 'error') end
    local text = Ruin.CleanChat(table.concat(args, ' '))
    if not text then return notify(src, 'Uso: /report <motivo>') end
    if reports[src] then return notify(src, 'Já tens um pedido aberto. Usa /cancelar para o fechar.', 'error') end
    local staff = onDuty()
    if #staff == 0 then return notify(src, 'De momento não há staff em serviço.', 'error') end
    reports[src] = { st = st, text = text, at = S.now() }
    notify(src, 'Pedido enviado à staff.', 'success')
    for _, id in ipairs(staff) do notify(id, ('Pedido de ajuda de %s (#%s): %s'):format(st.name, tostring(st.pid), text)) end
    print(('[pvp] ruína report de %s (#%s): %s'):format(st.name, tostring(st.pid), text))
end)

command('cancelar', false, function(src)
    local r = reports[src]
    if not r then return notify(src, 'Não tens nenhum pedido aberto.', 'error') end
    if r.by then return notify(src, 'A staff já está a tratar do teu pedido.', 'error') end
    reports[src] = nil
    notify(src, 'Pedido cancelado.', 'success')
end)

command('reports', 'duty', function(src)
    local list = {}
    for _, r in pairs(reports) do list[#list + 1] = r end
    if #list == 0 then return notify(src, 'Não há pedidos de ajuda.') end
    table.sort(list, function(a, b) return a.at < b.at end)
    for i = 1, math.min(#list, 10) do
        local r = list[i]
        notify(src, ('%s (#%s): %s%s'):format(r.st.name, tostring(r.st.pid), r.text, r.by and (' [%s]'):format(r.staffSt.name) or ''))
    end
end)

command('atender', 'duty', function(src, st, args)
    if st.staffHidden == 'spectate' or st.dead then return notify(src, 'Agora não podes fazer isto.', 'error') end
    if attending(src) then return notify(src, 'Acaba primeiro o pedido com /terminar.', 'error') end
    local pid = args[1] and math.tointeger(tonumber((args[1]:gsub('^#', ''))))
    local who, r
    for id, o in pairs(reports) do -- o pedido desse ID ou, sem ID, o mais antigo
        if not o.by and players[id] == o.st and (args[1] == nil or o.st.pid == pid) and (not r or o.at < r.at) then who, r = id, o end
    end
    if args[1] ~= nil and not r then
        local _, _, why = Ruin.Target(args[1])
        if why then return notify(src, why, 'error') end
    end
    if not r or who == src then return notify(src, 'Não há nenhum pedido para atender.', 'error') end
    local ped = GetPlayerPed(src)
    local from, to = GetEntityCoords(ped), GetEntityCoords(GetPlayerPed(who))
    r.by, r.staffSt = src, st
    r.back = { x = from.x, y = from.y, z = from.z, h = GetEntityHeading(ped) }
    TriggerClientEvent('pvp:ruin:staff:moveTo', src, { x = to.x, y = to.y, z = to.z, h = 0.0 })
    notify(src, ('Estás a atender %s (#%s): %s'):format(r.st.name, tostring(r.st.pid), r.text), 'success')
    notify(who, ('%s está a tratar do teu pedido.'):format(st.name))
    print(('[pvp] ruína staff %s: atende %s'):format(st.name, r.st.name))
end)

command('terminar', 'duty', function(src)
    local who, r = attending(src)
    if not r then return notify(src, 'Não estás a atender nenhum pedido.', 'error') end
    reports[who] = nil
    sendBack(r)
    notify(src, 'Pedido terminado.', 'success')
    notify(who, 'A staff deu o teu pedido como terminado.')
end)

--- Quem pediu saiu da Ruína: o pedido fecha-se. Quem o atendia saiu: volta a ficar por atender.
local function reportStep()
    for who, r in pairs(reports) do
        if players[who] ~= r.st then
            reports[who] = nil
            sendBack(r)
            if r.by and players[r.by] == r.staffSt then notify(r.by, 'O jogador que pediu ajuda saiu.') end
        elseif r.by and players[r.by] ~= r.staffSt then
            r.by, r.staffSt, r.back = nil, nil, nil
        end
    end
end

-- ------------------------------------------------------------------ parado numa safe zone

--- Parar conta aqui? (não conta a trabalhar, morto, num carro, em staff, no test drive nem na MAIN)
local function canIdle(src, st)
    return st.safe and st.safe ~= R.SafeZones[1].id and not (st.dead or st.work or st.staffMode or st.staffHidden or st.testDrive)
        and GetVehiclePedIsIn(GetPlayerPed(src), false) == 0
end

local function idleStep()
    local out = {}
    for src, st in pairs(players) do
        local pos = GetEntityCoords(GetPlayerPed(src))
        local still = canIdle(src, st) and st.idleAt and #(pos - st.idleAt) < 0.3
        st.idleAt, st.idle = pos, still and (st.idle or 0) + 1 or 0
        if st.idle == R.IdleSeconds - 30 then notify(src, 'Estás parado. Mexe-te ou voltas ao lobby daqui a 30 s.', 'error') end
        if st.idle >= R.IdleSeconds then out[src] = st end
    end
    for src, st in pairs(out) do
        S.leave(src, st)
        TriggerClientEvent('pvp:ruin:kicked', src, 'Voltaste ao lobby por estares parado.')
    end
end

--- 1x por segundo.
function O.Step()
    reportStep()
    idleStep()
end

CreateThread(function()
    while true do
        Wait(1000)
        O.Step()
    end
end)

-- ------------------------------------------------------------------ copiar a roupa

--- O alvo é da squad ou da crew de src?
function O.SameTeam(src, target)
    local party = Party.Get(src)
    if party and party == Party.Get(target) then return true end
    local a, b = S.crewMember(players[src].identifier), S.crewMember(players[target].identifier)
    return a ~= nil and a == b
end

lib.callback.register('pvp:ruin:copy', function(src, data)
    local st, err = guard(src, 'copy', 1000)
    if not st then return err end
    local target, _, why = Ruin.Target(type(data) == 'table' and data.pid)
    if not target then return fail(why) end
    if target == src then return fail('Esse és tu.') end
    if not O.SameTeam(src, target) then return fail('Esse jogador não é da tua squad nem da tua crew.') end
    local skin = Ruin.Crew.Dress(src, Ruin.Crew.Wearing(target))
    if not skin then return fail('Esta roupa é para o outro sexo.') end
    return { ok = true, skin = skin }
end)
