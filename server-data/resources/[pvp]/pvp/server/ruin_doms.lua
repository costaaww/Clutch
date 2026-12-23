-- Ruína: dominações. A de crews é um sítio de cada vez, dentro de um horário: a crew com mais gente viva lá dentro sobe a
-- percentagem e recebe um prémio por minuto no stash da liderança. As solo são sítios pequenos com um NPC: quem começa
-- recebe um prémio a cada 30 s até sair ou morrer. As guerras por um território (server/ruin_territory.lua) usam as regras
-- das de crews, só entre duas crews e com hora para acabar. O servidor vê as posições, conta o tempo e dá os prémios.
local R = Config.Ruin
local CC, SC = R.Domination.Crew, R.Domination.Solo
local S = Ruin.Server
local I = Ruin.Inv
local fail, players = S.fail, S.players

Ruin.Doms = {}
local D = Ruin.Doms

local crew            -- { key = 'crew', name, x, y, z, radius, leader = crewId, progress, prizeIn }
local wars = {}       -- [key = 'guerra:' .. nome] = igual, e { sides = { [crewId] = true }, attacker, defender, minAlive, showAt, endsAt, showed, done }
local lastPlaces = {} -- os dois últimos sítios da de crews
local forced = {}     -- { crew, solo }: ligadas pela staff para testar (fora do horário e com pouca gente)
local solo = {}       -- [índice] = { owner = src, st, next = segundos até ao prémio } dos sítios ativos (owner nil = livre)

local function inside(pos, p) return #(pos - vector3(p.x, p.y, p.z)) <= p.radius end

