-- Gameplay (servidor, autoritário): rondas, economia, armas, consumíveis, mortes e resultado final.
-- Começa em Game.Start(match), chamado por Matches.Start quando o mapa está escolhido.
-- Fases de cada ronda: buy (compra) → live (combate) → end (vencedor da ronda) → próxima ronda.
-- Economia: o dinheiro só existe no servidor; o client só pede compras (pvp:game:buy).
Game = {}

local cfg = Config.Game
local E = Config.Economy
local T = Config.Text
local SIDES = { 'attackers', 'defenders' }
local OTHER = { attackers = 'defenders', defenders = 'attackers' }
local games = {}      -- [matchId] = game
local playerGame = {} -- [src] = game
local resyncAll        -- definida mais abaixo (usada antes, em startRound)
local spectating = {} -- [src] = game (admins a assistir; ver Game.Spectate)

local UNARMED = GetHashKey('WEAPON_UNARMED') & 0xFFFFFFFF
local ITEMS = {}
for _, def in ipairs(cfg.Items) do ITEMS[def.id] = def end

local function fail(message) return { ok = false, error = message } end

-- Intervalo: troca de lados depois de RoundsToWin - 1 rondas (9 com RoundsToWin = 10).
local HALF = cfg.RoundsToWin - 1

-- Partidas do torneio (match.tournament): regras próprias de shared/tournament_rules.lua (game.rules = TR).
local TR = TournamentRules
for _, id in ipairs(TR.Weapons) do assert(Weapons.ById[id] and Weapons.ById[id].category == 'primary', 'TournamentRules: arma ' .. id) end
assert(Weapons.ById[TR.Pistol] and Weapons.ById[TR.DefaultWeapon], 'TournamentRules: pistola/arma por defeito')
local TOURNAMENT_CATALOG = {}
for _, id in ipairs(TR.Weapons) do
    local w = Weapons.ById[id]
    TOURNAMENT_CATALOG[#TOURNAMENT_CATALOG + 1] = { id = w.id, label = w.label, category = w.category, price = 0 }
end

-- Catálogo da fase de compra (igual para todos).
local CATALOG = {}
for _, w in ipairs(Weapons.List) do
    if w.category ~= 'melee' then CATALOG[#CATALOG + 1] = { id = w.id, label = w.label, category = w.category, price = w.price } end
end

--- Vencedor da partida ou nil: a primeira equipa a chegar a n rondas ganha (sem prolongamento; no máximo 2n - 1 rondas).
function Game.Winner(score, n)
    for _, w in ipairs(SIDES) do
        if score[w] >= n then return w end
    end
end

--- Armas e consumíveis voltam ao início (pistola grátis, sem principal, sem itens). Na troca de lados só isto.
local function resetLoadout(pl)
    pl.primary, pl.pistol, pl.bought, pl.items = nil, Weapons.Default, {}, {}
end

--- Dinheiro inicial (1.ª ronda e troca de lados) e armas do início.
local function resetEconomy(pl)
    pl.money = E.Start
    resetLoadout(pl)
end

local function addMoney(pl, amount)
    pl.money = math.min(E.Max, pl.money + amount)
end

--- Prémio de derrota conforme as derrotas seguidas da equipa (1, 2, 3 ou mais).
function Game.LossReward(streak)
    return E.Loss[math.min(math.max(streak, 1), #E.Loss)]
end

--- Compra de uma arma (validação pura, sem efeitos fora de `pl`). Devolve nil ou a mensagem de erro.
--- Trocar uma arma comprada nesta ronda devolve o dinheiro dela (comprar a pistola grátis = vender a outra).
function Game.Buy(pl, weapon)
    if weapon.category == 'melee' then return T.InvalidWeapon end
    local slot = weapon.category
    if pl[slot] == weapon.id then return T.AlreadyHaveWeapon end
    local refund = pl.bought[slot] or 0
    if pl.money + refund < weapon.price then return T.NotEnoughMoney end
    pl.money = pl.money + refund - weapon.price
    pl[slot] = weapon.id
    pl.bought[slot] = weapon.price > 0 and weapon.price or nil
end

--- Compra de um consumível (colete, medkit, adrenalina), até ao máximo do item. Devolve nil ou a mensagem de erro.
function Game.BuyItem(pl, def)
    if (pl.items[def.id] or 0) >= def.max then return T.ItemMax:format(def.label:lower()) end
    if pl.money < def.price then return T.NotEnoughMoney end
    pl.money = pl.money - def.price
    pl.items[def.id] = (pl.items[def.id] or 0) + 1
    pl.bought['item:' .. def.id] = (pl.bought['item:' .. def.id] or 0) + 1
end

--- Venda (como no Valorant): só o que foi comprado nesta ronda, com o dinheiro todo de volta.
--- weapon = id da arma OU item = def do consumível. Devolve nil ou a mensagem de erro.
function Game.Sell(pl, weapon, item)
    if weapon and weapon.category == 'melee' then return T.CannotSell end
    if weapon then
        local slot = weapon.category
        local paid = pl.bought[slot]
        if pl[slot] ~= weapon.id or not paid then return T.CannotSell end
        pl.money = pl.money + paid
        pl[slot] = slot == 'pistol' and Weapons.Default or nil
        pl.bought[slot] = nil
        return
    end
    local key = 'item:' .. item.id
    if (pl.bought[key] or 0) <= 0 or (pl.items[item.id] or 0) <= 0 then return T.CannotSell end
    pl.money = pl.money + item.price
    pl.items[item.id] = pl.items[item.id] - 1
    pl.bought[key] = pl.bought[key] - 1
end

--- Dinheiro garantido na próxima ronda (o que se recebe se a equipa perder). Na troca de lados (depois da ronda HALF)
--- a economia recomeça: o dinheiro volta ao inicial.
function Game.NextMinMoney(game, pl)
    if game.round == HALF then return E.Start end
    local streak = game.round == HALF and 0 or (game.lossStreak[pl.side] or 0)
    if game.phase == 'end' then -- o prémio desta ronda já foi pago: conta a ronda seguinte
        return math.min(E.Max, pl.money + (game.roundWinner == pl.side and Game.LossReward(1) or Game.LossReward(streak + 1)))
    end
    return math.min(E.Max, pl.money + Game.LossReward(streak + 1))
end

--- A arma (hash) é uma das que o servidor entregou a este jogador nesta vida?
-- Sem ipairs: com pl.primary = nil o ipairs parava logo e a pistola nunca contava (a arma era tirada e devolvida
-- a cada verificação, a "entrar e sair da mão").
local function carried(pl, hash)
    for _, id in pairs({ pl.primary or false, pl.pistol or false, Weapons.Knife }) do
        local weapon = id and Weapons.ById[id]
        if weapon and weapon.hashKey == hash then return weapon end
    end
end

local function hashOf(value)
    local n = math.tointeger(tonumber(value))
    return n and (n & 0xFFFFFFFF)
end

--- Estatísticas de uma arma nesta partida (gravadas em finishGame).
local function wstat(pl, weaponId)
    pl.wstats = pl.wstats or {}
    local s = pl.wstats[weaponId]
    if not s then s = { kills = 0, headshots = 0, hits = 0 }; pl.wstats[weaponId] = s end
    return s
end

local function active(game)
    local list = {}
    for src, pl in pairs(game.players) do
        if not pl.left then list[#list + 1] = src end
    end
    return list
end

local function state(game, src)
    local me = game.players[src]

    local items = {}
    for _, def in ipairs(cfg.Items) do
        items[#items + 1] = { id = def.id, label = def.label, key = def.key, count = me.items[def.id] or 0, price = def.price, max = def.max,
            sellable = me.bought['item:' .. def.id] or 0, infinite = game.rules and TR.Infinite[def.id] or nil }
    end

    local teams = {}
    for _, side in ipairs(SIDES) do
        local list = {}
        for _, id in ipairs(game.match.teams[side]) do
            local pl = game.players[id]
            -- Colegas: dinheiro atual (muda a cada compra). Adversários: só o valor do início da ronda.
            local money = pl.side == me.side and pl.money or pl.roundMoney
            local p = PVP.Players[id]
            -- Rank pelo MMR atual (o mesmo que o ecrã de aceitar mostra); quem saiu do servidor fica sem rank.
            list[#list + 1] = { id = id, name = pl.name, avatar = p and p.avatar, rank = p and Ranks.FromMMR(p.mmr) or nil, alive = pl.alive, left = pl.left, kills = pl.kills, deaths = pl.deaths, assists = pl.assists, money = money }
        end
        teams[side] = list
    end

    local rules = game.rules
    local pick = rules ~= nil and game.phase == 'buy' and me.alive and not me.left and not rules.IsPistolRound(game.round)
    local swapped
    if rules then swapped = game.swappedNow == true else swapped = game.round == HALF + 1 end
    return {
        mode = game.match.mode,
        myId = src,
        map = game.map.label,
        round = game.round,
        roundsToWin = rules and rules.ToWin or cfg.RoundsToWin,
        swapped = swapped and game.phase == 'buy', -- primeira preparação depois da troca
        -- Torneio: rondas de pistola, prolongamento e matchpoint (nil nas partidas normais).
        tournament = rules and rules.Info(game.round, game.score, game.phase, game.otStreak) or nil,
        phase = game.phase,
        timeLeft = math.max(0, game.deadline - GetGameTimer()) / 1000, -- segundos com décimas (a contagem 3, 2, 1 da NUI usa-o)
        -- Tempestade: zonas desta ronda e ms desde o início da ronda ao vivo (nil na compra: começa quando timeLeft acabar).
        storm = game.stormZones and { zones = game.stormZones, elapsed = game.stormLiveAt and (GetGameTimer() - game.stormLiveAt) or nil } or nil,
        score = game.score,
        roundWinner = game.roundWinner,
        myTeam = me.side,
        teams = teams,
        economy = {
            money = me.money,
            nextMin = Game.NextMinMoney(game, me),
            primary = me.primary,
            pistol = me.pistol,
            -- Armas compradas nesta ronda (podem ser vendidas): slot = true.
            sellable = { primary = me.bought.primary ~= nil, pistol = me.bought.pistol ~= nil },
            -- No torneio "comprar" é escolher a arma (sem dinheiro), e só nas rondas que não são de pistola.
            canBuy = (rules and pick) or (not rules and game.phase == 'buy' and me.alive and not me.left),
            catalog = rules and TOURNAMENT_CATALOG or CATALOG,
            choice = rules and (TR.Allowed(me.choice) and me.choice or TR.DefaultWeapon) or nil,
        },
        items = items,
    }
end

--- Estado reduzido para os admins a assistir: marcador e quem está vivo (para trocar de jogador).
local function spectatorState(game)
    local teams = {}
    for _, side in ipairs(SIDES) do
        local list = {}
        for _, id in ipairs(game.match.teams[side]) do
            local pl = game.players[id]
            list[#list + 1] = { id = id, name = pl.name, alive = pl.alive, left = pl.left, kills = pl.kills, deaths = pl.deaths }
        end
        teams[side] = list
    end
    -- Partida de torneio: o nome de cada equipa (as equipas trocam de lado ao intervalo, por isso vê-se por jogador).
    local labels
    local info = game.match.tournament
    if info and info.names then
        labels = {}
        for _, side in ipairs(SIDES) do
            local first = game.match.teams[side][1]
            local teamId = first and info.teamOf[first]
            labels[side] = teamId and info.names[teamId] or nil
        end
    end
    -- Zona desta ronda (tempestade) para quem assiste a desenhar como os jogadores (client/game.lua).
    local storm = game.stormZones and { zones = game.stormZones, elapsed = game.stormLiveAt and (GetGameTimer() - game.stormLiveAt) or nil } or false
    return { round = game.round, phase = game.phase, score = game.score, teams = teams, labels = labels or false,
        storm = storm, stormZ = game.stormZones and Storm.Center(game.map).z or false,
        tournament = info ~= nil, rules = game.rules and game.rules.Info(game.round, game.score, game.phase, game.otStreak) or false }
end

local function push(game, only)
    if not only and next(game.spectators) then
        local view = spectatorState(game)
        for src in pairs(game.spectators) do TriggerClientEvent('pvp:admin:spectateState', src, view) end
    end
    for _, src in ipairs(only and { only } or active(game)) do
        TriggerClientEvent('pvp:game:state', src, state(game, src))
    end
end

-- ---------------------------------------------------------------- relatório de combate (por ronda)
-- game.combat[atacante][vítima] = { dmg, kills, weapon }: só desta ronda. Cada jogador recebe só o seu relatório.

local function combatHit(game, from, to, amount, weaponId, kill)
    game.combat = game.combat or {}
    local row = game.combat[from] or {}
    game.combat[from] = row
    local c = row[to] or { dmg = 0, kills = 0 }
    row[to] = c
    c.dmg = c.dmg + (amount or 0)
    if kill then c.kills = c.kills + 1 end
    if weaponId then c.weapon = weaponId end
end

--- Uma linha por adversário com quem `me` trocou dano ou abates nesta ronda (ordenadas pelo total trocado).
function Game.CombatRows(combat, me)
    local rows, byId = {}, {}
    local function row(id)
        if not byId[id] then
            byId[id] = { id = id, dealt = 0, taken = 0, iKilled = false, killedMe = false }
            rows[#rows + 1] = byId[id]
        end
        return byId[id]
    end
    for to, c in pairs(combat[me] or {}) do
        if to ~= me then
            local r = row(to)
            r.dealt, r.iKilled, r.myWeapon = r.dealt + c.dmg, r.iKilled or c.kills > 0, c.weapon
        end
    end
    for from, targets in pairs(combat) do
        local c = from ~= me and targets[me]
        if c then
            local r = row(from)
            r.taken, r.killedMe, r.theirWeapon = r.taken + c.dmg, r.killedMe or c.kills > 0, c.weapon
        end
    end
    for _, r in ipairs(rows) do r.weapon = r.killedMe and r.theirWeapon or r.myWeapon or r.theirWeapon end
    table.sort(rows, function(a, b)
        if a.dealt + a.taken ~= b.dealt + b.taken then return a.dealt + a.taken > b.dealt + b.taken end
        return a.id < b.id
    end)
    return rows
end

local function sendCombat(game, src, roundEnd)
    local pl = game.players[src]
    if not pl or pl.left then return end
    local list, dealt, taken, kills = {}, 0, 0, 0
    for _, r in ipairs(Game.CombatRows(game.combat or {}, src)) do
        local other, p = game.players[r.id], PVP.Players[r.id]
        dealt, taken = dealt + r.dealt, taken + r.taken
        if r.iKilled then kills = kills + (game.combat[src][r.id].kills or 0) end
        list[#list + 1] = {
            name = other and other.name or '?', avatar = p and p.avatar,
            dealt = math.floor(r.dealt), taken = math.floor(r.taken),
            iKilled = r.iKilled, killedMe = r.killedMe, weapon = r.weapon,
        }
    end
    TriggerClientEvent('pvp:game:combat', src, {
        killedBy = pl.killedBy, dealt = math.floor(dealt), taken = math.floor(taken), kills = kills,
        rows = list, roundEnd = roundEnd or nil,
    })
end

-- ---------------------------------------------------------------- modo tempestade (Config.Storm, shared/storm.lua)
-- O servidor escolhe as zonas de cada ronda, cria os carros de cada equipa e aplica o dano fora da zona.

local STORM = Storm.Enabled()
local SC = Config.Storm
local resolvedSides = {}  -- [mapa:raio:carros] = { a = { spawn, cars }, b = ... }: posições já corrigidas, para as partidas seguintes
local pendingResolve = {} -- [token] = { src, result }

local function removeRoundVehicles(game)
    for _, veh in ipairs(game.roundVehicles or {}) do
        if DoesEntityExist(veh) then DeleteEntity(veh) end
    end
    game.roundVehicles = {}
end

--- Carros da ronda: destrancados, qualquer um os usa ou destrói; apagados no início da ronda seguinte e no fim da partida.
local function spawnRoundVehicles(game, cars)
    game.roundVehicles = game.roundVehicles or {}
    local models = type(SC.Cars.Models) == 'table' and #SC.Cars.Models > 0 and SC.Cars.Models or { SC.Cars.Model }
    for i, c in ipairs(cars) do
        local model = models[(i - 1) % #models + 1]
        local veh = CreateVehicleServerSetter(joaat(model), 'automobile', c.x, c.y, c.z + 0.5, c.w)
        if veh and veh ~= 0 then
            game.roundVehicles[#game.roundVehicles + 1] = veh
            SetEntityRoutingBucket(veh, game.bucket)
            SetEntityOrphanMode(veh, 2) -- só o servidor o apaga
            SetVehicleDoorsLocked(veh, 1)
        else
            print(('[pvp] tempestade: não consegui criar o carro %s'):format(model))
        end
    end
end

--- Carros fixos da defesa (map.storm.defense = 'fixed'): trancados, congelados e indestrutíveis (statebag
--- pvp:fixedVehicle, como os veículos fixos do mapa), só durante a ronda. Servem de cobertura.
local function spawnRoundFixedVehicles(game, cars)
    game.roundVehicles = game.roundVehicles or {}
    for _, c in ipairs(cars or {}) do
        local model = tonumber(c.model) or joaat(c.model or SC.Cars.Model)
        local veh = CreateVehicleServerSetter(model, 'automobile', c.x, c.y, c.z, c.w)
        if veh and veh ~= 0 then
            game.roundVehicles[#game.roundVehicles + 1] = veh
            SetEntityRoutingBucket(veh, game.bucket)
            SetEntityOrphanMode(veh, 2)
            FreezeEntityPosition(veh, true)
            SetVehicleDoorsLocked(veh, 2)
            Entity(veh).state:set('pvp:fixedVehicle', true, true)
        else
            print(('[pvp] tempestade: não consegui criar o carro fixo %s'):format(tostring(c.model)))
        end
    end
end

--- Lado sem posições corrigidas: spawn no ponto aproximado e carros lado a lado 8 m à frente (virados para o centro).
local function fallbackSide(point, count)
    local h = math.rad(point.w)
    local fx, fy = -math.sin(h), math.cos(h) -- frente
    local rx, ry = fy, -fx                   -- direita
    local cars = {}
    for i = 1, count do
        local off = (i - (count + 1) / 2) * SC.Cars.Spacing
        cars[i] = vec4(point.x + fx * 8.0 + rx * off, point.y + fy * 8.0 + ry * off, point.z + 1.0, point.w)
    end
    return { spawn = point, cars = cars }
end

--- Resposta do client: posições perto do ponto pedido (anti-batota: nada longe do sítio combinado).
local function validSide(side, point, count)
    if type(side) ~= 'table' or type(side.cars) ~= 'table' or side.spawn == nil then return nil end
    local function v4(t)
        if type(t) ~= 'table' and type(t) ~= 'vector4' and type(t) ~= 'vector3' then return nil end
        local x, y, z = tonumber(t.x), tonumber(t.y), tonumber(t.z)
        if not (x and y and z) then return nil end
        local dx, dy, max = x - point.x, y - point.y, SC.Cars.SearchRadius + 30.0
        if dx * dx + dy * dy > max * max then return nil end
        return vec4(x, y, z, (tonumber(t.w) or point.w) % 360.0)
    end
    local spawn = v4(side.spawn)
    if not spawn then return nil end
    local cars = {}
    for i = 1, math.min(count, #side.cars) do
        local c = v4(side.cars[i])
        if c then cars[#cars + 1] = c end
    end
    return { spawn = spawn, cars = cars }
end

RegisterNetEvent('pvp:game:sidesResolved', function(token, data)
    local p = pendingResolve[token]
    if not p or p.src ~= source or p.result ~= nil then return end
    p.result = type(data) == 'table' and data or false
end)

--- Spawn e carros de cada lado ('a' e 'b'). Gravados no mapa (map.storm.cars), já corrigidos numa partida anterior, ou
--- pedidos a um jogador da partida, que os encaixa na estrada mais próxima (o servidor não conhece as estradas).
--- Sem resposta em 8 s usa posições aproximadas. Bloqueia: chamar dentro de uma thread.
--- Spawns gravados no mapa (map.storm.spawns, /pvpstorm lado ou gestor): o jogador nasce EXATAMENTE aí. A correção
--- na estrada (client) só serve para os carros; antes ela trocava também o spawn (ex.: telhado do Post OP → rua).
local function keepRecordedSpawns(game, sides)
    local rec = game.map.storm and game.map.storm.spawns
    if not (rec and rec.a and rec.b) then return sides end
    return { a = { spawn = rec.a, cars = sides.a.cars }, b = { spawn = rec.b, cars = sides.b.cars } }
end

local function resolveSides(game)
    local points = Storm.SidePoints(game.map, game.stormRadius)
    local count = Storm.CarCount(math.max(#game.match.teams.attackers, #game.match.teams.defenders))
    local out = { a = fallbackSide(points.a, count), b = fallbackSide(points.b, count) }
    local recorded = game.map.storm and game.map.storm.cars
    if recorded then
        for key in pairs(out) do
            for i = 1, count do
                if recorded[key] and recorded[key][i] then out[key].cars[i] = recorded[key][i] end
            end
        end
        return keepRecordedSpawns(game, out)
    end
    local cacheKey = ('%s:%d:%d'):format(game.map.id, math.floor(game.stormRadius), count)
    if resolvedSides[cacheKey] then return keepRecordedSpawns(game, resolvedSides[cacheKey]) end
    local src = active(game)[1]
    if not src then return keepRecordedSpawns(game, out) end

    local token = ('%d:%d'):format(game.match.id, GetGameTimer())
    local p = { src = src }
    pendingResolve[token] = p
    TriggerClientEvent('pvp:game:resolveSides', src, token, { a = points.a, b = points.b, count = count,
        center = Storm.Center(game.map), spacing = SC.Cars.Spacing, radius = SC.Cars.SearchRadius })
    local deadline = GetGameTimer() + 8000 -- 2,5 s por lado no client (carregar as estradas) + rede
    while p.result == nil and GetGameTimer() < deadline do Wait(100) end
    pendingResolve[token] = nil
    if not p.result then
        print(('^3[pvp] tempestade: %s sem posições corrigidas; uso as aproximadas^7'):format(game.map.id))
        return keepRecordedSpawns(game, out)
    end
    local complete = true
    for key, point in pairs(points) do
        local side = validSide(p.result[key], point, count)
        if side then
            if #side.cars < count then complete = false end
            for i = #side.cars + 1, count do side.cars[i] = out[key].cars[i] end
            out[key] = side
        else
            complete = false
        end
    end
    if complete then resolvedSides[cacheKey] = out end
    return keepRecordedSpawns(game, out)
end

-- Posições gravadas em jogo pela staff (/pvpstorm), em data/stormmaps.json: { [mapa] = { center, radius, spawns, cars } }.
local STORM_FILE = 'data/stormmaps.json'
local stormData = {}

local function toVec(t)
    if type(t) ~= 'table' or not tonumber(t.x) or not tonumber(t.y) or not tonumber(t.z) then return nil end
    return t.w and vec4(t.x + 0.0, t.y + 0.0, t.z + 0.0, t.w + 0.0) or vec3(t.x + 0.0, t.y + 0.0, t.z + 0.0)
end

--- Carros fixos de um mapa: uma lista só ({ {x, y, z, w, model, name}, ... }). Os antigos estavam por lado
--- ({ a = {...}, b = {...} }): juntam-se pela ordem a, b, sem perder nenhum. Devolve a lista e se mudou o formato.
local function fixedList(raw)
    if type(raw) ~= 'table' then return {}, false end
    if raw.a == nil and raw.b == nil then return raw, false end
    local list = {}
    for _, key in ipairs({ 'a', 'b' }) do
        for _, c in ipairs(type(raw[key]) == 'table' and raw[key] or {}) do list[#list + 1] = c end
    end
    return list, true
end
do -- autoverificação: o formato antigo junta os dois lados, o novo fica igual
    local l, changed = fixedList({ a = { { x = 1 } }, b = { { x = 2 }, { x = 3 } } })
    assert(changed and #l == 3 and l[1].x == 1 and l[3].x == 3)
    local l2, changed2 = fixedList({ { x = 5 } })
    assert(not changed2 and #l2 == 1)
    assert(#fixedList(nil) == 0 and #fixedList({ a = {}, b = {} }) == 0)
end

-- Valores originais de cada mapa (shared/maps.lua ou /pvpmapa novo): cada aplicação do ficheiro parte deles,
-- para que apagar uma coisa no gestor (/pvpmapas) volte ao valor original.
local baseStorm, baseLabel = {}, {}
local function copyTable(t)
    if type(t) ~= 'table' then return t end
    local out = {}
    for k, v in pairs(t) do out[k] = copyTable(v) end
    return out
end
for _, m in ipairs(Maps.List) do baseStorm[m.id], baseLabel[m.id] = copyTable(m.storm or {}), m.label end

--- Junta o ficheiro aos mapas (map.storm), por cima do que está em shared/maps.lua.
local function applyStormData()
    for _, m in ipairs(Maps.List) do
        if baseStorm[m.id] then m.storm, m.label = copyTable(baseStorm[m.id]), baseLabel[m.id] or m.label end
    end
    for id, d in pairs(stormData) do
        local map = Maps.ById[id]
        if map then
            local s = copyTable(baseStorm[id] or {})
            map.storm = s
            map.label = baseLabel[id] or map.label
            if type(d.label) == 'string' and d.label ~= '' then map.label = d.label:sub(1, 40) end
            s.center = toVec(d.center) or s.center
            if tonumber(d.radius) then s.radius = d.radius + 0.0 end
            if type(d.radius) == 'table' then
                local r = {}
                for k, v in pairs(d.radius) do if tonumber(v) then r[k] = v + 0.0 end end
                s.radius = next(r) and r or s.radius
            end
            if d.attack == 'none' or d.attack == 'cars' then s.attack = d.attack end
            if type(d.avoid) == 'table' then
                local list = {}
                for _, a in ipairs(d.avoid) do
                    if tonumber(a.x) and tonumber(a.y) and tonumber(a.r) then list[#list + 1] = { x = a.x + 0.0, y = a.y + 0.0, r = a.r + 0.0 } end
                end
                s.avoid = list
            end
            if d.spawns and toVec(d.spawns.a) and toVec(d.spawns.b) then
                s.spawns = { a = toVec(d.spawns.a), b = toVec(d.spawns.b) }
            end
            -- Defesa: só os carros normais (Brioso/Kuruma) da equipa que defende. O antigo 'fixed' = 'none'.
            if d.defense == 'none' or d.defense == 'fixed' then s.defense = 'none' elseif d.defense == 'cars' then s.defense = 'cars' end
            -- Carros fixos: objetos do mapa, criados em todas as rondas para toda a gente (lista única).
            if d.fixed then
                local list = {}
                for _, c in ipairs((fixedList(d.fixed))) do
                    local v = toVec(c)
                    if v then list[#list + 1] = { x = v.x, y = v.y, z = v.z, w = v.w or 0.0, model = c.model, name = c.name } end
                end
                s.fixed = list
            end
            if d.cars then
                s.cars = {}
                for _, key in ipairs({ 'a', 'b' }) do
                    local list = {}
                    for _, c in ipairs(d.cars[key] or {}) do list[#list + 1] = toVec(c) end
                    s.cars[key] = list
                end
                -- Sem nenhum gravado: as posições voltam a ser escolhidas na estrada.
                if #s.cars.a == 0 and #s.cars.b == 0 then s.cars = nil end
            end
        end
    end
end

-- ---------------------------------------------------------------- mapas criados em jogo (/pvpmapa novo)
-- Guardados em data/custommaps.json: { [id] = { label, center = { x, y, z } } }. Entram no veto de todos os modos
-- só quando têm os dois spawns gravados (/pvpstorm lado <id> a|b). Os clientes recebem a lista (pvp:maps:custom).
local CUSTOM_FILE = 'data/custommaps.json'
local customData = {}
local baseMaps = {} -- ids de shared/maps.lua (nunca se apagam)
for _, m in ipairs(Maps.List) do baseMaps[m.id] = true end

--- Id válido para um mapa novo: [a-z0-9_], 2 a 24 caracteres.
function Game.ValidMapId(id)
    return type(id) == 'string' and #id >= 2 and #id <= 24 and id:match('^[a-z0-9_]+$') ~= nil
end
assert(Game.ValidMapId('praia_2') and not Game.ValidMapId('a') and not Game.ValidMapId('Praia') and not Game.ValidMapId('x y')
    and not Game.ValidMapId(('a'):rep(25)) and not Game.ValidMapId(nil))

--- Junta (ou atualiza) um mapa criado em jogo a Maps.List / Maps.ById.
local function addCustomMap(id, d)
    local c = type(d) == 'table' and type(d.center) == 'table' and tonumber(d.center.x) and tonumber(d.center.y) and tonumber(d.center.z) and d.center
    if not Game.ValidMapId(id) or baseMaps[id] or not c then return nil end
    local center = vec3(c.x + 0.0, c.y + 0.0, c.z + 0.0)
    local map = Maps.ById[id]
    if not map then
        map = { id = id, vehicles = {}, custom = true }
        Maps.List[#Maps.List + 1] = map
        Maps.ById[id] = map
    end
    map.label = type(d.label) == 'string' and d.label:sub(1, 40) or id
    map.color = '#4b5d73'
    map.center, map.radius = center, 120.0
    map.spawns = { attackers = center, defenders = center }
    map.storm = map.storm or {}
    map.storm.angle = map.storm.angle or 0
    baseStorm[id], baseLabel[id] = { angle = 0 }, map.label
    return map
end

local function removeCustomMap(id)
    if baseMaps[id] then return end
    for i, m in ipairs(Maps.List) do
        if m.id == id then table.remove(Maps.List, i) break end
    end
    Maps.ById[id] = nil
end

do -- auto-teste: um mapa criado em jogo entra e sai das listas; os de shared/maps.lua nunca são substituídos
    local first = Maps.List[1].id
    assert(addCustomMap(first, { center = { x = 0, y = 0, z = 0 } }) == nil)
    local m = addCustomMap('zz_teste', { label = 'Teste', center = { x = 1, y = 2, z = 3 } })
    assert(m and Maps.ById.zz_teste == m and m.center.x == 1.0 and m.custom)
    removeCustomMap('zz_teste')
    assert(Maps.ById.zz_teste == nil and Maps.ById[first])
    local ok, d = pcall(json.decode, '{"praia":{"label":"Praia","center":{"x":1,"y":2,"z":3}}}')
    assert(ok and d.praia.center.y == 2)
end

local function customReady(id)
    local d = stormData[id]
    return d ~= nil and d.spawns ~= nil and d.spawns.a ~= nil and d.spawns.b ~= nil
end

local function customList()
    local list = {}
    for id, d in pairs(customData) do
        list[#list + 1] = { id = id, label = d.label, center = d.center, ready = customReady(id) }
    end
    return list
end

-- Modos de cada mapa como estão em shared/config.lua (Config.Modes[].maps), antes de o gestor mexer.
local origModes = {}
for _, mode in ipairs(Config.Modes) do origModes[mode.id] = { table.unpack(mode.maps) } end
local function listHas(list, value)
    for _, v in ipairs(list or {}) do if v == value then return true end end
    return false
end

--- O mapa entra no veto deste modo? Devolve true ou false e o motivo (para o gestor /pvpmapas).
local function mapInMode(id, modeId)
    local map = Maps.ById[id]
    if not map then return false, 'não existe' end
    local d = stormData[id] or {}
    if d.hidden then return false, 'apagado' end
    if d.enabled == false then return false, 'desligado no veto' end
    if map.custom and not customReady(id) then return false, 'faltam os spawns a e b' end
    if type(d.modes) == 'table' then
        if not listHas(d.modes, modeId) then return false, 'fora deste modo' end
    elseif not map.custom and not listHas(origModes[modeId], id) then
        return false, 'fora deste modo'
    end
    return true
end

--- Veto: refaz a lista de mapas de cada modo (mapas apagados/desligados saem; os criados em jogo entram quando têm
--- os dois spawns). Cada modo fica sempre com pelo menos Config.Veto.MapsOffered mapas.
local function syncCustomMaps(target)
    for _, mode in ipairs(Config.Modes) do
        local keep = {}
        for _, map in ipairs(Maps.List) do
            if mapInMode(map.id, mode.id) then keep[#keep + 1] = map.id end
        end
        for _, id in ipairs(origModes[mode.id] or {}) do
            if #keep >= Config.Veto.MapsOffered then break end
            if not listHas(keep, id) then
                keep[#keep + 1] = id
                print(('^3[pvp] modo %s com poucos mapas: %s fica no veto mesmo apagado/desligado^7'):format(mode.id, id))
            end
        end
        mode.maps = keep
    end
    local labels = {} -- nomes mudados no gestor (/pvpmapas), também dos mapas de shared/maps.lua
    for _, map in ipairs(Maps.List) do labels[map.id] = map.label end
    TriggerClientEvent('pvp:maps:custom', target or -1, customList(), labels)
end

local function saveCustomMaps()
    return SaveResourceFile(GetCurrentResourceName(), CUSTOM_FILE, json.encode(customData, { indent = true }), -1)
end

do
    local raw = LoadResourceFile(GetCurrentResourceName(), CUSTOM_FILE)
    local ok, data = pcall(json.decode, raw or '{}')
    customData = ok and type(data) == 'table' and data or {}
    for id, d in pairs(customData) do
        if not addCustomMap(id, d) then
            print(('^3[pvp] %s: mapa %s ignorado (id inválido, repetido ou sem centro)^7'):format(CUSTOM_FILE, tostring(id)))
            customData[id] = nil
        end
    end
end

RegisterNetEvent('pvp:maps:customRequest', function()
    TriggerClientEvent('pvp:maps:custom', source, customList())
end)

do
    local raw = LoadResourceFile(GetCurrentResourceName(), STORM_FILE)
    local ok, data = pcall(json.decode, raw or '{}')
    stormData = ok and type(data) == 'table' and data or {}
    -- Migração: fixos por lado (a/b) → lista única; defesa 'fixed' → 'none'. Grava logo, sem perder nenhum carro.
    local migrated = false
    for _, d in pairs(stormData) do
        if type(d) == 'table' then
            if d.fixed ~= nil then
                local list, changed = fixedList(d.fixed)
                if changed then d.fixed, migrated = list, true end
            end
            if d.defense == 'fixed' then d.defense, migrated = 'none', true end
        end
    end
    if migrated then
        SaveResourceFile(GetCurrentResourceName(), STORM_FILE, json.encode(stormData, { indent = true }), -1)
        print('[pvp] stormmaps.json: carros fixos passaram a uma lista por mapa (aparecem sempre).')
    end
    applyStormData()
    syncCustomMaps()
end

--- /pvpmapa novo <id> <nome> | apagar <id> (só admins; o comando é do client, em client/clothing.lua).
RegisterNetEvent('pvp:maps:admin', function(action, id, label)
    local src = source
    local function reply(text) PVP.Notify(src, 'info', text) end
    if not Admin.Is(src) then return reply(T.NoPermission) end
    if action == 'novo' then
        if not Game.ValidMapId(id) then return reply('Id inválido: usa só a-z, 0-9 e _ (2 a 24 caracteres).') end
        if Maps.ById[id] then return reply('Já existe um mapa com o id ' .. id .. '.') end
        local c = GetEntityCoords(GetPlayerPed(src))
        local d = { label = (type(label) == 'string' and label ~= '' and label or id):sub(1, 40), center = { x = c.x, y = c.y, z = c.z } }
        if not addCustomMap(id, d) then return reply('Não consegui criar o mapa.') end
        customData[id] = d
        stormData[id] = stormData[id] or {}
        stormData[id].center = { x = c.x, y = c.y, z = c.z }
        SaveResourceFile(GetCurrentResourceName(), STORM_FILE, json.encode(stormData, { indent = true }), -1)
        if not saveCustomMaps() then return reply('Não consegui gravar ' .. CUSTOM_FILE) end
        applyStormData()
        syncCustomMaps()
        print(('[pvp] pvpmapa: %s [%d] criou o mapa %s'):format(GetPlayerName(src), src, id))
        reply(('Mapa %s criado com o centro aqui. Falta: /pvpstorm lado %s a e /pvpstorm lado %s b; depois aparece no veto.'):format(d.label, id, id))
    elseif action == 'apagar' then
        if baseMaps[id] then return reply('Só se apagam mapas criados com /pvpmapa novo.') end
        if not customData[id] then return reply('Mapa desconhecido: ' .. tostring(id)) end
        customData[id], stormData[id] = nil, nil
        removeCustomMap(id)
        saveCustomMaps()
        SaveResourceFile(GetCurrentResourceName(), STORM_FILE, json.encode(stormData, { indent = true }), -1)
        syncCustomMaps()
        print(('[pvp] pvpmapa: %s [%d] apagou o mapa %s'):format(GetPlayerName(src), src, id))
        reply(('Mapa %s apagado.'):format(id))
    end
end)

-- ---------------------------------------------------------------- gestor de mapas (/pvpmapas, só admins)
-- A NUI só pede ações; o servidor confirma o admin em cada uma e lê as posições do próprio jogador (nunca do client).
local photoCache = {}   -- [id] = data URL webp das fotos tiradas desde o arranque (aparecem no gestor logo)
local photoKnown = {}   -- [id] = true/false: há maps/<id>.webp
local function hasPhoto(id)
    if photoCache[id] then return true end
    if photoKnown[id] == nil then photoKnown[id] = LoadResourceFile(GetCurrentResourceName(), ('maps/%s.webp'):format(id)) ~= nil end
    return photoKnown[id]
end
AddEventHandler('pvp:maps:photoSaved', function(id, base64)
    if type(id) == 'string' and type(base64) == 'string' then
        photoCache[id], photoKnown[id] = 'data:image/webp;base64,' .. base64, true
    end
end)

local function v3(v) return v and { x = v.x + 0.0, y = v.y + 0.0, z = v.z + 0.0 } or nil end
local function v4(v) return v and { x = v.x + 0.0, y = v.y + 0.0, z = v.z + 0.0, w = (v.w or 0.0) + 0.0 } or nil end

local function mapState(map)
    local d, s = stormData[map.id] or {}, map.storm or {}
    local veto, reason, radius = {}, nil, {}
    for _, mode in ipairs(Config.Modes) do
        local on, why = mapInMode(map.id, mode.id)
        veto[mode.id] = on
        reason = reason or why
        local own = type(d.radius) == 'table' and tonumber(d.radius[mode.id]) ~= nil
        radius[mode.id] = { value = math.floor(Storm.StartRadius(map, mode.id) + 0.5), own = own }
    end
    local function cars(list)
        local out = {}
        for i, c in ipairs(list or {}) do out[i] = { x = c.x + 0.0, y = c.y + 0.0, z = c.z + 0.0, w = (c.w or 0.0) + 0.0, name = c.name, model = c.model } end
        return out
    end
    local modes = {}
    for _, mode in ipairs(Config.Modes) do
        if type(d.modes) == 'table' then modes[mode.id] = listHas(d.modes, mode.id)
        else modes[mode.id] = map.custom or listHas(origModes[mode.id], map.id) end
    end
    return {
        id = map.id, label = map.label, custom = map.custom == true, hidden = d.hidden == true, enabled = d.enabled ~= false,
        modes = modes, veto = veto, reason = reason, radius = radius,
        center = v3(s.center or map.center),
        spawns = { a = v4(s.spawns and s.spawns.a), b = v4(s.spawns and s.spawns.b) },
        cars = { a = cars(s.cars and s.cars.a), b = cars(s.cars and s.cars.b) },
        fixed = cars(fixedList(s.fixed)),
        defense = s.defense or 'cars', attack = s.attack or 'cars',
        avoid = (function()
            local out = {}
            for i, a in ipairs(s.avoid or {}) do out[i] = { x = a.x + 0.0, y = a.y + 0.0, r = a.r + 0.0 } end
            return out
        end)(),
        photo = hasPhoto(map.id), photoUrl = photoCache[map.id],
    }
end

local function managerState()
    local maps, modes = {}, {}
    for _, map in ipairs(Maps.List) do maps[#maps + 1] = mapState(map) end
    for _, mode in ipairs(Config.Modes) do modes[#modes + 1] = { id = mode.id, label = mode.label } end
    return { maps = maps, modes = modes, offered = Config.Veto.MapsOffered }
end

local function saveStorm()
    if not SaveResourceFile(GetCurrentResourceName(), STORM_FILE, json.encode(stormData, { indent = true }), -1) then return false end
    applyStormData()
    syncCustomMaps()
    resolvedSides = {}
    return true
end

--- Onde o admin está (no carro: a posição e o modelo dele).
local function adminHere(src)
    local ped = GetPlayerPed(src)
    local veh = GetVehiclePedIsIn(ped, false)
    local ent = veh ~= 0 and veh or ped
    local c = GetEntityCoords(ent)
    return { x = c.x, y = c.y, z = c.z, w = GetEntityHeading(ent) }, veh ~= 0 and GetEntityModel(veh) or nil
end

local SIDE_KEYS = { a = true, b = true }

--- Uma ação do gestor. Devolve ok e a mensagem (ou o erro).
local function managerAction(src, data)
    local action, id = data.action, data.id
    if action == 'list' or action == 'goto' then return true end
    if action == 'create' then
        local mid, label = tostring(data.newId or ''), tostring(data.label or '')
        if not Game.ValidMapId(mid) then return false, 'Id inválido: usa só a-z, 0-9 e _ (2 a 24 caracteres).' end
        if Maps.ById[mid] then return false, 'Já existe um mapa com o id ' .. mid .. '.' end
        local here = adminHere(src)
        local d = { label = (label ~= '' and label or mid):sub(1, 40), center = { x = here.x, y = here.y, z = here.z } }
        if not addCustomMap(mid, d) then return false, 'Não consegui criar o mapa.' end
        customData[mid] = d
        stormData[mid] = { center = d.center }
        if type(data.modes) == 'table' then -- pools escolhidas no gestor (1v1, 2v2, 5v5...)
            local list = {}
            for _, mode in ipairs(Config.Modes) do
                if data.modes[mode.id] == true then list[#list + 1] = mode.id end
            end
            stormData[mid].modes = list
        end
        saveCustomMaps()
        saveStorm()
        return true, ('Mapa %s criado com o centro aqui.'):format(d.label)
    end

    local map = type(id) == 'string' and Maps.ById[id]
    if not map then return false, 'Mapa desconhecido.' end
    local d = stormData[id] or {}
    stormData[id] = d
    local side = SIDE_KEYS[data.side] and data.side or nil
    local msg

    if action == 'delete' then
        if map.custom then
            customData[id], stormData[id] = nil, nil
            removeCustomMap(id)
            saveCustomMaps()
            msg = 'Mapa apagado.'
        else
            d.hidden = true
            msg = 'Mapa escondido (fica fora do veto; podes restaurá-lo).'
        end
    elseif action == 'restore' then
        d.hidden = nil
        msg = 'Mapa restaurado.'
    elseif action == 'label' then
        local label = tostring(data.label or ''):sub(1, 40)
        if label == '' then return false, 'O nome não pode ficar vazio.' end
        d.label = label
        if map.custom and customData[id] then customData[id].label = label; saveCustomMaps() end
        msg = 'Nome gravado.'
    elseif action == 'enabled' then
        d.enabled = data.value == false and false or nil
        msg = data.value == false and 'Mapa fora do veto.' or 'Mapa no veto.'
    elseif action == 'modes' then
        local list = {}
        for _, mode in ipairs(Config.Modes) do
            if type(data.modes) == 'table' and data.modes[mode.id] == true then list[#list + 1] = mode.id end
        end
        d.modes = list
        msg = 'Modos gravados.'
    elseif action == 'center' then
        local here = adminHere(src)
        d.center = { x = here.x, y = here.y, z = here.z }
        msg = 'Centro gravado aqui.'
    elseif action == 'radius' then
        local mode, value = tostring(data.mode or ''), tonumber(data.value)
        local known = false
        for _, m in ipairs(Config.Modes) do if m.id == mode then known = true end end
        if not known then return false, 'Modo desconhecido.' end
        d.radius = type(d.radius) == 'table' and d.radius or {}
        if value then
            if value < 50 or value > 1500 then return false, 'O raio tem de estar entre 50 e 1500 m.' end
            d.radius[mode] = math.floor(value)
        else
            d.radius[mode] = nil
        end
        if not next(d.radius) then d.radius = nil end
        msg = value and ('Raio de %s: %d m.'):format(mode, math.floor(value)) or ('Raio de %s: o da config.'):format(mode)
    elseif action == 'spawn' and side then
        d.spawns = d.spawns or {}
        d.spawns[side] = adminHere(src)
        msg = ('Spawn %s gravado aqui.'):format(side)
    elseif action == 'fixed_remove' then
        if not d.fixed then d.fixed = copyTable(fixedList((map.storm or {}).fixed)) end
        d.fixed = fixedList(d.fixed)
        local i = math.tointeger(tonumber(data.index))
        if not i or not d.fixed[i] then return false, 'Carro desconhecido.' end
        table.remove(d.fixed, i)
        msg = 'Carro fixo removido.'
    elseif (action == 'car_add' or action == 'car_remove') and side and data.kind == 'cars' then
        local kind, cur = data.kind, (map.storm or {})[data.kind]
        if not d[kind] then -- primeira edição: parte do que o mapa já tem
            d[kind] = { a = {}, b = {} }
            for _, k in ipairs({ 'a', 'b' }) do
                for i, c in ipairs(cur and cur[k] or {}) do d[kind][k][i] = { x = c.x, y = c.y, z = c.z, w = c.w, model = c.model, name = c.name } end
            end
        end
        d[kind][side] = d[kind][side] or {}
        if action == 'car_add' then
            local here, model = adminHere(src)
            if kind == 'fixed' then
                here.model = model or SC.Cars.Model
                here.name = model and tostring(data.name or ''):sub(1, 24) or SC.Cars.Model
            end
            table.insert(d[kind][side], here)
            msg = ('Carro %d do lado %s gravado.'):format(#d[kind][side], side)
        else
            local i = math.tointeger(tonumber(data.index))
            if not i or not d[kind][side][i] then return false, 'Carro desconhecido.' end
            table.remove(d[kind][side], i)
            msg = 'Carro removido.'
        end
    elseif action == 'fixed_save' or action == 'fixed_model' then
        -- Carro fixo da defesa escolhido no gestor: fixed_save grava a posição/direção do carro de teste que o admin
        -- conduziu até ao sítio (client/mapadmin.lua) com o modelo escolhido (novo, ou index = mover um já gravado);
        -- fixed_model só troca o modelo de um já gravado. O modelo é um nome do GTA (a-z, 0-9, _) ou um hash.
        local hash = math.tointeger(tonumber(data.model))
        local model = hash and tostring(hash) or (type(data.model) == 'string' and data.model:lower() or '')
        if not hash and (#model < 2 or #model > 32 or not model:match('^[%w_]+$')) then return false, 'Modelo inválido.' end
        local saved = hash or model
        if not d.fixed then -- primeira edição: parte do que o mapa já tem
            d.fixed = {}
            for i, c in ipairs(fixedList((map.storm or {}).fixed)) do d.fixed[i] = { x = c.x, y = c.y, z = c.z, w = c.w, model = c.model, name = c.name } end
        end
        d.fixed = fixedList(d.fixed)
        local list = d.fixed
        local i = data.index ~= nil and math.tointeger(tonumber(data.index)) or nil
        if data.index ~= nil and (not i or not list[i]) then return false, 'Carro desconhecido.' end
        if action == 'fixed_model' then
            if not i then return false, 'Carro desconhecido.' end
            list[i].model, list[i].name = saved, model:sub(1, 24)
            msg = ('Fixo %d agora é um %s.'):format(i, model)
        else
            local x, y, z, w = tonumber(data.x), tonumber(data.y), tonumber(data.z), tonumber(data.w)
            if not (x and y and z and w) then return false, 'Posição inválida.' end
            -- O carro de teste é local (o servidor não o vê): a posição tem de estar junto ao admin, que vai lá dentro.
            local me = GetEntityCoords(GetPlayerPed(src))
            if #(vector3(x, y, z) - me) > 25.0 then return false, 'Posição longe de ti: entra no carro de teste e tenta outra vez.' end
            local car = { x = x, y = y, z = z, w = w % 360.0, model = saved, name = model:sub(1, 24) }
            if i then list[i] = car else table.insert(list, car) end
            msg = ('Carro fixo %d (%s) gravado: aparece em todas as rondas.'):format(i or #list, model)
        end
    elseif action == 'defense' and (data.value == 'cars' or data.value == 'none') then
        d.defense = data.value
        msg = 'Defesa gravada.'
    elseif action == 'attack' and (data.value == 'cars' or data.value == 'none') then
        d.attack = data.value
        msg = 'Ataque gravado.'
    elseif action == 'nocars' then
        d.attack, d.defense = 'none', 'none'
        msg = 'Sem carros normais neste mapa (os fixos aparecem sempre).'
    elseif action == 'avoid_add' or action == 'avoid_remove' then
        if not d.avoid then
            d.avoid = {}
            for i, a in ipairs((map.storm or {}).avoid or {}) do d.avoid[i] = { x = a.x, y = a.y, r = a.r } end
        end
        if action == 'avoid_add' then
            local r = tonumber(data.r)
            if not r or r < 10 or r > 2000 then return false, 'O raio tem de estar entre 10 e 2000 m.' end
            local here = adminHere(src)
            table.insert(d.avoid, { x = here.x, y = here.y, r = math.floor(r) })
            msg = 'Zona a evitar gravada aqui.'
        else
            local i = math.tointeger(tonumber(data.index))
            if not i or not d.avoid[i] then return false, 'Zona desconhecida.' end
            table.remove(d.avoid, i)
            msg = 'Zona removida.'
        end
    else
        return false, 'Ação desconhecida.'
    end
    if not next(d) then stormData[id] = nil end
    if not saveStorm() then return false, 'Não consegui gravar ' .. STORM_FILE end
    print(('[pvp] pvpmapas: %s [%d] %s %s'):format(GetPlayerName(src), src, tostring(action), tostring(id)))
    return true, msg
end

-- Testar carros (/pvpmapas): o servidor cria os carros do mapa como numa ronda a sério (mesmas funções:
-- resolveSides, spawnRoundVehicles, spawnRoundFixedVehicles), no routing bucket do admin. Um teste por admin;
-- apagado ao desligar, mudar de mapa, trocar de lado, sair do servidor ou parar o resource.
local carTests = {} -- [src] = { id, round, mode, vehicles }

local function clearCarTest(src)
    local t = carTests[src]
    if not t then return end
    for _, veh in ipairs(t.vehicles or {}) do
        if DoesEntityExist(veh) then DeleteEntity(veh) end
    end
    carTests[src] = nil
end

local function runCarTest(src, id, round, modeId)
    clearCarTest(src)
    local map = Maps.ById[id]
    local mode
    for _, m in ipairs(Config.Modes) do if m.id == modeId then mode = m end end
    if not map or not mode then return false, 'Mapa ou modo desconhecido.' end
    local teams = { attackers = {}, defenders = {} }
    for i = 1, mode.teamSize or 1 do teams.attackers[i], teams.defenders[i] = i, i end
    local game = {
        map = map, stormRadius = Storm.StartRadius(map, mode.id), round = round,
        match = { id = 0, teams = teams }, players = { [src] = {} },
        bucket = GetPlayerRoutingBucket(src), roundVehicles = {},
    }
    local test = { id = id, round = round, mode = mode.id, vehicles = game.roundVehicles }
    carTests[src] = test
    local sides = resolveSides(game)
    if carTests[src] ~= test then return false, 'Teste cancelado.' end -- desligado enquanto procurava as estradas
    local ms = map.storm or {}
    for _, side in ipairs(SIDES) do
        local key = Storm.SideKey(side, round)
        if not (side == 'defenders' and ms.defense == 'none') and not (side == 'attackers' and ms.attack == 'none') then
            spawnRoundVehicles(game, sides[key].cars)
        end
    end
    spawnRoundFixedVehicles(game, fixedList(ms.fixed)) -- os fixos aparecem sempre
    test.vehicles = game.roundVehicles
    return true, ('Ronda %d: %d carros criados.'):format(round, #game.roundVehicles)
end

AddEventHandler('playerDropped', function() clearCarTest(source) end)
AddEventHandler('onResourceStop', function(name)
    if name ~= GetCurrentResourceName() then return end
    for src in pairs(carTests) do clearCarTest(src) end
end)

local function carTestState(src)
    local t = carTests[src]
    return t and { id = t.id, round = t.round, mode = t.mode } or nil
end

lib.callback.register('pvp:mapadmin', function(src, data)
    if not Admin.Is(src) then return { ok = false, error = T.NoPermission } end
    if type(data) ~= 'table' then return { ok = false, error = 'Pedido inválido.' } end
    if data.action ~= 'list' and data.action ~= 'goto' and not Utils.Throttle(src, 'mapadmin', 150) then
        return { ok = false, error = T.TooFast }
    end
    local function reply(done, msg)
        local st = managerState()
        st.test = carTestState(src)
        return { ok = done == true, error = done ~= true and msg or nil, message = done == true and msg or nil, state = st }
    end
    if data.action == 'testcars' then
        if data.value ~= true then
            clearCarTest(src)
            return reply(true, 'Teste de carros desligado.')
        end
        if Game.MatchOf(src) then return reply(false, 'Não podes testar carros durante uma partida.') end
        local round = data.round == 2 and 2 or 1
        local ok, done, msg = pcall(runCarTest, src, tostring(data.id or ''), round, tostring(data.mode or ''))
        if not ok then
            print(('^1[pvp] pvpmapas: erro no teste de carros: %s^7'):format(tostring(done)))
            clearCarTest(src)
            return reply(false, 'Erro no servidor.')
        end
        return reply(done, msg)
    end
    local ok, done, msg = pcall(managerAction, src, data)
    if not ok then
        print(('^1[pvp] pvpmapas: erro em %s: %s^7'):format(tostring(data.action), tostring(done)))
        return reply(false, 'Erro no servidor.')
    end
    -- Teste ligado neste mapa e o mapa mudou: volta a criar os carros com os dados novos.
    local t = carTests[src]
    if done == true and t and data.action ~= 'list' and data.action ~= 'goto' then
        if t.id == data.id and Maps.ById[t.id] then
            pcall(runCarTest, src, t.id, t.round, t.mode)
        elseif t.id == data.id then
            clearCarTest(src)
        end
    end
    return reply(done, msg)
end)

-- /pvpstorm (só admins, dentro do jogo): grava o mapa de tempestade onde estás.
--   centro <mapa> [raio]     centro da zona (e raio inicial, se indicado)
--   lado <mapa> a|b          spawn da equipa a/b (posição e direção atuais)
--   carro <mapa> a|b         acrescenta um carro do lado a/b (no carro: a posição dele; a pé: a tua)
--   limpar <mapa> [a|b]      apaga os carros gravados (dos dois lados ou de um)
--   defesa <mapa> carros|sem          carros normais da equipa que defende (os fixos aparecem sempre)
--   ataque <mapa> carros|sem          carros normais da equipa que ataca
--   fixo <mapa>              acrescenta um carro fixo (no carro: esse modelo e posição); aparece em todas as rondas
--   limparfixos <mapa>       apaga os carros fixos gravados
--   ver <mapa>               mostra o que está gravado
RegisterCommand('pvpstorm', function(src, args)
    local function reply(text)
        if src == 0 then print('[pvp] ' .. text) else PVP.Notify(src, 'info', text) end
    end
    if src == 0 or not Admin.Is(src) then return reply(T.NoPermission) end
    local action, id, arg = args[1], args[2], args[3]
    if not action or not id then return reply('Uso: /pvpstorm centro|lado|carro|limpar|defesa|fixo|limparfixos|ver <mapa> [a|b|raio|carros|sem]') end
    if not Maps.ById[id] then return reply('Mapa desconhecido: ' .. tostring(id)) end
    local d = stormData[id] or {}
    stormData[id] = d
    local ped = GetPlayerPed(src)
    local ent = GetVehiclePedIsIn(ped, false)
    if ent == 0 then ent = ped end
    local c, h = GetEntityCoords(ent), GetEntityHeading(ent)
    local here = { x = c.x, y = c.y, z = c.z, w = h }
    local side = arg == 'a' or arg == 'b'

    if action == 'centro' then
        d.center = { x = c.x, y = c.y, z = c.z }
        local r = tonumber(arg)
        if r and r >= 50 and r <= 1500 then d.radius = r end
        reply(('Centro de %s gravado%s.'):format(id, d.radius and (' (raio ' .. d.radius .. ' m)') or ''))
    elseif action == 'lado' and side then
        d.spawns = d.spawns or {}
        d.spawns[arg] = here
        reply(('Spawn %s de %s gravado.'):format(arg, id))
    elseif action == 'carro' and side then
        d.cars = d.cars or { a = {}, b = {} }
        d.cars[arg] = d.cars[arg] or {}
        table.insert(d.cars[arg], here)
        reply(('Carro %d do lado %s de %s gravado.'):format(#d.cars[arg], arg, id))
    elseif action == 'limpar' then
        if d.cars then
            if side then d.cars[arg] = {} else d.cars = nil end
        end
        Maps.ById[id].storm = Maps.ById[id].storm or {}
        if not d.cars then Maps.ById[id].storm.cars = nil end
        reply(('Carros de %s apagados.'):format(id))
    elseif action == 'defesa' and (arg == 'carros' or arg == 'sem' or arg == 'fixos') then
        d.defense = arg == 'carros' and 'cars' or 'none' -- 'fixos' (antigo) = sem carros normais; os fixos aparecem sempre
        Maps.ById[id].storm = Maps.ById[id].storm or {}
        Maps.ById[id].storm.defense = d.defense
        reply(('Defesa de %s: %s.'):format(id, arg))
    elseif action == 'ataque' and (arg == 'carros' or arg == 'sem') then
        d.attack = arg == 'sem' and 'none' or 'cars'
        reply(('Ataque de %s: %s.'):format(id, arg))
    elseif action == 'fixo' then
        d.fixed = fixedList(d.fixed)
        local car = { x = here.x, y = here.y, z = here.z, w = here.w }
        car.model = ent ~= ped and GetEntityModel(ent) or SC.Cars.Model
        table.insert(d.fixed, car)
        reply(('Carro fixo %d de %s gravado: aparece em todas as rondas.'):format(#d.fixed, id))
    elseif action == 'limparfixos' then
        d.fixed = nil
        Maps.ById[id].storm = Maps.ById[id].storm or {}
        Maps.ById[id].storm.fixed = nil
        reply(('Carros fixos de %s apagados.'):format(id))
    elseif action == 'ver' then
        local function n(list) return list and #list or 0 end
        return reply(('%s: centro %s, raio %s, spawns a=%s b=%s, carros a=%d b=%d, defesa %s, fixos %d'):format(id, d.center and 'sim' or 'não',
            tostring(d.radius or '-'), d.spawns and d.spawns.a and 'sim' or 'não', d.spawns and d.spawns.b and 'sim' or 'não',
            n(d.cars and d.cars.a), n(d.cars and d.cars.b), d.defense or 'cars', #fixedList(d.fixed))
            .. (customData[id] and (customReady(id) and ' · no veto' or ' · falta gravar os spawns a e b para entrar no veto') or ''))
    else
        return reply('Uso: /pvpstorm centro|lado|carro|limpar|defesa|fixo|limparfixos|ver <mapa> [a|b|raio|carros|sem|fixos]')
    end

    if not SaveResourceFile(GetCurrentResourceName(), STORM_FILE, json.encode(stormData, { indent = true }), -1) then
        return reply('Não consegui gravar ' .. STORM_FILE)
    end
    applyStormData()
    syncCustomMaps() -- um mapa criado em jogo entra no veto quando tem os dois spawns
    resolvedSides = {} -- as posições corrigidas na estrada eram das antigas
    print(('[pvp] pvpstorm: %s [%d] %s %s'):format(GetPlayerName(src), src, action, id))
end, false)

--- Spawn de um jogador: o ponto gravado do lado da equipa, com os colegas lado a lado numa linha perpendicular à
--- direção gravada (1,25 m entre cada um), mesmo Z e mesma direção. Nada de círculos nem procura de chão aqui.
local function spawnPoint(game, side, index)
    local base, count = game.map.spawns[side], #game.match.teams[side]
    if STORM and game.stormSides then base = game.stormSides[Storm.SideKey(side, game.round)].spawn end
    local w = type(base) == 'vector4' and base.w or nil -- sem direção gravada: o client vira-o para o centro da zona
    local function at(x, y) return w and vec4(x, y, base.z, w) or vec3(x, y, base.z) end
    if count <= 1 then return at(base.x, base.y) end
    local h = math.rad(w or 0.0)
    local rx, ry = math.cos(h), math.sin(h) -- direita de quem olha para w (GTA: 0 = norte, sentido anti-horário)
    local off = (index - (count + 1) / 2) * 1.25
    return at(base.x + rx * off, base.y + ry * off)
end

--- Entrega a pistola e (se tiver) a arma principal, que fica na mão.
local function giveWeapons(src, pl, rules)
    local ped = GetPlayerPed(src)
    if ped == 0 then return end
    RemoveAllPedWeapons(ped, true)
    local pistol, primary = Weapons.ById[pl.pistol], pl.primary and Weapons.ById[pl.primary]
    local knife = Weapons.ById[Weapons.Knife]
    pl.lastWeapons = { [pistol.hashKey] = pistol, [knife.hashKey] = knife }
    if primary then pl.lastWeapons[primary.hashKey] = primary end
    GiveWeaponToPed(ped, knife.hashKey, 0, false, false)
    GiveWeaponToPed(ped, pistol.hashKey, pistol.ammo, false, not primary)
    if primary then GiveWeaponToPed(ped, primary.hashKey, primary.ammo, false, true) end
    -- Acessórios do Loadout (o nível de cada um é confirmado em PVP.WeaponComponents). Torneio: os do loadout do torneio.
    local components = rules and TournamentLoadout.Components or PVP.WeaponComponents
    for _, w in ipairs({ pistol, primary }) do
        for _, component in ipairs(components(src, w.id)) do GiveWeaponComponentToPed(ped, w.hashKey, component) end
    end
end

--- Cada equipa passa para o outro lado; o resultado acompanha a equipa.
function Game.SwapSides(game)
    local teams, score = game.match.teams, game.score
    teams.attackers, teams.defenders = teams.defenders, teams.attackers
    score.attackers, score.defenders = score.defenders, score.attackers
    local streak = game.otStreak -- torneio: rondas de prolongamento seguidas (acompanham a equipa, como o score)
    if streak then streak.attackers, streak.defenders = streak.defenders, streak.attackers end
    for _, pl in pairs(game.players) do pl.side = OTHER[pl.side] end
end

--- Partida do torneio: placar ao vivo na aba Torneio e no Discord (server/tournament.lua). Nunca interrompe a ronda.
local function roundUpdate(game)
    if not (Tournament and Tournament.OnRoundUpdate and game.match.tournament) then return end
    local ok, err = pcall(Tournament.OnRoundUpdate, game.match.tournament, game.score, game.players, game.round,
        game.rules.Info(game.round, game.score, game.phase, game.otStreak))
    if not ok then print('^3[pvp] torneio: placar ao vivo falhou: ' .. tostring(err) .. '^7') end
end

local function startRound(game)
    game.round = game.round + 1
    game.phase, game.roundWinner = 'buy', nil
    game.combat = {}
    for _, pl in pairs(game.players) do pl.killedBy = nil end
    local rules = game.rules
    local prep = rules and not rules.IsPistolRound(game.round) and rules.PrepTime or cfg.BuyTime
    game.deadline = GetGameTimer() + prep * 1000

    if rules then
        -- Torneio: troca de lados antes da 6 e a cada ronda do prolongamento depois da 11; sem economia.
        game.swappedNow = rules.SwapsBefore(game.round)
        if game.swappedNow then
            Game.SwapSides(game)
            for _, src in ipairs(active(game)) do PVP.Notify(src, 'info', T.TournamentSwapped) end
        end
        for _, pl in pairs(game.players) do rules.Loadout(pl, game.round) end
        roundUpdate(game) -- placar ao vivo no bracket (ronda nova)
    elseif game.round == HALF + 1 then
        Game.SwapSides(game)
        game.lossStreak = { attackers = 0, defenders = 0 }
        for _, pl in pairs(game.players) do resetEconomy(pl) end -- economia recomeça: dinheiro inicial e só a pistola
        for _, src in ipairs(active(game)) do PVP.Notify(src, 'info', T.SidesSwapped) end
    end

    -- Tempestade: carros novos à frente de cada equipa e zonas novas (o minimapa mostra já a primeira zona seguinte).
    if STORM and game.stormSides then
        removeRoundVehicles(game)
        game.stormZones = Storm.BuildZones(Storm.Center(game.map), game.stormRadius, SC.Phases, math.random, game.map.storm and game.map.storm.avoid)
        game.stormLiveAt, game.nextStormHit = nil, nil
        -- Carros normais (Brioso/Kuruma): defesa (map.storm.defense) e ataque (map.storm.attack) 'cars' ou 'none'.
        local ms = game.map.storm or {}
        for _, side in ipairs(SIDES) do
            local key = Storm.SideKey(side, game.round)
            if not (side == 'defenders' and ms.defense == 'none') and not (side == 'attackers' and ms.attack == 'none') then
                spawnRoundVehicles(game, game.stormSides[key].cars)
            end
        end
    else
        removeRoundVehicles(game)
    end
    -- Carros fixos do mapa (trancados e indestrutíveis): aparecem SEMPRE, em todas as rondas, seja qual for o lado, a
    -- equipa, o modo ou a defesa. Os da ronda anterior já foram apagados acima (removeRoundVehicles), por isso não duplicam.
    spawnRoundFixedVehicles(game, fixedList((game.map.storm or {}).fixed))

    for _, side in ipairs(SIDES) do
        for index, src in ipairs(game.match.teams[side]) do
            local pl = game.players[src]
            if not pl.left then
                pl.alive = true
                pl.bought = {}             -- só se recupera o dinheiro de armas compradas nesta ronda
                pl.roundMoney = pl.money   -- o que os adversários veem durante a ronda

                local ped = GetPlayerPed(src)
                if ped ~= 0 then
                    RemoveAllPedWeapons(ped, true)
                end
                TriggerClientEvent('pvp:game:spawn', src, spawnPoint(game, side, index))
            end
        end
    end
    push(game)
    if cfg.ResyncOnRound then -- depois de todos estarem nos spawns (o teleporte do client demora até ~1 s)
        local round = game.round
        SetTimeout(1500, function()
            if game.round == round and game.phase == 'buy' then resyncAll(game) end
        end)
    end
end

--- Refaz as cópias dos outros jogadores no jogo de src: sai do bucket da partida e volta 300 ms depois (o FiveM apaga
--- e volta a criar as cópias). Tira corpos "fantasma" que ficaram mortos só nesse ecrã. Nunca dentro de um carro.
--- Definida antes do pvp:game:resync que a usa (uma local só existe a partir da linha onde é declarada).
local function resyncPlayer(game, src)
    local ped = GetPlayerPed(src)
    if ped == 0 or GetVehiclePedIsIn(ped, false) ~= 0 then return false end
    SetPlayerRoutingBucket(src, Config.Lobby.BucketOffset + src)
    SetTimeout(300, function()
        if playerGame[src] == game and game.players[src] and not game.players[src].left then
            SetPlayerRoutingBucket(src, game.bucket)
        end
    end)
    return true
end

-- O client viu um adversário morto que a partida diz estar vivo: refaz as cópias desse client (no máximo 1 vez a cada 5 s).
RegisterNetEvent('pvp:game:resync', function()
    local src = source
    local game = playerGame[src]
    local pl = game and game.players[src]
    if not pl or pl.left then return end
    local now = GetGameTimer()
    if pl.lastResync and now - pl.lastResync < 5000 then return end
    pl.lastResync = now
    resyncPlayer(game, src)
end)

-- /pvpresync (staff, dentro de uma partida): refaz as cópias de todos os jogadores dessa partida.
RegisterCommand('pvpresync', function(src)
    if src == 0 or not IsPlayerAceAllowed(tostring(src), 'command.pvp_moderate') then return end
    local game = playerGame[src]
    if not game then return TriggerClientEvent('chat:addMessage', src, { args = { 'PVP', 'Não estás numa partida.' } }) end
    resyncAll(game)
    TriggerClientEvent('chat:addMessage', src, { args = { 'PVP', 'Cópias dos jogadores refeitas.' } })
end, false)

function resyncAll(game) -- a local declarada no topo
    for _, src in ipairs(active(game)) do resyncPlayer(game, src) end
end

local function goLive(game)
    game.phase = 'live'
    game.deadline = GetGameTimer() + cfg.RoundTime * 1000
    if STORM then
        -- A ronda acaba quando uma equipa fica sem ninguém; a última fase fecha a zona, por isso isto é só uma rede.
        game.stormLiveAt = GetGameTimer()
        game.deadline = game.stormLiveAt + Storm.Duration(SC.Phases) + 20000
    end
    for _, src in ipairs(active(game)) do
        giveWeapons(src, game.players[src], game.rules)
    end
    push(game)
end

local function aliveCount(game, side)
    local n = 0
    for _, src in ipairs(game.match.teams[side]) do
        local pl = game.players[src]
        if pl.alive and not pl.left then n = n + 1 end
    end
    return n
end

local function endRound(game, winner)
    game.phase, game.roundWinner = 'end', winner
    game.score[winner] = game.score[winner] + 1

    local loser = OTHER[winner]
    game.lossStreak[winner] = 0
    game.lossStreak[loser] = game.lossStreak[loser] + 1
    local lossReward = Game.LossReward(game.lossStreak[loser])
    for _, pl in pairs(game.players) do
        if not pl.left then addMoney(pl, pl.side == winner and E.Win or lossReward) end
    end
    game.deadline = GetGameTimer() + cfg.RoundEndTime * 1000
    if game.rules then
        game.rules.UpdateStreak(game.otStreak, game.round, winner)
        game.winner = game.rules.Winner(game.score, game.round, game.otStreak) -- 6 rondas, ou 2 seguidas no prolongamento
        roundUpdate(game) -- placar ao vivo no bracket (ronda ganha)
    else
        game.winner = Game.Winner(game.score, cfg.RoundsToWin)
    end
    push(game)
    for _, src in ipairs(active(game)) do sendCombat(game, src, true) end
end

local function checkElimination(game)
    if game.phase ~= 'live' then return end
    if aliveCount(game, 'attackers') == 0 then
        endRound(game, 'defenders')
    elseif aliveCount(game, 'defenders') == 0 then
        endRound(game, 'attackers')
    end
end

--- Pontos de MMR de um jogador no fim da partida.
function Game.MmrDelta(won, abandoned)
    if abandoned then return -(Ranks.LossPoints + Ranks.AbandonPenalty) end
    return won and Ranks.WinPoints or -Ranks.LossPoints
end

--- Pontos aplicados no fim da partida, linha a linha (para o ecrã final) e o total.
--- { { label, value, arg? } }: label é texto da NUI (traduzido lá); arg entra no {0}.
--- s = { kills, assists, headshots, damage, mvp, aboveTeam } (estatísticas do servidor nesta partida).
--- Desempenho (Ranks.Performance): cada parte tem limite e o total também (Max); conta na vitória e na derrota
--- (quem joga bem ganha mais e perde menos), nunca no abandono.
--- short: a equipa do jogador tinha menos jogadores (partida alternativa, ex.: 5v4) — perde só ShortTeamLoss dos pontos.
function Game.MmrBreakdown(won, abandoned, s, short)
    s = s or {}
    local lines = { { label = abandoned and 'Abandono' or won and 'Vitória' or 'Derrota', value = Game.MmrDelta(won, abandoned) } }
    if short and not won and not abandoned then
        lines[1] = { label = 'Derrota (equipa com menos jogadores)', value = -math.floor(Ranks.LossPoints * (Config.Matchmaking.ShortTeamLoss or 1) + 0.5) }
    end
    local total = lines[1].value
    if abandoned then return lines, total end

    local P, bonus = Ranks.Performance, 0
    local function add(label, arg, value)
        if value > 0 then
            lines[#lines + 1] = { label = label, arg = arg, value = value }
            bonus = bonus + value
        end
    end
    local kills, assists, hs = math.floor(s.kills or 0), math.floor(s.assists or 0), math.floor(s.headshots or 0)
    local damage = math.floor(s.damage or 0)
    add('Abates ({0})', kills, math.min(P.KillsMax, kills * P.PerKill))
    add('Assistências ({0})', assists, math.min(P.AssistsMax, assists // P.AssistsPer))
    add('Headshots ({0})', hs, math.min(P.HeadshotsMax, hs // P.HeadshotsPer))
    add('Dano ({0})', damage, math.min(P.DamageMax, damage // P.DamagePer))
    if s.mvp then add('MVP da partida', nil, P.Mvp) end
    if s.aboveTeam then add('Acima da média da equipa', nil, P.AboveTeam) end
    if bonus > P.Max then
        lines[#lines + 1] = { label = 'Limite do bónus ({0})', arg = P.Max, value = P.Max - bonus }
        bonus = P.Max
    end
    return lines, total + bonus
end

--- Admin deixa de assistir: volta ao seu bucket do lobby e fica disponível.
local function releaseSpectator(src, game)
    spectating[src] = nil
    if game then game.spectators[src] = nil end
    MumbleSetPlayerMuted(src, false) -- volta a poder falar
    local p = PVP.Players[src]
    if not p then return end
    p.status = PVP.Status.Available
    SetPlayerRoutingBucket(src, Config.Lobby.BucketOffset + src)
    TriggerClientEvent('pvp:admin:spectateEnd', src)
end

-- Rádio de equipa (pma-voice): o servidor põe cada jogador no canal da sua equipa e só ele lá entra (o pma-voice deixa
-- o client pedir qualquer canal, por isso cada canal tem um addChannelCheck). 1v1: a equipa é um jogador, fica sozinho.
local function voiceReady() return GetResourceState('pma-voice') == 'started' end

function Game.RadioChannel(matchId, teamIndex) return cfg.RadioChannelBase + matchId * 2 + teamIndex end

local function startRadio(game)
    if not voiceReady() then return end
    for i, side in ipairs(SIDES) do
        local channel = Game.RadioChannel(game.match.id, i)
        exports['pma-voice']:addChannelCheck(channel, function(src)
            local g = playerGame[src]
            return g ~= nil and g.players[src].radio == channel
        end)
        for _, src in ipairs(game.match.teams[side]) do
            local pl = game.players[src]
            pl.radio = channel -- fixo na partida: a troca de lados ao intervalo muda os dois lados juntos
            if not pl.left then exports['pma-voice']:setPlayerRadio(src, channel) end
        end
    end
end

local function stopRadio(game)
    if not voiceReady() then return end
    for src, pl in pairs(game.players) do
        if not pl.left then exports['pma-voice']:setPlayerRadio(src, 0) end
    end
    for i in ipairs(SIDES) do exports['pma-voice']:removeChannelCheck(Game.RadioChannel(game.match.id, i)) end
end

-- ---------------------------------------------------------------- veículos fixos do mapa (Maps[].vehicles)
-- Criados pelo servidor no bucket da partida, trancados e congelados. A statebag pvp:fixedVehicle faz cada client
-- que os vê torná-los indestrutíveis (client/game.lua); o dano a eles também é cancelado no weaponDamageEvent.

local function removeFixedVehicles(game)
    removeRoundVehicles(game) -- e os carros da ronda (tempestade)
    for _, veh in ipairs(game.vehicles or {}) do
        if DoesEntityExist(veh) then DeleteEntity(veh) end
    end
    game.vehicles = {}
end

local function spawnFixedVehicles(game)
    game.vehicles = {}
    for _, v in ipairs(game.map.vehicles or {}) do
        local c = v.coords
        local veh = CreateVehicleServerSetter(joaat(v.model), 'automobile', c.x, c.y, c.z, c.w)
        if veh and veh ~= 0 then
            game.vehicles[#game.vehicles + 1] = veh
            SetEntityRoutingBucket(veh, game.bucket)
            SetEntityOrphanMode(veh, 2) -- não é apagado se o dono sair; só no fim da partida
            FreezeEntityPosition(veh, true)
            SetVehicleDoorsLocked(veh, 2)
            Entity(veh).state:set('pvp:fixedVehicle', true, true)
        else
            print(('[pvp] mapa %s: não consegui criar o veículo %s'):format(game.map.id, v.model))
        end
    end
end

AddEventHandler('onResourceStop', function(resource)
    if resource ~= GetCurrentResourceName() then return end
    for _, game in pairs(games) do removeFixedVehicles(game) end
end)

local function finishGame(game)
    if game.phase == 'over' then return end
    game.phase = 'over'
    games[game.match.id] = nil
    pcall(removeFixedVehicles, game) -- nunca interrompe o fim da partida
    stopRadio(game)
    for src in pairs(game.spectators) do releaseSpectator(src, game) end

    local match, winner = game.match, game.winner
    local mvp
    for src, pl in pairs(game.players) do
        playerGame[src] = nil
        pl.won = pl.side == winner and not pl.left
        if not pl.left and (not mvp or pl.kills > mvp.kills or (pl.kills == mvp.kills and pl.deaths < mvp.deaths)) then mvp = pl end
    end
    if mvp then mvp.mvp = true end
    local sizes = { attackers = #match.teams.attackers, defenders = #match.teams.defenders }
    -- Média da equipa (abates + assistências / 2) de quem acabou a partida: "Acima da média da equipa" no MMR.
    local rating = function(pl) return pl.kills + pl.assists / 2 end
    local teamSum, teamN = { attackers = 0, defenders = 0 }, { attackers = 0, defenders = 0 }
    for _, pl in pairs(game.players) do
        if not pl.left then
            teamSum[pl.side] = teamSum[pl.side] + rating(pl)
            teamN[pl.side] = teamN[pl.side] + 1
        end
    end
    for _, pl in pairs(game.players) do
        local total
        local short = sizes[pl.side] < sizes[pl.side == 'attackers' and 'defenders' or 'attackers']
        local n = teamN[pl.side]
        local aboveTeam = n > 1 and rating(pl) > 0 and rating(pl) > teamSum[pl.side] / n
        pl.mmrLines, total = Game.MmrBreakdown(pl.won, pl.left, { kills = pl.kills, assists = pl.assists, headshots = pl.headshots,
            damage = pl.damage, mvp = pl.mvp, aboveTeam = aboveTeam }, short)
        pl.mmrAfter = math.max(0, pl.mmrBefore + total)
        if match.tournament then -- partidas do torneio (server/tournament.lua) não mexem no MMR
            pl.mmrLines, pl.mmrAfter = { { label = 'Partida de torneio (sem MMR)', value = 0 } }, pl.mmrBefore
        end
    end

    DB.SaveMatch(game.dbId, match, game.score, winner, game.players)
    if match.tournament and Tournament then
        -- Marca já (antes do Matches.Finish mais abaixo) para o torneio não voltar a partida a "pronto".
        match.tournament.finished = true
        local score, players = { attackers = game.score.attackers, defenders = game.score.defenders }, game.players
        CreateThread(function() Tournament.OnGameFinished(match.tournament, winner, score, players) end)
    end
    Ranking.Invalidate()
    Progression.OnMatchFinished(game.players)

    -- Estatísticas por arma (também na memória, para o Loadout mostrar sem reler a base de dados)
    for src, pl in pairs(game.players) do
        local p = PVP.Players[src]
        for weaponId, s in pairs(pl.wstats or {}) do
            if pl.identifier then DB.AddWeaponStats(pl.identifier, weaponId, s) end
            if p and p.weaponStats and p.identifier == pl.identifier then
                local t = p.weaponStats[weaponId] or { kills = 0, headshots = 0, hits = 0 }
                t.kills, t.headshots, t.hits = t.kills + s.kills, t.headshots + s.headshots, t.hits + s.hits
                p.weaponStats[weaponId] = t
            end
        end
    end

    -- Quem jogou esta partida (para os reports no ecrã final)
    local roster = {}
    for src, pl in pairs(game.players) do
        roster[src] = { identifier = pl.identifier, name = pl.name, pid = PVP.Players[src] and PVP.Players[src].pid }
    end
    for src in pairs(game.players) do
        if PVP.Players[src] then PVP.Players[src].lastMatch = { roster = roster, mode = match.mode, map = game.map.label, id = game.dbId } end
    end

    for src, pl in pairs(game.players) do
        if not pl.left then
            SetPlayerRoutingBucket(src, Config.Lobby.BucketOffset + src)
            local ped = GetPlayerPed(src)
            if ped ~= 0 then
                RemoveAllPedWeapons(ped, true)
                SetPedArmour(ped, 0)
            end
            if game.rules then TournamentLoadout.Restore(src) end -- volta às skins normais
            PVP.Refresh(src)
        end
    end

    Matches.Finish(match)

    local teams = {}
    for _, side in ipairs(SIDES) do
        local list = {}
        for _, id in ipairs(match.teams[side]) do
            local pl = game.players[id]
            list[#list + 1] = { id = id, name = pl.name, avatar = PVP.Players[id] and PVP.Players[id].avatar, kills = pl.kills, deaths = pl.deaths, assists = pl.assists, left = pl.left, mvp = pl.mvp }
        end
        teams[side] = list
    end

    -- Drops (Config.Clothing.Drops): só quem acabou a partida e só em partidas com a duração mínima.
    local long = os.time() - (game.startedAt or os.time()) >= (Config.Clothing.Drops.MinMatchSeconds or 0)
    for _, src in ipairs(active(game)) do
        local pl = game.players[src]
        local drops = long and not pl.left and Store.GiveDrops(src, Store.DropCount(math.random), 'partida') or {}
        TriggerClientEvent('pvp:game:result', src, {
            drops = #drops > 0 and drops or nil,
            won = pl.won,
            winner = winner,
            myTeam = pl.side,
            score = game.score,
            map = game.map.label,
            mode = match.mode,
            mmrBefore = pl.mmrBefore,
            mmrAfter = pl.mmrAfter,
            rank = Ranks.FromMMR(pl.mmrAfter),
            rankBefore = Ranks.FromMMR(pl.mmrBefore), -- ecrã final: a barra do rank anima de antes para depois
            mmrLines = pl.mmrLines,
            stats = { kills = pl.kills, deaths = pl.deaths, assists = pl.assists, headshots = pl.headshots,
                damage = math.floor(pl.damage or 0), mvp = pl.mvp or false },
            xp = Config.BattlePass.MatchXp + (pl.won and Config.BattlePass.WinXp or 0),
            teams = teams,
        })
    end
end

function Game.Start(match)
    local map = Maps.ById[match.map]
    local game = {
        match = match,
        map = map,
        bucket = cfg.BucketOffset + match.id,
        round = 0,
        score = { attackers = 0, defenders = 0 },
        lossStreak = { attackers = 0, defenders = 0 },
        players = {},
        spectators = {}, -- [src] = true (admins a assistir)
        phase = 'loading', deadline = math.huge, -- até a primeira ronda começar
        stormRadius = STORM and Storm.StartRadius(map, match.mode) or nil,
        rules = match.tournament and (match.tournament.rules or TR) or nil, -- partida do torneio: regras de shared/tournament_rules.lua
        otStreak = match.tournament and TR.NewStreak() or nil, -- rondas de prolongamento seguidas ganhas por lado
    }

    for _, side in ipairs(SIDES) do
        for _, src in ipairs(match.teams[side]) do
            local p = PVP.Players[src]
            game.players[src] = {
                name = p and p.name or ('#' .. src),
                identifier = p and p.identifier,
                side = side,
                alive = false,
                left = not p,
                kills = 0, deaths = 0, assists = 0, headshots = 0,
                items = {},
                mmrBefore = p and p.mmr or Ranks.StartMMR,
            }
            resetEconomy(game.players[src])
            playerGame[src] = game
        end
    end

    game.startedAt = os.time()
    game.dbId = DB.CreateMatch(match)
    games[match.id] = game

    SetRoutingBucketPopulationEnabled(game.bucket, false)
    SetRoutingBucketEntityLockdownMode(game.bucket, 'relaxed') -- clients não criam entidades por script (veículos, objetos)
    spawnFixedVehicles(game)
    for _, src in ipairs(active(game)) do
        SetPlayerRoutingBucket(src, game.bucket)
        TriggerClientEvent('pvp:game:start', src, { center = STORM and Storm.Center(map) or map.center, radius = game.stormRadius or map.radius, map = map.label, storm = STORM,
            -- Roupa do lobby em partida; no torneio (e no teste) a roupa por defeito, casaco cor 0 para quem começa a
            -- atacar e cor 1 para quem começa a defender (a cor fica com a equipa: só se veste aqui, no início).
            skin = match.tournament and Clothing.TournamentOutfit(PVP.Players[src] and PVP.Players[src].skin,
                    game.players[src].side == 'attackers' and 0 or 1)
                or PVP.WithDefaultClothes(PVP.Players[src] and PVP.Players[src].skin) })
    end

    startRadio(game)
    -- Partida de torneio: skins e acessórios do loadout do torneio (server/tournament_loadout.lua).
    if game.rules then
        for _, src in ipairs(active(game)) do CreateThread(function() TournamentLoadout.Prepare(src) end) end
    end
    -- Partida de torneio: os casters ligados e livres no lobby entram logo a assistir (server/tournament.lua).
    if match.tournament and Tournament and Tournament.OnGameStarted then
        CreateThread(function() Tournament.OnGameStarted(match.id) end)
    end
    if STORM then
        CreateThread(function()
            game.stormSides = resolveSides(game)
            if games[match.id] == game and game.phase == 'loading' then startRound(game) end
        end)
    else
        startRound(game)
    end
end

-- ---------------------------------------------------------------- admin (server/admin.lua)

--- Partidas a decorrer, para a aba Admin.
function Game.List()
    local list = {}
    for id, game in pairs(games) do
        local players, watching = {}, 0
        for src, pl in pairs(game.players) do
            local p = PVP.Players[src]
            players[#players + 1] = { id = src, pid = p and p.pid, name = pl.name, side = pl.side, kills = pl.kills, deaths = pl.deaths, left = pl.left }
        end
        for _ in pairs(game.spectators) do watching = watching + 1 end
        list[#list + 1] = { id = id, mode = game.match.mode, map = game.map.label, round = game.round, phase = game.phase,
            score = game.score, players = players, spectators = watching }
    end
    table.sort(list, function(a, b) return a.id < b.id end)
    return list
end

--- Para o anti-batota: a partida e o jogador (ou nil) e se a arma (hash) é uma das que o servidor lhe entregou.
function Game.PlayerState(src)
    local game = playerGame[src]
    return game, game and game.players[src]
end
function Game.Carries(pl, hash) return carried(pl, hash) ~= nil end

--- Id da partida em que o jogador está a jogar (ou nil).
function Game.MatchOf(src)
    local game = playerGame[src]
    return game and game.match.id
end

--- Termina uma partida sem vencedor: ninguém ganha nem perde MMR, desafios ou XP. Devolve true se existia.
--- text = aviso mostrado a todos (por defeito: terminada por um administrador).
function Game.Cancel(matchId, text)
    local game = games[matchId]
    if not game or game.phase == 'over' then return false end
    game.phase = 'over'
    games[matchId] = nil
    pcall(removeFixedVehicles, game) -- nunca interrompe o fim da partida
    stopRadio(game)
    DB.CancelMatch(game.dbId)
    for src, pl in pairs(game.players) do
        playerGame[src] = nil
        if not pl.left then
            SetPlayerRoutingBucket(src, Config.Lobby.BucketOffset + src)
            local ped = GetPlayerPed(src)
            if ped ~= 0 then
                RemoveAllPedWeapons(ped, true)
                SetPedArmour(ped, 0)
            end
            if game.rules then TournamentLoadout.Restore(src) end -- volta às skins normais
            TriggerClientEvent('pvp:game:cancelled', src, text or T.MatchCancelled)
        end
    end
    for src in pairs(game.spectators) do releaseSpectator(src, game) end
    Matches.Finish(game.match, text or T.MatchCancelled)
    return true
end

--- Admin passa a assistir uma partida (fica invisível no bucket dela). Devolve nil ou a mensagem de erro.
function Game.Spectate(src, matchId)
    local game, p = games[matchId], PVP.Players[src]
    if not game or game.phase == 'over' then return T.MatchNotFound end
    if not p or spectating[src] or playerGame[src] or p.status ~= PVP.Status.Available then return T.AdminBusy end
    p.status = PVP.Status.InMatch -- não pode ser convidado nem entrar na fila enquanto assiste
    spectating[src], game.spectators[src] = game, true
    MumbleSetPlayerMuted(src, true) -- a assistir ninguém o ouve (continua a ouvir a partida)
    SetPlayerRoutingBucket(src, game.bucket)
    TriggerClientEvent('pvp:admin:spectate', src, { center = game.map.center, map = game.map.label, mode = game.match.mode,
        state = spectatorState(game) })
end

--- Posição de um jogador da partida que src está a assistir (o servidor sabe sempre onde está, mesmo quando o PED
--- ainda não chegou ao cliente de quem assiste). nil se não estiver a assistir ou o jogador não for dessa partida.
function Game.SpectateCoords(src, target)
    local game = spectating[src]
    local pl = game and game.players[target]
    if not pl or pl.left then return nil end
    local ped = GetPlayerPed(target)
    if ped == 0 then return nil end
    local c = GetEntityCoords(ped)
    return { x = c.x, y = c.y, z = c.z }
end

lib.callback.register('pvp:admin:spectateCoords', function(src, target)
    if not Utils.Throttle(src, 'spectateCoords', 300) then return nil end
    return Game.SpectateCoords(src, math.tointeger(tonumber(target)))
end)

function Game.StopSpectate(src)
    if spectating[src] then releaseSpectator(src, spectating[src]) end
end

--- Está a assistir uma partida (admin ou caster do torneio)? O anti-batota ignora quem assiste.
function Game.IsSpectating(src) return spectating[src] ~= nil end

--- A partida (id de server/matches.lua) existe e ainda não acabou?
function Game.IsRunning(matchId)
    local game = games[matchId]
    return game ~= nil and game.phase ~= 'over'
end

function Game.OnPlayerDropped(src)
    if spectating[src] then spectating[src].spectators[src] = nil spectating[src] = nil MumbleSetPlayerMuted(src, false) end
    local game = playerGame[src]
    if not game then return end
    playerGame[src] = nil

    local pl = game.players[src]
    pl.left, pl.alive = true, false

    for _, other in ipairs(active(game)) do PVP.Notify(other, 'error', T.PlayerAbandoned:format(pl.name)) end

    -- Uma equipa sem jogadores perde a partida.
    for _, side in ipairs(SIDES) do
        local remaining = 0
        for _, id in ipairs(game.match.teams[side]) do
            if not game.players[id].left then remaining = remaining + 1 end
        end
        if remaining == 0 then
            game.winner = OTHER[side]
            return finishGame(game)
        end
    end

    checkElimination(game)
    push(game)
end

-- Morte reportada pelo próprio jogador. O servidor valida quem a provocou antes de atribuir a kill.
RegisterNetEvent('pvp:game:died', function(killerId, weaponHash, headshot, assisters)
    local src = source
    local game = playerGame[src]
    if not game or game.phase ~= 'live' then return end
    local victim = game.players[src]
    if not victim.alive then return end

    victim.alive = false
    victim.diedAt = GetGameTimer()
    victim.deaths = victim.deaths + 1
    victim.primary, victim.pistol, victim.items = nil, Weapons.Default, {} -- quem morre perde as armas e os consumíveis

    killerId = math.tointeger(tonumber(killerId))
    local killer = killerId and game.players[killerId]
    if killer and (killer.side == victim.side or killer.left) then killer = nil end

    -- Se o autor morreu no mesmo instante já perdeu as armas: vale a última entrega (killer.lastWeapons).
    local weapon
    if killer then
        local hash = hashOf(weaponHash)
        weapon = carried(killer, hash) or (killer.lastWeapons and killer.lastWeapons[hash])
        local distance = #(GetEntityCoords(GetPlayerPed(src)) - GetEntityCoords(GetPlayerPed(killerId)))
        if not weapon or distance > cfg.MaxKillDistance then
            print(('^3[pvp] kill rejeitada: %s -> %s (arma %s, %.0fm)^7'):format(killer.name, victim.name, tostring(weaponHash), distance))
            killer = nil
        end
    end

    -- Headshot: o que o servidor viu no último acerto deste autor (hitComponent); sem acerto recente, o do client.
    local hit = victim.lastHit
    if killer and hit and hit.by == killerId and GetGameTimer() - hit.at < 3000 then headshot = hit.headshot or headshot == true end
    victim.lastHit = nil

    -- Relatório de combate: quem (ou o quê) me matou.
    if killer then
        combatHit(game, killerId, src, 0, weapon.id, true)
        local kp = PVP.Players[killerId]
        local mmr = kp and kp.mmr or 0
        victim.killedBy = { name = killer.name, avatar = kp and kp.avatar, mmr = mmr, rank = Ranks.FromMMR(mmr), weapon = weapon.id }
    else
        local cause = 'suicide'
        if STORM and game.stormLiveAt then
            local c = GetEntityCoords(GetPlayerPed(src))
            if Storm.Outside(Storm.At(game.stormZones, SC.Phases, GetGameTimer() - game.stormLiveAt), c.x, c.y) then cause = 'storm' end
        end
        victim.killedBy = { cause = cause }
    end

    if killer then
        killer.kills = killer.kills + 1
        addMoney(killer, E.Kill)
        if headshot == true then killer.headshots = killer.headshots + 1 end
        local s = wstat(killer, weapon.id)
        s.kills = s.kills + 1
        if headshot == true then s.headshots = s.headshots + 1 end
        PVP.GrantWeaponXp(killerId, weapon.id, headshot == true)
        Game.KillVest(killer)
    end

    if type(assisters) == 'table' then
        local counted = {}
        for i = 1, math.min(#assisters, 10) do
            local id = math.tointeger(tonumber(assisters[i]))
            local pl = id and game.players[id]
            if pl and pl ~= killer and not counted[id] and pl.side ~= victim.side then
                counted[id] = true
                pl.assists = pl.assists + 1
            end
        end
    end

    local feed = {
        killerId = killer and killerId, -- o client do autor toca o som de kill (só kills validadas)
        killer = killer and killer.name,
        killerSide = killer and killer.side,
        victim = victim.name,
        victimId = src,
        victimSide = victim.side,
        weapon = killer and weapon.label,
        weaponId = killer and weapon.id, -- a NUI mostra o ícone por id (não depende do catálogo da compra)
        headshot = killer and headshot == true,
    }
    for _, id in ipairs(active(game)) do TriggerClientEvent('pvp:game:kill', id, feed) end
    for src in pairs(game.spectators) do TriggerClientEvent('pvp:admin:spectateKill', src, feed) end -- casters e staff

    push(game)
    sendCombat(game, src)
    checkElimination(game)
end)

--- Recompensa por kill: quem está vivo e não tem colete no inventário ganha um (não se vende: não foi comprado).
function Game.KillVest(pl)
    if pl.alive and (pl.items.vest or 0) == 0 then pl.items.vest = 1 end
end
do
    local a, b, c = { alive = true, items = {} }, { alive = true, items = { vest = 1 } }, { alive = false, items = {} }
    Game.KillVest(a); Game.KillVest(b); Game.KillVest(c)
    assert(a.items.vest == 1 and b.items.vest == 1 and c.items.vest == nil)
end

--- Quem dispara pode causar dano? nil = sim; false = não, mas sem suspeita (tiro atrasado no fim da ronda);
--- texto = não, e conta como suspeito.
function Game.ShooterCheck(phase, pl, now)
    if pl.left then return 'dano depois de sair da partida' end
    if phase ~= 'live' then return false end
    if not pl.alive and now - (pl.diedAt or 0) > cfg.TradeWindow then return 'dano depois de morrer' end
end
assert(Game.ShooterCheck('live', { alive = true }, 9000) == nil)
assert(Game.ShooterCheck('live', { alive = false, diedAt = 9000 }, 9000 + cfg.TradeWindow) == nil) -- troca de tiros
assert(type(Game.ShooterCheck('live', { alive = false, diedAt = 9000 }, 9001 + cfg.TradeWindow)) == 'string')
assert(Game.ShooterCheck('end', { alive = true }, 0) == false and type(Game.ShooterCheck('end', { left = true }, 0)) == 'string')

--- Tiro rejeitado: regista e, à FlagsToReport.ª vez na partida, avisa a staff no Discord.
local function flag(game, src, pl, reason)
    pl.flags = (pl.flags or 0) + 1
    pl.flagReasons = pl.flagReasons or {}
    if #pl.flagReasons < 10 then pl.flagReasons[#pl.flagReasons + 1] = reason end
    print(('^3[pvp] tiro rejeitado (%s): %s^7'):format(pl.name, reason))
    if pl.flags == cfg.FlagsToReport then
        Reports.Anticheat(src, pl, pl.flagReasons, { mode = game.match.mode, map = game.map.label, id = game.dbId, round = game.round })
    end
end

--- Validação de cada tiro que acerta noutro jogador (o cliente pede ao servidor para aplicar o dano; com
--- CancelEvent o dano não acontece). Também conta os acertos de cada arma para as estatísticas.
AddEventHandler('weaponDamageEvent', function(sender, data)
    sender = math.tointeger(tonumber(sender)) or sender -- pode chegar como texto; playerGame usa números
    local game = playerGame[sender]
    if not game or type(data) ~= 'table' then return end
    local pl = game.players[sender]
    local hash = hashOf(data.weaponType)
    if hash == UNARMED then return CancelEvent() end -- sem corpo a corpo (a coronhada foi removida)

    local rejected = Game.ShooterCheck(game.phase, pl, GetGameTimer())
    if rejected ~= nil then
        CancelEvent()
        if rejected then flag(game, sender, pl, rejected) end
        return
    end
    local weapon = hash and (carried(pl, hash) or (pl.lastWeapons and pl.lastWeapons[hash]))
    if not weapon then
        CancelEvent()
        return flag(game, sender, pl, ('arma não entregue pelo servidor (%s)'):format(tostring(data.weaponType)))
    end

    local netId = math.tointeger(tonumber(data.hitGlobalId or (type(data.hitGlobalIds) == 'table' and data.hitGlobalIds[1])))
    local victim = netId and NetworkGetEntityFromNetworkId(netId)
    local distance
    if victim and victim ~= 0 and DoesEntityExist(victim) then
        distance = #(GetEntityCoords(GetPlayerPed(sender)) - GetEntityCoords(victim))
        if distance > cfg.MaxKillDistance then
            CancelEvent()
            return flag(game, sender, pl, ('acerto a %.0fm'):format(distance))
        end
        -- Veículos fixos do mapa (cobertura): nunca levam dano.
        if Entity(victim).state['pvp:fixedVehicle'] then return CancelEvent() end
        -- Sem fogo amigo: um tiro num colega de equipa é cancelado (faca incluída) e não conta para nada.
        if IsPedAPlayer(victim) and Game.IsTeammate(pl, game.players[NetworkGetEntityOwner(victim)]) then
            return CancelEvent()
        end
    end

    -- Cadência: acertos no último segundo (janela deslizante)
    local now = GetGameTimer()
    local times = pl.hitTimes or {}
    pl.hitTimes = times
    while times[1] and now - times[1] > 1000 do table.remove(times, 1) end
    times[#times + 1] = now
    if #times > cfg.MaxHitsPerSecond then
        CancelEvent()
        return flag(game, sender, pl, ('%d acertos num segundo'):format(#times))
    end

    -- Menu de kill: o dano chega com uma arma que não é a que está na mão (só conta; uma troca de arma a meio
    -- do tiro também dá isto de vez em quando, por isso o castigo só vem com várias seguidas).
    -- Em drive-by a arma lida na mão pelo servidor pode não ser a do tiro: dentro de carro não se verifica.
    if Anticheat and GetVehiclePedIsIn(GetPlayerPed(sender), false) == 0 then
        local held = hashOf(GetSelectedPedWeapon(GetPlayerPed(sender)))
        if held and held ~= hash then Anticheat.KillMenu(sender, hash, held) end
        if game.phase == 'over' then return CancelEvent() end -- o anti-batota cancelou a partida
    end

    local s = wstat(pl, weapon.id)
    s.hits = s.hits + 1

    -- Dano normal do GTA (não é cancelado). Aqui só as estatísticas: dano (no máximo 100 por tiro) e o último acerto.
    if not distance or not IsPedAPlayer(victim) then return end
    local target = NetworkGetEntityOwner(victim)
    local tpl = game.players[target]
    if target == sender or playerGame[target] ~= game or not tpl or not tpl.alive or tpl.left then return end
    tpl.lastHit = { by = sender, headshot = Game.IsHeadshot(data.hitComponent), at = now } -- só para o killfeed e as estatísticas
    if Anticheat and Anticheat.Hit then Anticheat.Hit(sender, target, tpl.lastHit.headshot, game.match.id) end -- mira
    local amount = math.min(100, math.max(0, math.floor((tonumber(data.weaponDamage) or 0) + 0.5)))
    if amount == 0 then return end
    pl.damage = (pl.damage or 0) + amount -- estatística do ecrã final
    combatHit(game, sender, target, amount, weapon.id)
end)

--- O tiro foi na cabeça? (hitComponent 20 do weaponDamageEvent). Só para mostrar (killfeed, estatísticas); não mexe no dano.
local HEAD_COMPONENT = 20
function Game.IsHeadshot(component)
    return math.tointeger(tonumber(component)) == HEAD_COMPONENT
end
assert(Game.IsHeadshot(20) and Game.IsHeadshot('20') and not Game.IsHeadshot(19) and not Game.IsHeadshot(nil) and not Game.IsHeadshot('x'))

--- Colega de equipa (outro jogador do mesmo lado na mesma partida)?
assert(Game.RadioChannel(7, 1) ~= Game.RadioChannel(7, 2) and Game.RadioChannel(7, 2) ~= Game.RadioChannel(8, 1))

function Game.IsTeammate(a, b)
    return a ~= nil and b ~= nil and a ~= b and a.side == b.side
end
assert(Game.IsTeammate({ side = 'attackers' }, { side = 'attackers' }) and not Game.IsTeammate({ side = 'attackers' }, { side = 'defenders' }))
do local me = { side = 'defenders' }; assert(not Game.IsTeammate(me, me) and not Game.IsTeammate(me, nil)) end

-- Fase de compra: o servidor confirma fase, vida, arma e dinheiro. Os colegas veem logo o novo saldo.
lib.callback.register('pvp:game:buy', function(src, data)
    local game = playerGame[src]
    local pl = game and game.players[src]
    if not pl or game.phase ~= 'buy' or not pl.alive or pl.left then return fail(T.BuyClosed) end
    if not Utils.Throttle(src, 'game:buy', 200) then return fail(T.TooFast) end

    data = type(data) == 'table' and data or {}
    local item, weapon = ITEMS[data.item], Weapons.ById[data.weapon]
    if not item and not weapon then return fail(T.InvalidWeapon) end
    if game.rules then -- torneio: só se escolhe a arma principal (fica para as rondas seguintes)
        if item or not TR.Allowed(weapon.id) then return fail(T.InvalidWeapon) end
        if game.rules.IsPistolRound(game.round) then return fail(T.TournamentPistolOnly) end
        pl.choice, pl.primary = weapon.id, weapon.id
        push(game, src)
        return { ok = true }
    end
    local err = item and Game.BuyItem(pl, item) or (not item and Game.Buy(pl, weapon))
    if err then return fail(err) end
    push(game)
    return { ok = true }
end)

-- Venda na fase de compra: as mesmas regras da compra (fase, vida); só o que foi comprado nesta ronda.
lib.callback.register('pvp:game:sell', function(src, data)
    local game = playerGame[src]
    local pl = game and game.players[src]
    if not pl or game.phase ~= 'buy' or not pl.alive or pl.left then return fail(T.BuyClosed) end
    if not Utils.Throttle(src, 'game:buy', 200) then return fail(T.TooFast) end
    if game.rules then return fail(T.CannotSell) end -- torneio: não há compras

    data = type(data) == 'table' and data or {}
    local item, weapon = ITEMS[data.item], Weapons.ById[data.weapon]
    if not item and not weapon then return fail(T.InvalidWeapon) end
    local err = Game.Sell(pl, not item and weapon or nil, item)
    if err then return fail(err) end
    push(game)
    return { ok = true }
end)

-- Consumíveis: o servidor controla as quantidades. O colete é aplicado aqui; a vida é aplicada no client
-- depois da confirmação (não existe forma de alterar a vida de um jogador a partir do servidor).
lib.callback.register('pvp:game:use', function(src, data)
    local game = playerGame[src]
    local pl = game and game.players[src]
    if not pl or game.phase ~= 'live' or not pl.alive then return fail(T.NotInGame) end
    if not Utils.Throttle(src, 'game:use', 1000) then return fail(T.TooFast) end

    local def = ITEMS[type(data) == 'table' and data.item]
    if not def then return fail(T.NotInGame) end
    if (pl.items[def.id] or 0) <= 0 then return fail(T.NoItem:format(def.label:lower())) end

    if not (game.rules and TR.Infinite[def.id]) then pl.items[def.id] = pl.items[def.id] - 1 end -- torneio: colete/medkit infinitos
    pl.usedAt = GetGameTimer() -- anti-batota: a vida/colete pode subir agora
    if def.armour then SetPedArmour(GetPlayerPed(src), def.armour) end
    push(game, src)
    return { ok = true }
end)

-- Relógio das fases + verificação de armas (só a arma entregue pelo servidor é permitida).
CreateThread(function()
    local nextWeaponCheck = 0
    while true do
        Wait(100) -- a ronda arranca no máximo 0,1 s depois do fim da contagem
        local now = GetGameTimer()
        local checkWeapons = GetGameTimer() >= nextWeaponCheck
        if checkWeapons then nextWeaponCheck = GetGameTimer() + 2000 end

        for _, game in pairs(games) do
            if now >= game.deadline then
                if game.phase == 'buy' then
                    goLive(game)
                elseif game.phase == 'live' then
                    local a, d = aliveCount(game, 'attackers'), aliveCount(game, 'defenders')
                    endRound(game, a > d and 'attackers' or 'defenders')
                elseif game.phase == 'end' then
                    if game.winner then finishGame(game) else startRound(game) end
                end
            end

            -- Tempestade: dano a quem está fora da zona, uma vez por segundo (decidido aqui, aplicado pelo client da vítima).
            if STORM and game.phase == 'live' and game.stormLiveAt and now >= (game.nextStormHit or 0) then
                game.nextStormHit = now + 1000
                local s = Storm.At(game.stormZones, SC.Phases, now - game.stormLiveAt)
                local pos = { attackers = {}, defenders = {} } -- posições da equipa para o minimapa dos colegas
                for _, src in ipairs(active(game)) do
                    local ped = GetPlayerPed(src)
                    local pl = game.players[src]
                    if pl.alive and ped ~= 0 then
                        local c = GetEntityCoords(ped)
                        if Storm.Outside(s, c.x, c.y) then TriggerClientEvent('pvp:game:stormHit', src, s.damage) end
                        pos[pl.side][tostring(src)] = { math.floor(c.x), math.floor(c.y) }
                    end
                end
                -- Só para a própria equipa: colegas longe (fora do alcance do OneSync) continuam no minimapa.
                for _, src in ipairs(active(game)) do
                    TriggerClientEvent('pvp:game:matePos', src, pos[game.players[src].side])
                end
            end

            if checkWeapons and game.phase == 'live' then
                for _, src in ipairs(active(game)) do
                    if game.phase ~= 'live' then break end -- o anti-batota cancelou a partida a meio da verificação
                    local pl = game.players[src]
                    local ped = GetPlayerPed(src)
                    if pl.alive and ped ~= 0 then
                        local held = hashOf(GetSelectedPedWeapon(ped))
                        if held and held ~= UNARMED and not carried(pl, held) then
                            print(('^3[pvp] arma não autorizada removida: %s (%s)^7'):format(pl.name, held))
                            giveWeapons(src, pl, game.rules)
                            if Anticheat then Anticheat.WrongWeapon(src, held) end
                        end
                    end
                end
            end
        end
    end
end)

assert(Game.MmrDelta(true, false) == Ranks.WinPoints and Game.MmrDelta(false, false) == -Ranks.LossPoints)
assert(Game.MmrDelta(false, true) == -(Ranks.LossPoints + Ranks.AbandonPenalty))
do -- MMR por desempenho: vitória/derrota + bónus com limites (Ranks.Performance)
    local P = Ranks.Performance
    local _, t1 = Game.MmrBreakdown(true, false, {})
    local _, t2 = Game.MmrBreakdown(false, false, { kills = 2 })
    local l3, t3 = Game.MmrBreakdown(true, false, { kills = 50, assists = 40, headshots = 30, damage = 99999, mvp = true, aboveTeam = true })
    local _, t4 = Game.MmrBreakdown(false, true, { kills = 9, mvp = true })
    local _, t5 = Game.MmrBreakdown(false, false, {}, true)
    local _, t6 = Game.MmrBreakdown(true, false, { kills = 3, assists = 5, headshots = 4, damage = 1300 })
    assert(t5 == -math.floor(Ranks.LossPoints * (Config.Matchmaking.ShortTeamLoss or 1) + 0.5), 'equipa mais pequena perde menos')
    assert(t1 == Ranks.WinPoints and t2 == -Ranks.LossPoints + 2 * P.PerKill)
    assert(t3 == Ranks.WinPoints + P.Max and l3[#l3].value < 0, 'bónus limitado')
    assert(t4 == -(Ranks.LossPoints + Ranks.AbandonPenalty), 'abandono sem bónus')
    assert(t6 == Ranks.WinPoints + 3 + 2 + 1 + 2, 'abates + assistências + headshots + dano')
    local _, lossGood = Game.MmrBreakdown(false, false, { kills = 20, mvp = true, aboveTeam = true })
    assert(lossGood < 0 and lossGood == -Ranks.LossPoints + P.Max, 'quem joga bem perde menos, mas perde')
end
assert(Game.LossReward(1) == E.Loss[1] and Game.LossReward(3) == E.Loss[3] and Game.LossReward(7) == E.Loss[#E.Loss])
do -- compras: dinheiro, troca com reembolso na mesma ronda, venda pela pistola grátis
    local pl = {}
    resetEconomy(pl)
    local p50, rifle = Weapons.ById.pistol50, Weapons.ById.specialcarbine
    assert(Game.Buy(pl, rifle) == T.NotEnoughMoney and pl.money == E.Start)
    assert(Game.Buy(pl, p50) == nil and pl.pistol == 'pistol50' and pl.money == E.Start - p50.price)
    assert(Game.Buy(pl, p50) == T.AlreadyHaveWeapon)
    assert(Game.Buy(pl, Weapons.ById[Weapons.Default]) == nil and pl.money == E.Start and pl.pistol == Weapons.Default)
    pl.money, pl.bought = 9000, {}
    assert(Game.Buy(pl, rifle) == nil and pl.primary == 'specialcarbine' and pl.money == 9000 - rifle.price)
    local smg = Weapons.ById.combatpdw
    assert(Game.Buy(pl, smg) == nil and pl.money == 9000 - smg.price) -- a carabina foi reembolsada

    -- venda: devolve tudo; o que não foi comprado nesta ronda não se vende
    assert(Game.Sell(pl, smg) == nil and pl.primary == nil and pl.money == 9000)
    assert(Game.Sell(pl, smg) == T.CannotSell and pl.money == 9000)
    pl.primary, pl.bought = 'specialcarbine', {}
    assert(Game.Sell(pl, rifle) == T.CannotSell and pl.primary == 'specialcarbine')
    assert(Game.Buy(pl, p50) == nil and Game.Sell(pl, p50) == nil and pl.pistol == Weapons.Default and pl.money == 9000)
    pl.items = { vest = 1 }
    assert(Game.Sell(pl, nil, ITEMS.vest) == T.CannotSell and pl.items.vest == 1) -- colete da ronda anterior
    pl.items = {}
    assert(Game.BuyItem(pl, ITEMS.medkit) == nil and Game.Sell(pl, nil, ITEMS.medkit) == nil and pl.items.medkit == 0 and pl.money == 9000)
    assert(Game.Sell(pl, nil, ITEMS.medkit) == T.CannotSell)
    addMoney(pl, 99999)
    assert(pl.money == E.Max)

    -- consumíveis: máximo por item e dinheiro
    local adr = ITEMS.adrenaline
    assert(Game.BuyItem(pl, adr) == nil and Game.BuyItem(pl, adr) == nil and pl.items.adrenaline == 2)
    assert(Game.BuyItem(pl, adr) == T.ItemMax:format('adrenalina') and pl.items.adrenaline == 2)
    pl.money = ITEMS.vest.price - 1
    assert(Game.BuyItem(pl, ITEMS.vest) == T.NotEnoughMoney and not pl.items.vest)
    assert(ITEMS.vest.max == 1 and ITEMS.medkit.max == 1 and adr.max == 2)
end
do -- mínimo da próxima ronda: prémio de derrota seguinte; na troca de lados volta ao dinheiro inicial
    local g = { round = HALF + 1, phase = 'buy', lossStreak = { attackers = 1, defenders = 0 } }
    assert(Game.NextMinMoney(g, { side = 'attackers', money = 100 }) == 100 + Game.LossReward(2))
    assert(Game.NextMinMoney(g, { side = 'defenders', money = 100 }) == 100 + Game.LossReward(1))
    assert(Game.NextMinMoney(g, { side = 'defenders', money = E.Max }) == E.Max)
    g.round = HALF
    assert(Game.NextMinMoney(g, { side = 'attackers', money = 100 }) == E.Start)
    g.phase, g.roundWinner = 'end', 'defenders'
    assert(Game.NextMinMoney(g, { side = 'attackers', money = 9000 }) == E.Start)
    local keep = { money = 4200, primary = 'specialcarbine', pistol = 'pistol50', bought = { x = true }, items = { vest = 1 } }
    resetLoadout(keep)
    assert(keep.money == 4200 and keep.primary == nil and keep.pistol == Weapons.Default and next(keep.items) == nil)
end
do -- só com a pistola (sem arma principal) a pistola conta como entregue pelo servidor
    local pistol, rifle = Weapons.ById.pistol, Weapons.ById.specialcarbine
    assert(carried({ pistol = 'pistol' }, pistol.hashKey) == pistol)
    assert(carried({ pistol = 'pistol', primary = 'specialcarbine' }, rifle.hashKey) == rifle)
    assert(carried({ pistol = 'pistol' }, rifle.hashKey) == nil)
    assert(carried({}, Weapons.ById.knife.hashKey) == Weapons.ById.knife and Game.Buy({ money = 9000, bought = {} }, Weapons.ById.knife) == T.InvalidWeapon)
end
do -- primeira equipa a 4 ganha, sem prolongamento (3:3 → a ronda seguinte decide)
    local function w(a, d) return Game.Winner({ attackers = a, defenders = d }, 4) end
    assert(w(4, 0) == 'attackers' and w(3, 4) == 'defenders' and w(3, 3) == nil and w(0, 0) == nil and w(4, 3) == 'attackers')
end
do -- a troca mantém o resultado de cada equipa e muda o lado de cada jogador
    local g = { match = { teams = { attackers = { 1 }, defenders = { 2 } } }, score = { attackers = 4, defenders = 2 },
        players = { [1] = { side = 'attackers' }, [2] = { side = 'defenders' } } }
    Game.SwapSides(g)
    assert(g.match.teams.defenders[1] == 1 and g.players[1].side == 'defenders' and g.score.defenders == 4 and g.score.attackers == 2)
end
