-- Ruína: o que se faz a quem está no chão além de revistar — reviver e carregar — e o registo das mortes (kills do mês,
-- killfeed e /mortes). Morrer, renascer e revistar estão em server/ruin.lua. O client só pede; aqui confirma-se tudo.
local R = Config.Ruin
local S = Ruin.Server
local fail, players = S.fail, S.players

Ruin.Body = {}
local B = Ruin.Body

-- ------------------------------------------------------------------ carregar

--- src deixa de carregar (ou de ser carregado). Os dois clients largam-se.
function B.StopCarry(src, st)
    local carrier = st.carriedBy or src
    local cs = players[carrier] or st
    local target = cs.carrying
    if not target then st.carriedBy = nil return end
    cs.carrying = nil
    local ts = players[target]
    if ts then ts.carriedBy = nil end
    for _, id in ipairs({ carrier, target }) do
        if GetPlayerPed(id) ~= 0 then TriggerClientEvent('pvp:ruin:carry', id, false) end
    end
end

--- Alguém está a revistar ou a reviver este corpo?
local function bodyBusy(target)
    for _, o in pairs(players) do
        if o.robOpen == target or (o.reviving and o.reviving.target == target) then return true end
    end
    return false
end

--- O pedido de src sobre um corpo perto. Devolve o estado, o alvo e o estado dele, ou nil e o erro.
local function onBody(src, data, key)
    local st = players[src]
    if not st then return nil, fail('Não estás na Ruína.') end
    if not Utils.Throttle(src, 'ruin:' .. key, 700) then return nil, fail(Config.Text.TooFast) end
    local target = math.tointeger(tonumber(type(data) == 'table' and data.target))
    local ts = S.robTarget(src, st, target)
    if not ts or st.staffHidden then return nil, fail('Não há ninguém no chão ao pé de ti.') end
    if st.work or st.reviving or st.carrying or st.repairing then return nil, fail('Já estás ocupado.') end
    if ts.carriedBy then return nil, fail('Outro jogador está a carregar este corpo.') end
    return st, target, ts
end

lib.callback.register('pvp:ruin:carry', function(src, data)
    local st, target, ts = onBody(src, data, 'carry')
    if not st then return target end
    if bodyBusy(target) then return fail('Alguém já está a mexer neste corpo.') end
    if Ruin.Zones.At(ts.deathPos) == 'blue' then return fail('Na zona azul não se revista nem se carrega ninguém.') end
    st.carrying, ts.carriedBy = target, src
    TriggerClientEvent('pvp:ruin:carry', src, { role = 'carrying', other = target })
    TriggerClientEvent('pvp:ruin:carry', target, { role = 'carried', other = src })
    return { ok = true }
end)

RegisterNetEvent('pvp:ruin:carry:stop', function()
    local src = source
    local st = players[src]
    if st and st.carrying then B.StopCarry(src, st) end -- só quem carrega é que larga
end)

-- Larga sozinho ao morrer, ao entrar num veículo ou numa safe zone.
CreateThread(function()
    while true do
        Wait(500)
        for src, st in pairs(players) do
            if st.carrying then
                local ts = players[st.carrying]
                if not ts or not ts.down or st.dead or st.safe or GetVehiclePedIsIn(GetPlayerPed(src), false) ~= 0 then B.StopCarry(src, st) end
            end
        end
    end
end)

-- ------------------------------------------------------------------ reviver

--- Levanta-se onde está, com a vida cheia e sem colete.
function B.Revive(target, ts, message)
    local p = GetEntityCoords(GetPlayerPed(target))
    ts.deathId = (ts.deathId or 0) + 1 -- o renascer na safe zone já não acontece
    S.endDown(target, ts) -- deixa de estar no chão (já não se revista nem se carrega)
    ts.respawnAt = S.now()
    TriggerClientEvent('pvp:ruin:respawn', target, { x = p.x, y = p.y, z = p.z, h = GetEntityHeading(GetPlayerPed(target)), here = true })
    S.notify(target, message, 'success')
end

lib.callback.register('pvp:ruin:revive', function(src, data)
    local st, target, ts = onBody(src, data, 'revive')
    if not st then return target end
    if bodyBusy(target) then return fail('Alguém já está a mexer neste corpo.') end
    local job = { target = target }
    st.reviving = job
    CreateThread(function()
        for _ = 1, R.ReviveSeconds do
            Wait(1000)
            if players[src] ~= st or st.reviving ~= job then return end
            if players[target] ~= ts or S.robTarget(src, st, target) ~= ts then
                st.reviving = nil
                TriggerClientEvent('pvp:ruin:reviveStop', src)
                return
            end
        end
        st.reviving = nil
        B.Revive(target, ts, ('%s reviveu-te.'):format(st.name))
        S.notify(src, ('Reviveste %s.'):format(ts.name), 'success')
        print(('[pvp] ruína: %s reviveu %s'):format(st.name, ts.name))
    end)
    return { ok = true, seconds = R.ReviveSeconds }
end)

RegisterNetEvent('pvp:ruin:revive:stop', function()
    local st = players[source]
    if st then st.reviving = nil end
end)

-- ------------------------------------------------------------------ registo das mortes

local killers = {} -- [identifier] = os últimos que o mataram: { name, pid } (até o servidor reiniciar)

local names = {} -- hash da arma → nome do item, para a imagem do killfeed
for _, it in ipairs(Ruin.ItemList) do
    if it.type == 'weapon' then names[GetHashKey(it.name) & 0xFFFFFFFF] = it.name end
end

--- Mês atual (AAAAMM), para as tabelas do mês.
function B.Month() return tonumber(os.date('%Y%m')) end

local function addMonth(identifier, column)
    MySQL.update(([[INSERT INTO pvp_ruin_month (identifier, month, %s) VALUES (?, ?, 1)
        ON DUPLICATE KEY UPDATE %s = %s + 1]]):format(column, column, column), { identifier, B.Month() })
end

--- st foi morto por ks. weapon = hash da arma; head = o último tiro foi na cabeça.
function B.Killed(st, killer, ks, pos, weapon, head)
    addMonth(st.identifier, 'deaths')
    addMonth(ks.identifier, 'kills')
    local list = killers[st.identifier] or {}
    killers[st.identifier] = list
    list[#list + 1] = { name = ks.name, pid = ks.pid }
    if #list > R.RecentKillers then table.remove(list, 1) end
    local feed = { killer = ks.name, killerPid = ks.pid, victim = st.name, victimPid = st.pid,
        weapon = names[(math.tointeger(tonumber(weapon)) or 0) & 0xFFFFFFFF], head = head == true }
    for src, o in pairs(players) do
        local ped = GetPlayerPed(src)
        if o == ks or o == st or (ped ~= 0 and #(GetEntityCoords(ped) - pos) <= R.KillfeedRange) then
            feed.mine = o == ks and 'kill' or o == st and 'death' or nil
            TriggerClientEvent('pvp:ruin:kill', src, feed)
        end
    end
end

lib.callback.register('pvp:ruin:deaths', function(src)
    local st = players[src]
    if not st then return fail('Não estás na Ruína.') end
    return { ok = true, killers = killers[st.identifier] or {} }
end)

MySQL.ready(function()
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS pvp_ruin_month (
        identifier VARCHAR(64) NOT NULL,
        month INT NOT NULL,
        kills INT NOT NULL DEFAULT 0,
        deaths INT NOT NULL DEFAULT 0,
        PRIMARY KEY (identifier, month),
        KEY idx_ruin_month_kills (month, kills)
    )]])
end)