--- Um prémio ao calhas: item e quantidade. Cada um tem o seu peso (4.º valor).
function D.Roll(list, random)
    local total = 0
    for _, p in ipairs(list) do total = total + p[4] end
    local roll = (random or math.random)() * total
    for _, p in ipairs(list) do
        roll = roll - p[4]
        if roll <= 0 then return p[1], math.random(p[2], p[3]) end
    end
    local p = list[#list]
    return p[1], p[2]
end

local function label(item) return Ruin.Items[item] and Ruin.Items[item].label or 'Dinheiro sujo' end

-- ------------------------------------------------------------------ o que cada um vê

local function mapData()
    local out = { solo = {} }
    if crew then out.crew = { x = crew.x, y = crew.y, z = crew.z, radius = crew.radius, name = crew.name } end
    out.wars = {}
    for _, w in pairs(wars) do out.wars[#out.wars + 1] = { x = w.x, y = w.y, z = w.z, radius = w.radius, name = w.name } end
    for i, s in pairs(solo) do out.solo[#out.solo + 1] = { index = i, by = s.st and s.st.name or nil } end
    return out
end
local function pushMap()
    local data = mapData()
    for src in pairs(players) do TriggerClientEvent('pvp:ruin:doms', src, data) end
end

lib.callback.register('pvp:ruin:doms:get', function(src)
    if not players[src] then return fail('Não estás na Ruína.') end
    return { ok = true, doms = mapData() }
end)

--- A dominação de crews ou a guerra que está a decorrer neste ponto.
local function fightAt(pos)
    for _, w in pairs(wars) do if inside(pos, w) then return w end end
    return crew and inside(pos, crew) and crew or nil
end

--- Este ponto está dentro de uma dominação de crews ou de uma guerra?
function D.InCrew(pos) return fightAt(pos) ~= nil end

--- O sítio onde está um jogador: 'crew', a key de uma guerra, o índice de um solo, ou nil.
local function placeOf(st)
    if st.staffHidden or not st.lastPos then return nil end
    local f = fightAt(st.lastPos)
    if f then return f.key end
    for i in pairs(solo) do if inside(st.lastPos, SC.Places[i]) then return i end end
    return nil
end

local function push(src, st)
    local f = wars[st.dom] or st.dom == 'crew' and crew
    if f then
        local c = f.leader and S.crews[f.leader]
        TriggerClientEvent('pvp:ruin:dom', src, { kind = f.sides and 'war' or 'crew', name = f.name, leader = c and c.name or nil,
            percent = f.progress, left = f.endsAt and math.max(0, f.endsAt - S.now()) or nil })
    elseif st.dom and solo[st.dom] then
        local s = solo[st.dom]
        TriggerClientEvent('pvp:ruin:dom', src, { kind = 'solo', name = SC.Places[st.dom].name, leader = s.st and s.st.name or nil,
            left = s.owner == src and s.next * 1000 or nil })
    else
        TriggerClientEvent('pvp:ruin:dom', src, false)
    end
end
local function pushPlace(place)
    for src, st in pairs(players) do if st.dom == place then push(src, st) end end
end

--- Um sítio acabou: quem lá está deixa de ver o painel.
local function clearPlace(place)
    for src, st in pairs(players) do
        if st.dom == place then
            st.dom = nil
            push(src, st)
        end
    end
end

--- Quem entrou e quem saiu (1x por segundo). Quem está no chão continua onde morreu.
function D.Update()
    for src, st in pairs(players) do
        if not st.dead then
            local place = placeOf(st)
            if place ~= st.dom then
                st.dom = place
                push(src, st)
            end
        end
    end
end

-- ------------------------------------------------------------------ dominação de crews

--- Está dentro do horário? time = os.date('*t').
function D.Open(time)
    local h = (time.wday == 1 or time.wday == 7) and CC.Weekend or CC.Weekday
    return time.hour >= h[1] and time.hour < h[2]
end

local function announce(text) for src in pairs(players) do S.notify(src, text) end end

function D.StartCrew()
    -- Primeiro os sítios sem dono (ganham-se aqui); com todos ocupados a dominação só dá os prémios. Evita os dois últimos.
    local best, free = 0, {}
    for i, p in ipairs(CC.Places) do
        local score = wars['guerra:' .. p.name] and 0
            or 1 + (Ruin.Territory.Owner(p.name) and 0 or 2) + ((i == lastPlaces[1] or i == lastPlaces[2]) and 0 or 1)
        if score > best then best, free = score, {} end
        if score == best and score > 0 then free[#free + 1] = i end
    end
    if #free == 0 then return end
    local i = free[math.random(#free)]
    lastPlaces = { i, lastPlaces[1] }
    local p = CC.Places[i]
    crew = { key = 'crew', name = p.name, x = p.x, y = p.y, z = p.z, radius = p.radius, progress = 0, prizeIn = CC.PrizeSeconds }
    pushMap()
    announce(('Dominação de crews em %s.'):format(p.name))
    D.Update()
end

local function endCrew()
    crew = nil
    clearPlace('crew')
    pushMap()
end

--- Os vivos de cada crew lá dentro: { [crewId] = { src... } }.
local function alive(f)
    local out = {}
    for src, st in pairs(players) do
        local c = S.crewMember(st.identifier)
        if c and st.dom == f.key and not st.dead and (not f.sides or f.sides[c.id]) then
            out[c.id] = out[c.id] or {}
            table.insert(out[c.id], src)
        end
    end
    return out
end

--- A guerra acaba. winner = crew que ganhou; absent = o lado que não apareceu.
local function endWar(w, winner, absent)
    wars[w.key] = nil
    clearPlace(w.key)
    pushMap()
    D.Update()
    w.done(winner, absent)
end

local function setProgress(f, v)
    f.progress = math.max(0, math.min(100, v))
    if f.progress < 100 then return pushPlace(f.key) end
    if f.sides then return endWar(f, f.leader) end
    local c = S.crews[f.leader]
    local text = ('A crew %s dominou %s.'):format(c and c.name or '?', f.name)
    announce(text)
    print('[pvp] ruína: ' .. text)
    endCrew()
    Ruin.Territory.Won(f.name, f.leader)
end

--- Uma volta: quem tem mais gente viva lá dentro (pelo menos minAlive, sem empate) sobe 1%.
local function step(f, groups, minAlive)
    local top, best, tie = nil, 0, false
    for id, list in pairs(groups) do
        if #list > best then top, best, tie = id, #list, false elseif #list == best then tie = true end
    end
    if not top or tie or best < minAlive then return end
    if not f.leader then f.leader = top end
    if top == f.leader then
        setProgress(f, f.progress + 1)
    elseif f.progress <= 1 then -- chegou a zero: a liderança passa
        f.leader = top
        setProgress(f, 1)
    else
        setProgress(f, f.progress - 1)
    end
end

local function crewPrize(srcs)
    local item, n = D.Roll(CC.Prizes)
    local ok = Ruin.Crew.Reward(crew.leader, item, n)
    for _, src in ipairs(srcs) do
        S.notify(src, ok and ('A tua crew recebeu %dx %s.'):format(n, label(item)) or 'O stash da liderança está cheio.', ok and 'success' or 'error')
    end
end

--- Uma volta da dominação de crews (a cada Step segundos).
function D.CrewStep()
    if not crew then return end
    if crew.leader and not S.crews[crew.leader] then crew.leader, crew.progress = nil, 0 end -- a crew desfez-se
    local groups = alive(crew)
    crew.prizeIn = crew.prizeIn - CC.Step
    if crew.prizeIn <= 0 then
        crew.prizeIn = CC.PrizeSeconds
        if crew.leader and groups[crew.leader] then crewPrize(groups[crew.leader]) end
    end
    step(crew, groups, forced.crew and 1 or CC.MinAlive)
end

-- ------------------------------------------------------------------ guerras por um território

--- opts = { place (de Crew.Places), attacker, defender (ou nil), minAlive, showMinutes, minutes, done(winner, absent) }.
function D.StartWar(opts)
    local p, t = opts.place, S.now()
    if crew and crew.name == p.name then endCrew() end -- a dominação que lá estava acaba sem vencedor
    local key = 'guerra:' .. p.name
    wars[key] = { key = key, name = p.name, x = p.x, y = p.y, z = p.z, radius = p.radius, progress = 0, showed = {},
        sides = { [opts.attacker] = true, [opts.defender or -1] = true }, attacker = opts.attacker, defender = opts.defender or -1,
        minAlive = opts.minAlive, showAt = t + opts.showMinutes * 60000, endsAt = t + opts.minutes * 60000, done = opts.done }
    pushMap()
    D.Update()
end

--- Acaba sem resultado.
function D.StopWar(place)
    local key = 'guerra:' .. place
    if not wars[key] then return end
    wars[key] = nil
    clearPlace(key)
    pushMap()
end

--- Uma volta de cada guerra (a cada Step segundos).
function D.WarStep()
    local list = {}
    for _, w in pairs(wars) do list[#list + 1] = w end
    for _, w in ipairs(list) do
        if w.leader and not S.crews[w.leader] then w.leader, w.progress = nil, 0 end -- a crew desfez-se
        local groups, t = alive(w), S.now()
        for id, l in pairs(groups) do if #l >= w.minAlive then w.showed[id] = true end end
        if t >= w.showAt and not w.showed[w.attacker] then
            endWar(w, nil, 'attacker')
        elseif t >= w.showAt and not w.showed[w.defender] then
            endWar(w, w.attacker, 'defender')
        elseif t >= w.endsAt then
            endWar(w, w.leader)
        else
            step(w, groups, w.minAlive)
        end
    end
end

--- ks matou st em pos: dentro da dominação ou da guerra, entre crews diferentes, mexe na percentagem e paga.
function D.Killed(killer, ks, st, pos)
    local f = pos and fightAt(pos)
    if not f then return end
    local a, b = S.crewMember(ks.identifier), S.crewMember(st.identifier)
    if not a or not b or a == b or (f.sides and not (f.sides[a.id] and f.sides[b.id])) then return end
    I.Reward(killer, ks.identifier, 'black_money', CC.Kill)
    if a.id == f.leader then setProgress(f, f.progress + 1)
    elseif b.id == f.leader then setProgress(f, f.progress - 1) end
end

-- ------------------------------------------------------------------ dominações solo

local function release(i, text)
    local s = solo[i]
    if not s or not s.owner then return end
    if players[s.owner] == s.st then S.notify(s.owner, text, 'error') end
    s.owner, s.st, s.next = nil, nil, nil
    pushMap()
    pushPlace(i)
end

--- Quantos sítios estão ativos: um por cada PerPlayers jogadores. Os que já têm dono ficam, se puderem.
function D.SoloRefresh()
    local count, active = 0, 0
    for _ in pairs(players) do count = count + 1 end
    for _ in pairs(solo) do active = active + 1 end
    local want = forced.solo and #SC.Places or math.min(#SC.Places, count // SC.PerPlayers)
    if want == active then return end
    local order, front = {}, 0
    for i in ipairs(SC.Places) do
        if solo[i] and solo[i].owner then
            front = front + 1
            table.insert(order, front, i)
        else
            table.insert(order, math.random(front + 1, #order + 1), i)
        end
    end
    local keep = {}
    for n = 1, want do keep[order[n]] = true end
    for i in pairs(solo) do
        if not keep[i] then
            release(i, 'Esta dominação acabou.')
            solo[i] = nil
            clearPlace(i)
        end
    end
    for i in pairs(keep) do solo[i] = solo[i] or {} end
    pushMap()
    D.Update()
end

local function soloPrize(src, st)
    local item, n = D.Roll(SC.Prizes)
    local where = I.Reward(math.random() >= SC.StashChance and src or nil, st.identifier, item, n)
    if not where then return S.notify(src, 'O teu stash de recompensas está cheio.', 'error') end
    S.notify(src, (where == 'inventory' and 'Recebeste %dx %s.' or 'No stash de recompensas: %dx %s.'):format(n, label(item)), 'success')
end

--- 1x por segundo: quem saiu ou morreu perde o sítio; os outros recebem a cada PrizeSeconds.
function D.SoloStep()
    for i, s in pairs(solo) do
        if s.owner then
            local src, st = s.owner, players[s.owner]
            if not st or st ~= s.st or st.dead or st.staffHidden or not st.lastPos or not inside(st.lastPos, SC.Places[i]) then
                release(i, 'Perdeste a dominação.')
            else
                s.next = s.next - 1
                if s.next <= 0 then
                    s.next = SC.PrizeSeconds
                    soloPrize(src, st)
                    push(src, st)
                end
            end
        end
    end
end

lib.callback.register('pvp:ruin:solo:start', function(src, data)
    local st = players[src]
    if not st then return fail('Não estás na Ruína.') end
    if not Utils.Throttle(src, 'ruin:solo', 1000) then return fail(Config.Text.TooFast) end
    local i = math.tointeger(tonumber(type(data) == 'table' and data.index)) or -1
    local s, p, ped = solo[i], SC.Places[i], GetPlayerPed(src)
    if not s then return fail('Esta dominação não está ativa.') end
    if st.dead or st.staffHidden or GetVehiclePedIsIn(ped, false) ~= 0 or #(GetEntityCoords(ped) - vector3(p.x, p.y, p.z)) > 4.0 then
        return fail('Estás demasiado longe.')
    end
    if s.owner then return fail(('%s já está a dominar este sítio.'):format(s.st.name)) end
    s.owner, s.st, s.next = src, st, SC.PrizeSeconds
    st.lastPos, st.dom = GetEntityCoords(ped), i
    pushMap()
    pushPlace(i)
    return { ok = true }
end)

-- ------------------------------------------------------------------ staff e ciclos

--- /ruina dominar crew|solo|parar: para testar fora do horário e com pouca gente.
function D.Force(kind)
    if kind == 'crew' then
        forced.crew = true
        if not crew then D.StartCrew() end
        return true, 'Dominação de crews ligada (basta 1 membro vivo).'
    elseif kind == 'solo' then
        forced.solo = true
        D.SoloRefresh()
        return true, 'Dominações solo ligadas.'
    elseif kind == 'parar' then
        forced = {}
        if crew and not D.Open(os.date('*t')) then endCrew() end
        D.SoloRefresh()
        return true, 'As dominações voltaram ao normal.'
    end
    return false, 'Uso: /ruina dominar crew | solo | parar'
end

CreateThread(function()
    local n = 0
    while true do
        Wait(1000)
        n = n + 1
        D.Update()
        D.SoloStep()
        if n % CC.Step == 0 then
            D.CrewStep()
            D.WarStep()
        end
        if n % 30 == 0 then
            local open = forced.crew or D.Open(os.date('*t'))
            if open and not crew then D.StartCrew() elseif crew and not open then endCrew() end
        end
        if n % SC.Check == 0 then D.SoloRefresh() end
    end
end)

-- Autoverificação: todos os prémios existem.
for _, list in ipairs({ CC.Prizes, SC.Prizes }) do
    for _, p in ipairs(list) do assert(p[1] == 'black_money' or Ruin.Items[p[1]], p[1]) end
end
