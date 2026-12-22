-- Menu e comandos da staff na Ruína (F9, /ruina): jogadores da Ruína, noclip, ir ter / trazer, spectate, curar,
-- reviver, dar e tirar dinheiro e itens, ver o inventário e mandar para o lobby. Tudo é validado aqui (Admin.IsMod);
-- o client só faz o que o servidor devolve. Os jogadores escolhem-se pelo ID permanente (o "#N" do jogo).
-- O bot do Discord usa as mesmas ações pelos exports do fim (ruinStaff, ruinPlayers).
local R = Config.Ruin
local T = Config.Text
local ITEMS = Ruin.Items
local S = Ruin.Server
local I = Ruin.Inv
local players = S.players

local OK = { ok = true }
local fail = S.fail

local function zoneLabel(st)
    local z = st.safe and Ruin.ZoneById(st.safe)
    return z and z.label or 'Mundo'
end

--- "#12", "12" ou 12 → source do jogador com esse ID permanente que está na Ruína (e o estado dele).
local function targetOf(v)
    local pid = math.tointeger(tonumber((tostring(v or ''):gsub('^#', ''))))
    local src = pid and PVP.SourceFromPid(pid)
    if not src or not players[src] then return nil end
    return src, players[src]
end

local function itemArg(v)
    local name = type(v) == 'string' and v:lower() or ''
    if ITEMS[name] then return name end
    if ITEMS['weapon_' .. name] then return 'weapon_' .. name end -- /ruina giveitem 12 pistol
    return nil
end

local function countArg(v, default)
    local n = math.tointeger(tonumber(v)) or default
    return (n and n >= 1 and n <= 1000) and n or nil
end

local function stopSpectate(src, st)
    if st.staffHidden ~= 'spectate' then return end
    st.staffHidden, st.spectating = nil, nil
    SetPlayerRoutingBucket(src, R.Bucket)
end

--- Lista para o menu: os jogadores da Ruína e os itens (para dar e tirar).
local function playerList()
    local out = {}
    for src, st in pairs(players) do
        out[#out + 1] = { id = src, pid = st.pid, name = st.name, zone = zoneLabel(st), money = I.Money(src), dead = st.dead == true,
            hidden = st.staffHidden ~= nil }
    end
    table.sort(out, function(a, b) return (a.pid or 0) < (b.pid or 0) end)
    return out
end

