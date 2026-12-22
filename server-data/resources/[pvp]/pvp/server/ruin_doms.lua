-- Ruína: dominações. A de crews é um sítio de cada vez, dentro de um horário: a crew com mais gente viva lá dentro sobe a
-- percentagem e recebe um prémio por minuto no stash da liderança. As solo são sítios pequenos com um NPC: quem começa
-- recebe um prémio a cada 30 s até sair ou morrer. O servidor vê as posições, conta o tempo e dá os prémios.
local R = Config.Ruin
local CC, SC = R.Domination.Crew, R.Domination.Solo
local S = Ruin.Server
local I = Ruin.Inv
local fail, players = S.fail, S.players

Ruin.Doms = {}
local D = Ruin.Doms

local crew            -- { name, x, y, z, radius, leader = crewId, progress, prizeIn }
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

--- Este ponto está dentro da dominação de crews que está a decorrer?
function D.InCrew(pos) return crew ~= nil and inside(pos, crew) end

--- O sítio onde está um jogador: 'crew', o índice de um solo, ou nil.
local function placeOf(st)
    if st.staffHidden or not st.lastPos then return nil end
    if crew and inside(st.lastPos, crew) then return 'crew' end
    for i in pairs(solo) do if inside(st.lastPos, SC.Places[i]) then return i end end
    return nil
end

local function push(src, st)
    if st.dom == 'crew' and crew then
        local c = crew.leader and S.crews[crew.leader]
        TriggerClientEvent('pvp:ruin:dom', src, { kind = 'crew', name = crew.name, leader = c and c.name or nil, percent = crew.progress })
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
    local free = {}
    for i in ipairs(CC.Places) do if i ~= lastPlaces[1] and i ~= lastPlaces[2] then free[#free + 1] = i end end
    local i = free[math.random(#free)]
    lastPlaces = { i, lastPlaces[1] }
    local p = CC.Places[i]
    crew = { name = p.name, x = p.x, y = p.y, z = p.z, radius = p.radius, progress = 0, prizeIn = CC.PrizeSeconds }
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
local function alive()
    local out = {}
    for src, st in pairs(players) do
        local c = S.crewMember(st.identifier)
        if c and st.dom == 'crew' and not st.dead then
            out[c.id] = out[c.id] or {}
            table.insert(out[c.id], src)
        end
    end
    return out
end

local function setProgress(v)
    crew.progress = math.max(0, math.min(100, v))
    if crew.progress < 100 then return pushPlace('crew') end
    local c = S.crews[crew.leader]
    local text = ('A crew %s dominou %s.'):format(c and c.name or '?', crew.name)
    announce(text)
    print('[pvp] ruína: ' .. text)
    endCrew()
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
    local groups = alive()
    crew.prizeIn = crew.prizeIn - CC.Step
    if crew.prizeIn <= 0 then
        crew.prizeIn = CC.PrizeSeconds
        if crew.leader and groups[crew.leader] then crewPrize(groups[crew.leader]) end
    end
    local top, best, tie = nil, 0, false
    for id, list in pairs(groups) do
        if #list > best then top, best, tie = id, #list, false elseif #list == best then tie = true end
    end
    if not top or tie or best < (forced.crew and 1 or CC.MinAlive) then return end
    if not crew.leader then crew.leader = top end
    if top == crew.leader then
        setProgress(crew.progress + 1)
    elseif crew.progress <= 1 then -- chegou a zero: a liderança passa
        crew.leader = top
        setProgress(1)
    else
        setProgress(crew.progress - 1)
    end
end

--- ks matou st em pos: dentro da dominação, entre crews diferentes, mexe na percentagem e paga.
function D.Killed(killer, ks, st, pos)
    if not crew or not pos or not inside(pos, crew) then return end
    local a, b = S.crewMember(ks.identifier), S.crewMember(st.identifier)
    if not a or not b or a == b then return end
    I.Reward(killer, ks.identifier, 'black_money', CC.Kill)
    if a.id == crew.leader then setProgress(crew.progress + 1)
    elseif b.id == crew.leader then setProgress(crew.progress - 1) end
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
    S.notify(src, (where == 'inventory' and 'Recebeste %dx %s.' or 'Recebeste %dx %s no stash de recompensas.'):format(n, label(item)), 'success')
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
        if n % CC.Step == 0 then D.CrewStep() end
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