local itemList = {}
for _, it in ipairs(Ruin.ItemList) do itemList[#itemList + 1] = { name = it.name, label = it.label, type = it.type } end

-- Ações. by = o nome de quem fez (para o registo); src = a staff na Ruína (nil quando vem do Discord).
-- Devolvem { ok, message } e, para o client da staff, pos (ir ter), spectate (source do alvo) ou noclip.
local Actions = {}

function Actions.goTo(src, st, data)
    local target, ts = targetOf(data.pid)
    if not target then return fail('Esse jogador não está na Ruína.') end
    if target == src then return fail('Esse és tu.') end
    stopSpectate(src, st)
    local p = GetEntityCoords(GetPlayerPed(target))
    return { ok = true, pos = { x = p.x, y = p.y, z = p.z + 1.0 }, message = ('Foste ter com %s.'):format(ts.name) }
end

function Actions.bring(src, st, data)
    local target, ts = targetOf(data.pid)
    if not target then return fail('Esse jogador não está na Ruína.') end
    if target == src then return fail('Esse és tu.') end
    if ts.dead then return fail('Esse jogador está morto.') end
    local ped = GetPlayerPed(src)
    local p, h = GetEntityCoords(ped), GetEntityHeading(ped)
    local fx, fy = -math.sin(math.rad(h)), math.cos(math.rad(h)) -- 2 m à frente da staff
    TriggerClientEvent('pvp:ruin:staff:moveTo', target, { x = p.x + fx * 2.0, y = p.y + fy * 2.0, z = p.z, h = (h + 180.0) % 360.0 })
    S.notify(target, 'A staff trouxe-te até ela.')
    return { ok = true, message = ('Trouxeste %s.'):format(ts.name) }
end

function Actions.spectate(src, st, data)
    local target, ts = targetOf(data.pid)
    if not target then return fail('Esse jogador não está na Ruína.') end
    if target == src then return fail('Esse és tu.') end
    st.staffHidden, st.spectating = 'spectate', target
    SetPlayerRoutingBucket(src, R.Bucket)
    local p = GetEntityCoords(GetPlayerPed(target))
    return { ok = true, spectate = target, pos = { x = p.x, y = p.y, z = p.z }, name = ts.name, message = ('A ver %s. Backspace para sair.'):format(ts.name) }
end

function Actions.stopSpectate(src, st)
    local was = st.staffHidden == 'spectate'
    stopSpectate(src, st)
    return { ok = true, stopSpectate = true, message = was and 'Deixaste de ver.' or nil }
end

function Actions.noclip(src, st, data)
    if st.staffHidden == 'spectate' then return fail('Sai primeiro do spectate.') end
    local on = data.on == true
    st.staffHidden = on and 'noclip' or nil
    return { ok = true, noclip = on }
end

function Actions.heal(_, _, data)
    local target, ts = targetOf(data.pid)
    if not target then return fail('Esse jogador não está na Ruína.') end
    if ts.dead then return fail('Esse jogador está morto. Usa reviver.') end
    TriggerClientEvent('pvp:ruin:staff:heal', target)
    return { ok = true, message = ('%s ficou com a vida e o colete cheios.'):format(ts.name) }
end

function Actions.revive(_, _, data)
    local target, ts = targetOf(data.pid)
    if not target then return fail('Esse jogador não está na Ruína.') end
    if not ts.dead then return fail('Esse jogador não está morto.') end
    Ruin.Body.Revive(target, ts, 'A staff reviveu-te.')
    return { ok = true, message = ('%s foi revivido.'):format(ts.name) }
end

function Actions.points(_, _, data, by)
    local target, ts = targetOf(data.pid)
    if not target then return fail('Esse jogador não está na Ruína.') end
    local v = math.tointeger(tonumber(data.value))
    if not v or v == 0 or math.abs(v) > 100000000 then return fail('Quantidade inválida.') end
    local before = I.Money(target)
    if v > 0 then
        if not I.AddMoney(target, v) then return fail(('%s não tem espaço no inventário.'):format(ts.name)) end
    elseif before > 0 then
        I.TakeMoney(target, math.min(before, -v))
    end
    local after = I.Money(target)
    local diff = after - before
    if diff ~= 0 then
        S.notify(target, diff > 0 and ('A staff deu-te $%s.'):format(S.fmt(diff)) or ('A staff tirou-te $%s.'):format(S.fmt(-diff)), diff > 0 and 'success' or 'error')
    end
    return { ok = true, message = ('%s tem agora $%s.'):format(ts.name, S.fmt(after)), log = ('%+d de dinheiro a %s'):format(diff, ts.name) }
end

function Actions.giveItem(_, _, data)
    local target, ts = targetOf(data.pid)
    if not target then return fail('Esse jogador não está na Ruína.') end
    local name, n = itemArg(data.item), countArg(data.count, 1)
    if not name then return fail('Item desconhecido.') end
    if not n then return fail('Quantidade inválida.') end
    if not I.Add(target, name, n) then return fail(('%s não tem espaço no inventário.'):format(ts.name)) end
    S.notify(target, ('A staff deu-te %dx %s.'):format(n, ITEMS[name].label), 'success')
    return { ok = true, message = ('Deste %dx %s a %s.'):format(n, ITEMS[name].label, ts.name) }
end

function Actions.takeItem(_, _, data)
    local target, ts = targetOf(data.pid)
    if not target then return fail('Esse jogador não está na Ruína.') end
    local name, n = itemArg(data.item), countArg(data.count, 1)
    if not name then return fail('Item desconhecido.') end
    if not n then return fail('Quantidade inválida.') end
    if not I.Take(target, name, math.min(n, I.Count(target, name))) then return fail(('%s não tem %s no inventário.'):format(ts.name, ITEMS[name].label)) end
    return { ok = true, message = ('Tiraste %s a %s.'):format(ITEMS[name].label, ts.name) }
end

--- Na Ruína abre o inventário do jogador ao lado do da staff; de fora (ou do Discord) só devolve a lista.
function Actions.inventory(src, st, data, by)
    local target, ts = targetOf(data.pid)
    if not target and players[tonumber(data.pid)] then target, ts = tonumber(data.pid), players[tonumber(data.pid)] end -- também serve o ID do servidor
    if not target then return fail('Esse jogador não está na Ruína.') end
    if st then
        if target == src then return fail('Esse és tu.') end
        if st.dead then return fail('Não podes fazer isso agora.') end
        if not I.StaffOpen(src, st, target) then return fail('Não foi possível abrir: alguém está a mexer nesse inventário.') end
        PVP.Audit(by, 'ruina_inventario', ('%s (#%s)'):format(ts.name, tostring(ts.pid)))
        return { ok = true, message = ('Inventário de %s (#%s).'):format(ts.name, tostring(ts.pid)), log = ('%s (#%s)'):format(ts.name, tostring(ts.pid)) }
    end
    return { ok = true, view = { pid = ts.pid, name = ts.name, money = I.Money(target), inventory = I.List(target), bank = Ruin.Bank.Get(ts.identifier),
        stash = I.StashList(ts.identifier), kills = ts.kills, deaths = ts.deaths } }
end

function Actions.lobby(src, _, data)
    local target, ts = targetOf(data.pid)
    if not target then return fail('Esse jogador não está na Ruína.') end
    if target == src then return fail('Para saíres, usa o NPC LOBBY.') end
    if ts.staffHidden then stopSpectate(target, ts) end
    S.leave(target, ts)
    TriggerClientEvent('pvp:ruin:kicked', target)
    return { ok = true, message = ('%s voltou ao lobby.'):format(ts.name) }
end

-- Ações que precisam que quem as faz esteja na Ruína (mexem na posição ou no bucket dele).
local NEEDS_SELF = { goTo = true, bring = true, spectate = true, stopSpectate = true, noclip = true }
-- Ações que ficam no registo da consola.
local LOGGED = { bring = true, spectate = true, heal = true, revive = true, points = true, giveItem = true, takeItem = true, lobby = true, inventory = true }

--- Corre uma ação da staff. src = a staff (no jogo) ou nil (Discord, com by = nome).
local function run(src, action, data, by)
    local fn = Actions[action]
    if not fn then return fail('Ação desconhecida.') end
    data = type(data) == 'table' and data or {}
    local st = src and players[src]
    if NEEDS_SELF[action] and not st then return fail('Não estás na Ruína.') end
    local res = fn(src, st, data, by)
    if res.ok and LOGGED[action] then
        local _, ts = targetOf(data.pid)
        print(('[pvp] ruína staff %s: %s %s'):format(by or '?', action, res.log or (ts and ts.name) or tostring(data.pid)))
    end
    return res
end

local function staffName(src)
    local p = PVP.Players[src]
    return p and p.name or GetPlayerName(src) or tostring(src)
end

lib.callback.register('pvp:ruin:staff:list', function(src)
    if not Admin.IsMod(src) or not players[src] then return fail(T.NoPermission) end
    if not Utils.Throttle(src, 'ruin:staff:list', 300) then return fail(T.TooFast) end
    local st = players[src]
    return { ok = true, players = playerList(), items = itemList, noclip = st.staffHidden == 'noclip', spectating = st.spectating }
end)

lib.callback.register('pvp:ruin:staff:action', function(src, data)
    if not Admin.IsMod(src) or not players[src] then return fail(T.NoPermission) end
    if not Utils.Throttle(src, 'ruin:staff:action', 250) then return fail(T.TooFast) end
    data = type(data) == 'table' and data or {}
    return run(src, type(data.action) == 'string' and data.action or '', data, staffName(src))
end)

-- O alvo do spectate saiu da Ruína: a staff volta para o sítio dela.
AddEventHandler('playerDropped', function()
    local gone = source
    for src, st in pairs(players) do
        if st.spectating == gone then
            stopSpectate(src, st)
            TriggerClientEvent('pvp:ruin:staff:result', src, 'stopSpectate', { ok = true, stopSpectate = true, message = 'O jogador saiu.' })
        end
    end
end)

-- ------------------------------------------------------------------ comandos

local USAGE = '/ruina (menu) | noclip | tpm | tp <id> | bring <id> | spec [id] | heal <id> | revive <id> | lobby <id> | '
    .. 'givemoney <id> <quantia> | giveitem <id> <item> [n] | takeitem <id> <item> [n] | npc <papel> [reset] | '
    .. 'dominar crew/solo/parar'

local COMMAND = {
    tp = function(a) return 'goTo', { pid = a[2] } end,
    bring = function(a) return 'bring', { pid = a[2] } end,
    spec = function(a) if a[2] then return 'spectate', { pid = a[2] } end return 'stopSpectate', {} end,
    heal = function(a) return 'heal', { pid = a[2] } end,
    revive = function(a) return 'revive', { pid = a[2] } end,
    lobby = function(a) return 'lobby', { pid = a[2] } end,
    givemoney = function(a) return 'points', { pid = a[2], value = a[3] } end,
    givepoints = function(a) return 'points', { pid = a[2], value = a[3] } end, -- nome antigo
    giveitem = function(a) return 'giveItem', { pid = a[2], item = a[3], count = a[4] } end,
    takeitem = function(a) return 'takeItem', { pid = a[2], item = a[3], count = a[4] } end,
    inv = function(a) return 'inventory', { pid = a[2] } end,
}

RegisterCommand('ruina', function(src, args)
    if src == 0 or not Admin.IsMod(src) then return end
    local sub = (args[1] or ''):lower()
    local st = players[src]
    if sub == '' or sub == 'menu' then
        if not st then return S.notify(src, 'Não estás na Ruína.', 'error') end
        return TriggerClientEvent('pvp:ruin:staff:open', src)
    elseif sub == 'noclip' or sub == 'tpm' then
        if not st then return S.notify(src, 'Não estás na Ruína.', 'error') end
        return TriggerClientEvent('pvp:ruin:staff:' .. sub, src)
    elseif sub == 'npc' then
        local ok, message = S.setNpc(src, args[2], args[3] == 'reset')
        return S.notify(src, message, ok and 'success' or 'error')
    end
    if sub == 'dominar' then
        local ok, message = Ruin.Doms.Force(args[2])
        return S.notify(src, message, ok and 'success' or 'error')
    end
    local make = COMMAND[sub]
    if not make then return S.notify(src, ('Uso: %s'):format(USAGE)) end
    local action, data = make(args)
    if action == 'inventory' and not st then return S.notify(src, 'Entra na Ruína para veres o inventário de um jogador.', 'error') end
    local res = run(src, action, data, staffName(src))
    TriggerClientEvent('pvp:ruin:staff:result', src, action, res)
end, false)

-- ------------------------------------------------------------------ Discord (server/discord_bot.js)

--- Jogadores que estão agora na Ruína (/ruina jogadores e o autocompletar do Discord).
exports('ruinPlayers', function() return playerList() end)

--- Armas e carros da Ruína (autocompletar do /ruina item).
exports('ruinItems', function() return itemList end)

local DISCORD_ACTIONS = { points = true, giveItem = true, takeItem = true, heal = true, revive = true, lobby = true, inventory = true }

--- Ação da staff pedida no Discord: points, giveItem, takeItem, heal, revive, lobby ou inventory. by = nome no Discord.
--- Com cb (função do JS), corre numa thread e responde por cb(res); sem cb devolve o resultado.
exports('ruinStaff', function(action, data, by, cb)
    local function go()
        if not DISCORD_ACTIONS[action] then return fail('Ação desconhecida.') end
        return run(nil, action, data, ('%s (Discord)'):format(tostring(by or '?')))
    end
    if not cb then return go() end
    CreateThread(function()
        local ok, res = pcall(go)
        cb(ok and res or fail('Algo de errado aconteceu'))
    end)
end)

-- Autoverificação
assert(itemArg('PISTOL') == 'weapon_pistol' and itemArg('club') == nil and itemArg('x') == nil) -- os carros não são itens
assert(countArg(nil, 1) == 1 and countArg('3') == 3 and countArg('0') == nil and countArg('x', 1) == 1)
